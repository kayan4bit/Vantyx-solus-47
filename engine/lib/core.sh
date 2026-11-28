#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 engine - core library.
#
# Conventions used by every engine script:
#   * strict mode (set -euo pipefail) is set by the entry point AFTER
#     sourcing this file (core.sh is also sourced by tests, which manage
#     their own strictness);
#   * KIT_DIR    root of the kit tree (contains overlay/, branding/, ...);
#     works from an extracted ZIP and from /usr/share/vantyx/kit on the ISO;
#   * ROOT       target root ("/" by default; --root DIR for staging,
#     used by remaster-iso.sh and by the QA tests);
#   * LIVE_MODE  "1" when ROOT != "/" (skip daemon/eopkg interaction).
#
# Exit codes: 0 success, 1 usage/structure error, 2 target incompatible,
#             3 module failure (report contains details), 4 backup failure.
# =============================================================================
# shellcheck shell=bash disable=SC2034

# ---------------------------------------------------------------------------
# Paths (resolved once; override via environment for tests)
# ---------------------------------------------------------------------------
KIT_DIR="${VANTYX_KIT_DIR:-}"
if [[ -z "${KIT_DIR}" ]]; then
    _src="${BASH_SOURCE[0]}"
    # engine/lib/core.sh -> engine -> kit root
    KIT_DIR="$(cd "$(dirname "${_src}")/../.." && pwd)"
fi
export KIT_DIR

ROOT="${VANTYX_ROOT:-/}"
DRY_RUN="${VANTYX_DRY_RUN:-0}"
ASSUME_YES="${VANTYX_YES:-0}"
VERBOSE="${VANTYX_VERBOSE:-0}"
MODULES_REQUESTED="${VANTYX_MODULES:-}"

STATE_DIR_REL="var/lib/vantyx"
BACKUP_ROOT_REL="var/backups/vantyx"
LOG_DIR_REL="var/log/vantyx"
MANIFEST_REL="${STATE_DIR_REL}/manifest.tsv"
STATE_CONF_REL="${STATE_DIR_REL}/state.conf"

KIT_VERSION="$(cat "${KIT_DIR}/VERSION" 2>/dev/null || echo unknown)"

# derived (set on every call of vx_set_root)
STATE_DIR=""; BACKUP_ROOT=""; LOG_DIR=""; MANIFEST=""; STATE_CONF=""

vx_set_root() {
    ROOT="${1:-/}"
    STATE_DIR="${ROOT}/${STATE_DIR_REL}"
    BACKUP_ROOT="${ROOT}/${BACKUP_ROOT_REL}"
    LOG_DIR="${ROOT}/${LOG_DIR_REL}"
    MANIFEST="${ROOT}/${MANIFEST_REL}"
    STATE_CONF="${ROOT}/${STATE_CONF_REL}"
    LIVE_MODE=0
    [[ "${ROOT}" != "/" ]] && LIVE_MODE=1
    export ROOT
}

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------
C_RESET=""; C_DIM=""; C_OK=""; C_WARN=""; C_ERR=""; C_ACC=""
if [[ -t 2 && "${TERM:-}" != "dumb" ]]; then
    C_RESET="\033[0m"; C_DIM="\033[2m"
    C_OK="\033[32m"; C_WARN="\033[33m"; C_ERR="\033[31m"; C_ACC="\033[36m"
fi

_LOGFILE=""
vx_log_init() {
    local dir="${1:-${LOG_DIR}}"
    [[ -d "${dir}" ]] || { mkdir -p "${dir}" 2>/dev/null || return 0; }
    _LOGFILE="${dir}/vantyx-$(date -u +%Y%m%dT%H%M%SZ).log"
    : >"${_LOGFILE}" 2>/dev/null || _LOGFILE=""
}

_vx_emit() { # <stream> <prefix> <msg>
    printf '%b\n' "${2}${3}${C_RESET}" >&"$1"
    if [[ -n "${_LOGFILE}" ]]; then
        printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$3" >>"${_LOGFILE}" 2>/dev/null
    fi
}
log()  { _vx_emit 2 "${C_DIM}"  "      $*"; }
ok()   { _vx_emit 2 "${C_OK}"   "  ok   $*"; }
warn() { _vx_emit 2 "${C_WARN}" "  warn $*"; }
err()  { _vx_emit 2 "${C_ERR}"  "  FAIL $*"; }
step() { _vx_emit 2 "${C_ACC}"  "== $*"; }

die() { # <code> <message>
    err "$2 (exit $1)"
    exit "$1"
}

require_root_or_dir() {
    # ROOT=/ requires EUID 0 (engine may re-exec itself via sudo when
    # interactive); staged roots just need to exist.
    if [[ "${ROOT}" == "/" ]]; then
        if [[ ${EUID} -ne 0 ]]; then
            if [[ -t 0 && -t 2 && -n "${SUDO_USER:-}" ]] \
                    && command -v sudo >/dev/null 2>&1; then
                warn "not root - re-running with sudo"
                exec sudo -- "${VANTYX_BIN:-bash}" "${VANTYX_ARGV[@]}"
            fi
            die 11 "this command must run as root (try: sudo vantyx $*)"
        fi
    else
        [[ -d "${ROOT}" ]] || die 1 "staging root does not exist: ${ROOT}"
    fi
}

# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------
vx_have() { command -v "$1" >/dev/null 2>&1; }

vx_sha256() { sha256sum "$1" 2>/dev/null | awk '{print $1}'; }
vx_sha256_stdin() { sha256sum 2>/dev/null | awk '{print $1}'; }

vx_ensure_dir() { # <dir> <mode>
    local d="$1" m="${2:-0755}"
    if [[ "${DRY_RUN}" == "1" ]]; then
        log "(dry-run) mkdir -p ${d}"; return 0
    fi
    if [[ ! -d "${d}" ]]; then
        mkdir -p "${d}" || die 3 "cannot create directory ${d}"
    fi
    chmod "${m}" "${d}" 2>/dev/null || true
}

# vx_install_file <src> <dst> <mode>
# Installs (overwriting) a file; records it in the manifest; backs up a
# pre-existing different copy first.  Idempotent: identical content is a
# no-op.  Returns 0.
vx_install_file() {
    local src="$1" dst="$2" mode="${3:-0644}" module="${4:-unknown}"
    [[ -s "${src}" ]] || die 3 "install_file: source missing: ${src}"
    local note="installed"
    if [[ "${DRY_RUN}" == "1" ]]; then
        if [[ -f "${dst}" ]] && cmp -s "${src}" "${dst}"; then
            note="unchanged"
        fi
        log "(dry-run) ${note}: ${dst}"
        return 0
    fi
    if [[ -f "${dst}" ]]; then
        if cmp -s "${src}" "${dst}"; then
            note="unchanged"
        else
            vx_backup_file "${dst}"
        fi
    else
        vx_backup_note_created "${dst}"
    fi
    local dir
    dir="$(dirname "${dst}")"
    [[ -d "${dir}" ]] || vx_ensure_dir "${dir}"
    if [[ ! -f "${dst}" || "${note}" != "unchanged" ]]; then
        local tmp="${dst}.vantyx-tmp.$$"
        cp -f "${src}" "${tmp}" || die 3 "cannot write ${dst}"
        chmod "${mode}" "${tmp}"
        mv -f "${tmp}" "${dst}" || die 3 "cannot move into place ${dst}"
    fi
    if [[ "${LIVE_MODE:-0}" == "0" ]]; then
        chown 0:0 "${dst}" 2>/dev/null || true
    fi
    vx_manifest_add "${dst}" "${module}"
    if [[ "${VERBOSE}" == "1" ]]; then
        log "${note}: ${dst}"
    fi
    return 0
}

# vx_write_line <dst> <mode> <module> <<< content  (heredoc-friendly)
vx_write_file() { # <dst> <mode> <module> (stdin = content)
    local dst="$1" mode="${2:-0644}" module="${3:-unknown}"
    local tmp
    tmp="$(mktemp "${ROOT}/tmp/vantyx-write-XXXXXX" 2>/dev/null \
           || mktemp /tmp/vantyx-write-XXXXXX)"
    cat >"${tmp}"
    vx_install_file "${tmp}" "${dst}" "${mode}" "${module}"
    rm -f "${tmp}"
}

vx_remove_file() { # <path> (only removes files WE own)
    local p="$1"
    if [[ -f "${p}" ]] && ! vx_manifest_has "${p}"; then
        warn "refusing to remove unmanaged file ${p}"
        return 0
    fi
    if [[ "${DRY_RUN}" == "1" ]]; then
        log "(dry-run) rm ${p}"; return 0
    fi
    rm -f "${p}" && vx_manifest_remove "${p}"
}

# ---------------------------------------------------------------------------
# Manifest: TSV path, sha256-of-installed-content, module, backup id
# ---------------------------------------------------------------------------
vx_manifest_add() { # <path> <module>
    local p="$1" module="$2"
    local sha
    sha="$(vx_sha256 "${p}" 2>/dev/null || echo 0)"
    vx_manifest_remove "${p}" 1
    if [[ "${DRY_RUN}" != "1" ]]; then
        vx_ensure_dir "$(dirname "${MANIFEST}")"
        printf '%s\t%s\t%s\t%s\n' "${p}" "${sha}" "${module}" \
            "${VANTYX_BACKUP_ID:-}" >>"${MANIFEST}"
    fi
}

vx_manifest_remove() { # <path> [quiet]
    local p="$1" quiet="${2:-1}"
    [[ -f "${MANIFEST}" ]] || return 0
    local tmp="${MANIFEST}.tmp"
    awk -v path="${p}" 'BEGIN{FS="\t"} $1 != path' \
        "${MANIFEST}" >"${tmp}" 2>/dev/null || true
    mv -f "${tmp}" "${MANIFEST}" 2>/dev/null || true
    [[ "${quiet}" == "0" ]] && log "manifest: removed ${p}"
    return 0
}

vx_manifest_has() { # <path>
    [[ -f "${MANIFEST}" ]] || return 1
    awk -v path="$1" 'BEGIN{FS="\t"} $1 == path {found=1} END{exit !found}' \
        "${MANIFEST}" 2>/dev/null
}

vx_manifest_count() {
    [[ -f "${MANIFEST}" ]] || { echo 0; return; }
    wc -l <"${MANIFEST}" | tr -d ' '
}

vx_manifest_paths() { # print every managed path
    [[ -f "${MANIFEST}" ]] || return 0
    cut -f1 "${MANIFEST}"
}

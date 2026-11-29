#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 - shared build helpers.
#
# Sourced (not executed) by fetch-base-iso.sh, stage-assets.sh and
# remaster-iso.sh. It enables bash strict mode, defines the canonical path
# variables, colored logging with stage prefixes, die(), require_tools() and
# mount helpers whose cleanup EXIT trap guarantees NO leftover loop mounts
# even when a script dies mid-build.
#
# Path model (see BUILD.md):
#   ROOT      the VANTYX-SOLUS-47 source tree (in-container: /src)
#   WORK      scratch space, wiped at the start of every remaster run
#   OUT       user-visible output directory (in-container: /out)
#   CACHE     download cache for the base ISO (in-container: /out, so the
#             ~3.6 GiB download is reused on re-runs via the host bind mount)
#
# All scripts in this project are bash, LF line endings, strict mode.
# =============================================================================
set -euo pipefail

# ---------------------------------------------------------------------------
# Canonical paths. ROOT resolves to the parent of scripts/ even when this
# file is sourced from another script (BASH_SOURCE[0] is the sourced file).
# ---------------------------------------------------------------------------
VANTYX_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="${VANTYX_ROOT}"
WORK="${VANTYX_WORK:-/var/tmp/vantyx-work}"
OUT="${VANTYX_ISO_OUT:-/out}"
CACHE_DIR="${VANTYX_CACHE:-/out}"

# Name of the produced image (also used by verify-iso.sh and the Makefile).
# Set per flavor in the desktop table below (ISO_NAME="..." after the table).
ISO_NAME="VANTYX-SOLUS-47-x86_64.iso"
ISO_PATH="${OUT}/${ISO_NAME}"

# ---------------------------------------------------------------------------
# Desktop flavor table (GNOME is the primary line from 2026-11-27 on).
#
#   VANTYX_DESKTOP=gnome    remaster the OFFICIAL Solus GNOME ISO. GNOME 49
#                           is already in the base, so the pipeline only
#                           applies the VANTYX defaults (dconf cascade,
#                           icons, cursor, wallpapers, plymouth, branding,
#                           GDM greeter) and leaves the GNOME stack itself
#                           untouched.
#   VANTYX_DESKTOP=xfce     the original flavor (remasters the Solus Xfce
#                           ISO; kept for compatibility).
#
# Every fact below is VERIFIED against the official images (HTTP range
# requests on the PVD, ISOLINUX.CFG and the .sha256sum sidecar files - see
# documentation/GROUND-TRUTH.md). SAFE_BOOT: the volume id of each flavor
# is the OFFICIAL one and is never renamed; the stock boot chain matches.
# ---------------------------------------------------------------------------
VANTYX_DESKTOP="${VANTYX_DESKTOP:-gnome}"
case "${VANTYX_DESKTOP}" in
    gnome)
        BASE_ISO_URL="https://downloads.getsol.us/isos/2026-04-18/Solus-GNOME-Release-2026-04-18.iso"
        BASE_ISO_NAME="Solus-GNOME-Release-2026-04-18.iso"
        BASE_ISO_SHA256="059c6718b461775efb67e21d19d3dc13fcead0b43691e9787e704fbfbe61841c"
        BASE_ISO_VOL_ID="SolusLiveGNOME"
        ISO_NAME="VANTYX-SOLUS-47-GNOME-x86_64.iso"
        ;;
    xfce)
        BASE_ISO_URL="https://downloads.getsol.us/isos/2026-04-18/Solus-Xfce-Release-2026-04-18.iso"
        BASE_ISO_NAME="Solus-Xfce-Release-2026-04-18.iso"
        BASE_ISO_SHA256="a3085fa5c0171420e46e1554191fffe66e50dbea70c37e9d6cc4ec79fb557895"
        BASE_ISO_VOL_ID="SolusLiveXfce"
        ISO_NAME="VANTYX-SOLUS-47-x86_64.iso"
        ;;
    *)
        echo "unknown VANTYX_DESKTOP '${VANTYX_DESKTOP}' (valid: gnome, xfce)" >&2
        exit 2
        ;;
esac
BASE_ISO_PATH="${CACHE_DIR}/${BASE_ISO_NAME}"
ISO_PATH="${OUT}/${ISO_NAME}"

# ---------------------------------------------------------------------------
# Colored logging with stage prefixes. Colors follow the sanctioned CLI ANSI
# approximation of the VANTYX palette (DESIGN-SYSTEM.md section 8): cyan for
# info, yellow for warnings, red for errors, bold for section headers.
# Disabled when stdout is not a terminal, when TERM=dumb or when NO_COLOR is
# set (same rules as the design system).
# ---------------------------------------------------------------------------
STAGE="init"

if [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-dumb}" != "dumb" ]]; then
    C_CYAN=$'\033[36m'
    C_YELLOW=$'\033[33m'
    C_RED=$'\033[31m'
    C_BOLD=$'\033[1m'
    C_DIM=$'\033[2m'
    C_RESET=$'\033[0m'
else
    C_CYAN=""
    C_YELLOW=""
    C_RED=""
    C_BOLD=""
    C_DIM=""
    C_RESET=""
fi

# vx_stage <name>: switch the log prefix and print a section banner.
vx_stage() {
    STAGE="$1"
    printf '%s\n' "${C_BOLD}===============================================================================${C_RESET}" >&2
    printf '%s\n' "${C_BOLD}[${STAGE}]${C_RESET}" >&2
    printf '%s\n' "${C_BOLD}===============================================================================${C_RESET}" >&2
}

log()  { printf '%s[%s]%s %s\n' "${C_CYAN}" "${STAGE}" "${C_RESET}" "$*" >&2; }
warn() { printf '%s[%s]%s %sWARN: %s%s\n' "${C_YELLOW}" "${STAGE}" "${C_RESET}" "${C_BOLD}" "$*" "${C_RESET}" >&2; }
err()  { printf '%s[%s]%s %sERROR: %s%s\n' "${C_RED}" "${STAGE}" "${C_RESET}" "${C_BOLD}" "$*" "${C_RESET}" >&2; }

# die(): print, trigger the EXIT trap (unmounts) and exit non-zero.
die() {
    err "$*"
    exit 1
}

# ---------------------------------------------------------------------------
# require_tools <command...>: verify every external tool is on PATH.
# Dies with a single message listing everything missing (plus the in-container
# fix, since the normal entry point is docker-build-iso.sh).
# ---------------------------------------------------------------------------
require_tools() {
    local tool missing=()
    for tool in "$@"; do
        command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
    done
    if (( ${#missing[@]} > 0 )); then
        die "required tools not found: ${missing[*]} -- inside the container they are installed by docker-build-iso.sh (squashfs-tools xorriso rsync curl ca-certificates python3 file util-linux e2fsprogs)"
    fi
}

# ---------------------------------------------------------------------------
# Mount helpers with an EXIT-trap safety net.
#
# Every mount registers its mountpoint on a stack. vx_cleanup() (the EXIT
# trap, also triggered by die()) walks the stack in reverse and unmounts
# everything still mounted: umount -R first, lazy umount as fallback. A
# failing cleanup never masks the original exit status.
#
# m_mount <fstype> <source> <mountpoint> [options]   mount -t fstype -o opts
# m_bind  <source> <mountpoint>                      recursive bind (chroots)
# m_umount <mountpoint>                              explicit unmount + pop
# ---------------------------------------------------------------------------
declare -a VX_MOUNTS=()

vx_cleanup() {
    local i m
    for (( i = ${#VX_MOUNTS[@]} - 1; i >= 0; i-- )); do
        m="${VX_MOUNTS[$i]}"
        if mountpoint -q "$m" 2>/dev/null; then
            if ! umount -R "$m" 2>/dev/null; then
                warn "cleanup: umount -R $m failed, trying lazy umount"
                umount -l "$m" 2>/dev/null || true
            fi
        fi
    done
    VX_MOUNTS=()
    return 0
}
trap vx_cleanup EXIT

m_mount() {
    local fstype="$1" source="$2" mnt="$3" opts="${4:-}"
    mkdir -p "$mnt"
    if [[ -n "$opts" ]]; then
        mount -t "$fstype" -o "$opts" "$source" "$mnt"
    else
        mount -t "$fstype" "$source" "$mnt"
    fi
    VX_MOUNTS+=("$mnt")
}

m_bind() {
    local source="$1" mnt="$2"
    mkdir -p "$mnt"
    mount --rbind "$source" "$mnt"
    # make-rslave stops mount-propagation events from the chroot leaking back
    # into the container; failure is harmless (older util-linux).
    mount --make-rslave "$mnt" 2>/dev/null || true
    VX_MOUNTS+=("$mnt")
}

m_umount() {
    local mnt="$1" i rc=0
    if ! umount -R "$mnt" 2>/dev/null; then
        warn "umount -R $mnt failed, trying lazy umount"
        umount -l "$mnt" 2>/dev/null || rc=1
    fi
    for (( i = ${#VX_MOUNTS[@]} - 1; i >= 0; i-- )); do
        if [[ "${VX_MOUNTS[$i]}" == "$mnt" ]]; then
            unset 'VX_MOUNTS[$i]'
        fi
    done
    # re-pack the array so indexing stays dense after unset
    local tmp=() e
    for e in "${VX_MOUNTS[@]}"; do tmp+=("$e"); done
    VX_MOUNTS=("${tmp[@]+"${tmp[@]}"}")
    return "$rc"
}

# ---------------------------------------------------------------------------
# find_first <dir> <iname-glob>: first match (case-insensitive), maxdepth 3.
# Used to locate artifacts in the extracted base ISO: it is PLAIN ISO9660
# without Rock Ridge (GROUND-TRUTH), so extracted names are uppercase 8.3
# (BOOT/KERNEL., LIVEOS/SQUASHFS.IMG, ISOLINUX/...). Both cases are handled.
# ---------------------------------------------------------------------------
find_first() {
    local dir="$1" pattern="$2"
    find "$dir" -maxdepth 3 -iname "$pattern" -print 2>/dev/null | head -n 1 || true
}

# ---------------------------------------------------------------------------
# find_ovmf_code: print the first available OVMF firmware image, or nothing.
# Ubuntu installs /usr/share/OVMF/OVMF_CODE[_4M].fd; Debian uses
# /usr/share/ovmf/OVMF.fd. OVMF_CODE can override via environment.
# ---------------------------------------------------------------------------
find_ovmf_code() {
    local f
    if [[ -n "${OVMF_CODE:-}" && -f "${OVMF_CODE}" ]]; then
        printf '%s\n' "${OVMF_CODE}"
        return 0
    fi
    for f in \
        /usr/share/OVMF/OVMF_CODE_4M.fd \
        /usr/share/OVMF/OVMF_CODE.fd \
        /usr/share/ovmf/OVMF_CODE_4M.fd \
        /usr/share/ovmf/OVMF_CODE.fd \
        /usr/share/ovmf/OVMF.fd
    do
        if [[ -f "$f" ]]; then
            printf '%s\n' "$f"
            return 0
        fi
    done
    return 0
}

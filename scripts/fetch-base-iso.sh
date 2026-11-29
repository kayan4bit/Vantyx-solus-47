#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 - download (or reuse) the official Solus base ISO.
#
# Usage: scripts/fetch-base-iso.sh   (normally invoked by remaster-iso.sh)
#
# Behavior:
#   1. Look for ${VANTYX_CACHE:-/out}/Solus-Xfce-Release-2026-04-18.iso
#      (the docker wrapper bind-mounts the host output dir there, so the
#      ~3.6 GiB download happens once and is reused on every re-run).
#   2. If present and the pinned SHA-256 matches: done, no network.
#   3. If absent or corrupt: download with curl (-C - resume, --retry for
#      transient failures, -L to follow redirects, -f so an HTTP error is an
#      error), wrapped in an outer retry loop for full-link drops. A corrupt
#      partial file is restarted from byte 0 because a mismatching cached
#      file cannot be resumed meaningfully.
#   4. Verify the pinned SHA-256 (hard gate, dies on mismatch).
#   5. Best-effort, NON-FATAL GPG note: if gpg is installed, try to fetch the
#      official .sha256sum / .sha256sum.sign pair and gpg --verify it. Any
#      failure (gpg missing, files not published, no key in keyring) is a
#      warning only - the pinned SHA-256 above is the actual gate.
#
# All facts (URL, size, hash) are VERIFIED values from GROUND-TRUTH.md.
# =============================================================================
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

STAGE="fetch"

# curl flags (documented):
#   -f, --fail          HTTP >= 400 becomes exit 22 instead of writing an
#                       error page to the output file
#   -L, --location      follow redirects
#   -C, --continue-at - resume at the current end of the output file
#   --retry N           retry transient errors (timeout/5xx) N times,
#                       resuming each time
#   --retry-delay S     wait S seconds between curl-internal retries
#   --connect-timeout S give up connecting after S seconds
download_base_iso() {
    local attempt rc
    for attempt in 1 2 3; do
        log "downloading (attempt ${attempt}/3): ${BASE_ISO_URL}"
        rc=0
        curl -fL --continue-at - \
             --retry 5 --retry-delay 10 \
             --connect-timeout 30 \
             -o "${BASE_ISO_PATH}" \
             "${BASE_ISO_URL}" || rc=$?
        if [[ $rc -eq 0 ]]; then
            return 0
        fi
        warn "curl exited ${rc}; retrying in 15s"
        sleep 15
    done
    die "could not download ${BASE_ISO_URL} after 3 attempts"
}

verify_sha256() {
    local file="$1" sum
    sum="$(sha256sum "$file" | awk '{print $1}')"
    if [[ "$sum" == "${BASE_ISO_SHA256}" ]]; then
        log "SHA-256 OK: ${sum}"
        return 0
    fi
    printf '%s[fetch]%s computed:   %s\n' "${C_RED}" "${C_RESET}" "$sum" >&2
    printf '%s[fetch]%s expected:   %s\n' "${C_RED}" "${C_RESET}" "${BASE_ISO_SHA256}" >&2
    return 1
}

gpg_note() {
    # Best-effort: the pinned SHA-256 above already guarantees integrity.
    # The official GPG signature (Solus signs its release checksum files)
    # adds provenance if gpg and the signing key are available.
    if ! command -v gpg >/dev/null 2>&1; then
        log "GPG note: gpg is not installed - the download is authenticated by the pinned SHA-256 only."
        log "GPG note: to also verify Solus' signature, install gnupg and re-run; this step is optional and never fatal."
        return 0
    fi
    local sig sumfile tmpdir
    tmpdir="$(mktemp -d)"
    sig="${tmpdir}/${BASE_ISO_NAME}.sha256sum.sign"
    sumfile="${tmpdir}/${BASE_ISO_NAME}.sha256sum"
    if ! curl -fsSL --connect-timeout 30 --max-time 120 \
            -o "$sig" "${BASE_ISO_URL}.sha256sum.sign" 2>/dev/null \
       || ! curl -fsSL --connect-timeout 30 --max-time 120 \
            -o "$sumfile" "${BASE_ISO_URL}.sha256sum" 2>/dev/null; then
        log "GPG note: signature/checksum sidecar files not fetchable - skipping GPG verification (non-fatal)."
        rm -rf "$tmpdir"
        return 0
    fi
    if gpg --verify "$sig" "$sumfile" >/dev/null 2>&1; then
        log "GPG note: official .sha256sum.sign verified OK"
    else
        warn "GPG note: gpg --verify failed (likely the Solus signing key is not in the keyring) - continuing; the pinned SHA-256 is the authoritative check"
    fi
    rm -rf "$tmpdir"
}

mkdir -p "${CACHE_DIR}"

if [[ -s "${BASE_ISO_PATH}" ]]; then
    if verify_sha256 "${BASE_ISO_PATH}"; then
        log "cached base ISO verified: ${BASE_ISO_PATH}"
        log "size: $(stat -c '%s' "${BASE_ISO_PATH}") bytes"
        gpg_note
        exit 0
    fi
    warn "cached base ISO failed SHA-256 verification - redownloading from scratch"
    rm -f "${BASE_ISO_PATH}"
fi

download_base_iso

# Hard gate: die on any mismatch.
verify_sha256 "${BASE_ISO_PATH}" \
    || die "SHA-256 mismatch on freshly downloaded ${BASE_ISO_PATH}"

log "base ISO ready: ${BASE_ISO_PATH} ($(numfmt --to=iec "$(stat -c '%s' "${BASE_ISO_PATH}")" 2>/dev/null || echo '?'))"
gpg_note

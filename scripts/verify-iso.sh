#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 - verify a produced VANTYX ISO with xorriso.
#
# Usage: scripts/verify-iso.sh <path-to-iso>
#        (default: ${VANTYX_ISO_OUT:-/out}/VANTYX-SOLUS-47-x86_64.iso)
#
# Checks (each prints PASS/FAIL; any FAIL exits non-zero at the end):
#   1. file exists and has a sane size
#   2. volume id == SolusLiveXfce (OFFICIAL, SAFE_BOOT)            (xorriso -indev -pvd_info)
#   3. BIOS El Torito entry -b isolinux/isolinux.bin
#      + catalog -c isolinux/boot.cat     (xorriso -report_el_torito
#                                           as_mkisofs)
#   4. UEFI El Torito entry -e/--efi-boot efi.img (same report)
#   5. isohybrid MBR present              (-isohybrid-mbr in as_mkisofs or
#                                           isohybrid in -report_system_area)
#   6. file presence                      (xorriso -find)
#        /boot/kernel /boot/initrd.img /efi.img /isolinux/isolinux.bin
#        /isolinux/vantyx-bg.png /LiveOS/squashfs.img
#   7. sane sizes                         (xorriso -find -size tests)
#   8. sha256 file matches the recomputed hash
#   9. squashfs magic "hsqs"              (xorriso -extract_cut + dd)
#
# All xorriso flags used here (-pvd_info, -report_el_torito, -find with
# -type/-size tests, -osirrox/-extract_cut) are verified against the
# xorriso(1) manual.
# =============================================================================
set -euo pipefail

PROG="verify-iso"
ISO_NAME_DEFAULT="VANTYX-SOLUS-47-x86_64.iso"

log()  { printf '[%s] %s\n' "${PROG}" "$*" >&2; }
ok()   { printf ' [PASS] %s\n' "$*"; PASS_COUNT=$((PASS_COUNT + 1)); }
bad()  { printf ' [FAIL] %s\n' "$*"; FAIL_COUNT=$((FAIL_COUNT + 1)); }

ISO="${1:-}"
if [[ -z "${ISO}" ]]; then
    ISO="${VANTYX_ISO_OUT:-/out}/${ISO_NAME_DEFAULT}"
fi

if [[ ! -f "${ISO}" ]]; then
    printf '[%s] FAIL: ISO not found: %s\n' "${PROG}" "${ISO}" >&2
    exit 1
fi

log "verifying: ${ISO}"
log "size: $(stat -c '%s' "${ISO}") bytes ($(numfmt --to=iec "$(stat -c '%s' "${ISO}")" 2>/dev/null || echo '?'))"

PASS_COUNT=0
FAIL_COUNT=0

# ---------------------------------------------------------------------------
# xorriso output capture: runs xorriso with the given arguments, captures
# combined stdout+stderr in XORRISO_OUT and the exit status in XORRISO_RC.
# ---------------------------------------------------------------------------
XORRISO_OUT=""
XORRISO_RC=0
run_xorriso() {
    XORRISO_RC=0
    XORRISO_OUT="$(xorriso "$@" 2>&1)" || XORRISO_RC=$?
}

# dump_xorriso: print the captured output (trimmed) to help diagnose a FAIL.
dump_xorriso() {
    printf '%s\n' "${XORRISO_OUT}" | tail -n 25 | sed 's/^/         | /' >&2
}

# ---------------------------------------------------------------------------
# 1. existence and coarse size (the base ISO is 3.8 GiB; anything under
#    500 MiB cannot contain the kernel + initrd + squashfs).
# ---------------------------------------------------------------------------
size_bytes="$(stat -c '%s' "${ISO}")"
if (( size_bytes > 500 * 1024 * 1024 )); then
    ok "ISO size is sane (${size_bytes} bytes > 500 MiB)"
else
    bad "ISO is suspiciously small (${size_bytes} bytes)"
fi

# ---------------------------------------------------------------------------
# 2. volume id (PVD) - must be the OFFICIAL volume id of the flavor
#    (SAFE_BOOT): the stock cmdline references
#    root=live:CDLABEL=<official id>. The flavor table mirrors common.sh.
# ---------------------------------------------------------------------------
case "${VANTYX_ISO_FLAVOR:-}" in
    xfce) VOL_ID_EXPECT="SolusLiveXfce" ;;
    *)    VOL_ID_EXPECT="SolusLiveGNOME" ;;   # gnome is the primary line
esac
VOL_ID=""
run_xorriso -indev "${ISO}" -pvd_info
if [[ ${XORRISO_RC} -eq 0 ]]; then
    # -pvd_info prints "Volume id    : <id>" (tolerant parse, case-insensitive
    # label match on the "Volume id" line only)
    VOL_ID="$(printf '%s\n' "${XORRISO_OUT}" \
        | sed -n 's/^[Vv]olume [Ii]d[^:]*:[[:space:]]*//p' | head -n 1)"
    if [[ "${VOL_ID}" == "${VOL_ID_EXPECT}" ]]; then
        ok "volume id is ${VOL_ID_EXPECT}"
    else
        bad "volume id is '${VOL_ID:-<not found>}' (expected ${VOL_ID_EXPECT}); pvd_info output follows"
        dump_xorriso
    fi
else
    bad "xorriso cannot read the image as ISO9660 (rc=${XORRISO_RC})"
    dump_xorriso
fi

# ---------------------------------------------------------------------------
# 3+4+5. El Torito catalog and boot images + isohybrid system area.
#    -report_el_torito as_mkisofs prints the xorrisofs option list that
#    would reproduce the found boot equipment.
# ---------------------------------------------------------------------------
run_xorriso -indev "${ISO}" -report_el_torito as_mkisofs
if [[ ${XORRISO_RC} -eq 0 ]]; then
    # regexes tolerate optional single quotes around paths (as_mkisofs
    # quotes pathspecs when needed) and both short/long option spellings
    if printf '%s\n' "${XORRISO_OUT}" \
        | grep -Eq -- "(^|[[:space:]])-(b|eltorito-boot)[[:space:]]+'?isolinux/isolinux\.bin'?"; then
        ok "El Torito BIOS boot image: -b isolinux/isolinux.bin"
    else
        bad "El Torito BIOS boot image (-b isolinux/isolinux.bin) not found in as_mkisofs report"
        dump_xorriso
    fi
    if printf '%s\n' "${XORRISO_OUT}" \
        | grep -Eq -- "(^|[[:space:]])-(c|eltorito-catalog)[[:space:]]+'?isolinux/boot\.cat'?"; then
        ok "El Torito boot catalog: -c isolinux/boot.cat"
    else
        bad "El Torito boot catalog (-c isolinux/boot.cat) not found in as_mkisofs report"
        dump_xorriso
    fi
    if printf '%s\n' "${XORRISO_OUT}" \
        | grep -Eq -- "(^|[[:space:]])-(e|-efi-boot)[[:space:]]+'?efi\.img'?"; then
        ok "El Torito EFI boot image: -e/--efi-boot efi.img"
    else
        bad "El Torito EFI boot image (-e/--efi-boot efi.img) not found in as_mkisofs report"
        dump_xorriso
    fi
    if printf '%s\n' "${XORRISO_OUT}" \
        | grep -Eq -- "(^|[[:space:]])-isohybrid-mbr([[:space:]]|=)"; then
        ok "isohybrid MBR: -isohybrid-mbr in as_mkisofs report"
    else
        # cross-check the system area report (some xorriso versions express
        # the isohybrid MBR differently there)
        run_xorriso -indev "${ISO}" -report_system_area plain
        if printf '%s\n' "${XORRISO_OUT}" | grep -qi "isohybrid"; then
            ok "isohybrid MBR: found via -report_system_area"
        else
            bad "isohybrid MBR not found (neither as_mkisofs nor system area report)"
            dump_xorriso
        fi
    fi
else
    bad "xorriso -report_el_torito as_mkisofs failed (rc=${XORRISO_RC})"
    dump_xorriso
fi

# ---------------------------------------------------------------------------
# 6+7. file presence and size sanity via xorriso -find.
#
# -find <path> [-type f] [-size +N[mkc...]] prints the path of every matching
# object (the default action echoes the full ISO path on its own line, so an
# exact-line match avoids false positives from xorriso's message channel).
# -size relations (manual): "+n" larger than n, "-n" smaller than n; suffix
# m = 1024k, k = 1024, c = single bytes.
# ---------------------------------------------------------------------------
find_test() { # <description> <iso-path> <min-mib|0> <max-mib|0> [max-depth-hint]
    local desc="$1" path="$2" min="$3" max="$4" matched=0
    local args=(-indev "${ISO}" -find "${path}" -type f)
    if (( min > 0 )); then
        args+=(-size "+${min}m")
    fi
    if (( max > 0 )); then
        args+=(-size "-${max}m")
    fi
    run_xorriso "${args[@]}" --
    if [[ ${XORRISO_RC} -eq 0 ]] && printf '%s\n' "${XORRISO_OUT}" | grep -Fxq "${path}"; then
        matched=1
    fi
    if (( matched )); then
        ok "${desc}: ${path}"
    else
        bad "${desc}: ${path} not found or size out of range (min ${min} MiB, max ${max} MiB)"
        dump_xorriso
    fi
}

#             description              ISO path                     min  max (MiB)
find_test    "kernel image"            "/boot/kernel"                  10    0
find_test    "initrd image"            "/boot/initrd.img"             100    0
find_test    "EFI system partition"    "/efi.img"                      200  300
find_test    "ISOLINUX boot image"     "/isolinux/isolinux.bin"         30    0
find_test    "ISOLINUX menu background" "/isolinux/vantyx-bg.png"       1    0
find_test    "live squashfs"           "/LiveOS/squashfs.img"         500    0

# ---------------------------------------------------------------------------
# 8. sha256 file matches the recomputed hash.
# ---------------------------------------------------------------------------
SUM_FILE="${ISO}.sha256"
log "recomputing sha256 (a few seconds for ~3.5 GiB)"
recomputed="$(sha256sum "${ISO}" | awk '{print $1}')"
if [[ -f "${SUM_FILE}" ]]; then
    recorded="$(awk 'NR==1{print $1}' "${SUM_FILE}")"
    recorded_name="$(awk 'NR==1{print $2}' "${SUM_FILE}")"
    if [[ "${recomputed}" == "${recorded}" ]]; then
        ok "sha256 matches ${SUM_FILE}"
    else
        bad "sha256 mismatch: recomputed ${recomputed}, recorded ${recorded}"
    fi
    if [[ "${recorded_name}" == "$(basename "${ISO}")" ]]; then
        ok "sha256 file references $(basename "${ISO}")"
    else
        bad "sha256 file references '${recorded_name}', expected $(basename "${ISO}")"
    fi
else
    bad "sha256 file missing: ${SUM_FILE}"
    log "computed hash for reference: ${recomputed}"
fi

# ---------------------------------------------------------------------------
# 9. squashfs magic: the first 4 bytes of /LiveOS/squashfs.img must be
#    "hsqs" (little-endian squashfs superblock magic). xorriso
#    -extract_cut copies a byte interval of an ISO file to disk, so the
#    3.3 GiB image does not need to be extracted for this check.
# ---------------------------------------------------------------------------
MAGIC_TMP="$(mktemp)"
run_xorriso -osirrox on -indev "${ISO}" -extract_cut /LiveOS/squashfs.img 0 4 "${MAGIC_TMP}"
if [[ ${XORRISO_RC} -eq 0 && -s "${MAGIC_TMP}" ]]; then
    magic="$(dd if="${MAGIC_TMP}" bs=1 count=4 2>/dev/null)"
    if [[ "${magic}" == "hsqs" ]]; then
        ok "squashfs magic is hsqs"
    else
        bad "squashfs magic is '${magic}' (expected hsqs)"
    fi
else
    bad "could not read the first bytes of /LiveOS/squashfs.img via -extract_cut"
    dump_xorriso
fi
rm -f "${MAGIC_TMP}"

# ---------------------------------------------------------------------------
# Summary.
# ---------------------------------------------------------------------------
TOTAL=$((PASS_COUNT + FAIL_COUNT))
printf '\n' >&2
log "result: ${PASS_COUNT}/${TOTAL} checks passed, ${FAIL_COUNT} failed"
if (( FAIL_COUNT > 0 )); then
    log "VERIFICATION FAILED"
    exit 1
fi
log "VERIFICATION PASSED"
exit 0

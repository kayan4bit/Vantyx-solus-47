#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 - host-side build wrapper (written for WSL on Windows).
#
# Usage:
#   ./build-vantyx-solus.sh [srcdir] [outdir]
#
#   srcdir   the extracted VANTYX-SOLUS-47 folder
#            (default: the directory containing this script)
#   outdir   where the ISO and reports land
#            (default: <srcdir>/vantyx-iso-out; the base ISO is cached
#            there too, so re-runs skip the ~3.6 GiB download)
#
# What it does:
#   1. checks that docker (or podman via DOCKER=podman) is available
#   2. runs an ubuntu:24.04 container with:
#        --rm            clean up afterwards
#        -it             interactive output (auto-degrades without a tty)
#        --privileged    REQUIRED: the pipeline loop-mounts the ext4 rootfs
#                        and the FAT16 ESP image (mount/losetup)
#        -v srcdir:/src  the source tree
#        -v outdir:/out  outputs + the base ISO cache
#        --device /dev/kvm (optional, only if /dev/kvm exists: lets the
#                        QEMU smoke tests run with KVM instead of TCG)
#   3. inside the container: bash /src/docker-build-iso.sh
#
# Environment:
#   QEMU_TEST=1     also install qemu + ovmf in the container and run the
#                   boot smoke tests after the build (default 0)
#   DOCKER=podman   use podman instead of docker
#
# Nothing from the previous-generation base is involved: this is a plain Ubuntu container doing
# a squashfs/xorriso remaster of the official Solus ISO.
# =============================================================================
set -euo pipefail

PROG="build-vantyx-solus"
IMAGE="ubuntu:24.04"

log() { printf '[%s] %s\n' "${PROG}" "$*" >&2; }
die() { printf '[%s] ERROR: %s\n' "${PROG}" "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# Paths (resolve to absolute; the docker bind mounts need them).
# ---------------------------------------------------------------------------
SRCDIR="${1:-}"
OUTDIR="${2:-}"

if [[ -z "${SRCDIR}" ]]; then
    SRCDIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
else
    SRCDIR="$(cd "${SRCDIR}" && pwd)"
fi
if [[ -z "${OUTDIR}" ]]; then
    OUTDIR="${SRCDIR}/vantyx-iso-out"
fi
OUTDIR="$(mkdir -p "${OUTDIR}" && cd "${OUTDIR}" && pwd)"

[[ -f "${SRCDIR}/docker-build-iso.sh" ]] \
    || die "${SRCDIR} is not the VANTYX-SOLUS-47 source root (docker-build-iso.sh missing)"

# ---------------------------------------------------------------------------
# Container runtime.
# ---------------------------------------------------------------------------
DOCKER="${DOCKER:-docker}"
if ! command -v "${DOCKER}" >/dev/null 2>&1; then
    if command -v podman >/dev/null 2>&1; then
        log "docker not found, using podman"
        DOCKER="podman"
    else
        die "neither docker nor podman found. Install Docker Desktop (Windows) or docker/podman (Linux)."
    fi
fi

# ---------------------------------------------------------------------------
# Container flags.
# ---------------------------------------------------------------------------
TTY_FLAGS=""
if [[ -t 0 && -t 1 ]]; then
    TTY_FLAGS="-it"
elif [[ -t 1 ]]; then
    TTY_FLAGS="-t"
fi

KVM_FLAGS=()
if [[ -e /dev/kvm ]]; then
    KVM_FLAGS=(--device /dev/kvm)
    log "/dev/kvm detected - passing it to the container (QEMU smoke tests use KVM)"
fi

log "source tree : ${SRCDIR}"
log "output dir  : ${OUTDIR}"
log "image       : ${IMAGE}"
log "QEMU_TEST   : ${QEMU_TEST:-0}"

log "starting the container (the build takes 30-90 minutes on typical hardware)"
"${DOCKER}" run --rm ${TTY_FLAGS} \
    --privileged \
    -v "${SRCDIR}:/src" \
    -v "${OUTDIR}:/out" \
    -e VANTYX_ISO_OUT=/out \
    -e VANTYX_CACHE=/out \
    -e QEMU_TEST="${QEMU_TEST:-0}" \
    "${KVM_FLAGS[@]+"${KVM_FLAGS[@]}"}" \
    "${IMAGE}" \
    bash /src/docker-build-iso.sh

log "build complete"
if [[ "${VANTYX_DESKTOP:-gnome}" == "gnome" ]]; then
    EXPECTED_ISO="VANTYX-SOLUS-47-GNOME-x86_64.iso"
else
    EXPECTED_ISO="VANTYX-SOLUS-47-x86_64.iso"
fi
log "result ISO:    ${OUTDIR}/${EXPECTED_ISO}"
log "checksum:      ${OUTDIR}/${EXPECTED_ISO}.sha256"
log "rootfs report: ${OUTDIR}/rootfs-report.txt"
if [[ "${VANTYX_DESKTOP:-gnome}" == "gnome" ]]; then
    BASE_CACHE="Solus-GNOME-Release-2026-04-18.iso"
else
    BASE_CACHE="Solus-Xfce-Release-2026-04-18.iso"
fi
log "base ISO cache (reused on re-runs): ${OUTDIR}/${BASE_CACHE}"
log ""
log "write to USB (WSL, adjust sdX!):"
log "  dd if=${OUTDIR}/VANTYX-SOLUS-47-x86_64.iso of=/dev/sdX bs=4M status=progress oflag=direct"

#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 - in-container build entry point.
#
# This script runs INSIDE the ubuntu:24.04 container started by
# build-vantyx-solus.sh (the host wrapper). Layout inside the container:
#   /src   the VANTYX-SOLUS-47 source tree (bind-mounted from the host)
#   /out   the output directory (bind-mounted; base ISO cache + results)
#
# It installs the (few, previous-generation-free) build tools, then runs the remaster
# pipeline: pure xorriso + squashfs-tools + rsync + loop mounts.
#
# QEMU_TEST=1 additionally installs qemu-system-x86 and ovmf so the
# pipeline can run the boot smoke tests at the end of the build.
# =============================================================================
set -euo pipefail

SRC="/src"
OUT="/out"
STAGE="docker"

log() { printf '[%s] %s\n' "${STAGE}" "$*" >&2; }
die() { printf '[%s] ERROR: %s\n' "${STAGE}" "$*" >&2; exit 1; }

# The pipeline needs root for loop mounts. Docker containers run as root by
# default; if someone execs this script with -u, fail with a clear message
# instead of failing deep inside a mount call.
if [[ ${EUID} -ne 0 ]]; then
    die "must run as root inside the container (loop mounts are required); start the container without -u (docker default is root)"
fi

[[ -f "${SRC}/scripts/remaster-iso.sh" ]] \
    || die "${SRC} does not look like the VANTYX-SOLUS-47 source tree (scripts/remaster-iso.sh missing)"

mkdir -p "${OUT}"
export VANTYX_ISO_OUT="${VANTYX_ISO_OUT:-${OUT}}"
export VANTYX_CACHE="${VANTYX_CACHE:-${OUT}}"

log "container toolchain install (ubuntu:24.04 packages)"
export DEBIAN_FRONTEND=noninteractive
apt-get update
# Tool roles:
#   squashfs-tools   unsquashfs + mksquashfs (the LiveOS image)
#   xorriso          ISO9660 extraction + El Torito/isohybrid rebuild
#   rsync            overlay application into the ext4
#   curl, ca-certificates  base ISO download (TLS)
#   python3          assets/generate.py (stdlib only)
#   file             ext4 image identification
#   util-linux       mount/losetup/mountpoint (loop mounts)
#   e2fsprogs        e2fsck + resize2fs (ext4 offline grow)
# coreutils (truncate, sha256sum, dd, stat) is part of the base image.
apt-get install -y --no-install-recommends \
    squashfs-tools \
    xorriso \
    rsync \
    curl \
    ca-certificates \
    python3 \
    file \
    util-linux \
    e2fsprogs

if [[ "${QEMU_TEST:-0}" == "1" ]]; then
    log "QEMU_TEST=1: installing qemu-system-x86 + ovmf for the boot smoke tests"
    apt-get install -y --no-install-recommends \
        qemu-system-x86 \
        ovmf
else
    log "QEMU_TEST=0 (default): smoke tests will be skipped unless qemu is already present"
fi

log "starting the remaster pipeline"
bash "${SRC}/scripts/remaster-iso.sh"

log "build finished; output directory:"
ls -lh "${OUT}"

log "next steps:"
log "  1. write the ISO to a USB stick from the host, e.g."
log "       dd if=${OUT}/VANTYX-SOLUS-47-x86_64.iso of=/dev/sdX bs=4M status=progress oflag=direct"
log "  2. boot it: BIOS shows the ISOLINUX menu, UEFI shows systemd-boot;"
log "     either way the live session autologins as user 'live' into Xfce."
log "  3. re-run the smoke tests any time:"
log "       make test-qemu-legacy / make test-qemu-uefi (host qemu) or QEMU_TEST=1 wrapper"

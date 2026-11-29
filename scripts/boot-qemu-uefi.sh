#!/usr/bin/env bash
# =============================================================================
# VANTYX LINUX 47 (Solus Edition) - UEFI boot smoke test.
#
# Usage:
#   scripts/boot-qemu-uefi.sh <iso> [timeout_sec=300]
#
# Environment:
#   VANTYX_QEMU_TIMEOUT   overall timeout in seconds      (default 300)
#   VANTYX_QEMU_RAM       guest RAM in MiB                (default 4096)
#   VANTYX_QEMU_SMP       guest vCPUs                     (default 2)
#   VANTYX_QEMU_MACHINE   QEMU machine type               (default q35)
#   VANTYX_QEMU_CPU       CPU model                       (default max)
#   VANTYX_TEST_LOGDIR    where logs are written
#                         (default /var/tmp/vantyx-qemu-logs)
#   OVMF_CODE / OVMF_VARS explicit firmware paths (skip auto-detection)
#
# The test has two phases, both under the real QEMU x86 emulation:
#
# PHASE 1 - firmware boot (proves the UEFI El Torito chain):
#   OVMF firmware -> El Torito EFI entry -> efi.img (FAT16 ESP) ->
#   systemd-boot (our loader.conf + vantyx-live entry) -> kernel + initrd
#   -> dracut dmsquash-live -> overlayfs root -> systemd.
#   The VM runs with -display none, -serial file:log, -no-reboot and no
#   disk/network. PASS = the guest survives the soak timeout and powers off
#   within 180 s after an ACPI power button press sent through the QEMU
#   monitor FIFO (a guest that reached systemd/logind handles the button;
#   a guest stuck in firmware, a boot menu or a kernel hang does not).
#
# PHASE 2 - serial console validation (proves the live root works):
#   The shipped boot entries have no console= parameter, so kernel logs
#   route to tty0 and a serial capture would be empty. This phase boots the
#   SAME kernel + initrd extracted from the ISO with the SAME live cmdline
#   (quiet/splash dropped so messages are not suppressed, plus
#   console=ttyS0,115200 as the only change) directly via -kernel/-initrd
#   with the ISO attached as -cdrom. dracut still resolves
#   root=live:CDLABEL=<OFFICIAL_FLAVOR_VOL_ID> against OUR rebuilt squashfs.
#   PASS = the serial log shows the kernel command line containing
#   root=live:CDLABEL=<OFFICIAL_FLAVOR_VOL_ID>, systemd reaching the graphical or
#   multi-user target ("Reached target ..."), and no kernel panic.
#
# WHAT THIS DOES NOT PROVE: pixel output of OVMF/systemd-boot/plymouth/LightDM
# (-display none); USB-stick boot (El Torito + GPT only in this phase).
#
# Requirements: qemu-system-x86_64 + OVMF firmware (Ubuntu: ovmf package;
# in the container install with QEMU_TEST=1). Exit status 0 PASS, 1 FAIL.
# =============================================================================
set -euo pipefail

PROG="boot-qemu-uefi"

log()  { printf '[%s] %s\n' "${PROG}" "$*" >&2; }
warn() { printf '[%s] WARN: %s\n' "${PROG}" "$*" >&2; }
die()  { printf '[%s] FAIL: %s\n' "${PROG}" "$*" >&2; exit 1; }

usage() {
    cat <<EOF
Usage: ${0} <iso> [timeout_sec=300]

Boots the VANTYX live ISO under QEMU with UEFI (OVMF) firmware and runs a
two-phase smoke test: (1) firmware boot chain with ACPI poweroff, (2) direct
kernel boot with serial console validation of the live root. See the header
of this script for the exact, honest success criteria.

Environment: VANTYX_QEMU_TIMEOUT, VANTYX_QEMU_RAM, VANTYX_QEMU_SMP,
VANTYX_QEMU_MACHINE, VANTYX_QEMU_CPU, VANTYX_TEST_LOGDIR, OVMF_CODE, OVMF_VARS.
EOF
}

# ---------------------------------------------------------------------------
# Arguments.
# ---------------------------------------------------------------------------
ISO="${1:-}"
TIMEOUT_S="${2:-${VANTYX_QEMU_TIMEOUT:-300}}"

[[ -n "${ISO}" ]] || { usage >&2; exit 1; }
if [[ "${ISO}" == "-h" || "${ISO}" == "--help" ]]; then
    usage
    exit 0
fi
[[ -f "${ISO}" && -s "${ISO}" ]] || die "ISO not found or empty: ${ISO}"
case "${TIMEOUT_S}" in
    ''|*[!0-9]*) die "timeout must be a positive integer, got: ${TIMEOUT_S}" ;;
esac
(( TIMEOUT_S > 0 )) || die "timeout must be > 0"

# ---------------------------------------------------------------------------
# Tooling: QEMU + OVMF.
# ---------------------------------------------------------------------------
command -v qemu-system-x86_64 >/dev/null 2>&1 \
    || die "qemu-system-x86_64 not found (Ubuntu container: run the docker wrapper with QEMU_TEST=1, or install qemu-system-x86 + ovmf with your host package manager)"

OVMF_CODE="${OVMF_CODE:-}"
if [[ -z "${OVMF_CODE}" ]]; then
    for f in \
        /usr/share/OVMF/OVMF_CODE_4M.fd \
        /usr/share/OVMF/OVMF_CODE.fd \
        /usr/share/ovmf/OVMF_CODE_4M.fd \
        /usr/share/ovmf/OVMF_CODE.fd \
        /usr/share/ovmf/OVMF.fd
    do
        if [[ -f "${f}" ]]; then
            OVMF_CODE="${f}"
            break
        fi
    done
fi
[[ -n "${OVMF_CODE}" && -f "${OVMF_CODE}" ]] \
    || die "OVMF firmware not found (looked under /usr/share/OVMF and /usr/share/ovmf; install the ovmf firmware package with your host package manager, or set OVMF_CODE/OVMF_VARS)"

OVMF_VARS="${OVMF_VARS:-}"
if [[ -z "${OVMF_VARS}" ]]; then
    for f in \
        "$(dirname "${OVMF_CODE}")/OVMF_VARS_4M.fd" \
        "$(dirname "${OVMF_CODE}")/OVMF_VARS.fd" \
        /usr/share/OVMF/OVMF_VARS_4M.fd \
        /usr/share/OVMF/OVMF_VARS.fd
    do
        if [[ -f "${f}" ]]; then
            OVMF_VARS="${f}"
            break
        fi
    done
fi
[[ -n "${OVMF_VARS}" && -f "${OVMF_VARS}" ]] \
    || die "OVMF vars file not found (expected OVMF_VARS[_4M].fd next to ${OVMF_CODE}; set OVMF_VARS)"

ACCEL="tcg"
if [[ -w /dev/kvm ]]; then
    ACCEL="kvm"
    log "acceleration: KVM (/dev/kvm writable)"
else
    warn "/dev/kvm not available - using TCG emulation; boot is SLOW, consider VANTYX_QEMU_TIMEOUT=1200"
fi

# ---------------------------------------------------------------------------
# Workspace.
# ---------------------------------------------------------------------------
LOGDIR="${VANTYX_TEST_LOGDIR:-/var/tmp/vantyx-qemu-logs}"
mkdir -p "${LOGDIR}"
SERIAL_A="${LOGDIR}/serial-uefi-firmware.log"
SERIAL_B="${LOGDIR}/serial-uefi-directkernel.log"
QEMU_LOG="${LOGDIR}/qemu-uefi.log"

RAM="${VANTYX_QEMU_RAM:-4096}"
SMP="${VANTYX_QEMU_SMP:-2}"
MACHINE="${VANTYX_QEMU_MACHINE:-q35}"
CPU="${VANTYX_QEMU_CPU:-max}"

RUN_DIR="$(mktemp -d /tmp/vantyx-boot-uefi.XXXXXX)"
# QEMU's pipe: chardev opens PATH.in (input) and PATH.out (output); both
# FIFOs must exist before QEMU starts (QEMU opens them O_RDWR, never blocks).
MON_PIPE="${RUN_DIR}/mon"
mkfifo "${MON_PIPE}.in" "${MON_PIPE}.out"

VARS_COPY="${RUN_DIR}/OVMF_VARS.fd"
cp -f "${OVMF_VARS}" "${VARS_COPY}"

QEMU_PID=""

cleanup() {
    if [[ -n "${QEMU_PID}" ]]; then
        kill "${QEMU_PID}" 2>/dev/null || true
        local i
        for i in 1 2 3 4 5; do
            kill -0 "${QEMU_PID}" 2>/dev/null || break
            sleep 1
        done
        kill -9 "${QEMU_PID}" 2>/dev/null || true
        wait "${QEMU_PID}" 2>/dev/null || true
        QEMU_PID=""
    fi
    rm -rf "${RUN_DIR}"
}
trap cleanup EXIT

qemu_alive() { kill -0 "${QEMU_PID}" 2>/dev/null; }

dump_serial_tail() { # <log> <lines>
    local n="${2:-40}"
    printf '[%s] --- last %s lines of %s ---\n' "${PROG}" "${n}" "$1" >&2
    if [[ -s "$1" ]]; then
        tail -n "${n}" "$1" >&2 || true
    else
        printf '[%s] (serial log is empty)\n' "${PROG}" >&2
    fi
}

# send_monitor <command>: guarded write into the monitor FIFO (blocks if
# QEMU died between the liveness check and the write, hence the timeout).
send_monitor() {
    timeout 10 bash -c 'printf "%s\n" "$1" > "$2"' _ "$1" "${MON_PIPE}.in"
}

wait_qemu_exit() { # <max_seconds> -> 0 if QEMU exited (any rc), 1 on timeout
    local deadline=$(( SECONDS + $1 ))
    while :; do
        qemu_alive || return 0
        (( SECONDS < deadline )) || return 1
        sleep 2
    done
}

# ---------------------------------------------------------------------------
# PHASE 1: firmware boot chain (OVMF -> systemd-boot -> kernel -> live root).
# ---------------------------------------------------------------------------
vx_start_qemu() { # <serial-log> [extra qemu args...]
    local serial_log="$1"; shift
    rm -f "${serial_log}"
    qemu-system-x86_64 \
        -name vantyx-boot-uefi \
        -machine "${MACHINE}" \
        -cpu "${CPU}" \
        -accel "${ACCEL}" \
        -m "${RAM}" \
        -smp "${SMP}" \
        -drive if=pflash,format=raw,readonly=on,file="${OVMF_CODE}" \
        -drive if=pflash,format=raw,file="${VARS_COPY}" \
        -cdrom "${ISO}" \
        -display none \
        -serial "file:${serial_log}" \
        -monitor "pipe:${MON_PIPE}" \
        -no-reboot \
        -nic none \
        "$@" >"${QEMU_LOG}" 2>&1 &
    QEMU_PID=$!
}

log "ISO:      ${ISO}"
log "firmware: ${OVMF_CODE}"
log "RAM:      ${RAM} MiB  vCPUs: ${SMP}  machine: ${MACHINE}  cpu: ${CPU}  accel: ${ACCEL}"
log "timeout:  ${TIMEOUT_S}s soak, then ACPI powerdown, 180s to exit"
log "logs:     ${LOGDIR}"

vx_start_qemu "${SERIAL_A}"

DEADLINE=$(( SECONDS + TIMEOUT_S ))
while :; do
    if ! qemu_alive; then
        break
    fi
    if grep -q 'Kernel panic' "${SERIAL_A}" 2>/dev/null; then
        dump_serial_tail "${SERIAL_A}" 40
        die "kernel panic detected on the serial console during the firmware soak"
    fi
    (( SECONDS < DEADLINE )) || break
    sleep 5
done

if ! qemu_alive; then
    QEMU_RC=0
    wait "${QEMU_PID}" 2>/dev/null || QEMU_RC=$?
    QEMU_PID=""
    dump_serial_tail "${SERIAL_A}" 40
    die "QEMU exited EARLY during the ${TIMEOUT_S}s soak (rc=${QEMU_RC}) - with -no-reboot an early exit means the guest crashed, triple-faulted or requested a reboot. The UEFI boot chain is broken."
fi
log "phase 1: survived the ${TIMEOUT_S}s firmware soak"

log "phase 1: sending ACPI power button (monitor: system_powerdown)"
if ! send_monitor "system_powerdown"; then
    dump_serial_tail "${SERIAL_A}" 40
    die "could not send system_powerdown to the QEMU monitor (QEMU died or the pipe stalled)"
fi

if ! wait_qemu_exit 180; then
    dump_serial_tail "${SERIAL_A}" 40
    die "guest did NOT power off within 180s of the ACPI power button - OVMF/systemd-boot/kernel/systemd did not initialize far enough to handle the power button"
fi
QEMU_RC=0
wait "${QEMU_PID}" 2>/dev/null || QEMU_RC=$?
QEMU_PID=""
if [[ "${QEMU_RC}" -ne 0 ]]; then
    dump_serial_tail "${SERIAL_A}" 40
    die "QEMU exited after the ACPI shutdown with rc=${QEMU_RC} (expected 0)"
fi
log "phase 1 PASS: UEFI boot chain reached a poweroff-capable state"
log "phase 1 does NOT prove pixel output - see the script header"

# ---------------------------------------------------------------------------
# PHASE 2: direct kernel boot with serial validation of the live root.
#
# The kernel/initrd are extracted from the produced ISO (xorriso -cpx), then
# booted with the live entry's cmdline, minus "quiet splash" (so nothing is
# suppressed) plus console=ttyS0,115200 (so the serial log gets the output).
# The ISO stays attached as -cdrom: dracut resolves root=live:CDLABEL=
# SolusLiveXfce against the rebuilt squashfs exactly as at a real boot.
# ---------------------------------------------------------------------------
KB_DIR="${RUN_DIR}/kb"
log "phase 2: extracting /boot/kernel and /boot/initrd.img from the ISO"
xorriso -osirrox on -indev "${ISO}" -cpx /boot/kernel /boot/initrd.img "${KB_DIR}" \
    >/dev/null 2>&1 || true
[[ -f "${KB_DIR}/kernel" && -f "${KB_DIR}/initrd.img" ]] \
    || die "could not extract /boot/kernel and /boot/initrd.img from ${ISO}"

VANTYX_QEMU_CDLABEL="${VANTYX_QEMU_CDLABEL:-SolusLiveGNOME}"
KERNEL_CMDLINE="root=live:CDLABEL=${VANTYX_QEMU_CDLABEL} ro rd.luks=0 rd.md=0 rd.live.overlay.overlayfs=1 console=ttyS0,115200"
log "phase 2: booting with test cmdline: ${KERNEL_CMDLINE}"
log "phase 2: (shipped entries differ only by quiet/splash and no console=; the live root resolution is identical)"

rm -f "${SERIAL_B}"
qemu-system-x86_64 \
    -name vantyx-boot-uefi-kernel \
    -machine "${MACHINE}" \
    -cpu "${CPU}" \
    -accel "${ACCEL}" \
    -m "${RAM}" \
    -smp "${SMP}" \
    -kernel "${KB_DIR}/kernel" \
    -initrd "${KB_DIR}/initrd.img" \
    -append "${KERNEL_CMDLINE}" \
    -cdrom "${ISO}" \
    -display none \
    -serial "file:${SERIAL_B}" \
    -monitor "pipe:${MON_PIPE}" \
    -no-reboot \
    -nic none \
    >"${QEMU_LOG}" 2>&1 &
QEMU_PID=$!

phase2_pass() {
    grep -q "root=live:CDLABEL=${VANTYX_QEMU_CDLABEL}" "${SERIAL_B}" 2>/dev/null \
        && grep -Eqi 'Reached target .*(graphical|multi-user)' "${SERIAL_B}" 2>/dev/null
}

DEADLINE=$(( SECONDS + TIMEOUT_S ))
PHASE2_RESULT="timeout"
while :; do
    if grep -q 'Kernel panic' "${SERIAL_B}" 2>/dev/null; then
        PHASE2_RESULT="panic"
        break
    fi
    if phase2_pass; then
        PHASE2_RESULT="pass"
        break
    fi
    if ! qemu_alive; then
        PHASE2_RESULT="early-exit"
        break
    fi
    (( SECONDS < DEADLINE )) || break
    sleep 5
done

case "${PHASE2_RESULT}" in
    pass)
        log "phase 2: cmdline + reached-target confirmed on the serial console"
        # graceful shutdown; the guest already proved systemd is up
        send_monitor "system_powerdown" || true
        if ! wait_qemu_exit 90; then
            warn "guest did not power off after phase 2 PASS - killing the VM (test already passed)"
            kill "${QEMU_PID}" 2>/dev/null || true
            wait "${QEMU_PID}" 2>/dev/null || true
            QEMU_PID=""
        else
            wait "${QEMU_PID}" 2>/dev/null || true
            QEMU_PID=""
        fi
        ;;
    panic)
        dump_serial_tail "${SERIAL_B}" 40
        die "kernel panic during the live boot (serial log: ${SERIAL_B})"
        ;;
    early-exit)
        dump_serial_tail "${SERIAL_B}" 40
        die "QEMU exited before reaching a boot target (rc captured in ${QEMU_LOG})"
        ;;
    timeout)
        dump_serial_tail "${SERIAL_B}" 40
        die "timed out after ${TIMEOUT_S}s waiting for 'Reached target graphical/multi-user' on the serial console (TCG is slow - retry with VANTYX_QEMU_TIMEOUT=1200)"
        ;;
esac

log "PASS: UEFI smoke test"
log "  phase 1: firmware chain boots and powers off on ACPI (El Torito EFI entry works)"
log "  phase 2: live root mounted from ${ISO}, systemd reached the default target"
log "serial logs: ${SERIAL_A} + ${SERIAL_B}"
exit 0

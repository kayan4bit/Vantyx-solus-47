#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 engine - detection library.
#
# All facts are probed (never assumed) and exported as VANTYX_* variables
# in the caller's environment.  vx_detect_facts writes a human-readable
# block to stderr and a machine-readable block to $1 (report file).
# =============================================================================
# shellcheck shell=bash

vx_detect_facts() { # [report-file]
    local report="${1:-}"
    _vx_report() {
        [[ -n "${report}" ]] && printf '%s\n' "$*" >>"${report}"
        return 0
    }

    local os_release="${ROOT}/usr/lib/os-release"
    [[ -f "${os_release}" ]] || os_release="${ROOT}/etc/os-release"

    local -A fact=()
    if [[ -f "${os_release}" ]]; then
        # shellcheck disable=SC1090
        eval "$(grep -E '^(ID|ID_LIKE|NAME|VERSION|PRETTY_NAME)=' \
            "${os_release}" | sed 's/^/fact_/')" 2>/dev/null || true
    fi

    # 1. OS + base identity -------------------------------------------------
    VANTYX_BASE_ID="${fact_ID:-unknown}"
    VANTYX_BASE_LIKE="${fact_ID_LIKE:-}"
    VANTYX_BASE_PRETTY="${fact_PRETTY_NAME:-unknown}"
    VANTYX_BASE_VERSION="${fact_VERSION:-unknown}"

    local compatible=0
    if [[ "${VANTYX_BASE_ID}" == "solus" \
            || "${VANTYX_BASE_LIKE}" == *solus* ]]; then
        compatible=1
    fi
    VANTYX_COMPATIBLE="${compatible}"

    # 2. architecture --------------------------------------------------------
    VANTYX_ARCH="$(uname -m 2>/dev/null || echo unknown)"

    # 3. Xfce ----------------------------------------------------------------
    local xfce=0
    [[ -d "${ROOT}/usr/share/xfce4" ]] && xfce=1
    [[ -x "${ROOT}/usr/bin/xfce4-session" ]] && xfce=$((xfce + 1))
    VANTYX_XFCE="${xfce}"    # 0 none, 1 partial, 2 present

    # 3b. GNOME ---------------------------------------------------------------
    local gnome=0
    [[ -d "${ROOT}/usr/share/gnome-shell" ]] && gnome=1
    [[ -x "${ROOT}/usr/bin/gnome-shell" ]] && gnome=$((gnome + 1))
    VANTYX_GNOME="${gnome}"   # 0 none, 1 partial, 2 present

    # 4. display manager (gdm first: the GNOME flavor's primary DM, then
    #    lightdm for the Xfce flavor; sddm as a legacy fallback) -------------
    VANTYX_DM="none"
    [[ -x "${ROOT}/usr/bin/gdm" || -x "${ROOT}/usr/sbin/gdm" ]] \
        && VANTYX_DM="gdm"
    if [[ "${VANTYX_DM}" == "none" ]]; then
        [[ -x "${ROOT}/usr/sbin/lightdm" || -x "${ROOT}/usr/bin/lightdm" ]] \
            && VANTYX_DM="lightdm"
    fi
    if [[ "${VANTYX_DM}" == "none" ]]; then
        [[ -x "${ROOT}/usr/sbin/sddm" || -x "${ROOT}/usr/bin/sddm" ]] \
            && VANTYX_DM="sddm"
    fi
    # the ACTIVE display manager is whoever display-manager.service points
    # at (a box with both gdm and lightdm installed reports the one that
    # will actually own the next boot)
    VANTYX_DM_ACTIVE="${VANTYX_DM}"
    local dm_link=""
    [[ -L "${ROOT}/etc/systemd/system/display-manager.service" ]] \
        && dm_link="$(readlink "${ROOT}/etc/systemd/system/display-manager.service")"
    case "${dm_link}" in
        *gdm*) VANTYX_DM_ACTIVE="gdm" ;;
        *lightdm*) VANTYX_DM_ACTIVE="lightdm" ;;
        *sddm*) VANTYX_DM_ACTIVE="sddm" ;;
    esac
    VANTYX_GREETER="none"
    [[ "${VANTYX_DM_ACTIVE}" == "gdm" ]] && VANTYX_GREETER="gdm"
    [[ -f "${ROOT}/usr/share/xgreeters/slick-greeter.desktop" ]] \
        && VANTYX_GREETER="slick"
    [[ -f "${ROOT}/usr/share/xgreeters/lightdm-gtk-greeter.desktop" ]] \
        && VANTYX_GREETER="lightdm-gtk"

    # 5. plymouth --------------------------------------------------------------
    VANTYX_PLYMOUTH="no"
    [[ -x "${ROOT}/usr/sbin/plymouthd" || -x "${ROOT}/usr/bin/plymouthd" ]] \
        && VANTYX_PLYMOUTH="yes"
    VANTYX_PLYMOUTH_SCRIPT="no"
    local so
    for so in "${ROOT}"/usr/lib64/plymouth/script.so \
              "${ROOT}"/usr/lib/plymouth/script.so \
              "${ROOT}"/usr/lib/x86_64-linux-gnu/plymouth/script.so; do
        [[ -f "${so}" ]] && VANTYX_PLYMOUTH_SCRIPT="yes"
    done

    # 6. grub ------------------------------------------------------------------
    VANTYX_GRUB_DIR=""
    local gd
    for gd in "${ROOT}/boot/grub2" "${ROOT}/boot/grub"; do
        if [[ -d "${gd}" ]]; then
            VANTYX_GRUB_DIR="${gd}"
            break
        fi
    done
    VANTYX_GRUB_DEFAULT=""
    [[ -f "${ROOT}/etc/default/grub" ]] && VANTYX_GRUB_DEFAULT="present"
    VANTYX_GRUB_MKCONFIG=""
    for cmd in grub2-mkconfig grub-mkconfig; do
        if vx_have "${cmd}"; then VANTYX_GRUB_MKCONFIG="${cmd}"; break; fi
    done

    # 7. python3 (asset generation; eopkg itself is python - always there
    #    on a healthy Solus) -----------------------------------------------------
    VANTYX_PYTHON="no"
    vx_have python3 && VANTYX_PYTHON="yes"

    # 8. eopkg presence (package manager must stay) ------------------------------
    VANTYX_EOPKG="no"
    [[ -x "${ROOT}/usr/bin/eopkg" ]] && VANTYX_EOPKG="yes"

    # ---- emit -----------------------------------------------------------------
    local line
    for line in \
        "base-id=${VANTYX_BASE_ID}" \
        "base-like=${VANTYX_BASE_LIKE}" \
        "base-pretty=${VANTYX_BASE_PRETTY}" \
        "base-version=${VANTYX_BASE_VERSION}" \
        "compatible=${VANTYX_COMPATIBLE}" \
        "arch=${VANTYX_ARCH}" \
        "xfce=${VANTYX_XFCE}" \
        "gnome=${VANTYX_GNOME}" \
        "display-manager=${VANTYX_DM}" \
        "display-manager-active=${VANTYX_DM_ACTIVE}" \
        "greeter=${VANTYX_GREETER}" \
        "plymouth=${VANTYX_PLYMOUTH}" \
        "plymouth-script-plugin=${VANTYX_PLYMOUTH_SCRIPT}" \
        "grub-dir=${VANTYX_GRUB_DIR:-none}" \
        "grub-default=${VANTYX_GRUB_DEFAULT:-none}" \
        "grub-mkconfig=${VANTYX_GRUB_MKCONFIG:-none}" \
        "python3=${VANTYX_PYTHON}" \
        "eopkg=${VANTYX_EOPKG}"; do
        _vx_report "detect ${line}"
    done
    export VANTYX_BASE_ID VANTYX_BASE_LIKE VANTYX_BASE_PRETTY \
        VANTYX_BASE_VERSION VANTYX_COMPATIBLE VANTYX_ARCH VANTYX_XFCE \
        VANTYX_GNOME \
        VANTYX_DM VANTYX_DM_ACTIVE VANTYX_GREETER VANTYX_PLYMOUTH VANTYX_PLYMOUTH_SCRIPT \
        VANTYX_GRUB_DIR VANTYX_GRUB_DEFAULT VANTYX_GRUB_MKCONFIG \
        VANTYX_PYTHON VANTYX_EOPKG
}

vx_detect_assert_compatible() {
    if [[ "${VANTYX_COMPATIBLE}" != "1" ]]; then
        err "the target is not Solus (detected: ${VANTYX_BASE_PRETTY})"
        err "VANTYX LINUX 47 transforms Solus 4.9 (Xfce -> GNOME, or Xfce)."
        return 2
    fi
    return 0
}

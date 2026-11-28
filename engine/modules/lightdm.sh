#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 engine - module "lightdm".
#
# The login screen: both known Solus greeters are configured defensively
# (only the one actually installed is used by lightdm; configuring the
# absent one is inert).  lightdm.conf itself (session/autologin) is
# owned by the distro branding packages and is deliberately NOT touched.
# =============================================================================
# shellcheck shell=bash

VX_MODULE_LIGHTDM_DESC="login screen: greeter theme, wallpaper, fonts"

vx_mod_lightdm_apply() {
    step "configuring the login screen (lightdm greeters)"

    if [[ "${VANTYX_DM}" != "lightdm" ]]; then
        warn "lightdm not detected - the greeter configs are installed but"
        warn "only take effect when lightdm is the display manager"
    fi
    case "${VANTYX_GREETER}" in
        slick) ok "detected greeter: slick-greeter" ;;
        lightdm-gtk) ok "detected greeter: lightdm-gtk-greeter" ;;
        none) warn "no known greeter installed; both configs are staged" ;;
    esac

    # the wallpaper must exist for the greeter background
    if [[ ! -s "${ROOT}/usr/share/backgrounds/vantyx/abyss-2560x1440.png" ]]; then
        err "lightdm: wallpaper missing - run the assets module first"
        return 3
    fi

    vx_ensure_dir "${ROOT}/etc/lightdm"
    if [[ -f "${ROOT}/etc/lightdm/slick-greeter.conf" ]]; then
        vx_install_file "${KIT_DIR}/overlay/etc/lightdm/slick-greeter.conf" \
            "${ROOT}/etc/lightdm/slick-greeter.conf" 0644 lightdm
    else
        # still stage it: slick-greeter reads /etc/lightdm/slick-greeter.conf
        # only when present, and a future install picks it up
        vx_install_file "${KIT_DIR}/overlay/etc/lightdm/slick-greeter.conf" \
            "${ROOT}/etc/lightdm/slick-greeter.conf" 0644 lightdm
    fi
    if [[ -f "${ROOT}/etc/lightdm/lightdm-gtk-greeter.conf" ]]; then
        vx_install_file "${KIT_DIR}/overlay/etc/lightdm/lightdm-gtk-greeter.conf" \
            "${ROOT}/etc/lightdm/lightdm-gtk-greeter.conf" 0644 lightdm
    else
        vx_install_file "${KIT_DIR}/overlay/etc/lightdm/lightdm-gtk-greeter.conf" \
            "${ROOT}/etc/lightdm/lightdm-gtk-greeter.conf" 0644 lightdm
    fi

    if [[ "${LIVE_MODE}" == "0" ]] && vx_have systemctl; then
        # greeters re-read their config at next greeter start; no restart
        # is required, and we never restart lightdm (would kill sessions)
        log "greeter configuration is picked up at the next login screen"
    fi
    ok "login screen configured"
    return 0
}

vx_mod_lightdm_validate() {
    local problems=0
    local f
    for f in slick-greeter.conf lightdm-gtk-greeter.conf; do
        local conf="${ROOT}/etc/lightdm/${f}"
        if [[ ! -s "${conf}" ]]; then
            err "lightdm: ${conf} missing"
            problems=$((problems + 1))
            continue
        fi
        grep -q 'theme-name = Vantyx-Glass\|theme-name=Vantyx-Glass' "${conf}" \
            || { err "lightdm: ${f} does not use the Vantyx-Glass theme"; problems=$((problems+1)); }
        grep -q 'background = /usr/share/backgrounds/vantyx/abyss-2560x1440.png' \
            "${conf}" 2>/dev/null \
            || { err "lightdm: ${f} background wrong"; problems=$((problems+1)); }
    done
    # never touch lightdm.conf / autologin
    if [[ -f "${MANIFEST}" ]] && grep -qE \
        "^${ROOT}/etc/lightdm/lightdm\.conf(\.d/|$)" "${MANIFEST}" 2>/dev/null; then
        err "lightdm: kit modified lightdm.conf (forbidden)"
        problems=$((problems + 1))
    fi
    return "${problems}"
}

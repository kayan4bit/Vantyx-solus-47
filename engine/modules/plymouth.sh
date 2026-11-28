#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 engine - module "plymouth".
#
# The VANTYX boot splash (dot-matrix wordmark + 5 electric progress dots).
# Solus runs plymouth stateless: the daemon reads
# /usr/lib/plymouth/plymouthd.defaults and an optional /etc/plymouth/
# plymouthd.conf override.  We write BOTH (the /etc copy is the supported
# override on every plymouth build; the defaults copy keeps the stateless
# Solus boot chain on our theme even when /etc is factory-reset).
#
# The theme images are installed by the assets module; this module owns
# the daemon configuration and the integration checks.
# =============================================================================
# shellcheck shell=bash

VX_MODULE_PLYMOUTH_DESC="plymouth boot splash: theme activation, daemon config, integration checks"

vx_mod_plymouth_apply() {
    step "configuring the plymouth boot splash"

    local theme_dir="${ROOT}/usr/share/plymouth/themes/vantyx"
    if [[ ! -f "${theme_dir}/vantyx.plymouth" ]]; then
        err "plymouth: theme files missing - run the assets module first"
        return 3
    fi

    # integration probe (before configuring anything)
    if [[ "${VANTYX_PLYMOUTH}" != "yes" ]]; then
        warn "plymouthd is not installed on this system;"
        warn "the theme is staged but will only run once plymouth is present"
    fi
    if [[ "${VANTYX_PLYMOUTH_SCRIPT}" != "yes" ]]; then
        warn "the plymouth 'script' plugin (script.so) is not installed;"
        warn "the VANTYX theme needs it - install it with:"
        warn "    sudo eopkg it plymouth"
        warn "(the theme stays staged; plymouth falls back to text splash"
        warn "until the plugin is available)"
    fi

    # /etc override (supported everywhere)
    if [[ -d "${ROOT}/etc/plymouth" || -e "${ROOT}/etc/plymouth" ]]; then
        vx_install_file "${KIT_DIR}/overlay/etc/plymouth/plymouthd.conf" \
            "${ROOT}/etc/plymouth/plymouthd.conf" 0644 plymouth
    else
        vx_ensure_dir "${ROOT}/etc/plymouth"
        vx_install_file "${KIT_DIR}/overlay/etc/plymouth/plymouthd.conf" \
            "${ROOT}/etc/plymouth/plymouthd.conf" 0644 plymouth
    fi

    # Solus stateless defaults (only when the distro layout exists)
    if [[ -d "${ROOT}/usr/lib/plymouth" ]]; then
        vx_install_file \
            "${KIT_DIR}/overlay/usr/lib/plymouth/plymouthd.defaults" \
            "${ROOT}/usr/lib/plymouth/plymouthd.defaults" 0644 plymouth
    fi

    # rebuild the initramfs only when the distro integrates the theme
    # there (Solus does NOT carry plymouth inside the initrd - the splash
    # starts from the rootfs; still, on other layouts we regenerate).
    if [[ "${LIVE_MODE}" == "0" ]] && vx_have dracut \
            && [[ -f "${ROOT}/etc/dracut.conf" || -d "${ROOT}/etc/dracut.conf.d" ]]; then
        warn "dracut detected: regenerating the initramfs is NOT needed on"
        warn "Solus (the splash runs from the rootfs); skipping to avoid an"
        warn "unneeded initrd rebuild."
    fi

    ok "plymouth configured (theme: vantyx)"
    return 0
}

vx_mod_plymouth_validate() {
    local problems=0
    local conf="${ROOT}/etc/plymouth/plymouthd.conf"
    if [[ ! -s "${conf}" ]]; then
        err "plymouth: ${conf} missing"
        problems=$((problems + 1))
    else
        grep -q '^Theme=vantyx$' "${conf}" \
            || { err "plymouth: Theme=vantyx not set in ${conf}"; problems=$((problems+1)); }
        grep -q '^ShowDelay=5$' "${conf}" \
            || { err "plymouth: ShowDelay not set"; problems=$((problems+1)); }
    fi
    if [[ -f "${ROOT}/usr/lib/plymouth/plymouthd.defaults" ]]; then
        grep -q '^Theme=vantyx$' "${ROOT}/usr/lib/plymouth/plymouthd.defaults" \
            || { err "plymouth: stateless defaults not on the VANTYX theme"; problems=$((problems+1)); }
    fi
    local p
    for p in vantyx.plymouth vantyx.script vantyx-boot-logo.png dot.png dot-dim.png; do
        [[ -s "${ROOT}/usr/share/plymouth/themes/vantyx/${p}" ]] \
            || { err "plymouth: theme file ${p} missing"; problems=$((problems+1)); }
    done
    # .plymouth contract
    grep -q '^ModuleName=script$' \
        "${ROOT}/usr/share/plymouth/themes/vantyx/vantyx.plymouth" 2>/dev/null \
        || { err "plymouth: ModuleName=script missing"; problems=$((problems+1)); }
    return "${problems}"
}

#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 engine - module "desktop".
#
# The complete Xfce configuration:
#   /etc/xdg/xfce4/xfconf/xfce-perchannel-xml/*.xml   system defaults
#   /etc/xdg/autostart/vantyx-backdrop.desktop        wallpaper seeding
#   /etc/skel/.config/...                             new-user defaults
#   <user>/.config/...                                current user seeding
#     (ONLY files the user does not already have - customizations win)
# =============================================================================
# shellcheck shell=bash

VX_MODULE_DESKTOP_DESC="Xfce desktop: dock panel, whisker menu, window manager, terminal, notifications, Thunar, wallpaper"

vx_mod_desktop_apply() {
    local src_xml="${KIT_DIR}/overlay/etc/xdg/xfce4/xfconf/xfce-perchannel-xml"
    local dst_xml="${ROOT}/etc/xdg/xfce4/xfconf/xfce-perchannel-xml"
    local f

    step "installing Xfce system channel defaults (/etc/xdg)"
    local -a channels=(
        xfce4-desktop.xml xfce4-panel.xml xfwm4.xml xsettings.xml
        xfce4-power-manager.xml xfce4-terminal.xml xfce4-notifyd.xml
        thunar.xml xfce4-keyboard-shortcuts.xml
    )
    local chan
    for chan in "${channels[@]}"; do
        [[ -f "${src_xml}/${chan}" ]] \
            || die 3 "desktop: kit channel file missing: ${chan}"
        vx_install_file "${src_xml}/${chan}" "${dst_xml}/${chan}" \
            0644 desktop
    done

    step "installing the wallpaper seed autostart"
    vx_install_file \
        "${KIT_DIR}/overlay/etc/xdg/autostart/vantyx-backdrop.desktop" \
        "${ROOT}/etc/xdg/autostart/vantyx-backdrop.desktop" 0644 desktop

    step "installing the skel (new-user) configuration"
    local skel_src="${KIT_DIR}/overlay/etc/skel"
    local skel_dst="${ROOT}/etc/skel"
    while IFS= read -r f; do
        vx_install_file "${f}" \
            "${skel_dst}/${f#${skel_src}/}" 0644 desktop
    done < <(find "${skel_src}" -type f | sort)

    # --- current user seeding ---------------------------------------------
    local user="${VANTYX_USER:-}"
    if [[ -n "${user}" && "${LIVE_MODE}" == "0" ]]; then
        vx_mod_desktop_seed_user "${user}"
    elif [[ -n "${user}" ]]; then
        # staged root: seed inside the tree (used by the ISO remaster for
        # the live user home)
        local home="${VANTYX_USER_HOME:-${ROOT}/home/${user}}"
        if [[ -d "${home}" ]]; then
            vx_mod_desktop_seed_tree "${user}" "${home}" ""
        fi
    fi

    # --- instant apply: push the visual keys into a running session ---
    vx_mod_desktop_live_sync

    ok "desktop configuration installed"
    return 0
}

vx_mod_desktop_seed_user() { # <user>
    local user="$1"
    local home uid gid
    home="$(getent passwd "${user}" 2>/dev/null | cut -d: -f6 || true)"
    [[ -n "${home}" && -d "${home}" ]] || {
        warn "desktop: user ${user} has no home; skipping user seeding"
        return 0
    }
    uid="$(stat -c %u "${home}" 2>/dev/null || echo 0)"
    gid="$(stat -c %g "${home}" 2>/dev/null || echo 0)"
    vx_mod_desktop_seed_tree "${user}" "${home}" "${uid}:${gid}"
}

vx_mod_desktop_seed_tree() { # <user> <home> <uid:gid>
    local user="$1" home="$2" owner="$3"
    step "seeding the Xfce configuration for user ${user} (${home})"
    local skel_src="${KIT_DIR}/overlay/etc/skel"
    local f rel dst
    while IFS= read -r f; do
        rel="${f#${skel_src}/}"
        dst="${home}/${rel}"
        if [[ -f "${dst}" ]]; then
            log "keeping existing user file ${rel}"
            continue
        fi
        if [[ "${DRY_RUN}" == "1" ]]; then
            log "(dry-run) seed ${rel}"
            continue
        fi
        mkdir -p "$(dirname "${dst}")"
        cp -f "${f}" "${dst}"
        if [[ -n "${owner}" ]]; then
            chown "${owner}" "${dst}" 2>/dev/null || true
        elif [[ "${LIVE_MODE}" == "0" ]]; then
            chown "${user}:" "${dst}" 2>/dev/null || true
        fi
        log "seeded ${rel}"
    done < <(find "${skel_src}" -type f | sort)
    return 0
}

vx_mod_desktop_validate() {
    local problems=0
    local check
    for check in \
        "${ROOT}/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml" \
        "${ROOT}/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml" \
        "${ROOT}/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xfwm4.xml" \
        "${ROOT}/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xfce4-power-manager.xml" \
        "${ROOT}/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xfce4-terminal.xml" \
        "${ROOT}/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xfce4-notifyd.xml" \
        "${ROOT}/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/thunar.xml" \
        "${ROOT}/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xfce4-keyboard-shortcuts.xml" \
        "${ROOT}/etc/xdg/autostart/vantyx-backdrop.desktop" \
        "${ROOT}/etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml" \
        "${ROOT}/etc/skel/.config/xfce4/terminal/colorschemes/VantyxAbyss.theme"; do
        if [[ ! -s "${check}" ]]; then
            err "desktop: missing ${check}"
            problems=$((problems + 1))
        fi
    done
    # key contracts inside the XML
    grep -q 'value="Vantyx-Glass"' \
        "${ROOT}/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml" \
        || { err "desktop: xsettings does not select Vantyx-Glass"; problems=$((problems+1)); }
    grep -q 'value="Vantyx-Pointer"' \
        "${ROOT}/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml" \
        || { err "desktop: xsettings does not select Vantyx-Pointer"; problems=$((problems+1)); }
    grep -q 'value="O|SHMC"' \
        "${ROOT}/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xfwm4.xml" \
        || { err "desktop: xfwm4 button_layout is not the stock O|SHMC layout"; problems=$((problems+1)); }
    grep -q 'name="dpms-enabled" type="bool" value="false"' \
        "${ROOT}/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xfce4-power-manager.xml" \
        || { err "desktop: screen-blanking fix missing"; problems=$((problems+1)); }
    return "${problems}"
}

# ---------------------------------------------------------------------------
# LIVE xfconf propagation (user feedback round 2: "icons and mouse must be
# applied INSTANTLY").  The /etc/xdg channel XMLs are only DEFAULTS: a user
# who is logged in when the engine runs would keep the old theme until the
# next session.  When applying to a RUNNING system (ROOT=/) we therefore
# also push every visual key into the running xfconfd; Xfce propagates
# property-changed signals live - the icon theme, cursor theme, GTK/xfwm4
# themes and the terminal frosted-glass settings apply within one second,
# no logout needed.  Best-effort: failures never fail the engine (headless
# or non-Xfce systems simply skip this).
vx_xfconf_live_set() { # <channel> <property> <type> <value>
    xfconf-query -c "$1" -p "$2" -t "$3" -s "$4" --create -n >/dev/null 2>&1
}

vx_mod_desktop_live_sync() {
    (( LIVE_MODE )) && return 0          # staged root: nothing live to sync
    command -v xfconf-query >/dev/null 2>&1 || return 0
    # probe: is an xfconfd session actually running for the invoking user?
    xfconf-query -c xsettings -p /Net/ThemeName >/dev/null 2>&1 || {
        warn "desktop: no running xfconf session detected - live sync skipped (defaults apply at next login)"
        return 0
    }
    step "pushing the VANTYX settings into the running Xfce session (instant apply)"
    # icon + cursor themes: the headline instant-apply keys
    vx_xfconf_live_set xsettings /Net/IconThemeName string "Papirus"
    vx_xfconf_live_set xsettings /Gtk/CursorThemeName string "Vantyx-Pointer"
    # GTK + window-manager themes
    vx_xfconf_live_set xsettings /Net/ThemeName string "Vantyx-Glass"
    vx_xfconf_live_set xfwm4 /general/theme string "Vantyx-Glass"
    # stock Solus window buttons (minimize/maximize/close)
    vx_xfconf_live_set xfwm4 /general/button_layout string "O|SHMC"
    vx_xfconf_live_set xfwm4 /general/use_compositing bool "true"
    # terminal frosted glass
    vx_xfconf_live_set xfce4-terminal /background-mode string "transparent"
    vx_xfconf_live_set xfce4-terminal /background-darkness double "0.98"
    vx_xfconf_live_set xfce4-terminal /scrolling-bar string "right"
    # cursor theme for non-GTK apps (Xresources fallback, best-effort)
    if command -v xrdb >/dev/null 2>&1; then
        printf 'Xcursor.theme: Vantyx-Pointer\nXcursor.size: 24\n' \
            | xrdb -merge >/dev/null 2>&1 || true
    fi
    ok "desktop: live session synced (icon, cursor, themes, terminal)"
    return 0
}

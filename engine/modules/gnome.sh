#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 engine - module "gnome".
#
# The GNOME line (primary from 2026-11-27).  Three jobs:
#
#   1. INSTALL GNOME (live system only): when Solus shipped Xfce, install
#      the full GNOME 49 stack via eopkg so the user can choose GNOME at
#      login.  Extension Manager and fastfetch ride along in their OWN
#      best-effort transactions (a failure is a warning, never fatal).
#
#   2. MAKE GDM THE DEFAULT DISPLAY MANAGER (explicit user request).  The
#      previous display-manager.service target is recorded in
#      var/lib/vantyx/gnome/dm-before FIRST; the flip happens ONLY after
#      the session gate passes (see below); restore/uninstall re-point
#      the login back.  lightdm is never removed - Xfce stays bootable
#      from the GDM session picker, so the flip is fully reversible.
#
#   3. APPLY THE VANTYX DEFAULTS FOR GNOME: the official dconf
#      system-default cascade (icons Papirus, cursor Vantyx-Pointer,
#      Vantyx-Glass GTK theme, fonts, the Abyss wallpaper, dark style)
#      + the GDM greeter wallpaper.  GNOME Shell itself is NEVER
#      modified - only default values change.
#
#   4. INSTALL THE CURATED EXTENSIONS (live system only): Blur My Shell,
#      Vitals and Dash to Dock from extensions.gnome.org, resolved
#      against the RUNNING shell version, enabled for the graphical
#      user, plus the macOS-style Dash to Dock defaults (bottom, fixed).
#
# Pre-flight ("first checks if everything is correct") runs BEFORE any
# change; the SESSION GATE refuses to flip the display manager unless a
# GNOME session can actually start ("make sure it works" - the exact
# class of failure behind a boot into a black screen with only a
# cursor).  On a staged root (--root, the ISO remaster) the eopkg and
# extension steps are skipped: the GNOME ISO already carries the stack
# and has no user to install extensions for. Extensions are instead
# installed system-wide into the staged root, if downloads are available.
# =============================================================================
# shellcheck shell=bash

VX_MODULE_GNOME_DESC="GNOME 49: pre-flight, GNOME install (Xfce systems), GDM as default login, VANTYX dconf defaults, Blur My Shell + Vitals + Dash to Dock"

# The verified GNOME package set for an installed-system transform.
# Names match the official Solus-GNOME-Release-2026-04-18.iso package
# manifest (documentation/GROUND-TRUTH.md "Solus GNOME ISO facts").
# gdm is deliberately INCLUDED - it becomes the default display manager.
VX_GNOME_PACKAGES=(
    gnome-shell
    gnome-session
    gdm
    gnome-control-center
    gnome-tweaks
    nautilus
    ptyxis
    xdg-desktop-portal-gnome
    gnome-shell-extensions
    gnome-shell-extension-appindicator
    adw-gtk3-theme
    dconf
    gnome-software
    noto-sans-ttf
    font-hack-ttf
)

# Best-effort companions: NOT on the official ISO manifests, so they
# ride in their OWN transactions - a failure is a warning, never fatal.
VX_GNOME_EXTRAS=(extension-manager fastfetch)

# The curated extensions (verified on extensions.gnome.org, shell 49).
VX_GNOME_EXTENSIONS=(
    "blur-my-shell@aunetx"
    "Vitals@CoreCoding.com"
    "dash-to-dock@micxgx.gmail.com"
)

# ---------------------------------------------------------------------------
# state helpers (the dm-before record outlives the manifest on purpose)
# ---------------------------------------------------------------------------
vx_gnome_state_file() { printf '%s/gnome/dm-before' "${STATE_DIR}"; }

vx_gnome_dm_target() { # print the current display-manager.service target (or "")
    local link="${ROOT}/etc/systemd/system/display-manager.service"
    [[ -L "${link}" ]] || return 0
    readlink "${link}" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# PRE-FLIGHT: everything must be correct BEFORE any change.
# ---------------------------------------------------------------------------
vx_mod_gnome_preflight() {
    local problems=0
    step "GNOME pre-flight: checking everything before touching anything"

    # 1. Solus identity + eopkg (hard requirements on a LIVE system only;
    #    a staged root has no package-manager activity at all)
    if [[ "${VANTYX_COMPATIBLE}" != "1" ]]; then
        if (( LIVE_MODE == 0 )); then
            err "gnome: pre-flight: target is not Solus (${VANTYX_BASE_PRETTY})"
            problems=$((problems + 1))
        else
            warn "gnome: pre-flight: staged root without a Solus os-release - compatibility checks relaxed"
        fi
    fi
    if (( LIVE_MODE == 0 )) && [[ "${VANTYX_EOPKG}" != "yes" ]]; then
        err "gnome: pre-flight: eopkg not found - GNOME cannot be installed"
        problems=$((problems + 1))
    fi

    # 2. what is already installed?
    if (( VANTYX_GNOME >= 2 )); then
        ok "pre-flight: GNOME already installed (score ${VANTYX_GNOME}/2)"
    elif (( VANTYX_GNOME == 1 )); then
        warn "pre-flight: GNOME only partially installed (score 1/2) - the package set below completes it"
    else
        if (( VANTYX_XFCE >= 2 )); then
            ok "pre-flight: Xfce detected (score ${VANTYX_XFCE}/2) - GNOME will be ADDED alongside it"
        else
            warn "pre-flight: neither Xfce nor GNOME fully detected - continuing (session install is desktop-agnostic)"
        fi
    fi

    # 3. disk space: the GNOME stack needs about 2.5 GiB in /usr
    if (( LIVE_MODE == 0 )); then
        local avail_kb
        avail_kb="$(df -Pk "${ROOT}/usr" 2>/dev/null | awk 'NR==2 {print $4}')"
        if [[ "${avail_kb}" =~ ^[0-9]+$ ]] && (( avail_kb < 2 * 1024 * 1024 + 512 * 1024 )); then
            err "gnome: pre-flight: less than 2.5 GiB free under ${ROOT}/usr ($(( avail_kb / 1024 )) MiB) - GNOME install would fail midway"
            problems=$((problems + 1))
        else
            ok "pre-flight: disk space OK ($(( avail_kb / 1024 )) MiB free)"
        fi
    fi

    # 4. eopkg repository state (live systems): an empty repo index makes
    #    the install step fail confusingly - check early with a clear hint
    if (( LIVE_MODE == 0 )) && [[ -d "${ROOT}/var/lib/eopkg/index" ]]; then
        if [[ -z "$(find "${ROOT}/var/lib/eopkg/index" -name '*.eopkg-index*' 2>/dev/null | head -n 1)" ]]; then
            warn "pre-flight: no eopkg repository index found - run 'sudo eopkg update-repo' first"
        else
            ok "pre-flight: eopkg repository index present"
        fi
    fi

    # 5. network reachability for the extension downloads (warn-only:
    #    extensions are best-effort; the core transform never needs it)
    if (( LIVE_MODE == 0 )); then
        if python3 - <<'PY' 2>/dev/null
import socket, sys
try:
    socket.create_connection(("extensions.gnome.org", 443), timeout=5).close()
except OSError:
    sys.exit(1)
PY
        then
            ok "pre-flight: extensions.gnome.org reachable (extension installs enabled)"
        else
            warn "pre-flight: extensions.gnome.org NOT reachable - extension installs will be skipped"
        fi
    fi

    # 6. the VANTYX assets this module wires in must exist after the
    #    assets module ran (icons/cursor/wallpaper set)
    local missing_assets=0 a
    for a in \
        "${ROOT}/usr/share/icons/Vantyx-Pointer/index.theme" \
        "${ROOT}/usr/share/backgrounds/vantyx/abyss-2560x1440.png" \
        "${ROOT}/usr/share/pixmaps/vantyx-logo.png"; do
        if [[ ! -s "${a}" ]]; then
            err "gnome: pre-flight: required VANTYX asset missing: ${a#/} (run the assets module first)"
            missing_assets=$((missing_assets + 1))
        fi
    done
    problems=$((problems + missing_assets))

    # 7. display manager bookkeeping: what owns the login RIGHT NOW
    DM_LINK_BEFORE="$(vx_gnome_dm_target)"
    if [[ -n "${DM_LINK_BEFORE}" ]]; then
        ok "pre-flight: display manager before install: ${DM_LINK_BEFORE}"
    else
        ok "pre-flight: display manager before install: none (text console)"
    fi

    (( problems == 0 )) || die 3 "gnome: pre-flight failed with ${problems} problem(s) - nothing was changed"
    return 0
}

# ---------------------------------------------------------------------------
# INSTALL: only for a LIVE system (never in --root staging: the GNOME
# ISO already ships the stack).
# ---------------------------------------------------------------------------
vx_mod_gnome_install() {
    (( LIVE_MODE == 0 )) || {
        log "gnome: staged root - skipping the package install (the GNOME ISO carries the stack)"
        return 0
    }
    if (( VANTYX_GNOME >= 2 )) && [[ -x "${ROOT}/usr/bin/gnome-shell" ]] \
            && vx_gnome_packages_present; then
        ok "gnome: the GNOME stack is already installed - nothing to do"
    else
        step "installing GNOME 49 via eopkg (this downloads a few hundred MiB)"
        log "package set: ${VX_GNOME_PACKAGES[*]}"
        if ! eopkg install --yes "${VX_GNOME_PACKAGES[@]}" \
                2>&1 | sed 's/^/  [eopkg] /'; then
            err "gnome: eopkg install failed - run 'sudo eopkg update-repo' and retry"
            return 3
        fi
        ok "gnome: GNOME packages installed"
    fi

    # best-effort companions (their OWN transactions: a missing name in
    # the repo must never fail the core install)
    local x
    for x in "${VX_GNOME_EXTRAS[@]}"; do
        if eopkg list-installed 2>/dev/null | awk -v p="${x}" '$1 == p {found=1} END {exit !found}'; then
            ok "gnome: ${x} already installed"
        elif eopkg install --yes "${x}" >/dev/null 2>&1; then
            ok "gnome: ${x} installed"
        else
            warn "gnome: ${x} not available from the repo (skipped; install it manually if wanted)"
        fi
    done
    return 0
}

vx_gnome_packages_present() {
    local p
    for p in "${VX_GNOME_PACKAGES[@]}"; do
        eopkg info "${p}" >/dev/null 2>&1 && \
            eopkg info "${p}" 2>/dev/null | grep -q '^ *Installed:' && continue
        eopkg list-installed 2>/dev/null | awk -v p="${p}" '$1 == p {found=1} END {exit !found}' \
            || return 1
    done
    return 0
}

# ---------------------------------------------------------------------------
# SESSION GATE + GDM DEFAULT.  The flip happens ONLY when a GNOME session
# can actually start - the anti-black-screen contract.
# ---------------------------------------------------------------------------
vx_gnome_session_gate() {
    local problems=0
    [[ -e "${ROOT}/usr/share/wayland-sessions/gnome.desktop" ]] \
        || problems=$((problems + 1))
    [[ -x "${ROOT}/usr/bin/gnome-session" ]] || problems=$((problems + 1))
    if [[ ! -e "${ROOT}/usr/lib/systemd/system/gdm.service" \
          && ! -e "${ROOT}/lib/systemd/system/gdm.service" ]]; then
        problems=$((problems + 1))
    fi
    if [[ ! -x "${ROOT}/usr/bin/gdm" && ! -x "${ROOT}/usr/sbin/gdm" ]]; then
        problems=$((problems + 1))
    fi
    if (( problems > 0 )); then
        err "gnome: session gate FAILED: gnome session files are missing"
        err "gnome:   need /usr/share/wayland-sessions/gnome.desktop + gnome-session"
        err "gnome: the display manager is NOT being flipped (login stays as-is)"
        die 3 "gnome: refusing to make GDM the default - GNOME could not start (black-screen protection)"
    fi
    [[ -e "${ROOT}/usr/share/xsessions/gnome.desktop" ]] \
        && ok "gnome: session gate: wayland + X11 sessions present" \
        || warn "gnome: session gate: no X11 session (/usr/share/xsessions/gnome.desktop) - Wayland only"
    return 0
}

vx_gnome_gdm_default() {
    local link="${ROOT}/etc/systemd/system/display-manager.service"

    # already ours?
    local cur
    cur="$(vx_gnome_dm_target)"
    case "${cur}" in
        *gdm*)
            ok "gnome: GDM is already the default display manager (${cur})"
            return 0
            ;;
    esac

    # record the CURRENT owner FIRST (only once - idempotency keeps the
    # ORIGINAL pre-VANTYX owner, like the backup sets do)
    local state
    state="$(vx_gnome_state_file)"
    if [[ ! -s "${state}" ]]; then
        if [[ "${DRY_RUN}" != "1" ]]; then
            vx_ensure_dir "$(dirname "${state}")"
            printf '%s\n' "${DM_LINK_BEFORE:-none}" >"${state}"
        fi
        log "gnome: recorded the previous display manager: ${DM_LINK_BEFORE:-none}"
    else
        log "gnome: previous display manager already recorded ($(cat "${state}" 2>/dev/null))"
    fi

    # verify gdm itself is present before flipping anything
    local unit=""
    local u
    for u in "${ROOT}/usr/lib/systemd/system/gdm.service" \
             "${ROOT}/lib/systemd/system/gdm.service"; do
        [[ -e "${u}" ]] && unit="${u}"
    done
    [[ -n "${unit}" ]] || [[ "${LIVE_MODE}" == "1" ]] \
        || die 3 "gnome: gdm.service not found after install - not flipping the display manager"

    if (( LIVE_MODE == 0 )); then
        # live: the atomic, official way (also handles the lightdm alias)
        if systemctl enable gdm 2>&1 | sed 's/^/  [systemctl] /'; then
            ok "gnome: GDM is now the default display manager (effective at next boot)"
        else
            die 3 "gnome: systemctl enable gdm failed - the login was not changed"
        fi
    else
        # staged root: create the alias symlink directly (no systemd on
        # the build host's namespace)
        if [[ "${DRY_RUN}" == "1" ]]; then
            log "(dry-run) ln -sfn /usr/lib/systemd/system/gdm.service ${link}"
        else
            vx_ensure_dir "$(dirname "${link}")"
            ln -sfn /usr/lib/systemd/system/gdm.service "${link}"
            ok "gnome: GDM is now the default display manager (staged: ${link})"
        fi
    fi

    # verify the flip really happened (trust nothing)
    cur="$(vx_gnome_dm_target)"
    case "${cur}" in
        *gdm*) return 0 ;;
        *) die 3 "gnome: display-manager.service does not point at gdm (${cur:-none}) - the flip failed" ;;
    esac
}

# restore the recorded pre-VANTYX display manager (restore + uninstall)
vx_mod_gnome_uninstall() {
    local state
    state="$(vx_gnome_state_file)"
    [[ -s "${state}" ]] || { log "gnome: no display-manager record - nothing to re-point"; return 0; }
    local prev
    prev="$(head -n 1 "${state}")"

    if [[ "${prev}" == "none" ]]; then
        if (( LIVE_MODE == 0 )); then
            systemctl disable gdm >/dev/null 2>&1 || true
        else
            rm -f "${ROOT}/etc/systemd/system/display-manager.service"
        fi
        ok "gnome: display manager restored to none (text console, as before VANTYX)"
    else
        local unit
        unit="$(basename "${prev}")"; unit="${unit%.service}"
        if (( LIVE_MODE == 0 )); then
            systemctl enable "${unit}" >/dev/null 2>&1 || true
        else
            ln -sfn "${prev}" "${ROOT}/etc/systemd/system/display-manager.service"
        fi
        ok "gnome: display manager restored to ${unit}"
    fi
    rm -f "${state}"

    # recompile the dconf databases so removed keyfiles drop out
    if (( LIVE_MODE == 0 )) && vx_have dconf; then
        dconf update 2>/dev/null || true
    fi
    return 0
}

# ---------------------------------------------------------------------------
# CONFIGURE: the dconf system-default cascade (GNOME Shell untouched).
# ---------------------------------------------------------------------------
vx_mod_gnome_configure() {
    local kit="${KIT_DIR}/overlay"

    step "installing the dconf system defaults (GNOME cascade)"

    # 1. the user profile: MERGE, never clobber distro lines
    local profile="${ROOT}/etc/dconf/profile/user"
    if [[ ! -f "${profile}" ]]; then
        vx_install_file "${kit}/etc/dconf/profile/user" "${profile}" 0644 gnome
        ok "gnome: dconf user profile created (user-db:user + system-db:local)"
    elif grep -qE '^[[:space:]]*system-db:local[[:space:]]*$' "${profile}" 2>/dev/null; then
        ok "gnome: dconf user profile already has system-db:local (distro profile preserved)"
    else
        if [[ "${DRY_RUN}" == "1" ]]; then
            log "(dry-run) append system-db:local to /etc/dconf/profile/user"
        else
            vx_backup_file "${profile}"
            printf '\n# added by VANTYX (system defaults cascade)\nsystem-db:local\n' \
                >>"${profile}"
            vx_manifest_add "${profile}" gnome
        fi
        ok "gnome: system-db:local appended to the dconf user profile"
    fi

    # 2. the GDM profile: only when gdm did not ship one
    local gdm_profile="${ROOT}/etc/dconf/profile/gdm"
    if [[ ! -f "${gdm_profile}" ]]; then
        vx_install_file "${kit}/etc/dconf/profile/gdm" "${gdm_profile}" 0644 gnome
        ok "gnome: GDM dconf profile created"
    else
        ok "gnome: GDM dconf profile already present (stock gdm profile kept)"
    fi

    # 3. the default keyfiles
    vx_install_file "${kit}/etc/dconf/db/local.d/00-vantyx" \
        "${ROOT}/etc/dconf/db/local.d/00-vantyx" 0644 gnome
    vx_install_file "${kit}/etc/dconf/db/gdm.d/00-vantyx-greeter" \
        "${ROOT}/etc/dconf/db/gdm.d/00-vantyx-greeter" 0644 gnome

    # 4. the shell favorites (probed, so only REAL app ids are written)
    vx_gnome_write_favorites

    # 5. compile the databases (live: dconf update; staged: chroot)
    vx_gnome_dconf_update
    return 0
}

vx_gnome_write_favorites() {
    # probe every candidate .desktop id; only existing ones make the list
    local -a favorites=() c
    for c in org.gnome.Nautilus org.gnome.Ptyxis org.gnome.TextEditor \
             org.gnome.Software org.gnome.Settings; do
        if ls "${ROOT}/usr/share/applications/${c}.desktop" >/dev/null 2>&1; then
            favorites+=("'${c}.desktop'")
        fi
    done
    if (( ${#favorites[@]} == 0 )); then
        warn "gnome: no favorite apps found in /usr/share/applications - favorites left at stock"
        return 0
    fi
    local body
    body="$(printf '[org/gnome/shell]\nfavorite-apps=[%s]\n' \
        "$(IFS=,; echo "${favorites[*]}")")"
    if [[ "${DRY_RUN}" == "1" ]]; then
        log "(dry-run) write /etc/dconf/db/local.d/10-vantyx-favorites"
        return 0
    fi
    printf '%s\n' "${body}" \
        | vx_write_file "${ROOT}/etc/dconf/db/local.d/10-vantyx-favorites" 0644 gnome
    ok "gnome: shell favorites set ($(( ${#favorites[@]} )) apps, probed)"
    return 0
}

vx_gnome_dconf_update() {
    if [[ "${DRY_RUN}" == "1" ]]; then
        log "(dry-run) dconf update"
        return 0
    fi
    if (( LIVE_MODE == 0 )); then
        vx_have dconf || { warn "gnome: dconf not found - run 'dconf update' after reboot"; return 0; }
        if dconf update 2>/dev/null; then
            ok "gnome: dconf databases recompiled (local + gdm)"
        else
            warn "gnome: dconf update failed - run 'sudo dconf update' manually"
        fi
        return 0
    fi
    # staged root: run inside the tree (the remaster container is root)
    if [[ ${EUID} -eq 0 ]] && vx_have chroot && [[ -x "${ROOT}/usr/bin/dconf" ]]; then
        if chroot "${ROOT}" /usr/bin/dconf update 2>/dev/null; then
            ok "gnome: dconf databases recompiled (chroot into the staged root)"
        else
            warn "gnome: chroot dconf update failed - the remaster runs it again"
        fi
    else
        warn "gnome: staged root without root/chroot - dconf update deferred (the remaster compiles the databases)"
    fi
    return 0
}

# ---------------------------------------------------------------------------
# EXTENSIONS: Blur My Shell + Vitals + Dash to Dock (live, user-level).
# ---------------------------------------------------------------------------
vx_gnome_graphical_user() { # print the user to install extensions for
    local user="${VANTYX_USER:-}"
    if [[ -n "${user}" ]]; then
        printf '%s\n' "${user}"
        return 0
    fi
    loginctl list-sessions --no-legend 2>/dev/null \
        | awk '$3 != "root" && $4 == "seat0" {print $3; exit}' || true
}

vx_gnome_user_gsettings() { # <user> <gsettings args...>
    # Prefer the user's own session bus (a running GNOME session); fall
    # back to a private dbus-run-session bus (headless-safe: it spins up
    # ca.desrt.dconf just for the write - VERIFIED pattern).
    local user="$1"; shift
    local uid bus
    uid="$(id -u "${user}" 2>/dev/null)" || return 1
    bus="/run/user/${uid}/bus"
    if [[ -S "${bus}" ]]; then
        runuser -u "${user}" -- env \
            XDG_RUNTIME_DIR="/run/user/${uid}" \
            DBUS_SESSION_BUS_ADDRESS="unix:path=${bus}" \
            gsettings "$@" 2>/dev/null
    elif vx_have dbus-run-session; then
        runuser -u "${user}" -- dbus-run-session -- gsettings "$@" 2>/dev/null
    else
        return 1
    fi
}

# Install extensions into a remastered ISO root, system-wide.  This path is
# optional/network-dependent; failures warn and leave the ISO bootable.
vx_mod_gnome_extensions_staged() {
    local shell_version dest uuid rc installed=0
    shell_version="$(chroot "${ROOT}" /usr/bin/gnome-shell --version 2>/dev/null | awk '{print $NF}' || true)"
    if [[ -z "${shell_version}" ]]; then
        warn "gnome: staged root cannot report GNOME Shell version - extension downloads skipped"
        return 0
    fi
    dest="${ROOT}/usr/share/gnome-shell/extensions"
    vx_ensure_dir "${dest}"
    log "gnome: staged extension install for GNOME Shell ${shell_version}"
    for uuid in "${VX_GNOME_EXTENSIONS[@]}"; do
        if [[ "${DRY_RUN}" == "1" ]]; then
            log "(dry-run) system-wide install extension ${uuid}"
            installed=$((installed + 1))
            continue
        fi
        rc=0
        python3 "${KIT_DIR}/engine/lib/ego-install.py" \
            --uuid "${uuid}" --shell-version "${shell_version}" \
            --dest "${dest}" || rc=$?
        if (( rc != 0 )); then
            warn "gnome: staged extension ${uuid} skipped (installer rc=${rc}); ISO remains bootable)"
            continue
        fi
        if [[ -d "${dest}/${uuid}/schemas" ]] && command -v glib-compile-schemas >/dev/null 2>&1; then
            glib-compile-schemas "${dest}/${uuid}/schemas" 2>/dev/null || true
        fi
        installed=$((installed + 1))
    done
    if (( installed == 0 )); then
        warn "gnome: no staged extensions installed (network/version compatibility); install later via Extension Manager"
        return 0
    fi
    local list="" x
    for x in "${VX_GNOME_EXTENSIONS[@]}"; do
        [[ -d "${dest}/${x}" ]] || continue
        [[ -n "${list}" ]] && list+=", "
        list+="'${x}'"
    done
    if [[ -n "${list}" && "${DRY_RUN}" != "1" ]]; then
        printf '[org/gnome/shell]\nenabled-extensions=[%s]\n' "${list}" \
            | vx_write_file "${ROOT}/etc/dconf/db/local.d/20-vantyx-extensions" 0644 gnome
        if [[ -x "${ROOT}/usr/bin/dconf" ]]; then
            chroot "${ROOT}" /usr/bin/dconf update >/dev/null 2>&1 \
                || warn "gnome: staged dconf update for extensions failed (run dconf update after install)"
        fi
    fi
    ok "gnome: staged ${installed}/${#VX_GNOME_EXTENSIONS[@]} extension(s) installed system-wide"
    return 0
}


vx_mod_gnome_extensions() {
    if (( LIVE_MODE == 1 )); then
        vx_mod_gnome_extensions_staged
        return $?
    fi

    local user
    user="$(vx_gnome_graphical_user)"
    if [[ -z "${user}" || "${user}" == "root" ]]; then
        warn "gnome: no graphical user found - extension install skipped (re-run 'vantyx apply --user <name>' after first login)"
        return 0
    fi
    local home
    home="$(getent passwd "${user}" 2>/dev/null | cut -d: -f6 || true)"
    if [[ -z "${home}" || ! -d "${home}" ]]; then
        warn "gnome: user ${user} has no home - extension install skipped"
        return 0
    fi

    # the running shell version drives version selection
    local shell_version=""
    shell_version="$("${ROOT}/usr/bin/gnome-shell" --version 2>/dev/null \
        | awk '{print $NF}')" || shell_version=""
    if [[ -z "${shell_version}" ]]; then
        warn "gnome: cannot determine the GNOME Shell version - extension install skipped"
        return 0
    fi
    log "gnome: installing the curated extensions for ${user} (shell ${shell_version})"

    local dest="${home}/.local/share/gnome-shell/extensions"
    local uuid installed=0 rc=0
    for uuid in "${VX_GNOME_EXTENSIONS[@]}"; do
        if [[ "${DRY_RUN}" == "1" ]]; then
            log "(dry-run) install extension ${uuid}"
            installed=$((installed + 1))
            continue
        fi
        vx_ensure_dir "${dest}"
        rc=0
        python3 "${KIT_DIR}/engine/lib/ego-install.py" \
            --uuid "${uuid}" --shell-version "${shell_version}" \
            --dest "${dest}" || rc=$?
        if (( rc != 0 )); then
            warn "gnome: extension ${uuid} NOT installed (ego-install rc=${rc}) - use GNOME Extension Manager to add it later"
            continue
        fi
        chown -R "${user}:" "${dest}/${uuid}" 2>/dev/null || true
        # compile the extension schemas (gsettings needs them for prefs)
        if [[ -d "${dest}/${uuid}/schemas" ]] && vx_have glib-compile-schemas; then
            glib-compile-schemas "${dest}/${uuid}/schemas" 2>/dev/null || true
        fi
        installed=$((installed + 1))
    done
    if (( installed == 0 )); then
        warn "gnome: no extensions installed (network/compat problem - Extension Manager can install them later)"
        return 0
    fi
    ok "gnome: ${installed}/${#VX_GNOME_EXTENSIONS[@]} curated extension(s) installed"
    if [[ "${DRY_RUN}" == "1" ]]; then
        log "(dry-run) would enable ${VX_GNOME_EXTENSIONS[*]} for ${user}"
        return 0
    fi

    # enable them for the user (merge into the existing list - never
    # clobber what the user already enabled)
    local current merged
    current="$(vx_gnome_user_gsettings "${user}" get org.gnome.shell enabled-extensions || true)"
    merged="$(python3 - "${current:-@as []}" "${VX_GNOME_EXTENSIONS[@]}" <<'PY'
import ast, sys
cur = sys.argv[1].strip()
if cur.startswith("@as"):
    cur = "[]"
try:
    lst = [x for x in ast.literal_eval(cur) if isinstance(x, str)]
except Exception:
    lst = []
for u in sys.argv[2:]:
    if u not in lst:
        lst.append(u)
print("[" + ", ".join("'%s'" % u for u in lst) + "]")
PY
)"
    if vx_gnome_user_gsettings "${user}" set org.gnome.shell enabled-extensions "${merged}"; then
        ok "gnome: extensions enabled for ${user} (effective at next login)"
    else
        warn "gnome: could not enable the extensions headless - enable them once from GNOME Extension Manager"
        return 0
    fi

    # the macOS-style Dash to Dock defaults (best-effort; verified keys)
    local dtd="org.gnome.shell.extensions.dash-to-dock"
    vx_gnome_user_gsettings "${user}" set "${dtd}" dock-position "'BOTTOM'" || true
    vx_gnome_user_gsettings "${user}" set "${dtd}" dock-fixed "true" || true
    vx_gnome_user_gsettings "${user}" set "${dtd}" intellihide "false" || true
    # the frosted top panel (Blur My Shell panel component)
    local bms="org.gnome.shell.extensions.blur-my-shell.panel"
    vx_gnome_user_gsettings "${user}" set "${bms}" sigma "15" || true
    vx_gnome_user_gsettings "${user}" set "${bms}" brightness "0.80" || true
    log "gnome: dash-to-dock (bottom, fixed) + blur-my-shell (panel frost) defaults applied"
    return 0
}

# ---------------------------------------------------------------------------
# INSTANT APPLY: push the defaults into a RUNNING GNOME session.
# Best-effort (a not-yet-logged-in system simply skips this).
# ---------------------------------------------------------------------------
vx_mod_gnome_live_sync() {
    (( LIVE_MODE )) && return 0
    (( VANTYX_GNOME >= 1 )) || return 0

    local user
    user="$(vx_gnome_graphical_user)"
    [[ -n "${user}" && "${user}" != "root" ]] \
        || { log "gnome: live sync skipped (no graphical user session)"; return 0; }

    local bus="/run/user/$(id -u "${user}" 2>/dev/null || echo 1000)/bus"
    [[ -S "${bus}" ]] || { log "gnome: live sync skipped (no session bus for ${user})"; return 0; }

    step "pushing the VANTYX defaults into ${user}'s running GNOME session"
    local uid="${bus#/run/user/}"; uid="${uid%/bus}"
    local gset=(runuser -u "${user}" -- env
        XDG_RUNTIME_DIR="/run/user/${uid}"
        DBUS_SESSION_BUS_ADDRESS="unix:path=${bus}"
        gsettings)
    "${gset[@]}" set org.gnome.desktop.interface icon-theme 'Papirus' \
        && ok "gnome: icon theme applied (Papirus)" \
        || warn "gnome: icon theme live-apply skipped"
    "${gset[@]}" set org.gnome.desktop.interface cursor-theme 'Vantyx-Pointer' \
        && ok "gnome: cursor theme applied (Vantyx-Pointer)" \
        || warn "gnome: cursor theme live-apply skipped"
    "${gset[@]}" set org.gnome.desktop.background picture-uri \
        "file://${ROOT}/usr/share/backgrounds/vantyx/abyss-2560x1440.png" \
        && ok "gnome: wallpaper applied (Abyss)" \
        || warn "gnome: wallpaper live-apply skipped"
    return 0
}

vx_mod_gnome_apply() {
    vx_mod_gnome_preflight
    vx_mod_gnome_install
    # the SESSION GATE guards the display-manager flip (black-screen
    # protection: only flip when GNOME can actually start)
    vx_gnome_session_gate
    vx_gnome_gdm_default
    vx_mod_gnome_configure
    vx_mod_gnome_extensions
    vx_mod_gnome_live_sync
    ok "GNOME configured (GDM default, VANTYX dconf defaults, GNOME Shell untouched)"
    return 0
}

vx_mod_gnome_validate() {
    local problems=0 f
    for f in \
        "${ROOT}/etc/dconf/db/local.d/00-vantyx" \
        "${ROOT}/etc/dconf/db/gdm.d/00-vantyx-greeter"; do
        if [[ ! -s "${f}" ]]; then
            err "gnome: missing ${f#/}"
            problems=$((problems + 1))
        fi
    done
    # the user profile must reference system-db:local
    if [[ -s "${ROOT}/etc/dconf/profile/user" ]] \
        && ! grep -qE '^[[:space:]]*system-db:local[[:space:]]*$' \
            "${ROOT}/etc/dconf/profile/user"; then
        err "gnome: /etc/dconf/profile/user does not reference system-db:local"
        problems=$((problems + 1))
    fi
    # key contracts inside the keyfiles
    grep -q "icon-theme='Papirus'" "${ROOT}/etc/dconf/db/local.d/00-vantyx" 2>/dev/null \
        || { err "gnome: dconf defaults do not select Papirus icons"; problems=$((problems + 1)); }
    grep -q "cursor-theme='Vantyx-Pointer'" "${ROOT}/etc/dconf/db/local.d/00-vantyx" 2>/dev/null \
        || { err "gnome: dconf defaults do not select the Vantyx-Pointer cursor"; problems=$((problems + 1)); }
    grep -q "gtk-theme='Vantyx-Glass'" "${ROOT}/etc/dconf/db/local.d/00-vantyx" 2>/dev/null \
        || { err "gnome: dconf defaults do not select the Vantyx-Glass GTK theme"; problems=$((problems + 1)); }
    grep -q "button-layout=':minimize,maximize,close'" "${ROOT}/etc/dconf/db/local.d/00-vantyx" 2>/dev/null \
        || { err "gnome: dconf defaults do not enable minimize/maximize/close titlebar buttons"; problems=$((problems + 1)); }
    grep -q "abyss-2560x1440.png" "${ROOT}/etc/dconf/db/local.d/00-vantyx" 2>/dev/null \
        || { err "gnome: dconf defaults do not set the Abyss wallpaper"; problems=$((problems + 1)); }
    grep -q "abyss-2560x1440.png" "${ROOT}/etc/dconf/db/gdm.d/00-vantyx-greeter" 2>/dev/null \
        || { err "gnome: the GDM greeter does not set the wallpaper"; problems=$((problems + 1)); }
    # the GNOME session gate (only when GNOME is expected on the target)
    if [[ -x "${ROOT}/usr/bin/gnome-shell" ]] || (( VANTYX_GNOME >= 1 )); then
        [[ -e "${ROOT}/usr/share/wayland-sessions/gnome.desktop" ]] \
            || { err "gnome: no GNOME wayland session file - GDM would have nothing to start"; problems=$((problems + 1)); }
        # GDM must own the login (the explicit user request)
        local cur
        cur="$(vx_gnome_dm_target)"
        case "${cur}" in
            *gdm*) ok "gnome: GDM is the default display manager (${cur})" ;;
            *) err "gnome: GDM is NOT the default display manager (${cur:-none})"; problems=$((problems + 1)) ;;
        esac
    fi
    return "${problems}"
}

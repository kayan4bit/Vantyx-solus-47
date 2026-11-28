#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 engine - module "branding".
#
# System identity: os-release, issue, motd and the terminal welcome.
# The package manager, repositories and update flow are never touched.
#
# /etc/os-release on Solus may be a real file or a symlink to
# /usr/lib/os-release; both are handled (a symlink is replaced by a real
# file, the original is in the backup set, restore reverses everything).
# =============================================================================
# shellcheck shell=bash

VX_MODULE_BRANDING_DESC="system identity: os-release, issue, motd, terminal welcome"

vx_mod_branding_apply() {
    step "applying the VANTYX system identity"

    # --- os-release -------------------------------------------------------
    local rel="${ROOT}/usr/lib/os-release"
    [[ -f "${rel}" ]] || rel="${ROOT}/etc/os-release"
    if [[ -L "${ROOT}/etc/os-release" || -f "${ROOT}/etc/os-release" ]]; then
        # remember a symlink origin so restore can rebuild it
        local target=""
        target="$(readlink "${ROOT}/etc/os-release" 2>/dev/null || true)"
        if [[ -n "${target}" ]]; then
            printf 'os-release-symlink=%s\n' "${target}" \
                >"${ROOT}/var/lib/vantyx/os-release-origin" 2>/dev/null || true
        fi
    fi
    if [[ -f "${rel}" ]]; then
        vx_install_file "${KIT_DIR}/overlay/etc/os-release" "${rel}" \
            0644 branding
        # /etc/os-release: same content (real file), keeping the standard
        # "both exist" layout tools expect
        if [[ "${rel}" != "${ROOT}/etc/os-release" ]]; then
            if [[ -L "${ROOT}/etc/os-release" ]]; then
                if [[ "${DRY_RUN}" != "1" ]]; then
                    vx_backup_file "${ROOT}/etc/os-release"
                    rm -f "${ROOT}/etc/os-release"
                    cp -f "${KIT_DIR}/overlay/etc/os-release" \
                        "${ROOT}/etc/os-release"
                    chmod 0644 "${ROOT}/etc/os-release"
                    vx_manifest_add "${ROOT}/etc/os-release" branding
                fi
            else
                vx_install_file "${KIT_DIR}/overlay/etc/os-release" \
                    "${ROOT}/etc/os-release" 0644 branding
            fi
        fi
    else
        vx_install_file "${KIT_DIR}/overlay/etc/os-release" \
            "${ROOT}/etc/os-release" 0644 branding
    fi

    # --- issue / issue.net --------------------------------------------------
    vx_install_file "${KIT_DIR}/overlay/etc/issue" \
        "${ROOT}/etc/issue" 0644 branding
    vx_install_file "${KIT_DIR}/overlay/etc/issue.net" \
        "${ROOT}/etc/issue.net" 0644 branding

    # --- motd -----------------------------------------------------------------
    vx_write_file "${ROOT}/etc/motd" 0644 branding <<'MOTD'
VANTYX LINUX 47 (Solus Edition) - eopkg rolling release
MOTD

    # --- terminal welcome -------------------------------------------------------
    vx_install_file "${KIT_DIR}/overlay/etc/profile.d/vantyx-welcome.sh" \
        "${ROOT}/etc/profile.d/vantyx-welcome.sh" 0644 branding

    # --- fastfetch system config -------------------------------------------------
    # /etc/fastfetch/config.jsonc is THE system-wide fallback fastfetch
    # reads (it does NOT honor XDG_CONFIG_DIRS, so /etc/xdg/fastfetch
    # would be silently ignored - the shipped "fastfetch config ain't
    # workin" bug).  BUGFIX 2026-11-27: this install step was missing
    # entirely; the config sat dead in the overlay.
    vx_install_file "${KIT_DIR}/overlay/etc/fastfetch/config.jsonc" \
        "${ROOT}/etc/fastfetch/config.jsonc" 0644 branding

    # --- kit docs on the target system -------------------------------------------
    if [[ -f "${KIT_DIR}/overlay/usr/share/doc/vantyx/BRANDING.md" ]]; then
        vx_install_file "${KIT_DIR}/overlay/usr/share/doc/vantyx/BRANDING.md" \
            "${ROOT}/usr/share/doc/vantyx/BRANDING.md" 0644 branding
    fi

    ok "system identity applied (os-release, issue, motd, welcome, fastfetch)"
    return 0
}

vx_mod_branding_validate() {
    local problems=0
    local rel="${ROOT}/usr/lib/os-release"
    [[ -f "${rel}" ]] || rel="${ROOT}/etc/os-release"
    grep -q '^NAME="VANTYX LINUX"$' "${rel}" 2>/dev/null \
        || { err "branding: os-release NAME not VANTYX"; problems=$((problems+1)); }
    grep -q '^ID=vantyx$' "${rel}" 2>/dev/null \
        || { err "branding: os-release ID not vantyx"; problems=$((problems+1)); }
    grep -q '^ID_LIKE=solus$' "${rel}" 2>/dev/null \
        || { err "branding: os-release ID_LIKE not solus"; problems=$((problems+1)); }
    grep -q 'VANTYX' "${ROOT}/etc/issue" 2>/dev/null \
        || { err "branding: /etc/issue not branded"; problems=$((problems+1)); }
    [[ -x "${ROOT}/usr/bin/eopkg" || -f "${ROOT}/usr/bin/eopkg" ]] && \
        ok "branding: eopkg package manager preserved"
    [[ -s "${ROOT}/etc/profile.d/vantyx-welcome.sh" ]] \
        || { err "branding: welcome script missing"; problems=$((problems+1)); }
    # the fastfetch contract: installed at the path fastfetch READS
    local ff="${ROOT}/etc/fastfetch/config.jsonc"
    if [[ ! -s "${ff}" ]]; then
        err "branding: /etc/fastfetch/config.jsonc missing (the system-wide fastfetch config)"
        problems=$((problems+1))
    else
        grep -q '"modules"' "${ff}" 2>/dev/null \
            || { err "branding: the fastfetch config lost its modules block"; problems=$((problems+1)); }
    fi
    if compgen -G "${ROOT}/etc/xdg/fastfetch/*" >/dev/null; then
        err "branding: stale /etc/xdg/fastfetch present (fastfetch never reads XDG_CONFIG_DIRS)"
        problems=$((problems+1))
    fi
    return "${problems}"
}

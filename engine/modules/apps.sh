#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 engine - module "apps".
#
# Safe application branding via .desktop OVERRIDES in
# /usr/local/share/applications (which shadows /usr/share/applications in
# the XDG lookup order).  Package files, Exec lines, MimeType registrations
# and eopkg ownership are never touched.  Depends on the assets module for
# the vantyx-* icons.
# =============================================================================
# shellcheck shell=bash

VX_MODULE_APPS_DESC="application branding: VANTYX names + icons via /usr/local .desktop overrides"

vx_mod_apps_apply() {
    step "applying the VANTYX application branding overrides"
    local apps_dir="${ROOT}/usr/share/applications"
    local out_dir="${ROOT}/usr/local/share/applications"

    if [[ ! -d "${apps_dir}" ]]; then
        warn "apps: ${apps_dir} does not exist - nothing to brand"
        return 0
    fi

    # the icons must exist before the overrides reference them
    if [[ ! -f "${ROOT}/usr/share/icons/hicolor/48x48/apps/vantyx-terminal.png" ]]; then
        err "apps: VANTYX icons are not installed - run the assets module first"
        return 3
    fi

    vx_ensure_dir "${out_dir}"
    local report="${LOG_DIR}/branding-report.txt"
    vx_ensure_dir "${LOG_DIR}"

    if [[ "${DRY_RUN}" == "1" ]]; then
        python3 "${KIT_DIR}/branding/branding-apply.py" \
            --applications-dir "${apps_dir}" \
            --output-dir "${out_dir}" \
            --table "${KIT_DIR}/branding/branding-table.tsv" \
            --dry-run || die 3 "apps: branding-apply.py failed"
        return 0
    fi

    python3 "${KIT_DIR}/branding/branding-apply.py" \
        --applications-dir "${apps_dir}" \
        --output-dir "${out_dir}" \
        --table "${KIT_DIR}/branding/branding-table.tsv" \
        --report "${report}" \
        || die 3 "apps: branding-apply.py failed"

    # record the overrides we own in the manifest (idempotent)
    local f
    while IFS= read -r f; do
        if grep -q '^X-Vantyx-Override=true$' "${f}" 2>/dev/null; then
            vx_manifest_add "${f}" apps
            vx_backup_note_created "${f}"
        fi
    done < <(find "${out_dir}" -maxdepth 1 -name '*.desktop' -type f | sort)

    # refresh the desktop database when the tool exists (live system only)
    if [[ "${LIVE_MODE}" == "0" ]] && vx_have update-desktop-database; then
        update-desktop-database "${out_dir}" >/dev/null 2>&1 || true
    fi

    ok "application branding applied ($(grep -c '^APPLIED' "${report}" 2>/dev/null || echo 0) renames," \
       "$(grep -c '^UNCHANGED' "${report}" 2>/dev/null || echo 0) already present," \
       "$(grep -c '^MISSING' "${report}" 2>/dev/null || echo 0) not installed)"
    return 0
}

vx_mod_apps_validate() {
    local problems=0
    local out_dir="${ROOT}/usr/local/share/applications"
    local found=0
    local f
    while IFS= read -r f; do
        [[ -f "${f}" ]] || continue
        if ! grep -q '^X-Vantyx-Override=true$' "${f}" 2>/dev/null; then
            err "apps: ${f} is not a managed VANTYX override"
            problems=$((problems + 1))
            continue
        fi
        if ! grep -q '^Exec=' "${f}" 2>/dev/null; then
            err "apps: ${f} lost its Exec key"
            problems=$((problems + 1))
        fi
        found=$((found + 1))
    done < <(find "${out_dir}" -maxdepth 1 -name '*.desktop' -type f 2>/dev/null | sort)
    if (( found == 0 )); then
        # Zero overrides is only a problem when there was actually
        # something to brand: a stripped staged root (or a container)
        # legitimately carries no .desktop entries.  The apply pass
        # already warns loudly in that case.
        if compgen -G "${ROOT}/usr/share/applications/*.desktop" >/dev/null; then
            err "apps: applications exist but no VANTYX overrides were installed"
            problems=$((problems + 1))
        else
            warn "apps: no .desktop entries in this root - nothing to brand (validation skipped)"
        fi
    else
        ok "apps: ${found} managed override(s) verified (Exec contracts intact)"
    fi
    # contract: the package-owned applications dir must be untouched
    if [[ -f "${MANIFEST}" ]] && grep -q \
        "^${ROOT}/usr/share/applications/" "${MANIFEST}" 2>/dev/null; then
        err "apps: kit wrote into /usr/share/applications (forbidden)"
        problems=$((problems + 1))
    fi
    return "${problems}"
}

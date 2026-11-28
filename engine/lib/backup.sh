#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 engine - backup / restore / uninstall library.
#
# Design:
#   * every backup lives in $ROOT/var/backups/vantyx/<id>/ and is fully
#     self-describing: MANIFEST.tsv (path<TAB>kind<TAB>sha256), INFO
#     (id, date, kit version), and files/ holding the original content;
#   * the FIRST file version we overwrite gets backed up; later applies
#     see identical content and skip the backup (idempotent);
#   * restore walks the manifest, refuses to clobber files the user has
#     changed since apply (sha mismatch) unless --force is given, and
#     removes files the kit created (no original existed);
#   * uninstall = restore of the latest backup + removal of managed
#     files not covered by any backup entry.
# =============================================================================
# shellcheck shell=bash

VANTYX_BACKUP_ID="${VANTYX_BACKUP_ID:-}"

# vx_backup_resume: adopt the existing backup set recorded in the state
# file (so re-applies CONTINUE the first set instead of creating new
# ones; idempotency requirement).  Called at the start of every apply.
vx_backup_resume() {
    local id
    id="$(vx_backup_current_id)"
    if [[ -n "${id}" && -d "$(vx_backup_path "${id}")" ]]; then
        VANTYX_BACKUP_ID="${id}"
        if [[ "${VERBOSE}" == "1" ]]; then
            log "resuming backup set ${id}"
        fi
    else
        VANTYX_BACKUP_ID=""
    fi
}


# vx_rel_path <abs-path>: path relative to ROOT ("" fallback: strip "/").
# Backup trees are stored ROOT-RELATIVE so a backup taken from a staged
# root (--root DIR) restores identically and stays readable.
vx_rel_path() {
    local p="$1" prefix="${ROOT%/}"
    if [[ "${prefix}" != "/" && "${p}" == "${prefix}/"* ]]; then
        printf '%s\n' "${p#${prefix}/}"
        return 0
    fi
    printf '%s\n' "${p#/}"
}

vx_backup_current_id() {
    [[ -f "${STATE_CONF}" ]] || return 0
    grep -E '^backup-id=' "${STATE_CONF}" 2>/dev/null | cut -d= -f2
}

vx_backup_list() {
    [[ -d "${BACKUP_ROOT}" ]] || return 0
    ls -1 "${BACKUP_ROOT}" 2>/dev/null | sort -r
}

vx_backup_path() { # <id>
    printf '%s/%s\n' "${BACKUP_ROOT}" "$1"
}

# vx_backup_file <path>: snapshot the CURRENT content of <path> into the
# active backup set (creating the set lazily).  Only the first capture
# of a path is kept: content we ourselves wrote is never re-captured
# (manifest membership = already processed by a previous apply).
vx_backup_file() {
    local p="$1"
    [[ -f "${p}" ]] || die 4 "backup_file: ${p} does not exist"
    [[ "${DRY_RUN}" == "1" ]] && return 0
    # never re-capture a file the kit already manages (the true original
    # is in the first backup set; this also keeps re-applies from
    # spawning duplicate backup sets)
    if vx_manifest_has "${p}"; then
        return 0
    fi

    if [[ -z "${VANTYX_BACKUP_ID}" ]]; then
        VANTYX_BACKUP_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
        vx_ensure_dir "${BACKUP_ROOT}/${VANTYX_BACKUP_ID}/files"
        printf 'backup-id=%s\ncreated=%s\nkit-version=%s\nroot=%s\n' \
            "${VANTYX_BACKUP_ID}" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
            "${KIT_VERSION}" "${ROOT}" \
            >"${BACKUP_ROOT}/${VANTYX_BACKUP_ID}/INFO"
        printf '# path\tkind\tsha256-of-original\n' \
            >"${BACKUP_ROOT}/${VANTYX_BACKUP_ID}/MANIFEST.tsv"
        # record the active set in the state file
        vx_ensure_dir "$(dirname "${STATE_CONF}")"
        printf 'backup-id=%s\nkit-version=%s\n' "${VANTYX_BACKUP_ID}" \
            "${KIT_VERSION}" >"${STATE_CONF}"
    fi

    local set_dir="${BACKUP_ROOT}/${VANTYX_BACKUP_ID}"
    local rel
    rel="$(vx_rel_path "${p}")"
    local idx="${set_dir}/MANIFEST.tsv"
    if awk -v path="${p}" 'BEGIN{FS="\t"} $1 == path {found=1}
            END{exit !found}' "${idx}" 2>/dev/null; then
        return 0    # already captured - keep the FIRST original
    fi
    local copy="${set_dir}/files/${rel}"
    vx_ensure_dir "$(dirname "${copy}")"
    cp -a "${p}" "${copy}" || die 4 "backup_file: cannot copy ${p}"
    printf '%s\tsaved\t%s\n' "${p}" "$(vx_sha256 "${p}")" >>"${idx}"
    if [[ "${VERBOSE}" == "1" ]]; then
        log "backup: captured original ${p}"
    fi
}

# vx_backup_note_created <path>: mark <path> as kit-created (no original
# exists); restore removes it again.  Lazily creates the backup set so a
# set always exists whenever anything was applied.
vx_backup_note_created() {
    local p="$1"
    [[ "${DRRY_RUN:-0}" == "1" ]] && return 0
    if [[ -z "${VANTYX_BACKUP_ID}" || "${VANTYX_BACKUP_ID}" == "none" ]]; then
        VANTYX_BACKUP_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
        vx_ensure_dir "${BACKUP_ROOT}/${VANTYX_BACKUP_ID}/files"
        printf 'backup-id=%s\ncreated=%s\nkit-version=%s\nroot=%s\n' \
            "${VANTYX_BACKUP_ID}" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
            "${KIT_VERSION}" "${ROOT}" \
            >"${BACKUP_ROOT}/${VANTYX_BACKUP_ID}/INFO"
        printf '# path\tkind\tsha256-of-original\n' \
            >"${BACKUP_ROOT}/${VANTYX_BACKUP_ID}/MANIFEST.tsv"
        vx_ensure_dir "$(dirname "${STATE_CONF}")"
        printf 'backup-id=%s\nkit-version=%s\n' "${VANTYX_BACKUP_ID}" \
            "${KIT_VERSION}" >"${STATE_CONF}"
    fi
    local idx="${BACKUP_ROOT}/${VANTYX_BACKUP_ID}/MANIFEST.tsv"
    if ! awk -v path="${p}" 'BEGIN{FS="\t"} $1 == path {found=1}
            END{exit !found}' "${idx}" 2>/dev/null; then
        printf '%s\tcreated\t-\n' "${p}" >>"${idx}"
    fi
    return 0
}

# ---------------------------------------------------------------------------
# restore
# ---------------------------------------------------------------------------
vx_restore_backup() { # <id|latest> [force]
    local want="${1:-latest}" force="${2:-0}"
    local ids id
    if [[ "${want}" == "latest" ]]; then
        ids="$(vx_backup_list)"
        [[ -n "${ids}" ]] || die 4 "no backups exist under ${BACKUP_ROOT}"
        id="$(printf '%s\n' "${ids}" | head -n 1)"
    else
        id="${want}"
    fi
    local set_dir
    set_dir="$(vx_backup_path "${id}")"
    [[ -d "${set_dir}" ]] || die 4 "backup not found: ${set_dir}"

    step "restoring backup ${id}"
    local idx="${set_dir}/MANIFEST.tsv"
    [[ -f "${idx}" ]] || die 4 "backup index missing: ${idx}"

    # installed-sha lookup from the kit manifest: a file whose current
    # content still matches what the kit installed is ours to replace
    # (NOT a user modification); only content that matches neither the
    # original nor the installed version is a genuine conflict.
    local -A installed_sha=()
    if [[ -f "${MANIFEST}" ]]; then
        while IFS=$'\t' read -r mpath msha _mmod _mbid; do
            [[ -n "${mpath}" && -n "${msha}" ]] \
                && installed_sha["${mpath}"]="${msha}"
        done <"${MANIFEST}"
    fi

    local total=0 restored=0 removed=0 conflicts=0 unchanged=0
    while IFS=$'\t' read -r path kind sha; do
        [[ "${path}" == \#* ]] && continue
        [[ -z "${path}" ]] && continue
        total=$((total + 1))
        local rel
        rel="$(vx_rel_path "${path}")"
        local orig="${set_dir}/files/${rel}"
        if [[ "${kind}" == "saved" ]]; then
            local cur=""
            [[ -e "${path}" ]] && cur="$(vx_sha256 "${path}")"
            if [[ -n "${cur}" && "${cur}" == "${sha}" ]]; then
                unchanged=$((unchanged + 1))       # already the original
                continue
            fi
            local known=0
            if [[ -n "${cur}" ]]; then
                if [[ -n "${installed_sha[${path}]-}" \
                        && "${cur}" == "${installed_sha[${path}]}" ]]; then
                    known=1                          # exactly our version
                fi
            fi
            if [[ -z "${cur}" || "${known}" == "1" || "${force}" == "1" ]]; then
                if [[ "${DRY_RUN}" == "1" ]]; then
                    log "(dry-run) restore ${path}"
                else
                    cp -a "${orig}" "${path}" \
                        || die 4 "restore: cannot write ${path}"
                fi
                restored=$((restored + 1))
            else
                warn "conflict (modified since apply): ${path}"
                conflicts=$((conflicts + 1))
            fi
        elif [[ "${kind}" == "created" ]]; then
            if [[ "${DRY_RUN}" == "1" ]]; then
                log "(dry-run) rm ${path}"
            else
                rm -f "${path}"
            fi
            removed=$((removed + 1))
        fi
    done <"${idx}"

    # after a full restore, purge our manifest entries that this set covered
    if [[ "${DRY_RUN}" != "1" ]]; then
        while IFS=$'\t' read -r path _kind _sha; do
            [[ "${path}" == \#* || -z "${path}" ]] && continue
            vx_manifest_remove "${path}" 1
        done <"${idx}"
        vx_prune_kit_dirs
    fi

    ok "restore finished: ${restored} restored, ${removed} removed," \
       "${unchanged} already original, ${conflicts} conflict(s)"
    if (( conflicts > 0 )); then
        warn "re-run with --force to overwrite the conflicting files"
        return 4
    fi
    return 0
}

# vx_prune_kit_dirs: remove the kit's OWN directories when (and only
# when) they are empty.  Never touches shared parent directories.
vx_prune_kit_dirs() {
    [[ "${DRY_RUN}" == "1" ]] && return 0
    local d
    for d in "${ROOT}/usr/share/themes/Vantyx-Glass" \
             "${ROOT}/usr/share/plymouth/themes/vantyx" \
             "${ROOT}/usr/share/icons/Vantyx-Pointer" \
             "${ROOT}/usr/share/backgrounds/vantyx" \
             "${ROOT}/usr/share/vantyx" \
             "${ROOT}/usr/share/grub/themes/vantyx" \
             "${ROOT}/usr/share/doc/vantyx" \
             "${ROOT}/boot/grub2/themes/vantyx" \
             "${ROOT}/boot/grub/themes/vantyx"; do
        if [[ -d "${d}" ]]; then
            find "${d}" -depth -type d -empty -delete 2>/dev/null \
                && log "pruned ${d}" || true
        fi
    done
    # /usr/local/share/applications only when we emptied it
    if [[ -d "${ROOT}/usr/local/share/applications" ]] \
            && [[ -z "$(ls -A "${ROOT}/usr/local/share/applications" \
                2>/dev/null)" ]]; then
        rmdir "${ROOT}/usr/local/share/applications" 2>/dev/null \
            && log "pruned /usr/local/share/applications" || true
    fi
}

# ---------------------------------------------------------------------------
# uninstall: restore latest backup, then delete remaining managed files
# and the kit's own directories
# ---------------------------------------------------------------------------
vx_uninstall() {
    local force="${1:-0}"
    step "uninstalling VANTYX transformations"

    local id
    id="$(vx_backup_current_id)"
    if [[ -n "${id}" && "${id}" != "none" \
            && -d "$(vx_backup_path "${id}")" ]]; then
        vx_restore_backup "${id}" "${force}" || true
    fi

    # delete every still-managed file (creations without originals)
    local count=0
    while IFS= read -r path; do
        [[ -z "${path}" ]] && continue
        if [[ -f "${path}" ]]; then
            if [[ "${DRY_RUN}" == "1" ]]; then
                log "(dry-run) rm ${path}"
            else
                rm -f "${path}"
            fi
            count=$((count + 1))
        fi
    done < <(vx_manifest_paths)
    ok "removed ${count} kit-created file(s)"

    # prune now-empty kit directories (only ours, only if empty)
    if [[ "${DRY_RUN}" != "1" ]]; then
        vx_prune_kit_dirs
        rm -rf "${STATE_DIR}" 2>/dev/null || true
    fi
    ok "uninstall complete (backups kept under ${BACKUP_ROOT})"
    return 0
}

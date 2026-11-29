#!/usr/bin/env bash
# =============================================================================
# VANTYX-SOLUS-47 - generate the visual assets and stage the ISO-tree parts.
#
# Usage: scripts/stage-assets.sh   (invoked by remaster-iso.sh after the
# extracted base ISO has been reshaped into $WORK/iso-new)
#
# The ROOTFS content (themes, wallpapers, icons, cursors, plymouth images)
# is installed by the transformation ENGINE (engine/vantyx apply --root),
# which runs the same deterministic generators itself.  This script:
#   1. runs both generators once for the build record + contract check
#        python3 assets/generate.py       --out "$WORK/assets"
#        python3 assets/generate-theme.py --out "$WORK/assets/xfwm4-theme"
#                                         --cursor-out "$WORK/assets/cursors/Vantyx-Pointer"
#   2. verifies every file of the generator contracts exists (die otherwise)
#   3. stages the ONLY asset that lives in the ISO9660 tree itself:
#        isolinux/vantyx-bg-1024x768.png  ->  $WORK/iso-new/isolinux/vantyx-bg.png
# =============================================================================
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

STAGE="assets"

require_tools python3

ASSETS="${WORK}/assets"
ISOLINUX_TREE="${WORK}/iso-new/isolinux"
GENERATOR="${ROOT}/assets/generate.py"
THEME_GENERATOR="${ROOT}/assets/generate-theme.py"
# ---------------------------------------------------------------------------
# The full generator contract (11 core files + grub set). Verified before
# anything is staged.
# ---------------------------------------------------------------------------
CONTRACT=(
    "backgrounds/vantyx/abyss-2560x1440.png"
    "backgrounds/vantyx/frost-2560x1440.png"
    "backgrounds/vantyx/monolith-2560x1440.png"
    "backgrounds/vantyx/ember-2560x1440.png"
    "backgrounds/vantyx/tide-2560x1440.png"
    "backgrounds/vantyx/aurora-2560x1440.png"
    "backgrounds/vantyx/obsidian-2560x1440.png"
    "backgrounds/vantyx/halo-2560x1440.png"
    "logos/vantyx-logo-48.png"
    "logos/vantyx-logo-128.png"
    "logos/vantyx-logo-256.png"
    "logos/vantyx-logo-transparent-128.png"
    "logos/vantyx-logo-transparent-256.png"
    "plymouth/vantyx-boot-logo.png"
    "plymouth/dot.png"
    "plymouth/dot-dim.png"
    "isolinux/vantyx-bg-1024x768.png"
    "grub/vantyx-grub-bg-1920x1080.png"
    "grub/vantyx-dot.pf2"
)

if [[ ! -f "${GENERATOR}" ]]; then
    die "asset generator missing: ${GENERATOR}"
fi

# The isolinux background is written directly into the reshaped ISO tree.
if [[ ! -d "${ISOLINUX_TREE}" ]]; then
    die "${ISOLINUX_TREE} does not exist - stage-assets.sh must run after remaster-iso.sh has extracted and reshaped the base ISO"
fi

# Idempotency: only this script's own outputs are wiped, never $WORK/iso-new.
rm -rf "${ASSETS}"
mkdir -p "${ASSETS}"

log "running the deterministic asset generators"
python3 "${GENERATOR}" --out "${ASSETS}"

THEME_ASSETS="${ASSETS}/xfwm4-theme"
CURSOR_ASSETS="${ASSETS}/cursors/Vantyx-Pointer"
if [[ ! -f "${THEME_GENERATOR}" ]]; then
    die "xfwm4 theme generator missing: ${THEME_GENERATOR}"
fi
python3 "${THEME_GENERATOR}" --out "${THEME_ASSETS}" \
    --cursor-out "${CURSOR_ASSETS}"

# ---------------------------------------------------------------------------
# Verify the contracts.
# ---------------------------------------------------------------------------
missing=()
for rel in "${CONTRACT[@]}"; do
    if [[ ! -s "${ASSETS}/${rel}" ]]; then
        missing+=("${rel}")
    fi
done
if (( ${#missing[@]} > 0 )); then
    die "asset generator did not produce: ${missing[*]}"
fi
log "generator contract verified (${#CONTRACT[@]} files)"

# ---------------------------------------------------------------------------
# Verify the xfwm4 theme matrix (60 PNG files, exact filenames).
# ---------------------------------------------------------------------------
THEME_MATRIX=(
    left-active left-inactive right-active right-inactive
    bottom-active bottom-inactive
    top-left-active top-left-inactive top-right-active top-right-inactive
    bottom-left-active bottom-left-inactive bottom-right-active bottom-right-inactive
    title-1-active title-1-inactive title-2-active title-2-inactive
    title-3-active title-3-inactive title-4-active title-4-inactive
    title-5-active title-5-inactive
)
for btn in menu stick shade hide maximize close; do
    for st in active inactive prelight pressed; do
        THEME_MATRIX+=("${btn}-${st}")
    done
done
for btn in maximize shade stick; do
    for st in toggled-active toggled-inactive toggled-prelight toggled-pressed; do
        THEME_MATRIX+=("${btn}-${st}")
    done
done
missing_theme=()
for rel in "${THEME_MATRIX[@]}"; do
    if [[ ! -s "${THEME_ASSETS}/${rel}.png" ]]; then
        missing_theme+=("${rel}.png")
    fi
done
if (( ${#missing_theme[@]} > 0 )); then
    die "xfwm4 theme generator did not produce: ${missing_theme[*]}"
fi
log "xfwm4 theme matrix verified (${#THEME_MATRIX[@]} files)"

# cursor theme file count (28 cursor binaries + index.theme)
CURSOR_COUNT=$(find "${CURSOR_ASSETS}" -type f 2>/dev/null | wc -l)
if (( CURSOR_COUNT != 29 )); then
    die "cursor theme generator produced ${CURSOR_COUNT}/29 files"
fi
log "cursor theme verified (29 files)"

# ---------------------------------------------------------------------------
# Stage the ISO-tree asset: the ISOLINUX menu background.
# ---------------------------------------------------------------------------
install -D -m 0644 "${ASSETS}/isolinux/vantyx-bg-1024x768.png" \
    "${ISOLINUX_TREE}/vantyx-bg.png"
log "staged isolinux/vantyx-bg-1024x768.png -> ${ISOLINUX_TREE}/vantyx-bg.png"

# Post-condition
[[ -s "${ISOLINUX_TREE}/vantyx-bg.png" ]] \
    || die "staging post-condition failed: ${ISOLINUX_TREE}/vantyx-bg.png missing"

log "assets ready: the engine installs the rootfs set; the ISO tree carries the isolinux background"

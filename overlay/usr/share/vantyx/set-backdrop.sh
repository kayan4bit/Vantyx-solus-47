#!/bin/sh
# VANTYX LINUX 47 (Solus Edition) - seed the XFCE wallpaper for the
# actual monitor connector.
#
# Modern xfdesktop keys the backdrop by connector name:
#   /backdrop/screen0/monitor<CONNECTOR>/workspace0/{last-image,
#   image-show,image-style}
# The static channel XML in /etc/xdg only covers common connector names,
# so this runner reads the primary connector via xrandr at login and
# creates-or-sets the three backdrop properties; xfdesktop repaints on
# the xfconf property-changed signal.
#
# Installed as /etc/xdg/autostart/vantyx-backdrop.desktop and
# deliberately forgiving: every failure path exits 0 so the session
# always starts clean.

set -e

IMG="/usr/share/backgrounds/vantyx/abyss-2560x1440.png"
STYLE=5   # XfceBackdropImageStyle ZOOMED (fill screen, keep aspect)

# Nothing to seed without the wallpaper or the xfconf tool.
[ -r "${IMG}" ] || exit 0
command -v xfconf-query >/dev/null 2>&1 || exit 0

# --- find the primary connector (fallback: first connected output) -------
# xrandr lines look like "eDP-1 connected primary 1920x1080+0+0" and
# "HDMI-A-1 disconnected ...".  The pattern "/ connected/" (space before
# "connected") never matches "disconnected" lines.
PRIM=""
if command -v xrandr >/dev/null 2>&1; then
    PRIM=$(xrandr --query 2>/dev/null | awk '/primary/ {print $1; exit}')
fi
if [ -z "$PRIM" ] && command -v xrandr >/dev/null 2>&1; then
    PRIM=$(xrandr --query 2>/dev/null | awk '/ connected/ {print $1; exit}')
fi
[ -n "$PRIM" ] || exit 0

BASE="/backdrop/screen0/monitor${PRIM}/workspace0"

# --- create-or-set one backdrop property ---------------------------------
# "xfconf-query -n" creates the property when it does not exist yet;
# the plain form only sets an existing property.  Try both in order and
# never fail the session on a refused write.
seed() {
    _prop="$1"; _type="$2"; _val="$3"
    xfconf-query -c xfce4-desktop -p "${BASE}/${_prop}" \
        -n -t "${_type}" -s "${_val}" 2>/dev/null || \
    xfconf-query -c xfce4-desktop -p "${BASE}/${_prop}" \
        -t "${_type}" -s "${_val}" 2>/dev/null || \
    true
}

seed last-image string "${IMG}"
seed image-show bool true
seed image-style int "${STYLE}"

exit 0

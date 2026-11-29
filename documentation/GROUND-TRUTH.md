# VANTYX-SOLUS-47 — Ground Truth & Interface Contract

This file is the single source of truth for the remaster. Every fact below was
verified against the real `Solus-Xfce-Release-2026-04-18.iso` (via HTTP range
requests, ISO9660/FAT16/cpio parsing) and against the getsolus GitHub
repositories on 2026-11-25. Do not guess — extend this file when you learn
something new.

## Base ISO facts (VERIFIED)

- URL: `https://downloads.getsol.us/isos/2026-04-18/Solus-Xfce-Release-2026-04-18.iso`
- Size: 3,804,708,864 bytes
- SHA-256: `a3085fa5c0171420e46e1554191fffe66e50dbea70c37e9d6cc4ec79fb557895`
- Volume ID: `SolusLiveXfce` (SAFE_BOOT: kept UNCHANGED in the remaster — the stock boot chain ships
  unchanged so the stock CDLABEL reference stays consistent)
- Plain ISO9660 (no Rock Ridge, no Joliet). We rebuild WITH Rock Ridge and
  lowercase names — Linux isofs and ISOLINUX handle both.

## Solus GNOME ISO facts (VERIFIED 2026-11-27, GNOME flavor base)

- URL: `https://downloads.getsol.us/isos/2026-04-18/Solus-GNOME-Release-2026-04-18.iso`
- Size: 4,173,447,168 bytes
- SHA-256: `059c6718b461775efb67e21d19d3dc13fcead0b43691e9787e704fbfbe61841c`
- Volume ID: `SolusLiveGNOME` (SAFE_BOOT: kept UNCHANGED; the stock
  cmdline references `root=live:CDLABEL=SolusLiveGNOME`)
- Boot cmdline (ISOLINUX.CFG, 1,545 bytes, read via HTTP range request):
  identical structure to the Xfce flavor — `root=live:CDLABEL=<VOLID> ro
  rd.luks=0 rd.md=0 rd.live.overlay.overlayfs=1 quiet splash` plus
  nomodeset and debug variants; `kernel /boot/kernel`,
  `initrd /boot/initrd.img`; `menu title Solus (GNOME)`.
- ISO layout (from the parsed directory records; identical shape to the
  Xfce flavor): /BOOT/KERNEL. 14,441,264; /BOOT/INITRD.IMG 238,237,386;
  /EFI.IMG 257,949,696 (same FAT16 SOLUSESP image); /ISOLINUX/ incl.
  BOOT.CAT;1, ISOHDPFX.BIN;1 432, ISOLINUX.BIN;1 38,912,
  LDLINUX/LIBCOM32/LIBUTIL/VESA/VESAMENU .C32, ISOLINUX.CFG;1 1,545;
  /LIVEOS/SQUASHFS.IMG 3,659,509,760.
- GNOME stack (from the official .packages.nvr manifest, 895 entries):
  gnome-shell 49.5, gnome-session 49.2, **gdm 49.2**,
  gnome-control-center 49.6, gnome-tweaks 49.0, nautilus 49.5,
  ptyxis 49.2 (the GNOME terminal app), xdg-desktop-portal-gnome 49.0,
  gnome-shell-extensions 49.0 (the classic set: apps-menu,
  auto-move-windows, native-window-placement, screenshot-window-sizer,
  user-theme, window-list), gnome-shell-extension-appindicator 63,
  gnome-software 49.3, adw-gtk3-theme 6.4, dconf 0.49.0,
  gnome-calculator 49.2, gnome-calendar 49.1, gnome-clocks 49.0,
  gnome-system-monitor 49.1, gnome-text-editor 49.1, gnome-weather 49.0,
  noto-sans-ttf 2025.12.01, font-hack-ttf 3.003,
  plymouth 24.004.60 — all already inside the base rootfs (the GNOME
  remaster installs NO packages).
- Display manager on the GNOME ISO: **gdm 49.2** (no lightdm, no sddm on
  the image). The remaster configures the greeter via dconf only.

## GNOME facts (installed-system transform)

- The engine module `gnome` installs the GNOME 49 package set above via
  eopkg when the target system is an Xfce Solus, then makes **GDM the
  default display manager** (explicit user request): the previous
  `/etc/systemd/system/display-manager.service` target is recorded in
  `var/lib/vantyx/gnome/dm-before` FIRST, then the alias is re-pointed
  (`systemctl enable gdm` on live systems, a direct symlink on staged
  roots). `vantyx restore` / `vantyx uninstall` re-point it back.
  lightdm itself is never removed or disabled — Xfce keeps booting from
  the GDM session picker, so the flip is fully reversible.
- GNOME Shell itself is NEVER modified. VANTYX defaults ride the official
  dconf system-default cascade: `/etc/dconf/profile/user`
  (`user-db:user` + `system-db:local`, merged — never overwriting distro
  lines), `/etc/dconf/db/local.d/00-vantyx` (icons Papirus, cursor
  Vantyx-Pointer, gtk-theme Vantyx-Glass, fonts Noto Sans/Hack 10,
  color-scheme prefer-dark, the Abyss wallpaper) and
  `/etc/dconf/db/gdm.d/00-vantyx-greeter` for the GDM login screen
  (`/etc/dconf/profile/gdm` is only created when gdm did not ship one).
  A compiled `dconf update` follows (chroot'd on staged roots).
- Session sanity ("first checks if everything is correct, then make sure
  it works"): the module REFUSES to flip the display manager unless
  `/usr/share/wayland-sessions/gnome.desktop` (and warning-checks
  `/usr/share/xsessions/gnome.desktop`) plus `gnome-session` exist — the
  exact class of failure behind a "boots into a black screen with only a
  cursor" (session file present but the session stack incomplete cannot
  happen after our gate; see TROUBLESHOOTING.md for the recovery paths).

## GNOME extension facts (extensions.gnome.org, VERIFIED 2026-11-27)

- API: `https://extensions.gnome.org/extension-query/?uuid=<uuid>`
  returns JSON: `extensions[0].shell_version_map` maps shell versions
  (e.g. "49") to `{pk, version}`; the download is
  `https://extensions.gnome.org/download-extension/<uuid>.shell-extension.zip?version_tag=<pk>`.
- The three curated extensions (all support shell 49, verified in their
  metadata.json):
  - `blur-my-shell@aunetx` — Blur my Shell v78 (map "49" → pk 78246)
  - `Vitals@CoreCoding.com` — Vitals v86 (map "49" → pk 76696)
  - `dash-to-dock@micxgx.gmail.com` — Dash to Dock v110 (map "49" → pk 76105)
- The downloaded zips unpack FLAT (metadata.json at the archive root) →
  install into `~/.local/share/gnome-shell/extensions/<uuid>/`.
  Schemas ship UNCOMPILED (`schemas/*.gschema.xml`): `glib-compile-schemas`
  the directory before using `GSETTINGS_SCHEMA_DIR` against it.
- Verified schema keys used for the VANTYX defaults:
  `org.gnome.shell.extensions.dash-to-dock`: dock-position (enum
  'BOTTOM' default in v110), dock-fixed (bool), intellihide (bool);
  `org.gnome.shell.extensions.blur-my-shell.panel`: sigma, brightness,
  static-blur. Only these keys are set (defaults otherwise).
- Headless enable: `gsettings set org.gnome.shell enabled-extensions`
  works without a running shell when wrapped in `dbus-run-session` (a
  private bus that starts ca.desrt.dconf, runs the write, exits).
- Extension Manager (Matthew Jakeman's app) is installed best-effort via
  `eopkg install extension-manager` in its OWN transaction (a failure is
  a warning, never fatal) — the scripted install does not depend on it,
  but the app is the supported way to browse and tweak the extensions.

## fastfetch facts (VERIFIED against the fastfetch config search order)

- fastfetch reads `--config`/`$FASTFETCH_CONFIG`, then
  `$XDG_CONFIG_HOME/fastfetch/config.*`, then `~/.config/fastfetch/config.*`,
  then **`/etc/fastfetch/config.*`** — the system-wide fallback is
  `/etc/fastfetch/`, NOT `/etc/xdg/fastfetch/` (fastfetch does not honor
  XDG_CONFIG_DIRS; confirmed by the fastfetch config-search docs).
  BUG (user report "fastfetch config ain't workin"): the kit previously
  shipped the config at `/etc/xdg/fastfetch/config.jsonc` AND no engine
  module ever installed it (a dead asset). Fixed 2026-11-27: the
  branding module installs `overlay/etc/fastfetch/config.jsonc` to
  `/etc/fastfetch/config.jsonc`; the config content itself is unchanged
  (already bulletproofed: no file logo, ANSI color names, stable modules).
- fastfetch is NOT on the Solus ISO manifests (neither Xfce nor GNOME)
  — the gnome module installs it best-effort (`eopkg install fastfetch`,
  separate transaction, warn-only on failure) so the system-wide config
  actually has a reader on a fresh Xfce→VANTYX transform.

## ISO layout (exact, from directory records)

```
/BOOT/KERNEL.              14,441,264 bytes   kernel 6.18.21-333.current
/BOOT/INITRD.IMG          238,237,546 bytes   microcode-cpio + zstd-cpio (dracut)
/EFI.IMG                  257,949,696 bytes   FAT16 "SOLUSESP", 4K clusters
/ISOLINUX/BOOT.CAT                          El Torito boot catalog
/ISOLINUX/ISOHDPFX.BIN                      432 bytes (isohybrid MBR template)
/ISOLINUX/ISOLINUX.BIN                      38,912
/ISOLINUX/ISOLINUX.CFG                      1,541 (rewritten by us)
/ISOLINUX/LDLINUX.C32, LIBCOM32.C32, LIBUTIL.C32, VESA.C32, VESAMENU.C32
/LIVEOS/SQUASHFS.IMG   3,289,554,944 bytes   squashfs v4, 1MiB blocks
```

### Inside /LIVEOS/SQUASHFS.IMG

3 inodes: `/`, `/LiveOS/`, `/LiveOS/rootfs.img` — an ext4 image (the actual
root filesystem). Original compression id 6 (unusual); we RE-SQUASH with
standard `zstd` (id 5, universally mountable) at 1MiB block size.

The dracut `dmsquash-live-root` script resolves, in order:
`/run/initramfs/squashfs/LiveOS/rootfs.img` (ours) → mounts it READ-ONLY as
the overlayfs lower layer; a tmpfs upper carries all runtime writes. The ext4
inside the squashfs is never written at runtime.

### Boot cmdline (all four entries, VERIFIED)

```
root=live:CDLABEL=<VOLID> ro rd.luks=0 rd.md=0 rd.live.overlay.overlayfs=1 quiet splash
```
plus `nomodeset` (NVIDIA compatibility entry) and `rd.debug
rd.live.debug systemd.log_level=debug` (debug entry).

### BIOS boot: ISOLINUX (vesamenu.c32, MENU RESOLUTION 1024 768)

Entries: live / live-nomodeset / live-debug / local (localboot 0x80).
Kernel `/boot/kernel`, initrd `/boot/initrd.img`.

### UEFI boot: systemd-boot inside EFI.IMG (FAT16)

```
/EFI/Boot/grubx64.efi       137,520
/EFI/Boot/BOOTx64.EFI       949,424   (systemd-boot)
/EFI/Boot/mmx64.efi         848,080
/solus-enroll-me.cer          1,321   (Secure Boot cert)
/kernel                  14,412,264   (copy of the kernel)
/initrd                 238,237,546   (copy of the initrd)
/loader/loader.conf                    "default solus\ntimeout 4"
/loader/entries/solus.conf            title "Solus (Xfce)", linux /kernel, initrd /initrd
/loader/entries/solus-nomodeset.conf
/loader/entries/solus-debug.conf
```
FAT16 geometry: 512 B/sector, 8 sectors/cluster (4 KiB clusters), 8 reserved
sectors, 2 FATs × 248 sectors, 512 root entries, data region at byte 274,432.
Total 503,808 sectors ≈ 246 MiB — NEARLY FULL (kernel+initrd copies). Remaster
edits it by loop-mounting (`mount -t vfat -o loop efi.img mnt/`).

### Live session facts (VERIFIED)

- Display manager: **LightDM** (lightdm 1.33.1)
- Live user: **`live`**, autologin, session **`xfce`** (`autologin-session=xfce`)
- Config from `xfce4-desktop-branding` (v1.2.0, livecd pattern):
  `/usr/share/lightdm/lightdm.conf.d/xfce_config.conf` — sets
  `session-wrapper=/usr/bin/lightdm-wrapper`, `autologin-user=live`,
  `autologin-user-timeout=0`
- XFCE branding: `xfce4-desktop-branding` pulls `qogir-gtk-theme`,
  `papirus-icon-theme`, `breeze-cursor-theme`, noto-sans/serif-ttf,
  font-hack-ttf, solus-artwork
- Greeters in repo: lightdm-gtk-greeter 2.0.9, slick-greeter 2.2.7 (configure
  BOTH defensively; only one is installed)
- Plymouth 26.134.222 with the Solus "stateless" patch: config lives in
  `/usr/lib/plymouth/plymouthd.defaults`; `/etc/plymouth/plymouthd.conf` (if
  present) overrides it. No plymouth in the initrd — the splash runs from the
  rootfs after switch_root (systemd starts plymouth-start.service when the
  kernel cmdline contains `splash`; the cmdline has it).
  Plymouth ships `script` plugin (default meson build; Solus does not disable
  it). The remaster script still PROBES for `/usr/lib64/plymouth/script.so`
  and falls back to the stock theme if missing (log-only, non-fatal).

## Product identity

- Name: **VANTYX LINUX 47 — Solus Edition**
- Base: Solus 2026-04-18, rolling, eopkg
- Desktop: **GNOME 49 (Wayland, GDM) — the primary line since 2026-11-27**
  with the VANTYX "Liquid Glass" look (Blur My Shell + Vitals + Dash to
  Dock, Papirus icons, Vantyx-Pointer cursor, Vantyx-Glass GTK theme);
  the original Xfce (X11) flavor remains fully supported
- Palette (from DESIGN-SYSTEM.md):
  - OBSIDIAN `#090A0D` deepest surface
  - GRAPHITE `#14161B` primary dark surface
  - TITANIUM `#B9BEC8` secondary text/detail
  - FROST `#F4F5F7` primary text/light surface
  - ELECTRIC `#77A9FF` accent
  - ELECTRIC_DEEP `#3B6FD4` light-theme accent
  - SILVER `#E9EBEF` soft light surface
- Wallpapers: VANTYX Abyss (dark, default), Frost (light), Monolith,
  Ember, Tide, Aurora, Obsidian, Halo — 8 deterministic variants, SAME
  visual design as VANTYX LINUX 45
- Logo: same VANTYX dot-matrix wordmark
- Boot thing: same Plymouth "script" theme (wordmark + 5 electric progress
  dots), ported to `/usr/share/plymouth/themes/vantyx/`

## Hard rules

1. **No new applications.** The overlay contains ONLY configuration, themes,
   wallpapers, icons, and branding files. No packages are added or removed.
2. **No previous-generation distro tooling anywhere** — no kickstart, no
   mock, no rpm; the build pipeline is pure squashfs-tools + xorriso +
   rsync + loop mounts.
3. Keep the Solus eopkg repositories and system update flow untouched.
4. The boot chain must stay byte-compatible where possible: kernel, initrd,
   EFI binaries, isolinux binaries are copied UNMODIFIED. Only text configs
   (isolinux.cfg, systemd-boot loader entries) and the squashfs content change.
5. SAFE_BOOT (TUI fix): the volume id is NOT changed — the stock
   configs keep referencing `CDLABEL=SolusLiveXfce` byte-identically.

## Tree layout contract (who writes what)

```
VANTYX-SOLUS-47/
├── README.md                        (lead)
├── BUILD.md                         (4-c)
├── LICENSE                          (lead, done)
├── VERSION                          (lead, done)
├── Makefile                         (4-c)
├── build-vantyx-solus.sh            (4-c) host-side wrapper (bash, for WSL)
├── docker-build-iso.sh              (4-c) in-container entry
├── assets/generate.py               (4-a) deterministic PNG generator
├── overlay/                         (4-a, 4-b)
│   ├── etc/os-release               (4-a)
│   ├── etc/issue                    (4-a)
│   ├── etc/plymouth/plymouthd.conf  (4-a)
│   ├── usr/lib/plymouth/plymouthd.defaults       (4-a)
│   ├── usr/share/plymouth/themes/vantyx/{vantyx.plymouth,vantyx.script}  (4-a)
│   ├── usr/share/themes/Vantyx-Glass/…           (4-b)
│   ├── etc/xdg/xfce4/xfconf/xfce-perchannel-xml/*.xml  (4-b)
│   ├── etc/lightdm/lightdm.conf.d/50-vantyx.conf (4-b)
│   ├── etc/lightdm/lightdm-gtk-greeter.conf      (4-b)
│   ├── etc/lightdm/slick-greeter.conf            (4-b)
│   └── etc/skel/.config/xfce4/…                  (4-b)
├── boot-iso/                        (4-c)
│   ├── isolinux/isolinux.cfg
│   └── efi/loader/loader.conf + entries/vantyx-*.conf
├── scripts/                         (4-c)
│   ├── common.sh, fetch-base-iso.sh, remaster-iso.sh, verify-iso.sh,
│   ├── boot-qemu-uefi.sh, boot-qemu-legacy.sh
│   └── stage-assets.sh  (places generated PNGs into overlay-staging + iso tree)
├── tests/                           (4-d)
│   ├── deep-audit.py, verify-source.sh, run-180-rounds.sh, README.md
└── documentation/                   (lead; DESIGN-SYSTEM.md ported)
```

### assets/generate.py output contract (4-a implements; 4-c consumes)

`python3 assets/generate.py --out DIR [--self-test]` produces, deterministically:

```
DIR/backgrounds/vantyx/abyss-2560x1440.png    VANTYX Abyss wallpaper
DIR/backgrounds/vantyx/frost-2560x1440.png    VANTYX Frost wallpaper
DIR/backgrounds/vantyx/monolith-2560x1440.png VANTYX Monolith wallpaper
DIR/backgrounds/vantyx/ember-2560x1440.png    VANTYX Ember wallpaper
DIR/backgrounds/vantyx/tide-2560x1440.png     VANTYX Tide wallpaper
DIR/backgrounds/vantyx/aurora-2560x1440.png   VANTYX Aurora wallpaper
DIR/backgrounds/vantyx/obsidian-2560x1440.png VANTYX Obsidian wallpaper
DIR/backgrounds/vantyx/halo-2560x1440.png     VANTYX Halo wallpaper
DIR/logos/vantyx-logo-48.png                  wordmark logos (opaque, obsidian bg)
DIR/logos/vantyx-logo-128.png
DIR/logos/vantyx-logo-256.png
DIR/logos/vantyx-logo-transparent-128.png     transparent-bg variants
DIR/logos/vantyx-logo-transparent-256.png
DIR/plymouth/vantyx-boot-logo.png             dot-matrix wordmark (RGBA)
DIR/plymouth/dot.png                          electric progress dot (RGBA)
DIR/plymouth/dot-dim.png                      graphite idle dot (RGBA)
DIR/isolinux/vantyx-bg-1024x768.png           ISOLINUX menu background (RGB)
```

`stage-assets.sh` (4-c) copies them into the ISO tree and ext4 overlay:
- `backgrounds/*` → rootfs `/usr/share/backgrounds/vantyx/`
- `logos/vantyx-logo-48.png` → rootfs `/usr/share/icons/hicolor/48x48/apps/vantyx-logo.png`
- `logos/vantyx-logo-256.png` → rootfs `/usr/share/icons/hicolor/256x256/apps/vantyx-logo.png`
- `logos/vantyx-logo-128.png` → rootfs `/usr/share/pixmaps/vantyx-logo.png`
- `plymouth/*` → rootfs `/usr/share/plymouth/themes/vantyx/`
- `isolinux/vantyx-bg-1024x768.png` → ISO tree `/isolinux/vantyx-bg.png`

### rootfs facts the build must probe at runtime (remaster-iso.sh)

Write findings to `rootfs-report.txt` in the build output:
- `/usr/lib64/plymouth/script.so` present? (plymouth script plugin)
- `/usr/sbin/plymouthd` or `/usr/bin/plymouthd` present?
- `/usr/share/lightdm/lightdm.conf.d/xfce_config.conf` present?
- lightdm greeter: `/usr/share/xgreeters/slick-greeter.desktop` vs
  `lightdm-gtk-greeter.desktop`
- XFCE version from `/usr/bin/xfce4-about --version`? (read-only: parse
  `strings`? NO — just record `/usr/share/xfce4/...` presence)
- `/home/live` exists? (then seed live-user xfconf from skel)
- free space in the ext4 (df -h after loop mount)

## XFCE configuration facts (VERIFIED against upstream sources 2026-11-25)

### xfwm4 button layout letters (src/frame.c getButtonFromLetter)
`C`=close, `H`=hide/minimize, `M`=maximize, `S`=shade, s`T`=stick, `O`=menu,
`|`=title separator. stock Xfce/Solus default (defaults/defaults): **button_layout = "O|SHMC"**, show_app_icon=false.

### xfwm4 theme asset matrix (themes/default in xfwm4 master)
PNG with alpha is the preferred format (loader order png/svg/xpm). Names:
- Sides: left/right/bottom-{active,inactive}.png (1px tiles)
- Corners: top-left/top-right/bottom-left/bottom-right-{active,inactive}.png
- Title segments: title-{1..5}-{active,inactive}.png
- Buttons: {menu,stick,shade,hide,maximize,close}-{active,inactive,prelight,pressed}.png
  (NOTE: minimize is **hide**; hover is **prelight**)
  plus toggled variants for {maximize,shade,stick}: -{toggled-active,toggled-inactive,toggled-prelight,toggled-pressed}.png
- themerc keys (from themes/default/themerc): active_text_color, active_text_shadow_color,
  inactive_text_color, inactive_text_shadow_color, button_offset, button_spacing,
  full_width_title, maximized_offset, title_horizontal_offset, title_vertical_offset_active,
  title_vertical_offset_inactive, title_shadow_active, title_shadow_inactive,
  shadow_delta_height, shadow_delta_width, shadow_delta_x, shadow_delta_y, shadow_opacity

### xfce4-panel position string (panel/panel-window.c: "p=%d;x=%d;y=%d")
XfceScreenPosition enum: NONE=0, NW_H=1, N=2, NE_H=3, NW_V=4, W=5, SW_V=6, NE_V=7,
E=8, SE_V=9, SW_H=10, **S=11 (bottom-center)**, SE_H=12, FLOATING_H/V.
Bottom dock panel: position = "p=11;x=0;y=0".

### Whisker Menu plugin xfconf properties (src/settings.cpp)
`/button-title` (string), `/button-icon` (string icon name, default
"org.xfce.panel.whiskermenu"), `/show-button-title` (bool, default false),
`/show-button-icon` (bool, default true). Set button-icon=vantyx-logo,
show-button-title=false.

### xfdesktop backdrop paths (src/xfdesktop-backdrop-manager.c)
Modern xfdesktop keys per-monitor by CONNECTOR NAME:
`/backdrop/screen0/monitor<CONNECTOR>/workspace0/{last-image,image-show,image-style}` —
the path segment is literally "monitor" + connector, e.g.
`/backdrop/screen0/monitoreDP-1/workspace0/last-image`.
XfceBackdropImageStyle (libxfce4ui): NONE=0, CENTERED=1, TILED=2, STRETCHED=3,
SCALED=4, **ZOOMED=5** (fills screen, keeps aspect), SPANNED=6.
Because connector names are hardware-dependent, the wallpaper is ALSO set at
login by an xdg-autostart script that reads the primary connector via xrandr
and writes the properties (xfdesktop repaints on xfconf property-changed).
Static XML covers common connectors as fallback (eDP-1, HDMI-1/2, DP-1/2,
VGA-1, Virtual-1).

### xfce4-power-manager channel keys (common/xfpm-config.h)
dpms-enabled (bool), dpms-on-ac-sleep (int), dpms-on-ac-off (int),
inactivity-on-ac (int), inactivity-sleep-mode-on-ac (int),
lock-screen-suspend-hibernate (bool).
"Screen not working / blanking" fix for live: dpms-enabled=false,
dpms-on-ac-sleep=0, dpms-on-ac-off=0, inactivity-on-ac=0,
inactivity-sleep-mode-on-ac=0, lock-screen-suspend-hibernate=false.

### xsettings channel (standard, stable across 4.18-4.20)
/Net/ThemeName, /Net/IconThemeName, /Net/FontName, /Gtk/MonospaceFontName,
/Xft/Antialias, /Xft/Hinting, /Xft/HintStyle ("slight"), /Xft/RGBA ("rgb").

### xfwm4 channel (standard)
/general/theme, /general/use_compositing (bool), /general/button_layout,
/general/title_font (e.g. "Noto Sans Bold 10"), /general/show_app_icon.

### Addendum: assets/generate-theme.py (added by 4-b)

Deterministic xfwm4 theme generator (imports the canvas/PNG helpers from
assets/generate.py). Produces the 60 PNG Vantyx-Glass xfwm4 pixmaps
(6 side tiles, 8 corners, 10 title segments, 36 button pixmaps - exact
filenames per the "xfwm4 theme asset matrix" above) at build time;
scripts/stage-assets.sh stages them into the rootfs theme directory.
The overlay tree itself ships no binaries.

## Addendum 2: the transformation engine (added 2026-11-26)

The kit ships a full transformation engine (`engine/vantyx`) used BOTH by
end users on installed Solus systems and by the ISO remaster:

- Modules: `assets`, `gnome`, `desktop`, `apps`, `plymouth`, `grub`,
  `branding`, `lightdm` — each with `vx_mod_<name>_apply` +
  `vx_mod_<name>_validate` (the `gnome` module also carries
  `vx_mod_gnome_uninstall` for the reversible GDM flip; the restore and
  uninstall commands call per-module `vx_mod_<name>_uninstall` hooks when
  defined). The GNOME flavor runs `assets gnome apps plymouth grub
  branding`; the Xfce flavor runs every module.
- State: `/var/lib/vantyx/manifest.tsv` (path, installed sha256, module,
  backup id); backups: `/var/backups/vantyx/<id>/{INFO,MANIFEST.tsv,files/}`
  with ROOT-RELATIVE paths (so staged roots and installed systems share
  one layout).
- `--root DIR` staged mode: no root needed, compatibility assertions
  relaxed (the remaster feeds it the real Solus rootfs); `ROOT=/` live
  mode requires EUID 0 and REFUSES non-Solus targets.
- Idempotency contract (QA round 13): re-apply never creates a second
  backup set (`vx_backup_resume` adopts the set recorded in
  `var/lib/vantyx/state.conf`), never re-captures managed files, and
  produces a byte-identical tree.
- Restore conflict logic: current sha == original sha → already original;
  current sha == installed sha (from the kit manifest) → ours, safe to
  replace; anything else is a user modification → conflict unless
  `--force`.

## Addendum 3: application branding mechanism

Overrides are written to `/usr/local/share/applications/<same basename>`
which shadows `/usr/share/applications` through the XDG data-dir
precedence (`/usr/local/share` before `/usr/share`). The generator
(`branding/branding-apply.py`, driven by `branding/branding-table.tsv`)
copies every functional key verbatim (Exec, TryExec, MimeType, Categories,
StartupNotify, StartupWMClass, actions), drops localized
Name/GenericName/Comment entries from the main group so the VANTYX name
wins in every locale, and marks outputs `X-Vantyx-Override=true`.

## Addendum 4: GRUB theme strategy

The live medium boots via ISOLINUX + systemd-boot; GRUB only exists on
installed systems (written by the official installer). The theme
(`grub/vantyx/theme.txt` + generated background + generated pf2 font) is
activated by the engine: deploy → `GRUB_THEME=` in `/etc/default/grub`
(idempotent replace) → regenerate via the probed distro tool
(`grub2-mkconfig` / `grub-mkconfig`). Theme grammar uses ONLY properties
verified in the GRUB 2.12 gfxmenu sources: component types `boot_menu`,
`label`, `progress_bar`; unknown types abort the whole theme, so nothing
else is used. The pf2 font ("Vantyx Dot 16") is generated against the
font-loader contract extracted from `grub-2.12/grub-core/font/font.c`
(sections FILE/NAME/FAMI/WEIG/PTSZ/MAXW/MAXH/ASCE/DESC/CHIX/DATA;
CHIX offsets point at absolute file offsets AFTER the DATA section
header; 1-bpp bitmaps packed continuously MSB-first; every glyph <=
MAXW/MAXH or the loader drops the font).

## Addendum 5: verified xfconf enum storage

xfce4-terminal, xfce4-notifyd and thunar store ENUM settings as STRING
NICKS (verified in each upstream's set_property: enums are transformed to
strings before xfconf_channel_set_property). Our channels therefore ship
e.g. `background-mode="transparent"`, `notify-location="top-right"`,
`misc-tab-position="bottom"`, `scrolling-bar="none"`. Terminal channel
keys are FLAT (`/font-name`), thunar keys are FLAT (`/misc-*`),
notifyd keys are flat (`/notify-location`).

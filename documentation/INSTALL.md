# VANTYX LINUX 47 (Solus Edition) — Installation Guide

This guide covers every supported way to use the kit, from a quick
desktop transformation to the full bootable ISO build.

- Target system: **Solus 4.9 Serenity, Xfce flavor, x86_64**
- Everything else (package manager, repositories, installer, applications)
  is preserved untouched by design.
- Need to go back? See `documentation/RECOVERY.md`.

---

## 1. What the kit contains

```
VANTYX-SOLUS-47/
├── engine/            the transformation engine (CLI, 7 modules)
├── gui/               the VANTYX Control GUI (GTK3)
├── branding/          application rename system (.desktop overrides)
├── grub/vantyx/       GRUB theme (theme.txt + font + background)
├── overlay/           every static configuration file
├── assets/            deterministic generators (wallpapers, icons,
│                      cursors, plymouth + isolinux + grub art, pf2 font)
├── scripts/           ISO pipeline: fetch → extract → transform → rebuild
├── tests/             deep audit + the 18 QA rounds
└── documentation/     this guide, design system, recovery, QA report
```

---

## 2. Transform an installed Solus system (CLI)

The kit has two flavors: **GNOME** (the primary line, the default) and
**Xfce**. On a Solus Xfce system the GNOME flavor installs the full
GNOME 49 stack alongside Xfce via eopkg, makes **GDM** the login and
applies the VANTYX defaults — everything below is the same flow, only
the module set differs (`--desktop gnome`, the default, or
`--desktop xfce`).

### Step 0 — sanity check (no root needed)

```bash
bash engine/vantyx doctor
```

Confirms: Solus detected, desktop stack detected (GNOME / Xfce / both),
python3 available (eopkg ships it), plymouth script plugin present,
grub2-mkconfig available, disk space for the GNOME install, eopkg repo
index state. Every missing piece is reported with the exact fix.

### Step 1 — the transformation (root)

```bash
sudo bash engine/vantyx apply
```

The engine:

1. runs the pre-flight ("first checks if everything is correct"),
2. detects the target (refuses non-Solus systems),
3. takes a full backup of every file it will change
   (`/var/backups/vantyx/<id>/`),
4. applies the modules in order:
   - GNOME flavor: `assets → gnome → apps → plymouth → grub → branding`
   - Xfce flavor: `assets → desktop → apps → plymouth → grub →
     branding → lightdm`,
5. validates each module,
6. writes `/var/log/vantyx/last-report.txt` plus a timestamped log.

### What the GNOME flavor does in one run (the user-visible story)

1. **Pre-flight** — Solus identity, eopkg present, ~2.5 GiB free under
   `/usr`, repository index, network for the extensions, the VANTYX
   assets; any problem aborts BEFORE anything is changed.
2. **Install** — `eopkg install` of the verified GNOME 49 package set
   (gnome-shell, gnome-session, **gdm**, control center, Tweaks,
   Nautilus, Ptyxis, portals, adw-gtk3, fonts...). Extension Manager
   and fastfetch ride along in their OWN best-effort transactions —
   a missing name warns, never fails the transform.
3. **Session gate** — the login is flipped to GDM ONLY after the gate
   proves a GNOME session can start (wayland session file +
   gnome-session present). This is the anti-black-screen contract; the
   previous display manager is recorded FIRST for a perfect restore.
4. **Defaults** — the dconf system-default cascade: Papirus icons,
   Vantyx-Pointer cursor, Vantyx-Glass GTK theme, Noto Sans + Hack,
   prefer-dark, the Abyss wallpaper — for users AND the GDM greeter.
   GNOME Shell itself is never modified; users can override anything.
5. **Extensions** — Blur My Shell, Vitals and Dash to Dock are
   downloaded from extensions.gnome.org against the RUNNING shell
   version, enabled for the graphical user, and Dash to Dock gets the
   macOS-style defaults (bottom, fixed) while Blur My Shell gets the
   frosted-panel preset.
6. **Live sync** — on a running graphical session the defaults are
   pushed live (icons, cursor, wallpaper) so you see the change without
   logging out.

Options:

| Option | Meaning |
|---|---|
| `--modules assets,desktop,apps` | run only these modules |
| `--user NAME` | also seed the desktop config into NAME's home (only files the user does not already have) |
| `--dry-run` | print every action, write nothing |
| `--yes` | skip the confirmation prompt |
| `--verbose` | log every installed file |

### Step 2 — log out and back in

GNOME flavor: log out, pick **GNOME** at the (new) GDM login screen —
or keep Xfce, both stay in the session picker; nothing is removed.
The theme, icons, cursor, wallpaper and the dock extensions apply at
login. The boot splash changes on the next reboot.

Xfce flavor: the session picks up the theme, dock panel, icons, cursor,
terminal and notification settings at login. The boot splash changes
on the next reboot. The GRUB menu changes after the grub module
regenerated `grub.cfg` (check the report; if the engine could not run
`grub2-mkconfig`, it prints the exact one-liner to run).

### Step 3 — verify

```bash
bash engine/vantyx validate    # module-by-module consistency check
bash engine/vantyx status      # what is installed, where the backup is
bash engine/vantyx report      # the last transformation report
bash engine/vantyx logs        # tail of the newest log
```

### The GRUB theme on installed systems

The engine deploys the theme to the active GRUB directory (probed:
`/boot/grub2` or `/boot/grub`) and adds `GRUB_THEME="…/themes/vantyx/theme.txt"`
to `/etc/default/grub`, then regenerates the configuration with the
distribution's own `grub2-mkconfig`. Boot entries, recovery entries and
other-OS entries are produced by that standard pipeline and are never
hand-edited by the kit. If anything in the theme cannot load, GRUB falls
back to its console menu — booting is never affected.

---

## 3. Transform via the GUI

```bash
sudo eopkg it python3-gobject      # once
python3 gui/vantyx-gui.py          # or: make gui
```

"VANTYX Control" provides buttons for every engine command: diagnose,
transform (with a module checklist and the GNOME/Xfce flavor selector),
validate, status, report, logs, restore, uninstall, ISO build and ISO
verification. Privileged actions go through `pkexec` (install `polkit`
if it is missing); without any polkit agent the GUI points you at the
CLI instead of running anything.

---

## 4. Build the bootable VANTYX ISO

The ISO builder takes the **official Solus GNOME ISO** (the default
flavor) or the official Solus **Xfce** ISO, applies the exact same
engine transformation to the live root filesystem and rebuilds a
bootable hybrid ISO (BIOS + UEFI).

Requirements (any of):

- Docker or Podman on Linux (recommended — everything prepared), or
- a Solus host with `xorriso`, `squashfs-tools`, `rsync`, `e2fsprogs`,
  `mtools`, root privileges.

### Docker (fastest path)

```bash
bash build-vantyx-solus.sh          # or: make remaster
```

The wrapper runs `docker-build-iso.sh` in a prepared container. The
pipeline (logged stage by stage into the work dir):

1. **fetch** — downloads/verifies the official base ISO (cached;
   resumable; SHA-256 checked),
2. **extract** — xorriso extraction of the ISO9660 tree,
3. **unsquash** — unpacks the outer squashfs to `rootfs.img` (ext4),
4. **layout** — rebuilds the ISO tree with Rock Ridge names,
5. **assets** — generates + verifies every visual asset,
6. **rootfs-mount** — loop-mounts the ext4, probes facts, grows if tight,
7. **engine** — runs `engine/vantyx apply --root …` (the same engine as
   on an installed system) and ships the kit at `/usr/share/vantyx/kit`,
8. **resquash** — rebuilds `LiveOS/squashfs.img` (zstd),
9. **efi-edit** — swaps the systemd-boot entries inside the FAT ESP
   image (mtools/loop mount),
10. **isolinux-cfg** — installs the VANTYX BIOS boot menu,
11. **build-iso** — xorriso hybrid build (BIOS El Torito + UEFI),
12. **verify** — `verify-iso.sh` + SHA-256 checksum,
13. **qemu** — optional smoke boot when qemu is installed.

Output: `vantyx-iso-out/VANTYX-SOLUS-47-GNOME-x86_64.iso` (+ `.sha256`,
`rootfs-report.txt`, `engine-apply.log`). The Xfce flavor produces
`VANTYX-SOLUS-47-x86_64.iso` (`make remaster-xfce`).

### Manual (no docker), on a Solus host

```bash
sudo env VANTYX_OUT="$PWD/vantyx-iso-out" \
     VANTYX_WORK=/var/tmp/vantyx-work \
     VANTYX_CACHE="$PWD/vantyx-iso-out" \
     bash scripts/remaster-iso.sh
```

### Boot test

```bash
make test-qemu-uefi      # UEFI boot smoke test
make test-qemu-legacy    # BIOS boot smoke test
```

### After installing the ISO to disk

The installed system already carries the complete VANTYX experience. One
 finishing step may be needed for the bootloader look:

```bash
sudo bash /usr/share/vantyx/kit/engine/vantyx apply
```

This activates the GRUB theme against the freshly installed bootloader
(everything else is already applied and is re-confirmed idempotently).
Keep the kit on disk: `vantyx restore` / `uninstall` stay available, and
re-running `apply` after a Solus base update restores any identity file
the update overwrote.

---

## 5. Package manager guarantees

- **eopkg is never touched.** No repository files, no package database,
  no eopkg binary are modified. The GNOME flavor ADDS packages through
  eopkg itself (the verified Solus GNOME 49 set + best-effort
  Extension Manager / fastfetch) — nothing is ever installed behind
  the package manager's back, and lightdm is never removed (Xfce stays
  bootable from the GDM session picker).
- The Xfce flavor adds or removes nothing. It ships configuration,
  themes and generated assets only — nothing compiled, nothing
  downloaded except the official base ISO for the remaster.
- Application renaming uses `.desktop` overrides in
  `/usr/local/share/applications`, which shadow the package-owned files
  in `/usr/share/applications` (XDG data dir precedence). Removing an
  override file instantly restores the stock entry; `eopkg upgrade`
  keeps working exactly as before.

---

## 6. What each module changes

| Module | Content |
|---|---|
| `assets` | Vantyx-Glass GTK3/4 + xfwm4 theme (60 pixmaps), wallpapers (Abyss / Frost / Monolith / Ember / Tide / Aurora / Obsidian / Halo), Vantyx-Pointer cursors, VANTYX hicolor icons, plymouth theme images, wallpaper seed helper |
| `gnome` | The GNOME line: pre-flight, GNOME 49 install via eopkg (Xfce systems), session gate + **GDM as the login**, the dconf system-default cascade (icons / cursor / GTK / fonts / dark / Abyss wallpaper) + the GDM greeter keyfile, probed shell favorites, the three curated extensions (Blur My Shell, Vitals, Dash to Dock) with the macOS dock + frosted panel defaults, live sync |
| `desktop` | (Xfce flavor) xfconf channels: dock panel (bottom, 48 px, alpha glass), whisker menu with the VANTYX logo, macOS traffic-light window buttons, compositing, DPMS never-blank fix, transparent VANTYX terminal, glass notifications (top-right), Thunar, Super key → menu, wallpaper autostart, skel + per-user seeding |
| `apps` | .desktop overrides: VANTYX Files / Terminal / Launcher / Settings / Text / Viewer / Media / Power / About (Xfce AND GNOME app ids) + clutter hides |
| `plymouth` | theme activation via `/etc/plymouth/plymouthd.conf` + the Solus stateless defaults file, integration probes |
| `grub` | VANTYX GRUB theme (background, dot-matrix pf2 font, menu + progress styling), `GRUB_THEME` registration, distro-native regeneration |
| `branding` | os-release (`ID=vantyx`, `ID_LIKE=solus`), issue, motd, terminal welcome, the working system-wide fastfetch config, kit docs |
| `lightdm` | (Xfce flavor) slick-greeter and lightdm-gtk-greeter configs (VANTYX wallpaper + theme); lightdm.conf/autologin untouched |

Full visual specification: `documentation/DESIGN-SYSTEM.md`.

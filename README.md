# VANTYX LINUX 47 — Solus Edition

**ENGINEERED FOR ABSOLUTE CONTROL.**

This directory (`VANTYX-SOLUS-47/`) contains the complete, tested
transformation kit that turns a clean **Solus 4.9 Serenity** installation
into **VANTYX LINUX 47 (Solus Edition)** — and builds bootable VANTYX ISOs
from the official Solus ISOs. **The GNOME flavor is the primary line
from 2026-11-27 on** (`VANTYX_DESKTOP=gnome`, the default everywhere);
the original Xfce flavor stays fully supported (`VANTYX_DESKTOP=xfce`).
On an Xfce Solus system the engine installs the full **GNOME 49** stack
alongside Xfce, flips the login to **GDM** (guarded by a session gate),
applies the VANTYX defaults through the official dconf system-default
cascade — GNOME Shell itself is never modified — and installs the three
curated extensions **Blur My Shell, Vitals and Dash to Dock**.

The base operating system stays Solus: eopkg, the official repositories,
the installer and every shipped application are preserved untouched.
The GNOME stack is installed through eopkg itself (documented, verified
package set, fully reversible); the kit transforms only the user-facing
system — desktop, themes, icons, cursor, fonts-in-use, application
names, boot splash, bootloader menu and system identity — into a cohesive
VANTYX experience: **Liquid Glass × Nothing OS × macOS**, built on the
same dot-matrix visual identity as the previous VANTYX generation.

## What is inside

| Component | What it does |
|---|---|
| `engine/` | The transformation engine: `vantyx` CLI with 8 modules (assets, desktop, **gnome**, apps, plymouth, grub, branding, lightdm), detection, backups, restore/uninstall, validation, reports. Works on installed systems and on staged roots (`--root`). |
| `assets/` | Deterministic generators (stdlib-only Python): 8 wallpapers, logo family, app icons, Vantyx-Pointer cursor theme, xfwm4 glass pixmap matrix, plymouth art, ISOLINUX/GRUB backgrounds, the Vantyx Dot `.pf2` GRUB font. Byte-identical output, self-testing. |
| `overlay/` | Every static configuration: the GNOME dconf cascade (defaults + GDM greeter + profiles), xfconf channels (dock panel, glass window buttons, terminal, notifications, Thunar, shortcuts), greeters, plymouth config, the working `/etc/fastfetch/config.jsonc`, os-release, welcome script, skel. |
| `branding/` | Safe application renaming via `.desktop` overrides in `/usr/local/share/applications` — VANTYX Files / Terminal / Launcher / Settings / Text / Viewer / Media / Power / About for BOTH the Xfce and the GNOME apps — with Exec/MimeType preservation asserted. |
| `grub/vantyx/` | The GRUB theme: background, dot-matrix font, styled menu + progress bar (grammar verified against GRUB 2.12 sources). |
| `gui/` | "VANTYX Control" (GTK3): point-and-click for every engine command incl. the flavor selector, ISO build/verify and rollback. |
| `scripts/` | The ISO pipeline: fetch → extract → transform (via the engine) → rebuild squashfs (boot chain kept stock: SAFE_BOOT) → hybrid xorriso build → verification → QEMU smoke tests. Two flavors: the official Solus **GNOME** ISO (primary line) and the official Solus **Xfce** ISO. |
| `tests/` | `deep-audit.py` (~1490 static assertions, 23 families incl. `gnome-config`), `run-18-rounds.sh` (the 20 QA rounds with real work), `iso-probe.py` (live probe of the official ISO), `jsonc-check.py` (the fastfetch config). |
| `documentation/` | INSTALL, TROUBLESHOOTING, RECOVERY, DESIGN-SYSTEM, GROUND-TRUTH, QA-REPORT, CHANGELOG. |

## Quick start

```bash
# --- GNOME flavor (primary line) ------------------------------------------
bash engine/vantyx doctor            # probe the system first ("first
                                     # checks if everything is correct")
sudo bash engine/vantyx apply       # GNOME 49: installs the stack when
                                     # the system is an Xfce Solus, makes
                                     # GDM the login, applies the VANTYX
                                     # dconf defaults + the 3 extensions
# log out and pick GNOME (or keep Xfce - both stay in the session menu)

# build the bootable GNOME ISO (docker) - the default flavor
make remaster                        # produces vantyx-iso-out/VANTYX-SOLUS-47-GNOME-x86_64.iso
make verify                          # verify boot equipment + checksum

# --- classic Xfce flavor (fully supported) --------------------------------
sudo bash engine/vantyx apply --desktop xfce
make remaster-xfce                   # produces vantyx-iso-out/VANTYX-SOLUS-47-x86_64.iso
make verify-xfce

# or use the GUI
sudo eopkg it python3-gobject && python3 gui/vantyx-gui.py
```

Rollback at any time: `sudo bash engine/vantyx restore latest` (or
`uninstall` — it also re-points the login back to the display manager
that owned it before VANTYX). Every change is backed up with its
original and recorded in a manifest; see `documentation/RECOVERY.md`.

## Guarantees

1. **Solus stays Solus underneath.** eopkg, repositories and installer
   are untouched; the GNOME flavor adds GNOME through eopkg itself
   (the VERIFIED Solus GNOME 49 package set) — never by hand, never
   outside the package manager, fully reversible.
2. **No black screens.** The GDM flip is guarded by a session gate
   (wayland session + gnome-session present, or nothing is flipped),
   the previous display manager is recorded first, and restore /
   uninstall re-point the login back. lightdm is never removed —
   Xfce stays bootable from the GDM session picker.
3. **GNOME Shell stays stock.** All VANTYX values ride the official
   dconf system-default cascade; users can override anything from
   Settings / Tweaks. Nothing is locked.
4. **Application renaming is non-destructive** — XDG `.desktop`
   overrides, never package files; removing an override restores the
   stock entry instantly.
5. **Boot safety** — kernel/initrd/EFI/ISOLINUX binaries are copied
   UNMODIFIED by the remaster; the volume id stays the official one;
   GRUB gets a theme + `GRUB_THEME` only, regenerated by the distro's
   own `mkconfig`; a failed theme load degrades to the console menu,
   never to an unbootable system.
6. **Everything is reversible** — full backup sets, manifest tracking,
   conflict-aware restore, display-manager re-pointing, verified by QA
   rounds 12 and 19.
7. **Nothing is faked** — 20 automated QA rounds run real commands on
   synthetic Solus roots and probe the real ISO; results live in
   `documentation/QA-REPORT.md`.

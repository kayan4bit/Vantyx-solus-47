# VANTYX LINUX 47 (Solus Edition) — Recovery, Rollback & Uninstall

Nothing the kit changes is a one-way door. Every file the engine touches
is either (a) backed up with its original content, or (b) a kit-created
file recorded in the manifest. This document explains every recovery
path, from a single file to a full system identity restore.

---

## 1. The safety model

| Concept | Location (installed system) |
|---|---|
| Kit manifest (every managed file + its installed SHA-256) | `/var/lib/vantyx/manifest.tsv` |
| Backup sets (originals of everything the kit overwrote) | `/var/backups/vantyx/<id>/` |
| Backup set index (path, kind, original SHA-256) | `/var/backups/vantyx/<id>/MANIFEST.tsv` |
| Backup copies of the original files | `/var/backups/vantyx/<id>/files/…` |
| Logs + last report | `/var/log/vantyx/` |

The FIRST time the kit overwrites a file, its original is captured. Later
re-applies see identical content and do not re-capture — the backup set
always holds the true pre-VANTYX original. Kit-created files (themes,
icons, overrides, welcome script) are recorded as `created` so a restore
removes them again.

Kinds of disaster the model handles:

- a module fails mid-run → nothing is half-installed beyond that module;
  the manifest tells you exactly what landed, `restore` reverses it,
- you change your mind → full rollback in one command,
- a Solus update overwrites a branded file → re-run `apply` (idempotent).

---

## 2. Roll back everything

```bash
sudo bash engine/vantyx restore latest
```

- restores every original the kit replaced,
- removes every kit-created file (themes, icons, cursors, overrides, the
  shipped kit copy),
- prunes now-empty kit directories,
- refuses to clobber files YOU modified since apply (it lists them) —
  decide per file or force:

```bash
sudo bash engine/vantyx restore latest --force
```

Then log out and back in (desktop) and reboot (boot splash / GRUB).

To restore an OLDER backup explicitly:

```bash
ls /var/backups/vantyx/
sudo bash engine/vantyx restore <backup-id>
```

## 3. Roll back single modules

Backups are content-keyed, not module-keyed, so a per-module rollback is
a targeted manifest filter. Examples:

```bash
# undo ONLY the system identity (os-release, issue, motd, welcome)
awk -F'\t' '$3=="branding"{print $1}' /var/lib/vantyx/manifest.tsv
# → inspect the listed paths, then restore them from the backup set:
sudo cp -a "/var/backups/vantyx/<id>/files/etc/os-release" /etc/os-release 2>/dev/null || \
    sudo cp -a "/var/backups/vantyx/<id>/files/usr/lib/os-release" /usr/lib/os-release
```

Or surgically with xfconf (no files involved):

```bash
xfconf-query -c xfwm4 -p /general/button_layout -s "O|SHMC"  # stock buttons
xfconf-query -c xsettings -p /Net/CursorThemeName -s Breeze # stock cursor
xfconf-query -c xsettings -p /Net/ThemeName -s Qogir        # stock theme
xfconf-query -c xfce4-panel -p /panels -r -R                # stock panel
```

## 4. Uninstall completely

```bash
sudo bash engine/vantyx uninstall
```

= restore latest backup + remove every remaining managed file + prune
kit directories + clear `/var/lib/vantyx`. Backups are KEPT (you can
still inspect them); delete them manually when satisfied:

```bash
sudo rm -rf /var/backups/vantyx
```

`--force` behaves as in restore (overwrites user-modified files).

## 5. Plymouth and GRUB recovery (the boot path)

These two are special because they run before the desktop. Both have
belt-and-braces design, and both have manual recovery paths that do not
require the kit at all.

### Plymouth

```bash
# back to the stock theme
sudo sed -i 's/^Theme=vantyx$/Theme=spinner/' /etc/plymouth/plymouthd.conf 2>/dev/null
sudo rm -f /usr/lib/plymouth/plymouthd.defaults   # Solus stateless default takes over again
# or restore the originals the kit saved (ISO remaster work dir: backup/plymouthd.defaults.orig)
```

`plymouthd` falls back to a text splash for ANY invalid theme — a broken
theme file cannot stop the boot. If the boot ever shows verbose text
instead of a splash, check `splash` on the kernel cmdline
(`cat /proc/cmdline`) — the kit never removes it.

### GRUB

The kit only adds `GRUB_THEME=` to `/etc/default/grub` and deploys a
theme directory. Full manual recovery (works even if the kit vanished):

```bash
# 1. remove the theme reference
sudo sed -i '/GRUB_THEME=/d' /etc/default/grub
# 2. (optional) remove the theme files
sudo rm -rf /boot/grub2/themes/vantyx /boot/grub/themes/vantyx
# 3. regenerate the stock configuration
sudo grub2-mkconfig -o /boot/grub2/grub.cfg    # or /boot/grub/grub.cfg
```

The original `/etc/default/grub` and `grub.cfg` are also in the backup
set (`files/etc/default/grub`, `files/boot/grub2/grub.cfg`).

**Boot entries** (Solus, recovery, Windows dual-boot) are never written
by the kit — they come from `grub2-mkconfig` + os-prober. If entries
disappear after ANY regeneration, that is the host distro's os-prober
behavior (check `/etc/default/grub` for `GRUB_DISABLE_OS_PROBER`), not
the theme.

### The live ISO / USB

The ISO's bootloader chain (ISOLINUX + systemd-boot) is byte-preserved
except for the text boot menus; if a VANTYX ISO misbehaves, the official
Solus ISO boots identically and the kit can be re-applied to a new
remaster. The shipped rootfs keeps its own engine + backup set, so
`sudo /usr/share/vantyx/kit/engine/vantyx restore latest` works on an
installed-from-ISO system too.

## 6. Validation after any recovery

```bash
bash engine/vantyx validate        # 0 problems = consistent state
bash engine/vantyx status          # shows what is still installed
grep -c VANTYX /etc/os-release     # 0 = identity fully reverted
```

## 7. If the engine itself is broken

The engine is a set of plain bash modules — any failure is visible in
`/var/log/vantyx/` and every manual path above needs nothing but core
utilities (cp, rm, sed, grub2-mkconfig, xfconf-query). The kit never
installs binaries into `/usr/bin`, never adds packages, and never edits
files outside its manifest — so there is no scenario where removing
`/var/lib/vantyx`, `/var/backups/vantyx` and `/usr/share/vantyx`
directory trees leaves the system anything other than stock Solus.

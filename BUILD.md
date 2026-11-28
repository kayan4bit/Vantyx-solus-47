# Building VANTYX LINUX 47 (Solus Edition)

This document describes how to turn the official Solus Xfce ISO into the
VANTYX 47 live ISO on a Windows + WSL machine (or any Linux with docker).

The build is a pure **remaster**: no packages are added or removed, no
installer recipes, no build-system of the base distribution. The pipeline is
`xorriso` + `squashfs-tools` + `rsync` + loop mounts, wrapped in a
privileged `ubuntu:24.04` container so the host machine stays clean.

---

## 1. Requirements

| Requirement | Why |
|---|---|
| Docker Desktop (Windows) or any docker/podman on Linux | the build runs in a container |
| ~25 GB free disk | base ISO (3.6 GB) + unpacked rootfs (~10 GB) + rebuilt squashfs + output ISO |
| 30-90 minutes | dominated by the 3.6 GB download (once), squashfs unpack and re-compress |
| Internet (first run only) | download of the base ISO from downloads.getsol.us |

Optional: `QEMU_TEST=1` needs an extra ~500 MB of container packages and
gives you automated boot tests (see section 6).

---

## 2. One-command build (Windows + WSL)

Extract the `VANTYX-SOLUS-47` folder somewhere, e.g. `C:\Users\you\Downloads\`.
Then, in **PowerShell**:

```powershell
cd C:\Users\you\Downloads\VANTYX-SOLUS-47
wsl bash build-vantyx-solus.sh
```

That is the whole build. On plain Linux (or from inside a WSL shell) it is:

```bash
cd ~/Downloads/VANTYX-SOLUS-47
./build-vantyx-solus.sh
```

The wrapper:

1. verifies docker (or falls back to podman, `DOCKER=podman`),
2. runs `ubuntu:24.04` with `--privileged` (loop mounts) and bind mounts:
   - `<the extracted folder>:/src` (the source tree),
   - `<the folder>/vantyx-iso-out:/out` (outputs **and the base ISO cache**),
   - passes `--device /dev/kvm` if it exists (faster QEMU tests),
3. executes `bash /src/docker-build-iso.sh` inside, which installs the
   toolchain (squashfs-tools, xorriso, rsync, curl, python3, file,
   util-linux, e2fsprogs) and runs `scripts/remaster-iso.sh`.

To also run the automated boot tests at the end of the build:

```powershell
wsl bash -c "cd C:\Users\you\Downloads\VANTYX-SOLUS-47 && QEMU_TEST=1 bash build-vantyx-solus.sh"
```

Re-runs are fast where it matters: the work directory is wiped, but the
base ISO stays cached in `vantyx-iso-out/` and is only re-downloaded if its
SHA-256 stops matching the pinned value for the selected flavor in
`scripts/common.sh` (`059c6718...` for the GNOME base, `a3085fa5...` for
the Xfce base).

---

## 3. What happens in each stage

Flavor selection: `VANTYX_DESKTOP=gnome` (default; remasters the official
Solus **GNOME** ISO into `VANTYX-SOLUS-47-GNOME-x86_64.iso`) or
`VANTYX_DESKTOP=xfce` (remasters the official Solus **Xfce** ISO into
`VANTYX-SOLUS-47-x86_64.iso`). Both keep the boot chain stock (SAFE_BOOT)
and differ only in the engine's module set.

`scripts/remaster-iso.sh` is the pipeline; each stage logs with a
`[stage]` prefix. Facts below are verified against the real base ISO
(see `documentation/GROUND-TRUTH.md`).

1. **preflight** - root + tool checks; the work dir (`/var/tmp/vantyx-work`)
   is wiped so every run is reproducible from a clean slate.
2. **fetch** - downloads `Solus-Xfce-Release-2026-04-18.iso`
   (3,804,708,864 bytes) with curl resume/retry, or reuses the cached copy;
   verifies the pinned SHA-256 (hard failure on mismatch). If `gpg` is
   available it additionally tries to verify Solus' `.sha256sum.sign`
   (best effort, never fatal).
3. **extract** - `xorriso -osirrox on -indev <iso> -extract / <work>`.
   The base ISO is plain ISO9660 (no Rock Ridge/Joliet), so names come out
   uppercase 8.3 (`BOOT/KERNEL.`, `LIVEOS/SQUASHFS.IMG`, `ISOLINUX/...`).
4. **unsquash** - `unsquashfs` the outer squashfs (3 inodes:
   `/`, `/LiveOS/`, `/LiveOS/rootfs.img`). `rootfs.img` is the ext4 root
   filesystem of the live session.
5. **layout** - constructs the new lowercase tree: `boot/kernel`,
   `boot/initrd.img`, `efi.img`, `isolinux/` (all `.c32` modules +
   `isolinux.bin` + `isohdpfx.bin`, lowercased; the stale `BOOT.CAT` and the
   original `ISOLINUX.CFG` are dropped), plus an empty `LiveOS/` placeholder.
   All boot-chain files are copied **unmodified**.
6. **assets** - `scripts/stage-assets.sh` runs both deterministic
   generators (`assets/generate.py` + `assets/generate-theme.py`), verifies
   the full contract (13 core files + 60 xfwm4 pixmaps + 29 cursor files)
   and stages the one asset that lives in the ISO9660 tree itself:
   `iso-new/isolinux/vantyx-bg.png`. The ROOTFS content is installed by the
   engine (next stage), which reuses this staged tree via
   `VANTYX_ASSET_STAGE`.
7. **rootfs-mount** - loop-mounts the ext4, writes `rootfs-report.txt`
   (probe list: plymouth script plugin, plymouthd, lightdm config, greeter,
   xfce, `/home/live`, free space). If the ext4 has less than 512 MiB free
   it is grown offline: `truncate -s +512M`, `e2fsck -fy`, `resize2fs`
   (ext4 grows offline on the image file directly), then re-mounted.
8. **engine** - runs the SAME transformation engine that ships in the kit:
   `engine/vantyx apply --root <mount> --yes` installs all seven modules
   (assets, desktop, apps, plymouth, grub, branding, lightdm), records a
   manifest at `/var/lib/vantyx/manifest.tsv` and keeps the original files
   it replaced under `/var/backups/vantyx/` (so an installed system can run
   `vantyx restore` against the shipped backup set). Then:
   - the kit tree (engine + assets + branding + grub + overlay + VERSION)
     is shipped at `/usr/share/vantyx/kit` for post-install use;
   - the GRUB theme is staged to `/boot/grub2/themes/vantyx` (or
     `/boot/grub`) and `GRUB_THEME` is appended to `/etc/default/grub`
     when present, so the installer-written bootloader picks it up;
     `/usr/share/grub/themes/vantyx` carries the engine's data copy;
   - in-rootfs verification (themes, wallpapers, cursors, plymouth,
     identity, manifest, overrides, kit) runs BEFORE the expensive
     re-squash - a broken transformation fails the build here, loudly;
   - if `/usr/lib64/plymouth/script.so` is missing, the plymouth enable
     symlinks are removed and the stock `plymouthd.defaults` is restored
     (log-only fallback, boot always works);
   - if `/home/live` exists, the skel `.config` defaults are seeded into it
     (chowned to the live user) so the autologin session gets the VANTYX
     Xfce defaults;
   - best-effort chroot: bind `/dev /proc /sys`, run
     `gtk-update-icon-cache -f /usr/share/icons/hicolor`, unbind. Every
     step is `|| true` - this can never fail the build.
9. **resquash** - `mksquashfs` the tree back into `LiveOS/squashfs.img`
   with `-comp zstd -b 1048576 -noappend -no-recovery`: standard zstd,
   1 MiB blocks (same block size as the original), fresh filesystem.
10. **efi-edit** - loop-mounts `efi.img` (FAT16 "SOLUSESP", 4 KiB clusters,
    ~246 MiB, nearly full) and swaps only the systemd-boot text config:
    `loader/loader.conf` + the three `loader/entries/vantyx-*.conf`
    (replacing the `solus*.conf` entries, deleted first because the FAT is
    nearly full). The EFI binaries, kernel and initrd copies inside the
    ESP stay byte-identical. If the FAT mount fails the build **warns and
    continues** - the ISO still boots UEFI, only with the old menu titles.
11. **isolinux-cfg** - SAFE_BOOT verification gate: the ORIGINAL Solus
    `isolinux.cfg` ships unchanged (BIOS + UEFI boot behave exactly like
    the official ISO). The VANTYX look starts inside the rootfs.
12. **build-iso** - `xorriso -as mkisofs` with Rock Ridge + rationalized
    permissions, `-iso-level 3`, volume id **`SolusLiveGNOME`** for the GNOME flavor / **`SolusLiveXfce`** for the Xfce flavor (official ids, SAFE_BOOT), BIOS El Torito
    (`-b isolinux/isolinux.bin -c isolinux/boot.cat -no-emul-boot
    -boot-load-size 4 -boot-info-table`), the isohybrid MBR
    (`-isohybrid-mbr isolinux/isohdpfx.bin`), and the UEFI El Torito entry
    (`-eltorito-alt-boot -e efi.img -no-emul-boot -isohybrid-gpt-basdat`)
    so the same image boots BIOS CD, UEFI CD and USB sticks.
    Every flag is documented in a comment directly above the call.
13. **verify** - writes `<iso>.sha256` and runs `scripts/verify-iso.sh`
    (see section 7).
14. **qemu** - optional: if qemu (and OVMF, for UEFI) is installed, the two
    boot smoke tests run (best effort; failures are loud warnings, not
    build failures).
15. **done** - prints the summary, sizes and next steps.

All mounts are registered and unmounted by an EXIT trap, so a failure at
any stage leaves **no leftover loop mounts**.

---

## 4. Output files

Everything lands in `vantyx-iso-out/`:

| File | Content |
|---|---|
| `VANTYX-SOLUS-47-x86_64.iso` | the bootable hybrid live ISO (~3.5-4 GB) |
| `VANTYX-SOLUS-47-x86_64.iso.sha256` | its SHA-256 checksum |
| `rootfs-report.txt` | probe report of the base rootfs + build decisions |
| `Solus-Xfce-Release-2026-04-18.iso` | the cached base ISO (reused, do not delete unless you want a re-download) |

---

## 5. Writing to USB and boot expectations

Write the ISO to a whole device (not a partition) - from WSL `/dev/sdX` is
the USB stick as seen by Linux; double-check the device name first:

```bash
dd if=vantyx-iso-out/VANTYX-SOLUS-47-x86_64.iso of=/dev/sdX bs=4M status=progress oflag=direct
```

On Windows you can also use Rufus (DD mode) or balenaEtcher with the ISO
file.

**What you see when it boots:**

- **BIOS/legacy**: after ~5 s the ISOLINUX vesamenu (1024x768, VANTYX
  background) auto-boots "Start VANTYX LINUX 47"; press a key during the
  countdown to reveal the menu (live / nomodeset / verbose debugging /
  boot from local drive).
- **UEFI**: systemd-boot shows a 4 s timeout, then boots the
  "VANTYX LINUX 47 (Solus Edition)" entry (nomodeset and debug entries are
  in the menu).
- **Live session**: LightDM autologins as user `live` into an Xfce
  (X11) session with the VANTYX Abyss wallpaper, Qogir-derived look and
  the VANTYX dot-matrix identity. The Solus installer (available from the
  live session) installs the real system to disk.

---

## 6. QEMU smoke tests

Two scripts, both usable standalone and invoked automatically by the
pipeline when qemu is present:

```bash
make test-qemu-legacy               # SeaBIOS: ISOLINUX El Torito path
make test-qemu-legacy ISO=... QEMU_TIMEOUT=1200
bash scripts/boot-qemu-uefi.sh vantyx-iso-out/VANTYX-SOLUS-47-x86_64.iso 300
```

Each test has two phases:

1. **Firmware boot**: boots the ISO through real firmware (OVMF for UEFI,
   SeaBIOS for legacy) headless (`-display none`), soaks for the timeout
   (default 300 s), then presses the ACPI power button via the QEMU
   monitor. PASS = survived the soak and powered off - proves the El
   Torito entry, bootloader config, kernel, initrd and live root all work.
2. **Serial console validation**: boots the kernel + initrd *extracted
   from the built ISO* with the live cmdline (plus `console=ttyS0` and
   without `quiet splash`, so the serial log is not silent). PASS = the
   serial log shows `root=live:CDLABEL=SolusLiveXfce` and systemd reaching
   the graphical/multi-user target, and no kernel panic. This proves dracut
   actually mounts **our** rebuilt squashfs.

Notes:

- In the container, install qemu with the one-shot env:
  `QEMU_TEST=1 bash build-vantyx-solus.sh` (installs `qemu-system-x86` +
  `ovmf`; OVMF is required for the UEFI test, detected automatically).
- Without `/dev/kvm` (the default in Docker Desktop) QEMU falls back to
  TCG emulation, which is slow: use `QEMU_TIMEOUT=1200` (make) or
  `VANTYX_QEMU_TIMEOUT=1200` (scripts).
- Neither phase proves pixel output (no display attached); the boot menus
  and splash must be eyeballed on real hardware or with an interactive
  `qemu-system-x86_64 -cdrom <iso>`.

---

## 7. Verification

```bash
make verify
bash scripts/verify-iso.sh vantyx-iso-out/VANTYX-SOLUS-47-x86_64.iso
```

Checks (each prints PASS/FAIL; any FAIL exits non-zero):

- file exists, size sane;
- volume id is `SolusLiveXfce` (official) (`xorriso -pvd_info`);
- El Torito BIOS entry (`-b isolinux/isolinux.bin`), catalog
  (`-c isolinux/boot.cat`), EFI entry (`-e/--efi-boot efi.img`) and the
  isohybrid MBR (via `-report_el_torito as_mkisofs` / `-report_system_area`);
- presence of `/boot/kernel`, `/boot/initrd.img`, `/efi.img`,
  `/isolinux/isolinux.bin`, `/isolinux/vantyx-bg.png`,
  `/LiveOS/squashfs.img` and sane sizes (`xorriso -find -size`);
- the `.sha256` file matches a recomputed hash;
- the squashfs magic `hsqs` at byte 0 of `/LiveOS/squashfs.img`
  (`xorriso -extract_cut`, no full extraction needed).

Additionally `make verify-source` runs the source-tree contract checks
(`tests/`, deliverable 4-d).

---

## 8. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `mount: permission denied` during loop-mount of rootfs/efi.img | container not privileged. The wrapper passes `--privileged`; if you run the container by hand, add it. |
| `e2fsck` exits >= 4 | the ext4 inside the base squashfs is damaged (broken download that still matched size, or corrupt cache). Delete `vantyx-iso-out/Solus-Xfce-*.iso` and rebuild. |
| FAT mount of `efi.img` fails (WARN, build continues) | seen on hosts with unusual loop-device limits. The ISO still boots; only the UEFI menu titles stay Solus. Re-run the build in a clean privileged container. |
| Squashfs re-compression is slow | zstd at its default level on ~10 GB is CPU-bound (10-40 min typical). It uses all cores automatically. |
| `curl` download keeps failing | check network/proxy; the fetcher resumes partial files and retries 3x per run. A wrong-hash cached file is auto-deleted and re-downloaded. |
| QEMU test times out under Docker | TCG without KVM. Use `QEMU_TIMEOUT=1200`, or run `make test-qemu-legacy` on the host/WSL where qemu is installed. |
| Two builds produce different ISO bytes | expected: mksquashfs stamps creation time and xorriso records timestamps; content is identical. For bit-reproducible experiments pin `mksquashfs -mkfs-time/-all-time` and xorriso `--modification-date`/`SOURCE_DATE_EPOCH` - intentionally not done here. |
| `die: required tools not found` | you ran `remaster-iso.sh` outside the container. Use the wrapper, or install the tool list from `docker-build-iso.sh` manually. |

---

## 9. Rebrand boundaries (what is intentionally NOT changed)

The remaster changes branding, boot menus and the squashfs content only.
The following stay **exactly** as Solus ships them:

- **the kernel** (`6.18.21-333.current`) and **initrd** - byte-identical
  copies, merely renamed to `boot/kernel` / `boot/initrd.img`;
- **EFI binaries** - `EFI/Boot/BOOTx64.EFI` (systemd-boot), `grubx64.efi`,
  `mmx64.efi` and the Secure Boot certificate inside `efi.img`;
- **ISOLINUX binaries** - `isolinux.bin`, `isohdpfx.bin`, all `.c32`
  modules (only the text config and background change);
- **the package system** - eopkg repositories, repository keys and the
  system update flow are untouched: a VANTYX live system updates exactly
  like a Solus system;
- **the installer** - the Solus installer and its payloads are unmodified;
- **no packages are added or removed** - the overlay contains only
  configuration, themes, wallpapers, icons and branding files
  (GROUND-TRUTH hard rule 1).

The only functional changes are: the ISO9660 volume id
(the base image volume id stays the OFFICIAL `SolusLiveXfce` (SAFE_BOOT: the boot chain is not rewritten), consistently referenced by every boot
config as `root=live:CDLABEL=SolusLiveXfce`), the re-squashed LiveOS image
(standard zstd, 1 MiB blocks, carrying the VANTYX configuration), and the
boot menu text files.

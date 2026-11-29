# VANTYX GNOME audit fixes

This patched source tree was checked after changes.

## Fixes

- GNOME extensions now have a staged-root installer for the remastered ISO. It downloads compatible versions for the GNOME Shell version in the base ISO and installs them system-wide under `/usr/share/gnome-shell/extensions`; the generated dconf default enables only extensions that were actually installed. The live-system path still installs to the selected graphical user's home.
- The staged GNOME session gate now also checks for a GDM systemd unit and GDM executable before flipping the display manager.
- The extension ZIP installer rejects path-traversal archive entries before extraction.
- The host build wrapper now prints the correct GNOME/Xfce ISO name and base-ISO cache filename.
- Executable permissions were restored on shell entry points and shell scripts.

## Build commands (Linux or WSL with Docker available)

From the extracted `VANTYX-SOLUS-47` source directory:

```bash
chmod +x build-vantyx-solus.sh docker-build-iso.sh engine/vantyx scripts/*.sh
VANTYX_DESKTOP=gnome QEMU_TEST=1 ./build-vantyx-solus.sh
```

`QEMU_TEST=1` requests the project's boot smoke tests. These are boot checks, not a full graphical login/pixel test. A real hardware boot and GNOME login must still be tested. The ISO output is expected at:

```text
vantyx-iso-out/VANTYX-SOLUS-47-GNOME-x86_64.iso
```

## Validation performed in this audit

- `bash -n` on build/remaster/engine shell scripts: PASS
- `python3 -m py_compile` on installer and test Python files: PASS
- `tests/deep-audit.py`: PASS, 1,394 assertions, 0 errors, 0 warnings
- `tests/run-18-rounds.sh`: rounds 1–7 printed passing checks; execution stalled during round 8 and timed out twice. The full suite is therefore **not confirmed**.
- No real ISO build, QEMU graphical test, or laptop boot was performed.

Extension downloads require network access during the remaster build and may be skipped if EGO lookup/download fails or no compatible extension version exists. In that case the ISO remains buildable/bootable, but install extensions after first GNOME login using Extension Manager.


## Follow-up GNOME desktop defaults
- Set GNOME window titlebar button layout to `:minimize,maximize,close` via system dconf defaults.
- Added validation so the GNOME module fails validation if this titlebar layout is absent.
- The staged-root extension installer already attempts system-wide installation of Blur My Shell, Vitals, and Dash to Dock; it is best-effort and can skip downloads if network or GNOME Shell compatibility prevents install.

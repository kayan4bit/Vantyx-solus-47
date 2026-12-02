# VANTYX NEXUS

**The agentic desktop system for VANTYX Linux 47 (Solus Edition).**

BUILD FOR ENGINEERING. POWERED BY INTELLIGENCE.

VANTYX NEXUS lets you delegate real work to AI agents that operate your
computer under explicit permissions: plan a development task, execute
approved commands, write files in approved folders, request an independent
review from a second model — and monitor, pause, approve or stop all of it
from your Android phone. When NEXUS is disabled, the computer remains a
normal, fully usable Linux machine.

This directory integrates NEXUS into the GNOME-audited VANTYX-SOLUS-47 kit
(see `../PATCH-NOTES-GNOME-AUDIT.md`). Nothing existing was removed.

## Modules

| Module | Path | What it is |
|---|---|---|
| NEXUS CORE | `core/` | Zero-dependency Python daemon for Solus. systemd **user** service, localhost-only, same `nexus-v1` API as the web center. |
| WEB CONTROL CENTER | `web/` | Full Next.js 16 source of the control center (the same app that runs this deployment): real engine, real provider calls, real audit trail, responsive Android-companion UI + PWA. Ships complete in the release zip. |
| ANDROID COMPANION | `android/` | Real signed APK (`android/release/vantyx-nexus-v1.0.0.apk`) + complete source + reproducible build script + CI workflow. Native pairing, WebView control center, native device-authenticated EMERGENCY STOP. |
| DOCUMENTATION | `docs/` | Architecture, security model, install, troubleshooting, release notes. |

## The three deployments

1. **Web control center (the live instance)** — the engine runs inside
   the Next.js app; GLM is wired through the local `z-ai-web-dev-sdk`
   gateway and works out of the box. OpenAI and Anthropic activate when
   you save their API keys (real calls, real statuses).
2. **NEXUS CORE on Solus** — install `core/`, enable the user service,
   drop provider keys in `~/.config/vantyx-nexus/providers/*.key`.
3. **Android companion** — install the APK, point it at your control
   center URL, pair with the 6-digit code. The panic button is a native,
   device-authenticated emergency stop that works even if the web view is
   stuck.

All three speak the same `nexus-v1` contract, so any client can drive any
deployment.

## Quick starts

NEXUS CORE on Solus:

```sh
cd nexus/core
./install-solus.sh
systemctl --user enable --now vantyx-nexus
curl http://127.0.0.1:7420/api/nexus/health
```

Android companion: `nexus/android/release/vantyx-nexus-v1.0.0.apk`
(rebuild it yourself with `nexus/android/build-apk.sh` or the CI workflow
at `.github/workflows/build-apk.yml`).

The complete integrated kit (GNOME-audited base + the 21 recovered files
+ the full NEXUS tree including the web source and the signed APK) is the
release zip `VANTYX-NEXUS-SOLUS-47-v1.0.0.zip`, downloadable from the web
control center's Overview section.

## Honesty policy

This system never fakes state. Provider statuses come from real
connection tests; command output is real stdout/stderr with exit codes;
file writes are real and hash-tracked; unavailable capabilities report as
unavailable; unconfigured providers cause honest skips and failures, never
simulated success.

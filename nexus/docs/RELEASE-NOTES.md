# VANTYX NEXUS — Release Notes v1.0.0

**VANTYX NEXUS 1.0.0** — first integrated release for
VANTYX Linux 47 (Solus Edition).

BUILD FOR ENGINEERING. POWERED BY INTELLIGENCE.

## What shipped

**NEXUS WEB CONTROL CENTER** (Next.js 16 + TypeScript + Prisma/SQLite)
- Nine sections: Overview, AI Providers, Agents, Active Tasks, Desktop
  Control, Remote Devices, Security, Activity History, Settings — all
  driven by real backend state, no simulated indicators.
- VANTYX "Liquid Glass x Nothing" interface: obsidian/graphite/carbon
  surfaces, glass cards, dot-matrix hero, single Electric accent,
  monospace instrument numerics. Responsive: sidebar on desktop, bottom
  tab bar on phones. PWA (manifest + service worker).
- Real engine: GLM planning (strict JSON plans, one retry, honest
  failures), approval gates on every command/file step, allow-listed
  command execution with live output capture, workspace-confined file
  writes with SHA-256 tracking, Claude review (real call when
  configured; honest skip otherwise), ChatGPT delegation (depth-capped),
  GLM summaries from real results.
- Providers: Z.ai via local SDK gateway (works out of the box), OpenAI
  and Anthropic via official APIs with user keys — per-provider real
  connection tests with honest error mapping.
- Security: levels 1–4, emergency stop (local + header + remote),
  full audit trail with secret masking and JSON export, file-change
  tracking, allowed-directories management, honest capability report.
- Devices: 6-digit one-time pairing codes (hashed, 15-min TTL), one-time
  tokens (hashed), last-seen tracking, instant revocation.
- Recovery: interrupted tasks are re-queued honestly on restart.

**NEXUS CORE** (Python 3.10+, stdlib only, Solus user service)
- Same nexus-v1 contract as the web center; binds 127.0.0.1:7420.
- systemd user unit (never autostarts without explicit enable), honest
  no-key failures, key files (0600) instead of a key database.
- 16/16 stdlib unit tests (permission boundaries, traversal rejection,
  allow-list matching, audit masking).

**ANDROID COMPANION** (org.vantyx.nexus)
- A real, signed APK built in this release: ~107 KB, minSdk 24,
  targetSdk 34, INTERNET permission only.
- Native pairing screen (server URL + 6-digit code), full control
  center in a hardened WebView, native status strip, and a native
  device-authenticated EMERGENCY STOP that works even if the web view
  is unresponsive. Revoked devices drop to re-pair automatically.
- Reproducible manual build script (`build-apk.sh`) and a GitHub
  Actions workflow that builds the APK in CI.

**DOCUMENTATION** — architecture, security model, install guide,
troubleshooting guide, these release notes.

## Verified in this release (actually executed)

- Dev server boot, lint clean (0 errors / 0 warnings).
- `GET /api/nexus/health`, `overview` with real CPU/load/memory values.
- GLM provider test: real gateway call, 611 ms, correct echo.
- Full task lifecycle: GLM planned (4 steps, strict JSON) → approval
  gate held execution → `ls -la` executed for real (exit 0, real
  output) → STATUS.md genuinely written (436 B, SHA-256 tracked) →
  review honestly skipped (Claude unconfigured) → summary generated
  from real results.
- Emergency stop: cancelled active tasks, preserved logs; clear works.
- Device pairing + verification: one-time code and token issuance.
- Python core: py_compile clean, 16/16 tests, daemon boot, health,
  overview, honest no-key task failure, panic/clear, pair+verify.
- APK: compiled, dexed, linked, aligned, signed (apksigner verify OK),
  served and downloadable (HTTP 200, 107,329 bytes).

## Known limitations (honest)

- The web control center deployment executes commands and file
  operations only; the full desktop adapter (window management, AT-SPI
  accessibility reading) activates in NEXUS CORE on a real Solus
  desktop session — capabilities are detected and reported truthfully
  on every host.
- Review/delegation require OpenAI/Anthropic keys; without them these
  steps are honest skips.
- The APK is signed with a demo keystore for this release; production
  deployments must replace it (the build script documents this).
- Multi-agent delegation depth is capped at 1 by design in v1.

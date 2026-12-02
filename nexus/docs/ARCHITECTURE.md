# VANTYX NEXUS — Architecture

## Overview

```
Android companion ──┐                         ┌─ GLM (Z.ai)      orchestrator
                   │  nexus-v1 REST contract │
Web control  ──────┼────────────────────────►│  NEXUS CORE      task engine
center (Next.js)   │  X-Nexus-Token (device) │  (web engine or  permission gate
                   │                         │   python daemon) audit + panic
Browser (owner) ───┘                         └─ Claude (Anthropic) reviewer
                                                ChatGPT (OpenAI)   architect
```

Two interchangeable implementations of the same contract:

- **web control center** (Next.js 16, TypeScript, Prisma/SQLite): the
  engine lives in `web/src/lib/nexus/` — `engine.ts` (state machine),
  `providers.ts` (adapters), `permissions.ts` (levels/allow-list/path
  containment), `audit.ts`, `bootstrap.ts`. 21 REST route handlers under
  `web/src/app/api/nexus/**`.
- **NEXUS CORE** (Python 3.10+, stdlib only): `core/nexusd.py` (HTTP
  router + SQLite), `core/engine.py`, `core/providers.py`,
  `core/permissions.py`, `core/desktop.py`, `core/audit.py`. Runs as an
  unprivileged systemd user service bound to 127.0.0.1:7420.

## Task lifecycle

```
queued → planning → awaiting_approval ⇄ executing → reviewing → completed
                      (approval gate)                      ↘ failed
pause/cancel reachable at every active state; panic cancels everything.
```

1. **Planning** — GLM receives the instruction and must answer with a
   strict JSON plan (`title`, `summary`, `steps[]` with kind
   command/file/analysis). One retry; unparseable output fails the task
   honestly and the raw response is preserved in the step log.
2. **Approval gate** — every `command` and `file` step creates an
   ApprovalRequest. Nothing executes before the owner (or a paired
   device) decides. Expired approvals (15 min) skip the step.
3. **Execution** — commands run tokenized, without a shell, against a
   read-only allow-list, with timeouts and output capture; file writes
   are confined to explicitly approved directories (realpath containment,
   traversal/symlink escape rejected) and recorded with SHA-256.
4. **Review** — if the Anthropic provider is configured, Claude receives
   the execution record and returns PASS / PASS WITH NOTES / FAIL.
   If it is not configured, the review step is an honest skip.
5. **Summary** — GLM writes the completion summary from the real results.

## Multi-agent rules

- GLM orchestrates; Claude reviews; ChatGPT handles delegated
  architecture steps (only when its provider is configured).
- Delegation depth cap = 1, action budget = 25 steps per task, one task
  executing at a time (configurable) — loop prevention by construction.
- Agents can never raise another agent's permission level; every level-4
  operation requires explicit approval without exception.

## Remote security

- The core binds to localhost only — no public control port, ever.
- Remote access through an encrypted channel the user controls
  (SSH tunnel / WireGuard / Tailscale).
- Devices pair with a one-time 6-digit code (15-minute TTL, shown once,
  stored as SHA-256). The issued token is returned exactly once and
  stored hashed; revocation is instant.
- No hardcoded credentials anywhere; API keys are stored locally
  (web: local SQLite; core: 0600 key files) and never rendered back to
  clients or written to logs (masked).

## Emergency stop (panic)

`POST /api/nexus/emergency-stop` — local or device-authenticated remote:

1. Stops accepting new tasks (423 responses).
2. Cancels every active task at its next checkpoint.
3. Preserves all logs and file-change records.
4. Returns the files changed during the session.
5. Never touches unrelated system processes.

Clearing requires an explicit confirmation and is fully audited.

## Solus integration

NEXUS CORE is a user service (`systemctl --user enable --now
vantyx-nexus`); it never autostarts by itself and never modifies LightDM,
networking, audio, graphics, boot, or any system file. The desktop
adapter detects the real session (Wayland/X11) and available tools
(xdg-open, gio, busctl, gdbus, wmctrl, pyatspi) and reports capabilities
honestly. AT-SPI accessibility access is optional and degrades cleanly.

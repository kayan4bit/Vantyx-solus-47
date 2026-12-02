# VANTYX NEXUS — Security Documentation

## Permission levels (explicit, enforced)

| Level | Name | Allowed |
|---|---|---|
| 1 | Read-only | Task status, approved logs, system information |
| 2 | Limited desktop control | Open applications, switch windows, approved desktop operations |
| 3 | Developer access | Explicitly approved project folders, file edits, approved development commands |
| 4 | Administrator | System-wide changes — **every operation requires explicit user approval** |

Enforcement is in code, not policy text: `permissions.ts` /
`permissions.py` validate levels, commands, and paths on every call.
Steps whose level exceeds the task's level are rejected.

## Safeguards (all implemented)

- **Emergency stop** — local button + header (always visible) + native
  Android panic strip + REST endpoint. Cancels active tasks, preserves
  logs, reports changed files, rejects new tasks until cleared.
- **Action audit log** — every action by every actor (user, agent,
  device, system) recorded with level and outcome; exportable as JSON.
- **File-change tracking** — path, created/modified, bytes, SHA-256 per
  change; survives restarts.
- **Configurable allowed directories** — absolute paths only; agents
  cannot write anywhere else (realpath containment defeats `..`,
  symlink escapes and absolute-path tricks).
- **No unrestricted shell** — commands are tokenized and run without a
  shell; metacharacters (`;&|><\`$(){} newline`) are rejected outright;
  only read-only inspection commands pass the allow-list
  (ls, cat, pwd, df, free, uptime, whoami, uname, echo, git
  status/log/diff/branch, node --version, python3 --version,
  bun --version). Timeouts and output caps enforced.
- **No silent privilege escalation** — approval gates cannot be bypassed
  by agents; one agent cannot raise another's permissions.
- **No automatic destructive operations** — nothing destructive is in
  the allow-list; destructive programs (rm, mkfs, dd, sudo, kill,
  systemctl, eopkg…) are denied by an explicit deny list.
- **No hidden persistence** — the Solus service autostarts only after
  the user runs `systemctl --user enable`. The web center runs only
  while its process runs. Nothing writes to boot, cron, or system dirs.
- **No credential exposure** — API keys live locally (SQLite for the web
  center; 0600 files for the core), are sent only to the provider's
  official endpoint, are never returned to clients (presence flag only,
  last-4 hint for devices), and are masked in every log line and export.
- **Untrusted-instruction handling** — file contents read by agents are
  never executed; prompt-injected instructions still hit the same
  approval gates and allow-lists; GLM's plan is constrained to the JSON
  schema and each step is re-validated at execution time by the engine,
  not trusted from the model.

## Remote security

- Localhost-only binding. No public port. No unauthenticated exposure.
- Device authentication: one-time 6-digit pairing code (SHA-256 stored,
  15-min TTL), one-time token (SHA-256 stored, last-4 hint), instant
  revocation, per-request `X-Nexus-Token` validation, `lastSeen` tracking.
- Transport encryption is the user's encrypted channel (SSH tunnel or
  VPN). The docs never recommend port-forwarding the control port.
- No hardcoded credentials; no default passwords; the demo keystore in
  `android/` is clearly marked and must be replaced for production
  signing (the build script generates one automatically).

## Attack surface notes

- The web center's `/api/nexus/*` routes treat requests without a device
  token as the local owner. This is safe only because the server binds
  to localhost / private sandbox networking; the Solus core makes this
  explicit by refusing any other bind address. Do not expose the Next.js
  app directly to the internet.
- Provider adapters call official endpoints only (api.openai.com,
  api.anthropic.com, api.z.ai) with user keys. No scraping, no auth
  bypass, no third-party proxies.

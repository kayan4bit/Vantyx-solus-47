# VANTYX NEXUS — Troubleshooting

Every fix below starts from an honest symptom — the system reports real
state, so start by reading what it tells you.

## Web control center

**Page loads but everything is empty / "Request failed"**
The API layer is down or the database is not initialized.
`curl http://localhost:3000/api/nexus/health` must return
`{"ok":true,...}`. If not: `bun run db:push`, then restart `bun run dev`
and check `dev.log` for errors.

**GLM tasks fail with "unparseable plan"**
GLM occasionally answers with prose despite the strict-JSON system
prompt. The engine retries once; if it fails twice, the task fails and
the raw response is preserved in the step log — this is honest behavior,
not a bug. Re-run the task; if it persists, simplify the instruction.

**"z-ai gateway unreachable" on provider test**
The local SDK gateway is transient — retry the test. If it stays down,
GLM planning will fail honestly; OpenAI/Anthropic (with your keys) are
unaffected.

**OpenAI/Anthropic test says "Invalid API key (401)"**
The key is wrong or revoked. Keys are stored locally — re-enter via AI
Providers. Status flips to OK only after a real successful call.

**Task stuck in awaiting_approval**
Approvals expire after 15 minutes and the step is skipped. Approve from
Overview, Tasks, Desktop Control or the Security section. If the server
was restarted mid-wait, the task recovers to queued on next boot
(`kickRecovery`).

**Task stuck in planning/executing after a crash/restart**
The bootstrap resets interrupted tasks to queued and re-kicks the
engine; a task that cannot proceed fails honestly with its reason.

**Commands always "BLOCKED: not in allow-list"**
By design. The allow-list is read-only inspection commands (see
SECURITY.md). Extend it only via code review of `permissions.ts` /
`permissions.py` — never by giving the agent a shell.

## NEXUS CORE (Solus)

**`systemctl --user status vantyx-nexus` shows failed**
Check `journalctl --user -u vantyx-nexus -e`. Common causes: Python
below 3.10 (upgrade: `sudo eopkg it python3`), missing
`~/.config/vantyx-nexus/config.json` (re-run `./install-solus.sh`).

**Tasks fail: "Z.ai provider key not configured"**
Create the key file: `nano ~/.config/vantyx-nexus/providers/zai.key`,
paste the key, `chmod 600` the file. Keys are read at call time — no
restart needed.

**Pairing code rejected**
Codes are one-time, valid 15 minutes, and must match a *pending* pairing
request. Generate a new one in the control center. If the device shows
"revoked", the token was revoked — re-pair.

**Android app shows OFFLINE**
The app must reach the server URL from the phone. Same Wi-Fi + correct
IP:port; outside your LAN use the SSH tunnel/VPN address. The health
check runs at startup and the status strip updates on main-frame errors.

**"Device revoked or unknown" (401)**
The token was revoked in Remote Devices (or the database was reset).
Re-pair the device.

## APK build

**d8 crashes with an R8 NullPointerException**
Use build-tools 35+ (`build-tools_r35_linux.zip`). The d8 in
build-tools 34.0.0 (R8 8.2.2-dev) crashes on javac-21 inner-class
attributes — this is a toolchain bug, documented in `build-apk.sh`.

**"javac: command not found"**
Install a JDK (Temurin 21 or your distro's `jdk` package). A JRE is not
enough.

**apksigner: "keystore tampered or password incorrect"**
The demo keystore password is `vantyx-nexus-release` (see build-apk.sh).
For production, generate your own keystore and keep it private.

## Emergency stop behavior

After activating panic: new tasks are rejected (423), the UI shows a
persistent banner, and clearing requires an explicit confirmation in
Security. If a task still shows an active state after panic, it will
cancel at its next checkpoint (approval waits poll every 1.5 s).

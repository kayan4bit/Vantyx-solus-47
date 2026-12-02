# VANTYX NEXUS — Installation Guide

Three installable pieces. All optional; the computer stays a normal
Linux machine without them.

## 1. Web control center (any Linux with Node/Bun)

Requirements: Node 20+ or Bun 1.1+.

```sh
cd nexus/web
bun install               # or npm install
bun run db:push           # creates the local SQLite database
bun run dev               # http://localhost:3000
```

- GLM works immediately via the z-ai-web-dev-sdk gateway.
- Enable OpenAI/Anthropic: AI Providers → save API key → Test Connection
  (real call, honest status).
- Installable as a PWA on Android (manifest + service worker included).
- Production: run behind your own reverse proxy on a private network or
  tunnel — never expose it directly to the internet.

## 2. NEXUS CORE on VANTYX Linux 47 (Solus)

Requirements: Solus with Python 3.10+ (no system packages needed —
stdlib only, zero dependencies).

```sh
cd nexus/core
./install-solus.sh                       # idempotent, user-level only
systemctl --user enable --now vantyx-nexus
curl http://127.0.0.1:7420/api/nexus/health
```

Provider keys (one key per file, mode 0600):

```sh
~/.config/vantyx-nexus/providers/zai.key        # Z.ai GLM
~/.config/vantyx-nexus/providers/openai.key     # OpenAI
~/.config/vantyx-nexus/providers/anthropic.key  # Anthropic
```

Configuration: `~/.config/vantyx-nexus/config.json` (port, workspace,
allowed directories, timeouts). Workspace: `~/Nexus-Workspace`.

Verify the tests:

```sh
cd nexus/core
python3 -m unittest discover -s tests -v
```

Uninstall:

```sh
systemctl --user disable --now vantyx-nexus
rm -f ~/.config/systemd/user/vantyx-nexus.service && systemctl --user daemon-reload
rm -rf ~/.local/share/vantyx-nexus ~/.config/vantyx-nexus
# ~/Nexus-Workspace is user data — NEXUS never deletes it.
```

## 3. Android companion

Install `nexus/android/release/vantyx-nexus-v1.0.0.apk` (real signed
build, ~107 KB). Then:

1. Web control center → **Remote Devices** → *Pair a device* → generate
   a 6-digit code.
2. Android app → enter the server URL (e.g. `http://192.168.1.20:3000`)
   and the code → **PAIR AND CONNECT**.
3. The app stores the device token locally; the native bottom strip
   shows ONLINE/OFFLINE and the **EMERGENCY STOP** button performs a
  device-authenticated stop.

Rebuild the APK yourself (no Android Studio needed):

```sh
# prerequisites: JDK 8+, Android build-tools 35, platform-34
cd nexus/android
SDK_BT=/path/to/build-tools SDK_PLATFORM=/path/to/android.jar ./build-apk.sh
```

Or let CI build it: `.github/workflows/build-apk.yml` produces a signed
APK artifact on every push and attaches it to releases on tags.

Remote access from outside your LAN: use an SSH tunnel
(`ssh -L 7420:127.0.0.1:7420 your-machine`) or your VPN (WireGuard /
Tailscale) — then point the app at the tunnel address. Never expose the
control port to the internet.

## Post-install checklist

- [ ] `GET /api/nexus/health` returns `{ok:true...}`.
- [ ] Overview shows real CPU/memory values for your machine.
- [ ] AI Providers: GLM status OK after Test Connection.
- [ ] Create a small task; confirm GLM's plan appears; approve a
      command step and see real output; confirm the file write shows in
      File changes with a SHA-256.
- [ ] Emergency stop cancels the task; clearing resumes operation.
- [ ] Pair the Android app; the panic button triggers a real stop.
- [ ] `python3 -m unittest discover -s tests` (core) passes 16/16.

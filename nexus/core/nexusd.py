#!/usr/bin/env python3
"""VANTYX NEXUS CORE — local orchestration daemon for VANTYX Linux 47 (Solus).

Zero-dependency (Python 3.10+, stdlib only). Runs as an unprivileged
systemd USER service, binds to 127.0.0.1 only, and implements the same
nexus-v1 REST contract as the NEXUS web control center, so the Android
companion and the web UI can drive either deployment.

Never autostarts until the user enables it:
    systemctl --user enable --now vantyx-nexus

Remote access is expected through an encrypted channel the user controls
(SSH tunnel or VPN). There is no public port and no hardcoded credential.
"""

import json
import os
import sqlite3
import sys
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import audit
import engine
import permissions
import providers
import desktop

VERSION = "1.0.0"
IMPLEMENTATION = "nexus-core-solus"

DATA_DIR = os.path.expanduser("~/.local/share/vantyx-nexus")
AUDIT_DIR = os.path.join(DATA_DIR, "audit")
DB_PATH = os.path.join(DATA_DIR, "nexus.db")
CONFIG_PATH = os.path.expanduser("~/.config/vantyx-nexus/config.json")

DEFAULT_CONFIG = {
    "bind": "127.0.0.1",
    "port": 7420,
    "workspace": "~/Nexus-Workspace",
    "allowed_directories": ["~/Nexus-Workspace"],
    "max_concurrent_tasks": 1,
    "command_timeout_ms": 10000,
    "default_permission_level": 2,
    "providers": {
        "zai": {"model": "glm-4.6"},
        "openai": {"model": "gpt-4o-mini"},
        "anthropic": {"model": "claude-sonnet-4-20250514"},
    },
}

# Loaded at import time so that engine/providers (which import nexusd as a
# module while nexusd.py runs as __main__) always see a fully initialized
# configuration — no double-import surprises. (Assignment happens after
# load_config() is defined, see below.)
CONFIG = None

ACTIVE_STATES = ("queued", "planning", "awaiting_approval", "executing", "reviewing", "paused")

_db_lock = threading.Lock()


# ----------------------------------------------------------------------
# Configuration and database
# ----------------------------------------------------------------------

def load_config():
    os.makedirs(os.path.dirname(CONFIG_PATH), exist_ok=True)
    if not os.path.exists(CONFIG_PATH):
        with open(CONFIG_PATH, "w", encoding="utf-8") as fh:
            json.dump(DEFAULT_CONFIG, fh, indent=2)
        os.chmod(CONFIG_PATH, 0o600)
        return DEFAULT_CONFIG
    with open(CONFIG_PATH, encoding="utf-8") as fh:
        user_cfg = json.load(fh)
    merged = json.loads(json.dumps(DEFAULT_CONFIG))
    merged.update(user_cfg)
    return merged


CONFIG = load_config()


def db():
    conn = sqlite3.connect(DB_PATH, timeout=10)
    conn.row_factory = sqlite3.Row
    return conn


def init_db():
    os.makedirs(DATA_DIR, exist_ok=True)
    os.makedirs(AUDIT_DIR, exist_ok=True)
    os.makedirs(os.path.expanduser(CONFIG["workspace"]), exist_ok=True)
    conn = db()
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS system_state (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            nexus_enabled INTEGER NOT NULL DEFAULT 1,
            panic_mode INTEGER NOT NULL DEFAULT 0,
            panic_at TEXT,
            booted_at TEXT DEFAULT (datetime('now')),
            version TEXT DEFAULT '1.0.0'
        );
        CREATE TABLE IF NOT EXISTS providers (
            key TEXT PRIMARY KEY,
            name TEXT, kind TEXT, enabled INTEGER DEFAULT 0,
            status TEXT DEFAULT 'not_configured', status_detail TEXT,
            default_model TEXT, last_tested_at TEXT, last_error TEXT
        );
        CREATE TABLE IF NOT EXISTS agents (
            key TEXT PRIMARY KEY, name TEXT, role TEXT, provider_key TEXT,
            model TEXT, description TEXT, status TEXT DEFAULT 'idle',
            tasks_completed INTEGER DEFAULT 0, tasks_failed INTEGER DEFAULT 0,
            enabled INTEGER DEFAULT 1
        );
        CREATE TABLE IF NOT EXISTS tasks (
            id TEXT PRIMARY KEY, title TEXT, instruction TEXT,
            status TEXT DEFAULT 'queued', permission_level INTEGER DEFAULT 2,
            assigned_agent_key TEXT, source TEXT DEFAULT 'user',
            plan TEXT, result TEXT, error TEXT, progress INTEGER DEFAULT 0,
            steps_done INTEGER DEFAULT 0, steps_total INTEGER DEFAULT 0,
            tokens_used INTEGER DEFAULT 0, actions_budget INTEGER DEFAULT 25,
            depth INTEGER DEFAULT 0, created_by TEXT DEFAULT 'local-owner',
            created_at TEXT DEFAULT (datetime('now')),
            started_at TEXT, finished_at TEXT
        );
        CREATE TABLE IF NOT EXISTS task_steps (
            id TEXT PRIMARY KEY, task_id TEXT, position INTEGER,
            agent_key TEXT, kind TEXT, title TEXT, content TEXT,
            status TEXT DEFAULT 'pending', created_at TEXT DEFAULT (datetime('now'))
        );
        CREATE TABLE IF NOT EXISTS approval_requests (
            id TEXT PRIMARY KEY, task_id TEXT, step_id TEXT, action TEXT,
            level INTEGER, payload TEXT, reason TEXT, status TEXT DEFAULT 'pending',
            decided_by TEXT, decided_at TEXT,
            created_at TEXT DEFAULT (datetime('now'))
        );
        CREATE TABLE IF NOT EXISTS audit_entries (
            id TEXT PRIMARY KEY, ts TEXT DEFAULT (datetime('now')),
            actor TEXT, category TEXT, level TEXT, action TEXT, detail TEXT,
            task_id TEXT, success INTEGER DEFAULT 1
        );
        CREATE TABLE IF NOT EXISTS devices (
            id TEXT PRIMARY KEY, name TEXT, platform TEXT DEFAULT 'android',
            status TEXT DEFAULT 'pending', pairing_code_hash TEXT,
            token_hash TEXT UNIQUE, token_hint TEXT, last_seen_at TEXT,
            created_at TEXT DEFAULT (datetime('now')), revoked_at TEXT
        );
        CREATE TABLE IF NOT EXISTS file_changes (
            id TEXT PRIMARY KEY, task_id TEXT, path TEXT, change_type TEXT,
            bytes INTEGER DEFAULT 0, hash TEXT,
            created_at TEXT DEFAULT (datetime('now'))
        );
        CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT);
        """
    )
    conn.execute(
        "INSERT OR IGNORE INTO system_state (id) VALUES (1)"
    )
    providers_seed = [
        ("zai", "GLM · Z.ai", "zai", 1, "not_tested", "Key file: ~/.config/vantyx-nexus/providers/zai.key", "glm-4.6"),
        ("openai", "ChatGPT · OpenAI", "openai", 0, "not_configured", "Key file: ~/.config/vantyx-nexus/providers/openai.key", "gpt-4o-mini"),
        ("anthropic", "Claude · Anthropic", "anthropic", 0, "not_configured", "Key file: ~/.config/vantyx-nexus/providers/anthropic.key", "claude-sonnet-4-20250514"),
    ]
    for row in providers_seed:
        conn.execute(
            "INSERT OR IGNORE INTO providers (key, name, kind, enabled, status, status_detail, default_model) VALUES (?,?,?,?,?,?,?)",
            row,
        )
    agents_seed = [
        ("glm", "GLM", "orchestrator", "zai", "glm-4.6",
         "Primary orchestrator: plans tasks, executes approved actions, coordinates the other agents."),
        ("claude", "Claude", "reviewer", "anthropic", "claude-sonnet-4-20250514",
         "Independent code and security reviewer. Receives completed artifacts from GLM for review."),
        ("chatgpt", "ChatGPT", "architect", "openai", "gpt-4o-mini",
         "Architecture and documentation specialist for design and planning support."),
    ]
    for row in agents_seed:
        conn.execute(
            "INSERT OR IGNORE INTO agents (key, name, role, provider_key, model, description) VALUES (?,?,?,?,?,?)",
            row,
        )
    ws = os.path.realpath(os.path.expanduser(CONFIG["workspace"]))
    conn.execute(
        "INSERT OR IGNORE INTO settings (key, value) VALUES ('allowed_directories', ?)",
        (json.dumps([ws]),),
    )
    conn.execute("INSERT OR IGNORE INTO settings (key, value) VALUES ('max_concurrent_tasks', '1')")
    conn.execute("INSERT OR IGNORE INTO settings (key, value) VALUES ('command_timeout_ms', ?)",
                 (str(CONFIG["command_timeout_ms"]),))
    conn.execute("INSERT OR IGNORE INTO settings (key, value) VALUES ('default_permission_level', ?)",
                 (str(CONFIG["default_permission_level"]),))
    conn.commit()
    conn.close()


def get_settings():
    conn = db()
    rows = conn.execute("SELECT key, value FROM settings").fetchall()
    conn.close()
    mapping = {r["key"]: r["value"] for r in rows}
    ws = os.path.realpath(os.path.expanduser(CONFIG["workspace"]))
    try:
        dirs = json.loads(mapping.get("allowed_directories", json.dumps([ws])))
    except json.JSONDecodeError:
        dirs = [ws]
    return {
        "allowed_directories": [os.path.expanduser(d) for d in dirs] or [ws],
        "max_concurrent_tasks": int(mapping.get("max_concurrent_tasks", "1") or 1),
        "command_timeout_ms": int(mapping.get("command_timeout_ms", "10000") or 10000),
        "default_permission_level": int(mapping.get("default_permission_level", "2") or 2),
    }


# ----------------------------------------------------------------------
# Device auth
# ----------------------------------------------------------------------

def check_device_token(token):
    if not token:
        return "local-owner"
    digest = providers.sha256hex(token)
    conn = db()
    row = conn.execute("SELECT id, status FROM devices WHERE token_hash = ?", (digest,)).fetchone()
    conn.close()
    if not row or row["status"] != "active":
        return None
    conn = db()
    conn.execute("UPDATE devices SET last_seen_at = datetime('now') WHERE id = ?", (row["id"],))
    conn.commit()
    conn.close()
    return f"device:{row['id'][:8]}"


# ----------------------------------------------------------------------
# API handlers
# ----------------------------------------------------------------------

def overview():
    conn = db()
    state = conn.execute("SELECT * FROM system_state WHERE id = 1").fetchone()
    provs = [dict(r) for r in conn.execute("SELECT * FROM providers ORDER BY key").fetchall()]
    for p in provs:
        p["has_key"] = providers.has_key(p["key"])
        p.pop("last_error", None)
    agents = [dict(r) for r in conn.execute("SELECT * FROM agents ORDER BY key").fetchall()]
    tasks = [dict(r) for r in conn.execute("SELECT status, COUNT(*) n FROM tasks GROUP BY status").fetchall()]
    counts = {r["status"]: r["n"] for r in tasks}
    active = sum(counts.get(s, 0) for s in ACTIVE_STATES)
    approvals = [dict(r) for r in conn.execute(
        "SELECT a.*, t.title task_title FROM approval_requests a JOIN tasks t ON t.id = a.task_id "
        "WHERE a.status = 'pending' ORDER BY a.created_at DESC LIMIT 5").fetchall()]
    entries = [dict(r) for r in conn.execute(
        "SELECT * FROM audit_entries ORDER BY ts DESC LIMIT 12").fetchall()]
    devices_active = conn.execute(
        "SELECT COUNT(*) n FROM devices WHERE status = 'active'").fetchone()["n"]
    conn.close()
    import platform as _platform
    return {
        "nexus": {
            "enabled": bool(state["nexus_enabled"]),
            "panicMode": bool(state["panic_mode"]),
            "panicAt": state["panic_at"],
            "bootedAt": state["booted_at"],
            "version": state["version"],
            "activeTaskCount": active,
            "agentsActive": active > 0,
        },
        "system": {
            "platform": f"{_platform.system()} {_platform.release()}",
            "hostname": _platform.node(),
            "cpu_count": os.cpu_count(),
            "load": list(os.getloadavg()),
            "mem_total": providers.mem_total(),
            "mem_free": providers.mem_available(),
            "process_uptime_sec": int(time.time() - START_TIME),
            "os_uptime_sec": int(time.time() - providers.boot_time()),
            "python_version": _platform.python_version(),
        },
        "providers": provs,
        "agents": agents,
        "tasks": {
            "activeCount": active,
            "queuedCount": counts.get("queued", 0),
            "completedCount": counts.get("completed", 0),
            "failedCount": counts.get("failed", 0),
            "cancelledCount": counts.get("cancelled", 0),
        },
        "approvals": {"pendingCount": len(approvals), "latest": approvals},
        "audit": entries,
        "devices": {"activeCount": devices_active},
        "settings": get_settings(),
    }


def create_task(body):
    instruction = (body.get("instruction") or "").strip()
    if len(instruction) < 4:
        return 400, {"error": "Instruction is required (min 4 characters)."}
    try:
        level = int(body.get("permissionLevel", 2))
    except (TypeError, ValueError):
        return 400, {"error": "permissionLevel must be 1-4."}
    if not permissions.validate_level(level):
        return 400, {"error": "permissionLevel must be 1-4."}
    conn = db()
    state = conn.execute("SELECT panic_mode, nexus_enabled FROM system_state WHERE id = 1").fetchone()
    if state["panic_mode"]:
        conn.close()
        return 423, {"error": "Emergency stop active — new tasks are rejected."}
    if not state["nexus_enabled"]:
        conn.close()
        return 423, {"error": "NEXUS is in standby."}
    task_id = uuid.uuid4().hex
    conn.execute(
        "INSERT INTO tasks (id, title, instruction, permission_level, assigned_agent_key, source) VALUES (?,?,?,?,?,?)",
        (task_id, instruction[:60], instruction[:2000], level, body.get("agentKey", "glm"), "user"),
    )
    conn.commit()
    conn.close()
    audit.write("user:local-owner", "task", "info", "task.created",
                f"Level {level} · {instruction[:120]}", task_id)
    threading.Thread(target=engine.run_task, args=(task_id,), daemon=True).start()
    return 201, {"task": {"id": task_id, "status": "queued"}}


def task_detail(task_id):
    conn = db()
    task = conn.execute("SELECT * FROM tasks WHERE id = ?", (task_id,)).fetchone()
    if not task:
        conn.close()
        return 404, {"error": "Task not found."}
    task = dict(task)
    task["plan"] = json.loads(task["plan"]) if task["plan"] else None
    task["steps"] = [dict(r) for r in conn.execute(
        "SELECT * FROM task_steps WHERE task_id = ? ORDER BY position", (task_id,)).fetchall()]
    task["approvals"] = [dict(r) for r in conn.execute(
        "SELECT * FROM approval_requests WHERE task_id = ? ORDER BY created_at", (task_id,)).fetchall()]
    for a in task["approvals"]:
        a["payload"] = json.loads(a["payload"]) if a["payload"] else {}
    task["fileChanges"] = [dict(r) for r in conn.execute(
        "SELECT * FROM file_changes WHERE task_id = ? ORDER BY created_at DESC", (task_id,)).fetchall()]
    conn.close()
    return 200, {"task": task}


def approve(task_id, body):
    approval_id = body.get("approvalId")
    decision = body.get("decision")
    if not approval_id or decision not in ("approve", "reject"):
        return 400, {"error": "approvalId and decision (approve|reject) are required."}
    conn = db()
    row = conn.execute("SELECT * FROM approval_requests WHERE id = ? AND task_id = ?",
                       (approval_id, task_id)).fetchone()
    if not row:
        conn.close()
        return 404, {"error": "Approval not found for this task."}
    if row["status"] != "pending":
        conn.close()
        return 409, {"error": f"Approval already {row['status']}."}
    state = conn.execute("SELECT panic_mode FROM system_state WHERE id = 1").fetchone()
    if state["panic_mode"]:
        conn.close()
        return 423, {"error": "Emergency stop active — approvals cannot be executed."}
    conn.execute(
        "UPDATE approval_requests SET status = ?, decided_by = 'local-owner', decided_at = datetime('now') WHERE id = ?",
        ("approved" if decision == "approve" else "rejected", approval_id),
    )
    if row["step_id"]:
        conn.execute("UPDATE task_steps SET status = ? WHERE id = ?",
                     ("approved" if decision == "approve" else "rejected", row["step_id"]))
    conn.commit()
    conn.close()
    audit.write("user:local-owner", "security", "info" if decision == "approve" else "warn",
                f"approval.{decision}", f"{row['action']} (L{row['level']}) for task {task_id[:8]}", task_id)
    threading.Thread(target=engine.continue_task, args=(task_id,), daemon=True).start()
    return 200, {"ok": True}


def emergency_stop():
    conn = db()
    state = conn.execute("SELECT panic_mode FROM system_state WHERE id = 1").fetchone()
    if state["panic_mode"]:
        conn.close()
        return 409, {"error": "Emergency stop already active."}
    conn.execute("UPDATE system_state SET panic_mode = 1, panic_at = datetime('now') WHERE id = 1")
    cancelled = 0
    for row in conn.execute("SELECT id FROM tasks WHERE status IN (%s)" % ",".join("?" * len(ACTIVE_STATES)),
                             ACTIVE_STATES).fetchall():
        conn.execute("UPDATE tasks SET status = 'cancelled', error = 'Cancelled by emergency stop.', "
                     "finished_at = datetime('now') WHERE id = ?", (row["id"],))
        cancelled += 1
    conn.execute("UPDATE agents SET status = 'idle'")
    changes = [dict(r) for r in conn.execute(
        "SELECT * FROM file_changes WHERE created_at >= datetime('now', '-1 day') ORDER BY created_at DESC").fetchall()]
    conn.commit()
    conn.close()
    audit.write("user:local-owner", "security", "critical", "emergency.stop",
                f"EMERGENCY STOP activated. {cancelled} task(s) cancelled. Logs preserved.", None)
    return 200, {"panicMode": True, "cancelledCount": cancelled, "fileChangesDuringSession": changes}


def emergency_clear():
    conn = db()
    conn.execute("UPDATE system_state SET panic_mode = 0, panic_at = NULL WHERE id = 1")
    conn.commit()
    conn.close()
    audit.write("user:local-owner", "security", "info", "emergency.clear",
                "Emergency stop cleared — NEXUS accepts tasks again.", None)
    return 200, {"panicMode": False}


def pair_device(body):
    name = (body.get("name") or "").strip()
    if not name:
        return 400, {"error": "Device name is required."}
    import secrets as _secrets
    code = str(_secrets.randbelow(900000) + 100000)
    device_id = uuid.uuid4().hex
    conn = db()
    conn.execute(
        "INSERT INTO devices (id, name, platform, status, pairing_code_hash) VALUES (?,?,?,'pending',?)",
        (device_id, name[:60], (body.get("platform") or "android")[:30], providers.sha256hex(code)),
    )
    conn.commit()
    conn.close()
    audit.write("user:local-owner", "device", "info", "device.pairing.started",
                f"Pairing code issued for \"{name}\" (device {device_id[:8]}).", None)
    return 201, {"deviceId": device_id, "pairingCode": code, "expiresInSec": 900}


def verify_device(body):
    code = str(body.get("pairingCode") or "")
    if not code.isdigit() or len(code) != 6:
        return 400, {"error": "A 6-digit pairingCode is required."}
    digest = providers.sha256hex(code)
    conn = db()
    row = conn.execute(
        "SELECT * FROM devices WHERE status = 'pending' AND pairing_code_hash = ? ORDER BY created_at DESC",
        (digest,)).fetchone()
    if not row:
        conn.close()
        return 404, {"error": "Pairing request not found or already used."}
    created = time.mktime(time.strptime(row["created_at"], "%Y-%m-%d %H:%M:%S"))
    if time.time() - created > 900:
        conn.execute("UPDATE devices SET status = 'revoked', revoked_at = datetime('now') WHERE id = ?", (row["id"],))
        conn.commit()
        conn.close()
        return 410, {"error": "Pairing code expired — generate a new one."}
    import secrets as _secrets
    token = _secrets.token_hex(30)
    conn.execute(
        "UPDATE devices SET status = 'active', token_hash = ?, token_hint = ?, pairing_code_hash = NULL, "
        "last_seen_at = datetime('now') WHERE id = ?",
        (providers.sha256hex(token), "****" + token[-4:], row["id"]),
    )
    conn.commit()
    conn.close()
    audit.write("system", "device", "info", "device.paired",
                f"Device \"{row['name']}\" ({row['platform']}) paired successfully.", None)
    return 200, {"token": token}


def list_devices():
    conn = db()
    rows = [dict(r) for r in conn.execute(
        "SELECT id, name, platform, status, token_hint, last_seen_at, created_at FROM devices "
        "ORDER BY created_at DESC").fetchall()]
    conn.close()
    return 200, {"devices": rows}


def revoke_device(device_id):
    conn = db()
    row = conn.execute("SELECT name FROM devices WHERE id = ?", (device_id,)).fetchone()
    if not row:
        conn.close()
        return 404, {"error": "Device not found."}
    conn.execute("UPDATE devices SET status = 'revoked', revoked_at = datetime('now'), token_hash = NULL WHERE id = ?",
                 (device_id,))
    conn.commit()
    conn.close()
    audit.write("user:local-owner", "device", "warn", "device.revoked",
                f"Device \"{row['name']}\" revoked.", None)
    return 200, {"ok": True}


def patch_settings(body):
    key = body.get("key")
    value = body.get("value")
    if key == "nexus_enabled":
        enabled = value in ("1", "true", 1, True)
        conn = db()
        conn.execute("UPDATE system_state SET nexus_enabled = ? WHERE id = 1", (1 if enabled else 0,))
        conn.commit()
        conn.close()
        audit.write("user:local-owner", "system", "info",
                    "nexus.enabled" if enabled else "nexus.standby",
                    "NEXUS CORE enabled." if enabled else "NEXUS CORE set to standby.", None)
        return 200, {"ok": True}
    allowed = {"allowed_directories", "max_concurrent_tasks", "command_timeout_ms", "default_permission_level"}
    if key not in allowed or value is None:
        return 400, {"error": "Unknown setting key."}
    if key == "allowed_directories":
        try:
            dirs = json.loads(value)
        except json.JSONDecodeError:
            return 400, {"error": "Value must be a JSON array of absolute paths."}
        if not isinstance(dirs, list) or not dirs or not all(isinstance(d, str) and os.path.isabs(d) for d in dirs):
            return 400, {"error": "allowed_directories must be absolute paths."}
    else:
        try:
            if int(value) <= 0:
                raise ValueError
        except (TypeError, ValueError):
            return 400, {"error": "Value must be a positive number."}
    conn = db()
    conn.execute("INSERT INTO settings (key, value) VALUES (?, ?) "
                 "ON CONFLICT(key) DO UPDATE SET value = excluded.value", (key, value))
    conn.commit()
    conn.close()
    audit.write("user:local-owner", "security", "info", "settings.updated", f"{key} = {value}", None)
    return 200, {"ok": True}


# ----------------------------------------------------------------------
# HTTP router
# ----------------------------------------------------------------------

class NexusHandler(BaseHTTPRequestHandler):
    server_version = "VANTYX-NEXUS/" + VERSION

    def log_message(self, fmt, *args):  # quiet, audit trail covers events
        pass

    # -- helpers -------------------------------------------------------

    def _json(self, code, payload):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(code)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(body)))
        self.send_header("cache-control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _body(self):
        length = int(self.headers.get("content-length") or 0)
        if not length:
            return {}
        raw = self.rfile.read(length)
        try:
            return json.loads(raw.decode("utf-8"))
        except (json.JSONDecodeError, UnicodeDecodeError):
            return {}

    def _auth(self):
        actor = check_device_token(self.headers.get("X-Nexus-Token"))
        if actor is None:
            self._json(401, {"error": "Device revoked or unknown."})
            return None
        return actor

    # -- routing -------------------------------------------------------

    def do_GET(self):
        if self._auth() is None:
            return
        path = self.path.split("?")[0].rstrip("/")
        if path == "/api/nexus/health":
            self._json(200, {"ok": True, "name": "VANTYX NEXUS", "version": VERSION,
                             "implementation": IMPLEMENTATION, "api": "nexus-v1"})
        elif path == "/api/nexus/overview":
            self._json(200, overview())
        elif path == "/api/nexus/tasks":
            self._json(200, {"tasks": engine.list_tasks()})
        elif path.startswith("/api/nexus/tasks/"):
            code, payload = task_detail(path.rsplit("/", 1)[1])
            self._json(code, payload)
        elif path == "/api/nexus/agents":
            conn = db()
            rows = [dict(r) for r in conn.execute("SELECT * FROM agents ORDER BY key").fetchall()]
            conn.close()
            self._json(200, {"agents": rows})
        elif path == "/api/nexus/providers":
            conn = db()
            rows = [dict(r) for r in conn.execute("SELECT * FROM providers ORDER BY key").fetchall()]
            conn.close()
            for p in rows:
                p["has_key"] = providers.has_key(p["key"])
            self._json(200, {"providers": rows})
        elif path == "/api/nexus/audit":
            self._json(200, {"entries": audit.list_entries()})
        elif path == "/api/nexus/devices":
            code, payload = list_devices()
            self._json(code, payload)
        elif path == "/api/nexus/desktop/capabilities":
            self._json(200, desktop.capabilities())
        elif path == "/api/nexus/system":
            self._json(200, overview()["system"])
        elif path == "/api/nexus/settings":
            self._json(200, {"settings": get_settings()})
        else:
            self._json(404, {"error": "Unknown endpoint."})

    def do_POST(self):
        if self._auth() is None:
            return
        path = self.path.split("?")[0].rstrip("/")
        body = self._body()
        if path == "/api/nexus/tasks":
            code, payload = create_task(body)
        elif path == "/api/nexus/emergency-stop":
            code, payload = emergency_stop()
        elif path == "/api/nexus/emergency-stop/clear":
            code, payload = emergency_clear()
        elif path == "/api/nexus/devices/pair":
            code, payload = pair_device(body)
        elif path == "/api/nexus/devices/verify":
            code, payload = verify_device(body)
        elif path == "/api/nexus/desktop/command":
            code, payload = engine.desktop_command(body)
        elif path == "/api/nexus/desktop/launch":
            code, payload = engine.desktop_launch(body)
        elif path.startswith("/api/nexus/tasks/") and path.endswith("/approve"):
            code, payload = approve(path.split("/")[4], body)
        elif path.startswith("/api/nexus/devices/") and path.endswith("/revoke"):
            code, payload = revoke_device(path.rsplit("/", 2)[1])
        elif path.startswith("/api/nexus/providers/") and path.endswith("/test"):
            code, payload = providers.test_route(path.split("/")[4])
        else:
            code, payload = 404, {"error": "Unknown endpoint."}
        self._json(code, payload)

    def do_PATCH(self):
        if self._auth() is None:
            return
        path = self.path.split("?")[0].rstrip("/")
        body = self._body()
        if path.startswith("/api/nexus/tasks/"):
            code, payload = engine.task_action(path.rsplit("/", 1)[1], body.get("action"))
        elif path.startswith("/api/nexus/agents/"):
            code, payload = engine.agent_update(path.rsplit("/", 1)[1], body)
        elif path.startswith("/api/nexus/providers/"):
            code, payload = providers.update_route(path.rsplit("/", 1)[1], body)
        elif path == "/api/nexus/settings":
            code, payload = patch_settings(body)
        else:
            code, payload = 404, {"error": "Unknown endpoint."}
        self._json(code, payload)


START_TIME = time.time()


def main():
    if "--check" in sys.argv:
        init_db()
        print("VANTYX NEXUS CORE — config OK, modules importable, database initialized.")
        print(f"  data dir : {DATA_DIR}")
        print(f"  config   : {CONFIG_PATH}")
        print(f"  listen   : {CONFIG['bind']}:{CONFIG['port']} (localhost only)")
        return 0
    if "--version" in sys.argv:
        print(f"VANTYX NEXUS CORE {VERSION} ({IMPLEMENTATION})")
        return 0
    port = int(os.environ.get("NEXUS_PORT", CONFIG["port"]))
    init_db()
    audit.write("system", "system", "info", "nexus.boot",
                f"NEXUS CORE {VERSION} started on {CONFIG['bind']}:{port}.", None)
    server = ThreadingHTTPServer((CONFIG["bind"], port), NexusHandler)
    print(f"VANTYX NEXUS CORE {VERSION} listening on {CONFIG['bind']}:{port}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        audit.write("system", "system", "info", "nexus.shutdown", "NEXUS CORE stopped.", None)
    return 0


if __name__ == "__main__":
    sys.exit(main())

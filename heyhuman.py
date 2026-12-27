#!/usr/bin/env python3
"""Hey Human - a tiny HTTP server that lets agents make this Mac play a sound
or speak a message. Standard library only; plays audio with afplay and say.

Endpoints (GET or POST; parameters via query string, JSON body or form body):
  /notify          sound=<name> (default "done"), optional message=<text to speak>
  /play/<name>     play one sound
  /say             message=<text to speak>
  /sounds          list available sound names
  /history         recent alerts, newest first (what the menu bar app shows)
  /history/clear   forget them (only from this Mac)
  /history/delete  forget one: id=<alert id> (only from this Mac)
  /pause, /resume  silence or restore sound (only from this Mac). While paused,
                   alerts are still recorded in the history but make no noise.
  /push            phone push status and pairing code (only from this Mac)
  /push/test       send a test push to paired phones (only from this Mac)
  /health          liveness check

Optional parameters: volume (0-2, 1 = normal), repeat (1-10), voice, rate (words/min).
Context shown in the menu bar list: from (who is calling), details (extra text,
not spoken), host, dir.
Requests from other machines must carry the token from config.json, as
"Authorization: Bearer <token>" or "?token=<token>". Localhost needs no token.
"""

import hmac
import json
import queue
import re
import secrets
import socket
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, unquote, urlparse

import push

HERE = Path(__file__).resolve().parent
CONFIG_PATH = HERE / "config.json"
SOUNDS_DIR = HERE / "sounds"
SYSTEM_SOUNDS = Path("/System/Library/Sounds")
AUDIO_EXTS = {".aiff", ".aif", ".wav", ".mp3", ".m4a", ".caf", ".flac", ".aac"}

MAX_BODY = 64 * 1024
MAX_MESSAGE = 1000
MAX_QUEUE = 20
MAX_HISTORY = 200
HISTORY_PATH = HERE / "history.json"
PAUSED_PATH = HERE / "paused"  # exists while sound is paused; survives restarts
# Context fields an agent may send, with the longest value kept for each.
CONTEXT_FIELDS = {"from": 100, "details": 2000, "host": 100, "dir": 300}
PLAY_TIMEOUT = 120  # seconds, per sound or spoken message

DEFAULT_CONFIG = {
    "host": "0.0.0.0",
    "port": 7777,
    "token": "",
    "default_sound": "done",
    "voice": "",
    "sounds": {
        "done": "/System/Library/Sounds/Glass.aiff",
        "error": {"file": "/System/Library/Sounds/Sosumi.aiff", "repeat": 2},
        "input": "/System/Library/Sounds/Ping.aiff",
        "warning": "/System/Library/Sounds/Funk.aiff",
    },
}


def load_config():
    """Read config.json, creating it (with a fresh token) on first run."""
    if not CONFIG_PATH.exists():
        cfg = dict(DEFAULT_CONFIG, token=secrets.token_urlsafe(18))
        CONFIG_PATH.write_text(json.dumps(cfg, indent=2) + "\n")
        CONFIG_PATH.chmod(0o600)
    cfg = dict(DEFAULT_CONFIG)
    cfg.update(json.loads(CONFIG_PATH.read_text()))
    return cfg


def scan_dir(directory):
    if not directory.is_dir():
        return {}
    return {
        p.stem.lower(): {"file": str(p)}
        for p in sorted(directory.iterdir())
        if p.suffix.lower() in AUDIO_EXTS
    }


def available_sounds(cfg):
    """name -> {"file", "volume"?, "repeat"?}. Later sources override earlier:
    system sounds, then files in sounds/, then config.json entries."""
    sounds = scan_dir(SYSTEM_SOUNDS)
    sounds.update(scan_dir(SOUNDS_DIR))
    for name, spec in cfg.get("sounds", {}).items():
        if isinstance(spec, str):
            spec = {"file": spec}
        path = Path(spec["file"]).expanduser()
        if not path.is_absolute():
            path = HERE / path
        sounds[name.lower()] = dict(spec, file=str(path))
    return sounds


# --- playback: one worker so sounds and speech never overlap -----------------

jobs = queue.Queue(maxsize=MAX_QUEUE)


def worker():
    while True:
        commands = jobs.get()
        for argv, stdin in commands:
            try:
                subprocess.run(argv, input=stdin, timeout=PLAY_TIMEOUT, check=False)
            except Exception as exc:  # keep the worker alive whatever happens
                print(f"playback failed: {argv[0]}: {exc}", file=sys.stderr, flush=True)
        jobs.task_done()


# --- history: the alerts the menu bar app lists -------------------------------

history_lock = threading.Lock()


def read_history():
    try:
        return json.loads(HISTORY_PATH.read_text())
    except (OSError, ValueError):
        return []


def write_history(alerts):
    tmp = HISTORY_PATH.with_suffix(".tmp")
    tmp.write_text(json.dumps(alerts))
    tmp.replace(HISTORY_PATH)


def record_alert(entry):
    with history_lock:
        alerts = read_history()
        last_id = alerts[0]["id"] if alerts else 0
        entry["id"] = max(int(time.time() * 1000), last_id + 1)
        entry["time"] = time.time()
        write_history([entry] + alerts[:MAX_HISTORY - 1])


def clamp(value, low, high, default, cast=float):
    try:
        return max(low, min(high, cast(value)))
    except (TypeError, ValueError):
        return default


def build_commands(cfg, sound_name, message, params):
    """Return (commands, error). Each command is (argv, stdin_bytes_or_None)."""
    commands = []
    if sound_name:
        spec = available_sounds(cfg).get(sound_name.lower())
        if spec is None:
            return None, f"unknown sound '{sound_name}' (see /sounds)"
        if not Path(spec["file"]).is_file():
            return None, f"sound file missing: {spec['file']}"
        volume = clamp(params.get("volume", spec.get("volume")), 0, 2, 1.0)
        repeat = clamp(params.get("repeat", spec.get("repeat")), 1, 10, 1, int)
        commands += [(["/usr/bin/afplay", "-v", str(volume), spec["file"]], None)] * repeat
    if message:
        argv = ["/usr/bin/say"]
        voice = str(params.get("voice") or cfg.get("voice") or "")
        if voice:
            argv += ["-v", voice]
        if params.get("rate"):
            argv += ["-r", str(clamp(params["rate"], 80, 400, 180, int))]
        # Text goes through stdin so it can never be read as a command option.
        commands.append((argv, str(message)[:MAX_MESSAGE].encode()))
    if not commands:
        return None, "nothing to do: give a sound and/or a message"
    return commands, None


class Handler(BaseHTTPRequestHandler):
    server_version = "heyhuman/1.0"

    def log_message(self, fmt, *args):
        if self.path == "/history":
            return  # the menu bar app polls this every couple of seconds
        line = re.sub(r"token=[^&\s]*", "token=***", fmt % args)
        print(f"{self.client_address[0]} {line}", flush=True)

    def reply(self, status, payload):
        body = (json.dumps(payload, indent=2) + "\n").encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def read_params(self, url):
        params = {k: v[-1] for k, v in parse_qs(url.query).items()}
        length = clamp(self.headers.get("Content-Length"), 0, MAX_BODY + 1, 0, int)
        if length > MAX_BODY:
            raise ValueError("request body too large")
        if length:
            raw = self.rfile.read(length).decode("utf-8", "replace")
            ctype = self.headers.get("Content-Type", "")
            if "json" in ctype or raw.lstrip().startswith("{"):
                data = json.loads(raw)
                if not isinstance(data, dict):
                    raise ValueError("JSON body must be an object")
                params.update(data)
            elif "form-urlencoded" in ctype and "=" in raw:
                params.update({k: v[-1] for k, v in parse_qs(raw).items()})
            else:
                params.setdefault("message", raw.strip())  # plain text body = message
        return params

    def authorized(self, cfg, params):
        if self.client_address[0] in ("127.0.0.1", "::1"):
            return True
        token = cfg.get("token") or ""
        if not token:
            return True  # token deliberately blanked in config.json
        given = str(params.get("token") or "")
        auth = self.headers.get("Authorization", "")
        if auth.lower().startswith("bearer "):
            given = auth[7:].strip()
        return hmac.compare_digest(given.encode(), token.encode())

    def handle_request(self):
        url = urlparse(self.path)
        parts = [unquote(p) for p in url.path.split("/") if p]
        route = parts[0].lower() if parts else ""

        if route == "health":
            return self.reply(200, {"ok": True})
        try:
            cfg = load_config()
            params = self.read_params(url)
        except (ValueError, OSError) as exc:
            return self.reply(400, {"ok": False, "error": str(exc)})
        if not self.authorized(cfg, params):
            return self.reply(401, {"ok": False, "error": "missing or wrong token"})

        if route in ("", "sounds"):
            return self.reply(200, {
                "ok": True,
                "sounds": sorted(available_sounds(cfg)),
                "usage": "/notify?sound=<name>&message=<optional text to speak>",
            })

        if route == "history" and len(parts) == 1:
            return self.reply(200, {"ok": True, "paused": PAUSED_PATH.exists(),
                                    "alerts": read_history()})
        if route in ("pause", "resume") or parts in (["history", "clear"], ["history", "delete"]):
            if self.client_address[0] not in ("127.0.0.1", "::1"):
                return self.reply(403, {"ok": False, "error": "only from the host Mac"})
            if route == "pause":
                PAUSED_PATH.touch()
            elif route == "resume":
                PAUSED_PATH.unlink(missing_ok=True)
            elif parts[1] == "delete":
                with history_lock:
                    write_history([a for a in read_history()
                                   if str(a.get("id")) != str(params.get("id"))])
            else:
                with history_lock:
                    write_history([])
            return self.reply(200, {"ok": True, "paused": PAUSED_PATH.exists()})

        if route == "push":
            if self.client_address[0] not in ("127.0.0.1", "::1"):
                return self.reply(403, {"ok": False, "error": "only from the host Mac"})
            if parts[1:] == ["test"]:
                try:
                    push.send({"id": int(time.time() * 1000), "time": time.time(), "sound": "done",
                               "from": "Hey Human", "message": "Test push from your Mac",
                               "details": "If you can read this on your phone, push is working."})
                except Exception as exc:
                    return self.reply(502, {"ok": False, "error": str(exc)})
            return self.reply(200, dict(push.describe(), ok=True))

        message = str(params.get("message") or params.get("text") or "")
        if route == "notify":
            sound = params.get("sound")
            if sound is None:
                sound = cfg.get("default_sound", "done")
        elif route == "play" and len(parts) == 2:
            sound = parts[1]
        elif route == "say":
            sound = params.get("sound") or ""
            if not message:
                return self.reply(400, {"ok": False, "error": "message is required"})
        else:
            return self.reply(404, {"ok": False, "error": "unknown endpoint"})

        commands, error = build_commands(cfg, str(sound or ""), message, params)
        if error:
            return self.reply(400, {"ok": False, "error": error})
        paused = PAUSED_PATH.exists()
        if not paused:
            try:
                jobs.put_nowait(commands)
            except queue.Full:
                return self.reply(429, {"ok": False, "error": "too many alerts queued"})
        entry = {"sound": str(sound or ""), "message": message[:MAX_MESSAGE],
                 "silenced": paused,
                 "ip": self.client_address[0],
                 "client": self.headers.get("User-Agent", "")[:100]}
        for field, limit in CONTEXT_FIELDS.items():
            entry[field] = str(params.get(field) or "")[:limit]
        record_alert(entry)
        push.send_in_background(entry)
        self.reply(202, {"ok": True, "sound": sound or None,
                         "spoken": bool(message) and not paused, "paused": paused})

    do_GET = do_POST = handle_request


def main():
    cfg = load_config()
    threading.Thread(target=worker, daemon=True).start()
    server = ThreadingHTTPServer((cfg["host"], int(cfg["port"])), Handler)
    host = socket.gethostname()
    print(f"Hey Human listening on http://localhost:{cfg['port']} "
          f"and http://{host}:{cfg['port']}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()

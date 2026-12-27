"""Forwards Hey Human alerts to phones as push notifications, through Firebase
Cloud Messaging. Standard library only; the request signature is made with the
openssl that ships with macOS.

Push is off until a Firebase service account key is saved next to this file as
firebase-service-account.json. Phones subscribe to a private topic whose name
is the "pairing code" kept in config.json.
"""

import base64
import json
import os
import secrets
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
KEY_PATH = HERE / "firebase-service-account.json"
CONFIG_PATH = HERE / "config.json"
SCOPE = "https://www.googleapis.com/auth/firebase.messaging"
CODE_ALPHABET = "abcdefghjkmnpqrstuvwxyz23456789"  # no look-alikes such as 0/o, 1/l

_lock = threading.Lock()
_token = {"value": "", "expires": 0.0}
status = {"last_sent": 0.0, "last_error": ""}


def load_key():
    """The service account key, or None when push has not been set up."""
    try:
        key = json.loads(KEY_PATH.read_text())
    except (OSError, ValueError):
        return None
    wanted = ("client_email", "private_key", "project_id")
    return key if all(key.get(field) for field in wanted) else None


def pairing_code():
    """The private topic phones subscribe to. Created the first time it is needed."""
    config = json.loads(CONFIG_PATH.read_text())
    code = config.get("push_code") or ""
    if not code:
        code = "".join(secrets.choice(CODE_ALPHABET) for _ in range(12))
        config["push_code"] = code
        tmp = CONFIG_PATH.with_suffix(".tmp")
        tmp.write_text(json.dumps(config, indent=2) + "\n")
        tmp.chmod(0o600)
        tmp.replace(CONFIG_PATH)
    return code


def topic_for(code):
    return "heyhuman-" + code


def _b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def _sign(private_key, data):
    """RS256 signature of data, made by openssl with the key in a private temp file."""
    handle, path = tempfile.mkstemp()
    try:
        os.fchmod(handle, 0o600)
        os.write(handle, private_key.encode())
        os.close(handle)
        result = subprocess.run(["/usr/bin/openssl", "dgst", "-sha256", "-sign", path],
                                input=data, capture_output=True, timeout=15)
    finally:
        os.unlink(path)
    if result.returncode != 0:
        raise RuntimeError("could not sign with the service account key: "
                           + result.stderr.decode(errors="replace").strip()[:200])
    return result.stdout


def _post(url, body, headers):
    request = urllib.request.Request(url, data=body, headers=headers, method="POST")
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            return json.loads(response.read() or b"{}")
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors="replace")
        try:
            detail = json.loads(detail)["error"]
            detail = detail if isinstance(detail, str) else detail.get("message", str(detail))
        except (ValueError, KeyError, TypeError):
            pass
        raise RuntimeError(f"Google answered {error.code}: {str(detail)[:300]}") from None


def _access_token(key):
    """A short-lived Google access token, reused until shortly before it expires."""
    with _lock:
        if _token["value"] and time.time() < _token["expires"] - 60:
            return _token["value"]
        now = int(time.time())
        token_uri = key.get("token_uri") or "https://oauth2.googleapis.com/token"
        header = _b64(json.dumps({"alg": "RS256", "typ": "JWT"}).encode())
        claims = _b64(json.dumps({"iss": key["client_email"], "scope": SCOPE, "aud": token_uri,
                                  "iat": now, "exp": now + 3600}).encode())
        unsigned = header + b"." + claims
        assertion = unsigned + b"." + _b64(_sign(key["private_key"], unsigned))
        body = urllib.parse.urlencode({
            "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer",
            "assertion": assertion.decode(),
        }).encode()
        answer = _post(token_uri, body, {"Content-Type": "application/x-www-form-urlencoded"})
        _token["value"] = answer["access_token"]
        _token["expires"] = time.time() + int(answer.get("expires_in", 3600))
        return _token["value"]


def send(entry):
    """Send one alert to every paired phone. Raises RuntimeError on failure."""
    key = load_key()
    if key is None:
        raise RuntimeError("push is not set up: firebase-service-account.json is missing or incomplete")
    title = entry.get("from") or "Hey Human"
    body = entry.get("message") or entry.get("details") or f"Played \u201c{entry.get('sound') or 'sound'}\u201d"
    # Data values must all be strings; the app rebuilds the alert from them.
    data = {name: str(entry.get(name) or "")
            for name in ("id", "time", "sound", "from", "message", "details", "host", "dir")}
    message = {"message": {
        "topic": topic_for(pairing_code()),
        "notification": {"title": title[:100], "body": body[:500]},
        "data": data,
        "android": {"priority": "HIGH", "notification": {"channel_id": "heyhuman_alerts"}},
        "apns": {"payload": {"aps": {"sound": "default"}}},
    }}
    url = f"https://fcm.googleapis.com/v1/projects/{key['project_id']}/messages:send"
    _post(url, json.dumps(message).encode(),
          {"Authorization": "Bearer " + _access_token(key), "Content-Type": "application/json"})
    status["last_sent"] = time.time()
    status["last_error"] = ""


def send_in_background(entry):
    """Called for every alert. Never blocks or fails the alert itself."""
    if load_key() is None:
        return

    def run():
        try:
            send(entry)
        except Exception as error:  # network down, key revoked, ...
            status["last_error"] = str(error)
            print(f"push failed: {error}", file=sys.stderr, flush=True)

    threading.Thread(target=run, daemon=True).start()


def describe():
    key = load_key()
    return {
        "configured": key is not None,
        "project": key["project_id"] if key else "",
        "pairing_code": pairing_code(),
        "last_sent": status["last_sent"],
        "last_error": status["last_error"],
    }

#!/bin/bash
# Prints ready-to-paste instructions for an agent, filled in with this Mac's
# address and token. Usage:
#   ./agent-instructions.sh          for agents on other computers
#   ./agent-instructions.sh local    for agents running on this Mac (no token)
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIG="$DIR/config.json"
[ -f "$CONFIG" ] || { echo "config.json not found - run ./install.sh first" >&2; exit 1; }

read_config() {
  /usr/bin/python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2], ""))' "$CONFIG" "$1"
}
PORT="$(read_config port)"

if [ "${1:-}" = "local" ]; then
  URL="http://localhost:$PORT"
  AUTH=""
else
  URL="http://$(scutil --get LocalHostName).local:$PORT"
  AUTH=" -H \"Authorization: Bearer $(read_config token)\""
fi

cat <<EOF
## Alerting me with sound

You can make my Mac play a sound or speak to me. Do this whenever you finish a
task, hit a problem you cannot solve, or need my input before continuing.

    heyhuman() {  # usage: heyhuman <sound> "<who you are: task>" ["message to speak aloud"] ["details"]
      curl -fsS -m 5 -G "$URL/notify"$AUTH \\
        --data-urlencode "sound=\$1" --data-urlencode "from=\${2:-}" \\
        --data-urlencode "message=\${3:-}" --data-urlencode "details=\${4:-}" \\
        --data-urlencode "host=\$(hostname -s)" --data-urlencode "dir=\$PWD" >/dev/null || true
    }

    heyhuman done    "Claude Code: login refactor"                                # finished, chime only
    heyhuman done    "Claude Code: login refactor" "The refactor is finished"     # finished, spoken
    heyhuman error   "Claude Code: login refactor" "The tests are failing" "3 of 41 fail in test_auth.py; the session cookie is never set"
    heyhuman input   "Claude Code: login refactor" "I need you to pick a port"    # blocked until I answer
    heyhuman warning "Claude Code: login refactor" "" "Done, but I skipped the flaky upload test"

The sounds are: done, error, input (I am blocked until you answer), warning.

Every alert is also kept in a list I read later if I was away, so make it
understandable on its own:
- 2nd argument: who you are and the task, in a few words. Always give it.
- 3rd argument: one short sentence that is spoken aloud. "" for a chime only.
- 4th argument: optional details, shown in the list but not spoken - what
  happened, what you need from me, where to look.

Rules:
- Send exactly one alert at the end of each task, not one per step.
- Never put secrets in an alert.
- If the alert fails (I may be offline), ignore it and carry on.
EOF

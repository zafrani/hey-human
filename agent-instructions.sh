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

    alert() {  # usage: alert <sound> ["message to speak aloud"]
      curl -fsS -m 5 -G "$URL/notify"$AUTH \\
        --data-urlencode "sound=\$1" --data-urlencode "message=\${2:-}" >/dev/null || true
    }

    alert done                                # task finished
    alert done "The refactor is finished"     # finished, with a spoken summary
    alert error "The tests are failing"       # something went wrong
    alert input "I need you to pick a port"   # blocked until I answer
    alert warning                             # finished, but something needs a look

Rules:
- Send exactly one alert at the end of each task, not one per step.
- Keep spoken messages to one short sentence. Never put secrets in them.
- If the alert fails (I may be offline), ignore it and carry on.
EOF

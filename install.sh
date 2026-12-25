#!/bin/bash
# Installs Hey Human as two login services (launchd agents): the server, and the
# menu bar app that lists alerts. Both start now and at every login.
# Re-run after moving the folder, updating, or changing the port.
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
SERVER="com.heyhuman.server"
MENUBAR="com.heyhuman.menubar"
AGENTS="$HOME/Library/LaunchAgents"
LOG="$HOME/Library/Logs/heyhuman.log"

mkdir -p "$AGENTS" "$DIR/sounds" "$DIR/build"

# write_agent <label> <KeepAlive value> <program> [argument]
write_agent() {
  cat > "$AGENTS/$1.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$1</string>
  <key>ProgramArguments</key>
  <array>
    <string>$3</string>
    <string>${4:-}</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key>$2
  <key>ThrottleInterval</key><integer>10</integer>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
EOF
  launchctl bootout "gui/$(id -u)/$1" 2>/dev/null || true
  # A copy that is still shutting down makes bootstrap fail, so wait and retry.
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    launchctl bootstrap "gui/$(id -u)" "$AGENTS/$1.plist" 2>/dev/null && return 0
    sleep 1
  done
  echo "Could not start $1. Log out and back in, or run this script again." >&2
  return 1
}

write_agent "$SERVER" "<true/>" /usr/bin/python3 "$DIR/heyhuman.py"

# The server writes config.json (with a fresh token) on its first start.
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ -f "$DIR/config.json" ] && break
  sleep 0.5
done

echo "Building the menu bar app..."
if swiftc -O -parse-as-library "$DIR"/*.swift -o "$DIR/build/heyhuman-menubar"; then
  # Restart after a crash, but stay closed if you choose Quit (until next login).
  write_agent "$MENUBAR" "<dict><key>SuccessfulExit</key><false/></dict>" \
    "$DIR/build/heyhuman-menubar" "$DIR/config.json"
  echo "Hey Human is installed and running. Look for the speech bubble in the menu bar."
else
  echo "Hey Human is installed and running, but WITHOUT the menu bar app:" >&2
  echo "it could not be built. Run 'xcode-select --install', then this script again." >&2
fi

echo "Log: $LOG"
echo
echo "Test it:   curl localhost:7777/notify"
echo
echo "======== Paste everything below into your agent's instructions ========"
echo
"$DIR/agent-instructions.sh"
echo
echo "======================================================================="
echo "For an agent running on this Mac itself:  $DIR/agent-instructions.sh local"

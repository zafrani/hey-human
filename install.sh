#!/bin/bash
# Installs macalarm as a login service (launchd agent) that starts
# automatically and restarts if it exits. Re-run after moving the folder.
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
LABEL="com.macalarm.server"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/macalarm.log"

mkdir -p "$HOME/Library/LaunchAgents" "$DIR/sounds"

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/python3</string>
    <string>$DIR/macalarm.py</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>10</integer>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
EOF

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

# The server writes config.json (with a fresh token) on its first start.
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ -f "$DIR/config.json" ] && break
  sleep 0.5
done

echo "macalarm is installed and running. Log: $LOG"
echo
echo "Test it:   curl localhost:7777/notify"
echo
echo "======== Paste everything below into your agent's instructions ========"
echo
"$DIR/agent-instructions.sh"
echo
echo "======================================================================="
echo "For an agent running on this Mac itself:  $DIR/agent-instructions.sh local"

#!/bin/bash
# Stops Hey Human and removes its login services. Leaves this folder alone.
for LABEL in com.heyhuman.server com.heyhuman.menubar; do
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
done
echo "Uninstalled."

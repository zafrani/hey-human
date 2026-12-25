#!/bin/bash
# Stops macalarm and removes its login services. Leaves this folder alone.
for LABEL in com.macalarm.server com.macalarm.menubar; do
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
done
echo "Uninstalled."

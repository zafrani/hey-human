#!/bin/bash
# Stops macalarm and removes the login service. Leaves this folder alone.
LABEL="com.macalarm.server"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
echo "Uninstalled."

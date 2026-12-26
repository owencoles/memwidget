#!/bin/bash
# Installs the login LaunchAgent for MemWidget.
# Uses the MemWidget.app sitting next to this script, or the one in ~/Applications.
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -d "$DIR/MemWidget.app" ]; then
  APP="$DIR/MemWidget.app"
elif [ -d "$HOME/Applications/MemWidget.app" ]; then
  APP="$HOME/Applications/MemWidget.app"
else
  echo "MemWidget.app not found next to this script or in ~/Applications." >&2
  exit 1
fi

AGENT="$HOME/Library/LaunchAgents/app.owen.memwidget.plist"
mkdir -p "$HOME/Library/LaunchAgents"
sed "s|__APP__|$APP|g" "$DIR/app.owen.memwidget.plist" > "$AGENT"
launchctl bootout "gui/$(id -u)/app.owen.memwidget" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$AGENT"
echo "MemWidget installed from $APP and set to start at login."

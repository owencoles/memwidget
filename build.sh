#!/bin/bash
# Build, bundle, install and (re)launch the MemWidget desktop widget.
# Idempotent: safe to re-run after edits.
set -euo pipefail
cd "$(dirname "$0")"

APP="$HOME/Applications/MemWidget.app"
mkdir -p "$APP/Contents/MacOS"
swiftc -O main.swift -o "$APP/Contents/MacOS/MemWidget"
cp Info.plist "$APP/Contents/Info.plist"

AGENT="$HOME/Library/LaunchAgents/app.owen.memwidget.plist"
if [ ! -f "$AGENT" ]; then
  sed "s|__APP__|$APP|g" app.owen.memwidget.plist > "$AGENT"
  launchctl bootstrap "gui/$(id -u)" "$AGENT"
else
  launchctl kickstart -k "gui/$(id -u)/app.owen.memwidget"
fi

# Verification snapshot (drawing-code proof; screencapture is TCC-gated here):
#   "$APP/Contents/MacOS/MemWidget" --snapshot
echo "MemWidget built and relaunched."

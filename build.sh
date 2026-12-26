#!/bin/bash
# Build, bundle, install and (re)launch the MemWidget desktop widget.
# Idempotent: safe to re-run after edits.
set -euo pipefail
cd "$(dirname "$0")"

APP="$HOME/Applications/MemWidget.app"
mkdir -p "$APP/Contents/MacOS"
mkdir -p build
# Universal binary with a macOS 13 floor so older Macs (and Intel) run it;
# the code only uses long-standing AppKit/sysctl APIs.
swiftc -O -target arm64-apple-macos13 main.swift -o build/MemWidget-arm64
swiftc -O -target x86_64-apple-macos13 main.swift -o build/MemWidget-x86_64
lipo -create build/MemWidget-arm64 build/MemWidget-x86_64 -output "$APP/Contents/MacOS/MemWidget"
rm -rf build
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

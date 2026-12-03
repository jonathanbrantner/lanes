#!/bin/bash
# Builds Lanes and installs it to /Applications (or ~/Applications if that is not writable).
# Afterwards open Lanes from Finder or Launchpad like any other app.
# Usage: scripts/install.sh
set -euo pipefail
cd "$(dirname "$0")/.."

# Building needs Apple's Swift tools (free: Xcode, or just the Command Line Tools).
if ! command -v swift >/dev/null 2>&1 || ! xcode-select -p >/dev/null 2>&1; then
    echo "Lanes needs Apple's developer tools to build. A window will ask to install them."
    echo "When that finishes, run this command again."
    xcode-select --install 2>/dev/null || true
    exit 1
fi

scripts/make-app.sh

DEST="/Applications"
[ -w "$DEST" ] || DEST="$HOME/Applications"
mkdir -p "$DEST"

# Quit a running copy so the new one can replace it.
pkill -x SystemMonitorApp 2>/dev/null || true
sleep 1

rm -rf "$DEST/Lanes.app"
cp -R build/Lanes.app "$DEST/Lanes.app"
# Remove the build copy so Spotlight and Launchpad show only one Lanes.
rm -rf build/Lanes.app
echo "Installed $DEST/Lanes.app"
open "$DEST/Lanes.app"
echo "Lanes is running. It lives in the menu bar (no Dock icon)."

#!/bin/bash
# Builds Lanes.app and zips it for a GitHub Release. Does not publish anything.
# Usage: scripts/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."

# Public downloads are signed ad hoc, never with a personal certificate.
LANES_SIGN_IDENTITY=- scripts/make-app.sh
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' build/Lanes.app/Contents/Info.plist)"
ZIP="build/Lanes-${VERSION}.zip"

rm -f "$ZIP"
# ditto keeps the bundle structure and signature intact, unlike plain zip.
ditto -c -k --keepParent build/Lanes.app "$ZIP"
# The built-in updater only installs a release that comes with a SHA-256 for its zip.
( cd build && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256" )
echo "Made $ZIP and $ZIP.sha256"
echo "To publish (upload BOTH files, the updater needs the checksum): gh release create v${VERSION} \"$ZIP\" \"$ZIP.sha256\" --title \"Lanes ${VERSION}\" --notes-file CHANGELOG.md"

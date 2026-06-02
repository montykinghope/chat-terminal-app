#!/usr/bin/env bash
# Build Chat Terminal and install it into /Applications.
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

APP="dist/Chat Terminal.app"
DEST="/Applications/Chat Terminal.app"

echo "==> Installing to /Applications"
rm -rf "$DEST"
cp -R "$APP" "$DEST"

echo ""
echo "Installed. Open it from Launchpad or Applications, or run:"
echo "  open \"$DEST\""

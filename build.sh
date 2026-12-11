#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="Chat Terminal"
EXE_NAME="ChatTerminal"
DIST="dist"
APP_DIR="${DIST}/${APP_NAME}.app"
ASSETS="assets"
ICONSET="${ASSETS}/AppIcon.iconset"
ICNS="${ASSETS}/AppIcon.icns"
ICON_SRC="${ASSETS}/icon-1024.png"

echo "==> Cleaning previous build"
rm -rf "$APP_DIR"
mkdir -p "${APP_DIR}/Contents/MacOS"
mkdir -p "${APP_DIR}/Contents/Resources/web/lib"
mkdir -p "$ASSETS"

if [ ! -f "$ICNS" ] || [ "scripts/make_icon.swift" -nt "$ICNS" ]; then
  echo "==> Generating app icon"
  swift scripts/make_icon.swift "$ICON_SRC" > /dev/null

  rm -rf "$ICONSET"
  mkdir -p "$ICONSET"
  for spec in \
    "16:icon_16x16.png" \
    "32:icon_16x16@2x.png" \
    "32:icon_32x32.png" \
    "64:icon_32x32@2x.png" \
    "128:icon_128x128.png" \
    "256:icon_128x128@2x.png" \
    "256:icon_256x256.png" \
    "512:icon_256x256@2x.png" \
    "512:icon_512x512.png" \
    "1024:icon_512x512@2x.png"; do
    px="${spec%%:*}"
    name="${spec#*:}"
    sips -z "$px" "$px" "$ICON_SRC" --out "${ICONSET}/${name}" > /dev/null
  done

  iconutil -c icns "$ICONSET" -o "$ICNS"
  echo "    Built $ICNS"
fi

echo "==> Compiling Swift"
swiftc -swift-version 5 -O \
    -framework Cocoa -framework WebKit \
    src/main.swift \
    -o "${APP_DIR}/Contents/MacOS/${EXE_NAME}"

echo "==> Copying Info.plist + icon"
cp Info.plist "${APP_DIR}/Contents/Info.plist"
cp "$ICNS" "${APP_DIR}/Contents/Resources/AppIcon.icns"

echo "==> Copying web resources"
cp web/index.html "${APP_DIR}/Contents/Resources/web/index.html"
cp web/styles.css "${APP_DIR}/Contents/Resources/web/styles.css"
cp web/renderer.js "${APP_DIR}/Contents/Resources/web/renderer.js"
cp web/lib/xterm.js "${APP_DIR}/Contents/Resources/web/lib/xterm.js"
cp web/lib/xterm.css "${APP_DIR}/Contents/Resources/web/lib/xterm.css"
cp web/lib/xterm-addon-fit.js "${APP_DIR}/Contents/Resources/web/lib/xterm-addon-fit.js"

echo "==> Copying Moonshine transcription script"
cp scripts/transcribe_moonshine.py "${APP_DIR}/Contents/Resources/transcribe_moonshine.py"

echo "==> Ad-hoc codesign"
codesign --force --deep --sign - "${APP_DIR}" 2>&1 | sed 's/^/    /' || true

echo ""
echo "Done. Built: ${APP_DIR}"

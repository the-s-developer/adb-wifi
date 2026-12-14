#!/bin/zsh
# Builds "ADB WiFi.app" into ./build.
# With --install it also copies the app to ~/Applications and (re)starts it.
set -euo pipefail
cd "${0:A:h}"

APP_NAME="ADB WiFi"
EXECUTABLE="ADBWiFi"
APP="build/$APP_NAME.app"

swift build -c release
BIN_DIR=$(swift build -c release --show-bin-path)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$EXECUTABLE" "$APP/Contents/MacOS/$EXECUTABLE"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built: $PWD/$APP"

if [[ "${1:-}" == "--install" ]]; then
  DEST="$HOME/Applications/$APP_NAME.app"
  pkill -x "$EXECUTABLE" 2>/dev/null && sleep 1 || true
  mkdir -p "$HOME/Applications"
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  open "$DEST"
  echo "Installed and started: $DEST"
fi

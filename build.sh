#!/bin/zsh
# Builds a universal (Apple silicon + Intel) "ADB WiFi.app" into ./build.
#   --install  also copies the app to /Applications and (re)starts it
#   --package  also writes ADB-WiFi-<version>.dmg and .zip into ./build for a release
set -euo pipefail
cd "${0:A:h}"

APP_NAME="ADB WiFi"
EXECUTABLE="ADBWiFi"
APP="build/$APP_NAME.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
ARCHS=(--arch arm64 --arch x86_64)

swift build -c release $ARCHS
BIN_DIR=$(swift build -c release $ARCHS --show-bin-path)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$EXECUTABLE" "$APP/Contents/MacOS/$EXECUTABLE"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
echo "Built: $PWD/$APP ($VERSION)"

for option in "$@"; do
  case $option in
    --install)
      DEST="/Applications/$APP_NAME.app"
      pkill -x "$EXECUTABLE" 2>/dev/null && sleep 1 || true
      rm -rf "$DEST"
      ditto "$APP" "$DEST"
      open "$DEST"
      echo "Installed and started: $DEST"
      ;;
    --package)
      DMG="build/ADB-WiFi-$VERSION.dmg"
      ZIP="build/ADB-WiFi-$VERSION.zip"
      STAGE="build/dmg"
      rm -rf "$STAGE" "$DMG" "$ZIP"
      mkdir -p "$STAGE"
      ditto "$APP" "$STAGE/$APP_NAME.app"
      ln -s /Applications "$STAGE/Applications"
      hdiutil create -quiet -volname "$APP_NAME" -srcfolder "$STAGE" -format UDZO "$DMG"
      rm -rf "$STAGE"
      ditto -c -k --keepParent "$APP" "$ZIP"
      echo "Packaged: $PWD/$DMG"
      echo "Packaged: $PWD/$ZIP"
      ;;
    *)
      echo "Unknown option: $option" >&2
      exit 1
      ;;
  esac
done

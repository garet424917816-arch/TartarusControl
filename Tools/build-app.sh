#!/bin/bash
# Builds and signs build/TartarusControl.app.
# Signing identity: TARTARUS_SIGN_IDENTITY, otherwise ad-hoc.
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="TartarusControl"
IDENTITY="${TARTARUS_SIGN_IDENTITY:--}"
APP="$PWD/build/$NAME.app"
HELPER="$APP/Contents/Helpers/Tartarus Control.app"
MAP="Models/device-map.json"

echo "==> Compiling"
swift build -c release --product "$NAME"
BIN="$(swift build -c release --product "$NAME" --show-bin-path)/$NAME"

echo "==> Packing"
rm -rf "$APP"
IMAGES=()
for key in image.file sidePanel.wheelImage sidePanel.dpadImage; do
    IMAGES+=("$(plutil -extract "$key" raw "$MAP")")
done

pack() { # <bundle> <Info.plist>
    mkdir -p "$1/Contents/MacOS" "$1/Contents/Resources"
    cp "$BIN" "$1/Contents/MacOS/$NAME"
    strip -S "$1/Contents/MacOS/$NAME"  # debug symbols hold local build paths
    cp "$2" "$1/Contents/Info.plist"
    printf 'APPL????' > "$1/Contents/PkgInfo"
    cp "$MAP" Resources/AppIcon.icns "$1/Contents/Resources/"
    for image in "${IMAGES[@]}"; do cp "Resources/$image" "$1/Contents/Resources/"; done
    cp -R Resources/en.lproj Resources/uk.lproj "$1/Contents/Resources/"
}
pack "$APP" Resources/Info.plist
pack "$HELPER" Resources/WindowInfo.plist
cp Resources/MenuIcon-*.png "$APP/Contents/Resources/"

# The window helper's id is always the engine's id + ".window".
ENGINE_ID="$(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist")"
plutil -replace CFBundleIdentifier -string "$ENGINE_ID.window" "$HELPER/Contents/Info.plist"
STAMP="$(git describe --always --dirty 2>/dev/null || echo unknown)"
for bundle in "$APP" "$HELPER"; do
    plutil -replace TartarusBuildStamp -string "$STAMP" "$bundle/Contents/Info.plist"
done

echo "==> Signing ($IDENTITY)"
codesign --force --sign "$IDENTITY" --timestamp=none "$HELPER"
codesign --force --sign "$IDENTITY" --timestamp=none "$APP"
codesign --verify --deep --strict "$APP"
echo "Built: $APP"

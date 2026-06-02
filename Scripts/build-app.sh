#!/usr/bin/env zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/.build/release/midikeyboard.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RESOURCES_DIR="$APP_DIR/Contents/Resources"

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT_DIR/Resources/MIDIKeysIcon.icns" "$RESOURCES_DIR/MIDIKeysIcon.icns"
cp "$ROOT_DIR/Resources/MIDIKeysMenuBarIcon.png" "$RESOURCES_DIR/MIDIKeysMenuBarIcon.png"

swiftc "$ROOT_DIR"/Sources/MIDIKeys/*.swift \
  -o "$MACOS_DIR/midikeyboard" \
  -framework AppKit \
  -framework ApplicationServices \
  -framework Carbon \
  -framework CoreMIDI \
  -framework SwiftUI

codesign --force --deep --sign - "$APP_DIR"

echo "$APP_DIR"

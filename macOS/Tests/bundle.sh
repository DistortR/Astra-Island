#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
app=".build/Astra Island.app"
test -x "$app/Contents/MacOS/AstraIsland" || { echo "Missing app executable"; exit 1; }
plutil -lint "$app/Contents/Info.plist"
test -s "$app/Contents/Resources/Astra.icns" || { echo "Missing app icon"; exit 1; }
codesign --verify --strict "$app"
if otool -L "$app/Contents/MacOS/AstraIsland" | grep -Ei 'python|quickshell|QtCore|hyprland'; then exit 1; fi
echo "PASS • bundle signature, plist and native runtime"

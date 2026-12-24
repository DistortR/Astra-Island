#!/bin/bash
set -eu
cd "$(dirname "$0")"
app=".build/Astra Island.app"
mkdir -p "$app/Contents/MacOS"
swiftc -O -whole-module-optimization -enable-bare-slash-regex -target "$(uname -m)-apple-macos14.0" \
    Sources/*.swift App.swift -o "$app/Contents/MacOS/AstraIsland"
mkdir -p "$app/Contents/Resources"
cp Astra.icns "$app/Contents/Resources/"
bash mark.sh "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
codesign --force --sign - "$app"
bash Tests/bundle.sh
echo "Built $PWD/$app"

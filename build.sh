#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="build/Swift Quit KO.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/"
iconutil -c icns Icon.iconset -o "$app/Contents/Resources/Icon.icns"
xcrun swiftc -swift-version 5 -target arm64-apple-macos14 -module-cache-path build/cache -O \
  Main.swift Monitor.swift Settings.swift Policy.swift -o "$app/Contents/MacOS/SwiftQuitKO"
codesign --force --sign - --options runtime --timestamp=none "$app"
codesign --verify --strict --deep "$app"

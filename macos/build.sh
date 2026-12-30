#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="build/Scrcpy Menu.app"
mkdir -p "$app/Contents/MacOS"
export MACOSX_DEPLOYMENT_TARGET=13.0
swiftc -module-cache-path build/modules -O Devices.swift ScrcpyMenu.swift -o "$app/Contents/MacOS/ScrcpyMenu"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>ScrcpyMenu</string>
    <key>CFBundleName</key><string>Scrcpy Menu</string>
    <key>CFBundleIdentifier</key><string>local.scrcpy.menu</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.1</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"

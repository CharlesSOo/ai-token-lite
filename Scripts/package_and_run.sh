#!/bin/bash
# Build Token Status Bar, wrap it in a minimal .app bundle, and (re)launch it.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
APP="$ROOT/Token Status Bar.app"

swift build -c release

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$ROOT/.build/release/TokenStatusBar" "$APP/Contents/MacOS/TokenStatusBar"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>TokenStatusBar</string>
    <key>CFBundleIdentifier</key><string>so.charles.token-status-bar</string>
    <key>CFBundleName</key><string>Token Status Bar</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"

pkill -x TokenStatusBar 2>/dev/null || true
pkill -x AITokenLite 2>/dev/null || true
sleep 0.5
open -n "$APP"
sleep 2
if pgrep -x TokenStatusBar > /dev/null; then
    echo "Token Status Bar is running."
else
    echo "Token Status Bar failed to stay running." >&2
    exit 1
fi

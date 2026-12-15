#!/bin/bash
# Builds "AI Limits.app" in build/. Needs the Apple Command Line Tools: xcode-select --install
set -euo pipefail
cd "$(dirname "$0")"
VERSION="1.6"
APP="build/AI Limits.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>it.rocco.ailimits</string>
  <key>CFBundleName</key><string>AI Limits</string>
  <key>CFBundleExecutable</key><string>AILimits</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>it</string></array>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
xcrun swiftc -swift-version 5 -O -target arm64-apple-macos13.0 Sources/*.swift -o "$APP/Contents/MacOS/AILimits"
codesign --force --sign - "$APP"
echo "Built: $PWD/$APP"

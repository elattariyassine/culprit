#!/bin/sh
# Builds a release binary and wraps it in build/Culprit.app (ad-hoc signed).
set -e
VERSION="${VERSION:-0.1.0}"  # the release workflow sets these from the tag and run number
BUILD="${BUILD:-1}"
cd "$(dirname "$0")"
swift build -c release --arch arm64 --arch x86_64  # runs on Apple silicon and Intel
BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)
APP=build/Culprit.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp brand/Culprit.icns "$APP/Contents/Resources/Culprit.icns"
cp "$BIN/Culprit" "$APP/Contents/MacOS/Culprit"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Culprit</string>
  <key>CFBundleIdentifier</key><string>dev.culprit.Culprit</string>
  <key>CFBundleIconFile</key><string>Culprit</string>
  <key>CFBundleExecutable</key><string>Culprit</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>LSMultipleInstancesProhibited</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Built $APP"

cp "$BIN/probe" build/probe
ditto -c -k --keepParent build/Culprit.app build/Culprit.zip  # attach to a GitHub Release; the site links to releases/latest

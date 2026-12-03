#!/bin/sh
# Builds "AV Tester.app" into ./build
set -e
cd "$(dirname "$0")"
swift build -c release
APP="build/AV Tester.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp AppIcon.icns "$APP/Contents/Resources/"
cp .build/release/AVTester "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
codesign --force --sign - "$APP"
echo "Built $APP"

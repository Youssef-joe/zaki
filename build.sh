#!/bin/bash
# Builds build/Zaki.app. Needs only the Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP=build/Zaki.app
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
# Replace rather than overwrite: macOS kills a running app whose binary changes underneath it.
rm -f "$APP/Contents/MacOS/Zaki"
cp .build/release/Zaki "$APP/Contents/MacOS/Zaki"
codesign --force --sign - "$APP"
echo "Built $PWD/$APP"

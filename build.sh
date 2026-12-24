#!/bin/bash
# Builds build/Zaki.app. Needs only the Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP=build/Zaki.app
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
cp .build/release/Zaki "$APP/Contents/MacOS/Zaki"
codesign --force --sign - "$APP"
echo "Built $PWD/$APP"

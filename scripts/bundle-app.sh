#!/bin/zsh
# Build a release binary and wrap it in Quay.app (ad-hoc signed).
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP="Quay.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/release/Quay" "$APP/Contents/MacOS/Quay"
cp "Resources/Info.plist" "$APP/Contents/Info.plist"
[[ -f "Resources/AppIcon.icns" ]] && cp "Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP" 2>/dev/null || true
echo "Built: $PWD/$APP"

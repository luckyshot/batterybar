#!/bin/zsh
# Build and sign in a temporary directory so a failed compile preserves the last build.
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p build
work=$(mktemp -d build/batterybar.XXXXXX)
trap 'rm -rf "$work"' EXIT
app="$work/BatteryBar.app"
binary="$app/Contents/MacOS/BatteryBar"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/"

for arch in arm64 x86_64; do
  swiftc -Osize -whole-module-optimization -target "$arch-apple-macos13.0" Sources/*.swift -o "$work/$arch"
done
lipo -create "$work/arm64" "$work/x86_64" -output "$binary"
strip -x "$binary"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

rm -rf build/BatteryBar.app
mv "$app" build/
echo "Built build/BatteryBar.app"

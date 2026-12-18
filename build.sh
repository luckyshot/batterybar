#!/bin/zsh
# Builds BatteryBar.app into ./build (universal binary, ad-hoc signed).
set -euo pipefail
cd "$(dirname "$0")"

APP=build/BatteryBar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"

for arch in arm64 x86_64; do
  swiftc -O -target $arch-apple-macos13.0 Sources/main.swift -o build/BatteryBar-$arch
done
lipo -create build/BatteryBar-arm64 build/BatteryBar-x86_64 -output "$APP/Contents/MacOS/BatteryBar"
rm build/BatteryBar-arm64 build/BatteryBar-x86_64

codesign --force --sign - "$APP"
echo "Built $APP"

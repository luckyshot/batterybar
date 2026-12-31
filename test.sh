#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p build
swiftc Sources/Battery.swift Sources/Load.swift Sources/Sleep.swift Tests/main.swift -o build/tests
build/tests

./build.sh
icon=$(plutil -extract CFBundleIconFile raw build/BatteryBar.app/Contents/Info.plist)
cmp Resources/AppIcon.icns "build/BatteryBar.app/Contents/Resources/$icon"
binary=build/BatteryBar.app/Contents/MacOS/BatteryBar
arches=$(lipo -archs "$binary")
[[ " $arches " == *" arm64 "* && " $arches " == *" x86_64 "* ]] || exit 1
"$binary" --render build/samples.png --samples
sips -g pixelWidth -g pixelHeight build/samples.png
if "$binary" --render >/dev/null 2>&1; then
  echo "Expected a missing output path to fail" >&2
  exit 1
fi
if "$binary" --render build --samples >/dev/null 2>&1; then
  echo "Expected writing to a directory to fail" >&2
  exit 1
fi
echo "Build and preview checks passed"

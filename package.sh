#!/bin/zsh
# Package the tested build, then verify the exact bundle users will extract.
set -euo pipefail
cd "$(dirname "$0")/build"
app=BatteryBar.app
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
archive="BatteryBar-$version.zip"
work=$(mktemp -d ./verify.XXXXXX)
trap 'rm -rf "$work"' EXIT

ditto -c -k --norsrc --noextattr --keepParent "$app" "$archive"
ditto -x -k "$archive" "$work"
codesign --verify --strict --all-architectures "$work/$app"
iconutil -c iconset "$work/$app/Contents/Resources/AppIcon.icns" -o "$work/AppIcon.iconset"
for size in 16 32 128 256 512; do
  for suffix in '' '@2x'; do
    test -s "$work/AppIcon.iconset/icon_${size}x${size}${suffix}.png"
  done
done
shasum -a 256 "$archive" > "$archive.sha256"
shasum -a 256 -c "$archive.sha256"

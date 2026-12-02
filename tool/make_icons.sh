#!/usr/bin/env bash
# Renders assets/icon/app_icon.svg into every platform's icon files.
# Needs rsvg-convert (librsvg) and ImageMagick 7 (magick).
set -euo pipefail
cd "$(dirname "$0")/.."
SVG=assets/icon/app_icon.svg
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

png() { rsvg-convert -w "$1" -h "$1" "$SVG" -o "$2"; }

# Android launcher icons
for d in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  png "${d#*:}" "android/app/src/main/res/mipmap-${d%%:*}/ic_launcher.png"
done

# macOS
for s in 16 32 64 128 256 512 1024; do
  png "$s" "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$s.png"
done

# Windows (multi-size .ico)
for s in 16 24 32 48 64 128 256; do png "$s" "$TMP/$s.png"; done
magick "$TMP"/{16,24,32,48,64,128,256}.png windows/runner/resources/app_icon.ico

# Linux: window icon (bundled) and desktop-entry icon
mkdir -p linux/packaging
png 256 linux/packaging/elm327obd.png

echo "Icons written."

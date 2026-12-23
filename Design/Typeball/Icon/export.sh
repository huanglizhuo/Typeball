#!/bin/bash
# 由本目录的 SVG 写出两端用到的全部 PNG（需要 rsvg-convert 和 ImageMagick）。
# SVG 本身由 make_icon.py 生成。
set -euo pipefail
cd "$(dirname "$0")"
root=../../..
ios=$root/iOS/Typeball/Assets.xcassets
res=$root/android/app/src/main/res
mkdir -p "$ios/BrandMark.imageset" "$res/drawable-xxxhdpi" "$res/drawable-night-xxxhdpi"

png() { rsvg-convert -w "$2" -h "$2" "$1" -o "$3"; }  # svg 边长 png
opaque() { magick "$1" -alpha off -strip "PNG24:$1"; }  # iOS 图标不许带透明通道

png icon.svg 1024 "$ios/AppIcon.appiconset/icon.png"
png icon-dark.svg 1024 "$ios/AppIcon.appiconset/icon-dark.png"
opaque "$ios/AppIcon.appiconset/icon.png"
opaque "$ios/AppIcon.appiconset/icon-dark.png"

# 深色页面上浅色版的球身会和底色混在一起，这里换用 icon-dark.svg 的球身渐变。
dark=$(mktemp)
trap 'rm -f "$dark"' EXIT
sed -e 's/stop-color="#5A6268"/stop-color="#87919A"/' -e 's/stop-color="#31363A"/stop-color="#565E65"/' \
    -e 's/stop-color="#15181A"/stop-color="#2C3135"/' mark.svg >"$dark"
png mark.svg 480 "$ios/BrandMark.imageset/mark.png"
png "$dark" 480 "$ios/BrandMark.imageset/mark-dark.png"
png mark.svg 156 "$res/drawable-xxxhdpi/brand_mark.png"
png "$dark" 156 "$res/drawable-night-xxxhdpi/brand_mark.png"

# 自适应图标的三层都是完整的 108 dp。
for layer in background foreground monochrome; do
  png "android-$layer.svg" 432 "$res/drawable-xxxhdpi/ic_launcher_$layer.png"
done

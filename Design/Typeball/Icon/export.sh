#!/bin/bash
# 写出两端用到的全部 PNG（需要 rsvg-convert 和 ImageMagick）。
# 应用图标来自 appicon.jpg；首页与启动页的球形标志来自 make_icon.py 生成的 mark.svg。
set -euo pipefail
cd "$(dirname "$0")"
root=../../..
ios=$root/iOS/Typeball/Assets.xcassets
res=$root/android/app/src/main/res
mkdir -p "$ios/BrandMark.imageset" "$res/drawable-xxxhdpi" "$res/drawable-night-xxxhdpi"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# 原图自带圆角和白边，系统还会再裁一次，所以把圆角外面补成底色。
bg='#EFEBE2'
magick -size 2000x2000 xc:black -fill white -draw 'roundrectangle 30,30 1969,1969 640,640' -blur 0x24 "$tmp/mask.png"
magick "xc:$bg" -resize '2000x2000!' \( appicon.jpg "$tmp/mask.png" -alpha off -compose CopyOpacity -composite \) -compose over -composite "$tmp/full.png"
# iOS 图标不许带透明通道。
magick "$tmp/full.png" -resize 1024x1024 -alpha off -strip "PNG24:$ios/AppIcon.appiconset/icon.png"

# Android 自适应图标：画布 108 dp，启动器最小裁到直径 72 dp 的圆。缩到 294px 后球和铭牌都在圆内，四周沿用边缘颜色。
magick "$tmp/full.png" -resize 294x294 -virtual-pixel edge -set option:distort:viewport 432x432-69-69 \
  -distort SRT 0 +repage -strip "PNG24:$res/drawable-xxxhdpi/ic_launcher_foreground.png"
magick -size 432x432 "xc:$bg" -strip "PNG24:$res/drawable-xxxhdpi/ic_launcher_background.png"

png() { rsvg-convert -w "$2" -h "$2" "$1" -o "$3"; }  # svg 边长 png
# 深色页面上浅色版的球身会和底色混在一起，这里换一组较亮的球身渐变。
sed -e 's/stop-color="#5A6268"/stop-color="#87919A"/' -e 's/stop-color="#31363A"/stop-color="#565E65"/' \
    -e 's/stop-color="#15181A"/stop-color="#2C3135"/' mark.svg >"$tmp/dark.svg"
png mark.svg 480 "$ios/BrandMark.imageset/mark.png"
png "$tmp/dark.svg" 480 "$ios/BrandMark.imageset/mark-dark.png"
png mark.svg 156 "$res/drawable-xxxhdpi/brand_mark.png"
png "$tmp/dark.svg" 156 "$res/drawable-night-xxxhdpi/brand_mark.png"

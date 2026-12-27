#!/bin/bash
# 写出两端用到的应用图标 PNG（需要 ImageMagick）。
# 应用图标来自 appicon.jpg。
set -euo pipefail
cd "$(dirname "$0")"
root=../../..
ios=$root/iOS/Typeball/Assets.xcassets
res=$root/android/app/src/main/res
mkdir -p "$res/drawable-xxxhdpi"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# 原图自带圆角和白边，系统还会再裁一次，所以把圆角外面补成底色。
bg='#EFEBE2'
magick -size 2000x2000 xc:black -fill white -draw 'roundrectangle 30,30 1969,1969 640,640' -blur 0x24 "$tmp/mask.png"
magick "xc:$bg" -resize '2000x2000!' \( appicon.jpg "$tmp/mask.png" -alpha off -compose CopyOpacity -composite \) -compose over -composite "$tmp/full.png"
# iOS 图标不许带透明通道。
magick "$tmp/full.png" -resize 1024x1024 -alpha off -strip "PNG24:$ios/AppIcon.appiconset/icon.png"
# 启动页 storyboard 加载资产库图标不可靠，复制同一份图标作为 bundle 资源供启动页和首页 logo 使用。
cp "$ios/AppIcon.appiconset/icon.png" "$root/iOS/Typeball/LaunchIcon.png"

# Android 自适应图标：画布 108 dp，启动器最小裁到直径 72 dp 的圆。缩到 294px 后球和铭牌都在圆内，四周沿用边缘颜色。
magick "$tmp/full.png" -resize 294x294 -virtual-pixel edge -set option:distort:viewport 432x432-69-69 \
  -distort SRT 0 +repage -strip "PNG24:$res/drawable-xxxhdpi/ic_launcher_foreground.png"
magick -size 432x432 "xc:$bg" -strip "PNG24:$res/drawable-xxxhdpi/ic_launcher_background.png"


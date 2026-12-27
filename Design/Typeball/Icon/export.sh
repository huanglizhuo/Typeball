#!/bin/bash
# 写出两端用到的应用图标 PNG（需要 ImageMagick）。
# 应用图标来自 appicon.png。
set -euo pipefail
cd "$(dirname "$0")"
root=../../..
ios=$root/iOS/Typeball/Assets.xcassets
res=$root/android/app/src/main/res
mkdir -p "$res/drawable-xxxhdpi" "$res/drawable-nodpi"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# 原图圆角已按实际轮廓抠成透明，这里把圆角外补成底色。
bg='#EFEBE2'
magick "xc:$bg" -resize '2000x2000!' \( appicon.png \) -compose over -composite "$tmp/full.png"
# iOS 图标不许带透明通道。
magick "$tmp/full.png" -resize 1024x1024 -alpha off -strip "PNG24:$ios/AppIcon.appiconset/icon.png"
# 深色图标底色为 #171F23，同样不带透明通道。
magick appicon-dark.png -resize 1024x1024 -alpha off -strip "PNG24:$ios/AppIcon.appiconset/icon-dark.png"
# 启动页 storyboard 加载资产库图标不可靠，单独导出带透明背景的字球与托架图作为 bundle 资源，供启动页和首页 logo 使用。
magick ball.png -resize 1024x1024 -strip "PNG32:$root/iOS/Typeball/LaunchIcon.png"

# Android 自适应图标：画布 108 dp，启动器最小裁到直径 72 dp 的圆。缩到 294px 后球和铭牌都在圆内，四周沿用边缘颜色。
magick "$tmp/full.png" -resize 294x294 -virtual-pixel edge -set option:distort:viewport 432x432-69-69 \
  -distort SRT 0 +repage -strip "PNG24:$res/drawable-xxxhdpi/ic_launcher_foreground.png"
magick -size 432x432 "xc:$bg" -strip "PNG24:$res/drawable-xxxhdpi/ic_launcher_background.png"
# Android 字球 logo：透明底托架与球，供启动页与首页使用。
magick ball.png -resize 640x640 -strip "PNG32:$res/drawable-nodpi/ball.png"

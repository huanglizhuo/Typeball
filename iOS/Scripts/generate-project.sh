#!/bin/bash
# 由 project.yml 生成 Typeball.xcodeproj（通过 xcodegen）。
set -euo pipefail
cd "$(dirname "$0")/.."

# 中文引擎与词库不进 Git，缺少时先运行对应脚本。
[ -d Vendor/librime/librime.xcframework ] || { echo "缺少 librime：先运行 Scripts/build-librime.sh" >&2; exit 1; }
[ -d Vendor/pinyin-data/build ] || { echo "缺少拼音词库：先运行 Scripts/build-pinyin-data.sh" >&2; exit 1; }

xcodegen generate

#!/bin/bash
# 生成 ClothType.xcodeproj（通过 xcodegen）。
# 所有源文件均显式列出（按目录枚举 *.swift），避免把 wav/README/manifest
# 等非源码文件当资源打包；Samples 只以一个 folder reference 进 bundle。
# MechanicalUI / KeyboardAudio 的文件出现或增删后重跑本脚本即可。
set -euo pipefail
cd "$(dirname "$0")/.."

# 中文引擎与词库不进 Git，缺少时先运行对应脚本。
[ -d Vendor/librime/librime.xcframework ] || { echo "缺少 librime：先运行 Scripts/build-librime.sh" >&2; exit 1; }
[ -d Vendor/pinyin-data/build ] || { echo "缺少拼音词库：先运行 Scripts/build-pinyin-data.sh" >&2; exit 1; }
PINYIN_RESOURCES='      - { path: Vendor/pinyin-data, type: folder, buildPhase: resources }
      - { path: Vendor/NOTICES, type: folder, buildPhase: resources }'
RIME_DEPENDENCY='      - { framework: Vendor/librime/librime.xcframework, embed: false }'

source_files() {  # $1 = 目录（*.swift）
  local dir="$1" out=""
  if [ -d "$dir" ]; then
    for f in "$dir"/*.swift; do
      [ -e "$f" ] && out+="      - path: $f"$'\n'
    done
  fi
  printf '%s' "$out"
}

join_parts() {  # 各段以显式换行连接（命令替换会吞段尾换行，需补回）
  local out="" part
  for part in "$@"; do
    [ -z "$part" ] && continue
    if [ -z "$out" ]; then out="$part"; else out+=$'\n'"$part"; fi
  done
  printf '%s' "$out"
}

emit_sources() {  # $1 = 自身源目录
  local parts=() files
  for dir in "$1" "Shared/Core" "Shared/UI" "MechanicalUI" "KeyboardAudio"; do
    files=$(source_files "$dir")
    [ -n "$files" ] && parts+=("$files")
  done
  parts+=("$SKIN_RESOURCES" "$PINYIN_RESOURCES")
  parts+=('      - path: Shared/Resources
        buildPhase: resources')
  join_parts "${parts[@]}"
}

test_sources() {
  join_parts "$(source_files "Tests")" "$(source_files "Shared/Core")" "$(source_files "MechanicalUI")" \
    "$(source_files "Shared/UI")" "$(source_files "KeyboardAudio")" \
    '      - path: ClothType/TrialPaperView.swift
      - path: ClothType/TrialPaperRoll.swift
      - path: ClothType/WorkbenchStyle.swift' "$SKIN_RESOURCES" "$PINYIN_RESOURCES" '      - path: Shared/Resources
        buildPhase: resources'
}

# Both targets package each registered art and audio directory exactly once.
SKIN_RESOURCES=$(python3 - <<'PYTHON'
import json
from pathlib import Path
skins = json.loads(Path("Shared/Resources/skins.json").read_text())
paths = {Path(root) / skin[key] for skin in skins
         for root, key in [("MechanicalUI", "artDirectory"), ("KeyboardAudio", "soundDirectory")]}
for path in sorted(paths):
    if not path.is_dir():
        raise SystemExit(f"Missing skin resource directory: {path}")
    print("      - { path: " + json.dumps(str(path)) + ", type: folder, buildPhase: resources }")
PYTHON
)
APP_SOURCES=$(emit_sources "ClothType")
EXT_SOURCES=$(emit_sources "KeyboardExtension")
TESTS_SOURCES=$(test_sources)

cat > project.yml <<EOF
name: ClothType
options:
  bundleIdPrefix: com.clothtype
  deploymentTarget:
    iOS: "16.0"
  createIntermediateGroups: true
settings:
  base:
    SWIFT_VERSION: "5.9"
    TARGETED_DEVICE_FAMILY: "1,2"
    # 签名保持默认（自动）：模拟器构建无需 development team；真机构建用本机
    # development profile，且账号需能注册 App Group（两个 target 的
    # .entitlements），KeyboardSettings 据此在 App 与键盘间共享偏好。

targets:
  ClothType:
    type: application
    platform: iOS
    sources:
$(printf '%s' "$APP_SOURCES")
      - path: ClothType/Assets.xcassets
      - { path: ClothType/PrivacyInfo.xcprivacy, buildPhase: resources }
      - { path: ClothType/LaunchAnimation.mp4, buildPhase: resources }
      - { path: ClothType/LaunchScreen.storyboard, buildPhase: resources }
    dependencies:
      - target: ClothTypeKeyboard
$RIME_DEPENDENCY
    info:
      path: ClothType/Info.plist
      properties:
        CFBundleDisplayName: ClothType
        CFBundleShortVersionString: "0.1.0"
        CFBundleVersion: "1"
        UILaunchStoryboardName: LaunchScreen
        UIApplicationSceneManifest:
          UIApplicationSupportsMultipleScenes: false
          UISceneConfigurations:
            UIWindowSceneSessionRoleApplication:
              - UISceneConfigurationName: Default
                UISceneDelegateClassName: \$(PRODUCT_MODULE_NAME).SceneDelegate
        UISupportedInterfaceOrientations: [UIInterfaceOrientationPortrait, UIInterfaceOrientationLandscapeLeft, UIInterfaceOrientationLandscapeRight]
        UISupportedInterfaceOrientations~ipad: [UIInterfaceOrientationPortrait, UIInterfaceOrientationPortraitUpsideDown, UIInterfaceOrientationLandscapeLeft, UIInterfaceOrientationLandscapeRight]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.clothtype.app
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
        CODE_SIGN_ENTITLEMENTS: ClothType/ClothType.entitlements

  ClothTypeKeyboard:
    type: app-extension
    platform: iOS
    sources:
$(printf '%s' "$EXT_SOURCES")
      - { path: KeyboardExtension/PrivacyInfo.xcprivacy, buildPhase: resources }
    dependencies:
$RIME_DEPENDENCY
    info:
      path: KeyboardExtension/Info.plist
      properties:
        CFBundleDisplayName: ClothType
        CFBundleShortVersionString: "0.1.0"
        CFBundleVersion: "1"
        NSExtension:
          NSExtensionPointIdentifier: com.apple.keyboard-service
          NSExtensionPrincipalClass: \$(PRODUCT_MODULE_NAME).KeyboardViewController
          NSExtensionAttributes:
            RequestsOpenAccess: true
            PrimaryLanguage: en-US
            IsASCIICapable: true
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.clothtype.app.keyboard
        CODE_SIGN_ENTITLEMENTS: KeyboardExtension/KeyboardExtension.entitlements

  ClothTypeTests:
    type: bundle.unit-test
    platform: iOS
    sources:
$(printf '%s' "$TESTS_SOURCES")
    dependencies:
$RIME_DEPENDENCY
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.clothtype.tests
        GENERATE_INFOPLIST_FILE: YES

  ClothTypeInputUITests:
    type: bundle.ui-testing
    platform: iOS
    sources: [UITests]
    dependencies:
      - target: ClothType
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.clothtype.input-uitests
        GENERATE_INFOPLIST_FILE: YES
        TEST_TARGET_NAME: ClothType

schemes:
  ClothTypeInputUITests:
    build:
      targets:
        ClothType: all
    test:
      config: Debug
      # 测试按中文界面写；App 本身跟随系统语言。
      language: zh-Hans
      region: CN
      targets:
        - ClothTypeInputUITests
  ClothType:
    build:
      targets:
        ClothType: all
    run:
      config: Debug
    test:
      config: Debug
      language: zh-Hans
      region: CN
      targets:
        - ClothTypeTests
  ClothTypeTests:
    build:
      targets:
        ClothTypeTests: all
    test:
      config: Debug
      language: zh-Hans
      region: CN
      targets:
        - ClothTypeTests
EOF

xcodegen generate
echo "project.yml 与 ClothType.xcodeproj 已生成。"

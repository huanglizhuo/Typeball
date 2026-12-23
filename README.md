# Typeball

IBM Selectric 风格的机械打字机键盘，支持 iOS 和 Android。

| 目录 | 内容 |
| --- | --- |
| `iOS/` | App、键盘扩展、测试与工程脚本 |
| `android/` | Android App 与输入法，设计说明见 `android/PLAN.md` |
| `testdata/` | 两端共用的测试向量，由 iOS 测试生成 |
| `Design/Typeball/` | 字球、键帽与机械窗口的 Blender 源文件及导出脚本 |
| `Design/Typeball/Icon/` | 图标与首页标志的 SVG；`export.sh` 写出两端的 PNG |
| `Design/Previews/` | 预览图与视频 |

`.blend` 文件由 Git LFS 管理，克隆前先运行 `git lfs install`。

## 构建

拼音引擎和词库不入库，首次克隆后先各生成一次（需要联网、Xcode、cmake ≥ 3.25）：

```sh
bash iOS/Scripts/build-librime.sh        # 从源码编译 librime
bash iOS/Scripts/build-pinyin-data.sh    # 裁剪并预编译万象词库；加 --check 检查质量
```

工程配置写在 `iOS/project.yml`，直接修改它；增删源文件或改配置后运行脚本重新生成工程：

```sh
bash iOS/Scripts/generate-project.sh   # 需要 xcodegen
open iOS/Typeball.xcodeproj
```

### Android

需要 JDK 17 以上（已在 Android Studio 自带的 JDK 25 上构建）、Android SDK 37、NDK 28.2.13676358 和 CMake 3.31.5。美术、声音、字体与词库直接取自 `iOS/`，所以先生成上面的拼音词库，再编译 Android 版 librime：

```sh
bash android/scripts/build-librime.sh
cd android && ./gradlew :app:assembleDebug
```

键盘逻辑两端各有一份实现，由 `testdata/` 保持一致。改动 Swift 逻辑后，用环境变量 `TEST_RUNNER_UPDATE_VECTORS=1` 运行 iOS 的 `SharedVectorTests` 重写向量，再运行 `./gradlew :core:test`。

## 第三方

- 拼音引擎：[librime](https://github.com/rime/librime)，BSD-3-Clause。
- 拼音词库：[万象拼音 rime_wanxiang](https://github.com/amzxyz/rime_wanxiang)，作者 amzxyz，CC BY 4.0，按词频和通用规范汉字删减。

完整许可见 `iOS/Vendor/NOTICES/`，随 App 一起打包。

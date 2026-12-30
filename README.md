<img src="Design/Typeball/Icon/appicon.png" width="96" alt="Typeball 图标">

# Typeball

设计灵感来源于 IBM Selectric 球式打字机的机械打字机键盘，支持 iOS 和 Android。每按一个键，字球就转到那个字母，敲下去，再右移一格。

<table>
  <tr>
    <th></th>
    <th colspan="2">浅色</th>
    <th colspan="2">深色</th>
  </tr>
  <tr>
    <th>iOS</th>
    <td><img src="Design/Previews/Screenshots/ios-home-light.webp" width="190" alt="iOS 首页，浅色"></td>
    <td><img src="Design/Previews/Screenshots/ios-typing-light.webp" width="190" alt="iOS 试打页，浅色"></td>
    <td><img src="Design/Previews/Screenshots/ios-home-dark.webp" width="190" alt="iOS 首页，深色"></td>
    <td><img src="Design/Previews/Screenshots/ios-typing-dark.webp" width="190" alt="iOS 试打页，深色"></td>
  </tr>
  <tr>
    <th>Android</th>
    <td><img src="Design/Previews/Screenshots/android-home-light.webp" width="190" alt="Android 首页，浅色"></td>
    <td><img src="Design/Previews/Screenshots/android-typing-light.webp" width="190" alt="Android 试打页，浅色"></td>
    <td><img src="Design/Previews/Screenshots/android-home-dark.webp" width="190" alt="Android 首页，深色"></td>
    <td><img src="Design/Previews/Screenshots/android-typing-dark.webp" width="190" alt="Android 试打页，深色"></td>
  </tr>
</table>

## 功能

- **中文拼音和英文**：点地球键切换中英文，长按切换系统输入法。中文模式下也能直接打出英文词。
- **拼音容错**：自动处理 `zhogn` 这类错拼；平翘舌、前后鼻音、n/l 模糊音可以分别打开。
- **英文纠错**：按空格时改正有把握的错词，紧接着按退格恢复原词。
- **快捷手势**：长按字母输入数字和符号，按住空格移动光标，按住退格左滑删除整词。
- **剪贴板**：刚复制的文字可以一键粘贴。历史记录默认关闭，打开后可以固定常用内容。
- **外观**：深色和浅色默认跟随系统，也可以手动选；界面有简体中文和英文。
- **反馈**：按键音、震动和按键预览都可以单独关闭。
- **试打页**：在稿纸上打字，可以重播打字过程，或把稿纸分享成图片。

## 隐私

输入内容不会上传，Android 版没有申请联网权限。本机会记住选过的词和撤销过纠正的词，可以在设置里关闭或清除。

iOS 的“完全访问”是可选的，用于在其他 App 里播放按键音、同步设置和显示粘贴按钮，不开也能打字。

## 目录

| 目录 | 内容 |
| --- | --- |
| `iOS/` | App、键盘扩展、测试与工程脚本 |
| `android/` | Android App 与输入法，设计说明见 `android/PLAN.md` |
| `testdata/` | 两端共用的测试向量，由 iOS 测试生成 |
| `Design/Typeball/` | 字球、键帽与机械窗口的 Blender 源文件及导出脚本 |
| `Design/Typeball/Icon/` | 应用图标原图与首页标志的 SVG；`export.sh` 写出两端的 PNG |
| `Design/Previews/` | 预览图与视频；`Screenshots/` 是上面的 App 截图 |

`.blend` 文件由 Git LFS 管理，克隆前先运行 `git lfs install`。

## 构建

最低支持 iOS 16 和 Android 8.0（API 26）。

拼音引擎和词库不入库，首次克隆后先各生成一次（需要联网、Xcode、cmake ≥ 3.25）：

```sh
bash iOS/Scripts/build-librime.sh        # 从源码编译 librime
bash iOS/Scripts/build-pinyin-data.sh    # 裁剪并预编译万象词库；加 --check 检查质量
```

### iOS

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

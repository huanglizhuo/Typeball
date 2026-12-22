# ClothType

IBM Selectric 风格的 iOS 机械打字机键盘。

| 目录 | 内容 |
| --- | --- |
| `iOS/` | App、键盘扩展、测试与工程脚本 |
| `Design/Typeball/` | 字球、键帽与机械窗口的 Blender 源文件及导出脚本 |
| `Design/Previews/` | 预览图与视频 |

`.blend` 文件由 Git LFS 管理，克隆前先运行 `git lfs install`。

## 构建

拼音引擎和词库不入库，首次克隆后先各生成一次（需要联网、Xcode、cmake ≥ 3.25）：

```sh
bash iOS/Scripts/build-librime.sh        # 从源码编译 librime
bash iOS/Scripts/build-pinyin-data.sh    # 裁剪并预编译万象词库；加 --check 检查质量
```

`iOS/project.yml` 由脚本生成，请修改脚本而不是 yml：

```sh
bash iOS/Scripts/generate-project.sh   # 需要 xcodegen
open iOS/ClothType.xcodeproj
```

## 第三方

- 拼音引擎：[librime](https://github.com/rime/librime)，BSD-3-Clause。
- 拼音词库：[万象拼音 rime_wanxiang](https://github.com/amzxyz/rime_wanxiang)，作者 amzxyz，CC BY 4.0，按词频和通用规范汉字删减。

完整许可见 `iOS/Vendor/NOTICES/`，随 App 一起打包。

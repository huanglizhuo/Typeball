# ClothType

IBM Selectric 风格的 iOS 机械打字机键盘。

| 目录 | 内容 |
| --- | --- |
| `iOS/` | App、键盘扩展、测试与工程脚本 |
| `Design/Typeball/` | 字球、键帽与机械窗口的 Blender 源文件及导出脚本 |
| `Design/Previews/` | 预览图与视频 |

`.blend` 文件由 Git LFS 管理，克隆前先运行 `git lfs install`。

## 构建

`iOS/project.yml` 由脚本生成，请修改脚本而不是 yml：

```sh
bash iOS/Scripts/generate-project.sh   # 需要 xcodegen
open iOS/ClothType.xcodeproj
```

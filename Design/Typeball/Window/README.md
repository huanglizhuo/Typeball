# Selectric 红色机械窗口

用 Blender 5.3 打开 `Selectric.blend` 即可编辑。场景已内嵌刻度和铭牌字体，金属、烤漆、橡胶等材质都在文件内。打开时为实体视图，按 F12 可查看 Cycles 光照、反射和细纹。

| 相机 | 输出文件 | 分辨率 |
| --- | --- | --- |
| 01 / Assembly | Assembly.png | 2560 × 1360 |
| 02 / Keyboard | Keyboard.png | 2464 × 728 |
| 03 / Mechanism | Carrier.png | 1840 × 1036 |

三张图共用同一台机器和灯光。手动换相机时请一并调整输出分辨率。Keyboard 是正面构图预览，未接入 App。

## 调整部件

- 选中 `CARRIER  |  Move X`，按 G、X 移动滑座，字头、支架和色带导向架会一同移动。默认 X 为 −1.95，行程限制为 ±4.35。
- `TYPEBALL  /  Rotate me` 单独控制字头方向。`Type  T` 的第二个材质槽使用墨黑材质，侧边保留镍色。当前为静态示例。
- `PLATEN  |  Rotate X` 控制滚筒及两端手轮，压纸杆与刻度尺保持固定。

外形按红色真机照片估算，略微放大字头以方便辨认字符。内部构造用于展示安装关系，未经实物测量或机械公差验证。

## 重新生成

脚本使用上一级的原始 Typeball.blend 和 macOS 系统字体。在本目录执行以下命令会重建并覆盖本目录的 Selectric.blend 和三张 PNG。手动编辑过的场景请先另存。

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b ../Typeball.blend --python-exit-code 1 -P assemble.py -- final
```

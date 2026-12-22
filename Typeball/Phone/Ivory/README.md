# TYPEBALL · 象牙白

打开 [Ivory.blend](Ivory.blend)，按空格预览。工程只有象牙白场景，已打包字体和 48 kHz 立体声混音。时间轴的标记对应实际触底或击纸时刻。实体模式方便检查行程，墨迹切换、金属反射和键帽底部的阴影以 Cycles 渲染为准。

- [正片](Ivory.mp4) 为 1200 × 1320，30 fps，共 366 帧，时长 12.2 秒。[定帧](Ivory.png) 取自末帧。
- [机械特写](Ivory-Detail.mp4) 为 1440 × 360，30 fps。相机 05 以半帧为间隔采样第 134 至 213.5 帧，声音同步降速。重点观察误击 X、退格、补 D 和归位。
- 画面按 390 pt 手机宽度设计。机身高度约 324 pt。初始选中 LAYOUT  /  Compact toggle，在物体属性的自定义属性里勾选 Compact，候选栏收起后高度约为 294 pt。字母区的键心和触摸位置保持不变。
- 摄像机 Ivory  /  full take 对应全景，01 • Keyboard 适合单独查看键盘，05 • Satin nickel 对应机械特写。相机各自的输出比例见其自定义属性。

## 机械反馈

| 帧 | 动作 | 观察点 |
| --- | --- | --- |
| 14–30 | Shift 和 H | 琥珀灯亮，换挡键锁止，H 落纸后解锁 |
| 50、59 | 连击 L | 同一字模连续击发，两次独立的回弹和进位 |
| 84 | 空格 | 宽键下沉，滑座前进一步，字球不击纸 |
| 141、159、173 | 错字与纠正 | X 着墨，退格向左移动一格，D 重新选字 |
| 193–210 | 回车 | 滚筒转动，纸张上移 37 pt，滑座减速触底并轻微回弹 |
| 221、231 | Shift 和 T | 第二行开始，短暂保持换挡状态 |
| 321、336、349 | 符号页 | 123 切换到符号组，输入叹号，ABC 切回字母 |

使用原工程的 42 个凸字、键帽、托架、色带、滚筒及棚灯。字球以实际凸字的球面位置计算俯仰和最短旋转路径。标尺有 36 个半字距间隔，指针每个字符走两格。为了在正面镜头中看清运动，字球放大约 9.5%，字体统一用大写字模代表大小写。退格抹字与符号页按手机输入法习惯表现。候选词为这一次表演预设，未改动 iOS 键盘扩展。

## 重建与渲染

在本目录运行。原始 Keyboard.blend 只读，以下步骤会重建本目录产物。重建前请另存手工修改。需要 Blender 5.3、FFmpeg、Python 3 和 numpy、scipy、soundfile、opencv-python。仅打开工程不需要安装这些 Python 库。

```sh
work=$(mktemp -d)
blender_bin=/Applications/Blender.app/Contents/MacOS/Blender
python3 sound.py "$work"
"$blender_bin" -b ../Keyboard.blend --python-exit-code 1 -P build.py -- "$work"
"$blender_bin" -b Ivory.blend --python-exit-code 1 -P render.py -- "$work" main
python3 encode.py "$work" main
"$blender_bin" -b Ivory.blend --python-exit-code 1 -P render.py -- "$work" macro
python3 encode.py "$work" macro
```

正片按固定机位缓存未变化的区域，画面按相机原始坐标合并。更改相机、切换紧凑版或编辑时间轴后请用 Blender 直接渲染整帧，避免沿用这次默认布局的区域缓存。声音在视频序列编辑器里，可单独静音。

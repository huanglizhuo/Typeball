# Selectric 手机输入法 · 双主题

用 Blender 5.3 打开 Keyboard.blend，右上角场景列表可以切换两套配色。默认打开 01 • Ivory。按 F12 查看 Cycles 成片，实体视图仅用于编辑。

| 场景 | 配色 | 输入法局部 | 竖屏预览 |
| --- | --- | --- | --- |
| 01 • Ivory | App 的米白机壳、象牙白及海军蓝键帽、红色回车 | [键盘](Ivory-Keyboard.png) | [整屏](Ivory-Phone.png) |
| 02 • Cherry | 樱桃红烤漆、石墨灰字母键、深色功能键、象牙白回车 | [键盘](Cherry-Keyboard.png) | [整屏](Cherry-Phone.png) |

[手机并排预览](Compare.png) 使用两张整屏渲染作为 Blender 手机模型的屏幕。编辑器、状态栏和手势条只用来演示屏幕占比。切换场景仅影响 Blender。当前模型展示字母页，球面上的 T 为静态着墨示例。

## 柔光镍色球形字头

[同光照对比](Typeball-Compare.png) 左边是调整前，右边是当前渲染。查看 [米白版字头](Ivory-Typeball.png) 或 [樱桃红版字头](Cherry-Typeball.png)。相机 05 • Satin nickel 使用与键盘相同的正交观察方向，特写分辨率为 1212 × 720。

70 块球面使用独立镍材质，粗糙度由 0.305 调至 0.418，金属度由 0.875 调至 0.775。凸字表面、倒角和凹槽的粗糙度分别为 0.515、0.404 和 0.442。程序纹理提供细微表面起伏。支架和紧固件沿用原材质，黑色 T 也保持不变。特写对比图记录此次修改，不随重新生成而变化。

## 沿 Z 轴向上收窄的磨砂键帽

[正交侧视图](Side.png) 和 [斜视近景](Oblique.png) 使用键盘中 W 键的同一份网格。左侧为米白主题的象牙白键，右侧为樱桃红主题的石墨灰键。

- 从宽底座沿 Z 轴向上，四面侧壁同时向内收窄，再以小圆角过渡到微凹键面。各层截面都是同心圆角矩形，俯视时左右边平行。
- 普通字母键在底座最宽处为 32.3 × 43.9，到键肩收窄为 25.1 × 36.7。对应的高度分别为 Z = −0.42 和 Z = 10.37。底缘和键肩上方另有倒圆。尺寸为 Blender 场景单位，不代表实体制造尺寸或按键行程。
- 侧视相机沿 X 轴水平观察，画面横向为键帽深度，纵向为 Z 轴。两种配色使用相同尺寸。
- 键帽用无清漆磨砂塑料材质，粗糙度 0.635。细颗粒由程序纹理生成，字头和导轨仍用金属材质。
- 主光 Upper left • daylight 从屏幕左上方照向右下，延续之前的灯位和柔边阴影。键位、行距和机械开窗保持原有尺寸。
- Blender 的第三个场景 03 • Keycap profile 默认输出 Side.png，分辨率为 1800 × 600。改用 04 • Shoulder 相机并设置 1800 × 890 可输出斜视图。两张图都使用与键盘场景共享的键帽网格。

Matte.png 和 Depth.png 仅作历史版本记录，未包含这次调整。

## 比例

- 采用项目 KeyboardHeightProfile 中 390 × 844 pt 竖屏的 335 pt 占用高度。整屏按 3 倍输出 1170 × 2532，键盘为 1170 × 1005。此为设计预览，未连接 iOS 键盘扩展。
- 横向键位来自 SelectricLayout.Keybed，10、9、9、4 四排。底排宽度权重分别为 1.4、1.1、5、2.5。保留 32 个键和第二排半键错位。纵向按移动端视觉需求调整为 51 pt 行距，键帽约 44 pt 高。四排共占 204 pt，包含行间距。
- 候选区占前 41 pt。机械开窗 368 × 53 pt，约占输入法高度的 15.8%。上下结构包含铭牌和边距。字头、托架、刻度和滚筒来自上一级 Window 工程，重新调整了安装关系，手机壳取代了桌面机型的侧手轮和拨杆。
- 米白版以 SelectricFinish 中的材质色值和蓝色键位为起点。为抵消灯光和 AgX 的影响做了亮度与色调调整。手机上的实际色彩会受实时渲染和显示设置影响。

## 编辑

在场景中使用 01 • Keyboard 相机渲染键盘区域。切换到 02 • 390 × 844 相机后，把渲染尺寸改成 1170 × 2532，再输出整屏。键盘原点位于左上，X 向右，Y 向上，一个场景单位对应一个逻辑点。图层 10 至 13 是四排按键。两个场景共用机械总成和按键网格，配色通过对象材质槽区分。15 组为编辑器示意。移动 CARRIER 物体可调整字头横向位置。

如需从头生成，在本目录运行下列命令。需要 Blender 5.3、macOS 的 Courier New Bold 字体与 ../Window/Selectric.blend。执行会覆盖本目录的同名工程和预览，请先另存手工修改。

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b ../Window/Selectric.blend --python-exit-code 1 -P phone.py -- final
/Applications/Blender.app/Contents/MacOS/Blender -b --python-exit-code 1 -P compare.py
```

## 输入与退格动画

[米白版](Ivory-Typing.mp4) 和 [樱桃红版](Cherry-Typing.mp4) 均为 1040 × 1200、30 fps、7.2 秒。画面截取手机键盘及上方一行纸面，保留原键位和行距。[按键阴影特写](Keypress.png) 左列为松开，右列为按到底，分别展示 T 与退格键。[半速机械特写](Typeball-Motion.mp4) 单独展示字头和托架，使用米白版原始渲染帧，无声。

[Typing.blend](Typing.blend) 包含两套配色。时间轴第 19、43、67、91 帧依次打印 t、y、p、e。第 137、157、177、197 帧依次退格。退格后，托架左移一格，球面朝向剩余文字的最后一个字符。删空后字头回到起点并清除黑色标记。着墨通过材质节点动画控制，需在渲染视图查看。声音在导出 MP4 时按接触帧加入，使用项目 iOS/KeyboardAudio/Samples 里的原始录音。

在本目录重新生成动画和视频需要 Blender、FFmpeg、Python 3 以及 numpy、opencv-python、soundfile。下面的命令会覆盖同名动画和预览，不影响 Keyboard.blend。每次使用新临时目录，避免复用旧帧。分区渲染用于此固定机位和动作，改动取景或动画后也可直接在 Blender 中渲染完整帧序列。

```sh
B=/Applications/Blender.app/Contents/MacOS/Blender
work=$(mktemp -d)
"$B" -b Keyboard.blend --python-exit-code 1 -P preview_typing.py -- make "$work"
"$B" -b Typing.blend --python-exit-code 1 -P press_stills.py -- "$work"
for theme in Ivory Cherry; do
  "$B" -b Typing.blend --python-exit-code 1 -P render_typing.py -- "$theme" "$work"
  python3 encode_typing.py "$theme" "$work"
done
```

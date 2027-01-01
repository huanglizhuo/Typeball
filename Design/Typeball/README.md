# 球形字头

直接打开 `Typeball.blend` 即可编辑。文件包含全部几何体、程序材质、三台相机和棚拍灯光，打开时无需安装字体或 Python 依赖。

- 默认选中 `TYPEBALL  /  Rotate me`。按 R、Z 再移动鼠标，可绕竖轴旋转整球。按 Esc 取消。
- 展开 `Relief • 42 glyphs` 可逐个选择凸字。字模已经转为贴合球面的网格，可在编辑模式修改顶点。各圈的字中心相隔约 25.714°。
- 凸字的正面使用 `02a • Fine blasted type faces` 细磨砂材质，粗糙度 0.435。倒角和侧面使用 `02b • Satin type bevels`，粗糙度 0.32。两者可以分别调节。局部渲染见 [Detail.png](Detail.png)。
- `Housing • 14 × 5` 包含 70 块面板、内胆和底座。`Crown • midnight blue` 包含顶盖、密封圈和浮雕标记。
- 面板之间采用浅圆角槽。按球壳半径 14 毫米计算，赤道附近槽口含两侧圆角宽约 0.85 毫米，槽底宽约 0.25 毫米，槽深约 0.10 毫米。
- 按 F12 用 Cycles 渲染正面。灯光和地面在工作视图内隐藏，渲染时启用。另有两台相机可查看顶盖和背面。
- `Typeball.glb` 保留独立网格、层级和基本金属材质，单位为米。程序微纹理、环境遮蔽和棚拍布光仅在 Blender 中使用。

依据单张正面图还原，设球壳外径为 28 毫米，凸字额外高约 0.45 至 0.48 毫米。背面字符布局、底座和顶盖标记为推定造型。模型供视觉展示，各零件单独封闭且相互嵌合，未合并成打印实体，也未设计内部传动结构。

## 重新生成

只在需要从头生成时使用以下命令。原始建模环境为 macOS、Blender 5.3 和仓库内的 Zilla Slab SemiBold 字体（[fonts/](fonts)，SIL OFL 1.1）。执行会覆盖本目录的同名模型与渲染图，请先另存手动编辑的版本。

```sh
uv run --python 3.11 --with fonttools,numpy,shapely,triangle outlines.py
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python-exit-code 1 -P build.py -- 2048 final
```


## iOS 键帽与机械窗口

[原速实录](iOS/Travel/Typing.mp4) · [三分之一速回放](iOS/Travel/Slow.mp4) · [完整试打页](iOS/Travel/Trial.png) · [键盘局部](iOS/Travel/Keyboard.png) · [按下前后](iOS/Travel/Press.png)

实录来自 iPhone 17e 模拟器的 App 试打页，使用米白配色。录像保留输入行和键盘，没有音轨。复现时运行 TypeballInputUITests 中的 `SkinWorkflowTests/testSelectricKeyTravelAndReverseTyping`。每键按住 0.20 秒，依次输入 T、y、p、e，再按四次退格。测试检查每次输入后的文本，并保留空白、输入完成和删空时的整屏截图。按下前后对照图取自录屏，左列为静止，右列为触底。

- 键帽沿 Z 轴上窄下宽。Cycles 用同一盏左上主光渲染键帽、定位条和固定键槽。每个键盘实例内相同样式共用图像。原生字符和图标跟随键面移动，切换字符页沿用现有键位与触摸区域。
- 正常速度下，键帽用 55 毫秒下沉，松开后在 125 毫秒内越过原位再回落，最大超程为键程的 6.5%。按下时外侧投影缩短，键槽内阴影加深。开启减弱动态效果后省略回弹和字球冲击。
- 键帽、托架、字球和色带由同一个 CADisplayLink 驱动。编辑器立即处理按键，无需等待动画结束。退格按删除后光标前的字符选字。若该字符只在另一页上，切回相应页时再着墨。删空、无法获取上下文或遇到没有字模的字符时清除墨色。
- 四个可换字球（`letters`、`lowercase`、`numbers`、`symbols`）的三圈排列由 `iOS/Shared/Core/TypeWheel.swift` 的 `bands` 定义，每球三圈、每圈 14 格。导出脚本直接编译该文件得到排列，不再从键盘键位推导槽位。键盘本身仍按 QWERTY 排列。

上一版机械窗口的 [Blender 参考](iOS/Window/Blender.png)、[App T 键](iOS/Window/T.png) 和 [整张键盘](iOS/Window/Keyboard.png) 留作对照。

### 随动放大镜 · Blender 设计稿

用 Blender 5.3 打开 [Ivory-Magnifier.blend](Phone/Ivory/Cradle/Ivory-Magnifier.blend)，按 F12 查看第 102 帧的 W。实体视图隐藏镜片表面，Cycles 渲染时才可见折射。原始 [Ivory.blend](Phone/Ivory/Cradle/Ivory.blend) 仍用于 App 导出。

- [原字球](../Previews/Magnifier/Original-W.png) · [放大镜](../Previews/Magnifier/Typeball-W.png) · [击打瞬间](../Previews/Magnifier/Typeball-Strike.png) · [键盘全景](../Previews/Magnifier/Keyboard.png)
- [上圈 T](../Previews/Magnifier/Typeball-T.png) · [中圈 O](../Previews/Magnifier/Typeball-O.png) · [下圈 A](../Previews/Magnifier/Typeball-A.png)
- 在 `18  |  Magnifier • optical carriage` 集合内调整镜架。镜筒外径 33.6 pt，通光直径 27.6 pt，中心倍率约 2.2 倍。镜片随滑座移动，驱动器补偿击打时的抬升和后退。切换到 `01 • Keyboard` 相机时，将分辨率设为 1560 × 1296。

需要重新生成时，在仓库根目录运行以下命令。它会覆盖放大镜版本和对应的预览图，请先另存手工修改。

```sh
cradle=Design/Typeball/Phone/Ivory/Cradle
/Applications/Blender.app/Contents/MacOS/Blender -b "$cradle/Ivory.blend" --python-exit-code 1 -P "$cradle/magnifier.py" -- --render
```

### 资源和尺寸

主 App 和键盘扩展共用 `iOS/MechanicalUI/selectric`，运行时不需要 Blender。视觉基准是 [Keyboard.blend](Phone/Keyboard.blend) 的 01 • Ivory 场景。导出脚本只在内存中改变物体可见性和相机位置，保留实际的灯光、环境反射、曝光与 AgX 变换。

| 资源 | 尺寸 | 用途 |
| --- | --- | --- |
| window-track | 1472 × 212 | 固定的机械腔体、滚筒、刻度、导轨和轴承 |
| window-cast | 424 × 212 | 机构投射到固定导轨上的阴影 |
| window-carrier | 424 × 212 | 随字头移动的后托架与球座 |
| window-ribbon | 424 × 212 | 敲击时抬起的色带 |
| key-* | 每帧高 138 px，纵向 10 帧 | 8 种键帽，第 1 帧为回弹最高点，第 2 帧为静止，其余 8 帧逐步下沉 |
| window-contact | 424 × 212 | 球体投射到支架上的接触阴影 |
| window-fork | 424 × 212 | 位于球体前方的叉臂、轴心螺钉和前部滑块 |
| typeball-nickel、frost、bevel | 各 512 × 512 | 正交材质采样图：镍壳和凸字磨砂面由 icon_probe.py 从 App 图标实测，倒角仍由 Blender 烘焙 |

- 相机沿负 Z 轴观察。窗口为 368 × 53 pt，球心距开窗上沿 32.9 pt，半径 22.93 pt。五张移动图层使用同一个 106 × 53 pt 坐标系。导轨在宽屏上仅延伸空白位置，保留两端轴承和刻度数字的比例。
- 两张阴影图分别取自加载机构前后同一接收面的亮度比。横移时整组随动，敲击时微调接触阴影，换球时减弱遮挡。静态环境反射来自球座位置的材质采样，移动过程中不会实时追踪每个周边零件的倒影。
- Metal 渲染器实时绘制球壳与当前字球凸字网格，按观察空间法线采样 sRGB 材质。颗粒和各球字模遮挡图按线性数据读取。只有当前字符的顶面着黑，换页时由 SelectricInk 保存选择。字球物理槽号为行号乘 14 加列号。
- 每个网格文件先写入小端 UInt32 顶点数。每个顶点依次存放 8 个 Float32，前六项是坐标和法线，最后两项按用途存放字模槽号与相对高度，或面板的遮挡图坐标及材质标记。顶点之后是 UInt16 三角形索引。每个球的顶点数均小于 65536。改变几何时应同时检查 TypeWheel、镜头尺寸和布局测试。
- 四个球的素材文件为 `typeball-<rawValue>.bin` 与 `typeball-<rawValue>-occlusion.png`（rawValue 为 `letters`、`lowercase`、`numbers`、`symbols`）。大写和数字沿用原有字模风格，符号与标点的字重和大小在各球间保持一致。
- 字模取自 [Zilla Slab](https://github.com/google/fonts/tree/main/ofl/zillaslab) SemiBold，载入时缩放到大写高 1507 单位。数字、括号等用字体 `lnum` 特性的等高字形（默认是旧体数字）。字体文件只用于导出，不打进 App。
- 大写与数字高 1，统一横向收窄到 0.88，超宽字上限 0.96，不逐字拉伸。
- 小写 `a–z` 使用统一比例和共同基线：大写高定为局部 0.904，升部到降部整体跨度约 1.28（局部纵向约 ±0.64），不伸出面板也不碰相邻圈的字。宽度保持原字比例，仅超宽字横向收窄到上限 0.94。圆角只做小半径柔化，保留 `e`、`a`、`s`、`g` 内白与 `i`、`j` 的点。
- 符号优先用字体原字形按基线定位：引号、`°`、`™` 靠上，`,` `.` `_` `、` 靠下，`•` 居中，`© ®` 与 `™` 单独缩放（`© ®` 另外加粗，否则细圈经不起倒角）。Zilla Slab 没有的 `、 「 」` 用与字重相称的直线绘制，不引入其他字体文件。

### 重新导出

在仓库根目录按需运行以下命令。键帽与窗口需要 Blender 5.3。字球导出还使用 Xcode 与 uv。导出文件位于 `iOS/MechanicalUI/selectric`。

```sh
uv run --with numpy,scipy,opencv-python-headless Design/Typeball/icon_probe.py # 镍壳与凸字磨砂采样图（取自 App 图标）
bash Design/Typeball/export_app.sh --keys    # 键帽、键槽与行程
bash Design/Typeball/export_app.sh --window  # 机械窗口与金属材质
bash Design/Typeball/export_app.sh --wheels  # 球壳、四个球的凸字、遮挡图与颗粒
bash Design/Typeball/export_app.sh           # 全部导出
bash Design/Typeball/export_app.sh --nine-key  # 九宫格球（R67.7，仅 Android）：排列取自 Kotlin 的 TypeWheel.kt，只写到 android/app/src/main/assets/selectric/
```

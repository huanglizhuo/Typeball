# TYPEBALL · 象牙白 · 顶部候选栏

打开 Ivory.blend 后按空格播放。正片为 1200 × 1320，30 fps，12.2 秒。字球特写为 1440 × 360，半速播放第 134–213.5 帧。声音和字体均已打包。按 F12 查看金属反射、墨迹和按键阴影。

候选栏固定于纸面下方，保留三个等宽词位。选中 LAYOUT  /  Compact toggle，在物体的自定义属性里勾选 Compact 可收起候选栏，高度由约 324 pt 变为 294 pt。字球和键盘保持原位。

机械窗口为 368 × 56 pt。上内壁有 36 个半字距间隔，刻线内嵌于钢制凹槽中。移除了原有宽刻度板和红色三角指针。字球直径、凸字、击纸、回弹及字符步进沿用原动画。字球用同一套大写字模模拟大小写。候选内容为预设演示。

播放时可观察第 14–30 帧的换挡和锁止、第 84 帧的空格、第 141–173 帧的退格纠错、第 193–210 帧的回车走纸，以及第 321–350 帧的符号切换。工程中 Ivory  /  full take 为主相机，05 • Satin nickel 为 4:1 特写相机。

重新生成时从上一级 Ivory 目录执行以下命令。重建会刷新 Top 下的同名产物。直接观看或编辑工程时无需这些命令。

```sh
work=$(mktemp -d)
blender_bin=/Applications/Blender.app/Contents/MacOS/Blender
python3 sound.py "$work"
"$blender_bin" -b Ivory.blend --python-exit-code 1 -P Top/revise.py -- "$work"
"$blender_bin" -b Top/Ivory.blend --python-exit-code 1 -P render.py -- "$work" main
python3 encode.py "$work" main Top
"$blender_bin" -b Top/Ivory.blend --python-exit-code 1 -P render.py -- "$work" macro
python3 encode.py "$work" macro Top
```

固定机位按原坐标合并 Cycles 区域渲染。修改相机、切换高度或改变时间轴后请在 Blender 内重新渲染整帧。

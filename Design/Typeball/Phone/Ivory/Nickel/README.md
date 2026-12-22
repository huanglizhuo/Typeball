# TYPEBALL · 象牙白 · 深钛灰字球

用 Blender 5.3 打开 Ivory.blend，按空格播放。字体和立体声混音已打包。实体视图用于查看行程，按 F12 查看 Cycles 金属材质、字模和墨迹。

沿用顶部候选栏、56 pt 机械窗口和原有字球直径。上、下两圈空白纬带各压缩一半，三圈字模的纬带按 26∶28∶26 分配剩余空间。保留全部 70 个球面板和 42 枚原始凸字。球面底色在线性空间调暗 15%，字母材质保持不变。字模纬度跨度增加 22%，经度跨度增加 8%，浮雕高度增加 10%。沟槽的宽度和深度均减少 20%。旋转轴沿用原始滑座，每帧按新的字模纬度修正俯仰。

正片为 1200 × 1320，30 fps，时长 12.2 秒。近景使用相机 05 • Satin nickel，以 1440 × 360 半速呈现第 134–213.5 帧。候选词按演示内容预置，大小写沿用同一套大写字模。打开 LAYOUT  /  Compact toggle 的自定义属性，勾选 Compact 可收起候选栏。

## 重新生成

从上一级 Ivory 目录运行，使用全新临时目录。以下操作会重新生成 Nickel 内同名文件，手工调整后请先另存。固定机位的 Cycles 渲染通过缓存未变化的区域加速。如已修改相机或切换高度，请在 Blender 内重新渲染整帧。

```sh
work=$(mktemp -d)
blender_bin=/Applications/Blender.app/Contents/MacOS/Blender
python3 sound.py "$work"
"$blender_bin" -b Top/Ivory.blend --python-exit-code 1 -P Nickel/finish.py
"$blender_bin" -b Nickel/Ivory.blend --python-exit-code 1 -P render.py -- "$work" main
python3 encode.py "$work" main Nickel
"$blender_bin" -b Nickel/Ivory.blend --python-exit-code 1 -P render.py -- "$work" macro
python3 encode.py "$work" macro Nickel
```

# TYPEBALL · 象牙白 · 一体式缓坡键盘

用 Blender 5.3 打开 Ivory.blend，按空格播放。首选机位为正视图。F12 渲染当前帧，按键特写使用相机 07 • Key dish 和第 38 帧。音轨和界面字体已打包。键面字样已转为网格，无需安装字体。

基于 Nickel/Ivory.blend。机壳和按键底板为连续表面。从机械窗下方起，用 9.82 pt 的弧面过渡 3.25 pt 高差，接入向空格键方向下降的 2° 坡面。32 个键共用相同倾角。各键外廓、安装中心的平面坐标、间距和按压行程不变，无额外侧边隆起或逐排台阶。滑座底下的三个铸件已缩短隐藏部分，避免越过新弧面的下沿。字球、刻度、选字动作和上方候选栏沿用上一版。勾选 LAYOUT  /  Compact toggle 下的 Compact 可以收起候选栏。

外壳使用暖色细磨砂烤漆，键帽为细纹 ABS，键面中心额外内凹 0.51 pt。字母与数字符号根据 Helvetica Neue Medium 的轮廓贴合曲面。字母 H 高 10.45 pt，竖笔画宽约 1.83 pt。候选词为动画预设，大小写共用一套大写字模。

## 重新生成

在上级 Ivory 目录运行。仅重建模型时需要 macOS 上的 Helvetica Neue 和 Python fontTools。已有工程可直接使用第二段命令渲染。以下操作会覆盖 Satin 下同名文件，请先另存手工改动。

```sh
work=$(mktemp -d)
blender_bin=/Applications/Blender.app/Contents/MacOS/Blender
python3 Satin/face.py "$work/medium.ttf"
"$blender_bin" -b Nickel/Ivory.blend --python-exit-code 1 -P Satin/slope.py -- "$work/medium.ttf"
```

```sh
work=$(mktemp -d)
blender_bin=/Applications/Blender.app/Contents/MacOS/Blender
python3 sound.py "$work"
for mode in main macro; do
    "$blender_bin" -b Satin/Ivory.blend --python-exit-code 1 -P render.py -- "$work" "$mode"
    python3 encode.py "$work" "$mode" Satin
done
"$blender_bin" -b Satin/Ivory.blend --python-exit-code 1 -P Satin/closeup.py
```

动画渲染脚本复用固定正视机位的静态区域。如改动相机或切换到紧凑高度，请在 Blender 内重新渲染整帧。

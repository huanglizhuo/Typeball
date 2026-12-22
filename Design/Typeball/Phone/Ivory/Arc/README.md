# TYPEBALL · 象牙白 · 弧面铭牌

使用 Blender 5.3 打开 Ivory.blend。空格键播放，F12 渲染当前帧。音轨和界面字体已打包。默认使用正视相机。07 • Key dish 用于键帽，08 • Rolled nameplate 用于铭牌。选择 LAYOUT  /  Compact toggle，勾选自定义属性 Compact 可以收起候选栏。

键盘沿用 Satin 的 324 pt 总高度。32 个按键和开孔一起向下移动 12 pt，保持各自大小、间距和按压行程。机械窗到首排键帽相隔约 21 pt，底部约 12 pt。壳体以一段 S 形弧面下降 7.55 pt，切向接入 2.8° 的连续坡面。顶部候选区、字球和刻度保持原布局。

03 集合包含铭牌底座、镍色金属包边、深海军蓝珐琅和银色凸字。51 × 9.98 pt 为金属框的正视投影。四层网格都沿机身曲线成形，黑色底座略埋入外壳。弧面和铭牌使用同一高度函数。键盘底板接触阴影的作用距离缩至 2.85 pt，额外的环境遮蔽影响减弱 40%，键帽侧壁的明暗差减至约 15.5%。保留真实投影，键缝采用中性暖灰。

## 重新生成

在上一级 Ivory 目录运行。第一条 Blender 命令从 Satin 重新生成 Arc/Ivory.blend，会覆盖同名文件。若只想重新渲染，请跳过第一条 Blender 命令。帧缓存仅适用于默认正视相机及标准高度。

```sh
work=$(mktemp -d)
blender_bin=/Applications/Blender.app/Contents/MacOS/Blender
"$blender_bin" -b Satin/Ivory.blend --python-exit-code 1 -P Arc/curve.py
python3 sound.py "$work"
for mode in main macro; do
    "$blender_bin" -b Arc/Ivory.blend --python-exit-code 1 -P render.py -- "$work" "$mode"
    python3 encode.py "$work" "$mode" Arc
done
"$blender_bin" -b Arc/Ivory.blend --python-exit-code 1 -P Arc/stills.py
"$blender_bin" -b Arc/Ivory.blend --python-exit-code 1 -P Satin/profile.py
```

侧视图单独展示壳体、铭牌和按键，省略内部机械组件。候选词为演示预设，字球沿用原动画的字模与动作。

## 铭牌与按键联动近景

在同一个终端里沿用上方的临时目录和音轨。镜头从左前方向右移动，以原速的 45% 展示第 225–252 帧的 T、Y 两次击键。

```sh
"$blender_bin" -b Arc/Ivory.blend --python-exit-code 1 -P Arc/track.py -- "$work"
ffmpeg -loglevel error -y -framerate 30 -i "$work/arc%03d.png" -i "$work/Mechanism.wav" -vf 'scale=out_color_matrix=bt709:out_range=tv' -af 'atrim=start_sample=358400:end_sample=401600,asetpts=PTS-STARTPTS,asetrate=21600,aresample=48000,afade=t=in:d=0.06,afade=t=out:st=1.88:d=0.12' -c:v libx264 -crf 14 -pix_fmt yuv420p -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:a aac -b:a 192k -movflags +faststart Arc/Nameplate.mp4
```

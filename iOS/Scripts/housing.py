"""素机壳（R52.6）：观察窗以下填成干净机身，候选条里烘焙的四方格和分隔线去掉。
同一张图里的 TYPEBALL 小牌另裁成 nameplate.png（R61.1）。

输入是固定的 git blob，可以反复运行，结果逐字节相同。改完接着跑 grade-dark.py。
需要 Pillow 和 numpy。
"""
import io
import subprocess
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

art = Path(__file__).resolve().parents[1] / "MechanicalUI/selectric"
BLOB = "3cbd9e1eb48585043d8e20d447dd05da75aa3342"
DECK = 282                      # 94 pt：观察窗下沿以下全部重画
FADE = 500                      # 接缝处各列的颜色过渡到整片机身色所用的行数
STRIP = (34, 81)                # 候选条里要抹掉的东西所在的行
MARKS = [(64, 122), (148, 159), (457, 468), (766, 777)]  # 四方格、三道分隔线


def blur(a, radius):
    """沿第 0 轴的方框模糊（两端按边值延伸）。"""
    pad = np.pad(a, [(radius, radius + 1)] + [(0, 0)] * (a.ndim - 1), mode="edge")
    total = np.cumsum(pad, axis=0)
    n = 2 * radius + 1
    return (total[n:] - total[:-n]) / n


def nameplate(a):
    """银边外缘是 x 509..660、y 297..326；去掉铭文上方一行纯底色，正好 152×29。圆角外透明。"""
    plate = np.delete(a[297:327, 509:661], 4, axis=0)
    h, w = plate.shape[:2]
    mask = Image.new("L", (w * 8, h * 8), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, w * 8 - 1, h * 8 - 1), radius=3 * 8, fill=255)
    alpha = np.asarray(mask.resize((w, h), Image.BOX))
    Image.fromarray(np.dstack([plate, alpha]).astype(np.uint8), "RGBA").save(art / "nameplate.png", optimize=True)


def main():
    raw = subprocess.check_output(["git", "-C", str(art), "cat-file", "blob", BLOB])
    a = np.asarray(Image.open(io.BytesIO(raw)).convert("RGB")).astype(float)
    h, w = a.shape[:2]
    assert (w, h) == (1170, 1260)
    nameplate(a)
    out = a.copy()
    # 细颗粒取自图底部没有任何零件的一段，上下镜像平铺。
    plain = a[1000:1256]
    grain = plain - blur(blur(plain, 6).swapaxes(0, 1), 6).swapaxes(0, 1)
    grain = np.concatenate([grain, grain[::-1]])
    rows = h - DECK
    grain = np.tile(grain, (rows // len(grain) + 1, 1, 1))[:rows]
    seam = blur(a[DECK + 1:DECK + 5].mean(0), 24)  # 下沿那道浅色唇边
    base = plain.reshape(-1, 3).mean(0)
    t = np.clip(np.arange(rows) / FADE, 0, 1)
    t = (t * t * (3 - 2 * t))[:, None, None]
    out[DECK:] = seam[None] * (1 - t) + base * t + grain
    # 候选条：逐行在两侧的纸色之间插值，颗粒取自旁边的空白纸面。
    y0, y1 = STRIP
    for x0, x1 in MARKS:
        left, right = a[y0:y1, x0 - 8:x0].mean(1), a[y0:y1, x1:x1 + 8].mean(1)
        u = ((np.arange(x1 - x0) + .5) / (x1 - x0))[None, :, None]
        paper = a[y0:y1, 200:200 + x1 - x0]
        out[y0:y1, x0:x1] = left[:, None] * (1 - u) + right[:, None] * u + paper - paper.mean(1, keepdims=True)
    Image.fromarray(np.clip(np.round(out), 0, 255).astype(np.uint8)).save(art / "housing.png", optimize=True)


if __name__ == "__main__":
    main()

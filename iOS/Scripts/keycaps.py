"""画出键帽条（R52）：key-ivory / key-navy / key-return，浅色与深色。

每条 10 帧竖排，一帧 46×52 pt（@3x 138×156 px），第 i 帧按下深度 i/9。
外观照 Design 评审稿的 keycap()：单一顶光、无描边、一层向下的软影。4 倍超采样，结果确定。
九宫格切法（两端代码同值）：左右 14、上 14、下 18 pt。需要 Pillow 和 numpy。
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

ART = Path(__file__).resolve().parents[1] / "MechanicalUI/selectric"
SS, S = 4, 3 * 4                     # 超采样倍数；每 pt 的绘图像素
FW, FH = 46, 52                      # 帧
X, Y, W, H, R = 3, 2, 40, 44, 7      # 外轮廓
SIDE, TOP, BOTTOM, FR = 3.3, 2.6, 5.6, 4.8   # 键面内缩与圆角
TRAVEL = 1.9

# 裙边 (上, 下)、键面 (上, 下)
CAPS = {
    False: {"ivory": (("f0ece3", "b3a999"), ("ddd8ce", "e9e5dc")),
            "navy": (("4b7089", "21394a"), ("2f5169", "365b75")),
            "return": (("cd6850", "7b2c1d"), ("a34536", "ad5040"))},
    # 深色字母键面比方案的 #4c5357→#575e62 亮 2 级：方案原值对机身只有 2.36:1。
    True: {"ivory": (("788085", "2b3033"), ("4e5559", "596064")),
           "navy": (("547991", "182c3a"), ("294a61", "31546d")),
           "return": (("c66752", "692619"), ("a2412f", "ac4936"))},
}
# 键面上的字色，与两端的颜色表一致。
LEGEND = {(False, "ivory"): "19292e", (False, "navy"): "f7f3eb", (False, "return"): "f7f3eb",
          (True, "ivory"): "f3ebdc", (True, "navy"): "f3ebdc", (True, "return"): "f3ebdc"}
HINT = {False: "465359", True: "d8d2c6"}     # R53 的角标色
SPACE = {False: "3a464b", True: "d8d2c6"}
DECK_DARK = ("1f2326", "16191b")     # grade-dark.py 画的机身，上→下


def rgb(h):
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)]) / 255


def relative(c):
    c = np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
    return float(c @ [.2126, .7152, .0722])


def contrast(a, b):
    lo, hi = sorted([relative(a), relative(b)])
    return (hi + .05) / (lo + .05)


def check():
    for dark, caps in CAPS.items():
        for name, (_, face) in caps.items():
            stops = [rgb(c) for c in face]
            ratios = [contrast(rgb(LEGEND[dark, name]), c) for c in stops]
            if name == "ivory":      # 角标在键面上沿，空格的语言名在正中
                ratios += [contrast(rgb(HINT[dark]), stops[0]), contrast(rgb(SPACE[dark]), sum(stops) / 2)]
            print("dark" if dark else "light", name, " ".join(f"{r:.2f}" for r in ratios))
            assert min(ratios) >= 4.5, (dark, name, ratios)
    face = sum(rgb(c) for c in CAPS[True]["ivory"][1]) / 2
    deck = sum(rgb(c) for c in DECK_DARK) / 2
    print(f"dark face / deck {contrast(face, deck):.2f}")
    assert contrast(face, deck) >= 2.4


yy, xx = (np.mgrid[0:FH * S, 0:FW * S] + .5) / S      # 像素中心，pt


def sdf(x, y, w, h, r):
    qx = np.abs(xx - x - w / 2) - (w / 2 - r)
    qy = np.abs(yy - y - h / 2) - (h / 2 - r)
    return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r


def ramp(pos, stops):
    """stops: [(位置, (r, g, b, a))]"""
    at = [s[0] for s in stops]
    return np.stack([np.interp(pos, at, [s[1][k] for s in stops]) for k in range(4)], -1)


def solid(colour, a=1.0):
    return (*rgb(colour), a)


WHITE, BLACK = (1, 1, 1), (0, 0, 0)


def over(canvas, paint, mask):
    """预乘叠加。paint 是 RGBA 图或单色。"""
    paint = np.broadcast_to(np.asarray(paint, float), canvas.shape)
    a = paint[..., 3:] * mask[..., None]
    canvas *= 1 - a
    canvas[..., :3] += paint[..., :3] * a
    canvas[..., 3:] += a


def shadow(mask, dy, blur):
    """Canvas 的 shadowOffsetY / shadowBlur（σ = blur / 2）。"""
    im = Image.fromarray((mask * 255).astype(np.uint8))
    moved = Image.new("L", im.size, 0)
    moved.paste(im, (0, round(dy * S)))
    return np.asarray(moved.filter(ImageFilter.GaussianBlur(blur / 2 * S))) / 255


def frame(name, dark, d):
    skirt, face = CAPS[dark][name]
    colored = name != "ivory"
    canvas = np.zeros((FH * S, FW * S, 4))
    outer = (sdf(X, Y, W, H, R) <= 0).astype(float)
    # 接触阴影：按下去时收紧变淡。
    over(canvas, (0, 0, 0, .8) if dark else solid("3e301e", .55),
         shadow(outer, 1.9 + (.3 - 1.9) * d, 3.4 + (1 - 3.4) * d))
    # 裙边
    t = (yy - Y) / H
    over(canvas, ramp(t, [(0, solid(skirt[0])), (.14, solid(face[1])), (.72, solid(face[0])), (1, solid(skirt[1]))]), outer)
    # 侧壁只变明度
    over(canvas, ramp((xx - X) / W, [(0, (*WHITE, .16)), (SIDE / W, (*WHITE, 0)),
                                     (1 - SIDE / W, (*BLACK, 0)), (1, (*BLACK, .22 if dark else .13))]), outer)
    over(canvas, (*BLACK, .16 * d), outer)
    # 键面
    fx, fy, fw, fh = X + SIDE, Y + TOP + TRAVEL * d, W - 2 * SIDE, H - TOP - BOTTOM
    inner = (sdf(fx, fy, fw, fh, FR) <= 0).astype(float)
    cast = (0, 0, 0, .34) if dark or colored else (70 / 255, 58 / 255, 40 / 255, .30)
    over(canvas, cast, shadow(inner, .5, 1.6))
    v = (yy - fy) / fh
    over(canvas, ramp(v, [(0, solid(face[0])), (1, solid(face[1]))]), inner)
    edge = (np.abs(sdf(fx + .3, fy + .3, fw - .6, fh - .6, FR)) <= .3).astype(float)
    top = .26 if dark else .28 if colored else .85
    over(canvas, ramp(v, [(0, (*WHITE, top)), (.35, (*WHITE, 0)), (1, (*WHITE, .10))]), edge)
    over(canvas, (*BLACK, .07 * d), inner)
    # 预乘下缩小，再还原直通道。
    small = canvas.reshape(FH * 3, SS, FW * 3, SS, 4).mean((1, 3))
    a = small[..., 3:]
    colour = np.where(a > 0, small[..., :3] / np.maximum(a, 1e-9), 0)
    return np.round(np.clip(np.dstack([colour, a]), 0, 1) * 255).astype(np.uint8)


if __name__ == "__main__":
    check()
    for dark, caps in CAPS.items():
        out = ART / "dark" if dark else ART
        for name in caps:
            strip = np.concatenate([frame(name, dark, i / 9) for i in range(10)])
            Image.fromarray(strip, "RGBA").save(out / f"key-{name}.png", optimize=True)

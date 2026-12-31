"""由浅色机壳生成深色机壳（R25、R52）。先跑 housing.py；键帽两套都由 keycaps.py 画。"""
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ART = Path(__file__).resolve().parents[1] / "MechanicalUI" / "selectric"
OUT = ART / "dark"
DECK = ("1f2326", "16191b")     # 机身上→下，与 keycaps.py 的对比度断言一致


def hx(h):
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)]) / 255


def luma(a):
    return (a * [.2126, .7152, .0722]).sum(-1)


def ramp(l, stops):
    xs = [s[0] for s in stops]
    cs = np.array([hx(s[1]) for s in stops])
    return np.stack([np.interp(l, xs, cs[:, k]) for k in range(3)], -1)


BAR = [(0, "f4ecdd"), (.25, "efe6d6"), (.60, "4a4c4c"), (.76, "303436"), (.86, "14171a"), (1, "191c1f")]


def rounded(size, box, radius):
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius, fill=255)
    return np.asarray(mask.filter(ImageFilter.GaussianBlur(1))) / 255


def blend(under, over, mask):
    return under * (1 - mask[..., None]) + over * mask[..., None]


def deck(a):
    """竖直渐变的机身，带上浅色图的细颗粒（减半）。"""
    l = Image.fromarray((luma(a) * 255).round().astype("uint8"))
    grain = (luma(a) - np.asarray(l.filter(ImageFilter.GaussianBlur(3))) / 255)[..., None]
    grain[:300] = 0             # 机壳上部有凹槽边沿，不当颗粒取
    grain[300:] = np.clip(grain[300:], -.02, .02)
    t = (np.arange(a.shape[0]) / (a.shape[0] - 1))[:, None, None]
    return hx(DECK[0]) * (1 - t) + hx(DECK[1]) * t + grain * .5


def housing():
    a = np.asarray(Image.open(ART / "housing.png").convert("RGB")) / 255
    size = (a.shape[1], a.shape[0])
    body = deck(a)
    out = blend(body, ramp(luma(a), BAR), rounded(size, (39, 14, 1131, 100), 18))  # 候选栏
    bay = rounded(size, (34, 115, 1135, 279), 22)  # 只取开口以内，不带象牙色边
    out = blend(out, a, bay)  # 打字舱内部两种模式相同
    # 开口边缘的抗锯齿里混着象牙色机壳：只把这一圈里偏暖的像素换成深色。
    rim = np.clip(bay - rounded(size, (40, 121, 1129, 273), 17), 0, 1)
    warm = np.clip((a[..., 0] - a[..., 2] - .01) / .03, 0, 1)
    warm *= (a.max(-1) - a.min(-1)) < .4 * a.max(-1)  # 黄铜件很饱和，保持原样
    out = blend(out, body, rim * warm)
    lip = np.clip(rounded(size, (31, 113, 1139, 285), 26) - bay, 0, 1)
    lip[:200] = 0
    out = blend(out, hx("6b7175"), .35 * lip)
    return Image.fromarray((out.clip(0, 1) * 255).round().astype("uint8"))


OUT.mkdir(exist_ok=True)
housing().save(OUT / "housing.png", optimize=True)

"""由浅色美术生成深色键盘的美术（R25）。输出可随输入重新生成，不手工修图。"""
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ART = Path(__file__).resolve().parents[1] / "MechanicalUI" / "selectric"
OUT = ART / "dark"
HOUSINGS = ["housing", "housing-both", "housing-wide"]
KEYS = ["ivory", "home", "navy", "shift", "mode", "globe", "return", "space", "space-wide"]
LIGHT_CAPS = ["ivory", "home", "space", "space-wide"]
LEGEND = "F3EBDC"


def hx(h):
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)]) / 255


def luma(a):
    return (a * [.2126, .7152, .0722]).sum(-1)


def ramp(l, stops):
    xs = [s[0] for s in stops]
    cs = np.array([hx(s[1]) for s in stops])
    return np.stack([np.interp(l, xs, cs[:, k]) for k in range(3)], -1)


BODY = [(0, "000000"), (.30, "08090a"), (.55, "15171a"), (.72, "212427"), (.80, "2a2e31"), (.95, "3c4145")]
KEY = [(0, "000000"), (.25, "0b0c0d"), (.50, "1d2022"), (.70, "33373a"), (.80, "3e4346"), (.86, "464b4f"), (.95, "5b6165")]
BAR = [(0, "f4ecdd"), (.25, "efe6d6"), (.60, "4a4c4c"), (.76, "303436"), (.86, "14171a"), (1, "191c1f")]
NAVY, RED = 1.12, .92


def rounded(size, box, radius):
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius, fill=255)
    return np.asarray(mask.filter(ImageFilter.GaussianBlur(1))) / 255


def blend(under, over, mask):
    return under * (1 - mask[..., None]) + over * mask[..., None]


def housing(name):
    a = np.asarray(Image.open(ART / f"{name}.png").convert("RGB")) / 255
    l = luma(a)
    size = (a.shape[1], a.shape[0])
    out = blend(ramp(l, BODY), ramp(l, BAR), rounded(size, (39, 14, 1131, 100), 18))  # 候选栏
    bay = rounded(size, (34, 115, 1135, 279), 22)  # 只取开口以内，不带象牙色边
    out = blend(out, a, bay)  # 打字舱内部两种模式相同
    # 开口边缘的抗锯齿里混着象牙色机壳：只把这一圈里偏暖的像素换成深色。
    rim = np.clip(bay - rounded(size, (40, 121, 1129, 273), 17), 0, 1)
    warm = np.clip((a[..., 0] - a[..., 2] - .01) / .03, 0, 1)
    warm *= (a.max(-1) - a.min(-1)) < .4 * a.max(-1)  # 黄铜件很饱和，保持原样
    out = blend(out, ramp(l, BODY), rim * warm)
    lip = np.clip(rounded(size, (31, 113, 1139, 285), 26) - bay, 0, 1)
    lip[:200] = 0
    out = blend(out, hx("6b7175"), .35 * lip)
    out = blend(out, a, rounded(size, (509, 297, 661, 326), 3))  # TYPEBALL 铭牌
    return Image.fromarray((out.clip(0, 1) * 255).round().astype("uint8"))


def key(name):
    im = np.asarray(Image.open(ART / f"key-{name}.png").convert("RGBA")) / 255
    a = im[..., :3]
    l = luma(a)
    if name in LIGHT_CAPS:
        out = ramp(l, KEY)
    else:
        # 蓝、红键帽保留本色；低饱和的亮部是机壳，换成深色。
        top = a.max(-1)
        sat = (top - a.min(-1)) / np.maximum(top, 1e-3)
        if name == "return":  # 红键本身饱和，其余（含暗处的暖灰棱线）都是机壳
            keep = np.clip((sat - .24) / .16, 0, 1)
        else:  # 蓝键裙边上反射的象牙暖光
            keep = 1 - np.clip((.24 - sat) / .08, 0, 1) * np.clip((l - .26) / .12, 0, 1)
            keep *= 1 - np.clip((a[..., 0] - a[..., 2] + .03) / .05, 0, 1)
        keep = keep[..., None]
        out = a * (RED if name == "return" else NAVY) * keep + ramp(l, BODY) * (1 - keep)
    rgba = np.dstack([out.clip(0, 1), im[..., 3]])
    return Image.fromarray((rgba * 255).round().astype("uint8"), "RGBA")


def contrast(image, frame):
    """字色与该帧键面中部（中位色）的对比度。"""
    def relative(c):
        return luma(np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4))
    a = np.asarray(image) / 255
    h, w = a.shape[0] // 10, a.shape[1]
    face = a[h * frame + h * 3 // 10: h * frame + h * 6 // 10, w * 3 // 10: w * 7 // 10, :3]
    pair = sorted([relative(hx(LEGEND)), relative(np.median(face.reshape(-1, 3), axis=0))])
    return (pair[1] + .05) / (pair[0] + .05)


OUT.mkdir(exist_ok=True)
for name in HOUSINGS:
    housing(name).save(OUT / f"{name}.png", optimize=True)
low = []
for name in KEYS:
    image = key(name)
    image.save(OUT / f"key-{name}.png", optimize=True)
    ratios = [contrast(image, frame) for frame in (1, 9)]
    print(f"key-{name}: {ratios[0]:.2f} {ratios[1]:.2f}")
    if min(ratios) < 4.5:
        low.append(name)
if low:
    raise SystemExit("对比度低于 4.5:1：" + ", ".join(low))

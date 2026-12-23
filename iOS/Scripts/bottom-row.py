"""重做底行美术（R26）：housing.png、housing-wide.png 的键孔和两张空格键帽条。

键孔连同边框、阴影按整列搬动，宽度只在纯黑的孔内变化；空格键帽剪掉中段，不压缩。
输入取自 R26 之前提交的 git blob，因此可以反复运行，结果逐字节相同。
改完接着跑 grade-dark.py。需要 Pillow 和 numpy。
"""
import io
import subprocess
from pathlib import Path

import numpy as np
from PIL import Image

art = Path(__file__).resolve().parents[1] / "MechanicalUI/selectric"
col = 362.7 / 9.88
gap, left = col * 0.12, (390 - 10 * col) / 2


def source(blob, mode):
    raw = subprocess.check_output(["git", "-C", str(art), "cat-file", "blob", blob])
    return np.asarray(Image.open(io.BytesIO(raw)).convert(mode)).astype(float)


def rounded(a):
    return np.clip(np.round(a), 0, 255).astype(np.uint8)


def faces(weights):  # SelectricLayout.Keybed 底行键面，3 px/pt
    x, out = left, []
    for wt in weights:
        out.append(((x + gap / 2) * 3, (x + wt * col - gap / 2) * 3))
        x += wt * col
    return out


def housing(name, blob, src_weights, dst_weights, bores, webs):
    """bores[i] / webs[i]：目标第 i 个键孔、第 i 道隔条取自原图的第几个。"""
    src = source(blob, "RGB")
    sf, tf = faces(src_weights), faces(dst_weights)
    assert abs(tf[-1][1] - sf[-1][1]) < 0.01
    # 孔缘向内 16 px 处下刀，圆角和边框整块保留。
    head, tail = lambda f: round(f[0]) + 16, lambda f: round(f[1]) - 16
    y0, y1 = 795, 975
    out = src.copy()
    segments = [(0, head(sf[0]), 0, head(tf[0]))]
    for i, face in enumerate(tf):
        s = sf[bores[i]]
        segments.append((head(s), tail(s), head(face), tail(face)))
        if i + 1 < len(tf):
            w = webs[i]
            segments.append((tail(sf[w]), head(sf[w + 1]), tail(face), head(tf[i + 1])))
    segments.append((tail(sf[-1]), src.shape[1], tail(tf[-1]), src.shape[1]))
    for sa, sb, ta, tb in segments:
        assert tb > ta and sb > sa
        index = np.minimum(sb - 1, np.round(sa + np.arange(tb - ta) * ((sb - sa) / (tb - ta))).astype(int))
        out[y0:y1, ta:tb] = src[y0:y1, index]
    # 与上下两侧原图过渡。
    for r in range(4):
        out[y0 + r] = src[y0 + r] * (1 - (r + 1) / 5) + out[y0 + r] * (r + 1) / 5
    for r in range(10):
        out[y1 - 10 + r] = out[y1 - 10 + r] * (1 - (r + 1) / 10) + src[y1 - 10 + r] * (r + 1) / 10
    result = rounded(out)
    assert np.array_equal(result[:y0], src[:y0]) and np.array_equal(result[y1:], src[y1:])
    Image.fromarray(result).save(art / name)
    # 验收：中线上的黑色段与键面对齐。
    dark = np.concatenate([[False], result[880].mean(1) < 80, [False]])
    edges = np.flatnonzero(dark[1:] != dark[:-1]).reshape(-1, 2)
    runs = [(int(a), int(b) - 1) for a, b in edges if b - a > 20]
    assert len(runs) == len(tf), (name, runs)
    for (a, b), (fa, fb) in zip(runs, tf):
        assert abs(a - fa) <= 5 and abs(b - fb) <= 5, (name, (a, b), (fa, fb))
    print(name, "底行键孔 px:", runs)


def strip(name, blob, weight):
    """键帽条十帧同宽处理：左右两端原样，中段剪掉，接缝处渐变 48 px。"""
    src = source(blob, "RGBA")
    width = round((weight * col - gap + 2) * 3)
    fade = 48
    keep = (width + fade) // 2
    a, b = src[:, :keep], src[:, -(width + fade - keep):]
    t = ((np.arange(fade) + 0.5) / fade)[None, :, None]
    mixed = a[:, -fade:] * (1 - t) + b[:, :fade] * t
    result = rounded(np.concatenate([a[:, :-fade], mixed, b[:, fade:]], axis=1))
    assert result.shape[1] == width < src.shape[1]
    Image.fromarray(result, "RGBA").save(art / name, optimize=True)
    print(name, "宽", src.shape[1], "->", width)


# 123、地球、逗号、空格、句号、回车
housing("housing.png", "271a74dff9f215744a6810b8ccd5e4540c1af9df", [1.4, 1.1, 5.5, 2.0], [1.4, 1.1, 1.0, 3.5, 1.0, 2.0],
        bores=[0, 1, 1, 2, 1, 3], webs=[0, 1, 1, 2, 2])
# 123、逗号、空格、句号、回车
housing("housing-wide.png", "6671ba618e2796a2ae21e3b65902e4306613e906", [1.4, 6.6, 2.0], [1.4, 1.0, 4.6, 1.0, 2.0],
        bores=[0, 0, 1, 0, 2], webs=[0, 0, 1, 1])
strip("key-space.png", "f4e8c1b7c9338dfd0a1dfac4a5d4e030b36442c1", 3.5)
strip("key-space-wide.png", "d70d1f260a41dc0c1e56b08f6d8e57c99c8efdb8", 4.6)

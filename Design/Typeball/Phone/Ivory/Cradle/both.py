"""Rebuild bottom-row bores in housing.png, housing-wide.png and housing-both.png.

Moves bores and webs as whole columns from the pre-T9 renders kept in git blobs,
so widths change inside the solid black bore interiors and rims never scale.
Needs Pillow + numpy; safe to rerun (outputs are byte-identical from any tree state).
"""
import io
import subprocess
from pathlib import Path

import numpy as np
from PIL import Image

art = Path(__file__).resolve().parents[5] / "iOS/MechanicalUI/selectric"
col, gap = 362.7 / 9.88, 362.7 / 9.88 * 0.12
left = (390 - 10 * col) / 2

SOURCES = {
    # Blob ids of the pre-T9 renders in git history.
    "housing.png": ("19e20d69f837035a6c1c3a63aff334cc6f3b079d",
                    [1.4, 1.1, 5, 2.5], [1.4, 1.1, 5.5, 2.0]),
    "housing-wide.png": ("52083783c9a8fa72d8bbee8dbc0f7cdd159d199d",
                         [1.4, 6.1, 2.5], [1.4, 6.6, 2.0]),  # wide space spans old globe + space
    "housing-both.png": ("74f41a36a5579b1e5bb46dcbdd4684ab4452e608",
                         [1.2, 1.15, 1.15, 4.3, 2.2], [1.2, 1.15, 1.15, 4.5, 2.0]),
}


def faces(weights):  # SelectricLayout.Keybed bottom faces at 3 px/pt
    x, out = left, []
    for wt in weights:
        out.append(((x + gap / 2) * 3, (x + wt * col - gap / 2) * 3))
        x += wt * col
    return out


def rebuild_bottom(src, src_weights, dst_weights):
    sf, tf = faces(src_weights), faces(dst_weights)
    assert len(sf) == len(tf) and abs(tf[-1][1] - sf[-1][1]) < 0.01
    in_l = lambda iv: round(iv[0]) + 16
    in_r = lambda iv: round(iv[1]) - 16
    y0, y1 = 795, 975
    out = src.copy()
    segments = [(0, in_l(sf[0]), 0, in_l(tf[0]))]
    for i in range(len(tf)):
        segments.append((in_l(sf[i]), in_r(sf[i]), in_l(tf[i]), in_r(tf[i])))
        if i + 1 < len(tf):
            segments.append((in_r(sf[i]), in_l(sf[i + 1]), in_r(tf[i]), in_l(tf[i + 1])))
    segments.append((in_r(sf[-1]), src.shape[1], in_r(tf[-1]), src.shape[1]))
    for sa, sb, ta, tb in segments:
        assert ta >= 0 and tb > ta and sb > sa
        tw, sw = tb - ta, sb - sa
        idx = np.minimum(sb - 1, np.round(sa + np.arange(tw) * (sw / tw)).astype(int))
        out[y0:y1, ta:tb] = src[y0:y1, idx]
    for r in range(4):
        out[y0 + r] = src[y0 + r] * (1 - (r + 1) / 5) + out[y0 + r] * (r + 1) / 5
    for r in range(10):
        out[y1 - 10 + r] = out[y1 - 10 + r] * (1 - (r + 1) / 10) + src[y1 - 10 + r] * (r + 1) / 10
    result = np.clip(np.round(out), 0, 255).astype(np.uint8)
    assert np.array_equal(result[:y0], src[:y0]) and np.array_equal(result[y1:], src[y1:])
    return result


for name, (blob, sw, dw) in SOURCES.items():
    raw = subprocess.check_output(["git", "cat-file", "blob", blob])
    src = np.asarray(Image.open(io.BytesIO(raw)).convert("RGB")).astype(float)
    result = rebuild_bottom(src, sw, dw)
    Image.fromarray(result).save(art / name)
    row = result[880].mean(1) < 80
    runs, on = [], False
    for x, v in enumerate(row):
        if v and not on:
            s, on = x, True
        if on and (not v or x == len(row) - 1):
            if x - s > 20:
                runs.append((s, x - 1))
            on = False
    assert len(runs) == len(dw), (name, runs)
    for (a, b), (fa, fb) in zip(runs, faces(dw)):
        assert abs(a - fa) <= 5 and abs(b - fb) <= 5, (name, (a, b), (fa, fb))
    print(name, "bottom bores px:", runs)

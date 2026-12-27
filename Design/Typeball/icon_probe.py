"""Measure view-normal nickel and frost colour maps from the app icon.

Run from the repository root:
    uv run --with numpy,scipy,opencv-python-headless Design/Typeball/icon_probe.py
"""
from pathlib import Path

import cv2
import numpy as np
from scipy.interpolate import RBFInterpolator

root = Path(__file__).resolve().parents[2]
im = cv2.imread(str(Path(__file__).resolve().parent / 'Icon' / 'appicon.png'))
out_dir = root / 'iOS' / 'MechanicalUI' / 'selectric'

cx, cy, R = 995, 838, 533
lab = cv2.cvtColor(im.astype(np.float32) / 255, cv2.COLOR_BGR2LAB)
L, A, B = cv2.split(lab)
yy, xx = np.mgrid[0:2000, 0:2000].astype(np.float32)
nx, ny = (xx - cx) / R, (cy - yy) / R
r = np.hypot(nx, ny)
crown = ((xx - 1002) / 290) ** 2 + ((yy - 440) / 165) ** 2 < 1
cradle = (yy > 1000) & ((abs(xx - cx) - (1290 - yy) * 0.95) > 150)
base = (r < .985) & ~crown & ~cradle & (yy < 1340)

v, u = np.mgrid[0:512, 0:512].astype(np.float32)
mx = ((u + .5) / 512 - .5) / .48
my = -((v + .5) / 512 - .5) / .48
rr = np.maximum(1, np.hypot(mx, my) / .985)
mx /= rr
my /= rr


def fit(mask, q, smooth, anchors, tint):
    P, C = [], []
    t = 26
    for y in range(280, 1400, t):
        for x in range(440, 1560, t):
            m = mask[y:y + t, x:x + t]
            if m.sum() < t * t * .2:
                continue
            px = lab[y:y + t, x:x + t][m]
            l = px[:, 0]
            lo, hi = np.percentile(l, q)
            P.append(((x + t / 2 - cx) / R, (cy - y - t / 2) / R))
            C.append(px[(l >= lo) & (l <= hi)].mean(0) * (1, 1, tint))
    for p, c in anchors:
        P.append(p)
        C.append(c)
    f = RBFInterpolator(np.array(P), np.array(C), smoothing=smooth, kernel='thin_plate_spline')
    m = f(np.c_[mx[::4, ::4].ravel(), my[::4, ::4].ravel()]).reshape(128, 128, 3).astype(np.float32)
    m = cv2.GaussianBlur(cv2.resize(m, (512, 512), interpolation=cv2.INTER_CUBIC), (0, 0), 3)
    return np.clip(cv2.cvtColor(m, cv2.COLOR_LAB2BGR) * 255, 0, 255).astype(np.uint8)


shell = base & (B < -2.5) & (L > 14)
shell = cv2.erode(shell.astype(np.uint8), np.ones((5, 5))) > 0
face = base & (B > 1.5) & (L > 38)
face = cv2.erode(face.astype(np.uint8), np.ones((7, 7))) > 0

nickel = fit(shell, (25, 70), .6, [((0, 1), (44, -3, -10)), ((-.6, .8), (40, -3, -10)), ((.6, .8), (38, -3, -10))], 1.15)
frost = fit(face, (30, 75), 1.0, [((0, 1), (62, 0, 5)), ((-.7, .7), (60, 0, 5)), ((.7, .7), (58, 0, 5)),
                                 ((0, -1), (38, 1, 6)), ((-.7, -.7), (38, 1, 6)), ((.7, -.7), (36, 1, 6))], 1)

cv2.imwrite(str(out_dir / 'typeball-nickel.png'), nickel)
cv2.imwrite(str(out_dir / 'typeball-frost.png'), frost)

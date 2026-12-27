"""Build ball.png and appicon-dark.png from appicon.png.

Run from the repository root:
    uv run --with numpy,scipy,opencv-python-headless Design/Typeball/Icon/cutout.py
"""
from pathlib import Path

import cv2
import numpy as np
from scipy import ndimage

HERE = Path(__file__).resolve().parent
BG = np.array([226.0, 235.0, 239.0], np.float32)  # BGR of #EFEBE2
DARK_BG = np.array([35.0, 31.0, 23.0], np.float32)  # BGR of #171F23
DARK_STRENGTH = 'b'
DARK_PARAMS = {
    'a': dict(navy=1.32, nickel=1.08, rim=0.035, contact=0.25),
    'b': dict(navy=1.42, nickel=1.14, rim=0.065, contact=0.28),
    'c': dict(navy=1.52, nickel=1.22, rim=0.105, contact=0.32),
}
GAP_SPECS = [
    (712, 1308, 930, 1442, (782, 1374, 866, 1396)),
    (1070, 1308, 1288, 1442, (1138, 1376, 1222, 1398)),
]


def smooth01(x):
    t = np.clip(x, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def srgb_to_linear(x):
    return np.where(x <= 0.04045, x / 12.92, ((x + 0.055) / 1.055) ** 2.4)


def linear_to_srgb(x):
    x = np.clip(x, 0.0, 1.0)
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * (x ** (1.0 / 2.4)) - 0.055)


def ball_masks(im):
    H, W = im.shape[:2]
    C = im.astype(np.float32)
    bg_norm = BG / np.linalg.norm(BG)
    dist = np.linalg.norm(C - BG, axis=-1)
    cos = (C @ bg_norm) / np.maximum(np.linalg.norm(C, axis=-1), 1.0)
    k = (C @ BG) / (BG @ BG)

    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    r = np.hypot(xx - 995, yy - 838)
    ball = r <= 560
    latch = (xx >= 925) & (xx <= 1265) & (yy >= 282) & (yy <= 430)
    cradle = np.zeros((H, W), np.uint8)
    poly = np.array([(348, 785), (1652, 785), (1672, 1365), (1490, 1485), (1260, 1555), (740, 1555), (505, 1485), (330, 1365)], np.int32)
    cv2.fillPoly(cradle, [poly], 1)
    pr_fg = (ball | latch | (cradle > 0)) & (yy < 1600)

    core_cradle = np.zeros((H, W), np.uint8)
    cpoly = np.array([(385, 805), (1615, 805), (1635, 1350), (1470, 1460), (1240, 1528), (760, 1528), (525, 1460), (370, 1350)], np.int32)
    cv2.fillPoly(core_cradle, [cpoly], 1)
    core_dil = cv2.dilate(core_cradle, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (61, 61))) > 0

    k15 = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (15, 15))
    k21 = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (21, 21))
    m = np.full((H, W), cv2.GC_PR_BGD, np.uint8)
    m[~pr_fg] = cv2.GC_BGD
    is_beigeish = (cos > 0.996) & (k < 1.02)
    m[pr_fg & (dist >= 24)] = cv2.GC_PR_FGD
    m[pr_fg & (~core_dil) & is_beigeish] = cv2.GC_PR_BGD

    sure_fg = (pr_fg & (dist > 65) & (cos < 0.996)) | (r < 470)
    crown_seed = (((xx - 995) / 255) ** 2 + ((yy - 445) / 140) ** 2) < 1
    sure_fg |= crown_seed & (yy >= 312)
    sure_fg |= (xx >= 975) & (xx <= 1140) & (yy >= 345) & (yy <= 385)
    sure_fg |= (xx >= 1150) & (xx <= 1222) & (yy >= 320) & (yy <= 370)
    sure_fg |= (xx >= 368) & (xx <= 430) & (yy >= 815) & (yy <= 950)
    sure_fg |= (xx >= 1565) & (xx <= 1632) & (yy >= 815) & (yy <= 950)
    sure_fg = cv2.erode(sure_fg.astype(np.uint8), k15) > 0
    m[sure_fg] = cv2.GC_FGD

    sure_bg = ~cv2.dilate(pr_fg.astype(np.uint8), k21).astype(bool)
    sure_bg |= is_beigeish & (yy > 1290) & (~core_dil) & (k < 0.95) & ~cv2.dilate(sure_fg.astype(np.uint8), k15).astype(bool)
    m[sure_bg] = cv2.GC_BGD
    m[sure_fg] = cv2.GC_FGD

    cv2.setRNGSeed(20261228)
    cv2.grabCut(im, m, None, np.zeros((1, 65)), np.zeros((1, 65)), 6, cv2.GC_INIT_WITH_MASK)
    obj = ((m == cv2.GC_FGD) | (m == cv2.GC_PR_FGD)) & (yy < 1600)
    n, lab, stats, _ = cv2.connectedComponentsWithStats(obj.astype(np.uint8))
    obj = lab == 1 + np.argmax(stats[1:, cv2.CC_STAT_AREA])

    gaps = np.zeros((H, W), bool)
    for x0, y0, x1, y1, (ix0, iy0, ix1, iy1) in GAP_SPECS:
        sub = im[y0:y1, x0:x1]
        gm = np.full(sub.shape[:2], cv2.GC_PR_BGD, np.uint8)
        gm[:7, :] = gm[-7:, :] = gm[:, :7] = gm[:, -7:] = cv2.GC_BGD
        cv2.rectangle(gm, (ix0 - x0 - 28, iy0 - y0 - 22), (ix1 - x0 + 28, iy1 - y0 + 22), cv2.GC_PR_FGD, -1)
        gm[:7, :] = gm[-7:, :] = gm[:, :7] = gm[:, -7:] = cv2.GC_BGD
        gm[iy0 - y0:iy1 - y0, ix0 - x0:ix1 - x0] = cv2.GC_FGD
        cv2.setRNGSeed(20261228)
        cv2.grabCut(sub, gm, None, np.zeros((1, 65)), np.zeros((1, 65)), 5, cv2.GC_INIT_WITH_MASK)
        gap = (gm == cv2.GC_FGD) | (gm == cv2.GC_PR_FGD)
        n3, l3 = cv2.connectedComponents(gap.astype(np.uint8))
        gap = l3 == l3[(iy0 + iy1) // 2 - y0, (ix0 + ix1) // 2 - x0]
        gaps[y0:y1, x0:x1] |= gap
        obj[y0:y1, x0:x1][gap] = False

    inv = (~obj).astype(np.uint8)
    n2, l2, s2, _ = cv2.connectedComponentsWithStats(inv)
    for i in range(1, n2):
        x, y, w, h, area = s2[i]
        if x > 0 and y > 0 and x + w < W and y + h < H and area < 1500:
            obj[l2 == i] = True

    obj = cv2.morphologyEx(obj.astype(np.uint8), cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (9, 9))) > 0
    outer = obj | gaps
    # shadowed beige below the base and lower shoulders is warm (R > B); trim warm pixels connected to outside
    zone = yy > 1340
    warm = (C[..., 2] - C[..., 0]) > -3.0
    passable = zone & (warm | ~outer)
    _, l4 = cv2.connectedComponents(passable.astype(np.uint8))
    seeds = np.unique(l4[zone & ~outer])
    seeds = seeds[seeds > 0]
    outer = outer & ~np.isin(l4, seeds)
    outer = cv2.GaussianBlur(outer.astype(np.float32), (0, 0), 1.1) > 0.5
    obj = (obj & outer) & ~gaps
    return obj, gaps, outer


def nameplate_mask(shape):
    yy, xx = np.mgrid[0:shape[0], 0:shape[1]].astype(np.float32)
    qx = np.abs(xx + 0.5 - 999.65) - (503.35 - 28.0)
    qy = np.abs(yy + 0.5 - 1732.15) - (104.35 - 28.0)
    sdf = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - 28.0
    return sdf <= 0.0


def unmix(C, mask_fg, bg_map, sample_in=3):
    m_blur = cv2.GaussianBlur(mask_fg.astype(np.float32), (0, 0), 0.85)
    a_geom = np.clip((m_blur - 0.06) / 0.88, 0.0, 1.0)
    inner = cv2.erode(mask_fg.astype(np.uint8), cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * sample_in + 1, 2 * sample_in + 1))) > 0
    _, inds = ndimage.distance_transform_edt(~inner, return_indices=True)
    Fn = C[inds[0], inds[1]]
    diff = Fn - bg_map
    a_col = np.clip(((C - bg_map) * diff).sum(-1) / ((diff * diff).sum(-1) + 1.0), 0.0, 1.0)
    band = (a_geom > 0) & (a_geom < 1)
    a = a_geom.copy()
    a[band] = 0.85 * a_col[band] + 0.15 * a_geom[band]
    a = np.where((a < 0.03) & (a_geom < 0.5), 0.0, a)
    a = np.clip(a, 0.0, 1.0)
    a_safe = np.maximum(a[..., None], 0.06)
    F_un = (C - (1.0 - a[..., None]) * bg_map) / a_safe
    w = np.clip(a[..., None] / 0.08, 0.0, 1.0)
    F_clean = w * np.clip(F_un, 0, 255) + (1.0 - w) * Fn
    F = np.where((a >= 0.995)[..., None], C, F_clean)
    return a, F


def nameplate_mask(shape):
    yy, xx = np.mgrid[0:shape[0], 0:shape[1]].astype(np.float32)
    qx = np.abs(xx + 0.5 - 999.65) - (503.35 - 28.0)
    qy = np.abs(yy + 0.5 - 1732.15) - (104.35 - 28.0)
    sdf = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - 28.0
    return sdf <= 0.0


def unmix(C, mask_fg, bg_map, sample_in=3):
    m_blur = cv2.GaussianBlur(mask_fg.astype(np.float32), (0, 0), 0.85)
    a_geom = np.clip((m_blur - 0.06) / 0.88, 0.0, 1.0)
    inner = cv2.erode(mask_fg.astype(np.uint8), cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * sample_in + 1, 2 * sample_in + 1))) > 0
    _, inds = ndimage.distance_transform_edt(~inner, return_indices=True)
    Fn = C[inds[0], inds[1]]
    diff = Fn - bg_map
    a_col = np.clip(((C - bg_map) * diff).sum(-1) / ((diff * diff).sum(-1) + 1.0), 0.0, 1.0)
    band = (a_geom > 0) & (a_geom < 1)
    a = a_geom.copy()
    a[band] = 0.85 * a_col[band] + 0.15 * a_geom[band]
    a = np.where((a < 0.03) & (a_geom < 0.5), 0.0, a)
    a = np.clip(a, 0.0, 1.0)
    a_safe = np.maximum(a[..., None], 0.06)
    F_un = (C - (1.0 - a[..., None]) * bg_map) / a_safe
    w = np.clip(a[..., None] / 0.08, 0.0, 1.0)
    F_clean = w * np.clip(F_un, 0, 255) + (1.0 - w) * Fn
    F = np.where((a >= 0.995)[..., None], C, F_clean)
    return a, F


def cut_edges(C, outer, gaps, bg_map):
    a_out, F_out = unmix(C, outer, bg_map)
    a_hole = np.ones_like(a_out)
    F = F_out.copy()
    for x0, y0, x1, y1 in GAP_BOXES:
        sub = (slice(y0, y1), slice(x0, x1))
        solid = ~gaps[sub]
        g_inner = cv2.erode(gaps[sub].astype(np.uint8), np.ones((11, 11), np.uint8)) > 0
        gy, gx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        A = np.stack([np.ones_like(gx), gx, gy], -1)[g_inner]
        coef = np.linalg.lstsq(A, C[sub][g_inner], rcond=None)[0]
        bgp = np.stack([np.ones_like(gx), gx, gy], -1) @ coef
        ah, Fh = unmix(C[sub], solid, bgp, sample_in=3)
        gd = cv2.distanceTransform(solid.astype(np.uint8), cv2.DIST_L2, 5)
        wgt = smooth01(1.0 - (gd - 1.0) / 6.0)
        a_hole[sub] = ah * wgt + 1.0 * (1.0 - wgt)
        F[sub] = Fh * wgt[..., None] + F[sub] * (1.0 - wgt[..., None])
    return np.clip(a_out * a_hole, 0.0, 1.0), F


def shadow_layers(C, obj, gaps, outer):
    sh_rgb = np.array([3.0, 4.0, 5.0], np.float32)
    H, W = C.shape[:2]
    # local background colour estimated from pure background pixels only (outside silhouette and inside gaps)
    w_bg = ((~outer) | gaps).astype(np.float32)
    w_blur = cv2.GaussianBlur(w_bg, (0, 0), 3.0)
    bg_loc = cv2.GaussianBlur(C * w_bg[..., None], (0, 0), 3.0) / np.maximum(w_blur[..., None], 1e-4)
    bg_loc = np.where((w_blur < 1e-3)[..., None], BG, bg_loc)
    a_sh = np.clip(((BG - bg_loc) * (BG - sh_rgb)).sum(-1) / ((BG - sh_rgb) ** 2).sum(), 0.0, 1.0)

    ys, xs = np.where(outer)
    x0, x1, y0, y1 = xs.min(), xs.max(), ys.min(), ys.max()
    S = int(round((x1 - x0 + 1) / 0.92))
    ix0, iy0 = int(round((x0 + x1) / 2.0)) - S // 2, int(round((y0 + y1) / 2.0)) - S // 2

    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    d_out = cv2.distanceTransform((~outer).astype(np.uint8), cv2.DIST_L2, 5)
    lc = np.minimum(np.minimum(xx - ix0, (ix0 + S - 1) - xx), np.minimum(yy - iy0, (iy0 + S - 1) - yy))
    win = smooth01((1614.0 - yy) / 34.0) * smooth01((150.0 - d_out) / 60.0) * smooth01((lc - 6.0) / 34.0)
    a_sh = a_sh * win
    bg_sh = (1.0 - a_sh[..., None]) * BG + a_sh[..., None] * sh_rgb
    return a_sh, bg_sh, sh_rgb, (ix0, iy0, S), bg_loc


def make_ball(im):
    C = im.astype(np.float32)
    obj, gaps, outer = ball_masks(im)
    a_sh, bg_sh, sh_rgb, crop, _ = shadow_layers(C, obj, gaps, outer)
    alpha_obj, F_obj = unmix(C, obj, bg_sh)

    ix0, iy0, S = crop
    ao = alpha_obj[..., None]
    as_ = a_sh[..., None] * (1.0 - ao)
    A = ao + as_
    RGB_p = F_obj * ao + sh_rgb * as_

    sl = (slice(iy0, iy0 + S), slice(ix0, ix0 + S))
    rs_A = cv2.resize(A[sl][..., 0], (1024, 1024), interpolation=cv2.INTER_AREA)
    rs_P = cv2.resize(RGB_p[sl], (1024, 1024), interpolation=cv2.INTER_AREA)
    alpha1024 = np.clip(rs_A, 0.0, 1.0)
    rgb1024 = np.where(alpha1024[..., None] > 1e-4, rs_P / np.maximum(alpha1024[..., None], 1e-4), 0.0)
    rng = np.random.default_rng(0)
    a_q = np.clip(alpha1024 * 255.0 + rng.uniform(-0.5, 0.5, alpha1024.shape) * (alpha1024 > 0), 0.0, 255.0).round()
    rgba = np.dstack([np.clip(rgb1024, 0, 255).round().astype(np.uint8), a_q.astype(np.uint8)])

    info = dict(crop=crop, alpha_obj=alpha_obj, a_sh=a_sh, filled=outer, gaps=gaps, obj=obj)
    return rgba, info


def make_dark(im, strength=DARK_STRENGTH):
    p = DARK_PARAMS[strength]
    C = im.astype(np.float32)
    H, W = im.shape[:2]
    obj, gaps, outer_ball = ball_masks(im)
    plate = nameplate_mask(im.shape)
    outer = outer_ball | plate
    solid = obj | plate

    _, bg_sh, _, _, bg_loc = shadow_layers(C, obj, gaps, outer_ball)
    alpha_obj, F_obj = unmix(C, solid, bg_sh)

    bmr = F_obj[..., 0] - F_obj[..., 2]
    w_navy = smooth01((bmr - 3.0) / 10.0)
    gain = p['nickel'] + w_navy * (p['navy'] - p['nickel'])
    lin_obj = srgb_to_linear(F_obj / 255.0) * gain[..., None]

    m_blur = cv2.GaussianBlur(outer.astype(np.float32), (0, 0), 1.5)
    gy, gx = np.gradient(m_blur)
    nx, ny = -gx, -gy
    norm = np.maximum(np.hypot(nx, ny), 1e-6)
    facing = np.clip((nx * (-0.70710678) + ny * (-0.70710678)) / norm, 0.0, 1.0)
    d_in = cv2.distanceTransform(outer.astype(np.uint8), cv2.DIST_L2, 5)
    prof = (1.0 - np.exp(-d_in / 2.2)) * np.exp(-d_in / 9.0)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    pos = np.clip(1.15 - 0.5 * (xx / W + yy / H), 0.0, 1.0)
    rim = p['rim'] * (facing ** 1.2) * pos * prof * alpha_obj
    lin_obj = lin_obj + rim[..., None] * np.array([1.0, 0.68, 0.42], np.float32)

    d_out = cv2.distanceTransform((~outer).astype(np.uint8), cv2.DIST_L2, 5)
    contact = p['contact'] * smooth01(1.0 - d_out / 38.0) * smooth01(d_out / 4.0)
    gap_w = cv2.GaussianBlur(gaps.astype(np.float32), (0, 0), 2.0)
    bg_lin = srgb_to_linear(DARK_BG / 255.0) * ((1.0 - contact) * (1.0 - 0.45 * gap_w))[..., None]

    a3 = alpha_obj[..., None]
    out_lin = bg_lin * (1.0 - a3) + lin_obj * a3
    return (linear_to_srgb(out_lin) * 255.0).round().astype(np.uint8)


def main():
    im = cv2.imread(str(HERE / 'appicon.png'), cv2.IMREAD_COLOR)
    rgba, _ = make_ball(im)
    cv2.imwrite(str(HERE / 'ball.png'), rgba)
    dark = make_dark(im)
    cv2.imwrite(str(HERE / 'appicon-dark.png'), dark)


if __name__ == '__main__':
    main()

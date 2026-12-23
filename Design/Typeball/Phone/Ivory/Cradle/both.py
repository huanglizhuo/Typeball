"""Rebuild housing-both.png from housing.png by moving bottom-row columns. Needs Pillow + numpy."""
from pathlib import Path
import numpy as np
from PIL import Image

art = Path(__file__).resolve().parents[5] / "iOS/MechanicalUI/selectric"
src = np.asarray(Image.open(art / "housing.png").convert("RGB")).astype(float)
col, gap, left = 362.7 / 9.88, 362.7 / 9.88 * 0.12, (390 - 10 * (362.7 / 9.88)) / 2


def faces(weights):  # SelectricLayout.Keybed bottom faces at 3 px/pt
    x, out = left, []
    for wt in weights:
        out.append(((x + gap / 2) * 3, (x + wt * col - gap / 2) * 3))
        x += wt * col
    return out


target, source = faces([1.2, 1.15, 1.15, 4.3, 2.2]), faces([1.4, 1.1, 5, 2.5])
SB = [(39, 185), (193, 305), (315, 856), (865, 1131)]  # source bores 1..4 (rim cuts)
inL, inR = [a + 18 for a, _ in SB], [b - 18 for _, b in SB]  # inner cuts 18 px inside bores
webs, web_bore = [0, 0, 1, 2], [0, 0, 1, 2]  # 123|globe, globe|language: web 1|2; language|space: 2|3; space|return: 3|4
wslices = [(inR[w], inL[w + 1]) for w in webs]
y0, y1, cross = 795, 975, 12
out = src.copy()
segments, enamel, cur = [], [(5, 33), (1136, 1165)], inL[0]
for i, s in enumerate([0, 1, 1, 2, 3]):  # 123->bore1, globe->bore2, language->bore2, space->bore3, return->bore4
    if i == 4:
        segments.append((cur, inR[3], inL[s], inR[s]))  # margins outside x 57..1113 stay untouched
        break
    w0, w1 = wslices[i]
    tw = round(target[i][1] - (source[web_bore[i]][1] - w0))
    off = [20, 21, 21][webs[i]]
    segments += [(cur, tw, inL[s], inR[s]), (tw, tw + w1 - w0, w0, w1)]
    enamel.append((tw + off, tw + off + 4))
    cur = tw + w1 - w0

for ta, tb, sa, sb in segments:
    wo = tb - ta
    if wo == sb - sa:
        out[y0:y1, ta:tb] = src[y0:y1, sa:sb]
        continue
    x, k = np.arange(wo), (wo - cross) // 2  # unscaled left+right pieces, 12 px cross-fade mid-bore
    w = np.clip((x - k + 1) / (cross + 1), 0, 1)[None, :, None]
    out[y0:y1, ta:tb] = src[y0:y1, sa + x] * (1 - w) + src[y0:y1, sb - (wo - x)] * w
for r in range(4):
    out[y0 + r] = src[y0 + r] * (1 - (r + 1) / 5) + out[y0 + r] * (r + 1) / 5
for r in range(10):  # 10-row cross-fade at the lower band edge
    out[y1 - 10 + r] = out[y1 - 10 + r] * (1 - (r + 1) / 10) + src[y1 - 10 + r] * (r + 1) / 10

result = np.clip(np.round(out), 0, 255).astype(np.uint8)
assert np.array_equal(result[:y0], src[:y0]) and np.array_equal(result[y1:], src[y1:])
Image.fromarray(result).save(art / "housing-both.png")


def jumps(arr, strips):  # largest adjacent-column and adjacent-row jump of enamel mean in the band
    lum = arr.mean(2)
    cm = [np.abs(np.diff(lum[y0:y1, a:b].mean(0))).max() for a, b in strips]
    rm = np.mean([lum[y0:y1, a:b].mean(1) for a, b in strips], axis=0)
    return max(cm), np.abs(np.diff(rm)).max()


hc, hr = jumps(src, [(5, 33), (187, 191), (308, 312), (859, 863), (1136, 1165)])
bc, br = jumps(out, enamel)
print(f"enamel max column-to-column jump: both={bc:.2f}, housing.png={hc:.2f}")
print(f"enamel max row-to-row jump:        both={br:.2f}, housing.png={hr:.2f}")

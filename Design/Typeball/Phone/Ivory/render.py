"""Cycles region cache. Every pixel comes from the original camera, without resizing."""

import json
import sys
from pathlib import Path

import bpy

D = Path(__file__).resolve().parent
sys.path.insert(0, str(D))
from score import BEATS, END, WORDS, stroke

dest = Path(sys.argv[sys.argv.index("--") + 1])
mode = sys.argv[-1]
s = bpy.context.scene
r = s.render
top_rail = s.get("Top rail", False)
word_box = (145, 337, 1140, 425) if top_rail else (145, 530, 1140, 612)
bay_top, bay_bottom = (429, 616) if top_rail else (329, 527)
prefs = bpy.context.preferences.addons["cycles"].preferences
if "METAL" in {v[0] for v in prefs.get_device_types(bpy.context)}:
    prefs.compute_device_type = "METAL"
    prefs.refresh_devices()
    for dev in prefs.devices:
        dev.use = dev.type == "METAL"
    s.cycles.device = "GPU"
r.use_sequencer = False
r.use_persistent_data = True
W, H = r.resolution_x, r.resolution_y
assert (W, H) == (1200, 1320)
full = (0, 0, W, H)


def render(tag, f, rect=full, spp=14):
    path = dest / (tag + ".png")
    if mode != "proof" and path.exists():
        return
    x, y, X, Y = rect
    r.use_border = rect != full
    r.use_crop_to_border = True
    r.border_min_x = (x + 0.01) / W
    r.border_min_y = (H - Y + 0.01) / H
    r.border_max_x = min(1, (X + 0.01) / W)
    r.border_max_y = min(1, (H - y + 0.01) / H)
    s.frame_set(f)
    s.cycles.samples = spp
    s.cycles.adaptive_threshold = 0.046 if spp >= 16 else 0.065
    r.filepath = str(path)
    bpy.ops.render.render(write_still=True)


if mode == "proof":
    print("SOUNDS", [(o.name, bool(o.packed_file)) for o in bpy.data.sounds], flush=True)
    print("FONTS", [(o.name, bool(o.packed_file)) for o in bpy.data.fonts], flush=True)
    render("proof", 173, full, 10)
    r.resolution_percentage = 64
    render("sym", 336, full, 8)
    toggle = bpy.data.objects["LAYOUT  /  Compact toggle"]
    toggle["Compact"] = True
    toggle.update_tag()
    render("short", 23, full, 8)
if mode == "main":
    keys = {o.name.split("  /  ")[1].split(".")[0]: o for o in s.objects if "width_pt" in o}
    plan = {}
    timeline = []

    # Overlap for indirect light. Crop margins after denoising.
    def tile(name, t, bounds, samples=15):
        if name not in plan:
            plan[name] = (t, bounds, samples)
        return name

    for f in range(1, END + 1):
        pages = 322 <= f < 350
        layers = [tile("symbols" if pages else "base", 329 if pages else 1, full, 30)]
        # Plate and paper are independent of each key's travel.
        pt = max(
            [1]
            + [
                n + (2 if k == "Delete" else 0)
                for n, k, ch in BEATS
                if k not in ("Shift", "123", "Return") and n + (2 if k == "Delete" else 0) <= f
            ]
            + [min(f, 209) if f >= 193 else 1]
        )
        if pt > 1:
            layers.append(tile(f"paper{pt:03d}", pt, (0, 0, W, 320), 6))
        wd = max(t for t in WORDS if t <= f)
        layers.append(tile(f"word{wd:03d}", wd, word_box, 12))
        # Include all loaded hammer, ink, rotation, escapement and rebound frames.
        bf = 1
        for n, k, ch in BEATS:
            a, b = (
                (-5, 7)
                if ch
                else {
                    "Return": (0, 17),
                    "123": (-2, 5),
                    "Space": (-1, 6),
                    "Delete": (-1, 6),
                    "Shift": (0, 0),
                }[k]
            )
            if f >= n + a and k != "Shift":
                bf = min(n + b, f)
        if bf > 1:
            s.frame_set(bf)
            center = round((bpy.data.objects["CARRIER  |  Move X"].matrix_world.translation.x + 5) * 3)
            # Include both the base and current positions, eliminating a duplicate carrier.
            layers.append(tile(f"bay{bf:03d}", bf, (40, bay_top, max(410, center + 180), bay_bottom), 16))
        for n, k, ch in BEATS:
            curve = stroke(k, n)
            t = f - n
            if curve[0][0] < t < curve[-1][0]:
                ob = keys[k]
                w = ob["width_pt"]
                x = round((ob.location.x + 5) * 3)
                y = round((108 - ob.location.y) * 3)
                pad = int(w * 1.5 + 14)
                layers.append(
                    tile(f"key{f:03d}_{k}", f, (max(0, x - pad), y - 80, min(W, x + pad + 4), y + 81), 16)
                )
        timeline.append(layers)
    (dest / "plan.json").write_text(json.dumps({"plan": plan, "frames": timeline}))
    print("Tiles:", len(plan), flush=True)
    for name, (t, bounds, samples) in plan.items():
        render(name, t, bounds, samples)
if mode == "macro":
    # Resample the actual rig at half-frame intervals for the slowed mechanical detail.
    s.camera = bpy.data.objects["05 • Satin nickel"]
    if not top_rail:
        s.camera.location = (145, -35.5, 770)
        s.camera.data.ortho_scale = 264
    W, H = 1440, 360
    r.resolution_x = W
    r.resolution_y = H
    sequence = []
    for j in range(160):
        f = 134 + j * 0.5
        t = next(
            (min(f, hi) for lo, hi in [(193, 210), (168, 180), (158, 165), (134, 148)] if f >= lo), 134
        )
        name = f"macro{int(t * 2):03d}"
        sequence.append(name)
        path = dest / (name + ".png")
        if path.exists():
            continue
        s.frame_set(int(t), subframe=t % 1)
        r.use_border = False
        s.cycles.samples = 14
        s.cycles.adaptive_threshold = 0.052
        r.filepath = str(path)
        bpy.ops.render.render(write_still=True)
    (dest / "macro.json").write_text(json.dumps(sequence))

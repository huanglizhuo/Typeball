# App 里的键帽条和 housing 现在由 iOS/Scripts/{keycaps,housing,grade-dark}.py 生成，不再用这里写出的旧帽条。
"""Blender -b Ivory.blend -P export_ios.py -- /tmp/layers, then python3 export_ios.py /tmp/layers <selectric directory>."""
import json
import math
import sys
from pathlib import Path

if "--" not in sys.argv:
    from PIL import Image
    src, dest = map(Path, sys.argv[1:])
    keys = json.loads((src / "keys.json").read_text())
    passes = ("housing-wide",) if "space-wide" in keys else ("housing", "window-carrier", "window-ribbon")
    for name in passes:
        Image.open(src / (name + ".png")).save(dest / (name + ".png"))
    layers = [Image.open(src / f"{i}.png") for i in range(10)]
    for name, (x, y, w) in keys.items():
        strip = Image.new("RGBA", (w, 48*3*10))
        for i, layer in enumerate(layers):
            strip.paste(layer.crop((x, y, x+w, y+144)), (0, i*144))
        strip.save(dest / ("key-" + name + ".png"))
    sys.exit(0)

import bpy

out = Path(sys.argv[-1])
out.mkdir(exist_ok=True)
s = bpy.context.scene
s.frame_set(217)
b = bpy.data
wide = s.get("System globe", False)
r = s.render
r.resolution_percentage = 100
r.film_transparent = True
r.image_settings.file_format = "PNG"
r.image_settings.color_mode = "RGBA"
r.use_sequencer = False
r.use_persistent_data = True
s.cycles.samples = 20
s.cycles.adaptive_threshold = 0.04
p = bpy.context.preferences.addons["cycles"].preferences
if sys.platform == "darwin":
    p.compute_device_type = "METAL"
    p.refresh_devices()
    for device in p.devices:
        device.use = device.type == "METAL"
    s.cycles.device = "GPU"

def render(name, x, y, w, h):
    r.use_border = r.use_crop_to_border = True
    r.border_min_x = (x+.01)/1200
    r.border_min_y = (r.resolution_y-y-h+.01)/r.resolution_y
    r.border_max_x = (x+w+.01)/1200
    r.border_max_y = (r.resolution_y-y+.01)/r.resolution_y
    r.filepath = str(out / (str(name) + ".png"))
    bpy.ops.render.render(write_still=True)

car = set(b.objects["CARRIER  |  Move X"].children_recursive)
ball = set(b.objects["TYPEBALL  /  Rotate me"].children_recursive)
visible = {o for o in s.objects if o.type not in ("CAMERA","EMPTY","LIGHT") and o.visible_camera}
for o in visible:
    group = o.users_collection[0].name[:2]
    if o in car or o.name.startswith("Suggestion |") or group == "15":
        o.hide_render = True
    if o.name.startswith("Suggestion |"):
        o.animation_data_clear()
        o.hide_render = True
    if group in ("10","11","12","13") and not o.name.startswith("Socket"):
        o.visible_camera = False
        if not o.name.startswith(("Keycap", "Touch bar")):
            o.animation_data_clear()
            o.hide_render = True
# Extend the outer casting only. The first two perimeter rings in Cradle
# have 44 sections with seven vertices each. The curved bridge adds side cuts.
deck = b.objects["Monocoque • sliding top"]
assert deck.data.shape_keys.key_blocks["Compact"].value == 0
for key in deck.data.shape_keys.key_blocks:
    for i, v in enumerate(key.data):
        x, y, z = v.co + deck.location
        if i < 2 * 44 * 7 or x < 3 or x > 387:
            v.co.x += 24 if x > 360 else -24
            if -y < 23:
                v.co.y += 40
            elif -y > 298:
                v.co.y -= 115
                v.co.z -= 115 * math.tan(math.radians(2.8))
for v, point in zip(deck.data.vertices, deck.data.shape_keys.key_blocks[0].data):
    v.co = point.co
deck.data.update()
# Keep the original 3 px/pt. Extra enamel below the 324 pt keyboard
# lets UIKit fill its safe area without stretching the key sockets.
camera = s.camera
r.resolution_y = 1560
camera.data.ortho_scale = 520
camera.location.y -= 72
render("housing-wide" if wide else "housing", 15, 228, 1170, 1260)
r.resolution_y = 1320
camera.data.ortho_scale = 440
camera.location.y += 72
if not wide:
    ribbon = {o for o in car if o.name.startswith(("Woven", "Guide  /  wire", "Guide  /  pin", "Lift arm"))}
    for o in visible:
        if o in car:
            o.hide_render = False
        o.visible_camera = o in car - ball - ribbon
    render("window-carrier",54,438,336,168)
    for o in visible:
        o.visible_camera = o in ribbon
    render("window-ribbon",54,438,336,168)

keys = {o.name.split("  /  ")[1].split(".")[0]:o for o in s.objects if "width_pt" in o}
styles = {"space-wide": "Space"} if wide else dict(ivory="H", home="F", shift="Shift", mode="123", globe="Globe", space="Space", **{"return":"Return"})

for o in visible:
    o.visible_camera = False
# Resolve sleeve contact and shadow anew at every depth. A holdout cuts
# each socket to the opening in the enamel without baking the deck twice.
deck.visible_camera = True
deck.is_holdout = True
rects = {}
stems = {}
for name, key in styles.items():
    root = keys[key]
    next(o for o in root.children if o.name.startswith("Socket")).visible_camera = True
    w = round(root["width_pt"] * 3) + 6
    rects[name] = (round(15 + 3 * root.location.x - w/2), round(-3 * root.location.y - 110*3 - 72), w)
    stem = b.objects["Stroke  /  " + key]
    stem.animation_data_clear()
    cap = next(o for o in stem.children if o.name.startswith("Keycap"))
    for o in stem.children:
        if o.name.startswith(("Keycap","Touch bar")):
            o.visible_camera = True
    mt = b.materials["Depth  /  " + {"F":"H", "Globe":"Shift"}.get(key,key)]
    cap.material_slots[0].link = "OBJECT"
    cap.material_slots[0].material = mt
    mt.node_tree.animation_data_clear()
    mix = mt.node_tree.nodes["Principled BSDF"].inputs[0].links[0].from_node
    stems[key] = stem, mix.inputs[0]
crop = {"space-wide": (0, 0, rects["space-wide"][2])} if wide else rects
(out / "keys.json").write_text(json.dumps(crop))
for i, v in enumerate([-.065] + [n/8 for n in range(9)]):
    for key, (stem, occlusion) in stems.items():
        depth = 7.15 if key == "Space" else 8.68 if key == "Return" else 8.25
        stem.location = (0, -v * (1.28 if key == "Return" else 0.99), -depth * v)
        stem.rotation_euler = (math.radians(1.9 if key == "Space" else 3.1) * v,
                               math.radians(0.55 if key == "Return" else 0) * v, 0)
        occlusion.default_value = max(v, 0) ** 1.25
    if wide:
        x, y, width = rects["space-wide"]
        render(i, x, 654 + y, width, 144)
    else:
        render(i, 0, 654, 1200, 636)

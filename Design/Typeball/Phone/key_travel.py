"""Bake blank, transparent key strips directly from the phone's ivory scene.

One strip per geometry and finish. Frame 0 is the spring overshoot, 1 is
rest and 9 is bottom-out. Labels remain native so changing pages is instant.
"""
from pathlib import Path
import tempfile

import bpy
import numpy as np
from math import radians

SCENE = bpy.data.scenes["01 • Ivory"]
bpy.context.window.scene = SCENE
OUT = Path(__file__).resolve().parents[3] / "iOS" / "MechanicalUI" / "selectric"
KEYS = {"T":"ivory", "A":"navy", "F":"home", "Delete":"shift",
        "123":"mode", "Globe":"globe", "Space":"space", "Return":"return"}
DEPTHS = [-0.065] + [i / 8 for i in range(9)]
roots = {o.name.split("  /  ")[-1].split(".")[0]: o for o in SCENE.objects if "width_pt" in o}
plate = next(o for o in SCENE.objects if o.name.startswith("Switch mounting plate"))
# The actual milled aperture cuts off the skirt at the deck, even on a tilted cap.
plate.is_holdout = True
for obj in SCENE.objects:
    if obj.type not in {"CAMERA","LIGHT","EMPTY"}:
        obj.visible_camera = obj == plate
for root in roots.values():
    for child in root.children:
        if not child.name.startswith(("Socket", "Keycap", "Touch bar")):
            child.hide_render = True

render = SCENE.render
render.engine = "CYCLES"
render.use_persistent_data = True
render.film_transparent = True
render.resolution_percentage = 100
render.image_settings.file_format = "PNG"
render.image_settings.color_mode = "RGBA"
render.image_settings.color_depth = "8"
SCENE.cycles.samples = 40
SCENE.cycles.adaptive_threshold = .014
SCENE.cycles.use_animated_seed = False
SCENE.cycles.use_denoising = True
camera = SCENE.camera
assert camera.data.type == "ORTHO" and SCENE.view_settings.view_transform == "AgX"

def local_fill(part):
    # Reproduce Typing.blend's reduction in fill as the cap enters the socket.
    factors = []
    for slot in part.material_slots:
        mat = slot.material.copy()
        slot.link = 'OBJECT'
        slot.material = mat
        tree = mat.node_tree
        color = tree.nodes['Principled BSDF'].inputs['Base Color']
        mix = tree.nodes.new('ShaderNodeMixRGB')
        mix.blend_type = 'MULTIPLY'
        if color.is_linked:
            tree.links.new(color.links[0].from_socket, mix.inputs[1])
        else:
            mix.inputs[1].default_value = color.default_value
        tint = .24 if part.name.startswith('Socket') else .56
        mix.inputs[2].default_value = (tint,tint,tint,1)
        tree.links.new(mix.outputs[0], color)
        factors.append(mix.inputs[0])
    return factors

def bake(root, tag, stage):
    width = round((root['width_pt'] + 2) * 3)
    height = 138   # 43.9 pt skirt + aperture, at 3x
    render.resolution_x, render.resolution_y = width, height
    camera.location.xy = root.location.xy
    camera.data.ortho_scale = max(width,height) / 3
    strip = np.zeros((height * len(DEPTHS),width,4),np.float32)
    moving = []
    factors = []
    for part in root.children:
        if part.hide_render:
            continue
        part.visible_camera = True
        if not part.name.startswith('Socket'):
            moving.append((part, part.matrix_local.copy()))
        factors.extend(local_fill(part))
    from mathutils import Matrix
    for i, d in enumerate(DEPTHS):
        pose = Matrix.Translation((0,-.64*d,-8.85*d)) @ Matrix.Rotation(radians(2.9)*d,4,'X')
        for part, original in moving:
            part.matrix_local = pose @ original
        for socket in factors:
            socket.default_value = max(0,d)**1.45
        path = stage / f"{tag}-{i}.png"
        render.filepath = str(path)
        bpy.ops.render.render(write_still=True, scene=SCENE.name)
        image = bpy.data.images.load(str(path),check_existing=False)
        dest = strip[(9-i)*height:(10-i)*height]
        image.pixels.foreach_get(dest.ravel())
        bpy.data.images.remove(image)
        assert dest[height//2,width//2,3] > .99 and dest[0,0,3] < .01
    atlas = bpy.data.images.new(tag, width=width, height=height*len(DEPTHS), alpha=True, float_buffer=False)
    atlas.pixels.foreach_set(strip.ravel())
    atlas.file_format = 'PNG'
    atlas.filepath_raw = str(stage / f"key-{tag}.png")
    atlas.save()
    bpy.data.images.remove(atlas)
    for part, original in moving:
        part.matrix_local = original
    for socket in factors:
        socket.default_value = 0
    for part in root.children:
        part.visible_camera = False

with tempfile.TemporaryDirectory(dir=OUT.parent) as folder:
    stage = Path(folder)
    for name, tag in KEYS.items():
        bake(roots[name], tag, stage)
    for tag in KEYS.values():
        path = stage / f"key-{tag}.png"
        path.replace(OUT / path.name)

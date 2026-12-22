"""Blender 5.3. Rehouse the animated Ivory mechanism without rebuilding the action curves."""

from pathlib import Path

import bpy
from mathutils import Vector

D = Path(__file__).resolve().parent
bd = bpy.data
s = bpy.context.scene
assert len(bd.scenes) == 1 and s.name == "Ivory  /  Typeball"
s.frame_set(1)
s.name = "Ivory  /  Top rail"
s["Top rail"] = True
s["Window"] = "368 × 56 pt; 36 recessed half-step divisions"
s["Height"] = "324 pt, including a 38 pt suggestion area. Compact removes the top 30 pt."


def group(i):
    return next(c for c in s.collection.children if c.name.startswith(f"{i:02d}  |"))


def remove(o):
    bd.objects.remove(o, do_unlink=True)


def plain(name, col, metal, rough):
    m = bd.materials.new(name)
    if not m.node_tree:
        m.use_nodes = True
    m.diffuse_color = (*col, 1)
    bs = m.node_tree.nodes["Principled BSDF"]
    bs.inputs["Base Color"].default_value = m.diffuse_color
    bs.inputs["Metallic"].default_value = metal
    bs.inputs["Roughness"].default_value = rough
    return m


# Only the leading edge moves in compact mode. Keep the cutout fixed above the keybed.
shell = bd.objects["Monocoque • sliding top"]
base, small = shell.data.shape_keys.key_blocks
count = 0
for i, pt in enumerate(base.data):
    p = pt.co.copy()
    y = p.y + shell.location.y
    if -65 <= y <= -6 and abs(p.x) <= 184.01:
        p.y = (-38 if y > -35.5 else -94) + (y - (-6.5 if y > -35.5 else -64.5)) - shell.location.y
        pt.co = p
        small.data[i].co = p
        count += 1
    elif y >= -17.01:
        small.data[i].co = p + Vector((0, -30, 0))
assert count == 90, count
shell.data.update()
# The same top layout is used for all text states. Hide the strip above the page when retracted.
plate = bd.objects["Retract suggestion plate"]
plate.location.y = 63
for o in plate.children:
    if o.name in ("Recessed strip", "Matte inlay"):
        o.scale.y = 1.1
    if o.name.startswith("Etched separator"):
        o.scale.y = 1.12
    if o.type == "FONT":
        o.data.size = 18.15
# Retire the front ruler, its pointer and the old mounting hardware.
g = group(6)
for o in list(g.objects):
    remove(o)
for name in ["Index  /  vermilion", "Index frame", "  Graduated rule • mounting"]:
    remove(bd.objects[name])
g.name = "06  |  Recessed graduations"
# Center the *swept* sphere including the cap and raised letters, not just the pivot.
for o in group(16).objects:
    if o.name.startswith("LAYOUT"):
        continue
    o.driver_remove("location", 1)
    o.location.y = -66.94 if o.name.startswith("Carrier") else -68.4
lining = bd.objects["Bed lining.001"]
lining.driver_remove("location", 1)
lining.location.y = -72
# Clear the entire projection of the rotating head, even below the lower register.
# Re-seat both ends of the front shaft, with the corresponding carrier bushes.
bpy.context.view_layer.update()


def translate_world(o, delta):
    o.location += o.parent.matrix_world.to_3x3().inverted() @ Vector(delta)


for o in group(4).objects:
    if o.name.startswith("Rail") and -91 < o.matrix_world.translation.y < -90:
        translate_world(o, (0, -5.5, 0))
for o in group(7).objects:
    if (
        o.name.startswith("Carrier  /")
        and o.matrix_world.translation.z > -13
        and o.matrix_world.translation.y < -84
    ):
        translate_world(o, (0, -6.96, 0))
ball = bd.objects["TYPEBALL  /  Rotate me"]
seat = bd.objects.new("Print head • spindle offset", None)
group(7).objects.link(seat)
seat.parent = ball.parent
seat.empty_display_size = 1
translate_world(seat, (0, 0, 31))
ball.parent = seat


# Recessed ledge, with actual blind pockets and a separate satin enamel fill below the lip.
def block_mesh(name, boxes, mt):
    pts = []
    faces = []
    for x, y, z, w, h, d in boxes:
        n = len(pts)
        for c in (-1, 1):
            for a, b in [(-1, -1), (1, -1), (1, 1), (-1, 1)]:
                pts.append((x + a * w / 2, y + b * h / 2, z + c * d / 2))
        faces.extend(
            [
                tuple(n + i for i in face)
                for face in [
                    (3, 2, 1, 0),
                    (4, 5, 6, 7),
                    (0, 1, 5, 4),
                    (1, 2, 6, 5),
                    (2, 3, 7, 6),
                    (3, 0, 4, 7),
                ]
            ]
        )
    me = bd.meshes.new(name)
    me.from_pydata(pts, [], faces)
    me.update()
    ob = bd.objects.new(name, me)
    g.objects.link(ob)
    me.materials.append(mt)
    return ob


dark = plain("Recess • blackened steel", (0.016, 0.023, 0.031), 0.32, 0.58)
gray = plain("Inset • pewter", (0.35, 0.334, 0.276), 0.24, 0.62)
lip = block_mesh("Inside upper return", [(195, -39, -49, 371, 11, 2)], dark)
grooves = []
bases = []
for i in range(37):
    x = 69 + 7 * i
    h = (2.65, 1.16, 1.78, 1.16)[i % 4]
    w = (0.68, 0.42, 0.49, 0.42)[i % 4]
    y = -43.42 + h / 2
    grooves.append((x, y, -47.91, w, h, 0.62))
    bases.append((x, y, -48.17, w - 0.065, h - 0.065, 0.085))
tool = block_mesh("Pocket milling", grooves, dark)
bpy.context.view_layer.objects.active = lip
mod = lip.modifiers.new("Engrave half stops", "BOOLEAN")
mod.operation = "DIFFERENCE"
mod.solver = "EXACT"
mod.object = tool
bpy.ops.object.modifier_apply(modifier=mod.name)
remove(tool)
assert len(lip.data.vertices) > 200
b = lip.modifiers.new("Rolled lip", "BEVEL")
b.width = 0.056
b.segments = 3
b.harden_normals = True
block_mesh("36 intervals • recessed enamel", bases, gray)
# Adjust the bare nickel underneath each independent ink animation as well as the idle glyphs.
for m in bd.materials:
    name = m.name
    if name.startswith("53 •"):
        metal, rough, gain = 0.785, 0.476, 0.786
    elif name.startswith("02a •") or (name.startswith("Ink transfer") and name.endswith("1")):
        metal, rough, gain = 0.76, 0.505, 1.17
    elif name.startswith("02b •") or (name.startswith("Ink transfer") and name.endswith("0")):
        metal, rough, gain = 0.79, 0.445, 0.68
    elif name.startswith("03 •"):
        metal, rough, gain = 0.73, 0.55, 0.56
    else:
        continue
    nt = m.node_tree
    bs = nt.nodes["Principled BSDF"]
    m.metallic = metal
    m.roughness = rough
    bs.inputs["Roughness"].default_value = rough
    bs.inputs["Metallic"].default_value = metal
    bs.inputs["Specular IOR Level"].default_value = 0.29
    pigment = nt.nodes["Mix (Legacy)"].inputs[2]
    pigment.default_value = (*(v * gain for v in pigment.default_value[:3]), 1)
# Retain diffuse fill for the ivory keys. Shift the metal reflection away from the readout.
for name, mult in [("Rail silk", 0.74), ("Platen reflection", 0.63), ("Soft fill", 0.5)]:
    bd.lights[name].specular_factor *= mult
bd.lights["Upper left • daylight"].angle = 0.49
bd.lights["Platen reflection"].energy = 32300
bd.lights["Rail silk"].energy = 158000
bd.objects["05 • Satin nickel"].location = (145, -66, 770)
bd.objects["05 • Satin nickel"].data.ortho_scale = 264
bd.objects["LAYOUT  /  Compact toggle"]["Instructions"] = (
    "Compact hides the upper strip. The head and keys stay fixed."
)
for txt in bd.texts:
    if txt.name.startswith("START HERE"):
        txt.clear()
        txt.write((D / "README.md").read_text(encoding="utf8"))
s.frame_set(1)
bpy.ops.object.select_all(action="DESELECT")
control = bd.objects["LAYOUT  /  Compact toggle"]
control.select_set(True)
bpy.context.view_layer.objects.active = control
bpy.context.preferences.filepaths.save_version = 0
bd.orphans_purge(do_recursive=True)
assert bd.sounds[0].packed_file and all(f.packed_file for f in bd.fonts if f.filepath != "<builtin>")
bpy.ops.wm.save_as_mainfile(filepath=str(D / "Ivory.blend"), compress=True)

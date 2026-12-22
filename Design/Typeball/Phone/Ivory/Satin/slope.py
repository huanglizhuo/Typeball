"""Modify the Nickel assembly in place, writing only to the Satin directory."""

import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

D = Path(__file__).resolve().parent
b = bpy.data
s = bpy.context.scene
s.frame_set(1)
assert s.name == "Ivory  /  Satin titanium"
s.name = "Ivory  /  Satin enamel"
control = b.objects["LAYOUT  /  Compact toggle"]
shell = b.objects["Monocoque • sliding top"]


def cast(compact):
    control["Compact"] = compact
    control.update_tag()
    s.frame_set(1)
    graph = bpy.context.evaluated_depsgraph_get()
    return b.meshes.new_from_object(shell.evaluated_get(graph))


short = cast(True)
full = cast(False)
assert len(short.vertices) == len(full.vertices)
delta = [a.co - bb.co for a, bb in zip(short.vertices, full.vertices)]
assert all(
    v.length < 0.001
    or (
        full.vertices[i].co.y > 115
        and min(v.length, (v - Vector((0, -30, 0))).length) < 1.5
    )
    for i, v in enumerate(delta)
)
b.meshes.remove(short)
# Continuous casting. Keep the outside silhouette and all individual switch
# openings. Substitute the punched surface for the old perimeter recess.
plate = b.objects["Switch mounting plate.001"]
g = bpy.context.evaluated_depsgraph_get()
perforated = b.meshes.new_from_object(plate.evaluated_get(g))
bm = bmesh.new()
bm.from_mesh(full)
bm.transform(shell.matrix_world)
bm.verts.ensure_lookup_table()
moves = bm.verts.layers.float_vector.new("Compact delta")
for i, v in enumerate(bm.verts):
    v[moves] = delta[i]
bm.normal_update()


def discard_wall(seed):
    stack = [seed]
    region = set(stack)
    while stack:
        f = stack.pop()
        for edge in f.edges:
            for n in edge.link_faces:
                if n not in region and abs(n.normal.z) < 0.999999:
                    stack.append(n)
                    region.add(n)
    bmesh.ops.delete(bm, geom=list(region), context="FACES")


def boundary(verts, level):
    ring = [v for v in verts if v.is_boundary and abs(v.co.z - level) < 0.001]
    assert len(ring) == 44, len(ring)
    return sorted(ring, key=lambda v: math.atan2(v.co.y + 201.1, v.co.x - 195))


discard_wall(
    next(
        f
        for f in bm.faces
        if abs(f.calc_center_median().y + 99.4) < 0.001
        and f.calc_area() > 100
        and abs(f.normal.z) < 0.1
    )
)
top = boundary(bm.verts, 0)
bottom = boundary(bm.verts, -6)
old = set(bm.verts)
bm.from_mesh(perforated)
pv = [v for v in bm.verts if v not in old]
for v in pv:
    v.co = plate.matrix_world @ v.co
    v.co.z = (v.co.z + 0.30) * 6 / 4.1
    v[moves] = (0, 0, 0)
bm.normal_update()
discard_wall(
    next(
        f
        for f in bm.faces
        if abs(f.calc_center_median().y + 96.6) < 0.001
        and f.calc_area() > 100
        and abs(f.normal.z) < 0.1
    )
)
pv = [v for v in pv if v.is_valid]
pairs = dict(zip(boundary(pv, 0) + boundary(pv, -6), top + bottom))
assert max((a.co - c.co).length for a, c in pairs.items()) < 4
bmesh.ops.weld_verts(bm, targetmap=pairs)
assert all(e.is_manifold for e in bm.edges)
b.meshes.remove(perforated)
# A smooth shoulder followed by one plane, without a rim on either side.
pitch = math.radians(2)
grade = math.tan(pitch)
start, end = 95.58, 105.4
rise = 3.25


def height(y):
    t = (-y - start) / (end - start)
    if t <= 0:
        return 0.0
    if t >= 1:
        return -rise + grade * (y + end)
    return -rise * (3 - 2 * t) * t * t + grade * (end - start) * t * t * (1 - t)


# Dense transverse sections only where the slope is changing.
for i in range(1, 21):
    y = -start - (end - start) * i / 20
    bmesh.ops.bisect_plane(
        bm,
        geom=list(bm.verts) + list(bm.edges) + list(bm.faces),
        plane_co=(0, y, 0),
        plane_no=(0, 1, 0),
        dist=0.00001,
    )
bm.normal_update()
for p in bm.faces:
    center = p.calc_center_median()
    if center.y < -95.58:
        p.material_index = 0
        if center.y > -106 and abs(p.normal.z) > 0.999:
            p.smooth = True
for v in bm.verts:
    v.co.z += height(v.co.y)
bm.normal_update()
bm.verts.index_update()
delta = [v[moves].copy() if v.co.y > -48 else Vector((0, 0, 0)) for v in bm.verts]
bm.verts.layers.float_vector.remove(moves)
bm.transform(shell.matrix_world.inverted())
bm.normal_update()
joined = b.meshes.new("One piece • continuous palm slope")
bm.to_mesh(joined)
bm.free()
for m in full.materials:
    joined.materials.append(m)
shell.modifiers.clear()
shell.data = joined
joined.update()
assert not joined.validate()
b.meshes.remove(full)
s["Keybed slope (degrees)"] = 2.0
s["Shoulder drop (pt)"] = rise
shell.shape_key_add(name="Full")
small = shell.shape_key_add(name="Compact")
for v, dv in zip(small.data, delta):
    v.co += dv
driver = small.driver_add("value").driver
var = driver.variables.new()
var.name = "compact"
var.type = "SINGLE_PROP"
var.targets[0].id = control
var.targets[0].data_path = '["Compact"]'
driver.expression = "compact"
# Seat the lower casting and front nameplate on the same plane.
for part in [b.objects["Black felt.001"], b.objects["Lower shadow.001"]]:
    for v in part.data.vertices:
        v.co.z += height((part.matrix_world @ v.co).y) / part.scale.z
    part.data.update()
for c in s.collection.children:
    if c.name.startswith("03  |"):
        for part in c.objects:
            part.location.z += height(part.location.y)
            part.rotation_euler.x += pitch
# Trim only the hidden overhang of the castings that used to sit below the old deck.
# Front slide guides are kept concentric with the shaft and the action is untouched.
for name in [
    "Carrier  /  slide block",
    "Carrier  /  slide block.002",
    "Carrier  /  casting",
]:
    part = b.objects[name]
    inverse = part.matrix_world.inverted()
    for v in part.data.vertices:
        p = part.matrix_world @ v.co
        if p.y < -99.05:
            p.y = -99.05
            v.co = inverse @ p
    part.data.update()


def bs(m):
    return m.node_tree.nodes["Principled BSDF"].inputs


def color(c):
    return (*c, 1.0)


def grain(m, scale, strength, distance, rough, coat):
    surf = bs(m)
    surf["Roughness"].default_value = rough
    surf["Coat Weight"].default_value = coat
    surf["Coat Roughness"].default_value = rough * 0.78
    tree = m.node_tree
    noise = tree.nodes["Noise Texture"]
    noise.inputs["Scale"].default_value = scale
    noise.inputs["Detail"].default_value = 1.65
    bump = tree.nodes["Bump"]
    bump.inputs["Strength"].default_value = strength
    bump.inputs["Distance"].default_value = distance
    return noise


# Colours in scene-linear light, balanced for the existing AgX camera.
def enamel(m, rgb):
    m.diffuse_color = color(rgb)
    noise = grain(m, 1.42, 0.49, 0.135, 0.64, 0.032)
    bs(m)["Specular IOR Level"].default_value = 0.32
    tree = m.node_tree
    ramp = tree.nodes.new("ShaderNodeValToRGB")
    ramp.location = (-225, 400)
    ramp.label = "Fine stove enamel"
    for e, k in zip(ramp.color_ramp.elements, [0.74, 1.26]):
        e.color = color([c * k for c in rgb])
    tree.links.new(noise.outputs["Fac"], ramp.inputs[0])
    target = bs(m)[0]
    mix = tree.nodes["Mix (Legacy)"]
    mix.inputs[1].default_value = color((0.047, 0.037, 0.027))
    tree.nodes["Ambient Occlusion"].inputs["Distance"].default_value = 6.4
    target = mix.inputs[2]
    tree.links.new(ramp.outputs[0], target)


deck = plate.material_slots[0].material
enamel(deck, (0.435, 0.369, 0.261))
shell.material_slots[0].material = deck
deck.name = "Warm ivory • satin enamel"
b.objects.remove(plate, do_unlink=True)
sleeve = b.materials["48 • Sleeve"]
bs(sleeve)[0].default_value = color((0.085, 0.064, 0.045))
bs(sleeve)["Roughness"].default_value = 0.61
contact = sleeve.node_tree.nodes.new("ShaderNodeAmbientOcclusion")
contact.location = (-380, 180)
contact.inputs["Color"].default_value = bs(sleeve)[0].default_value
contact.inputs["Distance"].default_value = 3.2
contact.samples = 5
sleeve.node_tree.links.new(contact.outputs["Color"], bs(sleeve)[0])
ink = b.materials["44 • Blue letter"].copy()
ink.name = "Satin • midnight key inlays"
bs(ink)[0].default_value = color((0.0055, 0.015, 0.024))
bs(ink)["Specular IOR Level"].default_value = 0.12
ink.diffuse_color = bs(ink)[0].default_value
keys = {o.name.split("  /  ")[1].split(".")[0]: o for o in s.objects if "width_pt" in o}
assert len(keys) == 32
letters = "QWERTYUIOPASDFGHJKLZXCVBNM"
face = b.fonts.load(sys.argv[-1])
prepared = set()


def finish(m, k):
    if m in prepared:
        return
    prepared.add(m)
    rgb = (0.782, 0.671, 0.512)
    if k == "Space":
        rgb = (0.690, 0.596, 0.446)
    elif k == "Return":
        rgb = (0.265, 0.036, 0.022)
    elif k not in letters:
        rgb = (0.010, 0.030, 0.057)
    m.diffuse_color = color(rgb)
    grain(m, 1.76, 0.29, 0.105, 0.465, 0.042)
    bs(m)["Specular IOR Level"].default_value = 0.21
    tree = m.node_tree
    ramp = next(n for n in tree.nodes if n.type == "VALTORGB").color_ramp
    for e, p in zip(ramp.elements, [0.80, 1.20]):
        e.color = color([c * p for c in rgb])
    # Darken the skirts using a smooth object-space gradient, including during a stroke.
    coord = next(n for n in tree.nodes if n.type == "TEX_COORD")
    xyz = tree.nodes.new("ShaderNodeSeparateXYZ")
    xyz.location = (-530, -680)
    tree.links.new(coord.outputs["Object"], xyz.inputs[0])
    remap = tree.nodes.new("ShaderNodeMapRange")
    remap.interpolation_type = "SMOOTHERSTEP"
    remap.location = (-315, -680)
    for sock, value in zip(list(remap.inputs)[1:5], [0.4, 12.1, 0.65, 1]):
        sock.default_value = value
    tree.links.new(xyz.outputs["Z"], remap.inputs[0])
    target = tree.nodes["Mix (Legacy)"].inputs[1]
    mul = tree.nodes.new("ShaderNodeVectorMath")
    mul.operation = "SCALE"
    mul.location = (-70, -470)
    mul.label = "Skirt falloff"
    tree.links.new(target.links[0].from_socket, mul.inputs[0])
    tree.links.new(remap.outputs[0], mul.inputs["Scale"])
    tree.links.new(mul.outputs[0], target)


def dish(x, y, w):
    # C1 falloff with zero displacement on the rim and all skirt edges.
    u, v = 2 * x / (w - 11.6), 2 * y / 32.3
    return 0.51 * max(0, 1 - u * u) ** 2 * max(0, 1 - v * v) ** 2


def legend(ob, ch, w):
    curve = b.curves.new("Temporary face", "FONT")
    curve.font = face
    curve.size = 1
    curve.body = ch
    curve.resolution_u = 10
    src = b.objects.new("Master", curve)
    s.collection.objects.link(src)
    bpy.context.view_layer.update()
    mesh = b.meshes.new_from_object(
        src.evaluated_get(bpy.context.evaluated_depsgraph_get())
    )
    b.objects.remove(src, do_unlink=True)
    b.curves.remove(curve)
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.00005)
    xs = [v.co.x for v in bm.verts]
    center = (max(xs) + min(xs)) * 0.5
    scale = min((w - 13.4) / (max(xs) - min(xs)), 10.45 / cap_height)
    for v in bm.verts:
        v.co.x = (v.co.x - center) * scale
        v.co.y = v.co.y * scale - 5.225 + 0.17
    bmesh.ops.subdivide_edges(
        bm,
        edges=[e for e in bm.edges if e.calc_length() > 1.25],
        cuts=8,
        use_grid_fill=True,
    )
    for v in bm.verts:
        x, y = v.co.xy
        v.co.z = (
            12.46
            + 1.1 * (2 * x / (w - 11.6)) ** 2
            + 0.79 * (2 * y / 32.3) ** 2
            - dish(x, y, w)
        )
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    mesh.materials.append(ink)
    old = ob.data
    ob.data = mesh
    mesh.name = "Moulded legend • " + ch
    if not old.users:
        b.meshes.remove(old)


gauge = b.curves.new("Gauge", "FONT")
gauge.font = face
gauge.body = "H"
temp = b.objects.new("Measure", gauge)
s.collection.objects.link(temp)
bpy.context.view_layer.update()
cap_height = temp.dimensions.y
b.objects.remove(temp, do_unlink=True)
b.curves.remove(gauge)
for k, key in keys.items():
    key.location.z += height(key.location.y) + 0.40
    key.rotation_euler.x += pitch
    stem = next(o for o in key.children if o.name.startswith("Stroke"))
    w = key["width_pt"]
    cap = next(o for o in stem.children if o.name.startswith("Keycap"))
    finish(cap.material_slots[0].material, k)
    for o in stem.children:
        if o.name.startswith("Inlay") and k in letters:
            legend(o, o.name.split("  /  ")[1][0], w)
        elif o.name.startswith(("Touch bar", "Latch")):
            o.location.z -= dish(o.location.x, o.location.y, w)
        elif o.type == "MESH":
            # Symbols and cap faces share one sag function, keeping the original inlay depth.
            assert o.data.users == 1
            mat = o.matrix_basis
            inv = mat.inverted()
            for v in o.data.vertices:
                p = mat @ v.co
                if p.z > 10:
                    p.z -= dish(p.x, p.y, w)
                    v.co = inv @ p
            o.data.update()
b.fonts.remove(face)
cam = s.camera.copy()
cam.data = s.camera.data.copy()
cam.name = cam.data.name = "07 • Key dish"
s.camera.users_collection[0].objects.link(cam)
cam.animation_data_clear()
cam.data.animation_data_clear()
cam.data.ortho_scale = 177
offset = Vector((-0.12, -0.49, 1))
cam.location = Vector((106, -146, 4)) + 550 * offset
cam.rotation_euler = (-offset).to_track_quat("-Z", "Y").to_euler()
s.frame_set(1)
print(
    "coatings",
    len(prepared),
    "casting vertices",
    len(joined.vertices),
    "cap",
    cap_height,
    flush=True,
)
for tx in b.texts:
    if tx.name.startswith("START HERE"):
        tx.clear()
        tx.write((D / "README.md").read_text())
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(D / "Ivory.blend"), compress=True)

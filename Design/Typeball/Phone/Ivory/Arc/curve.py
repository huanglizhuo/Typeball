"""Form the continuous curved bridge, its nameplate and quieter key finishes in Satin."""

import math
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

b = bpy.data
s = bpy.context.scene
D = Path(__file__).resolve().parent
s.frame_set(1)
assert s.name == "Ivory  /  Satin enamel"
s.name = "Ivory  /  Curved bridge"
offset = 12.0
a = 95.58
end = 113.472
rise = 7.55
pitch = math.radians(2.8)
grade = math.tan(pitch)


def curve(d, finish=end, fall=rise, k=grade):
    t = (d - a) / (finish - a)
    if t <= 0:
        return 0.0
    if t >= 1:
        return -fall - k * (d - finish)
    return -fall * t * t * (3 - 2 * t) + k * (finish - a) * t * t * (1 - t)


def old(d):
    return curve(d, 105.4, 3.25, math.tan(math.radians(2)))


def tangent(d):
    return (curve(d - 0.001) - curve(d + 0.001)) / 0.002


shell = b.objects["Monocoque • sliding top"]
me = shell.data
s["Shoulder drop (pt)"] = rise
s["Keybed slope (degrees)"] = 2.8
s["Key displacement (pt)"] = offset
s["Bridge width (pt)"] = 20.65


# Redistribute the existing transverse rings identically in both shape keys.
# Only the inner punch pattern moves. Preserve the two external corner radii.
def reshape(p):
    x, y, z = p + shell.location
    d = -y
    if d <= a + 0.0001:
        return p
    if d < end - offset:
        n = a + (d - a) * (end - a) / (end - offset - a)
    elif d < 301.2 or (d < 304.5 and 8 < x < 382):
        n = d + offset
    else:
        n = d
    return Vector((x, -n, z - old(d) + curve(n))) - shell.location


normal = [n.vector.copy() for n in me.corner_normals]
for key in me.shape_keys.key_blocks:
    for v in key.data:
        v.co = reshape(v.co)
for v, k in zip(me.vertices, me.shape_keys.key_blocks[0].data):
    v.co = k.co
me.update()
for i, loop in enumerate(me.loops):
    point = me.vertices[loop.vertex_index].co + shell.location
    d = -point.y
    if d < a - 0.0001:
        continue
    n = normal[i]
    if d < end + 0.001 and abs(n.z) > 0.74 and abs(n.x) < 0.01:
        normal[i] = (
            Vector((0, -tangent(d), 1 if n.z > 0 else -1)).normalized()
            if n.z > 0
            else Vector((0, tangent(d), -1)).normalized()
        )
    elif d >= end:
        n.rotate(Matrix.Rotation(pitch - math.radians(2), 3, "X"))
# Faces extending beyond the bottom of the former shoulder once shared
# normals from the steeper radius. Reset only the top land around the bores.
for f in me.polygons:
    d = -(f.center + shell.location).y
    if d > end and f.normal.z > 0.998 and abs(f.normal.y + math.sin(pitch)) < 0.0005:
        for idx in f.loop_indices:
            normal[idx] = Vector((0, -math.sin(pitch), math.cos(pitch)))
me.normals_split_custom_set(normal)
me.update()
for name in ("Black felt.001", "Lower shadow.001"):
    part = b.objects[name]
    for v in part.data.vertices:
        d = -(part.matrix_world @ v.co).y
        n = d + offset if name.startswith("Black") else d
        v.co.y += d - n
        v.co.z += curve(n) - old(d)
    part.data.update()
keys = [o for o in s.objects if "width_pt" in o]
assert len(keys) == 32
for key in keys:
    key.location.y -= offset
    key["center_y_pt"] = -key.location.y
    key.location.z = curve(-key.location.y) + 0.4
    key.rotation_euler.x = pitch

# Nameplate cross-sections use the very same height function as the casing.
# Every layer is tessellated before draping, including each individual letter.
plate = next(c for c in s.collection.children if c.name.startswith("03  |"))
plate.name = "03  |  Formed nickel & blue enamel"
text = b.objects["Raised type"]
for o in list(plate.objects):
    if o != text:
        b.objects.remove(o, do_unlink=True)
mid = 103.96


def finish(name, col, metal, rough):
    m = b.materials.new(name)
    if not m.node_tree:
        m.use_nodes = True
    m.diffuse_color = (*col, 1)
    surf = m.node_tree.nodes["Principled BSDF"].inputs
    surf["Base Color"].default_value = m.diffuse_color
    surf["Metallic"].default_value = metal
    surf["Roughness"].default_value = rough
    return m


nickel = finish("Bright nickel • rolled edge", (0.61, 0.64, 0.68), 0.76, 0.265)
blue = finish("Nameplate • fired navy", (0.005, 0.023, 0.048), 0.15, 0.365)
letters = finish("Typeball • silver lettering", (1.45, 1.43, 1.32), 0.29, 0.325)
back = finish("Rebate • graphite", (0.032, 0.034, 0.037), 0.28, 0.46)
origin = Vector((195, -mid, curve(mid)))


def bend(obj, mesh, mt, depth):
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.00001)
    # Slice long planar runs across the width; each cut is parallel to the shaft.
    for j in range(-30, 31):
        y = j * 0.178
        bmesh.ops.bisect_plane(
            bm,
            geom=list(bm.verts) + list(bm.edges) + list(bm.faces),
            plane_co=(0, y, 0),
            plane_no=(0, 1, 0),
            dist=0.000005,
        )
    for v in bm.verts:
        d = mid - v.co.y
        v.co.z = curve(d) - origin.z + (depth + v.co.z) * math.hypot(1, tangent(d))
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.clear()
    mesh.materials.append(mt)
    mesh.update()
    obj.location = origin
    obj["Curved surface offset"] = depth


def band(label, w, h, r, base, thick, bev, mt):
    mesh = b.meshes.new(label)
    obj = b.objects.new(label, mesh)
    plate.objects.link(obj)
    rim = []
    for j in range(4):
        angle = j * math.pi / 2
        x = (w * 0.5 - r) * (1 if j in (0, 3) else -1)
        y = (h * 0.5 - r) * (1 if j < 2 else -1)
        for k in range(11):
            alpha = angle + math.pi * k / 20
            rim.append((x + r * math.cos(alpha), y + r * math.sin(alpha)))
    n = len(rim)
    mesh.from_pydata(
        [(x, y, z) for z in (0, thick) for x, y in rim],
        [],
        [tuple(reversed(range(n))), tuple(range(n, 2 * n))]
        + [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)],
    )
    mesh.update()
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.normal_update()
    bmesh.ops.bevel(
        bm,
        geom=[e for e in bm.edges if e.calc_face_angle(0) > 0.6],
        offset=bev,
        segments=4,
        affect="EDGES",
    )
    bm.to_mesh(mesh)
    bm.free()
    bend(obj, mesh, mt, base)
    return obj


band("Hairline seat", 51.36, 10.26, 1.23, -0.21, 0.338, 0.072, back)
band("Rolled nickel", 51, 9.98, 1.10, 0.042, 0.343, 0.112, nickel)
band("Navy enamel", 49.91, 8.92, 0.67, 0.292, 0.159, 0.061, blue)
text.data.space_character = 1.14
text.data.extrude = 0.045
text.data.bevel_depth = 0.009
text.data.bevel_resolution = 2
bpy.context.view_layer.update()
mesh = b.meshes.new_from_object(
    text.evaluated_get(bpy.context.evaluated_depsgraph_get())
)
b.objects.remove(text, do_unlink=True)
xs, ys, zs = zip(*(v.co for v in mesh.vertices))
center = Vector(((max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2, min(zs)))
scale = Vector(
    (
        41.7 / (max(xs) - min(xs)),
        5.32 / (max(ys) - min(ys)),
        0.121 / (max(zs) - min(zs)),
    )
)
for v in mesh.vertices:
    v.co = (v.co - center) * scale
label = b.objects.new("TYPEBALL • embossed", mesh)
plate.objects.link(label)
bend(label, mesh, letters, 0.408)

# Keep the main enamel fine-grained and attenuate only the deck texture.
coat = shell.material_slots[0].material
nt = coat.node_tree
nodes = nt.nodes


def scalar(name, op, x, y):
    n = nodes.new("ShaderNodeMath")
    n.label = name
    n.operation = op
    n.location = x, y
    return n


ao = nodes["Ambient Occlusion"]
ao.inputs["Distance"].default_value = 2.85
ao.samples = 7
mix = nodes["Mix (Legacy)"]
mix.inputs[1].default_value = (0.065, 0.069, 0.073, 1)
fade = scalar("Contact influence 60%", "MULTIPLY_ADD", -350, -600)
fade.inputs[1].default_value = 0.60
fade.inputs[2].default_value = 0.40
nt.links.new(mix.inputs[0].links[0].from_socket, fade.inputs[0])
nt.links.new(fade.outputs[0], mix.inputs[0])
xyz = nodes.new("ShaderNodeSeparateXYZ")
xyz.location = (-910, -820)
nt.links.new(nodes["Texture Coordinate"].outputs["Object"], xyz.inputs[0])
grain = nodes.new("ShaderNodeMapRange")
grain.location = (-690, -820)
grain.interpolation_type = "SMOOTHERSTEP"
for sock, val in zip(list(grain.inputs)[1:5], [44.5, 67, 0.60, 1]):
    sock.default_value = val
nt.links.new(xyz.outputs["Y"], grain.inputs[0])
amp = scalar("Grain strength", "MULTIPLY", -430, -840)
amp.inputs[1].default_value = 0.49
nt.links.new(grain.outputs[0], amp.inputs[0])
nt.links.new(amp.outputs[0], nodes["Bump"].inputs["Strength"])
ramp = nodes["Color Ramp"]
smooth = nodes.new("ShaderNodeMixRGB")
smooth.location = (-110, -780)
smooth.label = "Neutral matte bed"
smooth.inputs[1].default_value = (0.325, 0.309, 0.278, 1)
nt.links.new(grain.outputs[0], smooth.inputs[0])
nt.links.new(ramp.outputs[0], smooth.inputs[2])
nt.links.new(smooth.outputs[0], mix.inputs[2])
sleeve = b.materials["48 • Sleeve"]
n = sleeve.node_tree.nodes["Ambient Occlusion"]
n.inputs["Distance"].default_value = 1.66
n.inputs["Color"].default_value = (0.143, 0.137, 0.123, 1)
mats = {
    next(o for o in key.children_recursive if o.name.startswith("Keycap"))
    .material_slots[0]
    .material
    for key in keys
}
for mt in mats:
    ns = mt.node_tree.nodes
    ns["Mix (Legacy)"].inputs[0].default_value = 0.348
    ns["Ambient Occlusion"].inputs["Distance"].default_value = 2.85
    ns["Bump"].inputs["Strength"].default_value = 0.245
    ns["Map Range"].inputs[3].default_value = 0.845
    for e, p in zip(ns["Color Ramp"].color_ramp.elements, [0.835, 1.165]):
        e.color = (*(c * p for c in mt.diffuse_color[:3]), 1)
sun = b.objects["Upper left • daylight"]
sun.rotation_euler = (-Vector((-0.58, 0.52, 1))).to_track_quat("-Z", "Y").to_euler()
sun.data.angle = 0.385
sun.data.energy = 3.54
soft = b.objects["Soft fill"]
soft.location = (208, -160, 507)
soft.data.energy = 555000
# New inspection camera for the curved mark at oblique incidence.
cam = s.camera.copy()
cam.data = s.camera.data.copy()
cam.name = cam.data.name = "08 • Rolled nameplate"
s.camera.users_collection[0].objects.link(cam)
cam.animation_data_clear()
cam.data.animation_data_clear()
cam.data.ortho_scale = 96
look = Vector((0.57, -0.67, 1))
cam.location = origin + look * 460
cam.rotation_euler = (-look).to_track_quat("-Z", "Y").to_euler()
b.objects["07 • Key dish"].location += Vector((0, -12, -5))
s.frame_set(1)
for tx in b.texts:
    if tx.name.startswith("START HERE"):
        tx.clear()
        tx.write((D / "README.md").read_text())
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(D / "Ivory.blend"), compress=True)

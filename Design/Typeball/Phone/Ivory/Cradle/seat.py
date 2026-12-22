"""Fit a lower type element and moving split saddle to the Arc assembly."""

import math
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

D = Path(__file__).resolve().parent
b = bpy.data
s = bpy.context.scene
assert s.name == "Ivory  /  Curved bridge"
s.frame_set(217)
s.name = "Ivory  /  Low cradle"
car = b.objects["CARRIER  |  Move X"]
ball = b.objects["TYPEBALL  /  Rotate me"]
spindle = ball.parent
inv = car.matrix_world.to_3x3().inverted()
spindle.location += inv @ Vector((0, -1, -5))
ball.scale *= 0.92
ball["Diameter relative to Arc"] = 0.92
spindle["Recess (pt)"] = 5
spindle["Vertical shift (pt)"] = -1
# The rear of the tilting head moves towards the bed during a strike.
# Lower the rear socket under the face of the new bearing.
for ob in car.children:
    if ob.name.startswith(("Tilt cradle", "Ball  /  socket")):
        ob.location += inv @ Vector((0, -1, -6.5))
bpy.context.view_layer.update()
collection = car.users_collection[0]
root = b.objects.new("Gimbal  /  carrier datum", None)
collection.objects.link(root)
root.parent = car
root.matrix_parent_inverse = car.matrix_world.inverted() @ Matrix.Translation(
    (car.matrix_world.translation.x, -67.94, 0)
)
root.empty_display_size = 1


def material(name, rgb, metal, rough):
    m = b.materials.new(name)
    if not m.node_tree:
        m.use_nodes = True
    m.diffuse_color = (*rgb, 1)
    surf = m.node_tree.nodes["Principled BSDF"].inputs
    surf["Base Color"].default_value = m.diffuse_color
    surf["Metallic"].default_value = metal
    surf["Roughness"].default_value = rough
    return m


slate = material("Yoke • blued steel", (0.039, 0.066, 0.098), 0.69, 0.41)
edge = material("Yoke • machined edge", (0.278, 0.315, 0.35), 0.76, 0.365)
bush = material("Yoke • bearing bronze", (0.30, 0.154, 0.048), 0.82, 0.385)
black = b.materials["19 | Black phosphate"]


def mesh(label, pts, faces, mt, bevel):
    geom = b.meshes.new(label)
    geom.from_pydata(pts, [], faces)
    geom.update()
    obj = b.objects.new(label, geom)
    collection.objects.link(obj)
    obj.parent = root
    geom.materials.append(mt)
    if bevel:
        mod = obj.modifiers.new("Rolled edges", "BEVEL")
        mod.width = bevel
        mod.segments = 3
        mod.harden_normals = True
        mod.limit_method = "ANGLE"
        mod.angle_limit = 0.42
        obj.modifiers.new("Face normals", "WEIGHTED_NORMAL")
    return obj


def prism(label, outline, z0, z1, mt, bevel):
    n = len(outline)
    area = sum(
        x * outline[(i + 1) % n][1] - y * outline[(i + 1) % n][0]
        for i, (x, y) in enumerate(outline)
    )
    if area < 0:
        outline = outline[::-1]
    return mesh(
        label,
        [(x, y, z) for z in (z0, z1) for x, y in outline],
        [tuple(reversed(range(n))), tuple(range(n, 2 * n))]
        + [(i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n)],
        mt,
        bevel,
    )


def disk(label, x, y, r, z0, z1, mt, bev):
    return prism(
        label,
        [
            (x + r * math.cos(i * math.pi / 24), y + r * math.sin(i * math.pi / 24))
            for i in range(48)
        ],
        z0,
        z1,
        mt,
        bev,
    )


# Angles start along the right trunnion and turn downwards in screen coordinates.
# The paired bearing shoes follow the 24.02 pt swept radius, not the nominal shell.
def shoe(name, side, start, stop, ri, ro, low, high, mat, bevel):
    angles = [math.radians(start + (stop - start) * i / 48) for i in range(49)]

    def point(a, r):
        return (side * r * math.cos(a), -r * math.sin(a))

    outline = [point(a, ri) for a in angles] + [point(a, ro) for a in reversed(angles)]
    prism(name, outline, low, high, mat, bevel)


for side, suffix in [(-1, "L"), (1, "R")]:
    shoe("Receiver " + suffix, side, 4, 82, 24.57, 27.1, -13, -1.3, black, 0.27)
    shoe("Bearing shoe " + suffix, side, 10, 64, 24.75, 28.1, -7, 2.5, slate, 0.42)
    shoe(
        "Inner steel land " + suffix,
        side,
        11,
        63,
        24.77,
        25.55,
        2.39,
        2.77,
        edge,
        0.115,
    )
    shoe("Retaining lip " + suffix, side, 27, 62, 27.23, 27.82, 2.35, 2.65, edge, 0.085)
    # Flanged ear bridges the existing sidewall and the split saddle.
    outline = [
        (24.92, -4.1),
        (28.4, -4.1),
        (30.35, -6.8),
        (30.35, -12.4),
        (25.8, -19.7),
        (21.5, -20.6),
        (19.1, -18.35),
        (23.0, -12.7),
    ]
    prism(
        "Anchor " + suffix, [(x * side, y) for x, y in outline], -8, 2.85, slate, 0.48
    )
    x, y = side * 26.82, -9.6
    disk("Pivot counterbore " + suffix, x, y, 2.94, 2.71, 3.06, black, 0.115)
    disk("Thrust ring " + suffix, x, y, 2.56, 3.0, 3.38, bush, 0.11)
    disk("Pivot pin " + suffix, x, y, 1.88, 3.31, 3.84, edge, 0.16)
    slot = prism(
        "Pin slot " + suffix,
        [(-1.33, -0.26), (1.33, -0.26), (1.33, 0.26), (-1.33, 0.26)],
        3.82,
        3.865,
        black,
        0.018,
    )
    slot.location = (x, y, 0)
    slot.rotation_euler.z = side * 0.70
# A tapered base unites the shoes underneath the sphere and runs on the carrier.
prism(
    "Saddle  /  sole",
    [
        (-16, -23.1),
        (-12, -22.9),
        (0, -24.42),
        (12, -22.9),
        (16, -23.1),
        (14, -25.45),
        (-14, -25.45),
    ],
    -10.5,
    -3.9,
    slate,
    0.29,
)
prism(
    "Saddle  /  index edge",
    [(-10.85, -24.75), (10.85, -24.75), (10.3, -25.34), (-10.3, -25.34)],
    -4.2,
    -3.72,
    edge,
    0.07,
)

# Graduated light loss from the overhang and the cup. The type and metal
# colours remain untouched; the falloff is attached to the translating carrier.
m = b.materials["53 • Typeball / satin nickel"]
nt = m.node_tree
coords = nt.nodes.new("ShaderNodeTexCoord")
coords.object = root
coords.location = (-810, -790)
xyz = nt.nodes.new("ShaderNodeSeparateXYZ")
xyz.location = (-620, -790)
nt.links.new(coords.outputs["Object"], xyz.inputs[0])
mapping = nt.nodes.new("ShaderNodeMapRange")
mapping.location = (-450, -790)
for sock, v in zip(list(mapping.inputs)[1:5], [-24, 25, 0, 1]):
    sock.default_value = v
nt.links.new(xyz.outputs["Y"], mapping.inputs[0])
fall = nt.nodes.new("ShaderNodeValToRGB")
fall.location = (-220, -790)
fall.label = "Light under the carriage hood"
cr = fall.color_ramp
cr.interpolation = "EASE"
for j, (pos, val) in enumerate(
    [(0, 0.47), (1, 0.73), (0.26, 0.83), (0.56, 1), (0.79, 0.98)]
):
    el = cr.elements[j] if j < 2 else cr.elements.new(pos)
    el.position = pos
    el.color = (val, val, val, 1)
nt.links.new(mapping.outputs[0], fall.inputs[0])
mul = nt.nodes.new("ShaderNodeMixRGB")
mul.blend_type = "MULTIPLY"
mul.inputs[0].default_value = 1.0
mul.location = (75, -510)
base = nt.nodes["Principled BSDF"].inputs["Base Color"]
nt.links.new(base.links[0].from_socket, mul.inputs[1])
nt.links.new(fall.outputs[0], mul.inputs[2])
nt.links.new(mul.outputs[0], base)
s.frame_preview_start = 217
s.frame_preview_end = 366
s.use_preview_range = True
s.frame_set(217)
for tx in b.texts:
    if tx.name.startswith("START HERE"):
        tx.clear()
        tx.write(
            "象牙白 · 低位字球\n\n空格播放 217–366 帧的 5 秒预览，关闭预览范围可查看原有完整动作。\n字球直径缩至 92%，向内移动 5 pt、向下移动 1 pt。托架和轴承随滑座移动。\n正面机位、铭牌、按键、键盘坡度和上方候选栏沿用 Arc。\n"
        )
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(D / "Ivory.blend"), compress=True)

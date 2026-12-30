"""Build the optical carriage variant from Cradle/Ivory.blend (Blender 5.3)."""

import sys
from math import asin, atan, cos, pi, sin, sqrt, tan
from pathlib import Path

import bpy

HERE = Path(__file__).resolve().parent
OUT = HERE.parents[3] / "Previews" / "Magnifier"
DATA = bpy.data
scene = bpy.context.scene
args = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
sys.path.insert(0, str(HERE.parent))
from score import BEATS

assert scene.name == "Ivory  /  Low cradle"
scene.frame_set(102)
assert HERE == Path(bpy.data.filepath).parent
scene.name = "Ivory  /  Optical carriage"
assembly = DATA.collections.new("18  |  Magnifier • optical carriage")
scene.collection.children.link(assembly)
datum = DATA.objects["Gimbal  /  carrier datum"]
root = DATA.objects.new("LOUPE  /  Fixed to carrier", None)
assembly.objects.link(root)
root.parent = datum
root.empty_display_size = 2
root["Clear aperture (pt)"] = 27.6
root["Outside diameter (pt)"] = 33.6


# Follow the strike translation and the 0.089 rad nod without inheriting spin.
# Use the original local channels; this works with the compact-layout driver.
ball = DATA.objects["TYPEBALL  /  Rotate me"]
stage = DATA.objects.new("Loupe  /  Floating lens cradle", None)
assembly.objects.link(stage)
stage.parent = root
stage.empty_display_size = 1
rise = "(15.0*press + 22.3423*lift)"
travel = "(-22.3423*press + 5.1581*lift)"


def follow(obj, channel, axis, expression):
    driver = obj.driver_add(channel, axis).driver
    driver.type = "SCRIPTED"
    for label, idx in (("press", 1), ("lift", 2)):
        var = driver.variables.new()
        var.name = label
        var.type = "SINGLE_PROP"
        var.targets[0].id = ball
        var.targets[0].data_path = f"location[{idx}]"
    driver.expression = expression


follow(stage, "location", 1, rise)
follow(stage, "location", 2, travel)


def finish(name, color, metal, rough):
    mat = DATA.materials.new("Loupe • " + name)
    if not mat.node_tree:
        mat.use_nodes = True
    mat.diffuse_color = (*color, 1)
    inputs = mat.node_tree.nodes["Principled BSDF"].inputs
    inputs["Base Color"].default_value = mat.diffuse_color
    inputs["Metallic"].default_value = metal
    inputs["Roughness"].default_value = rough
    return mat


blue = finish("blued frame", (0.042, 0.068, 0.103), 0.78, 0.32)
nickel = finish("bright cut nickel", (0.53, 0.57, 0.60), 0.89, 0.23)
bronze = finish("champagne brass", (0.55, 0.29, 0.102), 0.83, 0.28)
black = finish("light trap", (0.009, 0.013, 0.016), 0.35, 0.44)


def part(name, vertices, faces, mat, bevel=0, smooth=False):
    geo = DATA.meshes.new(name)
    geo.from_pydata(vertices, [], faces)
    geo.update()
    obj = DATA.objects.new("Loupe  /  " + name, geo)
    assembly.objects.link(obj)
    obj.parent = stage
    geo.materials.append(mat)
    if smooth:
        geo.polygons.foreach_set("use_smooth", [True] * len(geo.polygons))
    if bevel:
        mod = obj.modifiers.new("Milled edge", "BEVEL")
        mod.width = bevel
        mod.segments = 4
        mod.harden_normals = True
        mod.limit_method = "ANGLE"
        mod.angle_limit = 0.43
        obj.modifiers.new("Machined normals", "WEIGHTED_NORMAL")
    return obj


def lathe(name, profile, mat, x=0, y=0, bevel=0, steps=192):
    """Closed radial section, bottom outwards then up the outer wall."""
    verts, faces, rings = [], [], []
    for radius, z in profile:
        count = steps if radius else 1
        rings.append([len(verts) + j for j in range(count)])
        verts.extend(
            (
                x + radius * cos(2 * pi * j / steps),
                y + radius * sin(2 * pi * j / steps),
                z,
            )
            for j in range(count)
        )
    for a, b in zip(rings, rings[1:] + rings[:1]):
        if len(a) == len(b) == 1:
            continue
        for j in range(steps):
            if len(a) == 1:
                faces.append((a[0], b[j], b[j - 1]))
            elif len(b) == 1:
                faces.append((a[j - 1], a[j], b[0]))
            else:
                faces.append((a[j - 1], a[j], b[j], b[j - 1]))
    return part(name, verts, faces, mat, bevel, smooth=True)


def prism(name, outline, low, high, mat, bevel):
    n = len(outline)
    if (
        sum(
            x * outline[(i + 1) % n][1] - y * outline[(i + 1) % n][0]
            for i, (x, y) in enumerate(outline)
        )
        < 0
    ):
        outline = outline[::-1]
    verts = [(x, y, z) for z in (low, high) for x, y in outline]
    faces = [tuple(reversed(range(n))), tuple(range(n, 2 * n))]
    faces += [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
    return part(name, verts, faces, mat, bevel)


# The standoffs sit on the existing split saddle. No part is parented
# to the spindle, so indexing, rotation and strike do not spin the glass.
for side, suffix in [(-1, "L"), (1, "R")]:
    x, y = side * 26.82, -9.60

    def turned(label, section, mat, bevel, suffix=suffix, x=x, y=y):
        return lathe(label + " " + suffix, section, mat, x, y, bevel, 80)

    post = turned(
        "Standoff",
        [
            (0, 3.70),
            (2.06, 3.70),
            (2.06, 6.4),
            (1.65, 6.7),
            (1.65, 38.9),
            (2.28, 39.5),
            (2.28, 41.1),
            (0, 41.1),
        ],
        blue,
        0.11,
    )
    # Tilt the two telescopic standoffs about the original lower trunnions.
    post.parent = root
    for vertex in post.data.vertices:
        vertex.co.x -= x
        vertex.co.y -= y
        vertex.co.z -= 3.70
    post.location = (x, y, 3.70)
    follow(post, "rotation_euler", 0, f"-atan2({rise}, 37.4 + {travel})")
    follow(post, "scale", 2, f"sqrt({rise}**2 + (37.4 + {travel})**2)/37.4")
    turned("Bearer", [(0, 40.7), (2.92, 40.7), (2.92, 44.25), (0, 44.25)], blue, 0.23)
    shape = [
        (14.1, -4.4),
        (15.2, -2.55),
        (17.55, -3.5),
        (23.9, -7.05),
        (27, -7.42),
        (27, -11.6),
        (23.6, -10.37),
        (17.3, -7.81),
        (14, -7.5),
    ]
    prism(
        "Bridge " + suffix,
        [(side * x0, y0) for x0, y0 in shape],
        41.1,
        44.0,
        blue,
        0.34,
    )
    turned("Bush", [(0, 44.19), (2.39, 44.19), (2.39, 44.67), (0, 44.67)], bronze, 0.11)
    turned("Seat", [(0, 44.64), (1.78, 44.64), (1.78, 44.75), (0, 44.75)], black, 0.05)
    turned(
        "Screw",
        [(0, 44.70), (1.58, 44.70), (1.58, 45.03), (1.39, 45.21), (0, 45.21)],
        nickel,
        0.07,
    )
    slot = prism(
        "Screw slot " + suffix,
        [(-1.22, -0.19), (1.22, -0.19), (1.22, 0.19), (-1.22, 0.19)],
        45.20,
        45.23,
        black,
        0.012,
    )
    slot.location.xy = (x, y)
    slot.rotation_euler.z = side * 0.62

lathe(
    "Lens barrel",
    [
        (14.4, 40.1),
        (15.98, 40.1),
        (16.8, 40.95),
        (16.8, 46.9),
        (16.52, 47.41),
        (16.15, 47.61),
        (14.4, 47.61),
    ],
    blue,
    bevel=0.16,
)
lathe(
    "Outer bright cut",
    [(16.46, 47.29), (16.77, 46.94), (16.72, 47.32), (16.39, 47.63), (16.17, 47.65)],
    nickel,
    bevel=0.04,
)
lathe(
    "Front locking ring",
    [
        (14.33, 46.95),
        (15.52, 46.95),
        (15.52, 47.61),
        (15.25, 47.88),
        (14.52, 47.88),
        (14.33, 47.60),
    ],
    bronze,
    bevel=0.07,
)
lathe(
    "Inner baffle",
    [(13.80, 46.9), (14.40, 46.9), (14.4, 47.73), (13.80, 47.42)],
    black,
    bevel=0.035,
)
for direction in (-1, 1):
    notch = prism(
        "Spanner slot",
        [(14.55, -0.24), (15.20, -0.24), (15.20, 0.24), (14.55, 0.24)],
        47.87,
        47.90,
        black,
        0.012,
    )
    notch.rotation_euler.z = direction * pi / 2

# Design a closed asphere for the project's orthographic camera. Trace rays
# from +Z through a spherical front, then solve the back slope by Snell's
# law to meet the actual type faces. Coordinates are in the carriage frame.
IOR, FRONT, RADIUS = 1.62, 49.0, 60.0
DIE_Z, BACK, MAG = 26.45, 41.35, 2.20
root["Nominal central magnification"] = MAG
root["Glass index"] = IOR


def optical_section():
    rear, front = [], []
    z, last_r = BACK, 0.0
    for i in range(181):
        r = 14.55 * i / 180
        front_z = FRONT - RADIUS + sqrt(RADIUS * RADIUS - r * r)
        front.append((r, front_z))
        incidence = asin(r / RADIUS)
        inside = incidence - asin(sin(incidence) / IOR)
        estimate = z
        for _ in range(5):
            r2 = r - (front_z - estimate) * tan(inside)
            target = r / MAG * (1 + 0.056 * (r / 14.55) ** 4)
            exit_angle = atan((r2 - target) / (estimate - DIE_Z))
            slope = (sin(exit_angle) - IOR * sin(inside)) / (
                IOR * cos(inside) - cos(exit_angle)
            )
            estimate = z + slope * (r2 - last_r)
        z, last_r = estimate, r2
        rear.append((r2, z))
    print("Rear edge", rear[-1], "Front edge", front[-1])
    return rear + front[::-1]


glass = finish("coated optical glass", (0.91, 0.965, 1.0), 0, 0)
nt = glass.node_tree
nt.nodes.clear()


def node(kind, x, y):
    n = nt.nodes.new("ShaderNode" + kind)
    n.location = (x, y)
    return n


trans = node("BsdfRefraction", -580, 140)
trans.inputs["IOR"].default_value = IOR
trans.inputs["Roughness"].default_value = 0
spec = node("BsdfAnisotropic", -580, -60)
spec.inputs["Color"].default_value = (0.78, 0.90, 1.0, 1)
spec.inputs["Roughness"].default_value = 0.085
mix = node("MixShader", -315, 130)
mix.inputs[0].default_value = 0.006
nt.links.new(trans.outputs[0], mix.inputs[1])
nt.links.new(spec.outputs[0], mix.inputs[2])
lp = node("LightPath", -350, -145)
clear = node("BsdfTransparent", -110, -215)
shadow = node("MixShader", 120, 115)
nt.links.new(lp.outputs["Is Shadow Ray"], shadow.inputs[0])
nt.links.new(clear.outputs[0], shadow.inputs[2])
nt.links.new(shadow.outputs[0], node("OutputMaterial", 375, 115).inputs["Surface"])
optic = lathe("Asphere • real refraction", optical_section(), glass, steps=224)
optic.visible_shadow = False
# Only the outermost lens area returns a distinct softbox glint. The coating
# keeps the central reading zone dark enough to see the carbon ink.
geo = node("NewGeometry", -1550, 250)
dot = node("VectorMath", -1340, 235)
dot.operation = "DOT_PRODUCT"
dot.inputs[1].default_value = (-0.164, 0.139, 0.97665)
nt.links.new(geo.outputs["Normal"], dot.inputs[0])
glint = node("MapRange", -1130, 235)
glint.interpolation_type = "SMOOTHERSTEP"
glint.label = "Reflection of upper-left softbox"
nt.links.new(dot.outputs["Value"], glint.inputs[0])
for sock, v in zip(list(glint.inputs)[1:5], (0.9905, 0.999, 0, 0.78)):
    sock.default_value = v
softbox = node("Emission", -520, 425)
softbox.inputs[0].default_value = (0.86, 0.94, 1, 1)
top = node("Math", -780, 350)
top.operation = "MULTIPLY"
nt.links.new(lp.outputs["Is Camera Ray"], top.inputs[0])
separate = node("SeparateXYZ", -1340, 535)
nt.links.new(geo.outputs["Normal"], separate.inputs[0])
arc = node("ValToRGB", -1120, 560)
arc.label = "Curved edge reflection"
arc.color_ramp.interpolation = "EASE"
for i, (v, intensity) in enumerate(((0.972, 0), (0.9775, 1), (0.98, 0))):
    el = arc.color_ramp.elements[i] if i < 2 else arc.color_ramp.elements.new(v)
    el.position = v
    el.color = (intensity, intensity, intensity, 1)
nt.links.new(separate.outputs["Z"], arc.inputs[0])
mask = node("Math", -805, 570)
mask.operation = "MULTIPLY"
nt.links.new(arc.outputs[0], mask.inputs[0])
nt.links.new(glint.outputs[0], mask.inputs[1])
nt.links.new(mask.outputs[0], top.inputs[1])
nt.links.new(top.outputs[0], softbox.inputs[1])
blend = node("AddShader", -290, 420)
nt.links.new(mix.outputs[0], blend.inputs[0])
nt.links.new(softbox.outputs[0], blend.inputs[1])
nt.links.new(blend.outputs[0], shadow.inputs[1])
optic.display_type = "BOUNDS"
# Keep the last impression legible through a pause. Re-use the source timing
# and the original ink shader. No dependency on a frame-change handler.

for material in DATA.materials:
    if not material.name.startswith("Ink transfer • "):
        continue
    glyph = material.name.split(" • ")[-1][0]
    tree = material.node_tree
    tree.animation_data_clear()
    strength = tree.nodes["Mix Shader"].inputs[0]

    def set_ink(frame, value, strength=strength):
        strength.default_value = value
        strength.keyframe_insert(data_path="default_value", frame=frame)

    set_ink(1, 0)
    last = ""
    for f, key, letter in BEATS:
        if not letter and key not in ("Delete", "Return", "123"):
            continue
        current = letter.upper()
        if current != last:
            if last == glyph:
                set_ink(f - 6, 1)
                set_ink(f - 3, 0)
            if current == glyph:
                set_ink(f - 1, 0)
                set_ink(f, 1)
        last = current


# Local wash on the real nickel backing. Coordinates follow the moving optical
# axis. Keep the animated carbon-ink material on the raised type untouched.
plate = DATA.materials["53 • Typeball / satin nickel"]
nt = plate.node_tree
coord = node("TexCoord", -1040, -1140)
coord.object = stage
xy = node("VectorMath", -810, -1140)
xy.operation = "MULTIPLY"
xy.inputs[1].default_value = (1, 1, 0)
nt.links.new(coord.outputs["Object"], xy.inputs[0])
distance = node("VectorMath", -605, -1140)
distance.operation = "LENGTH"
nt.links.new(xy.outputs[0], distance.inputs[0])
power = node("MapRange", -385, -1140)
power.label = "Warm pool under the loupe"
power.interpolation_type = "SMOOTHERSTEP"
for input_, v in zip(list(power.inputs)[1:5], (1.8, 8.5, 0.385, 0)):
    input_.default_value = v
nt.links.new(distance.outputs["Value"], power.inputs[0])
surface = nt.nodes["Principled BSDF"]
surface.inputs["Emission Color"].default_value = (1.0, 0.829, 0.607, 1)
nt.links.new(power.outputs[0], surface.inputs["Emission Strength"])
r = scene.render
r.use_sequencer = False
r.use_compositing = False
r.use_border = False
r.resolution_percentage = 100
r.image_settings.file_format = "PNG"
r.image_settings.color_mode = "RGB"
scene.cycles.max_bounces = 9
scene.cycles.transmission_bounces = 8
scene.cycles.use_denoising = True
scene.cycles.samples = 64
scene.cycles.adaptive_threshold = 0.016
scene.cycles.sample_clamp_indirect = 5
view = DATA.cameras.new("Optical study")
view.type = "ORTHO"
macro = DATA.objects.new("09 • Magnifier", view)
assembly.objects.link(macro)
macro.parent = root
macro.location = (0, 1.7, 770)
macro.hide_set(True)
scene.camera = macro
view.ortho_scale = 105
r.resolution_x, r.resolution_y = 1890, 1134
scene.use_preview_range = False
r.filepath = "//Loupe-"


macro["Output"] = "1890 × 1134 • Follow carriage"
macro["Focus"] = "W 99–103 / O 110–114 / T 231–235 / A 288–292"
scene["Magnifier"] = "2.20× | 33.6 pt retainer, 27.6 pt clear aperture"
scene["Motion"] = (
    "Original spindle and escapement. Loupe tracks stroke and follows carriage."
)
for screen in DATA.screens:
    for area in screen.areas:
        if area.type == "VIEW_3D":
            space = area.spaces.active
            space.camera = macro
            space.region_3d.view_perspective = "CAMERA"
            space.region_3d.view_camera_zoom = 8
            space.region_3d.view_camera_offset = (0, 0)
            space.overlay.show_overlays = False

for text in DATA.texts:
    if text.name.startswith("START HERE"):
        text.clear()
        text.write("""象牙白键盘 · 随动放大镜
默认是第 102 帧的 W 特写。按 F12 或切到 Cycles 渲染视图看真实折射。
实体模式隐藏玻璃面，便于编辑镜片下的凸字。Rendering 工作区内可查看打包的静帧。

09 • Magnifier 相机随滑座移动，1890 × 1134。
01 • Keyboard 相机查看整盘，1560 × 1296。
W 击打 99，回弹 102。O 113，T 234，A 291。按空格可播放原动画。

18  |  Magnifier • optical carriage 集合内有镜筒、非球面镜片、两侧支架和跟随相机。
移动 LOUPE  /  Fixed to carrier 可调整总成。子件通过驱动器补偿击打位移。
镜片折射率 1.62，中心倍率约 2.2 倍。亮斑跟随镜架，仅作用于字球镍底。
""")
bpy.ops.object.select_all(action="DESELECT")
root.select_set(True)
bpy.context.view_layer.objects.active = root
bpy.context.view_layer.update()


def render(name, frame, camera, width, height, samples=64):
    scene.camera = camera
    scene.frame_set(frame)
    r.resolution_x, r.resolution_y = width, height
    scene.cycles.samples = samples
    r.filepath = str(OUT / (name + ".png"))
    bpy.ops.render.render(write_still=True)


if "--render" in args:
    OUT.mkdir(exist_ok=True, parents=True)
    prefs = bpy.context.preferences.addons["cycles"].preferences
    if sys.platform == "darwin":
        prefs.compute_device_type = "METAL"
        prefs.refresh_devices()
        if any(device.type == "METAL" for device in prefs.devices):
            for device in prefs.devices:
                device.use = device.type == "METAL"
            scene.cycles.device = "GPU"
    r.use_persistent_data = True
    render("Typeball-W", 102, macro, 1890, 1134, 96)
    render("Keyboard", 102, DATA.objects["01 • Keyboard"], 1560, 1296, 48)
    render("Typeball-Strike", 99, macro, 1470, 882)
    render("Typeball-O", 113, macro, 1470, 882)
    render("Typeball-A", 291, macro, 1470, 882)
    render("Typeball-T", 234, macro, 1470, 882)
    # Same lens-free angle and lighting. Revert the local wash on the nickel.
    for obj in assembly.objects:
        if obj.type == "MESH":
            obj.hide_render = True
    surface.inputs["Emission Color"].default_value = (0, 0, 0, 1)
    render("Original-W", 102, macro, 1890, 1134)
    surface.inputs["Emission Color"].default_value = (1.0, 0.829, 0.607, 1)
    for obj in assembly.objects:
        obj.hide_render = False
    scene.frame_set(102)
    scene.cycles.device = "CPU"
    r.use_persistent_data = False
    r.filepath = "//Loupe-"
    image = DATA.images.load(str(OUT / "Typeball-W.png"))
    image.name = "Loupe • Cycles preview (W)"
    image.pack()
    for area in DATA.screens["Rendering"].areas:
        if area.type == "IMAGE_EDITOR":
            area.spaces.active.image = image

bpy.ops.wm.save_as_mainfile(filepath=str(HERE / "Ivory-Magnifier.blend"), compress=True)

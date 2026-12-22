"""Apply the ivory redesign to the authored meshes in Keyboard.blend. Blender 5.3."""

import math
import sys
from itertools import pairwise
from pathlib import Path

import bmesh
import bpy
from mathutils import Quaternion, Vector

D = Path(__file__).resolve().parent
sys.path.insert(0, str(D))
from score import BEATS, END, FPS, LEFT, STEP, WORDS, advance, stroke

out = Path(sys.argv[-1])
bd = bpy.data
s = bd.scenes["01 • Ivory"]
bpy.context.window.scene = s
for sc in list(bd.scenes):
    if sc != s:
        bd.scenes.remove(sc)
s.name = "Ivory  /  Typeball"


def group(i):
    return next(c for c in s.collection.children if c.name.startswith(f"{i:02d}  |"))


def kill(o):
    bd.objects.remove(o, do_unlink=True)


def material(name):
    return next(m for m in bd.materials if m.name.startswith(name))


def add(c, name, data=None, pos=(0, 0, 0), parent=None, mt=None):
    o = bd.objects.new(name, data)
    c.objects.link(o)
    o.location = pos
    o.parent = parent
    if mt:
        data.materials.append(mt)
    if not data:
        o.empty_display_size = 1.2
    return o


def anim(o, path, v, f):
    setattr(o, path, v)
    o.keyframe_insert(data_path=path, frame=f)


def show(o, start, end=END + 1):
    for t, v in [(1, start > 1), (start, False), (end, True)]:
        for key in ["hide_render", "hide_viewport"]:
            anim(o, key, v, t)


def rounded(w, h, r):
    return [
        (a * (w * 0.5 - r) + r * math.cos(t), b * (h * 0.5 - r) + r * math.sin(t))
        for j, (a, b) in enumerate([(1, 1), (-1, 1), (-1, -1), (1, -1)])
        for t in [(j + i / 10) * math.pi / 2 for i in range(11)]
    ]


def shape(c, name, xy, p, depth, mt, bevel=0, parent=None):
    n = len(xy)
    d = bd.meshes.new(name)
    d.from_pydata(
        [(x, y, z) for z in [-depth / 2, depth / 2] for x, y in xy],
        [],
        [tuple(reversed(range(n))), tuple(range(n, 2 * n))]
        + [(j, (j + 1) % n, (j + 1) % n + n, j + n) for j in range(n)],
    )
    ob = add(c, name, d, p, parent, mt)
    if bevel:
        bevelled(ob, bevel)
    return ob


def box(c, name, p, w, h, z, r, m, b=0, parent=None):
    return shape(c, name, rounded(w, h, r), p, z, m, b, parent)


def bevelled(o, b):
    mod = o.modifiers.new("Soft tool radius", "BEVEL")
    mod.width = b
    mod.segments = 6
    mod.harden_normals = True
    o.modifiers.new("Face highlights", "WEIGHTED_NORMAL").keep_sharp = True


def font(c, n, st, p, size, m, font="Arial Regular", parent=None):
    d = bd.curves.new(n, "FONT")
    d.body = st
    d.font = bd.fonts[font]
    d.size = size
    d.align_x = "CENTER"
    d.align_y = "CENTER"
    d.resolution_u = 12
    return add(c, n, d, p, parent, m)


def flat(n, col):
    m = bd.materials.new(n)
    m.diffuse_color = (*col, 1)
    if not m.node_tree:
        m.use_nodes = True
    nt = m.node_tree
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs[0].default_value = (*col, 1)
    nt.links.new(em.outputs[0], nt.nodes["Material Output"].inputs[0])
    m.cycles.emission_sampling = "NONE"
    return m


def tune(name, grain, rough, coat):
    m = material(name)
    nodes = m.node_tree.nodes
    bs = nodes["Principled BSDF"]
    bs.inputs["Roughness"].default_value = rough
    bs.inputs["Coat Weight"].default_value = coat
    for n in nodes:
        if n.type == "BUMP":
            n.inputs["Strength"].default_value *= grain
        if n.type == "AMBIENT_OCCLUSION":
            n.samples = min(n.samples, 4)
    return m


for i in [3, 14, 15]:
    for o in list(group(i).objects):
        kill(o)
kill(bd.objects["Enamel nameplate"])
body = group(2)
body.name = "02  |  Cast ivory enamel"
for o in list(body.objects):
    if o.name.startswith(
        ("One piece", "Paper seat", "Front of escapement", "Front return", "Side of housing")
    ):
        kill(o)
    elif o.name.startswith(("Switch mounting", "Black felt")):
        o.location.y += 10
    elif o.name.startswith("Bed lining"):
        o.location.y += 32
    elif o.name.startswith("Lower shadow"):
        o.location.y += 11.2
    elif o.name.startswith("Lower casting"):
        o.location.y += 9
        o.scale.y = 0.73
snow = tune("40 • Sandstone shell", 0.44, 0.385, 0.18)
tune("40 • Sandstone shell /", 0.45, 0.45, 0.12)
ivory = tune("41 •", 0.48, 0.56, 0.028)
navy = tune("42 •", 0.57, 0.49, 0.064)
red = tune("43 •", 0.54, 0.46, 0.085)
red.node_tree.nodes["Principled BSDF"].inputs["Specular IOR Level"].default_value = 0.29
for e in next(n for n in red.node_tree.nodes if n.type == "VALTORGB").color_ramp.elements:
    e.color = (e.color[0] * 0.83, e.color[1] * 0.78, e.color[2] * 0.64, 1)
blue = material("44 •")
white = material("45 •")
wall = material("46 •")
steel = material("17 |")
bright = material("18 |")
slate = material("16 |")
hair = material("39 •")
warm = material("48 •")
warm.node_tree.nodes["Principled BSDF"].inputs[0].default_value = (0.077, 0.061, 0.045, 1)
face = next(o for o in group(6).objects if o.name.startswith("Scale  /  brushed"))
face.material_slots[0].material = flat("Scale • blued steel", (0.043, 0.056, 0.074))
for n in ["17 |", "18 |"]:
    m = material(n)
    bs = m.node_tree.nodes["Principled BSDF"]
    bs.inputs["Roughness"].default_value = 0.385
for n, r in [("53 •", 0.345), ("02a •", 0.396), ("02b •", 0.325)]:
    m = material(n)
    bs = m.node_tree.nodes["Principled BSDF"]
    bs.inputs["Roughness"].default_value = r
    bs.inputs["Metallic"].default_value = 0.86
# Moving the top casting and its full mechanism by 30pt keeps all key centres fixed.
control = add(group(16), "LAYOUT  /  Compact toggle")
control["Compact"] = False
control["Instructions"] = "Toggle Compact in Custom Properties to hide suggestions. 324 pt / 294 pt."


def driven(ob, prop, formula, index=-1):
    d = ob.driver_add(prop, index).driver
    v = d.variables.new()
    v.name = "compact"
    v.type = "SINGLE_PROP"
    v.targets[0].id = control
    v.targets[0].data_path = '["Compact"]'
    d.expression = formula


def slide(o):
    driven(o, "location", str(o.location.y) + " - 30*compact", 1)


shell = box(body, "Monocoque • sliding top", (195, -160.5, -3), 390, 321, 6, 17, snow)
for y, w, h, r in [(-35.5, 368, 58, 9.6), (-201.1, 372.7, 203.4, 8.8)]:
    cutter = box(body, "Die", (195, y, -4), w, h, 70, r, slate)
    bpy.context.view_layer.objects.active = shell
    mod = shell.modifiers.new("Opening", "BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.solver = "EXACT"
    mod.object = cutter
    bpy.ops.object.modifier_apply(modifier=mod.name)
    kill(cutter)
shell.shape_key_add(name="Full")
short = shell.shape_key_add(name="Compact")
for p in short.data:
    if p.co.y > 160.5 - 68:
        p.co.y -= 30
driven(short, "value", "compact")
bevelled(shell, 1.58)
for o in group(16).objects:
    if o != control:
        o.location.y += 32
        slide(o)
for o in body.objects:
    if o.name.startswith("Bed lining"):
        slide(o)
# Pin the untouched nickel rail to the new datum. Replace the 80-column print with 36 divisions.
for o in list(group(6).objects):
    if o.name.startswith(("Graduation", "Mark  /")):
        kill(o)
ticks = group(6)
root = add(ticks, "Half pitch stops", pos=(195, -13.5, -32))
slide(root)
for i in range(37):
    h = [6, 2.25, 3.65, 2.25][i % 4]
    box(
        ticks,
        f"Tick  {i:02d}",
        ((i - 18) * STEP / 2, -3.95 + h / 2, 0),
        0.62 if i % 4 == 0 else 0.38,
        h,
        0.11,
        0.11,
        material("20 |"),
        parent=root,
    )
# Three quiet, equally spaced stations, with stable baselines during word replacement.
bar = group(14)
bar.name = "14  |  Suggestions • optional"
box(bar, "Recessed strip", (195, -82, 0.03), 365, 27, 0.21, 6, hair, 0.08)
box(bar, "Matte inlay", (195, -82, 0.17), 364.1, 26.15, 0.21, 5.6, material("37 •"), 0.08)
for x in [51, 154, 257]:
    box(bar, "Etched separator", (x, -82, 0.31), 0.53, 14, 0.12, 0.24, hair)
for i in range(4):
    x, y = 31 + (i % 2 - 0.5) * 8.3, -82 + (i // 2 - 0.5) * 8.3
    box(bar, "Menu stud", (x, y, 0.43), 6.2, 6.2, 0.34, 1.38, blue, 0.13)
    box(bar, "Menu inset", (x, y, 0.65), 3.78, 3.78, 0.14, 0.66, material("37 •"), 0.06)
# Retract all three stations together for compact mode.
words = list(WORDS)
for j, f in enumerate(words):
    for i, w in enumerate(WORDS[f]):
        o = font(bar, "Suggestion | " + w, w, (102.5 + i * 103, -82, 0.48), 17.5, blue)
        show(o, f, words[j + 1] if j + 1 < len(words) else END + 1)
bar_root = add(bar, "Retract suggestion plate")
for o in bar.objects:
    if o != bar_root:
        o.parent = bar_root
driven(bar_root, "location", "-200*compact", 2)
plate = group(3)
plate.name = "03  |  Inlaid maker’s plate"
for z, w, h, mt in [(0.09, 73, 13.45, wall), (0.36, 72, 12.76, bright), (0.67, 70.85, 11.57, slate)]:
    box(plate, "Nameplate", (195, -311.9, z), w, h, 0.45, 1.33, mt, 0.14)
mark = font(plate, "Raised type", "TYPEBALL", (195, -311.85, 0.95), 9.4, white, "Arial Bold")
mark.data.space_character = 1.27
mark.data.extrude = 0.08
for x in [164.2, 225.8]:
    box(plate, "Rivet", (x, -311.9, 0.97), 1.51, 1.51, 0.36, 0.75, bright, 0.15)
# Reproject ordinary-width type onto each original concave key. Skirts stay stationary.
keys = {o.name.split("  /  ")[1].split(".")[0]: o for o in s.objects if "width_pt" in o}
letters = "QWERTYUIOPASDFGHJKLZXCVBNM"
symbols = dict(zip(letters, "1234567890" + "-/:;()$&@" + ",.?!+*#"))
symbols.update({"C": "!", "V": "?"})
assert len(keys) == 32 and symbols["C"] == "!"


def face_text(c, stem, txt, w, small=False):
    ob = font(c, "Inlay  /  " + txt, txt, (0, 0, 0), 1, white if small else blue, "Arial Regular", stem)
    bpy.context.view_layer.update()
    me = bd.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    kill(ob)
    me.materials.clear()
    me.materials.append(white if small else blue)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.0001)
    x = [v.co.x for v in bm.verts]
    scale = min((w - 12.8) / (max(x) - min(x)), (12.2 if small else 13.1) / 0.716)
    for v in bm.verts:
        v.co.x = (v.co.x - (max(x) + min(x)) / 2) * scale
        v.co.y = (v.co.y - 0.008) * scale + 0.17
    bmesh.ops.subdivide_edges(
        bm, edges=[e for e in bm.edges if e.calc_length() > 1.9], cuts=5, use_grid_fill=True
    )
    for v in bm.verts:
        v.co.z = 12.47 + 1.1 * (2 * v.co.x / (w - 11.6)) ** 2 + 0.79 * (2 * v.co.y / 32.3) ** 2
    bm.to_mesh(me)
    bm.free()
    me.update()
    return add(c, "Inlay  /  " + txt, me, parent=stem)


for k, o in keys.items():
    o.location.y += 10
    o["center_y_pt"] -= 10
    c = o.users_collection[0]
    stem = add(c, "Stroke  /  " + k, parent=o)
    cap = next(v for v in o.children if v.name.startswith("Keycap"))
    for v in list(o.children):
        if v == stem or v.name.startswith("Socket"):
            continue
        if v.name.startswith("Inlay") and k in letters:
            kill(v)
            continue
        v.parent = stem
        if v.name.startswith("Touch bar"):
            v.scale.z = 1.19
    if k in letters:
        for slot, mt in zip(cap.material_slots, [ivory, wall]):
            slot.link = "OBJECT"
            slot.material = mt
        legend = face_text(c, stem, k, o["width_pt"])
    elif k == "123":
        legend = next(v for v in stem.children if v.name.startswith("Inlay"))
    if k in letters or k == "123":
        page = face_text(c, stem, symbols.get(k, "ABC"), o["width_pt"], k == "123")
        show(page, 322, 350)
        show(legend, 1, 322)
        for prop in ("hide_render", "hide_viewport"):
            anim(legend, prop, False, 350)
    if k == "Shift":
        led = flat("Latch • amber", (2.1, 0.38, 0.06))
        box(c, "Latch socket", (-14.5, 11, 13.68), 3.2, 3.2, 0.84, 1.6, slate, 0.28, stem)
        lamp = box(c, "Latch engaged", (-14.5, 11, 14.15), 2.34, 2.34, 0.22, 1.17, led, 0.1, stem)
        for t, on in [(1, 0), (14, 1), (24, 0), (221, 1), (232, 0)]:
            for prop in ("hide_render", "hide_viewport"):
                anim(lamp, prop, not on, t)
    beats = [f for f, key, _ in BEATS if key == k]
    if not beats:
        continue
    slot = cap.material_slots[0]
    mt = slot.material.copy()
    slot.link = "OBJECT"
    slot.material = mt
    mt.name = "Depth  /  " + k
    nt = mt.node_tree
    base = nt.nodes["Principled BSDF"].inputs[0]
    oc = nt.nodes.new("ShaderNodeMixRGB")
    oc.blend_type = "MULTIPLY"
    oc.inputs[2].default_value = (0.57, 0.55, 0.53, 1)
    nt.links.new(base.links[0].from_socket, oc.inputs[1])
    nt.links.new(oc.outputs[0], base)
    for f in beats:
        for dt, v in stroke(k, f):
            depth = 7.15 if k == "Space" else 8.68 if k == "Return" else 8.25
            anim(stem, "location", (0, -v * (1.28 if k == "Return" else 0.99), -depth * v), f + dt)
            anim(
                stem,
                "rotation_euler",
                (
                    math.radians(1.9 if k == "Space" else 3.1) * v,
                    math.radians(0.55 if k == "Return" else 0) * v,
                    0,
                ),
                f + dt,
            )
            anim(oc.inputs[0], "default_value", max(v, 0) ** 1.25, f + dt)
# Paper, the two typed lines and the narrow insertion hairline share the carriage's X coordinates.
paper = group(15)
paper.name = "15  |  Cotton paper • platen feed"
back = flat("Field  /  midnight", (0.013, 0.022, 0.031))
cream = flat("Bond  /  natural", (1.45, 1.3, 1.04))
nt = cream.node_tree
co = nt.nodes.new("ShaderNodeTexCoord")
noise = nt.nodes.new("ShaderNodeTexNoise")
noise.inputs["Scale"].default_value = 2.12
noise.inputs["Detail"].default_value = 3
nt.links.new(co.outputs["Object"], noise.inputs[0])
tone = nt.nodes.new("ShaderNodeValToRGB")
for e, v in zip(tone.color_ramp.elements, [(1.18, 1.04, 0.82, 1), (1.75, 1.61, 1.32, 1)]):
    e.color = v
nt.links.new(noise.outputs["Fac"], tone.inputs[0])
nt.links.new(tone.outputs[0], nt.nodes["Emission"].inputs[0])
carbon = flat("Carbon ink", (0.009, 0.016, 0.029))
rule = flat("Blue pencil", (0.77, 0.78, 0.70))
rose = flat("Red margin", (1, 0.46, 0.3))
caret = flat("Caret", (0.81, 0.046, 0.013))


def isolate(o):
    o.visible_shadow = o.visible_diffuse = o.visible_glossy = o.visible_transmission = False
    return o


def plane(n, x, y, z, w, h, mt, parent=None):
    d = bd.meshes.new(n)
    d.from_pydata(
        [(-w / 2, -h / 2, 0), (w / 2, -h / 2, 0), (w / 2, h / 2, 0), (-w / 2, h / 2, 0)], [], [(0, 1, 2, 3)]
    )
    return isolate(add(paper, n, d, (x, y, z), parent, mt))


plane("Mat", 195, -100, -175, 700, 830, back)
feed = add(paper, "Line advance")
plane("Page", 195, 82, -154, 364, 285, cream, feed)
for i in range(6):
    plane("Writing rule", 195, 16 + 37 * (i - 1), -152, 364, 0.43, rule, feed)
for x, w in [(47, 0.74), (49, 0.29)]:
    plane("Margin", x, 84, -151, w, 244, rose, feed)
# Hairline can pass under the shell but never crosses the typing aperture.
for i in range(14):
    v = 1 - i / 14
    z = flat(f"Paper lip {i:02d}", (1.49 - 0.47 * v * v, 1.35 - 0.44 * v * v, 1.1 - 0.4 * v * v))
    shade = plane("Edge shadow", 195, 0.25 + 0.5 * i, -148, 364, 0.51, z)
    slide(shade)
cursor = plane("Insertion", LEFT - 7, 34, -142, 1.36, 22, caret)


def smooth(t):
    t = min(1, max(0, t))
    return t * t * (3 - 2 * t)


def curve(t, points):
    if t < points[0][0]:
        return points[0][1]
    for (a, x), (b, y) in pairwise(points):
        if t <= b:
            return x + (y - x) * smooth((t - a) / (b - a))
    return points[-1][1]


roll = bd.objects["PLATEN  |  Rotate X"]
for t, v in [(1, 0), (194, 0), (196, 3.8), (199, 20), (202, 35.3), (203, 37.9), (205, 36.88), (207, 37)]:
    anim(feed, "location", (0, v, 0), t)
    anim(roll, "rotation_euler", (-v / 18.64, 0, 0), t)
col = 0
for f, k, ch in BEATS:
    if ch:
        txt = font(
            paper,
            f"Strike {f:03d}  /  {ch}",
            ch,
            (LEFT + STEP * col, 34 - (37 if f > 193 else 0), -145),
            31.4,
            carbon,
            "Courier New Bold",
            feed,
        )
        isolate(txt)
        show(txt, f, 161 if ch == "x" else END + 1)
    col = advance(k, ch, col)
    s.timeline_markers.new(f"{f:03d}  " + (ch or k), frame=f)
# Roller axis is local X. The rotating element's coordinates are authored in carrier space.
ball = bd.objects["TYPEBALL  /  Rotate me"]
car = ball.parent
unit = car.parent.scale.x
ball.scale *= 1.095
car.constraints[0].min_x = -5.78
car.constraints[0].max_x = 5.78
dies = {o["Character"]: o for o in ball.children if "Character" in o}
tip = shape(
    group(7),
    "Index  /  vermilion",
    [(-2.43, -2.05), (2.43, -2.05), (0, 3.18)],
    (LEFT, -16, 4),
    0.76,
    flat("Pointer • red enamel", (1.12, 0.065, 0.017)),
    0.18,
)
# Use a separate parent so the X animation and compact-height driver never compete.
rail = add(group(7), "Index frame")
tip.parent = rail
slide(rail)
# Plate behind each type character is nickel until the contact frame.

for ch in set("T" + "".join(c.upper() for _, _, c in BEATS)):
    for j in range(2):
        slot = dies[ch].material_slots[j]
        mt = dies["G"].material_slots[j].material.copy()
        slot.link = "OBJECT"
        slot.material = mt
        mt.name = "Ink transfer • " + ch + str(j)
        nt = mt.node_tree
        ink = nt.nodes.new("ShaderNodeBsdfPrincipled")
        ink.inputs[0].default_value = (0.019, 0.013, 0.009, 1) if j == 0 else (0.003, 0.004, 0.006, 1)
        mix = nt.nodes.new("ShaderNodeMixShader")
        surf = nt.nodes["Material Output"].inputs["Surface"]
        nt.links.new(surf.links[0].from_socket, mix.inputs[1])
        nt.links.new(ink.outputs[0], mix.inputs[2])
        nt.links.new(mix.outputs[0], surf)
        fac = mix.inputs[0]
        anim(fac, "default_value", 0, 1)
        for f, k, c in BEATS:
            if c.upper() == ch:
                for dx, v in [(-1, 0), (0, 1), (4, 1), (7, 0)]:
                    anim(fac, "default_value", v, f + dx)


def target(ch):
    p = dies[ch.upper()].location
    return math.atan2(p.z, math.hypot(p.x, p.y)) - math.radians(13), -math.atan2(p.x, -p.y)


def diff(a, b):
    return (b - a + math.pi) % (2 * math.pi) - math.pi


def spring(t):
    return curve(t, [(0, 0), (1, 0.14), (2, 0.58), (3, 0.925), (4, 1.035), (5, 0.994), (6, 1)])


ribbon = [
    (o, o.location.copy())
    for o in group(8).objects
    if o.name.startswith(("Woven", "Guide  /  wire", "Guide  /  pin", "Lift arm"))
]
prev = None
for frame in range(1, END + 1):
    col = 0
    pos = 0
    pointer = 0
    strike = 0
    lift = 0
    settle = 0
    a, b = target("T")
    for f, k, ch in BEATS:
        t = frame - f
        if t < -6:
            break
        nxt = advance(k, ch, col)
        if ch:
            A, B = target(ch)
            q = curve(t, [(-5, 0), (-4, 0.135), (-3, 0.56), (-2, 0.895), (-1, 1.016), (0, 1)])
            a += (A - a) * q
            b += diff(b, B) * q
            strike = curve(
                t,
                [
                    (-3, 0),
                    (-2, 0.08),
                    (-1, 0.57),
                    (0, 1),
                    (1, 0.24),
                    (2, -0.125),
                    (3, -0.025),
                    (4, 0.03),
                    (5, 0),
                ],
            )
            lift = curve(
                t,
                [
                    (-4, 0),
                    (-3, 0.15),
                    (-2, 0.72),
                    (-1, 1),
                    (0, 1),
                    (1, 0.86),
                    (2, 0.22),
                    (3, -0.038),
                    (4, 0),
                ],
            )
        if k == "123":
            # A double detent between the alphabet and the punctuation bank.
            b += math.pi * curve(t, [(-2, 0), (0, 0.35), (2, 0.93), (3, 1.031), (5, 1)])
        if k == "Return":
            q = curve(
                t,
                [
                    (0, 0),
                    (2, 0.045),
                    (5, 0.304),
                    (9, 0.802),
                    (12, 0.985),
                    (13, 1.008),
                    (14, 0.997),
                    (16, 1),
                ],
            )
            a += (target("T")[0] - a) * q
            b += diff(b, target("T")[1]) * q
            settle = curve(t, [(11, 0), (13, 1), (14, -0.32), (16, 0.1), (17, 0)])
        elif k == "Delete":
            q = spring(t + 0.28)
        elif k == "Space":
            q = spring(t + 0.55)
        else:
            q = spring(t)
        if nxt != col:
            pos = col + (nxt - col) * q
            pointer = pos if k == "Return" else (nxt if t >= (2 if k == "Delete" else 0) else col)
        col = nxt
    x = LEFT + STEP * pos
    anim(car, "location", ((x - 195) / unit, 0, 0), frame)
    anim(tip, "location", (x, -16, 4), frame)
    anim(cursor, "location", (LEFT - 7 + STEP * pointer, 34, -142), frame)
    rot = Quaternion((1, 0, 0), a - 0.089 * strike + 0.023 * settle) @ Quaternion((0, 0, 1), b)
    if prev and rot.dot(prev) < 0:
        rot.negate()
    prev = rot
    anim(ball, "rotation_quaternion", rot, frame)
    anim(ball, "location", (0.021 * settle, 0.212 * strike, 0.038 * lift - 0.012 * settle), frame)
    for o, p in ribbon:
        anim(o, "location", p + Vector((0, -0.016, 0.168)) * lift, frame)
# Keep lighting fixed to avoid shimmer. AgX tone mapping and a soft directional key.
bd.lights["Rail silk"].energy = 183000
bd.lights["Platen reflection"].energy = 49000
bd.lights["Upper left • daylight"].angle = math.radians(20)
cam = add(group(9), "Ivory  /  full take", s.camera.data.copy(), (195, -112, 770))
cam.data.ortho_scale = 440
s.camera = cam
detail_camera = bd.objects["05 • Satin nickel"]
detail_camera.location = (145, -35.5, 770)
detail_camera.data.ortho_scale = 264
detail_camera["Output"] = "1440 × 360, frames 134–213.5, sample every half frame"
bd.objects["01 • Keyboard"].location.y = -162
bd.objects["01 • Keyboard"].data.ortho_scale = 390
bd.objects["01 • Keyboard"]["Output"] = "1170 × 972, keyboard only"
kill(bd.objects["02 • 390 × 844"])
for scr in bd.screens:
    for area in scr.areas:
        if area.type == "VIEW_3D":
            sp = area.spaces.active
            sp.camera = cam
            sp.region_3d.view_perspective = "CAMERA"
            sp.region_3d.view_camera_zoom = 8
            sp.shading.color_type = "MATERIAL"
            sp.overlay.show_overlays = False
for k in list(s.keys()):
    del s[k]
s["Height"] = "324 pt. Select LAYOUT / Compact toggle to retract suggestions (294 pt)."
s["Motion"] = "Shift latch, double L, word spacing, correction, carriage return, 37 pt line feed, symbols"
s.frame_start = 1
s.frame_end = END
s.render.fps = FPS
s.render.fps_base = 1
r = s.render
r.resolution_x = 1200
r.resolution_y = 1320
r.resolution_percentage = 100
r.use_border = False
r.use_persistent_data = True
r.image_settings.file_format = "PNG"
r.image_settings.color_mode = "RGB"
r.filepath = "//frames/Ivory-"
s.cycles.samples = 24
s.cycles.adaptive_threshold = 0.038
s.cycles.use_animated_seed = False
s.cycles.max_bounces = 4
s.cycles.diffuse_bounces = 2
s.sequence_editor_create().strips.new_sound("Mechanical mix  /  48 kHz", str(out / "Mechanism.wav"), 1, 1)
s.sync_mode = "AUDIO_SYNC"
s.frame_set(1)
bpy.ops.object.select_all(action="DESELECT")
control.select_set(True)
bpy.context.view_layer.objects.active = control
bpy.context.preferences.filepaths.save_version = 0
bd.orphans_purge(do_recursive=True)
bpy.ops.file.pack_all()
mixdown = bd.sounds["Mechanism.wav"]
assert mixdown.packed_file
mixdown.filepath = "//Mechanism.wav"
notes = bd.texts.new("START HERE • 使用说明")
notes.write((D / "README.md").read_text(encoding="utf-8"))
bpy.ops.wm.save_as_mainfile(filepath=str(D / "Ivory.blend"), compress=True)

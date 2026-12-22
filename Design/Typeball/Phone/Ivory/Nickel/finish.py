"""Refit the existing five-tier metal element in Top/Ivory.blend, preserving its rig and inlays."""

import itertools
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Quaternion

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

from score import BEATS, END

data = bpy.data
scene = bpy.context.scene
assert scene.get("Top rail") and len(data.scenes) == 1 and scene.frame_end == END
scene.frame_set(1)
ball = data.objects["TYPEBALL  /  Rotate me"]
dies = {o["Character"]: o for o in ball.children if "Character" in o}
panels = [o for o in ball.children if o.name.startswith("Plate  ")]
assert len(dies) == 42 and len(panels) == 70 and not ball.get("Nickel edition")

# Same oblate profile, spindle, pitch and outer limits as Typeball/build.py.
H = 0.975
PITCH = 2 * math.pi / 14
OLD = np.deg2rad([58.6, 35.85, 8.95, -18.1, -44, -78.7])
HIGH, LOW = OLD[:2].mean(), OLD[-2:].mean()
SPAN = (HIGH - LOW) / 80
NEW = np.array([OLD[0], HIGH, HIGH - 26 * SPAN, LOW + 26 * SPAN, LOW, OLD[-1]])
GROOVE = 0.80
WIDTH, HEIGHT, RELIEF = 1.08, 1.22, 1.10


def normalize(v):
    return v / np.maximum(1e-12, np.linalg.norm(v, axis=-1, keepdims=True))


def basis(a, t):
    sa, ca = np.sin(a), np.cos(a)
    st, ct = np.sin(t), np.cos(t)
    east = np.stack((ca, sa, np.zeros_like(ca)), axis=-1)
    north = normalize(np.stack((-sa * st, ca * st, H * ct), axis=-1))
    return np.stack((east, north, np.cross(east, north)), axis=-2)


def surface(a, t):
    return np.stack(
        (np.sin(a) * np.cos(t), -np.cos(a) * np.cos(t), H * np.sin(t)), axis=-1
    )


def coordinates(p):
    # Invert the original normal offset, not radial scaling (the ball is slightly oblate).
    x, y, z = p.T
    r = np.hypot(x, y)
    t = np.arctan2(z, H * r)
    for _ in range(5):
        c, s = np.cos(t), np.sin(t)
        t += ((z - H * s) * H * c - (r - c) * s) / (s * s + H * H * c * c)
    c, s = np.cos(t), np.sin(t)
    depth = ((r - c) * H * c + (z - H * s) * s) / np.hypot(H * c, s)
    return np.arctan2(x, -y), t, depth


def vertices(ob):
    v = np.empty((len(ob.data.vertices), 3), np.float32)
    ob.data.vertices.foreach_get("co", v.ravel())
    return v + np.array(ob.location)


def reproject(ob, band, letter):
    mesh = ob.data
    a, t, h = coordinates(vertices(ob))
    az = math.atan2(ob.location.x, -ob.location.y)
    u = (a - az + np.pi) % (2 * np.pi) - np.pi
    old_mid = OLD[band : band + 2].mean()
    mid = NEW[band : band + 2].mean()
    # Preserve the original split normals, including the bevel-to-face transition.
    normals = np.empty((len(mesh.loops), 3), np.float32)
    mesh.corner_normals.foreach_get("vector", normals.ravel())
    idx = np.empty(len(mesh.loops), np.int32)
    mesh.loops.foreach_get("vertex_index", idx)
    local = np.einsum("nij,nj->ni", basis(a, t)[idx], normals)
    if letter:
        t1 = mid + HEIGHT * (t - old_mid)
        u1 = u * WIDTH
        depth = h * RELIEF
        # The widths are measured in longitude, just like the fourteen slots.
        clearance = np.minimum(
            (PITCH / 2 - np.abs(u1)) * np.cos(t1),
            np.minimum(NEW[band] - t1, t1 - NEW[band + 1]),
        )
        assert clearance.min() > 0.009 * GROOVE, (ob.name, clearance.min())
        ob["Die edge clearance"] = float(clearance.min())
        local[:, 0] /= (WIDTH * np.cos(t1) / np.cos(t))[idx]
        local[:, 1] /= HEIGHT
        local[:, 2] /= RELIEF
        ob["Latitude"] = float(np.rad2deg(mid))
    else:
        # Keep each shoulder and its fillet at 80% of the source width, independent
        # of the area redistributed between the panels. Stretch only the inner grid.
        def edge_map(x, extent, goal):
            margin = 0.0405
            edge = extent - np.abs(x)
            inside = x * (goal - margin * GROOVE) / (extent - margin)
            return np.where(edge <= margin, np.sign(x) * (goal - edge * GROOVE), inside)

        t1 = mid + edge_map(t - old_mid, OLD[band] - old_mid, NEW[band] - mid)
        u1 = edge_map(
            u * np.cos(t), PITCH / 2 * np.cos(t), PITCH / 2 * np.cos(t1)
        ) / np.cos(t1)
        depth = h * GROOVE
    a1 = az + u1
    b = basis(a1, t1)
    coords = surface(a1, t1) + b[:, 2, :] * depth[:, None]
    origin = surface(az, mid)
    ob.location = origin
    mesh.vertices.foreach_set(
        "co", np.ascontiguousarray(coords - origin, dtype=np.float32).ravel()
    )
    mesh.update()
    ns = normalize(np.einsum("ni,nij->nj", local, b[idx]))
    mesh.normals_split_custom_set(ns.tolist())
    mesh.update()


def inclination(o):
    x, y, z = o.location
    return math.atan2(z, math.hypot(x, y))


old_tilt = {k: inclination(o) for k, o in dies.items()}
for o in panels:
    reproject(o, int(o.name.split()[1]) - 1, False)
for ch, o in dies.items():
    reproject(o, int(o.name.split("·")[1].split(".")[0]), True)
core = data.objects["Inner barrel  /  grooves"]
core.data.vertices.foreach_set(
    "co",
    np.array(
        vertices(core) * ((1 - 0.0073 * GROOVE) / (1 - 0.0073)), dtype=np.float32
    ).ravel(),
)
core.data.update()
# Pigment under full light and under contact shadows share the same 15% reduction.
nickel = panels[0].material_slots[0].material
assert nickel.name.startswith("53 •")
for socket in nickel.node_tree.nodes["Mix (Legacy)"].inputs[1:3]:
    socket.default_value = (*(v * 0.85 for v in socket.default_value[:3]), 1)
nickel.diffuse_color = (*(v * 0.85 for v in nickel.diffuse_color[:3]), 1)
# Apply just the change in row latitude to the existing local-X tilt.
# This preserves yaw, hammer recoil, feed, symbol bank and return displacement.
delta = {k: inclination(o) - old_tilt[k] for k, o in dies.items()}


def blend(t, points):
    if t <= points[0][0]:
        return points[0][1]
    for (a, x), (b, y) in itertools.pairwise(points):
        if t <= b:
            p = (t - a) / (b - a)
            return x + (y - x) * p * p * (3 - 2 * p)
    return points[-1][1]


turn = [(-5, 0), (-4, 0.135), (-3, 0.56), (-2, 0.895), (-1, 1.016), (0, 1)]
home = [
    (0, 0),
    (2, 0.045),
    (5, 0.304),
    (9, 0.802),
    (12, 0.985),
    (13, 1.008),
    (14, 0.997),
    (16, 1),
]
poses = []
for f in range(1, END + 1):
    scene.frame_set(f)
    correction = delta["T"]
    for hit, key, ch in BEATS:
        if ch:
            correction += (delta[ch.upper()] - correction) * blend(f - hit, turn)
        elif key == "Return":
            correction += (delta["T"] - correction) * blend(f - hit, home)
    rot = Quaternion((1, 0, 0), correction) @ ball.rotation_quaternion
    if poses and poses[-1].dot(rot) < 0:
        rot.negate()
    poses.append(rot)
for f, rot in enumerate(poses, 1):
    ball.rotation_quaternion = rot
    ball.keyframe_insert(data_path="rotation_quaternion", frame=f)
scene.frame_set(1)
scene.name = "Ivory  /  Satin titanium"
ball["Nickel edition"] = True
ball["Latitude boundaries"] = list(np.rad2deg(NEW))
ball["Glyph latitude x longitude"] = "122% × 108% • relief 110%"
ball["Panel seams"] = "80% width and depth"
print(
    "New rows",
    np.rad2deg(NEW),
    "minimum clearance",
    min(o["Die edge clearance"] for o in dies.values()),
)
for f, key, ch in BEATS:
    if not ch:
        continue
    scene.frame_set(f)
    o = dies[ch.upper()]
    p = o.matrix_world.translation - ball.matrix_world.translation
    assert abs(p.x) < 0.002 and abs(math.atan2(p.y, p.z) - 0.089) < 0.001, (ch, f, p)
scene.frame_set(1)
for tx in data.texts:
    if tx.name.startswith("START HERE"):
        tx.clear()
        tx.write((HERE / "README.md").read_text())
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(HERE / "Ivory.blend"), compress=True)

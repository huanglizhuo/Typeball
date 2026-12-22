"""Oblique moving close-up of the bridge and the T/Y strokes. Run on a fresh scene."""

import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

s = bpy.context.scene
dest = Path(sys.argv[sys.argv.index("--") + 1])
r = s.render
c = bpy.data.objects["08 • Rolled nameplate"]
s.camera = c
s.cycles.device = "CPU"
s.cycles.samples = 11
s.cycles.adaptive_threshold = 0.049
r.resolution_x, r.resolution_y = 1120, 630
r.use_border = False
r.use_persistent_data = True
r.use_sequencer = False
for n in [0, 16, 38, 59] + [i for i in range(60) if i not in [0, 16, 38, 59]]:
    path = dest / f"arc{n:03}.png"
    if path.exists():
        continue
    f = 225 + n * 0.45
    s.frame_set(int(f), subframe=f % 1)
    t = n / 59
    u = t * t * (3 - 2 * t)
    v = Vector((-0.73 + 0.99 * u, -0.58 + 0.18 * u, 1)).normalized()
    right = Vector((1, 0, 0))
    up = v.cross(right).normalized()
    x = up.cross(v).normalized()
    c.rotation_euler = (
        Matrix((x, up, v)).transposed() @ Matrix.Rotation(0.12 - 0.18 * u, 3, "Z")
    ).to_euler()
    c.location = Vector((190 + 10 * u, -114 - 2 * u, -2.7)) + v * 600
    c.data.ortho_scale = 104 + 11 * u
    r.filepath = str(path)
    bpy.ops.render.render(write_still=True)

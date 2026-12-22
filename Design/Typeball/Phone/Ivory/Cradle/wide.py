"""Build the system-globe variant from Cradle/Ivory.blend. Preserve the trial keyboard."""
from pathlib import Path
import bmesh
import bpy

scene = bpy.context.scene
scene.frame_set(217)
keys = {o.name.split("  /  ")[1].split(".")[0]: o for o in scene.objects if "width_pt" in o}
space, globe = keys["Space"], keys["Globe"]
extension = (space.location.x - space["width_pt"] / 2) - (globe.location.x - globe["width_pt"] / 2)
assert 40 < extension < 41
for child in [*globe.children_recursive, globe]:
    bpy.data.objects.remove(child, do_unlink=True)

# Keep the two radiused ends, dish and skirt. Redistribute the middle of
# the mould and the sleeve without changing the Z travel or the right stop.
space.location.x -= extension / 2
space["center_x_pt"] = space.location.x
for prop in ("width_pt", "foot_width", "shoulder_width"):
    space[prop] += extension
for part in space.children_recursive:
    if part.type != "MESH":
        continue
    for v in part.data.vertices:
        v.co.x += max(-1, min(1, v.co.x / 76)) * extension / 2
    part.data.update()

# Remove the dividing web between the two bores, stopping at their
# horizontal tangents. Retain the rest of the casting and both shape keys.
deck = bpy.data.objects["Monocoque • sliding top"]
mesh = deck.data
bm = bmesh.new()
bm.from_mesh(mesh)
removed = set()
left, right = [], []
for v in bm.verts:
    x, y, z = v.co + deck.location
    if -314 < y < -265:
        if 96 < x < 110:
            removed.add(v)
        elif 95 < x < 96:
            left.append(v)
        elif 110 < x < 111:
            right.append(v)
assert len(left) == len(right) == 20 and len(removed) == 410
# Copy the two planar lands without the interior arcs.
for face in list(bm.faces):
    if len(face.verts) > 1000 and removed.intersection(face.verts):
        keep = [v for v in face.verts if v not in removed]
        rebuilt = bm.faces.new(keep, face)
mirror = {v: min(right, key=lambda r: (v.co.y - r.co.y)**2 + (v.co.z - r.co.z)**2) for v in left}
assert len(set(mirror.values())) == 20
# Continue the original bevel profile across both sides of the new slot.
bridges = []
for edge in list(bm.edges):
    if all(v in mirror for v in edge.verts):
        old = next(f for f in edge.link_faces if removed.intersection(f.verts))
        loop = next(l for l in old.loops if l.edge == edge)
        u, v = loop.vert, loop.link_loop_next.vert
        bridges.append(bm.faces.new([u, v, mirror[v], mirror[u]], old))
assert len(bridges) == 18
bmesh.ops.delete(bm, geom=list(removed), context="VERTS")
bm.normal_update()
assert all(e.is_manifold for e in bm.edges), sum(not e.is_manifold for e in bm.edges)
bm.to_mesh(mesh)
bm.free()
mesh.update()
scene.name = "Ivory  /  System globe"
scene["Space width (pt)"] = space["width_pt"]
scene["System globe"] = True
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(Path(__file__).with_name("Ivory-System.blend")), compress=True)

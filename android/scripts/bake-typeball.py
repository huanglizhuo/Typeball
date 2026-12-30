"""Bake the Android typeball probes with Blender 5.3, without saving the scene.

From android/ run
    blender -b ../Design/Typeball/Phone/Ivory/Cradle/Ivory-Magnifier.blend \
        --python-exit-code 1 -P scripts/bake-typeball.py

The first three images map view-space normals to the lit finishes. The fourth
measures the satin response through the asphere over a 32 pt square. No text,
ink or seams are baked into these images.
"""

from pathlib import Path

import bpy

output = Path(__file__).resolve().parents[1] / "app/src/main/assets/selectric"
output.mkdir(parents=True, exist_ok=True)
scene = bpy.context.scene
scene.frame_set(102)
objects = bpy.data.objects
ball = objects["TYPEBALL  /  Rotate me"]
center = ball.matrix_world.translation.copy()
radius = ball.matrix_world.to_scale().x
camera = objects["Ivory  /  full take"]
scene.camera = camera
camera.location.x, camera.location.y = center.x, center.y

# Keep the surroundings in reflection and indirect rays. Replace the dies
# and panels with a smooth receiver at exactly the same position.
assembly = bpy.data.collections["18  |  Magnifier • optical carriage"]
for obj in ball.children_recursive:
    obj.hide_render = True
for obj in scene.objects:
    if obj.type in {"MESH", "FONT", "CURVE"}:
        obj.visible_camera = False

bpy.ops.mesh.primitive_uv_sphere_add(segments=256, ring_count=128, location=center)
sphere = bpy.context.object
sphere.scale = (radius,) * 3
bpy.ops.object.shade_smooth()

render = scene.render
render.resolution_percentage = 100
render.use_border = render.use_compositing = render.use_sequencer = False
render.film_transparent = True
render.image_settings.file_format = "PNG"
render.image_settings.color_mode = "RGB"
render.image_settings.color_depth = "8"
render.use_persistent_data = True
scene.cycles.samples = 80
scene.cycles.adaptive_threshold = 0.012
scene.cycles.use_denoising = True
prefs = bpy.context.preferences.addons["cycles"].preferences
if "METAL" in {kind[0] for kind in prefs.get_device_types(bpy.context)}:
    prefs.compute_device_type = "METAL"
    prefs.refresh_devices()
    for device in prefs.devices:
        device.use = device.type == "METAL"
    scene.cycles.device = "GPU"


def finish(prefix):
    material = next(m for m in bpy.data.materials if m.name.startswith(prefix)).copy()
    tree = material.node_tree
    shader = tree.nodes["Principled BSDF"]
    # Moving microstructure is shaded in object space on Android. Disable the
    # old warm emission, including when the glass is in the camera path.
    for node in tree.nodes:
        if node.type == "TEX_NOISE":
            for link in list(node.outputs["Fac"].links):
                link.to_socket.default_value = 0.5
                tree.links.remove(link)
    for name in ("Normal", "Emission Strength"):
        for link in list(shader.inputs[name].links):
            tree.links.remove(link)
    shader.inputs["Emission Strength"].default_value = 0.0
    return material


def bake(name, material, through_glass=False):
    for obj in assembly.objects:
        if obj.type == "MESH":
            obj.hide_render = not through_glass
    objects["Loupe  /  Asphere • real refraction"].visible_camera = through_glass
    camera.data.ortho_scale = 32 if through_glass else radius / 0.48
    render.resolution_x = render.resolution_y = 256 if through_glass else 512
    sphere.data.materials.clear()
    sphere.data.materials.append(material)
    render.filepath = str(output / f"typeball-{name}.png")
    bpy.ops.render.render(write_still=True)


satin = finish("53 • Typeball / satin nickel")
bake("satin", satin)
bake("face", finish("02a •"))
bake("edge", finish("02b •"))
bake("optic", satin, through_glass=True)

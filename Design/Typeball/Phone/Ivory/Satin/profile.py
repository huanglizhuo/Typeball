import bpy
from mathutils import Vector

s = bpy.context.scene
b = bpy.data
s.frame_set(1)
r = s.render
c = s.camera
r.resolution_x = 2304
r.resolution_y = 512
r.resolution_percentage = 100
s.cycles.samples = 30
s.cycles.adaptive_threshold = 0.05
s.cycles.device = "GPU"
p = bpy.context.preferences.addons["cycles"].preferences
p.compute_device_type = "METAL"
p.refresh_devices()
for d in p.devices:
    d.use = d.type == "METAL"
s.cycles.use_denoising = True
# Profile study of housing and keybed in isolation.
keys = [o for o in s.objects if "width_pt" in o]
parts = {child for key in keys for child in key.children_recursive}
parts.add(b.objects["Monocoque • sliding top"])
for o in s.objects:
    if (
        o.type in ["MESH", "CURVE", "FONT"]
        and o not in parts
        and o.users_collection[0].name[:2] not in ("03", "14")
    ):
        o.hide_render = True
r.use_persistent_data = True

tree = s.world.node_tree
path = tree.nodes.new("ShaderNodeLightPath")
mix = tree.nodes.new("ShaderNodeMixShader")
dark = tree.nodes.new("ShaderNodeBackground")
dark.inputs[0].default_value = (0.014, 0.023, 0.032, 1)
output = next(n for n in tree.nodes if n.type == "OUTPUT_WORLD" and n.is_active_output)
tree.links.new(output.inputs[0].links[0].from_socket, mix.inputs[1])
tree.links.new(dark.outputs[0], mix.inputs[2])
tree.links.new(path.outputs["Is Camera Ray"], mix.inputs[0])
tree.links.new(mix.outputs[0], output.inputs[0])
v = Vector((-1, -0.096, 0.051))
c.location = Vector((195, -160, 0)) + v * 760
c.rotation_euler = (-v).to_track_quat("-Z", "Y").to_euler()
c.data.ortho_scale = 392
r.filepath = "//Profile.png"
bpy.ops.render.render(write_still=True)

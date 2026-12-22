"""Still frames of the same rig. Run without saving over the editing camera."""

import bpy

s = bpy.context.scene
r = s.render
s.cycles.samples = 32
s.cycles.adaptive_threshold = 0.031
r.use_sequencer = False
r.use_border = False
r.use_persistent_data = True
prefs = bpy.context.preferences.addons["cycles"].preferences
if "METAL" in {v[0] for v in prefs.get_device_types(bpy.context)}:
    prefs.compute_device_type = "METAL"
    prefs.refresh_devices()
    for dev in prefs.devices:
        dev.use = dev.type == "METAL"
    s.cycles.device = "GPU"
s.camera = bpy.data.objects["07 • Key dish"]
r.resolution_x, r.resolution_y = 2000, 1200
s.frame_set(38)
r.filepath = "//Keycaps.png"
bpy.ops.render.render(write_still=True)

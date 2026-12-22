"""Detail cameras and optional compact view. No edits saved to the working scene."""

import bpy

s = bpy.context.scene
r = s.render
main = s.camera
s.cycles.samples = 25
s.cycles.adaptive_threshold = 0.036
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


def still(name, camera, frame, w, h):
    s.frame_set(frame)
    s.camera = camera
    r.resolution_x = w
    r.resolution_y = h
    r.filepath = "//" + name + ".png"
    bpy.ops.render.render(write_still=True)


still("Nameplate", bpy.data.objects["08 • Rolled nameplate"], 38, 1920, 900)
still("Keycaps", bpy.data.objects["07 • Key dish"], 38, 1800, 1080)
control = bpy.data.objects["LAYOUT  /  Compact toggle"]
control["Compact"] = True
control.update_tag()
still("Ivory-Compact", main, 366, 1200, 1320)

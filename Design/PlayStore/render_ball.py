"""Render the hero of the feature graphic: the app's typeball in its carriage, into raw/feature-ball.png.

blender -b Design/Typeball/Phone/Keyboard.blend -P Design/PlayStore/render_ball.py   (the .blend is not saved)
"""
from pathlib import Path
import bpy


def paint(name, srgb, roughness=None):
    """Recolour a material: the app and its icon wear a blue ball with ivory type, the .blend a silver one."""
    shader = next(n for n in bpy.data.materials[name].node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    color = shader.inputs['Base Color']
    for link in list(color.links):
        bpy.data.materials[name].node_tree.links.remove(link)
    color.default_value = (*(((c / 255) / 1.055 + 0.055 / 1.055) ** 2.4 for c in bytes.fromhex(srgb)), 1)
    if roughness is not None:
        shader.inputs['Roughness'].default_value = roughness

paint('53 • Typeball / satin nickel', '52657F')
paint('03 • Recessed nickel', '2B3648')
paint('02a • Fine blasted type faces', 'D8D2C4')
paint('02b • Satin type bevels', 'B9B6AE')
paint('23 | Inked die', 'FFF1D0')

scene = bpy.data.scenes['01 • Ivory']
bpy.context.window.scene = scene
scene.camera = bpy.data.objects['05 • Satin nickel']
scene.render.resolution_x, scene.render.resolution_y = 2020, 1200
scene.render.resolution_percentage = 100
scene.render.image_settings.color_mode = 'RGB'
scene.cycles.samples = 64
scene.render.filepath = str(Path(__file__).resolve().parent / 'raw' / 'feature-ball.png')
bpy.ops.render.render(write_still=True, scene=scene.name)

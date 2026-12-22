"""Bake the app's orthographic material probes and moving assembly in the phone set.

Run with Blender -b Phone/Keyboard.blend -P studio.py. Source scene is never saved.
"""
from pathlib import Path
import sys
import tempfile
import bpy
import numpy as np

root = Path(__file__).resolve().parent
args = sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
output = Path(args[0]).resolve() if args else root.parents[1] / 'iOS' / 'MechanicalUI' / 'selectric'
output.mkdir(parents=True, exist_ok=True)
scene = bpy.data.scenes['01 • Ivory']
bpy.context.window.scene = scene
bpy.context.view_layer.update()
camera = scene.camera
assert camera.data.type == 'ORTHO' and scene.view_settings.view_transform == 'AgX'
ball = bpy.data.objects['TYPEBALL  /  Rotate me']
center = ball.matrix_world.translation.copy()
radius = ball.matrix_world.to_scale().x
assert abs(center.y + 73.9) < .01 and abs(radius - 22.93) < .01
sphere = set(ball.children_recursive)
carrier = set(ball.parent.children_recursive) - sphere - {ball}
front = {o for o in carrier if o.name.startswith(('Fork  /','Yoke  /','Spring anchor',
         'Spring collar','Spring clip','Tension cable','Release '))}
# A screw, its countersink and the screwdriver slot must share a depth layer.
front.update(o for o in carrier if o.matrix_world.translation.z > center.z and
             o.name.startswith(('Slotted screw','Drive.','Countersink','Carrier  /  slide',
                                'Carrier  /  lip','Carrier  /  steel boss','Carrier  /  bronze')))
fixed = {o for o in scene.objects if o.visible_camera and o.type not in ('LIGHT','CAMERA','EMPTY')} - sphere - carrier
ribbon = {o for o in carrier if o.name.startswith('Woven ink ribbon')}
rear = carrier - front - ribbon
assert front and rear and ribbon
r = scene.render
r.engine = 'CYCLES'
r.use_persistent_data = True
r.film_transparent = True
r.resolution_percentage = 100
r.image_settings.file_format = 'PNG'
r.image_settings.color_depth = '8'
scene.cycles.device = 'CPU'
scene.cycles.use_animated_seed = False
scene.cycles.adaptive_threshold = .012
scene.cycles.samples = 48
scene.cycles.use_denoising = True

def visibility(group, enabled):
    for obj in group:
        obj.hide_render = not enabled

def shoot(path, visible, x, y, width, pixels, alpha=True):
    # Camera visibility only. The entire machine still contributes indirect light.
    for obj in fixed | carrier | sphere:
        obj.visible_camera = obj in visible
    camera.location.x, camera.location.y = x, y
    camera.data.ortho_scale = width
    r.resolution_x, r.resolution_y = pixels
    r.image_settings.color_mode = 'RGBA' if alpha else 'RGB'
    r.filepath = str(path)
    bpy.ops.render.render(write_still=True, scene=scene.name)

def layer(folder, name, visible):
    path = folder / ('window-' + name + '.png')
    shoot(path, visible, center.x, -67.5, 106, (424,212))
    return path

def attenuation(folder, clean, shaded, name):
    # Ratio of matching receiver passes after the view transform. Black with
    # straight alpha multiplies the receiver in the display composite.
    def receiver(path):
        im = bpy.data.images.load(str(path), check_existing=False)
        im.colorspace_settings.name = 'Non-Color'
        a = np.empty(len(im.pixels), np.float32)
        im.pixels.foreach_get(a)
        bpy.data.images.remove(im)
        return a.reshape(212,424,4)
    a, b = receiver(clean), receiver(shaded)
    ratio = (b[:,:,:3].sum(2)+.045)/(a[:,:,:3].sum(2)+.045)
    fade = np.clip((1-abs(np.linspace(-1,1,424)))*6,0,1)
    shadow = np.zeros_like(a)
    shadow[:,:,3] = np.clip(1-ratio-.01,0,.84)*a[:,:,3]*fade
    im = bpy.data.images.new(name, width=424, height=212, alpha=True)
    im.pixels.foreach_set(shadow.ravel())
    im.file_format = 'PNG'
    im.filepath_raw = str(folder / ('window-' + name + '.png'))
    im.save()
    bpy.data.images.remove(im)

def assembly(folder):
    # Plate without the carriage or its reflection. Also render a matching local
    # receiver at the carriage origin to separate its moving cast shadow.
    visibility(sphere | carrier, False)
    shoot(folder/'window-track.png', fixed, 195, -67.5, 368, (1472,212), False)
    rail = layer(folder,'clean',fixed)
    visibility(carrier, True)
    base = layer(folder,'carrier',rear)
    visibility(sphere, True)
    attenuation(folder, rail, layer(folder,'loaded',fixed), 'cast')
    attenuation(folder, base, layer(folder,'bearing',rear), 'contact')
    layer(folder,'ribbon',ribbon)
    layer(folder,'fork',front)

def finishes(folder):
    visibility(sphere, False)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=256,ring_count=128,radius=1,location=center)
    probe = bpy.context.object
    probe.scale = (radius,)*3
    bpy.ops.object.shade_smooth()
    scene.cycles.samples = 64
    for prefix, name in [('53 •','nickel'),('02a •','frost'),('02b •','bevel'),
                         ('03 •','recess'),('04 •','enamel')]:
        mat = next(m for m in bpy.data.materials if m.name.startswith(prefix)).copy()
        tree = mat.node_tree
        bsdf = tree.nodes['Principled BSDF']
        # Preserve the base and phone-specific tint, but take out the fine
        # stipple and bump. These move with the mesh in the runtime shader.
        for node in tree.nodes:
            if node.type == 'TEX_NOISE':
                for link in list(node.outputs['Fac'].links):
                    link.to_socket.default_value = 0.5
                    tree.links.remove(link)
        for link in list(bsdf.inputs['Normal'].links):
            tree.links.remove(link)
        probe.data.materials.clear()
        probe.data.materials.append(mat)
        shoot(folder/f'typeball-{name}.png', set(), center.x, center.y, radius/.48, (512,512), False)

def validate(path, size):
    image = bpy.data.images.load(str(path), check_existing=False)
    try:
        if tuple(image.size) != size:
            raise ValueError(f'{path.name}: expected {size}, got {tuple(image.size)}')
        pixels = np.empty(len(image.pixels), np.float32)
        image.pixels.foreach_get(pixels)
        pixels = pixels.reshape(-1, 4)
        if path.stem.startswith('window-') and path.stem != 'window-track':
            alpha = pixels[:, 3]
            if alpha.min() > .01 or alpha.max() < .1:
                raise ValueError(f'{path.name}: missing transparency or geometry')
        elif np.ptp(pixels[:, :3]) < .01:
            raise ValueError(f'{path.name}: blank render')
    finally:
        bpy.data.images.remove(image)


# Validate the entire set before replacing any shipped images.
with tempfile.TemporaryDirectory(dir=output.parent) as scratch:
    stage = Path(scratch)
    assembly(stage)
    finishes(stage)
    passes = {'window-track': (1472, 212)}
    passes.update({'window-' + k: (424, 212) for k in ('cast', 'carrier', 'contact', 'ribbon', 'fork')})
    passes.update({'typeball-' + k: (512, 512) for k in ('nickel', 'frost', 'bevel', 'recess', 'enamel')})
    for name, size in passes.items():
        validate(stage / (name + '.png'), size)
    for name in passes:
        (stage / (name + '.png')).replace(output / (name + '.png'))

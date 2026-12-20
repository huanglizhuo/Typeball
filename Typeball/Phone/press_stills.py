"""Render matched oblique close-ups of T and Backspace at rest and full travel."""
import bpy,sys,math
from pathlib import Path
from mathutils import Vector
D=Path(__file__).resolve().parent
out=Path(sys.argv[-1]);out.mkdir(parents=True,exist_ok=True)
s=bpy.data.scenes['01 • Ivory'];bpy.context.window.scene=s
s.render.resolution_x=880;s.render.resolution_y=464
s.cycles.samples=26;s.cycles.use_animated_seed=False
cam=s.camera;cam.data.ortho_scale=110
cam.rotation_euler=(math.radians(24),0,0)
for k,f1,f2 in [('T',1,19),('Delete',117,137)]:
    anchor=next(o for o in s.objects if 'width_pt' in o and o.name.split('  /  ')[-1].split('.')[0]==k)
    aim=Vector((anchor.location.x if k=='T' else 332,anchor.location.y,4.4))
    cam.location=aim+cam.rotation_euler.to_matrix()@Vector((0,0,770))
    for j,f in enumerate((f1,f2)):
        s.frame_set(f);s.render.filepath=str(out/(k+str(j)+'.png'))
        bpy.ops.render.render(write_still=True,scene=s.name)

# Put the four unscaled views on one board.
bpy.ops.wm.read_factory_settings(use_empty=True)
s=bpy.context.scene
s.render.engine='CYCLES';s.cycles.samples=2;s.cycles.use_denoising=False
s.render.resolution_x=1776;s.render.resolution_y=944;s.render.resolution_percentage=100
s.render.filepath=str(D/'Keypress.png');s.render.image_settings.file_format='PNG';s.render.image_settings.color_mode='RGB'
s.view_settings.view_transform='Standard';s.render.filter_size=.3;s.render.dither_intensity=0
def add(n,d,pt):
    ob=bpy.data.objects.new(n,d);s.collection.objects.link(ob);ob.location=pt;return ob
c=bpy.data.cameras.new('View');c.type='ORTHO';c.ortho_scale=1776;c.clip_end=3000
s.camera=add('Camera',c,(0,0,992))
s.world=bpy.data.worlds.new('Neutral');s.world.node_tree.nodes["Background"].inputs[0].default_value=(.89,.885,.88,1)
for x,y,path in [((j-.5)*896,(.5-i)*480,out/(k+str(j)+'.png'))
                 for i,k in enumerate(('T','Delete')) for j in range(2)]:
    m=bpy.data.materials.new('Print')
    if not m.node_tree:m.use_nodes=True
    tex=m.node_tree.nodes.new('ShaderNodeTexImage')
    tex.image=bpy.data.images.load(str(path));tex.interpolation='Closest'
    em=m.node_tree.nodes.new('ShaderNodeEmission')
    m.node_tree.links.new(tex.outputs[0],em.inputs[0]);m.node_tree.links.new(em.outputs[0],m.node_tree.nodes['Material Output'].inputs[0])
    me=bpy.data.meshes.new('Card');me.from_pydata([(-440,-232,0),(440,-232,0),(440,232,0),(-440,232,0)],[],[(0,1,2,3)])
    me.materials.append(m);uv=me.uv_layers.new()
    for p,coord in zip(uv.data,[(0,0),(1,0),(1,1),(0,1)]):p.uv=coord
    add('Card',me,(x,y,0))
bpy.ops.render.render(write_still=True)

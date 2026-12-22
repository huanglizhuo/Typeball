"""Standalone Blender studio. Place both 390 × 844 previews at their original aspect."""
import bpy, math
from math import cos,sin,pi
from pathlib import Path
D=Path(__file__).resolve().parent
bpy.ops.wm.read_factory_settings(use_empty=True)
s=bpy.context.scene;s.name='Phone comparison'
s.render.engine='CYCLES';s.cycles.samples=24;s.cycles.max_bounces=3;s.cycles.use_denoising=True
s.render.resolution_x=1920;s.render.resolution_y=1880;s.render.resolution_percentage=100
s.render.filepath=str(D/'Compare.png');s.render.image_settings.file_format='PNG';s.render.image_settings.color_mode='RGB'
s.view_settings.view_transform='Standard'
def link(n,d,p):
    o=bpy.data.objects.new(n,d);s.collection.objects.link(o);o.location=p;return o
c=bpy.data.cameras.new('Plan');c.type='ORTHO';c.ortho_scale=960;c.clip_end=3000
s.camera=link('Camera',c,(0,0,1500))
def swatch(n,col,m=0,r=.4):
    a=bpy.data.materials.new(n)
    if not a.node_tree:a.use_nodes=True
    b=a.node_tree.nodes['Principled BSDF'];b.inputs[0].default_value=(*col,1);b.inputs['Metallic'].default_value=m;b.inputs['Roughness'].default_value=r
    return a
metal=swatch('Graphite',(.13,.14,.16),.68,.28)
glass=swatch('Glass',(.003,.004,.005),.13,.45)
lens=swatch('Lens',(.008,.012,.024),.18,.13)
ground=swatch('Linen',(2.23,2.2,2.11))
def slab(n,x,y,z,w,h,r,d,m,b=0):
    v=[]
    for i,(a,u) in enumerate(((1,1),(-1,1),(-1,-1),(1,-1))):
        for j in range(25):
            t=(i+j/24)*pi/2;v.append((a*(w*.5-r)+r*cos(t),u*(h*.5-r)+r*sin(t)))
    l=len(v)
    me=bpy.data.meshes.new(n)
    me.from_pydata([(xx,yy,zz) for zz in (-d,0) for xx,yy in v],[],[tuple(reversed(range(l))),tuple(range(l,2*l))]+[(i,(i+1)%l,(i+1)%l+l,i+l) for i in range(l)])
    me.update();me.materials.append(m)
    ob=link(n,me,(x,y,z))
    if b:
        bevel=ob.modifiers.new('Chamfer','BEVEL');bevel.width=b;bevel.segments=5
        ob.modifiers.new('Normals','WEIGHTED_NORMAL')
    return ob
slab('Table',0,0,-23,3400,3400,20,3,ground)
for variant,x in [('Ivory',-222),('Cherry',222)]:
    slab('Rim',x,0,-2,416,870,56,20,metal,2.37)
    for sign,y,h in [(-1,238,25),(-1,165,56),(-1,99,56),(1,122,89)]:
        slab('Rocker',x+sign*208,y,-9,6,h,2,6,metal,1)
    slab('Bezel',x,0,-.3,410,864,53,3,glass,1.26)
    dye=swatch(variant,(.01,)*3);dye.cycles.emission_sampling='NONE'
    nodes=dye.node_tree.nodes;connect=dye.node_tree.links.new
    pic=nodes.new('ShaderNodeTexImage');pic.image=bpy.data.images.load(str(D/(variant+'-Phone.png')));pic.extension='EXTEND'
    connect(nodes.new('ShaderNodeTexCoord').outputs['Generated'],pic.inputs[0])
    em=nodes.new('ShaderNodeEmission')
    connect(pic.outputs[0],em.inputs[0]);connect(em.outputs[0],nodes['Material Output'].inputs[0])
    ob=slab(variant,x,0,0,390,844,43,.2,dye)
    ob.visible_diffuse=False;ob.visible_glossy=False
    slab('Notch',x,411.5,1,152,38,15,.9,glass)
    slab('Camera',x-51,406,2,10,10,4.99,.5,lens)
    slab('Speaker',x,424,2,62,3,1.49,.5,metal)
s.world=bpy.data.worlds.new('Room');s.world.color=(.95,)*3
for p,size,power in [((-345,480,1210),760,2660000),((620,-285,830),680,636000)]:
    a=bpy.data.lights.new('Silk','AREA');a.energy=power;a.specular_factor=.11;a.size=size
    ob=link('Silk',a,p);ob.rotation_euler=(-ob.location).to_track_quat('-Z','Y').to_euler()
bpy.ops.render.render(write_still=True)

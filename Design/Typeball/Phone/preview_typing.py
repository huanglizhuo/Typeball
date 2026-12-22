"""Make an editable 30 fps typing take from Keyboard.blend, using its existing models."""
import bpy, math, sys
from pathlib import Path
from mathutils import Vector, Quaternion
from math import atan2, hypot, radians as rad
D=Path(__file__).resolve().parent
args=sys.argv[sys.argv.index('--')+1:]
mode=args[0]
out=Path(args[1]);out.mkdir(parents=True,exist_ok=True)
scenes=[bpy.data.scenes['01 • Ivory'],bpy.data.scenes['02 • Cherry']]
bpy.context.window.scene=scenes[0]
bpy.data.scenes.remove(bpy.data.scenes['03 • Keycap profile'])
word='type';fps=30;duration=216
# Contact frame, resulting number of characters, key.
beats=[(19,1,'T'),(43,2,'Y'),(67,3,'P'),(91,4,'E'),(137,3,'Delete'),(157,2,'Delete'),(177,1,'Delete'),(197,0,'Delete')]
def set_at(o,prop,val,f):
    setattr(o,prop,val)
    o.keyframe_insert(data_path=prop,frame=f)
def ease(x):
    x=max(0,min(1,x));return x*x*(3-2*x)
def mix(a,b,x):return a+(b-a)*x
collection=bpy.data.collections.new('18  |  Paper and typed line')
for scene in scenes:
    scene.collection.children.link(collection)
    scene.render.fps=fps;scene.frame_start=1;scene.frame_end=duration
    scene.render.resolution_x=1040;scene.render.resolution_y=1200
    scene.render.resolution_percentage=100
    scene.render.image_settings.color_mode='RGB';scene.render.image_settings.file_format='PNG'
    scene.render.use_persistent_data=True;scene.cycles.use_animated_seed=False
    scene.cycles.samples=24;scene.cycles.adaptive_threshold=.036
    scene.render.filepath='//frames/'+scene.name.split()[-1]+'-'
    for f,l,name in beats:
        scene.timeline_markers.new((name if name!='Delete' else 'Backspace')+'  /  '+(word[:l] or 'clear'),frame=f)
for o in bpy.data.collections['15  |  Screen context • mock editor'].objects:
    if o.name!='Home indicator':o.hide_render=True;o.hide_viewport=True
def add(n,d,p):
    o=bpy.data.objects.new(n,d);collection.objects.link(o);o.location=p;return o
cam=scenes[0].camera.data.copy();cam.name='Typing • portrait';cam.ortho_scale=450
camera=add('06 • Live type',cam,(195,-110,770))
for scene in scenes:scene.camera=camera
for screen in bpy.data.screens:
    for a in screen.areas:
        if a.type=='VIEW_3D':
            a.spaces.active.camera=camera
            a.spaces.active.region_3d.view_camera_zoom=15
def emission(n,color):
    m=bpy.data.materials.new(n)
    if not m.node_tree:m.use_nodes=True
    nd=m.node_tree.nodes;l=m.node_tree.links
    em=nd.new('ShaderNodeEmission');em.inputs[0].default_value=(*color,1)
    l.new(em.outputs[0],nd['Material Output'].inputs[0])
    m.cycles.emission_sampling='NONE';m.diffuse_color=(*color,1)
    return m
def isolated(o,m):
    o.data.materials.append(m)
    o.visible_shadow=o.visible_diffuse=o.visible_glossy=o.visible_transmission=False
    return o
def sheet(n,x,y,z,w,h,m):
    me=bpy.data.meshes.new(n)
    me.from_pydata([(-w/2,-h/2,0),(w/2,-h/2,0),(w/2,h/2,0),(-w/2,h/2,0)],[],[(0,1,2,3)])
    return isolated(add(n,me,(x,y,z)),m)
page=emission('Bond • Warm white',(1.65,1.49,1.2))
# Slight paper fibre and edge tone, with no emission into the mechanical window.
nt=page.node_tree;nd=nt.nodes;link=nt.links.new
co=nd.new('ShaderNodeTexCoord');co.location=(-900,0)
noise=nd.new('ShaderNodeTexNoise');noise.location=(-675,0)
noise.inputs['Scale'].default_value=1.14;noise.inputs['Detail'].default_value=2
link(co.outputs['Object'],noise.inputs[0])
ramp=nd.new('ShaderNodeValToRGB');ramp.location=(-425,0)
for e,c in zip(ramp.color_ramp.elements,[(1.22,1.13,.94,1),(1.91,1.78,1.5,1)]):e.color=c
link(noise.outputs['Fac'],ramp.inputs[0])
link(ramp.outputs[0],nd.get('Emission').inputs[0])
page_obj=sheet('Paper',195,-110,-153,460,545,page)
ink=emission('Ribbon • carbon',(.018,.019,.023))
cue=emission('Caret • vermilion',(.78,.051,.028))
line=emission('Paper line',(.85,.751,.61))
rule=emission('Margin',(.99,.57,.437))
sheet('Guide • baseline',195,28,2,392,.56,line)
sheet('Guide • upper',195,87,2,392,.56,line)
sheet('Guide • left',31,64,2,.64,130,rule)
sheet('Guide • hairline',33.1,64,2,.28,130,rule)
pitch=34;start_x=195-1.5*pitch
caret=sheet('Insertion caret',start_x-pitch*.5,58,3,1.55,43,cue)
font=bpy.data.fonts['Courier New Bold']
def visible(o,f,show):
    set_at(o,'hide_render',not show,f)
    set_at(o,'hide_viewport',not show,f)
for i,letter in enumerate(word):
    d=bpy.data.curves.new('Imprint '+letter,'FONT')
    d.body=letter;d.font=font;d.align_x='CENTER';d.size=54;d.resolution_u=18
    txt=isolated(add('Imprint • '+letter,d,(start_x+pitch*i,45,3)),ink)
    visible(txt,1,False);visible(txt,beats[i][0],True);visible(txt,beats[7-i][0],False)
def cx(n):return start_x+(n-1)*pitch
for f in range(1,duration+1):
    length=sum((1 if k!='Delete' else -1) for hit,_,k in beats if f>=hit)
    set_at(caret,'location',(cx(length)+pitch/2,58,3),f)
# Use one independent surface shader per raised letter, switching both the
# face and the shoulder; the nickel is restored as the next key arrives.
ball=bpy.data.objects['TYPEBALL  /  Rotate me'];car=ball.parent
dies={o['Character']:o for o in ball.children if 'Character' in o}
def ink_shader(ch,i):
    base=dies['G'].material_slots[i].material.copy()
    base.name='Impression '+ch+(' • face' if i else ' • bevel')
    black=dies['T'].material_slots[i].material.node_tree.nodes['Principled BSDF']
    nt=base.node_tree;nodes=nt.nodes
    paint=nodes.new('ShaderNodeBsdfPrincipled');paint.location=(210,-680)
    for nm in ('Base Color','Roughness','Specular IOR Level','Metallic','IOR'):
        paint.inputs[nm].default_value=black.inputs[nm].default_value
    socket=nodes['Material Output'].inputs['Surface']
    mixer=nodes.new('ShaderNodeMixShader');mixer.location=(620,-160)
    nt.links.new(socket.links[0].from_socket,mixer.inputs[1])
    nt.links.new(paint.outputs[0],mixer.inputs[2]);nt.links.new(mixer.outputs[0],socket)
    for f in range(1,duration+1):
        active=''
        for hit,n,k in beats:
            if f>=hit:active=word[n-1].upper() if n else ''
        set_at(mixer.inputs[0],'default_value',float(ch==active),f)
    return base
new={(ch,i):ink_shader(ch,i) for ch in 'TYPE' for i in (0,1)}
for (ch,i),mt in new.items():dies[ch].material_slots[i].material=mt
def orientation(n):
    p=dies[word[n-1].upper() if n else 'F'].location
    return atan2(p.z,hypot(p.x,p.y))-rad(13),-atan2(p.x,-p.y)
def rotation(a,b):
    return Quaternion((1,0,0),a)@Quaternion((0,0,1),b)
# Use the actual angle of each die and the tilt of the row on which it sits.
# Both the cage and die follow the carriage. The strike tips just the ball.
car_scale=car.parent.scale.x
car_x=car.parent.location.x
def mech(n,progress=0,last=0):
    a0,b0=orientation(last);a,b=orientation(n)
    return mix(cx(last),cx(n),progress),mix(a0,a,progress),mix(b0,b,progress)
for f in range(1,duration+1):
    x,a,b=mech(0);bounce=0;lift=0;rest=0
    for hit,n,k in beats:
        j=f-hit
        if j < -9:break
        deleting=k=='Delete'
        motion=ease((j+1)/9) if deleting else ease((j+9)/9)
        rebound={1:.017,2:.009,3:-.003}.get(j-(8 if deleting else 0),0)
        x,a,b=mech(n,motion+rebound,rest)
        if deleting:
            bounce={-2:.04,-1:.12,0:.17,1:.06,2:-.04,3:0}.get(j,0)
        else:
            bounce={-3:.012,-2:.036,-1:.132,0:.185,1:.051,2:-.029,3:-.008,4:.007}.get(j,0)
        lift={-2:.18,-1:.87,0:1,1:.32,2:-.12,3:.0}.get(j,0)
        rest=n
    set_at(car,'location',((x-car_x)/car_scale,0,0),f)
    set_at(ball,'rotation_quaternion',rotation(a-bounce*.50,b),f)
    set_at(ball,'location',(0,bounce,.019*lift),f)
for o in car.children:
    if o.name.startswith('Woven ink ribbon'):
        loc=o.location.copy()
        for hit,_,_ in beats:
            for j,v in [(-4,0),(-1,.142),(1,.142),(4,0)]:
                set_at(o,'location',loc+Vector((0,0,v)),hit+j)
# Cap, inlay and function icon share a moving parent. The well is stationary.
for scene in scenes:
    for k in ['T','Y','P','E','Delete']:
        root=next(o for o in scene.objects if 'width_pt' in o and o.name.split('  /  ')[-1].split('.')[0]==k)
        stem=bpy.data.objects.new('Press • '+k,None)
        root.users_collection[0].objects.link(stem)
        stem.empty_display_size=.2
        for part in list(root.children):
            if not part.name.startswith('Socket'):part.parent=stem
        stem.parent=root
        # A slight local fill reduction when the cap is below the bezel.
        # Assign to the object so linked meshes still keep distinct finishes.
        occlusion=[]
        for ob in [*stem.children,*root.children]:
            if not ob.name.startswith(('Keycap','Socket')):continue
            for slot in ob.material_slots:
                mat=slot.material.copy();slot.link='OBJECT';slot.material=mat
                mat.name=mat.name+' • travel '+k
                nt=mat.node_tree
                color=nt.nodes['Principled BSDF'].inputs['Base Color']
                node=nt.nodes.new('ShaderNodeMixRGB');node.location=(-190,480)
                node.blend_type='MULTIPLY'
                if color.is_linked:nt.links.new(color.links[0].from_socket,node.inputs[1])
                else:node.inputs[1].default_value=color.default_value
                tint=.24 if ob.name.startswith('Socket') else .56
                node.inputs[2].default_value=(tint,tint,tint,1)
                nt.links.new(node.outputs[0],color);occlusion.append(node.inputs[0])
        for f in range(1,duration+1):
            down=0
            for hit,_,ch in beats:
                if ch!=k:continue
                j=f-hit
                if -6<=j<=8:
                    down={-6:0,-5:.09,-4:.26,-3:.53,-2:.79,-1:.95,0:1,1:1,2:.92,3:.64,4:.25,5:.02,6:-.042,7:-.012,8:0}[j]
            for factor in occlusion:set_at(factor,'default_value',max(0,down)**1.45,f)
            set_at(stem,'location',(0,-.64*down,-8.85*down),f)
            set_at(stem,'rotation_euler',(rad(2.9)*down,0,0),f)
    scene.frame_set(1)
bpy.context.window.scene=scenes[0]
bpy.context.preferences.filepaths.save_version=0
if mode=='make':
    bpy.ops.wm.save_as_mainfile(filepath=str(D/'Typing.blend'),compress=True,relative_remap=False)
if mode=='test':
    scene=scenes[0];scene.render.resolution_percentage=75;scene.cycles.samples=6;scene.cycles.adaptive_threshold=.09
    for f in [19,43,67,137]:
        scene.frame_set(f);scene.render.filepath=str(out/('draft%03d.png'%f))
        bpy.ops.render.render(write_still=True,scene=scene.name)

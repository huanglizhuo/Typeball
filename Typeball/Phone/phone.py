"""Blender 5.3 -- portrait keyboard. Coordinates in logical phone points."""
import bpy, math, bmesh, sys
from pathlib import Path
from math import pi, sin, cos, radians as rad
from mathutils import Vector, Quaternion
D=Path(__file__).resolve().parent
mode=sys.argv[-1]; final=mode in ('final','satin')
S=bpy.context.scene
S.name='Selectric • 390 × 844'
S.camera=None
def find(i):
    return next(c for c in bpy.data.collections if c.name.startswith('%02d  |'%i))
def erase(o):
    bpy.data.objects.remove(o,do_unlink=True)
for i in (2,9):
    c=find(i)
    for ob in list(c.objects):erase(ob)
    bpy.data.collections.remove(c)
def collection(name):
    c=bpy.data.collections.new(name); S.collection.children.link(c);return c
body=collection('02  |  Vermilion cover')
fixture=find(3)
bed=find(4);roll=find(5);rule=find(6)
lightset=collection('09  |  Photography')
rowset=[collection('%d  |  %s'%(10+i,n)) for i,n in enumerate(('QWERTYUIOP','ASDFGHJKL','Shift, ZXCVBNM, Delete','123, Globe, Space, Return'))]
bar=collection('14  |  Suggestion paper and controls')
doc=collection('15  |  Screen context • mock editor')
controls=collection('16  |  Assembly datums')
def parent(c,name,p=(0,0,0),angle=0,scale=(1,1,1),link=None):
    o=bpy.data.objects.new(name,None); c.objects.link(o);o.empty_display_size=1
    o.location=p;o.rotation_euler.x=rad(angle);o.scale=scale;o.parent=link
    return o
def mat(n,col,r=.4,m=0,tex=0,coat=0,grain=4):
    a=bpy.data.materials.new(n)
    if not a.node_tree:a.use_nodes=True
    a.diffuse_color=(*col,1);a.roughness=r;a.metallic=m
    nodes=a.node_tree.nodes;lk=a.node_tree.links.new
    bs=nodes['Principled BSDF']
    for k,v in [('Base Color',(*col,1)),('Roughness',r),('Metallic',m),('Coat Weight',coat),('Coat Roughness',.3)]:bs.inputs[k].default_value=v
    if tex:
        tc=nodes.new('ShaderNodeTexCoord');tc.location=(-860,-120)
        noise=nodes.new('ShaderNodeTexNoise');noise.location=(-580,-110)
        noise.inputs['Scale'].default_value=grain;noise.inputs['Detail'].default_value=2.5
        bump=nodes.new('ShaderNodeBump');bump.location=(-215,-135)
        bump.inputs['Distance'].default_value=tex;bump.inputs['Strength'].default_value=.42
        lk(tc.outputs['Object'],noise.inputs['Vector']);lk(noise.outputs['Fac'],bump.inputs['Height']);lk(bump.outputs['Normal'],bs.inputs['Normal'])
    return a
def material(prefix):return next(m for m in bpy.data.materials if m.name.startswith(prefix))
def rgb(value,gain=1):
    return tuple(gain*((v/255+.055)/1.055)**2.4 for v in bytes.fromhex(value))
red=mat('30 • Cherry lacquer',rgb('a5131e',.845),.35,.224,.079,.28,4.8)
beige=mat('40 • Sandstone shell',rgb('dfd5bd',1.09),.462,.12,.102,.09,4.5)
vanilla=mat('41 • Ivory',rgb('f4e9d2',1.31),.387,.076,.033,.131,6)
navy=mat('42 • Nautical',rgb('2b5071',.54),.368,.098,.033,.15,6)
coral=mat('43 • Vermilion',rgb('b4443c',.807),.364,.098,.03,.16,6)
denim=mat('44 • Blue letter',rgb('172f46',.49),.45,.067)
bone=mat('45 • White inlay',rgb('f6f1e8',1.62),.46,.023)
sand=mat('46 • Ivory wall',rgb('8b806d'),.398,.072,.033)
umber=mat('47 • Red wall',rgb('5f1917'),.389,.09,.037)
sleeve=mat('48 • Sleeve',rgb('332e26'),.423,.084)
rust=mat('49 • Carmine legend',rgb('701b20'),.42,.05)
cherry=mat('50 • Cardinal return',rgb('f8e9cf'),.349,.081,.028,.18)
swap={red:beige}
override={}
inside=mat('31 • Shadow red',(.125,.003,.006),.46,.16,.051)
shade=mat('32 • Recess',(.0045,.005,.007),.43,.32,.02)
dark=mat('33 • Keytop / charcoal',(.026,.031,.041),.335,.13,.046,.116,6.4)
utility=mat('34 • Function / blue black',(.009,.012,.018),.359,.11,.036,.196,6.4)
skirt=mat('35 • Skirt',(.012,.016,.0215),.4,.14,.03)
white=mat('36 • Ivory inlay',(1.14,1.09,.999),.36,.05,.008)
stock=mat('37 • Bond paper',(.88,.771,.571),.65,0,.041,0,3.5)
black=mat('38 • Typewriter ink',(.011,.016,.022),.56)
hair=mat('39 • Paper rule',(.354,.293,.211),.55)
bright=material('18 |');steel=material('17 |');blue=material('16 |');scarlet=material('21 |')
def mesh(c,name,v,f,mat,loc=(0,0,0),link=None,smooth=False):
    me=bpy.data.meshes.new(name);me.from_pydata(v,[],f);me.update()
    o=bpy.data.objects.new(name,me);c.objects.link(o);o.location=loc;o.parent=link;me.materials.append(mat)
    if smooth:me.polygons.foreach_set('use_smooth',[True]*len(f))
    return o
def arc(x,y,r,a,b,n=12):
    return [(x+r*cos(rad(a+(b-a)*i/n)),y+r*sin(rad(a+(b-a)*i/n))) for i in range(n+1)]
def rr(w,d,r,n=10):
    r=min(r,w*.4999,d*.4999)
    return sum([arc(x*(w/2-r),y*(d/2-r),r,k*90,(k+1)*90,n) for k,(x,y) in enumerate([(1,1),(-1,1),(-1,-1),(1,-1)])],[])
def solid(c,name,p,path,h,m,link=None):
    n=len(path)
    return mesh(c,name,[(x,y,z) for z in (-h/2,h/2) for x,y in path],[tuple(reversed(range(n))),tuple(range(n,n*2))]+[(i,(i+1)%n,n+(i+1)%n,i+n) for i in range(n)],m,p,link)
def fillet(o,size,n=5):
    if size:
        b=o.modifiers.new('Rounded edge','BEVEL');b.width=size;b.segments=n;b.limit_method='ANGLE';b.angle_limit=rad(26);b.harden_normals=True
        w=o.modifiers.new('Normals','WEIGHTED_NORMAL');w.keep_sharp=True
    return o
def box(c,name,x,y,z,w,h,d,r,m,b=0,link=None):
    return fillet(solid(c,name,(x,y,z),rr(w,h,r),d,m,link),b)
def cut(o,tool):
    bpy.context.view_layer.objects.active=o
    mod=o.modifiers.new('Machine well','BOOLEAN');mod.operation='DIFFERENCE';mod.solver='EXACT';mod.object=tool
    bpy.ops.object.modifier_apply(modifier=mod.name);erase(tool)
def line(c,n,path,r,m,link=None,closed=False):
    cu=bpy.data.curves.new(n,'CURVE');cu.dimensions='3D';cu.bevel_depth=r;cu.bevel_resolution=4;cu.use_fill_caps=True
    seg=cu.splines.new('POLY');seg.points.add(len(path)-1)
    for a,p in zip(seg.points,path):a.co=(*p,1)
    seg.use_cyclic_u=closed
    ob=bpy.data.objects.new(n,cu);c.objects.link(ob);ob.parent=link;cu.materials.append(m);return ob
def circle(x,y,r,n=40):return arc(x,y,r,0,360,n)[:-1]
def font(s):
    f=bpy.data.fonts.load('/System/Library/Fonts/'+s); f.pack();return f
bold=bpy.data.fonts['Arial Bold'];reg=bpy.data.fonts['Arial Regular']
mono=font('Supplemental/Courier New Bold.ttf')
def label(c,string,p,h,m=white,f=bold,link=None,width=0,align='center',name=None):
    cu=bpy.data.curves.new(name or string,'FONT');cu.body=string;cu.font=f;cu.resolution_u=12
    ob=bpy.data.objects.new(name or string,cu);c.objects.link(ob);ob.parent=link;cu.materials.append(m)
    bpy.context.view_layer.update()
    lo,hi=Vector(ob.bound_box[0]),Vector(ob.bound_box[6])
    sy=h/(hi.y-lo.y);sx=width/(hi.x-lo.x) if width else sy
    ob.scale=(sx,sy,1)
    ob.location=(p[0]-(lo.x if align=='left' else (lo.x+hi.x)/2)*sx,p[1]-(lo.y+hi.y)/2*sy,p[2])
    return ob
# Reuse the previous complete mechanism. Only change its mounting and the outer enclosure.
for ob in list(fixture.objects):
    if abs(ob.location.x)>4:erase(ob)
badge=parent(controls,'Enamel nameplate',(195,-102.25,.2),-math.degrees(math.atan(.16)),(17,17,9))
for o in fixture.objects:
    o.parent=badge;o.location.y+=2.63;o.location.z+=.051
pitch=-77
for c in [bed,roll,rule]:
    group=parent(controls,c.name.split('|')[1]+' • mounting',(195,-73.9,-23.2),pitch,(27.63,22.93,22.93))
    for ob in list(c.objects):
        if ob.parent:continue
        ob.parent=group
        if c in (roll,rule):ob.location.z-=.515
for o in list(bed.objects):
    if o.name.startswith(('Cradle cavity','Bed rib','End wall')):erase(o)
    elif o.name.startswith('End bracket'):
        o.location.y=.421;o.scale.y=.532
    elif o.location.y<-.8 and abs(o.location.x)>6.4:erase(o)
for o in list(roll.objects):
    if abs(o.location.x)>7:erase(o)
    elif o.name.startswith('Platen spindle'):o.scale.z*=.77
car=bpy.data.objects['CARRIER  |  Move X']
car.parent=parent(controls,'Carrier • screen datum',(195,-73.9,-23.2),pitch,(22.93,)*3)
car.location.x=-1.82
car.constraints[0].owner_space='LOCAL'
car.constraints[0].min_x=-5.62;car.constraints[0].max_x=5.62
ball=bpy.data.objects['TYPEBALL  /  Rotate me']
# Keep the relief legible at a 390 pt display width. Darken the T's bevel slightly.
t_key=next(o for o in bpy.data.objects if o.name.startswith('Type  T '))
t_key.data.materials[0]=mat('51 • Ink shoulder',(.04,.033,.026),.43,.32)
for prefix,factor in [('01 •',.62),('02b •',.51),('03 •',.49)]:
    m=material(prefix);tree=m.node_tree;b=tree.nodes['Principled BSDF'].inputs[0]
    a=b.links[0].from_socket
    mix=tree.nodes.new('ShaderNodeMixRGB');mix.location=(-210,540);mix.blend_type='MULTIPLY'
    mix.inputs[0].default_value=1;mix.inputs[2].default_value=(factor,factor,factor,1)
    tree.links.new(a,mix.inputs[1]);tree.links.new(mix.outputs[0],b)
# Split the shared nickel after its original tint is set. Keep hardware and
# the inked T untouched. The microtexture is in the ball's local space.
def typeball_finish():
    shared=material('01 •')
    shell=shared.copy();shell.name='53 • Typeball / satin nickel'
    for o in ball.children_recursive:
        for slot in o.material_slots:
            if slot.material==shared:slot.material=shell
    # Nickel panels, blasted type faces, glyph edges, recessed grooves.
    for m,metal,rough,spec,depth,scale,tint in [
        (shell,             .775,.418,.35, .00192,140,.48),
        (material('02a •'),.835,.515,.355,.00193,148,None),
        (material('02b •'),.850,.404,.365,.00110,204,.457),
        (material('03 •'), .820,.442,.375,.00098,209,.446)]:
        m.metallic=metal;m.roughness=rough
        tree=m.node_tree;nodes=tree.nodes
        bs=nodes['Principled BSDF']
        bs.inputs['Metallic'].default_value=metal
        bs.inputs['Roughness'].default_value=rough
        bs.inputs['Specular IOR Level'].default_value=spec
        nodes['Bump'].inputs['Distance'].default_value=depth
        noise=nodes['Noise Texture'];noise.inputs['Scale'].default_value=scale
        color=bs.inputs['Base Color'].links[0].from_node
        if tint is not None:
            color.inputs[2].default_value=(tint,tint,tint,1)
            color.location=(-245,550)
        # Very subtle tonal variation breaks up the highlight at macro scale.
        nodes['Texture Coordinate'].location=(-1220,-35)
        noise.location=(-970,-55);nodes['Bump'].location=(-450,-140)
        nodes['Ambient Occlusion'].location=(-970,555)
        nodes['Math'].location=(-735,550)
        nodes['Mix (Legacy)'].location=(-495,550)
        bs.location=(272,200);nodes['Material Output'].location=(660,200)
        stipple=nodes.new('ShaderNodeValToRGB');stipple.location=(-690,135)
        specular_detail=stipple.color_ramp.elements
        for point,val in zip(specular_detail,(.79,1.21)):
            point.color=(val,val,val,1)
        coat=nodes.new('ShaderNodeMixRGB');coat.blend_type='MULTIPLY'
        coat.label='Fine bead blast';coat.location=(8,380);coat.inputs[0].default_value=1
        tree.links.new(noise.outputs['Fac'],stipple.inputs[0])
        tree.links.new(color.outputs[0],coat.inputs[1])
        tree.links.new(stipple.outputs[0],coat.inputs[2])
        tree.links.new(coat.outputs[0],bs.inputs['Base Color'])
typeball_finish()
ball.rotation_quaternion=Quaternion((1,0,0),rad(8))@Quaternion((0,0,1),rad(12))
# In virtual screen coordinates, camera looks down -Z. Top of keyboard is y=0.
shell=box(body,'One piece stamped shell',195,-164.65,-3,390,329.3,6,19,red)
def opening(n,x,y,w,d,r):
    cut(shell,box(body,n,x,y,-28,w,d,106,r,inside))
opening('Mechanism',195,-67.5,368,53,9.5)
opening('Paper',195,-21.0,369,30.6,9)
opening('Keyboard',195,-211.10,372.7,203.4,8.8)
fillet(shell,1.79,8)
# A second inset deck is drilled for the 32 individual switches.
deck=box(body,'Switch mounting plate',195,-211.1,-2.35,378,209,4.1,9,red)
# Case wraps towards the phone's lower edge.
for side in (-1,1):
    box(body,'Side of housing',195+side*191.6,-165,-65,5.7,297,125,2,red,1)
box(body,'Front return',195,-325,-73,350,7,118,3.25,red,1.4)
# The lower cross section rolls under the last row, leaving room for the gesture area.

box(body,'Lower shadow',195,-314.55,-9.6,390,41.32,15,19,inside,2.96)
swap[inside]=sand
box(body,'Lower casting',195,-167.5,-128,378,318,11,19,inside,2)
box(body,'Bed lining',195,-76,-113,388,90,4,12,shade,.8)
box(body,'Black felt',195,-210.6,-7,381,211,4,12,shade,.8)
box(body,'Paper seat',195,-21,-3.75,376,32,2.4,8,inside)
box(body,'Front of escapement',195,-103,-30,381,9,51,2,inside)
# Scale and two adjustable margin stops either side of the nameplate
for side in (-1,1):
    x=195+side*98
    box(fixture,'Recess for margin rail',x,-102.05,.03,157,4.65,.44,.96,inside,.16)
    box(fixture,'Margin rail',x,-102.05,.46,156.3,3.85,.73,.72,steel,.22)
    box(fixture,'Bright return',x,-103.45,.86,155.75,.66,.26,.24,bright,.09)
    for j in range(51):
        box(fixture,'Graduation',x+(j-25)*3,-101.1-.315*(j%5==0),.85,.28,1.71 if j%5==0 else 1.08,.1,.08,shade)
    x=195+side*127
    fillet(solid(fixture,'Margin stop',(x,-102,1.24),[(-3.1,-3.15),(3.1,-3.15),(3.1,.8),(0,3.73),(-3.1,.8)],1.78,utility),.42)
    box(fixture,'Index',x,-102.6,2.17,1.2,2.9,.13,.25,scarlet)

# Every XY section is a concentric rounded rectangle. Only Z controls draft.
FACE_Y=0.
CAP_H=43.9
FACE_INSET=11.6
FACE_H=CAP_H-FACE_INSET
SEAT_Z=12.4
FOOT_Z=-1.06
BASE_INSET=0.0
SHOULDER_INSET=7.2
SHOULDER_Z=10.37
def dish(x,y,w):
    return SEAT_Z+1.10*(2*x/(w-FACE_INSET))**2+.79*(2*y/FACE_H)**2
def contour(w,h,r):
    # Keep the correspondence between the corner arcs and the straight runs
    # on every section so the sidewalls and the concave crown join smoothly.
    outline=rr(w,h,r)
    for i,(x,y) in enumerate(outline):
        xx,yy=outline[(i+1)%len(outline)]
        steps=21 if (i+1)%11==0 else 1
        for j in range(steps):
            yield (x+(xx-x)*j/steps,y+(yy-y)*j/steps)
def cap(c,n,w,m,k):
    v=[];f=[]
    def ring(inset,r,z,curve=0,scale=1):
        start=len(v)
        for x,y in contour((w-inset)*scale,(CAP_H-inset)*scale,r*scale):
            v.append((x,y,z+curve*(dish(x,y,w)-SEAT_Z)))
        count=len(v)-start
        if start:
            for i in range(count):
                a=start+i;b=start+(i+1)%count
                f.append((a-count,b-count,b,a))
        return count
    # The widest ring is the foot at the switch. Above its small bottom
    # fillet, each horizontal section narrows in both X and Y as Z rises.
    ng=ring(1.08,5.30,FOOT_Z)
    ring(.55,5.46,-1.)
    ring(.22,5.56,-.85)
    ring(.045,5.61,-.63)
    ring(BASE_INSET,5.62,-.42)
    ring(.07,5.60,-.16)
    for z in (0.,2.,4.,6.,8.,9.5,SHOULDER_Z):
        d=(z+.16)/(SHOULDER_Z+.16)
        ring(.07+(SHOULDER_INSET-.07)*d,5.60-1.24*d,z)
    ring(7.55,4.29,10.89,.105)
    ring(7.97,4.19,11.40,.265)
    ring(8.49,4.05,11.86,.46)
    ring(9.05,3.92,12.20,.69)
    ring(9.68,3.82,12.39,.865)
    ring(10.35,3.72,12.48,.967)
    ring(11.01,3.63,12.458,.996)
    for i in range(17):
        ring(FACE_INSET,3.55,SEAT_Z,curve=1,scale=1-i/17)
    mid=len(v);v.append((0,FACE_Y,SEAT_Z))
    for i in range(ng):f.append((mid-ng+i,mid-ng+(i+1)%ng,mid))
    f.append(tuple(reversed(range(ng))))
    ob=mesh(c,n,v,f,m,link=k,smooth=True)
    ob['foot_z']=FOOT_Z;ob['shoulder_z']=SHOULDER_Z
    ob.data.materials.append(skirt)
    for face in ob.data.polygons[:ng*3]:face.material_index=1
    return ob

# Uncoated moulded ABS with fine stipple on both the face and skirt.
def matte(m,rough=.635):
    tree=m.node_tree;nodes=tree.nodes;connect=tree.links.new
    bs=nodes['Principled BSDF']
    m.roughness=rough;m.metallic=0
    for k,v in [('Coat Weight',0),('Roughness',rough),('Metallic',0),('Specular IOR Level',.225)]:
        bs.inputs[k].default_value=v
    grain=next(n for n in nodes if n.type=='TEX_NOISE')
    grain.inputs['Scale'].default_value=1.64
    grain.noise_dimensions='4D'
    variation=nodes.new('ShaderNodeObjectInfo');variation.location=(-865,-375)
    connect(variation.outputs['Random'],grain.inputs['W'])
    grain.inputs['Detail'].default_value=2.4
    bump=next(n for n in nodes if n.type=='BUMP')
    bump.inputs['Strength'].default_value=.52
    bump.inputs['Distance'].default_value=.145
    base=bs.inputs['Base Color'];col=tuple(base.default_value)
    pigment=nodes.new('ShaderNodeValToRGB');pigment.location=(-300,350)
    for e,f in zip(pigment.color_ramp.elements,[.74,1.26]):
        e.color=(*(q*f for q in col[:3]),1)
    connect(grain.outputs['Fac'],pigment.inputs[0])
    # Occlusion close to the socket. Keep the sloping face lit by the scene.
    pigment.location=(-680,350)
    ao=nodes.new('ShaderNodeAmbientOcclusion');ao.location=(-640,675)
    ao.samples=8;ao.inputs['Distance'].default_value=4.4
    shadow=nodes.new('ShaderNodeMixRGB');shadow.location=(-342,520);shadow.blend_type='MULTIPLY'
    shadow.inputs[0].default_value=.58
    connect(pigment.outputs[0],shadow.inputs[1]);connect(ao.outputs['Color'],shadow.inputs[2])
    connect(shadow.outputs[0],base)
for m in (vanilla,cherry,navy,coral,dark,utility,skirt,umber):matte(m)
for m in (white,denim,bone,rust):
    bs=m.node_tree.nodes['Principled BSDF'];bs.inputs['Roughness'].default_value=.645
    bs.inputs['Specular IOR Level'].default_value=.19
def icon(c,n,paths,x,y,z,thick,m,k=None,curve=None):
    for path in paths:
        close=path[0]==path[-1]
        coords=[]
        for a,b in path:
            coords.append((x+a,y+b,z if not curve else curve(x+a,y+b)))
        line(c,n,coords,thick,m,k,close)
        if not close:
            for p in [coords[0],coords[-1]]:
                # Rounded end to every printed stroke.
                line(c,n,[p,(p[0]+.001,p[1],p[2])],thick,m,k)
def loop(path):return path+[path[0]]
def shift():return [loop([(-9.25,-.42),(0,8.88),(9.25,-.42),(4.81,-.42),(4.81,-7.8),(-4.81,-7.8),(-4.81,-.42)])]
def delete():
    return [loop([(-11,0),(-5.1,-7.48)]+arc(8,-5.4,2.08,-90,0,5)+arc(8,5.4,2.08,0,90,5)+[(-5.1,7.48)]),[(-1.13,3.08),(5,-3.08)],[(-1.13,-3.08),(5,3.08)]]
def globe():
    return [loop(circle(0,0,8.26)),loop([(x*.464,y) for x,y in circle(0,0,8.26)]),[(-8.2,0),(8.2,0)]]+[[((j-8)*.86,s*(4.54+.52*((j-8)/8)**2)) for j in range(17)] for s in (-1,1)]
def enter():return [[(-4,-8.33),(-10.62,-1.86),(-4,4.62)], [(-10.35,-1.86)]+arc(7,1.14,3,-90,0)+[(10,7.61)]]
def key(c,name,x,y,w,i):
    k=parent(c,'%02d  /  %s'%(i,name),(x,-y,0))
    k['foot_width']=w-BASE_INSET;k['foot_depth']=CAP_H-BASE_INSET;k['shoulder_width']=w-SHOULDER_INSET;k['shoulder_depth']=CAP_H-SHOULDER_INSET
    k['crown_height']=SEAT_Z;k['width_pt']=w;k['row_pitch_pt']=51.;k['center_x_pt']=x;k['center_y_pt']=y
    cut(deck,solid(body,'Switch',(x,-y,-1.5),rr(w+1.94,CAP_H+1.94,6.43),9,shade))
    accent=i-1 in {0,9,10,11,18,19,27,28,29}
    face=cap(c,'Keycap  /  '+name,w,cherry if name=='Return' else (utility if len(name)>1 and name!='Space' else dark),k)
    override[face.name]={0:coral if name=='Return' else navy if accent else vanilla,
                         1:umber if name=='Return' else skirt if accent else sand}
    legend=rust if name=='Return' else white
    label2=bone if name=='Return' or accent else denim
    cutout=fillet(solid(c,'Socket',(0,0,FOOT_Z-2.21),rr(w+3.15,CAP_H+3.15,6.8),4.42,shade,k),.46)
    override[cutout.name]={0:sleeve}
    if name=='Space':return
    if name in ('Shift','Delete','Globe','Return'):
        p,t={'Shift':(shift,1.08),'Delete':(delete,1.02),'Globe':(globe,.765),'Return':(enter,1.14)}[name]
        icon(c,name,p(),0,FACE_Y-.24,SEAT_Z,t,legend,k,lambda a,b:dish(a,b-FACE_Y,w)-.11)
    else:
        ob=label(c,name,(0,FACE_Y+.10,SEAT_Z+.05),12.9 if name=='123' else 14.45,legend,bold,k)
        # Project each legend into the same curved surface as the keycap.
        me=bpy.data.meshes.new_from_object(ob.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        pos=ob.location.copy();sc=ob.scale.copy();erase(ob)
        ob=bpy.data.objects.new('Inlay  /  '+name,me);c.objects.link(ob);ob.parent=k
        if not me.materials:me.materials.append(white)
        bm=bmesh.new();bm.from_mesh(me)
        for q in bm.verts:
            q.co.x=q.co.x*sc.x+pos.x;q.co.y=q.co.y*sc.y+pos.y
        bmesh.ops.remove_doubles(bm,verts=list(bm.verts),dist=.0001)
        bmesh.ops.subdivide_edges(bm,edges=[e for e in bm.edges if e.calc_length()>1.8],cuts=4,use_grid_fill=True)
        for q in bm.verts:q.co.z=dish(q.co.x,q.co.y-FACE_Y,w)+.046
        bm.to_mesh(me);bm.free();me.update()
    if name in ['F','J']:
        dot=box(c,'Touch bar',0,FACE_Y-12.52,SEAT_Z+.50,7.6,1.19,1.04,.58,dark,.39,k)
        override[dot.name]={0:vanilla}
    for item in k.children:
        if item.data and item.data.materials and item.data.materials[0]==legend:override[item.name]={0:label2}
rows=[list('QWERTYUIOP'),list('ASDFGHJKL'),['Shift',*'ZXCVBNM','Delete'],['123','Globe','Space','Return']]
weights=[[1]*10,[1]*9,[1.5]+[1]*7+[1.5],[1.4,1.1,5,2.5]]
column=390*.93/9.88; gap=.12*column
for r,b in enumerate(rows):
    x=(390-column*10)/2+(.5*column if r==1 else 0)
    for name,wt in zip(b,weights[r]):
        key(rowset[r],name,x+column*wt*.5,134.6+r*51,column*wt-gap,sum(map(len,rows[:r]))+b.index(name)+1)
        x+=wt*column
fillet(deck,.62,4)
# Short-range occlusion is restricted to the switch plate.
def plate_material(src):
    m=src.copy();m.name=src.name+' / under keys'
    nodes=m.node_tree.nodes;connect=m.node_tree.links.new
    ao=nodes.new('ShaderNodeAmbientOcclusion');ao.location=(-655,440)
    ao.samples=5;ao.inputs['Distance'].default_value=4.6
    base=nodes['Principled BSDF'].inputs['Base Color']
    mix=nodes.new('ShaderNodeMixRGB');mix.location=(-325,450)
    mix.inputs[1].default_value=(*(x*.065 for x in base.default_value[:3]),1)
    mix.inputs[2].default_value=base.default_value
    shade_curve=nodes.new('ShaderNodeMath');shade_curve.operation='POWER'
    shade_curve.inputs[1].default_value=.82;shade_curve.location=(-470,600)
    connect(ao.outputs['AO'],shade_curve.inputs[0]);connect(shade_curve.outputs[0],mix.inputs[0]);connect(mix.outputs[0],base)
    return m
plate_red=plate_material(red)
deck.data.materials[0]=plate_red
swap[plate_red]=plate_material(beige)
# Candidate bar, with familiar input-mode and appearance controls.
box(bar,'Cream paper roll',195,-21,-2.08,373.4,33,1.86,8.9,stock,.6)
for j,(x,string) in enumerate([(80,'IBM'),(163.5,'Selectric'),(278,'Typewriter')]):
    label(bar,string,(x,-21,-1.04),9.8 if j!=2 else 12.35,black,mono)
for x in (51,110,217,339):
    box(bar,'Hairline',x,-21,-1.075,.59,16.3,.095,.26,hair)
for a in (-1,1):
    for b in (-1,1):
        icon(bar,'Menu',[loop(rr(6.41,6.41,1.16))],31+a*4.74,-21+b*4.74,-1.06,.91,black)
palette=arc(0,0,9.01,-110,-347,32)+[(8.09,-1.56),(5.61,-2.41),(3.23,-2.19),(1.45,-3.52),(1.42,-5.28),(2.59,-7.04),(1.86,-8.42),(.29,-9.01)]
icon(bar,'Palette',[loop(palette)],358,-21,-1.08,.88,black)
for x,y in [(-4.88,-1.83),(-4.23,3.03),(.16,5.38),(4.93,3.48)]:
    box(bar,'Enamel',358+x,-21+y,-1.04,2.62,2.62,.104,1.31,black)
# Neutral front studio with broad top reflection on all enamel and metal.
def area(n,p,s,power,tint,target=(195,-150,0)):
    a=bpy.data.lights.new(n,'AREA');a.energy=power;a.color=tint;a.shape='RECTANGLE';a.size,a.size_y=s
    o=bpy.data.objects.new(n,a);lightset.objects.link(o);o.location=p;o.rotation_euler=(Vector(target)-o.location).to_track_quat('-Z','Y').to_euler()
# A broad directional key casts consistent shadows to screen right and down.
key_light=bpy.data.lights.new('Upper left • daylight','SUN')
key_light.energy=3.19;key_light.color=(1,.947,.871);key_light.angle=rad(23)
lamp=bpy.data.objects.new(key_light.name,key_light);lightset.objects.link(lamp)
lamp.location=(-125,253,1000)
lamp.rotation_euler=Vector((.32,-.46,-1)).to_track_quat('-Z','Y').to_euler()
area('Soft fill',(276,-196,507),(668,671),599000,(.946,.978,1))
area('Rail silk',(68,121,142),(446,36),226000,(1,.976,.924),(195,-72,-23))
area('Platen reflection',(161,-68,196),(365,32),74000,(.9,.95,1),(195,-74,-21))
def cam(n,p,width,target=None):
    d=bpy.data.cameras.new(n);d.type='ORTHO';d.ortho_scale=width;d.clip_end=4000
    o=bpy.data.objects.new(n,d);lightset.objects.link(o);o.location=p
    if target:o.rotation_euler=(Vector(target)-o.location).to_track_quat('-Z','Y').to_euler()
    return o
macro=cam('05 • Satin nickel',(153.265,-67.5,770),101)
front=cam('01 • Keyboard',(195,-167.5,770),390)
screen=cam('02 • 390 × 844',(195,87,770),844)
# Editor outside the keyboard. Visible to the camera only, with no contribution to the studio.
def flat(name,val):
    m=mat(name,val)
    nt=m.node_tree;em=nt.nodes.new('ShaderNodeEmission');em.inputs[0].default_value=(*val,1)
    nt.links.new(em.outputs[0],nt.nodes['Material Output'].inputs[0]);return m
paper=flat('Display • Paper',(5.1,5.1,5.1));ink=flat('Display • Text',(.022,.024,.026))
muted=flat('Display • Date',(.225,.225,.221));gold=flat('Display • Brass',(.77,.36,.001))
blackout=flat('Display • Home',(.002,.002,.002))
box(doc,'Paper',195,196,-163,429,1095,2,1,paper)
def ui(n,x,y,w,h,r,m=ink):
    return box(doc,n,x,509-y,12,w,h,.22,r,m)
def glyph(name,x,y,h,f=reg,m=ink,left=False):
    return label(doc,name,(x,509-y,12.31),h,m,f,align='left' if left else 'center')
def pen(name,x,y,paths,r=.92,m=ink):
    icon(doc,name,paths,x,509-y,12.1,r,m)
glyph('9:41',52,25,11.8,bold,blackout)
for j in range(4):ui('Signal',290+4.4*j,29.9-(4.6+2.25*j)/2,3.3,4.6+2.25*j,1,blackout)
for i in (5.83,9.42):pen('Wi-Fi',319,30.3,[arc(0,0,i,46,134)],1.15,blackout)
ui('Wi-Fi',319,28.6,3.3,3.3,1.6,blackout)
pen('Battery',348,25,[loop(rr(23.2,11.3,3.35))],.54,muted)
ui('Battery',348,25,19.6,7.9,1.92,blackout);ui('Terminal',361.3,25,1.4,4.1,.67,muted)
pen('Back',22,72,[[(3.5,8.5),(-4.8,0),(3.5,-8.5)]],1.48,gold)
glyph('Notes',34,72,12.0,reg,gold,True)
pen('Share',278,72,[[(4,3.2),(8,3.2),(8,-9.5),(-8,-9.5),(-8,3.2),(-4,3.2)],[(0,-2.2),(0,11)],[(-4.5,6.5),(0,11),(4.5,6.5)]],.92,gold)
pen('Options',314,72,[loop(circle(0,0,9.69))],.96,gold)
for j in range(3):ui('Dot',309.7+j*4.3,72,2.3,2.3,1.15,gold)
glyph('Done',355,72,12.1,bold,gold)
glyph('December 15, 2026 at 9:41 AM',195,113,11.15,reg,muted)
glyph('First draft',22,156,21,bold,ink,True)
sample=glyph('IBM Selectric T',22,196,12.35,reg,ink,True)
bpy.context.view_layer.update()
ui('Insertion point',22+sample.dimensions.x+2.05,196,2.2,21,1.0,gold)
ui('Home indicator',195,831,129,4.62,2.31,blackout)
for o in doc.objects:
    o.visible_shadow=False;o.visible_diffuse=False;o.visible_glossy=False
    o.visible_transmission=False;o.visible_volume_scatter=False
for m in [paper,ink,muted,gold,blackout]:
    m.cycles.emission_sampling='NONE'

S.camera=front
S.view_settings.exposure=.53
S.render.engine='CYCLES';S.cycles.samples=48 if final else 10
S.cycles.use_denoising=True;S.cycles.max_bounces=5;S.cycles.diffuse_bounces=2
S.cycles.adaptive_threshold=.018 if final else .135
S.render.film_transparent=False
S.render.resolution_percentage=100
S.render.image_settings.file_format='PNG'
S.render.filepath='//Cherry-Keyboard.png'
S.render.resolution_x=1170;S.render.resolution_y=1005
for scr in bpy.data.screens:
    for area_ui in scr.areas:
        if area_ui.type=='VIEW_3D':
            sp=area_ui.spaces.active;sp.camera=front;sp.region_3d.view_perspective='CAMERA';sp.region_3d.view_camera_zoom=7
            sp.clip_end=5000;sp.region_3d.view_location=(195,-168,0);sp.region_3d.view_distance=520
            sp.shading.color_type='MATERIAL';sp.overlay.show_overlays=False
bpy.ops.object.select_all(action='DESELECT')
bpy.context.view_layer.objects.active=car
bpy.context.preferences.filepaths.save_version=0
# Each colourway has its own Blender scene with shared geometry and local material slots.
S.name='02 • Cherry'
other=bpy.data.scenes.new('01 • Ivory')
def copylayer(source,dst):
    has=any(ob.name in override or (hasattr(ob.data,'materials') and any(m in swap for m in ob.data.materials)) for ob in source.all_objects)
    if not has:
        dst.children.link(source);return
    target=collection_for(dst,source.name+' • Ivory')
    copies={}
    for o in source.objects:
        q=o.copy();target.objects.link(q);copies[o]=q
        for idx,slot in enumerate(q.material_slots):
            repl=override.get(o.name,{}).get(idx,swap.get(slot.material))
            if repl:
                slot.link='OBJECT';slot.material=repl
    for o,q in copies.items():
        if o.parent in copies:q.parent=copies[o.parent]
    for c in source.children:copylayer(c,target)
def collection_for(dst,n):
    child=bpy.data.collections.new(n);dst.children.link(child);return child
for c in S.collection.children:copylayer(c,other.collection)
other.world=S.world;other.camera=S.camera;other.render.engine='CYCLES'
other.view_settings.view_transform=S.view_settings.view_transform;other.view_settings.look=S.view_settings.look
other.view_settings.exposure=S.view_settings.exposure;other.render.resolution_percentage=100;other.render.resolution_x=1170;other.render.resolution_y=1005
other.render.filepath='//Ivory-Keyboard.png';S.render.filepath='//Cherry-Keyboard.png'
for attr in ('use_denoising','max_bounces','diffuse_bounces','samples','adaptive_threshold','device'):setattr(other.cycles,attr,getattr(S.cycles,attr))
bpy.context.window.scene=other
for sc in (S,other):
    sc['Portrait']='390 x 844 pt / 3x'
    sc['Keybed']='32 keys; pitch 51 pt; widths as in SelectricLayout.Keybed'
    sc['Window']='368 x 53 pt'
    sc['Profile']='Wide foot, narrow crown along +Z. See 03 • Keycap profile for W.'
    sc.render.image_settings.color_mode='RGB'
    assert len([o for o in sc.objects if 'width_pt' in o]) == 32
# Two actual W keys, photographed from -X. The render uses linked mesh data,
# unchanged dimensions and the same light objects as the two main scenes.
profile=bpy.data.scenes.new('03 • Keycap profile')
display=collection_for(profile.collection,'17  |  W • two finishes')
profile.render.engine='CYCLES';profile.world=S.world
profile.view_settings.view_transform=S.view_settings.view_transform
profile.view_settings.look=S.view_settings.look;profile.view_settings.exposure=S.view_settings.exposure
for attr in ('use_denoising','max_bounces','diffuse_bounces','samples','adaptive_threshold','device'):
    setattr(profile.cycles,attr,getattr(S.cycles,attr))
for ob in lightset.objects:
    if ob.type=='LIGHT': display.objects.link(ob)
for src,dy in [(other,26.4),(S,-26.4)]:
    k=next(i for i in src.objects if i.name.startswith('02  /  W'))
    link=parent(display,src.name+' • W',(195,-205+dy,0))
    angled=parent(display,src.name+' • W angled',(195,-66+dy*.84,0))
    angled.rotation_euler.z=-pi/2
    for original in k.children:
        if original.name.startswith(('Keycap','Inlay')):
            new=original.copy();new.parent=link;display.objects.link(new)
            assert new.data==original.data
            sample=original.copy();sample.parent=angled;display.objects.link(sample)
paperstone=mat('52 • Studio sweep',(.465,.44,.404),.72,0,.003)
# A continuous cyclorama bends away beneath the front edge of the two keys.
path=[(-135,FOOT_Z-35),(-42,FOOT_Z-5.0)]+arc(-24,FOOT_Z-32,32,121,90,20)+[(60,FOOT_Z)]+arc(60,FOOT_Z+30,30,-90,0,36)[1:]+[(90,104)]
v=[(x+195,y-205,z) for x,z in path for y in (-300,300)]
f=[(j,j+2,j+3,j+1) for j in range(0,len(v)-2,2)]
mesh(display,'Sweep',v,f,paperstone,smooth=True)
def profile_cam(name,p,scale,target):
    camera=bpy.data.cameras.new(name)
    camera.type='ORTHO';camera.ortho_scale=scale;camera.clip_end=1750
    o=bpy.data.objects.new(name,camera);display.objects.link(o);o.location=p
    o.rotation_euler=(Vector(target)-o.location).to_track_quat('-Z','Y').to_euler()
    return o
side=profile_cam('03 • Orthographic side',(-250,-205,6.5),114,(195,-205,6.5))
oblique=profile_cam('04 • Shoulder',(-197,-185,161),106,(195,-66,6.5))
profile.camera=side;profile.render.resolution_percentage=100
profile.cycles.samples=72 if final else 10
profile.cycles.adaptive_threshold=.012 if final else .09
profile.render.resolution_x=1800;profile.render.resolution_y=600
profile.render.image_settings.file_format='PNG';profile.render.image_settings.color_mode='RGB'
profile.render.filepath='//Side.png'
if final:bpy.ops.wm.save_as_mainfile(filepath=str(D/'Keyboard.blend'),compress=True,relative_remap=False)
shots=[(macro,'Typeball',1212,720),(front,'Keyboard',1170,1005),(screen,'Phone',1170,2532)]
for scene,variant in [(other,'Ivory'),(S,'Cherry')]:
    for camera,name,w,h in shots:
        if mode=='mock' and (name!='Phone' or variant!='Ivory'):continue
        if mode not in ('final','satin','mock') and mode!=name and not(mode in ('draft',variant) and name=='Keyboard'):continue
        if mode in ('Ivory','Cherry') and mode!=variant:continue
        bpy.context.window.scene=scene
        scene.cycles.samples=(64 if camera==macro else 48) if final else 12
        scene.camera=camera;scene.render.resolution_x=w if final else int(w*2/3);scene.render.resolution_y=h if final else int(h*2/3)
        scene.render.filepath=str(D/(variant+'-'+name+'.png')) if final else '/tmp/ct-phone-'+variant+'-'+name+'.png'
        bpy.ops.render.render(write_still=True,scene=scene.name)

if mode in ('draft','final','profile'):
    bpy.context.window.scene=profile
    for lens,n,h in [(side,'Side',600),(oblique,'Oblique',890)]:
        profile.camera=lens
        profile.render.resolution_x=1800 if final else 900
        profile.render.resolution_y=h if final else h//2
        profile.render.filepath=str(D/(n+'.png')) if final else '/tmp/ct-phone-'+n+'.png'
        bpy.ops.render.render(write_still=True,scene=profile.name)

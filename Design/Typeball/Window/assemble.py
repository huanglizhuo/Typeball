"""Generate the Selectric mechanical window in Blender 5.3.
From this folder run Blender -b ../Typeball.blend --python-exit-code 1 -P assemble.py -- final
"""
import bpy, bmesh, math, sys
from math import pi, sin, cos, radians as rad, atan, sqrt
from mathutils import Vector, Quaternion
from pathlib import Path
D=Path(__file__).resolve().parent
mode=sys.argv[-1]
final=mode=='final'
S=bpy.context.scene
S.name='Selectric  /  Cherry red'
old=bpy.data.collections['02  |  STUDIO']
for ob in list(old.objects): bpy.data.objects.remove(ob,do_unlink=True)
bpy.data.collections.remove(old)
S.world=bpy.data.worlds.new('Studio | daylight')
S.world.color=(.16,.17,.19)
def coll(name):
    c=bpy.data.collections.new(name);S.collection.children.link(c);return c
case=coll('02  |  Cherry housing')
trim=coll('03  |  Badge and controls')
bed=coll('04  |  Chassis and track')
roll=coll('05  |  Platen and paper bail')
scale=coll('06  |  Graduated rule')
truck=coll('07  |  Carrier and pivots')
tape=coll('08  |  Ribbon and guide')
studio=coll('09  |  Lighting and lenses')
def empty(c,name,pos,parent=None):
    o=bpy.data.objects.new(name,None);c.objects.link(o)
    o.empty_display_type='PLAIN_AXES';o.empty_display_size=.28;o.parent=parent;o.location=pos
    return o
car=empty(truck,'CARRIER  |  Move X',(-1.95,0,0))
car['Travel']='Move horizontally between -4.35 and 4.35. Local dimensions in 14 mm units.'
limit=car.constraints.new('LIMIT_LOCATION')
limit.use_min_x=limit.use_max_x=True;limit.min_x=-4.35;limit.max_x=4.35
axle=empty(roll,'PLATEN  |  Rotate X',(0,2.17,.0))
typeball=bpy.data.objects['TYPEBALL  /  Rotate me']
typeball.parent=car
typeball.rotation_mode='QUATERNION'
typeball.rotation_quaternion=Quaternion((1,0,0),rad(-7.0))@Quaternion((0,0,1),rad(11))
def mat(name,c,m,r,grain=0,rate=135,coat=0,aniso=0):
    a=bpy.data.materials.new(name);a.diffuse_color=(*c,1)
    if a.node_tree is None:a.use_nodes=True
    a.metallic=m;a.roughness=r
    tree=a.node_tree;nodes=tree.nodes;links=tree.links
    bs=nodes['Principled BSDF'];bs.inputs['Base Color'].default_value=(*c,1)
    bs.inputs['Metallic'].default_value=m;bs.inputs['Roughness'].default_value=r
    bs.inputs['Coat Weight'].default_value=coat;bs.inputs['Coat Roughness'].default_value=.29
    if aniso:bs.inputs['Anisotropic'].default_value=aniso
    if grain:
        coord=nodes.new('ShaderNodeTexCoord');coord.location=(-810,-100)
        noise=nodes.new('ShaderNodeTexNoise');noise.location=(-540,-100)
        links.new(coord.outputs['Object'],noise.inputs['Vector'])
        noise.inputs['Scale'].default_value=rate; noise.inputs['Detail'].default_value=2.3
        bump=nodes.new('ShaderNodeBump');bump.location=(-225,-75)
        bump.inputs['Distance'].default_value=grain;bump.inputs['Strength'].default_value=.45
        links.new(noise.outputs['Fac'],bump.inputs['Height']);links.new(bump.outputs['Normal'],bs.inputs['Normal'])
    return a
red=mat('10 | Baked cherry lacquer',(.545,.024,.041),.19,.382,.004,105,.24)
redinside=mat('11 | Inside return',(.32,.019,.022),.18,.39,.002,120)
darkred=mat('12 | Panel reveal',(.036,.0028,.004),.24,.49)
black=mat('13 | Carbon black',(.008,.010,.014),.26,.35,.001,148)
rubber=mat('14 | Vulcanised roller',(.014,.017,.022),.06,.56,.0025,228)
satin=mat('15 | Anodised slate',(.073,.085,.107),.74,.335,.0017,150)
blue=mat('16 | Blue black oxide',(.029,.042,.063),.72,.30,.0016,145)
steel=mat('17 | Tempered steel',(.245,.251,.26),.86,.298,.00105,243,aniso=.23)
nickel=bpy.data.materials['01 • Satin nickel']
bright=mat('18 | Polished nickel',(.655,.66,.663),.94,.184,.00025,273,aniso=.19)
darkmetal=mat('19 | Black phosphate',(.045,.048,.05),.8,.39,.002,190)
paint=mat('20 | Warm ivory index',(.86,.823,.705),.14,.40)
scarlet=mat('21 | Vermilion dot',(.84,.038,.012),.22,.30,.0005,110,.27)
bronze=mat('22 | Oil bronze',(.395,.242,.103),.83,.38,.0006,230)
ink=mat('23 | Inked die',(.006,.0055,.005),.16,.475,.0012,248)
web=mat('24 | Carbon ribbon',(.009,.0085,.013),.28,.45,.0024,290)
emblem=mat('25 | Porcelain navy',(.006,.017,.038),.63,.363,.00055,175,.11)
paper=mat('26 | Seamless',(.495,.49,.473),0,.75)
T=next(o for o in bpy.data.objects if o.name.startswith('Type  T '))
T.data.materials[1]=ink
ink.node_tree.nodes['Principled BSDF'].inputs['Specular IOR Level'].default_value=.155
rule=mat('27 | Etched gunmetal',(.057,.064,.076),.85,.42,.0016,253,aniso=.156)
rule.node_tree.nodes['Principled BSDF'].inputs['Specular IOR Level'].default_value=.19
# Keep every moving piece in carriage space. All dimensions below are in assembly coordinates.
def mesh(c,name,verts,faces,material,loc=(0,0,0),bevel=0,rot=(0,0,0),smooth=False,parent=None):
    me=bpy.data.meshes.new(name)
    me.from_pydata(verts,[],faces);me.update()
    ob=bpy.data.objects.new(name,me);c.objects.link(ob)
    ob.parent=parent if parent else (car if c in [truck,tape] else None)
    ob.location=loc;ob.rotation_euler=rot;me.materials.append(material)
    if smooth or bevel:me.polygons.foreach_set('use_smooth',[True]*len(me.polygons))
    if bevel:
        b=ob.modifiers.new('Tool radius','BEVEL');b.width=bevel;b.segments=4 if bevel<.05 else 7;b.limit_method='ANGLE';b.angle_limit=rad(19);b.harden_normals=True
        wn=ob.modifiers.new('Face weighted normals','WEIGHTED_NORMAL');wn.keep_sharp=True;wn.weight=48
    return ob
def cube(c,name,p,d,m,b=.015,rot=(0,0,0),parent=None):
    x,y,z=[a/2 for a in d]
    v=[(-x,-y,-z),(x,-y,-z),(x,y,-z),(-x,y,-z),(-x,-y,z),(x,-y,z),(x,y,z),(-x,y,z)]
    return mesh(c,name,v,[(3,2,1,0),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)],m,p,b,rot,parent=parent)
def correct(o):
    bm=bmesh.new();bm.from_mesh(o.data);bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces));bm.to_mesh(o.data);bm.free()
    return o
def extrusion(c,name,outline,depth,axis,loc,m,b=.0,rot=(0,0,0),parent=None):
    v=[];n=len(outline)
    for e in [-depth/2,depth/2]:
        for u,w in outline:
            v.append({'X':(e,u,w),'Y':(u,e,w),'Z':(u,w,e)}[axis])
    f=[tuple(range(n)),tuple(range(n,2*n))]
    f+=[(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)]
    return correct(mesh(c,name,v,f,m,loc,b,rot,parent=parent))
X=(0,pi/2,0);Y=(pi/2,0,0);Z=(0,0,0)
def cyl(c,name,p,r,l,m,b=.007,rot=X,n=64,parent=None):
    pts=[(r*cos(i*2*pi/n),r*sin(i*2*pi/n)) for i in range(n)]
    ob=extrusion(c,name,pts,l,'Z',p,m,b,rot,parent)
    if not b:
        for face in ob.data.polygons:face.use_smooth=len(face.vertices)==4
    return ob
def pipe(c,name,points,r,m,closed=False,parent=None):
    path=bpy.data.curves.new(name,'CURVE');path.dimensions='3D'
    path.bevel_depth=r;path.bevel_resolution=3;path.use_fill_caps=True
    poly=path.splines.new('POLY')
    poly.points.add(len(points)-1)
    for p,a in zip(poly.points,points):p.co=(*a,1)
    poly.use_cyclic_u=closed
    ob=bpy.data.objects.new(name,path);c.objects.link(ob);ob.parent=parent if parent else (car if c in [truck,tape] else None)
    path.materials.append(m)
    return ob
def rod(c,name,a,b,r,mat,bevel=.009):
    d=Vector(b)-Vector(a)
    return cyl(c,name,(Vector(a)+Vector(b))/2,r,d.length,mat,bevel,d.to_track_quat('Z','Y').to_euler())
def arc(x,y,r,a1,a2,n=12):
    return [(x+r*cos(rad(a1+(a2-a1)*i/n)),y+r*sin(rad(a1+(a2-a1)*i/n))) for i in range(n+1)]
def roundRect(w,d,r):
    return sum([arc(s*(w/2-r),t*(d/2-r),r,k*90,(k+1)*90) for k,(s,t) in enumerate([(1,1),(-1,1),(-1,-1),(1,-1)])],[])
def roller(name,x,r,width,m,b=.009,n=80):
    return cyl(roll,name,(x,0,0),r,width,m,b,X,n,axle)
def screw(c,p,r,m=bright,rot=Y,angle=.36):
    x,y,z=p
    q=Quaternion((1,0,0),rot[0])
    cyl(c,'Countersink',p,r*1.18,r*.31,darkmetal,r*.095,rot,40)
    cyl(c,'Slotted screw',Vector(p)+q@Vector((0,0,r*.22)),r,r*.38,m,r*.105,rot,48)
    cube(c,'Drive',Vector(p)+q@Vector((0,0,r*.412)),(1.45*r,.20*r,.018*r),black,.002,(q@Quaternion((0,0,1),angle)).to_euler())
def label(c,string,p,h,m,rot=Z,style='regular',w=None,thick=.0007):
    cu=bpy.data.curves.new(string,'FONT');cu.body=string;cu.align_x='CENTER';cu.align_y='CENTER'
    cu.size=1;cu.extrude=thick;cu.resolution_u=6
    cu.font=fonts[style]
    ob=bpy.data.objects.new('Mark  /  '+string,cu);c.objects.link(ob)
    ob.location=p;cu.materials.append(m);bpy.context.view_layer.update()
    hh=ob.dimensions.y;ww=ob.dimensions.x
    ob.scale=(w/ww if w else h/hh,h/hh,1)
    ob.rotation_euler=rot
    return ob
fonts={k:bpy.data.fonts.load('/System/Library/Fonts/Supplemental/'+v+'.ttf') for k,v in [('regular','Arial'),('bold','Arial Bold'),('din','DIN Alternate Bold')]}
for f in fonts.values():f.pack()
# The aperture and flanged red cover share a sloping sheet, rolled towards the user.
slope=.16
def top(y):return .095+(y+1.72)*slope
front=-1.72;rear=3.28
def surround():
    w=6.7;d=(rear-front)*.5;cy=(rear+front)*.5
    def loop(w,d,r):
        return [(x,y+cy) for x,y in roundRect(w*2,d*2,r)]
    v=[];f=[];L=[]
    def ring(w,d,r,z):
        path=loop(w,d,r);n=len(path);k=len(v)
        v.extend((x,y,top(y)+z) for x,y in path)
        if k:
            for i in range(n): f.append((k-n+i,k-n+(i+1)%n,k+(i+1)%n,k+i))
        L.append(k)
    ring(w,d,.465,-.68);ring(w,d,.465,-.52);ring(w,d,.465,-.074)
    for i in range(1,9):
        t=pi/2*i/8;ds=.074*(1-cos(t))
        ring(w+ds,d+ds,.465+ds,-.074*(1-sin(t)))
    ring(6.89,d+.19,.50,0)
    ring(7.14,d+.57,.022,0)
    ring(7.14,d+.57,.022,-.18);ring(7.14,d+.57,.022,-.68)
    n=L[1]
    f.extend((L[-1]+i,L[-1]+(i+1)%n,(i+1)%n,i) for i in range(n))
    ob=correct(mesh(case,'01  /  Return around opening',v,f,red,smooth=True))
    ob.data.materials.append(redinside)
    for face in ob.data.polygons:
        if face.index<2*n: face.material_index=1
        if face.index>=12*n:face.use_smooth=False
surround()
def line(a,b,n):return [(a+(b-a)*i/n,top(a+(b-a)*i/n)) for i in range(n+1)]
theta=atan(slope)
def punch(target,tool):
    while target.modifiers:
        bpy.context.view_layer.objects.active=target
        bpy.ops.object.modifier_apply(modifier=target.modifiers[0].name)
    carve=target.modifiers.new('Punched opening','BOOLEAN')
    carve.operation='DIFFERENCE'
    carve.object=tool
    carve.solver='EXACT'
    bpy.context.view_layer.objects.active=target
    bpy.ops.object.modifier_apply(modifier=carve.name)
    bpy.data.objects.remove(tool,do_unlink=True)
# Swept outer cant rails, with a fine shadow line either side of the lid.
def ends(a,b):
    ra=.48;rb=.35
    return arc(a+ra*sin(theta),top(a)-ra*cos(theta),ra,180,90+math.degrees(theta),16)[:-1]+line(a,b,4)+arc(b+rb*sin(theta),top(b)-rb*cos(theta),rb,90+math.degrees(theta),0,14)[1:]
frontY=-3.13;backY=4.23
frontProfile=ends(frontY,backY)[:17]+[(-2.29,top(-2.29)),(-2.29,-2.15),(frontY+.48*sin(theta)-.48,-2.15)]
backProfile=[(3.85,top(3.85))]+ends(frontY,backY)[20:]+[(backY+.35*sin(theta)+.35,-2.15),(3.85,-2.15)]
extrusion(case,'02  /  Front fascia',frontProfile,14.28,'X',(0,0,0),red)
extrusion(case,'03  /  Rear bonnet',backProfile,14.28,'X',(0,0,0),red)
profile=ends(frontY,backY)
profile+=[(profile[-1][0],-2.15),(profile[0][0],-2.15)]
for hand in [-1,1]:
    extrusion(case,'Panel reveal',[(u,w-.041) for u,w in profile],.05,'X',(hand*7.155,0,0),darkred)
    ob=extrusion(case,'End cheek',profile,1.14,'X',(hand*7.747,0,0),red,.12)
    # Upper side of the cover rolls down into a broad moulded shoulder.
    for mo in list(ob.modifiers):ob.modifiers.remove(mo)
    attr=ob.data.attributes.new(name='bevel_weight_edge',type='FLOAT',domain='EDGE')
    for e in ob.data.edges:
        a,b=(ob.data.vertices[k].co for k in e.vertices)
        if abs(a.x-b.x)<.001:attr.data[e.index].value=1 if a.x*hand>0 else .055
    b=ob.modifiers.new('Rolled outside corners','BEVEL');b.width=.37;b.segments=10;b.limit_method='WEIGHT';b.use_clamp_overlap=False
    w=ob.modifiers.new('Soft paint','WEIGHTED_NORMAL');w.keep_sharp=True
    # Magazine release key on the upper shoulder, black inset and bright tab.
    x=hand*7.58; y=3.03
    def local(u,v,w):return (x+u,y+cos(theta)*v-sin(theta)*w,top(y)+sin(theta)*v+cos(theta)*w)
    rot=(theta,0,0)
    punch(ob,cube(trim,'Punch',local(0,0,-.075),(.352,1.035,.352),black,.028,rot))
    rb=ob.modifiers.new('Stamped return','BEVEL');rb.width=.009;rb.segments=3;rb.limit_method='ANGLE'
    cube(trim,'Lever recess',local(0,0,-.207),(.383,1.075,.072),black,.018,rot)
    cube(trim,'Lever',local(0,-.165,.019),(.225,.158,.469),steel,.025,rot)
    cube(trim,'Paddle',local(0,-.166,.258),(.264,.151,.059),bright,.023,rot)
    for i in range(6):
        cube(trim,'Position mark',local(-hand*.266,-.35+i*.14,.003),(.095 if i%5==0 else .055,.017,.007),darkred,.002,rot)
# Fixed bed and longitudinal ground rods
cube(bed,'Cradle cavity',(0,.55,-1.94),(14.35,5.8,.44),black,.07)
for hand in [-1,1]:
    extrusion(bed,'End wall',[(-1.71,-1.69),(3.25,-1.69),(3.25,.705),(-1.71,-.085)],.25,'X',(hand*6.73,0,0),darkmetal,.045)
    cube(bed,'Platen support',(hand*6.524,2.03,-.397),(.166,1.95,2.14),blue,.08)
    cube(bed,'End bracket',(hand*6.46,-.04,-.72),(.26,2.78,1.51),satin,.073)
    for y in (-.92,.19,.98):
        screw(bed,(hand*6.46,y,.045),.065,steel,Z)
for i,(y,z,r,m) in enumerate([(-.902,-.776,.114,bright),(.976,-.694,.148,bright),(.503,-1.525,.098,steel),(1.383,-.462,.057,steel)]):
    cyl(bed,'Rail %d'%i,(0,y,z),r,13.10,m,.009)
    for hand in [-1,1]:
        for d,l,k,mt in [(6.286,.146,1.69,steel),(6.154,.124,1.29,bronze),(6.071,.039,1.25,blue)]:
            cyl(bed,'Rail journal',(hand*d,y,z),r*k,l,mt,.007)
for i in range(6):
    cube(bed,'Bed rib',(0,-1.35+i*.42,-1.671),(13.65,.075,.112),darkmetal,.022)
cube(bed,'Escapement rack',(0,.01,-1.17),(12.84,.27,.29),blue,.029)
for j in range(119):
    cube(bed,'Rack tooth',(-6.195+.105*j,-.057,-.999),(.062,.18,.092),steel,.008,(0,0,.16))
# Cable runs and stiffener inside the bed, below the carriage.
cube(bed,'Pressed sill',(0,1.19,-1.265),(13.3,.097,.808),darkmetal,.041)
for h in [-1,1]:
    for k in range(4):
        x=h*(4.94+.29*k)
        cube(bed,'Sill stiffener',(x,1.122,-1.215),(.158,.078,.639),blue,.031)
    cyl(bed,'Tension pulley',(h*5.92,.752,-1.525),.257,.157,blue,.016,Z)
    cyl(bed,'Drum',(h*5.92,.752,-1.429),.184,.04,steel,.011,Z)
    screw(bed,(h*5.92,.752,-1.403),.08,nickel,Z,h*.632)
cyl(bed,'Belt run',(0,1.029,-1.52),.03,11.852,steel,.003)
# Black platen and hand wheels
roller('Platen spindle',0,.197,17.78,steel)
roller('Rubber platen',0,.813,12.18,rubber,.038,160)
for h in [-1,1]:
    for x,r,l,m in [(6.10,.772,.11,black),(6.21,.618,.132,steel),(6.28,.525,.139,darkmetal),(6.35,.355,.14,bright),(8.34,.315,.19,blue),(8.50,.229,.31,bright)]:
        roller('Axle collar',h*x,r,l,m)
    # Fluted handwheel with dished rim and three spokes.
    x=h*8.896
    roller('Handwheel hub',x,.31,.656,black,.055)
    roller('Bezel',x+h*.338,.204,.043,satin,.009)
    roller('Button',x+h*.369,.15,.05,black,.023)
    def rim():
        v=[];f=[];n=160
        shape=[(-.277,.692),(-.277,.957),(-.224,1),(.224,1),(.277,.957),(.277,.692),(.222,.655),(-.222,.655)]
        for i,(w,r) in enumerate(shape):
            for j in range(n):
                u=j*2*pi/n;v.append((w,r*cos(u),r*sin(u)))
                k=i*n+j;b=i*n+(j+1)%n
                f.append((k,b,(b+n)%(len(shape)*n),(k+n)%(len(shape)*n)))
        correct(mesh(roll,'Knurled rim',v,f,black,(x,0,0),.011,parent=axle))
    rim()
    for i in range(3):
        u=i*pi*2/3+.33
        cube(roll,'Wheel spoke',(x,.456*cos(u),.456*sin(u)),(.326,.563,.209),black,.064,(u,0,0),axle)
    for i in range(96):
        u=i*pi/48
        cube(roll,'Knurl',(x,1.002*cos(u),1.002*sin(u)),(.448,.032,.029),black,.01,(u,0,0),axle)
# Graduated steel scale mounted just above the cylinder.
a=rad(64)
R=(a,0,0)
def ruler(x,u,v):
    return (x,2.759+u*cos(a)-v*sin(a),.969+u*sin(a)+v*cos(a))
cube(scale,'Scale  /  carrier',ruler(0,0,0),(12.96,.551,.107),blue,.023,R)
cube(scale,'Scale  /  brushed face',ruler(0,.018,.051),(12.83,.481,.028),rule,.009,R)
for u in [-.215,.253]:
    cube(scale,'Turned edge',ruler(0,u,.068),(12.822,.017,.016),nickel,.005,R)
for i in range(81):
    x=(i-40)*.145
    length=.093 if i%5 else (.23 if i%10==0 else .165)
    cube(scale,'Graduation',ruler(x,-.176+length/2,.067),( .024 if i%5==0 else .015,length,.006),paint,.001,R)
    if i%5==0: label(scale,str(i),ruler(x,.144,.069),.108,paint,R,'din')
for h in [-1,1]:
    screw(scale,ruler(h*6.15,0,.068),.064,steel,R,h*.55)
    cube(scale,'Rule end support',(h*6.283,2.87,.488),(.21,.225,1.031),blue,.03)
    cube(scale,'Rule support foot',(h*6.323,2.82,.291),(.31,.271,.145),steel,.023)
# Paper bail, pressure rolls and two articulated links.
by,bz=1.458,.656
cyl(roll,'Bail  /  chrome rail',(0,by,bz),.077,12.68,bright,.006)
for x in (-4.22,3.96):
    cyl(roll,'Bail  /  pinch roller',(x,by,bz),.155,.619,rubber,.029)
    for h in [-1,1]:
        cyl(roll,'Pinch roller shoulder',(x+h*.304,by,bz),.125,.057,satin,.011)
        cyl(roll,'Retaining ring',(x+h*.346,by,bz),.094,.027,bright,.005)
for h in [-1,1]:
    x=h*5.945
    arm=[(1.36,.49),(1.34,.735),(1.707,.954),(1.977,.954),(2.351,.686),(2.396,.58),(2.31,.548),(1.93,.835),(1.747,.835),(1.49,.68),(1.49,.51)]
    extrusion(roll,'Bail  /  folded arm',arm,.239,'X',(x,0,0),nickel,.022)
    cyl(roll,'Bail  /  sleeve',(x,by,bz),.143,.293,steel,.009)
    screw(roll,(x,1.395,.673),.067,bright,(rad(57),0,0),h*.4)
    cyl(roll,'Bail  /  pivot',(x,2.205,.728),.102,.33,bright,.01)
# The carriage slides on the same two rails that run into the end bearings.
cube(truck,'Carrier  /  casting',(0,0,-1.175),(3.04,2.21,.36),blue,.099)
cube(truck,'Carrier  /  inset table',(0,-.106,-1.013),(2.83,1.731,.118),satin,.042)
for h in [-1,1]:
    for y,z,r in [(-.902,-.776,.114),(.976,-.694,.148)]:
        x=1.244*h
        cube(truck,'Carrier  /  slide block',(x,y,z-.092),(.57,.48,.64),blue,.075)
        for k in [-1,1]:
            cyl(truck,'Carrier  /  steel boss',(x+k*.266,y,z),r*1.66,.145,steel,.018)
            cyl(truck,'Carrier  /  bronze bushing',(x+k*.345,y,z),r*1.25,.044,bronze,.008)
            cyl(truck,'Carrier  /  lip',(x+k*.372,y,z),r*1.06,.018,bright,.003)
        screw(truck,(x,y,z+.232),.069,nickel,Z,h*.9)
    # Folded inner yoke and slotted actuating ears
    wall=[(-.91,-.8),(-.91,-.515),(-.67,-.38),(-.459,-.073),(-.32,.088),(.01,.152),(.335,.063),(.58,-.09),(.987,-.275),(.987,-.675),(.791,-.925),(-.748,-.955)]
    extrusion(truck,'Yoke  /  sidewall',wall,.186,'X',(h*1.12,0,0),satin,.036)
    link=[(-.89,-.626),(-.839,-.34),(-.629,-.248),(-.51,-.063),(-.27,.084),(.045,.018),(.15,-.166),(-.215,-.265),(-.431,-.325),(-.666,-.63)]
    extrusion(truck,'Yoke  /  knee lever',link,.089,'X',(h*1.244,0,0),steel,.02)
    cyl(truck,'Yoke  /  tilt bearing',(h*1.169,-.2,-.092),.206,.356,blue,.028)
    cyl(truck,'Yoke  /  thrust washer',(h*1.36,-.2,-.092),.139,.057,nickel,.013)
    cyl(truck,'Yoke  /  pin',(h*1.397,-.2,-.092),.073,.074,bronze,.011)
    screw(truck,(h*1.123,-.506,-.135),.082,bright,(rad(60),0,0),h*.75)
    cube(truck,'Carrier  /  backbone',(h*1.375,.054,-.752),(.198,1.92,.226),darkmetal,.03)
    for i in range(6):
        cyl(truck,'Tension cable ferrule',(h*1.42,-.256+i*.079,-.502),.076,.038,steel,.01,Y,40)
    cyl(truck,'Tension cable',(h*1.42,.043,-.502),.038,1.147,bright,.007,Y)
    for y0 in (-.481,.563):
        cube(truck,'Spring anchor',(h*1.42,y0,-.597),(.148,.069,.334),darkmetal,.026)
        cyl(truck,'Spring collar',(h*1.42,y0,-.502),.068,.083,steel,.009,Y)
    # Lower retaining fork, tapered towards the hub and fastened to the side joint.
    fork=[(.826,-.55),(.951,-.223),(.987,-.058),(1.067,.006),(1.159,-.031),(1.208,-.166),(1.178,-.467),(1.016,-.657),(.925,-.77),(.755,-.766)]
    extrusion(truck,'Fork  /  retaining shoe',[(h*x,z) for x,z in fork],.138,'Y',(0,-.564,0),steel,.028)
    cyl(truck,'Fork  /  pivot cap',(h*1.084,-.649,-.144),.101,.044,darkmetal,.009,Y)
    screw(truck,(h*1.084,-.686,-.144),.063,nickel,Y,-h*.76)
    rod(truck,'Fork  /  anchor',(h*1.07,-.555,-.137),(h*1.07,-.203,-.13),.082,blue)
# A band of dark steel cups the lower hemisphere.
edge=arc(0,0,.952,199,341,48)+arc(0,0,1.076,341,199,48)
extrusion(truck,'Tilt cradle',edge,.179,'Y',(0,-.535,0),blue,.019)
for r,z,l,m in [(.548,-.999,.17,blue),(.478,-.926,.082,steel),(.367,-.931,.09,black)]:
    cyl(truck,'Ball  /  socket',(0,0,z),r,l,m,.009,Z)
# Keeper, release pawl and one red enamel witness dot.
cube(truck,'Pawl housing',(1.203,.228,.062),(.226,.277,.23),blue,.041)
cyl(truck,'Release ferrule',(1.203,.228,.189),.104,.098,bright,.022,Z)
cyl(truck,'Release  /  red button',(1.203,.228,.248),.079,.084,scarlet,.021,Z)
# Ribbon and crescent-shaped guide sit behind the type element at the platen.
guide=[(-1.65,-.264),(-1.62,.011),(-1.434,.106),(-1.319,.43),(-1.194,.556),(-.344,.556)]
guide+=arc(0,.455,.357,164,16,22)
guide+=[(.344,.556),(1.194,.556),(1.319,.43),(1.434,.106),(1.62,.011),(1.65,-.264),(1.316,-.291),(1.15,-.064),(-1.15,-.064),(-1.316,-.291)]
extrusion(tape,'Ribbon  /  shaped shield',guide,.077,'Y',(0,1.132,0),blue,.021)
pipe(tape,'Shield  /  rolled lip',[(x,1.092,z) for x,z in guide[2:32]],.012,steel)
for h in [-1,1]:
    cube(tape,'Lift arm',(h*1.279,.891,-.176),(.099,.128,1.15),steel,.022,(rad(-11),0,0))
    cube(tape,'Guide  /  post',(h*1.271,1.023,.189),(.214,.173,.524),blue,.048)
    screw(tape,(h*1.271,.924,.28),.065,nickel,Y,-.53)
    cube(tape,'Spring clip',(h*1.091,.987,.235),(.082,.1,.354),nickel,.016)
    rod(tape,'Guide  /  pin',(h*1.38,1.06,-.305),(h*1.38,.92,-.462),.053,bright)
    screw(tape,(h*1.534,1.074,-.026),.047,nickel,Y)
cube(tape,'Woven ink ribbon',(0,1.045,.212),(2.63,.026,.318),web,.007)
for h in [-1,1]:
    rod(tape,'Guide  /  wire',(h*.82,1.004,.372),(h*1.223,1.004,.372),.012,bright)
    rod(tape,'Guide  /  wire',(h*.82,1.004,.37),(h*.786,1.004,.307),.012,bright)
    cube(tape,'Index  /  red line',(h*.985,1.018,.187),(.019,.006,.273),scarlet,.002)
# Raised machine identification badge. Custom period slab lettering.
tilt=(theta,0,0)
def platepos(x,y,z):
    return (x,-2.63+y*cos(theta)-z*sin(theta),top(-2.63)+y*sin(theta)+z*cos(theta))
for name,w,d,t,z,m,b in [('Seat',1.46,.766,.055,.017,darkred,.022),('Chrome frame',1.40,.717,.062,.055,steel,.022),('Enamel',1.35,.667,.033,.085,emblem,.013)]:
    cube(trim,'Badge  /  '+name,platepos(0,0,z),(w,d,t),m,b,tilt)
def logo():
    # A solid 1960s-style IBM badge with slab serifs.
    u=.029
    def stamp(outline):
        v=[((x-18)*u,(y-5.5)*u) for x,y in outline]
        return extrusion(trim,'IBM  /  raised lettering',v,.011,'Z',platepos(0,.084,.106),paint,.002,tilt)
    stamp([(0,0),(8,0),(8,2.2),(6,2.2),(6,8.8),(8,8.8),(8,11),(0,11),(0,8.8),(2,8.8),(2,2.2),(0,2.2)])
    letter_b=stamp([(9,0),(16.7,0),(18.18,.28),(19.18,1.15),(19.65,2.4),(19.65,3.6),(19.13,4.85),(18.07,5.65),(19.07,6.61),(19.44,7.71),(19.31,8.9),(18.6,10.05),(17.24,10.87),(16.25,11),(9,11),(9,8.8),(10.6,8.8),(10.6,2.2),(9,2.2)])
    for k in [3.31,7.77]:
        pts=[(13.66,k-1.05)]+arc(15.62,k,1.05,-90,90,9)+[(13.66,k+1.05)]
        punch(letter_b,extrusion(trim,'IBM  /  counter',[(u*(x-18),u*(y-5.5)) for x,y in pts],.034,'Z',platepos(0,.084,.106),emblem,0,tilt))
    stamp([(20.7,0),(27,0),(27,2.2),(26,2.2),(26,6.6),(28.31,0),(30.1,0),(32.54,6.6),(32.54,2.2),(31.54,2.2),(31.54,0),(37,0),(37,2.2),(35.93,2.2),(35.93,8.8),(37,8.8),(37,11),(30.89,11),(29.08,5.34),(27.24,11),(20.7,11),(20.7,8.8),(22.13,8.8),(22.13,2.2),(20.7,2.2)])
logo()
label(trim,'Selectric',platepos(0,-.171,.108),.129,paint,tilt,'bold',.87)
# Photographer's softboxes. All metals see one environment and cast real shadows.
world=S.world
if world.node_tree is None:world.use_nodes=True
bg=world.node_tree.nodes['Background']
bg.inputs[0].default_value=(.63,.666,.734,1);bg.inputs[1].default_value=.29
def area(name,loc,wh,power,tint,target=(0,0,0)):
    light=bpy.data.lights.new(name,'AREA');light.shape='RECTANGLE'
    light.size,light.size_y=wh;light.energy=power;light.color=tint
    ob=bpy.data.objects.new(name,light);studio.objects.link(ob);ob.location=loc
    ob.rotation_euler=(Vector(target)-ob.location).to_track_quat('-Z','Y').to_euler()
area('Key silk',(-5,-5,9),(8,5),1080,(1,.93,.858))
area('Long white card',(-2,3.5,7.8),(15,1.45),1010,(.85,.925,1),(0,.55,0))
area('Window',(7,-1.8,6),(4,7),685,(.85,.93,1))
area('Front strip',(-1.25,-8,3.5),(9,.9),227,(1,.955,.92))
area('Edge',(-10,2.5,3.2),(2.5,4),461,(1,.94,.85),(-3,1,.2))
cube(studio,'Sweep',(0,0,-2.223),(150,150,.141),paper,0)
def camera(name,el,az,d,width,target):
    e,a=rad(el),rad(az)
    data=bpy.data.cameras.new(name); data.lens=36*d/width;data.clip_start=.08;data.clip_end=250
    cam=bpy.data.objects.new(name,data);studio.objects.link(cam)
    cam.location=Vector(target)+Vector((d*cos(e)*sin(a),-d*cos(e)*cos(a),d*sin(e)))
    cam.rotation_euler=(Vector(target)-cam.location).to_track_quat('-Z','Y').to_euler()
    return cam
hero=camera('01  /  Assembly',37,-16,42,21.46,(-.46,.21,-.866))
app=camera('02  /  Keyboard',29,0,60,15.53,(0,.21,.412))
detail=camera('03  /  Mechanism',30,9,16,5.19,(-1.95,.1,.236))
S.camera=hero
S.render.engine='CYCLES';S.cycles.samples=72 if final else 6
S.cycles.use_denoising=True;S.cycles.device='CPU';S.cycles.max_bounces=6;S.cycles.diffuse_bounces=3
S.cycles.adaptive_threshold=.014 if final else .11
S.view_settings.view_transform='AgX';S.view_settings.look='AgX - Medium High Contrast'
S.render.image_settings.file_format='PNG'
S.render.resolution_percentage=100
shots=[(hero,'Assembly',2560,1360),(app,'Keyboard',2464,728),(detail,'Carrier',1840,1036)]
S.render.resolution_x,S.render.resolution_y=shots[0][2:]
S.render.filepath='//Assembly.png'
S.render.film_transparent=False
for screen in bpy.data.screens:
    for area_ui in screen.areas:
        if area_ui.type=='VIEW_3D':
            sp=area_ui.spaces.active
            sp.region_3d.view_perspective='CAMERA';sp.region_3d.view_camera_zoom=6;sp.camera=hero
            sp.shading.color_type='MATERIAL';sp.shading.light='STUDIO';sp.shading.show_cavity=True
            sp.overlay.show_overlays=False
bpy.ops.object.select_all(action='DESELECT')
car.select_set(True);bpy.context.view_layer.objects.active=car
bpy.context.preferences.filepaths.save_version=0
bpy.ops.wm.save_as_mainfile(filepath=str(D/'Selectric.blend') if final else '/tmp/ct-window.blend',compress=True,relative_remap=False)
for cam,name,w,h in shots:
    if mode not in ['draft','final'] and mode!=name:continue
    S.camera=cam
    S.render.resolution_x=w if final else w//2
    S.render.resolution_y=h if final else h//2
    S.render.filepath=str(D/(name+'.png')) if final else '/tmp/ct-'+name+'.png'
    bpy.ops.render.render(write_still=True)

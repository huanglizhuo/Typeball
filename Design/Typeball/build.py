"""Blender 5.3 background build. Run outlines.py first.
Blender -b --factory-startup -P build.py -- 1600 final
"""
import bpy, math, json, sys
from math import sin,cos,radians,pi,sqrt,atan2
from mathutils import Vector
from pathlib import Path
args=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
size=int(args[0]) if args else 900
final='final' in args
mobile='mobile' in args
root=Path(__file__).resolve().parent
bpy.ops.wm.read_factory_settings(use_empty=True)
s=bpy.context.scene
s.name='Typeball • Nickel'
s.unit_settings.system='METRIC'
s.unit_settings.scale_length=.014
s.unit_settings.length_unit='MILLIMETERS'
def group(name,parent=None):
    c=bpy.data.collections.new(name)
    (parent or s.collection).children.link(c)
    return c
model=group('01  |  TYPEBALL')
body=group('Housing • 14 × 5',model)
cap=group('Crown • midnight blue',model)
types=group('Relief • 42 glyphs',model)
studio=group('02  |  STUDIO')
rig=bpy.data.objects.new('TYPEBALL  /  Rotate me',None)
model.objects.link(rig)
rig.empty_display_size=.25
rig['Shell diameter (mm)']=28.0
rig['Note']='Visual reconstruction. The rear character layout and crown detailing are inferred.'
def surface(name,col,metal,rough,grain=0,coat=0,*,scale=345,depth=.00065):
    mat=bpy.data.materials.new(name);mat.use_nodes=True
    mat.diffuse_color=(*col,1);mat.metallic=metal;mat.roughness=rough
    nt=mat.node_tree; bs=nt.nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value=(*col,1)
    bs.inputs['Metallic'].default_value=metal
    bs.inputs['Roughness'].default_value=rough
    bs.inputs['Coat Weight'].default_value=coat
    bs.inputs['Coat Roughness'].default_value=.22
    if grain:
        tex=nt.nodes.new('ShaderNodeTexCoord'); tex.location=(-880,130)
        tex.object=rig
        noise=nt.nodes.new('ShaderNodeTexNoise');noise.location=(-650,130)
        noise.inputs['Scale'].default_value=scale
        noise.inputs['Detail'].default_value=2.5
        nt.links.new(tex.outputs['Object'],noise.inputs['Vector'])
        bump=nt.nodes.new('ShaderNodeBump');bump.location=(-235,-60)
        bump.inputs['Strength'].default_value=grain
        bump.inputs['Distance'].default_value=depth
        nt.links.new(noise.outputs['Fac'],bump.inputs['Height'])
        nt.links.new(bump.outputs['Normal'],bs.inputs['Normal'])
    if mat.name[:2] in ('01','02','03'):
        ao=nt.nodes.new('ShaderNodeAmbientOcclusion');ao.location=(-640,560)
        ao.inputs['Distance'].default_value=.065
        ao.samples=6
        power=nt.nodes.new('ShaderNodeMath');power.operation='POWER';power.location=(-400,540)
        power.inputs[1].default_value=1.58 if mat.name.startswith('01') else 2.05
        nt.links.new(ao.outputs['AO'],power.inputs[0])
        mix=nt.nodes.new('ShaderNodeMixRGB');mix.location=(-200,530)
        mix.inputs[1].default_value=tuple(.09*x for x in col)+(1,)
        mix.inputs[2].default_value=(*col,1)
        nt.links.new(power.outputs[0],mix.inputs[0])
        nt.links.new(mix.outputs[0],bs.inputs['Base Color'])
    return mat
nickel=surface('01 • Satin nickel',(.57,.574,.581),.875,.305,.69)
frost=surface('02a • Fine blasted type faces',(.61,.61,.61),.91,.435,.78,scale=285,depth=.0011)
bevel=surface('02b • Satin type bevels',(.61,.61,.61),.93,.32,.48)
channel=surface('03 • Recessed nickel',(.365,.367,.37),.89,.365,.42)
blue=surface('04 • Ink enamel',(.012,.027,.054),.38,.40,.28,.24)
gasket=surface('05 • Carbon',(.005,.007,.011),.18,.42)
emboss=surface('06 • Gloss blue',(.009,.018,.035),.52,.225,.03,.36)
H=.975
def obj(name,col,verts,faces,mat,normals=None,parent=rig,origin=(0,0,0)):
    data=bpy.data.meshes.new(name)
    data.from_pydata([Vector(p)-Vector(origin) for p in verts],[],faces)
    data.update(); data.materials.append(mat)
    ob=bpy.data.objects.new(name,data);col.objects.link(ob)
    ob.location=origin;ob.parent=parent
    data.polygons.foreach_set('use_smooth',[True]*len(faces))
    if normals is not None: data.normals_split_custom_set_from_vertices(normals)
    return ob
def lathe(name,col,profile,mat,n=192):
    verts=[];faces=[]
    if mobile:
        n=140 if n==336 else 112
        if len(profile)>100: profile=profile[::3]
        elif len(profile)>32: profile=profile[:8]+profile[8::3]+profile[-1:]
    for j,(r,z) in enumerate(profile):
        for i in range(n):
            a=i*2*pi/n; verts.append((r*sin(a),-r*cos(a),z))
            if j:
                k=(j-1)*n+i; l=(j-1)*n+(i+1)%n
                faces.append((k,l,l+n,k+n))
    faces.extend([tuple(reversed(range(n))),tuple(range(len(verts)-n,len(verts)))])
    o=obj(name,col,verts,faces,mat)
    for p in o.data.polygons[-2:]:p.use_smooth=False
    return o
def frame(a,t):
    p=Vector((sin(a)*cos(t),-cos(a)*cos(t),H*sin(t)))
    x=Vector((cos(a),sin(a),0))
    y=Vector((-sin(a)*sin(t),cos(a)*sin(t),H*cos(t))).normalized()
    return p,x,y,x.cross(y)
def shell(a,t,h):
    p,x,y,z=frame(a,t)
    return p+z*h
# The spherical core forms the broad floor of each shallow groove.
groove_depth=.0073 * (.8 if mobile else 1)
core=1-groove_depth
lathe('Inner barrel  /  grooves', body,[(core*cos(t),core*H*sin(t)) for t in [radians(-79+i*137.8/192) for i in range(193)]],channel,n=336)
lathe('Crown  /  gasket',cap,[(.493,.795),(.512,.805),(.525,.819),(.525,.826),(.519,.832),(.503,.837),(.46,.841)],gasket)
def hood(r):return .967-.408*r*r-.12*r**4
profile=[(.46,.804),(.498,.817),(.505,.822),(.508,.826),(.508,.84),(.507,.844),(.504,.849),(.499,.853)]
profile.extend((r,hood(r)) for r in [.494*(1-i/48) for i in range(48)])
lathe('Crown  /  enamel dome',cap,profile,blue)
lathe('Foot  /  socket rim',body,[(.168,-.967),(.18,-.966),(.199,-.958),(.212,-.948),(.215,-.942),(.21,-.937)],channel)
# Low-relief moulded crown print. A small double arc with three index marks.
def mark(name,path,rad=.0045,closed=False):
    if mobile: path=path[::3]
    pts=[Vector((u,v,hood(math.hypot(u,v))+.0001)) for u,v in path]
    verts=[];faces=[];n=10
    for i,p in enumerate(pts):
        tangent=(pts[(i+1)%len(pts) if closed else min(i+1,len(pts)-1)]-pts[i-1 if closed else max(0,i-1)]).normalized()
        side=tangent.cross(Vector((0,0,1))).normalized();up=side.cross(tangent)
        for j in range(n):
            verts.append(p+rad*(cos(j*2*pi/n)*side+sin(j*2*pi/n)*up))
            a=i*n+j;b=i*n+(j+1)%n
            if i or closed:
                faces.append(((a-n)% (n*len(pts)),a,b,(b-n)%(n*len(pts))))
    if not closed:faces.extend([tuple(range(n)),tuple(reversed(range(len(verts)-n,len(verts))))])
    obj(name,cap,verts,faces,emboss)
def arc(x,y,w,h,start=0,sweep=360):
    return [(x+w*cos(radians(start+sweep*i/72)),y+h*sin(radians(start+sweep*i/72))) for i in range(72 if sweep==360 else 73)]
mark('Seal  /  arc',arc(.166,-.061,.087,.161,-15,280),.005)
mark('Seal  /  spiral',[(.166+(.013+.051*i/140)*cos(6.8*i/140),-.061+(.023+.089*i/140)*sin(6.8*i/140)) for i in range(141)])
for i in range(3):
    mark('Index  /  %02d'%i,arc(-.028,.058-i*.098,.039,.031),.0045,True)
for i,u in enumerate([-.193,.297]):
    mark('Bar  /  %02d'%i,[(u,-.12+.22*j/18) for j in range(19)],.004)
# Rounded, crowned spherical panels. The inner rings control the roll into the seam.
pitch=2*pi/14
bounds=list(map(radians,[58.6,35.85,8.95,-18.1,-44,-78.7]))
# Match the reduced shoulder and heel of the Ivory / Low cradle assembly.
old_bounds=bounds
if mobile:
    bounds=list(map(radians,[58.6,47.225,11.938125,-26.063125,-61.35,-78.7]))
def panel(row,col,collection):
    t0,t1=bounds[row+1],bounds[row]
    a0=(col+.5)*pitch
    vs=[]; ns=[]; fs=[]
    nx,ny,nc=(10,11,2) if mobile else (18,24,4)
    def add(a,t,h,ang,u,v):
        p,x,y,z=frame(a0+a,t)
        vs.append(p+z*h);ns.append(z*cos(ang)+(u*x+v*y)*sin(ang))
    # Each ring runs CCW from the bottom left.
    def ring(d,h,tilt):
        start=len(vs);r=.010
        for k in range(4):
            for i in range([nx,ny,nx,ny][k]):
                f=i/[nx,ny,nx,ny][k]
                t=[t0+d,t0+d+r+f*(t1-t0-2*(d+r)),t1-d,t1-d-r-f*(t1-t0-2*(d+r))][k]
                w=pitch/2-d/cos(t)
                a=[(2*f-1)*(w-r/cos(t)),w,(1-2*f)*(w-r/cos(t)),-w][k]
                ang=(k-1)*pi/2
                add(a,t,h,tilt,cos(ang),sin(ang))
            for j in range(nc):
                ang=(k-1+j/nc)*pi/2
                t=(t0+d+r if k in (0,3) else t1-d-r)+r*sin(ang)
                a=(1 if k<2 else -1)*(pitch/2-(d+r)/cos(t))+r*cos(ang)/cos(t)
                add(a,t,h,tilt,cos(ang),sin(ang))
        n=len(vs)-start
        if start:
            for i in range(n):
                a=start+i;b=start+(i+1)%n
                fs.append((a-n,b-n,b,a))
        else:fs.append(tuple(reversed(range(n))))
        return n
    # Keep the edge of the tile tucked into the floor, then ease up to the face.
    roll=[(.0085,-.015,1.56),(.0085,-groove_depth-.00045,1.52),
          (.009,-groove_depth,.09),(.012,-.00692,.23),
          (.016,-.00532,.49),(.021,-.00245,.51),
          (.025,-.00078,.29),(.0285,-.00009,.095),(.0305,0,0)]
    if mobile:
        # Cross the core steeply to keep the groove edges straight even
        # where the two curved meshes have different angular subdivisions.
        roll[:3]=[(.0085,-.015,1.56),(.0086,-.009,.19),(.009,-.0063,.13)]
        roll[3]=(.012,-.006,.22)
        roll=[(d*.8,h*.8,angle) for d,h,angle in roll]
    for d,h,ang in roll:n=ring(d,h,ang)
    # Fill the spherical patch with a regular grid, bridged to the rounded boundary.
    off=len(vs)-n
    def side(k,i):return off+([0,nx+nc,nx+ny+2*nc,nx*2+ny+3*nc][k]+i)%n
    indices={}
    for j in range(ny+1):
        for i in range(nx+1):
            if j==0: v=side(0,i)
            elif j==ny: v=side(2,nx-i)
            elif i==0:v=side(3,ny-j)
            elif i==nx:v=side(1,j)
            else:
                t=t0+d+.010+(t1-t0-2*(d+.010))*j/ny
                a=(2*i/nx-1)*(pitch/2-(d+.010)/cos(t))
                v=len(vs);add(a,t,0,0,0,0)
            indices[i,j]=v
    for j in range(ny):
        for i in range(nx):
            cell=[indices[i,j],indices[i+1,j],indices[i+1,j+1],indices[i,j+1]]
            if i in (0,nx-1) and j in (0,ny-1):
                k={(nx-1,0):0,(nx-1,ny-1):1,(0,ny-1):2,(0,0):3}[i,j]
                a,b=side(k,[nx,ny,nx,ny][k]),side((k+1)%4,0)
                strip=[off+(a-off+l)%n for l in range(nc+1)]
                c=indices[1 if i==0 else nx-1,1 if j==0 else ny-1]
                extra=indices[1 if i==0 else nx-1,j if j==0 else ny]
                lat=indices[0 if i==0 else nx,1 if j==0 else ny-1]
                strip=([extra]+strip+[lat]) if k in (0,2) else ([lat]+strip+[extra])
                for u,w in zip(strip,strip[1:]): fs.append((u,w,c))
            else:fs.append(tuple(cell))
    plate=obj('Plate  %d · %02d'%(row+1,col%14+1),collection,vs,fs,nickel,ns,origin=shell(a0,(t0+t1)*.5,0))
    if mobile and row in (1,2,3):
        plate['slot']=(row-1)*14+col+7
    return plate
for row,name in enumerate(['A • Shoulder','B • Upper','C • Equator','D • Lower','E • Heel']):
    coll=group(name,body)
    for k in range(-7,7):panel(row,k,coll)
die_heights=[.311,.311,.291]
def place(verts,norm,row,j):
    alpha=(j-6.5)*pitch; beta=(bounds[row+1]+bounds[row+2])/2
    h=die_heights[row]
    vs=[];ns=[]
    for (u,v,w),(nx,ny,nz) in zip(verts,norm):
        t=beta+v*h/H
        a=alpha+u*h/(cos(t)**.77*cos(beta)**.23)
        if mobile:
            original=(old_bounds[row+1]+old_bounds[row+2])/2
            latitude=original+v*h/H
            t=beta+1.22*v*h/H
            a=alpha+1.08*u*h/(cos(latitude)**.77*cos(original)**.23)
            nx/=1.08*cos(t)/cos(latitude)
            ny/=1.22
            nz/=1.10
            w*=1.10
        p,x,y,z=frame(a,t)
        vs.append(p+z*w*h)
        ns.append((nx*x+(ny-.77*nx*u*h*math.tan(t))*y+nz*z).normalized())
    return vs,ns
if mobile:
    sys.dont_write_bytecode=True
    sys.path.insert(0,str(root))
    from mobile import export
    export(model,{nickel:-1,channel:-2,blue:-3,gasket:-4,emboss:-5},json.loads(Path(args[-1]).read_text()),
           place,bounds,old_bounds,die_heights,H)
    sys.exit(0)
glyphs=json.loads(Path('/tmp/typeball-glyphs.json').read_text())
rows=['1234RETYZUQW56','7890FGHIJPOX&+','?!#@VALKMNBCDS']
assert len(set(''.join(rows)))==42
for row,line in enumerate(rows):
    coll=group('Tier %d   /   %s'%(row+1,line),types)
    for j,c in enumerate(line):
        verts,faces,norm=glyphs[c]
        vs,ns=place(verts,norm,row,j)
        alpha=(j-6.5)*pitch; beta=(bounds[row+1]+bounds[row+2])/2
        ob=obj('Type  %s  ·  %d.%02d'%(c,row+1,j+1),coll,vs,faces,bevel,ns,origin=shell(alpha,beta,0))
        ob.data.materials.append(frost)
        # Use local relief height, independent of the glyph's angle on the ball.
        top=max(v[2] for v in verts)
        ob.data.polygons.foreach_set('material_index',[
            int(all(verts[k][2] >= top-.0021 for k in face)) for face in faces])
        ob['Character']=c
        ob['Latitude']=math.degrees(beta)
def aim(o,target=(0,0,0)):
    o.rotation_euler=(Vector(target)-o.location).to_track_quat('-Z','Y').to_euler()
def camera(name,el,az,scale):
    d=8.22
    data=bpy.data.cameras.new(name)
    data.lens=36*d*scale;data.clip_start=.05;data.clip_end=250;data.shift_y=.004
    cam=bpy.data.objects.new(name,data);studio.objects.link(cam)
    cam.location=(d*cos(el)*sin(az),-d*cos(el)*cos(az),d*sin(el))
    aim(cam)
    return cam
s.camera=camera('01  /  Reference',.154,0,.304)
alt=camera('02  /  Crown',.6,.73,.367)
rear=camera('03  /  Reverse',.26,pi,.348)
def boxlight(name,loc,w,h,power,colour=(1,1,1),target=(0,0,0)):
    l=bpy.data.lights.new(name,'AREA');l.shape='RECTANGLE'
    l.energy=power;l.size=w;l.size_y=h;l.color=colour
    o=bpy.data.objects.new(name,l);studio.objects.link(o)
    o.location=loc;aim(o,target);return o
world=bpy.data.worlds.new('Silver sweep');s.world=world;world.use_nodes=True
world.node_tree.nodes.get('Background').inputs[0].default_value=(.32,.33,.35,1)
world.node_tree.nodes.get('Background').inputs[1].default_value=.24
boxlight('01  /  Broad silk',(-1.65,-4,3.1),4.25,3.25,485,(1,.979,.958))
boxlight('02  /  Strip',(-4,-.8,1.65),1.8,4,150,(.91,.947,1))
boxlight('03  /  Rim',(3.8,1.7,2.6),2.15,4.4,118,(1,.965,.91))
boxlight('04  /  Top',(0,2,5.5),5,3.25,156,(.894,.94,1))
boxlight('05  /  Fill',(3.25,-3.6,.67),1.7,3.2,21,(1,.965,.93))
boxlight('06  /  Eyelight',(-.8,-4.8,1.75),2.7,.5,58,(.905,.948,1))
white=surface('Cyclorama',(.87,.87,.87),0,.85)
floor=obj('Infinite sweep',studio,[(-100,-100,-.968),(100,-100,-.968),(100,100,-.968),(-100,100,-.968)],[(0,1,2,3)],white,parent=None)
bs=white.node_tree.nodes.get('Principled BSDF')
bs.inputs['Emission Color'].default_value=(1,1,1,1)
bs.inputs['Emission Strength'].default_value=.06
# Separate the camera-facing sweep from its brushed-metal reflection.
nt=white.node_tree
def node(kind,x,y):
    q=nt.nodes.new('ShaderNode'+kind);q.location=(x,y);return q
def connect(a,out,b,i): nt.links.new(a.outputs[out],b.inputs[i])
geo=node('NewGeometry',-1150,770)
dist=node('VectorMath',-900,760);dist.operation='LENGTH';connect(geo,'Position',dist,0)
dark=node('AmbientOcclusion',-885,1100);dark.inputs['Distance'].default_value=.63;dark.samples=16
powder=node('Math',-630,1090);powder.operation='POWER';powder.inputs[1].default_value=.79
connect(dark,'AO',powder,0);connect(powder,0,bs,'Base Color')
bs.inputs['Specular IOR Level'].default_value=0
bs.inputs['Emission Strength'].default_value=.001
fade=node('MapRange',-675,700);fade.interpolation_type='SMOOTHERSTEP'
connect(dist,'Value',fade,0)
for i,x in enumerate([1.07,2.42,0,1]):fade.inputs[i+1].default_value=x
far=node('Emission',0,790);far.inputs[1].default_value=16
sweep=node('MixShader',250,635);connect(fade,0,sweep,0);connect(far,0,sweep,2)
connect(bs,0,sweep,1)
reflection=node('Emission',255,930)
reflection.inputs[0].default_value=(.48,.456,.425,1);reflection.inputs[1].default_value=.86
ground=node('MapRange',-360,1450);ground.interpolation_type='SMOOTHERSTEP'
connect(dist,'Value',ground,0)
for i,x in enumerate([.971,1.44,.115,1.16]):ground.inputs[i+1].default_value=x
connect(ground,0,reflection,1)
rays=node('LightPath',300,380)
out=node('MixShader',610,700);connect(rays,'Is Camera Ray',out,0);connect(reflection,0,out,1);connect(sweep,0,out,2)
nt.nodes.get('Material Output').location=(870,710);connect(out,0,nt.nodes.get('Material Output'),0)
# White infinity above the sweep.
nt=world.node_tree; bg=nt.nodes.get('Background')
env=node('Background',0,350);env.inputs[0].default_value=(1,1,1,1);env.inputs[1].default_value=16
rays=node('LightPath',0,700);out=node('MixShader',300,350)
connect(rays,'Is Camera Ray',out,0);connect(bg,0,out,1);connect(env,0,out,2)
nt.nodes.get('World Output').location=(550,350);connect(out,0,nt.nodes.get('World Output'),0)
s.render.engine='CYCLES';s.cycles.samples=100 if final else 16
s.cycles.max_bounces=5
s.cycles.use_denoising=True
s.cycles.adaptive_threshold=.016 if final else .08
s.render.resolution_percentage=100
s.render.resolution_x=s.render.resolution_y=size
s.render.image_settings.file_format='PNG'
s.view_settings.view_transform='AgX';s.view_settings.look='AgX - Medium High Contrast'
s.render.filepath='//Typeball.png'
for o in studio.objects:o.hide_set(True)
for area in bpy.context.screen.areas:
    if area.type=='VIEW_3D':
        space=area.spaces.active
        space.region_3d.view_distance=3.8
        space.region_3d.view_rotation=s.camera.rotation_euler.to_quaternion()
        space.overlay.show_overlays=False
        space.shading.light='STUDIO';space.shading.studio_light='paint.sl'
        space.shading.color_type='MATERIAL';space.shading.show_cavity=True
        space.shading.cavity_type='BOTH'
        space.shading.background_type='WORLD'
        space.clip_start=.01
bpy.context.view_layer.objects.active=rig
rig.select_set(True)
if final:
    import bmesh
    for o in model.all_objects:
        if o.type!='MESH':continue
        bm=bmesh.new();bm.from_mesh(o.data)
        errors=sum(not e.is_manifold or not e.is_contiguous for e in bm.edges)
        if errors or bm.calc_volume(signed=True)<=0:print('CHECK',o.name,errors,bm.calc_volume(signed=True))
        bm.free()
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(root/'Typeball.blend'),compress=True)
    bpy.ops.object.select_all(action='DESELECT')
    for ob in model.all_objects:ob.select_set(True)
    # Standard glTF PBR values and metre units, without Cycles-only nodes.
    links=[]
    for mat in [frost,bevel,nickel,channel,blue,emboss,gasket]:
        tree=mat.node_tree
        for socket in ['Base Color','Normal']:
            for link in list(tree.nodes['Principled BSDF'].inputs[socket].links):
                links.append((tree,link.from_socket,link.to_socket))
                tree.links.remove(link)
    rig.scale=(.014,)*3
    bpy.context.view_layer.update()
    bpy.ops.export_scene.gltf(filepath=str(root/'Typeball.glb'),use_selection=True,export_format='GLB',export_extras=True,export_animations=False)
    rig.scale=(1,1,1)
    for tree,a,b in links:tree.links.new(a,b)
    bpy.context.view_layer.update()
s.cycles.device='CPU'
for ob in studio.objects:ob.hide_set(False)
def render(file):
    s.render.filepath=str(root/file) if final else '/tmp/'+file
    bpy.ops.render.render(write_still=True)
if final:s.cycles.samples=48
render('Typeball.png')
if 'test' in args:
    s.camera=alt;render('Crown.png')
    s.camera=rear;render('Reverse.png')
if final:
    s.render.resolution_x=s.render.resolution_y=1280
    s.cycles.samples=32
    s.camera=alt;render('Crown.png')
    s.camera=rear;render('Reverse.png')
    # Render an enlarged centre detail directly from the reference camera.
    s.camera=bpy.data.objects['01  /  Reference']
    s.cycles.samples=44
    r=s.render
    r.resolution_x=r.resolution_y=4200
    r.use_border=True;r.use_crop_to_border=True
    r.border_min_x=.335;r.border_max_x=.665
    r.border_min_y=.333;r.border_max_y=.646
    render('Detail.png')

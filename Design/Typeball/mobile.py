"""Write shared housing and interchangeable type wheels in SceneKit coordinates."""
import os
from pathlib import Path
import struct
from math import atan2, cos, hypot, pi, remainder

IOS = Path(__file__).resolve().parents[2]/'iOS'/'MechanicalUI'/'selectric'
# TYPEBALL_OUT sends Android-only wheels to the app's assets; the shell stays in iOS only.
OUT = Path(os.environ.get('TYPEBALL_OUT', IOS))

class Mesh:
    # Float32 position, normal and two shader inputs; then UInt16 triangle indices.
    def __init__(self):
        self.vertices=bytearray()
        self.indices=bytearray()

    def append(self,points,normals,faces,coords):
        offset=len(self.vertices)//32
        for p,n,(u,v) in zip(points,normals,coords,strict=True):
            self.vertices.extend(struct.pack('<8f',p.x,p.z,-p.y,n.x,n.z,-n.y,u,v))
        for i,j,k in faces:
            self.indices.extend(struct.pack('<3H',offset+i,offset+j,offset+k))

    def write(self,name):
        out=OUT/f'typeball-{name}.bin'
        count=len(self.vertices)//32
        assert 0<count<65536
        out.write_bytes(struct.pack('<I',count)+self.vertices+self.indices)
        print(out.name,count,'vertices,',len(self.indices)//6,'triangles')

def panel_uv(p,slot,bounds,old_bounds,heights,aspect):
    # Invert build.place so that the occlusion under each die tracks its outline.
    row,col=divmod(slot,14)
    mid=(bounds[row+1]+bounds[row+2])/2
    t=atan2(p.z/aspect,hypot(p.x,p.y))
    da=remainder(atan2(p.x,-p.y)-(col-6.5)*pi/7,2*pi)
    original=(old_bounds[row+1]+old_bounds[row+2])/2
    latitude=original+(t-mid)/1.22
    x=da*cos(latitude)**.77*cos(original)**.23/(1.08*heights[row])
    y=(latitude-original)*aspect/heights[row]
    return (-10+(col+.5+x/2)/14,(row+.5-y/2)/3)

def export(model,tags,source,place,bounds,old_bounds,heights,aspect):
    housing=Mesh()
    for ob in model.all_objects:
        if ob.type!='MESH':continue
        m=ob.data
        mat=tags[ob.active_material]
        m.calc_loop_triangles()
        points=[v.co+ob.location for v in m.vertices]
        normals=[v.vector for v in m.vertex_normals]
        # Blender's custom panel normals live on the corners.
        if m.has_custom_normals:
            for loop,normal in zip(m.loops,m.corner_normals):
                normals[loop.vertex_index]=normal.vector
        faces=[t.vertices[:] for t in m.loop_triangles if not (mat==-1 and t.polygon_index==0)]
        if 'slot' in ob:
            coords=[panel_uv(p,ob['slot'],bounds,old_bounds,heights,aspect) for p in points]
        else:
            coords=[(mat,0)]*len(points)
        housing.append(points,normals,faces,coords)
    if OUT == IOS: housing.write('shell')

    for page,rows in source['pages'].items():
        wheel=Mesh()
        for r,row in enumerate(rows):
            for j,char in enumerate(row):
                verts,faces,norm=source['glyphs'][char]
                points,normals=place(verts,norm,r,j)
                # Omit the buried back. The bevel interpolates to the inked face.
                levels=[max(0.,z/.140) for x,y,z in verts]
                outer=[face for face in faces if any(levels[i]>0 for i in face)]
                wheel.append(points,normals,outer,[(r*14+j,h) for h in levels])
        wheel.write(page)

"""Generate watertight, bevelled type outlines for build.py on macOS.
uv run --with fonttools,numpy,shapely,triangle outlines.py
"""
from fontTools.pens.basePen import BasePen
from fontTools.ttLib import TTFont
import numpy as np
import shapely as sh
from shapely.geometry import Polygon, Point, LineString, box
from shapely.affinity import scale, translate
import triangle, math, json, pathlib, sys
from collections import Counter

font=TTFont('/System/Library/Fonts/Supplemental/Rockwell.ttc',fontNumber=0)
class Trace(BasePen):
    def __init__(self):
        super().__init__(font.getGlyphSet())
        self.loops=[]
    def _moveTo(self,a):
        self.loops.append([a])
    def _lineTo(self,a):
        self.loops[-1].append(a)
    def _qCurveToOne(self,b,c):
        a=np.array(self.loops[-1][-1])
        for t in np.linspace(0,1,10)[1:]:
            self._lineTo(tuple((1-t)**2*a+2*t*(1-t)*np.array(b)+t*t*np.array(c)))
    def _closePath(self): pass

def fit(g,w,h):
    l,b,r,t=g.bounds
    return scale(translate(g,-(r+l)/2,-(t+b)/2),w/(r-l),h/(t-b),origin=(0,0))
def oval(x,y,w,h):
    return scale(Point(x,y).buffer(1,quad_segs=36),w,h)
def bars(*rects):
    return sh.union_all([box(*p) for p in rects])
def glyph(c):
    p=Trace()
    font.getGlyphSet()[font.getBestCmap()[ord(c)]].draw(p)
    g=Polygon()
    for pts in p.loops: g=g.symmetric_difference(Polygon(pts).buffer(0))
    w={'T':.85,'Y':.89,'Z':.79,'H':.90,'I':.49,'J':.73,'L':.69,'K':.88,'G':.89,'E':.77,'F':.79,'R':.85,'M':.96,'U':.87,'A':.90,'P':.77,'W':.99,'1':.52,'!':.25,'?':.68,'&':.94,'+':.78,'@':.95,'#':.86}.get(c, min(.905,max(.665,(g.bounds[2]-g.bounds[0])/1507)))
    h=.76 if c=='+' else 1
    # Keep punctuation proportional on the app's number and symbol wheels.
    if c in ".,·:;-'’\"_~^*=|/\\()[]{}<>":
        w,h={
            '.':(.24,.24),'·':(.24,.24),',':(.26,.39),':':(.24,.72),';':(.26,.84),
            '-':(.65,.17),"'":(.17,.38),'’':(.26,.39),'"':(.47,.38),'_':(.83,.15),
            '~':(.83,.34),'^':(.77,.51),'*':(.76,.74),'=':(.83,.49),'|':(.16,1)
        }.get(c,(.44 if c in '()[]{}' else .71, .84 if c in '<>' else 1))
    g=fit(g,w-.031,h-.031).buffer(.0155)
    if c=='I':
        g=bars((-.25,0,.25,.154),(-.1,0,.1,1),(-.25,.846,.25,1))
    if c=='H':
        g=bars((0,0,.409,.155),(.491,0,.90,.155),(0,.845,.409,1),(.491,.845,.90,1),(.108,0,.304,1),(.596,0,.792,1),(.25,.426,.65,.583))
    if c=='T':
        g=bars((-.425,.853,.425,1),(-.1,0,.1,.93),(-.22,0,.22,.154),(-.425,.652,-.279,1),(.279,.652,.425,1))
    if c=='J':
        g=bars((.28,.845,.73,1),(.402,.291,.602,1)).union(oval(.301,.294,.301,.294).difference(oval(.301,.294,.101,.123)).intersection(box(-1,-1,1,.295))).union(oval(.1,.297,.1,.105))
    if c=='G':
        g=oval(.442,.5,.442,.5).difference(oval(.442,.5,.244,.33)).difference(box(.485,.38,1,.608)).union(bars((.48,.378,.927,.534),(.686,.008,.85,.5),(.703,.625,.854,.985)))
    if c=='Y':
        g=bars((0,.846,.403,1),(.487,.846,.89,1),(.23,0,.66,.153),(.347,0,.543,.452)).union(Polygon([(.065,.89),(.267,.89),(.445,.582),(.636,.89),(.825,.89),(.541,.372),(.35,.372)]))
    if c in 'EFL':
        g=bars((0,0,.74 if c!='F' else .449,.154),(.12,0,.313,1),(0,.85,.741 if c!='L' else .44,1))
        if c!='L': g=g.union(bars((.593,.664,.741,1),(.20,.435,.538,.576),(.431,.343,.556,.67)))
        if c!='F': g=g.union(box(.592,0,.74,.337))
    # Round both the inside and outside of the slab serifs.
    g=g.buffer(.022).buffer(-.022).buffer(-.032).buffer(.032)
    return fit(g,w,h)

# Lowercase shares one scale and baseline: cap height .95, x-height .66, ascenders to
# descenders span about 1.34 cap heights inside the +-0.64 local relief envelope.
LOW_S = .95 / 1507
LOW_BASE = -.328
LOW_MAX_W = .94
SYM_MAX_W = .90

def trace_glyph(c):
    name = font.getBestCmap()[ord('Δ' if c == '∆' else c)]
    p = Trace()
    font.getGlyphSet()[name].draw(p)
    g = Polygon()
    for pts in p.loops: g = g.symmetric_difference(Polygon(pts).buffer(0))
    return g

def stroke(pts, w):
    return LineString(pts).buffer(w/2, cap_style=2, join_style=2)

def drawn_glyph(c):
    if c == '√':
        return sh.union_all([stroke([(110, 900), (430, 0), (1300, 1500)], 215), box(1260, 1395, 1660, 1605)])
    if c == '✓':
        return stroke([(130, 840), (480, 40), (1440, 1490)], 215)
    if c == '、':
        return stroke([(250, 330), (540, -40)], 235)
    if c == '「':
        return sh.union_all([box(180, -450, 375, 1500), box(180, 1305, 1050, 1500)])
    if c == '」':
        return sh.union_all([box(855, -450, 1050, 1500), box(180, -450, 1050, -255)])

SYM_SPEC = {
    '•': dict(k=1.08, center=.03),
    '°': dict(k=.85, center=.42),
    '™': dict(h=.40, center=.43, maxw=.88),
    '©': dict(k=.80, center=.04),
    '®': dict(k=.80, center=.04),
    '∆': dict(k=.82, maxw=.90),
    '√': dict(h=.86, center=0),
    '✓': dict(h=.80, center=.03),
    '、': dict(bottom=-.52),
    '$': dict(k=.88, base=-.32),
}

def mobile_glyph(c):
    if c.isascii() and (c.isupper() or c.isdigit()):
        return glyph(c)
    if 'a' <= c <= 'z':
        g = trace_glyph(c)
        l, b, r, t = g.bounds
        sy = LOW_S
        sx = min(sy, LOW_MAX_W/(r-l))
        g = scale(g, sx, sy, origin=(0,0))
        cx = font.getGlyphSet()[font.getBestCmap()[ord(c)]].width/2
        g = translate(g, xoff=-cx*sx, yoff=LOW_BASE)
    else:
        g = drawn_glyph(c) if c in '√✓、」「' else trace_glyph(c)
        sp = SYM_SPEC.get(c, {})
        sy = sp['h']/(g.bounds[3]-g.bounds[1]) if 'h' in sp else LOW_S*sp.get('k', 1)
        l, b, r, t = g.bounds
        sx = min(sy, sp.get('maxw', SYM_MAX_W)/(r-l))
        g = scale(g, sx, sy, origin=(0,0))
        l, b, r, t = g.bounds
        yoff = sp['center']-(b+t)/2 if 'center' in sp else sp['bottom']-b if 'bottom' in sp else sp.get('base', LOW_BASE)
        g = translate(g, xoff=-(l+r)/2, yoff=yoff)
    # Gentle corner softening that keeps slab serifs and inner counters open.
    g = g.buffer(.010, quad_segs=6).buffer(-.010).buffer(-.014, quad_segs=6).buffer(.014, quad_segs=6)
    l, b, r, t = g.bounds
    dy = max(0, -.635-b) - max(0, t-.645)
    if dy: g = translate(g, yoff=dy)
    return g

def rings(g):
    for poly in sh.get_parts(sh.orient_polygons(g)):
        for ring in [poly.exterior,*poly.interiors]:
            yield np.array(ring.coords)[:-1]

def mesh(g,profile,step):
    v=[]; f=[]; normals=[]
    def fill(region,paths,flat=False):
        if region.is_empty: return
        idx=[]; seg=[]
        for loop in paths:
            idx.extend(loop)
            seg.extend(zip(loop,loop[1:]+loop[:1]))
        if len(idx)!=len(set(idx)): raise ValueError('overlapping outlines')
        mp={n:i for i,n in enumerate(idx)}
        pts=[v[i][:2] for i in idx]
        if flat:
            a,b,c,d=region.bounds
            x,y=np.meshgrid(np.arange(a+step,c,step),np.arange(b+step,d,step))
            keep=sh.contains_xy(region.buffer(-step*.51),x,y)
            for u,w in zip(x[keep],y[keep]):
                pts.append((u,w));idx.append(len(v));v.append((u,w,profile[-1][1]));normals.append((0,0,1))
        tri=triangle.triangulate(dict(vertices=pts,segments=[(mp[i],mp[j]) for i,j in seg]),'pQY')['triangles']
        centers=np.asarray(pts)[tri].mean(axis=1)
        for a,b,c in np.array(idx)[tri[sh.contains_xy(region,centers[:,0],centers[:,1])]]:
            f.append((int(a),int(b),int(c)))
    prev=None
    for offset,z,angle in profile:
        geom=g.buffer(offset,quad_segs=8).simplify(step*.012,preserve_topology=True).segmentize(step)
        paths=[]
        for xy in rings(geom):
            delta=np.roll(xy,-1,axis=0)-xy
            delta/=np.linalg.norm(delta,axis=1,keepdims=True)
            tangent=delta+np.roll(delta,1,axis=0)
            tangent/=np.linalg.norm(tangent,axis=1,keepdims=True)
            paths.append(list(range(len(v),len(v)+len(xy))))
            for (x,y),(tx,ty) in zip(xy,tangent):
                v.append((x,y,z)); normals.append((ty*math.cos(angle),-tx*math.cos(angle),math.sin(angle)))
        if prev is None:
            fill(geom,paths)
            f=[(c,b,a) for a,b,c in f]
        else:
            assert prev.covers(geom)
            fill(prev.difference(geom),old+paths)
        prev=geom; old=paths
    fill(geom,paths,True)
    edges=Counter(tuple(sorted(pair)) for face in f for pair in zip(face,face[1:]+face[:1]))
    assert set(edges.values())=={2}
    return [np.round(v,7).tolist(),f,np.round(normals,6).tolist()]

if __name__=='__main__':
    out={}
    profile=[(.019,-.019,.24),(.014,.004,.24),(.000,.069,.28),(-.004,.080,.57),(-.017,.095,.78),(-.029,.105,.91),(-.038,.109,1.26),(-.047,.111,math.pi/2)]
    chars='ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789&+?!#@'
    mobile=len(sys.argv)>2
    if mobile:
        # Tall straight walls with a tight arris, as on the app icon.
        profile=[(.019,-.019,.24),(.014,.004,.22),(.003,.107,.18),(-.001,.119,.50),(-.009,.130,.80),(-.018,.137,1.15),(-.028,.140,math.pi/2)]
        pages=json.loads(pathlib.Path(sys.argv[2]).read_text())
        chars=sorted({key for rows in pages.values() for row in rows for key in row})
        outlines={}
        # Keep the full-width shoulder of the bevel and distinct normals on the face.
        for rows in pages.values():
            extra=sum(rows,[])
            for r,row in enumerate(rows):
                row.extend(extra[(r*8+j)%len(extra)] for j in range(len(row),14))
    for c in chars:
        print(c,flush=True,end=' ')
        if mobile:
            shape=mobile_glyph(c).simplify(.002)
            outlines[c]=shape
            out[c]=mesh(shape,profile,.071)
        else:
            out[c]=mesh(glyph(c),profile,.042)
    if mobile:
        from occlusion import bake
        bake(pages,outlines,profile)
        out=dict(pages=pages,glyphs=out)
    dst=pathlib.Path(sys.argv[1] if len(sys.argv)>1 else '/tmp/typeball-glyphs.json')
    dst.write_text(json.dumps(out,separators=(',',':')))
    print(dst,sum(len(m[0]) for m in (out["glyphs"] if mobile else out).values()),'vertices')

"""Generate watertight, bevelled type outlines for build.py on macOS.
uv run --with fonttools,numpy,shapely,triangle outlines.py
"""
from fontTools.pens.basePen import BasePen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
import numpy as np
import shapely as sh
from shapely.geometry import Polygon, LineString, box
from shapely.affinity import scale, translate
import triangle, math, json, pathlib, sys
from collections import Counter

font=TTFont(pathlib.Path(__file__).resolve().parent/'fonts'/'ZillaSlab-SemiBold.ttf')
# Outlines are scaled to a 1507-unit cap height; the constants below use that unit.
K=1507/font['OS/2'].sCapHeight
# Zilla's default figures are old-style; its 'lnum' feature holds the lining
# forms of the digits, brackets and # % $ and friends.
gsub=font['GSUB'].table
LINING={a:b for r in gsub.FeatureList.FeatureRecord if r.FeatureTag=='lnum'
        for i in r.Feature.LookupListIndex for t in gsub.LookupList.Lookup[i].SubTable
        for a,b in getattr(t,'ExtSubTable',t).mapping.items()}
def glyph_name(c):
    name=font.getBestCmap()[ord(c)]
    return LINING.get(name,name)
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

# Uppercase and digits: cap height 1, centred, Zilla's own widths narrowed a
# little so the widest letters stay inside their panel.
CAP_X = .88
CAP_MAX_W = .96
# Lowercase shares one scale and baseline: cap height .904, so Zilla's ascenders
# to descenders just fit the +-0.64 local relief envelope.
LOW_S = .904 / 1507
LOW_BASE = -.325
LOW_MAX_W = .94
SYM_MAX_W = .90

def trace_glyph(c):
    p = Trace()
    font.getGlyphSet()[glyph_name(c)].draw(TransformPen(p, (K,0,0,K,0,0)))
    g = Polygon()
    for pts in p.loops: g = g.symmetric_difference(Polygon(pts).buffer(0))
    return g

def soften(g):
    # Gentle corner softening that keeps slab serifs and inner counters open.
    return g.buffer(.010, quad_segs=6).buffer(-.010).buffer(-.014, quad_segs=6).buffer(.014, quad_segs=6)

def glyph(c):
    g = trace_glyph(c)
    l, b, r, t = g.bounds
    sy = 1/1507
    g = scale(g, min(sy*CAP_X, CAP_MAX_W/(r-l)), sy, origin=(0,0))
    l, b, r, t = g.bounds
    return soften(translate(g, xoff=-(l+r)/2, yoff=-.5))

def stroke(pts, w):
    return LineString(pts).buffer(w/2, cap_style=2, join_style=2)

# Zilla Slab has no CJK punctuation. Stroke width matches its stems.
STEM = 250

def drawn_glyph(c):
    if c == '、':
        return stroke([(250, 330), (540, -40)], 235)
    if c == '「':
        return sh.union_all([box(180, -450, 180+STEM, 1500), box(180, 1500-STEM, 1050, 1500)])
    if c == '」':
        return sh.union_all([box(1050-STEM, -450, 1050, 1500), box(180, -450, 1050, -450+STEM)])

SYM_SPEC = {
    '•': dict(k=1.08, center=.03),
    '°': dict(k=.85, center=.42),
    '™': dict(h=.40, center=.43, maxw=.88),
    '©': dict(h=.68, center=.04, grow=.008),
    '®': dict(h=.68, center=.04, grow=.008),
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
        cx = font.getGlyphSet()[font.getBestCmap()[ord(c)]].width*K/2
        g = translate(g, xoff=-cx*sx, yoff=LOW_BASE)
    else:
        g = drawn_glyph(c) if c in '、」「' else trace_glyph(c)
        sp = SYM_SPEC.get(c, {})
        sy = sp['h']/(g.bounds[3]-g.bounds[1]) if 'h' in sp else LOW_S*sp.get('k', 1)
        l, b, r, t = g.bounds
        sx = min(sy, sp.get('maxw', SYM_MAX_W)/(r-l))
        g = scale(g, sx, sy, origin=(0,0))
        l, b, r, t = g.bounds
        yoff = sp['center']-(b+t)/2 if 'center' in sp else sp['bottom']-b if 'bottom' in sp else sp.get('base', LOW_BASE)
        g = translate(g, xoff=-(l+r)/2, yoff=yoff)
        # Hairline rings of the circled marks need weight to survive the bevel.
        if 'grow' in sp: g = g.buffer(sp['grow'])
    g = soften(g)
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

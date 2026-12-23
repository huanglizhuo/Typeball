"""Draws the Typeball icon: slab letters projected on a sphere, written as plain SVG paths.

Run `python3 make_icon.py`; it rewrites the SVG files beside it. No font is used.
"""
import math, os, re
OUT=os.path.dirname(os.path.abspath(__file__))
S=.15; SER=.11   # stroke and serif thickness, letter box 0..1, y up
def seg(a,b,w=S):
    (x0,y0),(x1,y1)=a,b; L=math.hypot(x1-x0,y1-y0); nx,ny=-(y1-y0)/L*w/2,(x1-x0)/L*w/2
    n=max(2,int(L/.06)); q=[]
    for i in range(n+1): t=i/n; q.append((x0+(x1-x0)*t+nx,y0+(y1-y0)*t+ny))
    for i in range(n,-1,-1): t=i/n; q.append((x0+(x1-x0)*t-nx,y0+(y1-y0)*t-ny))
    return q
def box(x0,y0,x1,y1):
    return seg((x0,(y0+y1)/2),(x1,(y0+y1)/2),y1-y0) if x1-x0>=y1-y0 else seg(((x0+x1)/2,y0),((x0+x1)/2,y1),x1-x0)
def ring(cx,cy,rx,ry,w=S):
    o=[(cx+rx*math.cos(a),cy+ry*math.sin(a)) for a in [i*math.tau/40 for i in range(41)]]
    i=[(cx+(rx-w)*math.cos(a),cy+(ry-w*.9)*math.sin(a)) for a in [-i*math.tau/40 for i in range(41)]]
    return o,i
foot=lambda x,y,w=.36: box(x-w/2,y,x+w/2,y+SER)
G={
'T':[box(.02,.85,.98,1),box(.02,.66,.02+S*.8,.9),box(.98-S*.8,.66,.98,.9),box(.5-S*.58,0,.5+S*.58,.9),foot(.5,0,.46)],
'H':[box(.14,0,.14+S,1),box(.71,0,.86,1),box(.2,.43,.8,.56),foot(.215,0),foot(.785,0),foot(.215,.89),foot(.785,.89)],
'I':[box(.5-S/2,0,.5+S/2,1),foot(.5,0,.6),foot(.5,.89,.6)],
'E':[box(.16,0,.16+S,1),box(.02,0,.92,.13),box(.02,.87,.92,1),box(.2,.44,.66,.56),box(.8,0,.92,.3),box(.8,.7,.92,1),box(.56,.34,.66,.66)],
'F':[box(.16,0,.16+S,1),foot(.235,0,.46),box(.02,.87,.92,1),box(.2,.44,.66,.56),box(.8,.7,.92,1),box(.56,.34,.66,.66)],
'L':[box(.2,0,.2+S,1),box(.04,0,.92,.13),box(.8,0,.92,.34),foot(.275,.89,.46)],
'A':[seg((.17,.05),(.5,.98)),seg((.83,.05),(.5,.98)),box(.28,.3,.72,.42),foot(.17,0,.34),foot(.83,0,.34),box(.36,.89,.6,1)],
'N':[box(.14,0,.14+S*.85,1),box(.73,0,.86,1),seg((.2,.97),(.8,.03),S),foot(.2,0),foot(.8,.89),box(.02,.89,.24,1)],
'Y':[box(.5-S/2,0,.5+S/2,.5),seg((.5,.46),(.14,.95)),seg((.5,.46),(.86,.95)),foot(.5,0,.44),foot(.15,.89,.34),foot(.85,.89,.34)],
'O':list(ring(.5,.5,.46,.51)),
'P':[box(.16,0,.16+S,1),foot(.235,0,.46),box(.02,.88,.6,1),box(.2,.42,.6,.54),*ring(.58,.71,.32,.29)],
}
class Ball:
    def __init__(s,cx,cy,r,pitch=0,roll=0,yaw=0): s.c=(cx,cy);s.r=r;s.p,s.o,s.y=map(math.radians,(pitch,roll,yaw))
    def raw(s,x,y,z):
        x,z=x*math.cos(s.y)+z*math.sin(s.y),-x*math.sin(s.y)+z*math.cos(s.y)
        y,z=y*math.cos(s.p)-z*math.sin(s.p),y*math.sin(s.p)+z*math.cos(s.p)
        x,y=x*math.cos(s.o)-y*math.sin(s.o),x*math.sin(s.o)+y*math.cos(s.o)
        return s.c[0]+s.r*x,s.c[1]-s.r*y,z
    def at(s,lon,lat,k=1):
        a,b=math.radians(lon),math.radians(lat)
        return s.raw(k*math.sin(a)*math.cos(b),k*math.sin(b),k*math.cos(a)*math.cos(b))
    def glyph(s,ch,lon,lat,w,h,dx=0,dy=0):
        d=''
        for poly in G[ch]:
            p=[s.at(lon+(u-.5)*w/math.cos(math.radians(lat)),lat+(v-.5)*h) for u,v in poly]
            if min(q[2] for q in p)<.03: return ''
            hole=ch in 'OP' and poly in (G[ch][1:2] if ch=='O' else G[ch][-1:])
            area=sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(p,p[1:]+p[:1]))
            if (area<0)!=hole: p=p[::-1]
            d+='M'+'L'.join(f'{x+dx:.1f} {y+dy:.1f}' for x,y,_ in p)+'Z'
        return d
def hull(p):
    p=sorted(set((round(a,1),round(b,1)) for a,b,*_ in p))
    def half(p):
        h=[]
        for q in p:
            while len(h)>1 and (h[-1][0]-h[-2][0])*(q[1]-h[-2][1])-(h[-1][1]-h[-2][1])*(q[0]-h[-2][0])<=0: h.pop()
            h.append(q)
        return h[:-1]
    return half(p)+half(p[::-1])
path=lambda p:'M'+'L'.join(f'{q[0]:.1f} {q[1]:.1f}' for q in p)+'Z'
def mix(a,b,t):
    A,B=[[int(c[i:i+2],16) for i in (1,3,5)] for c in (a,b)]
    return '#'+''.join(f'{round(x+(y-x)*t):02x}' for x,y in zip(A,B))
INK,IVORY,BG,ORANGE='#212427','#F3EBDC','#E1DCD2','#FF833D'
def ball(b,rows,top=58,bottom=-50,skirt=.15,teeth=40,relief=7,latch=True):
    circ=lambda lat,k=1,dy=0:[b.raw(k*math.cos(math.radians(lat))*math.sin(a),math.sin(math.radians(lat))+dy,k*math.cos(math.radians(lat))*math.cos(a)) for a in [i*math.tau/90 for i in range(90)]]
    o=[]
    # skirt and its teeth
    lo=math.radians(bottom); k=.93
    o.append(f'<path fill="#0E1114" d="{path(hull(circ(bottom,k)+circ(bottom,k,-skirt)))}"/>')
    d=''
    for i in range(teeth):
        a0,a1=(i+.22)*math.tau/teeth,(i+.78)*math.tau/teeth; rr=k*math.cos(lo)
        q=[b.raw(rr*math.sin(a),math.sin(lo)+y,rr*math.cos(a)) for a,y in((a0,-.03),(a1,-.03),(a1,-skirt-.055),(a0,-skirt-.055))]
        if min(p[2] for p in q)>-.25 and b.raw(rr*math.sin(a0),0,rr*math.cos(a0))[2]>b.raw(0,0,0)[2]: d+=path(q)
    o.append(f'<path fill="#3A4045" d="{d}"/>')
    body=hull([b.at(lo_,la) for la in range(bottom,top+1,2) for lo_ in range(0,360,4)])
    o.append(f'<path fill="url(#body)" d="{path(body)}"/>')
    lows='';marks=[]
    for lat,h,w,items in rows:
        for lon,ch in items:
            z=b.at(lon,lat)[2]
            g=b.glyph(ch,lon,lat,w,h)
            if not g: continue
            lows+=b.glyph(ch,lon,lat,w,h,relief*.7,relief)
            marks.append((mix('#4A5055',IVORY,max(0,min(1,(z-.12)/.72))),g))
    o.append(f'<path fill="#0B0D0F" d="{lows}"/>')
    o+= [f'<path fill="{c}" d="{g}"/>' for c,g in marks]
    # cap: collar, plate, orange latch
    o.append(f'<path fill="#0E1114" d="{path(hull(circ(top,1.03)+circ(top,1.03,.05)))}"/>')
    o.append(f'<path fill="#4A5156" d="{path(hull(circ(top,1.0,.055)))}"/>')
    if latch:
        y=math.sin(math.radians(top))+.055; rr=math.cos(math.radians(top));
        def slab(x0,x1,z0,z1,y0,y1): return [b.raw(x*rr,yy,z*rr) for x in(x0,x1) for z in(z0,z1) for yy in(y0,y1)]
        o.append(f'<path fill="#C9551B" stroke="#C9551B" stroke-width="10" stroke-linejoin="round" d="{path(hull(slab(-.62,.62,-.24,.24,y,y+.085)))}"/>')
        o.append(f'<path fill="{ORANGE}" stroke="{ORANGE}" stroke-width="10" stroke-linejoin="round" d="{path(hull(slab(-.62,.62,-.24,.24,y+.085,y+.09) if b.p>.1 else slab(-.62,.62,-.24,.24,y+.02,y+.085)))}"/>')
    return '\n'.join(o)
def svg(name,title,defs,content,bg=BG):
    open(f'{OUT}/{name}.svg','w').write(f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" role="img">
<title>{title}</title>
<defs>{defs}</defs>
{f'<rect width="1024" height="1024" fill="{bg}"/>' if bg else ''}
{content}
</svg>
''')
body=lambda *c:f'<radialGradient id="body" cx=".3" cy=".2" r=".85"><stop offset="0" stop-color="{c[0]}"/><stop offset=".38" stop-color="{c[1]}"/><stop offset="1" stop-color="{c[2]}"/></radialGradient>'
LIGHT=body('#5A6268','#31363A','#15181A'); DARK=body('#87919A','#565E65','#2C3135')
b=Ball(574,440,345,pitch=27,roll=-17)
rows=[(-6,44,37,[(0,'T')]),(-4,27,24,[(-39,'H'),(39,'N'),(-69,'L'),(69,'E')]),(33,18,18,[(-60,'O'),(-30,'P'),(0,'L'),(30,'F'),(60,'I')]),(-39,14,15,[(-36,'Y'),(-12,'O'),(12,'E'),(36,'A')])]
BALL=ball(b,rows)
flat=lambda ch,x,y,w,h:''.join('M'+'L'.join(f'{x+u*w:.1f} {y+h-v*h:.1f}' for u,v in p)+'Z' for p in G[ch])
paper=lambda fill,edge,y=716:f'<path fill="{fill}" d="M0 {y}H1024V1024H0Z"/><path fill="{edge}" d="M0 {y-6}H1024V{y+4}H0Z"/>'
shadow=lambda c:f'<ellipse cx="574" cy="820" rx="270" ry="22" fill="{c}"/>'
printed=lambda ink,cursor=ORANGE,x=128:f'<path fill="{ink}" d="{flat("T",x,776,138,164)}"/><rect x="{x+172}" y="906" width="138" height="34" rx="6" fill="{cursor}"/>'
svg('icon','Typeball',LIGHT,paper('#FBF8F1','#CFC7B9')+shadow('#D8D0C2')+BALL+printed(INK))
svg('icon-dark','Typeball',DARK,paper('#23282C','#0C0E10')+shadow('#171B1E')+BALL+printed(IVORY),'#14171A')
# The ball alone, for the home page and the launch screen.
svg('mark','Typeball',LIGHT,f'<g transform="translate(-154 45) scale(1.16)">{BALL}</g>'.replace('-154 45','-154 -22'),None)
# Android: 1024 is 108 dp, launchers may cut a circle of 72 dp; the scene is smaller and closer together.
K=.56; Y=512+(716-512)*K-6
fit=f'translate({512-535*K:.1f} {512-512*K-6:.1f}) scale({K})'
svg('android-background','Typeball','',paper('#FBF8F1','#CFC7B9',round(Y)))
svg('android-foreground','Typeball',LIGHT,f'<g transform="{fit}">{shadow("#D8D0C2")}{BALL}{printed(INK,x=176)}</g>',None)
# One colour for themed icons: the letters are holes in the ball.
hole=re.sub(r'fill="[^"]*"','fill="#000"',''.join(re.findall(r'<path fill="#[0-9a-f]{6}" d="[^"]*"/>',BALL)))
sil=[f'<path d="{d}"/>' for d in re.findall(r'<path fill="(?:#0E1114|url\(#body\)|#4A5156)" d="([^"]*)"',BALL)]
latch=re.findall(r'<path fill="#FF833D"[^>]* d="([^"]*)"',BALL)[0]
svg('android-monochrome','Typeball',f'<mask id="letters" maskUnits="userSpaceOnUse" x="0" y="0" width="1024" height="1024"><rect width="1024" height="1024" fill="#fff"/>{hole}<path fill="#000" d="{latch}"/></mask>',
    f'<g transform="{fit}" fill="#fff"><g mask="url(#letters)">{"".join(sil)}</g>{printed("#fff","#fff",176)}</g>',None)

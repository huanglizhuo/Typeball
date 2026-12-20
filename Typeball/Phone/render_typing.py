"""Render the animation in regions, caching identical holds/repeated key presses."""
import sys, json, bpy
from pathlib import Path
theme,dest=sys.argv[sys.argv.index('--')+1:][:2]
out=Path(dest)/theme
out.mkdir(parents=True,exist_ok=True)
scene=next(s for s in bpy.data.scenes if s.name.endswith(theme))
bpy.context.window.scene=scene
r=scene.render; W,H=r.resolution_x,r.resolution_y
assert (W,H)==(1040,1200)
r.use_persistent_data=True;scene.cycles.use_animated_seed=False
timeline=sorted((m.frame,m.name.split()[0]) for m in scene.timeline_markers)
assert len(timeline)==8
def render(tag,f,region,spp=16):
    path=out/(tag+'.png')
    if path.exists():return
    x,y,x1,y1=region
    r.use_border=region!=(0,0,W,H)
    r.use_crop_to_border=True
    r.border_min_x=(x+.01)/W;r.border_max_x=min(1,(x1+.01)/W)
    r.border_min_y=(H-y1+.01)/H;r.border_max_y=min(1,(H-y+.01)/H)
    scene.cycles.samples=spp
    scene.frame_set(f);r.filepath=str(path)
    bpy.ops.render.render(write_still=True,scene=scene.name)
def frame(f):
    n=0;ball=1;cap=None
    for i,(hit,key) in enumerate(timeline):
        off=f-hit
        if off>=0:n=i+1 if i<4 else 7-i
        if off>=(-8 if i<4 else -3):
            if off <= (4 if i<4 else 11):ball=f
            else:ball=timeline[n-1][0]+5 if n else 1
        if -5<=off<=7:
            cap=(timeline[min(i,4)][0]+(0 if off==1 else off),key)
    layers=[]
    if n:layers.append(('paper'+str(n),timeline[n-1][0],(280,40,748,240)))
    if ball!=1:layers.append(('ball%03d'%ball,ball,(136,408,828,564)))
    if cap:
        a,key=cap
        if key=='Backspace':bounds=(804,840,W,1030)
        else:
            x=round(next(o.location.x for o in scene.objects if 'width_pt' in o and o.name.split('  /  ')[-1].split('.')[0]==key)*W/390)
            bounds=(x-95,582,min(x+100,W),766)
        layers.append(('key%03d'%a,a,bounds))
    return layers
frames=[frame(f) for f in range(1,scene.frame_end+1)]
(out/'timeline.json').write_text(json.dumps(dict(fps=r.fps,beats=timeline,frames=frames)))
render('base',1,(0,0,W,H),32)
for layers in frames:
    for name,f,bounds in layers:render(name,f,bounds)

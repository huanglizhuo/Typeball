"""Join Blender-rendered regions at original coordinates and add synchronized key recordings."""
import json, subprocess, sys
from pathlib import Path
import numpy as np, cv2, soundfile as sf

D=Path(__file__).resolve().parent
theme,tmp=sys.argv[1:3]
root=Path(tmp)/theme
data=json.loads((root/'timeline.json').read_text())
rate=48000
fps=data['fps']
samples=np.zeros(rate*len(data['frames'])//fps)
for f,key in data['beats']:
    sound='delete' if key=='Backspace' else key.lower()
    wave,sr=sf.read(D.parents[2]/'iOS'/'KeyboardAudio'/'Samples'/(sound+'.wav'))
    assert sr==rate
    start=round((f-1)*rate/fps)-np.argmax(np.abs(wave)>.1)
    samples[start:start+len(wave)]+=.92*wave
audio=root/'type.wav'
sf.write(audio,samples,rate)
base=cv2.imread(str(root/'base.png'))
H,W=base.shape[:2]
cmd=['ffmpeg','-hide_banner','-loglevel','error','-y','-f','rawvideo','-pix_fmt','bgr24','-s',f'{W}x{H}','-r',str(fps),'-i','pipe:0','-i',str(audio),'-vf','scale=out_color_matrix=bt709:out_range=tv','-c:v','libx264','-crf','14','-preset','medium','-pix_fmt','yuv420p','-colorspace','bt709','-color_primaries','bt709','-color_trc','bt709','-c:a','aac','-b:a','160k','-movflags','+faststart',str(D/(theme+'-Typing.mp4'))]
with subprocess.Popen(cmd,stdin=subprocess.PIPE) as enc:
    for regions in data['frames']:
        frame=base.copy()
        for name,_,(x,y,x1,y1) in regions:
            tile=cv2.imread(str(root/(name+'.png')))
            assert tile is not None and tile.shape==(y1-y,x1-x,3),name
            frame[y:y1,x:x1]=tile
        enc.stdin.write(frame.tobytes())
    enc.stdin.close()
    if enc.wait():raise RuntimeError('ffmpeg failed')

# A silent half-speed inspection view at the native resolution of the carriage.
if theme=='Ivory':
    closeup=D/'Typeball-Motion.mp4'
    with subprocess.Popen(['ffmpeg','-hide_banner','-loglevel','error','-y',
        '-f','rawvideo','-pix_fmt','bgr24','-s','692x156','-r',str(fps//2),'-i','pipe:0',
        '-vf','scale=out_color_matrix=bt709:out_range=tv','-c:v','libx264','-crf','12',
        '-pix_fmt','yuv420p','-colorspace','bt709','-color_primaries','bt709','-color_trc','bt709',
        '-movflags','+faststart',str(closeup)],stdin=subprocess.PIPE) as enc:
        for regions in data['frames']:
            ball=next((name for name,_,_ in regions if name.startswith('ball')),None)
            view=cv2.imread(str(root/(ball+'.png'))) if ball else base[408:564,136:828]
            enc.stdin.write(view.tobytes())
        enc.stdin.close()
        if enc.wait():raise RuntimeError('ffmpeg failed')

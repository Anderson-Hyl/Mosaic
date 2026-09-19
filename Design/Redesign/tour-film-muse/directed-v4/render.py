#!/usr/bin/env python3
"""Directed v4: cuts and scale changes mark feature effects, not just captions.

Keeps v3's surface art, 28.2s edit and music. Editorial inserts are deliberately
distinct from the physical canvas camera and do not claim new product UI.
"""
from __future__ import annotations
import argparse
from functools import lru_cache
import importlib.util
import json
import math
from pathlib import Path
import subprocess
import tempfile
from PIL import Image,ImageDraw,ImageFilter

OUT=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location('compact',OUT.parent/'compact-v3/render.py')
v=importlib.util.module_from_spec(spec);spec.loader.exec_module(v)
W,H,FPS,DURATION=1920,1080,60,28.2
FLOOR,INK,BLUE,MUTED,AMBER,WHITE=v.FLOOR,v.INK,v.BLUE,v.MUTED,v.AMBER,v.WHITE
ramp,mix,label,put=v.ramp,v.mix,v.label,v.put
WAIT=14.1066666667
CUTS=[5.7,9.4,WAIT,16.2,18.1,21.8]
PATHS=[[(370,875),(370,835),(610,835),(610,795)],[(370,875),(370,835),(1350,835),(1350,795)],[(425,930),(690,930),(690,945),(750,945)]]


def state(t):
    return 'work' if t<WAIT else 'waiting' if t<16.2 else 'question' if t<24.2 else 'continue'


def reply(t):
    return -1 if t<22.0 else min(len(v.REPLY),int((t-22.0)/1.4*len(v.REPLY)))


def backdrop(cam=(960,620,1),grid=True):
    im=Image.new('RGBA',(W,H),(*FLOOR,255))
    if grid: v.floor(im,cam)
    return im


def hub(im,cam):
    x,y=v.pt(370,930,cam);r=55*cam[2]
    lay=Image.new('RGBA',(W,H));d=ImageDraw.Draw(lay)
    d.ellipse((x-r,y-r+3,x+r,y+r+3),fill=(163,190,223))
    d.ellipse((x-r,y-r,x+r,y+r),fill=(227,239,252),outline=(106,163,231),width=2)
    label(lay,'Release',x,y,21*cam[2],INK,560);put(im,lay)


def world(t,cam,only=None,wires=True):
    im=backdrop(cam)
    if wires:
        for i,path in enumerate(PATHS):v.path(im,path,ramp(t,9.44+i*.08,10.45+i*.08),cam)
    for kind,(wx,wy,w,h) in v.TILES.items():
        if only and kind not in only:continue
        x,y=v.pt(wx,wy,cam);z=cam[2]
        v.card(im,kind,(x,y,w*z,h*z),state(t),reply(t),t>=7,18.6<=t<21.8)
    if wires:hub(im,cam)
    return im


@lru_cache(maxsize=1)
def soft_context():
    context=world(12,(960,620,.9)).filter(ImageFilter.GaussianBlur(18))
    return Image.blend(Image.new('RGBA',(W,H),(*FLOOR,255)),context,.12)


def two_lines(im,a,b,x=960,y=130,size=68,opacity=1,anchor='mm'):
    label(im,a,x,y,size,INK,600,opacity,anchor)
    label(im,b,x,y+size*1.2,size,BLUE,620,opacity,anchor)


def tests(t):
    # Graphic insert: a compact tile becomes an unmistakable result close-up.
    im=backdrop(grid=False)
    passed=t>=7
    a=ramp(t,5.7,5.88)
    two_lines(im,'Run the tests.','See the result.',x=170,y=290,size=78,opacity=a,anchor='lm')
    z=2.05+.035*math.sin(math.pi*ramp(t,7,7.35))
    v.card(im,'terminal',(1110,690,500*z,164*z),'work',-1,passed,False)
    if passed:
        label(im,'3 checks. Passed.',1710,970,27,MUTED,550,ramp(t,7.15,7.4),anchor='rm')
    return im


def belong(t):
    # Start on the actual hub; the drum pulls back to reveal its members.
    cam=mix((370,960,2.4),(960,670,.88),ramp(t,9.55,10.4))
    im=world(t,cam)
    a=ramp(t,10.35,10.6)
    two_lines(im,'Bring the task','together.',y=140,size=74,opacity=a)
    return im


def waiting(t):
    # Attention chrome gets an editorial macro insert, not a giant app control.
    im=soft_context().copy()
    u=ramp(t,WAIT,WAIT+.18);z=mix(.88,1,u)+.018*math.sin(math.pi*ramp(t,WAIT+.18,WAIT+.42))
    w,h=800*z,174*z;x,y=960,435
    # Use a 2x local image so the macro pill keeps a crisp edge.
    lay=Image.new('RGBA',(1800,440));d=ImageDraw.Draw(lay)
    d.rounded_rectangle((100,55,1700,403),174,fill=(251,244,229),outline=AMBER,width=4)
    d.ellipse((195,203,229,237),fill=AMBER)
    label(lay,'1 waiting',295,220,132,INK,590,anchor='lm')
    label(lay,'⌥`',1590,220,70,MUTED,anchor='rm')
    put(im,lay.resize((round(900*z),round(220*z)),Image.Resampling.LANCZOS),(x-450*z,y-110*z))
    two_lines(im,'Someone needs you.','Go straight there.',y=748,size=70,opacity=ramp(t,WAIT+.10,WAIT+.32))
    if t>15.3:
        x,y=mix((1400,635),(1225,448),ramp(t,15.3,15.7))
        v.pointer(im,x,y,ramp(t,15.3,15.45),ramp(t,15.78,16.1) if t>15.78 else 0)
    return im


def question(t):
    im=backdrop(grid=False)
    # Change composition as well as scale: headline left, conversation right.
    z=mix(1.55,1.60,ramp(t,16.2,17.9))
    v.card(im,'agent',(1230,580,620*z,450*z),'question',-1,True,False)
    for j,s in enumerate(['Straight','to the','question.']):
        label(im,s,130,410+j*90,77,BLUE if j==2 else INK,620,anchor='lm')
    return im


def beside_camera(t):
    # Cut tight onto the evidence, then reveal the question beside that evidence.
    return mix((1350,675,2.15),(975,600,1.45),ramp(t,18.3,19.0))


def beside(t):
    cam=beside_camera(t)
    im=world(t,cam,only=('agent','diff'),wires=False)
    # No repeated workspace header: let the two pieces of content dominate.
    a=ramp(t,18.9,19.15)
    two_lines(im,'The question.','The evidence beside it.',y=92,size=59,opacity=a)
    return im


def decision_camera(t):
    # Extreme close-up crops chrome; the question and reply remain legible.
    near=(610,716,2.2)
    return mix(near,(960,680,.78),ramp(t,24.8,25.8))


def decision(t):
    cam=decision_camera(t)
    im=world(t,cam,only=('agent',) if t<24.8 else None,wires=t>=24.8)
    if 24.8<=t<25.02:
        isolated=world(t,cam,only=('agent',),wires=False)
        im=Image.blend(isolated,im,ramp(t,24.8,25.02))
    a=1-ramp(t,24.55,24.85)
    two_lines(im,'Your call.','Work moves on.',y=894,size=64,opacity=a)
    if 23.5<t<24.1:
        # The return arrow lives in the surface's local coordinate system.
        x,y=v.pt(610-310+565,570-225+373,cam)
        v.pointer(im,x,y,ramp(t,23.5,23.65)*(1-ramp(t,23.98,24.1)),ramp(t,23.85,24.08) if t>23.85 else 0)
    if t>=25.6:
        a=ramp(t,25.6,25.9)
        label(im,'Mosaic.',960,145,108,BLUE,660,a)
        label(im,'Keep the whole task in view.',960,255,37,INK,550,a)
    return im


def render(t):
    t=max(0,min(DURATION,t))
    if t<5.7:return v.render(t)
    if t<9.4:im=tests(t)
    elif t<WAIT:im=belong(t)
    elif t<16.2:im=waiting(t)
    elif t<18.1:im=question(t)
    elif t<21.8:im=beside(t)
    else:im=decision(t)
    return im.convert('RGB')


def stills():
    moments=[(5.55,'01-establish'),(7.4,'02-result-macro'),(9.43,'03-hub-close'),(11.0,'04-members-reveal'),(14.8,'05-waiting-insert'),(16.8,'06-question'),(19.5,'07-beside'),(23.6,'08-reply-close'),(24.4,'09-continue'),(27.0,'10-wide-close')]
    sheet=Image.new('RGB',(1440,2250),FLOOR)
    for i,(t,name) in enumerate(moments):
        f=render(t);f.save(OUT/f'{name}.png');x=i%2*720;y=i//2*450
        sheet.paste(f.resize((720,405),Image.Resampling.LANCZOS),(x,y))
        ImageDraw.Draw(sheet).text((x+22,y+415),f'{t:04.2f}s / {name[3:]}',font=v.b.font(19),fill=INK)
    sheet.save(OUT/'storyboard.jpg',quality=94)
    comparison=Image.new('RGB',(1920,1710),FLOOR)
    for j,t in enumerate([14.8,16.8,23.6]):
        for col,frame in enumerate([v.render(t),render(t)]):
            x=col*960;y=j*570
            comparison.paste(frame.resize((960,540),Image.Resampling.LANCZOS),(x,y+30))
            ImageDraw.Draw(comparison).text((x+20,y+3),f'{"v3" if col==0 else "v4"} / {t:.1f}s',font=v.b.font(21),fill=INK)
    comparison.save(OUT/'shot-comparison.jpg',quality=94)


def encode():
    with tempfile.TemporaryDirectory(prefix='mosaic-directed-') as temp:
        silent=Path(temp)/'silent.mp4'
        p=subprocess.Popen(['ffmpeg','-y','-v','error','-f','rawvideo','-pix_fmt','rgb24','-s','1920x1080','-r','60','-i','-','-an','-c:v','libx264','-preset','fast','-crf','17','-pix_fmt','yuv420p','-force_key_frames',','.join(str(t) for t in CUTS),str(silent)],stdin=subprocess.PIPE)
        try:
            for i in range(round(DURATION*FPS)):
                p.stdin.write(render(i/FPS).tobytes())
                if i%120==0:print(f'{i}/1692',flush=True)
        finally:p.stdin.close()
        if p.wait()!=0:raise RuntimeError('Video encoding failed')
        full=OUT/'mosaic-tour-directed-v4.mp4'
        # Copy v3's already aligned soundtrack: camera is the only experiment.
        subprocess.run(['ffmpeg','-y','-v','error','-i',str(silent),'-i',str(OUT.parent/'compact-v3/mosaic-tour-compact-v3.mp4'),'-map','0:v:0','-map','1:a:0','-t',str(DURATION),'-c','copy','-movflags','+faststart',str(full)],check=True)
        subprocess.run(['ffmpeg','-y','-v','error','-ss','5.7','-i',str(full),'-t','22.5','-c:v','copy','-c:a','aac','-b:a','192k','-movflags','+faststart',str(OUT/'directed-scenes-v4.mp4')],check=True)
    print(full,flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--stills',action='store_true');args=p.parse_args()
    stills()
    if not args.stills:encode()

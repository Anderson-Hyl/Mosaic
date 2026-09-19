#!/usr/bin/env python3
"""Next directed sequence: fold, do other work, find the workspace, return.

Reuses accepted v4/v3 artwork. Grouped Overview shows the folded workspace,
not hidden member tiles. MRU is demonstrated only after explicit unfolding.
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
from PIL import Image,ImageDraw,ImageChops

OUT=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location('directed',OUT.parent/'directed-v4/render.py')
d=importlib.util.module_from_spec(spec);spec.loader.exec_module(d)
v=d.v
W,H,FPS=1920,1080,60
PREFIX=25.6
DURATION=18.8
TOTAL=PREFIX+DURATION
FLOOR,INK,BLUE,MUTED,WHITE=v.FLOOR,v.INK,v.BLUE,v.MUTED,v.WHITE
ramp,mix,label,put=v.ramp,v.mix,v.label,v.put
NOTE='Document the 24-hour cutoff.'


def key(im,text,x=960,y=955,a=1):
    if a<=0:return
    lay=Image.new('RGBA',(W,H));p=ImageDraw.Draw(lay)
    width=v.b.font(30).getlength(text)+64
    p.rounded_rectangle((x-width/2,y-30,x+width/2,y+30),14,fill=(255,255,255),outline=v.BORDER,width=1)
    label(lay,text,x,y,30,INK,560);put(im,lay,opacity=a)


@lru_cache(maxsize=32)
def note_texture(chars):
    im=Image.new('RGBA',(1360,960),(255,255,255));p=v.Pen(im)
    p.box((.5,.5,679.5,479.5),28,edge=(*v.BORDER,190))
    p.box((24,21,52,49),6,fill=(68,146,242,20));p.line((31,29,45,29),BLUE,2);p.line((31,35,45,35),BLUE,2);p.line((31,41,41,41),BLUE,2)
    p.text('Note',65,35,21,INK,580);p.text('Launch notes',656,35,17,MUTED,anchor='rm')
    p.line((24,65,656,65),(30,36,43,18))
    p.text('RELEASE / NOTES',32,109,15,MUTED,600)
    p.text('Before we ship.',32,167,38,INK,580)
    p.text('Retry policy',32,246,24,INK,580)
    p.text('• Keep retries within 24 hours.',32,294,22,MUTED)
    p.text('• '+NOTE[:chars],32,339,22,INK)
    if chars<len(NOTE):
        width=v.b.font(44).getlength('• '+NOTE[:chars])/2
        p.line((34+width,325,34+width,351),BLUE,2)
    p.text('Draft · Launch notes',32,434,17,MUTED)
    # Match v3's antialiased outer silhouette.
    mask=Image.new('L',im.size);ImageDraw.Draw(mask).rounded_rectangle((0,0,1359,959),56,fill=255);im.putalpha(mask)
    return im


def note(im,cx,cy,scale,chars):
    w,h=680*scale,480*scale
    sh=v.shadow(680,480).resize((round(780*scale),round(580*scale)),Image.Resampling.LANCZOS)
    put(im,sh,(cx-w/2-50*scale,cy-h/2-50*scale))
    put(im,note_texture(chars).resize((round(w),round(h)),Image.Resampling.LANCZOS),(cx-w/2,cy-h/2))


@lru_cache(maxsize=2)
def continued_agent():
    im=v.surface('agent','continue',len(v.REPLY),True,False).copy()
    # Clear only the body using the original material's exact row gradient.
    material=Image.new('RGBA',(1,900));material.putdata([(*v.color((42,50,60),INK,y/899),255) for y in range(900)])
    material=material.resize(im.size);mask=Image.new('L',im.size)
    ImageDraw.Draw(mask).rectangle((48,164,1192,866),fill=255);im.paste(material,(0,0),mask)
    p=v.Pen(im)
    p.text('YOUR DECISION',32,107,15,v.SECONDARY,600)
    p.text('Keep the cutoff exclusive.',32,154,27,WHITE,550)
    p.text('Exact boundary covered.',32,225,35,WHITE,580)
    p.text('Added a test for the 24-hour mark.',32,274,21,v.SECONDARY)
    p.box((28,330,592,411),14,fill=(68,146,242,20),edge=(68,146,242,35))
    p.dot(49,370,4,BLUE);p.text('Continuing in the same session',65,370,21,WHITE)
    return im


def draw_agent(im,cx,cy,scale,updated=True):
    if not updated:
        v.card(im,'agent',(cx,cy,620*scale,450*scale),'continue',len(v.REPLY),True,False);return
    sh=v.shadow(620,450).resize((round(720*scale),round(550*scale)),Image.Resampling.LANCZOS)
    put(im,sh,(cx-360*scale,cy-275*scale))
    tex=continued_agent().resize((round(620*scale),round(450*scale)),Image.Resampling.LANCZOS)
    put(im,tex,(cx-310*scale,cy-225*scale))


def folded_hub(im,cam,fold=1):
    x,y=v.pt(370,930,cam);r=55*cam[2]
    # Folded backplates match the shipped circular silhouette, not a new badge.
    if fold>0:
        layer=Image.new('RGBA',(W,H));p=ImageDraw.Draw(layer)
        for off in [18,9]:
            p.ellipse((x-r+6,y-r-off*cam[2],x+r-6,y+r-off*cam[2]),fill=(227,236,247),outline=v.BORDER,width=1)
        put(im,layer,opacity=fold)
    d.hub(im,cam)


def folded_world(t,cam,fold,updated=False):
    im=d.backdrop(cam)
    # Three existing member identities converge on their existing hub.
    for i,(kind,(wx,wy,w,h)) in enumerate(v.TILES.items()):
        u=ramp(fold,0+i*.035,.91+i*.035)
        x,y,nw,nh=mix((wx,wy,w,h),(370,930,70,50),u)
        px,py=v.pt(x,y,cam);z=cam[2]
        a=1-ramp(u,.77,1)
        if a<=0:continue
        lay=Image.new('RGBA',(W,H))
        if kind=='agent' and updated and u<.001:draw_agent(lay,px,py,z)
        else:v.card(lay,kind,(px,py,nw*z,nh*z),'continue',len(v.REPLY),True,False)
        put(im,lay,opacity=a)
    if fold<.99:
        lay=Image.new('RGBA',(W,H))
        for path in d.PATHS:v.path(lay,path,1,cam)
        # Connectors recede before members collapse into the hub.
        put(im,lay,opacity=1-ramp(fold,0,.3))
    folded_hub(im,cam,fold)
    return im


def fold_scene(t):
    start=d.decision_camera(PREFIX)
    cam=mix(start,(370,1010,2.3),ramp(t,.5,1.7))
    f=ramp(t,.45,1.55)
    im=folded_world(t,cam,f)
    a=ramp(t,.1,.35)
    d.two_lines(im,'Make room.','Keep the task.',y=140,size=75,opacity=a)
    key(im,'Fold Workspace',x=1580,y=940,a=ramp(t,.04,.15)*(1-ramp(t,.5,.72)))
    if .12<t<.6:
        v.pointer(im,1595,940,ramp(t,.12,.25)*(1-ramp(t,.48,.6)),ramp(t,.3,.5) if t>.3 else 0)
    return im


def note_scene(t,returned=False):
    im=d.backdrop(grid=False)
    chars=len(NOTE) if returned else min(len(NOTE),max(0,int((t-2.9)/1.3*len(NOTE))))
    scale=1.45
    note(im,1230,605,scale,chars)
    lines=['Pick up','another','thought.'] if not returned else ['The words.','Right where','you left them.']
    for j,s in enumerate(lines):label(im,s,125,380+87*j,62 if returned else 76,BLUE if j==2 else INK,600,anchor='lm')
    if returned:
        key(im,'⌥Tab',x=230,y=825,a=ramp(t,12.25,12.45))
    else:key(im,'⌥O',x=230,y=825,a=ramp(t,4.45,4.65))
    return im


def overview(t):
    im=d.backdrop()
    d.two_lines(im,'Find the task.','At a glance.',y=140,size=73)
    # Actual current Overview groups member tiles under their workspace.
    z=mix(.91,1,ramp(t,5.0,5.32));cx=580;cy=565;r=104*z
    p=ImageDraw.Draw(im)
    for off in [23,12]:p.ellipse((cx-r+8,cy-r-off,cx+r-8,cy+r-off),fill=(226,235,247),outline=v.BORDER,width=1)
    p.ellipse((cx-r,cy-r,cx+r,cy+r),fill=(227,239,252),outline=BLUE,width=2)
    label(im,'Release',cx,cy,35,INK,580)
    label(im,'3 tiles · folded',cx,cy+165,24,MUTED,550)
    v.b.panel(im,1330,565,500,236,28,(255,255,255),(246,248,252),v.BORDER)
    label(im,'Note',1125,501,18,MUTED,550,anchor='lm')
    label(im,'Launch notes',1125,555,33,INK,580,anchor='lm')
    label(im,'Document the 24-hour cutoff.',1125,612,23,MUTED,anchor='lm')
    key(im,'⌥O',y=940)
    if t>6.6:
        x,y=mix((850,790),(600,570),ramp(t,6.6,7.05));v.pointer(im,x,y,ramp(t,6.6,6.75),ramp(t,7.1,7.35) if t>7.1 else 0)
    return im


def unfold(t):
    # Selecting the Overview workspace navigates; explicit Unfold reveals members.
    cam=mix((370,1010,2.3),(975,640,1),ramp(t,8.0,9.05))
    f=1-ramp(t,8.05,9.15)
    im=folded_world(t,cam,f,updated=True)
    if t<8.3:key(im,'Unfold Workspace',y=915,a=1-ramp(t,8.05,8.3))
    if 7.65<t<8.15:
        v.pointer(im,980,915,ramp(t,7.65,7.8)*(1-ramp(t,8.0,8.15)),ramp(t,7.9,8.1) if t>7.9 else 0)
    a=ramp(t,9.05,9.3)
    d.two_lines(im,'The same task.','Still moving.',y=122,size=67,opacity=a)
    if t>9.35:
        x,y=v.pt(720,580,cam);v.pointer(im,x,y,ramp(t,9.35,9.5))
    return im


def progress(t):
    im=d.backdrop(grid=False)
    draw_agent(im,1210,575,1.57)
    for j,s in enumerate(['While you','were away.']):label(im,s,125,423+j*98,76,INK if j==0 else BLUE,610,anchor='lm')
    return im


def mru(t,back=False):
    im=d.backdrop(grid=False)
    target='Agent · retry-window' if back else 'Launch notes'
    label(im,'Back to it.',960,270,90,INK,620)
    key(im,'⌥Tab',y=430)
    v.b.panel(im,960,650,920,175,28,(255,255,255),(246,248,252),v.BORDER)
    label(im,target,960,650,47,BLUE,580)
    label(im,'Switch Tile',960,855,23,MUTED,550)
    return im


def return_agent(t):
    im=d.backdrop(grid=False)
    draw_agent(im,960,520,1.7)
    label(im,'Same session. Same decision.',960,995,40,INK,580)
    return im


def close(t):
    cam=mix((610,570+100/1.7,1.7),(960,680,.78),ramp(t,16.2,17.05))
    im=d.world(28.2,cam,only=('diff','terminal'))
    x,y=v.pt(610,570,cam);draw_agent(im,x,y,cam[2])
    # Bring the exact retained note into the closing context, outside Release.
    nx,ny=v.pt(1800,1060,cam)
    if nx<2100:note(im,nx,ny,.50*cam[2],len(NOTE))
    if t<16.42:
        isolated=d.backdrop(grid=False);draw_agent(isolated,x,y,cam[2])
        im=Image.blend(isolated,im,ramp(t,16.2,16.42))
    a=ramp(t,17.0,17.3)
    label(im,'Mosaic.',960,139,108,BLUE,660,a)
    label(im,'Many threads. Nothing lost.',960,246,39,INK,580,a)
    return im


def render(t):
    t=max(0,min(DURATION,t))
    if t==0:return d.render(PREFIX)
    if t<2.6:im=fold_scene(t)
    elif t<5:im=note_scene(t)
    elif t<7.4:im=overview(t)
    elif t<9.6:im=unfold(t)
    elif t<11.7:im=progress(t)
    elif t<12.2:im=mru(t)
    elif t<14.1:im=note_scene(t,returned=True)
    elif t<14.6:im=mru(t,back=True)
    elif t<16.2:im=return_agent(t)
    else:im=close(t)
    return im.convert('RGB')


def stills():
    moments=[(0,'01-handoff'),(1.9,'02-folded'),(4.3,'03-other-thought'),(6.1,'04-overview'),(8.9,'05-unfold'),(10.6,'06-progress'),(11.95,'07-switch'),(13.4,'08-note-retained'),(15.4,'09-session-retained'),(18.2,'10-close')]
    sheet=Image.new('RGB',(1440,2250),FLOOR)
    for i,(t,name) in enumerate(moments):
        f=render(t);f.save(OUT/f'{name}.png');x=i%2*720;y=i//2*450
        sheet.paste(f.resize((720,405),Image.Resampling.LANCZOS),(x,y));ImageDraw.Draw(sheet).text((x+22,y+415),f'{t:04.2f}s / {name[3:]}',font=v.b.font(19),fill=INK)
    sheet.save(OUT/'storyboard.jpg',quality=94)
    assert ImageChops.difference(render(0),d.render(PREFIX)).getbbox() is None
    (OUT/'handoff.json').write_text(json.dumps({'prefix':PREFIX,'duration':DURATION,'total':TOTAL,'note':NOTE,'task':'retry-window','session':'running; same decision retained','overview':'folded Release workspace and free Note; no hidden member cards'},indent=2)+'\n')


def encode():
    with tempfile.TemporaryDirectory(prefix='mosaic-keep-') as temp:
        temp=Path(temp);silent=temp/'new.mp4'
        p=subprocess.Popen(['ffmpeg','-y','-v','error','-f','rawvideo','-pix_fmt','rgb24','-s','1920x1080','-r','60','-i','-','-an','-c:v','libx264','-preset','fast','-crf','17','-pix_fmt','yuv420p',str(silent)],stdin=subprocess.PIPE)
        try:
            for i in range(round(DURATION*FPS)):
                p.stdin.write(render(i/FPS).tobytes())
                if i%120==0:print(f'{i}/1128',flush=True)
        finally:p.stdin.close()
        if p.wait()!=0:raise RuntimeError('Video encoding failed')
        fullsilent=temp/'full.mp4'
        subprocess.run(['ffmpeg','-y','-v','error','-i',str(OUT.parent/'directed-v4/mosaic-tour-directed-v4.mp4'),'-i',str(silent),'-filter_complex',f'[0:v]trim=end_frame={round(PREFIX*FPS)},setpts=PTS-STARTPTS[p];[p][1:v]concat=n=2:v=1:a=0[v]','-map','[v]','-an','-c:v','libx264','-preset','fast','-crf','17','-pix_fmt','yuv420p',str(fullsilent)],check=True)
        for video,target,at,duration in [(silent,OUT/'keep-return-v5.mp4',v.AUDIO_IN+PREFIX,DURATION),(fullsilent,OUT/'mosaic-tour-v5.mp4',v.AUDIO_IN,TOTAL)]:
            subprocess.run(['ffmpeg','-y','-v','error','-i',str(video),'-ss',str(at),'-i',str(v.b.AUDIO),'-map','0:v:0','-map','1:a:0','-t',str(duration),'-c:v','copy','-c:a','aac','-b:a','192k','-af',f'afade=t=out:st={duration-.18}:d=0.18','-movflags','+faststart',str(target)],check=True)
    print(OUT/'mosaic-tour-v5.mp4',flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--stills',action='store_true');args=p.parse_args();stills()
    if not args.stills:encode()

#!/usr/bin/env python3
"""V6: keep trigger, transition and result in one visible action.

No isolated shortcut cards or repeat MRU bounce. Overview and Switch Tile
operate on the same note/workspace geometry throughout the demonstration.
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
s=importlib.util.spec_from_file_location('keep',OUT.parent/'keep-return-v5/render.py')
k=importlib.util.module_from_spec(s);s.loader.exec_module(k)
d,v=k.d,k.v
W,H,FPS=1920,1080,60
PREFIX=25.6
DURATION=21.4
TOTAL=47.0
FLOOR,INK,BLUE,MUTED,WHITE=v.FLOOR,v.INK,v.BLUE,v.MUTED,v.WHITE
ramp,mix,label,put=v.ramp,v.mix,v.label,v.put
NOTE_POS=(1800,1060)
NOTE_CAM=(1800-270/1.45,1060+15/1.45,1.45)
OV_CAM=(1100,1000,.75)
HUB_CAM=(370,1010,2.3)
BOARD_CAM=(975,640,1)
AGENT_CAM=(610,570+5/1.55,1.55)
RETURN_CAM=(1800,1060+5/1.35,1.35)
CLOSE_CAM=(1150,800,.68)


def action(im,text,y=987,appear=1,press=0):
    """Editorial input annotation stays present before, during and after motion."""
    if appear<=0:return
    lay=Image.new('RGBA',(W,H));p=ImageDraw.Draw(lay)
    w=v.b.font(29).getlength(text)+74
    fill=v.color((255,255,255),(222,237,252),press)
    p.rounded_rectangle((960-w/2,y-32,960+w/2,y+32),14,fill=fill,outline=BLUE if press>0 else v.BORDER,width=2 if press>0 else 1)
    label(lay,text,960,y,29,INK,560);put(im,lay,opacity=appear)


@lru_cache(maxsize=1)
def note_glance():
    im=Image.new('RGBA',(1000,472),(255,255,255));p=v.Pen(im)
    p.box((.5,.5,499.5,235.5),28,edge=(*v.BORDER,210))
    p.text('Note',25,36,18,MUTED,550)
    p.text('Launch notes',25,99,33,INK,580)
    p.text(k.NOTE,25,166,23,MUTED)
    mask=Image.new('L',im.size);ImageDraw.Draw(mask).rounded_rectangle((0,0,999,471),56,fill=255);im.putalpha(mask)
    return im


def note_surface(im,cam,chars,ov=0):
    cx,cy=v.pt(*NOTE_POS,cam);z=cam[2]
    w,h=mix((680*z,480*z),(500,236),ov)
    if cx-w/2>W+90 or cx+w/2<-90:return
    size=(max(2,round(w)),max(2,round(h)))
    tex=k.note_texture(chars).resize(size,Image.Resampling.LANCZOS)
    if ov>0:tex=Image.blend(tex,note_glance().resize(size,Image.Resampling.LANCZOS),ramp(ov,.35,.65))
    sh=v.shadow(680,480).resize((round(w+100*z),round(h+100*z)),Image.Resampling.LANCZOS)
    put(im,sh,(cx-w/2-50*z,cy-h/2-50*z));put(im,tex,(cx-w/2,cy-h/2))


def hub(im,cam,fold,ov):
    cx,cy=v.pt(370,930,cam);z=cam[2];r=mix(55*z,90,ov)
    layer=Image.new('RGBA',(W,H));p=ImageDraw.Draw(layer)
    if fold>0:
        for off in [r*.28,r*.14]:
            p.ellipse((cx-r+6,cy-r-off,cx+r-6,cy+r-off),fill=(226,235,247),outline=v.BORDER,width=1)
    p.ellipse((cx-r,cy-r+3,cx+r,cy+r+3),fill=(163,190,223))
    p.ellipse((cx-r,cy-r,cx+r,cy+r),fill=(227,239,252),outline=BLUE,width=2)
    label(layer,'Release',cx,cy,mix(21*z,30,ov),INK,560)
    label(layer,'3 tiles · folded',cx,cy+r+43,23,MUTED,550,ov)
    put(im,layer)


def world(cam,fold=0,ov=0,updated=False,chars=None,note=True):
    im=d.backdrop(cam)
    if fold<.99:
        wires=Image.new('RGBA',(W,H))
        for path in d.PATHS:v.path(wires,path,1,cam)
        put(im,wires,opacity=1-ramp(fold,0,.3))
    for i,(kind,(wx,wy,w,h)) in enumerate(v.TILES.items()):
        u=ramp(fold,i*.035,.91+i*.035)
        x,y,nw,nh=mix((wx,wy,w,h),(370,930,70,50),u)
        px,py=v.pt(x,y,cam);z=cam[2];a=1-ramp(u,.77,1)
        if a<=0 or px-nw*z/2>W+80 or px+nw*z/2<-80:continue
        layer=Image.new('RGBA',(W,H))
        if kind=='agent' and updated and u<.001:k.draw_agent(layer,px,py,z)
        else:v.card(layer,kind,(px,py,nw*z,nh*z),'continue',len(v.REPLY),True,False)
        put(im,layer,opacity=a)
    hub(im,cam,fold,ov)
    if note:note_surface(im,cam,len(k.NOTE) if chars is None else chars,ov)
    return im


def heading(im,title,subtitle,a=1):
    if a<=0:return
    # A fixed editorial caption area keeps moving surfaces from crossing text.
    strip=Image.new('RGBA',(W,278),(*FLOOR,255))
    alpha=Image.new('L',(1,278));alpha.putdata([255 if y<240 else round(255*(1-ramp(y,240,278))) for y in range(278)])
    strip.putalpha(alpha.resize(strip.size));put(im,strip,opacity=a)
    label(im,title,960,124,70,INK,610,a)
    label(im,subtitle,960,207,45,BLUE,560,a)


def fold_scene(t):
    cam=mix(d.decision_camera(PREFIX),HUB_CAM,ramp(t,1.1,2.45))
    f=ramp(t,1.15,2.3)
    im=world(cam,fold=f,note=False)
    heading(im,'Fold a workspace.','Make room while the session keeps running.',ramp(t,.15,.4))
    a=ramp(t,.15,.4)*(1-ramp(t,1.6,1.9))
    action(im,'Fold Workspace',appear=a,press=ramp(t,.93,1.05)*(1-ramp(t,1.25,1.45)))
    if .65<t<1.35:v.pointer(im,1000,987,ramp(t,.65,.83)*(1-ramp(t,1.2,1.35)),ramp(t,1.0,1.3) if t>1 else 0)
    return im


def note_to_overview(t):
    cam=mix(NOTE_CAM,OV_CAM,ramp(t,6.75,8.1))
    ov=ramp(t,7.45,8.1)
    chars=min(len(k.NOTE),max(0,int((t-3.65)/1.5*len(k.NOTE))))
    im=world(cam,fold=1,ov=ov,chars=chars)
    # The current note physically recedes and becomes its own Overview identity.
    if t<6.25:
        a=1-ramp(t,5.85,6.25)
        for j,s in enumerate(['Write your','launch notes.']):label(im,s,125,410+j*95,67,INK if j==0 else BLUE,610,a,anchor='lm')
    heading(im,'Overview','See the whole canvas.',ramp(t,6.3,6.65))
    action(im,'Overview · ⌥O',appear=ramp(t,6.0,6.3),press=ramp(t,6.57,6.72)*(1-ramp(t,6.95,7.12)))
    if t>8.75:
        hx,hy=v.pt(370,930,cam);x,y=mix((800,790),(hx+12,hy+4),ramp(t,8.75,9.22))
        v.pointer(im,x,y,ramp(t,8.75,8.9),ramp(t,9.3,9.55) if t>9.3 else 0)
    return im


def overview_to_task(t):
    cam=mix(OV_CAM,HUB_CAM,ramp(t,9.6,10.65))
    ov=1-ramp(t,9.6,10.4)
    cam=mix(cam,BOARD_CAM,ramp(t,11.4,12.8))
    fold=1-ramp(t,11.45,12.8)
    # Actual member focus then moves from the expanded board into the Agent.
    cam=mix(cam,AGENT_CAM,ramp(t,13.0,13.65))
    im=world(cam,fold=fold,ov=ov,updated=True)
    heading(im,'Overview','See the whole canvas.',1-ramp(t,9.6,9.95))
    action(im,'Overview · ⌥O',appear=1-ramp(t,9.6,9.95))
    a=ramp(t,10.5,10.75)*(1-ramp(t,11.95,12.3))
    action(im,'Unfold Workspace',appear=a,press=ramp(t,11.08,11.23)*(1-ramp(t,11.5,11.7)))
    if 10.9<t<11.65:v.pointer(im,1000,987,ramp(t,10.9,11.04)*(1-ramp(t,11.45,11.65)),ramp(t,11.2,11.5) if t>11.2 else 0)
    if 12.8<t<13.25:
        x,y=v.pt(720,580,cam);v.pointer(im,x,y,ramp(t,12.8,12.95)*(1-ramp(t,13.1,13.25)))
    heading(im,'It kept working.','The same session, with new progress.',ramp(t,13.5,13.8)*(1-ramp(t,15.05,15.4)))
    action(im,'Switch Tile · ⌥Tab',appear=ramp(t,14.65,14.95),press=ramp(t,15.25,15.42))
    return im


def switch_to_note(t):
    cam=mix(AGENT_CAM,RETURN_CAM,ramp(t,15.45,17.1))
    im=world(cam,updated=True)
    heading(im,'Switch Tile','Return to your previous tile.',ramp(t,15.45,15.7))
    action(im,'Switch Tile · ⌥Tab',appear=1-ramp(t,18.4,18.8),press=1-ramp(t,15.5,15.8))
    return im


def close(t):
    cam=mix(RETURN_CAM,CLOSE_CAM,ramp(t,19.4,20.6))
    im=world(cam,updated=True)
    heading(im,'Switch Tile','Return to your previous tile.',1-ramp(t,19.4,19.65))
    a=ramp(t,20.5,20.8)
    label(im,'Mosaic.',960,124,100,BLUE,660,a)
    label(im,'Your work. Ready when you return.',960,230,35,INK,550,a)
    return im


def render(t):
    t=max(0,min(DURATION,t))
    if t==0:return d.render(PREFIX)
    if t<3.3:im=fold_scene(t)
    elif t<9.6:im=note_to_overview(t)
    elif t<15.45:im=overview_to_task(t)
    elif t<19.4:im=switch_to_note(t)
    else:im=close(t)
    return im.convert('RGB')


def stills():
    moments=[(.8,'01-fold-trigger'),(2.6,'02-fold-result'),(5.6,'03-note'),(6.65,'04-overview-trigger'),(8.4,'05-overview-result'),(10.95,'06-unfold-trigger'),(12.85,'07-unfold-result'),(14.95,'08-switch-trigger'),(16.2,'09-switch-motion'),(18.0,'10-note-returned'),(21.2,'11-close')]
    sheet=Image.new('RGB',(1440,2700),FLOOR)
    for i,(t,name) in enumerate(moments):
        f=render(t);f.save(OUT/f'{name}.png');x=i%2*720;y=i//2*450
        sheet.paste(f.resize((720,405),Image.Resampling.LANCZOS),(x,y));ImageDraw.Draw(sheet).text((x+22,y+415),f'{t:04.2f}s / {name[3:]}',font=v.b.font(19),fill=INK)
    sheet.save(OUT/'storyboard.jpg',quality=94)
    assert ImageChops.difference(render(0),d.render(PREFIX)).getbbox() is None


def encode():
    with tempfile.TemporaryDirectory(prefix='mosaic-v6-') as temp:
        temp=Path(temp);silent=temp/'new.mp4'
        p=subprocess.Popen(['ffmpeg','-y','-v','error','-f','rawvideo','-pix_fmt','rgb24','-s','1920x1080','-r','60','-i','-','-an','-c:v','libx264','-preset','fast','-crf','17','-pix_fmt','yuv420p',str(silent)],stdin=subprocess.PIPE)
        try:
            for i in range(round(DURATION*FPS)):
                p.stdin.write(render(i/FPS).tobytes())
                if i%120==0:print(f'{i}/1284',flush=True)
        finally:p.stdin.close()
        if p.wait()!=0:raise RuntimeError('Video encoding failed')
        fullsilent=temp/'full.mp4'
        subprocess.run(['ffmpeg','-y','-v','error','-i',str(OUT.parent/'directed-v4/mosaic-tour-directed-v4.mp4'),'-i',str(silent),'-filter_complex',f'[0:v]trim=end_frame={round(PREFIX*FPS)},setpts=PTS-STARTPTS[p];[p][1:v]concat=n=2:v=1:a=0[v]','-map','[v]','-an','-c:v','libx264','-preset','fast','-crf','17','-pix_fmt','yuv420p',str(fullsilent)],check=True)
        for video,name,at,dur in [(silent,'clear-actions-v6.mp4',v.AUDIO_IN+PREFIX,DURATION),(fullsilent,'mosaic-tour-v6.mp4',v.AUDIO_IN,TOTAL)]:
            subprocess.run(['ffmpeg','-y','-v','error','-i',str(video),'-ss',str(at),'-i',str(v.b.AUDIO),'-map','0:v:0','-map','1:a:0','-t',str(dur),'-c:v','copy','-c:a','aac','-b:a','192k','-af',f'afade=t=in:d=0.08,afade=t=out:st={dur-.18}:d=0.18','-movflags','+faststart',str(OUT/name)],check=True)
    print(OUT/'mosaic-tour-v6.mp4',flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--stills',action='store_true');args=p.parse_args();stills()
    if not args.stills:encode()

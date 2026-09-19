#!/usr/bin/env python3
"""Continuous follow-through: belong → waiting → inspect → answer.

Illustrative film art, not a product recording. Imports the opening's drawing
primitives and end state; no AI service, app code, or editor timeline is changed.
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
from PIL import Image, ImageDraw, ImageChops

OUT = Path(__file__).resolve().parent
OPENING = OUT.parent / 'shot-01-workspace'
spec = importlib.util.spec_from_file_location('opening', OPENING / 'render.py')
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
W,H = base.W,base.H
FLOOR,INK,MUTED,ACCENT,BORDER,GREEN = base.FLOOR,base.INK,base.MUTED,base.ACCENT,base.BORDER,base.GREEN
label,put,panel,ramp,mix,color = base.label,base.put,base.panel,base.ramp,base.mix,base.color
AMBER = (221,164,54)
LIGHT = (242,245,250)
SECONDARY = (162,171,184)
DURATION = 37.6
CUT = 18.8
FPS = 60
# The previous mix contains a BEL at absolute 22.04s. Keep that exact sync.
WAIT = 22.04 - base.DURATION
FOCUS = 10.8
ANSWER = 'Keep the cutoff exclusive.'


def camera(t):
    # One world throughout. Camera travel never repositions an individual tile.
    z=mix(1,1.45,ramp(t,8.5,10.8))
    cx=mix(960,385,ramp(t,8.5,10.8))
    cx=mix(cx,1535,ramp(t,18.8,21.6))
    cx=mix(cx,672.5,ramp(t,26.6,29.4))
    z=mix(z,1.32,ramp(t,26.6,29.4))
    out=ramp(t,34.0,36.6)
    return mix(cx,960,out),620,mix(z,1,out)


def point(x,y,cam):
    cx,cy,z=cam
    return 960+(x-cx)*z,620+(y-cy)*z


def floor(im,cam):
    lay=Image.new('RGBA',(W,H)); d=ImageDraw.Draw(lay)
    ox,oy=point(960,620,cam); spacing=84*cam[2]
    for axis,mid,limit in [(0,ox,W),(1,oy,H)]:
        for k in range(math.floor(-mid/spacing)-1,math.ceil((limit-mid)/spacing)+1):
            p=mid+k*spacing
            d.line((p,0,p,H) if axis==0 else (0,p,W,p),fill=(*BORDER,65),width=1)
    put(im,lay)


def wire(im,points,amount,z):
    if amount<=0: return
    lengths=[math.dist(a,b) for a,b in zip(points,points[1:])]
    remaining=sum(lengths)*amount
    d=ImageDraw.Draw(im)
    for a,b,length in zip(points,points[1:],lengths):
        if length==0: continue
        if remaining<=0: break
        end=mix(a,b,min(1,remaining/length))
        d.line((*a,*end),fill=(*ACCENT,255),width=max(2,round(3*z)))
        remaining-=length


@lru_cache(maxsize=32)
def question_content(waiting,answer_chars=-1,ack=False):
    im=Image.new('RGBA',(510,366)); d=ImageDraw.Draw(im)
    d.line((0,54,510,54),fill=(74,83,97,150))
    d.ellipse((24,24,32,32),fill=(* (AMBER if waiting else ACCENT),255))
    label(im,'Agent · retry-window',46,29,19,LIGHT,560,anchor='lm')
    label(im,'⌘1',481,29,17,SECONDARY,anchor='rm')
    label(im,'The boundary tests pass.',26,92,20,SECONDARY,anchor='lm',mono=True)
    label(im,'One decision before I continue:',26,127,20,SECONDARY,anchor='lm',mono=True)
    label(im,'Include the exact',26,184,29,LIGHT,600,anchor='lm')
    label(im,'24-hour mark?',26,222,29,LIGHT,600,anchor='lm')
    if answer_chars<0:
        d.rounded_rectangle((23,281,487,337),10,outline=(74,83,97),width=1)
        label(im,'› Reply to agent…',40,309,20,SECONDARY,anchor='lm',mono=True)
    elif not ack:
        d.rounded_rectangle((23,281,487,337),10,outline=ACCENT,width=2)
        label(im,'› '+ANSWER[:answer_chars],40,309,19,LIGHT,anchor='lm',mono=True)
        if answer_chars<len(ANSWER):
            width=base.font(19,mono=True).getlength('› '+ANSWER[:answer_chars])
            d.line((42+width,297,42+width,320),fill=ACCENT,width=2)
    else:
        label(im,'› '+ANSWER,26,280,19,LIGHT,anchor='lm',mono=True)
        d.ellipse((27,325,35,333),fill=(*ACCENT,255))
        label(im,'Continuing with an exclusive cutoff.',46,329,18,SECONDARY,anchor='lm')
    return im


@lru_cache(maxsize=4)
def original_content(kind):
    return base.card_content(kind,base.DURATION)


def tiles(im,t,cam):
    z=cam[2]
    for kind,(wx,wy,w,h) in zip(base.KINDS,base.DEST):
        cx,cy=point(wx,wy,cam)
        if cx+w*z/2 < -60 or cx-w*z/2>W+60: continue
        dark=kind!='diff'
        panel(im,cx,cy,w*z,h*z,18*z,(42,50,60) if dark else (255,255,255),INK if dark else (243,246,250),(21,25,31) if dark else BORDER)
        content=original_content(kind)
        if kind=='agent':
            a=ramp(t,WAIT,WAIT+.35)
            if a>0:
                n=-1 if t<29.9 else min(len(ANSWER),int((t-29.9)/2.0*len(ANSWER)))
                update=question_content(WAIT<=t<FOCUS,n,t>=33.0)
                content=Image.blend(content,update,a)
        if kind=='terminal':
            content=content.copy()
            ImageDraw.Draw(content).ellipse((24,24,32,32),fill=(*color(ACCENT,SECONDARY,ramp(t,.2,.6)),255))
        if kind=='diff':
            # Remove the old illustration's decorative status dot once it is
            # being inspected: Git surfaces do not carry process attention.
            content=content.copy()
            erase=ImageDraw.Draw(content)
            erase.ellipse((24,24,32,32),fill=(*color(GREEN,(254,254,254),ramp(t,.2,.6)),255))
            a=ramp(t,22.1,22.7)*(1-ramp(t,26.0,26.6))
            if a>0:
                highlight=Image.new('RGBA',content.size); hd=ImageDraw.Draw(highlight)
                hd.rounded_rectangle((18,252,491,294),7,outline=(*ACCENT,round(210*a)),width=2)
                put(content,highlight)
        put(im,content.resize((round(w*z),round(h*z)),Image.Resampling.LANCZOS),(cx-w*z/2,cy-h*z/2))
        label(im,{'agent':'Agent','diff':'Diff','terminal':'Terminal'}[kind],cx,cy-(h/2+37)*z,24*z,MUTED,560)
        focus=ramp(t,1.7,2.1)*(1-ramp(t,WAIT,WAIT+.3)) if kind=='terminal' else 0
        amber=ramp(t,WAIT,WAIT+.2)*(1-ramp(t,FOCUS,FOCUS+.2)) if kind=='agent' else 0
        if kind=='agent': focus=max(focus,ramp(t,FOCUS,FOCUS+.3)*(1-ramp(t,18.4,18.8)),ramp(t,29.4,29.7)*(1-ramp(t,34,34.4)))
        if kind=='diff': focus=ramp(t,21.6,21.9)*(1-ramp(t,26.3,26.6))
        if max(focus,amber)>0:
            lay=Image.new('RGBA',(W,H)); d=ImageDraw.Draw(lay)
            c=AMBER if amber>focus else ACCENT
            d.rounded_rectangle((cx-w*z/2-4,cy-h*z/2-4,cx+w*z/2+4,cy+h*z/2+4),round(22*z),outline=(*c,round(230*max(focus,amber))),width=2)
            put(im,lay)
        if kind=='agent' and WAIT<=t<FOCUS+.2:
            label(im,'waiting',cx+160*z,cy-(h/2+37)*z,18*z,AMBER,550,amber)


def heading(im,t):
    old=1-ramp(t,.15,.7)
    label(im,'A canvas for',960,200,76,INK,580,old)
    label(im,'coding agents.',960,290,76,ACCENT,620,old)
    headings=[(.65,4.35,'Every task,','together.'),
              (4.9,10.6,'Know who','needs you.'),
              (11.1,18.3,'One click.','The right conversation.'),
              (19.2,26.3,'Inspect the change.','Keep the context.'),
              (27.4,33.5,'A decision.','And work moves on.'),
              (34.5,40,'One task.','All the context.')]
    for start,end,line1,line2 in headings:
        a=ramp(t,start,start+.5)*(1-ramp(t,end-.4,end))
        label(im,line1,960,155,62,INK,580,a)
        label(im,line2,960,232,62,ACCENT,620,a)


def pointer(im,x,y,opacity=1,click=0):
    lay=Image.new('RGBA',(W,H)); d=ImageDraw.Draw(lay)
    if click>0:
        r=13+23*click
        d.ellipse((x-r,y-r,x+r,y+r),outline=(*ACCENT,round(180*(1-click))),width=2)
    points=[(0,0),(0,30),(8,23),(15,38),(21,35),(14,20),(26,20)]
    pts=[(round(x+px),round(y+py)) for px,py in points]
    d.polygon(pts,fill=(*INK,255)); d.line(pts+[pts[0]],fill=(255,255,255,255),width=2)
    put(im,lay,opacity=opacity)


def render(t):
    t=max(0,min(DURATION,t))
    if t==0: return base.render(base.DURATION)
    cam=camera(t); z=cam[2]
    im=Image.new('RGBA',(W,H),(*FLOOR,255)); floor(im,cam)
    # Paths belong to a hub; they are membership wires, not data-flow arrows.
    for i,x in enumerate([385,960,1535]):
        pts=[(960,868),(960,841),(x,841),(x,803)]
        wire(im,[point(*p,cam) for p in pts],ramp(t,.10+i*.15,1.50+i*.15),z)
    tiles(im,t,cam)
    hx,hy=point(960,930,cam); r=62*z
    d=ImageDraw.Draw(im)
    d.ellipse((hx-r,hy-r+4*z,hx+r,hy+r+4*z),fill=(143,180,224,255))
    d.ellipse((hx-r,hy-r,hx+r,hy+r),fill=(222,237,252,255),outline=(*ACCENT,255),width=max(1,round(2*z)))
    label(im,'Release',hx,hy,23*z,INK,560)
    caption=ramp(t,1.7,2.1)*(1-ramp(t,4.0,4.4))
    label(im,'Agent, tests and changes — one workspace.',960,1030,27,MUTED,500,caption)
    heading(im,t)
    # Attention is screen chrome. Clear as focus arrives, not when reply sends.
    a=ramp(t,WAIT,WAIT+.2)*(1-ramp(t,FOCUS,FOCUS+.2))
    if a>0:
        lay=Image.new('RGBA',(W,H)); ld=ImageDraw.Draw(lay)
        ld.rounded_rectangle((1573,53,1827,111),29,fill=(251,244,229),outline=AMBER,width=2)
        ld.ellipse((1597,77,1607,87),fill=AMBER)
        label(lay,'1 waiting',1630,82,23,INK,550,anchor='lm')
        label(lay,'⌥`',1797,82,20,MUTED,anchor='rm')
        put(im,lay,opacity=a)
    if 2.0<t<9.0:
        u=ramp(t,7.25,8.2); x,y=mix((1085,780),(1710,85),u)
        pointer(im,x,y,ramp(t,2,2.3)*(1-ramp(t,8.65,9.0)),ramp(t,8.4,8.8) if 8.4<t<8.8 else 0)
    if 29.5<t<33.1:
        x,y=point(385-90,620+120,cam)
        pointer(im,x,y,ramp(t,29.5,29.8)*(1-ramp(t,30.0,30.3)))
        enter=ramp(t,32.1,32.25)*(1-ramp(t,32.8,33.1))
        if enter>0:
            lay=Image.new('RGBA',(W,H)); ld=ImageDraw.Draw(lay)
            ld.rounded_rectangle((897,965,1023,1021),14,fill=(255,255,255),outline=BORDER,width=1)
            label(lay,'Return ↵',960,993,22,INK,550)
            put(im,lay,opacity=enter)
    return im.convert('RGB')


def stills():
    moments=[(0,'01-seam'),(2.9,'02-belong'),(6.4,'03-waiting'),(13.0,'04-question'),(24.0,'05-inspect'),(31.9,'06-answer'),(33.6,'07-continue'),(37.6,'08-context')]
    sheet=Image.new('RGB',(1440,1800),FLOOR)
    for j,(t,name) in enumerate(moments):
        frame=render(t); frame.save(OUT/f'{name}.png')
        x=(j%2)*720; y=(j//2)*450
        sheet.paste(frame.resize((720,405),Image.Resampling.LANCZOS),(x,y))
        ImageDraw.Draw(sheet).text((x+24,y+412),f'{t:04.1f}s / {name[3:]}',font=base.font(20),fill=INK)
    sheet.save(OUT/'storyboard.jpg',quality=94)
    # Verify a true shared frame, not an approximately similar entrance.
    assert ImageChops.difference(render(0),base.render(base.DURATION)).getbbox() is None
    render(DURATION).save(OUT/'handoff.png')
    (OUT/'handoff.json').write_text(json.dumps({'duration':DURATION,'cut':CUT,'absolute_start':base.DURATION,'waiting_at':WAIT,'focus_clears_waiting_at':FOCUS,'camera_end':camera(DURATION),'tiles':dict(zip(base.KINDS,base.DEST)),'next_subject':'Same Release workspace, exclusive retry cutoff; agent still running.','content':'Illustrative film art, not a product recording.'},indent=2)+'\n')


def encode(fps,audio):
    count=round(DURATION*fps)
    with tempfile.TemporaryDirectory(prefix='mosaic-context-') as temp:
        silent=Path(temp)/'silent.mp4'
        p=subprocess.Popen(['ffmpeg','-y','-v','error','-f','rawvideo','-pix_fmt','rgb24','-s',f'{W}x{H}','-r',str(fps),'-i','-','-an','-c:v','libx264','-preset','fast','-crf','17','-pix_fmt','yuv420p','-movflags','+faststart',str(silent)],stdin=subprocess.PIPE)
        try:
            for i in range(count):
                p.stdin.write(render(i/fps).tobytes())
                if i%120==0: print(f'{i}/{count} frames',flush=True)
        finally: p.stdin.close()
        if p.wait()!=0: raise RuntimeError('ffmpeg failed')
        target=OUT/'shots-02-03-context.mp4'
        cmd=['ffmpeg','-y','-v','error','-i',str(silent)]
        if audio:
            cmd+=['-ss',str(base.DURATION),'-i',str(audio),'-map','0:v:0','-map','1:a:0','-c:a','aac','-b:a','192k','-af',f'afade=t=out:st={DURATION-.12}:d=0.12']
        cmd+=['-t',str(DURATION),'-c:v','copy','-movflags','+faststart',str(target)]
        subprocess.run(cmd,check=True)
        # Concatenate video only; use one uninterrupted original audio stream.
        listing=Path(temp)/'concat.txt'
        listing.write_text("file '"+str(OPENING/'shot-01-workspace.mp4')+"'\nfile '"+str(silent)+"'\n")
        joined=Path(temp)/'joined.mp4'
        subprocess.run(['ffmpeg','-y','-v','error','-f','concat','-safe','0','-i',str(listing),'-map','0:v:0','-c:v','copy',str(joined)],check=True)
        cmd=['ffmpeg','-y','-v','error','-i',str(joined)]
        if audio: cmd+=['-i',str(audio),'-map','0:v:0','-map','1:a:0','-c:a','aac','-b:a','192k']
        cmd+=['-t',str(base.DURATION+DURATION),'-c:v','copy','-movflags','+faststart',str(OUT/'mosaic-tour-context-v2.mp4')]
        subprocess.run(cmd,check=True)
    print(target,flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--stills',action='store_true')
    parser.add_argument('--fps',type=int,choices=[60],default=FPS)
    parser.add_argument('--silent',action='store_true')
    args=parser.parse_args()
    stills()
    if not args.stills: encode(args.fps,None if args.silent else base.AUDIO)

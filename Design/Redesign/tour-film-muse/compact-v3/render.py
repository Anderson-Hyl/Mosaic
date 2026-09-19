#!/usr/bin/env python3
"""Mosaic film v3: two hero surfaces, compact tests, a 28.2 second edit.

Code-native film illustrations. No AI generation or product UI changes.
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
from PIL import Image, ImageDraw, ImageFilter

OUT=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location('opening',OUT.parent/'shot-01-workspace/render.py')
b=importlib.util.module_from_spec(spec); spec.loader.exec_module(b)
W,H=1920,1080
FPS=60
OPEN=9.4
DURATION=28.2
WAIT=4.7066666667
AUDIO_IN=b.DURATION-OPEN
FLOOR,INK,MUTED,BLUE,BORDER,GREEN=b.FLOOR,b.INK,b.MUTED,b.ACCENT,b.BORDER,b.GREEN
WHITE=(242,245,250); SECONDARY=(162,171,184); AMBER=(221,164,54)
ramp,mix,color,label,put=b.ramp,b.mix,b.color,b.label,b.put
# Agent / Diff are the decision pair. Terminal is a small supporting surface.
TILES={'agent':(610,570,620,450),'diff':(1350,570,600,450),'terminal':(1000,945,500,164)}
REPLY='Keep the cutoff exclusive.'


class Pen:
    """Draw local surfaces at 2x, including borders and glyphs."""
    def __init__(self,im): self.im=im; self.d=ImageDraw.Draw(im)
    def text(self,s,x,y,size=22,c=INK,weight=500,mono=False,anchor='lm',a=1):
        label(self.im,s,x*2,y*2,size*2,c,weight,a,anchor,mono)
    def box(self,xy,r=10,fill=None,edge=None,width=1):
        layer=Image.new('RGBA',self.im.size)
        ImageDraw.Draw(layer).rounded_rectangle(tuple(round(v*2) for v in xy),r*2,fill=fill,outline=edge,width=width*2)
        self.im.alpha_composite(layer)
    def line(self,xy,c,width=1):
        layer=Image.new('RGBA',self.im.size)
        ImageDraw.Draw(layer).line(tuple(round(v*2) for v in xy),fill=c,width=width*2)
        self.im.alpha_composite(layer)
    def dot(self,x,y,r,c):
        layer=Image.new('RGBA',self.im.size)
        ImageDraw.Draw(layer).ellipse(((x-r)*2,(y-r)*2,(x+r)*2,(y+r)*2),fill=c)
        self.im.alpha_composite(layer)


@lru_cache(maxsize=100)
def surface(kind,state='work',chars=-1,passed=True,inspect=False):
    w,h=TILES[kind][2:]; dark=kind!='diff'
    # Soft slate material, fine edge, inset chrome; broad, quiet shadow is separate.
    top=(42,50,60) if dark else (255,255,255)
    bottom=INK if dark else (246,248,252)
    fg=WHITE if dark else INK; muted=SECONDARY if dark else MUTED
    im=Image.new('RGBA',(w*2,h*2)); mask=Image.new('L',im.size)
    ImageDraw.Draw(mask).rounded_rectangle((0,0,w*2-1,h*2-1),28*2,fill=255)
    grad=Image.new('RGBA',(1,h*2)); grad.putdata([(*color(top,bottom,y/(h*2-1)),255) for y in range(h*2)])
    im=grad.resize(im.size); im.putalpha(mask); p=Pen(im)
    p.box((.5,.5,w-.5,h-.5),28,edge=(80,90,104,160) if dark else (197,204,214,180))
    p.line((28,1,w-28,1),(255,255,255,70))
    p.line((24,65,w-24,65),(255,255,255,22) if dark else (30,36,43,18))
    # Each kind gets a small, distinct symbol rather than a duplicate outer label.
    p.box((24,20,52,48),6,fill=(68,146,242,32) if dark else (68,146,242,20))
    if kind=='agent':
        p.line((38,24,38,44),BLUE,2); p.line((28,34,48,34),BLUE,2)
        p.line((32,28,44,40),BLUE); p.line((44,28,32,40),BLUE)
    elif kind=='terminal':
        p.line((31,28,37,34,31,40),BLUE,2); p.line((39,40,46,40),BLUE,2)
    else:
        p.line((32,26,32,41,44,41,44,30),BLUE,2); p.dot(32,26,3,BLUE); p.dot(44,30,3,BLUE)
    p.text({'agent':'Agent','diff':'Changes','terminal':'Terminal'}[kind],65,34,21,fg,580)
    p.text({'agent':'retry-window','diff':'RetryPolicy.swift','terminal':'RetryPolicy tests'}[kind],w-24,34,17,muted,anchor='rm')
    if kind=='agent':
        waiting=state=='waiting'
        p.text('RETRY WINDOW',32,104,15,muted,600)
        lines=('Add a 24-hour','retry window.') if state=='work' else ('Include the exact','24-hour mark?')
        for j,s in enumerate(lines): p.text(s,32,159+j*48,38,fg,580)
        if state=='work':
            p.text('Updating the policy and its boundary tests.',32,263,21,muted)
            p.box((28,330,w-28,410),14,fill=(68,146,242,20),edge=(68,146,242,35))
            p.dot(49,370,4,BLUE)
            p.text('Working on RetryPolicy.swift',65,370,21,fg)
        else:
            p.text('The tests pass. One decision before I continue.',32,263,21,muted)
            if state=='continue':
                p.box((28,321,w-28,374),14,fill=(68,146,242,30))
                p.text(REPLY,46,348,23,fg)
                p.dot(36,407,4,BLUE); p.text('Continuing with your decision',52,407,18,muted)
            else:
                p.box((28,331,w-28,411),14,fill=(20,25,31,135),edge=BLUE if chars>=0 else (74,83,97,150))
                p.text(REPLY[:chars] if chars>=0 else 'Reply to agent…',46,371,23,fg if chars>=0 else muted)
                if chars>=0 and chars<len(REPLY):
                    tw=b.font(46).getlength(REPLY[:chars])/2
                    p.line((48+tw,359,48+tw,383),BLUE,2)
                p.line((w-49,363,w-49,375,w-66,375),muted,2)
                p.line((w-60,369,w-66,375,w-60,381),muted,2)
        if waiting:
            p.box((w-129,88,w-28,119),14,fill=(221,164,54,26))
            p.dot(w-111,103.5,3.5,AMBER); p.text('waiting',w-98,104,16,AMBER)
    elif kind=='diff':
        p.text('RETRY POLICY',30,105,15,MUTED,600)
        p.text('A 24-hour window.',30,151,33,INK,580)
        p.box((26,204,w-26,249),10,fill=(242,109,106,20))
        p.text('−',43,227,23,(168,73,73),mono=True)
        p.text('retryWindow = 0',76,227,22,(150,88,88),mono=True)
        p.box((26,257,w-26,309),10,fill=(111,191,138,27))
        p.text('+',43,283,24,(49,126,77),mono=True)
        p.text('retryWindow = 24.hours',76,283,23,(49,126,77),mono=True)
        p.box((26,337,w-26,407),14,fill=(68,146,242,16) if inspect else (30,36,43,5),edge=BLUE if inspect else None)
        p.text('elapsed',46,372,26,INK,mono=True)
        p.text('<',175,372,30,BLUE,600,mono=True)
        p.text('retryWindow',212,372,26,INK,mono=True)
    else:
        p.text('$ swift test',28,102,21,WHITE,mono=True)
        p.dot(w-158,103,4,GREEN if passed else BLUE)
        p.text('3 tests passed' if passed else 'Running tests',w-143,103,18,GREEN if passed else SECONDARY)
        p.text('RetryPolicyTests',28,139,16,SECONDARY,mono=True)
    return im


@lru_cache(maxsize=8)
def shadow(w,h):
    im=Image.new('RGBA',((w+100)*2,(h+100)*2)); d=ImageDraw.Draw(im)
    d.rounded_rectangle((100,122,(w+50)*2,(h+61)*2),56,fill=(21,25,31,25))
    return im.filter(ImageFilter.GaussianBlur(30))


def camera(t):
    q=t-OPEN
    u=ramp(q,6.0,6.8); cam=mix((960,620,1),(610,610,1.15),u)
    # Reveal the diff next to the question, avoiding the old full-width trip.
    cam=mix(cam,(975,610,1.05),ramp(q,8.7,9.7))
    return mix(cam,(960,620,1),ramp(q,15.8,17.1))


def pt(x,y,cam):
    cx,cy,z=cam; return 960+(x-cx)*z,620+(y-cy)*z


def floor(im,cam,opacity=1):
    layer=Image.new('RGBA',(W,H)); d=ImageDraw.Draw(layer)
    ox,oy=pt(960,620,cam); step=84*cam[2]
    for axis,mid,limit in [(0,ox,W),(1,oy,H)]:
        for k in range(math.floor(-mid/step)-1,math.ceil((limit-mid)/step)+1):
            p=mid+k*step
            d.line((p,0,p,H) if axis==0 else (0,p,W,p),fill=(*BORDER,35),width=1)
    put(im,layer,opacity=opacity)


def card(im,kind,geom,state,chars,passed,inspect,opacity=1,transition=1):
    x,y,w,h=geom; nw,nh=TILES[kind][2:]
    if x+w/2<-80 or x-w/2>W+80: return
    z=w/nw
    sh=shadow(nw,nh).resize((round((nw+100)*z),round((nh+100)*h/nh)),Image.Resampling.LANCZOS)
    put(im,sh,(x-w/2-50*z,y-h/2-50*h/nh),opacity)
    tex=surface(kind,state,chars,passed,inspect)
    if kind=='agent' and transition<1:
        tex=Image.blend(surface(kind,'work',-1,passed,False),tex,transition)
    tex=tex.resize((max(2,round(w)),max(2,round(h))),Image.Resampling.LANCZOS)
    put(im,tex,(x-w/2,y-h/2),opacity)


def path(im,points,a,cam):
    pts=[pt(*p,cam) for p in points]; lens=[math.dist(x,y) for x,y in zip(pts,pts[1:])]; left=sum(lens)*a
    d=ImageDraw.Draw(im)
    for x,y,length in zip(pts,pts[1:],lens):
        if length==0: continue
        if left<=0: break
        end=mix(x,y,min(1,left/length)); d.line((*x,*end),fill=(106,163,231),width=2); left-=length


def pointer(im,x,y,a=1,click=0):
    lay=Image.new('RGBA',(W,H)); d=ImageDraw.Draw(lay)
    if click>0:
        r=14+22*click; d.ellipse((x-r,y-r,x+r,y+r),outline=(*BLUE,round(160*(1-click))),width=2)
    pts=[(x+px,y+py) for px,py in [(0,0),(0,28),(8,22),(14,35),(20,32),(14,19),(25,19)]]
    d.polygon(pts,fill=INK); d.line(pts+[pts[0]],fill=(255,255,255),width=2); put(im,lay,opacity=a)


def headline(im,t):
    if t<OPEN:
        start=b.scene_state(5.85); move=ramp(5.85,5.45,7.45)
        u=ramp(t,3.1,4.4)
        x=mix(mix(1200,960,move),960,u); y=mix(mix(471,200,move),145,u)
        sz=mix(mix(88,76,move),68,u)
        a=1-ramp(t,8.85,9.4)
        label(im,'A canvas for',x,y,sz,INK,580,a)
        label(im,'coding agents.',x,y+mix(mix(108,90,move),82,u),sz,BLUE,620,a)
        label(im,'NATIVE ON macOS',x,y+190,18,MUTED,560,(1-ramp(5.85,5.6,6.3))*(1-ramp(t,3.1,3.4)))
        return
    q=t-OPEN
    for lo,hi,l1,l2 in [(0,4.55,'A place for','the whole task.'),(4.8,8.7,'Know who','needs you.'),(9,12.4,'The question.','The change. Together.'),(12.55,15.6,'One decision.','Work moves on.'),(16,20,'One task.','All the context.')]:
        a=ramp(q,lo,lo+.27)*(1-ramp(q,hi-.25,hi))
        label(im,l1,960,140,64,INK,580,a); label(im,l2,960,217,64,BLUE,620,a)


def render(t):
    t=max(0,min(DURATION,t))
    if t<3.1:
        # Shorten identity/definition holds without speeding their entrance.
        knots=[(0,0),(.9,1.6),(1.5,2.65),(2.2,3.45),(3.1,5.85)]
        for (a,x),(c,y) in zip(knots,knots[1:]):
            if t<=c: return b.render(mix(x,y,(t-a)/(c-a)))
    q=t-OPEN; cam=camera(t)
    im=Image.new('RGBA',(W,H),(*FLOOR,255))
    if t<5.5:
        b.draw_floor(im,b.scene_state(mix(5.85,10.15,ramp(t,3.1,5.5))))
        put(im,Image.new('RGBA',(W,H),(*FLOOR,255)),opacity=ramp(t,5.05,5.5))
    floor(im,cam,ramp(t,5.05,5.5))
    wire_paths=[[(370,875),(370,835),(610,835),(610,795)],[(370,875),(370,835),(1350,835),(1350,795)],[(425,930),(690,930),(690,945),(750,945)]]
    for i,points in enumerate(wire_paths): path(im,points,ramp(q,.06+i*.10,.95+i*.10),cam)
    seeds=b.scene_state(5.85)['tiles']
    for i,kind in enumerate(['agent','diff','terminal']):
        wx,wy,w,h=TILES[kind]; x,y=pt(wx,wy,cam); geom=(x,y,w*cam[2],h*cam[2])
        unfold=ramp(t,3.1+i*.08,5.5+i*.08)
        if unfold<1:
            geom=mix(seeds[i],geom,unfold)
            # Mark becomes the surface itself; content enters only when readable.
            top=(255,255,255) if i<2 else (90,158,245)
            bottom=(243,246,250) if i<2 else (45,116,204)
            b.panel(im,*geom,mix(26*b.scene_state(5.85)['scale'],28,unfold),top,bottom,BORDER if i<2 else (35,90,158))
        state='work' if q<WAIT else 'waiting' if q<6.8 else 'question' if q<14.8 else 'continue'
        n=-1 if q<12.6 else min(len(REPLY),int((q-12.6)/1.45*len(REPLY)))
        card(im,kind,geom,state,n,t>=7,9.7<=q<=12.35,ramp(t,4.75+i*.08,5.65+i*.08),ramp(q,WAIT,WAIT+.22))
    hub=ramp(t,7.65,8.5)
    if hub>0:
        x,y=pt(370,930,cam); r=55*cam[2]
        lay=Image.new('RGBA',(W,H)); d=ImageDraw.Draw(lay)
        d.ellipse((x-r,y-r+3,x+r,y+r+3),fill=(163,190,223))
        d.ellipse((x-r,y-r,x+r,y+r),fill=(227,239,252),outline=(106,163,231),width=2)
        label(lay,'Release',x,y,21*cam[2],INK,560); put(im,lay,opacity=hub)
    headline(im,t)
    pill=ramp(q,WAIT,WAIT+.16)*(1-ramp(q,6.8,6.95))
    if pill>0:
        lay=Image.new('RGBA',(W,H)); d=ImageDraw.Draw(lay)
        d.rounded_rectangle((1555,51,1805,109),29,fill=(251,244,229),outline=AMBER,width=1)
        d.ellipse((1580,75,1590,85),fill=AMBER)
        label(lay,'1 waiting',1610,80,23,INK,550,anchor='lm'); label(lay,'⌥`',1778,80,20,MUTED,anchor='rm'); put(im,lay,opacity=pill)
    if 5.3<q<6.4:
        x,y=mix((1420,260),(1690,80),ramp(q,5.3,5.95)); pointer(im,x,y,ramp(q,5.3,5.5)*(1-ramp(q,6.15,6.4)),ramp(q,6,6.3) if q>=6 else 0)
    if 14.2<q<14.8:
        x,y=pt(870,716,cam); pointer(im,x,y,ramp(q,14.2,14.3)*(1-ramp(q,14.6,14.8)),ramp(q,14.4,14.7) if q>=14.4 else 0)
    return im.convert('RGB')


def stills():
    moments=[(6.9,'01-surfaces'),(11.4,'02-belong'),(15.5,'03-waiting'),(17,'04-question'),(20.1,'05-beside'),(23.5,'06-reply'),(25,'07-continue'),(27.6,'08-close')]
    sheet=Image.new('RGB',(1440,1800),FLOOR)
    for i,(t,name) in enumerate(moments):
        f=render(t); f.save(OUT/f'{name}.png'); x=i%2*720; y=i//2*450
        sheet.paste(f.resize((720,405),Image.Resampling.LANCZOS),(x,y))
        ImageDraw.Draw(sheet).text((x+22,y+415),f'{t:04.1f}s / {name[3:]}',font=b.font(19),fill=INK)
    sheet.save(OUT/'storyboard.jpg',quality=94)
    # Before/after comparison at the organization beat.
    compare=Image.new('RGB',(1920,1160),FLOOR)
    old=Image.open(OUT.parent/'shots-02-03-context/02-belong.png')
    compare.paste(old.resize((960,540)),(0,60)); compare.paste(render(11.4).resize((960,540)),(960,60))
    ImageDraw.Draw(compare).text((35,20),'v2 / equal panels',font=b.font(24),fill=INK)
    ImageDraw.Draw(compare).text((995,20),'v3 / decision pair + compact tests',font=b.font(24),fill=INK)
    compare.crop((0,0,1920,600)).save(OUT/'before-after.jpg',quality=94)


def encode():
    with tempfile.TemporaryDirectory(prefix='mosaic-v3-') as temp:
        silent=Path(temp)/'silent.mp4'
        p=subprocess.Popen(['ffmpeg','-y','-v','error','-f','rawvideo','-pix_fmt','rgb24','-s',f'{W}x{H}','-r','60','-i','-','-an','-c:v','libx264','-preset','fast','-crf','17','-pix_fmt','yuv420p','-force_key_frames',str(OPEN),str(silent)],stdin=subprocess.PIPE)
        try:
            for i in range(round(DURATION*FPS)):
                p.stdin.write(render(i/FPS).tobytes())
                if i%120==0: print(f'{i}/{round(DURATION*FPS)}',flush=True)
        finally: p.stdin.close()
        if p.wait()!=0: raise RuntimeError('Video encoding failed')
        full=OUT/'mosaic-tour-compact-v3.mp4'
        subprocess.run(['ffmpeg','-y','-v','error','-i',str(silent),'-ss',str(AUDIO_IN),'-i',str(b.AUDIO),'-map','0:v:0','-map','1:a:0','-t',str(DURATION),'-c:v','copy','-c:a','aac','-b:a','192k','-af',f'afade=t=in:d=0.08,afade=t=out:st={DURATION-.18}:d=0.18','-movflags','+faststart',str(full)],check=True)
        subprocess.run(['ffmpeg','-y','-v','error','-ss',str(OPEN),'-i',str(full),'-t',str(DURATION-OPEN),'-c:v','copy','-c:a','aac','-b:a','192k','-movflags','+faststart',str(OUT/'shots-02-03-compact-v3.mp4')],check=True)
    print(full,flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__); parser.add_argument('--stills',action='store_true'); args=parser.parse_args()
    stills()
    if not args.stills: encode()

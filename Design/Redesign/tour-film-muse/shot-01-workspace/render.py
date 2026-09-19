#!/usr/bin/env python3
"""One continuous opening: the mark's three tiles become working surfaces.

Python + Pillow, ffmpeg. No network. All card content is illustrative film art.
Frame-addressable render(t) is also the handoff to the next shot.
"""
from __future__ import annotations
import argparse
from functools import lru_cache
import json
import math
from pathlib import Path
import subprocess
import tempfile

from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = Path(__file__).resolve().parent
W, H = 1920, 1080
FPS = 60
# Same edit boundary as the original 624-frame / 36 fps opening.
DURATION = 624 / 36
FLOOR = (242, 245, 250)
INK = (30, 36, 43)
MUTED = (98, 108, 122)
ACCENT = (68, 146, 242)
BORDER = (197, 204, 214)
GREEN = (111, 191, 138)
SF = '/System/Library/Fonts/SFNS.ttf'
MONO = '/System/Library/Fonts/SFNSMono.ttf'
AUDIO = OUT.parent / 'guitar-drum' / 'guitar-drum.mp4'


def ramp(t, start, end):
    u = min(1., max(0., (t-start)/(end-start)))
    return u*u*u*(u*(u*6-15)+10)  # C2 continuous, no abrupt speed reset.


def mix(a, b, u):
    if isinstance(a, (tuple, list)):
        return tuple(mix(x, y, u) for x, y in zip(a, b))
    return a+(b-a)*u


def color(a, b, u):
    return tuple(round(v) for v in mix(a, b, u))


@lru_cache(maxsize=128)
def font(size, weight=500, mono=False):
    f = ImageFont.truetype(MONO if mono else SF, max(1, round(size)))
    if not mono:
        try:
            f.set_variation_by_axes([100., min(96., max(17., size)), 400., float(weight)])
        except OSError:
            pass
    return f


def put(im, layer, xy=(0, 0), opacity=1.):
    if opacity <= 0:
        return
    if opacity < 1:
        layer = layer.copy()
        layer.putalpha(layer.getchannel('A').point(lambda a: round(a*opacity)))
    im.alpha_composite(layer, (round(xy[0]), round(xy[1])))


def label(im, text, x, y, size, fill=INK, weight=500, opacity=1, anchor='mm', mono=False):
    if opacity <= .001:
        return
    f = font(round(size), weight, mono)
    box = f.getbbox(text, anchor=anchor)
    pad = 4
    layer = Image.new('RGBA', (box[2]-box[0]+2*pad, box[3]-box[1]+2*pad))
    ImageDraw.Draw(layer).text((pad-box[0], pad-box[1]), text, font=f, anchor=anchor, fill=(*fill, 255))
    put(im, layer, (x+box[0]-pad, y+box[1]-pad), opacity)


@lru_cache(maxsize=96)
def face(w, h, r, top, bottom, edge, shadow=True):
    # Local rendering keeps a large plate from allocating huge offscreen buffers.
    pad = 48 if shadow else 2
    im = Image.new('RGBA', (w+2*pad, h+2*pad))
    if shadow:
        shadow_layer = Image.new('RGBA', im.size)
        ImageDraw.Draw(shadow_layer).rounded_rectangle((pad, pad+14, pad+w, pad+h+14), r, fill=(21,25,31,30))
        im = shadow_layer.filter(ImageFilter.GaussianBlur(18))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((pad, pad+4, pad+w, pad+h+4), r, fill=(*edge, 255))
    mask = Image.new('L', (w, h))
    ImageDraw.Draw(mask).rounded_rectangle((0,0,w-1,h-1), r, fill=255)
    gradient = Image.new('RGBA', (1,h))
    gradient.putdata([(*color(top,bottom,y/max(1,h-1)),255) for y in range(h)])
    gradient = gradient.resize((w,h))
    gradient.putalpha(mask)
    im.alpha_composite(gradient, (pad,pad))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((pad,pad,pad+w-1,pad+h-1),r,outline=(*edge,255),width=1)
    d.line((pad+r,pad+1,pad+w-r,pad+1),fill=(255,255,255,120),width=1)
    return im, pad


def panel(im, cx, cy, w, h, radius, top, bottom, edge, opacity=1):
    w,h = max(2,round(w)),max(2,round(h))
    layer,pad = face(w,h,round(radius),top,bottom,edge)
    put(im,layer,(cx-w/2-pad,cy-h/2-pad),opacity)


# The original mark geometry, in its 512x512 coordinate system.
GLYPHS = [(174,178,132,132), (330,206,148,196), (224,327,232,118)]
# Keep these identities and transforms when making Shot 2.
DEST = [(385,620,510,366), (1535,620,510,366), (960,620,510,366)]
KINDS = ['agent','diff','terminal']


def scene_state(t):
    title_out = ramp(t,2.05,2.95)
    travel = ramp(t,5.85,9.75)
    center = mix((960,350),(410,570),title_out)
    center = mix(center,(960,620),ramp(t,5.85,8.9))
    scale = .78*mix(.94,1,ramp(t,0,1.1))
    tiles=[]
    for i,(gx,gy,gw,gh) in enumerate(GLYPHS):
        start = (center[0]+(gx-256)*scale,center[1]+(gy-256)*scale,gw*scale,gh*scale)
        u = ramp(t,5.85+i*.13,9.45+i*.13)
        tiles.append(mix(start,DEST[i],u))
    return dict(center=center, scale=scale, tiles=tiles, travel=travel,
                title_out=title_out, plate=ramp(t,6.1,10.15))


def draw_floor(im, s):
    cx,cy=s['center']; sc=s['scale']; u=s['plate']
    w=mix(360*sc,2300,u); h=mix(352*sc,1800,u)
    x0,y0,x1,y1=cx-w/2,cy-h/2,cx+w/2,cy+h/2
    # Clipped screen-space mask: the very same grid continues out of the frame.
    mask=Image.new('L',(W,H)); md=ImageDraw.Draw(mask)
    md.rounded_rectangle((x0,y0,x1,y1),radius=mix(52*sc,72,u),fill=255)
    layer=Image.new('RGBA',(W,H))
    d=ImageDraw.Draw(layer)
    for y in range(max(0,math.floor(y0)),min(H,math.ceil(y1))):
        v=(y-y0)/h
        tone=color((245,248,252),(227,234,243),v)
        tone=color(tone,FLOOR,ramp(u,.3,1))
        d.line((max(0,x0),y,min(W,x1),y),fill=(*tone,255))
    spacing=mix(24*sc,84,u)
    grid_op=mix(130,65,u)
    gc=(*BORDER,round(grid_op))
    for axis in [0,1]:
        mid=cx if axis==0 else cy; limit=W if axis==0 else H
        for k in range(math.floor(-mid/spacing)-1,math.ceil((limit-mid)/spacing)+1):
            p=mid+k*spacing
            if axis==0: d.line((p,y0,p,y1),fill=gc,width=1)
            else: d.line((x0,p,x1,p),fill=gc,width=1)
    # Composite grid alpha onto a solid plate before clipping.
    base=Image.new('RGBA',(W,H),(*FLOOR,255))
    base.alpha_composite(layer); base.putalpha(mask)
    put(im,base)
    edge=Image.new('RGBA',(W,H)); ed=ImageDraw.Draw(edge)
    ed.rounded_rectangle((x0,y0,x1,y1),radius=mix(52*sc,72,u),outline=(*BORDER,round(180*(1-u))),width=1)
    put(im,edge)


def card_content(kind,t):
    im=Image.new('RGBA',(510,366)); d=ImageDraw.Draw(im)
    dark=kind!='diff'; fg=(242,245,250) if dark else INK
    secondary=(162,171,184) if dark else MUTED
    d.line((0,54,510,54), fill=(74,83,97,150) if dark else (225,230,237,255))
    dot=ACCENT if dark else GREEN
    d.ellipse((24,24,32,32),fill=(*dot,255))
    title={'agent':'Agent · retry-window','terminal':'Terminal · tests','diff':'Git · RetryPolicy.swift'}[kind]
    label(im,title,46,29,19,fg,560,anchor='lm')
    label(im,{'agent':'⌘1','terminal':'⌘2','diff':'⌘3'}[kind],481,29,17,secondary,anchor='rm')
    if kind=='agent':
        label(im,'› Add a 24-hour retry window.',26,91,20,fg,mono=True,anchor='lm')
        label(im,'I’ll update the retry policy',26,139,20,secondary,mono=True,anchor='lm')
        label(im,'and check the boundary cases.',26,171,20,secondary,mono=True,anchor='lm')
        progress=ramp(t,10.1,12.2)
        if progress>0:
            label(im,'Editing RetryPolicy.swift',26,226,19,GREEN,opacity=progress,mono=True,anchor='lm')
        pulse=.65+.35*math.sin(t*3)**2
        d.ellipse((26,300,34,308),fill=(*ACCENT,round(255*pulse)))
        label(im,'Working',46,305,18,secondary,anchor='lm')
    elif kind=='terminal':
        label(im,'$ swift test --filter RetryPolicy',26,91,18,fg,mono=True,anchor='lm')
        label(im,'Building for debugging…',26,139,19,secondary,mono=True,anchor='lm')
        rows=[('✓ retry within 24 hours',11.0),('✓ stop after the deadline',12.15),('✓ preserve the last error',13.05)]
        for j,(txt,at) in enumerate(rows):
            label(im,txt,26,190+j*34,19,GREEN,opacity=ramp(t,at,at+.45),mono=True,anchor='lm')
        label(im,'3 tests passed',26,315,19,GREEN,opacity=ramp(t,14.0,14.5),mono=True,anchor='lm')
    else:
        label(im,'RetryPolicy.swift',26,91,21,INK,560,anchor='lm')
        label(im,'@@ retry deadline @@',26,130,18,MUTED,mono=True,anchor='lm')
        d.rounded_rectangle((17,160,493,198),6,fill=(242,109,106,28))
        label(im,'−  retryWindow = 0',27,179,20,(168,73,73),mono=True,anchor='lm')
        a=ramp(t,10.1,11.7)
        d.rounded_rectangle((17,204,493,242),6,fill=(111,191,138,round(35*a)))
        label(im,'+  retryWindow = 24.hours',27,223,20,(49,126,77),opacity=a,mono=True,anchor='lm')
        label(im,'   guard elapsed < retryWindow',27,273,18,MUTED,mono=True,anchor='lm')
        label(im,'1 file changed',26,324,18,MUTED,opacity=a,anchor='lm')
    return im


def render(t):
    t=max(0,min(DURATION,t)); s=scene_state(t)
    im=Image.new('RGBA',(W,H),(*FLOOR,255))
    draw_floor(im,s)
    # All three mark rectangles keep their identity throughout the transformation.
    for i,(cx,cy,w,h) in enumerate(s['tiles']):
        u=ramp(t,6.1+i*.13,8.9+i*.13)
        light_top=(255,255,255); light_bottom=(243,246,250)
        top0,bottom0,edge0=(light_top,light_bottom,BORDER) if i<2 else ((90,158,245),(45,116,204),(35,90,158))
        top1,bottom1,edge1=(light_top,light_bottom,BORDER) if i==1 else ((42,50,60),INK,(21,25,31))
        panel(im,cx,cy,w,h,mix(26*s['scale'],18,u),color(top0,top1,u),color(bottom0,bottom1,u),color(edge0,edge1,u))
        alpha=ramp(t,8.4+i*.12,10.15+i*.12)
        if alpha>0:
            content=card_content(KINDS[i],t).resize((round(w),round(h)),Image.Resampling.LANCZOS)
            put(im,content,(cx-w/2,cy-h/2),alpha)
        # Category labels are attached to their surface, not to a separate slide.
        la=ramp(t,7.45+i*.14,8.65+i*.14)
        label(im,['Agent','Diff','Terminal'][i],cx,cy-h/2-37,24,MUTED,560,la)
    # A fast, quiet title. The product definition arrives before second 4.
    a=ramp(t,.15,.7)*(1-s['title_out'])
    label(im,'Introducing',960,551-18*ramp(t,.15,.9),30,MUTED,450,a)
    label(im,'Mosaic',960,648-20*ramp(t,.30,1.05),112,ACCENT,650,a)
    # Same words move up to become the scene's heading; they never retype.
    a=ramp(t,2.65,3.45)
    move=ramp(t,5.45,7.45)
    x=mix(1200,960,move); y=mix(471,200,move); size=mix(88,76,move)
    label(im,'A canvas for',x,y,size,INK,580,a)
    label(im,'coding agents.',x,y+mix(108,90,move),size,ACCENT,620,a)
    label(im,'NATIVE ON macOS',x,y+190,18,MUTED,560,a*(1-ramp(t,5.6,6.3)))
    # Content does the explaining first; a short sentence names the relationship.
    caption=ramp(t,10.1,10.8)*(1-ramp(t,14.4,15.15))
    label(im,'Run agents. See changes. Keep context.',960,938,32,INK,500,caption)
    # The next shot's subject enters the same floor, with the three surfaces intact.
    hub=ramp(t,14.5,16.0)
    if hub>0:
        hs=mix(.83,1,hub); r=62*hs; cy=mix(945,930,hub)
        lay=Image.new('RGBA',(W,H)); d=ImageDraw.Draw(lay)
        d.ellipse((960-r,cy-r+4,960+r,cy+r+4),fill=(143,180,224,255))
        d.ellipse((960-r,cy-r,960+r,cy+r),fill=(222,237,252,255),outline=(68,146,242,255),width=2)
        label(lay,'Release',960,cy,23,INK,560)
        put(im,lay,opacity=hub)
    return im.convert('RGB')


def stills():
    moments=[(1.5,'01-identity'),(4.5,'02-definition'),(8.2,'03-unfold'),(12.8,'04-work'),(17.2,'05-handoff')]
    sheet=Image.new('RGB',(1440,900),FLOOR)
    for j,(t,name) in enumerate(moments):
        frame=render(t); frame.save(OUT/f'{name}.png')
        tile=frame.resize((720,405),Image.Resampling.LANCZOS)
        # 2x2 storyboard; final frame remains available at full resolution.
        if j<4:
            x=(j%2)*720; y=(j//2)*450
            sheet.paste(tile,(x,y))
            ImageDraw.Draw(sheet).text((x+24,y+413),f'{t:04.1f}s  /  {name[3:]}',font=font(19),fill=INK)
    sheet.save(OUT/'storyboard.jpg',quality=93)
    render(DURATION).save(OUT/'handoff.png')
    (OUT/'handoff.json').write_text(json.dumps({'time':DURATION,'size':[W,H],'tiles':dict(zip(KINDS,scene_state(DURATION)['tiles'])),'hub':{'title':'Release','center':[960,930],'radius':62},'next_action':'Start membership wires on the first drum; keep all three existing surfaces.','card_content':'Illustrative film content, not a live product recording.'},indent=2)+'\n')


def encode(fps,audio):
    count=round(DURATION*fps)
    with tempfile.TemporaryDirectory(prefix='mosaic-opening-') as temp:
        silent=Path(temp)/'silent.mp4'
        cmd=['ffmpeg','-y','-v','error','-f','rawvideo','-pix_fmt','rgb24','-s',f'{W}x{H}','-r',str(fps),'-i','-','-an','-c:v','libx264','-preset','fast','-crf','17','-pix_fmt','yuv420p','-movflags','+faststart',str(silent)]
        process=subprocess.Popen(cmd,stdin=subprocess.PIPE)
        try:
            for i in range(count):
                process.stdin.write(render(i/fps).tobytes())
                if i%120==0: print(f'{i}/{count} frames',flush=True)
        finally:
            process.stdin.close()
        if process.wait()!=0: raise RuntimeError('ffmpeg video encode failed')
        target=OUT/'shot-01-workspace.mp4'
        if audio:
            # Reuse the already mixed preview track; do not apply -5 dB a second time.
            subprocess.run(['ffmpeg','-y','-v','error','-i',str(silent),'-i',str(audio),'-t',str(count/fps),'-map','0:v:0','-map','1:a:0','-c:v','copy','-c:a','aac','-b:a','192k','-af',f'afade=t=out:st={count/fps-.10}:d=0.10','-movflags','+faststart',str(target)],check=True)
        else:
            target.write_bytes(silent.read_bytes())
    print(target,flush=True)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--stills',action='store_true')
    parser.add_argument('--fps',type=int,choices=[36,60],default=FPS)
    parser.add_argument('--audio',type=Path,default=AUDIO)
    parser.add_argument('--silent',action='store_true')
    args=parser.parse_args()
    stills()
    if not args.stills:
        if not args.silent and not args.audio.is_file():
            parser.error('Audio preview missing: supply --audio or use --silent.')
        encode(args.fps,None if args.silent else args.audio)


if __name__=='__main__': main()

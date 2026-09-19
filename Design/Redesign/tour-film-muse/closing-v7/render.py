#!/usr/bin/env python3
"""Close the demonstrated canvas back into the opening mark."""
from __future__ import annotations
import argparse
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
from PIL import Image, ImageDraw, ImageChops

OUT=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location('actions',OUT.parent/'clear-actions-v6/render.py')
a=importlib.util.module_from_spec(spec);spec.loader.exec_module(a)
v,k,d,b=a.v,a.k,a.d,a.v.b
W,H,FPS=1920,1080,60
PREFIX,DURATION,TOTAL=45.0,4.7,49.7
mix,ramp,put,label=a.mix,a.ramp,a.put,a.label
MARK_CENTER=(960,350)
MARK_SCALE=.84


def render(t):
    t=max(0,min(DURATION,t))
    if t==0:return a.render(19.4)
    cam=mix(a.RETURN_CAM,a.CLOSE_CAM,ramp(t,0,.95))
    if t<.8:
        im=a.world(cam,updated=True)
    else:
        u=ramp(t,.8,2.15)
        im=Image.new('RGBA',(W,H),(*a.FLOOR,255))
        v.floor(im,cam,1-ramp(t,.9,1.9))
        # The working canvas resolves into the same grid-backed opening mark.
        sc=MARK_SCALE;cx,cy=MARK_CENTER
        plate=Image.new('RGBA',(W,H))
        b.draw_floor(plate,dict(center=(cx,cy),scale=sc,plate=0))
        put(im,plate,opacity=ramp(t,1.2,2.1))
        other=Image.new('RGBA',(W,H))
        for path in d.PATHS:v.path(other,path,1,cam)
        a.hub(other,cam,0,0)
        a.note_surface(other,cam,len(k.NOTE))
        put(im,other,opacity=1-ramp(t,.8,1.35))
        for i,(kind,(wx,wy,w,h)) in enumerate(v.TILES.items()):
            px,py=v.pt(wx,wy,cam)
            gx,gy,gw,gh=b.GLYPHS[i]
            geom=mix((px,py,w*cam[2],h*cam[2]),(cx+(gx-256)*sc,cy+(gy-256)*sc,gw*sc,gh*sc),u)
            x,y,nw,nh=geom
            surface=Image.new('RGBA',(W,H))
            if kind=='agent':
                tex=k.continued_agent().resize((max(2,round(nw)),max(2,round(nh))),Image.Resampling.LANCZOS)
                sh=v.shadow(w,h).resize((round((w+100)*nw/w),round((h+100)*nh/h)),Image.Resampling.LANCZOS)
                put(surface,sh,(x-nw/2-50*nw/w,y-nh/2-50*nh/h));put(surface,tex,(x-nw/2,y-nh/2))
            else:v.card(surface,kind,geom,'continue',len(v.REPLY),True,False)
            flat=Image.new('RGBA',(W,H))
            colors=((255,255,255),(243,246,250),v.BORDER) if i<2 else ((90,158,245),(45,116,204),(35,90,158))
            b.panel(flat,x,y,nw,nh,mix(24*cam[2],26*sc,u),*colors)
            put(im,Image.blend(surface,flat,ramp(t,1.05,1.9)))
    a.heading(im,'Switch Tile','Return to your previous tile.',1-ramp(t,0,.3))
    title=ramp(t,1.9,2.3)
    label(im,'Mosaic',960,mix(613,595,title),112,a.BLUE,650,title)
    label(im,'A canvas for coding agents.',960,710,43,a.INK,550,ramp(t,2.13,2.5))
    label(im,'NATIVE ON macOS',960,789,20,a.MUTED,560,ramp(t,2.3,2.65))
    return im.convert('RGB')


def stills():
    moments=[(0,'01-return'),(.75,'02-canvas'),(1.3,'03-gather'),(1.8,'04-mark'),(2.65,'05-end-card'),(4.5,'06-hold')]
    sheet=Image.new('RGB',(1440,1350),a.FLOOR)
    for i,(t,name) in enumerate(moments):
        frame=render(t);frame.save(OUT/f'{name}.png')
        x,y=i%2*720,i//2*450
        sheet.paste(frame.resize((720,405),Image.Resampling.LANCZOS),(x,y))
        ImageDraw.Draw(sheet).text((x+20,y+418),f'{t:.2f}s / {name[3:]}',font=b.font(19),fill=a.INK)
    sheet.save(OUT/'storyboard.jpg',quality=94)
    assert ImageChops.difference(render(0),a.render(19.4)).getbbox() is None


def encode():
    with tempfile.TemporaryDirectory(prefix='mosaic-v7-') as tmp:
        tmp=Path(tmp);silent=tmp/'ending.mp4';full=tmp/'full.mp4'
        p=subprocess.Popen(['ffmpeg','-y','-v','error','-f','rawvideo','-pix_fmt','rgb24','-s','1920x1080','-r','60','-i','-','-an','-c:v','libx264','-preset','fast','-crf','17','-pix_fmt','yuv420p',str(silent)],stdin=subprocess.PIPE)
        try:
            for i in range(round(DURATION*FPS)):
                p.stdin.write(render(i/FPS).tobytes())
                if i%60==0:print(f'Ending {i}/{round(DURATION*FPS)}',flush=True)
        finally:p.stdin.close()
        if p.wait():raise RuntimeError('Ending encode failed')
        subprocess.run(['ffmpeg','-y','-v','error','-i',str(OUT.parent/'clear-actions-v6/mosaic-tour-v6.mp4'),'-i',str(silent),'-filter_complex',f'[0:v]trim=end_frame={round(PREFIX*FPS)},setpts=PTS-STARTPTS[p];[p][1:v]concat=n=2:v=1:a=0[v]','-map','[v]','-an','-c:v','libx264','-preset','fast','-crf','17','-pix_fmt','yuv420p',str(full)],check=True)
        # Reprise one existing 2.35-second musical bar; BEL and the drum entry
        # retain their original times. Short equal-power overlaps soften joins.
        audio=(f'[1:a]asplit=3[a][b][c];'
               f'[a]atrim=start={v.AUDIO_IN}:end=51.44,asetpts=PTS-STARTPTS[x];'
               '[b]atrim=start=49.09:end=51.44,asetpts=PTS-STARTPTS[y];'
               '[c]atrim=start=51.44:end=54.9333333333,asetpts=PTS-STARTPTS[z];'
               '[x][y]acrossfade=d=0.012:c1=qsin:c2=qsin[xy];'
               '[xy][z]acrossfade=d=0.012:c1=qsin:c2=qsin[m];'
               f'[m]afade=t=in:d=0.08,afade=t=out:st=48.626667:d=0.7,apad,atrim=duration={TOTAL}[audio]')
        result=OUT/'mosaic-tour-v7.mp4'
        subprocess.run(['ffmpeg','-y','-v','error','-i',str(full),'-i',str(b.AUDIO),'-filter_complex',audio,'-map','0:v:0','-map','[audio]','-c:v','copy','-c:a','aac','-b:a','192k','-movflags','+faststart',str(result)],check=True)
        subprocess.run(['ffmpeg','-y','-v','error','-ss','42','-i',str(result),'-t','7.7','-c:v','libx264','-preset','fast','-crf','17','-c:a','aac','-b:a','192k','-movflags','+faststart',str(OUT/'closing-v7.mp4')],check=True)
    print(result,flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--stills',action='store_true');args=p.parse_args()
    stills()
    if not args.stills:encode()

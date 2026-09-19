#!/usr/bin/env python3
"""Render clean conditioning frames from the opening's existing scene geometry."""
import importlib.util
from pathlib import Path
from PIL import Image
OUT=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location('opening',OUT.parent/'render.py')
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)

def clean_frame(t):
    state=m.scene_state(t)
    frame=Image.new('RGBA',(m.W,m.H),(*m.FLOOR,255))
    m.draw_floor(frame,state)
    for i,(cx,cy,w,h) in enumerate(state['tiles']):
        u=m.ramp(t,6.1+i*.13,8.9+i*.13)
        top0,bottom0,edge0=((255,255,255),(243,246,250),m.BORDER) if i<2 else ((90,158,245),(45,116,204),(35,90,158))
        top1,bottom1,edge1=((255,255,255),(243,246,250),m.BORDER) if i==1 else ((42,50,60),m.INK,(21,25,31))
        m.panel(frame,cx,cy,w,h,m.mix(26*state['scale'],18,u),m.color(top0,top1,u),m.color(bottom0,bottom1,u),m.color(edge0,edge1,u))
    return frame.convert('RGB')

start=clean_frame(5.85);end=clean_frame(10.85)
start.save(OUT/'start.png');end.save(OUT/'end.png')
board=Image.new('RGB',(1920,540),m.FLOOR)
board.paste(start.resize((960,540)),(0,0));board.paste(end.resize((960,540)),(960,0))
board.save(OUT/'endpoints.jpg',quality=95)
print(OUT)

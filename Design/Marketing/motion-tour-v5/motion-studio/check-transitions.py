from pathlib import Path
import io,subprocess,json,sys
from PIL import Image,ImageDraw,ImageFont
p=Path('out');f='/opt/homebrew/bin/ffmpeg';font=ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial.ttf',17)
sets=[('task-reveal',2.05,3.45),('fold-cutout',28.10,29.05),('waiting-cutout',43.20,44.10),('waiting-return',44.85,45.60),('hub-close',60.40,61.50)]
meta=[]
for name,a,b in sets:
 if '--part2' in sys.argv and a<32: continue
 if '--first' in sys.argv and a>=32: continue
 im=Image.new('RGB',(1920,1140),'#f3f4ec');d=ImageDraw.Draw(im)
 for i in range(16):
  t=a+(b-a)*i/15
  r=subprocess.run([f,'-v','error','-ss',str(t-32 if '--part2' in sys.argv else t),'-i',str(p/('part-2.mp4' if '--part2' in sys.argv else 'Mosaic-Playful-Cutout-Tour.mp4')),'-frames:v','1','-vf','scale=480:270','-f','image2pipe','-vcodec','mjpeg','-'],capture_output=True,check=True)
  frame=Image.open(io.BytesIO(r.stdout));x=i%4*480;y=i//4*285;im.paste(frame,(x,y));d.text((x+8,y+267),f'{t:.3f}s',font=font,fill='#151c25')
 dest=p/f'{name}-transition.jpg';im.save(dest,quality=94);meta.append({'name':name,'start':a,'end':b,'samples':16,'sheet':str(dest)})
existing=json.loads((p/'transition-samples.json').read_text()) if (p/'transition-samples.json').exists() else []
merged={x['name']:x for x in existing+meta}
(p/'transition-samples.json').write_text(json.dumps(list(merged.values()),indent=2))
print(f'{len(meta)} transition sheets extracted from encoded output.')

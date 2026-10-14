from pathlib import Path
import json
from PIL import Image, ImageDraw, ImageFont
p=Path('out');times=json.loads((p/'qa.json').read_text())['times'];font=ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial.ttf',21)
for start in range(0,len(times),8):
 im=Image.new('RGB',(1600,1880),'#f3f4ec');d=ImageDraw.Draw(im)
 for j,t in enumerate(times[start:start+8]):
  pic=Image.open(p/f'qa-frames/{start+j:02}.jpg');pic.thumbnail((800,450));x=(j%2)*800;y=(j//2)*470;im.paste(pic,(x,y));d.text((x+12,y+448),f'{t:.2f}s',font=font,fill='#151c25')
 im.save(p/f'contact-{start//8+1}.jpg',quality=92)
im=Image.new('RGB',(1920,1130),'#f3f4ec');d=ImageDraw.Draw(im)
for j,(n,label) in enumerate([(0,'01 / A REAL TASK'),(13,'02 / REAL TEST RESULTS'),(18,'03 / FOLD THE WORKSPACE'),(27,'04 / WAITING FOR YOU')]):
 pic=Image.open(p/f'qa-frames/{n:02}.jpg');pic.thumbnail((960,540));x=(j%2)*960;y=(j//2)*565;im.paste(pic,(x,y));d.text((x+20,y+538),label,font=font,fill='#151c25')
im.save(p/'style-board.jpg',quality=94)

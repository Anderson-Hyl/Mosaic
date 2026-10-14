from pathlib import Path
import json,subprocess,concurrent.futures
r=Path(__file__).resolve().parent
m=json.loads((r/'media-manifest.json').read_text())
ids={'context','radial','code','tests','fold','waiting','navigate','close'}
m=[o for o in m if o['id'] in ids]
for o in m:o['preparedResolution']='native source crop';o['speed']=1
(r/'media-manifest.json').write_text(json.dumps(m,ensure_ascii=False,indent=2))
def run(o):
 filters=[]
 if o['crop']:
  x,y,w,h=o['crop'];filters.append(f'crop={w}:{h}:{x}:{y}')
 filters+=['fps=30','setsar=1']
 subprocess.run(['/opt/homebrew/bin/ffmpeg','-v','error','-y','-ss',str(o['sourceIn']),'-i',o['source'],'-t',str(o['duration']),'-vf',','.join(filters),'-an','-c:v','libx264','-threads','3','-crf','16','-preset','fast','-g','15','-keyint_min','15','-sc_threshold','0','-pix_fmt','yuv420p','-movflags','+faststart',str(r/o['file'])],check=True)
 print(o['id'],flush=True)
with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:list(pool.map(run,m))

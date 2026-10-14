import http from 'node:http';
import fs from 'node:fs/promises';
import {createReadStream} from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
export const root=path.dirname(fileURLToPath(import.meta.url));
export function serve(port=0){return new Promise(resolve=>{const server=http.createServer(async(req,res)=>{try{
 const url=new URL(req.url,'http://localhost');const p=path.resolve(root,'.'+decodeURIComponent(url.pathname==='/'?'/preview.html':url.pathname));if(!p.startsWith(root+path.sep)){res.writeHead(403);res.end();return}
 const stat=await fs.stat(p);if(!stat.isFile())throw new Error('Not a file');
 const mime=({'.html':'text/html; charset=utf-8','.js':'text/javascript','.mjs':'text/javascript','.md':'text/plain; charset=utf-8','.png':'image/png','.jpg':'image/jpeg','.mp4':'video/mp4','.wav':'audio/wav','.json':'application/json','.vtt':'text/vtt; charset=utf-8'})[path.extname(p)]||'application/octet-stream';
 let start=0,end=stat.size-1,status=200;const h={'Content-Type':mime,'Accept-Ranges':'bytes'};
 if(req.headers.range){const m=/^bytes=(\d*)-(\d*)$/.exec(req.headers.range);if(!m||(!m[1]&&!m[2])){res.writeHead(416,{'Content-Range':`bytes */${stat.size}`});res.end();return}if(m[1]){start=+m[1];if(m[2])end=Math.min(+m[2],end)}else start=Math.max(0,stat.size-(+m[2]));if(start>end||start>=stat.size){res.writeHead(416,{'Content-Range':`bytes */${stat.size}`});res.end();return}status=206;h['Content-Range']=`bytes ${start}-${end}/${stat.size}`;}
 h['Content-Length']=end-start+1;res.writeHead(status,h);if(req.method==='HEAD'){res.end();return}const stream=createReadStream(p,{start,end});stream.on('error',()=>res.destroy());res.on('close',()=>stream.destroy());stream.pipe(res);
 }catch{res.writeHead(404);res.end('Not found')}}).listen(port,'127.0.0.1',()=>resolve({server,url:'http://127.0.0.1:'+server.address().port}));})}
if(process.argv[1]===fileURLToPath(import.meta.url)){const {url}=await serve(+(process.argv[2]||4185));console.log(url)}

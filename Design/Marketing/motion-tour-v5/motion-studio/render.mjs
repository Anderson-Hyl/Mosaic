import {chromium} from 'playwright';
import {spawn} from 'node:child_process';
import {once} from 'node:events';
import fs from 'node:fs/promises';
import path from 'node:path';
import {serve} from './server.mjs';
const args=Object.fromEntries(process.argv.slice(2).reduce((a,x,i,all)=>{if(x.startsWith('--'))a.push([x.slice(2),all[i+1]]);return a},[]));
const D=+(args.dur||64),FPS=+(args.fps||60),W=+(args.w||1920),H=+(args.h||1080),START=+(args.start||0),OUT=args.out||'out/mosaic-playful-silent.mp4';
await fs.mkdir(path.dirname(OUT),{recursive:true});const {server,url}=await serve();let browser,ff;
try{browser=await chromium.launch();const page=await browser.newPage({viewport:{width:W,height:H}});const errors=[];page.on('pageerror',e=>errors.push(e.message));await page.goto(url+`/index.html?render=1&w=${W}&h=${H}`);await page.waitForFunction(()=>window.FILM_READY,null,{timeout:30000});
ff=spawn('/opt/homebrew/bin/ffmpeg',['-hide_banner','-loglevel','warning','-y','-f','image2pipe','-framerate',String(FPS),'-i','pipe:0','-an','-c:v','libx264','-threads','4','-preset','fast','-crf','17','-vf','scale=in_range=full:out_range=limited,format=yuv420p','-pix_fmt','yuv420p','-color_range','tv','-color_primaries','bt709','-color_trc','bt709','-colorspace','bt709','-movflags','+faststart',OUT],{stdio:['pipe','inherit','inherit']});
const done=new Promise((res,rej)=>{ff.once('error',rej);ff.once('close',code=>code===0?res():rej(Error('ffmpeg '+code)))});done.catch(()=>{});ff.stdin.on('error',()=>{});const total=Math.round(D*FPS),t0=Date.now();
for(let f=0;f<total;f++){const t=START+f/FPS;const frame=await page.evaluate(async t=>{await window.seek(t);return document.querySelector('canvas').toDataURL('image/jpeg',.98).split(',')[1]},t);if(!ff.stdin.write(Buffer.from(frame,'base64')))await once(ff.stdin,'drain');if(f%(FPS*2)===0)console.log(`${OUT}: ${f}/${total} frames, ${((Date.now()-t0)/1000).toFixed(1)}s elapsed`)}
ff.stdin.end();await done;if(errors.length)throw Error(errors.join('\n'));console.log('COMPLETE '+OUT);
}finally{if(ff&&!ff.killed)ff.kill();if(browser)await browser.close();await new Promise(r=>server.close(r))}

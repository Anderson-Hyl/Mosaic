import {chromium} from 'playwright';
import fs from 'node:fs/promises';
import crypto from 'node:crypto';
import {serve} from './server.mjs';
const times=[.6,1.8,4.5,6.5,8.2,9.2,10.8,12.4,14.7,15.98,16.3,18,20.2,21.9,23.7,24.3,26.2,27.9,28.9,29.6,30.7,32.4,36.7,39.8,41.4,42.5,43.9,44.5,45.8,47,49.8,51.7,53,55.3,57.8,59,60.3,61.1,62.5,63.9];
const {server,url}=await serve();const browser=await chromium.launch();const errors=[];
try{const page=await browser.newPage({viewport:{width:1920,height:1080}});page.on('pageerror',e=>errors.push(e.message));await page.goto(url+'/index.html?render=1');await page.waitForFunction(()=>window.FILM_READY,null,{timeout:30000});await fs.mkdir('out/qa-frames',{recursive:true});
const shot=async t=>page.evaluate(async t=>{const state=await window.seek(t);return {image:document.querySelector('canvas').toDataURL('image/jpeg',.95).split(',')[1],state};},t);
const states=[];for(let i=0;i<times.length;i++){const {image,state}=await shot(times[i]);await fs.writeFile(`out/qa-frames/${String(i).padStart(2,'0')}.jpg`,Buffer.from(image,'base64'));states.push({t:times[i],...state})}
const a=await shot(43.9);await shot(17);await shot(55.3);const b=await shot(43.9);if(a.image!==b.image)errors.push('Random access is not deterministic');
const hashes=[];for(const t of [33,36])hashes.push(crypto.createHash('sha256').update((await shot(t)).image).digest('hex'));if(hashes[0]===hashes[1])errors.push('Live recording is frozen');
await fs.writeFile('out/qa.json',JSON.stringify({resolution:[1920,1080],times,states,errors,randomAccessDeterministic:a.image===b.image,liveFootageChanges:hashes[0]!==hashes[1]},null,2));console.log(JSON.stringify({frames:times.length,errors,deterministic:a.image===b.image}));if(errors.length)process.exitCode=1;
}finally{await browser.close();await new Promise(r=>server.close(r))}

// Original 120 BPM instrumental and editorial transition foley. No sampled tracks.
import fs from 'node:fs';
import {mulberry32} from './lib/motion.js';
const SR=48000,D=64,N=SR*D,B=.5,L=new Float64Array(N),R=new Float64Array(N),rng=mulberry32(202609285);
const hz=m=>440*2**((m-69)/12);
function add(t,len,fn,amp=.1,pan=0){const at=Math.round(t*SR),n=Math.round(len*SR);for(let i=0;i<n&&at+i<N;i++){if(at+i<0)continue;const s=fn(i/SR,i/n)*amp;L[at+i]+=s*Math.sqrt((1-pan)/2);R[at+i]+=s*Math.sqrt((1+pan)/2)}}
function pluck(t,m,amp=.1,pan=0){const f=hz(m);add(t,.75,s=>(Math.sin(2*Math.PI*f*s)+.23*Math.sin(4*Math.PI*f*s)+.08*Math.sin(6*Math.PI*f*s))*Math.min(1,s*1100)*Math.exp(-s*9),amp,pan)}
function bass(t,m,amp=.18){const f=hz(m);add(t,.35,s=>Math.tanh((Math.sin(2*Math.PI*f*s)+.16*Math.sin(6*Math.PI*f*s))*1.2)*Math.min(1,s*120)*Math.exp(-s*8),amp)}
function kick(t,amp=.35){add(t,.32,s=>Math.sin(2*Math.PI*(46*s+3.3*(1-Math.exp(-s*35))))*Math.exp(-s*16),amp)}
function hat(t,amp=.025,open=false){let last=0;add(t,open?.16:.055,s=>{const n=rng()*2-1,hi=n-last;last=n;return hi*Math.exp(-s*(open?23:85))},amp,.35)}
function clap(t){for(let j=0;j<3;j++)add(t+j*.009,.1,s=>(rng()*2-1)*Math.exp(-s*38),.032,-.15);add(t,.12,s=>Math.sin(2*Math.PI*182*s)*Math.exp(-s*29),.025)}
function sweep(t,len=.3,amp=.12){let last=0;add(t,len,(s,u)=>{last=.7*last+.3*(rng()*2-1);return last*Math.sin(Math.PI*u)**2},amp)}
const chords=[[50,57,61,66],[47,54,59,62],[43,50,55,59],[45,52,57,61]];
for(let bar=0;bar<32;bar++){const ch=chords[Math.floor(bar/2)%4],t=bar*2,light=bar<2||(bar>=12&&bar<14)||(bar>=20&&bar<22),outro=bar>=30;
 ch.forEach((m,i)=>{const f=hz(m);add(t,2.4,(s,u)=>(Math.sin(2*Math.PI*f*s)+.12*Math.sin(2*Math.PI*f*1.002*s))*Math.min(1,s*7)*Math.exp(-s*.65)*(1-u),.028,(i-1.5)*.3)});
 if(outro)continue;
 for(let j=0;j<4;j++){const now=t+j*B;if(!(bar===21&&j<2))kick(now,light?.24:.34);if(j%2&&!light)clap(now);hat(now+.268,light?.013:.030,j===3);bass(now,ch[0]-12,light?.12:.18);if(!light){hat(now+.125,.008);hat(now+.375,.008);if(j%2)bass(now+.375,ch[0],.07)}}
 const arp=[0,2,1,3,2,1,3,2];for(let j=0;j<8;j++){if(light&&j%2)continue;pluck(t+j*.25+(j%2?.018:0),ch[arp[j]]+12,light?.045:.067,(j%3-1)*.55)}
}
const cues=[{t:0,type:'hit'},{t:2.2,type:'wipe'},{t:8,type:'connect'},{t:10,type:'connect'},{t:14,type:'wipe'},{t:16,type:'cut'},{t:20,type:'cut'},{t:21.25,type:'confirm'},{t:24,type:'cut'},{t:28,type:'fold'},{t:31,type:'unfold'},{t:40,type:'cut'},{t:43.3,type:'bell'},{t:46,type:'click'},{t:49.2,type:'confirm'},{t:35.15,type:'confirm'},{t:52,type:'cut'},{t:54,type:'click'},{t:58,type:'click'},{t:60.6,type:'resolve'}];
// Short percussive pickups answer the same on-screen arrivals.
for(const at of [7.5,13.5,27.5,30.5,53.5,59.5]){hat(at,.024);hat(at+.1667,.03);hat(at+.3333,.039);}
for(let i=0;i<N;i++){const t=i/SR;let g=Math.min(1,t/.03);for(const at of [27.8,30.85,59.9])g*=1-.55*Math.exp(-(((t-at)/.11)**2));g*=1-.76*Math.exp(-(((t-43.3)/.5)**2));if(t>60)g*=Math.max(0,(63.85-t)/3.85);L[i]*=g;R[i]*=g}
for(const o of cues){if(o.type==='bell'){[880,1320,1760].forEach((f,j)=>add(o.t+j*.035,.7,s=>Math.sin(2*Math.PI*f*s)*Math.exp(-s*8)*Math.min(1,s*700),j===0?.13:.045))}else if(o.type==='click'){add(o.t,.035,s=>(rng()*2-1)*Math.exp(-s*150),.04)}else if(o.type==='confirm'){pluck(o.t,81,.07,-.15);pluck(o.t+.125,85,.07,.15)}else if(o.type==='resolve'){[50,57,61,66,69].forEach((m,i)=>add(o.t,3.8,s=>Math.sin(2*Math.PI*hz(m)*s)*Math.min(1,s*12)*Math.exp(-s*1.1),.08,(i-2)*.2));sweep(o.t-.3,.4,.13)}else if(o.type==='cut'||o.type==='hit'){kick(o.t,.11)}else{sweep(o.t-.16,o.type==='wipe'?.35:.42,.17)}}
for(let i=N-1;i>=0;i--){if(i>SR*.11)L[i]+=.07*R[i-Math.round(SR*.11)];if(i>SR*.17)R[i]+=.07*L[i-Math.round(SR*.17)]}
let peak=0;for(let i=0;i<N;i++){L[i]=Math.tanh(L[i]);R[i]=Math.tanh(R[i]);peak=Math.max(peak,Math.abs(L[i]),Math.abs(R[i]))}
const data=Buffer.alloc(N*4),gain=.85/peak;for(let i=0;i<N;i++){const fade=Math.min(1,Math.max(0,(63.99-i/SR)/.6));data.writeInt16LE(Math.round(L[i]*gain*fade*32767),i*4);data.writeInt16LE(Math.round(R[i]*gain*fade*32767),i*4+2)}
const h=Buffer.alloc(44);h.write('RIFF');h.writeUInt32LE(36+data.length,4);h.write('WAVE',8);h.write('fmt ',12);h.writeUInt32LE(16,16);h.writeUInt16LE(1,20);h.writeUInt16LE(2,22);h.writeUInt32LE(SR,24);h.writeUInt32LE(SR*4,28);h.writeUInt16LE(4,32);h.writeUInt16LE(16,34);h.write('data',36);h.writeUInt32LE(data.length,40);fs.writeFileSync('out/score.wav',Buffer.concat([h,data]));fs.writeFileSync('cues.json',JSON.stringify({duration:D,bpm:120,cues},null,2));console.log('Original 64-second score ready.');

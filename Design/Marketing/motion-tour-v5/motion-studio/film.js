import {clamp,lerp,spring} from './lib/motion.js';
const q=new URLSearchParams(location.search),W=+(q.get('w')||1920),H=+(q.get('h')||1080),D=64;
const canvas=document.querySelector('canvas');canvas.width=W;canvas.height=H;const c=canvas.getContext('2d',{alpha:false});
const C={floor:'#13191b',paper:'#f3f4ec',blue:'#4492f2',lime:'#d9fa75',ink:'#151c25',amber:'#dda436'};
const media=await fetch('media-manifest.json').then(r=>r.json()),clips={};
await Promise.all(media.map(async m=>{const v=document.createElement('video');v.muted=true;v.playsInline=true;v.preload='auto';v.src=m.file;await new Promise((res,rej)=>{v.onloadeddata=res;v.onerror=()=>rej(Error(m.file))});clips[m.id]={v,m,frame:-1}}));
const mark=new Image();mark.src='assets/mark.png';await mark.decode();await document.fonts.load('100px Impact');await document.fonts.ready;
const ease=u=>{u=clamp(u,0,1);return u*u*u*(u*(u*6-15)+10)};
const S=(t,a)=>clamp(spring(t,a,0,1,190,26),0,1);
const env=(t,a,b)=>S(t,a)*(1-S(t,b));
// Under-damped motion is reserved for arrivals. Everything settles before reading.
const pop=(t,a)=>spring(t,a,0,1,180,16);
const travel=u=>{u=clamp(u,0,1);return spring(u,0,0,1,85,13)/spring(1,0,0,1,85,13)};
function roll(t,keys){for(let i=1;i<keys.length;i++){const a=keys[i-1],b=keys[i];if(t>a[0]&&t<b[0]&&Math.abs(a[3]-b[3])>.08){const u=(t-a[0])/(b[0]-a[0]);return Math.sign(b[3]-a[3])*.011*Math.sin(Math.PI*u)**2*Math.sin(2*Math.PI*u)}}return 0}

function path(t,keys){if(t<=keys[0][0])return keys[0].slice(1);for(let i=1;i<keys.length;i++){if(t<=keys[i][0]){const a=keys[i-1],b=keys[i],u=travel((t-a[0])/(b[0]-a[0]));return a.slice(1).map((x,j)=>lerp(x,b[j+1],u))}}return keys.at(-1).slice(1)}
const cameras={
 context:[[0,.54,.57,.38],[2.2,.54,.57,.38],[3.45,.5,.53,1.02],[5.2,.5,.53,1.02],[6.7,.475,.53,.94],[8,.475,.53,.75]],
 radial:[[8,.5,.53,.75],[9.8,.5,.51,1.12],[12.8,.5,.51,1.12],[14.05,.5,.51,1.12],[15.55,.388,.182,.245],[16,.388,.182,.245]],
 code:[[16,.5,.5,1.035],[19.1,.5,.5,1.035],[20,.47,.5,1.035]],
 tests:[[20,.47,.49,.94],[22.8,.47,.49,.94],[24,.47,.49,.94]],
 fold:[[24,.498,.533,.306],[25.2,.498,.533,.306],[26.6,.49,.51,1.10],[27.9,.49,.51,1.10],[28.8,.408,.526,.43],[29.6,.408,.526,.43],[31,.47,.51,1.1],[32,.5,.53,.78],[33.2,.5,.53,.68],[38.3,.5,.53,.68],[39.6,.5,.53,.64],[40,.5,.53,.64]],
 waiting:[[40,.5,.53,.64],[41.3,.5,.51,1.12],[43,.5,.51,1.12],[43.85,.955,.128,.25],[44.7,.955,.128,.25],[46,.5,.52,.96],[52,.5,.52,.96]],
 navigate:[[52,.5,.5,.96],[53.1,.5,.5,.96],[54.3,.5,.28,.72],[56.2,.5,.28,.72],[57.7,.5,.51,.98],[60,.5,.51,.98]],
 close:[[60,.5,.53,1.12],[60.65,.5105,.531,.48],[61.4,.5105,.531,.32],[64,.5105,.531,.32]]
};
const timeline=[{a:0,b:8,id:'context'},{a:8,b:16,id:'radial'},{a:16,b:20,id:'code'},{a:20,b:24,id:'tests'},{a:24,b:40,id:'fold'},{a:40,b:52,id:'waiting'},{a:52,b:60,id:'navigate'},{a:60,b:64,id:'close'}];
const sceneAt=t=>timeline.find(s=>t>=s.a&&t<s.b)||timeline.at(-1);
async function seekVideo(id,time){const o=clips[id],f=Math.min(Math.floor(Math.max(0,time)*30+1e-5),Math.round(o.m.duration*30)-1);if(f===o.frame)return;await new Promise((res,rej)=>{const timeout=setTimeout(()=>rej(Error(`Seek ${id} ${f}`)),12000);o.v.addEventListener('seeked',()=>{clearTimeout(timeout);res()},{once:true});o.v.currentTime=(f+.15)/30});o.frame=f;}
function alpha(a,fn){if(a<.001)return;c.save();c.globalAlpha*=clamp(a,0,1);fn();c.restore()}
function circle(x,y,r,color,stroke=0){c.beginPath();c.arc(x,y,Math.max(.01,r),0,Math.PI*2);if(stroke){c.strokeStyle=color;c.lineWidth=stroke;c.stroke()}else{c.fillStyle=color;c.fill()}}
function text(s,x,y,size,color=C.paper,align='left',weight=650){c.font=`${weight} ${size}px -apple-system,BlinkMacSystemFont,Arial,sans-serif`;c.textAlign=align;c.textBaseline='alphabetic';c.fillStyle=color;c.fillText(s,x,y)}
let transform;
const paper=document.createElement('canvas');paper.width=128;paper.height=128;const pc=paper.getContext('2d');for(let i=0;i<460;i++){const x=(i*73)%128,y=(i*97+Math.floor(i/128)*23)%128;pc.fillStyle=i%2?'#151c250a':'#ffffff30';pc.fillRect(x,y,1,1)}const grain=c.createPattern(paper,'repeat');
function ground(color,t){c.fillStyle=color;c.fillRect(-100,-100,2120,1280);c.fillStyle=grain;c.fillRect(-100,-100,2120,1280);
 alpha(.10,()=>{c.strokeStyle=C.ink;c.lineWidth=2;for(let r=160;r<=240;r+=20){c.beginPath();c.arc(1850,120,r,-Math.PI,Math.PI);c.stroke()}for(let y=835;y<1180;y+=19)for(let x=-50;x<190;x+=19)circle(x,y,2,C.ink)});
}
function rectPath(b,pad=0,offset=0){const [x,y,w,h,r]=b;c.beginPath();c.roundRect(x-pad+offset,y-pad+offset,w+pad*2,h+pad*2,Math.min(r+pad,(w+pad*2)/2,(h+pad*2)/2));}
function mixRect(a,b,u){return a.map((v,i)=>lerp(v,b[i],u))}
function surface(id,cam,t){
 const v=clips[id].v,[cx,cy,width]=cam,fit=.90;
 const scale=1920/(v.videoWidth*width)*fit,dx=960-cx*v.videoWidth*scale,dy=540-cy*v.videoHeight*scale;
 transform={id,cam,s:scale,dx,dy,w:v.videoWidth,h:v.videoHeight,light:false};
 const full=[58,46,1804,988,24];let box=full,color=({context:C.paper,radial:C.blue,code:C.paper,tests:C.blue,fold:C.paper,waiting:C.paper,navigate:C.blue,close:C.paper})[id];
 const projected=(x,y,w,h,r=20)=>[dx+x*v.videoWidth*scale,dy+y*v.videoHeight*scale,w*v.videoWidth*scale,h*v.videoHeight*scale,r];
 if(id==='context'){
  const u=ease((t-2.15)/1.1);box=mixRect(projected(.444,.516,.194,.205,24),full,u);transform.light=u<.5;
 }else if(id==='code'){
  box=projected(.034,.048,.901,.86,24);transform.light=true;
 }else if(id==='tests'){
  box=mixRect(projected(.132,.185,.660,.609,20),full,ease((t-23.2)/.8));transform.light=true;
 }else if(id==='fold'){
  const u=ease((t-28.18)/.42)*(1-ease((t-30.0)/.42)),[px,py]=point(.408,.54),r=224;
  box=mixRect(full,[px-r,py-r,r*2,r*2,r],u);transform.light=u>.5;
 }else if(id==='waiting'){
  const u=ease((t-43.3)/.42)*(1-ease((t-44.85)/.65));box=mixRect(full,projected(.914,.069,.079,.033,85),u);transform.light=u>.5;
 }
 ground(color,t);c.save();rectPath(box,12,13);c.fillStyle=C.ink;c.fill();rectPath(box,12);c.fillStyle=C.paper;c.fill();c.strokeStyle=C.ink;c.lineWidth=2;c.stroke();rectPath(box);c.clip();c.fillStyle=C.floor;c.fillRect(-100,-100,2120,1280);c.drawImage(v,dx,dy,v.videoWidth*scale,v.videoHeight*scale);c.restore();
}
function point(x,y){return [transform.dx+x*transform.w*transform.s,transform.dy+y*transform.h*transform.s]}
// Type remains anchored to the real canvas, with independent word arrivals.
function caption(lines,x,y,size,t,enter,leave,{color=C.paper,align='left',accent=false,plate=null,tilt=0}={}){
 if(transform.light&&color===C.paper)color=C.ink;const out=S(t,leave),[px,py]=point(x,y),z=1/transform.cam[2],n=size*z;if(t<enter||out>.999)return;
 c.save();c.translate(px,py);c.rotate(tilt*Math.PI/180);
 c.font=`750 ${n}px -apple-system,BlinkMacSystemFont,Arial,sans-serif`;
 lines.forEach((line,row)=>{
  const words=line.split(' '),gap=c.measureText(' ').width,width=c.measureText(line).width;
  let dx=align==='center'?-width/2:align==='right'?-width:0;
  words.forEach((word,j)=>{
   const at=enter+row*.10+j*.065,arrival=pop(t,at),visibility=S(t,at)*(1-out),w=c.measureText(word).width;
   alpha(visibility,()=>{c.save();c.translate(dx+w/2,row*n*1.16+(1-arrival)*n*.8-out*n*.4);c.rotate((1-arrival)*-.065);c.scale(1+.08*(arrival-1),1+.10*(1-arrival));
    if(plate){c.fillStyle=plate;c.beginPath();c.roundRect(-w/2-n*.14,-n*.88,w+n*.28,n*1.10,n*.12);c.fill();}
    c.shadowColor=plate||transform.light?'transparent':'#000b';c.shadowBlur=plate?0:14;
    text(word,0,0,n,plate?C.ink:color,'center',750);c.restore();
   });dx+=w+gap;
  });
  if(accent&&row===lines.length-1){alpha(env(t,enter+.14,leave),()=>{const left=align==='center'?-width/2:align==='right'?-width:0;c.strokeStyle=color===C.paper?C.blue:color;c.lineWidth=Math.max(3,n*.065);c.lineCap='round';c.beginPath();c.moveTo(left,n*.28+row*n*1.16);c.lineTo(left+width*clamp(pop(t,enter+.2),0,1.04),n*.22+row*n*1.16);c.stroke();});}
 });c.restore();
}
// Editorial accents hug the actual object, without painting replacement UI.
function orbit(x,y,r,t,at,color=C.blue,{inward=false}={}){
 const dt=t-at;if(dt<0||dt>1.05)return;const [px,py]=point(x,y),u=clamp(dt/1.05,0,1),z=1/transform.cam[2];
 alpha(Math.sin(Math.PI*u)*.85,()=>{for(let i=0;i<2;i++){const radius=(r+(inward?1-u:u)*.04+i*.007)*1920*z;c.lineWidth=(i?2:5);c.strokeStyle=color;c.beginPath();const a=-Math.PI/2+u*1.6+i*Math.PI;c.arc(px,py,radius,a,a+Math.PI*1.38);c.stroke();}})
}
function corners(x,y,w,h,t,at,leave,color=C.blue){
 const a=env(t,at,leave);if(a<.001)return;const [px,py]=point(x,y),[qx,qy]=point(x+w,y+h),popIn=pop(t,at),pad=14+(1-popIn)*24,len=26;
 alpha(a,()=>{c.strokeStyle=color;c.lineWidth=4;c.lineCap='round';for(const [cx,cy,sx,sy] of [[px-pad,py-pad,1,1],[qx+pad,py-pad,-1,1],[px-pad,qy+pad,1,-1],[qx+pad,qy+pad,-1,-1]]){c.beginPath();c.moveTo(cx,cy+len*sy);c.lineTo(cx,cy);c.lineTo(cx+len*sx,cy);c.stroke();}})
}
function ribbon(t,x,y,w,at,leave,color=C.blue){
 const [px,py]=point(x,y),z=1/transform.cam[2],a=env(t,at,leave);if(a<.001)return;
 alpha(a,()=>{c.save();c.translate(px,py);c.rotate(-.025);c.fillStyle=color;c.fillRect(0,-5*z,w*z*clamp(pop(t,at),0,1.03),10*z);c.restore()})
}
function underline(x,y,w,t,at,color=C.lime){const [a,b]=point(x,y),[end]=point(x+w,y);c.strokeStyle=color;c.lineWidth=4;c.beginPath();c.moveTo(a,b);c.lineTo(lerp(a,end,S(t,at)),b);c.stroke()}
function pulse(x,y,r,t,at,color=C.blue){if(t<at||t>at+.9)return;const [px,py]=point(x,y),u=ease((t-at)/.9);alpha((1-u)*.6,()=>circle(px,py,r+50*u,color,3))}
function endcard(t){
 const u=ease((t-60.55)/.85),[hx,hy]=point(.5105,.531);if(u<=0)return;const radius=lerp(45,2250,u);
 c.save();c.beginPath();c.arc(hx,hy,radius,0,Math.PI*2);c.clip();c.fillStyle=C.blue;c.fillRect(-120,-120,2160,1320);
 // The rings retain the Hub's circular grammar as it becomes the brand.
 const p=pop(t,61.18);alpha(S(t,60.85),()=>{c.save();c.translate(665,503);c.rotate((1-p)*-.3);circle(0,0,198*Math.max(.01,p),C.lime);circle(0,0,221*Math.max(.01,p),C.ink,2);c.drawImage(mark,-158,-158,316,316);c.restore();});
 const label='MOSAIC';c.font='400 176px Impact';let dx=916;
 for(let i=0;i<label.length;i++){const ch=label[i],w=c.measureText(ch).width,v=pop(t,61.25+i*.045);alpha(S(t,61.25+i*.045),()=>{c.save();c.translate(dx+w/2,542+(1-v)*190);c.rotate((1-v)*.08);c.font='400 176px Impact';c.textAlign='center';c.textBaseline='alphabetic';c.fillStyle=C.ink;c.fillText(ch,0,0);c.restore()});dx+=w;}
 alpha(S(t,61.68),()=>text('A canvas for coding agents.',920,625,36,C.ink,'left',550));
 const v=pop(t,61.9);alpha(S(t,61.9),()=>{c.save();c.translate(960,842+(1-v)*60);c.rotate(-.022);c.fillStyle=C.lime;c.fillRect(-401,-56,802,85);text('Keep the whole task together.',0,0,43,C.ink,'center',700);c.restore()});c.restore();
}
function paint(t){const scene=sceneAt(t),id=scene.id;c.save();if(t<.8){const a=pop(t,-.05);c.translate(0,(1-a)*85)}const angle=roll(t,cameras[id]);c.translate(960,540);c.rotate(angle);c.translate(-960,-540);surface(id,path(t,cameras[id]),t);
 if(id==='context'){
  caption(['Start with a task.'],.438,.463,23,t,-.15,2.05,{plate:C.lime,tilt:-1.3});
  caption(['Keep its context.'],.47,.275,48,t,3.35,6.65,{align:'center',accent:true});
  orbit(.475,.53,.022,t,6.15,C.blue);
 }else if(id==='radial'){
  caption(['One task.'],.06,.205,61,t,10.1,13.25,{tilt:-2});
  caption(['Every tool.'],.06,.272,61,t,10.28,13.25,{plate:C.blue,tilt:-2});
  orbit(.516,.55,.020,t,10.05,C.blue);
  orbit(.516,.55,.034,t,10.25,C.lime);
 }else if(id==='code'){
  caption(['Inspect the boundary.'],.12,.98,33,t,16.55,19.1,{accent:true});
 }else if(id==='tests'){
  caption(['Four tests. All green.'],.155,.89,38,t,21.25,23.3,{plate:C.lime,tilt:-1.3});
  alpha(env(t,21.35,23.3),()=>underline(.154,.66,.19,t,21.35));
 }else if(id==='fold'){
  caption(['Make room.'],.53,.27,60,t,26.25,27.6,{align:'center',plate:C.blue,tilt:1.5});
  orbit(.408,.526,.025,t,28.1,C.amber,{inward:true});
  caption(['Fold the space.'],.408,.66,26,t,28.4,29.9,{align:'center',tilt:-1});
  caption(['Keep the process.'],.408,.696,26,t,28.58,29.9,{align:'center',plate:C.lime,tilt:-1});
  caption(['Same session.'],.5,.253,31,t,33.4,35.0,{align:'center',accent:true});
  caption(['More progress.'],.5,.253,35,t,35.15,38.7,{align:'center',plate:C.lime,tilt:-1});
 }else if(id==='waiting'){
  caption(['A signal, when you need it.'],.46,.30,44,t,41.7,43.0,{align:'center',accent:true});
  caption(['Needs you.'],.955,.18,29,t,43.57,44.75,{plate:C.amber,align:'center',tilt:1});

  caption(['Answer. Carry on.'],.192,.93,36,t,49.2,51.3,{plate:C.lime,tilt:-1.2});
 }else if(id==='navigate'){
  caption(['Find the thread.'],.50,.217,23,t,55.0,56.5,{align:'center',accent:true});
  caption(['Right back in.'],.19,.92,38,t,58,59.5,{plate:C.blue,tilt:-1.6});
 }else if(id==='close'){endcard(t)}
 c.restore();
}
async function render(time){const t=clamp(time,0,D-1/60),s=sceneAt(t),ix=timeline.indexOf(s);await seekVideo(s.id,t-s.a);const blend=ix>0&&t-s.a<.22;if(blend){const prev=timeline[ix-1];await seekVideo(prev.id,prev.b-prev.a-1/60)}c.setTransform(W/1920,0,0,H/1080,0,0);c.globalAlpha=1;c.shadowColor='transparent';if(blend){paint(s.a-1/60);alpha(ease((t-s.a)/.22),()=>paint(t))}else paint(t);return {scene:s.id,sourceFrame:clips[s.id].frame,camera:path(t,cameras[s.id]),blend};}
window.seek=render;window.FILM_DUR=D;window.FILM_SHOTS=timeline.map(s=>s.a);window.FILM_TIMELINE=timeline;window.FILM_CAMERAS=cameras;window.FILM_READY=true;await render(0);

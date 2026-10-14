import {spawnSync} from 'node:child_process';
import fs from 'node:fs';
const FF='/opt/homebrew/bin/ffmpeg',PROBE='/opt/homebrew/bin/ffprobe';
function run(args){const p=spawnSync(FF,args,{encoding:'utf8',maxBuffer:12*1024*1024});if(p.status!==0)throw Error(p.stderr);return p.stderr}
if(process.argv.includes('--parts')){fs.writeFileSync('out/parts.txt',"file 'part-1.mp4'\nfile 'part-2.mp4'\n");run(['-hide_banner','-y','-f','concat','-safe','0','-i','out/parts.txt','-c','copy','-movflags','+faststart','out/mosaic-playful-silent.mp4']);}
// Browser playback must preserve the intended warm paper and UI colors.
const rangeProbe=spawnSync(PROBE,['-v','error','-select_streams','v:0','-show_entries','stream=color_range','-of','json','out/mosaic-playful-silent.mp4'],{encoding:'utf8'});
if(rangeProbe.status!==0)throw Error(rangeProbe.stderr);
if(JSON.parse(rangeProbe.stdout).streams[0].color_range!=='tv'){
 run(['-hide_banner','-y','-i','out/mosaic-playful-silent.mp4','-vf','scale=in_range=full:out_range=limited,format=yuv420p','-c:v','libx264','-preset','fast','-crf','16','-threads','4','-color_range','tv','-color_primaries','bt709','-color_trc','bt709','-colorspace','bt709','-an','-movflags','+faststart','out/color-corrected-silent.mp4']);
 fs.renameSync('out/color-corrected-silent.mp4','out/mosaic-playful-silent.mp4');
}
const chapters=[[0,8,'Start with a task'],[8,16,'Connect the tools'],[16,20,'Inspect the boundary'],[20,24,'Verify with tests'],[24,40,'Fold and keep running'],[40,52,'Notice and respond'],[52,60,'Find the thread'],[60,64,'Mosaic']];
fs.writeFileSync('out/chapters.ffmetadata',';FFMETADATA1\ntitle=Mosaic — Playful Cutout\nartist=Mosaic\n'+chapters.map(([a,b,title])=>`[CHAPTER]\nTIMEBASE=1/1000\nSTART=${a*1000}\nEND=${b*1000}\ntitle=${title}\n`).join(''));
const stats=run(['-hide_banner','-i','out/score.wav','-af','loudnorm=I=-14:TP=-2.0:LRA=9:print_format=json','-f','null','-']);const m=JSON.parse(stats.match(/\{[\s\S]*\}/)[0]);
const filter=`loudnorm=I=-14:TP=-2.0:LRA=9:measured_I=${m.input_i}:measured_TP=${m.input_tp}:measured_LRA=${m.input_lra}:measured_thresh=${m.input_thresh}:offset=${m.target_offset}:linear=false`;
const target='out/Mosaic-Playful-Cutout-Tour.mp4';
run(['-hide_banner','-y','-i','out/mosaic-playful-silent.mp4','-i','out/score.wav','-i','out/chapters.ffmetadata','-map','0:v:0','-map','1:a:0','-map_metadata','2','-map_chapters','2','-c:v','copy','-af',filter,'-c:a','aac','-b:a','256k','-ar','48000','-t','64','-movflags','+faststart',target]);
run(['-hide_banner','-y','-ss','28.9','-i',target,'-frames:v','1','out/poster.png']);
const p=spawnSync(PROBE,['-v','error','-count_frames','-show_format','-show_streams','-show_chapters','-of','json',target],{encoding:'utf8'});if(p.status!==0)throw Error(p.stderr);const media=JSON.parse(p.stdout),v=media.streams.find(s=>s.codec_type==='video'),a=media.streams.find(s=>s.codec_type==='audio');
if(v.color_range!=='tv'||v.width!==1920||v.height!==1080||v.r_frame_rate!=='60/1'||+v.nb_read_frames!==3840||a.channels!==2||Math.abs(+media.format.duration-64)>.05||media.chapters.length!==8)throw Error('Media contract failed');
const loud=run(['-hide_banner','-i',target,'-af','loudnorm=I=-14:TP=-2.0:LRA=9:print_format=json','-f','null','-']);const loudness=JSON.parse(loud.match(/\{[\s\S]*\}/)[0]);
run(['-v','error','-xerror','-i',target,'-f','null','-']);
const qa=JSON.parse(fs.readFileSync('out/qa.json'));if(qa.errors.length)throw Error(qa.errors.join('\n'));
fs.writeFileSync('out/validation.json',JSON.stringify({media,loudness,qa,fullDecode:'passed',score:'Original synthesized score; editorial sound effects; no source audio',realFootage:true,sourceFrameRate:30,outputMotionFrameRate:60,sourceSpeeds:1,radialResultHold:4,cameraAndTextShareCoordinates:true},null,2));
console.log(JSON.stringify({file:target,duration:media.format.duration,frames:v.nb_read_frames,LUFS:loudness.input_i,truePeak:loudness.input_tp,fullDecode:'passed'}));

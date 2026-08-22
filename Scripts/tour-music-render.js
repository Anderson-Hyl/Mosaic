#!/usr/bin/env node
/*
  Render `tour-shot-audio/tour-music.js` to a WAV, offline.

  The score is WebAudio: it exists only while a browser plays it. The film
  needs it as a file, so this runs the very same module against an
  OfflineAudioContext — same seed, same bars, same ducks — rather than
  reimplementing the arrangement somewhere it could drift.

    node Scripts/tour-music-render.js '{"duration":147,"out":"bed.wav",
                                        "ducks":[[5.2,2.8]],"seed":7,"finale":true}'

  Needs `node-web-audio-api`. NODE_PATH must reach it; `Scripts/tour-audio`
  sets that up.
*/
const fs = require("fs");
const path = require("path");

let OfflineAudioContext;
try {
  ({ OfflineAudioContext } = require("node-web-audio-api"));
} catch (e) {
  console.error(
    "tour-music-render: node-web-audio-api is not installed.\n" +
      "  npm install node-web-audio-api   (then point NODE_PATH at its node_modules)"
  );
  process.exit(1);
}

const args = JSON.parse(process.argv[2] || "{}");
const rate = args.rate || 44100;
const duration = Number(args.duration);
if (!duration || duration <= 0) {
  console.error("tour-music-render: a positive duration is required");
  process.exit(1);
}
const finale = args.finale !== false;
// `finale` rings out past `dur`; give the render room for it or the last
// chord is chopped mid-decay.
const tail = finale ? 4.0 : 1.0;
const musicPath =
  args.musicPath ||
  path.join(__dirname, "..", "Design", "Redesign", "tour-shot-audio", "tour-music.js");

// The module is a browser IIFE that hangs itself off `window`.
global.window = { setTimeout, clearTimeout };
(0, eval)(fs.readFileSync(musicPath, "utf8"));
const TourMusic = global.window.TourMusic;
if (!TourMusic) {
  console.error(`tour-music-render: ${musicPath} did not define window.TourMusic`);
  process.exit(1);
}

const frames = Math.ceil((duration + tail) * rate);
const ctx = new OfflineAudioContext(1, frames, rate);
TourMusic.schedule(ctx, 0, duration, {
  seed: args.seed === undefined ? 7 : args.seed,
  ducks: args.ducks || [],
  finale,
});

ctx.startRendering().then((buffer) => {
  const data = buffer.getChannelData(0);
  const pcm = Buffer.alloc(data.length * 2);
  let peak = 0;
  for (let i = 0; i < data.length; i++) peak = Math.max(peak, Math.abs(data[i]));
  for (let i = 0; i < data.length; i++) {
    const v = Math.max(-1, Math.min(1, data[i]));
    pcm.writeInt16LE(Math.round(v * 32767), i * 2);
  }
  const header = Buffer.alloc(44);
  header.write("RIFF", 0);
  header.writeUInt32LE(36 + pcm.length, 4);
  header.write("WAVE", 8);
  header.write("fmt ", 12);
  header.writeUInt32LE(16, 16);
  header.writeUInt16LE(1, 20);
  header.writeUInt16LE(1, 22);
  header.writeUInt32LE(rate, 24);
  header.writeUInt32LE(rate * 2, 28);
  header.writeUInt16LE(2, 32);
  header.writeUInt16LE(16, 34);
  header.write("data", 36);
  header.writeUInt32LE(pcm.length, 40);
  fs.writeFileSync(args.out, Buffer.concat([header, pcm]));
  console.error(
    `  music        ${(frames / rate).toFixed(1)}s, peak ${peak.toFixed(3)}, ` +
      `${(args.ducks || []).length} ducks`
  );
});

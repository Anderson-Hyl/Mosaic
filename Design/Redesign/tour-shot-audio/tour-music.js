/*
  TourMusic — shared corporate-style bed for the tour concept shots.
  Deterministic (seeded) so every replay of a shot sounds identical.
  112 BPM in D major, I–V–vi–IV: soft four-on-the-floor kick, claps on 2 & 4,
  shaker eighths, eighth-note chord chugs, walking bass, glockenspiel accents,
  a bright pad underneath. Ducked under VO.

  Usage, inside the shot's playScore():
    TourMusic.schedule(ctx, t0, durationSeconds, {
      seed: 7,                    // per-shot glockenspiel line
      ducks: [[0.2, 3.6], ...],   // [start, length] windows where VO speaks
      finale: false               // true on the closing shot: end on a downbeat stab and ring out
    });
  Call TourMusic.stop() when the shot is muted or restarted.
*/
(function () {
  const BPM = 112;
  const BEAT = 60 / BPM;
  const BAR = BEAT * 4;
  const PROG = [
    { bass: 73.42,  chord: [293.66, 369.99, 440.0] },   // D:  D4 F#4 A4
    { bass: 110.0,  chord: [277.18, 329.63, 440.0] },   // A:  C#4 E4 A4
    { bass: 123.47, chord: [246.94, 293.66, 369.99] },  // Bm: B3 D4 F#4
    { bass: 98.0,   chord: [246.94, 293.66, 392.0] },   // G:  B3 D4 G4
  ];
  const GLOCK = [587.33, 659.25, 739.99, 880.0];        // D5 E5 F#5 A5
  const LEVEL = 0.26;
  const DUCK_LEVEL = 0.1;

  let master = null;
  let ctx = null;

  function mulberry32(a) {
    return function () {
      a |= 0; a = (a + 0x6D2B79F5) | 0;
      let t = Math.imul(a ^ (a >>> 15), 1 | a);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }

  function noiseBurst(t, len, filterType, freq, q, peak, decay) {
    const n = Math.floor(ctx.sampleRate * len);
    const buf = ctx.createBuffer(1, n, ctx.sampleRate);
    const data = buf.getChannelData(0);
    for (let i = 0; i < n; i++) data[i] = Math.random() * 2 - 1;
    const src = ctx.createBufferSource();
    src.buffer = buf;
    const f = ctx.createBiquadFilter();
    f.type = filterType;
    f.frequency.value = freq;
    f.Q.value = q;
    const g = ctx.createGain();
    g.gain.setValueAtTime(0.0001, t);
    g.gain.exponentialRampToValueAtTime(peak, t + 0.004);
    g.gain.exponentialRampToValueAtTime(0.0001, t + decay);
    src.connect(f).connect(g).connect(master);
    src.start(t);
    src.stop(t + len);
  }

  function kick(t) {
    const o = ctx.createOscillator();
    o.type = "sine";
    o.frequency.setValueAtTime(120, t);
    o.frequency.exponentialRampToValueAtTime(48, t + 0.09);
    const g = ctx.createGain();
    g.gain.setValueAtTime(0.0001, t);
    g.gain.exponentialRampToValueAtTime(0.42, t + 0.006);
    g.gain.exponentialRampToValueAtTime(0.0001, t + 0.13);
    o.connect(g).connect(master);
    o.start(t);
    o.stop(t + 0.15);
  }

  function clap(t) {
    noiseBurst(t, 0.09, "bandpass", 1900, 1.2, 0.13, 0.07);
    noiseBurst(t + 0.014, 0.07, "bandpass", 2100, 1.2, 0.08, 0.05);
  }

  function hat(t, accent) {
    noiseBurst(t, 0.04, "highpass", 7500, 0.8, accent ? 0.05 : 0.032, 0.03);
  }

  function bassNote(freq, t, accent) {
    const o = ctx.createOscillator();
    o.type = "triangle";
    o.frequency.value = freq;
    const o2 = ctx.createOscillator();
    o2.type = "sine";
    o2.frequency.value = freq;
    const g = ctx.createGain();
    const peak = accent ? 0.2 : 0.14;
    g.gain.setValueAtTime(0.0001, t);
    g.gain.exponentialRampToValueAtTime(peak, t + 0.015);
    g.gain.setValueAtTime(peak, t + BEAT * 0.3);
    g.gain.exponentialRampToValueAtTime(0.0001, t + BEAT * 0.48);
    o.connect(g);
    o2.connect(g);
    g.connect(master);
    o.start(t); o2.start(t);
    o.stop(t + BEAT * 0.5); o2.stop(t + BEAT * 0.5);
  }

  function chug(chord, t, vel) {
    for (const f of chord) {
      const o = ctx.createOscillator();
      o.type = "triangle";
      o.frequency.value = f;
      const g = ctx.createGain();
      g.gain.setValueAtTime(0.0001, t);
      g.gain.exponentialRampToValueAtTime(0.05 * vel, t + 0.008);
      g.gain.exponentialRampToValueAtTime(0.0001, t + 0.15);
      o.connect(g).connect(master);
      o.start(t);
      o.stop(t + 0.17);
    }
  }

  function glock(freq, t, peak) {
    const p = peak || 0.11;
    const o = ctx.createOscillator();
    o.type = "sine";
    o.frequency.value = freq;
    const g = ctx.createGain();
    g.gain.setValueAtTime(0.0001, t);
    g.gain.exponentialRampToValueAtTime(p, t + 0.008);
    g.gain.exponentialRampToValueAtTime(0.0001, t + 0.7);
    o.connect(g).connect(master);
    const o2 = ctx.createOscillator();
    o2.type = "sine";
    o2.frequency.value = freq * 3;
    const g2 = ctx.createGain();
    g2.gain.setValueAtTime(0.0001, t);
    g2.gain.exponentialRampToValueAtTime(p * 0.18, t + 0.006);
    g2.gain.exponentialRampToValueAtTime(0.0001, t + 0.22);
    o2.connect(g2).connect(master);
    o.start(t); o2.start(t);
    o.stop(t + 0.75); o2.stop(t + 0.28);
  }

  function padChord(chord, t, dur, filter) {
    for (const f of chord) {
      const o1 = ctx.createOscillator();
      const o2 = ctx.createOscillator();
      o1.type = "triangle";
      o2.type = "sine";
      o1.frequency.value = f;
      o2.frequency.value = f * 1.004;
      const g = ctx.createGain();
      g.gain.setValueAtTime(0.0001, t);
      g.gain.exponentialRampToValueAtTime(0.026, t + 0.5);
      g.gain.setValueAtTime(0.026, t + dur - 0.2);
      g.gain.exponentialRampToValueAtTime(0.0001, t + dur + 0.6);
      o1.connect(g);
      o2.connect(g);
      g.connect(filter);
      o1.start(t); o2.start(t);
      o1.stop(t + dur + 0.7); o2.stop(t + dur + 0.7);
    }
  }

  function schedule(c, t0, dur, opts) {
    stop(0.05);
    ctx = c;
    const { seed = 1, ducks = [], finale = false } = opts || {};
    const rnd = mulberry32(seed * 2654435761);

    master = ctx.createGain();
    master.gain.setValueAtTime(0.0001, t0);
    master.gain.exponentialRampToValueAtTime(LEVEL, t0 + 1.2);
    master.connect(ctx.destination);

    for (const [s, l] of ducks) {
      master.gain.setValueAtTime(LEVEL, t0 + Math.max(0, s - 0.25));
      master.gain.linearRampToValueAtTime(DUCK_LEVEL, t0 + s + 0.1);
      master.gain.setValueAtTime(DUCK_LEVEL, t0 + s + l);
      master.gain.linearRampToValueAtTime(LEVEL, t0 + s + l + 0.7);
    }
    const tail = finale ? 3.5 : 0.3;
    master.gain.setValueAtTime(LEVEL, t0 + dur - (finale ? 0.1 : 1.0));
    master.gain.exponentialRampToValueAtTime(0.0001, t0 + dur + tail);

    const filter = ctx.createBiquadFilter();
    filter.type = "lowpass";
    filter.frequency.value = 1500;
    filter.Q.value = 0.4;
    filter.connect(master);

    const g0 = t0 + 0.05;
    const beatBars = 1; // one bar of pad, then the groove enters
    const stabT = finale
      ? g0 + Math.max(1, Math.floor((t0 + dur - 1.6 - g0) / BAR)) * BAR
      : Infinity;
    const musicEnd = finale ? stabT : t0 + dur;
    const drumEnd = finale ? stabT : t0 + dur - 0.15;

    for (let b = 0; ; b++) {
      const bt = g0 + b * BAR;
      if (bt >= musicEnd) break;
      const ch = PROG[b % PROG.length];
      padChord(ch.chord, bt, BAR + 0.25, filter);
      if (b >= beatBars && bt < drumEnd) {
        for (let k = 0; k < 4; k++) kick(bt + k * BEAT);
        clap(bt + BEAT);
        clap(bt + 3 * BEAT);
        for (let e = 0; e < 8; e++) hat(bt + e * BEAT / 2, e % 2 === 1);
        for (let e = 0; e < 8; e++) {
          bassNote(e === 6 ? ch.bass * 2 : ch.bass, bt + e * BEAT / 2, e === 0 || e === 4);
        }
        for (let e = 0; e < 8; e++) chug(ch.chord, bt + e * BEAT / 2, e % 2 === 0 ? 1 : 0.72);
        if (b % 2 === 1) {
          glock(GLOCK[Math.floor(rnd() * GLOCK.length)], bt + 1.5 * BEAT);
          if (rnd() > 0.4) glock(GLOCK[Math.floor(rnd() * GLOCK.length)], bt + 2.5 * BEAT);
        }
      }
    }

    if (finale) {
      kick(stabT);
      clap(stabT);
      chug(PROG[0].chord, stabT, 1.5);
      glock(587.33, stabT, 0.13);
      glock(880.0, stabT + BEAT / 2, 0.09);
      padChord(PROG[0].chord, stabT, 3.2, filter);
    }
  }

  function stop(fade) {
    if (!master || !ctx) return;
    const f = fade == null ? 0.5 : fade;
    const now = ctx.currentTime;
    try {
      master.gain.cancelScheduledValues(now);
      master.gain.setValueAtTime(Math.max(0.0001, master.gain.value), now);
      master.gain.exponentialRampToValueAtTime(0.0001, now + Math.max(0.02, f));
    } catch (e) { /* context may be closed */ }
    const m = master;
    window.setTimeout(() => { try { m.disconnect(); } catch (e) {} }, (f + 0.1) * 1000);
    master = null;
  }

  window.TourMusic = { schedule, stop };
})();

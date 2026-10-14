// lib/motion.js — deterministic motion primitives. Pure functions of t.
// No Math.random anywhere in here; use mulberry32 with a fixed seed.

export function mulberry32(seed) {
  let a = seed >>> 0;
  return function () {
    a |= 0; a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

export const clamp = (x, a, b) => Math.min(b, Math.max(a, x));
export const lerp = (a, b, t) => a + (b - a) * t;

// Damped spring from x0 to x1, motion starting at t0, zero initial velocity.
// k = stiffness, d = damping. Closed form, so frame t renders without history.
export function spring(t, t0, x0, x1, k, d) {
  const dt = t - t0;
  if (dt <= 0) return x0;
  const zeta = d / (2 * Math.sqrt(k));
  if (zeta < 1) {
    const w = Math.sqrt(k - (d / 2) * (d / 2));
    const e = Math.exp(-(d / 2) * dt);
    const c = Math.cos(w * dt), s = Math.sin(w * dt);
    return x1 + e * ((x0 - x1) * c + (((d / 2) * (x0 - x1)) / w) * s);
  }
  // critically-damped-ish fallback for zeta >= 1
  const e = Math.exp((-d / 2) * dt);
  return x1 + (x0 - x1) * e * (1 + (d / 2) * dt);
}

// Step response 0 -> 1 of the same spring. Building block for track().
function stepResponse(dt, k, d) {
  if (dt <= 0) return 0;
  const zeta = d / (2 * Math.sqrt(k));
  if (zeta < 1) {
    const w = Math.sqrt(k - (d / 2) * (d / 2));
    const e = Math.exp(-(d / 2) * dt);
    return 1 - e * (Math.cos(w * dt) + (d / (2 * w)) * Math.sin(w * dt));
  }
  const e = Math.exp((-d / 2) * dt);
  return 1 - e * (1 + (d / 2) * dt);
}

// Multi-target value: keys = [[time, value], ...] sorted by time.
// Each target change adds one spring, so motion stays continuous and
// frame 812 renders without simulating frames 0..811.
export function track(t, keys, k, d) {
  let x = keys[0][1];
  for (let i = 1; i < keys.length; i++) {
    const dt = t - keys[i][0];
    if (dt <= 0) break;
    x += (keys[i][1] - keys[i - 1][1]) * stepResponse(dt, k, d);
  }
  return x;
}

// Spring presets: [stiffness, damping]
export const SNAP = [200, 24]; // buttons, toggles, leading edges
export const DEFAULT = [90, 16]; // cards, containers, camera
export const HEAVY = [45, 13]; // big type, 3D objects, logo lockups
export const PLAYFUL = [120, 9]; // mascots, stickers (visible overshoot)

// Alpha envelope for text entering/exiting around a morph: fades in after
// the morph starts, out before the next one. tEnter/tExit in seconds.
export function swapAlpha(t, tEnter, tExit, dur = 0.25) {
  return clamp((t - tEnter) / dur, 0, 1) * clamp((tExit - t) / dur, 0, 1);
}

// Seamless loop helper: maps t in [0, dur) for looping timelines.
export function loopT(t, dur) {
  return ((t % dur) + dur) % dur;
}

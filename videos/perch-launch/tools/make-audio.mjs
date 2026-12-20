#!/usr/bin/env node
// Synthesises the film's original soundtrack and sound effects: no samples, nothing licensed.
//   node tools/make-audio.mjs            → assets/audio/music.wav, assets/audio/sfx.wav   (60 s)
// 120 BPM, D minor resolving to F major; scene changes sit on the half-second grid.
import { writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const OUT = join(dirname(fileURLToPath(import.meta.url)), "..", "assets", "audio");
const SR = 48000, DUR = 60, N = SR * DUR;
const hz = (midi) => 440 * 2 ** ((midi - 69) / 12);
const buf = () => [new Float32Array(N), new Float32Array(N)];
let seed = 20261220;
const rnd = () => ((seed = (seed * 1664525 + 1013904223) >>> 0) / 4294967296) * 2 - 1; // seeded: same file every run

function add(out, t0, len, fn, pan = 0) {
  const a = Math.max(0, Math.floor(t0 * SR)), b = Math.min(N, Math.floor((t0 + len) * SR));
  const l = Math.cos((pan + 1) * Math.PI / 4), r = Math.sin((pan + 1) * Math.PI / 4);
  for (let i = a; i < b; i++) { const v = fn((i - a) / SR); out[0][i] += v * l; out[1][i] += v * r; }
}
const env = (t, a, d, len) => Math.min(1, t / a) * Math.min(1, Math.max(0, (len - t) / d));
const lowpass = (out, cutoff) => { // one-pole, in place
  const k = 1 - Math.exp(-2 * Math.PI * cutoff / SR);
  for (const ch of out) { let y = 0; for (let i = 0; i < N; i++) { y += k * (ch[i] - y); ch[i] = y; } }
};
const mix = (dst, src, gain) => { for (let c = 0; c < 2; c++) for (let i = 0; i < N; i++) dst[c][i] += src[c][i] * gain; };

// ───────── instruments
const pad = (out, t0, len, notes, gain) => notes.forEach((m, n) => {
  const f = hz(m);
  add(out, t0, len, (t) => {
    const e = env(t, 1.6, 2.2, len);
    return gain * e * (Math.sin(2 * Math.PI * f * t) + 0.5 * Math.sin(2 * Math.PI * f * 1.004 * t + n) + 0.22 * Math.sin(4 * Math.PI * f * t)) / notes.length;
  }, (n / (notes.length - 1 || 1)) * 0.8 - 0.4);
});
const pluck = (out, t0, m, gain, pan) => { const f = hz(m); add(out, t0, 0.9, (t) => gain * Math.exp(-t * 7) * (Math.sin(2 * Math.PI * f * t) + 0.35 * Math.sin(4 * Math.PI * f * t) * Math.exp(-t * 14)), pan); };
const sub = (out, t0, m, len, gain) => { const f = hz(m); add(out, t0, len, (t) => gain * env(t, 0.02, 0.25, len) * Math.sin(2 * Math.PI * f * t)); };
const thump = (out, t0, gain) => add(out, t0, 0.35, (t) => gain * Math.exp(-t * 16) * Math.sin(2 * Math.PI * (44 + 70 * Math.exp(-t * 34)) * t));
const tick = (out, t0, gain, pan) => add(out, t0, 0.05, (t) => gain * Math.exp(-t * 180) * rnd(), pan);

// ───────── music
const music = buf(), plucks = buf(), air = buf();
const Dm9 = [50, 57, 60, 64, 65], Bb = [46, 53, 58, 62, 65], F = [53, 57, 60, 64, 69], C = [48, 55, 60, 64, 67];
// 1. tension: a low drone and thin air
sub(music, 0, 26, 11, 0.16); // D1
pad(music, 0, 6.5, [38, 50, 57], 0.10);
add(air, 0, 11, (t) => 0.05 * env(t, 3, 2, 11) * rnd());
// rising swell into the reveal (the notch opens at 8.4 s)
add(music, 5, 3.4, (t) => 0.10 * (t / 3.4) ** 2 * Math.sin(2 * Math.PI * (hz(50) + 6 * t) * t * 0.5 + Math.sin(t * 9)));
// 2. reveal: chord bloom
pad(music, 8.4, 4.2, [50, 57, 62, 65, 69, 76], 0.30);
// 3. focused middle: chords every two bars, eighth-note plucks, soft pulse
const prog = [Dm9, Bb, F, C];
for (let bar = 0; bar < 20; bar++) { // bars of 2 s from 11 s to 51 s
  const t0 = 11 + bar * 2, chord = prog[Math.floor(bar / 2) % 4], lift = bar >= 16 ? 1.25 : 1;
  if (bar % 2 === 0) pad(music, t0, 4.6, chord, 0.20 * lift);
  sub(music, t0, chord[0] - 12, 1.9, 0.20);
  for (let step = 0; step < 8; step++) {
    const t = t0 + step * 0.25, order = [0, 2, 4, 3, 1, 3, 4, 2][step];
    if (bar >= 1) pluck(plucks, t, chord[order] + 12, (step % 2 ? 0.055 : 0.085) * lift, step % 2 ? 0.35 : -0.35);
    if (bar >= 4 && step % 2 === 1) tick(plucks, t, 0.035 * lift, 0.2);
  }
  if (bar >= 2) { thump(music, t0, 0.34); thump(music, t0 + 1, 0.26); }
}
// 4. warm conclusion: F major opening out, then D major light
pad(music, 51, 5.2, [41, 53, 57, 60, 64, 69], 0.30);
pad(music, 55.2, 4.8, [38, 50, 57, 62, 66, 69], 0.30);
sub(music, 51, 29, 4, 0.16); sub(music, 55.2, 26, 4.2, 0.16);
[65, 69, 72, 76].forEach((m, n) => pluck(plucks, 53.75 + n * 0.25, m + 12, 0.07, n % 2 ? 0.3 : -0.3));
[62, 66, 69, 74].forEach((m, n) => pluck(plucks, 57.0 + n * 0.25, m + 12, 0.06, n % 2 ? 0.3 : -0.3));
lowpass(plucks, 3200); lowpass(air, 1800); lowpass(music, 5200);
mix(music, plucks, 1); mix(music, air, 1);
for (const ch of music) for (let i = 0; i < N; i++) { // master fades
  const t = i / SR; ch[i] *= Math.min(1, t / 1.5) * Math.min(1, Math.max(0, (59.7 - t) / 1.6));
}

// ───────── sound effects (film time, seconds)
const sfx = buf();
const blip = (t0, f, gain = 0.12, pan = 0) => add(sfx, t0, 0.16, (t) => gain * Math.exp(-t * 42) * Math.sin(2 * Math.PI * f * t), pan);
const clickS = (t0, pan = 0) => { tick(sfx, t0, 0.22, pan); blip(t0, 1500, 0.05, pan); };
const whoosh = (t0, len, gain, up = true) => { let y = 0; add(sfx, t0, len, (t) => { const x = t / len, k = 0.02 + 0.2 * (up ? x : 1 - x); y += k * (rnd() - y); return gain * Math.sin(Math.PI * x) ** 2 * y * 3; }); };
const open = (t0) => { whoosh(t0 - 0.05, 0.42, 0.20, true); add(sfx, t0, 0.3, (t) => 0.2 * Math.exp(-t * 18) * Math.sin(2 * Math.PI * (70 + 60 * Math.exp(-t * 20)) * t)); };
const shut = (t0) => whoosh(t0, 0.3, 0.14, false);
const chime = (t0, notes, gain = 0.10) => notes.forEach((m, n) => add(sfx, t0 + n * 0.09, 1.1, (t) => gain * Math.exp(-t * 5) * (Math.sin(2 * Math.PI * hz(m) * t) + 0.3 * Math.sin(2 * Math.PI * hz(m) * 2.01 * t) * Math.exp(-t * 9)), n ? 0.25 : -0.25));
const impact = (t0) => { add(sfx, t0, 2.4, (t) => 0.62 * Math.exp(-t * 2.4) * Math.sin(2 * Math.PI * (38 + 34 * Math.exp(-t * 9)) * t)); whoosh(t0 - 0.5, 0.55, 0.16, true); };

// scene 1: one restrained hit per line
[1.2, 2.2, 3.2].forEach((t, n) => { add(sfx, t, 0.5, (x) => 0.26 * Math.exp(-x * 9) * Math.sin(2 * Math.PI * (58 - n * 4) * x)); clickS(t, -0.2 + n * 0.2); });
clickS(4.0);
// scene 2: the notch wakes, then opens
blip(6.85, 880, 0.07); blip(6.97, 1320, 0.05);
impact(8.42); open(8.42);
// scene 3: open, send, retract
open(11.45); clickS(14.42); shut(16.83);
// scene 4: outside session noticed, dock, continue here
blip(20.4, 880, 0.06); whoosh(22.1, 0.35, 0.12); clickS(23.3); clickS(25.3); chime(25.38, [69, 76], 0.07); open(25.42);
// scene 5: dock, model, folders, switch
whoosh(28.15, 0.35, 0.12); clickS(30.0, 0.3); clickS(33.3, 0.3); clickS(35.9, 0.3); open(35.95);
// scene 6: approval asked, then allowed
blip(38.72, 660, 0.09); blip(38.84, 660, 0.06);
clickS(41.32); chime(41.36, [74, 81], 0.11);
// scene 7: drop, switch, done
tick(sfx, 44.42, 0.2, 0); blip(44.42, 520, 0.08); clickS(46.6, 0.3); blip(46.62, 990, 0.05, 0.3); shut(49.05); chime(49.7, [77, 81, 84], 0.10);
// scene 8: the mark
whoosh(52.3, 1.1, 0.12, false); add(sfx, 53.45, 2.6, (t) => 0.42 * Math.exp(-t * 2.2) * Math.sin(2 * Math.PI * (41 + 20 * Math.exp(-t * 8)) * t)); chime(53.75, [65, 72, 77], 0.07);
clickS(57.35); chime(57.9, [74, 78], 0.05);
lowpass(sfx, 7000);

// ───────── write 16-bit stereo WAV
function wav(name, data, gain) {
  let peak = 0; for (const ch of data) for (let i = 0; i < N; i++) peak = Math.max(peak, Math.abs(ch[i]));
  const g = Math.min(gain, 0.89 / peak), bytes = Buffer.alloc(44 + N * 4);
  bytes.write("RIFF", 0); bytes.writeUInt32LE(36 + N * 4, 4); bytes.write("WAVEfmt ", 8); bytes.writeUInt32LE(16, 16);
  bytes.writeUInt16LE(1, 20); bytes.writeUInt16LE(2, 22); bytes.writeUInt32LE(SR, 24); bytes.writeUInt32LE(SR * 4, 28);
  bytes.writeUInt16LE(4, 32); bytes.writeUInt16LE(16, 34); bytes.write("data", 36); bytes.writeUInt32LE(N * 4, 40);
  for (let i = 0; i < N; i++) for (let c = 0; c < 2; c++) bytes.writeInt16LE(Math.round(Math.max(-1, Math.min(1, data[c][i] * g)) * 32767), 44 + i * 4 + c * 2);
  writeFileSync(join(OUT, name), bytes);
  console.log(name, "peak", peak.toFixed(3), "gain", g.toFixed(2));
}
wav("music.wav", music, 1.6);
wav("sfx.wav", sfx, 1.0);

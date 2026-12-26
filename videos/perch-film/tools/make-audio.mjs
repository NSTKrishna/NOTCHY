// Writes the film's sound: music.wav, sfx.wav and voice.wav, each 58.5 s, 48 kHz stereo.
// Everything but the spoken lines is synthesised here. Times are the cues in film/film.js.
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
const SR = 48000, LEN = 58.5 * SR, TAU = Math.PI * 2;
let seed = 7; const rnd = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 2147483648 - 1; };
const bus = () => ({ l: new Float32Array(LEN), r: new Float32Array(LEN), wl: new Float32Array(LEN) });
const music = bus(), sfx = bus(), voice = bus();
const hz = (m) => 440 * 2 ** ((m - 69) / 12), clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));

// put a mono sound on a bus: pan -1..1, wet = how much goes to the room
const put = (b, at, s, { g = 1, pan = 0, wet = 0.12 } = {}) => {
  const o = Math.round(at * SR), a = Math.cos((pan + 1) * Math.PI / 4) * g * 1.2, c = Math.sin((pan + 1) * Math.PI / 4) * g * 1.2;
  for (let i = 0; i < s.length; i++) { const k = o + i; if (k < 0 || k >= LEN) continue; b.l[k] += s[i] * a; b.r[k] += s[i] * c; b.wl[k] += s[i] * g * wet; }
};
const make = (d, f) => { const n = Math.round(d * SR), s = new Float32Array(n); for (let i = 0; i < n; i++) s[i] = f(i / SR, i / n, i); return s; };
// state-variable filter; f may change with time
const filt = (s, type, f, q = 0.8) => {
  let lo = 0, bp = 0; const o = new Float32Array(s.length), F = typeof f === "function" ? f : () => f;
  for (let i = 0; i < s.length; i++) { const w = 2 * Math.sin(Math.PI * Math.min(F(i / SR, i / s.length), 9000) / SR / 2); for (let k = 0; k < 2; k++) { lo += w * bp; const hi = s[i] - lo - bp / q; bp += w * hi; if (k) o[i] = type === "lp" ? lo : type === "bp" ? bp / q : hi; } }
  return o;
};
const noise = (d, env) => make(d, (t, u) => rnd() * env(t, u));
const dec = (k) => (t) => Math.exp(-t * k) * Math.min(1, t * 900);
const mix = (...ss) => { const o = new Float32Array(Math.max(...ss.map((s) => s.length))); for (const s of ss) for (let i = 0; i < s.length; i++) o[i] += s[i]; return o; };
const gain = (s, g) => s.map((v) => v * g);
const later = (s, d) => { const o = new Float32Array(s.length + Math.round(d * SR)); o.set(s, Math.round(d * SR)); return o; };

// ───────── instruments
const bass = (m, d = 0.5, slide = 0) => { // a plucked gut string and a wooden body
  const N = Math.round(SR / hz(m)), line = new Float32Array(N); let p = 0; for (let i = 0; i < N; i++) { p += (rnd() - p) * 0.16; line[i] = p * 2.6; }
  let k = 0, y = 0; const f = hz(m);
  const str = make(d + 0.25, (t) => { const v = line[k], nx = line[(k + 1) % N]; line[k] = (v * 0.5 + nx * 0.5) * 0.9965; k = (k + 1) % N; y += (v - y) * 0.25; return y * (t > d ? Math.exp(-(t - d) * 26) : 1); });
  const body = make(d + 0.25, (t) => (Math.sin(TAU * f * t + slide * Math.exp(-t * 30)) * 0.62 + Math.sin(TAU * f * 2 * t) * 0.2 * Math.exp(-t * 5)) * Math.exp(-t * 2.6) * Math.min(1, t * 180) * (t > d ? Math.exp(-(t - d) * 26) : 1));
  const click = filt(noise(0.03, dec(170)), "bp", 1500, 1.4);
  return mix(gain(str, 0.7), gain(body, 0.75), gain(click, 0.2));
};
const vibe = (m, d = 1.6, v = 1) => { const f = hz(m); return make(d, (t, u) => (Math.sin(TAU * f * t) * Math.exp(-t * 1.9) + Math.sin(TAU * f * 4 * t) * 0.22 * Math.exp(-t * 7) + Math.sin(TAU * f * 10 * t) * 0.05 * Math.exp(-t * 28)) * (0.82 + 0.18 * Math.sin(TAU * 5.4 * t)) * Math.min(1, t * 500) * (1 - u ** 4) * v * 0.42); };
const horn = (ms, d = 0.34, v = 1) => { // a muted brass section, close and dry
  const s = ms.map((m, j) => { const f = hz(m) * (1 + (j - 1) * 0.0012); return make(d + 0.12, (t) => { const e = Math.min(1, t / 0.018) * (t > d ? Math.exp(-(t - d) * 40) : 0.72 + 0.28 * Math.exp(-t * 9)), fall = 1 - 0.028 * Math.exp(-t * 60); let y = 0; for (let h = 1; h < 15; h++) y += Math.sin(TAU * f * fall * h * t + h * j) / h * Math.exp(-h * (0.32 - 0.17 * e)); return y * e; }); });
  return gain(filt(mix(...s), "lp", 4200, 0.8), 0.26 * v);
};
const snap = () => mix(gain(filt(noise(0.16, (t) => Math.exp(-t * 60) + 0.5 * Math.exp(-Math.abs(t - 0.011) * 900)), "bp", 2300, 2.2), 1.5), gain(filt(noise(0.05, dec(120)), "hp", 3500), 0.25));
const ride = (v = 1) => gain(filt(noise(0.34, (t) => Math.exp(-t * 13) * 0.5 + Math.exp(-t * 90)), "hp", 6200, 0.9), 0.3 * v);
const brush = (v = 1, d = 0.2) => gain(filt(noise(d, (t, u) => Math.sin(Math.PI * u) ** 0.6 * (1 - u)), "bp", (t, u) => 2600 + 1500 * u, 0.7), 0.42 * v);
const kick = (v = 1) => make(0.3, (t) => Math.sin(TAU * (52 * t + 1.7 * (1 - Math.exp(-t * 42)))) * Math.exp(-t * 13) * Math.min(1, t * 900) * v);
const timp = (m, v = 1, d = 1.6) => make(d, (t) => (Math.sin(TAU * hz(m) * t + 1.4 * (1 - Math.exp(-t * 30))) + 0.4 * Math.sin(TAU * hz(m) * 1.5 * t) * Math.exp(-t * 4)) * Math.exp(-t * 3) * Math.min(1, t * 600) * v * 0.7);

// ───────── effects
const thud = (v = 1, f = 62) => mix(make(0.32, (t) => Math.sin(TAU * (f * t + 1.5 * (1 - Math.exp(-t * 50)))) * Math.exp(-t * 15) * v), gain(filt(noise(0.12, dec(48)), "lp", 1300), 0.7 * v), gain(filt(noise(0.02, dec(300)), "hp", 2500), 0.3 * v));
const tick = (f = 2100, v = 1) => mix(make(0.05, (t) => Math.sin(TAU * f * t) * Math.exp(-t * 130) * v * 0.5), gain(filt(noise(0.02, dec(300)), "hp", 3000), 0.4 * v));
const whoosh = (d, a, b, v = 1, peak = 0.7) => gain(filt(noise(d, (t, u) => (u < peak ? (u / peak) ** 2 : ((1 - u) / (1 - peak)) ** 1.3)), "bp", (t, u) => a * (b / a) ** u, 1.1), 1.0 * v);
const rip = (d, v = 1) => { // paper: thousands of small snaps, crowding together in the middle
  let hold = 0; const crack = make(d, (t, u) => { const dens = Math.sin(Math.PI * clamp(u * 1.04)) ** 0.8; if (Math.abs(rnd()) < 0.016 * dens + 0.0015) hold = rnd() * (0.5 + 0.5 * Math.abs(rnd())); hold *= 0.86; return hold + rnd() * 0.1 * dens; });
  return gain(filt(filt(crack, "hp", 900), "lp", (t, u) => 4200 + 3400 * u, 0.8), 1.9 * v);
};
const flutter = (d, v = 1, rate = 15) => gain(filt(noise(d, (t, u) => Math.max(0, Math.sin(TAU * rate * t)) ** 2 * (0.35 + 0.65 * u) * (1 - u ** 8)), "bp", 760, 0.8), 1.5 * v);
const chirp = (f, d = 0.09, up = 1.25, v = 1) => make(d, (t, u) => Math.sin(TAU * f * (t + (up - 1) * t * u * 0.5) + 2.2 * Math.sin(TAU * 38 * t)) * Math.sin(Math.PI * u) ** 0.8 * v * 0.3);
const song = (f, v = 1) => mix(chirp(f, 0.07, 1.4, v), later(chirp(f * 1.18, 0.06, 0.8, v), 0.1), later(chirp(f * 1.06, 0.13, 1.5, v), 0.19));
const twang = (m, v = 1, d = 0.9) => make(d, (t) => { const f = hz(m) * (1 + 0.05 * Math.exp(-t * 14)); let y = 0; for (let h = 1; h < 8; h++) y += Math.sin(TAU * f * h * (1 + 0.0009 * h * h) * t) / h * Math.exp(-t * (3 + h * 1.6)); return y * (1 + 0.5 * Math.sin(TAU * 11 * t) * Math.exp(-t * 3)) * Math.min(1, t * 900) * v * 0.3; });
const pop = (v = 1) => mix(make(0.12, (t) => Math.sin(TAU * (330 * t + 2.6 * (1 - Math.exp(-t * 60)) + 2200 * t * t)) * Math.exp(-t * 34) * v), gain(filt(noise(0.03, dec(220)), "bp", 1400, 1), 0.6 * v));
const clink = (v = 1) => make(0.5, (t) => [[2130, 15], [3470, 19], [5210, 26], [6890, 34]].reduce((y, [f, k], i) => y + Math.sin(TAU * f * t) * Math.exp(-t * k) / (i + 1.3), 0) * v * 0.34 * Math.min(1, t * 2000));
const bell = (d, v = 1) => { // two gongs and a clapper, twenty strokes a second
  const n = Math.round((d + 1.1) * SR), o = new Float32Array(n);
  for (let k = 0; k * 0.05 < d; k++) { const hi = k % 2, f0 = hi ? 1480 : 1245, at = Math.round((k * 0.05 + rnd() * 0.0012) * SR), g = 0.8 + 0.2 * Math.abs(rnd());
    for (let i = 0; i < SR * 0.9 && at + i < n; i++) { const t = i / SR; o[at + i] += ((Math.sin(TAU * f0 * t) * 0.7 + Math.sin(TAU * f0 * 2.76 * t) * 0.42 * Math.exp(-t * 6) + Math.sin(TAU * f0 * 5.4 * t) * 0.22 * Math.exp(-t * 16)) * Math.exp(-t * 7.5) + rnd() * 0.5 * Math.exp(-t * 500)) * g; } }
  return gain(o, 0.17 * v);
};
const dial = (d, a, b, v = 1) => { let ph = 0, last = 0; const o = make(d, (t, u) => { ph += (a + (b - a) * u) / SR; const c = Math.floor(ph) !== last; last = Math.floor(ph); return c ? 1 : 0; }); const s = new Float32Array(o.length); let e = 0; for (let i = 0; i < o.length; i++) { if (o[i]) e = 1; e *= 0.9965; s[i] = rnd() * e; } return mix(gain(filt(s, "bp", 2600, 1.6), 1.2 * v), gain(filt(noise(d, () => 0.16), "bp", 900, 1), v)); };
const stampS = (v = 1) => mix(thud(1.2 * v, 74), gain(filt(noise(0.1, dec(70)), "bp", 900, 1), 1.2 * v), later(tick(700, 0.5 * v), 0.09));
const snore = () => gain(filt(make(0.95, (t, u) => (((t * (52 + 8 * u)) % 1) * 2 - 1) * Math.sin(Math.PI * u) ** 1.4 * (0.6 + 0.4 * Math.sin(TAU * 23 * t))), "bp", (t, u) => 340 + 260 * Math.sin(Math.PI * u), 2), 0.8);

// ═════════ the band
const M = (at, s, o) => put(music, at, s, { wet: 0.14, ...o }), S = (at, s, o) => put(sfx, at, s, { wet: 0.12, ...o });
const D = 38; // D2
const walk = (from, notes, g = 0.8) => notes.forEach((n, i) => { if (n !== null) M(from + i * 0.5, bass(n, 0.44, i % 4 ? 0 : 0.6), { g, wet: 0.05 }); });
const swing = (from, to, { snaps = true, rides = true, g = 1 } = {}) => { for (let b = 0, t = from; t < to - 0.01; b++, t = from + b * 0.5) { if (rides) { M(t, ride(b % 2 ? 0.95 : 0.7), { g: 0.6 * g, pan: 0.3 }); if (b % 2) M(t + 0.333, ride(0.55), { g: 0.6 * g, pan: 0.3 }); } M(t + 0.02, brush(b % 2 ? 1 : 0.6), { g: 0.6 * g, pan: -0.25 }); if (snaps && b % 2) M(t, snap(), { g: 0.62 * g, pan: -0.12, wet: 0.3 }); } };
const chord = (at, ms, v = 1, d = 1.6) => ms.forEach((m, i) => M(at + i * 0.012, vibe(m, d, v), { g: 0.5, pan: -0.35 + i * 0.22, wet: 0.35 }));

// 1: bass and fingers from the first frame, building to EVERYWHERE
[[0, D], [0.75, D], [1, D + 3], [1.5, D + 5], [2, D + 7], [2.333, D + 6], [2.5, D + 5], [2.833, D + 3]].forEach(([t, n], i) => M(t, bass(n, i % 3 === 1 ? 0.18 : 0.4, 0.5), { g: 0.85, wet: 0.08 }));
chord(0, [62, 65, 69], 0.7, 2.4); swing(0, 3, { g: 0.7 }); for (let i = 0; i < 14; i++) M(3 + i * 0.0625, ride(0.2 + i * 0.05), { g: 0.6, pan: 0.3 });
M(3.0, kick(1)); M(3.0, horn([62, 65, 69], 0.2), { g: 0.7 }); M(3.86, horn([62, 68, 71], 0.5, 1.1), { g: 0.85 }); M(3.86, kick(1)); M(3.3, bass(D, 0.4), { g: 0.9 }); M(4.25, bass(D + 6, 0.4), { g: 0.8 });
// 2: walking, looking left and right
walk(5, [D, D + 3, D + 5, D + 6, D + 7, D + 5], 0.75); swing(5, 7.9, { g: 0.9 }); chord(5.25, [65, 69, 72], 0.7, 0.8); chord(6.0, [67, 70, 74], 0.7, 0.8); chord(6.75, [68, 71, 74], 0.8, 1);
[8, 8.5, 9].forEach((t, i) => M(t, vibe([77, 74, 69][i], 2.2, 0.8), { g: 0.42, pan: [0.3, -0.2, 0.1][i], wet: 0.6 })); M(8, bass(D, 1.5), { g: 0.8 });
// 3: every bar of the graph is a note, high when the wait was long
const DATA = new Function(readFileSync(new URL("../film/data.js", import.meta.url), "utf8").replace(/^\s*(const|var|let|window\.)\s*DATA/m, "var DATA") + ";return DATA")();
const W = DATA.waits, top = [...W].sort((a, b) => b - a)[4], when = (i) => 10.25 + 2.1 * (1 - (1 - i / W.length) ** 0.52), scale = [50, 53, 55, 57, 60, 62, 65, 67, 69, 72, 74, 77, 79, 81, 84];
W.forEach((v, i) => { const big = v >= top, k = clamp(Math.sqrt(v / Math.max(...W))), m = scale[Math.round(k * 14)]; M(when(i), vibe(m, big ? 1.2 : 0.3, big ? 1.2 : 0.55), { g: big ? 0.46 : 0.27, pan: -0.8 + 1.6 * i / W.length, wet: 0.2 }); if (big) S(when(i), thud(0.5, 80), { pan: -0.6 + 1.2 * i / W.length }); });
M(9.44, timp(38, 1.1)); M(9.95, timp(38, 0.8)); [10.5, 11, 11.5, 12, 12.5].forEach((t, i) => M(t, bass(D + (i > 2 ? 1 : 0), 0.4), { g: 0.8, wet: 0.05 })); [10.5, 11.5, 12.5].forEach((t) => M(t, kick(0.7)));
for (let i = 0; i < 16; i++) M(12.5 + i * 0.0625, ride(0.2 + i * 0.05), { g: 0.5, pan: 0.3 });
// 4: the notch arrives and it is day, in F; each bird is a note of the chord
M(13.86, kick(1.1)); M(14.2, horn([65, 69, 72, 76], 0.5, 1.1), { g: 0.8 }); M(14.2, timp(41, 1.2)); walk(14.5, [41, 45, 48, 50, 53, 50, 48, 45, 41, 43], 0.8); swing(14.5, 19.3);
[[14.75, 69], [15.5, 72]].forEach(([t, m], i) => M(t, vibe(m, 1.8, 1.1), { g: 0.6, pan: i - 0.5, wet: 0.4 })); chord(16.25, [65, 69, 72], 0.6, 1); M(17, horn([65, 69, 72, 77], 0.5, 1.1), { g: 0.8 }); M(17, kick(1)); M(18.5, horn([65, 69, 72], 0.14), { g: 0.5 }); M(18.75, horn([67, 70, 74], 0.14), { g: 0.5 });
// 5: one stab a word, then it plays by itself
for (let i = 0; i < 8; i++) M(19.5 + i * 0.0625, ride(0.3 + i * 0.08), { g: 0.5, pan: 0.3 });
[[20, [65, 69, 72]], [21.5, [67, 70, 74]]].forEach(([t, c]) => { M(t, horn(c, 0.3, 1.1), { g: 0.8 }); M(t, kick(1.1)); M(t, timp(41, 0.8)); }); walk(20, [41, 45, 48, 43, 46, 50, 53, 50, 48, 45, 43, 41, 40], 0.75); swing(20.5, 26.3, { g: 0.85 });
[[24.3, 77], [24.75, 74], [25.25, 72], [25.8, 77]].forEach(([t, m]) => M(t, vibe(m, 0.8, 0.8), { g: 0.35, wet: 0.4, pan: 0.2 }));
M(26.75, horn([65, 69, 72], 0.16), { g: 0.75 }); M(27.2, horn([65, 69, 75, 77], 0.6, 1.1), { g: 0.85 }); M(26.75, kick(0.9)); M(27.2, kick(1)); walk(27.5, [41, 45, 48, 50, 48, 45], 0.8); swing(27.5, 30.3); chord(29.15, [69, 72, 77], 0.9);
// 6: the same tune, a tone up
walk(30.5, [43, 47, 50, 52, 55, 52, 50, 47, 43, 45, 47, 50, 43], 0.8); swing(30.5, 36.8, { g: 0.95 }); M(31, horn([67, 71, 74], 0.18), { g: 0.7 }); M(31.25, horn([67, 71, 74], 0.14), { g: 0.6 }); M(32, horn([67, 71, 76, 79], 0.5, 1.1), { g: 0.8 }); M(32, kick(1));
chord(33.5, [71, 74, 78], 0.7, 1); [0, 1, 2, 3, 4].forEach((i) => M(34.75 + i * 0.13, vibe([67, 71, 74, 78, 79][i], 1, 0.8), { g: 0.42, pan: -0.5 + i * 0.14, wet: 0.4 })); M(35.5, horn([67, 71, 74, 79], 0.6, 1.1), { g: 0.85 }); M(35.5, kick(1.1)); M(35.5, timp(43, 1));
// 7: it holds its breath until you say so
walk(37, [D, null, D, null, D + 1], 0.85); [37, 37.5, 38, 38.5].forEach((t) => { M(t, brush(0.7), { g: 0.6, pan: -0.25 }); M(t + 0.333, ride(0.4), { g: 0.5, pan: 0.3 }); }); chord(37.95, [68, 71, 74], 0.9, 1.4);
M(39.25, horn([62, 65, 69], 0.4), { g: 0.6 }); M(39.25, kick(0.9)); walk(39.5, [D + 3, D + 5], 0.8); swing(39.5, 40.5, { snaps: false }); M(41.05, horn([62, 66, 69, 74], 0.6, 1.2), { g: 0.95 }); M(41.05, timp(38, 1.3)); M(41.05, kick(1.1)); walk(41.5, [D, D + 4], 0.8); swing(41.5, 42.5);
// 8: one ring, one stab a word; then bass and brushes under the talking
M(43, timp(38, 1.1)); M(43, horn([62, 68, 71], 0.2), { g: 0.7 }); [44.05, 44.25, 44.5].forEach((t, i) => { M(t, horn([[62, 65, 69], [62, 65, 69], [64, 67, 72]][i], [0.12, 0.12, 0.4][i]), { g: 0.7 }); M(t, kick(0.8)); });
walk(46, [D, null, D + 3, D + 5, D + 7, null, D + 5, D + 3, D, null, D + 3, D + 5], 0.7); swing(46, 52.3, { rides: false, g: 0.8 }); [[47.45, 69], [49.3, 72], [51.4, 74]].forEach(([t, m]) => M(t, vibe(m, 1, 0.8), { g: 0.4, wet: 0.4 }));
// 9: home, in F
[[53.9, 65], [54.15, 69], [54.4, 72]].forEach(([t, m], i) => M(t, vibe(m, 1.8), { g: 0.5, pan: [-0.6, 0.3, 0.6][i], wet: 0.4 }));
walk(53.5, [null, null, 41, 45, 48, 50, 53, 48], 0.85); swing(54.5, 57, { g: 0.9 }); M(54.5, horn([60, 65, 69], 0.16), { g: 0.35 }); M(55.04, horn([65, 69, 72, 76], 0.4, 1.1), { g: 0.85 }); M(55.04, kick(1));
chord(57.04, [65, 69, 72, 76, 79], 1, 1.4); M(57.04, bass(41, 1.2), { g: 1 }); M(57.04, kick(0.7)); M(57.04, snap(), { g: 0.6, wet: 0.5 });

// ═════════ what you see, heard
const paper = (t, v = 1, pan = 0) => S(t, mix(thud(0.6 * v, 84), gain(brush(1, 0.12), 1.4 * v)), { pan }), bird = (t, pan, m, f, v = 1) => { S(t - 0.45, flutter(0.42, 0.45 * v), { pan }); S(t, twang(m, 0.45 * v, 0.6), { pan }); if (f) S(t + 0.35, song(f, 0.3 * v), { pan, wet: 0.35 }); };
paper(0.18, 1.3); [[0.26, 3300], [1.36, 3000], [2.36, 4100]].forEach(([t, f], i) => { S(t - 0.26, flutter(0.26, 0.5), { pan: 0.1 }); S(t, thud(0.45, 100)); S(t + 0.02, tick(1500, 0.5)); }); [0.36, 1.42, 2.34].forEach((t) => S(t + 0.02, pop(0.35)));
[0.95, 1.95].forEach((t, i) => { S(t, whoosh(0.34, 700, 4600, 1, 0.55), { pan: i ? -0.2 : 0.3 }); paper(t + 0.27, 0.9); }); S(2.98, whoosh(0.7, 3400, 300, 0.8, 0.25)); for (let i = 0; i < 14; i++) paper(3.0 + 1.0 * (i / 14) ** 0.8 + 0.16, 0.42, -0.8 + 1.6 * Math.abs(rnd()));
S(3.3, whoosh(0.26, 900, 3000, 0.5), { pan: -0.4 }); for (let i = 0; i < 11; i++) S(4.02 + i * 0.045, mix(thud(0.36, 96), tick(1300 + i * 60, 0.5)), { pan: -0.6 + i * 0.12 });
S(4.75, rip(0.5), { pan: 0.1 }); S(5.04, whoosh(0.3, 300, 1500, 0.6)); S(5.4, thud(0.6, 50)); S(5.25, thud(0.5), { pan: -0.4 }); S(6.0, thud(0.5), { pan: 0.4 }); [5.92, 6.68, 7.0, 7.3, 7.5, 7.7].forEach((t, i) => S(t, whoosh(0.17, 900, 2600, 0.5), { pan: i % 2 ? 0.4 : -0.4 }));
S(7.98, pop(1.1)); S(8.0, whoosh(0.5, 900, 3800, 0.6, 0.2)); S(8.05, whoosh(0.5, 1800, 160, 0.7, 0.2)); S(8.68, whoosh(0.76, 180, 5200, 1.2, 0.93)); S(9.44, thud(1.4, 46), { wet: 0.4 }); S(9.8, thud(0.7, 72), { pan: -0.6 }); S(9.95, thud(0.6, 88), { pan: 0.3 });
S(13.0, whoosh(0.42, 240, 3600, 1.1, 0.85), { pan: 0.4 }); S(13.4, whoosh(0.5, 3000, 260, 0.8, 0.4)); S(13.36, thud(1.1, 58), { pan: 0.3 }); S(13.86, whoosh(0.34, 300, 2600, 0.8, 0.8)); S(14.16, mix(thud(1.4, 66), clink(0.3)), { wet: 0.3 }); S(14.25, twang(38, 0.9), { pan: -0.5, wet: 0.3 }); S(14.27, twang(45, 0.8), { pan: 0.5, wet: 0.3 });
bird(14.75, -0.55, 50, 0, 0.5); bird(15.5, 0.55, 53, 0, 0.5); S(17.0, thud(1, 60)); [17.95, 18.6].forEach((t, i) => S(t, song([3300, 3900][i], 0.35), { pan: i ? 0.55 : -0.55, wet: 0.35 })); S(19.3, flutter(0.4, 0.5), { pan: 0 });
S(19.42, rip(0.5, 0.9)); S(19.78, whoosh(0.36, 700, 2400, 0.4), { pan: 0.4 }); S(20.0, thud(0.8, 58)); S(20.4, mix(whoosh(0.26, 400, 2400, 0.8, 0.6), later(pop(0.6), 0.1))); S(21.3, rip(0.45, 0.9)); S(21.55, thud(0.8, 58)); S(21.5, whoosh(0.5, 300, 1500, 0.5));
{ const msg = "Review my changes and fix the failing tests."; for (let i = 0; i < msg.length; i++) S(21.95 + i * 0.0365 + rnd() * 0.008, mix(tick(msg[i] === " " ? 900 : 1500 + 500 * rnd(), 0.5), thud(0.08, 170)), { pan: 0.1 * rnd(), wet: 0.04 }); }
S(23.88, mix(tick(1900, 1), pop(0.9))); S(23.95, whoosh(0.4, 500, 3000, 0.6)); [24.8, 25.8].forEach((t) => S(t, tick(2300, 0.5), { pan: -0.2 })); S(26.4, rip(0.45, 0.8)); S(26.48, whoosh(0.3, 2600, 500, 0.7)); S(26.75, thud(0.7, 64), { pan: -0.3 }); S(27.2, thud(0.9, 58), { pan: 0.3 });
bird(29.15, -0.55, 50, 0, 0.6); S(29.13, mix(clink(0.7), later(clink(0.9), 0.12)), { wet: 0.35 }); S(30.0, song(3300, 0.5), { pan: -0.5, wet: 0.35 });
S(30.42, rip(0.45)); S(30.75, whoosh(0.4, 500, 2400, 0.8, 0.7), { pan: 0.7 }); S(31.05, thud(0.8, 66), { pan: 0.6 }); S(31.25, thud(0.4, 80), { pan: -0.3 }); S(32.0, thud(0.8, 60), { pan: -0.2 }); S(32.86, whoosh(0.3, 2400, 600, 0.6), { pan: 0.6 }); S(32.95, rip(0.45, 0.9));
paper(33.46, 1.2, -0.5); S(33.36, flutter(0.26, 0.4), { pan: -0.6 }); S(33.6, pop(0.4), { pan: -0.4 }); S(34.72, flutter(0.62, 0.8, 16), { pan: -0.2 }); S(34.74, song(3500, 0.4), { pan: -0.2, wet: 0.35 }); S(35.36, twang(50, 0.6)); S(35.42, mix(whoosh(0.24, 400, 2600, 0.8, 0.6), later(pop(0.7), 0.1))); S(35.62, thud(0.8, 58));
S(36.98, rip(0.45)); S(37.02, whoosh(0.3, 2400, 700, 0.5)); S(37.88, mix(clink(0.8), later(clink(0.6), 0.16)), { pan: 0.4, wet: 0.35 }); S(37.9, pop(0.5)); S(38.4, whoosh(0.3, 300, 1500, 0.5), { pan: 0.6 }); S(38.7, thud(0.5, 52), { pan: 0.6 }); S(39.7, whoosh(0.6, 500, 1700, 0.35), { pan: 0.5 });
S(40.6, mix(tick(1700, 1.4), later(tick(1200, 0.9), 0.07)), { pan: 0.35 }); S(40.64, whoosh(0.2, 1800, 600, 0.5)); S(40.86, whoosh(0.2, 2600, 500, 0.8, 0.9)); S(41.05, stampS(1.4), { wet: 0.25 }); S(42.4, whoosh(0.3, 700, 3200, 0.6)); S(42.58, rip(0.45));
S(43, bell(0.9), { wet: 0.22 }); S(43, thud(1.1, 56)); S(44.4, dial(1.5, 14, 90, 0.7)); [44.05, 44.25, 44.5].forEach((t, i) => S(t, thud([0.5, 0.5, 0.8][i], 76), { pan: i > 1 ? 0.5 : -0.5 })); S(45.14, whoosh(0.82, 200, 5600, 1.1, 0.92)); S(45.45, rip(0.55, 1.1));
S(45.98, flutter(0.3, 0.6), { pan: -0.5 }); S(46.02, rip(0.4, 0.7), { pan: 0.4 }); S(46.3, thud(0.6, 60), { pan: 0.4 }); S(46.2, twang(45, 0.5), { pan: -0.3 }); S(49.38, rip(0.42, 0.8), { pan: -0.1 }); S(51.42, rip(0.42, 0.8), { pan: 0.4 }); S(51.83, thud(0.7, 66), { pan: -0.2 });
S(52.4, whoosh(0.32, 2400, 160, 0.9, 0.9)); S(52.7, thud(1.8, 42), { wet: 0.5 }); S(52.84, whoosh(0.6, 260, 2000, 0.7, 0.6)); S(53.42, twang(38, 1), { pan: -0.5, wet: 0.3 }); S(53.44, twang(45, 0.9), { pan: 0.5, wet: 0.3 }); S(53.52, pop(0.6)); bird(53.9, -0.6, 50, 0); bird(54.15, 0.4, 53, 0, 0.7); bird(54.4, 0.7, 57, 0, 0.4);
S(54.5, thud(0.4, 64), { pan: -0.2 }); S(54.64, whoosh(0.4, 2200, 500, 0.4, 0.8), { pan: 0.2 }); S(55.04, thud(1.2, 60), { pan: 0.25, wet: 0.3 }); S(55.15, thud(0.3, 90), { pan: 0.25 }); [[56.0, -0.6, 3300], [56.5, 0.4, 4100], [57.5, 0.7, 3000]].forEach(([t, pan, f], i) => S(t, song(f, i > 1 ? 0.5 : 0.18), { pan, wet: 0.35 }));
S(57.95, mix(tick(480, 1), later(tick(700, 0.7), 0.07)), { wet: 0.25 });

// ═════════ the voices
const wav = (p) => { const b = readFileSync(new URL(`../assets/voice/${p}.wav`, import.meta.url)); let o = 12, fmt, d; while (o < b.length - 8) { const id = b.toString("latin1", o, o + 4), n = b.readUInt32LE(o + 4); if (id === "fmt ") fmt = { f: b.readUInt16LE(o + 8), ch: b.readUInt16LE(o + 10), sr: b.readUInt32LE(o + 12), bits: b.readUInt16LE(o + 22) }; if (id === "data") { d = b.subarray(o + 8, Math.min(b.length, o + 8 + n)); break; } o += 8 + n + (n & 1); }
  const w = fmt.bits / 8, n = Math.floor(d.length / w / fmt.ch), x = new Float32Array(n), isF = fmt.bits === 32 && fmt.f !== 1; for (let i = 0; i < n; i++) { const q = i * w * fmt.ch; x[i] = isF ? d.readFloatLE(q) : fmt.bits === 16 ? d.readInt16LE(q) / 32768 : d.readInt32LE(q) / 2147483648; }
  return make(n / fmt.sr, (t) => { const q = t * fmt.sr, i = Math.floor(q), f = q - i; return (x[i] ?? 0) * (1 - f) + (x[i + 1] ?? 0) * f; }); };
[["bird-done", 0.4, -0.1], ["bird-stuck", 1.42, 0.1], ["bird-mayi", 2.34, 0], ["narrator-everywhere", 3.36, 0], ["narrator-done", 5.25, -0.15], ["narrator-stuck", 6.0, 0.15], ["narrator-waiting", 6.8, 0], ["narrator-hours", 9.92, 0],
 ["bird-claude", 14.8, -0.3], ["bird-codex", 15.56, 0.3], ["narrator-live", 16.27, 0], ["narrator-hover", 20.02, 0], ["narrator-ask", 21.56, 0], ["agent-onit", 24.2, 0], ["narrator-work", 26.76, 0], ["agent-alldone", 29.38, -0.15],
 ["narrator-every", 30.96, 0], ["narrator-place", 32.0, 0], ["narrator-started", 33.6, 0], ["narrator-continue", 35.6, 0], ["agent-mayi", 37.95, 0], ["narrator-charge", 39.27, 0], ["narrator-call", 44.05, 0],
 ["person-hello", 46.06, 0.24], ["agent-quick", 46.6, -0.22], ["agent-where", 47.62, -0.22], ["person-answer", 49.55, 0.24], ["agent-gotit", 51.55, -0.22], ["narrator-perch", 54.45, 0], ["narrator-tag", 55.5, 0]].forEach(([f, at, pan]) => {
  const s = filt(wav(f), "hp", 130, 0.75); let e = 0, n = 0; for (const v of s) if (Math.abs(v) > 0.01) { e += v * v; n++; } put(voice, at, gain(s, (f.startsWith("bird") || f === "narrator-perch" ? 0.22 : 0.16) / Math.sqrt(e / n)), { pan, wet: 0.05 });
});

// ───────── room, ducking, level, file
const room = (b, g) => { // four combs and two all-passes a side: a small wooden hall
  for (const [ch, off] of [[b.l, 0], [b.r, 37]]) { const y = new Float32Array(LEN); for (const [d, fb] of [[1687, 0.79], [1861, 0.77], [2053, 0.75], [2251, 0.73]]) { const N = d + off, z = new Float32Array(N); let k = 0, lp = 0; for (let i = 0; i < LEN; i++) { const v = z[k]; lp += (v - lp) * 0.42; z[k] = b.wl[i] + lp * fb; k = (k + 1) % N; y[i] += v * 0.25; } }
    for (const d of [347, 113]) { const N = d + off, z = new Float32Array(N); let k = 0; for (let i = 0; i < LEN; i++) { const v = z[k], x = y[i] + v * 0.5; z[k] = x; y[i] = v - x * 0.5; k = (k + 1) % N; } } for (let i = 0; i < LEN; i++) ch[i] += y[i] * g; } };
[music, sfx, voice].forEach((b) => room(b, 1.4));
const env = new Float32Array(LEN); { let e = 0; for (let i = 0; i < LEN; i++) { const j = Math.min(LEN - 1, i + 4800), v = Math.min(1, Math.abs(voice.l[j] + voice.r[j]) * 6); e += (v - e) * (v > e ? 0.004 : 0.00006); env[i] = e; /* a tenth of a second early, so the first consonant is heard */ } }
const soft = (x) => { const a = Math.abs(x); return a < 0.5 ? x : Math.sign(x) * (0.5 + 0.42 * Math.tanh((a - 0.5) / 0.42)); };
const [gm, gs, gv] = (process.env.LEVELS ?? "0.52,0.82,1.1").split(",").map(Number);
const tracks = [["music", music, gm, 0.52], ["sfx", sfx, gs, 0.5], ["voice", voice, gv, 0]];
for (const [, b, g, duck] of tracks) for (let i = 0; i < LEN; i++) { const k = g * (1 - duck * Math.min(1, env[i] * 1.6)) * Math.min(1, i / 96, (LEN - i) / 9600); b.l[i] = soft(b.l[i] * k); b.r[i] = soft(b.r[i] * k); }
// The three are summed by the renderer, so one limiter is worked out on the sum and applied to each alike.
const CEIL = 0.8, LOOK = 240, need = new Float32Array(LEN), lim = new Float32Array(LEN);
for (let i = 0; i < LEN; i++) { let p = 0; for (const c of ["l", "r"]) p = Math.max(p, Math.abs(music[c][i] + sfx[c][i] + voice[c][i])); need[i] = Math.min(1, CEIL / (p || 1)); }
{ const q = []; let e = 1; for (let i = 0; i < LEN + LOOK; i++) { if (i < LEN) { while (q.length && need[q.at(-1)] >= need[i]) q.pop(); q.push(i); } const o = i - LOOK; if (o < 0) continue; while (q[0] < o) q.shift(); const m = need[q[0]] ?? 1; e = m < e ? e + (m - e) * 0.03 : e + (m - e) * 0.00025; lim[o] = Math.min(e, need[o]); } }
mkdirSync(new URL("../assets/audio/", import.meta.url), { recursive: true }); // git leaves it out
for (const [name, b] of tracks) { const out = Buffer.alloc(44 + LEN * 4); out.write("RIFF", 0); out.writeUInt32LE(36 + LEN * 4, 4); out.write("WAVEfmt ", 8); out.writeUInt32LE(16, 16); out.writeUInt16LE(1, 20); out.writeUInt16LE(2, 22); out.writeUInt32LE(SR, 24); out.writeUInt32LE(SR * 4, 28); out.writeUInt16LE(4, 32); out.writeUInt16LE(16, 34); out.write("data", 36); out.writeUInt32LE(LEN * 4, 40);
  for (let i = 0; i < LEN; i++) { out.writeInt16LE(Math.round(b.l[i] * lim[i] * 32767), 44 + i * 4); out.writeInt16LE(Math.round(b.r[i] * lim[i] * 32767), 46 + i * 4); }
  writeFileSync(new URL(`../assets/audio/${name}.wav`, import.meta.url), out); }
let least = 1; for (const v of lim) least = Math.min(least, v); console.log("limiter works at most", (20 * Math.log10(least)).toFixed(1), "dB");

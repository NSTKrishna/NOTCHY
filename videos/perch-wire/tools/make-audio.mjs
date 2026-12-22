// Writes the film's sound: music.wav, sfx.wav and voice.wav, each 43 s, 48 kHz stereo.
// Everything but the spoken lines is synthesised here. Times are the cues in film/film.js.
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
const SR = 48000, LEN = 43 * SR, TAU = Math.PI * 2;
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

// 1: bass and fingers from the first frame, building to the hook
[[0, D], [0.75, D], [1, D + 3], [1.5, D + 5], [1.833, D + 6], [2, D + 7], [2.333, D + 10]].forEach(([t, n], i) => M(t, bass(n, i === 1 || i === 4 || i === 6 ? 0.18 : 0.44, 0.5), { g: 0.85, wet: 0.08 }));
chord(0, [62, 65, 69], 0.7, 2.4); for (let i = 0; i < 9; i++) M(1.25 + i * 0.139, ride(0.25 + i * 0.09), { g: 0.6, pan: 0.3 }); [0, 1, 2].forEach((t) => M(t + 0.02, brush(0.8), { g: 0.6, pan: -0.25 }));
M(2.5, horn([62, 65, 69]), { g: 0.8 }); M(2.75, horn([60, 64, 69], 0.12), { g: 0.6 }); M(3.0, horn([62, 68, 71], 0.5, 1.1), { g: 0.9 });
[2.5, 3.0].forEach((t) => M(t, kick(0.9))); walk(2.5, [D, null, D + 3], 0.95); [0.5, 1.5, 2].forEach((t) => M(t, snap(), { g: 0.8, wet: 0.4 }));
// 2: walking, while nobody is there
walk(4, [D, D + 3, D + 5, D + 6, D + 7, D + 5, D + 3, D + 1]); swing(4, 7.8);
chord(4.25, [65, 69, 72], 0.8); chord(5.333, [67, 70, 74], 0.9, 0.7); chord(6.5, [68, 71, 74], 0.9, 0.7);
[8, 8.75, 9.25].forEach((t, i) => M(t, vibe([77, 74, 69][i], 2.2, 0.8), { g: 0.42, pan: [0.3, -0.2, 0.1][i], wet: 0.6 })); M(8, bass(D - 0, 1.7), { g: 0.8 }); M(9, bass(D - 5 + 12, 0.8), { g: 0.5 });
// 3: every bar of the graph is a note, high when the wait was long
const DATA = new Function(readFileSync(new URL("../film/data.js", import.meta.url), "utf8").replace(/^\s*(const|var|let|window\.)\s*DATA/m, "var DATA") + ";return DATA")();
const W = DATA.waits, top = [...W].sort((a, b) => b - a)[4], when = (i) => 11.1 + 2.3 * (1 - (1 - i / W.length) ** 0.52), scale = [50, 53, 55, 57, 60, 62, 65, 67, 69, 72, 74, 77, 79, 81, 84];
W.forEach((v, i) => { const big = v >= top, k = clamp(Math.sqrt(v / Math.max(...W))), m = scale[Math.round(k * 14)]; M(when(i), vibe(m, big ? 1.2 : 0.3, big ? 1.2 : 0.55), { g: big ? 0.5 : 0.3, pan: -0.8 + 1.6 * i / W.length, wet: 0.2 }); if (big) S(when(i), thud(0.6, 80), { pan: -0.6 + 1.2 * i / W.length }); });
M(10.02, timp(38, 1.1)); M(10.5, timp(38, 0.8)); [11, 11.5, 12, 12.5, 13, 13.5].forEach((t, i) => M(t, bass(D + (i > 3 ? 1 : 0), 0.4), { g: 0.8, wet: 0.05 })); [11, 12, 13].forEach((t) => M(t, kick(0.7)));
for (let i = 0; i < 16; i++) M(13 + i * 0.0625, ride(0.3 + i * 0.04), { g: 0.5, pan: 0.3 });
// 4: the day comes up in F; each bird is a note of the chord
walk(15, [41, 45, 48, 50, 41, 45, 48, 52, 53, 50, 48], 0.8); swing(16.5, 20.5, { g: 0.95 }); chord(15.0, [65, 69, 72, 76], 0.7);
[[16.5, 65], [17, 69], [17.5, 72], [18, 76]].forEach(([t, m], i) => { M(t, vibe(m, 1.8, 1.1), { g: 0.6, pan: -0.5 + i * 0.33, wet: 0.4 }); });
M(18.5, horn([65, 69, 72], 0.16), { g: 0.7 }); M(18.75, horn([65, 69, 72], 0.12), { g: 0.45 }); M(19, horn([65, 69, 75, 77], 0.62, 1.15), { g: 0.95 }); M(19, kick(1)); M(18.5, kick(0.7));
for (let i = 0; i < 24; i++) M(20 + i / 24, ride(0.2 + i * 0.03), { g: 0.5, pan: 0.3 });
// 5: stabs between the rings
[21, 22.5].forEach((t) => { M(t, timp(38, 1.1)); M(t, horn([62, 68, 71], 0.2), { g: 0.7 }); }); [22, 22.25, 23.5].forEach((t, i) => M(t, bass(D + [7, 6, 5][i], 0.24), { g: 0.9 }));
M(23.62, horn([62, 65, 69], 0.13), { g: 0.8 }); M(23.8, horn([64, 67, 72], 0.36), { g: 0.95 }); M(23.62, kick(0.8)); M(23.8, kick(0.9));
// 6: just bass and brushes under the talking
walk(25, [D, null, D + 3, D + 5, D + 7, null, D + 5, D + 3, D, null, D + 3, D + 5, D + 7, D + 9, D + 10], 0.7); swing(25, 32.3, { snaps: true, rides: false, g: 0.8 });
[[26.45, 69], [28.3, 72], [30.4, 74]].forEach(([t, m]) => M(t, vibe(m, 1, 0.8), { g: 0.4, wet: 0.4 })); chord(31.5, [65, 69, 72], 0.7);
// 7: that call?
walk(33, [D, D + 3], 0.9); swing(33, 33.9); M(33.1, horn([62, 65, 69], 0.14), { g: 0.7 }); M(33.35, horn([64, 67, 71], 0.3), { g: 0.7 });
M(34.56, horn([62, 65, 69, 74], 0.5, 1.2), { g: 1 }); M(34.56, timp(38, 1.3)); M(34.56, kick(1.1)); walk(35, [D, D + 3, D + 5], 0.75); swing(35, 36.4, { g: 0.8 }); M(36.5, horn([62, 66, 69, 72], 0.16, 1.1), { g: 0.9 });
// 8: home, in F
[[38.75, 65], [39, 69], [39.25, 72]].forEach(([t, m], i) => M(t, vibe(m, 1.8), { g: 0.55, pan: [-0.6, 0.6, 0.3][i], wet: 0.4 }));
walk(38.5, [null, null, 41, 45, 48, 50, 53, 48], 0.85); swing(39.5, 42, { g: 0.9 }); M(39.5, horn([60, 65, 69], 0.16), { g: 0.35 }); M(40.04, horn([65, 69, 72, 76], 0.5, 1.1), { g: 0.9 }); M(40.04, kick(1));
chord(40.5, [69, 72, 76], 0.8, 1); chord(42.04, [65, 69, 72, 76, 79], 1, 1); M(42.04, bass(41, 0.9), { g: 1 }); M(42.04, kick(0.7)); M(42.04, snap(), { g: 0.6, wet: 0.5 });

// ═════════ what you see, heard
[0, 0.62, 0.8].forEach((t, i) => S(t, tick(i === 1 ? 1500 : 1900, 0.9), { wet: 0.35 }));
S(1.36, twang(45, 0.7, 0.3)); S(1.56, whoosh(0.3, 400, 5200, 0.9, 0.5)); S(1.98, whoosh(0.4, 2600, 500, 0.5, 0.3)); S(2.26, whoosh(0.2, 1500, 500, 0.4));
[[2.29, 1], [2.456, 0.45], [2.54, 0.2]].forEach(([t, v]) => S(t, thud(v, 66), { pan: 0.35 })); [2.5, 2.75, 3.0].forEach((t, i) => S(t, thud(0.55, 90), { pan: [-0.3, -0.4, -0.2][i] }));
S(3.05, flutter(0.3, 0.7), { pan: 0.6 }); S(3.36, song(3300), { pan: 0.6, wet: 0.3 }); S(3.62, chirp(3900, 0.09, 1.4), { pan: 0.6, wet: 0.3 });
S(3.72, rip(0.56), { pan: 0.1 }); S(3.98, whoosh(0.3, 300, 1500, 0.6)); S(4.25, thud(0.7), { pan: -0.4 }); S(4.4, thud(0.4, 50), { pan: 0.3 });
S(4.95, pop(1), { pan: 0.35, wet: 0.3 }); S(4.98, whoosh(0.5, 900, 3800, 0.45, 0.2), { pan: 0.5 }); S(5.28, clink(1), { pan: 0.35, wet: 0.25 }); S(5.28, thud(0.9, 70), { pan: 0.2 }); S(5.4, clink(0.4), { pan: 0.4 }); S(5.34, gain(filt(noise(1.0, (t, u) => (1 - u) * 0.12), "hp", 4200), 1), { pan: 0.35 });
S(6.3, dial(0.5, 26, 60, 0.7), { pan: 0.5 }); S(6.42, whoosh(0.34, 700, 3000, 0.7), { pan: -0.1 }); S(6.5, clink(0.7), { pan: -0.2 }); S(6.52, thud(1, 58), { pan: 0.3 }); { let t = 6.6, d = 0.17; while (t < 7.78) { S(t, tick(t * 10 % 2 > 1 ? 1700 : 2100, 0.6), { pan: 0.35 }); t += d; d *= 0.87; if (d < 0.035) d = 0.035; } }
S(7.8, whoosh(0.4, 1800, 160, 0.9, 0.2)); S(8.32, snore(), { pan: 0.35, wet: 0.2 }); S(9.3, whoosh(0.76, 180, 5200, 1.2, 0.93)); S(10.02, thud(1.5, 46), { wet: 0.4 });
S(10.4, thud(0.8, 72), { pan: -0.6 }); S(10.5, thud(0.7, 88), { pan: 0.3 }); S(11.4, whoosh(0.2, 1200, 3000, 0.4)); S(14.02, whoosh(0.5, 3200, 200, 0.9, 0.3)); S(14.15, whoosh(0.85, 200, 2600, 0.6, 0.55)); [0, 1, 2, 3, 4].forEach((i) => S(14.62 + i * 0.05, thud(0.6, 60 + i * 9), { pan: -0.6 + i * 0.3 })); for (let i = 0; i < 8; i++) S(15 + i * 0.035, tick(900 + i * 90, 0.6), { pan: -0.5 + i * 0.13 });
S(14.95, whoosh(1.2, 300, 2200, 0.7, 0.45), { pan: 0.2 }); [15.6, 15.73, 15.86, 15.99].forEach((t, i) => S(t, twang(50 + i * 5, 0.45, 0.7), { pan: -0.5 + i * 0.3 }));
[[16.5, 53, -0.6, 3300], [17, 57, -0.2, 3700], [17.5, 60, 0.15, 3000], [18, 64, 0.5, 4100]].forEach(([t, m, pan, f], i) => { S(t - 0.5, flutter(0.42, 0.14, 14 + i), { pan }); S(t - 0.02, twang(m - 12, 0.4, 0.5), { pan: -pan, wet: 0.25 }); S(t + 0.3, song(f, 0.16), { pan: -pan, wet: 0.35 }); });
S(18.5, thud(0.6, 84), { pan: -0.4 }); S(19, thud(1.2, 60)); S(20, gain(filt(make(1.02, (t, u) => (((t * 58) % 1) * 2 - 1) * u * u), "lp", (t, u) => 300 + 2600 * u, 1.4), 0.5)); [0, 1, 2, 3].forEach((i) => S(20.02 + i * 0.09, chirp(3600 + i * 260, 0.07, 1.5), { pan: -0.5 + i * 0.33 })); S(20.5, whoosh(0.52, 260, 5200, 1.1, 0.95));
[21, 22.5].forEach((t) => { S(t, bell(0.95), { wet: 0.22 }); S(t, thud(1.1, 56)); }); S(21.98, dial(0.3, 60, 30, 1)); S(22.3, dial(0.42, 24, 24, 1.1)); S(23.62, thud(0.8, 80), { pan: -0.5 }); S(23.8, thud(0.9, 70), { pan: 0.5 }); S(23.62, dial(1.3, 14, 90, 0.9)); S(24.14, whoosh(0.82, 200, 5600, 1.1, 0.92)); S(24.45, rip(0.55, 1.1));
S(24.98, flutter(0.3, 0.7), { pan: -0.5 }); S(25.02, rip(0.4, 0.8), { pan: 0.4 }); S(25.3, thud(0.7, 60), { pan: 0.4 }); S(25.2, twang(45, 0.6), { pan: -0.3 }); S(28.38, rip(0.42, 0.9), { pan: -0.1 }); S(30.48, rip(0.42, 0.9), { pan: 0.4 }); S(30.6, thud(0.5, 78), { pan: -0.3 }); S(30.88, thud(0.7, 66), { pan: -0.2 });
S(31.5, twang(50, 0.7), { pan: -0.4 }); S(31.6, flutter(0.62, 0.9, 16), { pan: 0.1 }); S(31.62, song(3500, 0.7), { pan: 0 , wet: 0.35 }); S(31.7, brush(0.5, 0.2), { pan: 0.6 }); S(32.3, rip(0.5, 0.7)); S(32.4, whoosh(0.6, 500, 4200, 1.1, 0.7), { pan: -0.2 });
S(33.1, thud(0.8, 76), { pan: -0.2 }); S(33.3, whoosh(0.28, 1800, 4200, 0.35)); [0, 1, 2, 3].forEach((i) => S(33.62 + i * 0.1, tick(2600 + i * 220, 0.7), { pan: 0.8 })); S(33.85, whoosh(0.72, 150, 5600, 1.3, 0.96)); S(34.56, thud(1.6, 48), { wet: 0.35 }); S(35.2, whoosh(0.3, 700, 2400, 0.5)); S(35.44, mix(thud(1, 90), gain(filt(noise(0.1, dec(60)), "hp", 1500), 1)), { pan: -0.1 }); S(35.74, flutter(0.34, 0.7), { pan: 0.6 }); S(36.12, song(3600, 0.6), { pan: 0.6, wet: 0.3 }); S(36.49, stampS(1.2), { pan: 0.05 });
S(37.4, whoosh(0.32, 2400, 160, 0.9, 0.9)); S(37.7, thud(1.8, 42), { wet: 0.5 }); S(37.84, whoosh(0.6, 260, 2000, 0.7, 0.6)); S(38.42, twang(38, 1), { pan: -0.5, wet: 0.3 }); S(38.44, twang(45, 0.9), { pan: 0.5, wet: 0.3 }); S(38.52, pop(0.6)); [[38.75, -0.6, 3300], [39, 0.7, 4100], [39.25, 0.4, 3000]].forEach(([t, pan, f]) => { S(t - 0.42, flutter(0.42, 0.6), { pan }); S(t, twang(52, 0.5, 0.6), { pan }); });
S(39.5, thud(0.5, 64), { pan: -0.2 }); S(39.64, whoosh(0.4, 2200, 500, 0.4, 0.8), { pan: 0.2 }); S(40.04, thud(1.3, 60), { pan: 0.25, wet: 0.3 }); S(40.15, thud(0.3, 90), { pan: 0.25 }); S(40.5, thud(0.4, 96), { pan: -0.2 }); [[40.75, -0.6, 3300], [41.25, 0.4, 4100], [41.75, 0.7, 3000]].forEach(([t, pan, f]) => S(t, song(f, 0.5), { pan, wet: 0.35 }));
S(42.5, mix(gain(tick(480, 1.2), 1), later(tick(700, 0.8), 0.07), gain(thud(0.6, 110), 0.7)), { wet: 0.25 }); // she hangs up

// ═════════ the call: spoken lines, through an old line
const wav = (p) => { const b = readFileSync(new URL(`../assets/voice/${p}.wav`, import.meta.url)); let o = 12, fmt, d; while (o < b.length - 8) { const id = b.toString("latin1", o, o + 4), n = b.readUInt32LE(o + 4); if (id === "fmt ") fmt = { f: b.readUInt16LE(o + 8), ch: b.readUInt16LE(o + 10), sr: b.readUInt32LE(o + 12), bits: b.readUInt16LE(o + 22) }; if (id === "data") { d = b.subarray(o + 8, Math.min(b.length, o + 8 + n)); break; } o += 8 + n + (n & 1); }
  const w = fmt.bits / 8, n = Math.floor(d.length / w / fmt.ch), x = new Float32Array(n), isF = fmt.bits === 32 && fmt.f !== 1; for (let i = 0; i < n; i++) { const q = i * w * fmt.ch; x[i] = isF ? d.readFloatLE(q) : fmt.bits === 16 ? d.readInt16LE(q) / 32768 : d.readInt32LE(q) / 2147483648; }
  return make(n / fmt.sr, (t) => { const q = t * fmt.sr, i = Math.floor(q), f = q - i; return (x[i] ?? 0) * (1 - f) + (x[i + 1] ?? 0) * f; }); };
const V = { quick: 25.6, where: 26.62, answer: 28.55, gotit: 30.6, done: 35.6 };
[["agent-hello", 0.12, -0.3], ["agent-there", 0.84, -0.3], ["narrator-question", 2.5, 0], ["narrator-lunch", 5.1, 0], ["narrator-meeting", 6.5, 0], ["narrator-asleep", 8.1, 0], ["narrator-hours", 10.48, 0],
 ["bird-claude", 16.3, -0.35], ["bird-codex", 16.93, -0.15], ["bird-gemini", 17.44, 0.1], ["bird-cursor", 17.92, 0.3], ["narrator-sonow", 18.5, 0], ["narrator-perchcalls", 23.5, 0], ["person-hello", 25.06, 0.24], ["person-bye", 31.22, 0.24],
 ["narrator-thatcall", 33.1, 0], ["narrator-seconds", 34.42, 0], ["narrator-perch", 39.44, 0], ["narrator-talk", 40.5, 0],
 ["agent-quick", V.quick, -0.22], ["agent-where", V.where, -0.22], ["person-answer", V.answer, 0.24], ["agent-gotit", V.gotit, -0.22], ["agent-done", V.done, 0]].forEach(([f, at, pan]) => {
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

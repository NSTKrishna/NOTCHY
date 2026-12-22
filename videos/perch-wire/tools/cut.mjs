#!/usr/bin/env node
// Cuts the collage pieces out of the archive prints in assets/source, the way scissors would:
// a hand-placed outline, a margin of white paper round it, and (for photographs) a printed halftone.
//   node tools/cut.mjs            needs `sharp` (SHARP=<path to its folder> if it isn't installed here)
import { createRequire } from "node:module";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
const sharp = createRequire(import.meta.url)(process.env.SHARP || "sharp");
const ROOT = join(dirname(fileURLToPath(import.meta.url)), ".."), SRC = join(ROOT, "assets/source"), OUT = join(ROOT, "assets/cut");
const PAPER = "#f6efe0";

// pts: outline in the units of a view of the source; off/k: that view's corner and scale in source pixels
const at = (pts, [ox, oy], k) => pts.map(([x, y]) => [ox + x * k, oy + y * k]);
const path = (p) => "M" + p.map((q) => q.map((v) => v.toFixed(1)).join(",")).join("L") + "Z";

async function cut(name, src, shapes, { margin = 14, scale = 1, tone = null, pad = 26 } = {}) {
  const xs = shapes.flatMap((s) => s.map((p) => p[0])), ys = shapes.flatMap((s) => s.map((p) => p[1]));
  const x0 = Math.floor(Math.min(...xs) - pad), y0 = Math.floor(Math.min(...ys) - pad);
  const w = Math.ceil(Math.max(...xs) + pad) - x0, h = Math.ceil(Math.max(...ys) + pad) - y0;
  const d = shapes.map((s) => path(s.map(([x, y]) => [x - x0, y - y0]))).join(" ");
  const svg = (inner) => Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}">${inner}</svg>`);
  const mask = svg(`<path d="${d}" fill="#fff" stroke="#fff" stroke-width="3" stroke-linejoin="round"/>`);
  const back = svg(`<path d="${d}" fill="${PAPER}" stroke="${PAPER}" stroke-width="${margin * 2}" stroke-linejoin="bevel"/>`);
  // the source on a canvas big enough for the margin
  const meta = await sharp(join(SRC, src)).metadata();
  const L = Math.max(0, x0), T = Math.max(0, y0), R = Math.min(meta.width, x0 + w), B = Math.min(meta.height, y0 + h);
  const piece = await sharp(join(SRC, src)).extract({ left: L, top: T, width: R - L, height: B - T }).png().toBuffer();
  let pic = await sharp({ create: { width: w, height: h, channels: 3, background: PAPER } }).composite([{ input: piece, left: L - x0, top: T - y0 }]).png().toBuffer();
  const W = Math.round(w * scale), H = Math.round(h * scale);
  pic = await sharp(pic).resize(W, H).removeAlpha().raw().toBuffer();
  if (tone) pic = halftone(pic, W, H, tone);
  const m = await sharp(mask).resize(W, H).ensureAlpha().extractChannel(3).raw().toBuffer();
  const cutout = await sharp(pic, { raw: { width: W, height: H, channels: 3 } }).joinChannel(m, { raw: { width: W, height: H, channels: 1 } }).png().toBuffer();
  await sharp(await sharp(back).resize(W, H).png().toBuffer()).composite([{ input: cutout }]).png({ palette: false, compressionLevel: 9 }).toFile(join(OUT, name + ".png"));
  console.log(name, W, H, `origin ${x0},${y0} scale ${scale}`);
}

// Ink on paper: levels, then a rotated dot screen mixed with some of the continuous tone, as a coarse newspaper print has.
function halftone(rgb, W, H, { lo = 20, hi = 225, gamma = 1, cell = 6, mix = 0.62, angle = 0.62, ink = [23, 19, 15], paper = [246, 239, 224] }) {
  const out = Buffer.alloc(W * H * 3), c = Math.cos(angle), s = Math.sin(angle);
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    const i = (y * W + x) * 3;
    let v = (0.3 * rgb[i] + 0.59 * rgb[i + 1] + 0.11 * rgb[i + 2] - lo) / (hi - lo);
    v = Math.min(1, Math.max(0, v)) ** gamma;
    const u = (x * c - y * s) / cell * Math.PI, t = (x * s + y * c) / cell * Math.PI;
    const dot = (Math.cos(u * 2) + Math.cos(t * 2)) / 4 + 0.5;               // 0..1 threshold
    const hard = Math.min(1, Math.max(0, (v - (1 - dot) * 0.92 - 0.04) * 5 + 0.5));
    const k = hard * mix + v * (1 - mix);
    for (let n = 0; n < 3; n++) out[i + n] = ink[n] + (paper[n] - ink[n]) * k;
  }
  return out;
}

// ───────── you: a man on a candlestick telephone, body and head apart
const V = [[0, 560], 1.6];
const body = [[293,395],[302,370],[325,345],[365,333],[400,350],[412,395],[400,440],[372,456],[350,462],[360,478],[385,480],[402,470],[414,484],[402,502],[380,500],[345,514],[345,590],[385,535],[435,500],[500,470],[530,448],[560,442],[610,470],[624,452],[640,415],[690,393],[714,402],[720,322],[736,312],[749,330],[750,430],[772,448],[800,480],[850,505],[890,540],[912,600],[912,680],[897,760],[892,850],[640,868],[420,856],[206,868],[205,800],[214,770],[186,745],[178,700],[190,650],[225,608],[270,603],[284,620],[283,560],[286,462],[300,440],[302,420]];
const head = [[486,150],[500,142],[545,178],[580,120],[620,75],[665,60],[715,68],[775,118],[812,172],[812,215],[795,262],[828,300],[834,345],[815,372],[757,370],[752,440],[700,480],[620,502],[580,497],[530,457],[497,434],[487,385],[488,300],[508,250],[533,207],[502,188],[486,166]];
const man = { scale: 0.72, margin: 15, tone: { lo: 28, hi: 205, gamma: 0.86, cell: 5.2 } };
await cut("man-body", "stetson.jpg", [at(body, ...V)], man);
await cut("man-head", "stetson.jpg", [at(head, ...V)], man);

// ───────── the telephone, and its dial on its own so it can turn
const P = [[0, 0], 2.409], ell = (cx, cy, rx, ry, n = 40) => Array.from({ length: n }, (_, i) => [cx + rx * Math.cos(i / n * 6.2832), cy + ry * Math.sin(i / n * 6.2832)]);
const phone = [ell(511, 202, 142, 146), [[455,350],[470,335],[545,335],[556,350],[550,390],[549,760],[466,760],[466,414],[455,384]], ell(509, 854, 170, 122),
  [[262,385],[258,420],[285,450],[312,450],[318,560],[298,640],[275,665],[280,700],[320,725],[375,734],[430,715],[456,680],[450,650],[425,610],[402,520],[399,432],[468,414],[468,380],[415,390],[408,365],[390,355],[357,350],[353,330],[340,332],[335,355],[300,365],[290,383]]];
const ink = { lo: 8, hi: 150, gamma: 0.62, cell: 5.2, mix: 0.5 };
await cut("phone", "phone.jpg", phone.map((s) => at(s, ...P)), { scale: 0.62, margin: 16, tone: ink });
await cut("dial", "phone.jpg", [at(ell(508, 822, 101, 97, 60), ...P)], { scale: 1.1, margin: 1, pad: 4, tone: { ...ink, cell: 5.2 } });
await cut("moon", "moon.jpg", [await sharp(join(SRC, "moon.jpg")).metadata().then((m) => at(ell(500, 500, 422, 422, 90), [0, 0], m.height / 1000))], { scale: 1, margin: 10, tone: { lo: 40, hi: 235, gamma: 1.05, cell: 6, mix: 0.55 } });

// ───────── the agents: hand-coloured engravings by Audubon and Gould, left in their own colours
await cut("bird-ask", "sp1.jpg", [at([[238,112],[255,98],[277,150],[307,210],[327,258],[430,333],[500,343],[582,398],[662,488],[677,540],[655,562],[627,564],[632,590],[720,600],[802,624],[804,665],[797,700],[782,737],[762,767],[747,797],[720,814],[690,832],[635,870],[600,874],[560,884],[538,830],[470,648],[410,652],[374,642],[340,690],[270,724],[205,714],[174,672],[188,590],[213,490],[240,440],[223,340],[203,250],[213,200],[233,150]], [520, 400], 1000 / 900)], { scale: 0.8 });
await cut("bird-1", "sp3.jpg", [at([[64,155],[79,104],[130,98],[215,158],[300,163],[395,170],[415,143],[470,136],[514,153],[542,178],[510,197],[490,227],[450,257],[420,302],[384,324],[378,350],[340,347],[326,322],[290,317],[302,346],[280,352],[260,312],[223,297],[203,285],[213,262],[183,224],[150,217],[74,187]], [384, 985], 1.6)], { scale: 0.7 });
await cut("bird-2", "sp2.jpg", [at([[168,158],[190,153],[228,193],[230,140],[246,136],[277,215],[302,290],[332,348],[382,386],[440,398],[500,423],[560,468],[605,498],[665,518],[707,553],[752,608],[740,622],[700,620],[640,647],[560,657],[495,652],[430,642],[422,655],[428,690],[412,700],[400,662],[350,652],[353,625],[368,612],[330,582],[250,522],[163,462],[180,450],[235,460],[260,440],[266,407],[233,387],[245,378],[273,383],[270,330],[233,265]], [480, 1080], 1)], { scale: 0.95 });
await cut("bird-3", "swallow2.jpg", [at([[58,120],[105,90],[150,90],[210,116],[300,138],[360,173],[440,173],[467,180],[457,201],[422,210],[527,250],[500,257],[522,314],[480,302],[400,252],[330,230],[270,242],[264,264],[195,282],[188,262],[210,235],[165,207],[125,167],[93,132]], [384, 730], 2.24)], { scale: 0.6 });
await cut("bird-4", "swallow3.jpg", [at([[43,245],[85,223],[130,226],[150,248],[240,260],[305,298],[422,306],[427,323],[372,337],[537,425],[531,442],[400,372],[527,498],[515,512],[420,442],[300,357],[250,372],[215,382],[210,402],[165,407],[158,385],[180,372],[130,347],[83,312],[73,265]], [480, 730], 1.946)], { scale: 0.7 });

// ───────── textures: four grain plates and one sheet of paper
let seed = 7; const rnd = () => ((seed = (seed * 1664525 + 1013904223) >>> 0) / 4294967296);
for (let g = 0; g < 4; g++) {
  const n = 600, b = Buffer.alloc(n * n * 4);
  for (let i = 0; i < n * n; i++) { const v = rnd() + rnd() + rnd() - 1.5, d = v > 0 ? 255 : 0; b[i * 4] = b[i * 4 + 1] = b[i * 4 + 2] = d; b[i * 4 + 3] = Math.min(255, Math.abs(v) * 62); }
  await sharp(b, { raw: { width: n, height: n, channels: 4 } }).png().toFile(join(OUT, `grain-${g}.png`));
}
{ // paper: soft mottling, fibres and creases, to lay over everything with multiply
  const w = 1920, h = 1080, octave = async (s, seedShift) => { seed = 99 + seedShift; const a = Math.ceil(w / s) + 2, b = Math.ceil(h / s) + 2, r = Buffer.alloc(a * b); for (let i = 0; i < r.length; i++) r[i] = rnd() * 255; return sharp(r, { raw: { width: a, height: b, channels: 1 } }).resize(w, h, { fit: "fill", kernel: "cubic" }).greyscale().raw().toBuffer(); };
  const o = await Promise.all([octave(240, 1), octave(60, 2)]), o3 = await octave(9, 3), o4 = await octave(2, 4), f = Buffer.alloc(w * h * 3);
  for (let i = 0; i < w * h; i++) { const v = 255 - 9 * (o[0][i] / 255) - 5 * (o[1][i] / 255) - 7 * (o3[i] / 255) - 12 * (o4[i] / 255); f[i * 3] = v; f[i * 3 + 1] = v - 1; f[i * 3 + 2] = v - 4; }
  seed = 5; let fib = "";
  for (let i = 0; i < 420; i++) { const x = rnd() * w, y = rnd() * h, a = rnd() * 6.28, l = 12 + rnd() * 46, b = (rnd() - 0.5) * 24; fib += `<path d="M${x},${y}q${Math.cos(a) * l / 2 + b},${Math.sin(a) * l / 2 - b} ${Math.cos(a) * l},${Math.sin(a) * l}" stroke="#6b5a40" stroke-opacity="${0.08 + rnd() * 0.16}" stroke-width="${0.6 + rnd() * 0.9}" fill="none"/>`; }
  await sharp(f, { raw: { width: w, height: h, channels: 3 } }).composite([{ input: Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}">${fib}</svg>`) }]).jpeg({ quality: 88 }).toFile(join(OUT, "paper.jpg"));
}

// The Wire: choreography. All times are film seconds; 120 BPM, so a beat is 0.5.
(async () => {
  const $ = (s) => document.querySelector(s), $$ = (s) => [...document.querySelectorAll(s)], NS = "http://www.w3.org/2000/svg";
  const PAPER = "#f8f0dd", INK = "#17130f", RED = "#f0421c", YEL = "#f7b915", BLUE = "#9cc7d8";
  gsap.registerPlugin(MorphSVGPlugin);
  await Promise.all(["400px 'League Gothic'", "italic 900 200px Fraunces", "500 32px 'IBM Plex Mono'"].map((f) => document.fonts.load(f)));
  await Promise.all($$("img").map((i) => i.decode().catch(() => {})));

  // ───────── helpers
  const hash = (n) => { const x = Math.sin(n * 127.1 + 11.7) * 43758.5453; return x - Math.floor(x); };
  const lerp = (a, b, k) => a + (b - a) * k, clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
  const el = (tag, cls, parent) => { const e = document.createElement(tag); if (cls) e.className = cls; parent.appendChild(e); return e; };
  const svgEl = (tag, attrs, parent) => { const e = document.createElementNS(NS, tag); for (const k in attrs) e.setAttribute(k, attrs[k]); parent.appendChild(e); return e; };
  const split = (e) => { const s = e.textContent; e.textContent = ""; e.setAttribute("aria-label", s); for (const ch of s) { const m = el("span", "m", e), c = el("span", "c", m); c.textContent = ch === " " ? "\u00a0" : ch; } };
  // rows of type that repeat behind the telephone
  for (let r = 0; r < 4; r++) { const l = el("div", "line", $("#rows")); l.textContent = "RING ".repeat(12).trim(); l.style.top = r * 276 - 18 + "px"; }
  $$("[data-split]").forEach(split);
  const C = (s) => $$(s + " .c");
  const fit = (s, width) => { const e = $(s), w = e.scrollWidth || e.getBoundingClientRect().width; e.style.fontSize = parseFloat(getComputedStyle(e).fontSize) * width / w + "px"; };
  const shown = $$(".scene").map((s) => [s, s.style.display]); // measured before the runtime starts hiding scenes
  fit(".secs", 1770); fit(".l1", 1105); $(".l2").style.fontSize = $(".l1").style.fontSize; fit(".l3", 1105); fit(".t2", 1400); fit("#perch-word", 640); fit("#calls-word", 640); fit(".tag", 846); fit(".w2 .line:last-child", 775); fit(".w3 .line:last-child", 800);
  const nameBox = $(".name").getBoundingClientRect(), rootBox = $("#root").getBoundingClientRect(), K = 1920 / rootBox.width;
  const nameRight = (nameBox.right - rootBox.left) * K;

  const film = gsap.timeline({ paused: true, defaults: { ease: "power3.out" } });
  const to = (t, d, v, at) => film.to(t, { duration: d, ...v }, at), ft = (t, d, a, b, at) => film.fromTo(t, a, { duration: d, ...b }, at);
  const bg = new Print().colors(PAPER, "#ead9b4"), sheet = new Print().colors(YEL, "#e59a00");
  await bg.start($("#bg")); await sheet.start($("#sheet"));
  const ink = (p, paper, dot, d, at, ease = "power2.inOut") => { const [pr, pg, pb] = hexRGB(paper), [ir, ig, ib] = hexRGB(dot); film.to(p, { pr, pg, pb, ir, ig, ib, duration: d || 0.001, ease }, at); };
  const setp = (p, v, at) => film.set(p, v, at);

  // Letters thrown in from a side, each through its own slot.
  const slam = (s, at, { y = 0, x = 0, r = 0, each = 0.022, d = 0.42, ease = "expo.out", from = "start", stretch = 1 } = {}) =>
    ft(C(s), d, { yPercent: y * (stretch > 1 ? stretch * 1.12 : 1), xPercent: x, rotation: r, scaleY: stretch }, { yPercent: 0, xPercent: 0, rotation: 0, scaleY: 1, ease, stagger: { each, from } }, at);
  const out = (s, at, { y = -115, x = 0, each = 0.012, d = 0.22, from = "start" } = {}) => to(C(s), d, { yPercent: y, xPercent: x, ease: "power3.in", stagger: { each, from } }, at);
  const punch = (cam, at, amt = 0.03, rot = 0) => { film.set(cam, { scale: 1 + amt, rotation: rot }, at); to(cam, 0.5, { scale: 1, rotation: 0, ease: "expo.out" }, at + 0.001); };

  // ───────── the tear: a sheet of new paper pulled across, hiding the old scene
  const tear = (at, d, { dir, paper, dot, seed, then }) => {
    ink(sheet, paper, dot, 0, at - 0.02); setp(sheet, { on: 1, mode: 1, dir, seed, edge: -1350, rough: 74, rim: 24, ...then }, at - 0.02);
    to(sheet, d, { edge: 1350, ease: "power3.inOut" }, at);
    ink(bg, paper, dot, 0, at + d); setp(bg, then, at + d); setp(sheet, { on: 0 }, at + d + 0.01);
  };
  sheet.on = 0;

  // ═════════ 1. A question (0–4)
  Object.assign(bg, { gx: 0.5, gy: 0.9, go: -0.35, gs: 0.62, cell: 15 });
  to(bg, 4, { go: 0.25, ease: "none" }, 0);
  const HOOK = "M1225,372C1225,196 1342,92 1484,92C1642,92 1742,200 1742,346C1742,470 1674,532 1600,590C1552,628 1540,660 1540,724L1540,768L1372,768L1372,700C1372,582 1416,534 1488,474C1542,428 1566,402 1566,344C1566,284 1530,248 1476,248C1416,248 1386,292 1386,356L1386,392L1225,392Z";
  const bar = (x, y, w, h) => `M${x},${y}L${x + w},${y}L${x + w},${y + h}L${x},${y + h}Z`;
  const cursor = bar(252, 440, 96, 186), hook = $("#q-hook");
  hook.setAttribute("d", cursor);
  [[0, 1], [0.62, 0], [0.8, 1]].forEach(([t, o]) => film.set(hook, { opacity: o }, t));
  to(hook, 0.24, { morphSVG: bar(252, 520, 150, 60), ease: "power2.in" }, 1.34);                       // it gathers itself
  to(hook, 0.26, { morphSVG: bar(286, -40, 62, 1160), ease: "expo.out" }, 1.58);                       // and shoots
  to(hook, 0.5, { morphSVG: { shape: HOOK, shapeIndex: "auto" }, ease: "back.out(1.25)" }, 1.98);
  ft("#q-dot", 0.46, { attr: { cy: -120 } }, { attr: { cy: 905 }, ease: "bounce.out" }, 2.12);
  slam(".l1", 2.5, { y: 118, each: 0.02 }); slam(".l2", 2.75, { x: -150, each: 0.03, from: "end" }); slam(".l3", 3.0, { y: -118, each: 0.025, from: "center" });
  punch("#s1 .cam", 2.38, 0.05, -0.7); punch("#s1 .cam", 3.0, 0.022, 0.4);
  ft("#ask", 0.5, { y: 620, rotation: 26 }, { y: 0, rotation: 0, ease: "back.out(1.7)" }, 3.05);
  to("#ask", 0.12, { rotation: -9, yoyo: true, repeat: 3, ease: "sine.inOut" }, 3.5);
  tear(3.72, 0.5, { dir: Math.PI + 0.28, paper: YEL, dot: "#eda203", seed: 3, then: { gs: 0, rx: 1330, ry: 560, rs: 0.8, cell: 15 } });

  // ═════════ 2. You aren't there (4–10)
  to([bg, sheet], 6.2, { rp: 3.6, ease: "none" }, 3.7);
  for (let i = 0; i < 12; i++) svgEl("rect", { x: 243, y: 66, width: 14, height: i % 3 ? 26 : 48, fill: INK, transform: `rotate(${i * 30} 250 250)` }, $("#ticks"));
  ft("#man", 0.55, { y: 900, rotation: 5 }, { y: 0, rotation: 0, ease: "back.out(1.35)" }, 3.98);
  slam(".you", 4.25, { y: 118 });
  film.set(["#cup", "#clock", "#moon"], { y: -2600 }, 0); [[".w1", 5.28, 6.62], [".w2", 6.5, 8.06], [".w3", 8.05, 12]].forEach(([w, a, b]) => { film.set(w, { opacity: 0 }, 0); film.set(w, { opacity: 1 }, a); film.set(w, { opacity: 0 }, b); });
  // The head pops like a cork.
  to("#man-head", 0.1, { y: 26, scaleY: 0.9, ease: "power2.in", transformOrigin: "50% 100%" }, 4.86);
  to("#man-head", 0.5, { y: -1700, x: 330, rotation: 230, scaleY: 1, ease: "power1.out" }, 4.96);
  // Lunch: a cup lands where the head was, and slops.
  ft("#cup", 0.3, { y: -1000, rotation: -14 }, { y: 0, rotation: 0, ease: "power3.in" }, 4.98);
  film.set("#cup", { transformOrigin: "45% 96%" }, 4.9); to("#cup", 0.09, { scaleY: 0.8, scaleX: 1.1, ease: "power2.out" }, 5.28); to("#cup", 0.6, { scaleY: 1, scaleX: 1, ease: "elastic.out(1.1,.35)" }, 5.37);
  ft(".steam path", 1.1, { strokeDasharray: "70 330", strokeDashoffset: 60 }, { strokeDashoffset: -330, ease: "none", stagger: 0.12 }, 5.3);
  slam(".w1", 5.28, { y: 118, stretch: 1.5, each: 0.018 }); punch("#s2 .cam", 5.28, 0.03, 0.5);
  // A meeting: a clock bowls the cup off.
  to("#cup", 0.34, { x: -2300, y: -340, rotation: -260, ease: "power2.in" }, 6.42);
  film.set("#clock", { y: 0, x: 1100, rotation: 520 }, 6.3); to("#clock", 0.5, { x: 0, rotation: 0, ease: "back.out(1.1)" }, 6.4);
  film.set(["#hand-h", "#hand-m"], { svgOrigin: "250 250" }, 3.7);
  ft("#hand-m", 1.7, { rotation: -20 }, { rotation: 1420, ease: "power2.in" }, 6.3); ft("#hand-h", 1.7, { rotation: 40 }, { rotation: 160, ease: "power2.in" }, 6.3);
  out(".w1", 6.34, { y: 0, x: -118, d: 0.2 }); slam(".w2", 6.5, { x: 118, each: 0.02, from: "start" }); punch("#s2 .cam", 6.5, 0.026, -0.5);
  // Asleep: the light goes, the moon comes up out of his collar.
  to("#clock", 0.36, { y: 900, rotation: 60, ease: "power3.in" }, 7.8);
  ink(bg, INK, "#3a3024", 0.28, 7.82); to(bg, 0.3, { rs: 0, lx: 1330, ly: 300, lr: 900, ls: 0.95, cell: 13 }, 7.82); to(".you .c", 0.28, { color: PAPER, ease: "none" }, 7.82);
  film.set("#moon", { y: 620, scale: 0.8 }, 7.8); to("#moon", 0.95, { y: 0, scale: 1, rotation: -8, ease: "power4.out" }, 8.0);
  out(".w2", 7.8, { y: 116, d: 0.2 }); slam(".w3", 8.05, { y: 118, each: 0.05, d: 0.9, ease: "power4.out" });
  film.fromTo("#man-body", { rotation: 0, transformOrigin: "50% 100%" }, { rotation: 1.6, duration: 0.8, yoyo: true, repeat: 1, ease: "sine.inOut" }, 8.3); // he snores
  // Speed ramp: slow drift, then into the moon.
  film.set("#s2 .cam", { transformOrigin: "1488px 312px" }, 8.6); to("#s2 .cam", 0.7, { scale: 1.07, ease: "sine.in" }, 8.8); to("#s2 .cam", 0.62, { scale: 6.4, rotation: 7, ease: "expo.in" }, 9.4);

  // ═════════ 3. What it cost (10–15)
  const W = DATA.waits, H = 820 / Math.max(...W), top5 = W.map((v, i) => [v, i]).sort((a, b) => b[0] - a[0]).slice(0, 5).map((x) => x[1]).sort((a, b) => a - b);
  const step = 1880 / W.length, bars = W.map((v, i) => { const b = el("b", top5.includes(i) ? "p" : "", $("#bars")); b.style.left = 20 + i * step + "px"; b.style.height = Math.max(3, v * H) + 10 + "px"; return b; });
  film.set("#s2", { opacity: 1 }, 3.7); film.set("#s2", { opacity: 0 }, 10.01);
  setp(bg, { lx: 610, ly: 330, lr: 1050, ls: 0.9 }, 10);
  ft("#moon0", 0.62, { scale: 6.02, rotation: -1, x: 877, y: -23 }, { scale: 1, rotation: -8, x: 0, y: 0, ease: "expo.out" }, 10.02);  // match cut: the same moon is now a nought
  to("#moon0", 4, { rotation: -22, ease: "none" }, 10.64);
  ft(".three", 0.4, { xPercent: -160, rotation: -14 }, { xPercent: 0, rotation: 0, ease: "back.out(1.4)" }, 10.4); slam(".hours", 10.5, { y: 118, each: 0.04 }); slam(".waited", 11.4, { x: -118, each: 0.016 });
  punch("#s3 .cam", 10.5, 0.03, -0.4);
  // the bars go up in the order they happened, faster and faster
  const when = (i) => 11.1 + 2.3 * (1 - (1 - i / W.length) ** 0.52) * 1.0;
  bars.forEach((b, i) => ft(b, 0.34, { scaleY: 0 }, { scaleY: 1, ease: top5.includes(i) ? "back.out(1.6)" : "power3.out" }, when(i)));
  ft("#tally", 0.3, { clipPath: "inset(0 100% 0 0)" }, { clipPath: "inset(0 0% 0 0)", ease: "power2.inOut" }, 11.0);
  const sum = []; W.reduce((a, v, i) => (sum[i] = a + v), 0);

  // The tallest thin out into telegraph poles; everything else sinks; the night lifts.
  const POLE = [250, 1020, 1790, 2560, 3330], TOP = 220;
  const rest = bars.filter((_, i) => !top5.includes(i));
  to(rest, 0.4, { scaleY: 0, ease: "power3.in", stagger: { each: 0.002, from: "random" } }, 14.1);
  top5.forEach((i, n) => { const b = bars[i], x = 20 + i * step; to(b, 0.85, { x: POLE[n] - 13 - x, width: 26, height: 1090 - TOP, backgroundColor: INK, ease: "expo.inOut" }, 14.15 + n * 0.04); });
  to(".three", 0.4, { y: 1100, rotation: -30, ease: "power2.in" }, 14.05); out(".hours", 14.05, { y: 118 }); out(".waited", 14.1, { x: 118, y: 0 }); to("#tally", 0.2, { clipPath: "inset(0 0% 0 100%)", ease: "power2.in" }, 14.1);
  to("#moon0", 0.9, { x: 1300, y: 1200, ease: "power2.in" }, 14.05);
  ink(bg, BLUE, "#7fb1c6", 0.8, 14.3); to(bg, 0.8, { lx: 1500, ly: 1150, lr: 1300, ls: 1, cell: 16 }, 14.3);

  // ═════════ 4. Birds on the wire (15–21)
  const svg = $("#poles"), arms = POLE.flatMap((x) => [[x, 282, 250], [x, 380, 190]]).map(([x, y, w]) => svgEl("rect", { class: "post", x: x - w / 2, y: y - 9, width: w, height: 18 }, svg));
  ft(arms, 0.34, { scaleX: 0, transformOrigin: "50% 50%" }, { scaleX: 1, ease: "back.out(2.4)", stagger: 0.025 }, 14.95);
  const pins = POLE.flatMap((x) => [-112, -62, 62, 112].map((d) => svgEl("rect", { class: "post", x: x + d - 6, y: 254, width: 12, height: 20 }, svg))); ft(pins, 0.2, { scaleY: 0, transformOrigin: "50% 100%" }, { scaleY: 1, stagger: 0.006 }, 15.15);
  // three wires a span; the front one carries the birds
  const spans = [-520, ...POLE, 4100].slice(0, -1).map((x, n) => ({ a: x, b: [...POLE, 4100][n], s: 66, k: 0, w: [svgEl("path", {}, svg), svgEl("path", {}, svg), svgEl("path", {}, svg)] }));
  spans.forEach((s, n) => to(s, 0.5, { k: 1, ease: "power2.inOut" }, 15.1 + n * 0.13));
  to("#s3 .cam", 1.75, { x: -1640, ease: "expo.inOut" }, 14.75); to("#s3 .cam", 4.4, { x: -1760, ease: "none" }, 16.5);
  const flock = (parent, list) => list.map((b) => { const c = el("div", "cut", parent), i = el("i", "", c), g = el("img", "", i); g.src = `assets/cut/${b.src}.png`; g.alt = ""; c.style.width = b.w + "px"; return { ...b, c, k: 0, hop: 0, tilt: 0, h: b.w * b.ratio }; });
  const birds = flock($("#flock"), [
    { src: "bird-1", name: "Claude Code", span: 3, u: 0.3, w: 390, ratio: 322 / 573, fx: 0.58, fy: 0.95, at: 16.5, from: [-900, -500] },
    { src: "bird-3", name: "Codex", span: 3, u: 0.79, w: 400, ratio: 333 / 662, fx: 0.34, fy: 0.82, at: 17.0, from: [900, -560] },
    { src: "bird-2", name: "Gemini", span: 4, u: 0.27, w: 330, ratio: 585 / 609, fx: 0.42, fy: 0.95, at: 17.5, from: [-500, -700] },
    { src: "bird-4", name: "Cursor", span: 4, u: 0.68, w: 400, ratio: 431 / 711, fx: 0.26, fy: 0.66, at: 18.0, from: [1000, -400] },
  ]);
  birds.forEach((b) => {
    b.tag = el("div", "tag-paper", $("#flock")); b.tag.textContent = b.name;
    to(b, 0.62, { k: 1, ease: "power2.in" }, b.at - 0.62);
    const s = spans[b.span]; to(s, 0.09, { s: 118, ease: "power2.out" }, b.at); to(s, 0.41, { s: 74, ease: "elastic.out(1.2,.3)" }, b.at + 0.09);
    ft(b.tag, 0.6, { scale: 0, rotation: -40 }, { scale: 1, rotation: 0, ease: "elastic.out(1,.5)" }, b.at + 0.08);
    ft(b, 0.3, { tilt: -16 }, { tilt: 0, ease: "back.out(3)" }, b.at);
  });
  slam(".t1", 18.5, { y: 118, each: 0.03 }); slam(".t2", 19.0, { y: 118, stretch: 1.8, each: 0.028, d: 0.5 }); punch("#s3 .cam", 19.0, 0.0001);
  const buzz = { a: 0 }; to(buzz, 1, { a: 1, ease: "power2.in" }, 20.0);
  birds.forEach((b, n) => to(b, 0.09, { hop: 34, yoyo: true, repeat: 1, ease: "power2.out" }, 20.02 + n * 0.09));
  film.set("#s3 .cam", { transformOrigin: "2560px 420px" }, 19.5); to("#s3 .cam", 0.45, { scale: 1.5, ease: "expo.in" }, 20.55);

  // ═════════ 5. It rings (21–25)
  ink(bg, RED, "#c9300d", 0, 21); setp(bg, { ls: 0, gs: 0, wx: 985, wy: 205, ws: 0.95, wp: 0, cell: 17, ang: 0.3 }, 21);
  const ring = { on: 0 }, row = { x: 0 };
  [[21, 0.95], [22.5, 0.95]].forEach(([t, d]) => {
    film.set(ring, { on: 1 }, t); film.set(ring, { on: 0 }, t + d);
    to(row, d, { x: "+=560", ease: "power1.out" }, t); to(row, 1.5 - d, { x: "+=26", ease: "none" }, t + d);
    to(bg, d, { wp: "+=22", ease: "power1.out" }, t); to(bg, 1.5 - d, { wp: "+=1.2", ease: "none" }, t + d);
    punch("#s5 .cam", t, 0.07, t < 22 ? 1.2 : -1.2);
  });
  ft("#phone", 0.36, { scale: 1.9, y: 260 }, { scale: 0.73, y: 0, ease: "expo.out" }, 21);
  film.set("#dial", { rotation: 0 }, 21); to("#dial", 0.3, { rotation: 210, ease: "power2.out" }, 21.98); to("#dial", 0.42, { rotation: 0, ease: "none" }, 22.3);
  const lines = $$("#rows .line"); ft(lines, 0.3, { scaleY: 0, transformOrigin: "50% 100%" }, { scaleY: 1, ease: "expo.out", stagger: 0.05 }, 21.02);
  to(lines, 0.24, { scaleY: 0, ease: "expo.in", stagger: 0.03 }, 23.4); 
  slam("#perch-word", 23.62, { x: -118, each: 0.03, from: "end" }); slam("#calls-word", 23.8, { x: 118, each: 0.03 }); punch("#s5 .cam", 23.62, 0.04);
  to(bg, 1.4, { wp: "+=9", ease: "none" }, 23.5);
  to("#dial", 1.5, { rotation: 740, ease: "power3.in" }, 23.55);
  film.set("#s5 .cam", { transformOrigin: "1005px 877px" }, 24.13); to("#s5 .cam", 0.75, { scale: 4.6, ease: "expo.in" }, 24.14);
  ink(sheet, PAPER, "#ecdcb9", 0, 24.4); setp(sheet, { on: 1, mode: 2, cx: 1005, cy: 877, edge: -60, rough: 60, rim: 22, seed: 8, ls: 0, rs: 0, ws: 0, gx: -0.6, gy: 0.8, go: -0.2, gs: 0.6, cell: 15, ang: 0.5 }, 24.4);
  to(sheet, 0.5, { edge: 1450, ease: "power3.in" }, 24.45);

  film.set("#s5", { opacity: 1 }, 20.9); film.set("#s5", { opacity: 0 }, 24.96); // the paper has covered it

  // ═════════ 6. The conversation (25–33)
  // Under everything now: her paper. The sheet becomes the other speaker's half, and is pushed about by whoever talks.
  ink(bg, PAPER, "#ecdcb9", 0, 24.96); setp(bg, { ws: 0, ls: 0, rs: 0, gx: -0.6, gy: 0.8, go: -0.2, gs: 0.6, cell: 15, ang: 0.5 }, 24.96);
  ink(sheet, RED, "#d4350f", 0, 24.98); setp(sheet, { mode: 1, dir: Math.PI + 0.1, edge: -1400, rough: 86, rim: 24, seed: 5, gx: 0.6, gy: 0.7, go: -0.3, gs: 0.75 }, 24.98);
  const half = (e, at, d = 0.42) => to(sheet, d, { edge: e, ease: "back.out(1.15)" }, at);
  half(-250, 25.02, 0.5); to(sheet, 8, { seed: 5.5, ease: "none" }, 25);
  ft("#agent", 0.5, { x: -760, rotation: -18 }, { x: 0, rotation: 0, ease: "back.out(1.4)" }, 24.98); ft("#man2", 0.5, { x: 940, rotation: 6 }, { x: 0, rotation: 0, ease: "back.out(1.3)" }, 25.06);
  const V = { quick: 25.6, where: 26.62, answer: 28.55, gotit: 30.6, done: 35.6, hello: 0.12, there: 0.84, pickup: 25.06, bye: 31.22 };
  const words = (s, at, starts, how) => $$(s + " span").forEach((w, i) => film.fromTo(w, how(i), { x: 0, y: 0, scale: 1, scaleY: 1, rotation: 0, opacity: 1, duration: 0.24, ease: "back.out(2)" }, at + starts[i]));
  const gone = (s, at) => { to(s + " span", 0.18, { y: -60, scaleY: 0, ease: "power3.in", stagger: 0.012 }, at); };
  film.set($$(".say span"), { opacity: 0 }, 24.7); film.set("#s6", { opacity: 0 }, 24.69); film.set("#s6", { opacity: 1 }, 24.97);
  words(".a1", V.quick, [0.02, 0.32], () => ({ scaleY: 0.05, y: 0, opacity: 1 })); gone(".a1", 26.42);
  words(".a2", V.where, [0.02, 0.21, 0.48, 0.66, 0.83, 0.92], (i) => ({ scaleY: 0.05, rotation: i % 2 ? 6 : -6, opacity: 1 })); gone(".a2", 28.2);
  half(330, 28.4); to("#man2", 0.5, { x: 150, y: 215, ease: "expo.out" }, 28.38); to("#agent", 0.4, { x: -190, ease: "expo.out" }, 28.4);
  words(".human", V.answer, [0.02, 0.07, 0.35, 0.66, 0.78, 1.0], (i) => ({ x: 90, rotation: 12, scale: 0.4, opacity: 1 })); gone(".human", 30.36);
  half(-420, 30.5); to("#man2", 0.5, { x: 250, y: 60, ease: "expo.out" }, 30.5); to("#agent", 0.4, { x: 0, ease: "back.out(2)" }, 30.5);
  words(".a3", V.gotit, [0.02, 0.28], () => ({ scaleY: 0.05, scale: 1.2, opacity: 1 })); punch("#s6 .cam", V.gotit + 0.28, 0.03, 0.5);
  // the bird goes back to work, down the wire; he tips his hat
  to("#agent", 0.16, { y: 26, rotation: 8, ease: "power2.out" }, 31.5); to("#agent", 0.5, { x: 2300, y: -520, rotation: -22, ease: "power2.in" }, 31.66);
  ft("#man2-head", 0.25, { rotation: 0, transformOrigin: "45% 90%" }, { rotation: 11, ease: "back.out(2)", yoyo: true, repeat: 1, repeatDelay: 0.18 }, 31.7);
  gone(".a3", 32.2); film.set("#agent", { opacity: 1 }, 24.98); film.set("#agent", { opacity: 0 }, 32.3);
  to("#s6 .cam", 0.42, { x: -2300, ease: "power3.in" }, 32.42); to(sheet, 0.42, { edge: 1500, ease: "power3.in" }, 32.36);
  
  // ═════════ 7. What it cost this time (33–37.5)
  ink(bg, YEL, "#eda203", 0, 32.8); setp(bg, { gs: 0.75, gx: 0.2, gy: 1, go: -0.3 }, 32.8); setp(sheet, { on: 0 }, 32.84); film.set("#s6", { opacity: 0 }, 32.84);
  film.set("#s7", { opacity: 0 }, 32.6); film.set("#s7", { opacity: 1 }, 32.84);
  W.forEach((v, i) => { const b = el("b", "", $("#bars2")); b.style.left = 20 + i * 15 + "px"; b.style.height = Math.max(3, v * H) + "px"; });
  ft("#s7 .cam", 0.5, { x: 2100 }, { x: 0, ease: "expo.out" }, 32.84);
  slam(".that", 33.1, { y: 118, each: 0.028 });
  to("#sliver", 0.1, { scaleY: 3.2, transformOrigin: "50% 100%", yoyo: true, repeat: 3, ease: "sine.inOut" }, 33.62);
  ft("#point path", 0.3, { strokeDashoffset: 1 }, { strokeDashoffset: 0, ease: "power2.inOut", stagger: 0.2 }, 33.3); film.set("#point", { opacity: 1 }, 32.6); film.set("#point", { opacity: 0 }, 33.98);
  to("#zoom", 0.72, { scale: 46, ease: "expo.in" }, 33.9); out(".that", 34.2, { y: -118, d: 0.2 }); film.set(".that", { opacity: 1 }, 32.6); film.set(".that", { opacity: 0 }, 34.56);
  film.set("#block", { clipPath: "inset(1073px 128px 0px 1780px)" }, 32.6); film.set("#block", { opacity: 0 }, 32.6); film.set("#block", { opacity: 1 }, 34.3);
  ft("#block", 0.34, { clipPath: "inset(760px 60px 0px 1590px)" }, { clipPath: "inset(0px 0px 0px 0px)", ease: "expo.inOut" }, 34.3);
  film.set("#block", { opacity: 0 }, 32.6);
  slam(".secs", 34.56, { y: 118, stretch: 1.6, each: 0.024, d: 0.46 }); punch("#s7 .cam", 34.6, 0.05, -0.6);
  to(".secs", 0.4, { y: -228, ease: "expo.inOut" }, 35.2);
  // the real reply, slapped on the desk
  ft("#reply", 0.3, { y: 1250, rotation: 14, scale: 1.2 }, { y: 340, rotation: -3.4, scale: 1, ease: "power4.out" }, 35.36); to("#reply", 2, { rotation: -2.2, y: 326, ease: "none" }, 35.68);
  film.set("#ask2", { y: 1200 }, 32.6); ft("#ask2", 0.5, { y: 1100, rotation: 30 }, { y: 330, rotation: 6, ease: "back.out(1.6)" }, 35.72); to("#ask2", 0.12, { rotation: -6, yoyo: true, repeat: 5, ease: "sine.inOut" }, 36.3);
  ft("#stamp", 0.16, { scale: 3.4, opacity: 0, rotation: -2 }, { scale: 1, opacity: 1, rotation: -9, ease: "power4.in" }, 36.34); punch("#s7 .cam", 36.5, 0.035, 0.8);

  // ═════════ 8. perch. (37.5–43)
  const N = { w: 2300, h: -40, on: 1 }; // the notch, as a slab that first covers everything
  to(N, 0.3, { h: 1180, ease: "power4.in" }, 37.42);
  ink(bg, PAPER, "#ecdcb9", 0, 37.76); setp(bg, { gs: 0.7, gx: -0.4, gy: 1, go: -0.4, cell: 15 }, 37.76); to(bg, 5, { go: 0.1, ease: "none" }, 37.8);
  film.set("#s7", { opacity: 0 }, 37.76);
  to(N, 0.62, { h: 118, w: 470, ease: "expo.inOut" }, 37.82);
  const wires = { k: 0, s: 40 }; to(wires, 0.4, { k: 1, ease: "power2.out" }, 38.3); ft(wires, 1.4, { s: 150 }, { s: 46, ease: "elastic.out(1.2,.28)" }, 38.42);
  const last = flock($("#flock2"), [
    { src: "bird-1", side: 0, u: 0.5, w: 270, ratio: 322 / 573, fx: 0.58, fy: 0.95, at: 38.75, from: [-700, -300] },
    { src: "bird-2", side: 1, u: 0.77, w: 180, ratio: 585 / 609, fx: 0.42, fy: 0.95, at: 39.0, from: [500, -400] },
    { src: "bird-4", side: 1, u: 0.3, w: 270, ratio: 431 / 711, fx: 0.26, fy: 0.66, at: 39.25, from: [800, -200] },
  ]);
  last.forEach((b, n) => { to(b, 0.5, { k: 1, ease: "power2.in" }, b.at - 0.5); to(wires, 0.08, { s: 80 }, b.at); to(wires, 0.5, { s: 46, ease: "elastic.out(1.1,.3)" }, b.at + 0.08); to(b, 0.1, { hop: 22, yoyo: true, repeat: 1, ease: "power2.out" }, 40.75 + n * 0.5); });
  slam(".name", 39.5, { y: 112, stretch: 1.5, each: 0.055, d: 0.62 });
  // the dot of the question drops out of the notch, hangs there a moment, and ends the sentence
  const orb = { x: 960, y: 40, r: 52, q: 1 }, endX = nameRight + 62, endY = 243 + 640 * 0.95 * 0.5 + 640 * 0.36 - 8;
  to(orb, 0.4, { y: 196, ease: "back.out(2.2)" }, 38.5);
  to(orb, 0.42, { x: endX, ease: "none" }, 39.62); to(orb, 0.42, { y: endY, ease: "power2.in" }, 39.62);
  to(orb, 0.07, { q: 0.62, ease: "power2.out" }, 40.04); to(orb, 0.5, { q: 1, ease: "elastic.out(1.2,.35)" }, 40.11); punch("#s8 .cam", 40.04, 0.02, 0.3);
  slam(".tag", 40.5, { y: 118, each: 0.018 }); ft(".mac", 0.4, { clipPath: "inset(0 100% 0 0)" }, { clipPath: "inset(0 0% 0 0)", ease: "power2.inOut" }, 40.75);
  to("#s8 .cam", 2.6, { scale: 1.018, ease: "none" }, 40.6);

  // ───────── what is worked out for each frame
  const cuts = $$(".cut > i"), grains = [0, 1, 2, 3].map((i) => `url(assets/cut/grain-${i}.png)`), grain = $("#grain");
  const quad = (a, c, b, u) => (1 - u) ** 2 * a + 2 * (1 - u) * u * c + u * u * b;
  const seat = (b, x, y, t) => { // a bird: in the air, then on the wire
    const f = 1 - b.k, flap = b.k < 1 ? (Math.floor(t * 14) % 2 ? 0.78 : 1.06) : 1;
    b.c.style.transformOrigin = `${b.fx * 100}% ${b.fy * 100}%`; b.c.style.opacity = b.k > 0 ? 1 : 0;
    b.c.style.transform = `translate(${x - b.fx * b.w + b.from[0] * f}px,${y - b.fy * b.h + b.from[1] * f - Math.sin(f * 3.1) * 40 - b.hop}px) rotate(${b.tilt + f * 22 * Math.sign(b.from[0])}deg) scaleY(${flap})`;
  };
  const talk = [["quick", 0], ["where", 0], ["answer", 1], ["gotit", 0], ["pickup", 1], ["bye", 1]];
  const said = (t, k) => DATA.voice[k][Math.floor((t - V[k]) * 60)] ?? 0;
  const loud = (t, who) => { let v = 0; for (const [k, w] of talk) if (w === who) { const a = DATA.voice[k], i = (t - V[k]) * 60; if (i >= 0 && i < a.length) v = Math.max(v, a[Math.floor(i)]); } return v; };

  function draw(t) {
    // printed paper is never quite still: the pieces shift a hair, eight times a second
    const beat = Math.floor(t * 8);
    cuts.forEach((c, i) => { c.style.transform = `translate(${(hash(beat + i * 17) - 0.5) * 2.4}px,${(hash(beat * 3 + i * 7) - 0.5) * 2.4}px) rotate(${(hash(beat * 7 + i * 31) - 0.5) * 0.9}deg)`; });
    const g = Math.floor(t * 24); grain.style.backgroundImage = grains[g % 4]; grain.style.backgroundPosition = `${Math.floor(hash(g) * 600)}px ${Math.floor(hash(g + 5) * 600)}px`;
    // the cursor is who is speaking: it opens with the voice
    { const v = t < 1.34 ? Math.max(said(t, "hello"), said(t, "there")) : 0; hook.style.transformOrigin = "300px 533px"; hook.style.transform = $("#q-shadow").style.transform = v ? `scale(${1 - v * 0.1},${1 + v * 0.75})` : "none"; $("#q-shadow").style.transformOrigin = "300px 533px"; }
    if (t < 4.6) { $("#q-shadow").setAttribute("d", hook.getAttribute("d")); $("#q-shadow").setAttribute("transform", "translate(9 12)"); $("#q-shadow").style.opacity = hook.style.opacity; }
    if (t >= 10 && t < 21.1) {
      let n = 0; while (n < W.length && when(n) + 0.05 <= t) n++;
      $("#tally-n").textContent = n; $("#tally-h").textContent = n ? (sum[n - 1] / 60).toFixed(1) : "0.0";
      const shake = buzz.a * (Math.floor(t * 60) % 2 ? 1 : -1) * 13;
      spans.forEach((s) => s.w.forEach((p, j) => { const y0 = [254, 254, 371][j], dx = [-112, 112, -80][j], x0 = s.a + dx, x1 = s.b + dx, sag = (j === 0 ? s.s : 78 + j * 10) + (j === 0 ? shake : shake * 0.4);
        const e = x0 + (x1 - x0) * s.k; if (s.k <= 0) return p.setAttribute("d", ""); let d = `M${x0},${y0}`; for (let i = 1; i <= 24; i++) { const u = s.k * i / 24; d += `L${lerp(x0, x1, u).toFixed(1)},${quad(y0, y0 + sag * 2, y0, u).toFixed(1)}`; } p.setAttribute("d", d); }));
      birds.forEach((b) => { const s = spans[b.span], x = lerp(s.a - 112, s.b - 112, b.u), y = quad(254, 254 + (s.s + shake) * 2, 254, b.u); seat(b, x, y, t);
        b.tag.style.left = x - 70 + "px"; b.tag.style.top = y + 34 + "px"; });
    }
    if (t >= 21 && t < 25.4) {
      lines.forEach((l, i) => { gsap.set(l, { x: (i % 2 ? -1 : 1) * row.x + (i % 2 ? 260 : -1250) }); });
      const j = ring.on ? 1 : 0, f = Math.floor(t * 30); $("#phone-pic").style.transform = `rotate(${j * (f % 2 ? 1.7 : -1.7)}deg) translate(${j * (hash(f) - 0.5) * 16}px,${j * (hash(f + 9) - 0.5) * 16}px)`;
      $("#dial").style.marginLeft = j * (hash(f) - 0.5) * 12 + "px";
    }
    if (t >= 24.6 && t < 33.3) {
      const ax = gsap.getProperty("#agent", "x"), mx = gsap.getProperty("#man2", "x"), my = gsap.getProperty("#man2", "y");
      const x0 = 441 + Math.min(0, ax), y0 = 740, x1 = 1278 + mx, y1 = 566 + my, M = 150; let d = `M-60,790Q${x0 - 190},${y0 + 26} ${x0},${y0}`;
      for (let i = 1; i <= M; i++) { const u = i / M, win = Math.sin(Math.PI * u) ** 0.55, a = loud(t - u * 0.16, 0) * 1.0, h = loud(t - (1 - u) * 0.16, 1);
        const wav = Math.sin(u * 74 - t * 46) * 0.7 + Math.sin(u * 131 - t * 61) * 0.3, wav2 = Math.sin(u * 58 + t * 40) * 0.72 + Math.sin(u * 97 + t * 57) * 0.28;
        d += `L${lerp(x0, x1, u).toFixed(1)},${(lerp(y0, y1, u) + 54 * Math.sin(Math.PI * u) + win * 118 * (a * wav + h * wav2)).toFixed(1)}`; }
      $("#wire").setAttribute("d", d); $("#wire-under").setAttribute("d", d); $("#wire-under").setAttribute("transform", "translate(6 11)");
    }
    // the whip pan smears sideways, as much as the camera is moving
    [["#s6 .cam", 32.4, 32.84], ["#s7 .cam", 32.84, 33.4]].forEach(([c, a, b], i) => {
      const cam = $(c), on = t >= a && t < b, pos = (x) => i ? 2100 * 2 ** (-10 * clamp((x - 32.84) / 0.5)) : 2300 * clamp((x - 32.42) / 0.42) ** 3, v = on ? Math.abs(pos(t + 0.008) - pos(t - 0.008)) : 0;
      if (v > 4) $("#whip feGaussianBlur").setAttribute("stdDeviation", `${Math.min(70, v * 0.32).toFixed(1)} 0`);
      cam.style.filter = v > 4 ? "url(#whip)" : "none";
    });
    if (t >= 37.3) {
      const x0 = 960 - N.w / 2, x1 = 960 + N.w / 2, h = N.h, r = Math.min(44, Math.max(1, h / 2)), k = 24;
      $("#notch").setAttribute("d", h > 2 ? `M${x0 - k},-2Q${x0},-2 ${x0},${k}L${x0},${h - r}Q${x0},${h} ${x0 + r},${h}L${x1 - r},${h}Q${x1},${h} ${x1},${h - r}L${x1},${k}Q${x1},-2 ${x1 + k},-2Z` : "");
      const L = [[-60, 210], [x0 + 6, 74]], R = [[x1 - 6, 74], [1980, 190]];
      [[L, "#wl"], [R, "#wr"]].forEach(([p, id]) => { const [a, b] = id === "#wl" ? [p[1], p[0]] : p; let d = `M${a}`; for (let i = 1; i <= 30; i++) { const u = wires.k * i / 30; d += `L${lerp(a[0], b[0], u).toFixed(1)},${quad(a[1], (a[1] + b[1]) / 2 + wires.s * 2, b[1], u).toFixed(1)}`; } $(id).setAttribute("d", wires.k > 0 ? d : ""); });
      last.forEach((b) => { const [p, q] = b.side ? R : L; seat(b, lerp(p[0], q[0], b.u), quad(p[1], (p[1] + q[1]) / 2 + wires.s * 2, q[1], b.u), t); });
      const o = $("#orb"); o.style.left = o.style.top = "0"; o.style.opacity = t > 38.45 ? 1 : 0; o.style.transform = `translate(${orb.x - 52}px,${orb.y - 52 + (1 - orb.q) * 52}px) scale(${2 - orb.q},${orb.q})`;
    }
    bg.draw(t); sheet.draw(t);
  }

  // One tween drives the film, so that any seek, in any direction, first settles every move and then draws.
  // From rest each time: overlapping moves on one property then come out the same whichever frame came before.
  film.time(43); film.time(0);
  const clock = { v: 0, get t() { return this.v; }, set t(x) { this.v = x; film.time(x, true); draw(x); } };
  const tl = gsap.timeline({ paused: true }); tl.fromTo(clock, { t: 0 }, { t: 43, duration: 43, ease: "none" }, 0);
  draw(0);
  window.__film = { film, draw, birds, spans };
  window.__timelines["main"] = tl; window.__hfForceTimelineRebind?.();
})();

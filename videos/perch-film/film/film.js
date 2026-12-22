// Perch: they live in the notch. Choreography. All times are film seconds; 120 BPM, so a beat is 0.5.
(async () => {
  const $ = (s) => document.querySelector(s), $$ = (s) => [...document.querySelectorAll(s)];
  const PAPER = "#f8f0dd", INK = "#17130f", RED = "#f0421c", YEL = "#f7b915", BLUE = "#9cc7d8";
  await Promise.all(["400px 'League Gothic'", "italic 900 200px Fraunces", "500 32px 'IBM Plex Mono'"].map((f) => document.fonts.load(f)));

  // ───────── helpers
  const hash = (n) => { const x = Math.sin(n * 127.1 + 11.7) * 43758.5453; return x - Math.floor(x); };
  const lerp = (a, b, k) => a + (b - a) * k, clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
  const el = (tag, cls, parent) => { const e = document.createElement(tag); if (cls) e.className = cls; parent.appendChild(e); return e; };
  const split = (e) => { const s = e.textContent; e.textContent = ""; e.setAttribute("aria-label", s); for (const ch of s) { const m = el("span", "m", e), c = el("span", "c", m); c.textContent = ch === " " ? "\u00a0" : ch; } };

  // ───────── the desk: windows cut from paper, on a table 2880 × 1620
  const win = (parent, kind, x, y, w, h, r, seed = 1) => {
    const c = el("div", "win", parent), i = el("i", "", c), p = el("div", "sheetp", i), n = el("div", "pane", p); Object.assign(c.style, { left: x + "px", top: y + "px", width: w + "px" }); p.style.height = h + "px";
    const dark = kind === "terminal", tint = { terminal: INK, browser: "#f6efe0", editor: BLUE, chat: YEL, note: RED }[kind], fg = dark || kind === "note" ? "#f6efe0" : INK; n.style.background = tint;
    const top = el("div", "top", n); if (dark) top.style.background = "#4a4036"; [18, 44, 70].forEach((q) => { el("b", "", top).style.left = q + "px"; });
    if (dark) { const cmd = el("div", "cmd", n); cmd.style.cssText = `top:78px;color:${fg};font-size:${Math.round(w / 21)}px`; cmd.textContent = ["$ npm test", "$ git push", "$ claude", "$ codex", "$ npm run dev"][seed % 5]; }
    for (let k = 0, q = dark ? 78 + w / 13 : 84; q < h - 60; k++, q += 36) { if (hash(seed * 9 + k) < 0.14) continue; const b = el("div", "ln", n), ind = kind === "editor" ? Math.floor(hash(seed + k * 3) * 3) * 44 : 0; b.style.cssText = `left:${30 + ind}px;top:${q}px;width:${(0.22 + 0.58 * hash(seed * 5 + k)) * (w - 90 - ind)}px;background:${hash(seed * 3 + k) > 0.86 ? (kind === "note" ? INK : RED) : fg};opacity:${kind === "note" ? 1 : 0.82}`; }
    gsap.set(c, { rotation: r }); return c;
  };
  const pic = (parent, src, x, y, w) => { const c = el("div", "cut", parent), g = el("img", "", el("i", "", c)); g.src = `assets/cut/${src}.png`; g.alt = ""; Object.assign(c.style, { left: x + "px", top: y + "px", width: w + "px" }); return c; };
  const word = (text, x, y, r) => { const e = el("div", "word", desk); e.textContent = text; e.style.left = x + "px"; e.style.top = y + "px"; e.dataset.r = r; return e; };
  const desk = $("#desk");
  const wA = win(desk, "terminal", 330, 470, 940, 600, -3, 2), bA = pic(desk, "bird-1", 640, 185, 520), tA = word("ALL DONE!", 560, 790, -4);
  const wB = win(desk, "browser", 1700, 330, 900, 560, 2.5, 4), bB = pic(desk, "bird-3", 1920, 105, 560), tB = word("I’M STUCK.", 1960, 660, 3);
  const wC = win(desk, "editor", 980, 1010, 960, 560, -1.6, 7), bC = pic(desk, "bird-2", 1190, 650, 420), tC = word("CAN I RUN THIS?", 1130, 1330, -2);
  const more = [["chat", 40, 60, 560, 380, 7], ["browser", 1220, 40, 560, 390, -5], ["note", 2380, 60, 420, 360, 8], ["terminal", 60, 1120, 620, 420, 5], ["chat", 2060, 1010, 640, 460, -6], ["note", 640, 1180, 380, 330, -9], ["terminal", 2300, 640, 560, 420, 6], ["editor", -60, 640, 480, 400, -7], ["browser", 760, 20, 520, 340, 4], ["note", 1780, 900, 330, 300, 11], ["editor", 1330, 420, 520, 420, -8], ["terminal", 1760, 1280, 600, 380, 4], ["chat", 400, 860, 460, 340, 9], ["browser", 2480, 1180, 460, 420, -4]].map((a, i) => win(desk, ...a, 11 + i));
  // the ransom note
  const tones = [[RED, PAPER], [PAPER, INK], [YEL, INK], [INK, PAPER], [BLUE, INK]], ransom = [..."EVERYWHERE."].map((ch, i) => { const b = el("b", "", $("#ransom")), [p, k] = tones[(i * 3 + 1) % 5]; b.textContent = ch; b.style.cssText = `left:${108 + i * 156}px;top:${520 + (hash(i + 2) - 0.5) * 70}px;width:${148 + hash(i) * 22}px;height:${290 + hash(i + 5) * 34}px;background:${p};color:${k}`; b.dataset.r = (hash(i + 9) - 0.5) * 15; return b; });

  for (let r = 0; r < 4; r++) { const l = el("div", "line", $("#rows")); l.textContent = "RING ".repeat(12).trim(); l.style.top = r * 276 - 18 + "px"; }
  const editor = win($("#editor-spot"), "editor", 80, 590, 700, 440, -3, 21), editorName = el("div", "tag-paper", $("#editor-spot")); editorName.textContent = "VS Code"; Object.assign(editorName.style, { left: "470px", top: "930px" });
  await Promise.all($$("img").map((i) => i.decode().catch(() => {})));
  $$("[data-split]").forEach(split);
  const C = (s) => $$(s + " .c");
  const fit = (s, width) => { const e = $(s), w = e.scrollWidth || e.getBoundingClientRect().width; e.style.fontSize = parseFloat(getComputedStyle(e).fontSize) * width / w + "px"; };
  fit("#w-done", 560); fit("#w-stuck", 560); fit("#w-wait", 560); fit("#w-you", 560); fit(".live1", 1180); fit(".live2", 1740); fit("#t-hover", 1740); fit(".back1", 1290); fit(".back2", 1270);
  $(".ev1").style.fontSize = "340px"; fit(".ev2", 1030); fit(".ev3", 1130); fit(".el2", 960); fit(".cont", 1760); fit(".ch1", 1290); fit("#even", 590); fit("#even2", 590); fit("#call", 610); fit(".tag", 1390);
  const nameBox = $(".name").getBoundingClientRect(), rootBox = $("#root").getBoundingClientRect(), K = 1920 / rootBox.width, nameRight = (nameBox.right - rootBox.left) * K;

  const film = gsap.timeline({ paused: true, defaults: { ease: "power3.out" } });
  const to = (t, d, v, at) => film.to(t, { duration: d, ...v }, at), ft = (t, d, a, b, at) => film.fromTo(t, a, { duration: d, ...b }, at), set = (t, v, at) => film.set(t, v, at);
  const bg = new Print().colors(PAPER, "#ead9b4"), sheet = new Print().colors(YEL, "#e59a00");
  await bg.start($("#bg")); await sheet.start($("#sheet"));
  const ink = (p, paper, dot, d, at, ease = "power2.inOut") => { const [pr, pg, pb] = hexRGB(paper), [ir, ig, ib] = hexRGB(dot); film.to(p, { pr, pg, pb, ir, ig, ib, duration: d || 0.001, ease }, at); };
  const show = (s, a, b) => { set(s, { opacity: 0 }, 0); set(s, { opacity: 1 }, a); set(s, { opacity: 0 }, b); };

  const slam = (s, at, { y = 0, x = 0, r = 0, each = 0.022, d = 0.42, ease = "expo.out", from = "start", stretch = 1 } = {}) => {
    set(s, { visibility: "hidden" }, 0); set(s, { visibility: "visible" }, at);
    ft(C(s), d, { yPercent: y * (stretch > 1 ? stretch * 1.12 : 1), xPercent: x, rotation: r, scaleY: stretch }, { yPercent: 0, xPercent: 0, rotation: 0, scaleY: 1, ease, stagger: { each, from } }, at);
  };
  const out = (s, at, { y = -118, x = 0, each = 0.01, d = 0.2, from = "start" } = {}) => { to(C(s), d, { yPercent: y, xPercent: x, ease: "power3.in", stagger: { each, from } }, at); set(s, { visibility: "hidden" }, at + d + each * C(s).length); };
  const punch = (cam, at, amt = 0.03, rot = 0) => { set(cam, { scale: 1 + amt, rotation: rot }, at); to(cam, 0.5, { scale: 1, rotation: 0, ease: "expo.out" }, at + 0.001); };
  // a new sheet of paper: torn across, or opening out of a point
  const plain = { gs: 0, rs: 0, ls: 0, ws: 0 };
  const tear = (at, d, { dir, paper, dot, seed, then }) => {
    ink(sheet, paper, dot, 0, at - 0.02); set(sheet, { ...plain, on: 1, mode: 1, dir, seed, edge: -1350, rough: 74, rim: 24, ...then }, at - 0.02); to(sheet, d, { edge: 1350, ease: "power3.inOut" }, at);
    ink(bg, paper, dot, 0, at + d); set(bg, { ...plain, ...then }, at + d); set(sheet, { on: 0 }, at + d + 0.01);
  };
  const open = (at, d, cx, cy, { paper, dot, seed, then }) => {
    ink(sheet, paper, dot, 0, at - 0.02); set(sheet, { ...plain, on: 1, mode: 2, cx, cy, edge: -80, rough: 60, rim: 22, seed, ...then }, at - 0.02); to(sheet, d, { edge: 1500, ease: "power2.in" }, at);
    ink(bg, paper, dot, 0, at + d); set(bg, { ...plain, ...then }, at + d); set(sheet, { on: 0 }, at + d + 0.01);
  };
  sheet.on = 0;

  // ═════════ 1. Everywhere (0–5)
  Object.assign(bg, { gx: 0.5, gy: 0.9, go: -0.35, gs: 0.62, cell: 15 });
  const cam = { x: 860, y: 640, s: 1.28, r: -1.5 };
  const slap = (e, at, r = gsap.getProperty(e, "rotation"), k = 1.7) => { set(e, { opacity: 0 }, 0); set(e, { opacity: 1 }, at); ft(e, 0.16, { scale: k, rotation: r + 9 }, { scale: 1, rotation: r, ease: "power3.in", immediateRender: false }, at); };
  const land = (e, at) => { set(e, { opacity: 0 }, 0); set(e, { opacity: 1, transformOrigin: "50% 95%" }, at); ft(e, 0.26, { y: -420, x: -160, rotation: -18 }, { y: 0, x: 0, rotation: 0, ease: "power2.in", immediateRender: false }, at); to(e, 0.07, { scaleY: 0.84, ease: "power2.out" }, at + 0.26); to(e, 0.4, { scaleY: 1, ease: "elastic.out(1.2,.35)" }, at + 0.33); };
  const say = (e, at) => { set(e, { opacity: 0 }, 0); set(e, { opacity: 1 }, at); ft(e, 0.3, { scale: 0.1, rotation: +e.dataset.r - 16 }, { scale: 1, rotation: +e.dataset.r, ease: "back.out(2)", immediateRender: false }, at); };
  ft(wA, 0.2, { scale: 1.16, rotation: 1 }, { scale: 1, rotation: -3, ease: "power3.in" }, 0); land(bA, 0); say(tA, 0.36);
  to(cam, 0.34, { x: 2170, y: 520, r: 1.5, ease: "expo.inOut" }, 0.95); slap(wB, 1.06); land(bB, 1.1); say(tB, 1.42);
  to(cam, 0.34, { x: 1480, y: 1160, r: -1, ease: "expo.inOut" }, 1.95); slap(wC, 2.06); land(bC, 2.1); say(tC, 2.34);
  to(cam, 0.7, { x: 1440, y: 810, s: 0.68, r: 0, ease: "expo.inOut" }, 3.0); more.forEach((e, i) => slap(e, 3.0 + 1.0 * (i / more.length) ** 0.8, undefined, 2.4));
  to(cam, 1.2, { s: 0.7, ease: "none" }, 3.75);
  set(".strip", { opacity: 0 }, 0); set(".strip", { opacity: 1 }, 3.3); ft(".strip", 0.26, { x: -1500, rotation: -12 }, { x: 0, rotation: -2.2, ease: "power4.out" }, 3.3);
  ransom.forEach((b, i) => { set(b, { opacity: 0 }, 0); set(b, { opacity: 1 }, 3.85 + i * 0.045); ft(b, 0.17, { scale: 2.6, rotation: +b.dataset.r * 4 }, { scale: 1, rotation: +b.dataset.r, ease: "power3.in", immediateRender: false }, 3.85 + i * 0.045); });
  tear(4.75, 0.44, { dir: Math.PI + 0.28, paper: RED, dot: "#cf330f", seed: 3, then: { gs: 0, rx: 960, ry: 420, rs: 0.8, cell: 16 } });

  // ═════════ 2. You check on them (5–9.4)
  to([bg, sheet], 4.6, { rp: 3.2, ease: "none" }, 4.7);
  ft("#man", 0.46, { y: 900, rotation: 5 }, { y: 0, rotation: 0, ease: "back.out(1.35)" }, 5.04); set("#moon", { y: -2600 }, 0);
  const look = (at, side) => { to("#man-head", 0.07, { scaleX: 0, rotation: side * 4, ease: "power2.in" }, at); to("#man-head", 0.22, { scaleX: side, rotation: side * -5, ease: "back.out(2.6)" }, at + 0.07); };
  set("#man-head", { scaleX: 1 }, 4.7); look(5.92, -1); look(6.68, 1); look(7.0, -1); look(7.3, 1); look(7.5, -1); look(7.7, 1);
  slam("#w-done", 5.25, { x: -118, each: 0.03, from: "end" }); punch("#s2 .cam", 5.25, 0.03, -0.5); slam("#w-stuck", 6.0, { x: 118, each: 0.03 }); punch("#s2 .cam", 6.0, 0.03, 0.5);
  out("#w-done", 6.58); out("#w-stuck", 6.58, { y: 118 }); show("#w-wait", 6.7, 9.5); show("#w-you", 6.9, 9.5); slam("#w-wait", 6.75, { x: -118, from: "end" }); slam("#w-you", 7.0, { x: 118 }); punch("#s2 .cam", 6.75, 0.03, -0.4);
  // the night, and the moon where his head was
  to("#man-head", 0.09, { y: 24, scaleY: 0.9, ease: "power2.in" }, 7.92); to("#man-head", 0.5, { y: -1700, x: -380, rotation: -240, scaleY: 1, ease: "power1.out" }, 8.01);
  ink(bg, INK, "#3a3024", 0.28, 7.95); to(bg, 0.3, { rs: 0, lx: 1082, ly: 420, lr: 900, ls: 0.95, cell: 13 }, 7.95); out("#w-wait", 7.92); out("#w-you", 7.92, { y: 118 });
  set("#moon", { y: 620, scale: 0.8 }, 7.95); to("#moon", 0.6, { y: 0, scale: 1, rotation: -8, ease: "power4.out" }, 8.05);
  set("#s2 .cam", { transformOrigin: "1082px 420px" }, 8.4); to("#s2 .cam", 0.7, { scale: 6.4, rotation: 7, ease: "expo.in" }, 8.72); show("#s2", 4.4, 9.42);

  // ═════════ 3. Thirty hours (9.4–14)
  const W = DATA.waits, H = 820 / Math.max(...W), top5 = W.map((v, i) => [v, i]).sort((a, b) => b[0] - a[0]).slice(0, 5).map((x) => x[1]), tall = top5[0];
  const step = 1880 / W.length, bars = W.map((v, i) => { const b = el("b", top5.includes(i) ? "p" : "", $("#bars")); b.style.left = 20 + i * step + "px"; b.style.height = Math.max(3, v * H) + 10 + "px"; return b; });
  set(bg, { lx: 610, ly: 330, lr: 1050, ls: 0.9 }, 9.42);
  ft("#moon0", 0.6, { scale: 6.02, rotation: -1, x: 471, y: 85 }, { scale: 1, rotation: -8, x: 0, y: 0, ease: "expo.out" }, 9.42); to("#moon0", 3.6, { rotation: -20, ease: "none" }, 10.02);
  ft(".three", 0.36, { xPercent: -160, rotation: -14 }, { xPercent: 0, rotation: 0, ease: "back.out(1.4)" }, 9.72); slam(".hours", 9.95, { y: 118, each: 0.04 }); slam(".waited", 10.75, { x: -118, each: 0.016 }); punch("#s3 .cam", 9.95, 0.03, -0.4);
  const when = (i) => 10.25 + 2.1 * (1 - (1 - i / W.length) ** 0.52);
  bars.forEach((b, i) => ft(b, 0.34, { scaleY: 0 }, { scaleY: 1, ease: top5.includes(i) ? "back.out(1.6)" : "power3.out" }, when(i)));
  ft("#tally", 0.3, { clipPath: "inset(0 100% 0 0)" }, { clipPath: "inset(0 0% 0 0)", ease: "power2.inOut" }, 10.2);
  const sum = []; W.reduce((a, v, i) => (sum[i] = a + v), 0);
  // The longest wait shoots to the ceiling and turns into the notch; the rest goes, and it is day.
  to(bars.filter((_, i) => i !== tall), 0.36, { scaleY: 0, ease: "power3.in", stagger: { each: 0.002, from: "random" } }, 13.0);
  to(bars[tall], 0.35, { height: 1110, ease: "expo.in" }, 13.0); set(bars[tall], { opacity: 0 }, 13.37);
  to(".three", 0.36, { y: 1100, rotation: -30, ease: "power2.in" }, 13.0); out(".hours", 13.0, { y: 118 }); out(".waited", 13.05, { x: 118, y: 0 }); to("#tally", 0.2, { clipPath: "inset(0 0% 0 100%)", ease: "power2.in" }, 13.05); to("#moon0", 0.7, { x: 900, y: 1200, ease: "power2.in" }, 13.0);
  ink(bg, BLUE, "#7fb1c6", 0.6, 13.3); to(bg, 0.6, { lx: 960, ly: 1250, lr: 1300, ls: 1, cell: 16 }, 13.3);

  // ═════════ the notch: from here to the end it does not move
  const Z = 1.1, N = { on: 0, w: 11 / Z, h: 1100, cx: (20 + tall * step + 5.5 - 960) / Z, z: Z };
  set(N, { on: 1 }, 13.35); to(N, 0.5, { w: 377, cx: 0, ease: "expo.inOut" }, 13.4); to(N, 0.5, { h: 66, ease: "back.out(1.1)" }, 13.86);
  set("#notch", { fill: RED }, 0); to("#notch", 0.26, { fill: "#000000", ease: "power1.in" }, 13.62);
  const wires = { k: 0, s: 46 }, dip = (at, a = 88) => { to(wires, 0.08, { s: a, ease: "power2.out" }, at); to(wires, 0.6, { s: 46, ease: "elastic.out(1.2,.3)" }, at + 0.08); };
  to(wires, 0.4, { k: 1, ease: "power2.out" }, 14.2); ft(wires, 0.9, { s: 150 }, { s: 46, ease: "elastic.out(1.2,.28)" }, 14.25);

  // ═════════ 4. They live here (14–19.5)
  const flock = (list) => list.map((b) => { const c = pic($("#flock"), b.src, 0, 0, b.w); return { ...b, c, k: 0, hop: 0, tilt: 0, h: b.w * b.ratio }; });
  const come = (b, at, d = 0.6) => { to(b, d, { k: 1, ease: "power2.in" }, at - d); dip(at); ft(b, 0.3, { tilt: -16 }, { tilt: 0, ease: "back.out(3)", immediateRender: false }, at); }, go = (b, at) => { to(b, 0.12, { tilt: 10 }, at - 0.12); to(b, 0.5, { k: 0, ease: "power2.in" }, at); dip(at, 20); }, hop = (b, at) => to(b, 0.1, { hop: 26, yoyo: true, repeat: 1, ease: "power2.out" }, at);
  const [claude, codex, swift] = flock([
    { src: "bird-1", side: 0, u: 0.5, w: 330, ratio: 322 / 573, fx: 0.58, fy: 0.95, from: [-700, -260] },
    { src: "bird-3", side: 1, u: 0.42, w: 350, ratio: 333 / 662, fx: 0.34, fy: 0.82, from: [800, -300] },
    { src: "bird-2", side: 1, u: 0.78, w: 170, ratio: 585 / 609, fx: 0.42, fy: 0.95, from: [500, -400] } ]);
  const tags = [[claude, "Claude Code", 14.75], [codex, "Codex", 15.5]].map(([b, t, at]) => { const g = el("div", "tag-paper", $("#flock")); g.textContent = t; ft(g, 0.6, { scale: 0, rotation: -40 }, { scale: 1, rotation: 0, ease: "elastic.out(1,.5)" }, at + 0.06); to(g, 0.2, { scale: 0, ease: "power2.in" }, 19.2); return [b, g]; });
  come(claude, 14.75); come(codex, 15.5); hop(claude, 17.0); hop(codex, 17.25); hop(claude, 18.5); hop(codex, 18.75);
  slam(".live1", 16.25, { y: 118, each: 0.024 }); slam(".live2", 17.0, { y: 118, stretch: 1.7, each: 0.026, d: 0.5 }); to("#s4 .cam", 3.1, { scale: 1.025, ease: "none" }, 16.25);
  out(".live1", 19.25); out(".live2", 19.25, { y: 118 }); go(claude, 19.4); go(codex, 19.45); to(wires, 0.3, { k: 0, ease: "power2.in" }, 19.5);

  // ═════════ 5. Hover. Ask. Get back to work. (19.5–30.5)
  const P = { x: 2050, y: 1000, s: 1, r: 14 }, point = (x, y, at, d = 0.5, ease = "expo.out") => to(P, d, { x, y, ease }, at), press = (at) => { to(P, 0.07, { s: 0.78, ease: "power2.out" }, at); to(P, 0.35, { s: 1, ease: "elastic.out(1.2,.4)" }, at + 0.07); };
  open(19.4, 0.5, 960, 30, { paper: YEL, dot: "#eda203", seed: 6, then: { gs: 0.7, gx: -0.4, gy: 1, go: -0.3, cell: 15 } });
  point(1010, 34, 19.75, 0.5, "power3.inOut"); slam("#t-hover", 20.0, { y: 118, stretch: 1.6, each: 0.03, d: 0.5 }); punch("#s5 .cam", 20.0, 0.03, 0.4);
  to(N, 0.1, { w: 420, h: 74, ease: "power2.out" }, 20.2); to(N, 0.3, { w: 1210, h: 186, ease: "expo.out" }, 20.42);
  out("#t-hover", 21.3, { y: 118 }); point(2100, 700, 21.2, 0.45, "power3.in");
  open(21.3, 0.45, 960, 120, { paper: RED, dot: "#cf330f", seed: 9, then: { gs: 0.8, gx: 0.5, gy: 1, go: -0.3, cell: 16 } });
  slam("#t-ask", 21.55, { y: 118, stretch: 1.7, each: 0.045, d: 0.5 }); to(N, 0.55, { z: 1.52, ease: "expo.inOut" }, 21.45); to(N, 1.6, { z: 1.56, ease: "none" }, 22.0);
  to(N, 0.2, { h: 300 }, 23.95); to(N, 0.5, { z: 1.2, ease: "expo.inOut" }, 23.6); to(N, 0.2, { h: 380 }, 25.8); punch("#s5 .cam", 23.9, 0.025, -0.4);
  out("#t-ask", 26.4, { y: 118, each: 0.02 }); to(N, 0.28, { w: 792, h: 66, z: Z, ease: "expo.inOut" }, 26.48);
  open(26.4, 0.45, 960, 60, { paper: PAPER, dot: "#ecdcb9", seed: 4, then: { gs: 0.7, gx: -0.5, gy: 0.9, go: -0.3, cell: 15 } });
  slam(".back1", 26.75, { x: -118, each: 0.022, from: "end" }); slam(".back2", 27.2, { x: 118, each: 0.022 }); punch("#s5 .cam", 27.2, 0.03, 0.4);
  to(wires, 0.3, { k: 1 }, 27.6); come(claude, 29.15); hop(claude, 29.5); hop(claude, 29.75); go(claude, 30.35); to(wires, 0.25, { k: 0, ease: "power2.in" }, 30.4);
  out(".back1", 30.35); out(".back2", 30.4, { y: 118 }); to(N, 0.3, { w: 377, ease: "expo.inOut" }, 30.42);

  // ═════════ 6. One place (30.5–37)
  tear(30.42, 0.42, { dir: 0.16, paper: BLUE, dot: "#7fb1c6", seed: 7, then: { lx: 1700, ly: 1000, lr: 1500, ls: 1, cell: 16 } });
  slam(".ev1", 30.95, { y: 118 }); slam(".ev2", 31.2, { y: 118 }); slam(".ev3", 32.0, { x: -118, each: 0.03, from: "end" }); punch("#s6 .cam", 32.0, 0.03, -0.4);
  show("#dock", 30.7, 33.1); to("#dock", 0.26, { x: 760, ease: "power3.in" }, 32.85); [".ev1", ".ev2", ".ev3"].forEach((s, i) => out(s, 32.86 + i * 0.03, { x: -118, y: 0 }));
  tear(32.95, 0.42, { dir: Math.PI - 0.2, paper: PAPER, dot: "#ecdcb9", seed: 12, then: { gs: 0.7, gx: 0.5, gy: 0.9, go: -0.3, cell: 15 } });
  slap(editor, 33.3, -3, 2); set(editorName, { opacity: 0 }, 0); set(editorName, { opacity: 1 }, 33.55); ft(editorName, 0.4, { scale: 0, rotation: 30 }, { scale: 1, rotation: 5, ease: "back.out(2)", immediateRender: false }, 33.55);
  to(N, 0.25, { w: 780, ease: "power2.out" }, 33.52);
  slam(".el1", 33.6, { y: 118 }); slam(".el2", 33.95, { y: 118 });
  const guest = pic($("#flock"), "bird-4", 0, 0, 470), G = { x: 120, y: 438, s: 1, r: 0, o: 0 };
  set(G, { o: 1 }, 33.3); ft(G, 0.3, { y: -300, x: -200, r: -16 }, { y: 438, x: 120, r: 0, ease: "power2.in" }, 33.32); to(G, 0.14, { y: 456, r: 8 }, 34.6); to(G, 0.62, { x: 830, ease: "power1.in" }, 34.74); to(G, 0.62, { y: -40, s: 0.3, r: -14, ease: "power2.inOut" }, 34.74); set(G, { o: 0 }, 35.37);
  out(".el1", 35.1, { x: 118, y: 0 }); out(".el2", 35.12, { x: 118, y: 0 }); to([editor, editorName], 0.4, { y: 900, rotation: -14, ease: "power2.in" }, 35.15);
  to(N, 0.22, { w: 1210, h: 590, ease: "expo.out" }, 35.44); slam(".cont", 35.6, { y: 118, stretch: 1.6, each: 0.024, d: 0.5 }); punch("#s6 .cam", 35.6, 0.03, 0.4);
  out(".cont", 36.95, { y: 118 }); to(N, 0.3, { h: 375, ease: "expo.inOut" }, 37.02);

  // ═════════ 7. You decide (37–43)
  tear(36.98, 0.42, { dir: 0.3, paper: YEL, dot: "#eda203", seed: 15, then: { gs: 0, rx: 960, ry: 560, rs: 0.75, cell: 15 } }); to(bg, 6, { rp: "+=3.4", ease: "none" }, 37);
  to(N, 0.2, { h: 655, ease: "power2.out" }, 37.92);
  ft("#boss", 0.5, { y: 520, rotation: 6 }, { y: 0, rotation: 0, ease: "back.out(1.4)" }, 38.4); slam(".ch1", 39.25, { y: 118, each: 0.02 }); punch("#s7 .cam", 39.25, 0.02, -0.3);
  set(P, { x: 2100, y: 1150 }, 38); point(1512, 548, 39.7, 0.7, "power3.inOut"); press(40.6); to(N, 0.2, { h: 395, ease: "power3.in" }, 40.62); to("#boss-head", 0.12, { y: 30, rotation: -6, yoyo: true, repeat: 1, ease: "power2.inOut" }, 40.62);
  set("#stamp", { opacity: 0 }, 0); set("#stamp", { opacity: 1 }, 40.9); ft("#stamp", 0.15, { scale: 3, rotation: 4 }, { scale: 1, rotation: -7, ease: "power4.in" }, 40.9); punch("#s7 .cam", 41.05, 0.04, 0.6); point(2150, 900, 41.0, 0.5, "power3.in");
  to("#stamp", 0.3, { y: -900, rotation: -30, ease: "power3.in" }, 42.4); set("#stamp", { opacity: 0 }, 42.72); to(N, 0.3, { w: 377, h: 66, ease: "expo.inOut" }, 42.5); set("#s7", { zIndex: 12 }, 42.5);
  tear(42.58, 0.42, { dir: Math.PI + 0.2, paper: RED, dot: "#c9300d", seed: 18, then: { wx: 945, wy: 280, ws: 0.95, wp: 0, cell: 17, ang: 0.3 } }); show("#s7", 37, 43);

  // ═════════ 8. You can even call it (43–52.4)
  const ring = { on: 0 }, row = { x: 0 }; set(ring, { on: 1 }, 43); set(ring, { on: 0 }, 43.95); to(row, 0.95, { x: 560, ease: "power1.out" }, 43); to(bg, 0.95, { wp: 22, ease: "power1.out" }, 43); to(bg, 2, { wp: "+=11", ease: "none" }, 43.96); punch("#s8 .cam", 43, 0.07, 1.2);
  ft("#phone", 0.36, { scale: 1.9, y: 260 }, { scale: 0.68, y: 0, ease: "expo.out" }, 43);
  const lines = $$("#rows .line"); ft(lines, 0.3, { scaleY: 0, transformOrigin: "50% 100%" }, { scaleY: 1, ease: "expo.out", stagger: 0.05 }, 43.02); to(lines, 0.2, { scaleY: 0, ease: "expo.in", stagger: 0.03 }, 43.84);
  slam("#even", 44.05, { x: -118, from: "end" }); slam("#even2", 44.25, { x: -118, from: "end" }); slam("#call", 44.5, { x: 118, each: 0.04 }); punch("#s8 .cam", 44.5, 0.04); ft("#dial", 1.7, { rotation: 0 }, { rotation: 740, ease: "power3.in" }, 44.4);
  set("#s8 .cam", { transformOrigin: "998px 934px" }, 45.13); to("#s8 .cam", 0.75, { scale: 4.6, ease: "expo.in" }, 45.14);
  ink(sheet, PAPER, "#ecdcb9", 0, 45.4); const calm = { gx: -0.6, gy: 0.8, go: -0.2, gs: 0.6, cell: 15, ang: 0.5 }; set(sheet, { ...plain, on: 1, mode: 2, cx: 998, cy: 934, edge: -60, rough: 60, rim: 22, seed: 8, ...calm }, 45.4); to(sheet, 0.5, { edge: 1500, ease: "power3.in" }, 45.45); show("#s8", 43, 45.96);
  ink(bg, PAPER, "#ecdcb9", 0, 45.96); set(bg, { ...plain, ...calm }, 45.96); ink(sheet, RED, "#d4350f", 0, 45.98); set(sheet, { mode: 1, dir: Math.PI + 0.1, edge: -1400, rough: 86, rim: 24, seed: 5, gx: 0.6, gy: 0.7, go: -0.3, gs: 0.75 }, 45.98);
  const half = (e, at, d = 0.42) => to(sheet, d, { edge: e, ease: "back.out(1.15)" }, at); half(-250, 46.02, 0.5); show("#s9", 45.97, 52.76);
  ft("#agent", 0.5, { x: -760, rotation: -18 }, { x: 0, rotation: 0, ease: "back.out(1.4)" }, 45.98); ft("#man2", 0.5, { x: 940, rotation: 6 }, { x: 0, rotation: 0, ease: "back.out(1.3)" }, 46.02);
  const V = { pickup: 46.06, quick: 46.6, where: 47.62, answer: 49.55, gotit: 51.55 };
  const words = (s, at, starts, how) => $$(s + " span").forEach((w, i) => film.fromTo(w, how(i), { x: 0, y: 0, scale: 1, scaleY: 1, rotation: 0, opacity: 1, duration: 0.24, ease: "back.out(2)" }, at + starts[i])), gone = (s, at) => to(s + " span", 0.18, { y: -60, scaleY: 0, ease: "power3.in", stagger: 0.012 }, at);
  set($$(".say span"), { opacity: 0 }, 0.01); const up = () => ({ scaleY: 0.05, opacity: 1 });
  words(".a1", V.quick, [0.02, 0.32], up); gone(".a1", 47.42); words(".a2", V.where, [0.02, 0.21, 0.48, 0.66, 0.83, 0.92], (i) => ({ scaleY: 0.05, rotation: i % 2 ? 6 : -6, opacity: 1 })); gone(".a2", 49.2);
  half(330, 49.4); to("#man2", 0.5, { x: 150, y: 215, ease: "expo.out" }, 49.38); to("#agent", 0.4, { x: -190, ease: "expo.out" }, 49.4);
  words(".human", V.answer, [0.02, 0.07, 0.35, 0.66, 0.78, 1.0], () => ({ x: 90, rotation: 12, scale: 0.4, opacity: 1 })); gone(".human", 51.3);
  half(-420, 51.42); to("#man2", 0.5, { x: 250, y: 60, ease: "expo.out" }, 51.42); to("#agent", 0.4, { x: 0, ease: "back.out(2)" }, 51.42); words(".a3", V.gotit, [0.02, 0.28], () => ({ scaleY: 0.05, scale: 1.2, opacity: 1 })); punch("#s9 .cam", V.gotit + 0.28, 0.03, 0.5);

  // ═════════ 9. perch. (52.4–58.5): the notch comes down over everything, and goes back up
  to(N, 0.32, { h: 1100, w: 2100, ease: "power4.in" }, 52.42); set(sheet, { on: 0 }, 52.76); ink(bg, PAPER, "#ecdcb9", 0, 52.76); set(bg, { ...plain, gs: 0.7, gx: -0.4, gy: 1, go: -0.4, cell: 15 }, 52.76); to(bg, 5.6, { go: 0.1, ease: "none" }, 52.8);
  to(N, 0.6, { h: 66, w: 377, ease: "expo.inOut" }, 52.84); to(wires, 0.35, { k: 1, ease: "power2.out" }, 53.25); ft(wires, 0.5, { s: 150 }, { s: 46, ease: "elastic.out(1.2,.28)", immediateRender: false }, 53.3);
  come(claude, 53.9, 0.5); come(codex, 54.15, 0.5); come(swift, 54.4, 0.5); hop(claude, 56.0); hop(codex, 56.5); hop(swift, 57.0); hop(claude, 57.5);
  slam(".name", 54.5, { y: 112, stretch: 1.5, each: 0.055, d: 0.62 });
  const orb = { x: 960, y: 14, q: 1 }, endX = nameRight + 62, endY = 243 + 640 * 0.95 * 0.5 + 640 * 0.36 - 8;
  to(orb, 0.4, { y: 172, ease: "back.out(2.2)" }, 53.55); to(orb, 0.42, { x: endX, ease: "none" }, 54.62); to(orb, 0.42, { y: endY, ease: "power2.in" }, 54.62); to(orb, 0.07, { q: 0.62, ease: "power2.out" }, 55.04); to(orb, 0.5, { q: 1, ease: "elastic.out(1.2,.35)" }, 55.11); punch("#s10 .cam", 55.04, 0.02, 0.3);
  slam(".tag", 55.5, { y: 118, each: 0.012 }); ft(".mac", 0.4, { clipPath: "inset(0 100% 0 0)" }, { clipPath: "inset(0 0% 0 0)", ease: "power2.inOut" }, 56.1);

  // ───────── what is worked out for each frame
  const cuts = $$(".cut > i, .win > i"), grains = [0, 1, 2, 3].map((i) => `url(assets/cut/grain-${i}.png)`), grain = $("#grain"), blur = $("#whip feGaussianBlur");
  const quad = (a, c, b, u) => (1 - u) ** 2 * a + 2 * (1 - u) * u * c + u * u * b;
  const talk = [["pickup", 1], ["quick", 0], ["where", 0], ["answer", 1], ["gotit", 0]];
  const loud = (t, who) => { let v = 0; for (const [k, w] of talk) if (w === who) v = Math.max(v, DATA.voice[k][Math.floor((t - V[k]) * 60)] ?? 0); return v; };
  const camAt = {}; let P0 = null;
  function draw(t) {
    const beat = Math.floor(t * 8);
    cuts.forEach((c, i) => { c.style.transform = `translate(${(hash(beat + i * 17) - 0.5) * 2.4}px,${(hash(beat * 3 + i * 7) - 0.5) * 2.4}px) rotate(${(hash(beat * 7 + i * 31) - 0.5) * 0.9}deg)`; });
    const g = Math.floor(t * 24); grain.style.backgroundImage = grains[g % 4]; grain.style.backgroundPosition = `${Math.floor(hash(g) * 600)}px ${Math.floor(hash(g + 5) * 600)}px`;
    if (t < 5.3) {
      desk.style.transform = `translate(960px,540px) rotate(${cam.r}deg) scale(${cam.s}) translate(${-cam.x}px,${-cam.y}px)`;
      // how fast the camera is going, for the smear: the whips are the only fast moves
      const w = [[0.95, 1310], [1.95, 940]].map(([a, d]) => { const u = (t - a) / 0.34; return u > 0 && u < 1 ? d * Math.exp(-(((u - 0.5) / 0.13) ** 2)) * 0.075 : 0; }), v = Math.max(...w);
      if (v > 3) blur.setAttribute("stdDeviation", `${Math.min(60, v).toFixed(1)} ${(w[1] > w[0] ? v * 0.5 : 0).toFixed(1)}`); $("#s1").style.filter = v > 3 ? "url(#whip)" : "none";
    }
    if (t >= 9.3 && t < 14.6) { let n = 0; while (n < W.length && when(n) + 0.05 <= t) n++; $("#tally-n").textContent = n; $("#tally-h").textContent = n ? (sum[n - 1] / 60).toFixed(1) : "0.0"; }
    // the notch
    { const { w, h, z } = N, x0 = N.cx - w / 2, x1 = N.cx + w / 2, k = Math.min(20, w / 2), r = Math.min(26, w / 2, Math.max(1, h / 2));
      $("#app").style.transform = `scale(${z})`;
      $("#notch").setAttribute("d", N.on ? `M${x0 - k},-2Q${x0},-2 ${x0},${Math.min(k, h / 2)}L${x0},${h - r}Q${x0},${h} ${x0 + r},${h}L${x1 - r},${h}Q${x1},${h} ${x1},${h - r}L${x1},${Math.min(k, h / 2)}Q${x1},-2 ${x1 + k},-2Z` : "");
      const a = 960 - w / 2 * z, b = 960 + w / 2 * z, L = [[-60, 246], [a + 6, 46]], R = [[b - 6, 46], [1980, 232]];
      const wire = (p, q, back) => { const [s, e] = back ? [q, p] : [p, q]; let d = `M${s}`; for (let i = 1; i <= 30; i++) { const u = wires.k * i / 30; d += `L${lerp(s[0], e[0], u).toFixed(1)},${quad(s[1], (s[1] + e[1]) / 2 + wires.s * 2, e[1], u).toFixed(1)}`; } return wires.k > 0 ? d : ""; };
      $("#wl").setAttribute("d", wire(...L, true)); $("#wr").setAttribute("d", wire(...R, false));
      for (const b of [claude, codex, swift]) { const [p, q] = b.side ? R : L, x = lerp(p[0], q[0], b.u), y = quad(p[1], (p[1] + q[1]) / 2 + wires.s * 2, q[1], b.u), f = 1 - b.k, flap = b.k < 1 ? (Math.floor(t * 14) % 2 ? 0.78 : 1.06) : 1;
        b.c.style.transformOrigin = `${b.fx * 100}% ${b.fy * 100}%`; b.c.style.opacity = b.k > 0 ? 1 : 0; b.c.style.transform = `translate(${x - b.fx * b.w + b.from[0] * f}px,${y - b.fy * b.h + b.from[1] * f - Math.sin(f * 3.1) * 40 - b.hop}px) rotate(${b.tilt + f * 22 * Math.sign(b.from[0])}deg) scaleY(${flap})`; b.at = [x, y]; }
      tags.forEach(([b, g]) => { g.style.left = b.at[0] - 60 + "px"; g.style.top = b.at[1] + 26 + "px"; }); }
    { const fly = G.s < 1; guest.style.opacity = G.o; guest.style.transform = `translate(${G.x}px,${G.y}px) rotate(${G.r}deg) scale(${-G.s},${G.s * (fly && Math.floor(t * 14) % 2 ? 0.76 : 1)})`; }
    { const p = $("#pointer"), on = (t > 19.7 && t < 21.7) || (t > 38.9 && t < 41.6); p.style.opacity = on ? 1 : 0; p.style.transformOrigin = "7% 3%"; p.style.transform = `translate(${P.x - 10}px,${P.y - 6}px) scale(${P.s})`; }
    if (t >= 43 && t < 46) {
      lines.forEach((l, i) => { gsap.set(l, { x: (i % 2 ? -1 : 1) * row.x + (i % 2 ? 260 : -1250) }); });
      const j = ring.on ? 1 : 0, f = Math.floor(t * 30); $("#phone-pic").style.transform = `rotate(${j * (f % 2 ? 1.7 : -1.7)}deg) translate(${j * (hash(f) - 0.5) * 16}px,${j * (hash(f + 9) - 0.5) * 16}px)`; $("#dial").style.marginLeft = j * (hash(f) - 0.5) * 12 + "px";
    }
    if (t >= 45.6 && t < 53) {
      const ax = gsap.getProperty("#agent", "x"), mx = gsap.getProperty("#man2", "x"), my = gsap.getProperty("#man2", "y"), x0 = 441 + Math.min(0, ax), y0 = 740, x1 = 1278 + mx, y1 = 566 + my, M = 150; let d = `M-60,790Q${x0 - 190},${y0 + 26} ${x0},${y0}`;
      for (let i = 1; i <= M; i++) { const u = i / M, env = Math.sin(Math.PI * u) ** 0.55, a = loud(t - u * 0.16, 0), h = loud(t - (1 - u) * 0.16, 1), wav = Math.sin(u * 74 - t * 46) * 0.7 + Math.sin(u * 131 - t * 61) * 0.3, wav2 = Math.sin(u * 58 + t * 40) * 0.72 + Math.sin(u * 97 + t * 57) * 0.28; d += `L${lerp(x0, x1, u).toFixed(1)},${(lerp(y0, y1, u) + 54 * Math.sin(Math.PI * u) + env * 118 * (a * wav + h * wav2)).toFixed(1)}`; }
      $("#wire").setAttribute("d", d); $("#wire-under").setAttribute("d", d); $("#wire-under").setAttribute("transform", "translate(6 11)");
    }
    { const o = $("#orb"); o.style.opacity = t > 53.5 ? 1 : 0; o.style.transform = `translate(${orb.x - 52}px,${orb.y - 52 + (1 - orb.q) * 52}px) scale(${2 - orb.q},${orb.q})`; }
    bg.draw(t); sheet.draw(t);
  }

  // One tween drives the film, so that any seek, in any direction, first settles every move and then draws.
  film.time(58.5); film.time(0);
  const clock = { v: 0, get t() { return this.v; }, set t(x) { this.v = x; film.time(x, true); draw(x); } };
  const tl = gsap.timeline({ paused: true }); tl.fromTo(clock, { t: 0 }, { t: 58.5, duration: 58.5, ease: "none" }, 0);
  draw(0);
  window.__film = { film, draw };
  window.__timelines["main"] = tl; window.__hfForceTimelineRebind?.();
})();

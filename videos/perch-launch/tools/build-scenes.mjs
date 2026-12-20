#!/usr/bin/env node
// Generates index.html and compositions/scene-*.html for the Perch launch film.
//   node tools/build-scenes.mjs wide    1920 × 1080 (default)
//   node tools/build-scenes.mjs tall    1080 × 1920
// The scenes share tokens, the macOS stage, the cursor and the type component below; a scene
// file must carry its own styles inside its <template>, so they are written into each one.
import { writeFileSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const FORMAT = process.argv[2] === "tall" ? "tall" : "wide";
const TALL = FORMAT === "tall";
const W = TALL ? 1080 : 1920;
const H = TALL ? 1920 : 1080;

// ───────── design tokens (mirrors styles/tokens.css)
const TOKENS = `--black:#000000;--near-black:#0a0a0a;--graphite:#161616;--line:#2a2a2c;--text:#f5f5f7;--text-2:#86868b;--claude:#d97757;--codex:#6e8bff;--font:"Inter",sans-serif;--mono:"JetBrains Mono",monospace;`;

// ───────── the stage: a MacBook screen in points. Perch's own windows sit where they do on screen.
const SCREEN = { w: 1512, h: 982 };
const NOTCH = { x: 372, y: 0, w: 768, h: 867 }; // the notch panel's window
const DOCK = { x: 1116, y: 131, w: 396, h: 720 }; // the side dock's window
const NOTCH_CX = 756;

// Camera views: where the stage sits in the frame. { s, x, y } → translate(x, y) scale(s).
const view = {
  full: () => (TALL ? { s: 1.27, x: W / 2 - NOTCH_CX * 1.27, y: 0 } : { s: 1.27, x: 0, y: 0 }),
  notch: (s) => {
    const scale = TALL ? Math.min(s, 1.66) : s;
    return { s: scale, x: W / 2 - NOTCH_CX * scale, y: 0 };
  },
  dock: (s = 1.33, y = 0) => {
    const scale = TALL ? Math.min(s, 1.3) : s;
    return { s: scale, x: W - SCREEN.w * scale, y };
  },
  point: (fx, s) => ({ s, x: W / 2 - fx * s, y: 0 }),
};
const cam = (v) => `{ x: ${v.x.toFixed(1)}, y: ${v.y.toFixed(1)}, scale: ${v.s} }`;

// Type positions: wide values are given per line; tall puts copy in the lower half.
const typePos = (wide, tallY) =>
  TALL ? { x: W / 2, y: tallY - 190, align: "center", size: Math.round(wide.size * 0.8) } : wide;

const baseCSS = (p) => `
    #root { position: absolute; inset: 0; overflow: hidden; background: #000; ${TOKENS} font-family: var(--font); color: var(--text); }
    #${p}-cam { position: absolute; left: 0; top: 0; width: ${SCREEN.w}px; height: ${SCREEN.h}px; transform-origin: 0 0; }
    .${p}-ws { position: absolute; left: 0; top: 0; width: ${SCREEN.w}px; height: ${SCREEN.h}px; }
    .${p}-dim { position: absolute; left: -400px; top: -100px; width: 2400px; height: 1800px; background: #000; }
    .${p}-type { position: absolute; left: 0; top: 0; margin: 0; font-weight: 600; letter-spacing: -0.035em; line-height: 1.05; white-space: nowrap; color: var(--text); }
    .${p}-type.is-2 { color: var(--text-2); font-weight: 500; letter-spacing: -0.02em; }
    .${p}-fade { position: absolute; inset: 0; background: #000; }
    #${p}-cursor { position: absolute; left: 0; top: 0; width: 22px; height: 30px; transform-origin: 0 0; }
    #${p}-ring { position: absolute; left: 0; top: 0; width: 36px; height: 36px; margin: -18px 0 0 -18px; border-radius: 50%; border: 1.5px solid rgba(245,245,247,.9); }
    .${p}-hl { position: absolute; border-radius: 10px; border: 1.5px solid var(--claude); box-shadow: 0 0 24px rgba(217,119,87,.28); }`;

// Media layers. Every video and still is its own timed clip; the camera wrapper is untimed.
let lane = 0;
const layerStyle = (box, z) =>
  `position:absolute;left:${box.x}px;top:${box.y}px;width:${box.w}px;height:${box.h}px;z-index:${z};`;
const video = (id, file, start, duration, box, z, rate) =>
  `<video id="${id}" class="clip" data-start="${start}" data-duration="${duration}" data-track-index="${z}" data-hf-media-start-basis="local"${rate ? ` data-playback-rate="${rate}"` : ""} src="assets/recordings/${file}.webm" muted playsinline style="${layerStyle(box, z)}"></video>`;
const still = (id, file, start, duration, box, z) =>
  `<img id="${id}" class="clip" data-start="${start}" data-duration="${duration}" data-track-index="${z}" src="assets/stills/${file}.png" alt="" style="${layerStyle(box, z)}" />`;
const workspace = (p, dim) =>
  `<img class="${p}-ws" src="assets/stills/workspace.png" alt="" style="z-index:0" /><div class="${p}-dim" id="${p}-dim" style="z-index:1;opacity:${dim}"></div>`;
const cursor = (p) => `
      <div id="${p}-ring" style="z-index:40;opacity:0"></div>
      <svg id="${p}-cursor" style="z-index:41;opacity:0" viewBox="0 0 22 30"><path d="M2 2 L2 23 L7.6 18.2 L11.4 27 L15 25.4 L11.3 16.9 L18.6 16.9 Z" fill="#0a0a0a" stroke="#f5f5f7" stroke-width="1.6" stroke-linejoin="round"/></svg>`;
const type = (p, n, text, pos, secondary) => {
  const anchor = pos.align === "center" ? "translate(-50%, 0)" : "none";
  return `<div style="position:absolute;left:${pos.x}px;top:${pos.y}px;transform:${anchor};z-index:20"><p id="${p}-t${n}" class="${p}-type${secondary ? " is-2" : ""}" style="position:relative;font-size:${pos.size}px;opacity:0;text-shadow:0 2px 36px rgba(0,0,0,.95),0 0 90px rgba(0,0,0,.8)">${text}</p></div>`;
};

// Script helpers every scene gets: type in/out, cursor travel, click, camera, fades.
const helpers = (p, duration) => `
    const tl = gsap.timeline({ paused: true });
    const EASE = "power3.inOut";
    const typeIn = (n, at) => tl.fromTo("#${p}-t" + n, { opacity: 0, y: 22 }, { opacity: 1, y: 0, duration: 0.55, ease: "power3.out" }, at);
    const typeOut = (n, at) => tl.to("#${p}-t" + n, { opacity: 0, y: -14, duration: 0.4, ease: "power2.in" }, at);
    const typeDim = (n, at) => tl.to("#${p}-t" + n, { opacity: 0.32, duration: 0.4, ease: "power2.out" }, at);
    const camTo = (from, to, at, d) => tl.fromTo("#${p}-cam", from, { ...to, duration: d, ease: EASE, immediateRender: false }, at);
    const cursorShow = (x, y, at) => tl.fromTo(["#${p}-cursor", "#${p}-ring"], { x, y }, { x, y, duration: 0.01, immediateRender: false }, at).fromTo("#${p}-cursor", { opacity: 0 }, { opacity: 1, duration: 0.25, immediateRender: false }, at);
    const cursorTo = (x, y, at, d) => tl.to(["#${p}-cursor", "#${p}-ring"], { x, y, duration: d, ease: "power2.inOut" }, at);
    const cursorHide = (at) => tl.to("#${p}-cursor", { opacity: 0, duration: 0.25 }, at);
    const click = (at) => tl.fromTo("#${p}-cursor", { scale: 1 }, { scale: 0.84, duration: 0.09, yoyo: true, repeat: 1, ease: "power1.inOut", immediateRender: false }, at)
      .fromTo("#${p}-ring", { opacity: 0.9, scale: 0.3 }, { opacity: 0, scale: 1.25, duration: 0.5, ease: "power2.out", immediateRender: false }, at);
    const fadeIn = (d) => tl.fromTo("#${p}-fade", { opacity: 1 }, { opacity: 0, duration: d, ease: "power2.out" }, 0);
    const fadeOut = (at, d) => tl.to("#${p}-fade", { opacity: 1, duration: d, ease: "power2.in" }, at);
    const hold = () => tl.set({}, {}, ${duration});`;

const scene = (p, duration, css, body, script) => `<template>
  <style>${baseCSS(p)}${css}
  </style>
  <div id="root" data-composition-id="${p}" data-width="${W}" data-height="${H}">
${body}
    <div class="${p}-fade" id="${p}-fade" data-layout-allow-occlusion style="z-index:50;opacity:0"></div>
  </div>
  <script>
    window.__timelines = window.__timelines || {};
    (() => {${helpers(p, duration)}
${script}
    hold();
    window.__timelines["${p}"] = tl;
    })();
  </script>
</template>
`;

const scenes = [];

// ═════════ Scene 1 — the problem (0–5)
{
  const p = "s1";
  const win = (id, title, x, y, w, h, body) =>
    `<div class="s1-win" id="s1-${id}" data-layout-ignore style="left:${x}px;top:${y}px;width:${w}px;height:${h}px"><div class="s1-bar"><i></i><i></i><i></i><span>${title}</span></div><div class="s1-body">${body}</div></div>`;
  const bars = (list) => list.map(([w, c]) => `<b style="width:${w}%;background:${c || "#3a3a3d"}"></b>`).join("");
  const center = TALL ? W / 2 : W / 2;
  const ty = TALL ? 965 : 410;
  const size = TALL ? 76 : 92;
  scenes.push({
    id: p, start: 0, duration: 5,
    html: scene(p, 5, `
    .s1-win { position: absolute; border-radius: 12px; background: #19191b; border: 1px solid #3a3a3d; box-shadow: 0 24px 60px rgba(0,0,0,.6); overflow: hidden; }
    .s1-bar { height: 34px; display: flex; align-items: center; gap: 7px; padding: 0 12px; border-bottom: 1px solid #222224; color: #86868b; font-size: 12px; }
    .s1-bar i { width: 11px; height: 11px; border-radius: 50%; background: #3a3a3d; } .s1-bar span { margin-left: 10px; }
    .s1-body { padding: 14px 16px; font-family: var(--mono); font-size: 12.5px; line-height: 21px; color: #c7c7cc; white-space: pre; }
    .s1-body b { display: block; height: 9px; border-radius: 5px; margin: 0 0 11px; }
    .s1-body em { font-style: normal; color: var(--claude); } .s1-body u { text-decoration: none; color: var(--codex); } .s1-body s { text-decoration: none; color: #f5f5f7; }
    .s1-wall { position: absolute; left: -400px; top: -100px; width: 2400px; height: 1800px; background: radial-gradient(1200px 700px at 50% 38%, #1b1b1d 0%, #0d0d0e 60%, #070707 100%); }
    .s1-scrim { position: absolute; left: 0; top: 0; width: ${W}px; height: ${H}px; background: radial-gradient(${TALL ? "900px 620px at 50% 57%" : "1100px 520px at 50% 50%"}, rgba(0,0,0,.74) 0%, rgba(0,0,0,.34) 55%, rgba(0,0,0,0) 100%); }`,
`    <div id="s1-cam" data-layout-allow-overflow>
      <div class="s1-wall" style="z-index:0"></div>
      ${win("ed", "rateLimiter.js — orbit-api", 400, 170, 720, 540, bars([[62], [40, "#514670"], [74], [55], [30, "#3d5670"], [68], [48], [80], [36, "#514670"], [58], [70], [44], [64], [28, "#3d5670"], [52]]))}
      ${win("t1", "claude — orbit-api", 70, 84, 560, 330, `<s>&gt; Review my changes</s>\n\n<em>●</em> Read src/rateLimiter.js\n<em>●</em> Run npm test\n<em>✻</em> Thinking…`)}
      ${win("cx", "Codex", 900, 104, 548, 380, `<s>Add error handling to src/api.js</s>\n\n<u>●</u> Reading src/api.js\n<u>●</u> Editing 1 file\n<u>◌</u> Working…`)}
      ${win("t2", "claude — orbit-web", 130, 520, 560, 360, `<s>&gt; Add a loading state to SessionList</s>\n\n<em>●</em> Read SessionList.jsx\n<em>●</em> Edit SessionList.jsx\n<em>✻</em> Waiting for approval…`)}
      ${win("ch", "Claude Code — orbit-docs", 820, 500, 600, 400, `<s>&gt; Tighten the rate limits section</s>\n\n<em>●</em> Read README.md\n<em>✻</em> Replying…`)}
      ${cursor(p)}
    </div>
    <div class="s1-scrim" id="s1-scrim" style="z-index:15;opacity:0"></div>
    ${type(p, 1, "More agents.", { x: center, y: ty, align: "center", size })}
    ${type(p, 2, "More windows.", { x: center, y: ty + size * 1.16, align: "center", size })}
    ${type(p, 3, "More distractions.", { x: center, y: ty + size * 2.32, align: "center", size })}`,
`    const A = ${cam({ ...view.full(), s: view.full().s * 0.98, x: view.full().x + 15 })}, B = ${cam({ ...view.full(), s: view.full().s * 1.05, x: view.full().x - 38, y: -20 })};
    tl.fromTo("#s1-cam", A, { ...B, duration: 5, ease: "none" }, 0);
    fadeIn(0.9);
    const wins = ["#s1-ed", "#s1-t1", "#s1-cx", "#s1-t2", "#s1-ch"];
    const focus = (sel, at) => {
      tl.to(wins.filter((w) => w !== sel), { opacity: 0.6, scale: 1, duration: 0.3, ease: "power2.out" }, at);
      tl.to(sel, { opacity: 1, scale: 1.018, duration: 0.3, ease: "power2.out" }, at);
      tl.set(wins, { zIndex: 2 }, at).set(sel, { zIndex: 6 }, at);
    };
    cursorShow(760, 470, 0.5);
    cursorTo(330, 250, 0.75, 0.45); click(1.2); focus("#s1-t1", 1.2);
    cursorTo(1180, 300, 1.75, 0.45); click(2.2); focus("#s1-cx", 2.2);
    cursorTo(400, 700, 2.75, 0.45); click(3.2); focus("#s1-t2", 3.2);
    cursorTo(1120, 720, 3.6, 0.4); click(4.0); focus("#s1-ch", 4.0);
    tl.fromTo("#s1-scrim", { opacity: 0 }, { opacity: 1, duration: 0.6 }, 0.9);
    typeIn(1, 1.2); typeDim(1, 2.2);
    typeIn(2, 2.2); typeDim(2, 3.2);
    typeIn(3, 3.2);
    fadeOut(4.35, 0.6);`),
  });
}

// ═════════ Scene 2 — the reveal (5–11)
{
  const p = "s2";
  const from = view.notch(TALL ? 1.2 : 1.35), to = view.notch(2.0);
  const cy = TALL ? 860 : 520;
  scenes.push({
    id: p, start: 5, duration: 6,
    html: scene(p, 6, `
    .s2-edge { position: absolute; left: 0; top: 0; width: ${SCREEN.w}px; height: 1px; background: linear-gradient(90deg, rgba(245,245,247,0) 6%, rgba(245,245,247,.34) 32%, rgba(245,245,247,.34) 68%, rgba(245,245,247,0) 94%); }
    .s2-screen { position: absolute; left: 0; top: 0; width: ${SCREEN.w}px; height: ${SCREEN.h}px; background: linear-gradient(180deg, #1a1a1c 0%, #0b0b0c 34%, #000 70%); }
    .s2-glow { position: absolute; left: ${NOTCH_CX - 420}px; top: -260px; width: 840px; height: 520px; background: radial-gradient(closest-side, rgba(245,245,247,.07), rgba(245,245,247,0)); }`,
`    <div id="s2-cam" data-layout-allow-overflow>
      <div class="s2-screen" id="s2-screen" style="z-index:0;opacity:0"></div>
      <div class="s2-glow" id="s2-glow" style="z-index:0;opacity:0"></div>
      <div class="s2-edge" id="s2-edge" style="z-index:1;opacity:0"></div>
      ${still("s2-n0", "notch-closed", 0, 1.26, NOTCH, 5)}
      ${video("s2-n1", "notch-reveal", 1.2, 3.3, NOTCH, 6)}
      ${still("s2-n2", "notch-open-new", 4.46, 1.54, NOTCH, 5)}
      ${cursor(p)}
    </div>
    ${type(p, 1, "Meet Perch.", { x: W / 2, y: cy, align: "center", size: TALL ? 110 : 136 })}
    ${type(p, 2, "Your AI agents. Always within reach.", { x: W / 2, y: cy + (TALL ? 160 : 176), align: "center", size: TALL ? 35 : 44 }, true)}`,
`    camTo(${cam(from)}, ${cam(to)}, 0, 4.2);
    tl.fromTo("#s2-screen", { opacity: 0 }, { opacity: 1, duration: 1.6, ease: "power2.out" }, 0.1);
    tl.fromTo("#s2-edge", { opacity: 0 }, { opacity: 1, duration: 1.4, ease: "power2.out" }, 0.1);
    tl.fromTo("#s2-glow", { opacity: 0 }, { opacity: 1, duration: 0.8, ease: "power2.out" }, 3.35);
    fadeIn(0.8);
    cursorShow(${NOTCH_CX + 210}, 250, 2.3);
    cursorTo(${NOTCH_CX + 18}, 22, 2.45, 0.9);
    cursorHide(3.9);
    typeIn(1, 3.55);
    typeIn(2, 3.9);
    fadeOut(5.65, 0.35);`),
  });
}

// ═════════ Scene 3 — chat without switching windows (11–19)
{
  const p = "s3";
  const close = view.notch(1.9);
  const t = typePos({ x: W / 2, y: 780, align: "center", size: 92 }, 1300);
  scenes.push({
    id: p, start: 11, duration: 8,
    html: scene(p, 8, ``,
`    <div id="s3-cam" data-layout-allow-overflow>
      ${workspace(p, 0.5)}
      ${still("s3-d0", "dock-tab", 0, 8, DOCK, 4)}
      ${still("s3-n0", "notch-closed", 0, 0.36, NOTCH, 5)}
      ${video("s3-n1", "notch-chat-type", 0.3, 3.27, NOTCH, 6, 1.5)}
      ${video("s3-n2", "notch-chat-steps", 3.55, 2.25, NOTCH, 7)}
      ${video("s3-n3", "notch-chat-retract", 5.78, 2.22, NOTCH, 8)}
      ${cursor(p)}
    </div>
    ${type(p, 1, "Stay in your flow.", t)}`,
`    camTo(${cam(view.full())}, ${cam(close)}, 0, 1.3);
    fadeIn(0.45);
    cursorShow(${NOTCH_CX + 240}, 300, 0.0);
    cursorTo(${NOTCH_CX + 30}, 20, 0.02, 0.42);
    cursorTo(${NOTCH_CX + 250}, 58, 2.9, 0.4); click(3.42);
    cursorTo(${NOTCH_CX + 330}, 330, 3.7, 0.6);
    cursorHide(5.9);
    tl.to("#s3-dim", { opacity: 0.68, duration: 0.6 }, 6.0);
    typeIn(1, 6.2);
    fadeOut(7.62, 0.38);`),
  });
}

// ═════════ Scene 4 — your agents, connected (19–28)
{
  const p = "s4";
  const termView = TALL ? view.point(620, 1.2) : { s: 1.45, x: 960 - 700 * 1.45, y: 0 };
  const dockView = view.dock(1.33);
  const close = view.notch(1.7);
  const t1 = typePos({ x: 150, y: 860, align: "left", size: 88 }, 1340);
  const t2 = typePos({ x: W / 2, y: 830, align: "center", size: 92 }, 1340);
  scenes.push({
    id: p, start: 19, duration: 9,
    html: scene(p, 9, `
    #s4-term { position: absolute; left: 210px; top: 250px; width: 720px; height: 380px; border-radius: 12px; background: #0e0e0f; border: 1px solid #2a2a2c; box-shadow: 0 30px 80px rgba(0,0,0,.7); overflow: hidden; }
    .s4-bar { height: 36px; display: flex; align-items: center; gap: 8px; padding: 0 14px; border-bottom: 1px solid #222224; color: #86868b; font-size: 12.5px; }
    .s4-bar i { width: 12px; height: 12px; border-radius: 50%; background: #3a3a3d; } .s4-bar span { margin-left: 10px; }
    .s4-body { padding: 18px 20px; font-family: var(--mono); font-size: 14.5px; line-height: 25px; color: #a1a1a6; }
    .s4-body p { margin: 0; white-space: pre; } .s4-body em { font-style: normal; color: var(--claude); } .s4-body s { text-decoration: none; color: #f5f5f7; }
    .s4-box { margin: 10px 0; padding: 9px 14px; border: 1px solid #3a3a3d; border-radius: 8px; color: #f5f5f7; white-space: normal; }
    #s4-typed { display: inline-block; overflow: hidden; vertical-align: bottom; white-space: pre; color: #f5f5f7; }`,
`    <div id="s4-cam" data-layout-allow-overflow>
      ${workspace(p, 0.62)}
      <div id="s4-term" data-layout-ignore style="z-index:2">
        <div class="s4-bar"><i></i><i></i><i></i><span>Terminal — orbit-web</span></div>
        <div class="s4-body">
          <p>~/Developer/orbit-web <em>$</em> <span id="s4-typed" style="width:0ch">claude</span></p>
          <div class="s4-box" id="s4-l1" style="opacity:0">&gt; Add a loading state to SessionList and error handling to src/api.js</div>
          <p id="s4-l2" style="opacity:0"><em>●</em> List project files</p>
          <p id="s4-l3" style="opacity:0"><em>●</em> Read src/components/SessionList.jsx</p>
          <p id="s4-l4" style="opacity:0"><em>✻</em> Thinking…</p>
        </div>
      </div>
      ${still("s4-d0", "dock-tab", 0, 3.02, DOCK, 4)}
      ${video("s4-d1", "dock-live-a", 3.0, 1.35, DOCK, 5)}
      ${video("s4-d2", "dock-live-b", 4.33, 0.95, DOCK, 6)}
      ${video("s4-d3", "dock-live-c", 5.26, 1.7, DOCK, 7)}
      ${still("s4-d4", "dock-tab", 6.94, 2.06, DOCK, 4)}
      ${still("s4-n0", "notch-closed", 0, 0.86, NOTCH, 5)}
      ${video("s4-n1", "notch-outside", 0.8, 5.44, NOTCH, 8)}
      ${video("s4-n2", "notch-continue", 6.2, 2.8, NOTCH, 9)}
      ${cursor(p)}
    </div>
    ${type(p, 1, "Start anywhere.", t1)}
    ${type(p, 2, "Continue here.", t2)}`,
`    camTo(${cam(termView)}, ${cam(termView)}, 0, 0.1);
    camTo(${cam(termView)}, ${cam(dockView)}, 2.5, 1.0);
    camTo(${cam(dockView)}, ${cam(close)}, 6.3, 1.0);
    fadeIn(0.4);
    tl.fromTo("#s4-typed", { width: "0ch" }, { width: "6ch", duration: 0.5, ease: "steps(6)" }, 0.25);
    tl.fromTo("#s4-l1", { opacity: 0 }, { opacity: 1, duration: 0.2 }, 0.95);
    tl.fromTo("#s4-l2", { opacity: 0 }, { opacity: 1, duration: 0.2 }, 1.5);
    tl.fromTo("#s4-l3", { opacity: 0 }, { opacity: 1, duration: 0.2 }, 2.0);
    tl.fromTo("#s4-l4", { opacity: 0 }, { opacity: 1, duration: 0.2 }, 2.4);
    typeIn(1, 1.7); typeOut(1, 4.9);
    cursorShow(1180, 560, 2.5);
    cursorTo(1502, 490, 2.6, 0.5);
    cursorTo(1320, 362, 3.5, 0.5); click(4.3);
    cursorTo(1228, 646, 5.2, 0.6); click(6.3);
    cursorHide(6.7);
    tl.to("#s4-term", { opacity: 0, duration: 0.5 }, 6.3);
    tl.to("#s4-dim", { opacity: 0.78, duration: 0.6 }, 6.3);
    typeIn(2, 6.9);
    fadeOut(8.62, 0.38);`),
  });
}

// ═════════ Scene 5 — manage multiple agents (28–37)
{
  const p = "s5";
  const dockView = view.dock(1.33);
  const close = view.notch(1.7);
  const t1 = typePos({ x: 150, y: 470, align: "left", size: 104 }, 1330);
  const t2 = typePos({ x: 150, y: 470, align: "left", size: 104 }, 1330);
  scenes.push({
    id: p, start: 28, duration: 9,
    html: scene(p, 9, ``,
`    <div id="s5-cam" data-layout-allow-overflow>
      ${workspace(p, 0.66)}
      ${video("s5-n1", "notch-multi-a", 0, 7.42, NOTCH, 8)}
      ${video("s5-n2", "notch-multi-b", 7.4, 1.6, NOTCH, 9)}
      ${video("s5-d1", "dock-multi-a", 0, 1.85, DOCK, 5)}
      ${video("s5-d2", "dock-multi-b", 1.83, 3.55, DOCK, 6)}
      ${video("s5-d3", "dock-multi-c", 5.36, 1.64, DOCK, 7)}
      ${video("s5-d4", "dock-multi-d", 6.98, 1.8, DOCK, 6)}
      ${still("s5-d5", "dock-tab", 8.76, 0.24, DOCK, 4)}
      <div class="s5-hl" id="s5-hl" style="left:1150px;top:333px;width:354px;height:112px;z-index:30;opacity:0"></div>
      ${cursor(p)}
    </div>
    ${type(p, 1, "One space.", t1)}
    ${type(p, 2, "Multiple agents.", t2)}`,
`    const A = ${cam(dockView)}, B = ${cam({ ...dockView, s: dockView.s * 1.04, x: W - SCREEN.w * dockView.s * 1.04 })};
    camTo(A, B, 0, 7.6);
    camTo(B, ${cam(close)}, 7.7, 0.9);
    fadeIn(0.4);
    tl.fromTo("#s5-hl", { opacity: 0, scale: 1.03 }, { opacity: 1, scale: 1, duration: 0.4, ease: "power2.out" }, 0.85).to("#s5-hl", { opacity: 0, duration: 0.5 }, 1.6);
    typeIn(1, 0.7); typeOut(1, 3.3);
    typeIn(2, 3.7); typeOut(2, 7.3);
    cursorShow(1250, 600, 0.9);
    cursorTo(1330, 247, 1.4, 0.55); click(2.0);
    cursorTo(1340, 330, 2.6, 0.5);
    cursorTo(1412, 289, 4.7, 0.5); click(5.3);
    cursorTo(1320, 414, 7.2, 0.5); click(7.9);
    cursorHide(8.2);
    fadeOut(8.62, 0.38);`),
  });
}

// ═════════ Scene 6 — you're still in control (37–44)
{
  const p = "s6";
  const close = view.notch(1.8);
  const t = typePos({ x: W / 2, y: 850, align: "center", size: 88 }, 1320);
  scenes.push({
    id: p, start: 37, duration: 7,
    html: scene(p, 7, ``,
`    <div id="s6-cam" data-layout-allow-overflow>
      ${workspace(p, 0.66)}
      ${still("s6-d0", "dock-tab", 0, 7, DOCK, 4)}
      ${video("s6-n1", "notch-approval", 0, 7.0, NOTCH, 8)}
      ${cursor(p)}
    </div>
    ${type(p, 1, "Powerful agents.", t)}
    ${type(p, 2, "You’re still in control.", t)}`,
`    const A = ${cam(close)}, B = ${cam(view.notch(1.88))};
    camTo(A, B, 0, 7);
    fadeIn(0.4);
    typeIn(1, 0.5); typeOut(1, 3.1);
    cursorShow(${NOTCH_CX + 330}, 420, 2.9);
    cursorTo(${NOTCH.x + 642}, 225, 3.1, 0.8); click(4.32);
    cursorTo(${NOTCH_CX + 340}, 360, 4.8, 0.6);
    cursorHide(5.3);
    typeIn(2, 4.7);
    fadeOut(6.62, 0.38);`),
  });
}

// ═════════ Scene 7 — make it feel alive (44–51)
{
  const p = "s7";
  const a = view.notch(1.9), b = TALL ? view.dock(1.3, -40) : { s: 1.6, x: W - SCREEN.w * 1.6, y: -70 }, c = view.notch(2.4);
  const t = typePos({ x: W / 2, y: 800, align: "center", size: 104 }, 1320);
  scenes.push({
    id: p, start: 44, duration: 7,
    html: scene(p, 7, `
    #s7-drop { position: absolute; left: 0; top: 0; width: 120px; height: 120px; border-radius: 22px; box-shadow: 0 18px 40px rgba(0,0,0,.6); }`,
`    <div id="s7-cam" data-layout-allow-overflow>
      ${workspace(p, 0.66)}
      ${still("s7-d0", "dock-tab", 0, 1.87, DOCK, 4)}
      ${video("s7-d1", "dock-switch", 1.85, 2.8, DOCK, 6)}
      ${still("s7-d2", "dock-tab", 4.63, 2.37, DOCK, 4)}
      ${video("s7-n1", "notch-attach", 0, 1.85, NOTCH, 8)}
      ${still("s7-n2", "notch-closed", 1.83, 2.84, NOTCH, 5)}
      ${video("s7-n3", "notch-done", 4.65, 2.35, NOTCH, 8)}
      <img id="s7-drop" src="assets/branding/perch-icon.png" alt="" style="z-index:35;opacity:0" />
    </div>
    ${type(p, 1, "Native.", t)}
    ${type(p, 2, "Lightweight.", t)}
    ${type(p, 3, "Alive.", t)}`,
`    camTo(${cam(a)}, ${cam({ ...a, s: a.s * 1.03, x: W / 2 - NOTCH_CX * a.s * 1.03 })}, 0, 1.85);
    tl.set("#s7-cam", ${cam(b)}, 1.85);
    tl.to("#s7-cam", { x: ${(b.x - 24).toFixed(1)}, duration: 2.8, ease: "none" }, 1.85);
    tl.set("#s7-cam", ${cam(c)}, 4.65);
    tl.to("#s7-cam", { scale: ${(c.s * 0.96).toFixed(3)}, x: ${(W / 2 - NOTCH_CX * c.s * 0.96).toFixed(1)}, duration: 2.35, ease: "none" }, 4.65);
    fadeIn(0.3);
    tl.fromTo("#s7-drop", { x: ${NOTCH_CX + 240}, y: 300, scale: 1, opacity: 0 }, { x: ${NOTCH_CX - 260}, y: 6, scale: 0.28, opacity: 1, duration: 0.42, ease: "power3.in" }, 0.0)
      .to("#s7-drop", { opacity: 0, duration: 0.08 }, 0.42);
    typeIn(1, 0.25); typeOut(1, 1.5);
    typeIn(2, 2.1); typeOut(2, 4.3);
    typeIn(3, 5.0);
    fadeOut(6.55, 0.45);`),
  });
}

// ═════════ Scene 8 — brand finale (51–60)
{
  const p = "s8";
  const full = view.full();
  const iconSize = TALL ? 320 : 300;
  const iy = TALL ? 540 : 170;
  const mid = W / 2;
  const k = iconSize / 1024; // the icon PNG is 1024 px: body 100–922, notch 345–680 × 100–250
  const body = { x: mid - iconSize / 2 + 100 * k, y: iy + 100 * k, width: 822 * k, height: 822 * k, borderRadius: 186 * k };
  const mark = { x: mid - iconSize / 2 + 345 * k, y: iy + 100 * k, width: 335 * k, height: 150 * k, borderBottomLeftRadius: 50 * k, borderBottomRightRadius: 50 * k };
  // The real closed notch as it sits in the frame at the full view: 192 × 32 pt, top centre.
  const real = { x: full.x + (NOTCH_CX - 96) * full.s, y: 0, width: 192 * full.s, height: 32 * full.s, borderBottomLeftRadius: 12 * full.s, borderBottomRightRadius: 12 * full.s };
  const js = (o) => JSON.stringify(Object.fromEntries(Object.entries(o).map(([key, v]) => [key, Number(v.toFixed(2))])));
  const textY = iy + iconSize + (TALL ? 30 : 6);
  scenes.push({
    id: p, start: 51, duration: 9,
    html: scene(p, 9, `
    #s8-card { position: absolute; left: 0; top: 0; background: linear-gradient(180deg, #1d1d1f 0%, #121213 100%); }
    #s8-mark { position: absolute; left: 0; top: 0; background: #000; }
    #s8-icon { position: absolute; left: ${mid - iconSize / 2}px; top: ${iy}px; width: ${iconSize}px; height: ${iconSize}px; }
    #s8-word { position: relative; margin: 0; font-size: ${TALL ? 132 : 148}px; font-weight: 600; letter-spacing: -0.055em; line-height: 1; color: var(--text); white-space: nowrap; }
    #s8-cta { position: relative; display: inline-block; padding: 16px 34px; border-radius: 999px; background: var(--text); color: #0a0a0a; font-size: ${TALL ? 30 : 32}px; font-weight: 600; letter-spacing: -0.02em; white-space: nowrap; }
    #s8-pet { position: absolute; left: ${mid - 54}px; top: ${textY + (TALL ? 520 : 440)}px; width: 108px; height: 66px; overflow: hidden; }`,
`    <div id="s8-cam" data-layout-allow-overflow>
      ${workspace(p, 0.66)}
      ${still("s8-n0", "notch-closed", 0, 1.3, NOTCH, 5)}
    </div>
    <div id="s8-black" style="position:absolute;left:0;top:0;width:${W}px;height:${H}px;background:#000;z-index:7;opacity:0"></div>
    <div id="s8-card" style="z-index:8;opacity:0"></div>
    <div id="s8-mark" style="z-index:9;opacity:0"></div>
    <img id="s8-icon" src="assets/branding/perch-icon.png" alt="" style="z-index:10;opacity:0" />
    <div style="position:absolute;left:${mid}px;top:${textY}px;transform:translate(-50%,0);z-index:20"><h1 id="s8-word" style="opacity:0">perch.</h1></div>
    ${type(p, 1, "Your AI agents.", { x: mid, y: textY + (TALL ? 200 : 186), align: "center", size: TALL ? 44 : 46 }, true)}
    ${type(p, 2, "Always within reach.", { x: mid, y: textY + (TALL ? 258 : 242), align: "center", size: TALL ? 44 : 46 }, true)}
    ${type(p, 3, "Available for macOS.", { x: mid, y: textY + (TALL ? 200 : 186), align: "center", size: TALL ? 44 : 46 }, true)}
    <div style="position:absolute;left:${mid}px;top:${textY + (TALL ? 286 : 268)}px;transform:translate(-50%,0);z-index:20"><div id="s8-cta" style="opacity:0">Join the beta</div></div>
    <div id="s8-pet" data-layout-allow-overflow style="z-index:20;opacity:0"><video id="s8-petv" class="clip" data-start="6.4" data-duration="2.6" data-track-index="12" data-hf-media-start-basis="local" src="assets/recordings/notch-outside.webm" muted playsinline data-media-start="1.6" style="position:absolute;left:-576px;top:-6px;width:2304px;height:2601px;"></video></div>`,
`    camTo(${cam(full)}, ${cam(full)}, 0, 0.1);
    fadeIn(0.4);
    // The desktop falls away to a dark screen; the notch stays.
    tl.fromTo("#s8-card", { x: 0, y: 0, width: ${W}, height: ${H}, borderRadius: 0, opacity: 0 }, { opacity: 1, duration: 1.1, ease: "power2.inOut" }, 0.1);
    tl.fromTo("#s8-black", { opacity: 0 }, { opacity: 1, duration: 1.1, ease: "power2.inOut" }, 0.1);
    tl.fromTo("#s8-mark", ${js(real)}, { opacity: 1, duration: 0.3 }, 0.9);
    // The screen and its notch draw in to become the mark.
    tl.to("#s8-card", { ...${js(body)}, duration: 1.15, ease: "power3.inOut" }, 1.3);
    tl.to("#s8-mark", { ...${js(mark)}, duration: 1.15, ease: "power3.inOut" }, 1.3);
    tl.fromTo("#s8-icon", { opacity: 0 }, { opacity: 1, duration: 0.45, ease: "power2.out" }, 2.3);
    tl.to(["#s8-card", "#s8-mark"], { opacity: 0, duration: 0.2 }, 2.75);
    tl.fromTo("#s8-word", { opacity: 0, y: 26 }, { opacity: 1, y: 0, duration: 0.7, ease: "power3.out" }, 2.75);
    typeIn(1, 3.8); typeIn(2, 4.2);
    typeOut(1, 5.55); typeOut(2, 5.55);
    typeIn(3, 6.0);
    tl.fromTo("#s8-cta", { opacity: 0, y: 18 }, { opacity: 1, y: 0, duration: 0.55, ease: "power3.out" }, 6.35);
    tl.fromTo("#s8-pet", { opacity: 0, y: 10 }, { opacity: 1, y: 0, duration: 0.5, ease: "power2.out" }, 6.9);
    fadeOut(8.3, 0.65);`),
  });
}

// ───────── write the scene files and the root
mkdirSync(join(ROOT, "compositions"), { recursive: true });
const names = ["problem", "reveal", "chat", "connected", "multiple", "control", "alive", "finale"];
const hosts = scenes.map((s, i) => {
  const file = `compositions/scene-${i + 1}-${names[i]}.html`;
  writeFileSync(join(ROOT, file), s.html);
  return `      <div id="${s.id}" class="clip" data-composition-id="${s.id}" data-composition-src="${file}" data-start="${s.start}" data-duration="${s.duration}" data-track-index="1" data-width="${W}" data-height="${H}"></div>`;
});

writeFileSync(join(ROOT, "index.html"), `<!doctype html>
<!-- Generated by tools/build-scenes.mjs (${FORMAT}). Edit the generator, then rebuild. -->
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=${W}, height=${H}" />
    <script src="https://cdn.jsdelivr.net/npm/gsap@3.15.0/dist/gsap.min.js"></script>
    <style>
      * { margin: 0; padding: 0; box-sizing: border-box; }
      html, body { margin: 0; width: ${W}px; height: ${H}px; overflow: hidden; background: #000; }
      #root { position: relative; width: ${W}px; height: ${H}px; background: #000; overflow: hidden; }
    </style>
  </head>
  <body>
    <div id="root" data-composition-id="main" data-start="0" data-duration="60" data-width="${W}" data-height="${H}">
${hosts.join("\n")}
      <audio id="music" data-start="0" data-duration="59.98" data-track-index="20" data-volume="1" src="assets/audio/music-bed.wav"></audio>
      <audio id="sfx" data-start="0" data-duration="60" data-track-index="21" data-volume="0.45" src="assets/audio/sfx.wav"></audio>
      <audio id="voice" data-start="0" data-duration="60" data-track-index="22" data-volume="0.88" src="assets/audio/voice.wav"></audio>
    </div>
    <script>
      window.__timelines = window.__timelines || {};
      const tl = gsap.timeline({ paused: true });
      tl.set({}, {}, 60);
      window.__timelines["main"] = tl;
    </script>
  </body>
</html>
`);
console.log(`built ${scenes.length} scenes, ${W}×${H}`);

#!/usr/bin/env node
// film/data.js: loudness of each voice line, 60 a second, so the wire can move with it, and the waits behind the graph.
//   node tools/make-data.mjs [waits.json]
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync, existsSync } from "node:fs";
const lines = { quick: "agent-quick", where: "agent-where", answer: "person-answer", gotit: "agent-gotit", done: "agent-done", hello: "agent-hello", there: "agent-there", pickup: "person-hello", bye: "person-bye" }, voice = {};
for (const [k, f] of Object.entries(lines)) {
  const b = execFileSync("ffmpeg", ["-v", "error", "-i", `assets/voice/${f}.wav`, "-f", "f32le", "-ac", "1", "-ar", "48000", "-"], { maxBuffer: 1 << 26 });
  const a = new Float32Array(b.buffer, b.byteOffset, b.length / 4), out = [];
  for (let i = 0; i < a.length; i += 800) { let s = 0, n = 0; for (let j = i; j < Math.min(a.length, i + 800); j++, n++) s += a[j] * a[j]; out.push(+Math.min(1, Math.sqrt(s / n) * 4.2).toFixed(3)); }
  voice[k] = out;
}
const old = existsSync("film/data.js") ? JSON.parse(readFileSync("film/data.js", "utf8").match(/waits: (\[.*?\])/)[1]) : [];
const waits = process.argv[2] ? JSON.parse(readFileSync(process.argv[2], "utf8")) : old;
writeFileSync("film/data.js", `// Written by tools/make-data.mjs.\nwindow.DATA = {\n  // minutes an agent waited for a reply, in order\n  waits: ${JSON.stringify(waits)},\n  voice: ${JSON.stringify(voice)}\n};\n`);

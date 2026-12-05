// Records art/demo.gif: a scripted ~16 s tour of every behaviour, rendered by
// the web demo at a fixed timestep (deterministic, no real-time input).
// Usage: node tools/record-demo.mjs   (needs ffmpeg on PATH)
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { startServer } from './serve.mjs';
import { launch } from './browser.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const FPS = 20, DT = 1 / FPS;
const out = path.join(ROOT, 'art', 'demo.gif');
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'typurr-frames-'));

// timeline: [time, action, ...args]
const T = [];
let t = 0.6;
const type = (text, cps = 9) => {
  for (const ch of text) {
    const id = ch === ' ' ? 'space' : ch === '\n' ? 'return' : ch === '!' ? '1' : ch.toLowerCase();
    const label = ch === ' ' ? 'space' : ch === '\n' ? '⏎' : ch.toUpperCase();
    T.push([t, 'keyDown', id, label]);
    T.push([t + 0.07, 'keyUp', id]);
    t += 1 / cps;
  }
};
T.push([0, 'pointerAt', 470, 20]);
type('hello world\n');
t += 0.3;
// pointer orbit: eyes follow, pupils round up when close
for (let i = 0; i <= 24; i++) {
  const a = (i / 24) * Math.PI * 2;
  const r = 260 - i * 6;
  T.push([t + i * 0.05, 'pointerAt', 220 + Math.cos(a) * r, 160 + Math.sin(a) * r * 0.7]);
  T.push([t + i * 0.05, 'mouseMoved', -Math.sin(a) * 14, Math.cos(a) * 10]);
}
t += 1.3;
T.push([t, 'mouseButton', 'left', true]); T.push([t + 0.25, 'mouseButton', 'left', false]);
for (let i = 0; i < 6; i++) T.push([t + 0.35 + i * 0.06, 'scroll', 40]);
t += 0.8;
T.push([t, 'mouseButton', 'left', true]);
t += 0.1; type('asdf', 7);
T.push([t + 0.1, 'mouseButton', 'left', false]);
t += 0.5;
T.push([t, 'petStart', 230, 140]);
for (let i = 1; i <= 12; i++) T.push([t + i * 0.12, 'petMove', 230 + Math.sin(i) * 30, 140]);
t += 1.8; T.push([t, 'petEnd']);
t += 0.4; T.push([t, 'forceState', 'daydream']);
t += 4.2; T.push([t, 'forceState', 'sleep']);
t += 4.6;
type('j', 5);
t += 1.0;
T.push([t, 'pointerAt', 300, 360]);
type('hi!', 6);
const END = t + 0.8;
T.sort((a, b) => a[0] - b[0]);

const server = await startServer(0);
const browser = await launch();
const ctx = await browser.newContext({ viewport: { width: 1200, height: 800 }, deviceScaleFactor: 2 });
const page = await ctx.newPage();
await page.goto(`http://127.0.0.1:${server.address().port}/demo/`);
await page.waitForFunction(() => window.typurr);
await page.evaluate(() => { typurr.manual(true); typurr.opts.size = 'medium'; typurr.layout(); });

let ti = 0, frame = 0;
for (let now = 0; now <= END; now += DT, frame++) {
  const due = [];
  while (ti < T.length && T[ti][0] <= now) due.push(T[ti++]);
  const url = await page.evaluate(({ due, dt }) => {
    const b = typurr.brain;
    for (const [, fn, ...args] of due) b[fn](...args);
    typurr.step(dt / 4, 4);
    const st = document.getElementById('stage');
    const ov = document.getElementById('overlay');
    const c = document.createElement('canvas');
    c.width = st.width; c.height = st.height;
    const g = c.getContext('2d');
    g.fillStyle = '#f6efe2'; g.fillRect(0, 0, c.width, c.height);
    g.drawImage(st, 0, 0);
    if (ov) g.drawImage(ov, 0, 0);
    return c.toDataURL('image/png');
  }, { due, dt: DT });
  fs.writeFileSync(path.join(tmp, `f${String(frame).padStart(4, '0')}.png`), Buffer.from(url.split(',')[1], 'base64'));
}
await browser.close(); server.close();

execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-framerate', String(FPS), '-i', path.join(tmp, 'f%04d.png'),
  '-vf', 'scale=440:-1:flags=lanczos,split[a][b];[a]palettegen=reserve_transparent=0:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle',
  out]);
execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-framerate', String(FPS), '-i', path.join(tmp, 'f%04d.png'),
  '-vf', 'scale=880:-2:flags=lanczos,format=yuv420p', '-c:v', 'libx264', '-crf', '24', '-movflags', '+faststart', out.replace('.gif', '.mp4')]);
fs.rmSync(tmp, { recursive: true });
console.log(`wrote ${out} (${frame} frames, ${(fs.statSync(out).size / 1e6).toFixed(1)} MB)`);

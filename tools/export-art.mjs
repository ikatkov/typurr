// Generates everything under art/ from the demo source using the 3D WebGL renderer:
//   art/poses/*.png|pose.json  key poses (driven through the real CatBrain) + contact sheet
//   art/coats/*.png            every coat + a labelled contact sheet
//   art/themes/_sheet.png      desk themes contact sheet
//   art/icon/                  AppIcon-1024.png, AppIcon.appiconset/
//   art/menubar/               MenuBarIcon(.imageset) template icons
//   art/data/*.json            keyboard table, coats, themes, timing, geometry
//
// Usage: (cd tools && npm install) && node tools/export-art.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { startServer } from './serve.mjs';
import { launch } from './browser.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SRC = path.join(ROOT, 'demo', 'src');
const ART = path.join(ROOT, 'art');
const imp = (f) => import(path.join(SRC, f));

const { SvgPainter } = await imp('painter.js');
const { defaultPose } = await imp('renderer.js');
const { CatBrain, DEFAULT_TIMING } = await imp('brain.js');
const { COATS, THEMES, INK } = await imp('coats.js');
const { ROWS, INPUT_MAP, LEFT_HAND, THUMB, ACCENT, MOD } = await imp('keymap.js');
const G = await imp('geometry.js');
const { drawMenuBarIcon } = await imp('icons.js');

// deterministic randomness (blinks etc.)
let seed = 7;
Math.random = () => { seed = (seed * 1664525 + 1013904223) % 4294967296; return seed / 4294967296; };

const mkdir = (d) => fs.mkdirSync(d, { recursive: true });
const W = G.SCENE.w, H = G.SCENE.h;

// ------------------------------------------------------------------ poses
function run(b, seconds) { for (let t = 0; t < seconds; t += 1 / 60) b.tick(1 / 60); }
function noBlink(b) { b.nextBlink = 1e9; b.nextEar = 1e9; }
const POSES = {
  idle: (b) => { b.pointerAt(300, 60); run(b, 1.2); },
  'look-up': (b) => { b.pointerAt(80, -320); run(b, 1.4); },
  'look-near': (b) => { b.pointerAt(150, 250); run(b, 1.2); },
  typing: (b) => { b.pointerAt(240, 330); run(b, 0.6); b.keyDown('f', 'F'); run(b, 0.05); b.keyUp('f'); run(b, 0.05); b.keyDown('k', 'K'); run(b, 0.12); },
  'typing-two-hands': (b) => { b.pointerAt(240, 330); run(b, 0.6); b.keyDown('w', 'W'); b.keyDown('o', 'O'); run(b, 0.15); },
  'space-bar': (b) => { b.pointerAt(240, 330); run(b, 0.6); b.keyDown('space', 'space'); run(b, 0.15); },
  'mouse-lean': (b) => { b.pointerAt(440, 120); b.mouseMoved(30, 8); run(b, 0.4); b.mouseButton('left', true); run(b, 0.6); },
  'mouse-and-key': (b) => { b.pointerAt(420, 300); b.mouseMoved(30, 10); run(b, 0.3); b.mouseButton('left', true); b.keyDown('s', 'S'); run(b, 0.15); },
  pet: (b) => { run(b, 0.3); b.petStart(250, 130); run(b, 1.35); },
  daydream: (b) => { run(b, 0.2); b.forceState('daydream'); run(b, 5); },
  sleep: (b) => { run(b, 0.2); b.forceState('sleep'); run(b, 7.3); },
  'wake-startle': (b) => { run(b, 0.2); b.forceState('sleep'); run(b, 5); b.keyDown('j', 'J'); run(b, 0.15); },
  'wake-shake': (b) => { run(b, 0.2); b.forceState('sleep'); run(b, 5); b.keyDown('j', 'J'); b.keyUp('j'); run(b, 0.52); },
  'left-handed': (b) => { b.setOptions({ mirrored: true }); b.pointerAt(240, 330); b.mouseMoved(-20, 5); run(b, 0.3); b.mouseButton('left', true); b.keyDown('d', 'D'); run(b, 0.15); },
  privacy: (b) => { b.setOptions({ privacy: true }); run(b, 0.5); b.keyDown('h', 'H'); b.keyDown('a', 'A'); run(b, 0.15); },
};
function posed(name) {
  seed = 7;
  const b = new CatBrain();
  noBlink(b);
  POSES[name](b);
  return b.pose;
}
function serializePose(pose) {
  return { ...pose, keys: Object.fromEntries(pose.keys) };
}
function dataUrlToBuffer(url) {
  return Buffer.from(url.split(',')[1], 'base64');
}

// ------------------------------------------------------------------ browser setup (WebGL 3D)
const server = await startServer(0);
const browser = await launch();

const ctx3d = await browser.newContext({ viewport: { width: 1200, height: 900 }, deviceScaleFactor: 2 });
const page3d = await ctx3d.newPage();
await page3d.goto(`http://127.0.0.1:${server.address().port}/demo/`);
await page3d.waitForFunction(() => window.typurr && window.typurr.renderer3d);
await page3d.evaluate(({ W, H }) => {
  typurr.manual(true);
  typurr.setCanvasSize(W, H, 2);
}, { W, H });

async function render3DPng(pose, coat = 'tuxedo', theme = 'oat', opts = {}, scale = 2) {
  const sp = serializePose(pose);
  const url = await page3d.evaluate(({ sp, coat, theme, opts, W, H, scale }) => {
    typurr.setCanvasSize(W, H, 2);
    typurr.renderPose(sp, coat, theme, opts);
    const st = document.getElementById('stage');
    const ov = document.getElementById('overlay');
    const outW = Math.round(W * scale);
    const outH = Math.round(H * scale);
    const c = document.createElement('canvas');
    c.width = outW; c.height = outH;
    const g = c.getContext('2d');
    g.imageSmoothingEnabled = true;
    g.imageSmoothingQuality = 'high';
    g.drawImage(st, 0, 0, outW, outH);
    if (ov) g.drawImage(ov, 0, 0, outW, outH);
    return c.toDataURL('image/png');
  }, { sp, coat, theme, opts, W, H, scale });
  return dataUrlToBuffer(url);
}

async function renderSheetPng(cells, cols, cellW, cellH, title, dpr = 1.5) {
  const payload = cells.map((c) => ({
    pose: serializePose(c.pose),
    coat: c.coat,
    theme: c.theme || 'oat',
    opts: c.opts || {},
    label: c.label,
  }));
  const url = await page3d.evaluate(({ payload, cols, cellW, cellH, title, dpr, W, H, INK }) => {
    typurr.setCanvasSize(W, H, 2);
    const rows = Math.ceil(payload.length / cols);
    const pad = 20, labelH = 26, head = title ? 56 : 0;
    const SW = cols * cellW + pad * 2;
    const SH = head + rows * (cellH + labelH) + pad * 2;

    const sheetCanvas = document.createElement('canvas');
    sheetCanvas.width = Math.round(SW * dpr);
    sheetCanvas.height = Math.round(SH * dpr);
    const g = sheetCanvas.getContext('2d');
    g.scale(dpr, dpr);
    g.imageSmoothingEnabled = true;
    g.imageSmoothingQuality = 'high';

    g.fillStyle = '#f6efe2';
    g.fillRect(0, 0, SW, SH);

    if (title) {
      g.fillStyle = INK;
      g.font = '800 24px ui-rounded, "SF Pro Rounded", system-ui, -apple-system, sans-serif';
      g.textAlign = 'center';
      g.textBaseline = 'middle';
      g.fillText(title, SW / 2, pad + 18);
    }

    const st = document.getElementById('stage');
    const ov = document.getElementById('overlay');

    payload.forEach((c, i) => {
      typurr.renderPose(c.pose, c.coat, c.theme, c.opts);
      const x = pad + (i % cols) * cellW;
      const y = pad + head + Math.floor(i / cols) * (cellH + labelH);
      g.drawImage(st, x, y, cellW, cellH);
      if (ov) g.drawImage(ov, x, y, cellW, cellH);
      g.fillStyle = INK;
      g.font = '700 15px ui-rounded, "SF Pro Rounded", system-ui, -apple-system, sans-serif';
      g.textAlign = 'center';
      g.textBaseline = 'middle';
      g.fillText(c.label, x + cellW / 2, y + cellH + 12);
    });
    return sheetCanvas.toDataURL('image/png');
  }, { payload, cols, cellW, cellH, title, dpr, W, H, INK });
  return dataUrlToBuffer(url);
}

async function pngFromSvg(svg, file, w, h, scale) {
  const ctx = await browser.newContext({ deviceScaleFactor: scale, viewport: { width: Math.ceil(w), height: Math.ceil(h) } });
  const pg = await ctx.newPage();
  await pg.setContent(`<!doctype html><html><body style="margin:0;background:transparent">${svg.replace('<svg ', `<svg style="display:block;width:${w}px;height:${h}px" `)}</body></html>`);
  await pg.locator('svg').screenshot({ path: file, omitBackground: true });
  await ctx.close();
}

// ------------------------------------------------------------------ poses
const posesDir = path.join(ART, 'poses');
mkdir(posesDir);
const poseCells = [];
for (const name of Object.keys(POSES)) {
  const pose = posed(name);
  fs.writeFileSync(path.join(posesDir, `${name}.pose.json`), JSON.stringify({
    coat: 'tuxedo', theme: 'oat', options: { showMat: false }, scale: 2,
    pose: serializePose(pose),
  }, (k, v) => (typeof v === 'number' ? +v.toFixed(4) : v), 1) + '\n');
  const png = await render3DPng(pose, 'tuxedo', 'oat', { showMat: false }, 2);
  fs.writeFileSync(path.join(posesDir, `${name}.png`), png);
  poseCells.push({ pose: structuredClone(pose), coat: 'tuxedo', label: name });
}
fs.writeFileSync(
  path.join(posesDir, '_sheet.png'),
  await renderSheetPng(poseCells, 4, 300, 262, 'Typurr · key poses', 1.5),
);

// ------------------------------------------------------------------ coats
const coatsDir = path.join(ART, 'coats');
mkdir(coatsDir);
const idle = posed('idle');
const coatCells = [];
for (const c of COATS) {
  const png = await render3DPng(idle, c.id, 'oat', { showMat: false }, 1);
  fs.writeFileSync(path.join(coatsDir, `${c.id}.png`), png);
  coatCells.push({ pose: idle, coat: c.id, label: c.name });
}
fs.writeFileSync(
  path.join(coatsDir, '_sheet.png'),
  await renderSheetPng(coatCells, 5, 260, 228, 'Typurr · coats', 1.5),
);

// ------------------------------------------------------------------ themes
const themesDir = path.join(ART, 'themes');
mkdir(themesDir);
const typing = posed('typing-two-hands');
fs.writeFileSync(
  path.join(themesDir, '_sheet.png'),
  await renderSheetPng(
    THEMES.map((t) => ({ pose: typing, coat: 'ginger', theme: t.id, label: t.name })),
    4, 300, 262, 'Typurr · desk themes', 1.5,
  ),
);

// ------------------------------------------------------------------ app icon (3D cat on Apple squircle)
const iconDir = path.join(ART, 'icon');
const setDir = path.join(iconDir, 'AppIcon.appiconset');
mkdir(setDir);
{
  // Build lively icon pose: left paw pressing 'f', right paw cocked ready at chest, bright eyes
  seed = 7;
  const ib = new CatBrain();
  noBlink(ib);
  ib.pointerAt(260, 240);
  run(ib, 0.5);
  ib.keyDown('k', 'K'); run(ib, 0.05); ib.keyUp('k'); run(ib, 0.04);
  ib.keyDown('f', 'F'); run(ib, 0.12);
  const iconPose = serializePose(ib.pose);
  iconPose.labels = []; // no key popup bubble in the app icon
  iconPose.pupilRound = 0.85;
  iconPose.blush = 0.45;

  const icon1024Url = await page3d.evaluate(({ iconPose, W, H }) => {
    typurr.setCanvasSize(W, H, 3);
    typurr.renderPose(iconPose, 'tuxedo', 'oat', { showMat: false, showMouse: false, showTail: false });
    const st = document.getElementById('stage');

    const S = 1024, inset = 100, size = 824, r = 185;
    const c = document.createElement('canvas');
    c.width = S; c.height = S;
    const g = c.getContext('2d');
    g.imageSmoothingEnabled = true;
    g.imageSmoothingQuality = 'high';

    const roundRect = (x, y, w, h, rad) => {
      g.beginPath();
      g.roundRect(x, y, w, h, rad);
    };

    // Soft baked macOS squircle drop shadow
    for (let i = 8; i >= 1; i--) {
      roundRect(inset - i * 1.5, inset + 10 + i * 1.8, size + i * 3, size + i * 1.5, r + i * 2);
      g.fillStyle = 'rgba(0,0,0,0.018)';
      g.fill();
    }

    // Warm sunny radial gradient background
    roundRect(inset, inset, size, size, r);
    const grad = g.createRadialGradient(330, 260, 0, 330, 260, 820);
    grad.addColorStop(0, '#fff1c9');
    grad.addColorStop(0.55, '#ffd27a');
    grad.addColorStop(1, '#ffb44f');
    g.fillStyle = grad;
    g.fill();

    // Clip to squircle & draw zoomed 3D kitten + keyboard
    g.save();
    roundRect(inset, inset, size, size, r);
    g.clip();
    const zoom = 2.68;
    const drawW = W * zoom;
    const drawH = H * zoom;
    // Center the cat (scene x ~222, y ~205) neatly inside the 824x824 squircle
    const dx = 512 - 224 * zoom;
    const dy = 486 - 196 * zoom;
    g.drawImage(st, dx, dy, drawW, drawH);
    g.restore();

    // Subtle glossy rim
    roundRect(inset, inset, size, size, r);
    g.strokeStyle = 'rgba(255,255,255,0.35)';
    g.lineWidth = 3;
    g.stroke();

    return c.toDataURL('image/png');
  }, { iconPose, W, H });

  fs.writeFileSync(path.join(iconDir, 'AppIcon-1024.png'), dataUrlToBuffer(icon1024Url));

  const images = [];
  for (const pt of [16, 32, 128, 256, 512]) {
    for (const sc of [1, 2]) {
      const px = pt * sc;
      const fn = `icon_${pt}x${pt}${sc === 2 ? '@2x' : ''}.png`;
      const resizedUrl = await page3d.evaluate(async ({ srcUrl, px }) => {
        const img = new Image();
        img.src = srcUrl;
        await img.decode();
        const c = document.createElement('canvas');
        c.width = px; c.height = px;
        const g = c.getContext('2d');
        g.imageSmoothingEnabled = true;
        g.imageSmoothingQuality = 'high';
        g.drawImage(img, 0, 0, px, px);
        return c.toDataURL('image/png');
      }, { srcUrl: icon1024Url, px });
      fs.writeFileSync(path.join(setDir, fn), dataUrlToBuffer(resizedUrl));
      images.push({ size: `${pt}x${pt}`, idiom: 'mac', filename: fn, scale: `${sc}x` });
    }
  }
  fs.writeFileSync(path.join(setDir, 'Contents.json'), JSON.stringify({ images, info: { version: 1, author: 'typurr-export' } }, null, 2) + '\n');
}

// ------------------------------------------------------------------ menu bar template icons
const mbDir = path.join(ART, 'menubar');
for (const variant of ['awake', 'privacy']) {
  const name = variant === 'awake' ? 'MenuBarIcon' : 'MenuBarIconPrivacy';
  const set = path.join(mbDir, `${name}.imageset`);
  mkdir(set);
  const p = new SvgPainter(36, 36);
  drawMenuBarIcon(p, variant);
  const svg = p.toString({ width: 18, height: 18 });
  fs.writeFileSync(path.join(mbDir, `${name}.svg`), svg);
  await pngFromSvg(svg, path.join(set, `${name}.png`), 18, 18, 1);
  await pngFromSvg(svg, path.join(set, `${name}@2x.png`), 18, 18, 2);
  await pngFromSvg(svg, path.join(set, `${name}@3x.png`), 18, 18, 3);
  fs.writeFileSync(path.join(set, 'Contents.json'), JSON.stringify({
    images: [
      { idiom: 'universal', filename: `${name}.png`, scale: '1x' },
      { idiom: 'universal', filename: `${name}@2x.png`, scale: '2x' },
      { idiom: 'universal', filename: `${name}@3x.png`, scale: '3x' },
    ],
    info: { version: 1, author: 'typurr-export' },
    properties: { 'template-rendering-intent': 'template' },
  }, null, 2) + '\n');
}
fs.writeFileSync(path.join(mbDir, '_preview.svg'), menuPreview());
await pngFromSvg(menuPreview(), path.join(mbDir, '_preview.png'), 360, 120, 2);
function menuPreview() {
  const p = new SvgPainter(360, 120, { background: '#ececec' });
  p.beginPath().roundRect(180, 0, 180, 120, 0).fill('#2a2a2c');
  const out = [];
  for (const [i, v] of [[0, 'awake'], [1, 'privacy']]) {
    for (const [bx, col] of [[0, '#000000'], [180, '#ffffff']]) {
      const q = new SvgPainter(36, 36); drawMenuBarIcon(q, v);
      const inner = q.toString().replace(/^<svg[^>]*>/, '').replace(/<\/svg>\s*$/, '').replaceAll('fill="#000000"', `fill="${col}"`);
      out.push(`<g transform="translate(${bx + 22 + i * 76} 24) scale(2)">${inner}</g>`);
      out.push(`<text x="${bx + 40 + i * 76}" y="108" font-family="system-ui" font-size="11" text-anchor="middle" fill="${col === '#000000' ? '#333' : '#ddd'}">${v}</text>`);
    }
  }
  return p.toString().replace('</svg>', out.join('') + '</svg>');
}

// ------------------------------------------------------------------ data
const dataDir = path.join(ART, 'data');
mkdir(dataDir);
const keys = G.KEYS.map((k) => ({
  id: k.id, row: k.row, cx: +k.cx.toFixed(2), cy: +k.cy.toFixed(2), w: +k.w.toFixed(2), h: +k.h.toFixed(2),
  hand: THUMB.has(k.id) ? 'thumb' : LEFT_HAND.has(k.id) ? 'L' : 'R',
  cap: ACCENT.has(k.id) ? 'accent' : MOD.has(k.id) ? 'mod' : 'normal',
}));
fs.writeFileSync(path.join(dataDir, 'keyboard.json'), JSON.stringify({
  note: 'Generated by tools/export-art.mjs from demo/src/keymap.js + geometry.js. Scene units (480x420, y down).',
  rows: ROWS,
  keys,
  input: INPUT_MAP.map(([web, mac, key, label]) => ({ web, mac, macHex: mac == null ? null : '0x' + mac.toString(16).padStart(2, '0'), key, label })),
}, null, 1) + '\n');
fs.writeFileSync(path.join(dataDir, 'coats.json'), JSON.stringify({ ink: INK, coats: COATS }, null, 2) + '\n');
fs.writeFileSync(path.join(dataDir, 'themes.json'), JSON.stringify({ themes: THEMES }, null, 2) + '\n');
fs.writeFileSync(path.join(dataDir, 'timing.json'), JSON.stringify(DEFAULT_TIMING, null, 2) + '\n');
fs.writeFileSync(path.join(dataDir, 'geometry.json'), JSON.stringify({
  SCENE: G.SCENE, CX: G.CX, MAT: G.MAT, KB: G.KB, MOUSE: G.MOUSE, CAT: G.CAT, PAW_REST: G.PAW_REST, PAW_TUCK: G.PAW_TUCK,
}, null, 2) + '\n');

await ctx3d.close();
await browser.close();
server.close();
console.log('art exported to', ART);

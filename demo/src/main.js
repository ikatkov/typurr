// Web adapter: wires browser input into CatBrain and draws with CanvasPainter.
// This file is the web equivalent of the macOS InputMonitor + CatWindow.

import { CanvasPainter } from './painter.js';
import { render } from './renderer.js';
import { CatRenderer3D } from './renderer3d.js';
import { CatBrain, hitTestHead } from './brain.js';
import { COATS, THEMES, COAT_BY_ID, THEME_BY_ID, resolveCoat } from './coats.js';
import { BY_WEB } from './keymap.js';
import { SCENE } from './geometry.js';

const SIZES = [
  { id: 'mini', name: 'Mini', w: 200 },
  { id: 'small', name: 'Small', w: 300 },
  { id: 'medium', name: 'Medium', w: 440 },
  { id: 'large', name: 'Large', w: 620 },
];

const stageBox = document.getElementById('stageBox');
const canvas = document.getElementById('stage');
const overlayCanvas = document.getElementById('overlay');
let renderer3d = null;
let ctx2d = null;
try {
  renderer3d = new CatRenderer3D(canvas, overlayCanvas);
} catch (err) {
  console.warn('WebGL 3D unavailable, falling back to 2D Canvas:', err);
  ctx2d = canvas.getContext('2d');
}
const brain = new CatBrain();
const opts = { coat: 'tuxedo', theme: 'oat', size: 'medium', showMat: false, greenScreen: false };
let manual = false; // tools can take over the clock

function layout() {
  const size = SIZES.find((s) => s.id === opts.size);
  const w = size.w, h = Math.round((w * SCENE.h) / SCENE.w);
  const dpr = window.devicePixelRatio || 1;
  canvas.style.width = w + 'px';
  canvas.style.height = h + 'px';
  if (renderer3d) {
    renderer3d.resize(w, h, dpr);
  } else {
    canvas.width = Math.round(w * dpr);
    canvas.height = Math.round(h * dpr);
  }
}

function draw() {
  const coat = COAT_BY_ID.get(opts.coat);
  const theme = THEME_BY_ID.get(opts.theme);
  if (renderer3d) {
    renderer3d.render(brain.pose, coat, theme, opts);
  } else if (ctx2d) {
    ctx2d.setTransform(1, 0, 0, 1, 0, 0);
    ctx2d.clearRect(0, 0, canvas.width, canvas.height);
    const p = new CanvasPainter(ctx2d, canvas.width / SCENE.w);
    render(p, brain.pose, coat, theme, opts);
  }
  document.getElementById('state').textContent = brain.pose.state || 'awake';
}

let last = performance.now();
function frame(t) {
  if (!manual) {
    brain.tick((t - last) / 1000);
    draw();
  }
  last = t;
  requestAnimationFrame(frame);
}

// ---------------------------------------------------------------- input
function toScene(e) {
  const r = canvas.getBoundingClientRect();
  return { x: ((e.clientX - r.left) / r.width) * SCENE.w, y: ((e.clientY - r.top) / r.height) * SCENE.h };
}
const isControl = (el) => el && el.closest && el.closest('aside');

addEventListener('keydown', (e) => {
  if (e.target && /INPUT|SELECT|TEXTAREA/.test(e.target.tagName) && e.target.type !== 'checkbox') return;
  const m = BY_WEB.get(e.code);
  if (!m) return;
  if (['Space', 'Tab', 'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight', 'Backspace', 'Quote', 'Slash'].includes(e.code)) e.preventDefault();
  brain.keyDown(m.key, labelFor(e, m));
});
addEventListener('keyup', (e) => {
  const m = BY_WEB.get(e.code);
  if (m) brain.keyUp(m.key);
});
// Prefer the character the layout actually produced for printable keys (AZERTY etc).
function labelFor(e, m) {
  if (e.key && e.key.length === 1 && e.key !== ' ' && !e.metaKey && !e.ctrlKey && !e.altKey) return e.key.toUpperCase();
  return m.label;
}
addEventListener('blur', () => brain.clearAll());

addEventListener('pointermove', (e) => {
  const s = toScene(e);
  brain.pointerAt(s.x, s.y);
  if (brain.pet) {
    brain.petMove(s.x, s.y);
    canvas.style.cursor = 'grabbing';
    return;
  }
  brain.mouseMoved(e.movementX || 0, e.movementY || 0);
  const overHead = e.target === canvas && hitTestHead(brain.mirrored ? SCENE.w - s.x : s.x, s.y, brain.pose);
  canvas.style.cursor = overHead ? 'grab' : '';
});
const BTN = ['left', 'middle', 'right'];
addEventListener('pointerdown', (e) => {
  if (isControl(e.target)) return;
  const s = toScene(e);
  if (e.target === canvas && e.button === 0 && hitTestHead(brain.mirrored ? SCENE.w - s.x : s.x, s.y, brain.pose)) {
    e.preventDefault();
    brain.petStart(s.x, s.y);
    canvas.style.cursor = 'grabbing';
    canvas.setPointerCapture(e.pointerId);
    return;
  }
  brain.mouseButton(BTN[e.button] || 'left', true);
});
function endPet(e) {
  if (brain.pet) {
    brain.petEnd();
    const s = toScene(e);
    const overHead = hitTestHead(brain.mirrored ? SCENE.w - s.x : s.x, s.y, brain.pose);
    canvas.style.cursor = overHead ? 'grab' : '';
    return true;
  }
  return false;
}
addEventListener('pointerup', (e) => {
  if (endPet(e)) return;
  brain.mouseButton(BTN[e.button] || 'left', false);
});
addEventListener('pointercancel', (e) => { endPet(e); });
addEventListener('wheel', (e) => brain.scroll(e.deltaY), { passive: true });
canvas.addEventListener('contextmenu', (e) => e.preventDefault());

// ---------------------------------------------------------------- controls
function chips(el, items, key, swatch) {
  const root = document.getElementById(el);
  root.innerHTML = '';
  for (const it of items) {
    const b = document.createElement('button');
    b.className = 'chip' + (opts[key] === it.id ? ' on' : '');
    if (swatch) { const d = document.createElement('span'); d.className = 'dot'; d.style.background = swatch(it); b.append(d); }
    b.append(it.name);
    b.onclick = () => { opts[key] = it.id; chips(el, items, key, swatch); if (key === 'size') layout(); };
    root.append(b);
  }
}
const coatSwatch = (c) => {
  const r = resolveCoat(c);
  const second = r.points || r.stripes || (r.patches && r.patches[0]) || r.belly || r.base;
  return `linear-gradient(135deg, ${r.base} 0 55%, ${second} 55%)`;
};
chips('coats', COATS, 'coat', coatSwatch);
chips('themes', THEMES, 'theme', (t) => `linear-gradient(135deg, ${t.case} 0 50%, ${t.mat} 50%)`);
chips('sizes', SIZES, 'size');

const $ = (id) => document.getElementById(id);
$('optLeft').onchange = (e) => brain.setOptions({ mirrored: e.target.checked });
$('optPrivacy').onchange = (e) => brain.setOptions({ privacy: e.target.checked });
$('optMat').onchange = (e) => { opts.showMat = e.target.checked; };
$('optGreen').onchange = (e) => { opts.greenScreen = e.target.checked; };
$('optOpacity').oninput = (e) => { (stageBox || canvas).style.opacity = e.target.value / 100; };
$('optBg').onchange = (e) => { document.body.className = e.target.value; };
$('optDay').onchange = (e) => brain.setOptions({ timing: { daydreamAfter: +e.target.value } });
$('optSleep').onchange = (e) => brain.setOptions({ timing: { sleepAfter: +e.target.value } });
$('btnDay').onclick = () => brain.forceState('daydream');
$('btnSleep').onclick = () => brain.forceState('sleep');
$('btnWake').onclick = () => brain.forceState('awake');

// ---------------------------------------------------------------- tool hooks
// Used by tools/*.mjs to drive deterministic captures.
window.typurr = {
  brain, opts, draw, layout, renderer3d,
  manual(on) { manual = on; },
  step(dt, n = 1) { for (let i = 0; i < n; i++) brain.tick(dt); draw(); },
  renderPose(poseIn, coatId = 'tuxedo', themeId = 'oat', renderOpts = {}) {
    const pose = {
      ...poseIn,
      keys: poseIn.keys instanceof Map ? poseIn.keys : new Map(Object.entries(poseIn.keys || {})),
    };
    const coat = COAT_BY_ID.get(coatId);
    const theme = THEME_BY_ID.get(themeId);
    const mergedOpts = { showMat: false, showKeyboard: true, showMouse: true, showTail: true, greenScreen: false, ...renderOpts };
    if (renderer3d) {
      renderer3d.render(pose, coat, theme, mergedOpts);
    } else if (ctx2d) {
      ctx2d.setTransform(1, 0, 0, 1, 0, 0);
      ctx2d.clearRect(0, 0, canvas.width, canvas.height);
      const p = new CanvasPainter(ctx2d, canvas.width / SCENE.w);
      render(p, pose, coat, theme, mergedOpts);
    }
  },
  setCanvasSize(w, h, dpr = 2) {
    canvas.style.width = w + 'px';
    canvas.style.height = h + 'px';
    if (renderer3d) {
      renderer3d.resize(w, h, dpr);
    } else {
      canvas.width = Math.round(w * dpr);
      canvas.height = Math.round(h * dpr);
    }
  },
};

layout();
draw();
requestAnimationFrame(frame);

// Behaviour tests for CatBrain + renderer (node:test, no browser).
// Usage: node --test tools/test-demo.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const SRC = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', 'demo', 'src');
const imp = (f) => import(path.join(SRC, f));
const { CatBrain, hitTestHead, hitTestScene } = await imp('brain.js');
const { render, defaultPose, keyRect } = await imp('renderer.js');
const { SvgPainter } = await imp('painter.js');
const { COATS, THEMES } = await imp('coats.js');
const { INPUT_MAP, ROWS } = await imp('keymap.js');
const { KEY_BY_ID, MOUSE, PAW_REST, CX, CAT, SCENE } = await imp('geometry.js');

const run = (b, s) => { for (let t = 0; t < s - 1e-9; t += 1 / 60) b.tick(1 / 60); };
const near = (paw, x, y, tol = 4) => Math.hypot(paw.x - x, paw.y - y) <= tol;
const fresh = (opts) => { const b = new CatBrain(opts); b.nextBlink = 1e9; b.nextEar = 1e9; return b; };

test('keymap: every input maps to a drawn key; codes are unique', () => {
  const drawn = new Set(ROWS.flat().map(([id]) => id));
  const web = new Set(), mac = new Set();
  for (const [w, m, k] of INPUT_MAP) {
    assert.ok(drawn.has(k), `${w} -> ${k} not drawn`);
    assert.ok(!web.has(w), `dup web ${w}`); web.add(w);
    if (m != null) { assert.ok(!mac.has(m), `dup mac 0x${m.toString(16)} (${w})`); mac.add(m); }
  }
});

test('left-hand key moves the screen-left paw onto that key, lights it, shows its label', () => {
  const b = fresh();
  b.keyDown('q', 'Q'); run(b, 0.15);
  const q = KEY_BY_ID.get('q');
  assert.ok(near(b.pose.paws.L, q.cx, q.cy + 1), JSON.stringify(b.pose.paws.L));
  assert.ok(near(b.pose.paws.R, PAW_REST.R.x, PAW_REST.R.y), 'right paw stays home');
  assert.equal(b.pose.keys.get('q'), 1);
  assert.deepEqual(b.pose.labels.map((l) => l.text), ['Q']);
  assert.ok(b.pose.paws.L.press > 0.8, 'paw is pressing');
});

test('right-hand key uses the screen-right paw; two hands at once', () => {
  const b = fresh();
  b.keyDown('a', 'A'); b.keyDown('l', 'L'); run(b, 0.15);
  const a = KEY_BY_ID.get('a'), l = KEY_BY_ID.get('l');
  assert.ok(near(b.pose.paws.L, a.cx, a.cy + 1));
  assert.ok(near(b.pose.paws.R, l.cx, l.cy + 1));
});

test('release: label lingers then fades; key glow fades; paw goes home', () => {
  const b = fresh();
  b.keyDown('f', 'F'); run(b, 0.1); b.keyUp('f');
  run(b, 0.2);
  assert.equal(b.pose.labels.length, 1, 'label still visible during labelHold');
  run(b, 0.6);
  assert.equal(b.pose.labels.length, 0);
  assert.equal(b.pose.keys.size, 0);
  run(b, 1.0);
  assert.ok(near(b.pose.paws.L, PAW_REST.L.x, PAW_REST.L.y));
});

test('key auto-repeat does not stack', () => {
  const b = fresh();
  b.keyDown('e', 'E'); b.keyDown('e', 'E'); b.keyDown('e', 'E');
  assert.equal(b.held.size, 1);
  assert.equal(b.labels.length, 1);
});

test('mouse: activity puts the right paw on the mouse; button lights; linger then home', () => {
  const b = fresh();
  b.mouseMoved(10, 0); b.mouseButton('left', true); run(b, 0.2);
  assert.ok(near(b.pose.paws.R, MOUSE.x + b.mouseOff.x - 1, MOUSE.y + b.mouseOff.y - 7, 6));
  assert.equal(b.pose.mouse.left, 1);
  b.mouseButton('left', false);
  run(b, 1.0);
  assert.ok(b.pose.mouse.left < 0.05);
  assert.ok(near(b.pose.paws.R, MOUSE.x + b.mouseOff.x - 1, MOUSE.y + b.mouseOff.y - 7, 6), 'still on mouse during linger');
  run(b, 3.0);
  assert.ok(near(b.pose.paws.R, PAW_REST.R.x, PAW_REST.R.y), 'back home after mouseLinger');
});

test('holding the mouse: right-hand keys are typed by the left paw', () => {
  const b = fresh();
  b.mouseButton('left', true); b.keyDown('j', 'J'); run(b, 0.2);
  const j = KEY_BY_ID.get('j');
  assert.ok(near(b.pose.paws.L, j.cx, j.cy + 1), 'left paw reached over');
  assert.ok(b.pose.paws.R.x > MOUSE.x - 30, 'right paw stayed on mouse');
});

test('a right-hand key without a held button pulls the paw off the mouse', () => {
  const b = fresh();
  b.mouseMoved(5, 5); run(b, 0.2);
  b.keyDown('k', 'K'); run(b, 0.2);
  const k = KEY_BY_ID.get('k');
  assert.ok(near(b.pose.paws.R, k.cx, k.cy + 1));
});

test('space: right paw normally, left paw while the mouse is in use', () => {
  const b = fresh();
  b.keyDown('space', 'space'); run(b, 0.2);
  assert.ok(b.pose.paws.R.y > 360 && b.pose.paws.L.y < 330);
  b.keyUp('space'); run(b, 0.5);
  b.mouseMoved(4, 0); b.keyDown('space', 'space'); run(b, 0.2);
  assert.ok(b.pose.paws.L.y > 360, 'left thumb');
});

test('scroll spins the wheel', () => {
  const b = fresh();
  const w0 = b.pose.mouse.wheel;
  b.scroll(120); run(b, 0.3);
  assert.notEqual(b.pose.mouse.wheel, w0);
});

test('left-handed (mirrored): user left hand still drives the screen-left paw', () => {
  const b = fresh({ mirrored: true });
  b.keyDown('q', 'Q'); run(b, 0.15);
  // scene is flipped: screen-left paw is scene paw R, at the pre-flipped key x
  const q = keyRect(KEY_BY_ID.get('q'), true);
  assert.ok(near(b.pose.paws.R, q.cx, q.cy + 1));
  const screenX = SCENE.w - b.pose.paws.R.x;
  assert.ok(screenX < SCENE.w / 2, 'appears on the left of the screen');
});

test('privacy mode: no key identity, no labels, no lit keys', () => {
  const b = fresh({ privacy: true });
  b.keyDown('q', 'Q'); run(b, 0.15);
  assert.equal(b.held.size, 0);
  assert.equal(b.pose.labels.length, 0);
  assert.equal(b.pose.keys.size, 0);
  assert.ok(b.pose.paws.L.y > 320, 'left paw tapped somewhere on the keyboard');
  b.keyUp('q'); run(b, 1);
  assert.ok(near(b.pose.paws.L, PAW_REST.L.x, PAW_REST.L.y));
});

test('idle: daydream, then sleep with Zs, then wake on input', () => {
  const b = fresh({ timing: { daydreamAfter: 2, sleepAfter: 5 } });
  run(b, 2.2);
  assert.equal(b.state, 'daydream');
  run(b, 3.0 + 6);
  assert.equal(b.state, 'sleep');
  assert.equal(b.pose.eyeMode, 'sleep');
  assert.ok(b.pose.zs.length > 0, 'Zs floating');
  assert.ok(b.pose.tail.down > 0.9, 'tail lies down');
  b.keyDown('a', 'A'); run(b, 0.1);
  assert.equal(b.state, 'waking');
  assert.equal(b.pose.eyeMode, 'wide');
  run(b, 1.0);
  assert.equal(b.state, 'awake');
});

test('sleepAfter = 0 never sleeps', () => {
  const b = fresh({ timing: { daydreamAfter: 1, sleepAfter: 0 } });
  run(b, 30);
  assert.equal(b.state, 'daydream');
});

test('pet: holding on the head makes happy eyes and hearts; release restores', () => {
  const b = fresh();
  assert.ok(hitTestHead(CX, CAT.head.cy, b.pose));
  assert.ok(!hitTestHead(CX, 380, b.pose));
  b.petStart(CX + 20, 130); run(b, 1.0);
  assert.equal(b.pose.eyeMode, 'happy');
  assert.ok(b.pose.hearts.length > 0);
  b.petEnd(); run(b, 0.5);
  assert.equal(b.pose.eyeMode, 'open');
});

test('eyes follow the pointer; pupils round when close, slit when far', () => {
  const b = fresh();
  b.pointerAt(CX + 2000, 160); run(b, 1);
  assert.ok(b.pose.pupilX > 0.9 && b.pose.pupilRound < 0.3);
  b.pointerAt(CX - 60, 220); run(b, 1);
  assert.ok(b.pose.pupilX < 0 && b.pose.pupilRound > 0.9);
});

test('typing: cat looks down at the keyboard even when pointer is above', () => {
  const b = fresh();
  b.pointerAt(CX, -300); run(b, 1.0);
  assert.ok(b.pose.pupilY < -0.5 && b.pose.headPitch < -0.2, 'initially looking up at pointer');
  b.keyDown('q', 'Q'); run(b, 0.35);
  assert.ok(b.pose.pupilY > 0.5 && b.pose.headPitch > 0.3, 'looks down at keyboard while typing');
  assert.ok(b.pose.pupilX < 0, 'eyes track toward left-side key');
  b.keyUp('q'); run(b, 2.0);
  assert.ok(b.pose.pupilY < -0.5 && b.pose.headPitch < -0.2, 'returns gaze to pointer after idle pause');
});

test('clearAll releases every key and button', () => {
  const b = fresh();
  b.keyDown('a', 'A'); b.keyDown('k', 'K'); b.mouseButton('right', true);
  b.clearAll(); run(b, 0.5);
  assert.equal(b.held.size, 0);
  assert.equal(b.buttons.right, false);
});

test('hitTestScene covers the cat and desk, not empty corners', () => {
  const pose = defaultPose();
  assert.ok(hitTestScene(CX, 150, pose));
  assert.ok(hitTestScene(400, 350, pose));
  assert.ok(!hitTestScene(5, 5, pose));
  assert.ok(!hitTestScene(470, 100, pose));
});

test('renderer: every coat x theme x state renders finite SVG', () => {
  const states = [
    (b) => { b.keyDown('w', 'W'); b.mouseButton('left', true); run(b, 0.2); },
    (b) => { b.petStart(CX, 140); run(b, 0.6); },
    (b) => { b.forceState('sleep'); run(b, 4); },
    (b) => { b.setOptions({ mirrored: true }); b.forceState('daydream'); run(b, 5); },
  ];
  for (const coat of COATS) for (const theme of THEMES) for (const s of states) {
    const b = fresh(); s(b);
    const p = new SvgPainter(480, 420);
    render(p, b.pose, coat, theme, { greenScreen: coat.id === 'black' });
    const svg = p.toString();
    assert.ok(!/NaN|undefined|Infinity/.test(svg), `${coat.id}/${theme.id}`);
  }
});

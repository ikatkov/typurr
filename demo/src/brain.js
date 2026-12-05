// CatBrain: turns input events + time into a Pose for the renderer.
//
// Lifelike feline posture model:
// - 2.5D head yaw & pitch turn the whole head (eyes, muzzle, ears parallax)
//   toward the cursor instead of moving only pupils.
// - Looking up straightens/lifts the spine and tilts the head upward; looking
//   down bows the head and crouches softly.
// - Reaching for the mouse leans the whole torso over toward the mouse so the
//   foreleg reaches naturally instead of stretching like a rubber band.

import { CX, CAT, MOUSE, PAW_REST, PAW_TUCK, KEY_BY_ID, SCENE } from './geometry.js';
import { handFor } from './keymap.js';
import { defaultPose, keyRect } from './renderer.js';

export const DEFAULT_TIMING = {
  daydreamAfter: 45,   // s without input -> daydream (0 = never)
  sleepAfter: 180,     // s without input -> sleep (0 = never)
  mouseLinger: 2.5,    // s the paw stays on the mouse after the last mouse activity
  keyLinger: 0.16,     // s a paw stays on its key after release
  labelHold: 0.35,     // s a key label stays after release
  labelFade: 0.25,     // s label fade-out
  blinkMin: 2.5, blinkMax: 6.5,
  earTwitchMin: 7, earTwitchMax: 18,
  petDelay: 0.12,      // s of holding on the head before it counts as a pat
  wakeStartle: 0.35, wakeShake: 0.6,
  nearPointer: 230,    // scene units: closer than this -> round pupils
};

const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const lerp = (a, b, t) => a + (b - a) * t;
const smoothstep = (e0, e1, x) => {
  const t = clamp((x - e0) / (e1 - e0), 0, 1);
  return t * t * (3 - 2 * t);
};
const approach = (cur, target, rate, dt) => cur + (target - cur) * (1 - Math.exp(-rate * dt));
const rand = (a, b) => a + Math.random() * (b - a);
const easeOutBack = (t) => { const c = 1.9; return 1 + (c + 1) * Math.pow(t - 1, 3) + c * Math.pow(t - 1, 2); };

class Spring1 {
  constructor(x = 0) { this.x = x; this.v = 0; }
  step(tx, omega, zeta, dt) {
    const n = Math.max(1, Math.ceil(dt / (1 / 240)));
    const h = dt / n;
    for (let i = 0; i < n; i++) {
      const a = omega * omega * (tx - this.x) - 2 * zeta * omega * this.v;
      this.v += a * h;
      this.x += this.v * h;
    }
    return this.x;
  }
}

class Spring2 {
  constructor(x, y) { this.x = x; this.y = y; this.vx = 0; this.vy = 0; }
  step(tx, ty, omega, zeta, dt) {
    const n = Math.max(1, Math.ceil(dt / (1 / 240)));
    const h = dt / n;
    for (let i = 0; i < n; i++) {
      const ax = omega * omega * (tx - this.x) - 2 * zeta * omega * this.vx;
      const ay = omega * omega * (ty - this.y) - 2 * zeta * omega * this.vy;
      this.vx += ax * h; this.vy += ay * h;
      this.x += this.vx * h; this.y += this.vy * h;
    }
  }
}

export class CatBrain {
  constructor(opts = {}) {
    this.timing = { ...DEFAULT_TIMING, ...(opts.timing || {}) };
    this.mirrored = !!opts.mirrored;
    this.privacy = !!opts.privacy;
    this.now = 0;
    this.pose = defaultPose();

    this.held = new Map();
    this.privHeld = { L: 0, R: 0 };
    this.keyFade = new Map();
    this.labels = [];

    this.paws = {
      L: { s: new Spring2(PAW_REST.L.x, PAW_REST.L.y), lift: 0, press: 0, ready: 0, lastKeyT: -9, keyTarget: null, lastHitT: -9, omega: 16, zeta: 0.86, travelDist: 0, lastTx: PAW_REST.L.x, lastTy: PAW_REST.L.y },
      R: { s: new Spring2(PAW_REST.R.x, PAW_REST.R.y), lift: 0, press: 0, ready: 0, lastKeyT: -9, keyTarget: null, lastHitT: -9, omega: 16, zeta: 0.86, travelDist: 0, lastTx: PAW_REST.R.x, lastTy: PAW_REST.R.y },
    };

    this.buttons = { left: false, right: false, middle: false };
    this.btnLit = { left: 0, right: 0, middle: 0 };
    this.lastMouseT = -99;
    this.mouseOff = { x: 0, y: 0, tx: 0, ty: 0 };
    this.wheel = 0; this.wheelV = 0;

    this.pointer = null;
    this.lastKeySpot = { x: CX, y: 348 };
    this.lastInputT = 0;
    this.state = 'awake';
    this.stateT = 0;

    this.nextBlink = rand(1, 3);
    this.blinkT = -9; this.blinkDouble = false; this.blinkSlow = false;
    this.nextEar = rand(4, 9); this.earT = -9; this.earSide = 'L';

    this.breathPhase = 0; this.tailPhase = 0;
    this.typingTimes = [];

    this.pet = null;
    this.hearts = []; this.nextHeart = 0;
    this.zs = []; this.nextZ = 0;

    this.sp = {
      headYaw: new Spring1(0),
      headPitch: new Spring1(0),
      headTilt: new Spring1(0),
      bodyX: new Spring1(0),
      bodyY: new Spring1(0),
      bodyTilt: new Spring1(0),
      bodyStretch: new Spring1(0),
      bodyJolt: new Spring1(0),
      kbShakeY: new Spring1(0),
      kbTiltZ: new Spring1(0),
    };

    this.sm = {
      headX: 0, headY: 0, headTilt: 0, headYaw: 0, headPitch: 0,
      bodyX: 0, bodyY: 0, bodyTilt: 0, bodyStretch: 0, bodyJolt: 0,
      kbShakeY: 0, kbTiltZ: 0,
      pupilX: 0, pupilY: 0, pupilRound: 0.2,
      earL: 0, earR: 0, blush: 0.0, tailDown: 0, thought: 0, drowsy: 0, noseBubble: 0,
      eyeSquint: 0,
    };
  }

  setOptions({ mirrored, privacy, timing } = {}) {
    if (mirrored !== undefined && mirrored !== this.mirrored) { this.mirrored = mirrored; this.clearAll(); }
    if (privacy !== undefined && privacy !== this.privacy) { this.privacy = privacy; this.clearAll(); }
    if (timing) this.timing = { ...this.timing, ...timing };
  }

  scenePaw(hand) { return this.mirrored ? (hand === 'L' ? 'R' : 'L') : hand; }
  get mousePaw() { return 'R'; }

  keyDown(keyId, label) {
    if (this.privacy) { this.handDown(handFor(keyId) === 'L' ? 'L' : 'R'); return; }
    this._activity();
    const k = KEY_BY_ID.get(keyId);
    if (!k) return;
    if (this.held.has(keyId)) return;
    const paw = this._choosePaw(handFor(keyId));
    this.held.set(keyId, { label, paw, t: this.now });
    const tapSide = clamp((k.cx - CX) / 110, -1, 1);
    this._typed(tapSide);
    const P = this.paws[paw];
    P.keyTarget = keyId; P.lastKeyT = this.now; P.lastHitT = this.now;
    P.ready = Math.max(P.ready, 0.85); // cock back to chest -> smash straight down onto key!
    const kr = keyRect(k, this.mirrored);
    const existing = this.labels.find((l) => l.keyId === keyId);
    if (existing) { existing.released = null; existing.born = this.now; }
    else {
      this.labels.push({ keyId, text: label || keyId, x: kr.cx, y: kr.cy - 28, born: this.now, released: null });
      if (this.labels.length > 6) this.labels.shift();
    }
  }

  keyUp(keyId) {
    if (this.privacy) { this.handUp(handFor(keyId) === 'L' ? 'L' : 'R'); return; }
    const h = this.held.get(keyId);
    if (!h) return;
    this.held.delete(keyId);
    this.keyFade.set(keyId, 1);
    const l = this.labels.find((x) => x.keyId === keyId);
    if (l) l.released = this.now;
    const P = this.paws[h.paw];
    if (P.keyTarget === keyId) {
      const other = [...this.held.entries()].filter(([, v]) => v.paw === h.paw).sort((a, b) => b[1].t - a[1].t)[0];
      P.keyTarget = other ? other[0] : null;
      P.lastKeyT = this.now;
    }
  }

  handDown(hand) {
    this._activity();
    const paw = this._choosePaw(hand === 'thumb' ? 'thumb' : hand);
    this.privHeld[paw]++;
    this._typed(paw === 'L' ? -0.55 : 0.55);
    const P = this.paws[paw];
    P.keyTarget = '__priv'; P.lastKeyT = this.now; P.lastHitT = this.now;
    P.ready = Math.max(P.ready, 0.85);
    P.privTarget = this._privacySpot(paw);
  }
  handUp(hand) {
    for (const paw of [this.scenePaw(hand === 'thumb' ? 'R' : hand), 'L', 'R']) {
      if (this.privHeld[paw] > 0) {
        this.privHeld[paw]--;
        if (this.privHeld[paw] === 0) { this.paws[paw].keyTarget = null; this.paws[paw].lastKeyT = this.now; }
        return;
      }
    }
  }

  mouseButton(button, down) {
    this._activity();
    this.buttons[button] = down;
    this.lastMouseT = this.now;
    if (down) {
      const P = this.paws[this.mousePaw];
      P.lastHitT = this.now;
      this.sp.bodyJolt.v = Math.min(this.sp.bodyJolt.v + 6.5, 14);
      if (P.keyTarget) {
        for (const [id, v] of this.held) if (v.paw === this.mousePaw) v.paw = 'L';
        const other = this.paws.L;
        other.keyTarget = P.keyTarget; other.lastKeyT = this.now;
        P.keyTarget = null;
      }
    }
  }

  mouseMoved(dx, dy) {
    this._activity();
    this.lastMouseT = this.now;
    const sx = this.mirrored ? -dx : dx;
    const m = MOUSE.maxTravel;
    this.mouseOff.tx = clamp(this.mouseOff.tx + sx * 0.06, -m, m);
    this.mouseOff.ty = clamp(this.mouseOff.ty + dy * 0.05, -m * 0.7, m * 0.7);
  }

  scroll(dy) {
    this._activity();
    this.lastMouseT = this.now;
    this.wheelV += clamp(dy, -60, 60) * 0.05;
    this.paws[this.mousePaw].lastHitT = this.now;
  }

  pointerAt(x, y) {
    this.pointer = x == null ? null : { x: this.mirrored ? SCENE.w - x : x, y };
  }

  petStart(x, y) {
    this.lastInputT = this.now;
    if (this.state === 'sleep' || this.state === 'daydream' || this.state === 'waking') {
      this.state = 'awake';
      this.stateT = this.now;
      this.sm.drowsy = 0;
    }
    this.pet = { x: this.mirrored ? SCENE.w - x : x, y, t0: this.now, active: false };
  }
  petMove(x, y) { if (this.pet) { this.pet.x = this.mirrored ? SCENE.w - x : x; this.pet.y = y; this.lastInputT = this.now; } }
  petEnd() { if (this.pet) { this.pet = null; this._blink(); } }

  clearAll() {
    for (const id of [...this.held.keys()]) this.keyUp(id);
    this.privHeld = { L: 0, R: 0 };
    for (const P of Object.values(this.paws)) P.keyTarget = null;
    for (const b of Object.keys(this.buttons)) this.buttons[b] = false;
    this.labels = [];
  }

  forceState(s) {
    if (s === 'awake') { this._activity(); return; }
    this.lastInputT = this.now - (s === 'sleep' ? this.timing.sleepAfter + 0.01 : this.timing.daydreamAfter + 0.01);
  }

  _activity() {
    this.lastInputT = this.now;
    if (this.state === 'sleep') { this.state = 'waking'; this.stateT = this.now; this.sm.drowsy = 0; }
    else if (this.state === 'daydream') { this.state = 'awake'; this.stateT = this.now; this._blink(); }
  }
  _typed(tapSide = 0) {
    this.typingTimes.push(this.now);
    // Tactile keystroke impact: shakes/rocks the keyboard and gives the cat's head a lively nod & micro-shake!
    this.sp.kbShakeY.v = Math.min(this.sp.kbShakeY.v + 12.5, 22);
    this.sp.kbTiltZ.v = clamp(this.sp.kbTiltZ.v + tapSide * 9.5, -18, 18);
    this.sp.bodyJolt.v = Math.min(this.sp.bodyJolt.v + 13.5, 22);
    this.sp.headPitch.v = clamp(this.sp.headPitch.v + 2.8, -5.0, 5.0);
    this.sp.headTilt.v = clamp(this.sp.headTilt.v + tapSide * 1.6, -4.0, 4.0);
  }
  _mouseEngaged() {
    return this.buttons.left || this.buttons.right || this.buttons.middle || this.now - this.lastMouseT < this.timing.mouseLinger;
  }
  _choosePaw(hand) {
    const mp = this.mousePaw;
    const mouseHeld = this.buttons.left || this.buttons.right || this.buttons.middle;
    if (hand === 'thumb') {
      if (this._mouseEngaged()) return mp === 'R' ? 'L' : 'R';
      const busy = (p) => [...this.held.values()].some((v) => v.paw === p);
      return busy('R') && !busy('L') ? 'L' : 'R';
    }
    const paw = this.scenePaw(hand);
    if (paw === mp && mouseHeld) return mp === 'R' ? 'L' : 'R';
    return paw;
  }
  _privacySpot(paw) {
    const base = paw === 'L' ? CX - 50 : CX + 50;
    return { x: base + rand(-18, 18), y: rand(348, 376) };
  }
  _blink(slow = false) { this.blinkT = this.now; this.blinkSlow = slow; this.blinkDouble = !slow && Math.random() < 0.15; }

  _pawTarget(side) {
    const P = this.paws[side];
    const asleep = this.state === 'sleep' || this.state === 'daydream';
    if (P.keyTarget === '__priv') return { ...P.privTarget, mode: 'key' };
    if (P.keyTarget) {
      const k = keyRect(KEY_BY_ID.get(P.keyTarget), this.mirrored);
      let x = k.cx;
      if (k.w > 60) x += side === 'L' ? -k.w * 0.22 : k.w * 0.22;
      return { x, y: k.cy + 1, mode: 'key' };
    }
    if (side === this.mousePaw && this._mouseEngaged() && !asleep && !this.pet) {
      return { x: MOUSE.x + this.mouseOff.x - 1, y: MOUSE.y + this.mouseOff.y - 6, mode: 'mouse' };
    }
    return { ...(asleep ? PAW_TUCK[side] : PAW_REST[side]), mode: 'rest' };
  }

  tick(dt) {
    dt = clamp(dt, 0, 0.05);
    this.now += dt;
    const now = this.now, T = this.timing, sm = this.sm, pose = this.pose;
    const idle = now - this.lastInputT;

    // ---- state machine
    if (this.state === 'waking') {
      if (now - this.stateT > T.wakeStartle + T.wakeShake) { this.state = 'awake'; this.stateT = now; this._blink(); }
    } else if (T.sleepAfter > 0 && idle > T.sleepAfter) {
      if (this.state !== 'sleep') { this.state = 'sleep'; this.stateT = now; }
    } else if (T.daydreamAfter > 0 && idle > T.daydreamAfter) {
      if (this.state !== 'daydream' && this.state !== 'sleep') { this.state = 'daydream'; this.stateT = now; }
    }
    const st = this.state, stT = now - this.stateT;
    const sleeping = st === 'sleep', dreaming = st === 'daydream', waking = st === 'waking';
    const petting = this.pet && now - this.pet.t0 > T.petDelay && !sleeping;
    if (this.pet && petting) this.pet.active = true;

    // ---- typing energy
    while (this.typingTimes.length && now - this.typingTimes[0] > 2) this.typingTimes.shift();
    const excite = clamp(this.typingTimes.length / 2 / 7, 0, 1);

    // ---- breathing & tail
    const breathPeriod = sleeping ? 4.6 : dreaming ? 3.9 : 3.3;
    this.breathPhase += (dt / breathPeriod) * Math.PI * 2;
    pose.breath = Math.sin(this.breathPhase);
    pose.breathAmp = sleeping ? 0.022 : 0.010;
    const tailPeriod = sleeping ? 6 : lerp(3.4, 1.3, excite);
    this.tailPhase += (dt / tailPeriod) * Math.PI * 2;
    sm.tailDown = approach(sm.tailDown, sleeping ? 1 : 0, sleeping ? 0.8 : 4, dt);
    pose.tail = { down: sm.tailDown, phase: this.tailPhase, energy: sleeping ? 0.35 : 1 + excite * 0.8 };

    // ---- paw targets (computed first so gaze & torso react directly to typing/mouse!)
    const tgtL = this._pawTarget('L');
    const tgtR = this._pawTarget('R');
    const mouseOn = tgtR.mode === 'mouse';
    const leftTyping = tgtL.mode === 'key';
    const rightTyping = tgtR.mode === 'key';
    const lastAnyKeyT = Math.max(this.paws.L.lastKeyT, this.paws.R.lastKeyT);
    const typingActive = !sleeping && !dreaming && !petting && (
      this.held.size > 0 || this.privHeld.L > 0 || this.privHeld.R > 0
      || (lastAnyKeyT > 0 && now - lastAnyKeyT < 1.15)
    );
    if (leftTyping && rightTyping) {
      this.lastKeySpot = { x: (tgtL.x + tgtR.x) * 0.5, y: (tgtL.y + tgtR.y) * 0.5 };
    } else if (leftTyping) {
      this.lastKeySpot = { x: tgtL.x, y: tgtL.y };
    } else if (rightTyping) {
      this.lastKeySpot = { x: tgtR.x, y: tgtR.y };
    } else if (typingActive) {
      this.lastKeySpot = {
        x: approach(this.lastKeySpot.x, CX, 2.5, dt),
        y: approach(this.lastKeySpot.y, 348, 2.5, dt),
      };
    }
    const lookAtKeyboard = typingActive && !waking && (
      leftTyping || rightTyping || (!mouseOn && lastAnyKeyT >= this.lastMouseT)
    );

    // ---- gaze: 2.5D head yaw/pitch + eye look
    let lookX = 0, lookY = 0, round = 0.2;
    let targetYaw = 0, targetPitch = 0, nearFactor = 0;
    if (dreaming) {
      lookX = 0.16 * Math.sin(now * 0.35);
      lookY = -0.4;
      targetYaw = 0.24 * Math.sin(now * 0.35);
      targetPitch = -0.48;
      round = 0.5;
    } else if (lookAtKeyboard) {
      // Focused downward glance onto the keyboard (and gently tracking the active key) while typing!
      const ex = CX + sm.bodyX + sm.headX, ey = CAT.head.cy + sm.bodyY + sm.headY;
      const kx = lerp(CX, this.lastKeySpot.x, 0.78);
      const ky = Math.max(336, this.lastKeySpot.y + 8);
      const dx = kx - ex, dy = ky - ey;
      const d = Math.hypot(dx, dy) || 1;
      const reach = Math.min(1, d / 125);
      lookX = (dx / d) * reach;
      lookY = clamp((dy / d) * reach * 1.05, 0.45, 1);
      targetYaw = clamp(dx / (Math.abs(dx) + 170), -0.65, 0.65);
      targetPitch = clamp(dy / (Math.abs(dy) + 115), 0.35, 0.85);
      nearFactor = 0.35;
      round = 0.68;
    } else if (this.pointer && !sleeping) {
      const ex = CX + sm.bodyX + sm.headX, ey = CAT.head.cy + sm.bodyY + sm.headY;
      const dx = this.pointer.x - ex, dy = this.pointer.y - ey;
      const d = Math.hypot(dx, dy) || 1;
      const reach = Math.min(1, d / 125);
      lookX = (dx / d) * reach;
      lookY = (dy / d) * reach;
      // Smooth 2.5D head tracking across the entire screen
      targetYaw = clamp(dx / (Math.abs(dx) + 185), -1, 1);
      targetPitch = clamp(dy / (Math.abs(dy) + 155), -1, 1);
      nearFactor = clamp(1 - d / 260, 0, 1);
      round = d < T.nearPointer ? 1 : 0.18;
    }
    if (petting) { lookX = 0; lookY = 0; targetPitch = -0.22; }
    sm.pupilX = approach(sm.pupilX, lookX, 16, dt);
    sm.pupilY = approach(sm.pupilY, lookY, 16, dt);
    sm.pupilRound = approach(sm.pupilRound, round, 6, dt);

    // ---- blink (smooth ease-in-out curve)
    if (!sleeping && now > this.nextBlink) {
      this._blink(dreaming);
      this.nextBlink = now + (dreaming ? rand(3.5, 7) : rand(T.blinkMin, T.blinkMax));
    }
    let eyeOpen = 1;
    const bt = now - this.blinkT;
    const close = this.blinkSlow ? 0.16 : 0.065, hold = this.blinkSlow ? 0.22 : 0.035, open = this.blinkSlow ? 0.26 : 0.10;
    const blinkCurve = (t) => {
      if (t < 0) return 1;
      if (t < close) return 1 - smoothstep(0, close, t);
      if (t < close + hold) return 0;
      if (t < close + hold + open) return smoothstep(close + hold, close + hold + open, t);
      return 1;
    };
    eyeOpen = blinkCurve(bt);
    if (this.blinkDouble && bt > 0.25) eyeOpen = Math.min(eyeOpen, blinkCurve(bt - 0.25));
    const drowsyTarget = sleeping ? 1 : dreaming && T.sleepAfter > 0 ? clamp((idle - (T.sleepAfter - 8)) / 8, 0, 0.6) : 0;
    sm.drowsy = approach(sm.drowsy, drowsyTarget, sleeping ? 1.6 : 3, dt);
    eyeOpen = Math.min(eyeOpen, 1 - sm.drowsy);

    // ---- ear twitch
    if (!sleeping && now > this.nextEar) {
      this.earT = now; this.earSide = Math.random() < 0.5 ? 'L' : 'R';
      this.nextEar = now + rand(T.earTwitchMin, T.earTwitchMax);
    }
    const et = now - this.earT;
    const twitch = et < 0.32 ? Math.sin((et / 0.32) * Math.PI * 2) * 0.28 * (1 - et / 0.32) : 0;

    // ---- whole-posture head / body targets
    let headX = 0, headY = 0, headTilt = 0, headYaw = targetYaw, headPitch = targetPitch;
    let bodyX = 0, bodyY = 0, bodyTilt = 0, bodyStretch = 0;
    let earBase = 0, blush = 0.0, eyeMode = 'open', mouth = 'w';

    if ((this.pointer || lookAtKeyboard) && !dreaming && !sleeping) {
      const lookUp = Math.max(0, -targetPitch);
      const lookDown = Math.max(0, targetPitch);
      // Looking UP -> cat sits taller, chest lifts, chin & head tilt upward
      // Looking DOWN -> cat crouches slightly and lowers head toward desk
      bodyStretch += lookUp * 0.085 - lookDown * 0.045;
      bodyY += -lookUp * 5.0 + lookDown * 3.5;
      bodyX += targetYaw * 10;
      bodyTilt += targetYaw * 0.055;

      headX += targetYaw * 8;
      headY += -lookUp * 10 + lookDown * 6;
      headTilt += targetYaw * (0.09 + nearFactor * 0.07);
      earBase += -lookUp * 0.10 + lookDown * 0.04;
    }

    // Weight shift & lean when reaching for the mouse (instead of rubber-band arm!)
    if (mouseOn) {
      if (leftTyping) {
        // Reaching both a left-hand key AND the mouse: lean moderately right & crouch lower
        // so both shoulders sit close to the desk and neither arm over-stretches!
        bodyX += 16;
        bodyTilt += 0.10;
        bodyY += 12;
        bodyStretch -= 0.05;
      } else {
        // Pure mouse use: full graceful feline lean over toward the mouse!
        bodyX += 38;
        bodyTilt += 0.21;
        bodyY += 11;
        bodyStretch -= 0.04;
      }
      headTilt -= 0.07;
      if (!this.pointer) {
        headYaw = 0.48;
        headPitch = 0.28;
      }
    } else if (!sleeping && !dreaming && (leftTyping || rightTyping)) {
      let reachBias = 0, activeCount = 0;
      if (leftTyping) { reachBias += (tgtL.x - (CX - 28)); activeCount++; }
      if (rightTyping) { reachBias += (tgtR.x - (CX + 28)); activeCount++; }
      const norm = clamp((reachBias / activeCount) / 100, -1, 1);
      bodyX += norm * 16;
      bodyTilt += norm * 0.09;
      bodyY += 4;
    }

    if (excite > 0.25) {
      headY -= 2.5 * excite;
      earBase -= 0.08 * excite;
      bodyStretch += 0.02 * excite;
    }
    if (dreaming) {
      bodyStretch = 0.035;
      bodyY = -2;
      headY = -6;
      headTilt = 0.07 * Math.sin(now * 0.4);
    }
    if (sleeping) {
      const s = clamp(stT / 2.5, 0, 1);
      bodyStretch = -0.15 * s;
      bodyY = 14 * s;
      headY = 26 * s;
      headTilt = 0.16 * s;
      headYaw = 0.15 * s;
      headPitch = 0.55 * s;
      earBase = 0.16 * s;
      eyeMode = s > 0.4 ? 'sleep' : 'open';
    }
    if (waking) {
      if (stT < T.wakeStartle) {
        eyeMode = 'wide'; mouth = 'o'; earBase = -0.2;
        headY = -10; bodyY = -6; bodyStretch = 0.08;
        headYaw = 0; headPitch = -0.15;
      } else {
        const u = (stT - T.wakeStartle) / T.wakeShake;
        headTilt = Math.sin(u * Math.PI * 2 * 3) * 0.19 * (1 - u);
        headYaw = Math.sin(u * Math.PI * 2 * 3) * 0.35 * (1 - u);
        eyeOpen = 0; eyeMode = 'sleep';
      }
    }
    if (petting) {
      eyeMode = 'happy'; blush = 0.62; earBase = 0.42;
      const rel = clamp((this.pet.x - CX) / 72, -1, 1);
      headTilt = rel * 0.28;   // lean head warmly INTO your hand
      headYaw = rel * 0.44;
      headPitch = -0.34;       // press forehead gently up into your palm
      headY = -7;
      headX = rel * 6;
      bodyTilt = rel * 0.12;
      bodyStretch = 0.045;
      bodyX += Math.sin(now * 190) * 0.45;
    }

    // Second-order damped springs for inertial, silky head & torso follow-through
    const wHead = waking ? 26 : petting ? 14 : 13;
    const zHead = waking ? 0.72 : 0.84;
    const wBody = waking ? 22 : mouseOn ? 11.5 : 9.0;
    const zBody = waking ? 0.75 : 0.85;
    const kHead = waking ? 28 : petting ? 10 : 9.5;
    sm.headX = approach(sm.headX, headX, kHead, dt);
    sm.headY = approach(sm.headY, headY, kHead, dt);
    if (waking && stT >= T.wakeStartle) {
      sm.headTilt = headTilt; this.sp.headTilt.x = headTilt; this.sp.headTilt.v = 0;
      sm.headYaw = headYaw; this.sp.headYaw.x = headYaw; this.sp.headYaw.v = 0;
    } else {
      sm.headTilt = this.sp.headTilt.step(headTilt, wHead, zHead, dt);
      sm.headYaw = this.sp.headYaw.step(headYaw, wHead, zHead, dt);
    }
    sm.headPitch = this.sp.headPitch.step(headPitch, wHead, zHead, dt);
    if (petting) {
      sm.bodyX = bodyX; this.sp.bodyX.x = bodyX; this.sp.bodyX.v = 0;
    } else {
      sm.bodyX = this.sp.bodyX.step(bodyX, wBody, zBody, dt);
    }
    sm.bodyY = this.sp.bodyY.step(bodyY, wBody, zBody, dt);
    sm.bodyTilt = this.sp.bodyTilt.step(bodyTilt, wBody, zBody, dt);
    sm.bodyStretch = this.sp.bodyStretch.step(bodyStretch, wBody, zBody, dt);
    sm.bodyJolt = clamp(this.sp.bodyJolt.step(0, 24, 0.46, dt), -0.45, 1.2);
    sm.kbShakeY = clamp(this.sp.kbShakeY.step(0, 36, 0.36, dt), -0.45, 1.0);
    sm.kbTiltZ = clamp(this.sp.kbTiltZ.step(0, 32, 0.38, dt), -1.0, 1.0);
    sm.earL = approach(sm.earL, earBase + (this.earSide === 'L' ? twitch : 0), 18, dt);
    sm.earR = approach(sm.earR, earBase + (this.earSide === 'R' ? twitch : 0), 18, dt);
    sm.blush = approach(sm.blush, blush, 6, dt);
    sm.eyeSquint = approach(sm.eyeSquint, eyeMode === 'happy' ? 1 : 0, 14, dt);

    Object.assign(pose, {
      headX: sm.headX, headY: sm.headY, headTilt: sm.headTilt,
      headYaw: sm.headYaw, headPitch: sm.headPitch,
      bodyX: sm.bodyX, bodyY: sm.bodyY, bodyTilt: sm.bodyTilt, bodyStretch: sm.bodyStretch, bodyJolt: sm.bodyJolt,
      kbShakeY: sm.kbShakeY, kbTiltZ: sm.kbTiltZ,
      pupilX: sm.pupilX, pupilY: sm.pupilY, pupilRound: sm.pupilRound,
      earL: sm.earL, earR: sm.earR, blush: sm.blush,
      eyeOpen, eyeMode, eyeSquint: sm.eyeSquint, mouth, mirrored: this.mirrored,
    });

    // ---- paws (immediate release back to chest-ready hover; lower to desk after idle pause!)
    for (const [side, tgt] of [['L', tgtL], ['R', tgtR]]) {
      const P = this.paws[side];
      const targetReady = (tgt.mode === 'rest' && typingActive) ? 1 : 0;
      const fast = tgt.mode === 'key' || tgt.mode === 'mouse';
      // When resting, subtly follow bodyX so seated legs stay planted smoothly under the leaning torso
      const tx = tgt.mode === 'rest' ? tgt.x + sm.bodyX * 0.25 : tgt.x;
      const ty = tgt.y;
      if (Math.hypot(tx - P.lastTx, ty - P.lastTy) > 2.5) {
        P.travelDist = Math.max(12, Math.hypot(tx - P.s.x, ty - P.s.y));
        P.lastTx = tx;
        P.lastTy = ty;
      }
      // Punchy downward paw smash onto keys; brisk snap back up to chest-ready on release; gentle lower to rest
      const targetOmega = fast ? 46 : targetReady > 0.5 ? 34 : 18;
      const targetZeta = fast ? 0.72 : targetReady > 0.5 ? 0.82 : 0.88;
      P.omega = approach(P.omega, targetOmega, fast ? 72 : 36, dt);
      P.zeta = approach(P.zeta, targetZeta, fast ? 72 : 36, dt);
      P.s.step(tx, ty, P.omega, P.zeta, dt);
      const dist = Math.hypot(tx - P.s.x, ty - P.s.y);
      const speed = Math.hypot(P.s.vx, P.s.vy);
      let arcLift = 0;
      if (P.travelDist > 6 && dist > 1) {
        const progress = clamp(1 - dist / P.travelDist, 0, 1);
        // Quick high raise early in the stroke, then slam straight DOWN onto the keycap!
        arcLift = Math.sin(Math.pow(progress, 0.72) * Math.PI) * clamp(P.travelDist / 34, 0.35, 1.15);
      }
      const speedLift = clamp(speed / 420, 0, 1);
      const targetLift = Math.max(arcLift, speedLift * 0.85);
      P.lift = approach(P.lift, targetLift, 32, dt);
      const hitAge = now - P.lastHitT;
      const targetPress = tgt.mode === 'key'
        ? smoothstep(13, 2.5, dist) * (1 - smoothstep(0.05, 0.35, P.ready))
        : (side === this.mousePaw && tgt.mode === 'mouse' && hitAge < 0.14)
          ? Math.sin(clamp(1 - hitAge / 0.14, 0, 1) * Math.PI)
          : 0;
      P.press = approach(P.press, targetPress, 58, dt);
      // Fast retreat straight back to chest on release (34), punchy smash down from chest on keyDown (46), gentle lower to desk after idle (8)!
      const readyRate = targetReady > 0.5 ? 34 : (tgt.mode === 'key' ? 46 : 8.5);
      P.ready = approach(P.ready, targetReady, readyRate, dt);
      pose.paws[side] = { x: P.s.x, y: P.s.y, lift: P.lift, press: P.press, ready: P.ready };
    }

    // ---- mouse
    const mo = this.mouseOff;
    mo.tx = approach(mo.tx, 0, 1.6, dt); mo.ty = approach(mo.ty, 0, 1.6, dt);
    mo.x = approach(mo.x, mo.tx, 18, dt); mo.y = approach(mo.y, mo.ty, 18, dt);
    for (const b of ['left', 'right', 'middle']) this.btnLit[b] = this.buttons[b] ? 1 : approach(this.btnLit[b], 0, 14, dt);
    this.wheel += this.wheelV * dt * 10; this.wheelV = approach(this.wheelV, 0, 8, dt);
    pose.mouse = { dx: mo.x, dy: mo.y, left: this.btnLit.left, right: this.btnLit.right, middle: this.btnLit.middle, wheel: this.wheel };

    // ---- lit keys
    const keys = new Map();
    for (const [id, lvl] of this.keyFade) {
      const v = approach(lvl, 0, 12, dt);
      if (v < 0.02) this.keyFade.delete(id); else { this.keyFade.set(id, v); keys.set(id, v); }
    }
    for (const id of this.held.keys()) keys.set(id, 1);
    pose.keys = keys;

    // ---- labels
    this.labels = this.labels.filter((l) => !l.released || now - l.released < T.labelHold + T.labelFade);
    pose.labels = this.labels.map((l) => {
      const age = now - l.born;
      const s = easeOutBack(clamp(age / 0.14, 0, 1)) * 0.9 + 0.1;
      let a = clamp(age / 0.05, 0, 1), rise = 0;
      if (l.released) {
        const r = now - l.released;
        const f = clamp((r - T.labelHold) / T.labelFade, 0, 1);
        a *= 1 - f; rise = f * 6;
      }
      return { text: l.text, x: l.x, y: l.y - rise, s, a };
    });

    // ---- Zs while sleeping
    if (sleeping && stT > 2 && now > this.nextZ) {
      this.zs.push({ t0: now, x0: CX + 76, y0: 98 + sm.headY, wob: rand(0, 6) });
      this.nextZ = now + 1.35;
    }
    this.zs = this.zs.filter((z) => now - z.t0 < 3.2 && (sleeping || now - z.t0 < 0.4));
    pose.zs = this.zs.map((z) => {
      const u = (now - z.t0) / 3.2;
      return { x: z.x0 + u * 46 + Math.sin(u * 6 + z.wob) * 4, y: z.y0 - u * 64, s: 8 + u * 12, a: clamp(u * 6, 0, 1) * clamp((1 - u) * 2.5, 0, 1), r: Math.sin(u * 5 + z.wob) * 0.18 };
    });
    sm.noseBubble = approach(sm.noseBubble, sleeping && stT > 3 ? (Math.sin(now * 2 * Math.PI / 3.4) + 1) / 2 : 0, 6, dt);
    pose.noseBubble = sm.noseBubble;

    // ---- hearts while petting
    if (petting && now > this.nextHeart) {
      this.hearts.push({ t0: now, x0: clamp(this.pet.x, CX - 56, CX + 56) + rand(-14, 14), y0: 56, dir: rand(-1, 1) });
      this.nextHeart = now + 0.55;
    }
    this.hearts = this.hearts.filter((h) => now - h.t0 < 1.6);
    pose.hearts = this.hearts.map((h) => {
      const u = (now - h.t0) / 1.6;
      return { x: h.x0 + h.dir * u * 18, y: h.y0 - u * 44, s: 8 + 5 * Math.min(1, u * 4), a: clamp(u * 8, 0, 1) * (1 - u) };
    });

    // ---- daydream thought bubble (fish!)
    const cyc = dreaming ? (stT - 3) % 21 : -1;
    sm.thought = approach(sm.thought, dreaming && stT > 3 && cyc < 9 ? 1 : 0, 4, dt);
    pose.thought = sm.thought;
    pose.thoughtBob = Math.sin(now * 1.4) * 2.5;

    pose.state = st;
    return pose;
  }
}

/** Is a scene point over the cat's head? (for patting — covers full 3D head, crown, ears, and cheeks) */
export function hitTestHead(x, y, pose) {
  const hx = CX + (pose?.bodyX || 0) * 0.65 + (pose?.headX || 0);
  const hy = 114 + (pose?.bodyY || 0) + (pose?.headY || 0);
  return ((x - hx) / 78) ** 2 + ((y - hy) / 72) ** 2 <= 1;
}

/** Is a scene point over any opaque part of the scene? (macOS click-through when unlocked) */
export function hitTestScene(x, y, pose, { showMat = true } = {}) {
  if (pose?.mirrored) x = SCENE.w - x;
  if (hitTestHead(x, y, pose)) return true;
  const bx = CX + (pose?.bodyX || 0) * 0.6;
  if (y > CAT.head.cy - 68 && y < CAT.body.bottom + 8 && Math.abs(x - bx) < 92) return true;
  if (showMat && x > 32 && x < 448 && y > 324 && y < 408) return true;
  if (!showMat && x > 84 && x < 404 && y > 332 && y < 404) return true;
  if (x > 26 && x < 160 && y > 210 && y < 332) return true;
  return false;
}

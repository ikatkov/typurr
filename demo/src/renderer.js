// Renderer: draws one frame of the scene from a Pose. Pure function of
// (painter, pose, coat, theme, options) -> pixels. No timers, no state.
//
// Full-body sitting cat in a refined, lineless editorial vector style:
// - Seamless continuous head -> neck -> pear-shaped torso silhouette (no sharp
//   shoulder corners or neck-cut lines!)
// - Clean almond feline eyes with 2.5D head pitch & yaw (eye foreshortening,
//   opposite ear parallax, muzzle shift)
// - Integrated straight front legs at rest with delicate leg-crease strokes;
//   smooth curved anatomical forelegs + whole-body lean when reaching for keys/mouse

import { SCENE, CX, MAT, KB, MOUSE, CAT, PAW_REST, KEYS, kbPoint } from './geometry.js';
import { ACCENT, MOD } from './keymap.js';
import { resolveCoat } from './coats.js';
import { mix, darken, lighten, luminance } from './painter.js';

const TAU = Math.PI * 2;
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const lerp = (a, b, t) => a + (b - a) * t;

export function defaultPose() {
  return {
    breath: 0,
    breathAmp: 0.010,
    bodyX: 0, bodyY: 0, bodyTilt: 0, bodyStretch: 0, bodyJolt: 0,
    kbShakeY: 0, kbTiltZ: 0,
    headX: 0, headY: 0, headTilt: 0,
    headYaw: 0, headPitch: 0,
    eyeOpen: 1,
    eyeMode: 'open',
    eyeSquint: 0,
    pupilX: 0, pupilY: 0,
    pupilRound: 0.2,
    earL: 0, earR: 0,
    blush: 0,
    mouth: 'w',
    paws: {
      L: { x: PAW_REST.L.x, y: PAW_REST.L.y, lift: 0, press: 0, ready: 0 },
      R: { x: PAW_REST.R.x, y: PAW_REST.R.y, lift: 0, press: 0, ready: 0 },
    },
    tail: { down: 0, phase: 0, energy: 1 },
    mouse: { dx: 0, dy: 0, left: 0, right: 0, middle: 0, wheel: 0 },
    keys: new Map(),
    labels: [],
    zs: [],
    hearts: [],
    thought: 0,
    thoughtBob: 0,
    noseBubble: 0,
    mirrored: false,
  };
}

export function keyRect(k, mirrored) {
  if (!mirrored) return k;
  const cx = 2 * CX - k.cx;
  return { ...k, cx, x: cx - k.w / 2 };
}

/** Subtle anatomical fur crease colour (warm darkened fur, or softened highlight on dark coats). */
function furCrease(coat) {
  const dark = luminance(coat.base) < 0.06;
  return dark ? lighten(coat.base, 0.24) : darken(coat.base, 0.36);
}

/** Subtle outer rim only for very light/dark coats so silhouette never vanishes on any wallpaper. */
function furRim(coat) {
  const l = luminance(coat.base);
  if (l < 0.06) return lighten(coat.base, 0.14);
  if (l > 0.72) return darken(coat.base, 0.18);
  return darken(coat.base, 0.16);
}

export function render(p, pose, coatIn, theme, opts = {}) {
  const coat = resolveCoat(coatIn);
  const ink = coat.ink;
  const o = { showMat: false, greenScreen: false, showKeyboard: true, showMouse: true, showTail: true, ...opts };

  p.save();
  if (o.greenScreen) p.beginPath().roundRect(0, 0, SCENE.w, SCENE.h, 0).fill('#00b140');
  if (pose.mirrored) { p.translate(SCENE.w, 0); p.scale(-1, 1); }

  if (o.showMat) drawMat(p, theme);
  if (o.showTail) drawTail(p, pose, coat);
  drawBodyAndHead(p, pose, coat);
  if (o.showKeyboard) drawKeyboard(p, pose, theme, ink);
  if (o.showMouse) drawMouse(p, pose, theme, ink);
  drawArms(p, pose, coat);
  drawOverlays(p, pose, theme, ink);
  p.restore();
}

// ---------------------------------------------------------------- desk mat
function drawMat(p, t) {
  const m = MAT;
  p.beginPath().ellipse(m.x + m.w / 2, m.y + m.h + 4, m.w / 2 + 2, 6).fill('#000000', 0.08);
  p.beginPath().roundRect(m.x, m.y + 2, m.w, m.h, m.r).fill(darken(t.mat, 0.15));
  p.beginPath().roundRect(m.x, m.y, m.w, m.h, m.r).fill(t.mat);
  const i = m.stitchInset;
  p.beginPath().roundRect(m.x + i, m.y + i, m.w - 2 * i, m.h - 2 * i, m.r - i)
    .stroke(t.matStitch, 1.2, { dash: [5, 4], alpha: 0.55 });
}

// ---------------------------------------------------------------- body & head transforms
function bodyScale(pose) {
  const b = pose.breath * pose.breathAmp;
  const st = pose.bodyStretch || 0;
  return { sx: 1 - b * 0.38 - st * 0.25, sy: 1 + b + st };
}

function bodyTransform(p, pose) {
  const b = CAT.body;
  const { sx, sy } = bodyScale(pose);
  p.translate(pose.bodyX, pose.bodyY);
  p.rotateAbout(pose.bodyTilt, CX, b.bottom);
  p.scaleAbout(sx, sy, CX, b.bottom);
}

function bodyPoint(pose, x, y) {
  const b = CAT.body;
  const { sx, sy } = bodyScale(pose);
  let px = CX + (x - CX) * sx;
  let py = b.bottom + (y - b.bottom) * sy;
  const c = Math.cos(pose.bodyTilt), si = Math.sin(pose.bodyTilt);
  const dx = px - CX, dy = py - b.bottom;
  px = CX + dx * c - dy * si;
  py = b.bottom + dx * si + dy * c;
  return { x: px + pose.bodyX, y: py + pose.bodyY };
}

/** Transform a head-local point (lx, ly) into scene coordinates (matches drawHead's exact transform). */
function headPoint(pose, lx, ly) {
  const pivot = bodyPoint(pose, CX, CAT.head.pivotY);
  const angle = pose.headTilt + pose.bodyTilt * 0.42;
  // In drawHead:
  //   translate(pivot.x - CX + headX, pivot.y - pivotY + headY)
  //   rotateAbout(angle, CX, pivotY)
  //   translate(H.cx, H.cy)
  // Equivalent: relative to pivot, point is (H.cx - CX + lx, H.cy - pivotY + ly) rotated by angle,
  // then translated to (pivot.x + headX, pivot.y + headY).
  const rx0 = CAT.head.cx - CX + lx;
  const ry0 = CAT.head.cy - CAT.head.pivotY + ly;
  const c = Math.cos(angle), s = Math.sin(angle);
  return {
    x: pivot.x + pose.headX + rx0 * c - ry0 * s,
    y: pivot.y + pose.headY + rx0 * s + ry0 * c,
  };
}

/**
 * ONE single continuous, C1-smooth organic silhouette connecting the head cheeks,
 * curving seamlessly down the neck and waist into the rounded seated haunches.
 * Zero stitched rectangles, zero sharp angles anywhere on the cat.
 */
function unifiedBodyPath(p, pose, yaw, pitch) {
  const { bottom, baseHalfW: w } = CAT.body;
  // Anchor directly onto the head's lower cheeks so the neck flows seamlessly out of the head
  const hL = headPoint(pose, -48 + yaw * 3, 10 + pitch * 1.5);
  const hR = headPoint(pose, 48 + yaw * 3, 10 + pitch * 1.5);
  const hTop = headPoint(pose, yaw * 2, -26);

  // Smooth waist/neck-in control points + rounded seated haunch anchors
  const neckL = bodyPoint(pose, CX - 42, CAT.body.top + 38);
  const neckR = bodyPoint(pose, CX + 42, CAT.body.top + 38);
  const hipCtrlL = bodyPoint(pose, CX - w - 6, CAT.body.top + 106);
  const hipCtrlR = bodyPoint(pose, CX + w + 6, CAT.body.top + 106);
  const hipL = bodyPoint(pose, CX - w + 3, bottom - 22);
  const hipR = bodyPoint(pose, CX + w - 3, bottom - 22);
  const footCtrlL = bodyPoint(pose, CX - w + 9, bottom + 2);
  const footCtrlR = bodyPoint(pose, CX + w - 9, bottom + 2);
  const botL = bodyPoint(pose, CX - 46, bottom + 3);
  const botR = bodyPoint(pose, CX + 46, bottom + 3);
  const botMid = bodyPoint(pose, CX, bottom + 5);

  p.beginPath()
    .moveTo(hL.x, hL.y)
    // Left cheek -> graceful concave neck -> full rounded haunch
    .bezierTo(neckL.x + 2, (hL.y + neckL.y) * 0.52, hipCtrlL.x, hipCtrlL.y, hipL.x, hipL.y)
    // Left haunch base rounding smoothly into flat seated bottom
    .bezierTo(footCtrlL.x, footCtrlL.y, botL.x - 10, botL.y, botL.x, botL.y)
    .quadTo(botMid.x, botMid.y, botR.x, botR.y)
    // Right haunch base rounding smoothly up the right side into right cheek
    .bezierTo(botR.x + 10, botR.y, footCtrlR.x, footCtrlR.y, hipR.x, hipR.y)
    .bezierTo(hipCtrlR.x, hipCtrlR.y, neckR.x - 2, (hR.y + neckR.y) * 0.52, hR.x, hR.y)
    // Smooth closure inside the head
    .quadTo(hTop.x, hTop.y, hL.x, hL.y)
    .closePath();
  return p;
}

/**
 * ONE single continuous organic path for the white muzzle + throat + chest bib.
 * Flows smoothly from the nose/muzzle bridge, rounds through the cheeks & throat,
 * and tapers gently down the chest — zero steps or 90-degree corners!
 */
function unifiedBellyPath(p, pose, yaw, pitch) {
  const { bottom } = CAT.body;
  const mx = yaw * 20;
  const my = pitch * 14;

  // Peak right under the nose in head space
  const peak = headPoint(pose, mx, 10 + my);
  const cheekL = headPoint(pose, mx - 24, 24 + my * 0.85);
  const cheekR = headPoint(pose, mx + 24, 24 + my * 0.85);
  const throatL = bodyPoint(pose, CX - 22 + yaw * 6, CAT.body.top + 48);
  const throatR = bodyPoint(pose, CX + 22 + yaw * 6, CAT.body.top + 48);
  const chestL = bodyPoint(pose, CX - 34, bottom - 48);
  const chestR = bodyPoint(pose, CX + 34, bottom - 48);
  const chestBot = bodyPoint(pose, CX, bottom + 3);

  p.beginPath()
    .moveTo(peak.x, peak.y)
    // Right muzzle cheek -> smooth throat -> chest -> softly rounded base
    .bezierTo(peak.x + 14, peak.y + 1, cheekR.x + 4, cheekR.y - 6, cheekR.x, cheekR.y)
    .bezierTo(cheekR.x - 2, (cheekR.y + throatR.y) * 0.55, throatR.x, throatR.y, chestR.x, chestR.y)
    .bezierTo(chestR.x + 1, bottom - 18, chestBot.x + 14, chestBot.y - 4, chestBot.x, chestBot.y)
    // Symmetrical return up left chest -> throat -> left muzzle cheek -> nose peak
    .bezierTo(chestBot.x - 14, chestBot.y - 4, chestL.x - 1, bottom - 18, chestL.x, chestL.y)
    .bezierTo(throatL.x, throatL.y, cheekL.x + 2, (cheekL.y + throatL.y) * 0.55, cheekL.x, cheekL.y)
    .bezierTo(cheekL.x - 4, cheekL.y - 6, peak.x - 14, peak.y + 1, peak.x, peak.y)
    .closePath();
  return p;
}

/** Organic rounded feline head (no hard cheek spikes). */
function headPath(p, yaw = 0, pitch = 0) {
  const topY = -44 + pitch * 2.5;
  const botY = 44 + pitch * 2.0;
  const cheekL = -58 + yaw * 3.5;
  const cheekR = 58 + yaw * 3.5;
  p.beginPath()
    .moveTo(0, topY)
    .bezierTo(36, topY, cheekR - 2, -28, cheekR, 0)
    .bezierTo(cheekR + 1, 24, 42, botY - 2, 0, botY)
    .bezierTo(-42, botY - 2, cheekL - 1, 24, cheekL, 0)
    .bezierTo(cheekL + 2, -28, -36, topY, 0, topY)
    .closePath();
  return p;
}

function earPath(p, side) {
  const s = side; // -1 left, +1 right
  p.beginPath()
    .moveTo(s * 50, -10)
    .bezierTo(s * 54, -36, s * 51, -56, s * 42, -66)
    .quadTo(s * 36, -71, s * 29, -64)
    .bezierTo(s * 20, -54, s * 13, -44, s * 9, -36)
    .closePath();
  return p;
}

function innerEarPath(p, side) {
  const s = side;
  p.beginPath()
    .moveTo(s * 44, -20)
    .bezierTo(s * 47, -38, s * 44, -51, s * 39, -57)
    .quadTo(s * 35, -60, s * 31, -56)
    .bezierTo(s * 25, -49, s * 20, -42, s * 17, -35)
    .closePath();
  return p;
}

function drawBodyAndHead(p, pose, coat) {
  const { top, bottom } = CAT.body;
  const crease = furCrease(coat);
  const rim = furRim(coat);
  const yaw = clamp(pose.headYaw || 0, -1, 1);
  const pitch = clamp(pose.headPitch || 0, -1, 1);

  // Soft contact shadow under seated haunches
  p.beginPath().ellipse(CX + pose.bodyX * 0.45, bottom + 3, 74, 7.5).fill('#000000', 0.09);

  // Tucked hind paws peeking out gently at the left & right base of the haunches
  for (const side of [-1, 1]) {
    const hp = bodyPoint(pose, CX + side * 62, bottom - 4);
    p.save();
    p.translate(hp.x, hp.y);
    p.rotate(side * 0.16);
    p.beginPath().ellipse(0, 2.2, 16, 9.5).fill(darken(coat.socks, 0.28), 0.72);
    p.beginPath().ellipse(0, 0, 15.5, 9.2).fill(coat.socks);
    p.beginPath().ellipse(0, 0, 15.5, 9.2).stroke(crease, 1.1, { alpha: 0.5 });
    p.restore();
  }

  // ---- 1. Continuous torso + neck silhouette (in scene coordinates, zero seams!)
  unifiedBodyPath(p, pose, yaw, pitch).fill(coat.base);
  p.save();
  unifiedBodyPath(p, pose, yaw, pitch).clip();

  // Torso coat markings (patches, stripes, colour-points) in body space
  p.save();
  bodyTransform(p, pose);
  if (coat.patches) {
    const [a, b] = coat.patches;
    if (coat.id === 'tortie') {
      blob(p, CX - 54, top + 72, 38, 34, 0.4).fill(a);
      blob(p, CX + 46, top + 112, 34, 30, 1.3).fill(a);
      blob(p, CX - 18, top + 132, 26, 20, 2.1).fill(b);
      blob(p, CX + 16, top + 52, 20, 16, 0.2).fill(b);
    } else {
      blob(p, CX - 56, top + 80, 38, 36, 0.3).fill(a);
      blob(p, CX + 62, top + 116, 40, 38, 1.1).fill(b);
      blob(p, CX + 50, top + 42, 18, 15, 2.0).fill(a);
    }
  }
  if (coat.stripes) {
    for (let i = 0; i < 4; i++) {
      const y = top + 50 + i * 24;
      for (const s of [-1, 1]) {
        p.beginPath().moveTo(CX + s * 86, y + 10).quadTo(CX + s * 68, y - 2, CX + s * (54 - i * 2), y + 7)
          .stroke(coat.stripes, 5.8, { alpha: 0.78 });
      }
    }
  }
  if (coat.points) {
    p.beginPath().ellipse(CX, bottom + 30, 130, 130).fillRadial(CX, bottom + 36, 130, [[0, coat.points, 0.35], [1, coat.points, 0]]);
  }
  p.restore();
  p.restore();

  // Subtle silhouette rim along the continuous torso+neck curve
  unifiedBodyPath(p, pose, yaw, pitch).stroke(rim, 1.1, { alpha: 0.30 });

  // ---- 2. Head & Ears (2.5D parallax)
  const pivot = bodyPoint(pose, CX, CAT.head.pivotY);
  p.save();
  p.translate(pivot.x - CX + pose.headX, pivot.y - CAT.head.pivotY + pose.headY);
  p.rotateAbout(pose.headTilt + pose.bodyTilt * 0.42, CX, CAT.head.pivotY);
  p.translate(CAT.head.cx, CAT.head.cy);

  // Ears (opposite 2.5D parallax to face — seamless merge into head crown!)
  for (const side of [-1, 1]) {
    const rot = side < 0 ? -pose.earL : pose.earR;
    const earShiftX = -yaw * 8;
    const earShiftY = -pitch * 8;
    const farShrink = 1 - Math.max(0, side * yaw) * 0.24;
    p.save();
    p.translate(earShiftX, earShiftY);
    p.rotateAbout(rot + yaw * 0.06, side * 30, -38);
    p.scaleAbout(farShrink, 1 + Math.max(0, -pitch) * 0.05, side * 30, -38);
    let earCol = coat.points || coat.base;
    if (coat.patches && coat.id === 'calico') earCol = side < 0 ? coat.patches[0] : coat.patches[1];
    if (coat.patches && coat.id === 'tortie') earCol = side < 0 ? coat.patches[0] : coat.base;
    earPath(p, side).fill(earCol);
    innerEarPath(p, side).fill(coat.points ? mix(coat.innerEar, coat.points, 0.3) : coat.innerEar);
    p.restore();
  }

  // Head base + head-specific markings (patches, forehead stripes, blaze, colour-point mask)
  headPath(p, yaw, pitch).fill(coat.base);
  p.save();
  headPath(p, yaw, pitch).clip();
  drawHeadMarkings(p, coat, yaw, pitch);
  p.restore();
  p.restore();

  // ---- 3. ONE continuous smooth white muzzle + throat + chest bib (drawn across head+neck+body with ZERO corners!)
  if (coat.belly) {
    unifiedBellyPath(p, pose, yaw, pitch).fill(coat.belly);
  }

  // ---- 4. Face features (eyes, whiskers, nose, mouth, sleep bubble) on top of the continuous coat
  p.save();
  p.translate(pivot.x - CX + pose.headX, pivot.y - CAT.head.pivotY + pose.headY);
  p.rotateAbout(pose.headTilt + pose.bodyTilt * 0.42, CX, CAT.head.pivotY);
  p.translate(CAT.head.cx, CAT.head.cy);
  drawFace(p, pose, coat, yaw, pitch);
  p.restore();
}

function drawHeadMarkings(p, coat, yaw, pitch) {
  const fx = yaw * 14, fy = pitch * 10;
  if (coat.patches) {
    const [a, b] = coat.patches;
    if (coat.id === 'tortie') {
      blob(p, -34 + fx * 0.6, -18 + fy * 0.6, 32, 26, 0.9).fill(a);
      blob(p, 36 + fx * 0.6, 16 + fy * 0.6, 22, 16, 2.2).fill(a);
      blob(p, 18 + fx * 0.6, -30 + fy * 0.6, 16, 12, 1.4).fill(b);
    } else {
      blob(p, -38 + fx * 0.6, -24 + fy * 0.6, 32, 26, 0.5).fill(a);
      blob(p, 40 + fx * 0.6, -28 + fy * 0.6, 28, 24, 1.7).fill(b);
    }
  }
  if (coat.stripes) {
    for (const [x, len] of [[-10, 11], [0, 15], [10, 11]]) {
      p.beginPath().moveTo(fx + x, -42 + fy * 0.6).lineTo(fx + x * 0.85, -42 + fy * 0.6 + len)
        .stroke(coat.stripes, 3.6, { alpha: 0.72 });
    }
    for (const s of [-1, 1]) {
      p.beginPath().moveTo(s * 58 + fx * 0.4, 6 + fy * 0.5).quadTo(s * 50 + fx * 0.4, 5 + fy * 0.5, s * 42 + fx * 0.4, 9 + fy * 0.5)
        .stroke(coat.stripes, 3.2, { alpha: 0.68 });
      p.beginPath().moveTo(s * 56 + fx * 0.4, 16 + fy * 0.5).quadTo(s * 49 + fx * 0.4, 16 + fy * 0.5, s * 43 + fx * 0.4, 20 + fy * 0.5)
        .stroke(coat.stripes, 2.8, { alpha: 0.68 });
    }
  }
  if (coat.belly && coat.blaze) {
    const mx = yaw * 20, my = pitch * 14;
    p.beginPath()
      .moveTo(mx - 7, 14 + my)
      .bezierTo(fx - 5, -6 + fy, fx - 3.5, -24 + fy, fx, -46 + fy * 0.5)
      .bezierTo(fx + 3.5, -24 + fy, fx + 5, -6 + fy, mx + 7, 14 + my)
      .closePath().fill(coat.belly);
  }
  if (coat.points) {
    headPath(p, yaw, pitch).fillRadial(yaw * 18, 14 + pitch * 12, 40, [[0, coat.points, 0.94], [0.55, coat.points, 0.8], [0.82, coat.points, 0.28], [1, coat.points, 0]]);
  }
}

export function faceInk(coat) {
  return luminance(coat.base) < 0.06 ? '#efe6da' : coat.ink;
}

function drawFace(p, pose, coat, yaw, pitch) {
  const ink = coat.ink;
  const dark = luminance(coat.base) < 0.06;
  const fInk = faceInk(coat);

  // 2.5D parallax offsets: eyes sit on skull surface, muzzle & whiskers protrude slightly further
  const faceX = yaw * 18;
  const faceY = pitch * 13;
  const muzzleX = yaw * 22;
  const muzzleY = pitch * 15;

  // Subtle blush only when patted/purring
  if (pose.blush > 0.02) {
    for (const s of [-1, 1]) {
      p.beginPath().ellipse(faceX + s * 34, 15 + faceY, 8.5, 4.2)
        .fill(dark ? '#ff9db5' : '#ff8fa3', pose.blush * (dark ? 0.4 : 0.65));
    }
  }

  // Sleek, lineless almond feline eyes with 2.5D perspective foreshortening
  const lidColor = coat.points ? mix(coat.base, coat.points, 0.55) : coat.base;
  const eyeSpread = 22.5 - Math.abs(yaw) * 4.0;
  for (const [i, s] of [[0, -1], [1, 1]]) {
    const ex = faceX + s * eyeSpread;
    const ey = -4 + faceY;
    // Far eye narrows in 3D perspective when turning left or right
    const scaleX = 1 - Math.max(0, s * yaw) * 0.30;
    const scaleY = 1 + Math.max(0, -pitch) * 0.08 - Math.max(0, pitch) * 0.06;
    drawEye(p, ex, ey, s, scaleX, scaleY, pose, coat.eyesLR[i], lidColor, fInk);
  }

  // Refined feline whiskers (3 per side): light over fur, warm dark outside silhouette
  const drawWhiskers = (color, alpha) => {
    for (const s of [-1, 1]) {
      const lenScale = 1 - Math.max(0, s * yaw) * 0.36;
      const anchorX = muzzleX + s * (23 * lenScale);
      const anchorY = 14 + muzzleY;
      const wLen = 28 * lenScale;
      p.beginPath().moveTo(anchorX, anchorY - 4.5).quadTo(anchorX + s * wLen * 0.5, anchorY - 7.5, anchorX + s * wLen, anchorY - 6)
        .stroke(color, 1.35, { alpha });
      p.beginPath().moveTo(anchorX, anchorY).quadTo(anchorX + s * wLen * 0.52, anchorY + 0.5, anchorX + s * (wLen + 1.5), anchorY + 3)
        .stroke(color, 1.35, { alpha });
      p.beginPath().moveTo(anchorX, anchorY + 4.5).quadTo(anchorX + s * wLen * 0.46, anchorY + 8, anchorX + s * (wLen - 3), anchorY + 13)
        .stroke(color, 1.25, { alpha });
    }
  };
  drawWhiskers(ink, 0.72);
  p.save();
  headPath(p, yaw, pitch).clip();
  drawWhiskers(coat.whisker, 0.92);
  p.restore();

  // Minimal understated feline nose (no cartoonish thick :3 mouth at idle!)
  const nx = muzzleX, ny = 14 + muzzleY;
  const noseScaleX = 1 - Math.abs(yaw) * 0.18;
  p.save();
  p.translate(nx, ny);
  p.scale(noseScaleX, 1);
  p.beginPath()
    .moveTo(-4.2, -1.6)
    .quadTo(0, -3.4, 4.2, -1.6)
    .quadTo(1.8, 2.4, 0, 2.6)
    .quadTo(-1.8, 2.4, -4.2, -1.6)
    .closePath()
    .fill(coat.nose, 0.85);

  if (pose.mouth === 'o') {
    p.beginPath().ellipse(0, 8.5, 3.8, 4.6).fill('#8c3f4a');
    p.beginPath().ellipse(0, 8.5, 3.8, 4.6).stroke(ink, 1.2, { alpha: 0.7 });
  }
  p.restore();

  // Sleep nose bubble
  if (pose.noseBubble > 0.02) {
    const r = 2 + 8.5 * pose.noseBubble;
    const bx = nx + 6 + r * 0.65, by = ny + 1 + r * 0.2;
    p.beginPath().circle(bx, by, r).fill('#d6ecff', 0.55);
    p.beginPath().circle(bx, by, r).stroke('#7fb3e0', 1.2, { alpha: 0.85 });
    p.beginPath().circle(bx - r * 0.35, by - r * 0.35, r * 0.22).fill('#ffffff', 0.9);
  }
}

function drawEye(p, cx, cy, side, scaleX, scaleY, pose, eyeCol, lidColor, fInk) {
  const rxEye = 14.8, ryEye = 11.4;
  p.save();
  p.translate(cx, cy);
  p.scale(scaleX, scaleY);
  p.rotate(side * -0.10); // graceful feline almond tilt

  if (pose.eyeMode === 'happy') {
    p.beginPath().moveTo(-10.5, 3).quadTo(0, -7.5, 10.5, 3).stroke(fInk, 2.6);
    p.restore();
    return;
  }
  if (pose.eyeMode === 'sleep' || pose.eyeOpen < 0.06) {
    p.beginPath().moveTo(-11, 0).quadTo(0, 6.8, 11, 0).stroke(fInk, 2.5);
    p.restore();
    return;
  }

  const wide = pose.eyeMode === 'wide';
  const erx = wide ? rxEye * 1.07 : rxEye;
  const ery = wide ? ryEye * 1.14 : ryEye;

  p.save();
  // Rich clean feline iris (subtle depth gradient, NO heavy cartoon eye ring!)
  p.beginPath().ellipse(0, 0, erx, ery).fillRadial(-1.5, -2.5, erx * 1.3, [
    [0, lighten(eyeCol, 0.16)],
    [0.65, eyeCol],
    [1, darken(eyeCol, 0.18)],
  ]);
  p.beginPath().ellipse(0, 0, erx, ery).clip();

  // Sleek vertical oval cat pupil (dilates round when pointer is close)
  const pr = wide ? 0 : pose.pupilRound;
  const prx = wide ? 4.2 : lerp(CAT.pupil.slitRx, CAT.pupil.roundRx, pr);
  const pry = wide ? 4.2 : lerp(CAT.pupil.ry, 8.6, pr);
  const tx = CAT.pupil.travel * clamp(pose.pupilX, -1, 1);
  const ty = CAT.pupil.travel * 0.72 * clamp(pose.pupilY, -1, 1);
  p.beginPath().ellipse(tx, ty, prx, pry).fill('#110f0d');

  // Eyelid (blink / drowsiness)
  const shut = 1 - clamp(pose.eyeOpen, 0, 1);
  if (shut > 0.01) {
    const lidY = -ery + shut * 2 * ery;
    p.beginPath()
      .moveTo(-erx - 2, -ery - 2).lineTo(erx + 2, -ery - 2)
      .lineTo(erx + 2, lidY).quadTo(0, lidY + 4 * shut, -erx - 2, lidY)
      .closePath().fill(lidColor);
    p.beginPath().moveTo(-erx - 2, lidY).quadTo(0, lidY + 4 * shut, erx + 2, lidY).stroke(fInk, 1.9);
  }
  p.restore();
  p.restore();
}

// ---------------------------------------------------------------- blob helpers
function blob(p, cx, cy, rx, ry, seed) {
  const n = 7, pts = [];
  for (let i = 0; i < n; i++) {
    const a = (i / n) * TAU;
    const w = 1 + 0.16 * Math.sin(seed * 3.1 + i * 2.3);
    pts.push([cx + Math.cos(a) * rx * w, cy + Math.sin(a) * ry * w]);
  }
  p.beginPath();
  smoothClosed(p, pts);
  return p;
}
function smoothClosed(p, pts) {
  const n = pts.length;
  const mid = (a, b) => [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
  const m0 = mid(pts[n - 1], pts[0]);
  p.moveTo(m0[0], m0[1]);
  for (let i = 0; i < n; i++) {
    const m = mid(pts[i], pts[(i + 1) % n]);
    p.quadTo(pts[i][0], pts[i][1], m[0], m[1]);
  }
  p.closePath();
}

// ---------------------------------------------------------------- tail
function tailPoints(pose) {
  const base = bodyPoint(pose, CAT.tailBase.x, CAT.tailBase.y);
  const n = 12, seg = 10.6;
  const d = clamp(pose.tail.down, 0, 1);
  const e = pose.tail.energy;
  const alertLift = Math.max(0, -(pose.headPitch || 0)) * 0.14;
  let a = lerp(Math.PI * 0.96 + alertLift, Math.PI * 0.68, d);
  const pts = [[base.x, base.y]];
  let x = base.x, y = base.y;
  for (let i = 0; i < n; i++) {
    const curve = i < 5 ? lerp(0.11, 0.08, d) : lerp(0.16, 0.22, d);
    const sway = Math.sin(pose.tail.phase - i * 0.52) * lerp(0.09, 0.03, d) * e * (0.35 + i / n);
    a += curve + sway;
    x += Math.cos(a) * seg; y += Math.sin(a) * seg;
    pts.push([x, y]);
  }
  return pts;
}
function polyPath(p, pts, from = 0, to = pts.length - 1) {
  p.beginPath().moveTo(pts[from][0], pts[from][1]);
  for (let i = from + 1; i < to; i++) {
    const mx = (pts[i][0] + pts[i + 1][0]) / 2, my = (pts[i][1] + pts[i + 1][1]) / 2;
    p.quadTo(pts[i][0], pts[i][1], mx, my);
  }
  p.lineTo(pts[to][0], pts[to][1]);
  return p;
}
function drawTail(p, pose, coat) {
  const pts = tailPoints(pose);
  const W = 15.5;
  const rim = furRim(coat);
  polyPath(p, pts).stroke(rim, W + 2.0, { alpha: 0.30 });
  polyPath(p, pts).stroke(coat.base, W);
  const tip = coat.points || (coat.patches && coat.id !== 'tortie' ? coat.patches[1] : null);
  if (tip) polyPath(p, pts, 5).stroke(tip, W);
  if (coat.points) polyPath(p, pts, 3, 6).stroke(mix(coat.base, coat.points, 0.5), W);
  if (coat.stripes) {
    for (const i of [3, 5, 7, 9]) {
      const [x0, y0] = pts[i], [x1, y1] = pts[i + 1];
      const a = Math.atan2(y1 - y0, x1 - x0) + Math.PI / 2;
      const r = W / 2 - 1;
      p.beginPath().moveTo(x0 - Math.cos(a) * r, y0 - Math.sin(a) * r).lineTo(x0 + Math.cos(a) * r, y0 + Math.sin(a) * r)
        .stroke(coat.stripes, 4.4, { alpha: 0.78 });
    }
  }
  if (coat.belly && coat.id === 'tuxedo') {
    polyPath(p, pts, pts.length - 2).stroke(coat.belly, W);
  }
}

// ---------------------------------------------------------------- keyboard
function drawKeyboard(p, pose, t, ink) {
  const tl = kbPoint(0, 0), tr = kbPoint(1, 0), bl = kbPoint(0, 1), br = kbPoint(1, 1);
  const top = [[tl.x, tl.y], [tr.x, tr.y], [br.x, br.y], [bl.x, bl.y]];
  const front = top.map(([x, y]) => [x, y + KB.depth]);
  p.beginPath().roundPoly(front.map(([x, y]) => [x, y + 3]), KB.caseR).fill('#000000', 0.14);
  p.beginPath().roundPoly(front, KB.caseR).fill(t.caseSide);
  p.beginPath().roundPoly(front, KB.caseR).stroke(ink, 1.5, { alpha: 0.55 });
  p.beginPath().roundPoly(top, KB.caseR).fill(t.case);
  p.beginPath().roundPoly(top, KB.caseR).stroke(ink, 1.4, { alpha: 0.45 });

  for (const k0 of KEYS) {
    const k = keyRect(k0, pose.mirrored);
    const lit = pose.keys.get(k.id) || 0;
    const sink = KB.pressDepth * Math.min(1, lit * 1.4);
    const capH = k.h - KB.capLip;
    p.beginPath().roundRect(k.x, k.y + KB.capLip * 0.6, k.w, capH, KB.keyR).fill(t.keyLip);
    let cap = ACCENT.has(k.id) ? t.keyAccent : MOD.has(k.id) ? t.keyMod : t.key;
    if (lit > 0) cap = mix(cap, t.keyLit, Math.min(1, lit));
    p.beginPath().roundRect(k.x, k.y + sink * 0.6, k.w, capH, KB.keyR).fill(cap);
    p.beginPath().roundRect(k.x, k.y + sink * 0.6, k.w, capH, KB.keyR).stroke(ink, 0.6, { alpha: 0.20 });
    if (lit > 0.05) {
      p.beginPath().roundRect(k.x - 1.4, k.y - 1.4 + sink * 0.6, k.w + 2.8, capH + 2.8, KB.keyR + 1.4).stroke(t.keyLit, 1.8, { alpha: 0.72 * lit });
    }
  }
}

// ---------------------------------------------------------------- mouse
function drawMouse(p, pose, t, ink) {
  const m = pose.mouse;
  const x = MOUSE.x + m.dx, y = MOUSE.y + m.dy;
  const rx = MOUSE.rx, ry = MOUSE.ry;
  p.beginPath().ellipse(x + 1, y + 5, rx + 1, ry - 2).fill('#000000', 0.12);
  p.beginPath().ellipse(x, y + 2.5, rx, ry).fill(t.mouseSide);
  p.beginPath().ellipse(x, y + 2.5, rx, ry).stroke(ink, 1.8, { alpha: 0.6 });
  p.beginPath().ellipse(x, y, rx, ry).fill(t.mouse);
  p.beginPath().ellipse(x, y, rx, ry).stroke(ink, 1.8, { alpha: 0.65 });
  p.save();
  p.beginPath().ellipse(x, y, rx, ry).clip();
  const leftSideX = pose.mirrored ? x : x - rx;
  const rightSideX = pose.mirrored ? x - rx : x;
  if (m.left > 0.01) p.beginPath().roundRect(leftSideX, y - ry, rx, ry * 0.85, 0).fill(t.mouseLit, m.left);
  if (m.right > 0.01) p.beginPath().roundRect(rightSideX, y - ry, rx, ry * 0.85, 0).fill(t.mouseLit, m.right);
  p.beginPath().moveTo(x - rx, y - ry * 0.15).quadTo(x, y - ry * 0.02, x + rx, y - ry * 0.15).stroke(ink, 1.1, { alpha: 0.25 });
  p.restore();
  p.beginPath().moveTo(x, y - ry).lineTo(x, y - ry * 0.15).stroke(ink, 1.2, { alpha: 0.45 });
  const wy = y - ry * 0.62;
  p.beginPath().roundRect(x - 3.0, wy - 5.2, 6.0, 10.4, 3.0).fill(m.middle > 0.01 ? mix('#5b5350', t.mouseLit, m.middle) : '#5b5350');
  p.save();
  p.beginPath().roundRect(x - 3.0, wy - 5.2, 6.0, 10.4, 3.0).clip();
  for (let i = -1; i <= 2; i++) {
    const ly = wy - 5.2 + ((((m.wheel * 12) % 4) + 4) % 4) + i * 4;
    p.beginPath().moveTo(x - 3.0, ly).lineTo(x + 3.0, ly).stroke('#2b2523', 1.0, { alpha: 0.8 });
  }
  p.restore();
}

// ---------------------------------------------------------------- front legs & paws
/**
 * Seamless feline front legs:
 * - At rest (away ~ 0): NO solid arm polygon cutting across the chest! Only the
 *   clean curved leg-crease lines descend into the resting paws, so the coat
 *   pattern (bib, tabby stripes, patches) flows uninterrupted down the chest.
 * - When reaching (away > 0): a smooth round-capped curved foreleg emerges
 *   organically from the leaning shoulder with a gentle elbow bend (no sharp
 *   notches or rubber-band sticks!).
 */
function drawArms(p, pose, coat) {
  const crease = furCrease(coat);
  const rim = furRim(coat);
  const armCol = coat.points ? mix(coat.base, coat.points, 0.45) : coat.base;

  for (const side of ['L', 'R']) {
    const s = side === 'L' ? -1 : 1;
    const shAnchor = side === 'L' ? CAT.shoulderL : CAT.shoulderR;
    const sh = bodyPoint(pose, shAnchor.x, shAnchor.y);
    const paw = pose.paws[side];
    const rest = PAW_REST[side];

    // How far this paw has lifted/moved away from its seated chest-rest position
    const restOffset = Math.hypot(paw.x - (rest.x + pose.bodyX * 0.25), paw.y - rest.y);
    const away = clamp((restOffset - 6) / 26, 0, 1);

    const px = paw.x;
    const py = paw.y - paw.lift * 10 + paw.press * 1.6;

    // Subtle organic curve from shoulder to paw
    const dx = px - sh.x;
    const dy = py - sh.y;
    const cx = sh.x + dx * 0.45 + s * lerp(2, 10, away);
    const cy = sh.y + dy * 0.58 + lerp(0, 7, away);

    // Draw seamless tapered foreleg emerging from the outer shoulder when reaching
    // (open at the shoulder end — NO round sausage cap or contour ring cutting across the chest!)
    const reachSh = bodyPoint(pose, shAnchor.x + s * lerp(0, 12, away), shAnchor.y + lerp(0, 6, away));
    const rdx = px - reachSh.x;
    const rdy = py - reachSh.y;
    const rcx = reachSh.x + rdx * 0.45 + s * lerp(2, 10, away);
    const rcy = reachSh.y + rdy * 0.58 + lerp(0, 7, away);

    if (away > 0.08) {
      const steps = 10;
      const topHalfW = 12.2;
      const botHalfW = 8.8;
      const lPts = [], rPts = [];
      for (let i = 0; i <= steps; i++) {
        const t = i / steps;
        const x = q(reachSh.x, rcx, px, t);
        const y = q(reachSh.y, rcy, py, t);
        const tdx = q(reachSh.x, rcx, px, Math.min(1, t + 0.01)) - q(reachSh.x, rcx, px, Math.max(0, t - 0.01));
        const tdy = q(reachSh.y, rcy, py, Math.min(1, t + 0.01)) - q(reachSh.y, rcy, py, Math.max(0, t - 0.01));
        const len = Math.hypot(tdx, tdy) || 1;
        const nx = -tdy / len, ny = tdx / len;
        const hw = lerp(topHalfW, botHalfW, t);
        lPts.push([x + nx * hw, y + ny * hw]);
        rPts.push([x - nx * hw, y - ny * hw]);
      }

      // Soft curved shoulder-to-wrist fill (rounded smoothly into shoulder)
      const fillAlpha = clamp(away * 1.6, 0, 1);
      p.beginPath().moveTo(lPts[0][0], lPts[0][1]);
      for (let i = 1; i <= steps; i++) p.lineTo(lPts[i][0], lPts[i][1]);
      for (let i = steps; i >= 0; i--) p.lineTo(rPts[i][0], rPts[i][1]);
      p.quadTo(reachSh.x, reachSh.y - 6, lPts[0][0], lPts[0][1]);
      p.closePath().fill(armCol, fillAlpha);

      if (coat.stripes) {
        for (const tt of [0.50, 0.70]) {
          const ax = q(reachSh.x, rcx, px, tt), ay = q(reachSh.y, rcy, py, tt);
          const tdx = q(reachSh.x, rcx, px, tt + 0.01) - ax, tdy = q(reachSh.y, rcy, py, tt + 0.01) - ay;
          const a = Math.atan2(tdy, tdx) + Math.PI / 2;
          const r = lerp(topHalfW, botHalfW, tt) - 1;
          p.beginPath().moveTo(ax - Math.cos(a) * r, ay - Math.sin(a) * r)
            .lineTo(ax + Math.cos(a) * r, ay + Math.sin(a) * r)
            .stroke(coat.stripes, 4.0, { alpha: 0.78 * away });
        }
      }

      // Clean open side crease lines (start at step 2 so shoulder blends organically with ZERO seam!)
      for (const edgePts of [lPts, rPts]) {
        p.beginPath().moveTo(edgePts[2][0], edgePts[2][1]);
        for (let i = 3; i <= steps; i++) p.lineTo(edgePts[i][0], edgePts[i][1]);
        p.stroke(crease, 1.6, { alpha: 0.65 * away });
      }
    }

    // Seated editorial leg-crease strokes (always crisp at rest, fade out cleanly when reaching far)
    const seatedAlpha = 1 - away * 0.85;
    if (seatedAlpha > 0.05) {
      const outerTop = bodyPoint(pose, shAnchor.x + s * 14, shAnchor.y + 8);
      const innerTop = bodyPoint(pose, shAnchor.x - s * 10, shAnchor.y + 10);
      const outerBot = { x: px + s * 9.5, y: py - 2 };
      const innerBot = { x: px - s * 9.5, y: py - 2 };
      p.beginPath()
        .moveTo(outerTop.x, outerTop.y)
        .quadTo((outerTop.x + outerBot.x) / 2 + s * 1.5, (outerTop.y + outerBot.y) / 2, outerBot.x, outerBot.y)
        .stroke(crease, 2.0, { alpha: 0.82 * seatedAlpha });
      p.beginPath()
        .moveTo(innerTop.x, innerTop.y)
        .quadTo((innerTop.x + innerBot.x) / 2 - s * 1.0, (innerTop.y + innerBot.y) / 2, innerBot.x, innerBot.y)
        .stroke(crease, 2.0, { alpha: 0.82 * seatedAlpha });
    }

    // Paw (soft rounded sock with gentle contact shadow)
    const sc = 1 + paw.lift * 0.08 - paw.press * 0.05;
    const prx = CAT.paw.rx * sc, pry = CAT.paw.ry * sc;
    if (paw.lift < 0.5) {
      p.beginPath().ellipse(px, py + pry * 0.42, prx * 0.92, pry * 0.52).fill('#000000', 0.09 * (1 - paw.lift * 2));
    }
    p.beginPath().ellipse(px, py, prx, pry).fill(coat.socks);
    p.beginPath().ellipse(px, py, prx, pry).stroke(rim, 1.2, { alpha: 0.45 });
  }
}
function q(a, b, c, t) { const u = 1 - t; return u * u * a + 2 * u * t * b + t * t * c; }

// ---------------------------------------------------------------- overlays
function drawOverlays(p, pose, t, ink) {
  if (pose.mirrored) { p.save(); p.translate(SCENE.w, 0); p.scale(-1, 1); }
  const mx = (x) => (pose.mirrored ? SCENE.w - x : x);

  for (const h of pose.hearts) drawHeart(p, mx(h.x), h.y, h.s, h.a, ink);
  for (const z of pose.zs) drawZ(p, mx(z.x), z.y, z.s, z.a, z.r, ink);
  if (pose.thought > 0.01) drawThought(p, mx(CX + 124), 36 + pose.thoughtBob, pose.thought, ink, t);
  for (const l of pose.labels) drawLabel(p, mx(l.x), l.y, l.text, l.s, l.a, t);
  if (pose.mirrored) p.restore();
}

function drawLabel(p, x, y, text, s, a, t) {
  if (a <= 0.01) return;
  p.save();
  p.multiplyAlpha(a);
  p.scaleAbout(s, s, x, y + 12);
  const w = Math.max(19, text.length * 7.2 + 10), h = 19;
  p.beginPath().roundRect(x - w / 2, y - h / 2, w, h, 6.5).stroke(t.bubbleInk, 2.8);
  p.beginPath().moveTo(x - 4, y + h / 2 - 0.5).lineTo(x, y + h / 2 + 4.5).lineTo(x + 4, y + h / 2 - 0.5).closePath().stroke(t.bubbleInk, 2.8);
  p.beginPath().roundRect(x - w / 2, y - h / 2, w, h, 6.5).fill(t.bubble);
  p.beginPath().moveTo(x - 4, y + h / 2 - 1).lineTo(x, y + h / 2 + 4.5).lineTo(x + 4, y + h / 2 - 1).closePath().fill(t.bubble);
  p.text(text, x, y + 0.5, { size: text.length > 2 ? 10 : 12, weight: 800, color: t.bubbleInk });
  p.restore();
}

function drawZ(p, x, y, s, a, r, ink) {
  if (a <= 0.01) return;
  p.save();
  p.multiplyAlpha(a);
  p.rotateAbout(r, x, y);
  const h = s / 2;
  const z = () => p.beginPath().moveTo(x - h, y - h).lineTo(x + h, y - h).lineTo(x - h, y + h).lineTo(x + h, y + h);
  z().stroke('#fffdf8', s * 0.22 + 4.5);
  z().stroke(ink, s * 0.22);
  p.restore();
}

function heartPath(p, x, y, s) {
  p.beginPath()
    .moveTo(x, y + s * 0.42)
    .bezierTo(x - s * 1.05, y - s * 0.2, x - s * 0.5, y - s * 1.0, x, y - s * 0.42)
    .bezierTo(x + s * 0.5, y - s * 1.0, x + s * 1.05, y - s * 0.2, x, y + s * 0.42)
    .closePath();
  return p;
}
function drawHeart(p, x, y, s, a, ink) {
  if (a <= 0.01) return;
  p.save();
  p.multiplyAlpha(a);
  heartPath(p, x, y, s).stroke(ink, 2.2);
  heartPath(p, x, y, s).fill('#ff7d97');
  p.beginPath().circle(x - s * 0.38, y - s * 0.45, s * 0.12).fill('#ffffff', 0.8);
  p.restore();
}

function drawThought(p, x, y, a, ink, t) {
  p.save();
  p.multiplyAlpha(a);
  const puffs = [[0, 0, 22], [-20, 5, 16], [20, 5, 16], [-10, -12, 15], [11, -12, 15]];
  for (const [dx, dy, r] of puffs) p.beginPath().circle(x + dx, y + dy, r).stroke(ink, 3.0, { alpha: 0.72 });
  p.beginPath().circle(x - 26, y + 36, 5.5).stroke(ink, 2.8, { alpha: 0.72 });
  p.beginPath().circle(x - 31, y + 52, 3.2).stroke(ink, 2.6, { alpha: 0.72 });
  for (const [dx, dy, r] of puffs) p.beginPath().circle(x + dx, y + dy, r).fill(t.bubble);
  p.beginPath().circle(x - 26, y + 36, 5.5).fill(t.bubble);
  p.beginPath().circle(x - 31, y + 52, 3.2).fill(t.bubble);
  const fx = x - 2, fy = y + 1;
  p.beginPath().moveTo(fx + 9, fy).lineTo(fx + 17, fy - 6).lineTo(fx + 17, fy + 6).closePath().fill('#6fa8dc');
  p.beginPath().ellipse(fx, fy, 11, 7).fill('#6fa8dc');
  p.beginPath().circle(fx - 5, fy - 1.5, 1.6).fill('#17110f');
  p.beginPath().moveTo(fx + 1, fy - 5).quadTo(fx + 3.5, fy, fx + 1, fy + 5).stroke('#3f7fb8', 1.2);
  p.restore();
}

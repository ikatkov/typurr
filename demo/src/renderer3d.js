// Flat-illustrated 3D WebGL renderer (Three.js) for Typurr.
// Combines the exact flat, lineless editorial aesthetic of design_preview.md
// (100% pure unlit colors, ultra-fine hairline whiskers, crisp delicate leg creases,
// whole cat + all 4 paws visible behind the keyboard) with a Blender-style
// 5-bone unified SkinnedMesh skeleton, torso compression/extension, and 2-bone IK forelegs.

import * as THREE from '../vendor/three.module.js';
import { SCENE, CX, MAT, KB, MOUSE, PAW_REST, KEYS } from './geometry.js';
import { ACCENT, MOD } from './keymap.js';
import { resolveCoat } from './coats.js';
import { mix, darken, lighten, luminance } from './painter.js';
import { keyRect } from './renderer.js';

const TAU = Math.PI * 2;
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const lerp = (a, b, t) => a + (b - a) * t;
const smoothstep = (e0, e1, x) => {
  const t = clamp((x - e0) / (e1 - e0), 0, 1);
  return t * t * (3 - 2 * t);
};

// Scene-to-3D world mapping: whole sitting cat + all 4 paws sit cleanly behind & above keyboard!
const DESK_CENTER_X = SCENE.w / 2; // 240
const CAT_X = (CX - DESK_CENTER_X) / 100; // -0.18
const CAT_Z = -0.56;
const DESK_Z_REF = 324;
const DESK_Z_SCALE = 54;
const CAT_TOTAL_H = 2.34;

// 5-bone Blender-style spine-neck-head heights (bind pose)
const BONE_Y = [0.0, 0.48, 1.04, 1.50, 1.86]; // pelvis, spine, chest, neck, head

function deskX(sx, mirrored = false) {
  const x = mirrored ? (SCENE.w - sx) : sx;
  return ((x - DESK_CENTER_X) / 100) * 0.84;
}
function deskZ(sy) {
  return (sy - DESK_Z_REF) / DESK_Z_SCALE;
}

function furCrease(coat) {
  const dark = luminance(coat.base) < 0.06;
  return dark ? lighten(coat.base, 0.28) : darken(coat.base, 0.46);
}

function pawOutlineColor(coat) {
  const dark = luminance(coat.base) < 0.06;
  return dark ? lighten(coat.base, 0.26) : darken(coat.base, 0.44);
}

// Fixed anatomical feline foreleg bone lengths (~56% of seated height — NO rubber-band stretching, cat leans to reach!)
const ARM_L1 = 0.66; // upper arm (humerus): shoulder -> elbow
const ARM_L2 = 0.68; // forearm (radius/ulna): elbow -> wrist
const ARM_MAX_REACH = (ARM_L1 + ARM_L2) * 0.99;

/** Clean tapered feline smash-leg radius: flares smoothly into shoulder, slim graceful taper straight down to wrist. */
function armRadius(t) {
  return 0.078 + 0.088 * Math.pow(1 - t, 1.35);
}

/** Tucked seated resting wrist bridge (stays smoothly inside torso up top, emerges cleanly into the solid paw!). */
function restArmRadius(t) {
  return lerp(0.046, 0.072, t);
}

/** True 2-bone foreleg centerline with a smooth C1 rounded bend right at the elbow joint. */
function eval2BoneArm(sh, elbow, wrist, t, out) {
  const f0 = 0.34, f1 = 0.66;
  if (t <= f0) {
    const u = t / 0.5;
    out.set(lerp(sh.x, elbow.x, u), lerp(sh.y, elbow.y, u), lerp(sh.z, elbow.z, u));
  } else if (t >= f1) {
    const u = (t - 0.5) / 0.5;
    out.set(lerp(elbow.x, wrist.x, u), lerp(elbow.y, wrist.y, u), lerp(elbow.z, wrist.z, u));
  } else {
    const u = (t - f0) / (f1 - f0);
    const om = 1 - u;
    const ax = lerp(sh.x, elbow.x, f0 / 0.5);
    const ay = lerp(sh.y, elbow.y, f0 / 0.5);
    const az = lerp(sh.z, elbow.z, f0 / 0.5);
    const bx = lerp(elbow.x, wrist.x, (f1 - 0.5) / 0.5);
    const by = lerp(elbow.y, wrist.y, (f1 - 0.5) / 0.5);
    const bz = lerp(elbow.z, wrist.z, (f1 - 0.5) / 0.5);
    out.set(
      om * om * ax + 2 * om * u * elbow.x + u * u * bx,
      om * om * ay + 2 * om * u * elbow.y + u * u * by,
      om * om * az + 2 * om * u * elbow.z + u * u * bz,
    );
  }
  return out;
}

function hexToThreeColor(hex) {
  return new THREE.Color(hex);
}
function hexToVec3(hex) {
  const c = new THREE.Color(hex);
  return new THREE.Vector3(c.r, c.g, c.b);
}

// ---------------------------------------------------------------- 2-bone analytic IK solver (feline foreleg)

const _ikDir = new THREE.Vector3();
const _ikSide = new THREE.Vector3();
const _ikUp = new THREE.Vector3();

function solve2BoneIK(shoulder, target, len1, len2, poleDir, outElbow) {
  _ikDir.subVectors(target, shoulder);
  const rawDist = _ikDir.length();
  const minDist = Math.abs(len1 - len2) + 0.04;
  const maxDist = (len1 + len2) * 0.992;
  const d = clamp(rawDist, minDist, maxDist);

  if (rawDist < 1e-5) _ikDir.set(0, -1, 0);
  else _ikDir.divideScalar(rawDist);

  const cosA = clamp((len1 * len1 + d * d - len2 * len2) / (2 * len1 * d), -1, 1);
  const sinA = Math.sqrt(Math.max(0, 1 - cosA * cosA));

  _ikUp.copy(poleDir).addScaledVector(_ikDir, -poleDir.dot(_ikDir));
  if (_ikUp.lengthSq() < 1e-6) {
    _ikSide.set(0, 0, -1);
    _ikUp.crossVectors(_ikDir, _ikSide);
  }
  _ikUp.normalize();

  outElbow.copy(shoulder)
    .addScaledVector(_ikDir, len1 * cosA)
    .addScaledVector(_ikUp, len1 * sinA);
  return outElbow;
}

// ---------------------------------------------------------------- pure flat-illustrated coat textures

function drawBlob2D(ctx, cx, cy, rx, ry, seed) {
  const n = 7;
  const pts = [];
  for (let i = 0; i < n; i++) {
    const a = (i / n) * TAU;
    const w = 1 + 0.16 * Math.sin(seed * 3.1 + i * 2.3);
    pts.push([cx + Math.cos(a) * rx * w, cy + Math.sin(a) * ry * w]);
  }
  const mid = (a, b) => [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
  const m0 = mid(pts[n - 1], pts[0]);
  ctx.beginPath();
  ctx.moveTo(m0[0], m0[1]);
  for (let i = 0; i < n; i++) {
    const m = mid(pts[i], pts[(i + 1) % n]);
    ctx.quadraticCurveTo(pts[i][0], pts[i][1], m[0], m[1]);
  }
  ctx.closePath();
}

/**
 * ONE pure-flat editorial UV texture (1024x1024) for the unified skinned cat mesh.
 * Zero 3D shading gradients — crisp flat colors matching design_preview.md!
 */
function makeUnifiedCatTexture(coat) {
  const W = 1024, H = 1024;
  const c = document.createElement('canvas');
  c.width = W; c.height = H;
  const ctx = c.getContext('2d');
  const yToPy = (worldY) => H * (1 - worldY / CAT_TOTAL_H);

  ctx.fillStyle = coat.base;
  ctx.fillRect(0, 0, W, H);

  if (coat.patches) {
    const [a, b] = coat.patches;
    if (coat.id === 'tortie') {
      ctx.fillStyle = a;
      drawBlob2D(ctx, W * 0.41, yToPy(2.04), 92, 74, 0.9); ctx.fill();
      drawBlob2D(ctx, W * 0.60, yToPy(1.66), 72, 54, 2.2); ctx.fill();
      drawBlob2D(ctx, W * 0.37, yToPy(1.06), 118, 96, 0.4); ctx.fill();
      drawBlob2D(ctx, W * 0.63, yToPy(0.64), 108, 92, 1.3); ctx.fill();
      ctx.fillStyle = b;
      drawBlob2D(ctx, W * 0.56, yToPy(2.14), 52, 40, 1.4); ctx.fill();
      drawBlob2D(ctx, W * 0.47, yToPy(0.46), 78, 58, 2.1); ctx.fill();
      drawBlob2D(ctx, W * 0.56, yToPy(1.30), 62, 46, 0.2); ctx.fill();
    } else {
      ctx.fillStyle = a;
      drawBlob2D(ctx, W * 0.39, yToPy(2.04), 100, 74, 0.5); ctx.fill();
      drawBlob2D(ctx, W * 0.36, yToPy(0.84), 120, 108, 0.3); ctx.fill();
      drawBlob2D(ctx, W * 0.60, yToPy(1.38), 64, 46, 2.0); ctx.fill();
      ctx.fillStyle = b;
      drawBlob2D(ctx, W * 0.61, yToPy(2.06), 88, 68, 1.7); ctx.fill();
      drawBlob2D(ctx, W * 0.64, yToPy(0.48), 116, 114, 1.1); ctx.fill();
    }
  }

  if (coat.stripes) {
    ctx.strokeStyle = coat.stripes;
    ctx.lineCap = 'round';
    ctx.globalAlpha = 0.85;

    for (const [dx, topY, botY] of [[-0.026, 2.20, 2.05], [0, 2.23, 2.03], [0.026, 2.20, 2.05]]) {
      ctx.lineWidth = 13;
      ctx.beginPath();
      ctx.moveTo(W * (0.5 + dx), yToPy(topY));
      ctx.lineTo(W * (0.5 + dx * 0.8), yToPy(botY));
      ctx.stroke();
    }

    for (const s of [-1, 1]) {
      ctx.lineWidth = 11;
      ctx.beginPath();
      ctx.moveTo(W * (0.5 + s * 0.21), yToPy(1.86));
      ctx.quadraticCurveTo(W * (0.5 + s * 0.16), yToPy(1.87), W * (0.5 + s * 0.12), yToPy(1.82));
      ctx.stroke();
      ctx.beginPath();
      ctx.moveTo(W * (0.5 + s * 0.20), yToPy(1.75));
      ctx.quadraticCurveTo(W * (0.5 + s * 0.15), yToPy(1.76), W * (0.5 + s * 0.12), yToPy(1.71));
      ctx.stroke();
    }

    for (let i = 0; i < 5; i++) {
      const wy = 1.24 - i * 0.23;
      const py = yToPy(wy);
      for (const s of [-1, 1]) {
        ctx.lineWidth = 17;
        ctx.beginPath();
        ctx.moveTo(W * (0.5 + s * 0.28), py + 12);
        ctx.quadraticCurveTo(W * (0.5 + s * 0.20), py - 8, W * (0.5 + s * (0.12 - i * 0.004)), py + 8);
        ctx.stroke();
      }
    }
    ctx.globalAlpha = 1;
  }

  // Sleek tuxedo/tabby chin -> slender tuxedo bib flowing continuously between the two front legs (ZERO shelf step!)
  if (coat.belly) {
    ctx.fillStyle = coat.belly;
    const nosePy = yToPy(1.81);
    const chinPy = yToPy(1.56);
    const neckPy = yToPy(1.30);
    const chestPy = yToPy(0.96);
    const midPy = yToPy(0.54);
    const botPy = yToPy(0.10);

    ctx.beginPath();
    ctx.moveTo(W * 0.5, nosePy);
    ctx.bezierCurveTo(W * 0.534, nosePy, W * 0.552, chinPy - 22, W * 0.538, chinPy);
    ctx.bezierCurveTo(W * 0.526, neckPy, W * 0.514, chestPy, W * 0.516, midPy);
    ctx.bezierCurveTo(W * 0.518, midPy + 70, W * 0.520, botPy, W * 0.521, botPy);
    ctx.quadraticCurveTo(W * 0.5, yToPy(0.01), W * 0.479, botPy);
    ctx.bezierCurveTo(W * 0.480, botPy, W * 0.482, midPy + 70, W * 0.484, midPy);
    ctx.bezierCurveTo(W * 0.486, chestPy, W * 0.474, neckPy, W * 0.462, chinPy);
    ctx.bezierCurveTo(W * 0.448, chinPy - 22, W * 0.466, nosePy, W * 0.5, nosePy);
    ctx.closePath();
    ctx.fill();

    if (coat.blaze) {
      ctx.beginPath();
      ctx.moveTo(W * 0.482, nosePy + 10);
      ctx.bezierCurveTo(W * 0.487, yToPy(1.96), W * 0.493, yToPy(2.12), W * 0.5, yToPy(2.26));
      ctx.bezierCurveTo(W * 0.507, yToPy(2.12), W * 0.513, yToPy(1.96), W * 0.518, nosePy + 10);
      ctx.closePath();
      ctx.fill();
    }
  }

  if (coat.points) {
    const maskY = yToPy(1.88);
    const g = ctx.createRadialGradient(W * 0.5, maskY, 24, W * 0.5, maskY, 175);
    g.addColorStop(0, coat.points);
    g.addColorStop(0.45, coat.points);
    g.addColorStop(0.76, mix(coat.points, coat.base, 0.55));
    g.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.globalAlpha = 0.94;
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, W, H * 0.48);

    const hg = ctx.createRadialGradient(W * 0.5, H * 1.04, 20, W * 0.5, H * 1.04, H * 0.36);
    hg.addColorStop(0, coat.points);
    hg.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.globalAlpha = 0.28;
    ctx.fillStyle = hg;
    ctx.fillRect(0, H * 0.55, W, H * 0.45);
    ctx.globalAlpha = 1;
  }

  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.anisotropy = 4;
  return tex;
}

function makeArmTexture(coat) {
  const W = 256, H = 64;
  const c = document.createElement('canvas');
  c.width = W; c.height = H;
  const ctx = c.getContext('2d');

  const armCol = coat.points ? mix(coat.base, coat.points, 0.45) : coat.base;
  ctx.fillStyle = armCol;
  ctx.fillRect(0, 0, W, H);

  if (coat.points) {
    const g = ctx.createLinearGradient(0, 0, W, 0);
    g.addColorStop(0, coat.base);
    g.addColorStop(0.32, coat.base);
    g.addColorStop(0.68, armCol);
    g.addColorStop(1, coat.points);
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, W, H);
  }

  if (coat.stripes) {
    ctx.fillStyle = coat.stripes;
    ctx.globalAlpha = 0.78;
    for (const t of [0.36, 0.56, 0.74]) {
      ctx.fillRect(W * t, 0, W * 0.065, H);
    }
    ctx.globalAlpha = 1;
  }

  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

function makeTailTexture(coat) {
  const W = 256, H = 64;
  const c = document.createElement('canvas');
  c.width = W; c.height = H;
  const ctx = c.getContext('2d');

  ctx.fillStyle = coat.base;
  ctx.fillRect(0, 0, W, H);

  const tip = coat.points || (coat.patches && coat.id !== 'tortie' ? coat.patches[1] : null);
  if (coat.points) {
    const g = ctx.createLinearGradient(W * 0.2, 0, W * 0.72, 0);
    g.addColorStop(0, coat.base);
    g.addColorStop(1, coat.points);
    ctx.fillStyle = g;
    ctx.fillRect(W * 0.2, 0, W * 0.8, H);
  } else if (tip) {
    ctx.fillStyle = tip;
    ctx.fillRect(W * 0.42, 0, W * 0.58, H);
  }

  if (coat.stripes) {
    ctx.fillStyle = coat.stripes;
    ctx.globalAlpha = 0.8;
    for (const t of [0.22, 0.38, 0.54, 0.70, 0.84]) {
      ctx.fillRect(W * t, 0, W * 0.06, H);
    }
    ctx.globalAlpha = 1;
  }

  if (coat.belly && coat.id === 'tuxedo') {
    ctx.fillStyle = coat.belly;
    ctx.fillRect(W * 0.80, 0, W * 0.20, H);
  }

  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

function makeMatTexture(theme) {
  const W = 1024, H = 256;
  const c = document.createElement('canvas');
  c.width = W; c.height = H;
  const ctx = c.getContext('2d');

  ctx.fillStyle = theme.mat;
  ctx.fillRect(0, 0, W, H);

  const inset = 16;
  ctx.strokeStyle = theme.matStitch;
  ctx.globalAlpha = 0.72;
  ctx.lineWidth = 3.5;
  ctx.setLineDash([12, 10]);
  ctx.beginPath();
  ctx.roundRect(inset, inset, W - inset * 2, H - inset * 2, 38);
  ctx.stroke();

  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.anisotropy = 4;
  return tex;
}

// ---------------------------------------------------------------- pure flat hand-drawn almond eye shader

const EYE_VERT = `
  varying vec2 vUv;
  void main() {
    vUv = uv;
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
  }
`;

const EYE_FRAG = `
  uniform vec3 uIris;
  uniform vec3 uLid;
  uniform vec3 uInk;
  uniform vec2 uPupil;
  uniform float uPupilRound;
  uniform float uOpen;
  uniform float uSquint;
  uniform float uSleep;
  uniform float uWide;
  uniform float uSide;
  varying vec2 vUv;

  void main() {
    vec2 p = (vUv - 0.5) * 2.0;
    float tilt = -uSide * 0.05;
    float cs = cos(tilt), sn = sin(tilt);
    vec2 q = vec2(p.x * cs - p.y * sn, p.x * sn + p.y * cs);

    float closedArc = max(uSquint, uSleep);
    if (closedArc > 0.5 || uOpen < 0.05) {
      float curveSign = uSquint > 0.5 ? -1.0 : 1.0;
      float archY = curveSign * (0.28 * (q.x * q.x) - 0.14);
      float nx = q.x / 0.82;
      float taper = pow(max(0.0, 1.0 - nx * nx), 0.68);
      float halfW = 0.095 * taper;
      float dLine = abs(q.y - archY);
      float stroke = (1.0 - smoothstep(halfW, halfW + 0.036, dLine)) * smoothstep(0.84, 0.72, abs(q.x));
      if (stroke < 0.01) discard;
      gl_FragColor = vec4(uIris, stroke);
      return;
    }

    // Crisp flat 2D wide-oval graphic cat eye (aspect ~1.22, matching example proportions!)
    float scale = mix(1.0, 1.06, uWide);
    vec2 ap = q / (vec2(0.84, 0.72) * scale);
    ap.y /= max(0.45, 1.0 - 0.05 * ap.x * ap.x);
    float eyeDist = length(ap) - 1.0;
    float eyeMask = 1.0 - smoothstep(-0.042, 0.042, eyeDist);
    if (eyeMask < 0.01) discard;

    // 100% pure flat solid iris color (reads hand-drawn, never like a 3D glass sphere)
    vec3 col = uIris;

    float pr = mix(uPupilRound, 0.0, uWide);
    float rx = mix(0.18, 0.52, pr);
    float ry = mix(0.66, 0.70, pr);
    if (uWide > 0.5) { rx = 0.28; ry = 0.34; }
    vec2 pp = (q - vec2(uPupil.x * 0.26, -uPupil.y * 0.20)) / vec2(rx, ry);
    float pupilMask = 1.0 - smoothstep(0.90, 1.04, length(pp));
    col = mix(col, vec3(0.06, 0.05, 0.045), pupilMask);

    // Clean flat fur-colored upper eyelid during blinks & squint onset (zero bright visor bar!)
    float shut = max(1.0 - clamp(uOpen, 0.0, 1.0), clamp(uSquint * 1.9, 0.0, 1.0));
    if (shut > 0.01) {
      float lidY = mix(0.84, -0.78, shut) - 0.10 * q.x * q.x * shut;
      float lidMask = smoothstep(lidY - 0.05, lidY + 0.05, q.y);
      col = mix(col, uLid, lidMask);
    }

    gl_FragColor = vec4(col, eyeMask);
  }
`;

// ---------------------------------------------------------------- hand-drawn illustration post-process filter

const POST_VERT = `
  varying vec2 vUv;
  void main() {
    vUv = uv;
    gl_Position = vec4(position.xy, 0.0, 1.0);
  }
`;

const POST_FRAG = `
  uniform sampler2D tDiffuse;
  uniform vec2 uResolution;
  varying vec2 vUv;

  float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
  }

  float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
  }

  float fbm(vec2 p) {
    return vnoise(p) * 0.65 + vnoise(p * 2.07 + 13.4) * 0.35;
  }

  void main() {
    vec2 px = 1.0 / max(uResolution, vec2(1.0));

    // Gentle organic hand-drawn ink wobble (static in screen space -> zero distracting boil!)
    vec2 wCoord = vUv * uResolution * 0.032;
    vec2 wobble = (vec2(fbm(wCoord), fbm(wCoord + vec2(19.7, 7.3))) - 0.5) * 1.15 * px;

    // Detect edges so interior flat fills stay rock-clean while silhouettes get subtle hand-inked irregularity
    vec4 c0 = texture2D(tDiffuse, vUv);
    vec4 cL = texture2D(tDiffuse, vUv - vec2(px.x * 1.4, 0.0));
    vec4 cR = texture2D(tDiffuse, vUv + vec2(px.x * 1.4, 0.0));
    vec4 cU = texture2D(tDiffuse, vUv + vec2(0.0, px.y * 1.4));
    vec4 cD = texture2D(tDiffuse, vUv - vec2(0.0, px.y * 1.4));
    float edge = length(cR - cL) + length(cU - cD);
    float edgeMask = smoothstep(0.04, 0.30, edge);

    vec4 col = texture2D(tDiffuse, vUv + wobble * (0.25 + 0.75 * edgeMask));
    if (col.a < 0.004) {
      gl_FragColor = vec4(0.0);
      return;
    }

    // Convert linear render-target color to sRGB, then apply multiplicative warm paper grain (velvety on dark fur & pupils!)
    vec3 srgb = pow(max(col.rgb, vec3(0.0)), vec3(1.0 / 2.2));
    float grain = (vnoise(vUv * uResolution * 0.42) - 0.5) * 0.026;
    float aEdge = abs(cR.a - cL.a) + abs(cU.a - cD.a);
    float inkKiss = smoothstep(0.15, 0.85, aEdge) * 0.04;

    vec3 rgb = clamp(srgb * (1.0 + grain) - vec3(inkKiss * col.a), 0.0, 1.0);
    gl_FragColor = vec4(rgb, col.a);
  }
`;

// ---------------------------------------------------------------- unified skinned cat geometry builder

/**
 * Exact sleek tall sitting-cat profile matching design_preview.md (NO peanut waist pinch!):
 * flows continuously from soft seated haunches up a gentle tapering pear torso into soft
 * cheeks and domed crown, bound cleanly to our 5-bone Blender-style skeleton.
 */
const CAT_PROFILE = [
  [0.00, 0.00, 0.00, 0.00],
  [0.02, 0.40, 0.32, 0.00],
  [0.18, 0.53, 0.42, 0.00], // rounded sitting base tucked neatly above paws
  [0.48, 0.62, 0.48, 0.00], // lower haunch curving softly inward
  [0.82, 0.66, 0.51, 0.00], // widest soft belly (~1.18x head width, matching example!)
  [1.16, 0.60, 0.48, 0.01], // mid chest
  [1.44, 0.51, 0.43, 0.02], // upper chest
  [1.64, 0.50, 0.42, 0.03], // gentle continuous kitten neck (~0.88x head width)
  [1.84, 0.57, 0.47, 0.04], // full soft cheeks
  [2.00, 0.56, 0.46, 0.04], // eye level (headW = 1.12)
  [2.16, 0.49, 0.41, 0.02], // forehead / ear base
  [2.26, 0.35, 0.30, 0.00], // soft domed crown
  [2.31, 0.20, 0.17, -0.01],
  [2.34, 0.00, 0.00, -0.01],
];

function sampleProfileT(t) {
  const f = clamp(t, 0, 1) * (CAT_PROFILE.length - 1);
  const i1 = Math.min(CAT_PROFILE.length - 1, Math.floor(f));
  const i0 = Math.max(0, i1 - 1);
  const i2 = Math.min(CAT_PROFILE.length - 1, i1 + 1);
  const i3 = Math.min(CAT_PROFILE.length - 1, i1 + 2);
  const u = f - i1;
  const cm = (p0, p1, p2, p3) => {
    const u2 = u * u, u3 = u2 * u;
    return 0.5 * ((2 * p1) + (-p0 + p2) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u2 + (-p0 + 3 * p1 - 3 * p2 + p3) * u3);
  };
  const y = lerp(CAT_PROFILE[i1][0], CAT_PROFILE[i2][0], u);
  const rx = Math.max(0, cm(CAT_PROFILE[i0][1], CAT_PROFILE[i1][1], CAT_PROFILE[i2][1], CAT_PROFILE[i3][1]));
  const rz = Math.max(0, cm(CAT_PROFILE[i0][2], CAT_PROFILE[i1][2], CAT_PROFILE[i2][2], CAT_PROFILE[i3][2]));
  const zo = cm(CAT_PROFILE[i0][3], CAT_PROFILE[i1][3], CAT_PROFILE[i2][3], CAT_PROFILE[i3][3]);
  return [y, rx, rz, zo];
}

/** Exact (rx, rz, zo) lookup at any worldY so eyes/nose/blush/whiskers conform flush to the head skin! */
function sampleProfileAtY(targetY) {
  const y = clamp(targetY, 0, CAT_TOTAL_H);
  let i1 = 0;
  for (let i = 0; i < CAT_PROFILE.length - 1; i++) {
    if (y >= CAT_PROFILE[i][0] && y <= CAT_PROFILE[i + 1][0]) { i1 = i; break; }
  }
  const y0 = CAT_PROFILE[i1][0], y1 = CAT_PROFILE[i1 + 1][0];
  const u = y1 > y0 ? (y - y0) / (y1 - y0) : 0;
  const t = (i1 + u) / (CAT_PROFILE.length - 1);
  return sampleProfileT(t);
}

/** Project a point (ang, worldY) directly onto the head surface in headBone-local coordinates. */
function headSurfacePoint(ang, worldY, outOffset = 0.006) {
  const [, rx, rz, zo] = sampleProfileAtY(worldY);
  const sA = Math.sin(ang), cA = Math.cos(ang);
  const nx = rx > 1e-4 ? sA / rx : sA;
  const nz = rz > 1e-4 ? cA / rz : cA;
  const nLen = Math.hypot(nx, nz) || 1;
  return [
    rx * sA + (nx / nLen) * outOffset,
    worldY - BONE_Y[4],
    zo + rz * cA + (nz / nLen) * outOffset,
  ];
}

function buildUnifiedSkinnedCatGeometry() {
  const ringCount = 44;
  const radialSegs = 44;

  const vertCount = (ringCount + 1) * (radialSegs + 1);
  const positions = new Float32Array(vertCount * 3);
  const uvs = new Float32Array(vertCount * 2);
  const skinIndices = new Uint16Array(vertCount * 4);
  const skinWeights = new Float32Array(vertCount * 4);
  const indices = [];

  for (let r = 0; r <= ringCount; r++) {
    const t = r / ringCount;
    const [y, rx, rz, zo] = r === 0 ? CAT_PROFILE[0] : r === ringCount ? CAT_PROFILE[CAT_PROFILE.length - 1] : sampleProfileT(t);

    const w = [0, 0, 0, 0, 0];
    if (y <= 0.10) {
      w[0] = 1;
    } else if (y >= 1.76) {
      w[4] = 1;
    } else {
      const sigmas = [0.36, 0.42, 0.40, 0.28, 0.30];
      for (let b = 0; b < 5; b++) {
        const dy = (y - BONE_Y[b]) / sigmas[b];
        w[b] = Math.exp(-0.5 * dy * dy);
      }
      const baseLock = 1 - smoothstep(0.08, 0.26, y);
      const headLock = smoothstep(1.58, 1.76, y);
      for (let b = 0; b < 5; b++) w[b] *= (1 - baseLock) * (1 - headLock);
      w[0] += baseLock;
      w[4] += headLock;
    }

    const pairs = w.map((val, idx) => [idx, val]).sort((a, b) => b[1] - a[1]).slice(0, 4);
    const sum = pairs.reduce((s, p) => s + p[1], 0) || 1;

    const vUv = y / CAT_TOTAL_H;
    for (let s = 0; s <= radialSegs; s++) {
      const u = s / radialSegs;
      const ang = (u - 0.5) * TAU;
      const idx = r * (radialSegs + 1) + s;
      positions[idx * 3] = rx * Math.sin(ang);
      positions[idx * 3 + 1] = y;
      positions[idx * 3 + 2] = rz * Math.cos(ang) + zo;
      uvs[idx * 2] = u;
      uvs[idx * 2 + 1] = vUv;
      for (let k = 0; k < 4; k++) {
        skinIndices[idx * 4 + k] = pairs[k][0];
        skinWeights[idx * 4 + k] = pairs[k][1] / sum;
      }
    }
  }

  const stride = radialSegs + 1;
  for (let r = 0; r < ringCount; r++) {
    for (let s = 0; s < radialSegs; s++) {
      const a = r * stride + s;
      const b = (r + 1) * stride + s;
      const c = (r + 1) * stride + s + 1;
      const d = r * stride + s + 1;
      indices.push(a, d, b, b, d, c);
    }
  }

  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.BufferAttribute(positions, 3));
  geo.setAttribute('uv', new THREE.BufferAttribute(uvs, 2));
  geo.setAttribute('skinIndex', new THREE.Uint16BufferAttribute(skinIndices, 4));
  geo.setAttribute('skinWeight', new THREE.Float32BufferAttribute(skinWeights, 4));
  geo.setIndex(indices);
  return geo;
}

function buildEarShape(scale = 1.0) {
  const s = new THREE.Shape();
  // Cute wide-based kitten ear (earH ~0.15 headW — exact match to example!)
  s.moveTo(-0.20 * scale, -0.08 * scale);
  s.bezierCurveTo(-0.19 * scale, 0.14 * scale, -0.08 * scale, 0.36 * scale, 0.02 * scale, 0.37 * scale);
  s.bezierCurveTo(0.11 * scale, 0.36 * scale, 0.19 * scale, 0.14 * scale, 0.20 * scale, -0.08 * scale);
  s.closePath();
  return s;
}

/** Ultra-thin flat hand-drawn ear silhouette (NO bulky 3D prism bevels!). */
function buildEarGeometry() {
  const geo = new THREE.ExtrudeGeometry(buildEarShape(1.0), {
    depth: 0.016,
    bevelEnabled: false,
    curveSegments: 28,
  });
  geo.translate(0, 0, -0.008);
  return geo;
}

function buildInnerEarGeometry() {
  const geo = new THREE.ShapeGeometry(buildEarShape(0.62), 24);
  geo.translate(0.008, 0.035, 0.011);
  return geo;
}

/** Surface-conformed eye patch glued 0.004 units directly onto the front head face (big wide-set ovals matching example!). */
function buildConformedEyePatch(side) {
  const segX = 12, segY = 10;
  const centerAng = side * 0.425;
  const centerWorldY = 1.98;
  const halfAng = 0.340;
  const halfY = 0.175;

  const vertCount = (segY + 1) * (segX + 1);
  const positions = new Float32Array(vertCount * 3);
  const uvs = new Float32Array(vertCount * 2);
  const indices = [];

  for (let r = 0; r <= segY; r++) {
    const v = r / segY;
    const worldY = centerWorldY + (v - 0.5) * 2 * halfY;
    for (let c = 0; c <= segX; c++) {
      const u = c / segX;
      const ang = centerAng + (u - 0.5) * 2 * halfAng;
      const [px, py, pz] = headSurfacePoint(ang, worldY, 0.004);
      const idx = r * (segX + 1) + c;
      positions[idx * 3] = px;
      positions[idx * 3 + 1] = py;
      positions[idx * 3 + 2] = pz;
      uvs[idx * 2] = u;
      uvs[idx * 2 + 1] = v;
    }
  }
  const stride = segX + 1;
  for (let r = 0; r < segY; r++) {
    for (let c = 0; c < segX; c++) {
      const a = r * stride + c;
      const d = r * stride + c + 1;
      const b = (r + 1) * stride + c;
      const c2 = (r + 1) * stride + c + 1;
      indices.push(a, d, b, b, d, c2);
    }
  }
  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.BufferAttribute(positions, 3));
  geo.setAttribute('uv', new THREE.BufferAttribute(uvs, 2));
  geo.setIndex(indices);
  return geo;
}

/** Surface-conformed oval patch glued directly to the head skin (used for blush & startled mouth). */
function buildConformedOvalPatch(centerAng, centerWorldY, angRx, yRy, outOffset = 0.005, segs = 20) {
  const positions = [];
  const indices = [];
  const [cx, cy, cz] = headSurfacePoint(centerAng, centerWorldY, outOffset);
  positions.push(cx, cy, cz);
  for (let i = 0; i <= segs; i++) {
    const a = (i / segs) * TAU;
    const [px, py, pz] = headSurfacePoint(centerAng + Math.cos(a) * angRx, centerWorldY + Math.sin(a) * yRy, outOffset);
    positions.push(px, py, pz);
  }
  for (let i = 0; i < segs; i++) {
    indices.push(0, i + 1, i + 2);
  }
  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3));
  geo.setIndex(indices);
  return geo;
}

/** Surface-conformed understated tiny feline nose glued directly onto the muzzle skin. */
function buildConformedNoseGeometry() {
  const shape = new THREE.Shape();
  shape.moveTo(-0.042, 0.019);
  shape.quadraticCurveTo(0, 0.032, 0.042, 0.019);
  shape.quadraticCurveTo(0.016, -0.026, 0, -0.026);
  shape.quadraticCurveTo(-0.016, -0.026, -0.042, 0.019);
  const geo = new THREE.ShapeGeometry(shape, 10);
  const pos = geo.attributes.position;
  for (let i = 0; i < pos.count; i++) {
    const lx = pos.getX(i), ly = pos.getY(i);
    const worldY = 1.805 + ly;
    const [, rx] = sampleProfileAtY(worldY);
    const ang = Math.asin(clamp(lx / Math.max(0.1, rx), -0.95, 0.95));
    const [px, py, pz] = headSurfacePoint(ang, worldY, 0.007);
    pos.setXYZ(i, px, py, pz);
  }
  return geo;
}

function makeRoundedRectShape(w, h, r) {
  const hw = w / 2, hh = h / 2;
  const rr = Math.min(r, hw, hh);
  const s = new THREE.Shape();
  s.moveTo(-hw + rr, -hh);
  s.lineTo(hw - rr, -hh);
  s.quadraticCurveTo(hw, -hh, hw, -hh + rr);
  s.lineTo(hw, hh - rr);
  s.quadraticCurveTo(hw, hh, hw - rr, hh);
  s.lineTo(-hw + rr, hh);
  s.quadraticCurveTo(-hw, hh, -hw, hh - rr);
  s.lineTo(-hw, -hh + rr);
  s.quadraticCurveTo(-hw, -hh, -hw + rr, -hh);
  return s;
}

/** Pre-allocated tapered spline tube updated in-place every frame (zero GC!). */
function createDynamicTube(segments, radialSegs, radiusFn) {
  const vertCount = (segments + 1) * (radialSegs + 1);
  const positions = new Float32Array(vertCount * 3);
  const uvs = new Float32Array(vertCount * 2);
  const indices = [];

  for (let i = 0; i <= segments; i++) {
    const u = i / segments;
    for (let j = 0; j <= radialSegs; j++) {
      const idx = i * (radialSegs + 1) + j;
      uvs[idx * 2] = u;
      uvs[idx * 2 + 1] = j / radialSegs;
    }
  }
  for (let i = 0; i < segments; i++) {
    for (let j = 0; j < radialSegs; j++) {
      const a = i * (radialSegs + 1) + j;
      const b = (i + 1) * (radialSegs + 1) + j;
      const c = (i + 1) * (radialSegs + 1) + (j + 1);
      const d = i * (radialSegs + 1) + (j + 1);
      indices.push(a, d, b, b, d, c);
    }
  }

  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.BufferAttribute(positions, 3));
  geo.setAttribute('uv', new THREE.BufferAttribute(uvs, 2));
  geo.setIndex(indices);

  const p = new THREE.Vector3();
  const prevP = new THREE.Vector3();
  const nextP = new THREE.Vector3();
  const tang = new THREE.Vector3();
  const norm = new THREE.Vector3();
  const binorm = new THREE.Vector3();
  const refUp = new THREE.Vector3(0, 0, 1);

  function update(evalPoint, customRadiusFn = null) {
    const rFn = customRadiusFn || radiusFn;
    const posAttr = geo.attributes.position;
    for (let i = 0; i <= segments; i++) {
      const t = i / segments;
      evalPoint(t, p);
      evalPoint(Math.max(0, t - 0.02), prevP);
      evalPoint(Math.min(1, t + 0.02), nextP);
      tang.subVectors(nextP, prevP);
      if (tang.lengthSq() < 1e-8) tang.set(0, -1, 0);
      tang.normalize();

      if (Math.abs(tang.z) > 0.92) refUp.set(1, 0, 0);
      else refUp.set(0, 0, 1);

      norm.crossVectors(tang, refUp).normalize();
      binorm.crossVectors(tang, norm).normalize();

      const r = rFn(t);
      for (let j = 0; j <= radialSegs; j++) {
        const ang = (j / radialSegs) * TAU;
        const cA = Math.cos(ang), sA = Math.sin(ang);
        const idx = i * (radialSegs + 1) + j;
        posAttr.setXYZ(
          idx,
          p.x + (norm.x * cA + binorm.x * sA) * r,
          p.y + (norm.y * cA + binorm.y * sA) * r,
          p.z + (norm.z * cA + binorm.z * sA) * r,
        );
      }
    }
    posAttr.needsUpdate = true;
    geo.computeBoundingSphere();
  }

  return { geo, update };
}

// ---------------------------------------------------------------- main 3D flat-illustrated renderer class

export class CatRenderer3D {
  constructor(canvas, overlayCanvas) {
    this.canvas = canvas;
    this.overlayCanvas = overlayCanvas || null;
    this.overlayCtx = overlayCanvas ? overlayCanvas.getContext('2d') : null;

    this.renderer = new THREE.WebGLRenderer({
      canvas,
      alpha: true,
      antialias: true,
      powerPreference: 'high-performance',
      preserveDrawingBuffer: true,
    });
    this.renderer.setClearColor(0x000000, 0);
    this.renderer.outputColorSpace = THREE.SRGBColorSpace;

    this.scene = new THREE.Scene();

    // Telephoto 2.5D editorial camera (fov 13.3°): flattens 3D perspective distortion into crisp hand-drawn 2D projection!
    this.camera = new THREE.PerspectiveCamera(13.3, SCENE.w / SCENE.h, 0.5, 60);
    this.camera.position.set(0, 5.22, 16.33);
    this.camera.lookAt(0, 1.06, 0.12);

    this.root = new THREE.Group();
    this.scene.add(this.root);

    // Hand-drawn illustration GPU post-process pass (runs AFTER the 3D skeleton shapes the cat!)
    this.rt = new THREE.WebGLRenderTarget(SCENE.w * 2, SCENE.h * 2, {
      samples: 4,
      type: THREE.UnsignedByteType,
    });
    this.postScene = new THREE.Scene();
    this.postCamera = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1);
    this.postUniforms = {
      tDiffuse: { value: this.rt.texture },
      uResolution: { value: new THREE.Vector2(SCENE.w * 2, SCENE.h * 2) },
    };
    this.postMat = new THREE.ShaderMaterial({
      uniforms: this.postUniforms,
      vertexShader: POST_VERT,
      fragmentShader: POST_FRAG,
      transparent: true,
      depthTest: false,
      depthWrite: false,
    });
    this.postScene.add(new THREE.Mesh(new THREE.PlaneGeometry(2, 2), this.postMat));

    this.coat = null;
    this.theme = null;
    this.options = { showMat: false, greenScreen: false, showKeyboard: true, showMouse: true, showTail: true };

    this._buildDesk();
    this._buildSkinnedCat();
  }

  resize(width, height, dpr = window.devicePixelRatio || 1) {
    this.renderer.setPixelRatio(dpr);
    this.renderer.setSize(width, height, false);
    this.camera.aspect = width / height;
    this.camera.updateProjectionMatrix();

    const pw = Math.max(2, Math.round(width * dpr));
    const ph = Math.max(2, Math.round(height * dpr));
    this.rt.setSize(pw, ph);
    this.postUniforms.uResolution.value.set(pw, ph);

    if (this.overlayCanvas) {
      this.overlayCanvas.style.width = width + 'px';
      this.overlayCanvas.style.height = height + 'px';
      this.overlayCanvas.width = pw;
      this.overlayCanvas.height = ph;
    }
  }

  // ---------------------------------------------------------------- desk scene

  _buildDesk() {
    this.deskGroup = new THREE.Group();
    this.root.add(this.deskGroup);

    const matW = (MAT.w / 100) * 0.86;
    const matD = (MAT.h / DESK_Z_SCALE) * 1.15;
    const matGeo = new THREE.ExtrudeGeometry(makeRoundedRectShape(matW, matD, 0.22), { depth: 0.025, bevelEnabled: false, curveSegments: 12 });
    matGeo.rotateX(Math.PI / 2);
    const pos = matGeo.attributes.position;
    const uv = matGeo.attributes.uv;
    for (let i = 0; i < pos.count; i++) {
      uv.setXY(i, (pos.getX(i) + matW / 2) / matW, (pos.getZ(i) + matD / 2) / matD);
    }
    this.matMat = new THREE.MeshBasicMaterial({ color: 0x8fa5c6 });
    this.matMesh = new THREE.Mesh(matGeo, this.matMat);
    this.matMesh.position.set(0, -0.005, deskZ(MAT.y + MAT.h / 2));
    this.matMesh.visible = false;
    this.deskGroup.add(this.matMesh);

    const shGeo = new THREE.PlaneGeometry(matW * 1.01, matD * 1.03);
    shGeo.rotateX(-Math.PI / 2);
    this.matShadow = new THREE.Mesh(shGeo, new THREE.MeshBasicMaterial({ color: 0x000000, transparent: true, opacity: 0.07, depthWrite: false }));
    this.matShadow.position.set(0, -0.032, deskZ(MAT.y + MAT.h / 2) + 0.04);
    this.matShadow.visible = false;
    this.deskGroup.add(this.matShadow);

    // Keyboard
    this.kbGroup = new THREE.Group();
    this.deskGroup.add(this.kbGroup);

    const kbW = ((KB.topHalfW + KB.bottomHalfW) / 100) * 0.84;
    const kbD = (KB.bottomY - KB.topY) / DESK_Z_SCALE;
    const kbCenterZ = deskZ((KB.topY + KB.bottomY) / 2);

    const caseGeo = new THREE.ExtrudeGeometry(makeRoundedRectShape(kbW, kbD, 0.11), { depth: 0.075, bevelEnabled: true, bevelThickness: 0.014, bevelSize: 0.014, bevelSegments: 2, curveSegments: 10 });
    caseGeo.rotateX(Math.PI / 2);
    this.kbCaseMat = new THREE.MeshBasicMaterial({ color: 0xefe6d8 });
    this.kbCaseSideMat = new THREE.MeshBasicMaterial({ color: 0xd3c6b3 });
    this.kbCaseMesh = new THREE.Mesh(caseGeo, [this.kbCaseMat, this.kbCaseSideMat]);
    this.kbCaseMesh.position.set(CAT_X * 0.84, 0.07, kbCenterZ);
    this.kbGroup.add(this.kbCaseMesh);

    const caseRimGeo = new THREE.ExtrudeGeometry(makeRoundedRectShape(kbW + 0.03, kbD + 0.03, 0.12), { depth: 0.025, bevelEnabled: false, curveSegments: 10 });
    caseRimGeo.rotateX(Math.PI / 2);
    this.kbRimMat = new THREE.MeshBasicMaterial({ color: 0x2b211d, transparent: true, opacity: 0.42 });
    const kbRim = new THREE.Mesh(caseRimGeo, this.kbRimMat);
    kbRim.position.set(CAT_X * 0.84, 0.01, kbCenterZ + 0.014);
    this.kbGroup.add(kbRim);

    this.keyMeshes = new Map();
    const keyBaseGeo = new THREE.BoxGeometry(1, 0.05, 1);
    for (const k of KEYS) {
      const kw = (k.w / 100) * 0.80;
      const kd = (k.h / DESK_Z_SCALE) * 0.88;
      const topMat = new THREE.MeshBasicMaterial({ color: 0xfffaf1 });
      const sideMat = new THREE.MeshBasicMaterial({ color: 0xddd2c1 });
      const mesh = new THREE.Mesh(keyBaseGeo, [sideMat, sideMat, topMat, sideMat, sideMat, sideMat]);
      mesh.scale.set(kw, 1, kd);
      mesh.position.set(deskX(k.cx, false), 0.10, deskZ(k.cy));
      this.kbGroup.add(mesh);
      this.keyMeshes.set(k.id, {
        key: k,
        mesh,
        topMat,
        sideMat,
        role: ACCENT.has(k.id) ? 'accent' : MOD.has(k.id) ? 'mod' : 'key',
        baseY: 0.10,
      });
    }

    // 3D Oval Mouse
    this.mouseGroup = new THREE.Group();
    this.deskGroup.add(this.mouseGroup);
    const mRx = (MOUSE.rx / 100) * 0.95;
    const mRz = MOUSE.ry / DESK_Z_SCALE;

    const mBaseGeo = new THREE.CylinderGeometry(1, 1.04, 0.065, 28);
    mBaseGeo.scale(mRx, 1, mRz);
    this.mouseSideMat = new THREE.MeshBasicMaterial({ color: 0xddd2c1 });
    this.mouseBase = new THREE.Mesh(mBaseGeo, this.mouseSideMat);
    this.mouseBase.position.y = 0.032;
    this.mouseGroup.add(this.mouseBase);

    const mTopGeo = new THREE.SphereGeometry(1, 28, 16, 0, TAU, 0, Math.PI * 0.5);
    mTopGeo.scale(mRx, 0.10, mRz);
    this.mouseTopMat = new THREE.MeshBasicMaterial({ color: 0xfffaf1 });
    this.mouseTop = new THREE.Mesh(mTopGeo, this.mouseTopMat);
    this.mouseTop.position.y = 0.06;
    this.mouseGroup.add(this.mouseTop);

    const btnGeoL = new THREE.CircleGeometry(1, 18, Math.PI * 0.5, Math.PI * 0.5);
    btnGeoL.rotateX(-Math.PI / 2);
    btnGeoL.scale(mRx * 0.92, 1, mRz * 0.88);
    this.mouseBtnLMat = new THREE.MeshBasicMaterial({ color: 0xffcf47, transparent: true, opacity: 0, depthWrite: false });
    this.mouseBtnL = new THREE.Mesh(btnGeoL, this.mouseBtnLMat);
    this.mouseBtnL.position.y = 0.145;
    this.mouseGroup.add(this.mouseBtnL);

    const btnGeoR = new THREE.CircleGeometry(1, 18, 0, Math.PI * 0.5);
    btnGeoR.rotateX(-Math.PI / 2);
    btnGeoR.scale(mRx * 0.92, 1, mRz * 0.88);
    this.mouseBtnRMat = new THREE.MeshBasicMaterial({ color: 0xffcf47, transparent: true, opacity: 0, depthWrite: false });
    this.mouseBtnR = new THREE.Mesh(btnGeoR, this.mouseBtnRMat);
    this.mouseBtnR.position.y = 0.145;
    this.mouseGroup.add(this.mouseBtnR);

    const divGeo = new THREE.BoxGeometry(0.011, 0.008, mRz * 0.56);
    this.mouseDivMat = new THREE.MeshBasicMaterial({ color: 0x2b211d, transparent: true, opacity: 0.35 });
    const div = new THREE.Mesh(divGeo, this.mouseDivMat);
    div.position.set(0, 0.136, -mRz * 0.28);
    div.rotation.x = 0.12;
    this.mouseGroup.add(div);

    this.wheelGroup = new THREE.Group();
    this.wheelGroup.position.set(0, 0.132, -mRz * 0.30);
    const wheelGeo = new THREE.CylinderGeometry(0.030, 0.030, 0.036, 14);
    wheelGeo.rotateZ(Math.PI / 2);
    this.wheelMat = new THREE.MeshBasicMaterial({ color: 0x5b5350 });
    this.wheelGroup.add(new THREE.Mesh(wheelGeo, this.wheelMat));
    const notchMat = new THREE.MeshBasicMaterial({ color: 0x2b2523 });
    const notchGeo = new THREE.BoxGeometry(0.040, 0.008, 0.008);
    for (let i = 0; i < 6; i++) {
      const a = (i / 6) * TAU;
      const n = new THREE.Mesh(notchGeo, notchMat);
      n.position.set(0, Math.sin(a) * 0.029, Math.cos(a) * 0.029);
      n.rotation.x = a;
      this.wheelGroup.add(n);
    }
    this.mouseGroup.add(this.wheelGroup);
    this.mouseGroup.position.set(deskX(MOUSE.x, false), 0, deskZ(MOUSE.y));
  }

  // ---------------------------------------------------------------- unified flat-illustrated skinned cat

  _buildSkinnedCat() {
    this.catRoot = new THREE.Group();
    this.catRoot.position.set(CAT_X * 0.94, 0, CAT_Z);
    this.root.add(this.catRoot);

    this.pelvisBone = new THREE.Bone();
    this.pelvisBone.position.set(0, BONE_Y[0], 0);

    this.spineBone = new THREE.Bone();
    this.spineBone.position.set(0, BONE_Y[1] - BONE_Y[0], 0);
    this.pelvisBone.add(this.spineBone);

    this.chestBone = new THREE.Bone();
    this.chestBone.position.set(0, BONE_Y[2] - BONE_Y[1], 0);
    this.spineBone.add(this.chestBone);

    this.neckBone = new THREE.Bone();
    this.neckBone.position.set(0, BONE_Y[3] - BONE_Y[2], 0);
    this.chestBone.add(this.neckBone);

    this.headBone = new THREE.Bone();
    this.headBone.position.set(0, BONE_Y[4] - BONE_Y[3], 0);
    this.neckBone.add(this.headBone);

    this.skeleton = new THREE.Skeleton([
      this.pelvisBone,
      this.spineBone,
      this.chestBone,
      this.neckBone,
      this.headBone,
    ]);

    // 100% PURE FLAT UNLIT MeshBasicMaterial -> reads like crisp 2D editorial art, never 3D clay!
    const catGeo = buildUnifiedSkinnedCatGeometry();
    this.catMat = new THREE.MeshBasicMaterial({ color: 0xffffff });
    this.catMesh = new THREE.SkinnedMesh(catGeo, this.catMat);
    this.catMesh.add(this.pelvisBone);
    this.catMesh.bind(this.skeleton);
    this.catMesh.frustumCulled = false;
    this.catRoot.add(this.catMesh);

    // Snugly tucked hind paws flanking the compact front paws (all 4 paws form ONE neat seated row!)
    const hindGeo = new THREE.SphereGeometry(0.132, 20, 14);
    hindGeo.scale(1.14, 0.58, 1.05);
    this.pawMat = new THREE.MeshBasicMaterial({ color: 0xf8f4ec });
    this.pawRimMat = new THREE.MeshBasicMaterial({ color: 0x5c4d43, side: THREE.BackSide });
    for (const side of [-1, 1]) {
      const hg = new THREE.Group();
      hg.position.set(side * 0.37, 0.084, 0.27);
      hg.rotation.y = -side * 0.28;
      hg.add(new THREE.Mesh(hindGeo, this.pawMat));
      const hRim = new THREE.Mesh(hindGeo, this.pawRimMat);
      hRim.scale.setScalar(1.08);
      hg.add(hRim);
      this.pelvisBone.add(hg);
    }

    // Pure flat unlit ears attached to headBone (short wide-based kitten ears matching example!)
    const earGeo = buildEarGeometry();
    const innerEarGeo = buildInnerEarGeometry();
    this.earMatL = new THREE.MeshBasicMaterial({ color: 0x26221f });
    this.earMatR = new THREE.MeshBasicMaterial({ color: 0x26221f });
    this.innerEarMat = new THREE.MeshBasicMaterial({ color: 0x7d5560 });

    this.ears = {};
    for (const [key, s, mat] of [['L', -1, this.earMatL], ['R', 1, this.earMatR]]) {
      const pivot = new THREE.Group();
      pivot.position.set(s * 0.31, 0.28, -0.02);
      const outer = new THREE.Mesh(earGeo, mat);
      const inner = new THREE.Mesh(innerEarGeo, this.innerEarMat);
      if (s < 0) {
        outer.scale.x = -1;
        inner.scale.x = -1;
      }
      pivot.add(outer, inner);
      this.headBone.add(pivot);
      this.ears[key] = pivot;
    }

    // Surface-conformed 100% flat hand-drawn almond eyes (glued flush to head skin, ZERO 3D sphere shading!)
    this.eyeUniforms = {};
    for (const [key, s] of [['L', -1], ['R', 1]]) {
      const uniforms = {
        uIris: { value: new THREE.Vector3(0.65, 0.83, 0.43) },
        uLid: { value: new THREE.Vector3(0.15, 0.13, 0.12) },
        uInk: { value: new THREE.Vector3(0.17, 0.13, 0.11) },
        uPupil: { value: new THREE.Vector2(0, 0) },
        uPupilRound: { value: 0.2 },
        uOpen: { value: 1.0 },
        uSquint: { value: 0.0 },
        uSleep: { value: 0.0 },
        uWide: { value: 0.0 },
        uSide: { value: s },
      };
      const mat = new THREE.ShaderMaterial({
        uniforms,
        vertexShader: EYE_VERT,
        fragmentShader: EYE_FRAG,
        transparent: true,
        depthWrite: false,
      });
      const mesh = new THREE.Mesh(buildConformedEyePatch(s), mat);
      mesh.renderOrder = 3;
      this.headBone.add(mesh);
      this.eyeUniforms[key] = uniforms;
    }

    // Surface-conformed understated tiny nose
    this.noseMat = new THREE.MeshBasicMaterial({ color: 0xe58d9b, side: THREE.DoubleSide });
    this.noseMesh = new THREE.Mesh(buildConformedNoseGeometry(), this.noseMat);
    this.noseMesh.renderOrder = 4;
    this.headBone.add(this.noseMesh);

    // Surface-conformed startled 'o' mouth
    this.mouthMat = new THREE.MeshBasicMaterial({ color: 0x8c3f4a });
    this.mouthMesh = new THREE.Mesh(buildConformedOvalPatch(0, 1.72, 0.072, 0.048, 0.006, 16), this.mouthMat);
    this.mouthMesh.visible = false;
    this.mouthMesh.renderOrder = 4;
    this.headBone.add(this.mouthMesh);

    // Surface-conformed subtle cheek blush
    this.blushMat = new THREE.MeshBasicMaterial({ color: 0xff8fa3, transparent: true, opacity: 0, depthWrite: false });
    for (const s of [-1, 1]) {
      const b = new THREE.Mesh(buildConformedOvalPatch(s * 0.70, 1.80, 0.22, 0.064, 0.005, 18), this.blushMat);
      b.renderOrder = 2;
      this.headBone.add(b);
    }

    // Ultra-fine hairline editorial whiskers rooted directly on the cheek surface
    this.whiskerMat = new THREE.MeshBasicMaterial({ color: 0xf3eee6 });
    for (const s of [-1, 1]) {
      for (const [yOff, dy, dz, len] of [[0.012, 0.036, 0.02, 0.34], [-0.032, -0.005, 0.01, 0.37], [-0.076, -0.055, -0.02, 0.31]]) {
        const [rx0, ry0, rz0] = headSurfacePoint(s * 0.48, 1.805 + yOff, 0.004);
        const curve = new THREE.QuadraticBezierCurve3(
          new THREE.Vector3(rx0, ry0, rz0),
          new THREE.Vector3(rx0 + s * len * 0.55, ry0 + dy * 0.4, rz0 + dz),
          new THREE.Vector3(rx0 + s * len, ry0 + dy, rz0 - 0.05 + dz),
        );
        this.headBone.add(new THREE.Mesh(new THREE.TubeGeometry(curve, 10, 0.0034, 4, false), this.whiskerMat));
      }
    }

    // Always-solid 2-Bone Anatomical Forelegs + Bold Tapered Hand-Inked Fur Outlines + Opaque-Rimmed Paws!
    this.armMat = new THREE.MeshBasicMaterial({ color: 0xffffff });
    this.creaseMat = new THREE.MeshBasicMaterial({ color: 0x5c4d43 });
    this.arms = {};
    const pawGeo = new THREE.SphereGeometry(0.120, 22, 16);
    pawGeo.scale(1.12, 0.60, 1.05);

    for (const side of ['L', 'R']) {
      const tube = createDynamicTube(20, 14, armRadius);
      const mesh = new THREE.Mesh(tube.geo, this.armMat);
      mesh.frustumCulled = false;
      this.root.add(mesh);

      // Tapered hand-inked fur outlines: razor-sharp needle point at upper chest -> crisp stroke down into wrist!
      const creaseOuter = createDynamicTube(18, 5, (t) => 0.0102 * Math.pow(t, 0.90) * (1 - 0.04 * t));
      const creaseOuterMesh = new THREE.Mesh(creaseOuter.geo, this.creaseMat);
      creaseOuterMesh.frustumCulled = false;
      creaseOuterMesh.renderOrder = 2;
      this.root.add(creaseOuterMesh);

      const creaseInner = createDynamicTube(18, 5, (t) => 0.0102 * Math.pow(t, 0.90) * (1 - 0.04 * t));
      const creaseInnerMesh = new THREE.Mesh(creaseInner.geo, this.creaseMat);
      creaseInnerMesh.frustumCulled = false;
      creaseInnerMesh.renderOrder = 2;
      this.root.add(creaseInnerMesh);

      const pawGroup = new THREE.Group();
      pawGroup.add(new THREE.Mesh(pawGeo, this.pawMat));
      const pRim = new THREE.Mesh(pawGeo, this.pawRimMat);
      pRim.scale.setScalar(1.08);
      pawGroup.add(pRim);
      this.root.add(pawGroup);

      this.arms[side] = { tube, mesh, creaseOuter, creaseInner, creaseOuterMesh, creaseInnerMesh, pawGroup };
    }

    // Pure flat unlit Continuous 3D Tail
    this.tailMat = new THREE.MeshBasicMaterial({ color: 0xffffff });
    this.tailTipMat = new THREE.MeshBasicMaterial({ color: 0xf8f4ec });
    this.tailTube = createDynamicTube(18, 10, (t) => lerp(0.095, 0.072, t));
    this.tailMesh = new THREE.Mesh(this.tailTube.geo, this.tailMat);
    this.tailMesh.frustumCulled = false;
    this.root.add(this.tailMesh);
    this.tailTip = new THREE.Mesh(new THREE.SphereGeometry(0.072, 12, 10), this.tailTipMat);
    this.root.add(this.tailTip);
  }

  // ---------------------------------------------------------------- coat & theme updates

  setCoat(coatIn) {
    const coat = resolveCoat(coatIn);
    if (this.coat && this.coat.id === coat.id && JSON.stringify(this.coat) === JSON.stringify(coat)) return;
    this.coat = coat;

    const oldTex = [this.catMat.map, this.tailMat.map, this.armMat.map].filter(Boolean);
    for (const t of oldTex) t.dispose();

    this.catMat.map = makeUnifiedCatTexture(coat);
    this.catMat.needsUpdate = true;

    this.armMat.map = makeArmTexture(coat);
    this.armMat.needsUpdate = true;

    this.tailMat.map = makeTailTexture(coat);
    this.tailMat.needsUpdate = true;

    const tailTipHex = (coat.belly && coat.id === 'tuxedo')
      ? coat.belly
      : (coat.points || (coat.patches && coat.id !== 'tortie' ? coat.patches[1] : coat.base));
    this.tailTipMat.color.set(tailTipHex);

    this.pawMat.color.set(coat.socks);
    this.pawRimMat.color.set(pawOutlineColor(coat));
    this.creaseMat.color.set(furCrease(coat));

    let earLCol = coat.points || coat.base;
    let earRCol = coat.points || coat.base;
    if (coat.patches && coat.id === 'calico') { earLCol = coat.patches[0]; earRCol = coat.patches[1]; }
    if (coat.patches && coat.id === 'tortie') { earLCol = coat.patches[0]; earRCol = coat.base; }
    this.earMatL.color.set(earLCol);
    this.earMatR.color.set(earRCol);
    this.innerEarMat.color.set(coat.points ? mix(coat.innerEar, coat.points, 0.3) : coat.innerEar);

    this.noseMat.color.set(coat.nose);
    this.whiskerMat.color.set(coat.whisker);

    const dark = luminance(coat.base) < 0.05;
    this.blushMat.color.set(dark ? '#ff9db5' : '#ff8fa3');

    const lidHex = coat.points ? mix(coat.base, coat.points, 0.55) : coat.base;
    const faceInkHex = dark ? '#e9e2d8' : (coat.points && luminance(coat.points) < 0.08 ? '#efe6d8' : coat.ink);

    for (const [key, idx] of [['L', 0], ['R', 1]]) {
      const eyeHex = coat.eyesLR[idx];
      const u = this.eyeUniforms[key];
      u.uIris.value.copy(hexToVec3(eyeHex));
      u.uLid.value.copy(hexToVec3(lidHex));
      u.uInk.value.copy(hexToVec3(faceInkHex));
    }
  }

  setTheme(theme) {
    if (this.theme && this.theme.id === theme.id && JSON.stringify(this.theme) === JSON.stringify(theme)) return;
    this.theme = theme;

    if (this.matMat.map) this.matMat.map.dispose();
    this.matMat.color.set(0xffffff);
    this.matMat.map = makeMatTexture(theme);
    this.matMat.needsUpdate = true;

    this.kbCaseMat.color.set(theme.case);
    this.kbCaseSideMat.color.set(theme.caseSide);
    this.mouseTopMat.color.set(theme.mouse);
    this.mouseSideMat.color.set(theme.mouseSide);
    this.mouseBtnLMat.color.set(theme.mouseLit);
    this.mouseBtnRMat.color.set(theme.mouseLit);

    for (const entry of this.keyMeshes.values()) {
      const baseHex = entry.role === 'accent' ? theme.keyAccent : entry.role === 'mod' ? theme.keyMod : theme.key;
      entry.baseHex = baseHex;
      entry.topMat.color.set(baseHex);
      entry.sideMat.color.set(theme.keyLip);
    }
  }

  setOptions(opts) {
    this.options = { ...this.options, ...opts };
    this.matMesh.visible = !!this.options.showMat;
    this.matShadow.visible = !!this.options.showMat;
    this.kbGroup.visible = !!this.options.showKeyboard;
    this.mouseGroup.visible = !!this.options.showMouse;
    this.tailMesh.visible = !!this.options.showTail;
    this.tailTip.visible = !!this.options.showTail;
    if (this.options.greenScreen) {
      this.renderer.setClearColor(0x00b140, 1);
    } else {
      this.renderer.setClearColor(0x000000, 0);
    }
  }

  // ---------------------------------------------------------------- per-frame pose update

  render(pose, coatIn, theme, opts) {
    if (coatIn) this.setCoat(coatIn);
    if (theme) this.setTheme(theme);
    if (opts) this.setOptions(opts);

    const mir = !!pose.mirrored;
    const ms = mir ? -1 : 1;
    const catBaseX = (mir ? -CAT_X : CAT_X) * 0.84;

    // Dynamic torso compression (sitting/sleep) vs anatomical torso lean & extension to reach with FIXED-LENGTH arms!
    // Note: tucking paws slightly inward/back (PAW_TUCK in daydream/sleep: y < PAW_REST.y) is NEVER an active reach!
    const restShiftX = (pose.bodyX || 0) * 0.25;
    const activePawDist = (paw, rest) => {
      const dx = Math.max(0, Math.abs(paw.x - (rest.x + restShiftX)) - 10);
      const dy = Math.max(0, paw.y - (rest.y + 2));
      return Math.hypot(dx, dy);
    };
    const lDist = activePawDist(pose.paws.L, PAW_REST.L);
    const rDist = activePawDist(pose.paws.R, PAW_REST.R);
    const reachL = clamp(lDist / 30, 0, 1);
    const reachR = clamp(rDist / 30, 0, 1);
    const reachExtend = clamp(Math.max(lDist, rDist) / 72, 0, 1);

    // Balanced ~30° natural torso lean toward the mouse / far targets (tall & graceful, NOT hunched over!)
    const mouseTuck = (x) => smoothstep(340, 366, x) * (-ms * 0.04);
    const pxL = deskX(pose.paws.L.x, mir) + mouseTuck(pose.paws.L.x);
    const pxR = deskX(pose.paws.R.x, mir) + mouseTuck(pose.paws.R.x);
    const pullL = (pxL - (catBaseX - 0.22 * ms)) * reachL;
    const pullR = (pxR - (catBaseX + 0.22 * ms)) * reachR;
    const mousePullR = smoothstep(340, 366, pose.paws.R.x) * reachR * (1 - reachL * 0.65) * (ms * 0.18);
    const mousePullL = smoothstep(340, 366, pose.paws.L.x) * reachL * (1 - reachR * 0.65) * (ms * 0.18);
    const reachLeanX = clamp((pullL + pullR) * 0.60 + mousePullR + mousePullL, -0.74, 0.74);
    const reachLeanFwd = clamp(Math.max(reachL, reachR) * 0.16 + Math.abs(reachLeanX) * 0.24 + (reachL * reachR) * 0.14, 0, 0.34);

    const lReachX = pose.paws.L.x - PAW_REST.L.x;
    const rReachX = pose.paws.R.x - PAW_REST.R.x;
    const reachTwist = clamp((rReachX + lReachX) / 280, -0.22, 0.22);

    const b = pose.breath * pose.breathAmp;
    const sitCompress = lerp(-0.035, 0.045, reachExtend);
    const st = (pose.bodyStretch || 0) + sitCompress;
    const jolt = (pose.bodyJolt || 0) * 0.038;
    const sx = 1 - b * 0.28 - st * 0.22 + jolt * 0.36;
    const sy = 1 + b + st - jolt;

    // Cat SITS FIRMLY PLANTED in place on the desk (pelvis & hind paws NEVER float left/right!)
    this.catRoot.position.set(catBaseX, 0, CAT_Z);

    // 1. 5-bone Spine-Neck-Head Skeleton (pelvis planted; natural ~30° lean over to grab mouse with short fixed-length paws!)
    const leanSide = clamp(reachLeanX + ms * (pose.bodyX / 165) + ms * pose.bodyTilt * 0.30, -0.76, 0.76);
    const absLean = Math.abs(leanSide);
    this.pelvisBone.position.set(0, BONE_Y[0] - Math.max(0, pose.bodyY / 280), 0);
    this.pelvisBone.scale.set(sx, sy, 1 - b * 0.16);
    this.pelvisBone.rotation.set(0, ms * reachTwist * 0.08, 0);

    // Lower Spine: graceful sideways & mild forward lean from planted pelvis
    this.spineBone.position.set(leanSide * 0.14, (BONE_Y[1] - BONE_Y[0]) - absLean * 0.02, reachLeanFwd * 0.06);
    this.spineBone.rotation.set(
      (pose.headPitch || 0) * 0.05 + jolt * 0.16 + reachLeanFwd * 0.45 + Math.max(0, pose.bodyY / 160),
      ms * (reachTwist * 0.26 + (pose.headYaw || 0) * 0.05),
      -leanSide * 0.36,
    );

    // Chest: smooth poised lean over toward mouse (keeps torso tall & cute, never hunched!)
    this.chestBone.position.set(
      leanSide * 0.15,
      (BONE_Y[2] - BONE_Y[1]) - Math.max(0, pose.bodyY / 170) - absLean * 0.02 + reachExtend * 0.02,
      reachLeanFwd * 0.16,
    );
    this.chestBone.rotation.set(
      (pose.headPitch || 0) * 0.08 + jolt * 0.20 + reachLeanFwd * 0.40,
      ms * (reachTwist * 0.24 + (pose.headYaw || 0) * 0.08),
      -leanSide * 0.34,
    );

    // Neck & Head: counter-level smoothly against torso lean + crisp keystroke smash nod & ear bounce!
    const clampedYaw = clamp(pose.headYaw || 0, -0.80, 0.80);
    this.neckBone.position.set(
      ms * (pose.headX / 320),
      (BONE_Y[3] - BONE_Y[2]) - (pose.headY / 190) - jolt * 0.16,
      Math.max(0, pose.headPitch || 0) * 0.025,
    );
    this.neckBone.rotation.set(
      (pose.headPitch || 0) * 0.18 + jolt * 0.28 - reachLeanFwd * 0.34,
      ms * clampedYaw * 0.14,
      -ms * pose.headTilt * 0.34 + leanSide * 0.28,
    );

    this.headBone.position.set(0, BONE_Y[4] - BONE_Y[3], 0);
    this.headBone.rotation.set(
      (pose.headPitch || 0) * 0.25 + jolt * 0.42 - reachLeanFwd * 0.30,
      ms * clampedYaw * 0.20,
      -ms * pose.headTilt * 0.46 + leanSide * 0.24,
    );

    // 2. Ears (subtle elastic bounce with head shake on key taps)
    this.ears.L.rotation.z = 0.12 + (mir ? pose.earR : pose.earL) * 0.85 + jolt * 0.22;
    this.ears.R.rotation.z = -0.12 - (mir ? pose.earL : pose.earR) * 0.85 - jolt * 0.22;
    this.ears.L.rotation.x = (mir ? pose.earR : pose.earL) * 0.35 + jolt * 0.18;
    this.ears.R.rotation.x = (mir ? pose.earL : pose.earR) * 0.35 + jolt * 0.18;

    // 3. Eyes, blush, mouth
    const eyeSquint = pose.eyeSquint != null ? pose.eyeSquint : (pose.eyeMode === 'happy' ? 1 : 0);
    const eyeSleep = pose.eyeMode === 'sleep' ? 1 : 0;
    const eyeWide = pose.eyeMode === 'wide' ? 1 : 0;
    for (const key of ['L', 'R']) {
      const u = this.eyeUniforms[key];
      u.uPupil.value.set(ms * pose.pupilX, pose.pupilY);
      u.uPupilRound.value = pose.pupilRound;
      u.uOpen.value = pose.eyeOpen;
      u.uSquint.value = eyeSquint;
      u.uSleep.value = eyeSleep;
      u.uWide.value = eyeWide;
    }
    const dark = this.coat && luminance(this.coat.base) < 0.05;
    this.blushMat.opacity = pose.blush * (dark ? 0.45 : 0.85);
    this.mouthMesh.visible = pose.mouth === 'o';

    this.root.updateMatrixWorld(true);

    // 4. Fixed-Length 2-Bone Anatomical Forelegs (widening into torso + real elbow bend + soft grayish fur outline!)
    const shLocal = new THREE.Vector3();
    const shWorld = new THREE.Vector3();
    const elbowWorld = new THREE.Vector3();
    const pawPos = new THREE.Vector3();
    const wristWorld = new THREE.Vector3();
    const poleDir = new THREE.Vector3();
    const tmpP = new THREE.Vector3();
    const tmpPrev = new THREE.Vector3();
    const tmpNext = new THREE.Vector3();
    const tmpTang = new THREE.Vector3();
    const tmpSide = new THREE.Vector3();
    const camDir = new THREE.Vector3();
    const restShW = new THREE.Vector3();
    const restMidW = new THREE.Vector3();
    const tmpRest = new THREE.Vector3();
    const tmpPelv = new THREE.Vector3();
    const tmpChest = new THREE.Vector3();

    const MAX_LEG_LEN = 1.08;
    const readyW = new THREE.Vector3();
    const readyShW = new THREE.Vector3();
    const readyMidW = new THREE.Vector3();
    const tmpReady = new THREE.Vector3();

    for (const side of ['L', 'R']) {
      const s = (side === 'L' ? -1 : 1) * ms;
      const paw = pose.paws[side];
      const arm = this.arms[side];

      const reachAmt = side === 'L' ? reachL : reachR;
      // Direct chest-ready retraction & smash-from-chest: retracts IMMEDIATELY to chest on keyUp and smashes straight down from chest on keyDown!
      const readyAmt = clamp(paw.ready || 0, 0, 1);
      const restBlend = (1 - smoothstep(0.02, 0.22, reachAmt)) * (1 - readyAmt);

      // Compact sitting-cat front paw rest -> straight downward paw smash directly onto target key/mouse!
      const restPx = catBaseX + s * 0.165;
      let px = lerp(restPx, deskX(paw.x, mir) + mouseTuck(paw.x), smoothstep(0.0, 0.55, reachAmt));
      let pz = lerp(CAT_Z + 0.52, deskZ(paw.y), smoothstep(0.0, 0.65, reachAmt));
      let py = lerp(0.094, 0.165, reachAmt) + paw.lift * 0.16 - paw.press * 0.036;

      if (readyAmt > 0.005) {
        // Hold paw neatly back up against mid-chest ready to smash straight down onto the next key!
        readyW.set(s * 0.22, -0.34, 0.48).applyMatrix4(this.chestBone.matrixWorld);
        px = lerp(px, readyW.x, readyAmt);
        py = lerp(py, readyW.y, readyAmt);
        pz = lerp(pz, readyW.z, readyAmt);
      }

      // Anchor upper shoulder smoothly inside the upper chest flank
      const clavProtract = clamp((px - (catBaseX + s * 0.25)) * 0.08, -0.05, 0.07) * reachAmt * (1 - readyAmt);
      shLocal.set(s * 0.25 + clavProtract * ms, -0.02, 0.17 + reachAmt * (1 - readyAmt) * 0.05);
      shWorld.copy(shLocal).applyMatrix4(this.chestBone.matrixWorld);

      // STRICT FIXED MAXIMUM LEG LENGTH: cat LEANS torso ~45° to reach mouse/keys — paws NEVER grow longer than MAX_LEG_LEN!
      pawPos.set(px, py, pz);
      if (reachAmt > 0.04 && readyAmt < 0.85) {
        const rawVec = tmpP.subVectors(pawPos, shWorld);
        const rawDist = rawVec.length();
        if (rawDist > MAX_LEG_LEN) {
          pawPos.copy(shWorld).addScaledVector(rawVec, MAX_LEG_LEN / rawDist);
          if (pawPos.y < 0.085) {
            pawPos.y = 0.085;
            const v2 = tmpP.subVectors(pawPos, shWorld);
            const d2 = v2.length();
            if (d2 > MAX_LEG_LEN) {
              const dy = pawPos.y - shWorld.y;
              const maxHoriz = Math.sqrt(Math.max(0.01, MAX_LEG_LEN * MAX_LEG_LEN - dy * dy));
              const horiz = Math.hypot(v2.x, v2.z) || 1;
              pawPos.x = shWorld.x + (v2.x / horiz) * maxHoriz;
              pawPos.z = shWorld.z + (v2.z / horiz) * maxHoriz;
            }
          }
        }
      }

      // Wrist locks DEEP INSIDE solid paw sphere (ZERO detached fists!)
      wristWorld.set(pawPos.x, pawPos.y + 0.008, pawPos.z - 0.010);

      // Clean, straight downward feline smash leg (NO bowed-out crab/human elbows!)
      elbowWorld.set(
        lerp(shWorld.x, wristWorld.x, 0.48) + s * 0.022 * reachAmt,
        lerp(shWorld.y, wristWorld.y, 0.46) + 0.03 + paw.lift * 0.11,
        lerp(shWorld.z, wristWorld.z, 0.50) + 0.06 + reachAmt * 0.03,
      );

      // Chest-ready tucked curve (keeps upper arm cleanly inside chest with only the cute hovering paw emerging!)
      readyShW.set(s * 0.18, -0.06, 0.10).applyMatrix4(this.chestBone.matrixWorld);
      readyMidW.set(
        lerp(readyShW.x, wristWorld.x, 0.52),
        lerp(readyShW.y, wristWorld.y, 0.52) - 0.04,
        lerp(readyShW.z, wristWorld.z, 0.52) + 0.04,
      );

      // Resting arm stays smoothly tucked INSIDE the torso up top (ZERO horizontal cut-off step on Tuxedo or any coat!)
      restShW.set(s * 0.16, -0.10, 0.04).applyMatrix4(this.chestBone.matrixWorld);
      restMidW.set(
        lerp(restShW.x, wristWorld.x, 0.55),
        lerp(restShW.y, wristWorld.y, 0.52) - 0.05,
        lerp(restShW.z, wristWorld.z, 0.55) + 0.04,
      );

      const evalArm = (t, out) => {
        const u = 1 - t;
        out.set(
          u * u * shWorld.x + 2 * u * t * elbowWorld.x + t * t * wristWorld.x,
          u * u * shWorld.y + 2 * u * t * elbowWorld.y + t * t * wristWorld.y,
          u * u * shWorld.z + 2 * u * t * elbowWorld.z + t * t * wristWorld.z,
        );
        if (readyAmt > 0.001) {
          tmpReady.set(
            u * u * readyShW.x + 2 * u * t * readyMidW.x + t * t * wristWorld.x,
            u * u * readyShW.y + 2 * u * t * readyMidW.y + t * t * wristWorld.y,
            u * u * readyShW.z + 2 * u * t * readyMidW.z + t * t * wristWorld.z,
          );
          out.lerp(tmpReady, readyAmt);
        }
        if (restBlend > 0.001) {
          tmpRest.set(
            u * u * restShW.x + 2 * u * t * restMidW.x + t * t * wristWorld.x,
            u * u * restShW.y + 2 * u * t * restMidW.y + t * t * wristWorld.y,
            u * u * restShW.z + 2 * u * t * restMidW.z + t * t * wristWorld.z,
          );
          out.lerp(tmpRest, restBlend);
        }
        return out;
      };

      const tuckBlend = clamp(restBlend + readyAmt, 0, 1);
      const activeRadFn = (t) => lerp(armRadius(t), restArmRadius(t), tuckBlend);
      arm.mesh.visible = true;
      arm.tube.update(evalArm, activeRadFn);

      // Tapered hand-inked fur outlines: hug torso-surface legs at rest, delicate hover crease at chest-ready, smash-leg edges when active!
      arm.creaseOuterMesh.visible = true;
      arm.creaseInnerMesh.visible = true;
      const updateCrease = (creaseTube, edgeSign) => {
        const isOuter = (edgeSign * s) < 0;
        creaseTube.update((tNorm, out) => {
          // 1. Active straight smash-leg (or compact chest-ready upper-paw) silhouette edge
          const tStart = lerp(0.18, 0.56, readyAmt);
          const t = lerp(tStart, 0.97, tNorm);
          evalArm(t, tmpP);
          evalArm(Math.max(0, t - 0.02), tmpPrev);
          evalArm(Math.min(1, t + 0.02), tmpNext);
          tmpTang.subVectors(tmpNext, tmpPrev);
          if (tmpTang.lengthSq() < 1e-8) tmpTang.set(0, -1, 0);
          tmpTang.normalize();

          camDir.subVectors(this.camera.position, tmpP).normalize();
          tmpSide.crossVectors(tmpTang, camDir);
          if (tmpSide.lengthSq() < 1e-6) tmpSide.set(1, 0, 0);
          tmpSide.normalize();

          const rEdge = activeRadFn(t) + 0.002;
          out.copy(tmpP)
            .addScaledVector(tmpSide, edgeSign * rEdge)
            .addScaledVector(camDir, 0.022);

          // 2. Resting torso-surface tapered sitting-cat leg crease (wide shoulder -> dainty wrist, ZERO cut-off!)
          if (restBlend > 0.001) {
            const yWorld = lerp(1.00, 0.11, tNorm);
            const xLocal = isOuter
              ? s * (0.245 + 0.115 * Math.pow(1 - tNorm, 1.35))
              : s * (0.078 - 0.036 * Math.pow(1 - tNorm, 1.25));
            const [, rx, rz, zo] = sampleProfileAtY(yWorld);
            const ratio = clamp(xLocal / Math.max(0.05, rx), -0.94, 0.94);
            const zLocal = zo + rz * Math.sqrt(Math.max(0.05, 1 - ratio * ratio)) + 0.016;

            tmpPelv.set(xLocal, yWorld - BONE_Y[0], zLocal).applyMatrix4(this.pelvisBone.matrixWorld);
            tmpChest.set(xLocal, yWorld - BONE_Y[2], zLocal).applyMatrix4(this.chestBone.matrixWorld);
            const uBone = smoothstep(0.14, 0.96, yWorld);
            tmpRest.copy(tmpPelv).lerp(tmpChest, uBone);
            out.lerp(tmpRest, restBlend);
          }
        });
      };
      updateCrease(arm.creaseOuter, 1);
      updateCrease(arm.creaseInner, -1);

      // Tactile paw smash squash on impact + cute slight upward tilt when hovering at chest!
      const sxPaw = 1 + paw.press * 0.08 + paw.lift * 0.03;
      const syPaw = 1 - paw.press * 0.22 + paw.lift * 0.06;
      arm.pawGroup.position.copy(pawPos);
      arm.pawGroup.scale.set(sxPaw, syPaw, sxPaw);
      arm.pawGroup.rotation.set(paw.lift * 0.26 - paw.press * 0.10 + readyAmt * 0.30, 0, -s * readyAmt * 0.10);
    }

    // 5. Continuous 3D Tail rooted cleanly inside the rounded pelvisBone haunch
    if (this.options.showTail) {
      const tailBase = new THREE.Vector3(-0.50 * ms, 0.24, -0.24).applyMatrix4(this.pelvisBone.matrixWorld);
      const d = clamp(pose.tail.down, 0, 1);
      const e = pose.tail.energy;
      const alertLift = Math.max(0, -(pose.headPitch || 0)) * 0.14;

      const nPts = 12;
      const pts = [tailBase.clone()];
      let x = tailBase.x, y = tailBase.y, z = tailBase.z;
      let ang = lerp(Math.PI * 0.94 + alertLift, Math.PI * 0.72, d);
      const segLen = 0.105;
      for (let i = 0; i < nPts; i++) {
        const curve = i < 5 ? lerp(0.11, 0.07, d) : lerp(0.16, 0.18, d);
        const sway = Math.sin(pose.tail.phase - i * 0.52) * lerp(0.095, 0.03, d) * e * (0.35 + i / nPts);
        ang += curve + sway;
        x += ms * Math.cos(ang) * segLen;
        y = Math.max(0.075, y - Math.sin(ang) * segLen * lerp(1.0, 0.35, d));
        z += lerp(0.015, 0.06, d) * (i / nPts);
        pts.push(new THREE.Vector3(x, y, z));
      }
      const tailCurve = new THREE.CatmullRomCurve3(pts);
      this.tailTube.update((t, out) => tailCurve.getPoint(t, out));
      this.tailTip.position.copy(tailCurve.getPoint(1));
    }

    // 6. Keyboard (tactile keystroke shake/rock!) & 67 individual sinking/lit 3D keycaps
    const kbShakeY = pose.kbShakeY || 0;
    const kbTiltZ = pose.kbTiltZ || 0;
    this.kbGroup.position.set(0, -kbShakeY * 0.042, 0);
    this.kbGroup.rotation.set(kbShakeY * 0.036, 0, -ms * kbTiltZ * 0.042);

    const kbX = (mir ? -CAT_X : CAT_X) * 0.84;
    this.kbCaseMesh.position.x = kbX;
    this.kbGroup.children[1].position.x = kbX;
    const t = this.theme;
    const litColor = t ? hexToThreeColor(t.keyLit) : new THREE.Color(0xffcf47);
    const tmpCol = new THREE.Color();
    for (const [id, entry] of this.keyMeshes) {
      const k = keyRect(entry.key, mir);
      const lit = pose.keys instanceof Map ? (pose.keys.get(id) || 0) : (pose.keys?.[id] || 0);
      entry.mesh.position.set(
        deskX(k.cx, mir),
        entry.baseY - Math.min(1, lit * 1.3) * 0.024,
        deskZ(k.cy),
      );
      tmpCol.set(entry.baseHex || '#fffaf1');
      if (lit > 0.005) tmpCol.lerp(litColor, Math.min(1, lit));
      entry.topMat.color.copy(tmpCol);
    }

    // 7. 3D Mouse (clean crisp gap next to keyboard edge!) & rotating scroll wheel
    const m = pose.mouse;
    this.mouseGroup.position.set(deskX(MOUSE.x + m.dx, mir) - ms * 0.04, 0, deskZ(MOUSE.y + m.dy));
    this.mouseBtnLMat.opacity = (mir ? m.right : m.left) * 0.9;
    this.mouseBtnRMat.opacity = (mir ? m.left : m.right) * 0.9;
    this.wheelGroup.rotation.x = m.wheel * 2.2;
    if (m.middle > 0.01 && t) {
      this.wheelMat.color.set('#5b5350').lerp(hexToThreeColor(t.mouseLit), m.middle);
    } else {
      this.wheelMat.color.set('#5b5350');
    }

    // Pass 1: Render 3D skeleton cat + desk into offscreen MSAA render target
    this.renderer.setRenderTarget(this.rt);
    this.renderer.clear();
    this.renderer.render(this.scene, this.camera);

    // Pass 2: Apply hand-drawn illustration post-process filter (organic ink edge wobble + warm paper grain!)
    this.renderer.setRenderTarget(null);
    this.renderer.clear();
    this.renderer.render(this.postScene, this.postCamera);

    if (this.overlayCtx) {
      this._renderOverlays(pose, t, this.coat);
    }
  }

  _renderOverlays(pose, t, coat) {
    const ctx = this.overlayCtx;
    const cw = this.overlayCanvas.width;
    const ch = this.overlayCanvas.height;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, cw, ch);
    if (!t || !coat) return;

    const scale = cw / SCENE.w;
    ctx.scale(scale, scale);

    const mx = (x) => (pose.mirrored ? SCENE.w - x : x);
    const ink = coat.ink;

    for (const h of pose.hearts || []) {
      if (h.a < 0.01) continue;
      const hx = mx(h.x), hy = h.y, s = h.s;
      ctx.save();
      ctx.globalAlpha = h.a;
      ctx.beginPath();
      ctx.moveTo(hx, hy + s * 0.42);
      ctx.bezierCurveTo(hx - s * 1.05, hy - s * 0.2, hx - s * 0.5, hy - s * 1.0, hx, hy - s * 0.42);
      ctx.bezierCurveTo(hx + s * 0.5, hy - s * 1.0, hx + s * 1.05, hy - s * 0.2, hx, hy + s * 0.42);
      ctx.closePath();
      ctx.fillStyle = '#ff7d97';
      ctx.fill();
      ctx.lineWidth = 1.8;
      ctx.strokeStyle = ink;
      ctx.stroke();
      ctx.restore();
    }

    for (const z of pose.zs || []) {
      if (z.a < 0.01) continue;
      const zx = mx(z.x), zy = z.y, h = z.s / 2;
      ctx.save();
      ctx.globalAlpha = z.a;
      ctx.translate(zx, zy);
      ctx.rotate(z.r);
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      ctx.beginPath();
      ctx.moveTo(-h, -h); ctx.lineTo(h, -h); ctx.lineTo(-h, h); ctx.lineTo(h, h);
      ctx.lineWidth = z.s * 0.22 + 3.5;
      ctx.strokeStyle = '#fffdf8';
      ctx.stroke();
      ctx.lineWidth = z.s * 0.22;
      ctx.strokeStyle = ink;
      ctx.stroke();
      ctx.restore();
    }

    if ((pose.noseBubble || 0) > 0.02) {
      const [nx, ny, nz] = headSurfacePoint(0, 1.805, 0.01);
      const noseW = new THREE.Vector3(nx, ny, nz).applyMatrix4(this.headBone.matrixWorld);
      noseW.project(this.camera);
      const r = 2 + 8.5 * pose.noseBubble;
      const bx = ((noseW.x + 1) * 0.5) * SCENE.w + (pose.mirrored ? -1 : 1) * (6 + r * 0.55);
      const by = ((1 - noseW.y) * 0.5) * SCENE.h + 2 + r * 0.2;
      ctx.save();
      ctx.beginPath();
      ctx.arc(bx, by, r, 0, TAU);
      ctx.fillStyle = 'rgba(214, 236, 255, 0.58)';
      ctx.fill();
      ctx.lineWidth = 1.2;
      ctx.strokeStyle = 'rgba(127, 179, 224, 0.9)';
      ctx.stroke();
      ctx.beginPath();
      ctx.arc(bx - r * 0.32, by - r * 0.32, r * 0.22, 0, TAU);
      ctx.fillStyle = 'rgba(255,255,255,0.9)';
      ctx.fill();
      ctx.restore();
    }

    if ((pose.thought || 0) > 0.01) {
      const tx = mx(CX + 132);
      const ty = 46 + (pose.thoughtBob || 0);
      ctx.save();
      ctx.globalAlpha = pose.thought;
      const puffs = [[0, 0, 21], [-19, 5, 15], [19, 5, 15], [-9, -11, 14], [10, -11, 14]];
      ctx.fillStyle = t.bubble;
      ctx.strokeStyle = ink;
      ctx.lineWidth = 3.2;
      for (const [dx, dy, r] of puffs) { ctx.beginPath(); ctx.arc(tx + dx, ty + dy, r, 0, TAU); ctx.stroke(); }
      ctx.beginPath(); ctx.arc(tx - 24, ty + 34, 5, 0, TAU); ctx.stroke();
      ctx.beginPath(); ctx.arc(tx - 29, ty + 48, 3, 0, TAU); ctx.stroke();
      for (const [dx, dy, r] of puffs) { ctx.beginPath(); ctx.arc(tx + dx, ty + dy, r, 0, TAU); ctx.fill(); }
      ctx.beginPath(); ctx.arc(tx - 24, ty + 34, 5, 0, TAU); ctx.fill();
      ctx.beginPath(); ctx.arc(tx - 29, ty + 48, 3, 0, TAU); ctx.fill();
      const fx = tx - 2, fy = ty + 1;
      ctx.fillStyle = '#6fa8dc';
      ctx.beginPath(); ctx.moveTo(fx + 8, fy); ctx.lineTo(fx + 16, fy - 6); ctx.lineTo(fx + 16, fy + 6); ctx.closePath(); ctx.fill();
      ctx.beginPath(); ctx.ellipse(fx, fy, 10.5, 6.5, 0, 0, TAU); ctx.fill();
      ctx.fillStyle = '#17110f';
      ctx.beginPath(); ctx.arc(fx - 4.5, fy - 1.5, 1.5, 0, TAU); ctx.fill();
      ctx.restore();
    }

    for (const l of pose.labels || []) {
      if (l.a < 0.01) continue;
      const lx = mx(l.x), ly = l.y;
      ctx.save();
      ctx.globalAlpha = l.a;
      ctx.translate(lx, ly + 12);
      ctx.scale(l.s, l.s);
      ctx.translate(-lx, -(ly + 12));
      const w = Math.max(20, l.text.length * 7.2 + 10);
      const h = 19;
      ctx.fillStyle = t.bubble;
      ctx.strokeStyle = t.bubbleInk;
      ctx.lineWidth = 2.0;
      ctx.beginPath();
      ctx.roundRect(lx - w / 2, ly - h / 2, w, h, 6);
      ctx.fill();
      ctx.stroke();
      ctx.fillStyle = t.bubbleInk;
      ctx.font = `800 ${l.text.length > 2 ? 10 : 12}px ui-rounded, "SF Pro Rounded", system-ui, sans-serif`;
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText(l.text, lx, ly + 0.5);
      ctx.restore();
    }
  }
}

// Scene geometry ("rig"). Everything the renderer and the brain need to know
// about where things are. Units are scene units; the scene is SCENE.w x SCENE.h
// and is scaled uniformly to the window. y grows downward (like CoreGraphics
// in a flipped NSView / SwiftUI Canvas).
//
// Full-body sitting cat behind a sleek 65% mechanical keyboard, with a mouse
// positioned within natural leaning reach.

import { ROWS, UNITS_WIDE } from './keymap.js';

export const SCENE = { w: 480, h: 420 };
export const CX = 222; // cat & keyboard centre line

export const MAT = { x: 34, y: 326, w: 412, h: 80, r: 20, stitchInset: 6 };

// Sleek 65% mechanical keyboard sitting low so the entire sitting cat is visible above.
export const KB = {
  topY: 334, bottomY: 394,
  topHalfW: 118, bottomHalfW: 130,
  pad: 6,          // case border around the key field
  depth: 7,        // visible front face thickness
  caseR: 10,
  keyGap: 1.5,
  keyR: 2.4,
  capLip: 2.2,     // darker lip under each cap (3D feel)
  pressDepth: 1.8, // how far a pressed cap sinks
};

// Mouse sits right next to the keyboard so the cat naturally leans over to reach it.
export const MOUSE = { x: 378, y: 364, rx: 18, ry: 23, maxTravel: 8 };

// Full sitting cat anchors (neutral pose; the renderer applies body lean/stretch & 2.5D head pitch/yaw).
export const CAT = {
  body: { top: 162, bottom: 328, neckHalfW: 44, baseHalfW: 78 },
  head: { cx: CX, cy: 134, pivotY: 176 }, // smooth organic neck pivot
  eyeL: { x: CX - 22, y: 128 }, eyeR: { x: CX + 22, y: 128 },
  eyeR_: 14.5,          // base iris size (drawn as sleek feline almond oval)
  pupil: { slitRx: 3.4, roundRx: 6.8, ry: 9.8, travel: 4.8 },
  nose: { x: CX, y: 146 },
  shoulderL: { x: CX - 32, y: 238 }, shoulderR: { x: CX + 32, y: 238 },
  armW: 22, inkW: 1.6,
  paw: { rx: 15, ry: 10 },
  tailBase: { x: CX - 64, y: 300 },
};

/** Paw rest spots: front paws resting naturally right behind the top of the keyboard. */
export const PAW_REST = { L: { x: CX - 25, y: 328 }, R: { x: CX + 25, y: 328 } };
/** Tucked paws for daydream / sleep: pulled close under the chest. */
export const PAW_TUCK = { L: { x: CX - 21, y: 322 }, R: { x: CX + 21, y: 322 } };

function lerp(a, b, t) { return a + (b - a) * t; }

/**
 * Map normalised keyboard coords (u: 0..1 left->right, v: 0..1 far->near) to scene.
 * Also returns the local horizontal scale (perspective) at that depth.
 */
export function kbPoint(u, v) {
  const y = lerp(KB.topY, KB.bottomY, v);
  const half = lerp(KB.topHalfW, KB.bottomHalfW, v);
  return { x: CX - half + 2 * half * u, y, sx: half / KB.bottomHalfW };
}

/** Precomputed drawn keys: { id, row, cx, cy, w, h, x, y } in scene units. */
export const KEYS = (() => {
  const keys = [];
  const nRows = ROWS.length;
  const v0 = KB.pad / (KB.bottomY - KB.topY);
  const v1 = 1 - v0;
  const rowH = (v1 - v0) / nRows;
  ROWS.forEach((row, r) => {
    let u = 0;
    for (const [id, w] of row) {
      const vc = v0 + rowH * (r + 0.5);
      const uc = (u + w / 2) / UNITS_WIDE;
      const left = kbPoint(0, vc), right = kbPoint(1, vc);
      const fieldL = left.x + KB.pad, fieldR = right.x - KB.pad;
      const unit = (fieldR - fieldL) / UNITS_WIDE;
      const cx = fieldL + (fieldR - fieldL) * uc;
      const cy = left.y;
      const kw = w * unit - KB.keyGap;
      const kh = rowH * (KB.bottomY - KB.topY) - KB.keyGap;
      keys.push({ id, row: r, cx, cy, w: kw, h: kh, x: cx - kw / 2, y: cy - kh / 2 });
      u += w;
    }
  });
  return keys;
})();
export const KEY_BY_ID = new Map(KEYS.map((k) => [k.id, k]));

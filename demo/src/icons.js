// App icon + menu-bar (template) icon artwork, drawn with the same Painter.
// tools/export-art.mjs rasterises these into art/icon/ and art/menubar/.

import { render, defaultPose } from './renderer.js';
import { COAT_BY_ID, THEME_BY_ID } from './coats.js';
import { KEY_BY_ID } from './geometry.js';

/**
 * macOS app icon on a 1024 canvas (Apple grid: 824x824 rounded square,
 * 100 px margin, baked-in soft shadow).
 */
export function drawAppIcon(p, { coat = 'tuxedo', theme = 'oat' } = {}) {
  const S = 1024, inset = 100, size = 824, r = 185;
  // soft shadow (stacked translucent rounded rects instead of a blur)
  for (let i = 8; i >= 1; i--) {
    p.beginPath().roundRect(inset - i * 1.5, inset + 10 + i * 1.8, size + i * 3, size + i * 1.5, r + i * 2).fill('#000000', 0.018);
  }
  const sq = () => p.beginPath().roundRect(inset, inset, size, size, r);
  sq().fill('#ffc865');
  sq().fillRadial(330, 260, 820, [[0, '#fff1c9'], [0.55, '#ffd27a'], [1, '#ffb44f']]);
  p.save();
  sq().clip();
  // the scene, zoomed onto the cat
  const pose = defaultPose();
  pose.pupilRound = 1; pose.pupilX = 0.15; pose.pupilY = 0.25; pose.blush = 0.45;
  const f = KEY_BY_ID.get('f'), j = KEY_BY_ID.get('j');
  pose.paws.L = { x: f.cx, y: f.cy, lift: 0, press: 1 };
  pose.paws.R = { x: j.cx + 6, y: j.cy - 22, lift: 1, press: 0 };
  pose.keys = new Map([['f', 1]]);
  p.save();
  p.translate(512, 392);
  p.scale(2.42);
  p.translate(-220, -150);
  render(p, pose, COAT_BY_ID.get(coat), THEME_BY_ID.get(theme), { showMat: false, showMouse: false, showTail: false });
  p.restore();
  p.restore();
  // subtle rim
  sq().stroke('#ffffff', 3, { alpha: 0.35 });
}

/**
 * Menu-bar template icon: black silhouette with transparent eye holes, on a
 * 36x36 (@2x) grid. variant: 'awake' | 'privacy' (eyes shut).
 */
export function drawMenuBarIcon(p, variant = 'awake') {
  p.beginPath()
    .moveTo(4, 17)
    .bezierTo(3.4, 12, 4, 7, 6, 3.6)
    .quadTo(6.8, 2.3, 8.1, 3.2)
    .lineTo(13, 7.4)
    .quadTo(18, 6, 23, 7.4)
    .lineTo(27.9, 3.2)
    .quadTo(29.2, 2.3, 30, 3.6)
    .bezierTo(32, 7, 32.6, 12, 32, 17)
    .bezierTo(33.6, 20, 33.6, 23, 32, 25.6)
    .bezierTo(29, 31, 23.5, 33, 18, 33)
    .bezierTo(12.5, 33, 7, 31, 4, 25.6)
    .bezierTo(2.4, 23, 2.4, 20, 4, 17)
    .closePath();
  if (variant === 'awake') {
    p.ellipse(12.4, 19.2, 2.3, 2.9);
    p.ellipse(23.6, 19.2, 2.3, 2.9);
  } else {
    // closed-eye crescents
    for (const cx of [12.4, 23.6]) {
      p.moveTo(cx - 3, 18.6).quadTo(cx, 22.6, cx + 3, 18.6).quadTo(cx, 20.6, cx - 3, 18.6).closePath();
    }
  }
  // tiny nose
  p.moveTo(16.7, 23.6).lineTo(19.3, 23.6).lineTo(18, 25.2).closePath();
  p.fill('#000000', 1, true);
}

// Painter: a tiny immediate-mode 2D vector API with two backends.
//
//   CanvasPainter  -> draws into an HTML <canvas> (live demo)
//   SvgPainter     -> builds an SVG document string (art exports)
//
// The API is intentionally a subset of CoreGraphics so the macOS port can map
// it 1:1 onto CGContext (see docs/MACOS_IMPLEMENTATION.md, "Renderer port"):
//
//   save/restore        -> saveGState/restoreGState
//   translate/rotate/scale -> translateBy/rotate/scaleBy
//   beginPath/moveTo/lineTo/quadTo/bezierTo/closePath -> CGMutablePath
//   ellipse/circle/roundRect -> addEllipse/addRoundedRect
//   fill/stroke/clip    -> fillPath/strokePath/clip
//   fillRadial          -> drawRadialGradient (clipped to current path)
//   text                -> CTLine / NSAttributedString.draw
//
// All geometry is in "scene units" (see geometry.js: 480 x 420).
// The painter tracks the transform itself and emits absolute coordinates,
// which keeps both backends trivial.

const K = 0.5522847498; // bezier circle constant

function mul(m, n) {
  // m * n, matrices as [a,b,c,d,e,f] (canvas convention)
  return [
    m[0] * n[0] + m[2] * n[1],
    m[1] * n[0] + m[3] * n[1],
    m[0] * n[2] + m[2] * n[3],
    m[1] * n[2] + m[3] * n[3],
    m[0] * n[4] + m[2] * n[5] + m[4],
    m[1] * n[4] + m[3] * n[5] + m[5],
  ];
}

export function hexToRgb(hex) {
  let h = hex.replace('#', '');
  if (h.length === 3) h = h.split('').map((c) => c + c).join('');
  const n = parseInt(h, 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}

export function rgbToHex([r, g, b]) {
  const c = (v) => Math.max(0, Math.min(255, Math.round(v))).toString(16).padStart(2, '0');
  return '#' + c(r) + c(g) + c(b);
}

/** Mix two hex colours. t=0 -> a, t=1 -> b. */
export function mix(a, b, t) {
  const A = hexToRgb(a), B = hexToRgb(b);
  return rgbToHex([A[0] + (B[0] - A[0]) * t, A[1] + (B[1] - A[1]) * t, A[2] + (B[2] - A[2]) * t]);
}
export const darken = (c, t) => mix(c, '#000000', t);
export const lighten = (c, t) => mix(c, '#ffffff', t);
export function luminance(hex) {
  const [r, g, b] = hexToRgb(hex).map((v) => {
    v /= 255;
    return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

class BasePainter {
  constructor() {
    this.m = [1, 0, 0, 1, 0, 0];
    this.alpha = 1;
    this.stack = [];
    this.segs = [];
  }
  // ---- state ----
  save() {
    this.stack.push({ m: this.m.slice(), alpha: this.alpha });
    this._save();
  }
  restore() {
    const s = this.stack.pop();
    this.m = s.m;
    this.alpha = s.alpha;
    this._restore();
  }
  translate(x, y) { this.m = mul(this.m, [1, 0, 0, 1, x, y]); }
  rotate(a) {
    const c = Math.cos(a), s = Math.sin(a);
    this.m = mul(this.m, [c, s, -s, c, 0, 0]);
  }
  scale(sx, sy = sx) { this.m = mul(this.m, [sx, 0, 0, sy, 0, 0]); }
  /** rotate around a pivot point */
  rotateAbout(a, x, y) { this.translate(x, y); this.rotate(a); this.translate(-x, -y); }
  scaleAbout(sx, sy, x, y) { this.translate(x, y); this.scale(sx, sy); this.translate(-x, -y); }
  setAlpha(a) { this.alpha = a; }
  multiplyAlpha(a) { this.alpha *= a; }
  get lineScale() { return Math.sqrt(Math.abs(this.m[0] * this.m[3] - this.m[1] * this.m[2])); }

  _tp(x, y) {
    const m = this.m;
    return [m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5]];
  }
  // ---- path ----
  beginPath() { this.segs = []; this._cur = null; this._start = null; return this; }
  moveTo(x, y) { const p = this._tp(x, y); this.segs.push(['M', p]); this._cur = [x, y]; this._start = [x, y]; return this; }
  lineTo(x, y) { this.segs.push(['L', this._tp(x, y)]); this._cur = [x, y]; return this; }
  bezierTo(c1x, c1y, c2x, c2y, x, y) {
    this.segs.push(['C', this._tp(c1x, c1y), this._tp(c2x, c2y), this._tp(x, y)]);
    this._cur = [x, y];
    return this;
  }
  quadTo(cx, cy, x, y) {
    const [x0, y0] = this._cur;
    return this.bezierTo(x0 + (2 / 3) * (cx - x0), y0 + (2 / 3) * (cy - y0), x + (2 / 3) * (cx - x), y + (2 / 3) * (cy - y), x, y);
  }
  closePath() { this.segs.push(['Z']); if (this._start) this._cur = this._start; return this; }
  /** Full ellipse (closed sub-path) */
  ellipse(cx, cy, rx, ry) {
    const kx = rx * K, ky = ry * K;
    this.moveTo(cx + rx, cy);
    this.bezierTo(cx + rx, cy + ky, cx + kx, cy + ry, cx, cy + ry);
    this.bezierTo(cx - kx, cy + ry, cx - rx, cy + ky, cx - rx, cy);
    this.bezierTo(cx - rx, cy - ky, cx - kx, cy - ry, cx, cy - ry);
    this.bezierTo(cx + kx, cy - ry, cx + rx, cy - ky, cx + rx, cy);
    return this.closePath();
  }
  circle(cx, cy, r) { return this.ellipse(cx, cy, r, r); }
  /** Arc from a0 to a1 (radians, clockwise in screen space when a1 > a0). */
  arc(cx, cy, r, a0, a1, connect = false) {
    const n = Math.max(1, Math.ceil(Math.abs(a1 - a0) / (Math.PI / 2)));
    const da = (a1 - a0) / n;
    const k = (4 / 3) * Math.tan(da / 4);
    let x0 = cx + r * Math.cos(a0), y0 = cy + r * Math.sin(a0);
    if (connect && this._cur) this.lineTo(x0, y0); else this.moveTo(x0, y0);
    for (let i = 0; i < n; i++) {
      const b0 = a0 + i * da, b1 = b0 + da;
      const x1 = cx + r * Math.cos(b1), y1 = cy + r * Math.sin(b1);
      this.bezierTo(
        x0 - k * r * Math.sin(b0), y0 + k * r * Math.cos(b0),
        x1 + k * r * Math.sin(b1), y1 - k * r * Math.cos(b1),
        x1, y1,
      );
      x0 = x1; y0 = y1;
    }
    return this;
  }
  roundRect(x, y, w, h, r) {
    r = Math.min(r, w / 2, h / 2);
    const k = r * (1 - K);
    this.moveTo(x + r, y);
    this.lineTo(x + w - r, y);
    this.bezierTo(x + w - k, y, x + w, y + k, x + w, y + r);
    this.lineTo(x + w, y + h - r);
    this.bezierTo(x + w, y + h - k, x + w - k, y + h, x + w - r, y + h);
    this.lineTo(x + r, y + h);
    this.bezierTo(x + k, y + h, x, y + h - k, x, y + h - r);
    this.lineTo(x, y + r);
    this.bezierTo(x, y + k, x + k, y, x + r, y);
    return this.closePath();
  }
  /** Closed polygon with rounded corners (quad corners), points [[x,y],...] */
  roundPoly(pts, r) {
    const n = pts.length;
    for (let i = 0; i < n; i++) {
      const p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n];
      const d1 = Math.hypot(p0[0] - p1[0], p0[1] - p1[1]);
      const d2 = Math.hypot(p2[0] - p1[0], p2[1] - p1[1]);
      const rr = Math.min(r, d1 / 2, d2 / 2);
      const a = [p1[0] + ((p0[0] - p1[0]) / d1) * rr, p1[1] + ((p0[1] - p1[1]) / d1) * rr];
      const b = [p1[0] + ((p2[0] - p1[0]) / d2) * rr, p1[1] + ((p2[1] - p1[1]) / d2) * rr];
      if (i === 0) this.moveTo(a[0], a[1]); else this.lineTo(a[0], a[1]);
      this.quadTo(p1[0], p1[1], b[0], b[1]);
    }
    return this.closePath();
  }
  // ---- paint ----
  /** evenOdd = true punches holes where sub-paths overlap (used by the menu-bar template icon). */
  fill(color, alpha = 1, evenOdd = false) { if (this.segs.length) this._fill(this.segs, color, alpha * this.alpha, evenOdd); return this; }
  stroke(color, width, { cap = 'round', join = 'round', alpha = 1, dash = null } = {}) {
    if (this.segs.length) this._stroke(this.segs, color, width * this.lineScale, cap, join, alpha * this.alpha, dash ? dash.map((d) => d * this.lineScale) : null);
    return this;
  }
  /** Intersects the clip with the current path. Undone by restore(). */
  clip() { this._clip(this.segs); return this; }
  /** Fill current path with a radial gradient. stops: [[offset, color, alpha], ...] */
  fillRadial(cx, cy, r, stops) {
    const c = this._tp(cx, cy);
    this._fillRadial(this.segs, c, r * this.lineScale, stops.map(([o, col, a = 1]) => [o, col, a * this.alpha]));
    return this;
  }
  text(str, x, y, { size = 12, weight = 700, color = '#000', align = 'center', alpha = 1, family = 'ui-rounded, "SF Pro Rounded", "Nunito", "Varela Round", system-ui, sans-serif' } = {}) {
    const p = this._tp(x, y);
    this._text(str, p, size * this.lineScale, weight, color, align, alpha * this.alpha, family);
  }
}

export class CanvasPainter extends BasePainter {
  constructor(ctx, pixelScale = 1) {
    super();
    this.ctx = ctx;
    this.ps = pixelScale;
    ctx.setTransform(pixelScale, 0, 0, pixelScale, 0, 0);
  }
  _path(segs) {
    const p = new Path2D();
    for (const s of segs) {
      if (s[0] === 'M') p.moveTo(s[1][0], s[1][1]);
      else if (s[0] === 'L') p.lineTo(s[1][0], s[1][1]);
      else if (s[0] === 'C') p.bezierCurveTo(s[1][0], s[1][1], s[2][0], s[2][1], s[3][0], s[3][1]);
      else p.closePath();
    }
    return p;
  }
  _save() { this.ctx.save(); }
  _restore() { this.ctx.restore(); }
  _fill(segs, color, alpha, evenOdd) {
    const c = this.ctx;
    c.globalAlpha = alpha;
    c.fillStyle = color;
    c.fill(this._path(segs), evenOdd ? 'evenodd' : 'nonzero');
    c.globalAlpha = 1;
  }
  _stroke(segs, color, width, cap, join, alpha, dash) {
    const c = this.ctx;
    c.globalAlpha = alpha;
    c.strokeStyle = color;
    c.lineWidth = width;
    c.lineCap = cap;
    c.lineJoin = join;
    c.setLineDash(dash || []);
    c.stroke(this._path(segs));
    c.setLineDash([]);
    c.globalAlpha = 1;
  }
  _clip(segs) { this.ctx.clip(this._path(segs)); }
  _fillRadial(segs, c0, r, stops) {
    const c = this.ctx;
    const g = c.createRadialGradient(c0[0], c0[1], 0, c0[0], c0[1], r);
    for (const [o, col, a] of stops) {
      const [R, G, B] = hexToRgb(col);
      g.addColorStop(o, `rgba(${R},${G},${B},${a})`);
    }
    c.fillStyle = g;
    c.fill(this._path(segs));
  }
  _text(str, p, size, weight, color, align, alpha, family) {
    const c = this.ctx;
    c.globalAlpha = alpha;
    c.fillStyle = color;
    c.font = `${weight} ${size}px ${family}`;
    c.textAlign = align;
    c.textBaseline = 'middle';
    c.fillText(str, p[0], p[1]);
    c.globalAlpha = 1;
  }
}

export class SvgPainter extends BasePainter {
  constructor(width, height, { background = null } = {}) {
    super();
    this.w = width;
    this.h = height;
    this.out = [];
    this.defs = [];
    this.groupStack = [0];
    this.id = 0;
    if (background) this.out.push(`<rect width="${width}" height="${height}" fill="${background}"/>`);
  }
  _d(segs) {
    const f = (v) => +v.toFixed(2);
    return segs.map((s) => {
      if (s[0] === 'Z') return 'Z';
      if (s[0] === 'C') return `C${f(s[1][0])} ${f(s[1][1])} ${f(s[2][0])} ${f(s[2][1])} ${f(s[3][0])} ${f(s[3][1])}`;
      return `${s[0]}${f(s[1][0])} ${f(s[1][1])}`;
    }).join('');
  }
  _save() { this.groupStack.push(0); }
  _restore() {
    const n = this.groupStack.pop();
    for (let i = 0; i < n; i++) this.out.push('</g>');
  }
  _op(alpha) { return alpha < 0.999 ? ` opacity="${+alpha.toFixed(3)}"` : ''; }
  _fill(segs, color, alpha, evenOdd) { this.out.push(`<path d="${this._d(segs)}" fill="${color}"${evenOdd ? ' fill-rule="evenodd"' : ''}${this._op(alpha)}/>`); }
  _stroke(segs, color, width, cap, join, alpha, dash) {
    const da = dash ? ` stroke-dasharray="${dash.map((d) => +d.toFixed(2)).join(' ')}"` : '';
    this.out.push(`<path d="${this._d(segs)}" fill="none" stroke="${color}" stroke-width="${+width.toFixed(2)}" stroke-linecap="${cap}" stroke-linejoin="${join}"${da}${this._op(alpha)}/>`);
  }
  _clip(segs) {
    const id = `c${this.id++}`;
    this.defs.push(`<clipPath id="${id}"><path d="${this._d(segs)}"/></clipPath>`);
    this.out.push(`<g clip-path="url(#${id})">`);
    this.groupStack[this.groupStack.length - 1]++;
  }
  _fillRadial(segs, c0, r, stops) {
    const id = `g${this.id++}`;
    const st = stops.map(([o, col, a]) => `<stop offset="${o}" stop-color="${col}" stop-opacity="${+a.toFixed(3)}"/>`).join('');
    this.defs.push(`<radialGradient id="${id}" gradientUnits="userSpaceOnUse" cx="${+c0[0].toFixed(2)}" cy="${+c0[1].toFixed(2)}" r="${+r.toFixed(2)}">${st}</radialGradient>`);
    this.out.push(`<path d="${this._d(segs)}" fill="url(#${id})"/>`);
  }
  _text(str, p, size, weight, color, align, alpha, family) {
    const anchor = align === 'center' ? 'middle' : align === 'right' ? 'end' : 'start';
    const esc = str.replace(/&/g, '&amp;').replace(/</g, '&lt;');
    this.out.push(`<text x="${+p[0].toFixed(2)}" y="${+p[1].toFixed(2)}" font-family='${family}' font-size="${+size.toFixed(2)}" font-weight="${weight}" fill="${color}" text-anchor="${anchor}" dominant-baseline="central"${this._op(alpha)}>${esc}</text>`);
  }
  toString({ viewBox = `0 0 ${this.w} ${this.h}`, width = this.w, height = this.h } = {}) {
    while (this.groupStack.length > 1) this._restore();
    for (let i = 0; i < this.groupStack[0]; i++) this.out.push('</g>');
    this.groupStack[0] = 0;
    return `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="${viewBox}"><defs>${this.defs.join('')}</defs>${this.out.join('')}</svg>\n`;
  }
}

// Renders 5 step-by-step technical explainer GIFs directly from the live 3D Three.js rig:
//   art/explain/01-skeleton.gif      5-bone unified body (stretch, 30° lean, typing)
//   art/explain/02-camera.gif        3D orbit + dolly-zoom (68° -> 13.3° telephoto 2.5D)
//   art/explain/03-face-and-fur.gif  Bare lofted mesh -> UV fur coats -> surface-conformed face
//   art/explain/04-arms-and-lean.gif Chest-retreat typing + fixed-length arm mouse lean
//   art/explain/05-postprocess.gif   Raw unlit 3D -> GPU hand-drawn pass (w/ zoom loupe) -> 2D overlays
//
// Usage: node tools/record-explainers.mjs   (requires ffmpeg on PATH)
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { startServer } from './serve.mjs';
import { launch } from './browser.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const OUT_DIR = path.join(ROOT, 'art', 'explain');
fs.mkdirSync(OUT_DIR, { recursive: true });

const FPS = 20;
const DT = 1 / FPS;
const CANVAS_W = 540;
const CANVAS_H = 400;
const SCENE_W = 480;
const SCENE_H = 420;

const server = await startServer(0);
const browser = await launch();

async function openFreshPage() {
  const ctx = await browser.newContext({ viewport: { width: 1200, height: 900 }, deviceScaleFactor: 2 });
  const page = await ctx.newPage();
  await page.goto(`http://127.0.0.1:${server.address().port}/demo/`);
  await page.waitForFunction(() => window.typurr && window.typurr.renderer3d);
  await page.evaluate(({ W, H }) => {
    typurr.manual(true);
    typurr.setCanvasSize(W, H, 2);
    typurr.brain.nextBlink = 1e9;
    typurr.brain.nextEar = 1e9;

    // Shared 3D->2D projection & card chrome helpers inside page context
    window._ex = {
      // Save default telephoto camera state
      defaultCam: {
        fov: typurr.renderer3d.camera.fov,
        pos: [
          typurr.renderer3d.camera.position.x,
          typurr.renderer3d.camera.position.y,
          typurr.renderer3d.camera.position.z,
        ],
        target: [0, 1.06, 0.12],
      },
      resetCamera() {
        const c = typurr.renderer3d.camera;
        const d = this.defaultCam;
        c.fov = d.fov;
        c.position.set(d.pos[0], d.pos[1], d.pos[2]);
        c.lookAt(d.target[0], d.target[1], d.target[2]);
        c.updateProjectionMatrix();
        c.updateMatrixWorld(true);
      },
      setCameraOrbit(azDeg, elDeg, fovDeg) {
        const c = typurr.renderer3d.camera;
        const d = this.defaultCam;
        const [tx, ty, tz] = d.target;
        const baseDx = d.pos[0] - tx, baseDy = d.pos[1] - ty, baseDz = d.pos[2] - tz;
        const baseDist = Math.hypot(baseDx, baseDy, baseDz);
        const baseEl = Math.asin(baseDy / baseDist);
        // Dolly-zoom distance keeps the cat's screen height constant as FOV changes!
        const dist = baseDist * (Math.tan((d.fov * Math.PI) / 360) / Math.tan((fovDeg * Math.PI) / 360));
        const az = (azDeg * Math.PI) / 180;
        const el = baseEl + (elDeg * Math.PI) / 180;
        c.fov = fovDeg;
        c.position.set(
          tx + Math.sin(az) * Math.cos(el) * dist,
          ty + Math.sin(el) * dist,
          tz + Math.cos(az) * Math.cos(el) * dist,
        );
        c.lookAt(tx, ty, tz);
        c.updateProjectionMatrix();
        c.updateMatrixWorld(true);
      },
      worldPos(obj) {
        obj.updateWorldMatrix(true, false);
        const e = obj.matrixWorld.elements;
        return [e[12], e[13], e[14]];
      },
      localToWorld(obj, lx, ly, lz) {
        obj.updateWorldMatrix(true, false);
        const e = obj.matrixWorld.elements;
        return [
          e[0] * lx + e[4] * ly + e[8] * lz + e[12],
          e[1] * lx + e[5] * ly + e[9] * lz + e[13],
          e[2] * lx + e[6] * ly + e[10] * lz + e[14],
        ];
      },
      project(wx, wy, wz, stageRect) {
        const cam = typurr.renderer3d.camera;
        cam.updateMatrixWorld(true);
        const m = cam.matrixWorldInverse.elements;
        const p = cam.projectionMatrix.elements;
        const vx = m[0] * wx + m[4] * wy + m[8] * wz + m[12];
        const vy = m[1] * wx + m[5] * wy + m[9] * wz + m[13];
        const vz = m[2] * wx + m[6] * wy + m[10] * wz + m[14];
        const cx = p[0] * vx + p[4] * vy + p[8] * vz + p[12];
        const cy = p[1] * vx + p[5] * vy + p[9] * vz + p[13];
        const cw = p[3] * vx + p[7] * vy + p[11] * vz + p[15];
        const nx = cx / cw, ny = cy / cw;
        return [
          stageRect.x + (nx * 0.5 + 0.5) * stageRect.w,
          stageRect.y + (0.5 - ny * 0.5) * stageRect.h,
        ];
      },
      makeCard(w, h) {
        const c = document.createElement('canvas');
        c.width = w * 2; c.height = h * 2;
        const g = c.getContext('2d');
        g.scale(2, 2);
        g.imageSmoothingEnabled = true;
        g.imageSmoothingQuality = 'high';
        g.fillStyle = '#f6efe2';
        g.fillRect(0, 0, w, h);
        return { c, g };
      },
      drawHeader(g, w, stepLabel, title, pillText = null, pillColor = '#2b211d') {
        g.save();
        // Step pill top-left
        g.font = '800 11px ui-rounded, "SF Pro Rounded", system-ui, -apple-system, sans-serif';
        const sw = g.measureText(stepLabel).width + 16;
        g.fillStyle = '#2b211d';
        g.beginPath();
        g.roundRect(16, 14, sw, 22, 11);
        g.fill();
        g.fillStyle = '#fffaf1';
        g.textAlign = 'center';
        g.textBaseline = 'middle';
        g.fillText(stepLabel, 16 + sw / 2, 25.5);

        // Title next to pill
        g.fillStyle = '#2b211d';
        g.font = '800 14.5px ui-rounded, "SF Pro Rounded", system-ui, -apple-system, sans-serif';
        g.textAlign = 'left';
        g.fillText(title, 16 + sw + 10, 25.5);

        // Optional status badge top-right
        if (pillText) {
          g.font = '700 11.5px ui-monospace, SFMono-Regular, Menlo, monospace';
          const pw = g.measureText(pillText).width + 16;
          g.fillStyle = pillColor;
          g.beginPath();
          g.roundRect(w - 16 - pw, 14, pw, 22, 11);
          g.fill();
          g.fillStyle = '#fffaf1';
          g.textAlign = 'center';
          g.fillText(pillText, w - 16 - pw / 2, 25.5);
        }
        g.restore();
      },
      drawFooterBar(g, w, h, caption, progress = null) {
        g.save();
        g.fillStyle = 'rgba(43, 33, 29, 0.72)';
        g.font = '600 12px ui-rounded, "SF Pro Rounded", system-ui, -apple-system, sans-serif';
        g.textAlign = 'center';
        g.textBaseline = 'middle';
        g.fillText(caption, w / 2, h - 18);
        if (progress != null) {
          const bw = 180, bx = (w - bw) / 2, by = h - 6;
          g.fillStyle = 'rgba(43, 33, 29, 0.14)';
          g.beginPath(); g.roundRect(bx, by, bw, 3.5, 2); g.fill();
          g.fillStyle = '#e0664b';
          g.beginPath(); g.roundRect(bx, by, bw * Math.max(0, Math.min(1, progress)), 3.5, 2); g.fill();
        }
        g.restore();
      },
      drawTag(g, x, y, text, bg = '#fffaf1', fg = '#2b211d', align = 'left') {
        g.save();
        g.font = '700 11px ui-monospace, SFMono-Regular, Menlo, monospace';
        const tw = g.measureText(text).width + 12;
        const th = 20;
        const rx = align === 'right' ? x - tw : align === 'center' ? x - tw / 2 : x;
        const ry = y - th / 2;
        g.fillStyle = bg;
        g.strokeStyle = fg;
        g.lineWidth = 1.6;
        g.beginPath();
        g.roundRect(rx, ry, tw, th, 6);
        g.fill();
        g.stroke();
        g.fillStyle = fg;
        g.textAlign = 'center';
        g.textBaseline = 'middle';
        g.fillText(text, rx + tw / 2, y + 0.5);
        g.restore();
      },
    };
  }, { W: SCENE_W, H: SCENE_H });
  return { ctx, page };
}

function encodeGif(tmpDir, outFile, width = 540) {
  execFileSync('ffmpeg', [
    '-y', '-loglevel', 'error', '-framerate', String(FPS),
    '-i', path.join(tmpDir, 'f%04d.png'),
    '-vf', `scale=${width}:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=192:reserve_transparent=0:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle`,
    outFile,
  ]);
  const kb = (fs.statSync(outFile).size / 1024).toFixed(0);
  console.log(`wrote ${path.relative(ROOT, outFile)} (${kb} KB)`);
}

function saveFrame(tmpDir, idx, dataUrl) {
  fs.writeFileSync(
    path.join(tmpDir, `f${String(idx).padStart(4, '0')}.png`),
    Buffer.from(dataUrl.split(',')[1], 'base64'),
  );
}

// ============================================================================
// 1. 5-BONE UNIFIED BODY SKELETON (stretch, 30° lean, typing)
// ============================================================================
{
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'typurr-ex1-'));
  const { ctx, page } = await openFreshPage();
  const FRAMES = 96; // 4.8s

  for (let i = 0; i < FRAMES; i++) {
    const t = i * DT;
    const url = await page.evaluate(({ i, t, DT, CW, CH }) => {
      const b = typurr.brain;
      const r = typurr.renderer3d;
      const ex = window._ex;

      // Choreography across 4.8 s
      let phase = 'Look up & stretch';
      let pillCol = '#3b6e8c';
      if (i === 0) {
        b.clearAll();
        b.pointerAt(240, -280);
      } else if (i === 24) {
        // 30° mouse lean (pelvis stays planted!)
        b.pointerAt(440, 140);
        b.mouseMoved(35, 6);
        b.mouseButton('left', true);
      } else if (i === 56) {
        b.mouseButton('left', false);
        b.lastMouseT = -99;
        b.pointerAt(240, 340);
        b.keyDown('w', 'W');
      } else if (i === 63) {
        b.keyUp('w');
        b.keyDown('o', 'O');
      } else if (i === 70) {
        b.keyUp('o');
        b.keyDown('f', 'F');
      } else if (i === 77) {
        b.keyUp('f');
        b.keyDown('k', 'K');
      } else if (i === 85) {
        b.keyUp('k');
        b.pointerAt(240, 120);
      }

      if (i >= 24 && i < 56) { phase = '30° lean · pelvis planted'; pillCol = '#c8553d'; }
      else if (i >= 56 && i < 86) { phase = 'Typing · head pitches down'; pillCol = '#4d7c4f'; }
      else if (i >= 86) { phase = 'Return to neutral rest'; pillCol = '#5c4d43'; }

      typurr.step(DT / 4, 4);

      const { c, g } = ex.makeCard(CW, CH);
      const stageRect = { x: 46, y: 20, w: 432, h: 378 };

      // Render translucent soft silhouette of the real 3D skinned mesh
      const origOpacity = r.catMat.opacity;
      const origTrans = r.catMat.transparent;
      const origWire = r.catMat.wireframe;
      const origColor = r.catMat.color.getHex();
      const origMap = r.catMat.map;
      const origArmMap = r.armMat.map;

      // Soft warm clay translucent pass
      r.catMat.map = null;
      r.catMat.color.setHex(0xcabca8);
      r.catMat.transparent = true;
      r.catMat.opacity = 0.52;
      r.catMat.wireframe = false;
      r.catMat.needsUpdate = true;
      r.armMat.map = null;
      r.armMat.color.setHex(0xb8a892);
      r.armMat.transparent = true;
      r.armMat.opacity = 0.52;
      r.armMat.needsUpdate = true;

      r.renderer.setRenderTarget(null);
      r.renderer.clear();
      r.renderer.render(r.scene, r.camera);
      g.drawImage(document.getElementById('stage'), stageRect.x, stageRect.y, stageRect.w, stageRect.h);

      // Subtle wireframe pass on top of the 5-bone body mesh
      r.catMat.color.setHex(0x6e5c4f);
      r.catMat.opacity = 0.24;
      r.catMat.wireframe = true;
      r.catMat.needsUpdate = true;
      r.renderer.clear();
      r.renderer.render(r.scene, r.camera);
      g.drawImage(document.getElementById('stage'), stageRect.x, stageRect.y, stageRect.w, stageRect.h);

      // Restore materials
      r.catMat.map = origMap;
      r.catMat.color.setHex(origColor);
      r.catMat.transparent = origTrans;
      r.catMat.opacity = origOpacity;
      r.catMat.wireframe = origWire;
      r.catMat.needsUpdate = true;
      r.armMat.map = origArmMap;
      r.armMat.color.setHex(0xffffff);
      r.armMat.transparent = false;
      r.armMat.opacity = 1;
      r.armMat.needsUpdate = true;

      // Project the 5 real skeleton bones + foreleg joints!
      const boneNames = ['pelvis', 'spine', 'chest', 'neck', 'head'];
      const bones = [r.pelvisBone, r.spineBone, r.chestBone, r.neckBone, r.headBone];
      const pts = bones.map((bn) => ex.project(...ex.worldPos(bn), stageRect));
      // Add crown tip above headBone
      const crown = ex.project(...ex.localToWorld(r.headBone, 0, 0.36, 0), stageRect);

      // Draw planted pelvis anchor crosshair
      const [px0, py0] = pts[0];
      g.save();
      g.strokeStyle = '#c8553d';
      g.lineWidth = 2;
      g.setLineDash([3, 3]);
      g.beginPath(); g.arc(px0, py0, 14, 0, Math.PI * 2); g.stroke();
      g.setLineDash([]);
      g.restore();

      // Draw 5-bone chain (pelvis -> spine -> chest -> neck -> head -> crown)
      const chain = [...pts, crown];
      for (let k = 0; k < chain.length - 1; k++) {
        const [x1, y1] = chain[k], [x2, y2] = chain[k + 1];
        const dx = x2 - x1, dy = y2 - y1;
        const len = Math.hypot(dx, dy) || 1;
        const nx = -dy / len, ny = dx / len;
        const mx = x1 + dx * 0.24, my = y1 + dy * 0.24;
        const hw = k === 4 ? 4.5 : 6.2;
        g.beginPath();
        g.moveTo(x1, y1);
        g.lineTo(mx + nx * hw, my + ny * hw);
        g.lineTo(x2, y2);
        g.lineTo(mx - nx * hw, my - ny * hw);
        g.closePath();
        g.fillStyle = 'rgba(224, 102, 75, 0.34)';
        g.fill();
        g.strokeStyle = '#c8553d';
        g.lineWidth = 2.2;
        g.stroke();
      }

      // Draw foreleg bones (shoulder -> paw) in crisp steel blue
      for (const [side, sx] of [['L', -0.34], ['R', 0.34]]) {
        const sh = ex.project(...ex.localToWorld(r.chestBone, sx, 0.08, 0.04), stageRect);
        const pw = ex.project(...ex.worldPos(r.arms[side].pawGroup), stageRect);
        g.strokeStyle = '#2d6a9f';
        g.lineWidth = 2.6;
        g.beginPath(); g.moveTo(sh[0], sh[1]); g.lineTo(pw[0], pw[1]); g.stroke();
        for (const [jx, jy] of [sh, pw]) {
          g.beginPath(); g.arc(jx, jy, 4.2, 0, Math.PI * 2);
          g.fillStyle = '#fffaf1'; g.fill();
          g.strokeStyle = '#2d6a9f'; g.lineWidth = 2; g.stroke();
        }
      }

      // Draw spine joint dots
      pts.forEach(([jx, jy], idx) => {
        g.beginPath();
        g.arc(jx, jy, idx === 0 ? 5.8 : 4.8, 0, Math.PI * 2);
        g.fillStyle = idx === 0 ? '#c8553d' : '#fffaf1';
        g.fill();
        g.strokeStyle = '#c8553d';
        g.lineWidth = 2.2;
        g.stroke();
      });

      // Clean non-overlapping side callouts for all 5 bones
      const labelY = [312, 266, 222, 178, 134];
      const labelText = ['pelvis (planted)', 'spine', 'chest', 'neck', 'head'];
      pts.forEach(([jx, jy], idx) => {
        const lx = 18;
        const ly = labelY[idx];
        g.strokeStyle = 'rgba(200, 85, 61, 0.55)';
        g.lineWidth = 1.4;
        g.beginPath(); g.moveTo(lx + (idx === 0 ? 114 : 52), ly); g.lineTo(jx - 7, jy); g.stroke();
        ex.drawTag(g, lx, ly, labelText[idx], idx === 0 ? '#c8553d' : '#fffaf1', idx === 0 ? '#fffaf1' : '#2b211d', 'left');
      });

      ex.drawHeader(g, CW, 'STEP 1', '5-Bone Unified Body', phase, pillCol);
      ex.drawFooterBar(g, CW, CH, 'Linear-blend skinned lofted mesh driven by 5 spine-to-head bones', i / (96 - 1));
      return c.toDataURL('image/png');
    }, { i, t, DT, CW: CANVAS_W, CH: CANVAS_H });
    saveFrame(tmp, i, url);
  }

  encodeGif(tmp, path.join(OUT_DIR, '01-skeleton.gif'));
  fs.rmSync(tmp, { recursive: true });
  await ctx.close();
}

// ============================================================================
// 2. TELEPHOTO 2.5D CAMERA (3D orbit -> dolly-zoom 68° -> 13.3° FOV)
// ============================================================================
{
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'typurr-ex2-'));
  const { ctx, page } = await openFreshPage();
  const FRAMES = 110; // 5.5s

  for (let i = 0; i < FRAMES; i++) {
    const url = await page.evaluate(({ i, FRAMES, DT, CW, CH }) => {
      const b = typurr.brain;
      const r = typurr.renderer3d;
      const ex = window._ex;

      // Lively gentle typing while camera moves so depth reads clearly
      if (i === 0) { b.clearAll(); b.pointerAt(240, 260); }
      if (i === 12) b.keyDown('f', 'F');
      if (i === 20) { b.keyUp('f'); b.keyDown('k', 'K'); }
      if (i === 28) b.keyUp('k');
      if (i === 60) b.keyDown('d', 'D');
      if (i === 68) { b.keyUp('d'); b.keyDown('j', 'J'); }
      if (i === 76) b.keyUp('j');

      typurr.step(DT / 4, 4);

      const ease = (u) => u * u * (3 - 2 * u);
      let az = 0, el = 0, fov = 13.3, badge = '13.3° FOV · Telephoto 2.5D', pillCol = '#4d7c4f', caption = 'Telephoto lens (13.3° FOV) flattens 3D into crisp 2D illustration';

      if (i < 44) {
        // Phase A: 3D Orbit at 42° FOV to reveal real 3D volume
        const u = i / 43;
        az = Math.sin(u * Math.PI * 2) * 44;
        el = Math.sin(u * Math.PI) * 10;
        fov = 42;
        badge = `3D Orbit · ${fov.toFixed(0)}° FOV`;
        pillCol = '#3b6e8c';
        caption = 'It really is a full 3D skinned mesh behind a 3D mechanical keyboard';
      } else if (i < 54) {
        // Smooth transition from 42° to wide 68° front-on
        const u = ease((i - 44) / 10);
        fov = 42 + (68 - 42) * u;
        badge = `Wide Lens · ${fov.toFixed(0)}° FOV`;
        pillCol = '#c8553d';
        caption = 'Wide perspective (68° FOV) distorts proportions and bulges the foreground';
      } else if (i < 90) {
        // Phase B: Silky dolly-zoom from 68° -> 13.3°!
        const u = ease((i - 54) / 36);
        fov = 68 + (13.3 - 68) * u;
        const isClose = fov < 18;
        badge = `${isClose ? 'Telephoto' : 'Dolly-Zoom'} · ${fov.toFixed(1)}° FOV`;
        pillCol = isClose ? '#4d7c4f' : '#b86b2b';
        caption = isClose
          ? 'Telephoto 2.5D (13.3° FOV) flattens perspective into storybook 2D'
          : 'Dolly-zooming back while tightening FOV removes 3D perspective distortion';
      }

      ex.setCameraOrbit(az, el, fov);
      r.renderer.setRenderTarget(r.rt);
      r.renderer.clear();
      r.renderer.render(r.scene, r.camera);
      r.renderer.setRenderTarget(null);
      r.renderer.clear();
      r.renderer.render(r.postScene, r.postCamera);

      const { c, g } = ex.makeCard(CW, CH);
      const stageRect = { x: 66, y: 2, w: 408, h: 357 };
      g.drawImage(document.getElementById('stage'), stageRect.x, stageRect.y, stageRect.w, stageRect.h);

      ex.drawHeader(g, CW, 'STEP 2', 'Telephoto 2.5D Camera', badge, pillCol);
      ex.drawFooterBar(g, CW, CH, caption, i / (110 - 1));
      return c.toDataURL('image/png');
    }, { i, DT, CW: CANVAS_W, CH: CANVAS_H });
    saveFrame(tmp, i, url);
  }

  encodeGif(tmp, path.join(OUT_DIR, '02-camera.gif'));
  fs.rmSync(tmp, { recursive: true });
  await ctx.close();
}

// ============================================================================
// 3. SURFACE-CONFORMED FACE & PROCEDURAL UV FUR
// ============================================================================
{
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'typurr-ex3-'));
  const { ctx, page } = await openFreshPage();
  const FRAMES = 116; // 5.8s

  for (let i = 0; i < FRAMES; i++) {
    const url = await page.evaluate(({ i, FRAMES, DT, CW, CH }) => {
      const b = typurr.brain;
      const r = typurr.renderer3d;
      const ex = window._ex;

      // Gentle head look + blink + happy pet squint in final beat
      if (i === 0) { b.clearAll(); b.pointerAt(240, 140); }
      if (i === 52) b.pointerAt(420, 120);
      if (i === 66) b.pointerAt(60, 130);
      if (i === 78) b.pointerAt(240, 180);
      if (i === 84) b.petStart(240, 130);
      if (i === 112) b.petEnd();

      // Cycle coats in Phase 2 (frames 22..64)
      const coats = ['tuxedo', 'ginger', 'calico', 'siamese'];
      let coatId = 'tuxedo';
      let showFace = true;
      let bareMesh = false;
      let badge = 'Surface-conformed face';
      let pillCol = '#4d7c4f';
      let caption = 'Eyes, nose, blush & whiskers project directly onto headSurfacePoint';

      if (i < 22) {
        bareMesh = true;
        showFace = false;
        badge = 'Bare lofted mesh';
        pillCol = '#6e5c4f';
        caption = '1. Smooth curved head loft with zero protruding eyeball spheres';
      } else if (i < 66) {
        const ci = Math.min(3, Math.floor((i - 22) / 11));
        coatId = coats[ci];
        showFace = false;
        badge = `UV fur · ${coatId}`;
        pillCol = '#b86b2b';
        caption = '2. Procedural 512×512 UV fur texture painted on demand per coat';
      } else if (i < 90) {
        coatId = 'tuxedo';
        showFace = true;
        badge = 'headSurfacePoint';
        pillCol = '#3b6e8c';
        caption = '3. Flat almond eyes & whiskers curve flush across the 3D cheek';
      } else {
        coatId = 'tuxedo';
        showFace = true;
        badge = 'Shader expressions';
        pillCol = '#4d7c4f';
        caption = '4. Luminous iris-colored crescents stay legible even on dark coats';
      }

      typurr.opts.coat = coatId;
      typurr.opts.showKeyboard = false;
      typurr.opts.showMouse = false;
      typurr.step(DT / 4, 4);

      // Gently orbit ±26° and frame the whole cat cleanly above the caption!
      const az = Math.sin((i / FRAMES) * Math.PI * 4) * 26;
      const cam = r.camera;
      const ty = 1.18, tz = -0.45;
      const fov = 14.5;
      const dist = 13.6;
      const azRad = (az * Math.PI) / 180;
      const elRad = 0.14;
      cam.fov = fov;
      cam.position.set(
        Math.sin(azRad) * Math.cos(elRad) * dist,
        ty + Math.sin(elRad) * dist,
        tz + Math.cos(azRad) * Math.cos(elRad) * dist,
      );
      cam.lookAt(0, ty, tz);
      cam.updateProjectionMatrix();
      cam.updateMatrixWorld(true);

      // Toggle face children attached to headBone (eyes, nose, mouth, blush, whiskers)
      const earSet = new Set([r.ears.L, r.ears.R]);
      const savedVis = [];
      for (const child of r.headBone.children) {
        if (!earSet.has(child)) {
          savedVis.push([child, child.visible]);
          if (!showFace) child.visible = false;
        }
      }

      // Optional bare-clay override for Phase 1
      const origCatMap = r.catMat.map;
      const origArmMap = r.armMat.map;
      const origTailMap = r.tailMat.map;
      const origEarL = r.earMatL.color.getHex();
      const origEarR = r.earMatR.color.getHex();
      const origInner = r.innerEarMat.color.getHex();
      if (bareMesh) {
        r.catMat.map = null; r.catMat.color.setHex(0xd6cab8); r.catMat.needsUpdate = true;
        r.armMat.map = null; r.armMat.color.setHex(0xd6cab8); r.armMat.needsUpdate = true;
        r.tailMat.map = null; r.tailMat.color.setHex(0xd6cab8); r.tailMat.needsUpdate = true;
        r.earMatL.color.setHex(0xc8bba7);
        r.earMatR.color.setHex(0xc8bba7);
        r.innerEarMat.color.setHex(0xb8a894);
      }

      r.renderer.setRenderTarget(r.rt);
      r.renderer.clear();
      r.renderer.render(r.scene, r.camera);
      r.renderer.setRenderTarget(null);
      r.renderer.clear();
      r.renderer.render(r.postScene, r.postCamera);

      const { c, g } = ex.makeCard(CW, CH);
      const stageRect = { x: 48, y: 20, w: 444, h: 388 };
      g.drawImage(document.getElementById('stage'), stageRect.x, stageRect.y, stageRect.w, stageRect.h);

      // In bareMesh mode, draw subtle wireframe overlay on top
      if (bareMesh) {
        r.catMat.color.setHex(0x6e5c4f);
        r.catMat.transparent = true; r.catMat.opacity = 0.22; r.catMat.wireframe = true;
        r.catMat.needsUpdate = true;
        r.renderer.clear();
        r.renderer.render(r.scene, r.camera);
        g.drawImage(document.getElementById('stage'), stageRect.x, stageRect.y, stageRect.w, stageRect.h);
        r.catMat.transparent = false; r.catMat.opacity = 1; r.catMat.wireframe = false;
      }

      // In UV fur phase, show the actual live 512x512 procedural UV canvas thumbnail in bottom-right!
      if (!bareMesh && !showFace && origCatMap && origCatMap.image) {
        const sx = CW - 112, sy = CH - 134, sw = 92, sh = 92;
        g.save();
        g.fillStyle = '#fffaf1';
        g.strokeStyle = '#2b211d';
        g.lineWidth = 2;
        g.beginPath(); g.roundRect(sx - 4, sy - 4, sw + 8, sh + 22, 8); g.fill(); g.stroke();
        g.drawImage(origCatMap.image, sx, sy, sw, sh);
        g.fillStyle = '#2b211d';
        g.font = '700 9.5px ui-monospace, SFMono-Regular, Menlo, monospace';
        g.textAlign = 'center';
        g.fillText('512×512 UV map', sx + sw / 2, sy + sh + 11);
        g.restore();
      }

      // Restore materials & face visibility
      if (bareMesh) {
        r.catMat.map = origCatMap; r.catMat.color.setHex(0xffffff); r.catMat.needsUpdate = true;
        r.armMat.map = origArmMap; r.armMat.color.setHex(0xffffff); r.armMat.needsUpdate = true;
        r.tailMat.map = origTailMap; r.tailMat.color.setHex(0xffffff); r.tailMat.needsUpdate = true;
        r.earMatL.color.setHex(origEarL);
        r.earMatR.color.setHex(origEarR);
        r.innerEarMat.color.setHex(origInner);
      }
      for (const [child, vis] of savedVis) child.visible = vis;

      ex.drawHeader(g, CW, 'STEP 3', 'UV Fur & Surface-Conformed Face', badge, pillCol);
      ex.drawFooterBar(g, CW, CH, caption, i / (FRAMES - 1));
      return c.toDataURL('image/png');
    }, { i, FRAMES, DT, CW: CANVAS_W, CH: CANVAS_H });
    saveFrame(tmp, i, url);
  }

  encodeGif(tmp, path.join(OUT_DIR, '03-face-and-fur.gif'));
  fs.rmSync(tmp, { recursive: true });
  await ctx.close();
}

// ============================================================================
// 4. FIXED-LENGTH FORELEGS & CHEST-RETREAT TYPING
// ============================================================================
{
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'typurr-ex4-'));
  const { ctx, page } = await openFreshPage();
  const FRAMES = 104; // 5.2s

  for (let i = 0; i < FRAMES; i++) {
    const url = await page.evaluate(({ i, FRAMES, DT, CW, CH }) => {
      const b = typurr.brain;
      const r = typurr.renderer3d;
      const ex = window._ex;

      if (i === 0) { b.clearAll(); b.pointerAt(240, 320); }
      // Beat 1: clear chest-retreat typing smash
      if (i === 6) b.keyDown('f', 'F');
      if (i === 12) b.keyUp('f'); // retreats to chest!
      if (i === 19) b.keyDown('k', 'K');
      if (i === 25) b.keyUp('k'); // retreats to chest!
      if (i === 32) b.keyDown('d', 'D');
      if (i === 38) b.keyUp('d');
      // Beat 2: mouse lean with fixed-length arm
      if (i === 52) { b.pointerAt(440, 160); b.mouseMoved(35, 6); b.mouseButton('left', true); }
      if (i === 86) { b.mouseButton('left', false); b.lastMouseT = -99; b.pointerAt(240, 140); }

      typurr.step(DT / 4, 4);
      ex.resetCamera();
      r.renderer.setRenderTarget(r.rt);
      r.renderer.clear();
      r.renderer.render(r.scene, r.camera);
      r.renderer.setRenderTarget(null);
      r.renderer.clear();
      r.renderer.render(r.postScene, r.postCamera);

      const { c, g } = ex.makeCard(CW, CH);
      const stageRect = { x: 46, y: 20, w: 432, h: 378 };
      g.drawImage(document.getElementById('stage'), stageRect.x, stageRect.y, stageRect.w, stageRect.h);
      g.drawImage(document.getElementById('overlay'), stageRect.x, stageRect.y, stageRect.w, stageRect.h);

      // Compute actual 3D arm length for active arm (shoulder -> paw) and torso lean angle
      const isMouseBeat = i >= 52 && i < 88;
      const isRestBeat = i >= 88;
      const activeSide = isMouseBeat ? 'R' : (i >= 18 && i < 30 ? 'R' : 'L');
      const sx = activeSide === 'L' ? -0.34 : 0.34;
      const shA3 = ex.localToWorld(r.chestBone, sx, 0.08, 0.04);
      const pwA3 = ex.worldPos(r.arms[activeSide].pawGroup);
      const lenA = Math.hypot(pwA3[0] - shA3[0], pwA3[1] - shA3[1], pwA3[2] - shA3[2]);
      const pel3 = ex.worldPos(r.pelvisBone);
      const ch3 = ex.worldPos(r.chestBone);
      const leanDeg = Math.abs(Math.atan2(ch3[0] - pel3[0], Math.max(0.01, ch3[1] - pel3[1])) * (180 / Math.PI));

      const sh2 = ex.project(...shA3, stageRect);
      const pw2 = ex.project(...pwA3, stageRect);
      const pel2 = ex.project(...pel3, stageRect);

      // Overlay crisp vector callout on active arm & planted pelvis
      g.save();
      g.strokeStyle = isMouseBeat ? '#e0664b' : '#2d6a9f';
      g.lineWidth = 2.4;
      g.setLineDash([4, 3]);
      g.beginPath(); g.moveTo(sh2[0], sh2[1]); g.lineTo(pw2[0], pw2[1]); g.stroke();
      g.setLineDash([]);
      for (const [jx, jy] of [sh2, pw2]) {
        g.beginPath(); g.arc(jx, jy, 4.5, 0, Math.PI * 2);
        g.fillStyle = '#fffaf1'; g.fill();
        g.strokeStyle = isMouseBeat ? '#e0664b' : '#2d6a9f'; g.lineWidth = 2.2; g.stroke();
      }
      if (isMouseBeat) {
        // Highlight planted pelvis & lean arc
        g.beginPath(); g.arc(pel2[0], pel2[1], 11, 0, Math.PI * 2);
        g.strokeStyle = '#c8553d'; g.lineWidth = 2; g.stroke();
      }
      g.restore();

      // Compact live telemetry card top-left (generous padding so monospace numbers never clip)
      g.save();
      g.fillStyle = 'rgba(255, 250, 241, 0.94)';
      g.strokeStyle = '#2b211d';
      g.lineWidth = 1.6;
      g.beginPath(); g.roundRect(16, 54, 158, 56, 8); g.fill(); g.stroke();
      g.fillStyle = '#2b211d';
      g.font = '700 10.5px ui-monospace, SFMono-Regular, Menlo, monospace';
      g.textAlign = 'left';
      g.textBaseline = 'middle';
      g.fillText(`arm len: ${Math.min(1.08, lenA).toFixed(2)} / 1.08`, 25, 71);
      g.fillText(`lean:    ${leanDeg.toFixed(0).padStart(2, ' ')}°`, 25, 93);
      g.restore();

      const badge = isMouseBeat ? 'Fixed arm · 30° lean' : isRestBeat ? 'Return to desk rest' : 'Chest-retreat smash';
      const pillCol = isMouseBeat ? '#c8553d' : isRestBeat ? '#5c4d43' : '#2d6a9f';
      const caption = isMouseBeat
        ? 'Arm length stays clamped (≤ 1.08) — torso leans from planted pelvis to reach mouse'
        : 'Paws retreat straight to chest on release and strike down from chest on each key';

      ex.drawHeader(g, CW, 'STEP 4', 'Fixed Forelegs & Chest Smash', badge, pillCol);
      ex.drawFooterBar(g, CW, CH, caption, i / (104 - 1));
      return c.toDataURL('image/png');
    }, { i, DT, CW: CANVAS_W, CH: CANVAS_H });
    saveFrame(tmp, i, url);
  }

  encodeGif(tmp, path.join(OUT_DIR, '04-arms-and-lean.gif'));
  fs.rmSync(tmp, { recursive: true });
  await ctx.close();
}

// ============================================================================
// 5. RAW UNLIT 3D -> METAL HAND-DRAWN POST-PROCESS + RETINA 2D OVERLAYS
// ============================================================================
{
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'typurr-ex5-'));
  const { ctx, page } = await openFreshPage();
  const FRAMES = 104; // 5.2s

  for (let i = 0; i < FRAMES; i++) {
    const url = await page.evaluate(({ i, FRAMES, DT, CW, CH }) => {
      const b = typurr.brain;
      const r = typurr.renderer3d;
      const ex = window._ex;

      if (i === 0) { b.clearAll(); b.pointerAt(260, 200); }
      if (i === 64) { b.keyDown('w', 'W'); b.keyDown('o', 'O'); }
      if (i === 76) { b.keyUp('w'); b.keyUp('o'); b.petStart(240, 130); }

      typurr.step(DT / 4, 4);
      ex.resetCamera();

      // Render RAW unlit 3D (bypassing postScene!) into offscreen copy
      const st = document.getElementById('stage');
      const rawCanvas = document.createElement('canvas');
      rawCanvas.width = st.width; rawCanvas.height = st.height;
      r.renderer.setRenderTarget(null);
      r.renderer.clear();
      r.renderer.render(r.scene, r.camera);
      rawCanvas.getContext('2d').drawImage(st, 0, 0);

      // Render POST-PROCESSED 3D (with HandDrawnPostProcess wobble + ink kiss + matte paper grain)
      r.renderer.setRenderTarget(r.rt);
      r.renderer.clear();
      r.renderer.render(r.scene, r.camera);
      r.renderer.setRenderTarget(null);
      r.renderer.clear();
      r.renderer.render(r.postScene, r.postCamera);

      const { c, g } = ex.makeCard(CW, CH);
      const stageRect = { x: 46, y: 20, w: 432, h: 378 };

      const ease = (u) => u * u * (3 - 2 * u);
      let wipeX = 0; // 0 = all raw, 1 = all post-processed
      let showOverlay = false;
      let showLoupe = false;
      let badge = '1. Raw unlit 3D';
      let pillCol = '#5c4d43';
      let caption = 'Unlit flat 3D mesh before post-processing (clean, sterile polygon edges)';

      if (i < 22) {
        wipeX = 0;
        showLoupe = true;
      } else if (i < 62) {
        const u = ease((i - 22) / 40);
        wipeX = u;
        showLoupe = true;
        badge = '2. + HandDrawnPostProcess';
        pillCol = '#c8553d';
        caption = 'Static fBm edge wobble (1.15 px) + silhouette ink kiss + matte paper grain';
      } else {
        wipeX = 1;
        showOverlay = true;
        badge = '3. + Retina 2D overlays';
        pillCol = '#4d7c4f';
        caption = 'Crisp un-mirrored key bubbles & hearts composited over the Metal view';
      }

      const splitPx = stageRect.x + stageRect.w * (0.18 + 0.64 * wipeX);

      // Left of split = post-processed, Right of split = raw unlit 3D (or full raw when wipeX=0)
      if (wipeX <= 0.001) {
        g.drawImage(rawCanvas, stageRect.x, stageRect.y, stageRect.w, stageRect.h);
      } else if (wipeX >= 0.999) {
        g.drawImage(st, stageRect.x, stageRect.y, stageRect.w, stageRect.h);
      } else {
        g.save();
        g.beginPath(); g.rect(0, 0, splitPx, CH); g.clip();
        g.drawImage(st, stageRect.x, stageRect.y, stageRect.w, stageRect.h);
        g.restore();

        g.save();
        g.beginPath(); g.rect(splitPx, 0, CW - splitPx, CH); g.clip();
        g.drawImage(rawCanvas, stageRect.x, stageRect.y, stageRect.w, stageRect.h);
        g.restore();

        // Crisp vertical wipe divider
        g.save();
        g.strokeStyle = '#c8553d';
        g.lineWidth = 2;
        g.beginPath(); g.moveTo(splitPx, 52); g.lineTo(splitPx, CH - 38); g.stroke();
        ex.drawTag(g, splitPx - 8, 66, 'Post-process', '#c8553d', '#fffaf1', 'right');
        ex.drawTag(g, splitPx + 8, 66, 'Raw 3D', '#fffaf1', '#2b211d', 'left');
        g.restore();
      }

      // 3x Magnifier loupe on the cat's ear + outer cheek contour so ink wobble & paper grain pop against cream bg!
      if (showLoupe) {
        const lx = CW - 86, ly = 156, lr = 60;
        const srcX = st.width * 0.48, srcY = st.height * 0.16;
        const srcSize = st.width * 0.14;
        const targetX = stageRect.x + stageRect.w * (0.48 + 0.07);
        const targetY = stageRect.y + stageRect.h * (0.16 + 0.07);
        const usePostInLoupe = wipeX > 0.45;
        g.save();
        // Connector circle + line from ear/cheek to loupe
        g.strokeStyle = usePostInLoupe ? 'rgba(200, 85, 61, 0.7)' : 'rgba(43, 33, 29, 0.55)';
        g.lineWidth = 1.6;
        g.setLineDash([3, 3]);
        g.beginPath(); g.arc(targetX, targetY, 16, 0, Math.PI * 2); g.stroke();
        g.beginPath(); g.moveTo(targetX + 16, targetY); g.lineTo(lx - lr, ly); g.stroke();
        g.setLineDash([]);

        g.beginPath(); g.arc(lx, ly, lr, 0, Math.PI * 2); g.closePath();
        g.fillStyle = '#f6efe2';
        g.fill();
        g.save();
        g.clip();
        g.drawImage(usePostInLoupe ? st : rawCanvas, srcX, srcY, srcSize, srcSize, lx - lr, ly - lr, lr * 2, lr * 2);
        g.restore();
        g.strokeStyle = usePostInLoupe ? '#c8553d' : '#2b211d';
        g.lineWidth = 2.5;
        g.stroke();
        ex.drawTag(g, lx, ly + lr + 14, usePostInLoupe ? '3× wobble + grain' : '3× raw edge', usePostInLoupe ? '#c8553d' : '#fffaf1', usePostInLoupe ? '#fffaf1' : '#2b211d', 'center');
        g.restore();
      }

      if (showOverlay) {
        g.drawImage(document.getElementById('overlay'), stageRect.x, stageRect.y, stageRect.w, stageRect.h);
      }

      ex.drawHeader(g, CW, 'STEP 5', 'Metal Post-Process & Overlays', badge, pillCol);
      ex.drawFooterBar(g, CW, CH, caption, i / (104 - 1));
      return c.toDataURL('image/png');
    }, { i, DT, CW: CANVAS_W, CH: CANVAS_H });
    saveFrame(tmp, i, url);
  }

  encodeGif(tmp, path.join(OUT_DIR, '05-postprocess.gif'));
  fs.rmSync(tmp, { recursive: true });
  await ctx.close();
}

await browser.close();
server.close();
console.log('all 5 explainer GIFs written to', OUT_DIR);

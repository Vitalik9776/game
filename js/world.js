'use strict';

// ---------- Drawing helpers ----------
// ---------- Near-plane clipping ----------
// World polygons are clipped against a near plane in camera space before projection, so faces whose
// near edge passes close to or behind the camera never stretch or fold.
const NEAR = 1.0;

function nearD(x, y, z) { return camDepth(z, y) - NEAR; }
function projW(v) {
  const x = v[0], y = v[1], z = v[2];
  const Z = Math.max(NEAR, camDepth(z, y));
  return [vpX + (x + cvX(z) - camLat) * scaleX * F_PROJ / Z, horizonY + (camH - y) * f * F_PROJ / Z];
}
// pts: world vertices [x, y, z]; returns clipped world polygon (possibly empty)
function clipNear(pts) {
  const out = [];
  const n = pts.length;
  for (let i = 0; i < n; i++) {
    const a = pts[i], b = pts[(i + 1) % n];
    const da = nearD(a[0], a[1], a[2]), db = nearD(b[0], b[1], b[2]);
    if (da >= 0) out.push(a);
    if ((da >= 0) !== (db >= 0)) {
      const t = da / (da - db);
      out.push([a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]);
    }
  }
  return out;
}
function pathWorld(c, pts) {
  let cp = clipNear(pts);
  if (cp.length < 3) return false;
  if (CV.on) cp = cvSubdiv(cp);                       // curving street: long strips follow the bend (curve.js)
  const p0 = projW(cp[0]);
  c.moveTo(p0[0], p0[1]);
  for (let i = 1; i < cp.length; i++) { const q = projW(cp[i]); c.lineTo(q[0], q[1]); }
  c.closePath();
  return true;
}
function quad(pts, fill) {
  ctx.beginPath();
  if (!pathWorld(ctx, pts)) return;
  ctx.fillStyle = fill; ctx.fill();
}
function P(x, y, z) { return [x, y, z]; }
// batched quads: many same-colour world quads in ONE path + ONE fill (windows of a building). Layers are flushed in insertion order,
// so the draw order between colours stays as with separate quad() calls (the quads of one layer never overlap each other).
// window batch: fixed slots (draw order = slot order), projected points go into preallocated typed arrays, so batching a building
// allocates nothing beyond what quad() did (no Map, no string keys, no retained point lists, no sort)
const WB_FILL = ['rgba(0,0,0,0.10)', '#e6e1d6', '#f3d488', '#4f6882', '#edc162', '#3c5269', '#ffe39e', '#7892ad',
  'rgba(255,255,255,0.22)', '#dedad0', '#d6d0c3', 'rgba(0,0,0,0.25)'];
const WB_N = WB_FILL.length, WB_CAP = 16384, WB_PCAP = 2048;
const WB_XY = [], WB_VC = [], WB_LEN = new Int32Array(WB_N), WB_PN = new Int32Array(WB_N);
for (let i = 0; i < WB_N; i++) { WB_XY.push(new Float32Array(WB_CAP)); WB_VC.push(new Uint16Array(WB_PCAP)); }
function wbAdd(slot, pts) {
  let cp = clipNear(pts);
  if (cp.length < 3) return;
  if (CV.on) cp = cvSubdiv(cp);
  if (WB_LEN[slot] + cp.length * 2 > WB_CAP || WB_PN[slot] >= WB_PCAP) wbFlush();
  const xy = WB_XY[slot]; let o = WB_LEN[slot];
  for (let i = 0; i < cp.length; i++) { const q = projW(cp[i]); xy[o++] = q[0]; xy[o++] = q[1]; }
  WB_LEN[slot] = o; WB_VC[slot][WB_PN[slot]++] = cp.length;
}
function wbFlush() {
  for (let s = 0; s < WB_N; s++) {
    const n = WB_PN[s]; if (!n) continue;
    const xy = WB_XY[s], vc = WB_VC[s]; let o = 0;
    ctx.beginPath();
    for (let p = 0; p < n; p++) {
      const k = vc[p]; ctx.moveTo(xy[o], xy[o + 1]); o += 2;
      for (let i = 1; i < k; i++, o += 2) ctx.lineTo(xy[o], xy[o + 1]);
      ctx.closePath();
    }
    ctx.fillStyle = WB_FILL[s]; ctx.fill();
    WB_PN[s] = 0; WB_LEN[s] = 0;
  }
}
function rr(x, y, w, h, r) {
  r = Math.min(r, Math.abs(w) / 2, Math.abs(h) / 2);
  ctx.beginPath();
  ctx.moveTo(x + r, y); ctx.arcTo(x + w, y, x + w, y + h, r); ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r); ctx.arcTo(x, y, x + w, y, r); ctx.closePath();
}
function shadow(x, z, rx, alpha) {
  const p = persp(z);
  ctx.save(); ctx.globalAlpha = alpha; ctx.fillStyle = '#000';
  ctx.beginPath(); ctx.ellipse(sx(x, z), projY(z, 0) + 2 * p * f * 0.02, rx * scaleX * p, rx * scaleX * p * 0.28, 0, 0, Math.PI * 2); ctx.fill();
  ctx.restore();
}

let skyG = null, skyKey = -1;
function drawBackground() {
  // sky
  if (!skyG || skyKey !== horizonY) {   // static screen-size gradient: rebuilt only on resize
    skyKey = horizonY; skyG = ctx.createLinearGradient(0, 0, 0, horizonY + 10);
    skyG.addColorStop(0, '#3a6fd8'); skyG.addColorStop(0.6, '#7fb3f0'); skyG.addColorStop(1, '#f6d7a7');
  }
  const sky = skyG;
  ctx.fillStyle = sky; ctx.fillRect(0, 0, W, VIS_HORIZON + 12);

  // sun
  ctx.fillStyle = 'rgba(255,240,190,0.9)';
  ctx.beginPath(); ctx.arc(W * 0.72 + CV.sky * 0.5, VIS_HORIZON * 0.55, Math.min(W, H) * 0.06, 0, Math.PI * 2); ctx.fill();

  // distant skyline, scrolling slowly sideways? static with slight parallax based on player x
  const par = -player.x * scaleX * 0.02 + CV.sky;
  ctx.fillStyle = '#8aa4c8';
  const base = VIS_HORIZON + 2;
  const bw = Math.max(30, W / 22);
  for (let i = -1; i < W / bw + 2; i++) {
    const hgt = (20 + ((i * 7919) % 37)) * (H / 700);
    const x = i * bw + par + ((i * 31) % 11);
    ctx.fillRect(x, base - hgt - 10, bw * 0.7, hgt + 12);
  }
  ctx.fillStyle = '#6f8bb3';
  for (let i = -1; i < W / bw + 2; i++) {
    const hgt = (10 + ((i * 4441) % 29)) * (H / 700);
    const x = i * bw + bw * 0.45 + par * 1.4;
    ctx.fillRect(x, base - hgt - 6, bw * 0.55, hgt + 8);
  }
}

// ---------- v6: procedural textures ----------
function makeCanvas(w, h) { const c = document.createElement('canvas'); c.width = w; c.height = h; return c; }
let asphaltTex = null, paveTex = null;
function buildTextures() {
  // asphalt: grey noise + fine speckles + subtle cracks/wear
  const c = makeCanvas(256, 256), g = c.getContext('2d');
  g.fillStyle = '#4b4c4f'; g.fillRect(0, 0, 256, 256);
  const img = g.getImageData(0, 0, 256, 256), d = img.data;
  let seed = 12345;
  const rnd = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
  for (let i = 0; i < d.length; i += 4) {
    const n = (rnd() - 0.5) * 34;
    d[i] += n; d[i+1] += n; d[i+2] += n * 0.95;
  }
  g.putImageData(img, 0, 0);
  // larger soft blotches (wear / patches)
  for (let i = 0; i < 26; i++) {
    const x = rnd() * 256, y = rnd() * 256, r = 12 + rnd() * 40;
    const grd = g.createRadialGradient(x, y, 0, x, y, r);
    const dark = rnd() > 0.5;
    grd.addColorStop(0, dark ? 'rgba(20,20,22,0.13)' : 'rgba(200,200,195,0.07)');
    grd.addColorStop(1, 'rgba(0,0,0,0)');
    g.fillStyle = grd; g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); g.fill();
  }
  // small stones
  for (let i = 0; i < 900; i++) {
    g.fillStyle = rnd() > 0.5 ? 'rgba(255,255,255,0.10)' : 'rgba(0,0,0,0.16)';
    g.fillRect(rnd() * 256, rnd() * 256, 1 + rnd() * 1.5, 1 + rnd() * 1.5);
  }
  // cracks
  g.strokeStyle = 'rgba(15,15,17,0.28)'; g.lineWidth = 1;
  for (let i = 0; i < 5; i++) {
    let x = rnd() * 256, y = rnd() * 256;
    g.beginPath(); g.moveTo(x, y);
    for (let k = 0; k < 7; k++) { x += (rnd() - 0.5) * 40; y += rnd() * 25; g.lineTo(x, y); }
    g.stroke();
  }
  asphaltTex = c;

  // paving: concrete slabs with subtle variation and grain
  const p = makeCanvas(256, 256), q = p.getContext('2d');
  q.fillStyle = '#bdbab2'; q.fillRect(0, 0, 256, 256);
  const pi = q.getImageData(0, 0, 256, 256), pd = pi.data;
  for (let i = 0; i < pd.length; i += 4) {
    const n = (rnd() - 0.5) * 18;
    pd[i] += n; pd[i+1] += n; pd[i+2] += n;
  }
  q.putImageData(pi, 0, 0);
  // 2x2 slabs per tile
  for (let yy = 0; yy < 2; yy++) for (let xx = 0; xx < 2; xx++) {
    q.fillStyle = 'rgba(' + (rnd() > 0.5 ? '255,255,255,' : '0,0,0,') + (0.03 + rnd() * 0.05) + ')';
    q.fillRect(xx * 128 + 2, yy * 128 + 2, 124, 124);
  }
  q.strokeStyle = 'rgba(90,88,82,0.55)'; q.lineWidth = 2;
  for (let k = 0; k <= 2; k++) {
    q.beginPath(); q.moveTo(k * 128, 0); q.lineTo(k * 128, 256); q.stroke();
    q.beginPath(); q.moveTo(0, k * 128); q.lineTo(256, k * 128); q.stroke();
  }
  q.strokeStyle = 'rgba(255,255,255,0.25)'; q.lineWidth = 1;
  for (let k = 0; k <= 2; k++) {
    q.beginPath(); q.moveTo(k * 128 + 2, 0); q.lineTo(k * 128 + 2, 256); q.stroke();
    q.beginPath(); q.moveTo(0, k * 128 + 2); q.lineTo(256, k * 128 + 2); q.stroke();
  }
  paveTex = p;
}
buildTextures();

function zAtScreenY(sy, y) {
  const d = (camH - y) * f * F_PROJ / (sy - horizonY);
  return d - K_CAM;
}
// Perspective-correct ground texture. Original: one horizontal strip per screen scanline (rendered into a cache).
// Now: adaptive bands. Inside a band the texture uses one affine map (scale of the band's middle scanline, vertical scale fitted
// so the texture rows match the perspective at both band edges); a band grows while that map stays within GI_TOL device px of the
// true perspective map, so a few dozen bands replace hundreds of scanlines. The clip to the ground quad is unchanged.
const GI_TOL = 0.45;          // device px
const GI_M = new DOMMatrix();
function drawGroundImage(c, img, x0, x1, z0, z1, y, tilesX, tileLen, scrollZ, alpha, noClip) {
  if (!img._pattern) img._pattern = c.createPattern(img, 'repeat');
  const pat = img._pattern;
  const iw = img.width, ih = img.height;
  let top = Math.max(0, Math.floor(projY(z1, y)));
  let bot = Math.min(H, Math.ceil(projY(z0, y)));
  c.save();
  if (!noClip) {
    c.beginPath();
    if (!pathWorld(c, [P(x0, y, z0), P(x1, y, z0), P(x1, y, z1), P(x0, y, z1)])) { c.restore(); return; }
    c.clip();
  }
  c.globalAlpha = alpha == null ? 1 : alpha;
  c.fillStyle = pat;
  const curved = CV.on, W_ = Math.abs(x1 - x0) * scaleX * F_PROJ * DPR, tol = GI_TOL;
  // depth of the ground point drawn on boundary Y (css px)
  const dep = Y => { const sy = Y; return (sy - horizonY) > 0.5 ? (camH - y) * f * F_PROJ / (sy - horizonY) : 1e6; };
  // largest deviation inside (Ya, Yb) of the true perspective from the band approximation:
  //  - lateral: scale held at the middle scanline  -> |1/d - 1/dm| * width
  //  - depth: texture row linear in screen y between the edges -> |d - dl| / d * rows-per-depth (checked in caller units below)
  const dev = (Ya, Yb) => {
    const dA = dep(Ya), dB = dep(Yb), dm = dep((Ya + Yb) / 2);
    let worst = 0;
    for (let Y = Ya + 1; Y < Yb; Y++) {
      const d = dep(Y), t = (Y - Ya) / (Yb - Ya);
      const lat = Math.abs(1 / d - 1 / dm) * d * W_;
      const dl = dA + (dB - dA) * t;
      const vert = Math.abs(d - dl) / tileLen * ih * DPR;       // texture rows
      let e = Math.max(lat, vert);
      if (curved) e = Math.max(e, Math.abs(cvX(d - K_CAM) - (cvX(dA - K_CAM) + (cvX(dB - K_CAM) - cvX(dA - K_CAM)) * t)) * scaleX * F_PROJ / d * DPR);
      if (e > worst) worst = e;
    }
    return worst;
  };
  let Y0 = top;
  while (Y0 < bot) {
    let Y1 = Y0 + 1;
    while (Y1 < bot && Y1 - Y0 < 64 && dev(Y0, Y1 + 1) <= tol) Y1++;
    const dm = dep((Y0 + Y1) / 2), dA = dep(Y0), dB = dep(Y1);
    const zm = dm - K_CAM;
    const xl = sx(x0, zm), wpx = sx(x1, zm) - xl, k = wpx / (tilesX * iw);
    if (k > 0) {
      const hgt = Y1 - Y0;
      const vA = (dA - K_CAM + scrollZ) / tileLen * ih, vB = (dB - K_CAM + scrollZ) / tileLen * ih;
      let kv = (vA - vB) / hgt; if (!(kv > 0.02)) kv = 0.02;
      const vm = (zm + scrollZ) / tileLen * ih;          // texture row at the band middle (as the old per-scanline mapping)
      const m = GI_M; m.a = k; m.b = 0; m.c = 0; m.d = -1 / kv; m.e = xl; m.f = (Y0 + Y1) / 2 + vm / kv;   // pattern scale 1/kv: kv texture rows per screen px
      pat.setTransform(m);
      c.fillRect(xl - 1, Y0, wpx + 2, hgt + (Y1 < bot ? 0.02 : 0));
    }
    Y0 = Y1;
  }
  c.restore(); // restores the caller's transform (the menu lift / shake / sway translate of the main ctx must survive; never setTransform here)
}

// The textured ground is static apart from scrolling, and scrolling is periodic, so pre-render
// PHASES frames of the textured ground (one per scroll phase) and blit the matching one each frame.
const GROUND_PERIOD = 7.5; // lcm of asphalt tile 2.5 and paving tile 1.5
const PHASES = 48;
let groundCache = [], groundCacheKey = '', GM = 0;
function buildGroundCache() {
  const key = W + 'x' + H + 'x' + DPR + 'x' + GM;
  if (key === groundCacheKey && groundCache.length) return;
  groundCacheKey = key;
  groundCache = [];
  const zFar = HZ_TEX_FAR; // textured range; hzGroundFar() paints the rest
  const swOuter = ROAD_HALF + SW_W;
  for (let i = 0; i < PHASES; i++) {
    const cv = makeCanvas(Math.round((W + 2 * GM) * DPR), Math.round(H * DPR));
    const c = cv.getContext('2d');
    // cache is GM px wider than the screen on each side, so a laterally shifted blit still covers both edges
    c.setTransform(DPR, 0, 0, DPR, 0, 0);
    const ph = GROUND_PERIOD * i / PHASES;
    drawGroundImage(c, paveTex, -swOuter, -ROAD_HALF, -3, zFar, 0.12, SW_W / 1.5, 1.5, ph, 1);
    drawGroundImage(c, paveTex, ROAD_HALF, swOuter, -3, zFar, 0.12, SW_W / 1.5, 1.5, ph, 1);
    drawGroundImage(c, asphaltTex, -ROAD_HALF, ROAD_HALF, -3, zFar, 0, 2 * ROAD_HALF / 2.083, 2.5, ph, 1);
    hzGroundFar(c, zFar);
    groundCache.push(cv);
  }
}

function drawGround() {
  const zFar = HZ_FAR, zDash = HZ_TEX_FAR;
  xsFrame();
  // sky/ground backdrop
  ctx.fillStyle = '#8d8a84'; ctx.fillRect(0, Math.min(VIS_HORIZON, H), W, H);

  const swOuter = ROAD_HALF + SW_W;
  // ground beyond the sidewalks (under the buildings)
  quad([P(-40, 0, -3), P(-swOuter, 0, -3), P(-swOuter, 0, zFar), P(-40, 0, zFar)], '#a9a59c');
  quad([P(swOuter, 0, -3), P(40, 0, -3), P(40, 0, zFar), P(swOuter, 0, zFar)], '#a9a59c');
  // sidewalks with paving texture
  // Cache is rendered with camLat = 0. A lateral camera offset shifts every ground point on a
  // scanline by the same amount (same depth), so blit the cache one scanline at a time with that shift.
  const savedLat = camLat;
  // margin: max lateral shift (outer lane, bottom scanline) plus room for screen shake / drunk sway
  {
    const depthB = Math.max(0.5, (camH * f * F_PROJ) / (H + 0.5 - horizonY));
    GM = Math.ceil(SIDE_X * follow * scaleX * F_PROJ / depthB) + 16 + (CV.armed ? CV_GM : 0);
  }
  camLat = 0;
  const cvOn = CV.on; CV.on = false;   // the cache is built straight; the bend is applied per scanline below
  vpX += GM; // render the cache shifted right by the margin into the wider canvas
  buildGroundCache();
  vpX -= GM;
  CV.on = cvOn;
  camLat = savedLat;
  let ph = ((distance % GROUND_PERIOD) + GROUND_PERIOD) % GROUND_PERIOD;
  const ci = Math.round(ph / GROUND_PERIOD * PHASES) % PHASES;
  const src = groundCache[ci];
  const cw = W + 2 * GM;
  if (Math.abs(camLat) < 1e-6 && !CV.on) {
    ctx.drawImage(src, -GM, 0, cw, H);
  } else {
    // skip transparent sky above the horizon and batch consecutive scanlines whose horizontal shift differs by < 0.45 px
    const syStart = Math.max(0, Math.floor(Math.min(VIS_HORIZON, horizonY)) - 1);
    const dxAt = (sy) => {
      const depth = (sy + 0.5 - horizonY) > 0.5 ? (camH * f * F_PROJ) / (sy + 0.5 - horizonY) : 1e6;
      return (CV.on ? cvX(depth - K_CAM) - camLat : -camLat) * scaleX * F_PROJ / depth;
    };
    for (let sy = syStart; sy < H; ) {
      const dx0 = dxAt(sy);
      let sy1 = sy + 1;
      while (sy1 < H && Math.abs(dxAt(sy1) - dx0) < 0.45) sy1++;
      const sh = sy1 - sy;
      const dxMid = sh > 1 ? dxAt(sy + sh * 0.5) : dx0;
      const srcY = Math.round(sy * DPR), srcH = Math.max(1, Math.min(src.height - srcY, Math.round(sh * DPR)));
      ctx.drawImage(src, 0, srcY, src.width, srcH, dxMid - GM, sy, cw, sh + 0.06);
      sy = sy1;
    }
  }

  // subtle darkening toward road edges (wear / dirt near gutters)
  for (const s of [-1, 1]) {
    const xa = s * (ROAD_HALF - 0.35), xb = s * ROAD_HALF;
    quad([P(xa, 0.002, -3), P(xb, 0.002, -3), P(xb, 0.002, zFar), P(xa, 0.002, zFar)], 'rgba(20,18,16,0.16)');
  }
  // faint tyre wear tracks in lanes
  for (const l of ROAD_LANES) {
    for (const k of [-0.32, 0.32]) {
      const cx = laneX(l) + k;
      quad([P(cx - 0.09, 0.002, -3), P(cx + 0.09, 0.002, -3), P(cx + 0.09, 0.002, zFar), P(cx - 0.09, 0.002, zFar)], 'rgba(15,15,17,0.07)');
    }
  }

  // lane divider dashed lines: faded paint
  for (const lx of [-LANE_W / 2, LANE_W / 2]) {
    const dl = 1.6, gap = 1.6;
    const o = distance % (dl + gap);
    for (let z = -o - dl - gap; z < zDash; z += dl + gap) {
      const z0 = Math.max(z, -2.9), z1 = Math.min(z + dl, zDash);
      if (z1 <= z0 || xsDashBlocked(z0, z1)) continue;
      const hw = 0.045;
      quad([P(lx - hw, 0.003, z0), P(lx + hw, 0.003, z0), P(lx + hw, 0.003, z1), P(lx - hw, 0.003, z1)], 'rgba(225,222,210,0.78)');
      // worn edges
      quad([P(lx - hw, 0.0035, z0), P(lx - hw + 0.012, 0.0035, z0), P(lx - hw + 0.012, 0.0035, z1), P(lx - hw, 0.0035, z1)], 'rgba(120,118,112,0.25)');
    }
  }
  mkGround(zFar); // farmers' market: warm paving tint + shade of the awnings (only where the market is)
  xsGround(); // intersections: cross street carriageway, sidewalks, markings
}

// gradients of drawCurbs(): identical for every segment (they depend only on screen x / y, not on z), so built once per frame and reused
let curbGradC = null, curbGradKey = '', bldGradC = [null, null], bldGradKey = ['', ''];
function curbFaceGrad() {
  const k = projY(0, 0.14) + ',' + projY(0, 0);
  if (!curbGradC || k !== curbGradKey) {
    curbGradKey = k;
    curbGradC = ctx.createLinearGradient(0, projY(0, 0.14), 0, projY(0, 0));
    curbGradC.addColorStop(0, '#b9b6ae'); curbGradC.addColorStop(1, '#7d7a74');
  }
  return curbGradC;
}
function bldShadowGrad(s, x1, x2) {
  const i = s > 0 ? 1 : 0, k = x1 + ',' + x2;
  if (!bldGradC[i] || k !== bldGradKey[i]) {
    bldGradKey[i] = k;
    const g = ctx.createLinearGradient(x1, 0, x2, 0);
    g.addColorStop(0, 'rgba(0,0,0,0.28)'); g.addColorStop(1, 'rgba(0,0,0,0)');
    bldGradC[i] = g;
  }
  return bldGradC[i];
}
function drawCurbs() {
  const zFar = HZ_FAR;
  // concrete curb: vertical face (slightly shaded) + top surface + outer edge, with segment joints
  for (const [za, zb] of xsMainSegs(-2.9, zFar)) {
    for (const s of [-1, 1]) {
      const x = s * ROAD_HALF;
      const xo = s * (ROAD_HALF + 0.14);
      // vertical face towards road
      const gf = curbFaceGrad();   // one gradient per frame, shared by all kerb segments (same on screen for every z)
      quad([P(x, 0, za), P(x, 0.14, za), P(x, 0.14, zb), P(x, 0, zb)], gf);
      // top surface
      quad([P(x, 0.14, za), P(xo, 0.14, za), P(xo, 0.14, zb), P(x, 0.14, zb)], '#cfccc4');
      // small step from curb top down to sidewalk (sidewalk at 0.12)
      quad([P(xo, 0.12, za), P(xo, 0.14, za), P(xo, 0.14, zb), P(xo, 0.12, zb)], '#9d9a93');
      // ambient occlusion at the gutter
      const xg = s * (ROAD_HALF - 0.12);
      quad([P(xg, 0.002, za), P(x, 0.002, za), P(x, 0.002, zb), P(xg, 0.002, zb)], 'rgba(0,0,0,0.18)');
    }
  }
  // curb segment joints
  const seg = 2.0;
  const off = distance % seg;
  for (let z = -off - seg; z < HZ_TEX_FAR; z += seg) {
    if (z < -2.9 || xsInKerbGap(z)) continue;
    for (const s of [-1, 1]) {
      const x = s * ROAD_HALF, xo = s * (ROAD_HALF + 0.14);
      quad([P(x, 0, z), P(x, 0.14, z), P(x, 0.14, z + 0.04), P(x, 0, z + 0.04)], 'rgba(60,58,54,0.55)');
      quad([P(x, 0.141, z), P(xo, 0.141, z), P(xo, 0.141, z + 0.04), P(x, 0.141, z + 0.04)], 'rgba(60,58,54,0.45)');
    }
  }
  // building shadow on sidewalk (soft, along building base); none where a cross street interrupts the houses
  for (const [za, zb] of xsBuildSegs(-2.9, zFar).flatMap(sg => envSplit(sg[0], sg[1], 'city'))) for (const s of [-1, 1]) {
    const xb = s * (ROAD_HALF + SW_W), xs = s * (ROAD_HALF + SW_W * 0.25);
    const x1 = sx(xb, 0), x2 = sx(xs, 0);
    if (CV.on) {   // the horizontal gradient cannot follow the bend: three flat strips of decreasing darkness
      for (let q = 0; q < 3; q++) { const xa = xb + (xs - xb) * q / 3, xe = xb + (xs - xb) * (q + 1) / 3;
        quad([P(xa, 0.123, za), P(xe, 0.123, za), P(xe, 0.123, zb), P(xa, 0.123, zb)], 'rgba(0,0,0,' + (0.24 - 0.08 * q).toFixed(2) + ')'); }
      continue;
    }
    const g = bldShadowGrad(s, x1, x2);   // one horizontal gradient per side and frame, shared by all segments
    quad([P(xb, 0.123, za), P(xs, 0.123, za), P(xs, 0.123, zb), P(xb, 0.123, zb)], g);
  }
  xsKerbs(); // rounded corners and cross street kerbs
}

// ---------- city buildings beside the sidewalks ----------
function hsh(n) { const x = Math.sin(n * 127.1 + 311.7) * 43758.5453; return x - Math.floor(x); }
const BLD_COLORS = ['#b8956f', '#a8634f', '#cfc3a8', '#a7a9a8', '#c2ad84', '#9aa392', '#ad8a84', '#8f9aa8', '#bfae94', '#8d745d', '#d1c7b6', '#7f8a86'];
const ROOF_COLORS = ['#5e443b', '#4d4642', '#6a4a40', '#474f57'];

function shade(hex, k) {
  const n = parseInt(hex.slice(1), 16);
  const r = Math.min(255, Math.round(((n >> 16) & 255) * k)), g = Math.min(255, Math.round(((n >> 8) & 255) * k)), b = Math.min(255, Math.round((n & 255) * k));
  return 'rgb(' + r + ',' + g + ',' + b + ')';
}

const WIN_LOD_PX = 6;
const BLD_GRAD_PX = 7;   // css px: a ground-floor detail gradient shorter than this is drawn as its flat mean colour
function drawBuilding(b, side) {
  const sw = ROAD_HALF + SW_W;
  const xf = side * sw;
  const xb = side * (sw + b.depth);
  const z0 = b.z, z1 = b.z + b.len;
  const h = b.h;
  const xin = side * (sw - 0.001);
  // facade with vertical gradient: darker near ground (ambient occlusion / dirt)
  const gTop = projY((z0 + z1) / 2, h), gBot = projY((z0 + z1) / 2, 0);
  const fg = ctx.createLinearGradient(0, gTop, 0, gBot);
  fg.addColorStop(0, shade(b.col, 1.04));
  fg.addColorStop(0.75, b.col);
  fg.addColorStop(1, shade(b.col, 0.72));
  quad([P(xin, 0, z0), P(xin, h, z0), P(xin, h, z1), P(xin, 0, z1)], fg);
  // subtle vertical edge shading at building borders
  const edgeW = 0.12;
  quad([P(xin, 0, z0), P(xin, h, z0), P(xin, h, z0 + edgeW), P(xin, 0, z0 + edgeW)], 'rgba(0,0,0,0.16)');
  quad([P(xin, 0, z1 - edgeW), P(xin, h, z1 - edgeW), P(xin, h, z1), P(xin, 0, z1)], 'rgba(0,0,0,0.10)');
  // front face (toward camera)
  if (z0 + K_CAM > NEAR) {
    quad([P(xf, 0, z0), P(xb, 0, z0), P(xb, h, z0), P(xf, h, z0)], shade(b.col, 0.78));
    if (b.corner) xsCornerFace(b, side); // side facade of the first house after a cross street
  }
  // plinth / ground floor base
  quad([P(xin, 0, z0), P(xin, 0.28, z0), P(xin, 0.28, z1), P(xin, 0, z1)], shade(b.col, 0.55));

  // roof
  if (b.pitched) {
    const rh = b.roofH;
    const xm = side * (sw + b.depth / 2);
    const rg = ctx.createLinearGradient(0, projY((z0 + z1) / 2, h + rh), 0, projY((z0 + z1) / 2, h));
    rg.addColorStop(0, shade(b.roof, 1.1)); rg.addColorStop(1, shade(b.roof, 0.8));
    quad([P(xin, h, z0), P(xm, h + rh, z0), P(xm, h + rh, z1), P(xin, h, z1)], rg);
    quad([P(xm, h + rh, z0), P(side * (sw + b.depth), h, z0), P(side * (sw + b.depth), h, z1), P(xm, h + rh, z1)], shade(b.roof, 0.8));
    if (z0 + K_CAM > NEAR) {
      ctx.beginPath();
      if (pathWorld(ctx, [P(xf, h, z0 - 0.001), P(xm, h + rh, z0 - 0.001), P(xb, h, z0 - 0.001)])) {
        ctx.fillStyle = shade(b.col, 0.66); ctx.fill();
      }
    }
    // eaves
    const xe = side * (sw - 0.12);
    quad([P(xe, h - 0.06, z0 - 0.05), P(xin, h + 0.04, z0 - 0.05), P(xin, h + 0.04, z1 + 0.05), P(xe, h - 0.06, z1 + 0.05)], shade(b.roof, 0.6));
  } else {
    quad([P(xf, h, z0), P(xb, h, z0), P(xb, h, z1), P(xf, h, z1)], shade(b.col, 0.6));
    // cornice / parapet with ledge
    const xl = side * (sw - 0.14);
    quad([P(xl, h - 0.18, z0), P(xl, h + 0.02, z0), P(xl, h + 0.02, z1), P(xl, h - 0.18, z1)], shade(b.col, 0.86));
    quad([P(xl, h - 0.22, z0), P(xl, h - 0.18, z0), P(xl, h - 0.18, z1), P(xl, h - 0.22, z1)], 'rgba(0,0,0,0.28)');
    quad([P(xl, h + 0.0, z0), P(xl, h + 0.02, z0), P(xl, h + 0.02, z1), P(xl, h + 0.0, z1)], 'rgba(255,255,255,0.25)');
  }

  // windows with frames, sills, glass reflection: all panes of the building are collected per layer + colour and filled with ONE
  // beginPath / fill each (was one fill per pane piece: ~10 per near window, 20-40 windows per house)
  const Q = (fill, layer, pts) => wbAdd(WB_FILL.indexOf(fill, layer === 0 ? 0 : 1), pts);
  const floors = Math.max(1, Math.floor((h - 1.2) / 1.35));
  const cols = Math.max(1, Math.floor(b.len / 1.35));
  const stepZ = b.len / cols;
  for (let fl = 0; fl < floors; fl++) {
    const y0 = 1.3 + fl * 1.35;
    const wh = 0.85;
    if (y0 + wh > h - 0.35) break;
    // floor ledge line
    Q('rgba(0,0,0,0.10)', 0, [P(xin, y0 - 0.2, z0), P(xin, y0 - 0.16, z0), P(xin, y0 - 0.16, z1), P(xin, y0 - 0.2, z1)]);
    for (let c = 0; c < cols; c++) {
      const wz0 = z0 + c * stepZ + stepZ * 0.27, wz1 = z0 + (c + 1) * stepZ - stepZ * 0.27;
      const rnd = hsh(b.id * 13 + fl * 7 + c);
      const lit = rnd > 0.82;
      const fw = 0.05;
      // outer frame / reveal
      Q('#e6e1d6', 1, [P(xin, y0 - fw, wz0 - fw), P(xin, y0 + wh + fw, wz0 - fw), P(xin, y0 + wh + fw, wz1 + fw), P(xin, y0 - fw, wz1 + fw)]);
      // far windows (glass under WIN_LOD_PX css px tall): one flat pane - the gradient, reflection clip, mullions and sill are sub-pixel there,
      // and drawing them for the ~500 far windows was the biggest per-frame cost of the whole scene
      if (wh * scaleX * persp((wz0 + wz1) / 2) < WIN_LOD_PX) {
        Q(lit ? '#f3d488' : '#4f6882', 2, [P(xin, y0, wz0), P(xin, y0 + wh, wz0), P(xin, y0 + wh, wz1), P(xin, y0, wz1)]);
        continue;
      }
      // glass (2-tone flat fill instead of per-window LinearGradient + geometric diagonal reflection without save/clip/restore)
      const ym = y0 + wh * 0.52;
      if (lit) {
        Q('#edc162', 2, [P(xin, y0, wz0), P(xin, y0 + wh, wz0), P(xin, y0 + wh, wz1), P(xin, y0, wz1)]);
        Q('#ffe39e', 3, [P(xin, ym, wz0), P(xin, y0 + wh, wz0), P(xin, y0 + wh, wz1), P(xin, ym, wz1)]);
      } else {
        Q('#3c5269', 2, [P(xin, y0, wz0), P(xin, y0 + wh, wz0), P(xin, y0 + wh, wz1), P(xin, y0, wz1)]);
        Q('#7892ad', 3, [P(xin, ym, wz0), P(xin, y0 + wh, wz0), P(xin, y0 + wh, wz1), P(xin, ym, wz1)]);
        const wm = (wz0 + wz1) / 2;
        const b0 = Math.max(wz0, wm - 0.16), b1 = Math.min(wz1, wm - 0.05);
        const t0 = Math.max(wz0, wm + 0.03), t1 = Math.min(wz1, wm + 0.14);
        if (b1 > b0 && t1 > t0) {
          Q('rgba(255,255,255,0.22)', 4, [P(xin, y0, b0), P(xin, y0 + wh, t0), P(xin, y0 + wh, t1), P(xin, y0, b1)]);
        }
      }
      // mullion
      const wm2 = (wz0 + wz1) / 2;
      Q('#dedad0', 5, [P(xin, y0, wm2 - 0.015), P(xin, y0 + wh, wm2 - 0.015), P(xin, y0 + wh, wm2 + 0.015), P(xin, y0, wm2 + 0.015)]);
      Q('#dedad0', 5, [P(xin, y0 + wh * 0.62 - 0.012, wz0), P(xin, y0 + wh * 0.62 + 0.012, wz0), P(xin, y0 + wh * 0.62 + 0.012, wz1), P(xin, y0 + wh * 0.62 - 0.012, wz1)]);
      // sill
      Q('#d6d0c3', 6, [P(xin, y0 - fw - 0.05, wz0 - fw - 0.04), P(xin, y0 - fw, wz0 - fw - 0.04), P(xin, y0 - fw, wz1 + fw + 0.04), P(xin, y0 - fw - 0.05, wz1 + fw + 0.04)]);
      Q('rgba(0,0,0,0.25)', 7, [P(xin, y0 - fw - 0.08, wz0 - fw - 0.04), P(xin, y0 - fw - 0.05, wz0 - fw - 0.04), P(xin, y0 - fw - 0.05, wz1 + fw + 0.04), P(xin, y0 - fw - 0.08, wz1 + fw + 0.04)]);
    }
  }
  wbFlush();

  // ground floor
  const dz = z0 + b.len * 0.5;
  if (b.shop) {
    // shopfront with frame
    quad([P(xin, 0.28, z0 + 0.3), P(xin, 1.12, z0 + 0.3), P(xin, 1.12, z1 - 0.3), P(xin, 0.28, z1 - 0.3)], '#3a3128');
    let sg = '#5f7588';   // far: flat mean colour (the gradient spans only a few px there)
    if (projY(dz, 0.34) - projY(dz, 1.05) > BLD_GRAD_PX) {
      sg = ctx.createLinearGradient(0, projY(dz, 1.05), 0, projY(dz, 0.34));
      sg.addColorStop(0, '#9fb3c4'); sg.addColorStop(0.5, '#5d7386'); sg.addColorStop(1, '#3b4a58');
    }
    quad([P(xin, 0.34, z0 + 0.38), P(xin, 1.05, z0 + 0.38), P(xin, 1.05, z1 - 0.38), P(xin, 0.34, z1 - 0.38)], sg);
    // reflections
    ctx.save(); ctx.globalAlpha = 0.18;
    quad([P(xin, 0.34, dz - 0.5), P(xin, 1.05, dz - 0.1), P(xin, 1.05, dz + 0.05), P(xin, 0.34, dz - 0.35)], '#ffffff');
    ctx.restore();
    // awning with stripes
    const xa = side * (sw - 0.45);
    const aw = b.id % 2 ? '#8e3a32' : '#345e46';
    quad([P(xa, 1.12, z0 + 0.25), P(xin, 1.36, z0 + 0.25), P(xin, 1.36, z1 - 0.25), P(xa, 1.12, z1 - 0.25)], aw);
    const n = Math.max(2, Math.floor(b.len / 0.6));
    for (let i = 0; i < n; i += 2) {
      const za = z0 + 0.25 + (z1 - z0 - 0.5) * i / n, zb2 = z0 + 0.25 + (z1 - z0 - 0.5) * (i + 1) / n;
      quad([P(xa, 1.12, za), P(xin, 1.36, za), P(xin, 1.36, zb2), P(xa, 1.12, zb2)], '#e8e2d4');
    }
    quad([P(xa, 1.02, z0 + 0.25), P(xa, 1.12, z0 + 0.25), P(xa, 1.12, z1 - 0.25), P(xa, 1.02, z1 - 0.25)], shade(aw, 0.8));
  } else {
    // door with frame and step
    quad([P(xin, 0.12, dz - 0.42), P(xin, 1.02, dz - 0.42), P(xin, 1.02, dz + 0.42), P(xin, 0.12, dz + 0.42)], '#d9d3c6');
    let dg = shade(b.door, 0.97);
    if (projY(dz, 0.12) - projY(dz, 0.98) > BLD_GRAD_PX) {
      dg = ctx.createLinearGradient(0, projY(dz, 0.98), 0, projY(dz, 0.12));
      dg.addColorStop(0, shade(b.door, 1.15)); dg.addColorStop(1, shade(b.door, 0.8));
    }
    quad([P(xin, 0.12, dz - 0.34), P(xin, 0.98, dz - 0.34), P(xin, 0.98, dz + 0.34), P(xin, 0.12, dz + 0.34)], dg);
    quad([P(xin, 0.52, dz - 0.26), P(xin, 0.9, dz - 0.26), P(xin, 0.9, dz + 0.26), P(xin, 0.52, dz + 0.26)], 'rgba(180,200,215,0.55)');
    // canopy above door
    const xc = side * (sw - 0.3);
    quad([P(xc, 1.08, dz - 0.55), P(xin, 1.14, dz - 0.55), P(xin, 1.14, dz + 0.55), P(xc, 1.08, dz + 0.55)], '#4a4642');
    if (b.len > 3.5) {
      for (const [wa, wb] of [[z0 + 0.4, dz - 0.75], [dz + 0.75, z1 - 0.4]]) {
        if (wb - wa < 0.3) continue;
        quad([P(xin, 0.38, wa - 0.04), P(xin, 1.0, wa - 0.04), P(xin, 1.0, wb + 0.04), P(xin, 0.38, wb + 0.04)], '#e6e1d6');
        const wzm = (wa + wb) / 2; let wg = '#5f7489';
        if (projY(wzm, 0.42) - projY(wzm, 0.96) > BLD_GRAD_PX) {
          wg = ctx.createLinearGradient(0, projY(wzm, 0.96), 0, projY(wzm, 0.42));
          wg.addColorStop(0, '#8ea6bf'); wg.addColorStop(1, '#2f4156');
        }
        quad([P(xin, 0.42, wa), P(xin, 0.96, wa), P(xin, 0.96, wb), P(xin, 0.42, wb)], wg);
      }
    }
  }
}

function drawLamp(x, z) {
  if (nearD(x, 3.4, z) < 0) return;
  const p = persp(z);
  const u = scaleX * p;
  const bx = sx(x, z);
  const yb = projY(z, 0.12), yt = projY(z, 3.4);
  softShadow(x, z, 0.25, 0.1, 0.35);
  // base
  ctx.fillStyle = '#2b2f33';
  ctx.fillRect(bx - 0.08 * u, yb - 0.25 * f * p, 0.16 * u, 0.25 * f * p);
  // pole with slight taper and highlight
  const g = ctx.createLinearGradient(bx - 0.05 * u, 0, bx + 0.05 * u, 0);
  g.addColorStop(0, '#1d2124'); g.addColorStop(0.45, '#555c62'); g.addColorStop(1, '#23282b');
  ctx.fillStyle = g;
  ctx.beginPath();
  ctx.moveTo(bx - 0.045 * u, yb - 0.2 * f * p); ctx.lineTo(bx + 0.045 * u, yb - 0.2 * f * p);
  ctx.lineTo(bx + 0.03 * u, yt); ctx.lineTo(bx - 0.03 * u, yt);
  ctx.closePath(); ctx.fill();
  // curved arm toward the road
  const inward = x > 0 ? -1 : 1;
  ctx.strokeStyle = '#2c3135'; ctx.lineWidth = Math.max(1, 0.045 * u);
  ctx.beginPath();
  ctx.moveTo(bx, yt + 0.05 * f * p);
  ctx.quadraticCurveTo(bx + inward * 0.1 * u, yt - 0.25 * f * p, bx + inward * 0.55 * u, yt - 0.2 * f * p);
  ctx.stroke();
  // lamp head
  const hx = bx + inward * 0.58 * u, hy = yt - 0.17 * f * p;
  ctx.fillStyle = '#30363a';
  ctx.beginPath(); ctx.ellipse(hx, hy, 0.16 * u, 0.06 * f * p, 0, Math.PI, 0); ctx.fill();
  ctx.fillStyle = '#fff4c8';
  ctx.beginPath(); ctx.ellipse(hx, hy + 0.01 * f * p, 0.12 * u, 0.035 * f * p, 0, 0, Math.PI); ctx.fill();
}

// ---------- Pre-rendered street trees (3 species) ----------
// Sprites are generated once into offscreen canvases; each tree is then a single drawImage.
// Sprite units: logical canvas TREE_W x TREE_H px, trunk base at (TREE_BX, TREE_BY).
// TREE_PXW logical px correspond to 1 world unit.
const TREE_W = 240, TREE_H = 420, TREE_BX = 120, TREE_BY = 392, TREE_PXW = 116;
const TREE_SS = 2; // supersampling of the stored sprite
let TREE_SPRITES = null;

function treeRng(seed) {
  let s = (seed * 2654435761) >>> 0;
  return function () { s = (s + 0x6D2B79F5) >>> 0; let t = s; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}
function treeRGB(c, a) { return 'rgba(' + c[0] + ',' + c[1] + ',' + c[2] + ',' + a + ')'; }
function treeMix(a, b, t) { return [Math.round(a[0] + (b[0] - a[0]) * t), Math.round(a[1] + (b[1] - a[1]) * t), Math.round(a[2] + (b[2] - a[2]) * t)]; }

// irregular closed outline (leafy edge) around an ellipse
function treeBlobPath(c, cx, cy, rx, ry, rnd, irr) {
  const n = 40, ph = [rnd() * 6.28, rnd() * 6.28, rnd() * 6.28];
  c.beginPath();
  for (let i = 0; i <= n; i++) {
    const a = i / n * Math.PI * 2;
    const k = 1 + irr * (0.55 * Math.sin(3 * a + ph[0]) + 0.3 * Math.sin(5 * a + ph[1]) + 0.18 * Math.sin(9 * a + ph[2]));
    const x = cx + Math.cos(a) * rx * k, y = cy + Math.sin(a) * ry * k;
    if (i === 0) c.moveTo(x, y); else c.lineTo(x, y);
  }
  c.closePath();
}

// one leafy lobe: dark mass, mid tone, leaf dabs lit from upper left
function treeLobe(c, cx, cy, rx, ry, pal, rnd, dabs) {
  treeBlobPath(c, cx, cy + ry * 0.06, rx, ry, rnd, 0.10);
  c.fillStyle = treeRGB(pal.dark, 1); c.fill();
  treeBlobPath(c, cx - rx * 0.04, cy - ry * 0.06, rx * 0.93, ry * 0.92, rnd, 0.10);
  c.fillStyle = treeRGB(pal.mid, 1); c.fill();
  for (let i = 0; i < dabs; i++) {
    const a = rnd() * Math.PI * 2, d = Math.sqrt(rnd()) * 0.9;
    const x = cx + Math.cos(a) * rx * d, y = cy + Math.sin(a) * ry * d;
    const lit = -Math.cos(a) * d * 0.45 - Math.sin(a) * d * 0.6 + (rnd() - 0.5) * 0.5;
    let col;
    if (lit > 0.28) col = pal.light;
    else if (lit > 0.02) col = treeMix(pal.mid, pal.light, 0.45);
    else if (lit > -0.3) col = pal.mid;
    else col = treeMix(pal.mid, pal.dark, 0.7);
    const r = rx * (0.09 + rnd() * 0.11);
    treeBlobPath(c, x, y, r, r * (0.7 + rnd() * 0.3), rnd, 0.3);
    c.fillStyle = treeRGB(col, 0.9); c.fill();
  }
}

function treeTrunk(c, topY, baseW, topW, lean, cols, branches) {
  const bx = TREE_BX, by = TREE_BY, h = by - topY, steps = 20;
  const L = [], R = [];
  for (let i = 0; i <= steps; i++) {
    const t = i / steps, y = by - h * t;
    let w = baseW + (topW - baseW) * t;
    if (t < 0.12) w += baseW * 0.45 * (1 - t / 0.12); // root flare
    const cx = bx + lean * t * t * 14;
    L.push([cx - w / 2, y]); R.push([cx + w / 2, y]);
  }
  for (const br of branches) { // branches first, partly hidden by the crown
    c.strokeStyle = treeRGB(cols[1], 1); c.lineWidth = br[4]; c.lineCap = 'round';
    c.beginPath(); c.moveTo(br[0], br[1]); c.quadraticCurveTo((br[0] + br[2]) / 2, br[1] - 4, br[2], br[3]); c.stroke();
  }
  c.beginPath();
  L.forEach((p, i) => i ? c.lineTo(p[0], p[1]) : c.moveTo(p[0], p[1]));
  for (let i = R.length - 1; i >= 0; i--) c.lineTo(R[i][0], R[i][1]);
  c.closePath();
  const g = c.createLinearGradient(bx - baseW * 0.7, 0, bx + baseW * 0.7, 0);
  g.addColorStop(0, treeRGB(cols[0], 1)); g.addColorStop(0.32, treeRGB(cols[2], 1));
  g.addColorStop(0.55, treeRGB(cols[1], 1)); g.addColorStop(1, treeRGB(cols[0], 1));
  c.fillStyle = g; c.fill();
  // bark: short vertical cracks
  c.lineWidth = 1.1;
  for (let k = 0; k < 9; k++) {
    const t0 = 0.04 + (k % 5) * 0.17 + (k > 4 ? 0.08 : 0), y0 = by - h * t0, y1 = y0 - h * (0.07 + (k % 3) * 0.03);
    const cx = bx + lean * t0 * t0 * 14 + ((k * 37) % 11 - 5) * baseW * 0.09;
    c.strokeStyle = treeRGB(k % 3 === 0 ? cols[2] : cols[0], 0.55);
    c.beginPath(); c.moveTo(cx, y0); c.lineTo(cx + 0.8, y1); c.stroke();
  }
}

function makeTreeSprite(variant) {
  const cv = document.createElement('canvas');
  cv.width = TREE_W * TREE_SS; cv.height = TREE_H * TREE_SS;
  const c = cv.getContext('2d');
  c.scale(TREE_SS, TREE_SS);
  const rnd = treeRng(17 + variant * 101);
  const bx = TREE_BX, by = TREE_BY;
  // soft ground shadow, cast toward lower right
  c.save();
  c.translate(bx + 14, by + 4); c.scale(1, 0.24);
  const sg = c.createRadialGradient(0, 0, 0, 0, 0, 92);
  sg.addColorStop(0, 'rgba(10,14,8,0.42)'); sg.addColorStop(0.6, 'rgba(10,14,8,0.22)'); sg.addColorStop(1, 'rgba(10,14,8,0)');
  c.fillStyle = sg; c.beginPath(); c.arc(0, 0, 92, 0, Math.PI * 2); c.fill();
  c.restore();
  // tree pit
  c.fillStyle = '#5b5147';
  c.beginPath(); c.ellipse(bx, by, 30, 7, 0, 0, Math.PI * 2); c.fill();
  c.strokeStyle = 'rgba(150,146,138,0.9)'; c.lineWidth = 2.2;
  c.beginPath(); c.ellipse(bx, by, 31, 7.6, 0, 0, Math.PI * 2); c.stroke();

  if (variant === 1) { // poplar: tall narrow column, pale bark
    treeTrunk(c, 290, 15, 9, 0, [[62, 52, 40], [108, 94, 74], [150, 134, 108]], [[bx, 300, bx - 14, 250, 4], [bx, 300, bx + 14, 246, 4]]);
    const pal = { dark: [28, 62, 30], mid: [58, 108, 48], light: [116, 164, 76] };
    // column built from stacked lobes, narrower at top and bottom
    const ys = [262, 232, 200, 168, 136, 104, 74, 48];
    for (let i = 0; i < ys.length; i++) {
      const t = i / (ys.length - 1);
      const w = 50 * (0.55 + 0.45 * Math.sin(Math.PI * (0.18 + 0.74 * t)));
      treeLobe(c, bx + (rnd() - 0.5) * 8, ys[i], w, 34, pal, rnd, 26);
    }
  } else if (variant === 0) { // linden: dense rounded crown
    treeTrunk(c, 262, 20, 12, (rnd() - 0.5) * 0.6, [[48, 34, 24], [92, 66, 44], [132, 102, 70]], [[bx, 272, bx - 34, 222, 6], [bx, 268, bx + 36, 218, 6], [bx, 264, bx + 2, 210, 5]]);
    const pal = { dark: [30, 64, 30], mid: [66, 116, 50], light: [132, 178, 80] };
    const lobes = [[-40, 196, 36, 36], [42, 192, 36, 36], [-26, 128, 40, 40], [30, 124, 40, 40], [0, 214, 40, 34], [-44, 160, 33, 34], [46, 158, 33, 34], [0, 96, 42, 38], [0, 160, 48, 46]];
    for (const [ox, y, rx, ry] of lobes) treeLobe(c, bx + ox, y, rx, ry, pal, rnd, 34);
  } else { // plane / maple: broad, irregular crown, lighter yellow-green, mottled bark
    treeTrunk(c, 268, 22, 13, (rnd() - 0.5) * 0.8, [[70, 60, 46], [116, 104, 82], [160, 148, 120]], [[bx, 276, bx - 48, 226, 7], [bx, 272, bx + 50, 220, 7], [bx, 266, bx + 6, 214, 6]]);
    const pal = { dark: [44, 76, 30], mid: [90, 132, 50], light: [164, 192, 86] };
    const lobes = [[-40, 190, 34, 32], [41, 186, 34, 32], [-19, 130, 40, 36], [24, 134, 40, 36], [0, 204, 40, 30], [-43, 158, 28, 30], [45, 156, 28, 30], [3, 102, 38, 34], [0, 164, 44, 40]];
    for (const [ox, y, rx, ry] of lobes) treeLobe(c, bx + ox, y, rx, ry, pal, rnd, 34);
  }
  return cv;
}

function ensureTreeSprites() {
  if (TREE_SPRITES) return;
  TREE_SPRITES = [makeTreeSprite(0), makeTreeSprite(1), makeTreeSprite(2)];
}

function drawTree(x, z, seed) {
  if (nearD(x, 3.0, z) < 0) return;
  ensureTreeSprites();
  const p = persp(z);
  const u = scaleX * p;
  const bx = sx(x, z);
  const yb = projY(z, 0.12);
  // species, size and mirroring vary per tree, but stay fixed for a given tree
  const v = Math.min(2, Math.floor(hsh(seed * 5 + 1) * 3));
  const k = (0.93 + 0.11 * hsh(seed * 9 + 2)) * u / TREE_PXW; // max crown half-width 0.681 * 1.04 = 0.71 world
  const spr = TREE_SPRITES[v];
  if (hsh(seed * 13 + 3) > 0.5) {
    ctx.save();
    ctx.translate(bx, yb);
    ctx.scale(-k, k);
    ctx.drawImage(spr, -TREE_BX, -TREE_BY, TREE_W, TREE_H);
    ctx.restore();
  } else {
    ctx.drawImage(spr, bx - TREE_BX * k, yb - TREE_BY * k, TREE_W * k, TREE_H * k);
  }
}

// height of a house: some roofs stay below the camera, taller houses rise above the horizon; at a blind bend (curve.js) all houses are tall
function cityH(id) { return cvTall((id - 1000) >> 1) ? 8.8 + hsh(id * 5) * 5.5 : 4.5 + hsh(id * 5) * 7.5; }
// one house of the street; the same id always gives the same house (also used by the far LOD in horizon.js)
function cityBuilding(id, z, corner) {
  const len = 6.0 - 0.15 - hsh(id * 3) * 0.9;
  const h = cityH(id);
  return {
    id, z: z + hsh(id * 7) * 0.3, len, h,
    depth: corner ? 5 : 3 + hsh(id * 11) * 2, // houses at a cross street are full depth so their side face reaches the frontage wall
    col: BLD_COLORS[Math.floor(hsh(id * 17) * BLD_COLORS.length)],
    roof: ROOF_COLORS[Math.floor(hsh(id * 19) * ROOF_COLORS.length)],
    pitched: hsh(id * 23) > 0.55 && h < 7.5,
    roofH: 0.8 + hsh(id * 29) * 0.6,
    shop: hsh(id * 31) > 0.6,
    door: ['#5a3420', '#2f4f6f', '#7a2e2e', '#3b5d3a'][Math.floor(hsh(id * 37) * 4)],
    corner: !!corner
  };
}

function drawCity() {
  const zFar = DRAW_DIST + 10;
  hzBeforeCity(); // horizon hook: far backdrop / far LOD, drawn behind every detailed house
  const period = 6.0;
  const first = Math.floor((distance - 4) / period);
  const items = [];
  for (let i = first; ; i++) {
    const z = i * period - distance;
    if (z > zFar) break;
    if (xsGapRow(i)) continue; // cross street: no houses, trees or lamps here
    if (envOfRow(i) === 'market') {   // farmers' market (market.js): old-town backdrop + two stalls per side and row
      if (!MK.bunting) mkNeed();
      for (const side of [-1, 1]) {
        if (z + 6 < -3) continue;
        items.push({ z: z + 6, kind: 'mb', i, side, zz: z });
        for (let k = 0; k < 2; k++) items.push({ z: z + k * 3, kind: 'ms', st: mkStall(i, k, side), side, zz: z + k * 3 });
      }
      continue;
    }
    for (const side of [-1, 1]) {
      const id = i * 2 + (side > 0 ? 1 : 0) + 1000;
      const b = cityBuilding(id, z, xsGapRow(i - 1));
      if (b.z + b.len < -3) continue;
      items.push({ z: b.z, kind: 'b', b, side });
    }
  }
  xsCityItems(items, zFar); // intersection: frontage wall, parked cars / tram
  items.sort((a, c) => c.z - a.z);
  for (const it of items) {
    if (it.kind === 'b') drawBuilding(it.b, it.side);
    else if (it.kind === 'ms') mkDrawStall(it.st, it.zz, it.side);
    else if (it.kind === 'mb') mkBackdrop(it.i, it.side, it.zz);
    else it.fn();
  }
  // Lamps and trees are not drawn here: they stand in the sidewalk "lane" and are obstacles, so render()
  // depth-sorts them with the other obstacles and the rider (always in front of the facades).
  xsAfterCity(); // traffic lights on the corners
}

// ---------- Sidewalk furniture (obstacles in the sidewalk lanes) ----------
// One slot per house row (6 units), in the middle of the row. Every second row has a lamp, the sides alternate,
// so each sidewalk has a lamp every 24 units. Some of the rows in between have one tree on one side.
// No furniture in the rows of a cross street. Everything is derived from the row index, so it never changes.
const SW_PERIOD = 6.0;
function swLampSide(i) { if (diff().crossing && xsGapRow(i + 1)) return 0; return (i & 1) ? 0 : (((i >> 1) & 1) ? 1 : -1); }             // 0 = no lamp in this row
function swTreeSide(i) { if (!(i & 1) || (diff().crossing && xsGapRow(i + 1))) return 0; const h = hsh(i * 41 + 7); return h < 0.17 ? -1 : (h < 0.34 ? 1 : 0); }
function swTreeHere(i, side) { return swTreeSide(i) === side; }
// furniture whose z (relative to the rider) lies in [z0, z1]
function sidewalkItems(z0, z1) {
  const out = [];
  const first = Math.floor((distance + z0 - 3) / SW_PERIOD), last = Math.floor((distance + z1 - 3) / SW_PERIOD) + 1;
  for (let i = first; i <= last; i++) {
    if (xsGapRow(i)) continue;
    const z = i * SW_PERIOD + 3 - distance;
    if (z < z0 || z > z1) continue;
    const ls = swLampSide(i), ts = swTreeSide(i);
    if (ls) out.push({ type: 'lamp', side: ls, x: ls * SIDE_X, z });
    if (ts) out.push({ type: 'tree', side: ts, x: ts * SIDE_X, z, seed: i * 2 + (ts > 0 ? 1 : 0) + 1000 });
  }
  return out;
}
function swBlocked(side, z, margin) { return sidewalkItems(z - margin, z + margin).some(it => it.side === side); }
function drawSidewalkItem(it) { if (it.type === 'lamp') drawLamp(it.x, it.z); else drawTree(it.x, it.z, it.seed); }

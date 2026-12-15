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
  return [vpX + (x - camLat) * scaleX * F_PROJ / Z, horizonY + (camH - y) * f * F_PROJ / Z];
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
  const cp = clipNear(pts);
  if (cp.length < 3) return false;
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

function drawBackground() {
  // sky
  const sky = ctx.createLinearGradient(0, 0, 0, horizonY + 10);
  sky.addColorStop(0, '#3a6fd8'); sky.addColorStop(0.6, '#7fb3f0'); sky.addColorStop(1, '#f6d7a7');
  ctx.fillStyle = sky; ctx.fillRect(0, 0, W, VIS_HORIZON + 12);

  // sun
  ctx.fillStyle = 'rgba(255,240,190,0.9)';
  ctx.beginPath(); ctx.arc(W * 0.72, VIS_HORIZON * 0.55, Math.min(W, H) * 0.06, 0, Math.PI * 2); ctx.fill();

  // distant skyline, scrolling slowly sideways? static with slight parallax based on player x
  const par = -player.x * scaleX * 0.02;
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
// Perspective-correct ground texture: one horizontal strip per screen scanline (rendered into a cache).
function drawGroundImage(c, img, x0, x1, z0, z1, y, tilesX, tileLen, scrollZ, alpha) {
  if (!img._pattern) img._pattern = c.createPattern(img, 'repeat');
  const pat = img._pattern;
  const iw = img.width, ih = img.height;
  let top = Math.max(0, Math.floor(projY(z1, y)));
  let bot = Math.min(H, Math.ceil(projY(z0, y)));
  c.save();
  c.beginPath();
  if (!pathWorld(c, [P(x0, y, z0), P(x1, y, z0), P(x1, y, z1), P(x0, y, z1)])) { c.restore(); c.setTransform(DPR, 0, 0, DPR, 0, 0); return; }
  c.clip();
  c.globalAlpha = alpha == null ? 1 : alpha;
  c.fillStyle = pat;
  for (let sy = top; sy < bot; sy += 1) {
    const z = zAtScreenY(sy + 0.5, y);
    const xl = sx(x0, z), xr = sx(x1, z);
    const k = (xr - xl) / (tilesX * iw);
    if (!(k > 0)) continue;
    const v = ((z + scrollZ) / tileLen) * ih;
    const z2 = zAtScreenY(sy + 1.5, y);
    const kv = Math.max(0.02, Math.abs(z2 - z) / tileLen * ih);
    pat.setTransform(new DOMMatrix([k, 0, 0, -kv, xl, sy + 0.5 + v * kv]));
    c.fillRect(xl - 1, sy, (xr - xl) + 2, 1.02);
  }
  c.restore();
  c.setTransform(DPR, 0, 0, DPR, 0, 0);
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
  const zFar = DRAW_DIST + 10;
  const swOuter = ROAD_HALF + SW_W;
  for (let i = 0; i < PHASES; i++) {
    const cv = makeCanvas(Math.round((W + 2 * GM) * DPR), Math.round(H * DPR));
    const c = cv.getContext('2d');
    // cache is GM px wider than the screen on each side, so a laterally shifted blit still covers both edges
    c.setTransform(DPR, 0, 0, DPR, 0, 0);
    const ph = GROUND_PERIOD * i / PHASES;
    drawGroundImage(c, paveTex, -swOuter, -ROAD_HALF, -3, zFar, 0.12, 1, 1.5, ph, 1);
    drawGroundImage(c, paveTex, ROAD_HALF, swOuter, -3, zFar, 0.12, 1, 1.5, ph, 1);
    drawGroundImage(c, asphaltTex, -ROAD_HALF, ROAD_HALF, -3, zFar, 0, 3, 2.5, ph, 1);
    groundCache.push(cv);
  }
}

function drawGround() {
  const zFar = DRAW_DIST + 10;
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
    GM = Math.ceil(2.5 * follow * scaleX * F_PROJ / depthB) + 16;
  }
  camLat = 0;
  vpX += GM; // render the cache shifted right by the margin into the wider canvas
  buildGroundCache();
  vpX -= GM;
  camLat = savedLat;
  let ph = ((distance % GROUND_PERIOD) + GROUND_PERIOD) % GROUND_PERIOD;
  const ci = Math.round(ph / GROUND_PERIOD * PHASES) % PHASES;
  const src = groundCache[ci];
  const cw = W + 2 * GM;
  if (Math.abs(camLat) < 1e-6) {
    ctx.drawImage(src, -GM, 0, cw, H);
  } else {
    for (let sy = 0; sy < H; sy++) {
      const depth = (sy + 0.5 - horizonY) > 0.5 ? (camH * f * F_PROJ) / (sy + 0.5 - horizonY) : 1e6;
      const dx = -camLat * scaleX * F_PROJ / depth;
      ctx.drawImage(src, 0, Math.round(sy * DPR), src.width, Math.max(1, Math.round(DPR)), dx - GM, sy, cw, 1.02);
    }
  }

  // subtle darkening toward road edges (wear / dirt near gutters)
  for (const s of [-1, 1]) {
    const xa = s * (ROAD_HALF - 0.35), xb = s * ROAD_HALF;
    quad([P(xa, 0.002, -3), P(xb, 0.002, -3), P(xb, 0.002, zFar), P(xa, 0.002, zFar)], 'rgba(20,18,16,0.16)');
  }
  // faint tyre wear tracks in lanes
  for (const l of [-2, -1, 0, 1, 2]) {
    for (const k of [-0.32, 0.32]) {
      const cx = laneX(l) + k;
      quad([P(cx - 0.09, 0.002, -3), P(cx + 0.09, 0.002, -3), P(cx + 0.09, 0.002, zFar), P(cx - 0.09, 0.002, zFar)], 'rgba(15,15,17,0.07)');
    }
  }

  // lane divider dashed lines: faded paint
  for (const lx of [-1.5 * LANE_W, -LANE_W / 2, LANE_W / 2, 1.5 * LANE_W]) {
    const dl = 1.6, gap = 1.6;
    const o = distance % (dl + gap);
    for (let z = -o - dl - gap; z < zFar; z += dl + gap) {
      const z0 = Math.max(z, -2.9), z1 = Math.min(z + dl, zFar);
      if (z1 <= z0) continue;
      const hw = 0.045;
      quad([P(lx - hw, 0.003, z0), P(lx + hw, 0.003, z0), P(lx + hw, 0.003, z1), P(lx - hw, 0.003, z1)], 'rgba(225,222,210,0.78)');
      // worn edges
      quad([P(lx - hw, 0.0035, z0), P(lx - hw + 0.012, 0.0035, z0), P(lx - hw + 0.012, 0.0035, z1), P(lx - hw, 0.0035, z1)], 'rgba(120,118,112,0.25)');
    }
  }
}

function drawCurbs() {
  const zFar = DRAW_DIST + 10;
  // concrete curb: vertical face (slightly shaded) + top surface + outer edge, with segment joints
  for (const s of [-1, 1]) {
    const x = s * ROAD_HALF;
    const xo = s * (ROAD_HALF + 0.14);
    // vertical face towards road
    const gf = ctx.createLinearGradient(0, projY(0, 0.14), 0, projY(0, 0));
    gf.addColorStop(0, '#b9b6ae'); gf.addColorStop(1, '#7d7a74');
    quad([P(x, 0, -2.9), P(x, 0.14, -2.9), P(x, 0.14, zFar), P(x, 0, zFar)], gf);
    // top surface
    quad([P(x, 0.14, -2.9), P(xo, 0.14, -2.9), P(xo, 0.14, zFar), P(x, 0.14, zFar)], '#cfccc4');
    // small step from curb top down to sidewalk (sidewalk at 0.12)
    quad([P(xo, 0.12, -2.9), P(xo, 0.14, -2.9), P(xo, 0.14, zFar), P(xo, 0.12, zFar)], '#9d9a93');
    // ambient occlusion at the gutter
    const xg = s * (ROAD_HALF - 0.12);
    quad([P(xg, 0.002, -2.9), P(x, 0.002, -2.9), P(x, 0.002, zFar), P(xg, 0.002, zFar)], 'rgba(0,0,0,0.18)');
  }
  // curb segment joints
  const seg = 2.0;
  const off = distance % seg;
  for (let z = -off - seg; z < zFar; z += seg) {
    if (z < -2.9) continue;
    for (const s of [-1, 1]) {
      const x = s * ROAD_HALF, xo = s * (ROAD_HALF + 0.14);
      quad([P(x, 0, z), P(x, 0.14, z), P(x, 0.14, z + 0.04), P(x, 0, z + 0.04)], 'rgba(60,58,54,0.55)');
      quad([P(x, 0.141, z), P(xo, 0.141, z), P(xo, 0.141, z + 0.04), P(x, 0.141, z + 0.04)], 'rgba(60,58,54,0.45)');
    }
  }
  // building shadow on sidewalk (soft, along building base)
  for (const s of [-1, 1]) {
    const xb = s * (ROAD_HALF + SW_W), xs = s * (ROAD_HALF + SW_W * 0.25);
    const x1 = sx(xb, 0), x2 = sx(xs, 0);
    const g = ctx.createLinearGradient(x1, 0, x2, 0);
    g.addColorStop(0, 'rgba(0,0,0,0.28)'); g.addColorStop(1, 'rgba(0,0,0,0)');
    quad([P(xb, 0.123, -2.9), P(xs, 0.123, -2.9), P(xs, 0.123, zFar), P(xb, 0.123, zFar)], g);
  }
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

  // windows with frames, sills, glass reflection
  const floors = Math.max(1, Math.floor((h - 1.2) / 1.35));
  const cols = Math.max(1, Math.floor(b.len / 1.35));
  const stepZ = b.len / cols;
  for (let fl = 0; fl < floors; fl++) {
    const y0 = 1.3 + fl * 1.35;
    const wh = 0.85;
    if (y0 + wh > h - 0.35) break;
    // floor ledge line
    quad([P(xin, y0 - 0.2, z0), P(xin, y0 - 0.16, z0), P(xin, y0 - 0.16, z1), P(xin, y0 - 0.2, z1)], 'rgba(0,0,0,0.10)');
    for (let c = 0; c < cols; c++) {
      const wz0 = z0 + c * stepZ + stepZ * 0.27, wz1 = z0 + (c + 1) * stepZ - stepZ * 0.27;
      const rnd = hsh(b.id * 13 + fl * 7 + c);
      const lit = rnd > 0.82;
      const fw = 0.05;
      // outer frame / reveal
      quad([P(xin, y0 - fw, wz0 - fw), P(xin, y0 + wh + fw, wz0 - fw), P(xin, y0 + wh + fw, wz1 + fw), P(xin, y0 - fw, wz1 + fw)], '#e6e1d6');
      // glass
      const gg = ctx.createLinearGradient(0, projY((wz0 + wz1) / 2, y0 + wh), 0, projY((wz0 + wz1) / 2, y0));
      if (lit) { gg.addColorStop(0, '#ffe7a8'); gg.addColorStop(1, '#e8b95a'); }
      else { gg.addColorStop(0, '#8ea6bf'); gg.addColorStop(0.45, '#4b647e'); gg.addColorStop(1, '#2f4156'); }
      quad([P(xin, y0, wz0), P(xin, y0 + wh, wz0), P(xin, y0 + wh, wz1), P(xin, y0, wz1)], gg);
      // diagonal reflection streak
      if (!lit) {
        const wm = (wz0 + wz1) / 2;
        ctx.save();
        ctx.beginPath();
        if (pathWorld(ctx, [P(xin, y0, wz0), P(xin, y0 + wh, wz0), P(xin, y0 + wh, wz1), P(xin, y0, wz1)])) ctx.clip();
        else { ctx.restore(); continue; }
        ctx.globalAlpha = 0.22;
        quad([P(xin, y0, wm - 0.18), P(xin, y0 + wh, wm + 0.05), P(xin, y0 + wh, wm + 0.16), P(xin, y0, wm - 0.07)], '#ffffff');
        ctx.restore();
      }
      // mullion
      const wm2 = (wz0 + wz1) / 2;
      quad([P(xin, y0, wm2 - 0.015), P(xin, y0 + wh, wm2 - 0.015), P(xin, y0 + wh, wm2 + 0.015), P(xin, y0, wm2 + 0.015)], '#dedad0');
      quad([P(xin, y0 + wh * 0.62 - 0.012, wz0), P(xin, y0 + wh * 0.62 + 0.012, wz0), P(xin, y0 + wh * 0.62 + 0.012, wz1), P(xin, y0 + wh * 0.62 - 0.012, wz1)], '#dedad0');
      // sill
      quad([P(xin, y0 - fw - 0.05, wz0 - fw - 0.04), P(xin, y0 - fw, wz0 - fw - 0.04), P(xin, y0 - fw, wz1 + fw + 0.04), P(xin, y0 - fw - 0.05, wz1 + fw + 0.04)], '#d6d0c3');
      quad([P(xin, y0 - fw - 0.08, wz0 - fw - 0.04), P(xin, y0 - fw - 0.05, wz0 - fw - 0.04), P(xin, y0 - fw - 0.05, wz1 + fw + 0.04), P(xin, y0 - fw - 0.08, wz1 + fw + 0.04)], 'rgba(0,0,0,0.25)');
    }
  }
  // ground floor
  const dz = z0 + b.len * 0.5;
  if (b.shop) {
    // shopfront with frame
    quad([P(xin, 0.28, z0 + 0.3), P(xin, 1.12, z0 + 0.3), P(xin, 1.12, z1 - 0.3), P(xin, 0.28, z1 - 0.3)], '#3a3128');
    const sg = ctx.createLinearGradient(0, projY(dz, 1.05), 0, projY(dz, 0.34));
    sg.addColorStop(0, '#9fb3c4'); sg.addColorStop(0.5, '#5d7386'); sg.addColorStop(1, '#3b4a58');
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
    const dg = ctx.createLinearGradient(0, projY(dz, 0.98), 0, projY(dz, 0.12));
    dg.addColorStop(0, shade(b.door, 1.15)); dg.addColorStop(1, shade(b.door, 0.8));
    quad([P(xin, 0.12, dz - 0.34), P(xin, 0.98, dz - 0.34), P(xin, 0.98, dz + 0.34), P(xin, 0.12, dz + 0.34)], dg);
    quad([P(xin, 0.52, dz - 0.26), P(xin, 0.9, dz - 0.26), P(xin, 0.9, dz + 0.26), P(xin, 0.52, dz + 0.26)], 'rgba(180,200,215,0.55)');
    // canopy above door
    const xc = side * (sw - 0.3);
    quad([P(xc, 1.08, dz - 0.55), P(xin, 1.14, dz - 0.55), P(xin, 1.14, dz + 0.55), P(xc, 1.08, dz + 0.55)], '#4a4642');
    if (b.len > 3.5) {
      for (const [wa, wb] of [[z0 + 0.4, dz - 0.75], [dz + 0.75, z1 - 0.4]]) {
        if (wb - wa < 0.3) continue;
        quad([P(xin, 0.38, wa - 0.04), P(xin, 1.0, wa - 0.04), P(xin, 1.0, wb + 0.04), P(xin, 0.38, wb + 0.04)], '#e6e1d6');
        const wg = ctx.createLinearGradient(0, projY((wa + wb) / 2, 0.96), 0, projY((wa + wb) / 2, 0.42));
        wg.addColorStop(0, '#8ea6bf'); wg.addColorStop(1, '#2f4156');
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

function drawTree(x, z, seed) {
  if (nearD(x, 3.0, z) < 0) return;
  const p = persp(z);
  const u = scaleX * p;
  const bx = sx(x, z);
  const yb = projY(z, 0.12);
  softShadow(x, z, 0.55, 0.18, 0.4);
  // tree pit
  ctx.fillStyle = '#5b5147';
  ctx.beginPath(); ctx.ellipse(bx, yb, 0.28 * u, 0.07 * f * p, 0, 0, Math.PI * 2); ctx.fill();
  // trunk with slight curve
  const top = projY(z, 1.5);
  const tg = ctx.createLinearGradient(bx - 0.07 * u, 0, bx + 0.07 * u, 0);
  tg.addColorStop(0, '#4a3422'); tg.addColorStop(0.5, '#7a5a3c'); tg.addColorStop(1, '#3e2b1c');
  ctx.fillStyle = tg;
  ctx.beginPath();
  ctx.moveTo(bx - 0.07 * u, yb); ctx.lineTo(bx + 0.07 * u, yb);
  ctx.lineTo(bx + 0.045 * u, top); ctx.lineTo(bx - 0.045 * u, top);
  ctx.closePath(); ctx.fill();
  // canopy: several overlapping blobs with shading
  const r = (0.62 + 0.18 * hsh(seed)) * u;
  const cy = projY(z, 2.25);
  const blobs = [[0, 0, 1.0], [-0.55, 0.2, 0.7], [0.55, 0.15, 0.72], [-0.25, -0.45, 0.68], [0.3, -0.4, 0.7]];
  for (let i = 0; i < blobs.length; i++) {
    const [ox, oy, rr] = blobs[i];
    const cx2 = bx + ox * r, cy2 = cy + oy * r * (f / scaleX);
    const grd = ctx.createRadialGradient(cx2 - rr * r * 0.35, cy2 - rr * r * 0.4, rr * r * 0.1, cx2, cy2, rr * r);
    const tone = hsh(seed * 3 + i);
    grd.addColorStop(0, tone > 0.5 ? '#7fae52' : '#74a34b');
    grd.addColorStop(0.6, '#4f8339');
    grd.addColorStop(1, '#2f5526');
    ctx.fillStyle = grd;
    ctx.beginPath(); ctx.arc(cx2, cy2, rr * r, 0, Math.PI * 2); ctx.fill();
  }
}

function drawCity() {
  const zFar = DRAW_DIST + 10;
  const period = 6.0;
  const first = Math.floor((distance - 4) / period);
  const items = [];
  for (let i = first; ; i++) {
    const z = i * period - distance;
    if (z > zFar) break;
    for (const side of [-1, 1]) {
      const id = i * 2 + (side > 0 ? 1 : 0) + 1000;
      const len = period - 0.15 - hsh(id * 3) * 0.9;
      const h = 4.5 + hsh(id * 5) * 7.5; // some roofs stay below the camera, taller houses rise above the horizon
      const b = {
        id, z: z + hsh(id * 7) * 0.3, len, h,
        depth: 3 + hsh(id * 11) * 2,
        col: BLD_COLORS[Math.floor(hsh(id * 17) * BLD_COLORS.length)],
        roof: ROOF_COLORS[Math.floor(hsh(id * 19) * ROOF_COLORS.length)],
        pitched: hsh(id * 23) > 0.55 && h < 7.5,
        roofH: 0.8 + hsh(id * 29) * 0.6,
        shop: hsh(id * 31) > 0.6,
        door: ['#5a3420', '#2f4f6f', '#7a2e2e', '#3b5d3a'][Math.floor(hsh(id * 37) * 4)]
      };
      if (b.z + b.len < -3) continue;
      items.push({ z: b.z, kind: 'b', b, side });
      const k = Math.floor(hsh(id * 41) * 3);
      const px = side * (ROAD_HALF + SW_W * 0.55);
      if (k === 0) items.push({ z: z + period * 0.5, kind: 'l', x: px });
      else if (k === 1) items.push({ z: z + period * 0.5, kind: 't', x: px, seed: id });
    }
  }
  items.sort((a, c) => c.z - a.z);
  for (const it of items) {
    if (it.kind === 'b') drawBuilding(it.b, it.side);
    else if (it.kind === 'l') drawLamp(it.x, it.z);
    else drawTree(it.x, it.z, it.seed);
  }
}

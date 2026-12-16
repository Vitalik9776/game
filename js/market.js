'use strict';

// ---------- Environments + the farmers' market ----------
// The street is divided into segments of XS_BLOCK_ROWS rows; a segment starts right after the cross street of the previous intersection
// (row XS_AT + 2). ENV_CYCLE says which environment the segments have, in order, repeating: 5 city segments (~700 u = about 60 s of riding),
// then 4 segments of the farmers' market (~480 u), then 3 of city again. More environments: add an entry to ENVIRONMENTS (flags such as
// traffic / ground tint) and a draw function pair like mkRow / mkFarRow, then list it in ENV_CYCLE.
const ENVIRONMENTS = {
  city:   { id: 'city',   traffic: true },
  market: { id: 'market', traffic: 'pumpkin', tint: 'rgba(190,140,90,0.22)', road: 'rgba(146,112,80,0.34)', joint: 'rgba(36,24,12,0.30)' }   // road "cars" are rolling pumpkins (traffic.js), oil is a banana peel (logic.js)
};
const ENV_CYCLE = [['city', 5], ['market', 4], ['city', 3]];
const ENV_CYCLE_LEN = ENV_CYCLE.reduce((a, c) => a + c[1], 0);
const ENV_ROW0 = XS_AT + 2;
let envForce = null;                                               // debug: 'market' / 'city' everywhere
function envSeg(i) { return Math.floor((i - ENV_ROW0) / XS_BLOCK_ROWS); }
function envOfSeg(s) {
  if (envForce) return envForce;
  if (s < 0) return 'city';
  let k = s % ENV_CYCLE_LEN;
  for (const c of ENV_CYCLE) { if (k < c[1]) return c[0]; k -= c[1]; }
  return 'city';
}
function envOfRow(i) { return envOfSeg(envSeg(i)); }
function envAtZ(zw) { return envOfRow(Math.floor(zw / 6)); }       // zw = world z (distance + z)
// market stretches (z relative to the rider) that intersect [zNear, zFar]
function mkIntervals(zNear, zFar) {
  const out = [], s0 = envSeg(Math.floor((distance + zNear) / 6)), s1 = envSeg(Math.floor((distance + zFar) / 6));
  for (let s = s0; s <= s1; s++) if (envOfSeg(s) === 'market') {
    const za = 6 * (XS_BLOCK_ROWS * s + ENV_ROW0) - distance, zb = 6 * (XS_BLOCK_ROWS * s + ENV_ROW0 + XS_BLOCK_ROWS) - distance;
    out.push([Math.max(za, zNear), Math.min(zb, zFar), s, za]);
  }
  return out;
}
// the parts of [za, zb] that are market / not market
function envSplit(za, zb, want) {
  const out = []; let cur = za;
  for (const iv of mkIntervals(za, zb)) {
    if (want === 'market') out.push([iv[0], iv[1]]);
    else { if (iv[0] > cur) out.push([cur, iv[0]]); cur = Math.max(cur, iv[1]); }
  }
  if (want !== 'market' && cur < zb) out.push([cur, zb]);
  return out;
}

// ---------- palettes (natural, partly faded canvas; produce in real colours) ----------
const MK_AWN = [['#c4473a', '#efe6d4'], ['#3f7a52', '#ece4cf'], ['#d9a43c', '#f3ead0'], ['#3c6a96', '#e9e4d6'], ['#a85a3a', '#eadccb'],
  ['#8a9a6a', '#ece6d2'], ['#6b7d8a', '#e8e4da'], ['#b46a78', '#efe1dc'], ['#7a5a46', '#e6dccb'], ['#2f7f7a', '#e7e3d3']];
const MK_TARP = ['#ebe6d8', '#5d7a8c', '#56704c', '#cdb88e', '#9a4a3a', '#e2ddd0', '#7d8b6a'];          // plain tarps: canvas white, blue, green, beige, rust
const MK_BACK = ['#e6cfa9', '#e3bca2', '#efe0b6', '#cfd8b6', '#c9d4de', '#e3cfcc', '#e8c991', '#d6c3a8', '#d9d2c2', '#c8b9a0'];
const MK_BACK_DARK = MK_BACK.map(c => shade(c, 0.78)), MK_BACK_TOP = MK_BACK.map(c => shade(c, 0.62)), MK_BACK_CORN = MK_BACK.map(c => shade(c, 1.08));
const MK_ROOF = ['#9c5a43', '#8a4d3d', '#a86a4a', '#7d5a4a'];
const MK_SHUT = ['#3f6b4a', '#4a5f78', '#7a4a32', '#6b6b5a'];
const MK_COL = { back: '#5b4636', wood: '#a8774a', woodTop: '#cfa774', post: '#6e4c30', metal: '#8f969c', shade: 'rgba(30,18,6,0.24)' };
const MK_GOODS = ['tomato', 'apple', 'pumpkin', 'cabbage', 'carrot', 'citrus', 'potato', 'pepper', 'flowers', 'bread'];
const MK_GOODS_COL = { tomato: '#b8321f', apple: '#b4382c', pumpkin: '#d97a22', cabbage: '#8fb460', carrot: '#e07a22', citrus: '#e9b52e', potato: '#b08a5c', pepper: '#c23a22', flowers: '#d46b92', bread: '#c08440' };

// ---------- sprites (made once, in the menu: see bakeWarmList in bake.js) ----------
const MK = { goods: {}, fig: [], gate: null, bunting: null, lights: null, umb: [], stack: [], pumpkin: [], banana: null, broc: null };
const MK_PPU = 150;
function mkSprite(wU, hU, ppu, draw) {
  const cv = makeCanvas(Math.ceil(wU * ppu), Math.ceil(hU * ppu)), c = cv.getContext('2d');
  c.setTransform(ppu, 0, 0, ppu, cv.width / 2, cv.height);        // origin: bottom centre, y runs down (up = negative)
  c.lineJoin = 'round'; c.lineCap = 'round';
  draw(c);
  return { cv, w: cv.width / ppu, h: cv.height / ppu };
}
function mkBall(c, x, y, r, col, hi, line) {
  const g = c.createRadialGradient(x - r * 0.35, y - r * 0.4, r * 0.08, x, y, r * 1.05);
  g.addColorStop(0, hi); g.addColorStop(0.7, col); g.addColorStop(1, shade(col, 0.7));
  c.beginPath(); c.arc(x, y, r, 0, 6.2832); c.fillStyle = g; c.fill();
  c.lineWidth = 0.01; c.strokeStyle = line || 'rgba(40,10,0,0.35)'; c.stroke();
}
function mkCrate(c, w, h, seed) {                                   // worn slatted crate (or a wicker basket for odd seeds)
  if (seed % 2) {
    c.beginPath(); c.moveTo(-w / 2, -h); c.lineTo(w / 2, -h); c.lineTo(w / 2 - 0.06, 0); c.lineTo(-w / 2 + 0.06, 0); c.closePath();
    const g = c.createLinearGradient(0, -h, 0, 0); g.addColorStop(0, '#c9a066'); g.addColorStop(1, '#8a6436'); c.fillStyle = g; c.fill();
    c.save(); c.clip(); c.strokeStyle = 'rgba(80,50,20,0.55)'; c.lineWidth = 0.012;
    for (let x = -w / 2; x < w / 2; x += 0.05) { c.beginPath(); c.moveTo(x, -h); c.lineTo(x + 0.03, 0); c.stroke(); }
    for (let y = -h + 0.05; y < 0; y += 0.06) { c.beginPath(); c.moveTo(-w / 2, y); c.lineTo(w / 2, y); c.stroke(); }
    c.restore(); c.fillStyle = '#a87c46'; c.fillRect(-w / 2 - 0.02, -h - 0.03, w + 0.04, 0.05);
    return;
  }
  const g = c.createLinearGradient(0, -h, 0, 0); g.addColorStop(0, '#c99a62'); g.addColorStop(1, '#8a603e');
  c.fillStyle = g; c.fillRect(-w / 2, -h, w, h);
  c.fillStyle = 'rgba(40,22,8,0.35)'; c.fillRect(-w / 2, -h, w, 0.04);                       // shadow under the produce
  c.strokeStyle = 'rgba(60,35,15,0.7)'; c.lineWidth = 0.012;
  for (const k of [0.36, 0.68]) { c.beginPath(); c.moveTo(-w / 2, -h * k); c.lineTo(w / 2, -h * k); c.stroke(); }
  c.strokeStyle = 'rgba(70,45,20,0.25)'; c.lineWidth = 0.006;                                 // wood grain
  for (let k = 0; k < 6; k++) { const y = -h * (0.1 + k * 0.15); c.beginPath(); c.moveTo(-w / 2 + 0.05, y); c.quadraticCurveTo(0, y + 0.012 * ((k % 2) * 2 - 1), w / 2 - 0.05, y); c.stroke(); }
  c.fillStyle = '#6f4a2a'; c.fillRect(-w / 2, -h, 0.05, h); c.fillRect(w / 2 - 0.05, -h, 0.05, h);
  c.lineWidth = 0.014; c.strokeStyle = '#3d2412'; c.strokeRect(-w / 2, -h, w, h);
}
function mkSlate(c, x, y, seed) {                                  // little price board on a stick: chalk squiggles, nothing readable
  c.fillStyle = '#6b4a2a'; c.fillRect(x - 0.012, y, 0.024, 0.22);
  c.fillStyle = '#8a6238'; c.fillRect(x - 0.15, y - 0.17, 0.3, 0.2); c.fillStyle = '#2b2d2c'; c.fillRect(x - 0.13, y - 0.15, 0.26, 0.16);
  c.strokeStyle = 'rgba(240,240,230,0.85)'; c.lineWidth = 0.012;
  for (let l = 0; l < 2; l++) { c.beginPath(); const yy = y - 0.11 + l * 0.07, n = 3 + (seed + l) % 3; c.moveTo(x - 0.1, yy);
    for (let k = 1; k <= n; k++) c.quadraticCurveTo(x - 0.1 + (k - 0.5) * 0.2 / n, yy - 0.025, x - 0.1 + k * 0.2 / n, yy); c.stroke(); }
}
function mkMound(c, type, seed) {
  const rnd = k => hsh(seed * 31 + k * 7.3);
  for (let r = 3; r >= 0; r--) {
    const n = 6 - r, y = -0.27 - r * 0.115, span = 0.36 - r * 0.05;
    for (let j = 0; j < n; j++) {
      const x = -span + (2 * span) * (n === 1 ? 0.5 : j / (n - 1)) + (rnd(r * 9 + j) - 0.5) * 0.04, yy = y + (rnd(r * 5 + j + 40) - 0.5) * 0.04, v = rnd(r * 3 + j);
      if (type === 'tomato') { mkBall(c, x, yy, 0.08 + v * 0.012, v > 0.8 ? '#d8582a' : '#b8281a', '#f07a5e'); c.fillStyle = '#3f7a2c'; c.beginPath(); c.arc(x, yy - 0.072, 0.022, 0, 6.28); c.fill(); }
      else if (type === 'apple') { const g = v > 0.65; mkBall(c, x, yy, 0.083, g ? '#8bb03a' : '#a8302a', g ? '#d8e88a' : '#e8806a'); if (!g) { c.fillStyle = 'rgba(240,200,80,0.35)'; c.beginPath(); c.arc(x + 0.03, yy + 0.02, 0.035, 0, 6.28); c.fill(); }
        c.strokeStyle = '#5a3a1a'; c.lineWidth = 0.012; c.beginPath(); c.moveTo(x, yy - 0.07); c.lineTo(x + 0.01, yy - 0.105); c.stroke(); }
      else if (type === 'citrus') { const o = v > 0.5; mkBall(c, x, yy, 0.085, o ? '#e07d12' : '#e3bb24', o ? '#ffbe6a' : '#fbe98a'); }
      else if (type === 'potato') { c.save(); c.translate(x, yy); c.rotate(v * 3); c.beginPath(); c.ellipse(0, 0, 0.095, 0.07, 0, 0, 6.28); const g = c.createRadialGradient(-0.03, -0.03, 0.01, 0, 0, 0.1); g.addColorStop(0, '#d9b98a'); g.addColorStop(1, '#94703f'); c.fillStyle = g; c.fill();
        c.fillStyle = 'rgba(90,60,30,0.5)'; c.beginPath(); c.arc(0.03, 0.01, 0.008, 0, 6.28); c.arc(-0.03, -0.015, 0.007, 0, 6.28); c.fill(); c.restore(); }
      else if (type === 'pepper') { const col = v < 0.4 ? '#c22a1c' : (v < 0.7 ? '#e8b21e' : '#3f8a2c'); c.beginPath(); c.ellipse(x, yy, 0.075, 0.09, (v - 0.5) * 0.6, 0, 6.28); const g = c.createLinearGradient(x - 0.07, 0, x + 0.07, 0); g.addColorStop(0, shade(col, 1.25)); g.addColorStop(1, shade(col, 0.75)); c.fillStyle = g; c.fill();
        c.fillStyle = '#3a6a22'; c.fillRect(x - 0.012, yy - 0.115, 0.024, 0.04); }
      else if (type === 'cabbage') { if (r > 2) continue; mkBall(c, x, yy - 0.03, 0.125, '#7ea64e', '#d4ec9e'); c.strokeStyle = 'rgba(225,245,195,0.75)'; c.lineWidth = 0.013; c.beginPath(); c.arc(x - 0.02, yy - 0.03, 0.07, 3.6, 5.6); c.stroke(); c.beginPath(); c.arc(x + 0.03, yy - 0.01, 0.09, 4.1, 6.0); c.stroke(); }
      else if (type === 'pumpkin') { if (r > 1) continue; const px = x * 1.25; c.beginPath(); c.ellipse(px, yy - 0.05, 0.16, 0.125, 0, 0, 6.28); const g = c.createRadialGradient(px - 0.05, yy - 0.1, 0.02, px, yy - 0.05, 0.18); g.addColorStop(0, '#f6a248'); g.addColorStop(1, '#c4600f'); c.fillStyle = g; c.fill(); c.lineWidth = 0.012; c.strokeStyle = 'rgba(110,40,0,0.5)'; c.stroke();
        for (const k of [-0.07, 0.07]) { c.beginPath(); c.ellipse(px + k, yy - 0.05, 0.05, 0.12, 0, 0, 6.28); c.stroke(); } c.fillStyle = '#4b6a2a'; c.fillRect(px - 0.012, yy - 0.19, 0.025, 0.05); }
      else if (type === 'carrot') { if (r > 2) continue; const a = (v - 0.5) * 0.7; c.save(); c.translate(x, yy + 0.05); c.rotate(a);
        c.fillStyle = '#e07a1c'; c.beginPath(); c.moveTo(-0.045, -0.02); c.lineTo(0.045, -0.02); c.lineTo(0, -0.30); c.closePath(); c.fill(); c.strokeStyle = 'rgba(120,50,0,0.45)'; c.lineWidth = 0.008; c.stroke();
        c.fillStyle = '#4d8a32'; for (const k of [-0.05, 0, 0.05]) { c.beginPath(); c.ellipse(k, 0.03, 0.022, 0.07, k * 4, 0, 6.28); c.fill(); } c.restore(); }
      else if (type === 'bread') { if (r > 2) continue; c.save(); c.translate(x, yy - 0.03); c.rotate((v - 0.5) * 0.6); c.beginPath(); c.ellipse(0, 0, 0.13, 0.07, 0, 0, 6.28); const g = c.createLinearGradient(0, -0.07, 0, 0.07); g.addColorStop(0, '#e2a85e'); g.addColorStop(1, '#9e5f24'); c.fillStyle = g; c.fill();
        c.strokeStyle = 'rgba(250,225,170,0.75)'; c.lineWidth = 0.012; for (const k of [-0.05, 0, 0.05]) { c.beginPath(); c.moveTo(k - 0.02, -0.04); c.lineTo(k + 0.02, 0.04); c.stroke(); } c.restore(); }
    }
  }
}
function mkGoodsSprite(type, seed) {
  if (type === 'flowers') return mkSprite(1.0, 1.25, MK_PPU, c => {                          // zinc bucket with flowers (stands on the ground)
    const cols = ['#d9487a', '#eebc32', '#f4f1ea', '#8a56c0', '#e0693a', '#f2a0b4', '#c8303a'];
    for (let k = 0; k < 15; k++) { const a = -0.62 + 1.24 * hsh(seed * 5 + k), L = 0.55 + hsh(seed * 9 + k) * 0.4, x1 = Math.sin(a) * L * 0.8, y1 = -0.3 - Math.cos(a) * L;
      c.strokeStyle = '#3e7a2e'; c.lineWidth = 0.02; c.beginPath(); c.moveTo(Math.sin(a) * 0.05, -0.3); c.lineTo(x1, y1); c.stroke();
      c.fillStyle = '#4f8a3a'; c.beginPath(); c.ellipse((Math.sin(a) * 0.05 + x1) / 2 + 0.03, (y1 - 0.3) / 2, 0.035, 0.012, a + 0.6, 0, 6.28); c.fill(); }
    for (let k = 0; k < 15; k++) { const a = -0.62 + 1.24 * hsh(seed * 5 + k), L = 0.55 + hsh(seed * 9 + k) * 0.4, x1 = Math.sin(a) * L * 0.8, y1 = -0.3 - Math.cos(a) * L, col = cols[Math.floor(hsh(seed * 13 + k) * cols.length)];
      for (let p = 0; p < 6; p++) { const pa = p * 1.047; c.beginPath(); c.arc(x1 + Math.cos(pa) * 0.04, y1 + Math.sin(pa) * 0.04, 0.038, 0, 6.28); c.fillStyle = col; c.fill(); }
      c.beginPath(); c.arc(x1, y1, 0.026, 0, 6.28); c.fillStyle = '#e8c44a'; c.fill(); }
    const g = c.createLinearGradient(-0.3, 0, 0.3, 0); g.addColorStop(0, '#7f8892'); g.addColorStop(0.45, '#d3d9de'); g.addColorStop(1, '#646c76');
    c.beginPath(); c.moveTo(-0.27, -0.46); c.lineTo(0.27, -0.46); c.lineTo(0.21, 0); c.lineTo(-0.21, 0); c.closePath(); c.fillStyle = g; c.fill(); c.lineWidth = 0.018; c.strokeStyle = '#3a4048'; c.stroke();
    c.beginPath(); c.ellipse(0, -0.46, 0.27, 0.04, 0, 0, 6.28); c.fillStyle = '#a2aab3'; c.fill(); c.stroke();
  });
  return mkSprite(1.0, 1.0, MK_PPU, c => { mkMound(c, type, seed); mkCrate(c, 0.86, 0.3, seed); if (hsh(seed * 3.3) > 0.45) mkSlate(c, 0.3, -0.5, seed); });
}
function mkStackSprite(seed) {                                     // empty crates stacked on the ground
  return mkSprite(1.1, 1.2, 120, c => {
    const off = (hsh(seed) - 0.5) * 0.12;
    c.fillStyle = 'rgba(20,12,4,0.25)'; c.beginPath(); c.ellipse(0, -0.01, 0.48, 0.05, 0, 0, 6.28); c.fill();
    c.save(); mkCrate(c, 0.8, 0.32, 0); c.translate(off, -0.33); mkCrate(c, 0.8, 0.32, 0); if (seed % 2 === 0) { c.translate(-off * 1.6, -0.33); mkCrate(c, 0.76, 0.3, 0); } c.restore();
  });
}
function mkUmbrellaSprite(col, col2) {                             // square market umbrella seen from the street: canopy panels + pole
  return mkSprite(2.8, 2.7, 70, c => {
    c.fillStyle = '#6a6e72'; c.fillRect(-0.035, -2.3, 0.07, 2.3);
    const top = -2.62, ey = -1.95, ex = 1.32;
    for (let k = 0; k < 4; k++) { const x0 = -ex + k * ex / 2, x1 = x0 + ex / 2;
      c.beginPath(); c.moveTo(0, top); c.lineTo(x0, ey); c.quadraticCurveTo((x0 + x1) / 2, ey + 0.08, x1, ey); c.closePath(); c.fillStyle = k % 2 ? col : col2; c.fill(); }
    c.beginPath(); c.moveTo(0, top); c.lineTo(-ex, ey); c.lineTo(ex, ey); c.closePath(); c.lineWidth = 0.02; c.strokeStyle = 'rgba(30,20,10,0.5)'; c.stroke();
    const g = c.createLinearGradient(0, top, 0, ey); g.addColorStop(0, 'rgba(255,255,255,0.18)'); g.addColorStop(1, 'rgba(0,0,0,0.18)');
    c.beginPath(); c.moveTo(0, top); c.lineTo(-ex, ey); c.lineTo(ex, ey); c.closePath(); c.fillStyle = g; c.fill();
    for (let k = 0; k < 8; k++) { const x0 = -ex + k * ex / 4; c.beginPath(); c.moveTo(x0, ey); c.quadraticCurveTo(x0 + ex / 8, ey + 0.16, x0 + ex / 4, ey); c.closePath(); c.fillStyle = shade(col, 0.85); c.fill(); }
    c.fillStyle = '#4a4e52'; c.beginPath(); c.arc(0, top - 0.03, 0.05, 0, 6.28); c.fill();
  });
}
function mkPerson(c, o) {                                          // a simple figure, ~1.75 u tall, origin = feet
  const OUT = '#2a1f2e';
  c.lineWidth = 0.02; c.strokeStyle = OUT;
  if (o.skirt) { c.fillStyle = o.skin; for (const sx0 of [-0.08, 0.02]) c.fillRect(sx0, -0.5, 0.06, 0.48);
    c.beginPath(); c.moveTo(-0.16, -0.86); c.lineTo(0.16, -0.86); c.lineTo(0.22, -0.42); c.lineTo(-0.22, -0.42); c.closePath(); c.fillStyle = o.skirt; c.fill(); c.stroke(); }
  else { c.fillStyle = o.pants; for (const sx0 of [-0.095, 0.005]) { c.beginPath(); c.rect(sx0, -0.86, 0.09, 0.84); c.fill(); c.stroke(); } }
  c.fillStyle = '#2f2a2c'; for (const sx0 of [-0.11, 0.0]) { c.beginPath(); c.ellipse(sx0 + 0.055, -0.02, 0.07, 0.035, 0, 0, 6.28); c.fill(); }
  if (o.pack) { c.fillStyle = o.pack; c.beginPath(); c.rect(-0.2, -1.34, 0.4, 0.42); c.fill(); c.stroke(); }
  c.beginPath(); c.moveTo(-0.2, -1.36); c.quadraticCurveTo(0, -1.44, 0.2, -1.36); c.lineTo(0.18, -0.8); c.lineTo(-0.18, -0.8); c.closePath(); c.fillStyle = o.shirt; c.fill(); c.stroke();
  if (o.jacket) { c.fillStyle = o.jacket; for (const s of [-1, 1]) { c.beginPath(); c.moveTo(s * 0.2, -1.36); c.lineTo(s * 0.05, -1.38); c.lineTo(s * 0.03, -0.76); c.lineTo(s * 0.2, -0.76); c.closePath(); c.fill(); c.stroke(); } }
  if (o.apron) { c.beginPath(); c.moveTo(-0.13, -1.22); c.lineTo(0.13, -1.22); c.lineTo(0.15, -0.55); c.lineTo(-0.15, -0.55); c.closePath(); c.fillStyle = o.apron; c.fill(); c.stroke();
    c.fillStyle = 'rgba(0,0,0,0.15)'; c.fillRect(-0.08, -0.95, 0.16, 0.1); }
  if (o.scarf) { c.fillStyle = o.scarf; c.fillRect(-0.12, -1.42, 0.24, 0.07); c.fillRect(0.02, -1.38, 0.06, 0.22); }
  const sl = o.jacket || o.shirt;
  for (const s of [-1, 1]) { c.strokeStyle = OUT; c.lineWidth = 0.1; c.beginPath(); c.moveTo(s * 0.2, -1.32); c.lineTo(s * 0.25, -0.92); c.stroke(); c.strokeStyle = sl; c.lineWidth = 0.075; c.beginPath(); c.moveTo(s * 0.2, -1.32); c.lineTo(s * 0.25, -0.92); c.stroke();
    c.fillStyle = o.skin; c.beginPath(); c.arc(s * 0.255, -0.88, 0.045, 0, 6.28); c.fill(); }
  c.fillStyle = o.skin; c.fillRect(-0.04, -1.5, 0.08, 0.1);
  if (o.longHair) { c.beginPath(); c.ellipse(0, -1.53, 0.16, 0.19, 0, 0, 6.28); c.fillStyle = o.hair; c.fill(); }
  c.beginPath(); c.arc(0, -1.6, 0.115, 0, 6.28); c.fillStyle = o.skin; c.fill(); c.lineWidth = 0.018; c.strokeStyle = OUT; c.stroke();
  if (!o.longHair) { c.beginPath(); c.arc(0, -1.62, 0.118, 3.35, 6.07); c.fillStyle = o.hair; c.fill(); }
  else { c.beginPath(); c.arc(0, -1.63, 0.12, 3.2, 6.22); c.fillStyle = o.hair; c.fill(); }
  c.fillStyle = OUT; for (const e of [-0.04, 0.04]) { c.beginPath(); c.arc(e, -1.6, 0.01, 0, 6.28); c.fill(); }
  c.strokeStyle = 'rgba(120,50,40,0.7)'; c.lineWidth = 0.011; c.beginPath(); c.arc(0, -1.575, 0.032, 0.4, 2.75); c.stroke();
  if (o.hat === 'straw') { c.beginPath(); c.ellipse(0, -1.69, 0.23, 0.045, 0, 0, 6.28); c.fillStyle = '#d9c084'; c.fill(); c.lineWidth = 0.016; c.strokeStyle = OUT; c.stroke(); c.beginPath(); c.arc(0, -1.71, 0.1, 3.14, 6.28); c.fill(); c.stroke(); c.fillStyle = o.band || '#7a4a32'; c.fillRect(-0.1, -1.75, 0.2, 0.035); }
  else if (o.hat === 'cap') { c.beginPath(); c.arc(0, -1.65, 0.12, 3.14, 6.28); c.fillStyle = o.band || '#3c5a7a'; c.fill(); c.lineWidth = 0.016; c.strokeStyle = OUT; c.stroke(); c.fillRect(0.0, -1.66, 0.18, 0.03); }
  else if (o.hat === 'flat') { c.beginPath(); c.ellipse(0, -1.69, 0.14, 0.06, 0, 3.14, 6.28); c.fillStyle = o.band || '#5a5048'; c.fill(); c.fillRect(-0.14, -1.7, 0.3, 0.035); }
  if (o.item === 'basket') { c.beginPath(); c.ellipse(0.29, -0.72, 0.13, 0.085, 0, 0, 6.28); c.fillStyle = '#b8935a'; c.fill(); c.lineWidth = 0.018; c.strokeStyle = '#5a3a14'; c.stroke(); c.beginPath(); c.arc(0.29, -0.76, 0.12, 3.14, 6.28); c.stroke(); mkBall(c, 0.26, -0.78, 0.04, '#b8321f', '#f07a5e'); c.fillStyle = '#5f9a3a'; c.beginPath(); c.ellipse(0.33, -0.8, 0.05, 0.03, 0.4, 0, 6.28); c.fill(); }
  else if (o.item === 'bag') { c.fillStyle = o.bag || '#e2d2a8'; c.beginPath(); c.moveTo(0.22, -0.9); c.lineTo(0.4, -0.9); c.lineTo(0.42, -0.52); c.lineTo(0.2, -0.52); c.closePath(); c.fill(); c.lineWidth = 0.018; c.strokeStyle = OUT; c.stroke(); c.beginPath(); c.moveTo(0.25, -0.9); c.quadraticCurveTo(0.31, -1.05, 0.37, -0.9); c.stroke(); c.fillStyle = '#4f8a3a'; c.fillRect(0.27, -0.98, 0.03, 0.09); c.fillRect(0.33, -1.0, 0.02, 0.1); }
  else if (o.item === 'net') { c.strokeStyle = '#3a3a3a'; c.lineWidth = 0.01; c.beginPath(); c.moveTo(-0.26, -0.9); c.lineTo(-0.36, -0.6); c.lineTo(-0.18, -0.6); c.closePath(); c.stroke(); mkBall(c, -0.29, -0.67, 0.045, '#e07d12', '#ffbe6a'); mkBall(c, -0.23, -0.7, 0.04, '#8bb03a', '#d8e88a'); }
}
const MK_VENDORS = [
  { skin: '#e2ad8a', hair: '#4a2c1a', shirt: '#ece8de', pants: '#3b4d6b', apron: '#3f6a4a', hat: 'straw', band: '#7a4a32' },
  { skin: '#c48a62', hair: '#1f1612', shirt: '#b9c9d6', pants: '#4b4036', apron: '#8a3a2e', hat: 'cap', band: '#3c5a7a' },
  { skin: '#eec2a0', hair: '#8b6a45', shirt: '#e8d9b0', pants: '#5a4a3a', apron: '#4a5f78', longHair: true, scarf: '#b46a78' },
  { skin: '#8d5a3c', hair: '#1a1210', shirt: '#dcd6c8', pants: '#3a3a3f', apron: '#a6844a', hat: 'flat', band: '#4a4038' },
  { skin: '#e8b898', hair: '#c8c2b8', shirt: '#7a8a6a', pants: '#3f3a36', jacket: '#5a6a4a', apron: '#d8d0c0' },
  { skin: '#d9a07a', hair: '#5a3a22', shirt: '#c96a4a', pants: '#2f3a4f', apron: '#2f3a4a', longHair: true }
];
const MK_SHOPPERS = [
  { skin: '#e2ad8a', hair: '#7a3b22', shirt: '#b8606a', skirt: '#3f4a5a', item: 'basket', longHair: true },
  { skin: '#c48a62', hair: '#241812', shirt: '#4f7a5b', pants: '#6b5b49', item: 'bag', bag: '#e2d2a8' },
  { skin: '#eec2a0', hair: '#b9b3a8', shirt: '#e6dccb', pants: '#3b3b44', jacket: '#6a5a78', item: 'basket', hat: 'straw', band: '#5a4a6a' },
  { skin: '#8d5a3c', hair: '#14100e', shirt: '#d8823a', pants: '#2d3d5c', item: 'bag', bag: '#7fa3a0' },
  { skin: '#f0caa8', hair: '#d8b46a', shirt: '#e8e2d2', pants: '#4a6a8a', pack: '#a84a3a', longHair: true },
  { skin: '#d9a07a', hair: '#3a2a20', shirt: '#cfd6da', pants: '#4a4a4a', jacket: '#3c4a5a', hat: 'flat', band: '#6a5a4a', item: 'net' },
  { skin: '#e8b898', hair: '#6a4a30', shirt: '#c8a24a', skirt: '#7a3a3a', item: 'bag', bag: '#d8c8a0', longHair: true, scarf: '#3f6a7a' },
  { skin: '#b67a52', hair: '#1a1410', shirt: '#9ab08a', pants: '#5a4a3a', pack: '#3f5a4a' },
  { skin: '#e2ad8a', hair: '#9a9a9a', shirt: '#c8b8a0', pants: '#5a5450', jacket: '#7a6048', hat: 'cap', band: '#4a4a52', item: 'net' },
  { skin: '#c48a62', hair: '#2a1a12', shirt: '#7a5a8a', pants: '#3a3f4a', item: 'basket', longHair: true }
];
const MK_PEOPLE = MK_VENDORS.concat(MK_SHOPPERS), MK_NV = MK_VENDORS.length, MK_NS = MK_SHOPPERS.length;
function mkGateSprite() {                                          // timber gate with a garland, produce on the beam, no lettering
  return mkSprite(8.8, 5.3, 88, c => {
    const OUT = '#3d2412', cols = ['#b8473a', '#d9a43c', '#3f7a52', '#3c6a96', '#b46a78', '#e9e4d6'];
    for (const s of [-1, 1]) {
      const g = c.createLinearGradient(s * 3.85 - 0.14, 0, s * 3.85 + 0.14, 0); g.addColorStop(0, '#9a7048'); g.addColorStop(1, '#5e3c22');
      c.fillStyle = g; c.fillRect(s * 3.85 - 0.14, -4.9, 0.28, 4.9); c.lineWidth = 0.03; c.strokeStyle = OUT; c.strokeRect(s * 3.85 - 0.14, -4.9, 0.28, 4.9);
      for (let k = 0; k < 14; k++) { const y = -0.4 - k * 0.32, x = s * 3.85 + Math.sin(k * 1.7) * 0.14; mkBall(c, x, y, 0.13, k % 2 ? '#4a8a3a' : '#3a7a2e', '#8fc27a'); if (k % 3 === 0) mkBall(c, x + 0.05, y - 0.04, 0.05, cols[k % 6], '#ffffff'); }
    }
    const g2 = c.createLinearGradient(0, -5.1, 0, -4.35); g2.addColorStop(0, '#d8a466'); g2.addColorStop(1, '#a06c3a');
    c.fillStyle = g2; c.fillRect(-4.15, -5.1, 8.3, 0.75); c.lineWidth = 0.035; c.strokeStyle = OUT; c.strokeRect(-4.15, -5.1, 8.3, 0.75);
    c.strokeStyle = 'rgba(70,40,15,0.35)'; c.lineWidth = 0.02; for (const y of [-4.85, -4.6]) { c.beginPath(); c.moveTo(-4.1, y); c.lineTo(4.1, y); c.stroke(); }
    const em = [['#b8281a', '#f07a5e'], ['#a8302a', '#e8806a'], ['#d97a22', '#f6a248'], ['#e3bb24', '#fbe98a'], ['#7ea64e', '#d4ec9e']];
    for (let k = 0; k < 9; k++) { const x = -3.6 + k * 0.9, e = em[k % em.length]; mkBall(c, x, -4.72, 0.24, e[0], e[1]); c.fillStyle = '#3e7a2e'; c.beginPath(); c.ellipse(x + 0.04, -4.97, 0.07, 0.035, -0.5, 0, 6.28); c.fill(); }
    for (let k = 0; k < 33; k++) { const x = -4.0 + k * 0.25; c.fillStyle = cols[k % 6]; c.beginPath(); c.moveTo(x - 0.125, -4.35); c.lineTo(x + 0.125, -4.35); c.lineTo(x, -3.95 - (k % 2) * 0.08); c.closePath(); c.fill(); }
    for (let k = 0; k < 17; k++) { const x = -4.0 + k * 0.5; mkBall(c, x, -5.12, 0.1, '#4a8a3a', '#8fc27a', 'rgba(20,50,10,0.5)'); }
  });
}
const mkRope = x => -1.0 + 0.5 * (1 - (x / 4.15) * (x / 4.15));   // rope: -1.0 at the posts, sagging to -0.5 in the middle
function mkBuntingSprite() {                                       // faded cotton pennants, uneven spacing
  return mkSprite(8.4, 1.1, 84, c => {
    const cols = ['#b8473a', '#d9b45a', '#5a8a62', '#5a7a9a', '#c48a8a', '#ece4d2', '#8a7a9a'], N = 17;
    c.strokeStyle = '#4a3a2c'; c.lineWidth = 0.025; c.beginPath(); for (let k = 0; k <= 40; k++) { const x = -4.15 + k * 8.3 / 40; if (k) c.lineTo(x, mkRope(x)); else c.moveTo(x, mkRope(x)); } c.stroke();
    for (let k = 0; k < N; k++) { const x = -3.9 + k * 7.8 / (N - 1) + (hsh(k * 3.7) - 0.5) * 0.12, y = mkRope(x), L = 0.36 + hsh(k * 1.9) * 0.1, tw = (hsh(k * 5.1) - 0.5) * 0.08;
      c.fillStyle = cols[Math.floor(hsh(k * 7.3) * cols.length)]; c.globalAlpha = 0.9; c.beginPath(); c.moveTo(x - 0.14, y); c.lineTo(x + 0.14, y); c.lineTo(x + tw, y + L); c.closePath(); c.fill(); c.globalAlpha = 1; }
  });
}
function mkLightsSprite() {                                        // string of warm bulbs on a wire
  return mkSprite(8.4, 1.0, 84, c => {
    c.strokeStyle = '#2e2a26'; c.lineWidth = 0.02; c.beginPath(); for (let k = 0; k <= 40; k++) { const x = -4.15 + k * 8.3 / 40; if (k) c.lineTo(x, mkRope(x) + 0.2); else c.moveTo(x, mkRope(x) + 0.2); } c.stroke();
    for (let k = 0; k < 15; k++) { const x = -3.8 + k * 7.6 / 14, y = mkRope(x) + 0.2;
      c.fillStyle = 'rgba(255,214,120,0.25)'; c.beginPath(); c.arc(x, y + 0.12, 0.13, 0, 6.28); c.fill();
      c.fillStyle = '#2e2a26'; c.fillRect(x - 0.02, y, 0.04, 0.06); c.fillStyle = '#ffe3a0'; c.beginPath(); c.ellipse(x, y + 0.12, 0.045, 0.06, 0, 0, 6.28); c.fill(); }
  });
}
// ---------- rolling pumpkin (the market's "traffic", traffic.js) and banana peel (the market's oil, logic.js) ----------
const PUMPKIN_R = 0.52, PUMPKIN_FR = 8, PUMPKIN_RIBS = 12;
function mkPumpkinFrame(f) {                                       // rolls like a wheel (stem axis across the lane): the lobes move over the face
  return mkSprite(1.45, 1.2, 120, c => {
    const R = 0.5, rx = 0.62, cy = -0.55, ph = f / PUMPKIN_FR, N = PUMPKIN_RIBS;
    const gy = (th, x) => cy - R * Math.sin(th) * Math.sqrt(Math.max(0, 1 - (x / rx) * (x / rx)));
    c.beginPath();                                                   // slightly lobed silhouette
    for (let j = 0; j <= 72; j++) { const a = j / 72 * 6.2832, x = Math.cos(a) * rx, yy = Math.sin(a), th = Math.asin(Math.max(-1, Math.min(1, yy))), lob = 1 - 0.035 * Math.pow(Math.abs(Math.cos((th / 6.2832 * N - ph) * 3.1416)), 6) * Math.abs(yy);
      const y = cy + R * yy * lob; if (j) c.lineTo(x, y); else c.moveTo(x, y); }
    c.closePath();
    const g = c.createRadialGradient(-0.15, cy - 0.18, 0.04, 0, cy, 0.7); g.addColorStop(0, '#f39a3a'); g.addColorStop(0.6, '#d9681a'); g.addColorStop(1, '#8e3a08');
    c.fillStyle = g; c.fill(); c.save(); c.clip();
    for (let k = 0; k < N; k++) {                                    // lobes: a light band between two grooves, brightest facing the camera
      const t0 = (k + ph) / N * 6.2832 - 3.1416, t1 = t0 + 6.2832 / N, tm = (t0 + t1) / 2, cs = Math.cos(tm);
      if (cs <= 0.05) continue;
      const a = t0 + (t1 - t0) * 0.22, b = t1 - (t1 - t0) * 0.22;
      c.beginPath(); for (let j = 0; j <= 16; j++) { const x = -rx + j * 2 * rx / 16; if (j) c.lineTo(x, gy(a, x)); else c.moveTo(x, gy(a, x)); }
      for (let j = 16; j >= 0; j--) { const x = -rx + j * 2 * rx / 16; c.lineTo(x, gy(b, x)); }
      c.closePath(); c.fillStyle = 'rgba(255,178,92,' + (0.42 * cs * cs).toFixed(2) + ')'; c.fill();
      const tg = t0; if (Math.cos(tg) > 0.05) { c.beginPath(); for (let j = 0; j <= 16; j++) { const x = -rx + j * 2 * rx / 16; if (j) c.lineTo(x, gy(tg, x)); else c.moveTo(x, gy(tg, x)); }
        c.lineWidth = 0.008 + 0.02 * Math.cos(tg); c.strokeStyle = 'rgba(110,40,4,' + (0.2 + 0.35 * Math.cos(tg)).toFixed(2) + ')'; c.stroke(); }
    }
    const g2 = c.createLinearGradient(-rx, 0, rx, 0); g2.addColorStop(0, 'rgba(70,25,0,0.35)'); g2.addColorStop(0.3, 'rgba(0,0,0,0)'); g2.addColorStop(0.75, 'rgba(0,0,0,0)'); g2.addColorStop(1, 'rgba(70,25,0,0.4)');
    c.fillStyle = g2; c.fillRect(-rx, cy - R, 2 * rx, 2 * R);
    const g3 = c.createLinearGradient(0, cy - R, 0, cy + R); g3.addColorStop(0.65, 'rgba(0,0,0,0)'); g3.addColorStop(1, 'rgba(50,18,0,0.35)');
    c.fillStyle = g3; c.fillRect(-rx, cy - R, 2 * rx, 2 * R);
    c.restore();
    // stem at the end of the axis (right), dimple on the left
    c.fillStyle = 'rgba(90,40,5,0.5)'; c.beginPath(); c.ellipse(-rx + 0.035, cy, 0.03, 0.06, 0, 0, 6.28); c.fill();
    c.fillStyle = '#6b6a2e'; c.strokeStyle = '#3e3a16'; c.lineWidth = 0.012;
    c.beginPath(); c.moveTo(rx - 0.04, cy - 0.06); c.lineTo(rx + 0.1, cy - 0.08); c.quadraticCurveTo(rx + 0.17, cy - 0.1, rx + 0.16, cy - 0.04); c.lineTo(rx + 0.1, cy + 0.02); c.lineTo(rx - 0.04, cy + 0.05); c.closePath(); c.fill(); c.stroke();
    c.strokeStyle = '#4f7a2a'; c.lineWidth = 0.014; c.beginPath(); c.moveTo(rx + 0.05, cy - 0.07); c.bezierCurveTo(rx + 0.05, cy - 0.2, rx + 0.18, cy - 0.2, rx + 0.14, cy - 0.12); c.stroke();
  });
}
function mkBananaSprite() {                                        // a peel lying on the cobbles, seen from above at the camera's angle
  return mkSprite(1.1, 0.55, 140, c => {
    c.fillStyle = 'rgba(20,14,6,0.16)'; c.beginPath(); c.ellipse(0, -0.13, 0.36, 0.08, 0, 0, 6.28); c.fill();
    const flap = (a, L, w, col) => { c.save(); c.translate(0, -0.18); c.rotate(a); c.beginPath(); c.moveTo(-w, 0); c.quadraticCurveTo(-w * 1.3, -L * 0.6, 0, -L); c.quadraticCurveTo(w * 1.3, -L * 0.6, w, 0); c.closePath();
      const g = c.createLinearGradient(-w, 0, w, 0); g.addColorStop(0, shade(col, 0.8)); g.addColorStop(0.5, col); g.addColorStop(1, shade(col, 0.88)); c.fillStyle = g; c.fill();
      c.lineWidth = 0.008; c.strokeStyle = 'rgba(110,80,10,0.6)'; c.stroke(); c.fillStyle = '#4a3416'; c.beginPath(); c.arc(0, -L + 0.012, 0.014, 0, 6.28); c.fill(); c.restore(); };
    flap(-1.75, 0.33, 0.06, '#f2d24a'); flap(1.7, 0.31, 0.06, '#efcd42'); flap(-0.5, 0.2, 0.055, '#f6e27a');
    flap(0.45, 0.22, 0.055, '#f0d650');
    c.save(); c.translate(0, -0.18); c.beginPath(); c.ellipse(0, 0, 0.075, 0.055, 0, 0, 6.28); c.fillStyle = '#e8c43a'; c.fill(); c.fillStyle = '#f8efc8'; c.beginPath(); c.ellipse(0, -0.01, 0.045, 0.03, 0, 0, 6.28); c.fill(); c.restore();
    c.fillStyle = '#5a4a1a'; c.fillRect(-0.02, -0.17, 0.04, 0.08);
    c.fillStyle = 'rgba(90,60,20,0.55)'; for (let k = 0; k < 9; k++) { c.beginPath(); c.arc(-0.3 + hsh(k * 2.1) * 0.6, -0.22 + hsh(k * 4.3) * 0.12, 0.008 + hsh(k) * 0.008, 0, 6.28); c.fill(); }
  });
}
function drawPumpkin(o) {
  if (!MK.pumpkin.length) mkNeed();
  if (o.z - PUMPKIN_R + K_CAM < NEAR + 0.3) return;
  const roll = o.roll || 0, step = 6.2832 / PUMPKIN_RIBS / PUMPKIN_FR;
  const f = ((Math.floor(roll / step) % PUMPKIN_FR) + PUMPKIN_FR) % PUMPKIN_FR, spr = MK.pumpkin[f];
  const hop = 0.05 * Math.abs(Math.sin(roll * 0.9));
  softShadow(o.x, o.z, 0.62, 0.24, 0.55);
  const u = scaleX * persp(o.z), w = spr.w * u, h = spr.h * u, cx = sx(o.x, o.z), gy = projY(o.z, hop);
  ctx.drawImage(spr.cv, cx - w / 2, gy - h + 0.05 * u, w, h);
}
function drawBanana(o) {
  if (!MK.banana) mkNeed();
  if (o.z - 0.4 + K_CAM < NEAR + 0.2) return;
  const spr = MK.banana, u = scaleX * persp(o.z), w = 1.3 * u, h = w * spr.cv.height / spr.cv.width * Math.min(1.3, Math.max(0.6, (projY(o.z - 0.3, 0) - projY(o.z + 0.3, 0)) / (0.42 * u)));
  ctx.drawImage(spr.cv, sx(o.x, o.z) - w / 2, projY(o.z, 0) - h * 0.75, w, h);
}
function mkPumpkinZone() { return mkIntervals(-8, DRAW_DIST + 6).length > 0; }     // cars become pumpkins while any market is on the street

// one job per sprite for bakeWarm (bake.js); anything missing is made on demand (mkNeed)
function mkJobs() {
  const J = [];
  MK_GOODS.forEach((t, i) => { J.push(() => { if (!MK.goods[t]) MK.goods[t] = [mkGoodsSprite(t, i * 2 + 1), mkGoodsSprite(t, i * 2 + 12)]; }); });
  J.push(() => { if (!MK.fig.length) MK.fig = MK_PEOPLE.map(o => mkSprite(0.9, 1.8, 140, c => mkPerson(c, o))); });
  J.push(() => { if (!MK.gate) MK.gate = mkGateSprite(); }, () => { if (!MK.lights) MK.lights = mkLightsSprite(); });
  J.push(() => { if (!MK.umb.length) MK.umb = [['#e9e4d6', '#d9d2c2'], ['#3f7a52', '#35694a'], ['#c4473a', '#e9e2d2'], ['#3c6a96', '#e6e1d4']].map(p => mkUmbrellaSprite(p[0], p[1])); });
  J.push(() => { if (!MK.stack.length) MK.stack = [mkStackSprite(0), mkStackSprite(1)]; });
  J.push(() => { if (!MK.pumpkin.length) { const a = []; for (let f = 0; f < PUMPKIN_FR; f++) a.push(mkPumpkinFrame(f)); MK.pumpkin = a; } }, () => { if (!MK.banana) MK.banana = mkBananaSprite(); });
  J.push(() => { if (!MK.broc) MK.broc = mkBroccoliSprite(); }, ...brocHairJobs());
  J.push(() => { if (!MK.bunting) MK.bunting = mkBuntingSprite(); });              // last: mkNeed() checks it
  return J;
}
function mkNeed() { if (!MK.bunting) { for (const j of mkJobs()) j(); } }

// ---------- stalls: striped / plain canvas on wooden or metal frames, umbrellas, gaps; varied width ----------
const mkMemo = new Map();
function mkStall(i, k, side) {
  const id = i * 4 + k * 2 + (side > 0 ? 1 : 0), key = id;
  let st = mkMemo.get(key);
  if (st) return st;
  if (mkMemo.size > 800) mkMemo.clear();
  const h = n => hsh(id * 13.7 + n * 3.1), NG = MK_GOODS.length - 2;           // counter goods: no flowers / bread pairs mixed in randomly
  const g0 = Math.floor(h(1) * MK_GOODS.length), g1 = (g0 + 1 + Math.floor(h(2) * (MK_GOODS.length - 1))) % MK_GOODS.length, r = h(20);
  const w = 2.1 + h(21) * 0.85;
  st = { id, kind: r < 0.1 ? 'gap' : (r < 0.52 ? 'stripe' : (r < 0.82 ? 'plain' : 'umb')), w, o: h(22) * (3 - w),
    awn: Math.floor(h(3) * MK_AWN.length), tarp: Math.floor(h(23) * MK_TARP.length), umb: Math.floor(h(24) * 4), nst: h(25) > 0.5 ? 3 : 4, metal: h(26) > 0.55,
    g: [MK_GOODS[g0], MK_GOODS[g1], MK_GOODS[h(27) > 0.5 ? g0 : Math.floor(h(28) * NG)]], gi: [h(4) > 0.5 ? 1 : 0, h(5) > 0.5 ? 1 : 0, h(6) > 0.5 ? 1 : 0],
    vendor: h(7) < 0.85 ? Math.floor(h(8) * MK_NV) : -1, vz: 0.6 + h(9) * 1.2, shopper: h(10) < 0.5 ? MK_NV + Math.floor(h(11) * MK_NS) : -1, sz: 0.4 + h(12) * 2.0, sw: 0.8 + h(13) * 0.1, sa: 3.38 + h(29) * 0.1,
    floor: h(14) < 0.6 ? (h(15) < 0.3 ? 'flowers' : (h(15) < 0.6 ? 'stack' : MK_GOODS[Math.floor(h(16) * 8)])) : '', fz: 0.3 + h(17) * 2.2, fi: h(18) > 0.5 ? 1 : 0 };
  mkMemo.set(key, st);
  return st;
}
function mkSpr(spr, side, a, y, z, wU) {                           // billboard standing at (side * a, y, z), wU wide in world units
  if (!spr) return;
  const u = scaleX * persp(z), w = wU * u, h = w * spr.cv.height / spr.cv.width, cx = sx(side * a, z), gy = projY(z, y);
  ctx.drawImage(spr.cv, cx - w / 2, gy - h, w, h);
}
function mkStripes(pts4, z0, z1, n, col) {                         // n stripes (alternate bands along z) on a slanted/vertical strip, batched in one path
  const L = (z1 - z0) / (2 * n);
  ctx.beginPath(); let ok = false;
  for (let q = 0; q < n; q++) { const za = z0 + L * (2 * q + 1), zb = za + L; ok = pathWorld(ctx, pts4(za, zb)) || ok; }
  if (ok) { ctx.fillStyle = col; ctx.fill(); }
}
function mkFloor(st, s, z0, u) {
  if (u <= 26 || !st.floor) return;
  if (st.floor === 'stack') mkSpr(MK.stack[st.fi], s, 3.55, 0, z0 + st.fz, 0.85);
  else { const arr = MK.goods[st.floor]; if (arr) mkSpr(arr[st.fi], s, 3.5, 0, z0 + st.fz, st.floor === 'flowers' ? 0.9 : 0.85); }
}
function mkDrawStall(st, zs, side) {
  const z0 = zs + st.o, z1 = z0 + st.w, zm = (z0 + z1) / 2;
  if (z1 + K_CAM < NEAR + 0.4) return;
  const s = side, X = a => s * a, u = scaleX * persp(Math.max(zm, -3));
  if (st.kind === 'gap') { if (u > 20) mkSpr(MK.stack[st.fi], s, 4.0, 0, zm, 0.9); if (u > 26 && st.shopper >= 0) mkSpr(MK.fig[st.shopper], s, st.sa, 0, z0 + 0.3, st.sw); return; }
  const umb = st.kind === 'umb';
  // shade on the pavement under the canvas
  quad([P(X(3.3), 0.123, z0), P(X(4.95), 0.123, z0), P(X(4.95), 0.123, z1), P(X(3.3), 0.123, z1)], MK_COL.shade);
  // booth: back cloth (not under an umbrella), vendor, counter (front + top)
  if (!umb) quad([P(X(4.9), 0, z0), P(X(4.9), 2.5, z0), P(X(4.9), 2.5, z1), P(X(4.9), 0, z1)], st.metal ? '#4a4a48' : MK_COL.back);
  if (u > 22 && st.vendor >= 0) mkSpr(MK.fig[st.vendor], s, 4.35, 0, Math.min(z0 + st.vz, z1 - 0.4), 0.88);
  quad([P(X(3.35), 0, z0), P(X(3.35), 0.95, z0), P(X(3.35), 0.95, z1), P(X(3.35), 0, z1)], st.metal ? '#d8d2c4' : MK_COL.wood);
  if (st.metal) quad([P(X(3.349), 0, z0), P(X(3.349), 0.1, z0), P(X(3.349), 0.1, z1), P(X(3.349), 0, z1)], '#8f969c');
  quad([P(X(3.35), 0.95, z0), P(X(4.4), 0.95, z0), P(X(4.4), 0.95, z1), P(X(3.35), 0.95, z1)], MK_COL.woodTop);
  // goods on the counter, far LOD: just a coloured band
  const ng = st.w > 2.6 ? 3 : 2, gap = st.w / ng;
  if (u > 17) { for (let c = 0; c < ng; c++) { const t = st.g[c], arr = MK.goods[t]; if (arr) mkSpr(arr[st.gi[c]], s, 3.85, 0.95, z0 + gap * (c + 0.5), 0.92); } }
  else quad([P(X(3.5), 0.97, z0 + 0.1), P(X(4.2), 0.97, z0 + 0.1), P(X(4.2), 0.97, z1 - 0.1), P(X(3.5), 0.97, z1 - 0.1)], MK_GOODS_COL[st.g[0]]);
  if (umb) { if (MK.umb.length) mkSpr(MK.umb[st.umb], s, 4.1, 0, zm, Math.min(2.8, st.w + 0.2)); mkFloor(st, s, z0, u); return; }
  // canvas: slanted top + hanging valance; striped (3 / 4 stripes) or a plain tarp; posts (wood or metal)
  const yf = 2.3, yb = 2.78, af = 3.45, ab = 4.95, pal = MK_AWN[st.awn], plain = st.kind === 'plain', col = plain ? MK_TARP[st.tarp] : pal[0];
  quad([P(X(af), yf, z0), P(X(ab), yb, z0), P(X(ab), yb, z1), P(X(af), yf, z1)], col);
  if (!plain) mkStripes((za, zb) => [P(X(af), yf, za), P(X(ab), yb, za), P(X(ab), yb, zb), P(X(af), yf, zb)], z0, z1, st.nst, pal[1]);
  else quad([P(X(af + 0.5), yf + 0.16, z0), P(X(af + 0.6), yf + 0.19, z0), P(X(af + 0.6), yf + 0.19, z1), P(X(af + 0.5), yf + 0.16, z1)], 'rgba(0,0,0,0.12)');   // a sagging fold
  const yv = plain ? 2.12 : 2.02;
  quad([P(X(af), yv, z0), P(X(af), yf, z0), P(X(af), yf, z1), P(X(af), yv, z1)], shade(col, 0.9));
  if (!plain) mkStripes((za, zb) => [P(X(af), yv, za), P(X(af), yf, za), P(X(af), yf, zb), P(X(af), yv, zb)], z0, z1, st.nst, shade(pal[1], 0.92));
  if (u > 20) for (const zp of [z0 + 0.06, z1 - 0.06]) quad([P(X(af - 0.03), 0, zp - 0.035), P(X(af - 0.03), yv + 0.03, zp - 0.035), P(X(af - 0.03), yv + 0.03, zp + 0.035), P(X(af - 0.03), 0, zp + 0.035)], st.metal ? MK_COL.metal : MK_COL.post);
  mkFloor(st, s, z0, u);
  if (u > 26 && st.shopper >= 0 && MK.fig[st.shopper]) mkSpr(MK.fig[st.shopper], s, st.sa, 0, Math.min(z0 + st.sz, z1 - 0.2), st.sw);
}

// ---------- backdrop: old-town houses behind the stalls: plaster, cornice, framed windows with shutters ----------
function mkWindow(X, af, y0, y1, za, zb, id, near) {
  const xf = X(af - 0.004), xg = X(af - 0.006);
  if (near) quad([P(xf, y0 - 0.1, za - 0.1), P(xf, y1 + 0.08, za - 0.1), P(xf, y1 + 0.08, zb + 0.1), P(xf, y0 - 0.1, zb + 0.1)], '#f1ece2');
  quad([P(xg, y0, za), P(xg, y1, za), P(xg, y1, zb), P(xg, y0, zb)], hsh(id) > 0.82 ? 'rgba(250,220,150,0.95)' : '#4f6274');
  if (near) {
    quad([P(xg, y0, (za + zb) / 2 - 0.03), P(xg, y1, (za + zb) / 2 - 0.03), P(xg, y1, (za + zb) / 2 + 0.03), P(xg, y0, (za + zb) / 2 + 0.03)], '#e8e2d6');
    if (hsh(id * 3) > 0.45) { const c = MK_SHUT[Math.floor(hsh(id * 5) * MK_SHUT.length)];
      quad([P(xf, y0, za - 0.42), P(xf, y1, za - 0.42), P(xf, y1, za - 0.1), P(xf, y0, za - 0.1)], c);
      quad([P(xf, y0, zb + 0.1), P(xf, y1, zb + 0.1), P(xf, y1, zb + 0.42), P(xf, y0, zb + 0.42)], c); }
  }
}
function mkBackdrop(i, side, z) {
  const id = i * 2 + (side > 0 ? 1 : 0) + 3000, ci = Math.floor(hsh(id * 7) * MK_BACK.length), h = 5.2 + hsh(id * 5) * 3.6, len = 6.02, z1 = z + len;
  const af = 5.3, ab = 8.2, X = a => side * a;
  quad([P(X(af), 0, z), P(X(af), h, z), P(X(af), h, z1), P(X(af), 0, z1)], MK_BACK[ci]);
  quad([P(X(af - 0.002), 0, z), P(X(af - 0.002), 0.4, z), P(X(af - 0.002), 0.4, z1), P(X(af - 0.002), 0, z1)], MK_BACK_DARK[ci]);         // plinth
  if (z < 95) {
    const near = z < 45, nf = h > 7.4 ? 2 : 1, nw = hsh(id * 9) > 0.5 ? 2 : 3;
    for (let f = 0; f < nf; f++) for (let w = 0; w < nw; w++) {
      const zc = z + len * (w + 0.5) / nw, y0 = 3.35 + f * 2.05;
      mkWindow(X, af, y0, y0 + 1.25, zc - 0.35, zc + 0.35, id * 7 + f * 3 + w, near);
    }
    if (near) quad([P(X(af - 0.003), h - 0.32, z), P(X(af - 0.003), h - 0.12, z), P(X(af - 0.003), h - 0.12, z1), P(X(af - 0.003), h - 0.32, z1)], MK_BACK_CORN[ci]);   // cornice
    if (near && hsh(id * 41) > 0.5) quad([P(X(af - 0.003), 0, z1 - 0.06), P(X(af - 0.003), h, z1 - 0.06), P(X(af - 0.003), h, z1), P(X(af - 0.003), 0, z1)], MK_BACK_DARK[ci]);  // party wall line
  }
  if (z + K_CAM > NEAR) quad([P(X(af), 0, z), P(X(ab), 0, z), P(X(ab), h, z), P(X(af), h, z)], MK_BACK_DARK[ci]);
  if (hsh(id * 23) > 0.4) { const xm = X((af + ab) / 2), rh = 1.3; quad([P(X(af), h, z), P(xm, h + rh, z), P(xm, h + rh, z1), P(X(af), h, z1)], MK_ROOF[id & 3]); quad([P(xm, h + rh, z), P(X(ab), h, z), P(X(ab), h, z1), P(xm, h + rh, z1)], shade(MK_ROOF[id & 3], 0.75));
    if (z + K_CAM > NEAR) quad([P(X(af), h, z), P(xm, h + rh, z), P(X(ab), h, z)], MK_BACK_DARK[ci]); }
  else quad([P(X(af), h, z), P(X(ab), h, z), P(X(ab), h, z1), P(X(af), h, z1)], MK_BACK_TOP[ci]);
}
function mkFarRow(i, side, z) {                                    // beyond the detailed range: flat house + one canvas band + counter band
  const id = i * 2 + (side > 0 ? 1 : 0) + 3000, ci = Math.floor(hsh(id * 7) * MK_BACK.length), h = 5.2 + hsh(id * 5) * 3.6, z1 = z + 6.02, X = a => side * a;
  hzPoly(ctx, [P(X(5.3), 0, z), P(X(5.3), h, z), P(X(5.3), h, z1), P(X(5.3), 0, z1)], MK_BACK[ci]);
  hzPoly(ctx, [P(X(5.3), h, z), P(X(8.2), h, z), P(X(8.2), h, z1), P(X(5.3), h, z1)], MK_BACK_TOP[ci]);
  const st = mkStall(i, 0, side);
  hzPoly(ctx, [P(X(3.35), 0, z), P(X(3.35), 0.95, z), P(X(3.35), 0.95, z1), P(X(3.35), 0, z1)], MK_COL.wood);
  hzPoly(ctx, [P(X(3.45), 2.3, z), P(X(4.95), 2.78, z), P(X(4.95), 2.78, z1), P(X(3.45), 2.3, z1)], st.kind === 'plain' ? MK_TARP[st.tarp] : MK_AWN[st.awn][0]);
}

// ---------- overhead: entrance gate, then sparse bunting / string lights across the road (depth-sorted with the rider, see render()) ----------
function mkOverhead(z0, z1) {
  const out = [];
  for (const iv of mkIntervals(z0 - 8, z1)) {
    const zs = iv[3];                                              // zs = z of the first row of the stretch
    if (zs >= z0 - 8 && zs <= z1 && envOfSeg(iv[2] - 1) !== 'market') out.push({ z: zs + 0.4, gate: true });   // gate only where the market begins
    for (let k = 1; zs + k * 21 < iv[1] + 1e-6; k++) { const z = zs + k * 21 + 0.4; if (z >= z0 - 8 && z <= z1) out.push({ z, gate: false, lights: k % 2 === 0 }); }
  }
  return out;
}
function drawMkOverhead(o) {
  const spr = o.gate ? MK.gate : (o.lights ? MK.lights : MK.bunting);
  if (!spr || o.z + K_CAM < NEAR + 0.6) return;
  const u = scaleX * persp(o.z), w = spr.w * u, h = spr.h * u, cx = sx(0, o.z), gy = projY(o.z, o.gate ? 0 : 3.65);
  ctx.drawImage(spr.cv, cx - w / 2, gy - h, w, h);
}
// ground: the road becomes worn setts (a warm tint + joint lines near the rider), the pavement gets a warm tint
function mkGround(zFar) {
  const E = ENVIRONMENTS.market;
  for (const iv of mkIntervals(-3, zFar)) {
    for (const s of [-1, 1]) quad([P(s * ROAD_HALF, 0.121, iv[0]), P(s * 7.5, 0.121, iv[0]), P(s * 7.5, 0.121, iv[1]), P(s * ROAD_HALF, 0.121, iv[1])], E.tint);
    quad([P(-ROAD_HALF, 0.002, iv[0]), P(ROAD_HALF, 0.002, iv[0]), P(ROAD_HALF, 0.002, iv[1]), P(-ROAD_HALF, 0.002, iv[1])], E.road);
    const za = Math.max(iv[0], -K_CAM + NEAR + 0.2), zb = Math.min(iv[1], 30), RS = 0.34, CW = 0.42;   // setts: rows RS deep, stones CW wide, staggered
    if (zb <= za) continue;
    ctx.beginPath();
    for (let n = Math.ceil(za / RS); n * RS < zb; n++) {
      const z = n * RS; ctx.moveTo(sx(-ROAD_HALF, z), projY(z, 0.003)); ctx.lineTo(sx(ROAD_HALF, z), projY(z, 0.003));
      if (z < 14) { const z2 = Math.min(z + RS, zb), off = (((n % 2) + 2) % 2) * CW / 2;
        for (let x = -ROAD_HALF + off; x < ROAD_HALF; x += CW) { ctx.moveTo(sx(x, z), projY(z, 0.003)); ctx.lineTo(sx(x, z2), projY(z2, 0.003)); } }
    }
    ctx.strokeStyle = E.joint; ctx.lineWidth = Math.max(1, scaleX * 0.012); ctx.stroke();
  }
}

// ---------- market sounds (synthesized, no samples): pumpkin rolling thuds, squash, banana-peel slide ----------
let mkNB = null;
function mkNoise() { if (!mkNB) { const n = actx.sampleRate * 0.6 | 0, b = actx.createBuffer(1, n, actx.sampleRate), d = b.getChannelData(0); for (let i = 0; i < n; i++) d[i] = Math.random() * 2 - 1; mkNB = b; } return mkNB; }
function mkSfxOk() { return save.sound && audioCtx(); }
function mkThud(t, f, vol, len) {                                 // a hollow pumpkin bump: falling sine + a dull low-passed knock
  const o = actx.createOscillator(), g = actx.createGain();
  o.type = 'sine'; o.frequency.setValueAtTime(f, t); o.frequency.exponentialRampToValueAtTime(f * 0.55, t + len);
  g.gain.setValueAtTime(0.0001, t); g.gain.linearRampToValueAtTime(vol, t + 0.008); g.gain.exponentialRampToValueAtTime(0.0001, t + len);
  o.connect(g); g.connect(actx.destination); o.start(t); o.stop(t + len + 0.02);
  mkNoiseBurst(t, len * 0.5, vol * 0.5, 'lowpass', 380, 0);
}
function mkNoiseBurst(t, len, vol, type, f, f2) {
  const s = actx.createBufferSource(), fl = actx.createBiquadFilter(), g = actx.createGain();
  s.buffer = mkNoise(); fl.type = type; fl.frequency.setValueAtTime(f, t); if (f2) fl.frequency.exponentialRampToValueAtTime(f2, t + len); fl.Q.value = type === 'bandpass' ? 2.5 : 0.7;
  g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(0.0001, t + len);
  s.connect(fl); fl.connect(g); g.connect(actx.destination); s.start(t); s.stop(t + len + 0.02);
}
// rolling pumpkin from behind (with the "!" warning): a low rumble with three bumps
sfx.pumpkinBack = () => { if (!mkSfxOk()) return; try { const t = actx.currentTime; mkNoiseBurst(t, 1.0, 0.12, 'lowpass', 160, 90); [0, 0.2, 0.38, 0.62].forEach((d, k) => mkThud(t + d, 110 - k * 8, 0.2, 0.16)); } catch (e) {} };
// oncoming pumpkin when the rider sits in its lane: two heavier bumps
sfx.pumpkinRoll = () => { if (!mkSfxOk()) return; try { const t = actx.currentTime; mkNoiseBurst(t, 0.6, 0.1, 'lowpass', 150, 80); mkThud(t, 95, 0.22, 0.18); mkThud(t + 0.24, 85, 0.2, 0.2); } catch (e) {} };
// a single soft bump while a pumpkin rolls near the rider (vol 0..1)
sfx.pumpkinBump = v => { if (!mkSfxOk()) return; try { mkThud(actx.currentTime, 90 + Math.random() * 25, 0.09 * v, 0.12); } catch (e) {} };
// crash into a pumpkin: a wet squashy splat
sfx.squash = () => { if (!mkSfxOk()) return; try { const t = actx.currentTime; mkNoiseBurst(t, 0.35, 0.3, 'bandpass', 1100, 220); mkThud(t, 130, 0.3, 0.3); mkNoiseBurst(t + 0.06, 0.25, 0.12, 'bandpass', 2400, 600); } catch (e) {} };
// banana peel: a short squish + a slide whistle up and down
sfx.peel = () => { if (!mkSfxOk()) return; try { const t = actx.currentTime; mkNoiseBurst(t, 0.09, 0.12, 'bandpass', 1600, 700);
  const o = actx.createOscillator(), g = actx.createGain(); o.type = 'sine'; o.frequency.setValueAtTime(420, t + 0.04); o.frequency.exponentialRampToValueAtTime(1500, t + 0.24); o.frequency.exponentialRampToValueAtTime(560, t + 0.5);
  g.gain.setValueAtTime(0.0001, t); g.gain.linearRampToValueAtTime(0.05, t + 0.06); g.gain.exponentialRampToValueAtTime(0.0001, t + 0.52); o.connect(g); g.connect(actx.destination); o.start(t); o.stop(t + 0.55); } catch (e) {} };

// ---------- broccoli: the market's debuff instead of alcohol (logic.js): the rider's head grows big for BROC_T s ----------
function mkBroccoliSprite() {                                      // a broccoli head on a pale stalk, no lettering
  return mkSprite(0.9, 1.05, 160, c => {
    c.fillStyle = 'rgba(20,30,10,0.0)';
    const st = c.createLinearGradient(-0.12, 0, 0.12, 0); st.addColorStop(0, '#9fbf6a'); st.addColorStop(0.5, '#d4e8a4'); st.addColorStop(1, '#86a85a');
    c.beginPath(); c.moveTo(-0.1, -0.02); c.lineTo(0.1, -0.02); c.lineTo(0.14, -0.42); c.lineTo(-0.14, -0.42); c.closePath(); c.fillStyle = st; c.fill(); c.lineWidth = 0.012; c.strokeStyle = 'rgba(50,80,20,0.6)'; c.stroke();
    for (const s of [-1, 1]) { c.beginPath(); c.moveTo(s * 0.04, -0.3); c.quadraticCurveTo(s * 0.14, -0.4, s * 0.22, -0.5); c.lineWidth = 0.05; c.strokeStyle = '#a9c878'; c.stroke(); }
    const fl = [[0, -0.78, 0.2], [-0.2, -0.66, 0.17], [0.2, -0.66, 0.17], [-0.11, -0.86, 0.15], [0.12, -0.87, 0.15], [-0.28, -0.52, 0.12], [0.28, -0.52, 0.12], [0, -0.58, 0.16]];
    for (const [x, y, r] of fl) {
      const g = c.createRadialGradient(x - r * 0.3, y - r * 0.35, r * 0.1, x, y, r * 1.05); g.addColorStop(0, '#7cc04e'); g.addColorStop(0.7, '#3f8a2c'); g.addColorStop(1, '#2a5e1c');
      c.beginPath(); c.arc(x, y, r, 0, 6.2832); c.fillStyle = g; c.fill();
    }
    for (let k = 0; k < 90; k++) { const a = hsh(k * 1.3) * 6.2832, rr = Math.sqrt(hsh(k * 2.7)) * 0.3, x = Math.cos(a) * rr, y = -0.72 + Math.sin(a) * rr * 0.72;
      c.beginPath(); c.arc(x, y, 0.016 + hsh(k) * 0.012, 0, 6.2832); c.fillStyle = hsh(k * 5.1) > 0.5 ? 'rgba(160,215,110,0.7)' : 'rgba(25,60,15,0.55)'; c.fill(); }
  });
}
function drawBroccoli(o) {
  if (!MK.broc) mkNeed();
  if (!MK.broc || o.z - 0.3 + K_CAM < NEAR + 0.2) return;
  softShadow(o.x, o.z + 0.05, 0.4, 0.15, 0.5);
  const spr = MK.broc, u = scaleX * persp(o.z), w = 0.72 * u, h = w * spr.cv.height / spr.cv.width, hop = 0.06 * (1 + Math.sin(time * 3 + (o.seed || 0)));
  ctx.drawImage(spr.cv, sx(o.x, o.z) - w / 2, projY(o.z, hop) - h, w, h);
}
// big hair: only the curly top grows (ears, the faded sides and the neck stay as they are). The afro is baked in BROC_NST growth stages
// at ~1.25 px per rider-sprite px (crisp when enlarged), in the rider's own hair colours (sampled from rider2-rider-body.png), and drawn
// with its bottom on the hairline (sprite px BROC_HAIR.px / py); between two stages the nearest one is scaled a little.
const BROC_HAIR = { px: 60, py: 31 };                               // hairline centre on the rider sprite (the curly top ends here)
const BROC_NST = 6, BROC_Q = 1.25;
const BROC_HAIR_COL = { base: '#1f1511', dark: ['#100603', '#170f0c', '#1d1310'], mid: ['#2a1c17', '#33221c', '#3a2a23'], hi: ['#4a352c', '#5a4236', '#40302a'] };
const brocHairCv = [];
function brocHairSize(g) { return { rx: 22 + 170 * g, H: 30 + 300 * g }; }   // half-width / height in sprite px; g = 1: full effect
function brocHairStage(k) {
  const g = (k + 1) / BROC_NST, { rx, H } = brocHairSize(g), Q = BROC_Q, R = 2.4 + 3.6 * g, pad = R * 2.5, hb = 19;   // hb: half-width of the real hairline
  const cw = Math.ceil((2 * rx + 2 * pad) * Q), ch = Math.ceil((H + pad + 4) * Q);
  const cv = makeCanvas(cw, ch), c = cv.getContext('2d');
  c.setTransform(Q, 0, 0, Q, cw / 2, ch - 4 * Q);                  // origin = hairline centre, sprite px units, y up = negative
  c.lineCap = 'round';
  const C = BROC_HAIR_COL;
  let n = 0; const rnd = () => hsh(k * 977 + (n++) * 1.618);
  const pick = a => a[Math.floor(rnd() * a.length)];
  // silhouette: sits on the hairline with the hairline's width, swells out to rx within the lower ~22 % of the height, round on top; lumpy outline
  const wAt = t => t < 0.22 ? hb + (rx - hb) * Math.pow(Math.sin(t / 0.22 * Math.PI / 2), 0.7) : (t < 0.5 ? rx : rx * Math.sqrt(Math.max(0, 1 - Math.pow((t - 0.5) / 0.5, 2))));
  const lump = (t, s) => 1 + 0.05 * Math.sin(t * 23 + s * 1.3 + k) + 0.035 * Math.sin(t * 41 + s * 2.1);
  const pts = [];
  for (let i = 0; i <= 60; i++) { const t = i / 60; pts.push([wAt(t) * lump(t, 1) + (t > 0.97 ? 0 : 0), -t * H]); }
  for (let i = 60; i >= 0; i--) { const t = i / 60; pts.push([-wAt(t) * lump(t, -1), -t * H]); }
  const shape = () => { c.beginPath(); pts.forEach((p, i) => i ? c.lineTo(p[0], p[1]) : c.moveTo(p[0], p[1])); c.closePath(); };
  const curl = (x, y, r) => {
    const a0 = rnd() * 6.2832, dk = rnd();
    c.beginPath(); c.arc(x, y, r, a0, a0 + 4.2 + rnd()); c.lineWidth = r * 0.62; c.strokeStyle = dk < 0.5 ? pick(C.dark) : pick(C.mid); c.stroke();
    if (rnd() < 0.7) { c.beginPath(); c.arc(x - r * 0.15, y - r * 0.25, r * 0.7, 3.6, 4.9); c.lineWidth = r * 0.26; c.strokeStyle = pick(C.hi); c.stroke(); }
  };
  shape(); c.fillStyle = C.base; c.fill();
  // puffy outline: clumps of coils along the edge (not along the bottom, which sits on the head)
  for (let i = 2; i < pts.length - 2; i++) { const p = pts[i]; if (-p[1] < H * 0.06) continue;
    for (let q = 0; q < 2; q++) { const x = p[0] + (rnd() - 0.5) * R, y = p[1] + (rnd() - 0.5) * R; c.beginPath(); c.arc(x, y, R * 0.9, 0, 6.2832); c.fillStyle = C.base; c.fill(); curl(x, y, R * (0.7 + 0.4 * rnd())); } }
  c.save(); shape(); c.clip();
  const N = Math.ceil(0.8 * 2 * rx * H / (R * R) * 1.1);
  for (let i = 0; i < N; i++) { let t = rnd(); if (rnd() > wAt(t) / rx) t = rnd(); const x = (rnd() * 2 - 1) * wAt(t); curl(x, -t * H, R * (0.6 + 0.5 * rnd())); }
  const g2 = c.createRadialGradient(-rx * 0.35, -H * 0.72, R, 0, -H * 0.5, Math.max(rx, H) * 0.9);
  g2.addColorStop(0, 'rgba(255,220,190,0.12)'); g2.addColorStop(0.55, 'rgba(0,0,0,0)'); g2.addColorStop(1, 'rgba(0,0,0,0.38)');
  c.fillStyle = g2; c.fillRect(-rx - pad, -H - pad, 2 * rx + 2 * pad, H + 2 * pad);
  c.restore();
  return cv;
}
function brocHairJobs() { const J = []; for (let k = 0; k < BROC_NST; k++) J.push(() => { if (!brocHairCv[k]) brocHairCv[k] = brocHairStage(k); }); return J; }
// called from drawPlayer() inside the rider's transform: top = screen y of sprite row 0 (incl. the bob), left = x of sprite column 0, rs = sprite px -> screen px
function drawBrocHead(left, top, rs) {
  if (!(brocK > 0)) return;
  const g = brocK * brocK * (3 - 2 * brocK), k = Math.max(0, Math.min(BROC_NST - 1, Math.round(g * BROC_NST) - 1));
  if (!brocHairCv[k]) brocHairCv[k] = brocHairStage(k);
  const cv = brocHairCv[k], sc = brocHairSize(g).H / brocHairSize((k + 1) / BROC_NST).H * rs / BROC_Q;
  const ax = left + BROC_HAIR.px * rs, ay = top + BROC_HAIR.py * rs;
  ctx.drawImage(cv, ax - cv.width / 2 * sc, ay - (cv.height - 4 * BROC_Q) * sc, cv.width * sc, cv.height * sc);
}
sfx.crunch = () => { if (!mkSfxOk()) return; try { const t = actx.currentTime;   // a crunchy bite: a dull bite thump + 4 crackly high noise bursts
  mkNoiseBurst(t, 0.07, 0.22, 'lowpass', 600, 0);
  [0.0, 0.05, 0.11, 0.18].forEach((d, k) => mkNoiseBurst(t + d + Math.random() * 0.015, 0.045, 0.18 - k * 0.03, 'bandpass', 2600 + Math.random() * 1600, 1400));
} catch (e) {} };

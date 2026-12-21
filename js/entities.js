'use strict';

// Draw a 3D box: front face, top face, side face (facing center)
function drawBox(cx, z, w, d, h, y0, cols) {
  const zf = z - d / 2, zb = z + d / 2;
  const x0 = cx - w / 2, x1 = cx + w / 2;
  const y1 = y0 + h;
  // side face (the one toward the camera center)
  if (cx > 0.05) {
    quad([P(x0, y0, zf), P(x0, y1, zf), P(x0, y1, zb), P(x0, y0, zb)], cols.side);
  } else if (cx < -0.05) {
    quad([P(x1, y0, zf), P(x1, y1, zf), P(x1, y1, zb), P(x1, y0, zb)], cols.side);
  }
  // top
  quad([P(x0, y1, zf), P(x1, y1, zf), P(x1, y1, zb), P(x0, y1, zb)], cols.top);
  // front
  quad([P(x0, y0, zf), P(x1, y0, zf), P(x1, y1, zf), P(x0, y1, zf)], cols.front);
}

function drawObstacle(o) {
  const t = TYPES[o.type];
  if (o.type === 'drunk') {
    drawDrunk(o);
  } else if (o.type === 'pothole') {
    drawPothole(o);
  } else if (o.type === 'oil') {
    drawOil(o);
  } else if (o.type === 'woman') {
    drawWomanSprite(o);
  } else if (o.type === 'womanDog') {
    drawWomanDog(o);
  } else if (o.type === 'bottle' && o.broc) {
    drawBroccoli(o);                       // farmers' market (market.js)
  } else if (o.type === 'bottle') {
    const v = (o.variant || 0) % 4;
    softShadow(o.x, o.z + 0.05, 0.42, 0.16, 0.5);
    drawSpriteAt(SPRITES[BOTTLE_SPRITES[v]], o.x, o.z, BOTTLE_ASPECT_H[v]);
  } else if (o.type === 'pumpkin') {
    drawPumpkin(o);                        // farmers' market (market.js)
  } else if (o.type === 'ambulance' || o.type === 'suv') {
    drawCar(o);
  } else if (o.veh) {                      // crossing vehicle at an intersection (intersection.js)
    xsDrawVehicle(o);
  } else if (o.type === 'bin') {
    softShadow(o.x, o.z + 0.1, 0.62, 0.22, 0.5);
    drawSpriteAt(SPRITES.bin, o.x, o.z, 1.35);
  }
}

// ---------- ground patches: pothole and oil stain ----------
// an irregular blob on the road, seeded per obstacle so it keeps its shape
function blobPts(o, rx, rz, y, irr) {
  const pts = [], s = o.seed || 0;
  for (let i = 0; i < 18; i++) {
    const a = i / 18 * Math.PI * 2;
    const k = 1 + irr * (0.6 * Math.sin(3 * a + s) + 0.4 * Math.sin(5 * a + s * 1.7));
    pts.push(P(o.x + Math.cos(a) * rx * k, y, o.z + Math.sin(a) * rz * k));
  }
  return pts;
}
function fillWorld(pts, fill) { ctx.beginPath(); if (pathWorld(ctx, pts)) { ctx.fillStyle = fill; ctx.fill(); return true; } return false; }
function drawPothole(o) {
  if (o.z - 0.5 + K_CAM < NEAR) return;
  const sd = o.seed || 0;
  // 1. Bright crumbled asphalt lip (high contrast against dark road even at 25-35 m)
  fillWorld(blobPts(o, 0.54, 0.45, 0.004, 0.13), '#d4ccbc');
  // 2. Stepped broken concrete/asphalt inner rim
  fillWorld(blobPts(o, 0.47, 0.39, 0.005, 0.14), '#8a7f70');
  // 3. Deep shadowed cut wall (vertical drop into the hole)
  fillWorld(blobPts(o, 0.42, 0.34, 0.006, 0.14), '#2b221a');
  // 4. Warm ochre-terracotta exposed roadbed / gravel bottom (shifted slightly back so the near lip casts a deep 3D shadow)
  fillWorld(blobPts({ x: o.x, z: o.z + 0.045, seed: sd + 1.3 }, 0.35, 0.25, 0.007, 0.15), '#b8763c');
  fillWorld(blobPts({ x: o.x + 0.02, z: o.z + 0.075, seed: sd + 2.7 }, 0.25, 0.16, 0.008, 0.18), '#dca362');
  // 5. Cracks radiating out of the broken rim + scattered light asphalt/gravel chunks
  const lw = Math.max(1, 0.018 * scaleX * persp(o.z));
  ctx.strokeStyle = 'rgba(25,22,20,0.72)'; ctx.lineWidth = lw;
  ctx.beginPath();
  for (let k = 0; k < 5; k++) {
    const ang = sd + k * 1.26;
    const x1 = o.x + Math.cos(ang) * 0.48, z1 = o.z + Math.sin(ang) * 0.39;
    const x2 = o.x + Math.cos(ang + 0.18) * 0.74, z2 = o.z + Math.sin(ang + 0.18) * 0.56;
    if (Math.min(z1, z2) + K_CAM < NEAR) continue;
    ctx.moveTo(sx(x1, z1), projY(z1, 0.005));
    ctx.lineTo(sx(x2, z2), projY(z2, 0.005));
  }
  ctx.stroke();
  // small pebbles inside the pit and light broken chips around the edge
  const ps = Math.max(1.5, 0.042 * scaleX * persp(o.z));
  ctx.fillStyle = '#ebe4d4';
  for (let k = 0; k < 5; k++) {
    const ang = sd * 1.3 + k * 1.28 + 0.4;
    const px = o.x + Math.cos(ang) * 0.58, pz = o.z + Math.sin(ang) * 0.48;
    if (pz + K_CAM < NEAR) continue;
    ctx.fillRect(sx(px, pz) - ps * 0.6, projY(pz, 0.006) - ps * 0.4, ps * 1.2, ps * 0.8);
  }
  ctx.fillStyle = '#6b4222';
  for (let k = 0; k < 4; k++) {
    const ang = sd + k * 1.55 + 0.2;
    const px = o.x + Math.cos(ang) * 0.18, pz = o.z + 0.05 + Math.sin(ang) * 0.11;
    if (pz + K_CAM < NEAR) continue;
    ctx.fillRect(sx(px, pz) - ps * 0.5, projY(pz, 0.008) - ps * 0.35, ps, ps * 0.7);
  }
}
function drawOil(o) {
  if (o.banana) { drawBanana(o); return; }   // farmers' market: a banana peel instead (market.js)
  if (o.z - 0.7 + K_CAM < NEAR) return;
  const pts = blobPts(o, 0.52, 0.68, 0.004, 0.16);
  fillWorld(pts, 'rgba(12,12,16,0.82)');
  ctx.save(); ctx.beginPath();
  if (pathWorld(ctx, pts)) {
    ctx.clip();
    // rainbow sheen + a sky highlight
    const xl = sx(o.x - 0.6, o.z), xr = sx(o.x + 0.6, o.z), yt = projY(o.z + 0.7, 0), yb = projY(o.z - 0.7, 0);
    const g = ctx.createLinearGradient(xl, yt, xr, yb);
    g.addColorStop(0, 'rgba(80,60,200,0.0)'); g.addColorStop(0.35, 'rgba(70,170,255,0.11)'); g.addColorStop(0.5, 'rgba(90,230,140,0.09)');
    g.addColorStop(0.62, 'rgba(255,220,80,0.08)'); g.addColorStop(0.75, 'rgba(255,80,170,0.1)'); g.addColorStop(1, 'rgba(80,60,200,0.0)');
    ctx.fillStyle = g; ctx.fillRect(xl, yt, xr - xl, yb - yt);
    fillWorld(blobPts({ x: o.x - 0.12, z: o.z + 0.15, seed: (o.seed || 0) + 5 }, 0.16, 0.24, 0.005, 0.2), 'rgba(220,235,255,0.18)');
  }
  ctx.restore();
}

// ---------- a drunk lying across the lane, sleeping it off with a big brown PET bottle of beer (generic, no label text) ----------
// Drawn in 2D at the obstacle's depth (1 unit = 1 world unit): limbs are thick round strokes with a dark outline, the body
// and the head have soft gradients; the belly rises and falls as he snores, Zzz float up.
// Baked sprites (bake.js): the figure is drawn by drunkFigure() into offscreen canvases once and then drawn with drawImage. The body is baked in 16
// animation frames (breathing, bottle sway and snoring mouth share one 5.7 s cycle), the "Zzz" in 12 frames (2 s cycle), mirrored or not, at
// scale buckets of 32 .. 256 device px per world unit (the last bucket is stretched a little when he passes under the camera). Each part
// has its own tight box (the body lies low, the Zzz is a small column above his head), so all frames fit in ~14 MB and are pre-baked in the menu
// (bakeWarm in bake.js) instead of mid-game. drawDrunkLive() is the original per-frame drawing (kept for comparison / fallback).
let drunkSpritesOn = true;
const DRUNK_BOXES = {                                                // measured extents of each part (+ a margin), world units around the origin
  1: { x0: -0.9, y0: -0.56, w: 1.8, h: 0.64 },                       // body: x -0.83 .. 0.82, y -0.50 .. 0.03
  2: { x0: 0.42, y0: -0.9, w: 0.38, h: 0.66 },                       // Zzz: x 0.47 .. 0.75, y -0.85 .. -0.29 (mirrored when flipped)
};
const DRUNK_FRAMES = { 1: 16, 2: 12 }, DRUNK_B = [32, 64, 128, 256];
function drunkBox(parts, flip) {
  const b = DRUNK_BOXES[parts];
  return flip && parts === 2 ? { x0: -b.x0 - b.w, y0: b.y0, w: b.w, h: b.h } : b;
}
function drunkBake(parts, flip, B, kb) {
  const key = 'drunk' + parts + (flip ? 'f' : 'n') + '|' + B + '|' + kb;
  let spr = bakeGet(key);
  if (!spr) {
    const tf = parts === 1 ? kb / 16 * 2 * Math.PI / 1.1 : kb / 6;     // the animation time of this frame
    const bx = drunkBox(parts, flip);
    spr = bakeCanvas(key, bx.w, bx.h, B, bx.x0, bx.y0, () => drunkFigure(tf, flip, parts));
  }
  return spr;
}
function drunkFrame(t, flip, parts, B) {
  const kb = parts === 1 ? Math.round(((t * 1.1) % (2 * Math.PI) + 2 * Math.PI) % (2 * Math.PI) / (2 * Math.PI) * 16) % 16
                         : Math.round((((t * 0.5) % 1) + 1) % 1 * 12) % 12;
  return drunkBake(parts, flip, B, kb);
}
function drawDrunk(o) {
  if (!drunkSpritesOn) return drawDrunkLive(o);
  if (o.z - 0.3 + K_CAM < NEAR) return;
  const u = scaleX * persp(o.z), cx = sx(o.x, o.z), gy = projY(o.z, 0);
  const t = time + (o.seed || 0), flip = !!o.flip;
  let B = 32; while (B < u * DPR && B < 256) B *= 2;
  const body = drunkFrame(t, flip, 1, B), zzz = drunkFrame(t, flip, 2, B);
  if (!body || !zzz) return drawDrunkLive(o);
  softShadow(o.x, o.z, 0.75, 0.24, 0.5);
  for (const s of [body, zzz]) ctx.drawImage(s.cv, cx + s.ox * u, gy + s.oy * u, s.w * u, s.h * u);
}
function drawDrunkLive(o) {
  if (o.z - 0.3 + K_CAM < NEAR) return;
  const u = scaleX * persp(o.z), cx = sx(o.x, o.z), gy = projY(o.z, 0);
  softShadow(o.x, o.z, 0.75, 0.24, 0.5);
  ctx.save();
  ctx.translate(cx, gy); ctx.scale(u, u);
  drunkFigure(time + (o.seed || 0), !!o.flip, 3);
  ctx.restore();
}
// the figure in world units around its origin (the point on the ground under the middle); parts: 1 = body, 2 = Zzz
function drunkFigure(t, flip, parts) {
  const br = Math.sin(t * 2.2) * 0.012;     // breathing
  if (flip) ctx.scale(-1, 1);
  ctx.lineJoin = 'round'; ctx.lineCap = 'round';
  if (parts & 1) {
  const OUT = '#2a1f2e';
  const limb = (pts, w, fill) => {
    ctx.beginPath(); ctx.moveTo(pts[0][0], pts[0][1]); for (let i = 1; i < pts.length; i++) ctx.lineTo(pts[i][0], pts[i][1]);
    ctx.strokeStyle = OUT; ctx.lineWidth = w + 0.035; ctx.stroke(); ctx.strokeStyle = fill; ctx.lineWidth = w; ctx.stroke();
  };
  const ell = (x, y, rx, ry, rot, fill, line) => { ctx.beginPath(); ctx.ellipse(x, y, rx, ry, rot, 0, Math.PI * 2); ctx.fillStyle = fill; ctx.fill();
    if (line !== false) { ctx.lineWidth = 0.022; ctx.strokeStyle = OUT; ctx.stroke(); } };
  const vg = (y0, y1, c0, c1) => { const g = ctx.createLinearGradient(0, y0, 0, y1); g.addColorStop(0, c0); g.addColorStop(1, c1); return g; };
  // spilled beer
  ell(0.2, -0.005, 0.3, 0.045, 0, 'rgba(214,150,40,0.45)', false);
  ell(0.16, -0.01, 0.12, 0.018, 0, 'rgba(255,230,150,0.35)', false);
  // far leg: knee up (jeans, a bit darker)
  limb([[-0.06, -0.13], [-0.27, -0.36], [-0.5, -0.12]], 0.13, '#34507a');
  ell(-0.56, -0.1, 0.09, 0.05, -0.2, '#e6e6e6'); ell(-0.56, -0.07, 0.09, 0.02, -0.2, '#6b6b6b');   // sneaker
  // near leg straight
  limb([[-0.04, -0.09], [-0.3, -0.08], [-0.58, -0.07]], 0.14, '#46699c');
  ctx.strokeStyle = 'rgba(255,255,255,0.18)'; ctx.lineWidth = 0.025; ctx.beginPath(); ctx.moveTo(-0.08, -0.12); ctx.lineTo(-0.5, -0.11); ctx.stroke();
  ell(-0.66, -0.07, 0.1, 0.055, 0.1, '#ececec'); ctx.fillStyle = '#666'; ctx.fillRect(-0.76, -0.035, 0.2, 0.02);
  // body: open tracksuit jacket over a stained vest, belly up
  ctx.beginPath(); ctx.moveTo(-0.1, -0.02); ctx.quadraticCurveTo(-0.14, -0.2, 0.02, -0.25 - br); ctx.quadraticCurveTo(0.2, -0.3 - br, 0.34, -0.22);
  ctx.quadraticCurveTo(0.38, -0.08, 0.3, -0.02); ctx.closePath();
  ctx.fillStyle = vg(-0.3, 0, '#3f7fc0', '#244f82'); ctx.fill(); ctx.lineWidth = 0.022; ctx.strokeStyle = OUT; ctx.stroke();
  ctx.beginPath(); ctx.ellipse(0.1, -0.2 - br, 0.15, 0.1 + br, 0, Math.PI, 0); ctx.fillStyle = vg(-0.32, -0.12, '#f5f1e6', '#d8d2c2'); ctx.fill(); // vest
  ctx.lineWidth = 0.018; ctx.strokeStyle = OUT; ctx.stroke();
  ell(0.14, -0.24 - br, 0.04, 0.022, 0.4, 'rgba(170,120,50,0.45)', false);                                          // beer stain
  ctx.strokeStyle = '#ffffff'; ctx.lineWidth = 0.014;                                                               // white piping
  ctx.beginPath(); ctx.moveTo(-0.08, -0.06); ctx.quadraticCurveTo(0.1, -0.05, 0.32, -0.05); ctx.stroke();
  // belt
  ctx.fillStyle = '#3b2a1e'; ctx.fillRect(-0.12, -0.15, 0.05, 0.13);
  // far arm flung up beside the head
  limb([[0.3, -0.2], [0.36, -0.38], [0.5, -0.44]], 0.085, '#3577b8');
  ell(0.54, -0.45, 0.045, 0.04, 0, '#e3b08a');
  // the bottle lying on his belly, tilted, beer sloshing inside
  ctx.save(); ctx.translate(0.06, -0.33 - br); ctx.rotate(-0.25 + Math.sin(t * 1.1) * 0.04);
  ctx.beginPath(); ctx.moveTo(-0.17, -0.055); ctx.lineTo(0.1, -0.055); ctx.quadraticCurveTo(0.15, -0.05, 0.17, -0.022); ctx.lineTo(0.22, -0.022);
  ctx.lineTo(0.22, 0.022); ctx.lineTo(0.17, 0.022); ctx.quadraticCurveTo(0.15, 0.05, 0.1, 0.055); ctx.lineTo(-0.17, 0.055); ctx.closePath();
  ctx.fillStyle = vg(-0.055, 0.055, '#a05a1c', '#5e2f0a'); ctx.fill(); ctx.lineWidth = 0.018; ctx.strokeStyle = '#2a1405'; ctx.stroke();
  ctx.fillStyle = 'rgba(255,190,80,0.35)'; ctx.fillRect(-0.16, 0.0, 0.24, 0.05);                    // beer level
  ctx.fillStyle = '#e8c66a'; ctx.fillRect(-0.1, -0.055, 0.1, 0.11);                                   // plain label
  ctx.fillStyle = '#b8352a'; ctx.fillRect(-0.1, -0.012, 0.1, 0.024);
  ctx.fillStyle = 'rgba(255,255,255,0.4)'; ctx.fillRect(-0.15, -0.042, 0.24, 0.012);                  // highlight
  ctx.fillStyle = '#d23b2a'; ctx.fillRect(0.22, -0.028, 0.035, 0.056);                                // cap
  ctx.restore();
  // near arm hugging the bottle
  limb([[0.28, -0.12], [0.18, -0.2 - br], [0.02, -0.3 - br]], 0.09, '#3f86c8');
  ell(0.0, -0.31 - br, 0.045, 0.04, 0, '#e3b08a');
  // head: round, balding, stubble, red nose, open snoring mouth
  ctx.beginPath(); ctx.arc(0.45, -0.15, 0.115, 0, Math.PI * 2);
  const hg = ctx.createRadialGradient(0.42, -0.19, 0.02, 0.45, -0.15, 0.12); hg.addColorStop(0, '#f2c6a2'); hg.addColorStop(1, '#d79a72');
  ctx.fillStyle = hg; ctx.fill(); ctx.lineWidth = 0.022; ctx.strokeStyle = OUT; ctx.stroke();
  ctx.save(); ctx.beginPath(); ctx.arc(0.45, -0.15, 0.115, 0, Math.PI * 2); ctx.clip();
  ctx.fillStyle = 'rgba(80,66,60,0.45)'; ctx.beginPath(); ctx.ellipse(0.47, -0.07, 0.11, 0.06, 0, 0, Math.PI * 2); ctx.fill();   // stubble
  ctx.fillStyle = '#5b4a40'; ctx.beginPath(); ctx.ellipse(0.36, -0.2, 0.05, 0.08, 0.3, 0, Math.PI * 2); ctx.fill();             // hair at the back
  ctx.restore();
  ell(0.41, -0.15, 0.03, 0.035, 0, '#d48f68');                                                                                   // ear
  ell(0.56, -0.16, 0.035, 0.03, 0, '#e0584a');                                                                                   // red nose
  ctx.fillStyle = '#5a1f1f'; ctx.beginPath(); ctx.ellipse(0.53, -0.09, 0.025, 0.012 + 0.008 * (0.5 + 0.5 * Math.sin(t * 2.2)), 0, 0, Math.PI * 2); ctx.fill();
  ctx.strokeStyle = OUT; ctx.lineWidth = 0.014;
  ctx.beginPath(); ctx.arc(0.5, -0.2, 0.022, 0.2, Math.PI - 0.2); ctx.stroke();                                                  // closed eye
  ctx.beginPath(); ctx.moveTo(0.47, -0.245); ctx.lineTo(0.53, -0.235); ctx.stroke();                                              // brow
  // flat cap fallen next to him
  ell(0.7, -0.035, 0.1, 0.035, 0.1, '#5a5f52'); ell(0.77, -0.025, 0.05, 0.018, 0.1, '#43473d');
  }
  // Zzz
  if (parts & 2) {
  if (flip) ctx.scale(-1, 1);
  const zx = flip ? -0.5 : 0.5;
  ctx.textAlign = 'center'; ctx.textBaseline = 'middle'; ctx.lineWidth = 0.025; ctx.strokeStyle = 'rgba(27,18,51,0.7)'; ctx.fillStyle = '#ffffff';
  for (let k = 0; k < 3; k++) {
    const p = (t * 0.5 + k / 3) % 1;
    ctx.globalAlpha = Math.sin(p * Math.PI);
    ctx.font = '800 ' + (0.1 + 0.08 * p).toFixed(3) + 'px ' + FONT;
    const X = zx + (flip ? -1 : 1) * p * 0.2, Y = -0.32 - p * 0.45;
    ctx.strokeText('Z', X, Y); ctx.fillText('Z', X, Y);
  }
  ctx.globalAlpha = 1;
  }
}

// ---------- woman walking a small dog on a lead ----------
const DOG_COLS = [['#8a5a2b', '#6b431e'], ['#2b2523', '#151211'], ['#d9c4a0', '#b39a72']];
function drawWomanDog(o) {
  const ox = o.x;
  o.x = ox - 0.22; drawWomanSprite(o); o.x = ox;
  if (o.z + K_CAM < NEAR + 0.3) return;
  const u = scaleX * persp(o.z), dx = sx(ox + 0.32, o.z), gy = projY(o.z, 0);
  const [c1, c2] = DOG_COLS[o.dog || 0], t = time + (o.phWave || 0);
  softShadow(ox + 0.32, o.z, 0.26, 0.1, 0.4);
  // lead from her hand to the collar
  const hx = sx(ox - 0.05, o.z), hy = projY(o.z, 0.85);
  const kx = dx - 0.1 * u, ky = gy - 0.33 * u;
  ctx.strokeStyle = '#c0392b'; ctx.lineWidth = Math.max(1, 0.018 * u);
  ctx.beginPath(); ctx.moveTo(hx, hy); ctx.quadraticCurveTo((hx + kx) / 2, Math.max(hy, ky) + 0.12 * u, kx, ky); ctx.stroke();
  ctx.save(); ctx.translate(dx, gy); ctx.scale(u, u);
  ctx.lineJoin = 'round'; ctx.lineCap = 'round';
  const step = Math.sin(t * 9) * 0.03;
  ctx.fillStyle = c2;                                            // legs
  for (const [lx, ph] of [[-0.14, 1], [-0.08, -1], [0.08, -1], [0.14, 1]]) ctx.fillRect(lx - 0.02 + ph * step, -0.17, 0.04, 0.17);
  ctx.strokeStyle = c1; ctx.lineWidth = 0.035;                   // wagging tail
  ctx.beginPath(); ctx.moveTo(0.17, -0.24); ctx.quadraticCurveTo(0.26, -0.3, 0.25 + Math.sin(t * 14) * 0.06, -0.4); ctx.stroke();
  ctx.fillStyle = c1; ctx.beginPath(); ctx.ellipse(0, -0.23, 0.2, 0.09, 0, 0, Math.PI * 2); ctx.fill();   // body
  ctx.beginPath(); ctx.arc(-0.2, -0.33, 0.085, 0, Math.PI * 2); ctx.fill();                                // head
  ctx.beginPath(); ctx.ellipse(-0.28, -0.31, 0.06, 0.04, 0.2, 0, Math.PI * 2); ctx.fill();                  // snout
  ctx.fillStyle = c2; ctx.beginPath(); ctx.ellipse(-0.16, -0.36, 0.035, 0.07, 0.4, 0, Math.PI * 2); ctx.fill(); // ear
  ctx.fillStyle = '#111'; ctx.beginPath(); ctx.arc(-0.33, -0.32, 0.018, 0, Math.PI * 2); ctx.fill();          // nose
  ctx.beginPath(); ctx.arc(-0.22, -0.35, 0.013, 0, Math.PI * 2); ctx.fill();                                 // eye
  ctx.fillStyle = '#c0392b'; ctx.fillRect(-0.14, -0.33, 0.03, 0.1);                                          // collar
  ctx.restore();
  // now and then a bark
  if (o.z < 30 && (t % 2.2) < 0.55) text('Haf!', dx - 0.35 * u, gy - 0.62 * u, Math.round(Math.max(9, 0.2 * u)), '#fff'); // whole px: every new font size re-rasterizes the glyphs
}

function heartPath(cx, cy, size) {
  // size = half width
  const s = size;
  ctx.beginPath();
  ctx.moveTo(cx, cy + s * 0.95);
  ctx.bezierCurveTo(cx - s * 1.25, cy + s * 0.15, cx - s * 0.95, cy - s * 0.85, cx - s * 0.45, cy - s * 0.85);
  ctx.bezierCurveTo(cx - s * 0.15, cy - s * 0.85, cx, cy - s * 0.6, cx, cy - s * 0.4);
  ctx.bezierCurveTo(cx, cy - s * 0.6, cx + s * 0.15, cy - s * 0.85, cx + s * 0.45, cy - s * 0.85);
  ctx.bezierCurveTo(cx + s * 0.95, cy - s * 0.85, cx + s * 1.25, cy + s * 0.15, cx, cy + s * 0.95);
  ctx.closePath();
}
function igGradient(x0, y0, x1, y1) {
  const g = ctx.createLinearGradient(x0, y0, x1, y1);
  g.addColorStop(0, '#feda75'); g.addColorStop(0.25, '#fa7e1e'); g.addColorStop(0.5, '#d62976');
  g.addColorStop(0.75, '#962fbf'); g.addColorStop(1, '#4f5bd5');
  return g;
}

// pre-baked glows of likes / energies (bake.js warms them in the menu): one drawImage instead of a radial gradient per pick-up per frame
let likeGlowCv = null, energyGlowCv = null;
function glowSprite(r0, stops) {
  const S = 128, cv = document.createElement('canvas'); cv.width = cv.height = S;
  const c = cv.getContext('2d'), g = c.createRadialGradient(S / 2, S / 2, S / 2 * r0, S / 2, S / 2, S / 2);
  for (const [t, col] of stops) g.addColorStop(t, col);
  c.fillStyle = g; c.beginPath(); c.arc(S / 2, S / 2, S / 2, 0, Math.PI * 2); c.fill();
  return cv;
}
function likeGlowSprite() { return likeGlowCv || (likeGlowCv = glowSprite(0.6 / 1.9, [[0, 'rgba(255,90,170,0.35)'], [1, 'rgba(255,90,170,0)']])); }
function energyGlowSprite() { return energyGlowCv || (energyGlowCv = glowSprite(0.3 / 1.8, [[0, 'rgba(120,255,90,0.55)'], [0.5, 'rgba(120,255,90,0.22)'], [1, 'rgba(120,255,90,0)']])); }

// Like: white heart on a pink/purple gradient rounded badge (Instagram-like look, not the logo)
function drawLike(c) {
  const p = persp(c.z);
  const ly = c.fly ? c.fy : 0.8 + Math.sin(c.t) * 0.06;
  const x = sx(c.x, c.z), y = projY(c.z, ly);
  const r = 0.32 * scaleX * p;
  if (!c.fly) softShadow(c.x, c.z, 0.3, 0.12, 0.35);
  else softShadow(c.x, c.z, 0.24, 0.09, 0.18);
  ctx.save();
  // Virál magnet flight trail: sleek tapered pink-gold comet tail (narrows & fades smoothly to tip; zero per-frame gradients)
  if (c.fly && c.tr && c.trN > 0) {
    const n = c.trN, tr = c.tr;
    ctx.lineCap = 'round';
    let px = x, py = y;
    for (let i = 0; i < n; i++) {
      const tz = tr[i * 3 + 2];
      const tx = sx(tr[i * 3], tz), ty = projY(tz, tr[i * 3 + 1]);
      const k = (n - i) / n;   // 1 near the like -> 1/n at the tail tip
      const k2 = k * k;
      ctx.globalAlpha = 0.36 * k2;
      ctx.strokeStyle = '#ff4db8';
      ctx.lineWidth = Math.max(1.2, r * 1.05 * k);
      ctx.beginPath(); ctx.moveTo(px, py); ctx.lineTo(tx, ty); ctx.stroke();
      ctx.globalAlpha = 0.62 * k2;
      ctx.strokeStyle = '#ffe999';
      ctx.lineWidth = Math.max(0.8, r * 0.38 * k);
      ctx.beginPath(); ctx.moveTo(px, py); ctx.lineTo(tx, ty); ctx.stroke();
      px = tx; py = ty;
    }
    ctx.globalAlpha = 1;
  }
  ctx.drawImage(likeGlowSprite(), x - r * 1.9, y - r * 1.9, r * 3.8, r * 3.8);   // pre-baked glow (was a radial gradient per like per frame)
  rr(x - r, y - r, 2 * r, 2 * r, r * 0.55);
  ctx.fillStyle = igGradient(x - r, y + r, x + r, y - r); ctx.fill();
  ctx.lineWidth = Math.max(1, r * 0.08); ctx.strokeStyle = 'rgba(255,255,255,0.85)'; ctx.stroke();
  heartPath(x, y - r * 0.05, r * 0.55);
  ctx.fillStyle = '#ffffff'; ctx.fill();
  ctx.restore();
}

function boltPath(cx, cy, h) {
  const w = h * 0.55;
  ctx.beginPath();
  ctx.moveTo(cx + w * 0.15, cy - h / 2);
  ctx.lineTo(cx - w * 0.55, cy + h * 0.08);
  ctx.lineTo(cx - w * 0.05, cy + h * 0.08);
  ctx.lineTo(cx - w * 0.2, cy + h / 2);
  ctx.lineTo(cx + w * 0.55, cy - h * 0.12);
  ctx.lineTo(cx + w * 0.05, cy - h * 0.12);
  ctx.closePath();
}

// Rare collectible skate/scooter helmet sprite (baked once to an offscreen canvas, pre-warmed in bake.js)
let helmetCv = null;
function helmetSprite() {
  if (helmetCv) return helmetCv;
  const cv = document.createElement('canvas'); cv.width = 128; cv.height = 128;
  const c = cv.getContext('2d');
  // soft cyan/gold rare-pickup aura baked into the sprite (zero per-frame gradients)
  const au = c.createRadialGradient(64, 66, 16, 64, 66, 60);
  au.addColorStop(0, 'rgba(130,235,255,0.65)');
  au.addColorStop(0.55, 'rgba(70,200,255,0.28)');
  au.addColorStop(1, 'rgba(70,200,255,0)');
  c.fillStyle = au; c.beginPath(); c.arc(64, 66, 60, 0, Math.PI * 2); c.fill();
  // chin strap (underneath)
  c.strokeStyle = '#1b1233'; c.lineWidth = 5; c.lineCap = 'round';
  c.beginPath(); c.moveTo(34, 78); c.quadraticCurveTo(64, 108, 94, 78); c.stroke();
  c.strokeStyle = '#ffd23f'; c.lineWidth = 2.5;
  c.beginPath(); c.moveTo(54, 94); c.lineTo(74, 94); c.stroke();
  // helmet shell (rounded dome with slight rear drop)
  const sh = c.createLinearGradient(32, 24, 96, 86);
  sh.addColorStop(0, '#7ef0ff'); sh.addColorStop(0.45, '#26b6f6'); sh.addColorStop(1, '#0e66a8');
  c.beginPath();
  c.moveTo(24, 70);
  c.bezierCurveTo(22, 34, 44, 20, 66, 20);
  c.bezierCurveTo(92, 20, 106, 40, 104, 72);
  c.quadraticCurveTo(104, 82, 92, 82);
  c.lineTo(36, 82);
  c.quadraticCurveTo(24, 82, 24, 70);
  c.closePath();
  c.fillStyle = sh; c.fill();
  c.lineWidth = 4.5; c.strokeStyle = '#1b1233'; c.lineJoin = 'round'; c.stroke();
  // sporty white racing stripe + glossy highlight
  c.save(); c.clip();
  c.fillStyle = 'rgba(255,255,255,0.88)';
  c.beginPath(); c.moveTo(58, 18); c.lineTo(70, 18); c.lineTo(75, 84); c.lineTo(63, 84); c.closePath(); c.fill();
  c.fillStyle = 'rgba(255,255,255,0.42)';
  c.beginPath(); c.ellipse(47, 37, 16, 8, -0.45, 0, Math.PI * 2); c.fill();
  // dark lower rim / foam edge
  c.fillStyle = '#1b2638';
  c.fillRect(20, 73, 88, 12);
  c.restore();
  // vent slots
  c.fillStyle = '#12324d';
  for (const [vx, vy, rot] of [[42, 54, -0.25], [86, 52, 0.25], [80, 36, 0.45]]) {
    c.save(); c.translate(vx, vy); c.rotate(rot);
    c.beginPath(); c.roundRect(-7, -3, 14, 6, 3); c.fill(); c.restore();
  }
  // crisp outer outline over rim
  c.beginPath();
  c.moveTo(24, 70);
  c.bezierCurveTo(22, 34, 44, 20, 66, 20);
  c.bezierCurveTo(92, 20, 106, 40, 104, 72);
  c.quadraticCurveTo(104, 82, 92, 82);
  c.lineTo(36, 82);
  c.quadraticCurveTo(24, 82, 24, 70);
  c.closePath();
  c.lineWidth = 4; c.strokeStyle = '#1b1233'; c.stroke();
  return (helmetCv = cv);
}

// Virál power-up magnet sprite (baked once to an offscreen canvas, pre-warmed in bake.js; zero per-frame gradients)
let magnetCv = null, viralAuraCv = null, overAuraCv = null, critAuraCv = null;
function magnetSprite() {
  if (magnetCv) return magnetCv;
  const cv = document.createElement('canvas'); cv.width = 128; cv.height = 128;
  const c = cv.getContext('2d');
  // soft viral pink-magenta aura baked right into the sprite
  const au = c.createRadialGradient(64, 64, 14, 64, 64, 60);
  au.addColorStop(0, 'rgba(255,95,190,0.72)');
  au.addColorStop(0.55, 'rgba(255,50,150,0.28)');
  au.addColorStop(1, 'rgba(255,50,150,0)');
  c.fillStyle = au; c.beginPath(); c.arc(64, 64, 60, 0, Math.PI * 2); c.fill();

  c.save();
  c.translate(64, 66);
  c.rotate(-0.28);   // lively arcade tilt

  // horseshoe magnet path (U-shape opening upward)
  const uPath = () => {
    c.beginPath();
    c.moveTo(-26, -28);
    c.lineTo(-26, 4);
    c.arc(0, 4, 26, Math.PI, 0, true);
    c.lineTo(26, -28);
    c.lineTo(10, -28);
    c.lineTo(10, 4);
    c.arc(0, 4, 10, 0, Math.PI, false);
    c.lineTo(-10, -28);
    c.closePath();
  };

  // viral pink-red gradient body
  const bg = c.createLinearGradient(-26, -28, 26, 30);
  bg.addColorStop(0, '#ff3385');
  bg.addColorStop(0.5, '#ff2667');
  bg.addColorStop(1, '#b81268');
  uPath();
  c.fillStyle = bg; c.fill();

  // silver metallic pole tips + glossy arch highlight clipped to magnet body
  c.save();
  uPath();
  c.clip();
  const tipG = c.createLinearGradient(-26, -28, 26, -10);
  tipG.addColorStop(0, '#f7f9fc');
  tipG.addColorStop(0.55, '#cfd8e6');
  tipG.addColorStop(1, '#98a6ba');
  c.fillStyle = tipG;
  c.fillRect(-28, -30, 56, 17);
  // dark seam below pole tips
  c.fillStyle = '#1b1233';
  c.fillRect(-28, -13, 56, 3.5);
  // glossy highlight along left leg & arch
  c.strokeStyle = 'rgba(255,255,255,0.45)';
  c.lineWidth = 4; c.lineCap = 'round';
  c.beginPath(); c.moveTo(-20, -6); c.lineTo(-20, 4); c.arc(0, 4, 20, Math.PI, Math.PI * 0.62, true); c.stroke();
  c.restore();

  // crisp dark outline
  uPath();
  c.lineWidth = 4.5; c.strokeStyle = '#1b1233'; c.lineJoin = 'round'; c.stroke();

  // golden-white magnetic waves & mini sparkles above the poles
  c.strokeStyle = '#ffe566'; c.lineWidth = 3; c.lineCap = 'round';
  c.beginPath(); c.arc(0, -30, 12, Math.PI * 1.18, Math.PI * 1.82); c.stroke();
  c.strokeStyle = 'rgba(255,245,190,0.85)'; c.lineWidth = 2.4;
  c.beginPath(); c.arc(0, -31, 19, Math.PI * 1.24, Math.PI * 1.76); c.stroke();
  // tiny white-gold sparkle stars
  const star = (sx0, sy0, sr) => {
    c.fillStyle = '#fff9d6';
    c.fillRect(sx0 - sr, sy0 - 1.2, sr * 2, 2.4);
    c.fillRect(sx0 - 1.2, sy0 - sr, 2.4, sr * 2);
  };
  star(-33, -24, 5); star(33, -18, 4.5); star(0, -48, 4);
  c.restore();
  return (magnetCv = cv);
}

// Soft pulsing aura sprite drawn behind the rider while Virál is active (single drawImage, zero per-frame gradients)
function viralAuraSprite() {
  if (viralAuraCv) return viralAuraCv;
  const S = 192, cv = document.createElement('canvas'); cv.width = cv.height = S;
  const c = cv.getContext('2d'), h = S / 2;
  const g = c.createRadialGradient(h, h, h * 0.12, h, h, h);
  g.addColorStop(0, 'rgba(255,155,220,0.34)');
  g.addColorStop(0.45, 'rgba(255,65,175,0.28)');
  g.addColorStop(0.75, 'rgba(255,190,90,0.14)');
  g.addColorStop(1, 'rgba(255,65,175,0)');
  c.fillStyle = g; c.beginPath(); c.arc(h, h, h, 0, Math.PI * 2); c.fill();
  // subtle luminous outer ring
  c.strokeStyle = 'rgba(255,170,230,0.26)';
  c.lineWidth = 3;
  c.beginPath(); c.arc(h, h, h * 0.72, 0, Math.PI * 2); c.stroke();
  return (viralAuraCv = cv);
}

// Pre-baked electric cyan Overcharge aura drawn behind the rider when battery > 100 % (single drawImage, zero per-frame gradients)
function overAuraSprite() {
  if (overAuraCv) return overAuraCv;
  const S = 192, cv = document.createElement('canvas'); cv.width = cv.height = S;
  const c = cv.getContext('2d'), h = S / 2;
  const g = c.createRadialGradient(h, h, h * 0.10, h, h, h);
  g.addColorStop(0, 'rgba(130,252,255,0.38)');
  g.addColorStop(0.45, 'rgba(0,229,255,0.28)');
  g.addColorStop(0.78, 'rgba(0,180,255,0.12)');
  g.addColorStop(1, 'rgba(0,229,255,0)');
  c.fillStyle = g; c.beginPath(); c.arc(h, h, h, 0, Math.PI * 2); c.fill();
  c.strokeStyle = 'rgba(140,252,255,0.34)';
  c.lineWidth = 3;
  c.beginPath(); c.arc(h, h, h * 0.68, 0, Math.PI * 2); c.stroke();
  return (overAuraCv = cv);
}

// Pre-baked crimson-red warning aura drawn behind the rider during critical overheat (> 120 %, zero per-frame gradients)
function critAuraSprite() {
  if (critAuraCv) return critAuraCv;
  const S = 192, cv = document.createElement('canvas'); cv.width = cv.height = S;
  const c = cv.getContext('2d'), h = S / 2;
  const g = c.createRadialGradient(h, h, h * 0.10, h, h, h);
  g.addColorStop(0, 'rgba(255,140,80,0.44)');
  g.addColorStop(0.45, 'rgba(255,35,35,0.36)');
  g.addColorStop(0.78, 'rgba(190,10,20,0.16)');
  g.addColorStop(1, 'rgba(190,10,20,0)');
  c.fillStyle = g; c.beginPath(); c.arc(h, h, h, 0, Math.PI * 2); c.fill();
  c.strokeStyle = 'rgba(255,95,65,0.48)';
  c.lineWidth = 3.5;
  c.beginPath(); c.arc(h, h, h * 0.68, 0, Math.PI * 2); c.stroke();
  return (critAuraCv = cv);
}

// Energy pickup: realistic glowing power bank sprite (or rare road helmet / Virál magnet)
function drawEnergy(e) {
  if (e.viral) {
    const p = persp(e.z), u = scaleX * p;
    const x = sx(e.x, e.z), y = projY(e.z, 0.78 + Math.sin(e.t) * 0.09);
    const sz = 1.48 * u * (1 + 0.05 * Math.sin(e.t * 2));
    softShadow(e.x, e.z, 0.34, 0.13, 0.4);
    ctx.drawImage(magnetSprite(), x - sz / 2, y - sz / 2, sz, sz);
    return;
  }
  if (e.helmet) {
    const p = persp(e.z), u = scaleX * p;
    const x = sx(e.x, e.z), y = projY(e.z, 0.78 + Math.sin(e.t) * 0.09);
    const sz = 1.45 * u;
    softShadow(e.x, e.z, 0.34, 0.13, 0.4);
    ctx.drawImage(helmetSprite(), x - sz / 2, y - sz / 2, sz, sz);
    return;
  }
  const p = persp(e.z);
  const x = sx(e.x, e.z), y = projY(e.z, 0.75 + Math.sin(e.t) * 0.08);
  const r = 0.42 * scaleX * p;
  const pulse = 1 + 0.08 * Math.sin(e.t * 2);
  softShadow(e.x, e.z, 0.3, 0.12, 0.35);
  ctx.save();
  const gr = r * 1.8 * pulse;
  ctx.drawImage(energyGlowSprite(), x - gr, y - gr, 2 * gr, 2 * gr);   // pre-baked glow (inner radius 1/6 of the outer, as before)
  const img = SPRITES.energy;
  if (img && img.complete && img.naturalWidth) {
    const h = 2 * r * 1.25;
    const w = h * img.naturalWidth / img.naturalHeight;
    ctx.drawImage(img, x - w / 2, y - h / 2, w, h);
  }
  ctx.restore();
}

function drawParticles() {
  for (const p of particles) {
    const pz = Math.max(-1, p.z);
    const x = sx(p.x, pz), y = projY(pz, p.y);
    ctx.globalAlpha = Math.max(0, Math.min(1, p.life * 2.4));
    ctx.fillStyle = p.col;
    const s = Math.max(2, 0.06 * scaleX * persp(pz));
    if (p.smoke) {
      ctx.globalAlpha = Math.max(0, Math.min(0.65, p.life * 0.9));
      ctx.beginPath(); ctx.arc(x, y, s * (2.6 - Math.min(1.2, p.life)), 0, Math.PI * 2); ctx.fill();
    } else if (p.sparkle) {
      const r = s * 1.85, t = Math.max(1.4, s * 0.42);
      ctx.fillRect(x - r, y - t / 2, r * 2, t);
      ctx.fillRect(x - t / 2, y - r, t, r * 2);
    } else {
      ctx.fillRect(x - s / 2, y - s / 2, s, s);
    }
  }
  ctx.globalAlpha = 1;
}

'use strict';

const SPRITES = {};
const SPRITE_SRC = {
  woman1Body: 'assets/woman1Body.png',
  woman1Arm: 'assets/woman1Arm.png',
  woman2Body: 'assets/woman2Body.png',
  woman2Arm: 'assets/woman2Arm.png',
  woman3Body: 'assets/woman3Body.png',
  woman3Arm: 'assets/woman3Arm.png',
  bottleWine: 'assets/bottleWine.png',
  bottleBeer: 'assets/bottleBeer.png',
  bottleWhiskey: 'assets/bottleWhiskey.png',
  bottleVodka: 'assets/bottleVodka.png',
  bin: 'assets/bin.png',
  energy: 'assets/energy.png',
  // redesigned vehicles: one right-facing side sprite each (the game mirrors it for the other direction) + lane rear / front views
  vehSuvSide: 'assets/vehicles/suv-side.png',
  vehAmbSide: 'assets/vehicles/ambulance-side.png',
  vehSuvRear: 'assets/vehicles/suv-lane-rear.png',
  vehSuvFront: 'assets/vehicles/suv-lane-front.png',
  vehAmbRear: 'assets/vehicles/ambulance-lane-rear.png',
  vehAmbFront: 'assets/vehicles/ambulance-lane-front.png',
};
const spriteReady = im => !!(im && im.complete && im.naturalWidth > 0);
let spritesReady = 0;
for (const k in SPRITE_SRC) {
  const im = new Image(), url = SPRITE_SRC[k];
  let tries = 0;
  im.onload = () => { spritesReady++; };
  im.onerror = () => {
    if (++tries > 4) return;
    setTimeout(() => { im.src = url + (url.includes('?') ? '&' : '?') + 'r=' + tries; }, 400 * tries);
  };
  im.src = url;
  SPRITES[k] = im;
}


// ---------- v6: sprite objects ----------
function drawSpriteAt(img, x, z, worldH, anchorY, shadowRx) {
  if (!spriteReady(img)) return;
  const u = scaleX * persp(z);
  const h = worldH * u;
  const w = h * img.naturalWidth / img.naturalHeight;
  const cx = sx(x, z), gy = projY(z, anchorY || 0);
  ctx.drawImage(img, cx - w / 2, gy - h, w, h);
}
let softShadowCv = null;
function softShadowSprite() {
  if (softShadowCv) return softShadowCv;
  const cv = document.createElement('canvas'); cv.width = 128; cv.height = 64;
  const c = cv.getContext('2d');
  c.save(); c.translate(64, 32); c.scale(1, 0.5);
  const g = c.createRadialGradient(0, 0, 0, 0, 0, 62);
  g.addColorStop(0, 'rgba(0,0,0,1)');
  g.addColorStop(0.6, 'rgba(0,0,0,0.55)');
  g.addColorStop(1, 'rgba(0,0,0,0)');
  c.fillStyle = g; c.beginPath(); c.arc(0, 0, 62, 0, Math.PI * 2); c.fill();
  c.restore();
  return (softShadowCv = cv);
}
function softShadow(x, z, rx, ry, alpha) {
  const cx = sx(x, z), cy = projY(z, 0.005);
  const w = rx * scaleX * persp(z), h = ry * f * persp(z);
  if (w <= 0 || h <= 0) return;
  const prev = ctx.globalAlpha;
  ctx.globalAlpha = prev * alpha;
  ctx.drawImage(softShadowSprite(), cx - w, cy - h, w * 2, h * 2);
  ctx.globalAlpha = prev;
}
const BOTTLE_SPRITES = ['bottleWine', 'bottleBeer', 'bottleWhiskey', 'bottleVodka'];
const BOTTLE_ASPECT_H = [1.55, 1.5, 1.5, 1.5];

// Animated women: body layer + forearm/hand layer rotated around the elbow, plus hip sway (row shift).
const WOMAN_RIG = {
  1: { w: 237, h: 440, padT: 30, ex: 182.83, ey: 159.45 },
  2: { w: 248, h: 440, padT: 30, ex: 194.84, ey: 155.24 },
  3: { w: 237, h: 440, padT: 30, ex: 186.16, ey: 162.54 }
};
const WOMAN_FALLBACK_COL = { 1: '#6e2c8a', 2: '#3f6a9c', 3: '#d86622' };
const WOMAN_STRIPS = 28;
const womanOff = {};
function swayProfile(y) { // y in figure coords (0 = top of head, 400 = feet)
  const pts = [[0, 0.15], [60, 0.2], [110, 0.35], [200, 1.0], [300, 0.55], [345, 0.12], [400, 0.0]];
  if (y <= 0) return pts[0][1];
  for (let k = 1; k < pts.length; k++) {
    if (y <= pts[k][0]) { const a = pts[k - 1], b = pts[k]; return a[1] + (b[1] - a[1]) * (y - a[0]) / (b[0] - a[0]); }
  }
  return 0;
}
function pickWomanSpr(spr) {
  const b0 = SPRITES['woman' + spr + 'Body'], a0 = SPRITES['woman' + spr + 'Arm'];
  if (spriteReady(b0) && spriteReady(a0)) return spr;
  if (spriteReady(b0)) return spr;
  for (let k = 1; k <= 3; k++) if (spriteReady(SPRITES['woman' + k + 'Body']) && spriteReady(SPRITES['woman' + k + 'Arm'])) return k;
  for (let k = 1; k <= 3; k++) if (spriteReady(SPRITES['woman' + k + 'Body'])) return k;
  return 0;
}
function drawWomanFallback(cx, gy, h, spr) { // cheap placeholder only if no woman PNG has loaded yet
  ctx.save();
  ctx.fillStyle = WOMAN_FALLBACK_COL[spr] || '#c84b6e';
  ctx.beginPath(); ctx.moveTo(cx - 0.14 * h, gy - 0.22 * h); ctx.lineTo(cx + 0.14 * h, gy - 0.22 * h);
  ctx.lineTo(cx + 0.09 * h, gy - 0.75 * h); ctx.lineTo(cx - 0.09 * h, gy - 0.75 * h); ctx.closePath(); ctx.fill();
  ctx.fillStyle = '#f0c09a';
  ctx.fillRect(cx - 0.07 * h, gy - 0.22 * h, 0.045 * h, 0.22 * h);
  ctx.fillRect(cx + 0.025 * h, gy - 0.22 * h, 0.045 * h, 0.22 * h);
  ctx.beginPath(); ctx.arc(cx, gy - 0.85 * h, 0.085 * h, 0, Math.PI * 2); ctx.fill();
  ctx.restore();
}
function drawWomanSprite(o) {
  shadow(o.x, o.z, 0.32, 0.28);
  if (o.spr == null || !WOMAN_RIG[o.spr]) o.spr = 1 + Math.floor(Math.random() * 3);
  if (o.phWave == null) { o.phWave = Math.random() * Math.PI * 2; o.phSway = Math.random() * Math.PI * 2; }
  const u = scaleX * persp(o.z);
  const h = 1.75 * u;             // woman figure height in px (figure is 400 px tall inside the padded layers)
  const cx = sx(o.x, o.z), gy = projY(o.z, 0);
  const spr = pickWomanSpr(o.spr);
  if (!spr) { drawWomanFallback(cx, gy, h, o.spr); return; }
  const body = SPRITES['woman' + spr + 'Body'], arm = SPRITES['woman' + spr + 'Arm'];
  const rig = WOMAN_RIG[spr];
  const sc = h / 400;             // px per layer pixel
  const dx0 = cx - rig.w * sc / 2;
  const dy0 = gy - h + 0.02 * u - rig.padT * sc;
  const t = time;
  // compose body + waving forearm at layer resolution
  let off = womanOff[spr];
  if (!off) { off = document.createElement('canvas'); off.width = rig.w; off.height = rig.h; womanOff[spr] = off; }
  const oc = off.getContext('2d');
  if (!oc) { ctx.drawImage(body, dx0, dy0, rig.w * sc, rig.h * sc); return; }
  oc.setTransform(1, 0, 0, 1, 0, 0);
  oc.clearRect(0, 0, rig.w, rig.h);
  oc.drawImage(body, 0, 0);
  if (spriteReady(arm)) {
    const ang = 13 * Math.sin(2 * Math.PI * 1.7 * t + o.phWave) * Math.PI / 180;
    oc.save(); oc.translate(rig.ex, rig.ey); oc.rotate(ang); oc.translate(-rig.ex, -rig.ey);
    oc.drawImage(arm, 0, 0); oc.restore();
  }
  // destination of the layer canvas: figure top at gy - h + 0.02u, figure centred on cx
  const swayAmp = 3.2 * Math.sin(2 * Math.PI * 1.0 * t + o.phSway);
  for (let k = 0; k < WOMAN_STRIPS; k++) {
    const y0 = Math.round(k * rig.h / WOMAN_STRIPS), y1 = Math.round((k + 1) * rig.h / WOMAN_STRIPS), sh = y1 - y0;
    const dx = swayAmp * swayProfile(y0 + sh / 2 - rig.padT);
    ctx.drawImage(off, 0, y0, rig.w, sh, dx0 + dx * sc, dy0 + y0 * sc, rig.w * sc, sh * sc + 0.5);
  }
}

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
  barrier: 'assets/barrier.png',
  energy: 'assets/energy.png',
};
let spritesReady = 0;
for (const k in SPRITE_SRC) { const im = new Image(); im.onload = () => { spritesReady++; }; im.src = SPRITE_SRC[k]; SPRITES[k] = im; }


// ---------- v6: sprite objects ----------
function drawSpriteAt(img, x, z, worldH, anchorY, shadowRx) {
  if (!img || !img.complete || !img.naturalWidth) return;
  const u = scaleX * persp(z);
  const h = worldH * u;
  const w = h * img.naturalWidth / img.naturalHeight;
  const cx = sx(x, z), gy = projY(z, anchorY || 0);
  ctx.drawImage(img, cx - w / 2, gy - h, w, h);
}
function softShadow(x, z, rx, ry, alpha) {
  const cx = sx(x, z), cy = projY(z, 0.005);
  const ux = scaleX * persp(z), uy = f * persp(z);
  const g = ctx.createRadialGradient(cx, cy, 0, cx, cy, rx * ux);
  g.addColorStop(0, 'rgba(0,0,0,' + alpha + ')');
  g.addColorStop(0.6, 'rgba(0,0,0,' + alpha * 0.55 + ')');
  g.addColorStop(1, 'rgba(0,0,0,0)');
  ctx.save();
  ctx.translate(cx, cy); ctx.scale(1, (ry * uy) / (rx * ux)); ctx.translate(-cx, -cy);
  ctx.fillStyle = g;
  ctx.beginPath(); ctx.arc(cx, cy, rx * ux, 0, Math.PI * 2); ctx.fill();
  ctx.restore();
}
const BOTTLE_SPRITES = ['bottleWine', 'bottleBeer', 'bottleWhiskey', 'bottleVodka'];
const BOTTLE_ASPECT_H = [1.55, 1.5, 1.5, 1.5];

// Animated women: body layer + forearm/hand layer rotated around the elbow, plus hip sway (row shift).
const WOMAN_RIG = {
  1: { w: 237, h: 440, padT: 30, ex: 182.83, ey: 159.45 },
  2: { w: 248, h: 440, padT: 30, ex: 194.84, ey: 155.24 },
  3: { w: 237, h: 440, padT: 30, ex: 186.16, ey: 162.54 }
};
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
function drawWomanSprite(o) {
  shadow(o.x, o.z, 0.32, 0.28);
  if (o.spr == null) o.spr = 1 + Math.floor(Math.random() * 3);
  if (o.phWave == null) { o.phWave = Math.random() * Math.PI * 2; o.phSway = Math.random() * Math.PI * 2; }
  const body = SPRITES['woman' + o.spr + 'Body'], arm = SPRITES['woman' + o.spr + 'Arm'];
  if (!body.complete || !body.naturalWidth || !arm.complete || !arm.naturalWidth) return;
  const rig = WOMAN_RIG[o.spr];
  const u = scaleX * persp(o.z);
  const h = 1.75 * u;             // woman figure height in px (figure is 400 px tall inside the padded layers)
  const sc = h / 400;             // px per layer pixel
  const cx = sx(o.x, o.z), gy = projY(o.z, 0);
  const t = time;
  // compose body + waving forearm at layer resolution
  let off = womanOff[o.spr];
  if (!off) { off = document.createElement('canvas'); off.width = rig.w; off.height = rig.h; womanOff[o.spr] = off; }
  const oc = off.getContext('2d');
  oc.setTransform(1, 0, 0, 1, 0, 0);
  oc.clearRect(0, 0, rig.w, rig.h);
  oc.drawImage(body, 0, 0);
  const ang = 13 * Math.sin(2 * Math.PI * 1.7 * t + o.phWave) * Math.PI / 180;
  oc.save(); oc.translate(rig.ex, rig.ey); oc.rotate(ang); oc.translate(-rig.ex, -rig.ey);
  oc.drawImage(arm, 0, 0); oc.restore();
  // destination of the layer canvas: figure top at gy - h + 0.02u, figure centred on cx
  const dx0 = cx - rig.w * sc / 2;
  const dy0 = gy - h + 0.02 * u - rig.padT * sc;
  const swayAmp = 3.2 * Math.sin(2 * Math.PI * 1.0 * t + o.phSway);
  const sh = rig.h / WOMAN_STRIPS;
  for (let k = 0; k < WOMAN_STRIPS; k++) {
    const y = k * sh;
    const dx = swayAmp * swayProfile(y + sh / 2 - rig.padT);
    ctx.drawImage(off, 0, y, rig.w, sh, dx0 + dx * sc, dy0 + y * sc, rig.w * sc, sh * sc + 0.5);
  }
}

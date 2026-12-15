'use strict';

const SPRITES = {};
const SPRITE_SRC = {
  rider: 'assets/rider.png',
  woman1: 'assets/woman1.png',
  woman2: 'assets/woman2.png',
  woman3: 'assets/woman3.png',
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

function drawWomanSprite(o) {
  shadow(o.x, o.z, 0.32, 0.28);
  if (o.spr == null) o.spr = 1 + Math.floor(Math.random() * 3);
  const img = SPRITES['woman' + o.spr];
  if (!img.complete || !img.naturalWidth) return;
  const u = scaleX * persp(o.z);
  const h = 1.75 * u;             // woman height in px, comparable to the drawn figure (~1.6-1.7 u)
  const w = h * img.naturalWidth / img.naturalHeight;
  const cx = sx(o.x, o.z), gy = projY(o.z, 0);
  ctx.drawImage(img, cx - w / 2, gy - h + 0.02 * u, w, h);
}

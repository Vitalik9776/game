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
  if (o.type === 'barrier') {
    softShadow(o.x, o.z + 0.1, 0.75, 0.22, 0.45);
    drawSpriteAt(SPRITES.barrier, o.x, o.z, 0.72);
  } else if (o.type === 'woman') {
    drawWomanSprite(o);
  } else if (o.type === 'bottle') {
    const v = (o.variant || 0) % 4;
    softShadow(o.x, o.z + 0.05, 0.42, 0.16, 0.5);
    drawSpriteAt(SPRITES[BOTTLE_SPRITES[v]], o.x, o.z, BOTTLE_ASPECT_H[v]);
  } else if (o.type === 'ambulance' || o.type === 'suv') {
    xsDrawVehicle(o);
  } else if (o.type === 'bin') {
    softShadow(o.x, o.z + 0.1, 0.62, 0.22, 0.5);
    drawSpriteAt(SPRITES.bin, o.x, o.z, 1.35);
  }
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

// Like: white heart on a pink/purple gradient rounded badge (Instagram-like look, not the logo)
function drawLike(c) {
  const p = persp(c.z);
  const x = sx(c.x, c.z), y = projY(c.z, 0.8 + Math.sin(c.t) * 0.06);
  const r = 0.32 * scaleX * p;
  softShadow(c.x, c.z, 0.3, 0.12, 0.35);
  ctx.save();
  const lg = ctx.createRadialGradient(x, y, r * 0.6, x, y, r * 1.9);
  lg.addColorStop(0, 'rgba(255,90,170,0.35)'); lg.addColorStop(1, 'rgba(255,90,170,0)');
  ctx.fillStyle = lg; ctx.beginPath(); ctx.arc(x, y, r * 1.9, 0, Math.PI * 2); ctx.fill();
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

// Energy pickup: realistic glowing power bank sprite
function drawEnergy(e) {
  const p = persp(e.z);
  const x = sx(e.x, e.z), y = projY(e.z, 0.75 + Math.sin(e.t) * 0.08);
  const r = 0.42 * scaleX * p;
  const pulse = 1 + 0.08 * Math.sin(e.t * 2);
  softShadow(e.x, e.z, 0.3, 0.12, 0.35);
  ctx.save();
  const g = ctx.createRadialGradient(x, y, r * 0.3, x, y, r * 1.8 * pulse);
  g.addColorStop(0, 'rgba(120,255,90,0.55)');
  g.addColorStop(0.5, 'rgba(120,255,90,0.22)');
  g.addColorStop(1, 'rgba(120,255,90,0)');
  ctx.fillStyle = g;
  ctx.beginPath(); ctx.arc(x, y, r * 1.8 * pulse, 0, Math.PI * 2); ctx.fill();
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
    const x = sx(p.x, Math.max(-1, p.z)), y = projY(Math.max(-1, p.z), p.y);
    ctx.globalAlpha = Math.max(0, Math.min(1, p.life * 2));
    ctx.fillStyle = p.col;
    const s = Math.max(2, 0.06 * scaleX * persp(Math.max(-1, p.z)));
    ctx.fillRect(x - s / 2, y - s / 2, s, s);
  }
  ctx.globalAlpha = 1;
}

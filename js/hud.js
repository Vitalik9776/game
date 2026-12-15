'use strict';

// ---------- UI ----------
const FONT = 'system-ui, -apple-system, "Segoe UI", Roboto, Arial, sans-serif';
function text(str, x, y, size, color, align, weight) {
  ctx.font = (weight || '700') + ' ' + size + 'px ' + FONT;
  ctx.textAlign = align || 'center'; ctx.textBaseline = 'middle';
  ctx.lineJoin = 'round';
  ctx.lineWidth = Math.max(2, size * 0.14); ctx.strokeStyle = 'rgba(0,0,0,0.55)';
  ctx.strokeText(str, x, y);
  ctx.fillStyle = color; ctx.fillText(str, x, y);
}
function ui() {
  const base = Math.max(0.6, Math.min(W / 900, H / 650, 1.6));
  if (W / H >= 1) return base;
  return Math.max(base, Math.min(0.8, W / 480)); // portrait: ~0.8 on a 390 px phone, still fits the battery row
}

function drawHUD() { ctx.save(); ctx.translate(0, safeTop); drawHUDInner(); ctx.restore(); }
function drawHUDInner() {
  const s = ui();
  text('Skóre: ' + score, 18 * s, 34 * s, 28 * s, '#fff', 'left');
  // likes with small heart icon
  const hr = 11 * s;
  ctx.save();
  rr(18 * s, 70 * s - hr, hr * 2, hr * 2, hr * 0.55); ctx.fillStyle = igGradient(18 * s, 70 * s + hr, 18 * s + hr * 2, 70 * s - hr); ctx.fill();
  heartPath(18 * s + hr, 70 * s, hr * 0.55); ctx.fillStyle = '#fff'; ctx.fill();
  ctx.restore();
  text('Lajky: ' + likeCount, 18 * s + hr * 2 + 8 * s, 70 * s, 24 * s, '#ffb3d9', 'left');
  if (save.shields > 0) text('Helma ×' + save.shields, 18 * s, 102 * s, 20 * s, '#9fe8ff', 'left');

  // battery bar (below the pause button in the top right corner)
  const bw = 132 * s, bh = 16 * s, bx = W - 18 * s - bw, by = Math.max(58 * s, 54);
  const low = battery < 20;
  const blinkOn = !low || Math.floor(time * 4) % 2 === 0;
  text('Baterie', bx - 8 * s, by + bh / 2, 18 * s, low ? '#ff6b5b' : '#fff', 'right');
  ctx.fillStyle = 'rgba(0,0,0,0.45)'; rr(bx - 2, by - 2, bw + 4, bh + 4, 5 * s); ctx.fill();
  ctx.strokeStyle = 'rgba(255,255,255,0.8)'; ctx.lineWidth = 1.5 * s; rr(bx, by, bw, bh, 4 * s); ctx.stroke();
  ctx.fillStyle = 'rgba(255,255,255,0.8)'; ctx.fillRect(bx + bw + 1, by + bh * 0.3, 4 * s, bh * 0.4);
  if (blinkOn && battery > 0) {
    ctx.fillStyle = battery > 50 ? '#3ccf4e' : (battery > 20 ? '#ffd23f' : '#ff4d4d');
    rr(bx + 2 * s, by + 2 * s, Math.max(2, (bw - 4 * s) * battery / 100), bh - 4 * s, 2 * s); ctx.fill();
  }
  text(Math.ceil(battery) + ' %', bx + bw / 2, by + bh / 2 + 0.5, 12 * s, '#fff');

  // debuff bar: countdown of remaining "Opilost" time, same style as the battery bar
  if (drunkT > 0 && state === STATE.PLAY) {
    const dy = by + bh + 16 * s;
    text('Opilost', bx - 8 * s, dy + bh / 2, 18 * s, '#e0b3ff', 'right');
    ctx.fillStyle = 'rgba(0,0,0,0.45)'; rr(bx - 2, dy - 2, bw + 4, bh + 4, 5 * s); ctx.fill();
    ctx.strokeStyle = 'rgba(255,255,255,0.8)'; ctx.lineWidth = 1.5 * s; rr(bx, dy, bw, bh, 4 * s); ctx.stroke();
    const g = ctx.createLinearGradient(bx, 0, bx + bw, 0);
    g.addColorStop(0, '#8e44d6'); g.addColorStop(1, '#f0a23a');
    ctx.fillStyle = g;
    rr(bx + 2 * s, dy + 2 * s, Math.max(2, (bw - 4 * s) * drunkT / DEBUFF_T), bh - 4 * s, 2 * s); ctx.fill();
    text(drunkT.toFixed(1).replace('.', ',') + ' s', bx + bw / 2, dy + bh / 2 + 0.5, 12 * s, '#fff');
  }
}

function render() {
  camLat = player.x * follow; // narrow screens: the camera follows the rider sideways (player.x is eased)
  ctx.save();
  if (shake > 0 && state === STATE.OVER) {
    ctx.translate((Math.random() - 0.5) * 12 * shake, (Math.random() - 0.5) * 12 * shake);
  }
  if (drunkK > 0 && state === STATE.PLAY) {
    ctx.translate(Math.sin(time * 2.2) * 3 * ui() * drunkK, Math.sin(time * 1.7) * 1.2 * ui() * drunkK);
  }
  drawBackground();
  if (menuK > 0.002) ctx.translate(0, -H * 0.1 * menuK); // menu: lift the street so the rider stands above the buttons
  drawGround();
  drawCurbs();
  drawCity();

  // objects far-to-near
  const list = [];
  for (const o of obstacles) list.push({ z: o.z, kind: 0, o: o });
  for (const c of likes) list.push({ z: c.z, kind: 1, o: c });
  for (const e of energies) list.push({ z: e.z, kind: 3, o: e });
  list.push({ z: 0, kind: 2 });
  list.sort((a, b) => b.z - a.z);
  for (const it of list) {
    if (it.kind === 0) drawObstacle(it.o);
    else if (it.kind === 1) drawLike(it.o);
    else if (it.kind === 3) drawEnergy(it.o);
    else {
      if (invulnT > 0 && Math.floor(time * 14) % 2) ctx.globalAlpha = 0.35; // blink while the helmet protects
      drawPlayer();
      ctx.globalAlpha = 1;
    }
  }
  drawParticles();
  for (const ft of floats) {
    const x = sx(ft.x, 0), y = projY(0, 0) - 1.75 * scaleX * persp(0) - (0.9 - ft.life) * 50 * ui();
    ctx.globalAlpha = Math.min(1, ft.life * 2);
    text(ft.text, x, y, 26 * ui(), ft.col || '#c8ff4d');
  }
  ctx.globalAlpha = 1;
  ctx.restore();

  // fog at horizon to blend far objects
  const fog = ctx.createLinearGradient(0, horizonY - 2, 0, horizonY + (groundY - horizonY) * 0.18);
  fog.addColorStop(0, 'rgba(246,215,167,0.0)'); fog.addColorStop(1, 'rgba(246,215,167,0)');
  ctx.fillStyle = fog;

  if (drunkK > 0 && (state === STATE.PLAY || state === STATE.OVER)) {
    ctx.fillStyle = 'rgba(150,70,200,' + (0.10 * drunkK).toFixed(3) + ')';
    ctx.fillRect(-20, -20, W + 40, H + 40);
    const vg = ctx.createRadialGradient(W / 2, H / 2, Math.min(W, H) * 0.35, W / 2, H / 2, Math.max(W, H) * 0.7);
    vg.addColorStop(0, 'rgba(255,170,60,0)'); vg.addColorStop(1, 'rgba(120,40,160,' + (0.28 * drunkK).toFixed(3) + ')');
    ctx.fillStyle = vg; ctx.fillRect(-20, -20, W + 40, H + 40);
  }
  if (state !== STATE.START) drawHUD();
  if (state === STATE.PLAY && countdown > 0) {
    const n = Math.max(1, Math.ceil(countdown / 0.5)), k = (countdown / 0.5) % 1;
    text(String(n), W / 2, H * 0.4, (90 + 40 * k) * ui(), '#ffd23f');
  }
}

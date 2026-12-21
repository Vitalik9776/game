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
function drawBatteryBar(s) {
  // full-width bar along the top edge, vertically centred with #btnPause (top 6..46, right 10, width 40 -> x = W - 50 .. W - 10)
  const bx = Math.max(12, Math.round(14 * s));
  const bh = Math.max(24, Math.round(24 * s));
  const by = Math.max(10, 26 - bh / 2);
  const nubW = Math.max(4, Math.round(4 * s));
  const bw = Math.max(80, (W - 50) - 10 - nubW - 1 - bx);
  const pad = Math.max(2.5, 2.5 * s);
  const low = battery < 20;
  const blinkOn = !low || Math.floor(time * 4) % 2 === 0;
  const pct = Math.ceil(battery) + ' %';
  ctx.fillStyle = 'rgba(0,0,0,0.48)'; rr(bx - 2, by - 2, bw + 4, bh + 4, 6); ctx.fill();
  if (blinkOn && battery > 0) {
    const iw = bw - 2 * pad, ih = bh - 2 * pad;
    const fillW = Math.max(2, iw * Math.min(100, battery) / 100); // clean 0..100 % fill (ready to split into Overcharge zones later)
    ctx.fillStyle = battery > 50 ? '#3ccf4e' : (battery > 20 ? '#ffd23f' : '#ff4d4d');
    rr(bx + pad, by + pad, fillW, ih, 3); ctx.fill();
  }
  ctx.strokeStyle = 'rgba(255,255,255,0.85)'; ctx.lineWidth = Math.max(1.6, 1.8 * s); rr(bx, by, bw, bh, 5); ctx.stroke();
  ctx.fillStyle = 'rgba(255,255,255,0.85)'; rr(bx + bw + 1, by + bh * 0.28, nubW, bh * 0.44, 1.5); ctx.fill();
  text('Baterie ' + pct, bx + bw / 2, by + bh / 2 + 0.5, Math.max(13, 15 * s), low ? '#ffd0c8' : '#fff');
  return { bx, by, bw, bh };
}

function drawHUDInner() {
  const s = ui();
  const batt = drawBatteryBar(s);
  const lx = batt.bx;
  const row2Y = Math.max(60, batt.by + batt.bh + 22 * s);

  // left column below battery: Skóre, Lajky, optional Helma (labels stay fixed on the left)
  text('Skóre: ' + score, lx, row2Y, 26 * s, '#fff', 'left');
  const ly = row2Y + 30 * s, hr = 10 * s;
  ctx.save();
  rr(lx, ly - hr, hr * 2, hr * 2, hr * 0.55); ctx.fillStyle = igGradient(lx, ly + hr, lx + hr * 2, ly - hr); ctx.fill();
  heartPath(lx + hr, ly, hr * 0.55); ctx.fillStyle = '#fff'; ctx.fill();
  ctx.restore();
  text('Lajky: ' + likeCount, lx + hr * 2 + 7 * s, ly, 22 * s, '#ffb3d9', 'left');
  if (save.shields > 0) text('Helma ×' + save.shields, lx, row2Y + 56 * s, 19 * s, '#9fe8ff', 'left');

  // right column below #btnPause: mechanical odometer (odometer.js)
  drawOdometer();

  // buff/debuff bars: positioned halfway between top HUD and the old 1/3-height spot so 2-3 bars stay clear of the road
  if (state === STATE.PLAY) {
    let row = 0;
    if (viralT > 0) debuffBar('VIRÁL', '#ff9ae0', '#d91b7a', '#ff5eb8', viralT, VIRAL_T, row++, 'magnet');
    if (drunkT > 0) debuffBar('Opilost', '#e0b3ff', '#8e44d6', '#f0a23a', drunkT, DEBUFF_T, row++);
    if (brocT > 0) debuffBar('Brokolice', '#b6f29a', '#2f7f2a', '#9be15d', brocT, BROC_T, row++);
    if (slipT > 0) {
      if (slipBanana) debuffBar('Banánová slupka klouže!', '#ffe36a', '#5c4b14', '#f2c94c', slipT, OIL_T, row++);
      else debuffBar('Olej – klouže to', '#9fd3ff', '#1f3b5c', '#6fc3ff', slipT, OIL_T, row++);
    }
  }
}
function debuffBar(label, labelCol, c0, c1, tLeft, tFull, row, icon) {
  const s = ui(), dw = W * 0.8, dh = Math.max(24, Math.min(40, dw * 0.045));
  const bh = Math.max(24, Math.round(24 * s)), by = Math.max(10, 26 - bh / 2);
  const row2Y = Math.max(60, by + bh + 22 * s);
  const hudBottom = row2Y + (save.shields > 0 ? 66 : 42) * s; // clears Lajky / Helma on the left and odometer on the right
  const refTop = 121.1 * s; // approved mobile reference height
  const oldDy = H / 3 - 2 * dh - safeTop;
  const baseDy = Math.max(hudBottom + dh * 1.15, (refTop + oldDy) / 2);
  const dx = (W - dw) / 2, dy = baseDy + row * dh * 2.15;
  const dk = dh / 16; // scale of radii and insets relative to the original 16 px bar
  if (icon === 'magnet') {
    const isz = dh * 1.15;
    ctx.font = '700 ' + (dh * 0.75) + 'px ' + FONT;
    const tw = ctx.measureText(label).width;
    ctx.drawImage(magnetSprite(), W / 2 - tw / 2 - isz * 0.92, dy - dh * 0.55 - isz * 0.52, isz, isz);
    text(label, W / 2 + isz * 0.25, dy - dh * 0.55, dh * 0.75, labelCol, 'center');
  } else {
    text(label, W / 2, dy - dh * 0.55, dh * 0.75, labelCol, 'center');
  }
  ctx.fillStyle = 'rgba(0,0,0,0.45)'; rr(dx - 2, dy - 2, dw + 4, dh + 4, 5 * dk); ctx.fill();
  ctx.strokeStyle = 'rgba(255,255,255,0.8)'; ctx.lineWidth = Math.min(3, 1.5 * dk); rr(dx, dy, dw, dh, 4 * dk); ctx.stroke();
  const g = ctx.createLinearGradient(dx, 0, dx + dw, 0);
  g.addColorStop(0, c0); g.addColorStop(1, c1);
  ctx.fillStyle = g;
  rr(dx + 2 * dk, dy + 2 * dk, Math.max(2, (dw - 4 * dk) * tLeft / tFull), dh - 4 * dk, 2 * dk); ctx.fill();
  text(tLeft.toFixed(1).replace('.', ',') + ' s', W / 2, dy + dh / 2 + 0.5, dh * 0.58, '#fff');
}

function render() {
  curveFrame(); // curving street: offset table for this frame (curve.js)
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
  hzAfterCity(); // horizon hook: haze over the end of the street

  // objects far-to-near
  const list = [];
  for (const o of obstacles) list.push({ z: o.z, kind: 0, o: o });
  for (const c of likes) list.push({ z: c.z, kind: 1, o: c });
  for (const e of energies) list.push({ z: e.z, kind: 3, o: e });
  for (const it of sidewalkItems(-3, DRAW_DIST + 10)) list.push({ z: it.z, kind: 4, o: it });
  if (CV.on || CV.armed) for (const it of cvSignItems(-3, DRAW_DIST + 10)) list.push({ z: it.z, kind: 6, o: it });   // blind bends: warning sign + chevron boards (curve.js)
  for (const o of mkOverhead(-8, DRAW_DIST + 10)) list.push({ z: o.z, kind: 5, o });   // market: entrance gate / bunting over the road
  xsSignalItems(list);   // intersection traffic lights, depth-sorted with likes, lamps, trees, cars
  list.push({ z: 0, kind: 2 });
  list.sort((a, b) => b.z - a.z);
  for (const it of list) {
    const o = it.o;
    if (it.kind === 0) cvClip(o.x, o.z, 1.6, () => drawObstacle(o));          // cvClip: houses on the inside of a bend hide what is around the corner
    else if (it.kind === 1) cvClip(o.x, o.z, 1.0, () => drawLike(o));
    else if (it.kind === 3) cvClip(o.x, o.z, 1.0, () => drawEnergy(o));
    else if (it.kind === 4) cvClip(o.x, o.z, 1.0, () => drawSidewalkItem(o));
    else if (it.kind === 5) drawMkOverhead(o);
    else if (it.kind === 6) cvClip(o.x, o.z, 0.9, () => cvDrawSign(o));
    else if (it.kind === 7) xsDrawSignal(it);
    else {
      if (viralK > 0 && state === STATE.PLAY) {
        const pu = scaleX * persp(0);
        const ax = sx(player.x, 0), ay = projY(0, 0.92 + player.jumpY);
        const ar = 1.48 * pu * (1 + 0.06 * Math.sin(time * 7));
        ctx.save();
        ctx.globalAlpha = viralK * (0.82 + 0.14 * Math.sin(time * 5));
        ctx.drawImage(viralAuraSprite(), ax - ar, ay - ar, 2 * ar, 2 * ar);
        ctx.restore();
      }
      if (invulnT > 0 && Math.floor(time * 14) % 2) ctx.globalAlpha = 0.35; // blink while the helmet protects
      drawPlayer();
      ctx.globalAlpha = 1;
    }
  }
  drawParticles();
  if (state === STATE.PLAY) drawCarWarnings();
  for (const ft of floats) {
    const x = sx(ft.x, 0), y = projY(0, 0) - 1.75 * scaleX * persp(0) - (0.9 - ft.life) * 50 * ui();
    ctx.globalAlpha = Math.min(1, ft.life * 2);
    text(ft.text, x, y, 26 * ui(), ft.col || '#c8ff4d');
  }
  ctx.globalAlpha = 1;
  ctx.restore();


  if (drunkK > 0 && (state === STATE.PLAY || state === STATE.OVER)) {
    ctx.fillStyle = 'rgba(150,70,200,' + (0.10 * drunkK).toFixed(3) + ')';
    ctx.fillRect(-20, -20, W + 40, H + 40);
    const vg = ctx.createRadialGradient(W / 2, H / 2, Math.min(W, H) * 0.35, W / 2, H / 2, Math.max(W, H) * 0.7);
    vg.addColorStop(0, 'rgba(255,170,60,0)'); vg.addColorStop(1, 'rgba(120,40,160,' + (0.28 * drunkK).toFixed(3) + ')');
    ctx.fillStyle = vg; ctx.fillRect(-20, -20, W + 40, H + 40);
  }
  if (brocK > 0 && (state === STATE.PLAY || state === STATE.OVER)) {   // broccoli: green tint + green vignette
    ctx.fillStyle = 'rgba(70,170,50,' + (0.10 * brocK).toFixed(3) + ')';
    ctx.fillRect(-20, -20, W + 40, H + 40);
    const vg = ctx.createRadialGradient(W / 2, H / 2, Math.min(W, H) * 0.35, W / 2, H / 2, Math.max(W, H) * 0.7);
    vg.addColorStop(0, 'rgba(160,230,90,0)'); vg.addColorStop(1, 'rgba(30,110,30,' + (0.28 * brocK).toFixed(3) + ')');
    ctx.fillStyle = vg; ctx.fillRect(-20, -20, W + 40, H + 40);
  }
  if (state !== STATE.START) drawHUD();
  if (state === STATE.PLAY && countdown > 0) {
    const n = Math.max(1, Math.ceil(countdown / 0.5)), k = (countdown / 0.5) % 1;
    text(String(n), W / 2, H * 0.4, (90 + 40 * k) * ui(), '#ffd23f');
  }
}

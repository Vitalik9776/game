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
  // full-width 3-zone bar (0..130 %) along the top edge, vertically centred with #btnPause (top 6..46, right 10, width 40)
  const bx = Math.max(12, Math.round(14 * s));
  const bh = Math.max(24, Math.round(24 * s));
  const by = Math.max(10, 26 - bh / 2);
  const nubW = Math.max(4, Math.round(4 * s));
  const bw = Math.max(80, (W - 50) - 10 - nubW - 1 - bx);
  const pad = Math.max(2.5, 2.5 * s);
  const ix = bx + pad, iy = by + pad, iw = bw - 2 * pad, ih = bh - 2 * pad;
  const bMax = battMax();
  const z1 = iw * (BATT_OVERCHARGE / bMax);     // 100 % tick
  const z2 = iw * (BATT_CRIT / bMax);           // 120 % tick
  const low = battery < 20, over = battery > BATT_OVERCHARGE, crit = battery > BATT_CRIT;
  const blinkOn = !low || Math.floor(time * 4) % 2 === 0;
  const pct = Math.ceil(battery);

  // subtle outer warning / electric rim (cheap stroke, zero shadowBlur/radialGradient overhead)
  if (crit) {
    ctx.strokeStyle = Math.sin(time * 14) > 0 ? 'rgba(255,75,43,0.65)' : 'rgba(255,210,63,0.65)';
    ctx.lineWidth = 4; rr(bx - 3, by - 3, bw + 6, bh + 6, 7); ctx.stroke();
  } else if (over) {
    ctx.strokeStyle = 'rgba(0,229,255,0.42)';
    ctx.lineWidth = 3.5; rr(bx - 2.5, by - 2.5, bw + 5, bh + 5, 6.5); ctx.stroke();
  }
  ctx.fillStyle = 'rgba(0,0,0,0.52)'; rr(bx - 2, by - 2, bw + 4, bh + 4, 6); ctx.fill();

  ctx.save();
  rr(ix, iy, iw, ih, 3); ctx.clip();
  // background tints for Overcharge (100..120 %) & critical overheat (120..130 %) zones
  ctx.fillStyle = 'rgba(0,229,255,0.16)';
  ctx.fillRect(ix + z1, iy, z2 - z1, ih);
  ctx.fillStyle = 'rgba(255,60,35,0.28)';
  ctx.fillRect(ix + z2, iy, iw - z2, ih);
  ctx.strokeStyle = 'rgba(0,0,0,0.45)'; ctx.lineWidth = 2.5;
  for (let sx0 = ix + z2 - ih; sx0 < ix + iw + ih; sx0 += 7) {
    ctx.beginPath(); ctx.moveTo(sx0, iy + ih); ctx.lineTo(sx0 + ih, iy); ctx.stroke();
  }

  if (blinkOn && battery > 0) {
    const f1 = Math.min(1, battery / BATT_OVERCHARGE) * z1;
    ctx.fillStyle = battery > 50 ? '#3ccf4e' : (battery > 20 ? '#ffd23f' : '#ff4d4d');
    ctx.fillRect(ix, iy, f1, ih);
    if (over) {
      const f2 = Math.min(1, (battery - BATT_OVERCHARGE) / (BATT_CRIT - BATT_OVERCHARGE)) * (z2 - z1);
      ctx.fillStyle = '#00e5ff';
      ctx.fillRect(ix + z1, iy, f2, ih);
      ctx.fillStyle = 'rgba(255,255,255,0.28)';
      ctx.fillRect(ix + z1, iy, f2, ih * 0.35);
    }
    if (crit) {
      const f3 = Math.min(1, (battery - BATT_CRIT) / (bMax - BATT_CRIT)) * (iw - z2);
      ctx.fillStyle = '#ff4b2b';
      ctx.fillRect(ix + z2, iy, f3, ih);
    }
  }
  // crisp zone divider ticks at 100 % and 120 %
  ctx.fillStyle = 'rgba(255,255,255,0.92)';
  ctx.fillRect(ix + z1 - 0.8, iy, 1.6, ih);
  ctx.fillRect(ix + z2 - 0.8, iy, 1.6, ih);
  ctx.restore();

  const bCol = crit ? (Math.sin(time * 14) > 0 ? '#ffd23f' : '#ff4b2b') : (over ? '#5cf7ff' : 'rgba(255,255,255,0.85)');
  ctx.strokeStyle = bCol; ctx.lineWidth = Math.max(1.6, (over ? 2.1 : 1.8) * s); rr(bx, by, bw, bh, 5); ctx.stroke();
  ctx.fillStyle = bCol; rr(bx + bw + 1, by + bh * 0.28, nubW, bh * 0.44, 1.5); ctx.fill();

  const fs = Math.max(13, 14.5 * s);
  if (crit) text('🔥 PŘEBITÍ ' + pct + ' %', bx + bw / 2, by + bh / 2 + 0.5, fs, '#fff4d6');
  else if (over) text('⚡ OVERCHARGE ' + pct + ' %', bx + bw / 2, by + bh / 2 + 0.5, fs, '#e8ffff');
  else text('Baterie ' + pct + ' %', bx + bw / 2, by + bh / 2 + 0.5, fs, low ? '#ffd0c8' : '#fff');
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
  const items = [];
  if (save.shields > 0) items.push('Helma ×' + save.shields);
  if (save.coolants > 0) items.push('Patrona ×' + save.coolants);
  if (items.length) text(items.join(' · '), lx, row2Y + 56 * s, 19 * s, '#9fe8ff', 'left');

  // right column below #btnPause: mechanical odometer (odometer.js) + optional jump combo badge directly underneath
  drawOdometer();
  if (state === STATE.PLAY && jumpCombo > 0 && jumpComboT > 0) {
    const og = odoGeom();
    const bw = Math.max(og.fw + og.uw, 96 * s), bh = 28 * s;
    const bx = W - 10 - bw, by = og.y + og.fh + 6 * s;
    const maxC = jumpCombo >= JUMP_COMBO_MAX;
    ctx.fillStyle = maxC ? 'rgba(55,34,4,0.72)' : 'rgba(0,0,0,0.52)';
    rr(bx, by, bw, bh, 5 * s); ctx.fill();
    ctx.strokeStyle = maxC ? '#ffe97d' : 'rgba(255,227,106,0.82)';
    ctx.lineWidth = (maxC ? 1.8 : 1.3) * s;
    rr(bx, by, bw, bh, 5 * s); ctx.stroke();
    text('Skoky ×' + jumpCombo, bx + bw / 2, by + bh * 0.40, 15.5 * s, maxC ? '#fff4a3' : '#ffe36a');
    // thin countdown bar along the bottom of the badge
    const px = bx + 5 * s, py = by + bh - 6 * s, pw = bw - 10 * s, ph = 3.2 * s;
    ctx.fillStyle = 'rgba(255,255,255,0.18)'; rr(px, py, pw, ph, ph / 2); ctx.fill();
    ctx.fillStyle = maxC ? '#ffae24' : '#ffe36a';
    rr(px, py, Math.max(2, pw * Math.min(1, jumpComboT / jumpComboDur())), ph, ph / 2); ctx.fill();
  }

  // buff/debuff bars: positioned halfway between top HUD and the old 1/3-height spot so 2-3 bars stay clear of the road
  if (state === STATE.PLAY) {
    let row = 0;
    if (turboDist > 0) debuffBar('TURBO START', '#80f4ff', '#0099cc', '#38f6ff', turboDist, TURBO_DIST, row++, null, ' m');
    if (viralT > 0) debuffBar('VIRÁL', '#ff9ae0', '#d91b7a', '#ff5eb8', viralT, viralDur(), row++, 'magnet');
    if (drunkT > 0) debuffBar('Opilost', '#e0b3ff', '#8e44d6', '#f0a23a', drunkT, drunkDur(), row++);
    if (brocT > 0) debuffBar('Brokolice', '#b6f29a', '#2f7f2a', '#9be15d', brocT, BROC_T, row++);
    if (slipT > 0) {
      if (slipBanana) debuffBar('Banánová slupka klouže!', '#ffe36a', '#5c4b14', '#f2c94c', slipT, oilDur(), row++);
      else debuffBar('Olej – klouže to', '#9fd3ff', '#1f3b5c', '#6fc3ff', slipT, oilDur(), row++);
    }
  }
}
function debuffBar(label, labelCol, c0, c1, tLeft, tFull, row, icon, unit) {
  const s = ui(), dw = W * 0.8, dh = Math.max(24, Math.min(40, dw * 0.045));
  const bh = Math.max(24, Math.round(24 * s)), by = Math.max(10, 26 - bh / 2);
  const row2Y = Math.max(60, by + bh + 22 * s);
  const hasItems = save.shields > 0 || save.coolants > 0;
  const hudBottom = row2Y + (hasItems ? 66 : 42) * s; // clears Lajky / Helma / Patrona on the left and odometer on the right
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
  rr(dx + 2 * dk, dy + 2 * dk, Math.max(2, (dw - 4 * dk) * Math.min(1, tLeft / tFull)), dh - 4 * dk, 2 * dk); ctx.fill();
  const valTxt = unit === ' m' ? (Math.ceil(tLeft) + ' m') : (tLeft.toFixed(1).replace('.', ',') + ' s');
  text(valTxt, W / 2, dy + dh / 2 + 0.5, dh * 0.58, '#fff');
}

// Overcharge radial speed lines: precomputed ray table (zero per-frame allocations, 2 batched strokes, center stays clear)
const SPEED_RAYS = (() => {
  // 22 rays radiating from the vanishing point, denser along left/right/lower peripheral edges; central road+rider cone stays clear
  const angles = [
    -2.75, -2.35, -1.95, -1.18, -0.78, -0.38,     // upper sky & upper corners
    -0.12, 0.14, 0.36, 0.56, 0.74, 0.90, 1.06, 1.18, // right facades & lower-right edge
    1.96, 2.08, 2.24, 2.40, 2.58, 2.78, 3.00, 3.26   // left facades & lower-left edge
  ];
  return angles.map((ang, i) => {
    const h = Math.sin(i * 12.9898 + 78.233) * 43758.5453;
    return {
      cx: Math.cos(ang), cy: Math.sin(ang),
      ph: h - Math.floor(h),
      sp: 0.85 + ((i * 7) % 11) * 0.05,
      len: 0.26 + ((i * 5) % 9) * 0.028,
      pass: i & 1
    };
  });
})();

function drawSpeedLines() {
  if (overK <= 0.01 || state !== STATE.PLAY) return;
  const crit = battery > BATT_CRIT;
  const vpX = W / 2, vpY = horizonY;
  const spd = crit ? 2.6 : 1.9;
  ctx.save();
  ctx.lineCap = 'round';
  for (let pass = 0; pass < 2; pass++) {
    ctx.beginPath();
    for (let i = 0; i < SPEED_RAYS.length; i++) {
      const r = SPEED_RAYS[i];
      if (r.pass !== pass) continue;
      const tx = r.cx > 0 ? (W - vpX) / r.cx : (r.cx < 0 ? -vpX / r.cx : 1e9);
      const ty = r.cy > 0 ? (H - vpY) / r.cy : (r.cy < 0 ? -vpY / r.cy : 1e9);
      const rMax = Math.min(tx, ty);
      const u = (time * spd * r.sp + r.ph) % 1;
      const r0 = (0.48 + 0.50 * u * u) * rMax;   // starts well outside the central road/rider zone
      const r1 = r0 + r.len * (0.60 + 0.70 * u) * rMax;
      ctx.moveTo(vpX + r.cx * r0, vpY + r.cy * r0);
      ctx.lineTo(vpX + r.cx * r1, vpY + r.cy * r1);
    }
    if (pass === 0) {
      ctx.strokeStyle = '#ffffff';
      ctx.globalAlpha = overK * (crit ? 0.56 : 0.46);
      ctx.lineWidth = crit ? 2.5 : 2.1;
    } else {
      ctx.strokeStyle = crit ? '#ff9a3c' : '#4ef2ff';
      ctx.globalAlpha = overK * (crit ? 0.72 : 0.58);
      ctx.lineWidth = crit ? 3.2 : 2.6;
    }
    ctx.stroke();
  }
  ctx.restore();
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
      if (overK > 0 && state === STATE.PLAY) {
        const crit = battery > BATT_CRIT;
        const pu = scaleX * persp(0);
        const ax = sx(player.x, 0), ay = projY(0, 0.92 + player.jumpY);
        const pulse = crit ? Math.sin(time * 12) : Math.sin(time * 10);
        const ar = (crit ? 1.46 : 1.38) * pu * (1 + (crit ? 0.11 : 0.05) * pulse);
        ctx.save();
        ctx.globalAlpha = overK * (crit ? 0.72 + 0.26 * pulse : 0.76 + 0.14 * Math.sin(time * 8));
        ctx.drawImage(crit ? critAuraSprite() : overAuraSprite(), ax - ar, ay - ar, 2 * ar, 2 * ar);
        ctx.restore();
      }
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
  drawSpeedLines();
  if (state !== STATE.START) drawHUD();
  if (state === STATE.PLAY && countdown > 0) {
    const n = Math.max(1, Math.ceil(countdown / 0.5)), k = (countdown / 0.5) % 1;
    text(String(n), W / 2, H * 0.4, (90 + 40 * k) * ui(), '#ffd23f');
  }
}

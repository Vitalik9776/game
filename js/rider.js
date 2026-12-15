'use strict';

// ---------- Rider animation ----------
// The rider is a single sprite, so all motion is procedural:
//  - lean:   a spring follows the sideways speed, the body bends into lane changes and settles with
//            a little overshoot (plus a sway while drunk and a gentle idle sway in the menu)
//  - squash: a second spring stretches the rider on take-off and squashes him on landing
//  - kick:   a short periodic dip while riding, like pushing off
//  - crash:  on a hit the rider is thrown up and tumbles onto his side; with an empty battery he just slumps
const anim = { lean: 0, leanV: 0, sq: 1, sqV: 0, prevX: 0, crash: null };

function resetRiderAnim() {
  anim.lean = 0; anim.leanV = 0; anim.sq = 1; anim.sqV = 0; anim.prevX = player.x; anim.crash = null;
}
function dust(n, spread) {
  for (let i = 0; i < n; i++) {
    particles.push({ x: player.x + (Math.random() - 0.5) * spread, y: 0.06, z: 0, vx: (Math.random() - 0.5) * 5,
      vy: 0.8 + Math.random() * 1.8, vz: 0, life: 0.3 + Math.random() * 0.25, col: i % 2 ? '#d8d2c4' : '#a9a59c' });
  }
}
function riderJumped() { anim.sqV += 4.5; dust(3, 0.3); }
function riderLanded(impact) { anim.sqV -= 3 + impact * 0.3; dust(6 + Math.min(6, Math.floor(impact / 3)), 0.5); }
function riderSwerved() { if (player.onGround) dust(2, 0.25); }
function riderCrashed(tumble) {
  anim.crash = { t: 0, y: 0, vy: tumble ? 7 : 0, k: 0, dir: Math.random() < 0.5 ? -1 : 1, tumble: tumble };
}

function updateRider(dt) {
  if (dt <= 0) return;
  const vx = (player.x - anim.prevX) / dt; anim.prevX = player.x;
  let target = Math.max(-0.3, Math.min(0.3, vx * 0.028));
  if (state === STATE.PLAY && drunkK > 0) target += Math.sin(time * 3.1) * 0.09 * drunkK;
  if (state === STATE.START) target += Math.sin(time * 1.2) * 0.02;
  anim.leanV += ((target - anim.lean) * 190 - anim.leanV * 15) * dt;
  anim.lean += anim.leanV * dt;
  anim.sqV += ((1 - anim.sq) * 260 - anim.sqV * 13) * dt;
  anim.sq = Math.max(0.8, Math.min(1.2, anim.sq + anim.sqV * dt));
  const c = anim.crash;
  if (c) {
    c.t += dt;
    c.k = Math.min(1, c.t / (c.tumble ? 0.45 : 0.9));
    if (c.tumble) {
      c.vy -= 22 * dt; c.y += c.vy * dt;
      if (c.y < 0) { c.y = 0; c.vy = c.vy < -3 ? -c.vy * 0.3 : 0; } // one small bounce
    }
  }
}

// Draw the sprite in horizontal strips shifted sideways: the wheel stays planted, the head moves the most.
function drawBent(img, w, h, bend, yOff) {
  if (Math.abs(bend) < 0.002) { ctx.drawImage(img, -w / 2, -h + yOff, w, h); return; }
  const N = 20, iw = img.naturalWidth, ih = img.naturalHeight;
  for (let i = 0; i < N; i++) {
    const k = 1 - (i + 0.5) / N; // 1 = top of the sprite, 0 = ground
    ctx.drawImage(img, 0, i * ih / N, iw, ih / N, -w / 2 + bend * h * k * k, -h + yOff + i * h / N, w, h / N + 0.75);
  }
}

// Player: rider on a scooter seen from behind
function drawPlayer() {
  const z = 0, p = persp(z);
  const u = scaleX * p, uy = f * p; // pixels per world unit at the player's depth (horizontal / vertical)
  const groundPix = projY(z, 0), cx = sx(player.x, z);
  const c = anim.crash;
  const jy = player.jumpY + (c ? c.y : 0);

  // shadow shrinks when jumping
  ctx.save(); ctx.globalAlpha *= 0.35 / (1 + jy * 0.6); ctx.fillStyle = '#000';
  ctx.beginPath(); ctx.ellipse(cx, groundPix + 3, 0.42 * u, 0.1 * u, 0, 0, Math.PI * 2); ctx.fill();
  ctx.restore();

  const img = SPRITES.rider;
  if (!img.complete || !img.naturalWidth) return;
  const riding = state === STATE.PLAY && player.onGround;
  const bobY = riding ? Math.sin(player.bob) * 0.015 : 0;
  const kick = riding ? Math.pow(Math.max(0, Math.sin(player.bob * 0.3)), 10) : 0;
  const breathe = state === STATE.START ? Math.sin(time * 2) * 0.008 : 0;
  let sy = anim.sq * (1 - 0.03 * kick + breathe);
  const sxk = 1 / Math.sqrt(anim.sq); // keep the volume: taller = thinner
  const h = 1.95 * u, w = h * img.naturalWidth / img.naturalHeight;
  let bend = anim.lean * 0.2;

  ctx.save();
  ctx.translate(cx, groundPix - (jy + bobY) * uy);
  if (c) {
    const e = 1 - Math.pow(1 - c.k, 3);
    if (c.tumble) {
      ctx.translate(c.dir * e * 0.45 * u, -0.5 * w * e); // ends lying on his side on the road
      ctx.rotate(c.dir * e * Math.PI / 2);
    } else {
      ctx.rotate(c.dir * e * 0.1); sy *= 1 - 0.07 * e;   // out of battery: slump
    }
    bend = 0;
  } else {
    ctx.rotate(anim.lean * 0.5);
  }
  ctx.scale(sxk, sy);
  drawBent(img, w, h, bend, 0.02 * u);
  ctx.restore();
}

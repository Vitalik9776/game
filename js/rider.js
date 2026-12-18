'use strict';

// ---------- Rider animation ----------
// The rider is a single sprite, so all motion is procedural:
// The figure itself is drawn in character.js; this file drives its pose:
//  - lean:   a spring follows the sideways speed, the body leans into lane changes and settles with
//            a little overshoot (plus a sway while drunk and a gentle idle sway in the menu)
//  - squash: a second spring stretches the rider on take-off and squashes him on landing
//  - kick:   a short periodic dip while riding, like pushing off
//  - crash:  on a hit the rider is thrown up and tumbles onto his side; with an empty battery he just slumps
const anim = { lean: 0, leanV: 0, sq: 1, sqV: 0, prevX: 0, crash: null };

function resetRiderAnim() {
  anim.lean = 0; anim.leanV = 0; anim.sq = 1; anim.sqV = 0; anim.prevX = player.x; anim.crash = null;
  rider2BobT = 0;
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
  // fall rightward normally, mirror leftward when near the right edge so the rider stays inside a narrow mobile screen
  const dir = player.x > 0.4 ? -1 : 1;
  anim.crash = { t: 0, y: 0, vy: tumble ? 7 : 0, k: 0, dir, tumble: tumble };
}

function updateRider(dt) {
  if (dt <= 0) return;
  if (player.onGround) rider2BobT += dt;   // bob pauses while airborne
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

// ---------- Rider variant A (layered, from our preview-rider2-anim.html / index.html) ----------
// Replaces the vector cartoon rider (character.js is kept but no longer drawn).
// Layers 133x400: rider2Scooter (rigid), rider2Body, rider2Arm (left hand locked on grip).
// Draw order: shadow -> scooter -> body -> arm.
// Bob: body +-2.5 px at 141 px rider height (scaled with rendered size), 0.9 Hz sine, only while riding on the ground.
const R2_SRC = {
  scooter: 'assets/rider2/rider2-scooter.png',
  body: 'assets/rider2/rider2-rider-body.png',
  arm: 'assets/rider2/rider2-rider-arm.png',
  shadow: 'assets/rider2/rider2-shadow-shape.png',
  shadowRider: 'assets/rider2/rider2-shadow-rider.png',
  crash: 'assets/rider2/rider2-crash.png'
};
const R2_CRASH_N = 8, R2_CRASH_FPS = 10;   // 8 frames over 0.8 s, then holds the fallen pose
const R2 = {};
for (const k in R2_SRC) { const im = new Image(); im.src = R2_SRC[k]; R2[k] = im; }
const R2_SPR_H = 400, R2_KNEE_Y = 232, R2_ANKLE_Y = 300, R2_GAME_H = 141;
const R2_AMP = 2.5, R2_FREQ = 0.9;
const R2_ARM_X = 27, R2_ELBOW_Y = 120, R2_HAND_Y0 = 140, R2_HAND_Y1 = 155, R2_BLEND_Y1 = 165;
const R2_SH_PAD_X = 40, R2_SH_PAD_Y = 20;
// r2disp / r2dispArm are piecewise linear between these knots: drawing one slice per segment
// directly onto ctx avoids 800 overlapping 1 px strips and offscreen double-resampling (which caused shimmer/flicker)
const R2_BODY_SEGS = [0, R2_KNEE_Y, R2_ANKLE_Y, R2_SPR_H];
const R2_ARM_SEGS = [0, R2_ELBOW_Y, R2_HAND_Y0, R2_HAND_Y1, R2_BLEND_Y1];
let rider2BobT = 0;
function r2ready(im) { return im && im.complete && im.naturalWidth; }
function r2disp(y, d) {
  if (y <= R2_KNEE_Y) return d;
  if (y >= R2_ANKLE_Y) return 0;
  return d * (R2_ANKLE_Y - y) / (R2_ANKLE_Y - R2_KNEE_Y);
}
function r2dispArm(y, d) {
  let k;
  if (y <= R2_ELBOW_Y) k = 1;
  else if (y < R2_HAND_Y0) k = (R2_HAND_Y0 - y) / (R2_HAND_Y0 - R2_ELBOW_Y);
  else if (y <= R2_HAND_Y1) k = 0;
  else if (y < R2_BLEND_Y1) k = (y - R2_HAND_Y1) / (R2_BLEND_Y1 - R2_HAND_Y1);
  else k = 1;
  return r2disp(y, d) * k;
}
function r2drawSegs(img, sw, segs, fn, d, ox, oy, sc) {
  for (let i = 0; i < segs.length - 1; i++) {
    const y0 = segs[i], y1 = segs[i + 1];
    const dy0 = y0 + fn(y0, d), dy1 = y1 + fn(y1, d);
    if (dy1 > dy0) ctx.drawImage(img, 0, y0, sw, y1 - y0, ox, oy + dy0 * sc, sw * sc, (dy1 - dy0) * sc);
  }
}

// Player: rider on a scooter seen from behind (layered rider2 sprite)
function drawPlayer() {
  const z = 0, p = persp(z);
  const u = scaleX * p, uy = f * p; // pixels per world unit at the player's depth (horizontal / vertical)
  // on a sidewalk the rider rides on the raised paving (kerb 0.12 high)
  const curb = 0.12 * Math.max(0, Math.min(1, (Math.abs(player.x) - ROAD_HALF + 0.15) / 0.3));
  const groundPix = projY(z, curb);
  // oil: the back wheel slides from side to side
  const slip = slipT > 0 && state === STATE.PLAY ? Math.min(1, slipT / 0.4) : 0;
  const cx = sx(player.x + slip * Math.sin(time * 11) * 0.1, z);
  const c = anim.crash;
  const jy = player.jumpY + (c ? c.y : 0);

  const S = u;
  const h = 1.95 * S;           // rider + scooter height in px = this version's rider height (RIDER_FRAC of screen)
  const img = R2.scooter;
  const w = r2ready(img) ? h * img.naturalWidth / img.naturalHeight : h * 133 / 400;
  const rs = h / R2_SPR_H;      // sprite px -> screen px
  const riding = player.onGround && state === STATE.PLAY;
  const ph = riding ? Math.sin(2 * Math.PI * R2_FREQ * rider2BobT) : 0;
  const d = R2_AMP * (R2_SPR_H / R2_GAME_H) * ph;   // sprite px

  // 8-frame sprite-sheet crash animation on obstacle hit (empty battery keeps the gentle slump below)
  if (c && c.tumble && r2ready(R2.crash)) {
    const fi = Math.min(R2_CRASH_N - 1, Math.floor(c.t * R2_CRASH_FPS));
    const cw = R2.crash.naturalWidth / R2_CRASH_N, ch = R2.crash.naturalHeight;
    const dw = cw * rs, dh = ch * rs;
    const fallK = fi / (R2_CRASH_N - 1);
    // soft ground shadow widens as the rider & scooter land on the asphalt
    softShadow(player.x + c.dir * 0.22 * fallK, z, 0.38 + 0.42 * fallK, 0.16 + 0.1 * fallK, 0.42);
    ctx.save();
    ctx.translate(cx, groundPix - player.jumpY * uy);
    if (c.dir < 0) ctx.scale(-1, 1);
    ctx.drawImage(R2.crash, fi * cw, 0, cw, ch, -dw / 2, -dh + 0.02 * S, dw, dh);
    ctx.restore();
    return;
  }

  // shaped shadow on the ground (not rotated / squashed); fades with jump height
  const shScale = 1 / (1 + jy * 0.6);
  if (r2ready(img) && r2ready(R2.shadow)) {
    ctx.save();
    ctx.globalAlpha *= shScale;
    const top0 = groundPix - h + 0.02 * S;   // shadow stays on the ground while jumping
    const shx = cx - w / 2 - R2_SH_PAD_X * rs, shy = top0 - R2_SH_PAD_Y * rs;
    ctx.drawImage(R2.shadow, shx, shy, R2.shadow.naturalWidth * rs, R2.shadow.naturalHeight * rs);
    if (r2ready(R2.shadowRider)) {
      ctx.drawImage(R2.shadowRider, shx, shy + d * 0.25 * rs, R2.shadowRider.naturalWidth * rs, R2.shadowRider.naturalHeight * rs);
    }
    ctx.restore();
  }

  const bobY = 0; // scooter stays rigid; only the rider bobs
  let sy = anim.sq;
  const sxk = 1 / Math.sqrt(anim.sq); // keep the volume: taller = thinner

  ctx.save();
  ctx.translate(cx, groundPix - (jy + bobY) * uy);
  if (c) {
    const e = 1 - Math.pow(1 - c.k, 3);
    if (c.tumble) {
      ctx.translate(c.dir * e * 0.45 * u, -0.25 * u * e); // ends lying on his side on the road
      ctx.rotate(c.dir * e * Math.PI / 2);
    } else {
      ctx.rotate(c.dir * e * 0.1); sy *= 1 - 0.07 * e;   // out of battery: slump
    }
  } else {
    ctx.rotate(anim.lean * 0.5 + slip * Math.sin(time * 11 + 0.8) * 0.12);
  }
  ctx.scale(sxk, sy);
  if (r2ready(img) && r2ready(R2.body) && r2ready(R2.arm)) {
    // rigid scooter
    ctx.drawImage(img, -w / 2, -h + 0.02 * S, w, h);
    // rider: body + arm, drawn directly as piecewise-linear segments (no 1 px strip shimmer)
    r2drawSegs(R2.body, R2.body.naturalWidth, R2_BODY_SEGS, r2disp, d, -w / 2, -h + 0.02 * S, rs);
    r2drawSegs(R2.arm, R2_ARM_X, R2_ARM_SEGS, r2dispArm, d, -w / 2, -h + 0.02 * S, rs);
    drawBrocHead(-w / 2, -h + 0.02 * S + d * rs, rs);              // broccoli debuff: big curly hair (market.js)
  }
  ctx.restore();
}

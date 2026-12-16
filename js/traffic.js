'use strict';

// ---------- Traffic: small cars on the road ----------
// Two kinds: a white estate car with a flashing roof light bar (ambulance) and a black boxy SUV. They live in the normal
// obstacles list (type 'ambulance' / 'suv') and use the normal collision test in update(); a hit ends the run ("Nemáš reflexy závodníka!" / "Potkal jsi hranatou legendu!").
// Two directions:
//  - oncoming (dir -1): appears far ahead and drives towards the rider;
//  - from behind (dir +1): a "!" shows at the bottom of the screen in its lane and the car honks, then (after CAR_WARN s)
//    it drives past the rider and on down the street.
// Fairness:
//  - a car is planned first: from then on spawnRow() keeps its lane empty (and keeps another road lane passable in every row);
//    the car spawns once nothing (obstacle, oil, pothole, power bank) is left in that lane, so it never drives through other
//    obstacles. A car from behind keeps its lane reserved until it has left the street ahead.
//  - an oncoming car spawns just in front of the row spawn distance, so every row spawned later is behind it;
//  - at most two cars at a time, never two in one lane, never both reserved lanes plus a blocked third one.
const CARS = {
  ambulance: { w: 1.0, L: 2.5, H: 1.3, hB: 0.72, V: 7, ws: [0.78, 1.15], tail: [0.04, 0.22] },
  suv:       { w: 1.1, L: 2.55, H: 1.5, hB: 0.82, V: 8, ws: [0.62, 0.82], tail: [0.02, 0.07] },
  pumpkin:   { w: 1.1, L: 1.1, H: 1.15, hB: 0.6, V: 7 }          // farmers' market (market.js): a big rolling pumpkin instead of a car, same mechanic
};
const CAR_SPAWN_Z = DRAW_DIST - 1;
const CAR_BACK_Z = -7.6;      // a car from behind waits here (behind the camera, out of view)
const CAR_WARN = 1.4;         // s between the "!" + horn and the car setting off
// A car from behind overtakes the rider at a speed RELATIVE to the rider: CAR_PASS_V + CAR_PASS_K * speed (u/s). With a fixed 8 u/s it took ~12 s to
// leave the street at any game speed (the faster the game, the more street the rider covered meanwhile), the lane stayed reserved the whole time
// and spawnRow() could not use it. Now it takes ~5.4 s at speed 9, ~4 s at 17 and ~3.4 s at 26, the "!" warning (CAR_WARN) is unchanged.
const CAR_PASS_V = 10, CAR_PASS_K = 0.6;
function carRelSpeed() { return CAR_PASS_V + CAR_PASS_K * speed; }
let carTimer = 0, carSirenT = 0;
let carPlan = null;           // { lane, type, dir, t }: lane reserved for the next car

function trafficReset() { carTimer = 3 + Math.random() * 2; carSirenT = 0; carPlan = null; v8Stop(); }
function isCar(o) { return !!CARS[o.type]; }
// lanes spawnRow() must keep empty: the planned car's lane and the lanes of cars from behind still on the street
function carKeep() {
  const k = obstacles.filter(o => isCar(o) && o.dir > 0).map(o => o.lane);
  if (carPlan) k.push(carPlan.lane);
  return k;
}

// lane L is clear between the rider and the far end, and every obstacle row ahead still has a passable road lane
// outside L and the other reserved lanes
function carLaneClear(L) {
  if (xsVehBusy()) return false;                                  // a vehicle crosses / is about to cross at an intersection (intersection.js)
  if (obstacles.some(o => o.lane === L && o.z > -2.6 && o.z < CAR_SPAWN_Z + 3)) return false;
  if (energies.some(e => e.lane === L && e.z > -1 && !e.got)) return false;
  if (likes.some(c => c.lane === L && c.z > -1 && !c.got)) return false;   // pick-ups already on the street stay: the car waits until they are collected / passed
  const excl = carKeep().concat([L]);
  const rows = new Map();
  for (const o of obstacles) if (o.z > -1 && !isCar(o)) { const k = o.z.toFixed(2); if (!rows.has(k)) rows.set(k, []); rows.get(k).push(o); }
  for (const row of rows.values())
    if (!ROAD_LANES.some(l => !excl.includes(l) && !row.some(o => o.lane === l && blocksLane(o)))) return false;
  return true;
}
function trySpawnCar() {
  const P0 = carPlan, L = P0.lane;
  if (obstacles.some(o => isCar(o) && o.lane === L) || !carLaneClear(L)) return false;
  const back = P0.dir > 0, type = mkPumpkinZone() ? 'pumpkin' : P0.type;   // in the market the planned car comes as a pumpkin
  obstacles.push({ type, dir: P0.dir, lane: L, x: laneX(L), z: back ? CAR_BACK_Z : CAR_SPAWN_Z,
    wait: back ? CAR_WARN : 0, hit: false, honked: back, ph: Math.random() * 6 });
  if (back) { if (type === 'pumpkin') sfx.pumpkinBack(); else sfx.hornBack(); }   // from behind: its own double honk (pumpkin: rumble + bumps) together with the "!" warning
  if (type === 'suv') v8Play();        // V8 rev announces the SUV
  carPlan = null;
  return true;
}

// called every update step while playing (after the common scroll by speed * dt)
function trafficUpdate(dt) {
  const diff = Math.min(1, distance / 1500);
  if (carPlan) {
    carPlan.t += dt;
    if (trySpawnCar() || (carPlan && carPlan.t > 10)) { carPlan = null; carTimer = (4.2 - 2 * diff) * (0.75 + Math.random() * 0.5); }
  } else if (obstacles.filter(isCar).length < 2 && !xsVehBusy() && carKeep().length === 0) {   // only ONE lane is ever reserved: with two, spawnRow() had no free lane left for obstacles
    carTimer -= dt;
    if (carTimer <= 0 && distance > 50) {
      const busy = obstacles.filter(isCar).map(o => o.lane).concat(carKeep());
      const lanes = ROAD_LANES.filter(l => !busy.includes(l));
      if (lanes.length >= 2) { // always leave a lane without any car
        // the lane that clears first: the one whose farthest object (obstacle, pick-up, power bank) is nearest to the rider (-1 = empty)
        const load = L => Math.max(-1, ...obstacles.filter(o => o.lane === L && o.z > -1).map(o => o.z), ...likes.filter(c => c.lane === L && c.z > -1).map(c => c.z),
          ...energies.filter(e => e.lane === L && e.z > -1).map(e => e.z));
        const ls = lanes.sort(() => Math.random() - 0.5).sort((a, b) => load(a) - load(b));
        // reserve a lane only when it clears within ~3 s (everything in it is near the rider); otherwise look again in 0.4 s - the reservation
        // would keep that lane empty of obstacles and pick-ups for the whole wait
        if (load(ls[0]) > Math.max(20, 3 * speed)) carTimer = 0.4;
        else carPlan = { lane: ls[0], type: Math.random() < 0.5 ? 'ambulance' : 'suv', dir: Math.random() < 0.35 ? 1 : -1, t: 0 };
      } else carTimer = 0.5;
    }
  }
  let siren = false;
  for (const o of obstacles) {
    const C = CARS[o.type];
    if (!C) continue;
    o.ph += dt;
    if (o.dir > 0) {
      if (o.wait > 0) { o.wait -= dt; o.z = CAR_BACK_Z; }
      else o.z += (speed + carRelSpeed()) * dt;       // undo the common scroll and overtake (relative speed carRelSpeed())
      if (o.z > DRAW_DIST + 6) o.got = true;           // gone down the street: frees its lane
    } else {
      o.z -= C.V * dt;
      // horn when the rider sits in its lane
      if (!o.honked && o.z < 26 && o.z > 4 && Math.abs(player.x - o.x) < 0.7) { o.honked = true; if (o.type === 'pumpkin') sfx.pumpkinRoll(); else sfx.horn(); }
    }
    if (o.type === 'pumpkin' && !(o.wait > 0)) {                  // roll angle for the sprite frames + soft bumps while near the rider
      o.roll = (o.roll || 0) + (o.dir > 0 ? speed + carRelSpeed() : -C.V) * dt / PUMPKIN_R;
      o.bumpT = (o.bumpT || 0) - dt;
      if (o.bumpT <= 0 && o.z > -6 && o.z < 30) { o.bumpT = 0.3 + Math.random() * 0.15; sfx.pumpkinBump(1 - Math.max(0, o.z) / 32); }
    }
    if (o.type === 'ambulance' && o.z < 60 && o.z > -8) siren = true;
  }
  carSirenT -= dt;
  if (siren && carSirenT <= 0) { carSirenT = 0.5; beep((Math.floor(time * 2) % 2) ? 960 : 720, 0.45, 'triangle', 0.035); } // two-tone siren
}

// warning for a car coming from behind: a blinking "!" sign at the bottom of the screen in its lane
function drawCarWarnings() {
  for (const o of obstacles) {
    if (!isCar(o) || !(o.dir > 0) || o.z > -1.5) continue;
    if (Math.floor(time * 6) % 2 && o.wait < CAR_WARN - 0.3) continue;
    const s = ui(), x = sx(o.x, -1.6), y = H - 70 * s, r = 30 * s;
    ctx.save();
    ctx.beginPath(); ctx.moveTo(x, y - r); ctx.lineTo(x + r * 1.1, y + r * 0.8); ctx.lineTo(x - r * 1.1, y + r * 0.8); ctx.closePath();
    ctx.fillStyle = '#ffd23f'; ctx.fill(); ctx.lineJoin = 'round'; ctx.lineWidth = 5 * s; ctx.strokeStyle = '#e0352b'; ctx.stroke();
    ctx.restore();
    text('!', x, y + r * 0.22, 40 * s, '#1b1233');
  }
}

// ---------- drawing: a small car, oncoming (front towards the camera) or from behind (rear towards the camera) ----------
// Baked sprites: the car is drawn by the live code below (drawCarLive) once per (type, direction, depth bucket, lateral bucket, beacon phase)
// into an offscreen canvas; per frame it is one drawImage (+ the soft ground shadow). Depth buckets are 10 % apart, so the sprite is scaled by
// at most +-5 %; the lateral bucket (0.2 world units) keeps the visible side of the body right. Very close cars are drawn live.
let carSpritesOn = true;
function drawCar(o) {
  if (carSpritesOn && drawCarSprite(o)) return;
  drawCarLive(o, false);
}
function drawCarSprite(o) {
  const C = CARS[o.type], back = o.dir > 0;
  const near = o.z - C.L / 2, dn = near + K_CAM;
  if (dn < 2.4) return false;
  const bk = Math.round(Math.log(dn) / Math.log(1.1)), dnb = Math.pow(1.1, bk);
  const dx = o.x - camLat;
  let dxq = Math.round(dx / 0.2) * 0.2; if (dxq === 0) dxq = dx >= 0 ? 0.02 : -0.02;
  const ph = o.type === 'ambulance' ? Math.floor(time * 7) % 2 : 0;
  const key = 'car' + o.type + (back ? 'b' : 'f') + '|' + bk + '|' + Math.round(dxq * 10) + '|' + ph;
  let spr = bakeGet(key);
  const nearB = dnb - K_CAM;
  if (!spr) {
    const fo = { type: o.type, dir: o.dir, x: camLat + dxq, z: nearB + C.L / 2, ph: 0 };
    const x0 = fo.x - C.w / 2 - 0.2, x1 = fo.x + C.w / 2 + 0.2, y1 = C.H + 0.3, z0 = nearB - 0.05, z1 = nearB + C.L;
    let minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9;
    for (const x of [x0, x1]) for (const y of [0, y1]) for (const z of [z0, z1]) {
      const p = projW([x, y, z]); minX = Math.min(minX, p[0]); maxX = Math.max(maxX, p[0]); minY = Math.min(minY, p[1]); maxY = Math.max(maxY, p[1]);
    }
    const pad = 0.34 * scaleX * persp(nearB);                        // head lamp / beacon glow circles reach beyond the box
    minX = Math.floor(minX - pad); minY = Math.floor(minY - pad); maxX = Math.ceil(maxX + pad); maxY = Math.ceil(maxY + pad);
    const t0 = time;
    time = (ph + 0.5) / 7;                                           // the beacon colour of this phase
    spr = bakeCanvas(key, maxX - minX, maxY - minY, DPR, minX, minY, () => drawCarLive(fo, true));
    time = t0;
    if (!spr) return false;
    spr.rx = sx(fo.x, nearB); spr.ry = projY(nearB, 0);              // screen point of the near foot, the sprite's anchor
  }
  const k = dnb / dn;
  const bounce = Math.sin(o.ph * 17) * 0.012;                        // the live car lifts its body by this
  const rx = sx(o.x, near), ry = projY(near, bounce);
  softShadow(o.x, o.z, C.w * 0.85, C.L * 0.35, 0.45);
  ctx.drawImage(spr.cv, rx + (spr.ox - spr.rx) * k, ry + (spr.oy - spr.ry) * k, spr.w * k, spr.h * k);
  return true;
}
function drawCarLive(o, noShadow) {
  const C = CARS[o.type], amb = o.type === 'ambulance', back = o.dir > 0;
  const near = o.z - C.L / 2, far = o.z + C.L / 2;
  if (near + K_CAM < NEAR + 0.2) return;
  const bounce = Math.sin(o.ph * 17) * 0.012;
  const x0 = o.x - C.w / 2, x1 = o.x + C.w / 2, yb0 = 0.2 + bounce, hB = C.hB + bounce, hR = C.H + bounce;
  const ci = 0.07;                                                  // cabin inset at the sides
  const cx0 = x0 + ci, cx1 = x1 - ci;
  // cabin outline along the car: n0 -> n1 is the slope towards the camera (windscreen or rear window), f1 -> f0 the far one
  const nS = back ? C.tail : C.ws, fS = back ? C.ws : C.tail;
  const n0 = near + nS[0], n1 = near + nS[1], f1 = far - fS[1], f0 = far - fS[0];
  const col = amb ? { top: '#eef1f3', side: '#cfd5d9', front: '#f7f8f9', glass: '#1b2833', cab: '#dfe3e6', pillar: '#c9cdd0' }
                  : { top: '#2a3037', side: '#121519', front: '#1b1f24', glass: '#0c1117', cab: '#181c21', pillar: '#15181b' };
  if (!noShadow) softShadow(o.x, o.z, C.w * 0.85, C.L * 0.35, 0.45);
  const sideX = o.x > camLat ? x0 : x1, cabX = o.x > camLat ? cx0 : cx1; // the side facing the camera axis
  const wheel = (wz, wx) => quad([P(wx, 0, wz - 0.27), P(wx, 0.44, wz - 0.27), P(wx, 0.44, wz + 0.27), P(wx, 0, wz + 0.27)], '#0d0e10');
  wheel(far - 0.5, sideX); wheel(near + 0.5, sideX);
  // body: side, top (bonnet + deck), cabin side, roof, slope towards the camera
  quad([P(sideX, yb0, near), P(sideX, hB, near), P(sideX, hB, far), P(sideX, yb0, far)], col.side);
  if (amb) quad([P(sideX, 0.44, near), P(sideX, 0.56, near), P(sideX, 0.56, far), P(sideX, 0.44, far)], '#c8322c'); // red side stripe
  quad([P(x0, hB, near), P(x1, hB, near), P(x1, hB, far), P(x0, hB, far)], col.top);
  quad([P(cabX, hB, n0), P(cabX, hR, n1), P(cabX, hR, f1), P(cabX, hB, f0)], col.cab);
  quad([P(cabX, hB + 0.08, n0 + 0.1), P(cabX, hR - 0.06, n1 + 0.02), P(cabX, hR - 0.06, f1 - 0.02), P(cabX, hB + 0.08, f0 - 0.1)], col.glass); // side windows
  quad([P(cx0, hR, n1), P(cx1, hR, n1), P(cx1, hR, f1), P(cx0, hR, f1)], col.top);
  if (amb) for (const xr of [cx0 + 0.1, cx1 - 0.13]) quad([P(xr, hR + 0.01, n1 + 0.12), P(xr + 0.03, hR + 0.01, n1 + 0.12), P(xr + 0.03, hR + 0.01, f1 - 0.1), P(xr, hR + 0.01, f1 - 0.1)], '#8c949a'); // roof rails
  quad([P(cx0, hB, n0), P(cx1, hB, n0), P(cx1, hR, n1), P(cx0, hR, n1)], col.pillar);
  const gl = (u, v) => P(cx0 + 0.05 + (cx1 - cx0 - 0.1) * u, hB + 0.04 + (hR - hB - 0.08) * v, n0 + (n1 - n0) * (0.04 + 0.92 * v));
  if (back) quad([gl(0, 0.35), gl(1, 0.35), gl(1, 1), gl(0, 1)], col.glass);                        // rear window (upper part of the tailgate)
  else quad([gl(0, 0), gl(1, 0), gl(1, 1), gl(0, 1)], col.glass);                                    // windscreen
  quad([gl(0.12, back ? 0.35 : 0), gl(0.34, back ? 0.35 : 0), gl(0.56, 1), gl(0.34, 1)], 'rgba(255,255,255,0.16)'); // glare
  // wheels at the near end and the near face
  for (const wx of [x0 + 0.02, x1 - 0.2]) quad([P(wx, 0, near + 0.25), P(wx, 0.38, near + 0.25), P(wx + 0.18, 0.38, near + 0.25), P(wx + 0.18, 0, near + 0.25)], '#0a0b0c');
  quad([P(x0, yb0, near), P(x1, yb0, near), P(x1, hB, near), P(x0, hB, near)], col.front);
  quad([P(x0, yb0, near - 0.01), P(x1, yb0, near - 0.01), P(x1, yb0 + 0.14, near - 0.01), P(x0, yb0 + 0.14, near - 0.01)], amb ? '#2a2d31' : '#08090a'); // bumper
  const u = scaleX * persp(near);
  const zN = near - 0.012;
  if (back) {
    // tail: plain plate recess (no text), tail lamps, SUV spare wheel
    quad([P(o.x - 0.18, yb0 + 0.17, zN), P(o.x + 0.18, yb0 + 0.17, zN), P(o.x + 0.18, yb0 + 0.29, zN), P(o.x - 0.18, yb0 + 0.29, zN)], '#d9dcde');
    if (amb) quad([P(x0, 0.44, zN), P(x1, 0.44, zN), P(x1, 0.5, zN), P(x0, 0.5, zN)], '#c8322c');
    for (const s of [-1, 1]) {
      const lx = s < 0 ? x0 + 0.03 : x1 - 0.17;
      quad([P(lx, hB - 0.26, zN), P(lx + 0.14, hB - 0.26, zN), P(lx + 0.14, hB - 0.05, zN), P(lx, hB - 0.05, zN)], '#c0231b');
      ctx.fillStyle = 'rgba(255,60,40,0.28)'; ctx.beginPath(); ctx.arc(sx(lx + 0.07, zN), projY(zN, hB - 0.15), 0.13 * u, 0, Math.PI * 2); ctx.fill();
    }
    if (!amb) { const p = [sx(o.x, zN - 0.08), projY(zN - 0.08, (yb0 + hB) / 2 + 0.05)];
      ctx.fillStyle = '#0c0d0f'; ctx.beginPath(); ctx.arc(p[0], p[1], 0.2 * u, 0, Math.PI * 2); ctx.fill();
      ctx.strokeStyle = '#3a3f45'; ctx.lineWidth = Math.max(1, 0.03 * u); ctx.stroke(); }
  } else {
    const gx0 = o.x - C.w * 0.22, gx1 = o.x + C.w * 0.22;
    quad([P(gx0, yb0 + 0.2, zN), P(gx1, yb0 + 0.2, zN), P(gx1, hB - 0.12, zN), P(gx0, hB - 0.12, zN)], amb ? '#1b1d20' : '#0b0c0e'); // grille
    if (!amb) for (let k = 1; k < 4; k++) { const y = yb0 + 0.2 + (hB - 0.32 - yb0) * k / 4; quad([P(gx0, y, zN - 0.002), P(gx1, y, zN - 0.002), P(gx1, y + 0.02, zN - 0.002), P(gx0, y + 0.02, zN - 0.002)], 'rgba(200,208,215,0.6)'); }
    if (amb) quad([P(x0, 0.44, zN + 0.001), P(x1, 0.44, zN + 0.001), P(x1, 0.5, zN + 0.001), P(x0, 0.5, zN + 0.001)], '#c8322c');
    for (const s of [-1, 1]) { // head lamps with a soft daytime glow
      const lx = o.x + s * (C.w / 2 - 0.15), ly = hB - 0.15;
      const px = sx(lx, zN), py = projY(zN, ly);
      ctx.fillStyle = 'rgba(255,244,200,0.35)'; ctx.beginPath(); ctx.arc(px, py, 0.17 * u, 0, Math.PI * 2); ctx.fill();
      ctx.fillStyle = '#fffbe8';
      if (amb) { ctx.beginPath(); ctx.ellipse(px, py, 0.11 * u, 0.055 * u, 0, 0, Math.PI * 2); ctx.fill(); }
      else { ctx.beginPath(); ctx.arc(px, py, 0.075 * u, 0, Math.PI * 2); ctx.fill(); ctx.strokeStyle = '#aeb4b9'; ctx.lineWidth = Math.max(1, 0.02 * u); ctx.stroke(); }
    }
  }
  // door mirrors at the windscreen foot
  const zm = back ? f0 : n0;
  for (const s of [-1, 1]) { const mx = s < 0 ? x0 - 0.1 : x1 + 0.1; ctx.fillStyle = amb ? '#e7eaec' : '#111316';
    const p = [sx(mx, zm), projY(zm, hB + 0.12)]; ctx.fillRect(p[0] - 0.06 * u, p[1] - 0.05 * u, 0.12 * u, 0.09 * u); }
  if (amb) { // roof light bar flashing blue / red, at the front of the roof
    const zl = back ? f1 - 0.36 : n1 + 0.12, zl1 = zl + 0.22, y1 = hR + 0.11, ph = Math.floor(time * 7) % 2;
    const cols = [ph ? '#ff4339' : '#3d7bff', ph ? '#3d7bff' : '#ff4339'];
    quad([P(o.x - 0.32, hR, zl), P(o.x + 0.32, hR, zl), P(o.x + 0.32, y1, zl), P(o.x - 0.32, y1, zl)], '#1f2328');
    quad([P(o.x - 0.32, y1, zl), P(o.x + 0.32, y1, zl), P(o.x + 0.32, y1, zl1), P(o.x - 0.32, y1, zl1)], '#2b3137');
    [[-0.3, -0.03], [0.03, 0.3]].forEach(([a, b], k) => {
      quad([P(o.x + a, hR + 0.02, zl - 0.01), P(o.x + b, hR + 0.02, zl - 0.01), P(o.x + b, y1 - 0.01, zl - 0.01), P(o.x + a, y1 - 0.01, zl - 0.01)], cols[k]);
      ctx.fillStyle = cols[k]; ctx.globalAlpha = 0.25; ctx.beginPath(); ctx.arc(sx(o.x + (a + b) / 2, zl), projY(zl, hR + 0.06), 0.3 * u, 0, Math.PI * 2); ctx.fill(); ctx.globalAlpha = 1;
    });
  }
}

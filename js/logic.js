'use strict';

// ---------- Spawning ----------
const TYPES = {
  barrier: { low: true, h: 0.55, w: 1.05, d: 0.25 },
  woman:   { low: false, h: 1.7, w: 0.62, d: 0.4 },
  bottle:  { low: false, h: 1.45, w: 0.56, d: 0.45 },
  bin:     { low: false, h: 1.25, w: 0.7, d: 0.6 },
  ambulance: { low: false, h: 1.75, w: 4.2, d: 1.7 }, // crosses the intersection sideways (see intersection.js); never in a random row
  suv:       { low: false, h: 2.0, w: 3.8, d: 1.8 }  // black boxy SUV, alternates with the ambulance
};
const TALL = ['woman', 'bottle', 'bin'];
// Game-over text per obstacle type. A bin always says "Vyneste odpadky!" (even if it were jumpable), any other jumpable (low) obstacle
// says "Hop!". The bottle is a pick-up, not a crash.
const CRASH_MSG = { woman: 'Konec volným jízdám!', ambulance: 'Nemáš reflexy závodníka!', suv: 'Potkal jsi hranatou legendu!' };
function crashReason(o) {
  if (o.type === 'bin') return 'Vyneste odpadky!';
  if (CRASH_MSG[o.type]) return CRASH_MSG[o.type];
  return TYPES[o.type] && TYPES[o.type].low ? 'Hop!' : 'Náraz!';
}
// 5 lanes: track which lanes were passable (empty or jumpable barrier) in the previous row,
// and make sure the next row has a passable lane reachable from one of them without long
// multi-lane moves. A lane change takes 0.16 s; rows are at least 13 units apart.
let prevPassable = null;
let prevRowZ = null;       // spawn z of previous row (in current coordinates it moves, so store distance)
let prevRowDist = 0;
const LANE_CHANGE_T = 0.16;

function spawnRow() {
  const z = DRAW_DIST;
  if (xsRowBlocked(distance + z)) return; // no rows around an intersection: the ambulance (or nothing) is the only thing there
  // difficulty grows with distance
  const diff = Math.min(1, distance / 1500);
  const r = Math.random();
  let chosen = [];
  const lanes = LANES;
  const pick = arr => arr[Math.floor(Math.random() * arr.length)];
  const nBlock = r < 0.30 ? 1 : (r < 0.70 ? 2 : (r < 0.92 - 0.0 ? 3 : 3));
  // more blocks as difficulty rises
  let nb = nBlock;
  if (nb === 3 && Math.random() > 0.35 + 0.65 * diff) nb = 2;
  if (nb === 2 && Math.random() > 0.6 + 0.4 * diff) nb = 1;
  const shuffled = lanes.slice().sort(() => Math.random() - 0.5);
  for (let i = 0; i < nb; i++) {
    const l = shuffled[i];
    const type = (r < 0.30 && i === 0) ? 'barrier' : (Math.random() < 0.25 + 0.2 * diff ? 'barrier' : TALL[Math.floor(Math.random() * 3)]);
    chosen.push({ lane: l, type: type });
  }

  // Reachability: how many lane changes fit between the previous row and this one
  let maxShift = 2;
  if (prevPassable) {
    const gapZ = DRAW_DIST + (distance - prevRowDist); // previous row's current z = DRAW_DIST - travelled
    const tAvail = Math.max(0, gapZ - 1.0) / Math.max(1, speed);
    maxShift = Math.max(1, Math.min(3, Math.floor((tAvail - 0.05) / LANE_CHANGE_T)));
  }
  const blocks = c => !TYPES[c.type].low && c.type !== 'bottle';
  const passable = () => lanes.filter(l => !chosen.some(c => c.lane === l && blocks(c)));
  const reachable = (pp) => passable().some(l => pp.some(q => Math.abs(l - q) <= maxShift));
  if (prevPassable) {
    let guard = 0;
    while (!reachable(prevPassable) && chosen.length && guard++ < 10) {
      // remove the tall obstacle closest to the previous passable lanes
      const tall = chosen.filter(blocks);
      if (!tall.length) break;
      tall.sort((a, c) => Math.min(...prevPassable.map(q => Math.abs(a.lane - q))) - Math.min(...prevPassable.map(q => Math.abs(c.lane - q))));
      chosen.splice(chosen.indexOf(tall[0]), 1);
    }
  }
  // Safety: never block all lanes with tall obstacles; keep at least one lane completely free.
  while (new Set(chosen.filter(blocks).map(c => c.lane)).size >= lanes.length) chosen.pop();
  prevPassable = passable();
  prevRowDist = distance;
  for (const c of chosen) obstacles.push({ lane: c.lane, x: laneX(c.lane), z: z, type: c.type, hit: false,
      hair: ['#5a3420', '#1f1a17', '#b5651d', '#8a5a2b'][Math.floor(Math.random() * 4)],
      dress: ['#d6336c', '#7b4fd6', '#2f8fd6', '#e07b39', '#3aa76d'][Math.floor(Math.random() * 5)],
      variant: Math.floor(Math.random() * BOTTLE_SPRITES.length),
      phWave: Math.random() * Math.PI * 2, phSway: Math.random() * Math.PI * 2 });

  // likes: prefer a free lane in this row
  if (Math.random() < 0.75) {
    const free = lanes.filter(l => !chosen.some(c => c.lane === l));
    const l = free.length ? free[Math.floor(Math.random() * free.length)] : lanes[Math.floor(Math.random() * lanes.length)];
    const n = 3 + Math.floor(Math.random() * 3);
    const startZ = z - 4 - n * 1.6;
    for (let i = 0; i < n; i++) likes.push({ lane: l, x: laneX(l), z: startZ - i * 1.6, got: false, t: Math.random() * 6 });
  }

  // energy: every ENERGY_EVERY-th row, placed in a lane that is free in this row
  // (and free in the previous row), between the like lines / rows so it is always reachable.
  rowCount++;
  if (rowCount % ENERGY_EVERY === 0) {
    const free = lanes.filter(l => !chosen.some(c => c.lane === l) && !obstacles.some(o => o.lane === l && o.z < z - 0.5 && o.z > z - 13));
    const pool = free.length ? free : lanes.filter(l => !chosen.some(c => c.lane === l));
    const l = pool[Math.floor(Math.random() * pool.length)];
    const ez = z - 7.5;
    // remove likes too close to the energy in the same lane so the pickup is readable
    likes = likes.filter(c => !(c.lane === l && Math.abs(c.z - ez) < 1.2));
    energies.push({ lane: l, x: laneX(l), z: ez, got: false, t: Math.random() * 6 });
  }
}

// ---------- Update ----------
function update(dt) {
  time += dt;
  if (shake > 0) shake -= dt;
  if (state === STATE.OVER) {
    overTimer += dt;
    if (!overShown && overTimer > 0.6) showOver();
  }

  // particles always
  for (const p of particles) {
    p.life -= dt; p.vy -= 14 * dt;
    p.x += p.vx * dt * 0.3; p.y += p.vy * dt; p.z += p.vz * dt;
  }
  particles = particles.filter(p => p.life > 0);
  if (state !== STATE.PAUSE) updateRider(dt);

  if (state !== STATE.PLAY) {
    player.bob += dt;
    if (state === STATE.START) distance += 3 * dt; // the street slowly rolls by behind the menu
    return;
  }
  if (countdown > 0) { countdown -= dt; return; }
  if (invulnT > 0) invulnT -= dt;

  speed = Math.min(maxSpeed, baseSpeed + distance / 120);
  // alcohol debuff timer + eased slowdown
  if (drunkT > 0) drunkT = Math.max(0, drunkT - dt);
  {
    const target = drunkT > 0 ? 1 : 0;
    const step = dt / DEBUFF_EASE;
    drunkK = drunkK < target ? Math.min(target, drunkK + step) : Math.max(target, drunkK - step);
  }
  speed *= 1 - (1 - DEBUFF_SLOW) * drunkK;
  const dz = speed * dt;
  battery -= BATT_DRAIN * (1 - 0.05 * save.batt) * dt;
  if (battery <= 0) { battery = 0; gameOver('Došla baterie!'); return; }
  distance += dz * 1.0;
  score = Math.floor(distance) + likeCount * 10;

  // lane movement (smooth)
  if (player.moveT < 1) {
    player.moveT = Math.min(1, player.moveT + dt / 0.16);
    const t = player.moveT, e = t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2;
    player.x = player.fromX + (player.targetX - player.fromX) * e;
    if (player.moveT >= 1) player.lean = 0;
  }

  // jump
  if (!player.onGround) {
    player.vy -= GRAV * dt;
    player.jumpY += player.vy * dt;
    if (player.jumpY <= 0) { riderLanded(-player.vy); player.jumpY = 0; player.vy = 0; player.onGround = true; }
  }
  player.bob += dt * speed * 0.6;

  // spawn
  spawnTimer -= dt;
  if (spawnTimer <= 0) {
    spawnRow();
    const gap = (1.55 - 0.35 * Math.min(1, distance / 1500)) ; // seconds between rows
    spawnTimer = gap * (0.85 + Math.random() * 0.3) * (baseSpeed / Math.max(baseSpeed, speed)) * (speed / baseSpeed) * (baseSpeed / speed) ;
    spawnTimer = gap * (0.85 + Math.random() * 0.3);
    // keep a minimum distance between rows at high speed in world units
    const minGapZ = 13;
    if (spawnTimer * speed < minGapZ) spawnTimer = minGapZ / speed;
  }

  for (const o of obstacles) o.z -= dz;
  xsAmbUpdate(dt); // ambulance on the cross street: spawn / move
  for (const c of likes) { c.z -= dz; c.t += dt * 6; }
  for (const e of energies) { e.z -= dz; e.t += dt * 4; }
  for (const ft of floats) { ft.life -= dt; ft.y += dt * 0.9; }
  floats = floats.filter(ft => ft.life > 0);

  // collisions
  const pz = 0; // player at z = 0
  for (const o of obstacles) {
    const t = TYPES[o.type];
    // tight hitbox: object footprint (depth t.d around o.z) vs. rider footprint (~0.6 deep, ~0.36 wide)
    if (o.z - t.d / 2 > 0.3 || o.z + t.d / 2 < -0.3) continue;
    const dx = Math.abs(o.x - player.x);
    if (dx > (t.w / 2 + 0.18)) continue;
    if (o.type === 'bottle') {
      // debuff pickup: collected whenever the player is in the lane, regardless of jump
      if (o.got) continue;
      o.got = true;
      drunkT = DEBUFF_T; // picking another bottle resets the timer
      sfx.drunk(); buzz(40);
      floats.push({ x: o.x, y: 1.6, z: 0, life: 0.9, text: 'Opilost!', col: '#d9a3ff' });
      for (let i = 0; i < 10; i++) particles.push({ x: o.x, y: 0.6, z: o.z, vx: (Math.random() - 0.5) * 5, vy: 2 + Math.random() * 3, vz: 0, life: 0.5, col: i % 2 ? '#b46bff' : '#ffb347' });
      continue;
    }
    if (t.low && player.jumpY > t.h + 0.05) continue;
    const girl = o.type === 'woman';                       // the helmet (and its grace period) never protects against a girl
    if (invulnT > 0 && !girl) continue;
    if (save.shields > 0 && !girl) {
      // helmet: survive one crash, knock the obstacle away
      save.shields--; persist();
      o.got = true; invulnT = 1.5; shake = 0;
      sfx.shield(); buzz(70);
      floats.push({ x: player.x, y: 1.6, z: 0, life: 1.1, text: 'Helma tě zachránila!', col: '#9fe8ff' });
      for (let i = 0; i < 14; i++) particles.push({ x: o.x, y: 0.7, z: o.z, vx: (Math.random() - 0.5) * 7, vy: 2 + Math.random() * 4, vz: 0, life: 0.6, col: i % 2 ? '#9fe8ff' : '#ffffff' });
      continue;
    }
    gameOver(crashReason(o));
    break;
  }
  for (const c of likes) {
    if (c.got) continue;
    if (Math.abs(c.z) < 0.9 && Math.abs(c.x - player.x) < 0.55 && player.jumpY < 1.3) {
      c.got = true; likeCount++; sfx.like();
      score = Math.floor(distance) + likeCount * 10;
      for (let i = 0; i < 6; i++) particles.push({ x: c.x, y: 0.8, z: c.z, vx: (Math.random() - 0.5) * 5, vy: 2 + Math.random() * 3, vz: 0, life: 0.45, col: '#ffe066' });
    }
  }

  for (const e of energies) {
    if (e.got) continue;
    if (Math.abs(e.z) < 0.9 && Math.abs(e.x - player.x) < 0.6 && player.jumpY < 1.6) {
      e.got = true;
      const charge = ENERGY_CHARGE + 4 * save.charge;
      battery = Math.min(100, battery + charge);
      save.m[2].p++; sfx.energy(); buzz(25);
      floats.push({ x: e.x, y: 1.6, z: 0, life: 0.9, text: '+' + charge + ' %' });
      for (let i = 0; i < 10; i++) particles.push({ x: e.x, y: 0.9, z: e.z, vx: (Math.random() - 0.5) * 5, vy: 2 + Math.random() * 3, vz: 0, life: 0.5, col: i % 2 ? '#b6ff4a' : '#fff35a' });
    }
  }
  energies = energies.filter(e => e.z > -2.2 && !e.got);

  obstacles = obstacles.filter(o => o.z > -2.5 && !o.got);
  likes = likes.filter(c => c.z > -2.2 && !c.got);
}

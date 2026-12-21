'use strict';

// ---------- Spawning ----------
// low: can be jumped over (h = height to clear); pass: never blocks (a pick-up or a slippery patch)
const TYPES = {
  drunk:    { low: true, h: 0.45, w: 1.05, d: 0.6 },   // drunk lying across the lane with his PET bottle: jump over him
  pothole:  { low: true, h: 0.1, w: 0.95, d: 0.9 },    // hole in the asphalt: jump over it
  oil:      { low: true, pass: true, h: 0.15, w: 1.0, d: 1.4 }, // oil stain: you can ride through, but the wheels slide
  woman:    { low: false, h: 1.7, w: 0.62, d: 0.4 },
  womanDog: { low: false, h: 1.7, w: 1.05, d: 0.5 },   // woman walking a dog: blocks the whole lane
  bottle:   { low: false, pass: true, h: 1.45, w: 0.56, d: 0.45 },
  bin:      { low: false, h: 1.25, w: 0.7, d: 0.6 },
  lamp:     { low: false, h: 3.4, w: 0.26, d: 0.26 },  // sidewalk furniture (see sidewalkItems in world.js), never in a row
  tree:     { low: false, h: 3.0, w: 0.44, d: 0.44 },
  ambulance: { low: false, h: 1.3, w: 1.0, d: 2.5 },   // oncoming cars (traffic.js), never in a row
  suv:       { low: false, h: 1.5, w: 1.1, d: 2.55 },
  pumpkin:   { low: false, h: 1.15, w: 1.1, d: 1.1 },  // farmers' market: rolling pumpkin instead of a car (traffic.js / market.js)
  xamb:      { low: false, h: 1.75, w: 4.2, d: 1.7 },  // vehicles crossing at an intersection (intersection.js): w = length along x
  xsuv:      { low: false, h: 2.0, w: 3.8, d: 1.8 }
};
// Game-over text per obstacle type
const CRASH_MSG = {
  woman: 'Konec volným jízdám!', womanDog: 'On nic nedělá!', bin: 'Vyneste odpadky!',
  drunk: 'Zakopl jsi o štamgasta!', pothole: 'Vítej na českých silnicích!',
  lamp: 'Lampa se neuhne!', tree: 'Strom se neuhne!',
  ambulance: 'Nemáš reflexy závodníka!', xamb: 'Nemáš reflexy závodníka!',
  suv: 'Potkal jsi hranatou legendu!', xsuv: 'Potkal jsi hranatou legendu!',
  pumpkin: 'Převálcovala tě dýně!'
};
function crashReason(o) {
  if (CRASH_MSG[o.type]) return CRASH_MSG[o.type];
  return TYPES[o.type] && TYPES[o.type].low ? 'Hop!' : 'Náraz!';
}
const blocksLane = c => !TYPES[c.type].low && !TYPES[c.type].pass;
// Reachability is only guaranteed on the three road lanes (the sidewalks are a bonus: lamps and trees stand there).
// Track which road lanes were passable (empty, jumpable or slippery) in the previous row and make sure the next row has
// a passable lane reachable from one of them. A lane change takes 0.16 s; rows are at least 13 units apart.
let prevPassable = null;
let prevRowDist = 0;
const LANE_CHANGE_T = 0.16;
const pickW = table => { let r = Math.random() * table.reduce((a, t) => a + t[1], 0); for (const t of table) { if ((r -= t[1]) <= 0) return t[0]; } return table[0][0]; };
const ROAD_MIX = [['drunk', 22], ['pothole', 18], ['oil', 14], ['womanDog', 16], ['woman', 9], ['bin', 7], ['bottle', 14]];
const MID_MIX = ROAD_MIX.filter(t => t[0] !== 'woman' && t[0] !== 'womanDog'); // women only walk at the edge of the road
const SIDE_MIX = [['woman', 45], ['bin', 40], ['bottle', 15]];

function spawnRow() {
  const z = DRAW_DIST;
  if (xsRowBlocked(distance + z)) return; // no rows around an intersection
  const diff = Math.min(1, distance / 1500);
  const chosen = [];
  // road: one or two of the three lanes get something
  let nb = Math.random() < 0.45 + 0.35 * diff ? 2 : 1;
  const shuffled = ROAD_LANES.slice().sort(() => Math.random() - 0.5);
  const keeps = carKeep();                        // lanes reserved for cars (traffic.js): nothing goes there
  const open = shuffled.filter(l => !keeps.includes(l));
  nb = Math.min(nb, open.length - 1);             // always leave one open lane passable
  for (let i = 0; i < nb; i++) chosen.push({ lane: open[i], type: pickW(open[i] === 0 ? MID_MIX : ROAD_MIX) });
  // sidewalks: pedestrians and bins belong here, but never right at a lamp or a tree
  for (const l of [-2, 2]) {
    if (Math.random() > 0.3 + 0.25 * diff) continue;
    if (swBlocked(Math.sign(l), z, 2.2)) continue;
    chosen.push({ lane: l, type: pickW(SIDE_MIX) });
  }

  // Reachability: how many lane changes fit between the previous row and this one
  let maxShift = 2;
  if (prevPassable) {
    const gapZ = DRAW_DIST + (distance - prevRowDist);
    const tAvail = Math.max(0, gapZ - 1.0) / Math.max(1, speed);
    maxShift = Math.max(1, Math.min(2, Math.floor((tAvail - 0.05) / LANE_CHANGE_T)));
  }
  const passable = () => ROAD_LANES.filter(l => !keeps.includes(l) && !chosen.some(c => c.lane === l && blocksLane(c)));
  const reachable = pp => passable().some(l => pp.some(q => Math.abs(l - q) <= maxShift));
  if (prevPassable) {
    let guard = 0;
    while (!reachable(prevPassable) && guard++ < 10) {
      const tall = chosen.filter(c => blocksLane(c) && !isSidewalk(c.lane));
      if (!tall.length) break;
      tall.sort((a, c) => Math.min(...prevPassable.map(q => Math.abs(a.lane - q))) - Math.min(...prevPassable.map(q => Math.abs(c.lane - q))));
      chosen.splice(chosen.indexOf(tall[0]), 1);
    }
  }
  // Safety: never block all road lanes
  while (!passable().length) chosen.splice(chosen.findIndex(c => blocksLane(c) && !isSidewalk(c.lane)), 1);
  prevPassable = passable();
  prevRowDist = distance;
  for (const c of chosen) obstacles.push({ lane: c.lane, x: laneX(c.lane), z: z, type: c.type, hit: false,
      variant: Math.floor(Math.random() * BOTTLE_SPRITES.length), seed: Math.random() * 1000, flip: Math.random() < 0.5,
      dog: Math.floor(Math.random() * 3), banana: c.type === 'oil' && envAtZ(distance + z) === 'market', broc: c.type === 'bottle' && envAtZ(distance + z) === 'market',   // ... and the bottle a broccoli   // in the market the oil stain is a banana peel
      phWave: Math.random() * Math.PI * 2, phSway: Math.random() * Math.PI * 2 });

  // likes: prefer a free road lane; now and then a line on a sidewalk (only where no lamp or tree stands)
  if (Math.random() < 0.75) {
    const n = 3 + Math.floor(Math.random() * 3);
    const startZ = z - 4 - n * 1.6;
    const midZ = startZ - (n - 1) * 0.8;
    const sideOk = [-2, 2].filter(l => !chosen.some(c => c.lane === l) && !swBlocked(Math.sign(l), midZ, (n - 1) * 0.8 + 1.2));
    const free = ROAD_LANES.filter(l => !keeps.includes(l) && !chosen.some(c => c.lane === l));
    let l;
    if (sideOk.length && Math.random() < 0.25) l = sideOk[Math.floor(Math.random() * sideOk.length)];
    else if (free.length) l = free[Math.floor(Math.random() * free.length)];
    else { const nk = ROAD_LANES.filter(q => !keeps.includes(q)); l = nk[Math.floor(Math.random() * nk.length)]; }   // never into a lane reserved for a car
    for (let i = 0; i < n; i++) likes.push({ lane: l, x: laneX(l), z: startZ - i * 1.6, got: false, t: Math.random() * 6 });
  }

  // energy: every ENERGY_EVERY-th row, in a road lane that is free in this row (and in the previous one)
  rowCount++;
  if (rowCount % ENERGY_EVERY === 0) {
    const free = ROAD_LANES.filter(l => !keeps.includes(l) && !chosen.some(c => c.lane === l) && !obstacles.some(o => o.lane === l && o.z < z - 0.5 && o.z > z - 13));
    const pool = free.length ? free : ROAD_LANES.filter(l => !keeps.includes(l) && !chosen.some(c => c.lane === l && blocksLane(c)));
    // never delete pick-ups that are already on the street: prefer a lane (and then a distance) where no pick-up sits at the power bank
    const ez0 = z - 7.5, likeAt = (l, e) => likes.some(c => c.lane === l && Math.abs(c.z - e) < 1.2 && !c.got);
    let l = pool[Math.floor(Math.random() * pool.length)], ez = ez0;
    const clean = pool.filter(q => !likeAt(q, ez0));
    if (clean.length) l = clean[Math.floor(Math.random() * clean.length)];
    else for (const d of [1.4, -1.4, 2.8, -2.8, 4.2, -4.2]) if (!likeAt(l, ez0 + d)) { ez = ez0 + d; break; }
    energies.push({ lane: l, x: laneX(l), z: ez, got: false, t: Math.random() * 6 });
  } else {
    // rare road helmet: never in the first cycle (blocks 0..11), at most 1 per cycle from cycle 1 on (~60 % chance per cycle)
    const blockLen = XS_BLOCK_ROWS * 6;
    const curBlock = Math.floor((distance + z) / blockLen);
    const curCycle = Math.floor(curBlock / ENV_CYCLE_LEN);
    let spawnedSpecial = false;
    if (curCycle >= 1 && curCycle > helmetLastCycle && Math.random() < 0.025) {
      const free = ROAD_LANES.filter(l => !keeps.includes(l) && !chosen.some(c => c.lane === l) && !obstacles.some(o => o.lane === l && o.z < z - 0.5 && o.z > z - 13));
      const pool = free.length ? free : ROAD_LANES.filter(l => !keeps.includes(l) && !chosen.some(c => c.lane === l && blocksLane(c)));
      if (pool.length) {
        const l = pool[Math.floor(Math.random() * pool.length)];
        energies.push({ lane: l, x: laneX(l), z: z - 7.5, got: false, t: Math.random() * 6, helmet: true });
        helmetLastCycle = curCycle;
        spawnedSpecial = true;
      }
    }
    // Virál (like magnet): rarer than energy, more frequent than helmet — from block 3 onward, at most 3 per 12-block cycle, min 3 blocks apart
    if (!spawnedSpecial) {
      if (curCycle !== viralCycle) { viralCycle = curCycle; viralCycleCount = 0; }
      if (curBlock >= 3 && viralCycleCount < 3 && curBlock - viralLastBlock >= 3 && Math.random() < 0.08) {
        const free = ROAD_LANES.filter(l => !keeps.includes(l) && !chosen.some(c => c.lane === l) && !obstacles.some(o => o.lane === l && o.z < z - 0.5 && o.z > z - 13));
        const pool = free.length ? free : ROAD_LANES.filter(l => !keeps.includes(l) && !chosen.some(c => c.lane === l && blocksLane(c)));
        if (pool.length) {
          const ez0 = z - 7.5, likeAt = (l, e) => likes.some(c => c.lane === l && Math.abs(c.z - e) < 1.2 && !c.got);
          const clean = pool.filter(q => !likeAt(q, ez0));
          const l = (clean.length ? clean : pool)[Math.floor(Math.random() * (clean.length ? clean.length : pool.length))];
          energies.push({ lane: l, x: laneX(l), z: ez0, got: false, t: Math.random() * 6, viral: true });
          viralLastBlock = curBlock;
          viralCycleCount++;
        }
      }
    }
  }
}

// ---------- Update ----------
function update(dt) {
  time += dt;
  if (shake > 0) shake -= dt;
  if (state === STATE.OVER) {
    overTimer += dt;
    const overDelay = (anim.crash && anim.crash.tumble) ? 0.85 : 0.6;
    if (!overShown && overTimer > overDelay) showOver();
  }

  // particles always
  for (const p of particles) {
    p.life -= dt; p.vy -= (p.smoke ? -1.8 : (p.sparkle ? 3.5 : 14)) * dt;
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

  speed = Math.min(maxSpeed, baseSpeed + distance / 240);
  // alcohol debuff timer + eased slowdown
  if (drunkT > 0) drunkT = Math.max(0, drunkT - dt);
  {
    const target = drunkT > 0 ? 1 : 0;
    const step = dt / DEBUFF_EASE;
    drunkK = drunkK < target ? Math.min(target, drunkK + step) : Math.max(target, drunkK - step);
  }
  speed *= 1 - (1 - DEBUFF_SLOW) * drunkK;
  if (battery > BATT_OVERCHARGE) speed *= OVERCHARGE_SPEED;        // Overcharge (>100 %): +15 % speed (still respects drunk slowdown)
  if (turboDist > 0) speed = Math.max(speed, 22 * (1 - (1 - DEBUFF_SLOW) * drunkK));
  if (brocT > 0) brocT = Math.max(0, brocT - dt);                 // broccoli: head grows in / shrinks back in 0.4 s
  brocK = brocT > 0 ? Math.min(1, brocK + dt / 0.4) : Math.max(0, brocK - dt / 0.4);
  if (viralT > 0) viralT = Math.max(0, viralT - dt);               // Virál magnet aura eases in/out in 0.35 s
  viralK = viralT > 0 ? Math.min(1, viralK + dt / 0.35) : Math.max(0, viralK - dt / 0.35);
  overK = battery > BATT_OVERCHARGE ? Math.min(1, overK + dt / 0.3) : Math.max(0, overK - dt / 0.3);
  const dz = speed * dt;
  if (turboDist > 0) {
    turboDist = Math.max(0, turboDist - dz);
    if (turboDist === 0) invulnT = Math.max(invulnT, 1.0);
  }
  const drain = battery > BATT_CRIT
    ? BATT_DRAIN * critDrainMult()                                 // critical (>120 %): 1.4x..1.15x via save.cool, regardless of save.batt
    : BATT_DRAIN * (1 - 0.05 * save.batt);                         // normal & Overcharge (<=120 %): 1x drain
  if (jumpComboT > 0) {
    jumpComboT = Math.max(0, jumpComboT - dt);
    if (jumpComboT === 0) jumpCombo = 0;
  }
  battery -= drain * dt;
  if (battery <= 0) { battery = 0; gameOver('Došla baterie!'); return; }
  if (battery > BATT_OVERCHARGE) {
    overSparkT += dt;
    const crit = battery > BATT_CRIT;
    const iv = crit ? 0.055 : 0.11;
    if (overSparkT >= iv && particles.length < 100) {
      overSparkT = 0;
      if (crit) {
        particles.push({
          x: player.x + (Math.random() - 0.5) * 0.32, y: 0.25 + Math.random() * 0.3, z: 0.05,
          vx: (Math.random() - 0.5) * 1.8, vy: 0.9 + Math.random() * 1.1, vz: -0.6,
          life: 0.55, col: '#2f2f36', smoke: true
        });
        particles.push({
          x: player.x + (Math.random() - 0.5) * 0.38, y: 0.3 + Math.random() * 0.55, z: 0,
          vx: (Math.random() - 0.5) * 3.8, vy: 1.4 + Math.random() * 2.0, vz: 0,
          life: 0.34, col: Math.random() < 0.5 ? '#ff4b2b' : '#ffd23f', sparkle: true
        });
      } else {
        particles.push({
          x: player.x + (Math.random() - 0.5) * 0.48, y: 0.35 + Math.random() * 0.75, z: 0,
          vx: (Math.random() - 0.5) * 2.4, vy: 0.8 + Math.random() * 1.4, vz: 0,
          life: 0.30, col: Math.random() < 0.65 ? '#38f6ff' : '#ffffff', sparkle: true
        });
      }
    }
  } else {
    overSparkT = 0;
  }
  distance += dz * 1.0;
  score = Math.floor(distance) + likeCount * 100 + bonusScore;

  // oil on the tyres: lane changes are slow and wobbly for a while
  if (slipT > 0) slipT = Math.max(0, slipT - dt);
  // lane movement (smooth)
  if (player.moveT < 1) {
    player.moveT = Math.min(1, player.moveT + dt / (slipT > 0 ? slipLaneT() : LANE_CHANGE_T));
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
  trafficUpdate(dt); // oncoming cars: spawn / move
  xsAmbUpdate(dt);   // vehicle crossing at an intersection: spawn / move
  for (const c of likes) {
    c.t += dt * 6;
    if (!c.fly && viralT > 0 && !c.got && c.z <= 24 && c.z > -0.8) {
      c.fly = true;
      c.fy = 0.8 + Math.sin(c.t) * 0.06;
      c.ft = 0; c.trT = 0; c.spT = 0;
      c.tr = new Float32Array(15);   // 5 world-space trail points (x, y, z), updated in place with zero per-frame allocations
      c.trN = 0;
    }
    if (c.fly) {
      c.trT += dt;
      if (c.trT >= 0.017 || c.trN === 0) {
        c.trT = 0;
        const tr = c.tr;
        for (let i = 11; i >= 0; i--) tr[i + 3] = tr[i];
        tr[0] = c.x; tr[1] = c.fy; tr[2] = c.z;
        if (c.trN < 5) c.trN++;
      }
      c.ft += dt;
      const tx = player.x, ty = 0.95 + player.jumpY, tz = 0.15;
      const kx = Math.min(1, dt * (5.5 + c.ft * 14));
      const kz = Math.min(1, dt * (4.2 + c.ft * 12));
      c.x += (tx - c.x) * kx;
      c.z = (c.z - dz * 0.35) + (tz - (c.z - dz * 0.35)) * kz;
      const arc = 0.32 * Math.sin(Math.min(1, c.ft * 2.2) * Math.PI);
      c.fy += (ty + arc - c.fy) * Math.min(1, dt * 8);
      c.spT += dt;
      if (c.spT >= 0.042 && particles.length < 90) {
        c.spT = 0;
        const cols = ['#ffffff', '#ff77cc', '#ffe066'];
        particles.push({
          x: c.x + (Math.random() - 0.5) * 0.18, y: c.fy + (Math.random() - 0.5) * 0.18, z: c.z,
          vx: (Math.random() - 0.5) * 1.4, vy: 0.4 + Math.random() * 0.9, vz: 0,
          life: 0.32, col: cols[(Math.random() * 3) | 0], sparkle: true
        });
      }
    } else {
      c.z -= dz;
    }
  }
  for (const e of energies) { e.z -= dz; e.t += dt * 4; }
  for (const ft of floats) { ft.life -= dt; ft.y += dt * 0.9; }
  floats = floats.filter(ft => ft.life > 0);

  // collisions (obstacles + lamps and trees standing in the sidewalk lanes)
  const near = Math.abs(player.x) > ROAD_HALF - 0.5 ? sidewalkItems(-1.5, 1.5) : [];
  for (const o of obstacles.concat(near)) {
    const t = TYPES[o.type];
    // tight hitbox: object footprint (depth t.d around o.z) vs. rider footprint (~0.6 deep, ~0.36 wide)
    if (o.z - t.d / 2 > 0.3 || o.z + t.d / 2 < -0.3) continue;
    const dx = Math.abs(o.x - player.x);
    if (dx > (t.w / 2 + 0.18)) continue;
    if (turboDist > 0) {
      if (!o.got && !o.used) {
        o.got = true; o.used = true;
        for (let i = 0; i < 10; i++) particles.push({
          x: o.x, y: 0.7, z: o.z,
          vx: (Math.random() - 0.5) * 7, vy: 2 + Math.random() * 4, vz: 1 + Math.random() * 3,
          life: 0.45, col: i % 2 ? '#38f6ff' : '#ffffff', sparkle: true
        });
      }
      continue;
    }
    if (o.type === 'bottle') {
      // debuff pickup: collected whenever the player is in the lane, regardless of jump
      if (o.got) continue;
      o.got = true;
      if (o.broc) {                                                 // broccoli: big head for BROC_T s (picking another one resets it)
        save.stats.broccoliEaten++;
        brocT = BROC_T; sfx.crunch(); buzz(40);
        floats.push({ x: o.x, y: 1.6, z: 0, life: 0.9, text: 'Brokolice!', col: '#a8f08a' });
        for (let i = 0; i < 10; i++) particles.push({ x: o.x, y: 0.6, z: o.z, vx: (Math.random() - 0.5) * 5, vy: 2 + Math.random() * 3, vz: 0, life: 0.5, col: i % 2 ? '#3f8a2c' : '#a8d870' });
        continue;
      }
      save.stats.alcoholHit++;
      drunkT = drunkDur(); // picking another bottle resets the timer
      sfx.drunk(); buzz(40);
      floats.push({ x: o.x, y: 1.6, z: 0, life: 0.9, text: 'Opilost!', col: '#d9a3ff' });
      for (let i = 0; i < 10; i++) particles.push({ x: o.x, y: 0.6, z: o.z, vx: (Math.random() - 0.5) * 5, vy: 2 + Math.random() * 3, vz: 0, life: 0.5, col: i % 2 ? '#b46bff' : '#ffb347' });
      continue;
    }
    if (t.low && player.jumpY > t.h + 0.05) {
      if (!o.jumped) {
        o.jumped = true;
        if (o.type === 'drunk') save.stats.drunksJumped++;
        jumpCombo = Math.min(JUMP_COMBO_MAX, jumpCombo + 1);
        jumpComboT = jumpComboDur();
        const pts = jumpBasePts() * jumpCombo;
        bonusScore += pts;
        score = Math.floor(distance) + likeCount * 100 + bonusScore;
        floats.push({ x: o.x, y: 1.5, z: 0, life: 0.9, text: jumpCombo > 1 ? '+' + pts + ' (×' + jumpCombo + ')' : '+' + pts, col: '#ffe36a' });
      }
      continue;
    }
    if (o.type === 'oil') {
      // slippery: no crash, but the wheels slide for a while
      if (o.got || o.used) continue;
      o.used = true;
      if (slipT <= 0) { floats.push({ x: player.x, y: 1.6, z: 0, life: 1.0, text: o.banana ? 'Banánová slupka klouže!' : 'Olej! Klouže to!', col: o.banana ? '#ffe36a' : '#9fd3ff' }); if (o.banana) sfx.peel(); else sfx.slip(); buzz(30); }
      if (o.banana) save.stats.bananasHit++; else save.stats.oilsHit++;
      slipT = oilDur(); slipBanana = !!o.banana;
      continue;
    }
    const girl = o.type === 'woman' || o.type === 'womanDog'; // the helmet (and its grace period) never protects against a girl
    if (invulnT > 0 && !girl) continue;
    if (save.shields > 0 && !girl) {
      // helmet: survive one crash, knock the obstacle away
      save.shields--; save.stats.helmetSaves++; persist();
      o.got = true; invulnT = 1.5; shake = 0; jumpCombo = 0; jumpComboT = 0;
      sfx.shield(); buzz(70);
      floats.push({ x: player.x, y: 1.6, z: 0, life: 1.1, text: 'Helma tě zachránila!', col: '#9fe8ff' });
      for (let i = 0; i < 14; i++) particles.push({ x: o.x, y: 0.7, z: o.z, vx: (Math.random() - 0.5) * 7, vy: 2 + Math.random() * 4, vz: 0, life: 0.6, col: i % 2 ? '#9fe8ff' : '#ffffff' });
      continue;
    }
    if (o.type === 'pumpkin') sfx.squash();
    gameOver(crashReason(o));
    break;
  }
  for (const c of likes) {
    if (c.got) continue;
    const hit = c.fly
      ? (Math.hypot(c.x - player.x, c.z - 0.15) < 0.65)
      : (Math.abs(c.z) < 0.9 && Math.abs(c.x - player.x) < 0.55 && player.jumpY < 1.3);
    if (hit) {
      c.got = true; likeCount++; save.stats.totalLikes++; sfx.like();
      if (battery > BATT_OVERCHARGE) {
        bonusScore += 100;
        floats.push({ x: c.x, y: 1.45, z: 0, life: 0.75, text: '+200', col: '#38f6ff' });
      }
      score = Math.floor(distance) + likeCount * 100 + bonusScore;
      const py = c.fly ? c.fy : 0.8;
      for (let i = 0; i < 6; i++) particles.push({
        x: c.x, y: py, z: Math.max(0, c.z),
        vx: (Math.random() - 0.5) * 5, vy: 1.6 + Math.random() * 2.6, vz: 0,
        life: 0.42, col: c.fly ? (i % 3 === 0 ? '#ffffff' : (i % 3 === 1 ? '#ff70c8' : '#ffe066')) : '#ffe066',
        sparkle: !!c.fly
      });
    }
  }

  for (const e of energies) {
    if (e.got) continue;
    if (Math.abs(e.z) < 0.9 && Math.abs(e.x - player.x) < 0.6 && player.jumpY < 1.6) {
      e.got = true;
      if (e.viral) {
        viralT = viralDur();
        sfx.viral(); buzz(35);
        floats.push({ x: e.x, y: 1.6, z: 0, life: 1.0, text: 'VIRÁL!', col: '#ff70c8' });
        for (let i = 0; i < 14; i++) particles.push({
          x: e.x, y: 0.9, z: e.z, vx: (Math.random() - 0.5) * 6, vy: 1.8 + Math.random() * 3.2, vz: 0,
          life: 0.55, col: i % 3 === 0 ? '#ffffff' : (i % 3 === 1 ? '#ff55b8' : '#ffe066'), sparkle: true
        });
      } else if (e.helmet) {
        save.shields++; save.stats.helmets++; persist();
        sfx.shield(); buzz(45);
        floats.push({ x: e.x, y: 1.6, z: 0, life: 1.0, text: '+1 Helma!', col: '#9fe8ff' });
        for (let i = 0; i < 14; i++) particles.push({ x: e.x, y: 0.9, z: e.z, vx: (Math.random() - 0.5) * 6, vy: 2 + Math.random() * 3.5, vz: 0, life: 0.55, col: i % 2 ? '#9fe8ff' : '#ffd23f' });
      } else {
        const charge = ENERGY_CHARGE + 4 * save.charge;
        const prevBatt = battery;
        let newBattery;
        if (battery < BATT_OVERCHARGE) {
          const toFull = BATT_OVERCHARGE - battery;
          if (charge <= toFull) newBattery = battery + charge;
          else {
            const overflow = charge - toFull;
            const overAdd = Math.min(18, overflow * 0.65);
            newBattery = BATT_OVERCHARGE + overAdd;
          }
        } else {
          const overAdd = Math.min(18, charge * 0.65);
          newBattery = battery + overAdd;
        }
        save.m[2].p++; save.stats.batteries++;
        if (newBattery > battMax()) {
          if (save.coolants > 0) {
            save.coolants--; persist();
            battery = 90; overK = 0;
            sfx.shield(); buzz(60);
            floats.push({ x: player.x, y: 1.6, z: 0, life: 1.15, text: 'Patrona schladila baterii!', col: '#80ecff' });
            for (let i = 0; i < 16; i++) particles.push({
              x: player.x + (Math.random() - 0.5) * 0.4, y: 0.45 + Math.random() * 0.55, z: 0,
              vx: (Math.random() - 0.5) * 6.5, vy: 2.0 + Math.random() * 3.5, vz: (Math.random() - 0.5) * 2.5,
              life: 0.55 + Math.random() * 0.25, col: i % 2 ? '#80ecff' : '#ffffff', sparkle: true
            });
            continue;
          }
          battery = battMax();
          sfx.overheat(); buzz([80, 40, 140]);
          for (let i = 0; i < 24; i++) {
            const smk = i % 3 === 0;
            particles.push({
              x: player.x + (Math.random() - 0.5) * 0.35, y: 0.35 + Math.random() * 0.5, z: 0,
              vx: (Math.random() - 0.5) * (smk ? 2.4 : 6.5), vy: smk ? 1.4 + Math.random() * 1.6 : 2.5 + Math.random() * 4.5, vz: (Math.random() - 0.5) * 3,
              life: smk ? 0.9 + Math.random() * 0.4 : 0.65 + Math.random() * 0.35,
              col: smk ? '#2b2b30' : (i % 2 ? '#ff4b2b' : '#ffd23f'),
              smoke: smk, sparkle: !smk
            });
          }
          gameOver('Baterie vzplanula!');
          break;
        }
        const added = Math.round(newBattery - prevBatt);
        battery = newBattery;
        sfx.energy(); buzz(25);
        if (battery > BATT_CRIT) {
          floats.push({ x: e.x, y: 1.6, z: 0, life: 1.0, text: '+' + added + ' % PŘEBITÍ!', col: '#ff6b4a' });
        } else if (battery > BATT_OVERCHARGE) {
          floats.push({ x: e.x, y: 1.6, z: 0, life: 1.0, text: '+' + added + ' % OVERCHARGE!', col: '#38f6ff' });
        } else {
          floats.push({ x: e.x, y: 1.6, z: 0, life: 0.9, text: '+' + added + ' %' });
        }
        for (let i = 0; i < 10; i++) particles.push({
          x: e.x, y: 0.9, z: e.z, vx: (Math.random() - 0.5) * 5, vy: 2 + Math.random() * 3, vz: 0, life: 0.5,
          col: battery > BATT_CRIT ? (i % 2 ? '#ff4b2b' : '#ffd23f') : (battery > BATT_OVERCHARGE ? (i % 2 ? '#38f6ff' : '#ffffff') : (i % 2 ? '#b6ff4a' : '#fff35a')),
          sparkle: battery > BATT_OVERCHARGE
        });
      }
    }
  }
  energies = energies.filter(e => e.z > -2.2 && !e.got);

  obstacles = obstacles.filter(o => (o.z > -2.5 || (o.dir > 0 && o.z > -9)) && !o.got); // a car from behind waits at z < 0
  likes = likes.filter(c => c.z > -2.2 && !c.got);
}

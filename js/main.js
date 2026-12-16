'use strict';

// ---------- Loop ----------
let last = performance.now();
function frame(now) {
  let dt = (now - last) / 1000; last = now;
  if (dt > 0.05) dt = 0.05;
  if (dt < 0) dt = 0;
  // substeps for stable collisions at high speed
  const steps = 2;
  for (let i = 0; i < steps; i++) update(dt / steps);
  menuK += ((state === STATE.START ? 1 : 0) - menuK) * Math.min(1, dt * 7);
  render();
  bakeWarm(state !== STATE.PLAY || countdown > 0 ? 5 : 0.5); // pre-bake sprites in the menu (mid-game at most one small job per frame) - bake.js
  requestAnimationFrame(frame);
}
reset();
requestAnimationFrame(frame);


// debug/testing hook
window.__game = {
  get state() { return state; },
  get score() { return score; },
  get coins() { return likeCount; },
  get likes() { return likeCount; },
  get likeList() { return likes.map(c => ({ lane: c.lane, z: c.z })); },
  get energyList() { return energies.map(e => ({ lane: e.lane, z: e.z })); },
  get battery() { return battery; },
  get reason() { return overReason; },
  setBattery(v) { battery = v; },
  addEnergy(lane, z) { energies.push({ lane: lane, x: laneX(lane), z: z, got: false, t: 0 }); },
  get lane() { return player.lane; },
  get x() { return Math.round(player.x*100)/100; },
  get speed() { return speed; },
  get drunk() { return drunkT; },
  forceBroc(t) { brocT = (t === undefined ? BROC_T : t); if (brocT > 0) brocK = 1; },
  get broc() { return brocT; },
  forceDebuff(t) { drunkT = (t === undefined ? DEBUFF_T : t); if (drunkT > 0) drunkK = 1; },
  get obstacles() { return obstacles.map(o => ({ lane: o.lane, z: o.z, type: o.type })); },
  get jumpY() { return player.jumpY; },
  addWoman(lane, z, spr) { obstacles.push({ lane: lane, x: laneX(lane), z: z, type: 'woman', hit: false, spr: spr || (1 + Math.floor(Math.random() * 3)), phWave: Math.random() * Math.PI * 2, phSway: Math.random() * Math.PI * 2 }); },
  clearObstacles() { obstacles = []; },
  get env() { return envAtZ(distance); },
  setEnv(e) { envForce = e || null; },
  jumpMarket(back) { mkNeed(); distance = 6 * (XS_BLOCK_ROWS * 5 + ENV_ROW0) - (back == null ? 55 : back); }
};

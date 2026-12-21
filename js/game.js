'use strict';

const player = { lane: 0, x: 0, fromX: 0, targetX: 0, moveT: 1, jumpY: 0, vy: 0, onGround: true, lean: 0, bob: 0 };
let obstacles = [], likes = [], particles = [];
let distance = 0, likeCount = 0, score = 0, bonusScore = 0;
let speed = 0, baseSpeed = 9, maxSpeed = 26;
let energies = [], floats = [];
let helmetLastCycle = 0;      // last block cycle that spawned a road helmet (0 = none yet; cycle 0 never spawns)
let viralLastBlock = -99, viralCycle = -1, viralCycleCount = 0; // magnet (Virál) spawn cadence
let spawnTimer = 0, rowCount = 0;
let time = 0, overTimer = 0, shake = 0;
let battery = 100, overReason = '';
// alcohol debuff ("Opilost"): picked up by riding over a bottle
const DEBUFF_T = 10;          // seconds
const DEBUFF_SLOW = 0.7;      // forward speed multiplier while active
const DEBUFF_EASE = 0.45;     // s, smooth ease in/out of the slowdown
let drunkT = 0;               // remaining debuff time (s)
let drunkK = 0;
// broccoli debuff (farmers' market, market.js): the rider's head grows big; no swapped controls, no slowdown
const BROC_T = 5;            // seconds
let brocT = 0, brocK = 0;    // remaining time, 0..1 eased size               // 0 = normal, 1 = fully slowed (eased)
// oil stain: lane changes are slow (the wheels slide)
const OIL_T = 2.5;            // seconds
const SLIP_LANE_T = 0.55;     // s per lane change while slipping (normally LANE_CHANGE_T = 0.16)
let slipT = 0;
let slipBanana = false;      // the current slip comes from a banana peel (market), not an oil stain
// Virál power-up (like magnet): pulls nearby likes from all lanes toward the rider
const VIRAL_T = 7.5;          // seconds
let viralT = 0, viralK = 0;   // remaining time, 0..1 eased aura intensity
let invulnT = 0;              // s of invulnerability after a helmet saved the rider
let countdown = 0;            // s left of the 3-2-1 countdown after resuming from pause
let overShown = false, newBest = false;
let likesBanked = 0, distBanked = 0;          // likes of this run already added to the wallet (a revived run must not add them twice)
let menuK = 1;                // 1 = menu camera (world lifted above the buttons), 0 = gameplay

// ---------- Battery tuning ----------
const BATT_DRAIN = 4.3;        // % per second, constant regardless of speed -> ~23 s for a full battery
const ENERGY_CHARGE = 25;      // % restored by one energy pickup
const ENERGY_EVERY = 2;        // an energy pickup after every 2nd obstacle row
const BATT_OVERCHARGE = 100;   // % above which Overcharge activates (+15 % speed, 2x like points)
const BATT_CRIT = 120;         // % above which critical overheat zone starts (2x drain)
const BATT_MAX = 130;          // % above which the battery catches fire
const OVERCHARGE_SPEED = 1.15; // +15 % speed while battery > 100 %
let overK = 0, overSparkT = 0; // eased Overcharge aura intensity + spark/smoke emit timer
// Jump-over combo: jumping over low obstacles awards 50 * combo pts (up to x5 within 6 s)
const JUMP_BASE_PTS = 50, JUMP_COMBO_MAX = 5, JUMP_COMBO_T = 6.0;
let jumpCombo = 0, jumpComboT = 0;
const TURBO_DIST = 150;        // m of invulnerable Overcharge boost from Turbo start
let turboDist = 0;

// Upgrade-derived values (save.* clamped 0..5 in state.js)
function viralDur() { return VIRAL_T + 1.5 * save.viral; }
function battMax() { return BATT_MAX + 3 * save.cool; }
function critDrainMult() { return 1.4 - 0.05 * save.cool; }
function jumpComboDur() { return JUMP_COMBO_T + 0.8 * save.jump; }
function jumpBasePts() { return JUMP_BASE_PTS + 10 * save.jump; }
function oilDur() { return OIL_T * (1 - 0.12 * save.grip); }
function slipLaneT() { return SLIP_LANE_T - 0.054 * save.grip; }
function drunkDur() { return DEBUFF_T - 1.2 * save.sober; }

const DRAW_DIST = 70;
const GRAV = 30, JUMP_V = 8.5; // air time ~0.57 s, peak ~1.2 – clears low barriers (h 0.55)

function reset() {
  player.lane = 0; player.x = 0; player.targetX = 0; player.moveT = 1;
  player.jumpY = 0; player.vy = 0; player.onGround = true; player.lean = 0;
  obstacles = []; likes = []; particles = []; energies = []; floats = [];
  trafficReset(); xsAmbReset();
  distance = 0; likeCount = 0; score = 0; bonusScore = 0; overK = 0; overSparkT = 0; jumpCombo = 0; jumpComboT = 0; turboDist = 0;
  speed = baseSpeed; spawnTimer = 0.8; rowCount = 0;
  overTimer = 0; shake = 0;
  battery = 100; overReason = '';
  drunkT = 0; drunkK = 0; slipT = 0; slipBanana = false; brocT = 0; brocK = 0; viralT = 0; viralK = 0;
  invulnT = 0; countdown = 0; likesBanked = 0; distBanked = 0; helmetLastCycle = 0;
  viralLastBlock = -99; viralCycle = -1; viralCycleCount = 0;
  resetRiderAnim();
}

function bankRunStats() {
  const d = Math.floor(distance);
  if (d > distBanked) { save.stats.totalDist += d - distBanked; distBanked = d; }
  if (d > save.stats.bestDist) save.stats.bestDist = d;
}
function startGame() {
  reset();
  save.stats.runs++;
  if (save.startViral > 0) {
    save.startViral--;
    viralT = viralDur(); viralK = 1;
    floats.push({ x: player.x, y: 1.6, z: 0, life: 1.0, text: 'Startovní VIRÁL!', col: '#ff7ac8' });
  }
  if (save.turbo > 0) {
    save.turbo--;
    turboDist = TURBO_DIST;
    battery = 115; overK = 1;
    floats.push({ x: player.x, y: 1.6, z: 0, life: viralT > 0 ? 1.35 : 1.15, text: 'TURBO START!', col: '#38f6ff' });
  }
  persist();
  prevPassable = null; prevRowDist = 0; state = STATE.PLAY; touch = null; syncUI();
}
function goMenu() { reset(); state = STATE.START; syncUI(); }
function pauseGame() { if (state !== STATE.PLAY) return; state = STATE.PAUSE; touch = null; syncUI(); }
function resumeGame() { if (state !== STATE.PAUSE) return; state = STATE.PLAY; countdown = 1.5; syncUI(); }
// "Jet dál (reklama)" on the game over card: the rider gets up and the run goes on from the same spot (distance, likes, speed, world stay),
// with the 3-2-1 countdown of a resume from pause and the helmet's grace period (invulnT does not tick during the countdown, see update()).
function reviveGame() {
  if (state !== STATE.OVER) return;
  for (let i = obstacles.length - 1; i >= 0; i--) {                 // the obstacle the rider crashed into: knocked away like after a helmet save
    const o = obstacles[i]; if (Math.abs(o.z) > 2.5 || Math.abs(o.x - player.x) > 1.6) continue;
    if (o.type === 'woman' || o.type === 'womanDog') obstacles.splice(i, 1); else o.got = true;   // the grace period never protects against a girl
  }
  if (battery < 50) battery = battery <= 0 ? 100 : 50;               // empty battery: recharge, so the rider does not die again right away
  if (battery > BATT_OVERCHARGE) battery = 80;                       // after battery fire: cool back into the safe normal zone
  player.jumpY = 0; player.vy = 0; player.onGround = true;
  resetRiderAnim();                                                  // upright on the scooter again
  shake = 0; overTimer = 0; overReason = ''; overShown = false; newBest = false; touch = null;
  save.stats.revives++; persist();
  viralT = 0; viralK = 0; for (const c of likes) { c.fly = false; c.trN = 0; }
  jumpCombo = 0; jumpComboT = 0; turboDist = 0;
  invulnT = 1.5;                                                     // same as after a helmet save (logic.js)
  state = STATE.PLAY; countdown = 1.5;                               // same as resumeGame()
  syncUI();
}
function gameOver(reason) {
  state = STATE.OVER; overTimer = 0; overReason = reason || 'Náraz!';
  jumpCombo = 0; jumpComboT = 0; turboDist = 0;
  shake = overReason === 'Došla baterie!' ? 0 : 0.5;
  newBest = score > best && score > 0; overShown = false; touch = null;
  save.likes += likeCount - likesBanked; likesBanked = likeCount;
  bankRunStats();
  save.m[0].p = Math.max(save.m[0].p, Math.floor(distance));
  save.m[1].p = Math.max(save.m[1].p, likeCount);
  persist();
  riderCrashed(shake > 0);
  sfx.crash(); buzz(shake > 0 ? [60, 40, 120] : 80);
  syncUI();
  if (score > best) { best = score; try { localStorage.setItem('scootergame_best', String(best)); } catch (e) {} }
  for (let i = 0; i < 24; i++) {
    particles.push({ x: player.x, y: 0.6 + Math.random(), z: 0, vx: (Math.random() - 0.5) * 6, vy: 3 + Math.random() * 5, vz: (Math.random() - 0.5) * 4, life: 0.8 + Math.random() * 0.5, col: ['#ffcc33', '#ff6644', '#ffffff'][i % 3], screen: true });
  }
}

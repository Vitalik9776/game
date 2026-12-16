'use strict';

const player = { lane: 0, x: 0, fromX: 0, targetX: 0, moveT: 1, jumpY: 0, vy: 0, onGround: true, lean: 0, bob: 0 };
let obstacles = [], likes = [], particles = [];
let distance = 0, likeCount = 0, score = 0;
let speed = 0, baseSpeed = 9, maxSpeed = 26;
let energies = [], floats = [];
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
let invulnT = 0;              // s of invulnerability after a helmet saved the rider
let countdown = 0;            // s left of the 3-2-1 countdown after resuming from pause
let overShown = false, newBest = false;
let menuK = 1;                // 1 = menu camera (world lifted above the buttons), 0 = gameplay

// ---------- Battery tuning ----------
const BATT_DRAIN = 4.3;        // % per second, constant regardless of speed -> ~23 s for a full battery
const ENERGY_CHARGE = 30;      // % restored by one energy pickup
const ENERGY_EVERY = 3;        // an energy pickup after every 3rd obstacle row

const DRAW_DIST = 70;
const GRAV = 30, JUMP_V = 8.5; // air time ~0.57 s, peak ~1.2 – clears low barriers (h 0.55)

function reset() {
  player.lane = 0; player.x = 0; player.targetX = 0; player.moveT = 1;
  player.jumpY = 0; player.vy = 0; player.onGround = true; player.lean = 0;
  obstacles = []; likes = []; particles = []; energies = []; floats = [];
  trafficReset(); xsAmbReset();
  distance = 0; likeCount = 0; score = 0;
  speed = baseSpeed; spawnTimer = 0.8; rowCount = 0;
  overTimer = 0; shake = 0;
  battery = 100; overReason = '';
  drunkT = 0; drunkK = 0; slipT = 0; slipBanana = false; brocT = 0; brocK = 0;
  invulnT = 0; countdown = 0;
  resetRiderAnim();
}

function startGame() { reset(); prevPassable = null; prevRowDist = 0; state = STATE.PLAY; touch = null; syncUI(); }
function goMenu() { reset(); state = STATE.START; syncUI(); }
function pauseGame() { if (state !== STATE.PLAY) return; state = STATE.PAUSE; touch = null; syncUI(); }
function resumeGame() { if (state !== STATE.PAUSE) return; state = STATE.PLAY; countdown = 1.5; syncUI(); }
function gameOver(reason) {
  state = STATE.OVER; overTimer = 0; overReason = reason || 'Náraz!';
  shake = overReason === 'Došla baterie!' ? 0 : 0.5;
  newBest = score > best && score > 0; overShown = false; touch = null;
  save.likes += likeCount;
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

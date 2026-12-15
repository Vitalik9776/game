'use strict';

// ---------- State ----------
const STATE = { START: 0, PLAY: 1, OVER: 2, PAUSE: 3 };
let state = STATE.START;
let best = 0;
try { best = parseInt(localStorage.getItem('scootergame_best') || '0', 10) || 0; } catch (e) { best = 0; }

// ---------- Persistent progress (wallet, upgrades, missions, settings) ----------
const save = { likes: 0, batt: 0, charge: 0, shields: 0, m: [{ l: 0, p: 0 }, { l: 0, p: 0 }, { l: 0, p: 0 }], sound: true, vib: true, music: true };
try {
  const raw = JSON.parse(localStorage.getItem('scootergame_save') || '{}');
  for (const k of ['likes', 'batt', 'charge', 'shields']) if (Number.isFinite(raw[k]) && raw[k] >= 0) save[k] = Math.floor(raw[k]);
  for (const k of ['sound', 'vib', 'music']) if (typeof raw[k] === 'boolean') save[k] = raw[k];
  if (Array.isArray(raw.m)) raw.m.slice(0, 3).forEach((q, i) => { if (q && Number.isFinite(q.l) && Number.isFinite(q.p)) save.m[i] = { l: q.l, p: q.p }; });
  save.batt = Math.min(5, save.batt); save.charge = Math.min(5, save.charge); save.shields = Math.min(3, save.shields);
} catch (e) {}
function persist() { try { localStorage.setItem('scootergame_save', JSON.stringify(save)); } catch (e) {} }

// Missions: three endless tracks, each level raises the target and the reward.
const MISSIONS = [
  { base: 300, text: n => 'Ujeď ' + n + ' m v jedné jízdě' },
  { base: 20, text: n => 'Nasbírej ' + n + ' lajků v jedné jízdě' },
  { base: 8, text: n => 'Seber celkem ' + n + ' powerbank' }
];
function mTarget(i) { return MISSIONS[i].base * (save.m[i].l + 1); }
function mReward(i) { return 40 * (save.m[i].l + 1); }

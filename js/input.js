'use strict';

// ---------- Input ----------
function moveLane(d) {
  if (state !== STATE.PLAY) return;
  if (drunkT > 0) d = -d; // debuff: controls swapped
  const nl = Math.max(-2, Math.min(2, player.lane + d));
  if (nl !== player.lane) {
    player.lane = nl; player.fromX = player.x; player.targetX = laneX(nl); player.moveT = 0;
    player.lean = d;
    riderSwerved();
  }
}
function jump() {
  if (state !== STATE.PLAY) return;
  if (countdown > 0) return;
  if (player.onGround) { player.vy = JUMP_V; player.onGround = false; sfx.jump(); riderJumped(); }
}
// fast landing: swipe down / arrow down while in the air
function drop() {
  if (state !== STATE.PLAY || player.onGround) return;
  player.vy = Math.min(player.vy, -18);
}
function action() {
  if (sheetOpen()) return;
  if (state === STATE.START) startGame();
  else if (state === STATE.OVER) { if (overTimer > 0.6) startGame(); }
  else if (state === STATE.PAUSE) resumeGame();
  else jump();
}

window.addEventListener('keydown', function (e) {
  const k = e.key;
  // a focused menu button handles Space / Enter itself (keyboard navigation of the menus)
  if ((k === ' ' || k === 'Enter') && state !== STATE.PLAY && e.target && e.target.tagName === 'BUTTON') return;
  if (['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown', ' ', 'Spacebar', 'Enter'].includes(k)) e.preventDefault();
  if (e.repeat) { if (k === ' ' || k === 'Enter') return; }
  if (k === 'Escape' || k === 'p' || k === 'P') {
    if (sheetOpen()) closeSheet();
    else if (state === STATE.PLAY) pauseGame();
    else if (state === STATE.PAUSE) resumeGame();
    return;
  }
  if (k === 'ArrowDown' || k === 's' || k === 'S') drop();
  else if (k === 'ArrowLeft' || k === 'a' || k === 'A') moveLane(-1);
  else if (k === 'ArrowRight' || k === 'd' || k === 'D') moveLane(1);
  else if (k === 'ArrowUp' || k === 'w' || k === 'W') { if (state === STATE.PLAY) jump(); else action(); }
  else if (k === ' ' || k === 'Spacebar') action();
  else if (k === 'Enter') { if (state !== STATE.PLAY) action(); }
});

// ---------- Touch / pointer controls ----------
// Swipe left/right = change lane, swipe up = jump, swipe down = fast landing.
// One finger can chain swipes without lifting (a repeat in the same direction needs a longer move,
// so one long swipe does not skip several lanes). A short tap also works:
// left / right third of the screen = change lane, middle = jump.
let touch = null;
function swipeTh() { return Math.max(18, Math.min(W, H) * 0.045); }
canvas.addEventListener('pointerdown', function (e) {
  e.preventDefault();
  if (state !== STATE.PLAY || touch) return;
  touch = { id: e.pointerId, x: e.clientX, y: e.clientY, t: performance.now(), swiped: false, dir: '' };
  try { canvas.setPointerCapture(e.pointerId); } catch (err) {}
});
canvas.addEventListener('pointermove', function (e) {
  if (!touch || e.pointerId !== touch.id || state !== STATE.PLAY) return;
  const dx = e.clientX - touch.x, dy = e.clientY - touch.y;
  const dir = Math.abs(dx) > Math.abs(dy) ? (dx > 0 ? 'r' : 'l') : (dy < 0 ? 'u' : 'd');
  const th = swipeTh() * (dir === touch.dir ? 4 : 1);
  if (Math.max(Math.abs(dx), Math.abs(dy)) < th) return;
  if (dir === 'l') moveLane(-1); else if (dir === 'r') moveLane(1); else if (dir === 'u') jump(); else drop();
  touch.swiped = true; touch.dir = dir; touch.x = e.clientX; touch.y = e.clientY;
});
canvas.addEventListener('pointerup', function (e) {
  if (!touch || e.pointerId !== touch.id) return;
  if (!touch.swiped && state === STATE.PLAY && performance.now() - touch.t < 300) {
    if (e.clientX < W * 0.36) moveLane(-1);
    else if (e.clientX > W * 0.64) moveLane(1);
    else jump();
  }
  touch = null;
});
canvas.addEventListener('pointercancel', function () { touch = null; });
canvas.addEventListener('contextmenu', function (e) { e.preventDefault(); });
document.addEventListener('gesturestart', function (e) { e.preventDefault(); }); // iOS pinch zoom
document.addEventListener('visibilitychange', function () { if (document.hidden) pauseGame(); });

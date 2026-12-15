'use strict';

// ---------- Rider character (vector cartoon, seen from behind) ----------
// Drawn from shapes instead of a picture, so the parts can move on their own: the torso and head
// lean into turns, one leg pushes off the road, the knees bend in the air and the curls bounce.
// Units: 1 = one world unit at the rider's depth; origin = the point where the wheel touches the road.
const INK = '#1b1233';
const C_SKIN = '#f0c09a', C_HOOD = '#c3c6ce', C_HOOD_DARK = '#a4a8b3', C_JEANS = '#2c4a7c', C_RED = '#e23b3b';
const C_HAIR = '#8a4a1c', C_HAIR_LIGHT = '#b96d2b', C_HAIR_DARK = '#5e2f10';
// curly top: x, y (relative to the middle of the mop), radius
const CURLS = [
  [-0.13, -0.21, 0.065], [0, -0.24, 0.075], [0.13, -0.21, 0.065],
  [-0.17, -0.10, 0.075], [-0.06, -0.15, 0.085], [0.07, -0.15, 0.085], [0.17, -0.10, 0.075],
  [-0.21, -0.02, 0.06], [-0.11, -0.05, 0.08], [0, -0.07, 0.09], [0.11, -0.05, 0.08], [0.21, -0.02, 0.06],
  [-0.05, 0.01, 0.07], [0.06, 0.01, 0.07]
];

function inkFill(col) {
  ctx.fillStyle = col; ctx.fill();
  ctx.strokeStyle = INK; ctx.lineWidth = 0.028; ctx.lineJoin = 'round'; ctx.stroke();
}
// thick rounded limb with an ink outline
function limb(pts, w, col) {
  ctx.lineCap = 'round'; ctx.lineJoin = 'round';
  ctx.beginPath(); ctx.moveTo(pts[0][0], pts[0][1]);
  for (let i = 1; i < pts.length; i++) ctx.lineTo(pts[i][0], pts[i][1]);
  ctx.strokeStyle = INK; ctx.lineWidth = w + 0.05; ctx.stroke();
  ctx.strokeStyle = col; ctx.lineWidth = w; ctx.stroke();
}
function shoe(a) {
  rr(a[0] - 0.085, a[1] - 0.02, 0.17, 0.11, 0.04); inkFill('#f6f6f2');
  ctx.fillStyle = C_RED; ctx.fillRect(a[0] - 0.07, a[1] + 0.052, 0.14, 0.024);
}

// pose: lean (rad-ish, + = right), kick 0..1 (leg pushing off the road), air 0..1 (knees bent), hair (bounce offset)
function drawRiderFigure(u, pose) {
  const a = pose.lean * 0.45, air = pose.air, k = pose.kick;
  const hipY = -0.95 + 0.1 * air;
  const ca = Math.cos(a), sa = Math.sin(a);
  const T = (x, y) => [x * ca - (y + 0.95) * sa, hipY + x * sa + (y + 0.95) * ca]; // torso point -> figure space

  ctx.save();
  ctx.scale(u, u);

  // handlebar and stem (in front of the rider, so they are drawn first)
  limb([[0, -0.3], [0, -1.2]], 0.05, '#3a3f4a');
  limb([[-0.33, -1.2], [0.33, -1.2]], 0.055, '#3a3f4a');
  limb([[-0.34, -1.2], [-0.26, -1.2]], 0.07, '#ff3d8b');
  limb([[0.26, -1.2], [0.34, -1.2]], 0.07, '#ff3d8b');

  // arms reach from the (leaning) shoulders to the grips
  for (const s of [-1, 1]) {
    const sh = T(s * 0.23, -1.46), grip = [s * 0.3, -1.2];
    limb([sh, [(sh[0] + grip[0]) / 2 + s * 0.05, (sh[1] + grip[1]) / 2 + 0.02], grip], 0.11, C_HOOD);
    ctx.beginPath(); ctx.arc(grip[0], grip[1], 0.055, 0, Math.PI * 2); inkFill(C_SKIN);
  }

  // rear wheel and deck
  rr(-0.05, -0.27, 0.1, 0.27, 0.045); inkFill('#22242b');
  ctx.fillStyle = '#7d8594'; ctx.fillRect(-0.018, -0.17, 0.036, 0.07);
  rr(-0.12, -0.34, 0.24, 0.08, 0.03); inkFill('#4b5261');

  // legs: the left one stays on the deck, the right one pushes off the road
  const ankleL = [-0.06, -0.4], ankleR = [0.06 + 0.17 * k, -0.4 + 0.33 * k];
  const kneeL = [-0.11 - 0.07 * air, (hipY + ankleL[1]) / 2];
  const kneeR = [0.11 + 0.07 * air + 0.1 * k, (hipY + ankleR[1]) / 2 - 0.03 * k];
  limb([[-0.09, hipY], kneeL, ankleL], 0.15, C_JEANS);
  limb([[0.09, hipY], kneeR, ankleR], 0.15, C_JEANS);
  shoe(ankleL); shoe(ankleR);

  // torso: grey hoodie under a red jacket, leaning around the hips
  ctx.save();
  ctx.translate(0, hipY); ctx.rotate(a); ctx.translate(0, 0.95);
  ctx.beginPath();
  ctx.moveTo(-0.19, -0.9); ctx.lineTo(-0.26, -1.42); ctx.quadraticCurveTo(-0.26, -1.54, -0.12, -1.55);
  ctx.lineTo(0.12, -1.55); ctx.quadraticCurveTo(0.26, -1.54, 0.26, -1.42); ctx.lineTo(0.19, -0.9);
  ctx.quadraticCurveTo(0, -0.86, -0.19, -0.9); ctx.closePath();
  inkFill(C_HOOD);
  ctx.save(); ctx.clip();
  ctx.fillStyle = C_RED; ctx.fillRect(-0.3, -1.6, 0.1, 0.8); ctx.fillRect(0.2, -1.6, 0.1, 0.8);
  ctx.fillStyle = '#ffffff'; ctx.fillRect(-0.2, -1.6, 0.014, 0.8); ctx.fillRect(0.186, -1.6, 0.014, 0.8);
  ctx.fillStyle = 'rgba(0,0,0,0.14)'; ctx.fillRect(-0.3, -0.98, 0.6, 0.12);
  ctx.restore();
  // lightning bolt print on the back
  ctx.beginPath();
  ctx.moveTo(0.03, -1.3); ctx.lineTo(-0.07, -1.15); ctx.lineTo(-0.01, -1.15); ctx.lineTo(-0.04, -1.03);
  ctx.lineTo(0.07, -1.2); ctx.lineTo(0.01, -1.2); ctx.closePath();
  ctx.fillStyle = '#ffd23f'; ctx.fill(); ctx.strokeStyle = INK; ctx.lineWidth = 0.016; ctx.stroke();
  // hood lying on the shoulders
  ctx.beginPath(); ctx.ellipse(0, -1.47, 0.17, 0.11, 0, 0, Math.PI * 2); inkFill(C_HOOD_DARK);

  // head tilts a little further than the torso
  ctx.translate(0, -1.55); ctx.rotate(a * 0.5); ctx.translate(0, 1.55);
  ctx.fillStyle = C_SKIN; ctx.fillRect(-0.05, -1.62, 0.1, 0.1);
  for (const s of [-1, 1]) { ctx.beginPath(); ctx.arc(s * 0.155, -1.7, 0.035, 0, Math.PI * 2); inkFill(C_SKIN); }
  ctx.beginPath(); ctx.arc(0, -1.71, 0.155, 0, Math.PI * 2); inkFill(C_SKIN);
  // faded sides and back: dark at the hairline, fading to skin at the neck
  ctx.save(); ctx.clip();
  const fade = ctx.createLinearGradient(0, -1.82, 0, -1.6);
  fade.addColorStop(0, 'rgba(70,40,22,0.8)'); fade.addColorStop(1, 'rgba(70,40,22,0)');
  ctx.fillStyle = fade; ctx.fillRect(-0.2, -1.9, 0.4, 0.34);
  ctx.restore();
  // curly top
  const hx = 0, hy = -1.8 + pose.hair;
  ctx.beginPath();
  for (const c of CURLS) { ctx.moveTo(hx + c[0] + c[2] + 0.025, hy + c[1]); ctx.arc(hx + c[0], hy + c[1], c[2] + 0.025, 0, Math.PI * 2); }
  ctx.fillStyle = INK; ctx.fill();
  ctx.beginPath();
  for (const c of CURLS) { ctx.moveTo(hx + c[0] + c[2], hy + c[1]); ctx.arc(hx + c[0], hy + c[1], c[2], 0, Math.PI * 2); }
  ctx.fillStyle = C_HAIR; ctx.fill();
  ctx.fillStyle = C_HAIR_LIGHT;
  for (const c of CURLS) { ctx.beginPath(); ctx.arc(hx + c[0] - 0.018, hy + c[1] - 0.02, c[2] * 0.55, 0, Math.PI * 2); ctx.fill(); }
  ctx.strokeStyle = C_HAIR_DARK; ctx.lineWidth = 0.014; ctx.lineCap = 'round';
  for (let i = 0; i < CURLS.length; i++) {
    const c = CURLS[i];
    ctx.beginPath(); ctx.arc(hx + c[0], hy + c[1], c[2] * 0.5, i * 1.3, i * 1.3 + 3.6); ctx.stroke();
  }
  ctx.restore();

  ctx.restore();
}

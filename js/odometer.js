'use strict';

// ---------- Odometer under "Lajky": a mechanical car-style drum counter of the driven metres ----------
// Scale: 1 world unit = 1 m (the rider is ~1.75 u tall, a lane is 1.4 u; speed 9-26 u/s = 32-94 km/h), so the odometer shows
// Math.floor(distance) - the same metres that make up the base of the score. 5 wheels = 00000-99999 m, then it wraps like a real one.
// Drawing is 7 drawImage calls per frame: the bezel / window / "m" label, one slice of a pre-rendered digit strip per wheel and the
// cylinder shading over all wheels. All three sprites are baked once per screen size (bake.js, pre-warmed in the menu).
const ODO_N = 5;          // number of digit wheels
const ODO_ROLL = 0.35;    // the units wheel rolls into the next digit during the last 35 % of each metre; a carry rides on that roll
const ODO_INK = { w: ['#17191d', '#f1efe6'], r: ['#a8231b', '#fff6ee'] };   // [drum, digit]: white-on-black wheels, white-on-red last one

function odoGeom() {
  const s = ui();
  const cw = 15.5 * s, ch = 23 * s, gap = 1.7 * s, pad = 3.6 * s;
  const ww = ODO_N * cw + (ODO_N - 1) * gap;
  const fw = ww + 2 * pad, fh = ch + 2 * pad, uw = 20 * s;
  const bh = Math.max(24, Math.round(24 * s));
  const by = Math.max(10, 26 - bh / 2);
  const row2Y = Math.max(60, by + bh + 22 * s);
  // right-aligned flush with #btnPause (right: 10 px), level with the Skóre row on the left
  return { s, cw, ch, gap, pad, ww, fw, fh, x: W - 10 - (fw + uw), y: row2Y - fh / 2, uw, key: s.toFixed(3) };
}

// wheel positions (0..10, fractional = between two digits), index 0 = units. A higher wheel turns only while every lower one goes 9 -> 0.
function odoPositions(d) {
  const m = Math.max(0, d), n = Math.floor(m), f = m - n;
  const r = f > 1 - ODO_ROLL ? (f - (1 - ODO_ROLL)) / ODO_ROLL : 0;
  let carry = r * r * (3 - 2 * r);   // smoothstep: the drum starts and settles softly
  const pos = [];
  for (let i = 0, v = n; i < ODO_N; i++, v = Math.floor(v / 10)) {
    const dg = v % 10;
    pos.push(dg + carry);
    if (dg !== 9) carry = 0;
  }
  return pos;
}

function odoFrameLive(g) {
  const s = g.s, r = 4.5 * s;
  ctx.fillStyle = 'rgba(0,0,0,0.45)'; rr(-0.5 * s, 1.6 * s, g.fw + s, g.fh + s, r); ctx.fill();          // drop shadow
  let gr = ctx.createLinearGradient(0, 0, 0, g.fh);                                                    // brushed metal bezel
  gr.addColorStop(0, '#a3a9b1'); gr.addColorStop(0.45, '#5a6068'); gr.addColorStop(1, '#25282d');
  ctx.fillStyle = gr; rr(0, 0, g.fw, g.fh, r); ctx.fill();
  ctx.strokeStyle = 'rgba(255,255,255,0.35)'; ctx.lineWidth = 0.8 * s; rr(0.5 * s, 0.5 * s, g.fw - s, g.fh - s, r); ctx.stroke();
  const ip = g.pad * 0.5;                                                                             // recessed inner lip
  gr = ctx.createLinearGradient(0, ip, 0, g.fh - ip);
  gr.addColorStop(0, '#08090b'); gr.addColorStop(1, '#3b3f46');
  ctx.fillStyle = gr; rr(ip, ip, g.fw - 2 * ip, g.fh - 2 * ip, r * 0.7); ctx.fill();
  ctx.fillStyle = '#040405'; rr(g.pad - 0.7 * s, g.pad - 0.7 * s, g.ww + 1.4 * s, g.ch + 1.4 * s, 1.6 * s); ctx.fill();   // drum window
  text('m', g.fw + 5 * s, g.fh / 2 + 0.5 * s, 17 * s, '#e9e6dc', 'left');                              // unit label
}
function odoStripLive(g, ink) {                                                                       // digits 0 1 ... 9 0 stacked
  const c = ODO_INK[ink];
  ctx.fillStyle = c[0]; ctx.fillRect(0, 0, g.cw, 11 * g.ch);
  ctx.font = '700 ' + (g.ch * 0.8) + 'px ' + FONT; ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
  ctx.fillStyle = c[1];
  for (let i = 0; i <= 10; i++) ctx.fillText(String(i % 10), g.cw / 2, (i + 0.54) * g.ch);
}
function odoShadeLive(g) {                                                                            // curved-drum shading + glass glint
  const gr = ctx.createLinearGradient(0, 0, 0, g.ch);
  gr.addColorStop(0, 'rgba(0,0,0,0.88)'); gr.addColorStop(0.2, 'rgba(0,0,0,0.35)'); gr.addColorStop(0.36, 'rgba(255,255,255,0.10)');
  gr.addColorStop(0.5, 'rgba(0,0,0,0)'); gr.addColorStop(0.78, 'rgba(0,0,0,0.3)'); gr.addColorStop(1, 'rgba(0,0,0,0.9)');
  ctx.fillStyle = gr;
  for (let i = 0; i < ODO_N; i++) ctx.fillRect(i * (g.cw + g.gap), 0, g.cw, g.ch);
  ctx.fillStyle = 'rgba(255,255,255,0.07)'; ctx.fillRect(0, g.ch * 0.08, g.ww, g.ch * 0.22);
}
function odoSprites() {
  const g = odoGeom(), k = g.key, m = 2 * g.s;
  return {
    g,
    fr: bakeGet('odo:f' + k) || bakeCanvas('odo:f' + k, g.fw + g.uw + m, g.fh + 2 * m, DPR, -m, -m, () => odoFrameLive(g)),
    w: bakeGet('odo:w' + k) || bakeCanvas('odo:w' + k, g.cw, 11 * g.ch, DPR, 0, 0, () => odoStripLive(g, 'w')),
    r: bakeGet('odo:r' + k) || bakeCanvas('odo:r' + k, g.cw, 11 * g.ch, DPR, 0, 0, () => odoStripLive(g, 'r')),
    sh: bakeGet('odo:s' + k) || bakeCanvas('odo:s' + k, g.ww, g.ch, DPR, 0, 0, () => odoShadeLive(g)),
  };
}
function drawOdometer() {
  const S = odoSprites(), g = S.g;
  if (!S.fr || !S.w || !S.r || !S.sh) return;
  ctx.drawImage(S.fr.cv, g.x + S.fr.ox, g.y + S.fr.oy, S.fr.w, S.fr.h);
  const pos = odoPositions(distance), wx = g.x + g.pad, wy = g.y + g.pad;
  const sw = S.w.cv.width, k = S.w.cv.height / (11 * g.ch);                                              // device px per unit of the strip
  for (let i = 0; i < ODO_N; i++) {
    const spr = i === 0 ? S.r : S.w, p = pos[i];
    ctx.drawImage(spr.cv, 0, p * g.ch * k, sw, g.ch * k, wx + (ODO_N - 1 - i) * (g.cw + g.gap), wy, g.cw, g.ch);
  }
  ctx.drawImage(S.sh.cv, wx, wy, g.ww, g.ch);
}

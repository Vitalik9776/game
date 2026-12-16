'use strict';

// ---------- Curving street (visual only: gameplay, lanes and hitboxes stay straight) ----------
// The street bends smoothly left / right: 4 gentle curves in the first cycle, the full schedule (up to blind bends) from block 12 on. OutRun-style, but in world units: every world point (x, z) is drawn at
// x + cvX(z), where cvX(z) is the lateral offset of the street's centre line at depth z relative to the rider's tangent: cvX = double integral of
// the curvature k(s) along the street (s = distance + z; k > 0 bends right, k < 0 left). So the rider and the camera stay upright and
// level, the street under the rider is straight and only the part ahead swings away. Everything that projects through sx() / projW() bends with it
// (strips, kerbs, dashes, houses, stalls, trees, lamps, obstacles, pick-ups, cars); long polygons are subdivided along z (pathWorld), the textured
// ground cache is blitted one scanline at a time with the offset (as it already is for the lateral camera follow).
const CV_B0 = 12;                    // first block of the full curve schedule (blocks are XS_BLOCK_ROWS * 6 = 120 u long, one cross street each at 96..114)
// the first cycle (blocks 0..11) gets 4 gentle curves, left / right pairs inside the 4-block heading groups: block 0 stays straight (the run starts
// straight), 1 left + 2 right, block 3 straight, 4 left + 5 right - all in the first city stretch (the market starts at u 708, inside block 5's cross street)
const CV_FIRST = [1, 2, 4, 5];
const CV_BLK = XS_BLOCK_ROWS * 6;
const CV_U0 = 4, CV_E = 22, CV_H = 40, CV_LEN = CV_U0 + 2 * CV_E + CV_H;   // a curve occupies u = 4..88 of its block (the cross street at 96.. stays straight)
const CV_XIN = ROAD_HALF + SW_W;     // lateral position of the house facades (inner edge of the sidewalks)
const CV_GM = 120;                     // extra ground-cache margin (px) for the bend
// kinds of curve (curvature 1/u, easing length E and hold length H in u; start u0 in the block; 2E + H = 84, for the blind bend 52: an ~85 degree turn): gentle, medium, strong and the BLIND bend (tight, with tall houses on both sides:
// the far road disappears behind the houses on the inside of the turn). Groups of 4 blocks: left, right (blind: left, straight block, right, straight block).
const CV_KINDS = [{ amp: 0.0022, E: 22, H: 40 }, { amp: 0.0034, E: 22, H: 40 }, { amp: 0.0048, E: 22, H: 40 }, { amp: 0.04, E: 8, H: 36, u0: 16, blind: true }];
const CV_SIGN_LEAD = 56;             // the warning sign stands this far (u) before the start of a blind bend
const CV_TALL = 7;                   // houses at least this tall hide the road behind them (their roof is above the line of sight of the camera)
const CV_N1 = 86, CV_N2 = 27, CV_STEP1 = 4, CV_STEP2 = 24, CV_Z0 = -8;  // sample table: z = -8..332 step 4, then step 24 to ~956
const CV = { yaw: 0.2, on: false, armed: false, occ: false, ml: new Float32Array(CV_N1 + CV_N2), mr: new Float32Array(CV_N1 + CV_N2), force: null, c: new Float32Array(CV_N1 + CV_N2), th: new Float32Array(CV_N1 + CV_N2), k: new Float32Array(CV_N1 + CV_N2), sky: 0 };
const cvSm = t => t <= 0 ? 0 : (t >= 1 ? 1 : t * t * (3 - 2 * t));
function cvZ(i) { return i < CV_N1 ? CV_Z0 + i * CV_STEP1 : CV_Z0 + (CV_N1 - 1) * CV_STEP1 + (i - CV_N1 + 1) * CV_STEP2; }
// curve number i (0 = left gentle, 1 = right gentle, 2 = left medium, ...): pairs of opposite curves, so the street's net heading returns to 0
function cvBlock(i) { return i < 6 ? CV_B0 + 4 * (i >> 1) + (i & 1) : CV_B0 + 12 + 2 * (i - 6); }     // i = 6 / 7: the blind bends left / right (blocks 24 / 26)
function cvOfBlock(b) {
  if (b < CV_B0) { const i = CV_FIRST.indexOf(b), K = CV_KINDS[0]; return i < 0 ? null : { amp: K.amp * (i & 1 ? 1 : -1), E: K.E, H: K.H, u0: CV_U0, blind: false }; }
  const j = b - CV_B0;
  const g = j >> 2, ph = j & 3, K = CV_KINDS[g % CV_KINDS.length];
  if (K.blind ? (ph & 1) : ph > 1) return null;
  const s = K.blind ? (ph ? 1 : -1) : (ph ? 1 : -1);
  return { amp: K.amp * s, E: K.E, H: K.H, u0: K.u0 == null ? CV_U0 : K.u0, blind: !!K.blind };
}
function cvTall(row) { const cb = cvOfBlock(Math.floor(row / XS_BLOCK_ROWS)); return !!(cb && cb.blind); }     // rows of a blind bend: tall houses on both sides
function cvK(s) {                                                    // curvature of the scheduled street at world distance s
  const b = Math.floor(s / CV_BLK), cb = cvOfBlock(b); if (!cb) return 0;
  const E = cb.E, H = cb.H, u = s - b * CV_BLK - cb.u0; if (u <= 0 || u >= 2 * E + H) return 0;
  return cb.amp * (u < E ? cvSm(u / E) : (u < E + H ? 1 : cvSm((2 * E + H - u) / E)));
}
function cvPart(u, E, H) {                                           // integral of the unit curve profile (easing E, hold H) from its start to u
  if (u <= 0) return 0;
  const ei = t => E * (t * t * t - t * t * t * t / 2);
  if (u < E) return ei(u / E);
  if (u < E + H) return E / 2 + (u - E);
  const v = Math.min(u - E - H, E); return E / 2 + H + v - ei(v / E);
}
function cvHeading(s) {                                              // accumulated heading (rad) of the street at s, 0 outside the curve groups
  const b = Math.floor(s / CV_BLK); if (b < 0) return 0;
  let th = 0; const g0 = (b >> 2) << 2;                              // groups of 4 blocks (CV_B0 is a multiple of 4)
  for (let q = g0; q <= b; q++) { const cb = cvOfBlock(q); if (!cb) continue; th += cb.amp * (q === b ? cvPart(s - b * CV_BLK - cb.u0, cb.E, cb.H) : cvPart(1e9, cb.E, cb.H)); }
  return th;
}
// called once per frame before drawing: fills the offset table for z = -8..956 ahead of the rider and the horizon (sky) shift
function curveFrame() {
  const n = CV_N1 + CV_N2, k = CV.k, th = CV.th, c = CV.c; let mx = 0;
  for (let i = 0; i < n; i++) {
    const z = cvZ(i);
    k[i] = CV.force !== null ? CV.force * (1 - cvSm((z - 160) / 160)) : cvK(distance + z);   // a forced constant curve fades out beyond ~160 u
    if (Math.abs(k[i]) > mx) mx = Math.abs(k[i]);
  }
  CV.on = mx > 1e-7; CV.armed = CV.force !== null || distance > CV_FIRST[0] * CV_BLK - 200;   // armed: from shortly before the first curve on, the ground cache keeps its wider margin
  if (!CV.on) { CV.sky = 0; CV.occ = false; return; }
  const i0 = Math.round(-CV_Z0 / CV_STEP1);                          // sample at z = 0
  th[i0] = 0; c[i0] = 0;
  for (let i = i0; i < n - 1; i++) { const h = cvZ(i + 1) - cvZ(i); th[i + 1] = th[i] + 0.5 * (k[i] + k[i + 1]) * h; c[i + 1] = c[i] + 0.5 * (th[i] + th[i + 1]) * h; }
  for (let i = i0; i > 0; i--) { const h = cvZ(i - 1) - cvZ(i); th[i - 1] = th[i] + 0.5 * (k[i] + k[i - 1]) * h; c[i - 1] = c[i] + 0.5 * (th[i] + th[i - 1]) * h; }
  if (CV.yaw) { const a = -CV.yaw * th[Math.round((36 - CV_Z0) / CV_STEP1)]; for (let i = 0; i < n; i++) c[i] += a * cvZ(i); }   // look-ahead pan (camera yaw, no roll): the view turns towards the bend, the rider stays put
  let hd = CV.force !== null ? CV.force * 45 : cvHeading(distance);
  hd = 0.5 * Math.tanh(hd / 0.5);                                    // soft limit: a 55 degree turn must not carry the sun off the screen
  CV.sky = -hd * scaleX * F_PROJ;                                    // distant things (sun, skyline) swing the other way as the rider turns
  cvOccFrame();
}
// ---------- Inner-house occlusion ----------
// Everything that stands on the street (cars, obstacles, pick-ups, lamps, trees, signs, traffic lights) is drawn after the houses, in front of them. Where
// the street bends, the houses on the inside of the turn must hide what is around the corner: an object at depth z is hidden by the facade of any house nearer than z
// whose screen position lies beyond the object. So per frame the table CV.ml / CV.mr holds, for every depth sample, the running maximum (left facade) / minimum (right
// facade) of the facade's screen x over all nearer tall houses (the silhouette of the inner corner); cvClip() clips an object to the free part of the screen.
function cvOccFrame() {
  const n = CV_N1 + CV_N2, cl = player.x * follow, sc = scaleX * F_PROJ; let ml = -1e5, mr = 1e5, any = false;
  for (let i = 0; i < n; i++) {
    const z = cvZ(i);
    if (z > -3 && z < 345) {
      const Z = Math.max(NEAR, z + K_CAM), row = Math.floor((distance + z) / 6);
      if (!xsGapRow(row) && envOfRow(row) !== 'market') {
        if (cityH(row * 2 + 1000) >= CV_TALL) { const x = vpX + (-CV_XIN + CV.c[i] - cl) * sc / Z; if (x > ml) ml = x; }
        if (cityH(row * 2 + 1001) >= CV_TALL) { const x = vpX + (CV_XIN + CV.c[i] - cl) * sc / Z; if (x < mr) mr = x; }
      }
    }
    CV.ml[i] = ml; CV.mr[i] = mr;
  }
  // the occluders only matter once a silhouette has moved over the road: check that the running extremes reach the road's edge somewhere
  CV.occ = false;
  for (let i = 0; i < n && !CV.occ; i++) { const z = cvZ(i); if (z > 0 && z < 100) { const Z = z + K_CAM; if (CV.ml[i] > vpX + (-ROAD_HALF - cl) * sc / Z - 40 || CV.mr[i] < vpX + (ROAD_HALF - cl) * sc / Z + 40) CV.occ = true; } }
}
function cvOccAt(a, z) {
  let f; if (z <= CV_Z0) f = 0; else if (z < 332) f = (z - CV_Z0) / CV_STEP1; else f = CV_N1 - 1 + (z - 332) / CV_STEP2;
  if (f >= CV_N1 + CV_N2 - 1) return a[CV_N1 + CV_N2 - 1];
  const i = f | 0, t = f - i; return a[i] + (a[i + 1] - a[i]) * t;
}
// draw fn() (an object centred at world x, depth z, half-width hw) only where the houses on the inside of the bend do not hide it
function cvClip(x, z, hw, fn) {
  if (!CV.on || !CV.occ || z < 1) { fn(); return; }
  const l = cvOccAt(CV.ml, z), r = cvOccAt(CV.mr, z), w = hw * scaleX * F_PROJ / Math.max(NEAR, z + K_CAM), c = sx(x, z);
  if (c - w >= l && c + w <= r) { fn(); return; }
  if (c + w <= l || c - w >= r) return;                              // completely behind the corner
  ctx.save(); ctx.beginPath(); ctx.rect(l, -200, r - l, H + 400); ctx.clip(); fn(); ctx.restore();
}
function cvX(z) {                                                    // lateral offset of the street centre line at depth z (world units)
  if (!CV.on) return 0;
  let f;
  if (z <= CV_Z0) f = 0; else if (z < 332) f = (z - CV_Z0) / CV_STEP1; else f = CV_N1 - 1 + (z - 332) / CV_STEP2;
  if (f >= CV_N1 + CV_N2 - 1) return CV.c[CV_N1 + CV_N2 - 1];
  const i = f | 0, t = f - i; return CV.c[i] + (CV.c[i + 1] - CV.c[i]) * t;
}
// subdivide the edges of a world polygon along z (geometric steps in depth) so a long strip follows the bend
function cvSubdiv(pts) {
  const out = [], n = pts.length;
  for (let i = 0; i < n; i++) {
    const a = pts[i], b = pts[(i + 1) % n]; out.push(a);
    const d0 = camDepth(a[2], 0), d1 = camDepth(b[2], 0);
    if (Math.abs(b[2] - a[2]) < 1.5) continue;
    const lo = Math.max(NEAR, Math.min(d0, d1)), hi = Math.max(d0, d1), m = Math.min(90, Math.ceil(Math.log(hi / lo) / 0.07), Math.ceil((hi - lo) / 3));
    if (m < 2) continue;
    for (let j = 1; j < m; j++) {
      const dj = d0 < d1 ? lo * Math.pow(hi / lo, j / m) : hi / Math.pow(hi / lo, j / m), t = (dj - d0) / (d1 - d0);
      out.push([a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]);
    }
  }
  return out;
}

// ---------- Warning sign + chevron boards (pre-rendered sprites; no text, no logos) ----------
// A red-bordered warning triangle with a bend arrow stands on the right-hand pavement CV_SIGN_LEAD u before every blind bend; chevron boards (yellow, black chevrons)
// stand on the outer pavement along the bend. They are baked once (cvSprites(), warmed up in the menu by bakeWarm) in 4 mip levels so far signs do not shimmer.
const CV_SIGN_X = 3.25, CV_SPX = 200;
let CV_SPR = null;
function cvSignItems(z0, z1) {                                       // signs / chevrons whose z (relative to the rider) lies in [z0, z1]
  const out = [], b0 = Math.floor((distance + z0) / CV_BLK) - 1, b1 = Math.floor((distance + z1) / CV_BLK) + 2;
  for (let b = b0; b <= b1; b++) {
    const cb = cvOfBlock(b); if (!cb || !cb.blind) continue;
    const dir = cb.amp < 0 ? -1 : 1, s0 = b * CV_BLK + cb.u0;
    let z = s0 - CV_SIGN_LEAD - distance;
    if (z >= z0 && z <= z1) out.push({ type: 'sign', dir, x: CV_SIGN_X, z });
    for (let s = Math.ceil((s0 + cb.E - 4) / 6) * 6 + 0.4; s < s0 + cb.E + cb.H + 6; s += 12) {      // on the row borders (lamps stand in the middle of the rows)
      z = s - distance; if (z >= z0 && z <= z1) out.push({ type: 'chev', dir, x: -dir * CV_SIGN_X, z });
    }
  }
  return out;
}
function cvSprites() {
  if (CV_SPR) return CV_SPR;
  CV_SPR = [cvMakeSign(-1), cvMakeSign(1), cvMakeChev(-1), cvMakeChev(1)].map(spr => {
    const lv = [spr];
    for (let j = 1; j < 4; j++) {                                    // mip levels, each half the size of the previous one
      const p = lv[j - 1], cv = makeCanvas(Math.max(1, Math.round(p.cv.width / 2)), Math.max(1, Math.round(p.cv.height / 2))), c = cv.getContext('2d');
      c.imageSmoothingQuality = 'high'; c.drawImage(p.cv, 0, 0, cv.width, cv.height);
      lv.push({ cv, ax: p.ax / 2, ay: p.ay / 2 });
    }
    return lv;
  });
  return CV_SPR;
}
function cvTri(c, cx, cy, R) { c.beginPath(); for (let k = 0; k < 3; k++) { const a = -Math.PI / 2 + k * 2 * Math.PI / 3, x = cx + R * Math.cos(a), y = cy + R * Math.sin(a); if (k) c.lineTo(x, y); else c.moveTo(x, y); } c.closePath(); }
function cvMakeSign(dir) {                                           // dir -1: dangerous bend to the left, 1: to the right
  const w = 300, h = 640, ax = 150, ay = 620, cv = makeCanvas(w, h), c = cv.getContext('2d');
  if (dir > 0) { c.translate(w, 0); c.scale(-1, 1); }
  c.fillStyle = 'rgba(0,0,0,0.22)'; c.beginPath(); c.ellipse(ax + 16, ay + 2, 48, 10, 0, 0, Math.PI * 2); c.fill();
  const pg = c.createLinearGradient(ax - 7, 0, ax + 7, 0); pg.addColorStop(0, '#d5d8dc'); pg.addColorStop(0.5, '#9ea3a9'); pg.addColorStop(1, '#6d7278');
  c.fillStyle = pg; c.fillRect(ax - 7, 330, 14, ay - 330 + 2);
  c.fillStyle = '#5f646a'; c.fillRect(ax - 11, ay - 4, 22, 6);
  const cy = 268;
  c.lineJoin = 'round';
  c.save(); c.translate(6, 7); c.fillStyle = c.strokeStyle = 'rgba(0,0,0,0.22)'; c.lineWidth = 30; cvTri(c, ax, cy, 128); c.fill(); c.stroke(); c.restore();
  c.fillStyle = c.strokeStyle = '#d6221d'; c.lineWidth = 30; cvTri(c, ax, cy, 128); c.fill(); c.stroke();
  c.fillStyle = c.strokeStyle = '#fefefc'; c.lineWidth = 16; cvTri(c, ax, cy, 106); c.fill(); c.stroke();
  // bend arrow: stem from the bottom, curving to the left, arrow head
  c.save(); c.translate(ax, cy + 12); c.scale(0.9, 0.9);
  c.strokeStyle = c.fillStyle = '#16161a'; c.lineWidth = 15; c.lineCap = 'butt'; c.lineJoin = 'round';
  c.beginPath(); c.moveTo(14, 50); c.lineTo(14, 10); c.quadraticCurveTo(14, -17, -14, -31); c.stroke();
  const dx = -0.92, dy = -0.40, ex = -14, ey = -31, nx = -dy, ny = dx;     // head: tip ahead of the stem end
  c.beginPath(); c.moveTo(ex + dx * 24, ey + dy * 24); c.lineTo(ex + nx * 21, ey + ny * 21); c.lineTo(ex - nx * 21, ey - ny * 21); c.closePath(); c.fill();
  c.restore();
  return { cv, ax, ay };
}
function cvMakeChev(dir) {                                           // yellow board with two black chevrons pointing in the direction of the bend
  const w = 220, h = 420, ax = 110, ay = 400, cv = makeCanvas(w, h), c = cv.getContext('2d');
  if (dir > 0) { c.translate(w, 0); c.scale(-1, 1); }
  c.fillStyle = 'rgba(0,0,0,0.2)'; c.beginPath(); c.ellipse(ax + 12, ay + 2, 38, 8, 0, 0, Math.PI * 2); c.fill();
  const pg = c.createLinearGradient(ax - 6, 0, ax + 6, 0); pg.addColorStop(0, '#cfd2d6'); pg.addColorStop(0.5, '#979ca2'); pg.addColorStop(1, '#6a6f75');
  c.fillStyle = pg; c.fillRect(ax - 6, 230, 12, ay - 230 + 2);
  const rrc = (x, y, w2, h2, r) => { c.beginPath(); c.moveTo(x + r, y); c.arcTo(x + w2, y, x + w2, y + h2, r); c.arcTo(x + w2, y + h2, x, y + h2, r); c.arcTo(x, y + h2, x, y, r); c.arcTo(x, y, x + w2, y, r); c.closePath(); };
  c.save(); c.translate(5, 6); c.fillStyle = 'rgba(0,0,0,0.2)'; rrc(ax - 88, 90, 176, 150, 12); c.fill(); c.restore();
  c.fillStyle = '#f4c20d'; rrc(ax - 88, 90, 176, 150, 12); c.fill(); c.lineWidth = 8; c.strokeStyle = '#1c1c1f'; c.stroke();
  c.strokeStyle = '#1c1c1f'; c.lineWidth = 26; c.lineJoin = 'miter'; c.lineCap = 'butt'; c.miterLimit = 6;
  c.beginPath(); c.moveTo(ax + 26, 165 - 46); c.lineTo(ax - 28, 165); c.lineTo(ax + 26, 165 + 46); c.stroke();
  return { cv, ax, ay };
}
function cvDrawSign(it) {
  if (nearD(it.x, 1, it.z) < 0) return;
  const lv = cvSprites()[(it.type === 'sign' ? 0 : 2) + (it.dir > 0 ? 1 : 0)], u = scaleX * persp(it.z);
  const j = Math.max(0, Math.min(3, Math.floor(Math.log2(CV_SPX / Math.max(1, u * DPR))))), S = lv[j], k = u * DPR / (CV_SPX / (1 << j)) / DPR;   // sprite px -> css px
  ctx.drawImage(S.cv, sx(it.x, it.z) - S.ax * k, projY(it.z, 0) - S.ay * k, S.cv.width * k, S.cv.height * k);
}

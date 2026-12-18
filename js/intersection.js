'use strict';

// ---------- Intersections: a cross street every 20 house rows ----------
// Every XS_BLOCK_ROWS rows of houses (6 world units each) XS_GAP_ROWS rows are left out. Instead of houses and
// trees there is a cross street: carriageway, sidewalks, rounded kerb corners, zebra crossings, a stop line,
// traffic lights, the frontage of the next block and a few extras (see variants). All of it is drawn with the
// existing projection (sx / projY), nothing is pre-rendered per frame and everything is culled by distance.
// Two variants alternate pseudo-randomly (seeded by the intersection index m, so the near and far LOD agree):
// A = simple cross street (2 rows = 12 units, zebras, parked cars), B = wider avenue (3 rows = 18 units, tram tracks, tram).

const XS_BLOCK_ROWS = 20;            // an intersection every 120 world units
const XS_AT = 16;                    // first gap row inside a block (so the first one is 96 units ahead at the start)
const XS_GAP_MAX = 3;                // widest variant (rows)
function xsVariant(m) { return m === 0 ? 'A' : (hsh(m * 25 + 17) < 0.5 ? 'A' : 'B'); } // the first one is always the simple one
function xsGapRows(m) { return xsVariant(m) === 'A' ? 2 : 3; }  // rows left out: cross street width = rows * 6
const XS_SW = 1.5;                   // sidewalk width of the cross street
const XS_RAD = 1.3;                  // kerb corner radius
const XS_XMAX = 60;                  // lateral extent of the cross street surfaces
const XS_ASPHALT = '#4b4c4f', XS_PAVE = '#bab7af';

function xsGapRow(i) { const m = Math.floor(i / XS_BLOCK_ROWS), r = i - m * XS_BLOCK_ROWS; return r >= XS_AT && r < XS_AT + xsGapRows(m); }

// z values are relative to the rider: c0/c1 = building lines (near / far), r0/r1 = kerb lines of the carriageway
function xsMake(m) {
  const w0 = (m * XS_BLOCK_ROWS + XS_AT) * 6;
  const g = xsGapRows(m), c0 = w0 + 0.2 - distance, c1 = w0 + 6 * g - distance;
  return { m, v: xsVariant(m), c0, c1, r0: c0 + XS_SW, r1: c1 - XS_SW, mid: (c0 + c1) / 2 };
}
let XS_LIST = [], xsKey = -1;
function xsFrame() {
  if (xsKey === distance) return;
  xsKey = distance;
  XS_LIST = [];
  const span = 6 * XS_BLOCK_ROWS;
  const mMin = Math.floor((distance - 6 * (XS_AT + XS_GAP_MAX) - 12) / span), mMax = Math.floor((distance + HZ_CITY_FAR) / span) + 1;
  for (let m = mMin; m <= mMax; m++) {
    const q = xsMake(m);
    if (q.c1 > -6 && q.c0 < HZ_CITY_FAR + 10) XS_LIST.push(q);
  }
}
// [za, zb] minus the given gaps
function xsCut(za, zb, gaps) {
  let segs = [[za, zb]];
  for (const [a, b] of gaps) {
    const nxt = [];
    for (const [s0, s1] of segs) {
      if (b <= s0 || a >= s1) { nxt.push([s0, s1]); continue; }
      if (a > s0) nxt.push([s0, a]);
      if (b < s1) nxt.push([b, s1]);
    }
    segs = nxt;
  }
  return segs;
}
function xsMainSegs(za, zb) { xsFrame(); return xsCut(za, zb, XS_LIST.map(q => [q.r0 - XS_RAD, q.r1 + XS_RAD])); }
function xsBuildSegs(za, zb) { xsFrame(); return xsCut(za, zb, XS_LIST.map(q => [q.c0, q.c1])); }
function xsInKerbGap(z) { for (const q of XS_LIST) if (z + 0.04 > q.r0 - XS_RAD && z < q.r1 + XS_RAD) return true; return false; }
function xsDashBlocked(z0, z1) { for (const q of XS_LIST) if (z1 > q.r0 - 6 && z0 < q.r1 + 3.6) return true; return false; }

// ----- ground: cross street carriageway, sidewalks, kerb corners, markings -----
function xsArc(sxn, cx, cz, rad, a0, a1, n) { // points of a circle arc, a in radians, x mirrored by sxn
  const pts = [];
  for (let k = 0; k <= n; k++) { const a = a0 + (a1 - a0) * k / n; pts.push([sxn * (cx + rad * Math.cos(a)), cz + rad * Math.sin(a)]); }
  return pts;
}
// the corner of the sidewalk at (sx*ROAD_HALF, zEdge); near = the corner before the cross street (z < r0)
function xsCornerArc(s, zEdge, near, rad) {
  const cx = ROAD_HALF + XS_RAD, cz = near ? zEdge - XS_RAD : zEdge + XS_RAD;
  // arc from (RH, cz) to (cx, zEdge); in unmirrored x the first point is at angle PI
  return near ? xsArc(s, cx, cz, rad, Math.PI, Math.PI / 2, 8) : xsArc(s, cx, cz, rad, Math.PI, 1.5 * Math.PI, 8);
}
function xsGround() {
  xsFrame();
  const ph = ((distance % GROUND_PERIOD) + GROUND_PERIOD) % GROUND_PERIOD;
  for (const q of XS_LIST) {
    if (q.c1 < -3 || q.c0 > HZ_CITY_FAR) continue;
    const tex = q.r1 <= HZ_TEX_FAR + 10;
    const z0 = Math.max(q.c0, -3), z1 = q.c1;
    // sidewalk strips across the side streets (both sides of the main road)
    for (const s of [-1, 1]) {
      const xa = s < 0 ? -XS_XMAX : ROAD_HALF, xb = s < 0 ? -ROAD_HALF : XS_XMAX;
      for (const [za, zb] of [[q.c0, q.r0], [q.r1, q.c1]]) {
        const a = Math.max(za, -3);
        if (zb <= a) continue;
        if (tex) drawGroundImage(ctx, paveTex, xa, xb, a, zb, 0.12, (xb - xa) / 1.5, 1.5, ph, 1);
        else quad([P(xa, 0.12, a), P(xb, 0.12, a), P(xb, 0.12, zb), P(xa, 0.12, zb)], XS_PAVE);
      }
    }
    // carriageway of the cross street, straight across the main road
    const ra = Math.max(q.r0, -3);
    if (q.r1 > ra) {
      if (tex) drawGroundImage(ctx, asphaltTex, -XS_XMAX, XS_XMAX, ra, q.r1, 0, 2 * XS_XMAX / 2.083, 2.5, ph, 1);
      else quad([P(-XS_XMAX, 0, ra), P(XS_XMAX, 0, ra), P(XS_XMAX, 0, q.r1), P(-XS_XMAX, 0, q.r1)], XS_ASPHALT);
    }
    // rounded sidewalk corners: asphalt fillets between the kerb arc and the square corner
    for (const s of [-1, 1]) {
      for (const near of [true, false]) {
        const zE = near ? q.r0 : q.r1;
        if (zE < -3) continue;
        const arc = xsCornerArc(s, zE, near, XS_RAD);
        const pts = [P(s * ROAD_HALF, 0, zE)].concat(arc.map(p => P(p[0], 0, p[1])));
        if (tex) { // same asphalt texture as the road, clipped to the fillet
          ctx.save(); ctx.beginPath();
          if (pathWorld(ctx, pts)) {
            ctx.clip();
            const xa = s < 0 ? -(ROAD_HALF + XS_RAD) : ROAD_HALF, xb = s < 0 ? -ROAD_HALF : ROAD_HALF + XS_RAD;
            const za = near ? zE - XS_RAD : zE, zb = near ? zE : zE + XS_RAD;
            drawGroundImage(ctx, asphaltTex, xa, xb, Math.max(za, -3), zb, 0, (xb - xa) / 2.083, 2.5, ph, 1, !CV.on);   // already clipped to the fillet (straight street)
          }
          ctx.restore();
        } else quad(pts, XS_ASPHALT);
      }
    }
    if (q.r0 > 100) continue;
    // markings: stop line and zebra crossings on the main road, before and after the cross street
    const ink = 'rgba(238,235,224,0.88)', zx0 = -ROAD_HALF + 0.15, zx1 = ROAD_HALF - 0.15;
    if (q.r0 - 4.4 > -2.9) quad([P(-ROAD_HALF + 0.1, 0.004, q.r0 - 4.4), P(ROAD_HALF - 0.1, 0.004, q.r0 - 4.4), P(ROAD_HALF - 0.1, 0.004, q.r0 - 4.05), P(-ROAD_HALF + 0.1, 0.004, q.r0 - 4.05)], ink);
    for (const [za, zb] of [[q.r0 - 3.1, q.r0 - 1.4], [q.r1 + 1.4, q.r1 + 3.1]]) {
      if (zb < -2.9) continue;
      const a = Math.max(za, -2.9);
      for (let x = zx0; x < zx1; x += 0.9) quad([P(x, 0.004, a), P(x + 0.5, 0.004, a), P(x + 0.5, 0.004, zb), P(x, 0.004, zb)], ink);
    }
    if (q.v === 'A') xsGroundA(q); else xsGroundB(q);
  }
}

// ----- kerbs: rounded corners and the cross street kerbs -----
function xsKerbs() {
  for (const q of XS_LIST) {
    if (q.c1 < -3 || q.c0 > HZ_TEX_FAR + 20) continue;
    for (const s of [-1, 1]) {
      for (const near of [true, false]) {
        const zE = near ? q.r0 : q.r1;
        if (zE < -2.9) continue;
        const outer = xsCornerArc(s, zE, near, XS_RAD), inner = xsCornerArc(s, zE, near, XS_RAD - 0.14);
        // vertical faces first, tops over them
        for (let k = 0; k < outer.length - 1; k++)
          quad([P(outer[k][0], 0, outer[k][1]), P(outer[k][0], 0.14, outer[k][1]), P(outer[k + 1][0], 0.14, outer[k + 1][1]), P(outer[k + 1][0], 0, outer[k + 1][1])], '#8f8c85');
        // straight kerb along the cross street
        const xa = s * (ROAD_HALF + XS_RAD), xb = s * XS_XMAX;
        const zt = near ? zE - 0.14 : zE + 0.14;
        if (!near) quad([P(xa, 0, zE), P(xa, 0.14, zE), P(xb, 0.14, zE), P(xb, 0, zE)], '#a9a69e');
        quad([P(xa, 0.14, zE), P(xb, 0.14, zE), P(xb, 0.14, zt), P(xa, 0.14, zt)], '#cfccc4');
        for (let k = 0; k < outer.length - 1; k++)
          quad([P(outer[k][0], 0.14, outer[k][1]), P(outer[k + 1][0], 0.14, outer[k + 1][1]), P(inner[k + 1][0], 0.14, inner[k + 1][1]), P(inner[k][0], 0.14, inner[k][1])], '#cfccc4');
      }
    }
  }
}

// ----- windows on a face that looks towards the camera (plane z = zp) -----
function xsWindowsZ(xa, xb, zp, h, seed) {
  const floors = Math.max(1, Math.floor((h - 1.2) / 1.35)), cols = Math.max(1, Math.floor(Math.abs(xb - xa) / 1.35));
  const step = (xb - xa) / cols;
  for (let fl = 0; fl < floors; fl++) {
    const y0 = 1.3 + fl * 1.35, wh = 0.85;
    if (y0 + wh > h - 0.35) break;
    for (let c = 0; c < cols; c++) {
      const w0 = xa + c * step + step * 0.27, w1 = xa + (c + 1) * step - step * 0.27;
      const lit = hsh(seed * 13 + fl * 7 + c) > 0.82;
      quad([P(w0 - 0.05, y0 - 0.05, zp), P(w0 - 0.05, y0 + wh + 0.05, zp), P(w1 + 0.05, y0 + wh + 0.05, zp), P(w1 + 0.05, y0 - 0.05, zp)], '#e0dbd0');
      quad([P(w0, y0, zp), P(w0, y0 + wh, zp), P(w1, y0 + wh, zp), P(w1, y0, zp)], lit ? '#e8b95a' : '#4b647e');
      if (!lit) quad([P(w0, y0 + wh * 0.55, zp), P(w0, y0 + wh, zp), P(w1, y0 + wh, zp), P(w1, y0 + wh * 0.55, zp)], 'rgba(255,255,255,0.13)');
    }
  }
}
// the side facade of the first house after a cross street (called from drawBuilding)
function xsCornerFace(b, side) {
  const sw = ROAD_HALF + SW_W, xa = side * (sw + 0.35), xb = side * (sw + b.depth - 0.35);
  if (b.z + K_CAM < NEAR) return;
  xsWindowsZ(Math.min(xa, xb), Math.max(xa, xb), b.z - 0.01, b.h, b.id + 5);
  quad([P(side * sw, 0, b.z - 0.01), P(side * sw, 0.3, b.z - 0.01), P(side * (sw + b.depth), 0.3, b.z - 0.01), P(side * (sw + b.depth), 0, b.z - 0.01)], 'rgba(0,0,0,0.3)');
}

// ----- frontage of the next block along the cross street (far side), one wall of houses on each side -----
function xsDrawFrontage(q, detail) {
  const zw = q.c1 + 0.15;
  if (zw + K_CAM < NEAR + 0.5) return;
  const sw = ROAD_HALF + SW_W, xStart = sw + 5; // the corner houses are 5 deep (see cityBuilding)
  for (const s of [-1, 1]) {
    let x = xStart, j = 0;
    while (x < XS_XMAX) {
      const id = q.m * 977 + j * 31 + (s > 0 ? 7 : 0);
      const w = 6 + hsh(id * 3) * 4; let h = 4.5 + hsh(id * 5) * 7.5;
      const xa = s * x, xb = s * Math.min(x + w, XS_XMAX);
      x += w; j++;
      const sa = sx(xa, zw), sb = sx(xb, zw);
      if (Math.max(sa, sb) < -60 || Math.min(sa, sb) > W + 60) continue;
      const mk = envAtZ(distance + zw + 1) === 'market', col = mk ? MK_BACK[Math.floor(hsh(id * 17) * MK_BACK.length)] : BLD_COLORS[Math.floor(hsh(id * 17) * BLD_COLORS.length)];
      if (mk) h = 5.2 + hsh(id * 5) * 3.6;                         // farmers' market: the corner houses are the low old-town ones (market.js)
      quad([P(xa, 0, zw), P(xa, h, zw), P(xb, h, zw), P(xb, 0, zw)], shade(col, 0.92));
      quad([P(xa, h, zw), P(xb, h, zw), P(xb, h, zw + 4), P(xa, h, zw + 4)], shade(col, 0.6));
      quad([P(xa, h - 0.2, zw), P(xa, h, zw), P(xb, h, zw), P(xb, h - 0.2, zw)], shade(col, 1.12));
      quad([P(xa, 0, zw), P(xa, 0.3, zw), P(xb, 0.3, zw), P(xb, 0, zw)], shade(col, 0.5));
      if (detail) {
        xsWindowsZ(Math.min(xa, xb) + 0.4, Math.max(xa, xb) - 0.4, zw - 0.01, h, id);
        if (hsh(id * 31) > 0.5) quad([P(xa, 0.3, zw - 0.01), P(xa, 1.1, zw - 0.01), P(xb, 1.1, zw - 0.01), P(xb, 0.3, zw - 0.01)], '#3a4a58'); // shopfront
      } else {
        quad([P(xa, 1.2, zw), P(xa, h - 0.4, zw), P(xb, h - 0.4, zw), P(xb, 1.2, zw)], 'rgba(46,66,96,0.26)');
      }
    }
  }
}

// ----- traffic lights: a signal mast on each side of the road just BEFORE the stop line (generic heads, no brands) -----
function xsSignalState(m) { const t = (time + m * 3.7) % 13; return t < 6 ? 0 : (t < 7.5 ? 1 : 2); } // 0 green, 1 amber, 2 red
function xsHead(bx, z, state, u) { // signal head hanging under the arm, lenses face the rider
  const hy0 = projY(z, 3.65), hy1 = projY(z, 2.65), hw = 0.17 * u;
  ctx.fillStyle = '#23272a'; ctx.fillRect(bx - hw, hy0, 2 * hw, hy1 - hy0);
  const cols = [['#2aa84a', '#0f3d1c'], ['#f2b63a', '#4a3410'], ['#e04a3a', '#4a1812']];
  const ys = [0.2, 0.5, 0.8];
  for (let k = 0; k < 3; k++) {
    const idx = 2 - k, on = idx === state, cy = hy0 + (hy1 - hy0) * ys[k], r = 0.095 * u; // lens order top to bottom: red, amber, green
    if (on) { ctx.fillStyle = cols[idx][0]; ctx.globalAlpha = 0.28; ctx.beginPath(); ctx.arc(bx, cy, r * 2.2, 0, Math.PI * 2); ctx.fill(); ctx.globalAlpha = 1; }
    ctx.fillStyle = on ? cols[idx][0] : cols[idx][1];
    ctx.beginPath(); ctx.arc(bx, cy, r, 0, Math.PI * 2); ctx.fill();
  }
  ctx.fillStyle = '#16191b'; ctx.fillRect(bx - hw * 1.15, hy0 - 0.03 * u, 2.3 * hw, 0.05 * u); // sun visor
}
function xsMast(s, z, state) {
  const px = s * (ROAD_HALF + SW_W - 0.22), ax = s * (ROAD_HALF - 0.9); // pole at the back of the sidewalk, clear of the sidewalk lane
  if (nearD(px, 3.8, z) < 0) return;
  const u = scaleX * persp(z), bx = sx(px, z), axs = sx(ax, z), yb = projY(z, 0.12), yt = projY(z, 3.8);
  softShadow(px, z, 0.25, 0.1, 0.3);
  ctx.fillStyle = '#2b2f33';
  ctx.fillRect(bx - 0.045 * u, yt, 0.09 * u, yb - yt);                              // pole on the sidewalk
  ctx.fillRect(Math.min(bx, axs), yt, Math.abs(axs - bx), 0.07 * u);                // arm over the carriageway
  xsHead(bx, z, state, u); xsHead(axs, z, state, u);
}
function xsAfterCity() {
  xsAmbGlow(); // flashing warning on the house wall (below the masts)
}
// traffic light masts, depth-sorted with the other street objects in render() (hud.js): a like, lamp, tree or car farther than the
// mast must not cover it, a nearer one may. One entry per mast; z = the mast's own depth.
function xsSignalItems(list) {
  xsFrame();
  for (const q of XS_LIST) {
    const z = q.r0 - 4.9;
    if (q.r0 > 95 || z + K_CAM < NEAR + 0.5) continue;
    const st = xsSignalState(q.m);
    for (const s of [-1, 1]) list.push({ z, kind: 7, s, st });
  }
}
function xsDrawSignal(it) {
  const z = it.z;
  cvClip(it.s * 3.4, z, 2.0, () => xsMast(it.s, z, it.st));   // 0.5 before the stop line, on the side the rider arrives from
}

// ----- crossing vehicles: an ambulance (white estate car with a roof light bar) or a black boxy SUV drives along the cross street (obstacle) -----
// Pre-rendered side-view sprites (no text, emblem, star or plate), one drawImage each; beacons are drawn live.
// They live in the normal obstacles list (type 'xamb' / 'xsuv', .veh = 'ambulance' / 'suv' = key into XS_VEH), move in x and use the normal collision test in update().
// (The cars of traffic.js are the separate types 'ambulance' / 'suv'.) Road: 3 lanes + 2 rideable sidewalk lanes at x = +-2.9.
// Why they can always be avoided: the two outer (sidewalk) lane centres are 5.8 apart (+-2.9) and the rider's hit box adds 0.18 per side, so a vehicle
// shorter than 5.8 - 0.36 = 5.44 always leaves an outer lane free (ambulance 4.2 long: lane +2 free while its centre is left of x = +0.62,
// lane -2 once it is right of x = -0.62; SUV 3.8: +-1.02). The cross street has no lamps or trees in the rows next to it (world.js swLampSide / swTreeSide), so
// that sidewalk lane is really rideable. Each shows up (sound + light cue right away, in the cross street ~3 s before the rider arrives);
// speeds are those of PR #4 (4.0 / 4.4); with slower vehicles (3.2 / 3.5) the hidden start X0 / V got longer than the planned lead, so the
// wait below was clamped to 0 and the vehicle reached the road earlier than planned (see xsAmbUpdate).
// Passability (simulated with all start lanes -2..2, rider speed 9..26, both directions, both vehicles, both street variants, lane change 0.16 s,
// 0.2 s between swipes, 0.3 s reaction after the vehicle shows up in the gap between the houses - see patches / xsim.js): the opening between the houses is
// narrow (xsVehClip) and shrinks as the rider approaches, so the vehicle is seen only ~1 s before it crosses; with the PR #4 arrival offsets
// (up to 0.2 s AFTER the centre crossed the axis) a rider on one pavement had to reach the opposite pavement (4 lane changes) in less time than it
// takes, and 2-3 % of all cases were impossible. Now the centre has always crossed the axis 0.7 s .. 1.3 s before the rider
// arrives at speed 9 (0.4 s at speed 26; the SUV uses the ambulance's speed and timing; dMax / XS_OFF_MIN / XS_OFF_K): worst-case spare time >= 0.65 s, no case impossible.
const XS_VEH = {
  ambulance: { L: 4.2, H: 1.75, D: 1.7, V: 4.0, X0: 8.5, dMax: -0.7,  // length (x), height, depth (z), speed (u/s), hidden start |x|,
    shd: { hMax: 1.5, f0: 0.01, f1: 0.995, wf: [0.226, 0.8], wy: 0.3, wr: 0.3,   // shadow profile (fraction of length from the rear, height in m)
      prof: [[0.008, 0.2], [0.008, 0.52], [0.0857, 1.5], [0.486, 1.5], [0.674, 0.87], [0.933, 0.76], [0.995, 0.57], [0.995, 0.2]] } },
  suv:       { L: 3.8, H: 2.0, D: 1.8, V: 4.0, X0: 8.5, dMax: -0.7,     // latest arrival offset (s) of the centre crossing the axis, relative to the rider's arrival (negative = before)
    shd: { hMax: 1.76, f0: 0.02, f1: 0.992, wf: [0.237, 0.774], wy: 0.39, wr: 0.38,
      prof: [[0.074, 0.44], [0.074, 1.76], [0.705, 1.76], [0.795, 1.14], [0.992, 1.14], [0.992, 0.44]], spare: [[0.005, 0.52], [0.005, 1.38], [0.074, 1.38], [0.074, 0.52]] } }
};
const XS_AMB = XS_VEH.ambulance;
// earliest arrival offset (s) of the centre crossing the axis relative to the rider's arrival; XS_OFF_K: the latest offset moves 0.3 s later from
// speed 9 to speed 26 (more threat where there is more spare time)
const XS_OFF_MIN = -1.3, XS_OFF_K = 0.3;
// distance (u) of the cross street at which the vehicle is created: it needs X0 / V s to come from its hidden start to the axis plus ~1.6 s of lead;
// scaled with the rider speed (was 3.2 s of travel = 38 .. 84 u, too short at speed for the slower vehicles)
function xsTrig(sp, type) { const C = XS_VEH[type]; return Math.min(110, Math.max(38, sp * (C.X0 / C.V + 1.6) + 6)); }
function xsHasAmb(m) { return diff().crossing && m > 0 && hsh(m * 7 + 10) < 0.5; }   // a vehicle at about every second intersection (never the first one); none on Lehká
function xsVehicle(m) { return hsh(m * 29 + 9) < 0.5 ? 'suv' : 'ambulance'; } // which one: seeded 50/50 (S A S A A S A S S A ...)
let xsAmbDone = new Set(), xsAmbSirenT = 0, xsAmbSpr = null, xsSuvSpr = null;
function xsAmbReset() { xsAmbDone = new Set(); xsAmbSirenT = 0; marchStop(); v8Stop(); }
function xsAmbCreate(q, dir, wait, type) {
  type = type || 'ambulance';
  const off = q.v === 'A' ? 2.3 : 5.6;                        // lane centre, right-hand traffic: +x runs on the near half
  const z = dir > 0 ? q.mid - off : q.mid + off;
  obstacles.push({ type: type === 'suv' ? 'xsuv' : 'xamb', veh: type, lane: 0, x: -dir * XS_VEH[type].X0, z, dir, wait, hit: false, wc0: q.c0 + distance });
}
// called every update step while playing: spawns the vehicle for an approaching intersection and moves it
function xsAmbUpdate(dt) {
  const span = 6 * XS_BLOCK_ROWS, m0 = Math.floor(distance / span);
  for (let m = m0 - 1; m <= m0 + 2; m++) {
    if (!xsHasAmb(m) || xsAmbDone.has(m)) continue;
    const q = xsMake(m), type = xsVehicle(m), C = XS_VEH[type];
    if (q.mid > xsTrig(speed, type)) continue;                 // creation: X0 / V + ~1.6 s before the rider arrives (38 .. 110 u)
    if (q.mid >= 22 && obstacles.some(isCar)) continue;          // one of the road cars (traffic.js) is still on the street: wait, never both at once
    xsAmbDone.add(m);
    if (q.mid < 22) continue;                                   // too close already (e.g. after a long pause): skip
    const dir = hsh(m * 17 + 3) > 0.5 ? 1 : -1;
    // the centre crosses x = 0 at (expected arrival + offset in XS_OFF_MIN..dMax s), always BEFORE the rider arrives: the rider meets the vehicle's
    // tail, never its nose; at least one outer lane is always free (see the note above XS_VEH)
    const ta = (q.mid + (dir > 0 ? -1 : 1) * (q.v === 'A' ? 2.3 : 5.6)) / Math.max(speed, 1);
    const dMax = C.dMax + XS_OFF_K * Math.min(1, Math.max(0, (speed - 9) / 17));
    const wait = ta + XS_OFF_MIN + hsh(m * 37 + 9) * (dMax - XS_OFF_MIN) - C.X0 / C.V;
    if (wait < 0) continue;                                    // created too late (a road car held it back): it could no longer arrive at the planned time, skip it
    xsAmbCreate(q, dir, wait, type);
    if (type === 'suv') v8Play();                                // V8 rev announces the SUV (plays ~4.5 s, then stops); marchPlay() is the old march
  }
  let siren = false;
  for (const o of obstacles) {
    const C = XS_VEH[o.veh];
    if (!C) continue;
    if (o.wait > 0) o.wait -= dt; else o.x += o.dir * C.V * dt;
    if (o.x * o.dir > C.X0 + 1) o.got = true;                   // left the visible street
    else if (o.z > -3 && o.veh === 'ambulance') siren = true;
  }
  xsAmbSirenT -= dt;
  if (siren && xsAmbSirenT <= 0) { xsAmbSirenT = 0.5; beep((Math.floor(time * 2) % 2) ? 960 : 720, 0.45, 'triangle', 0.035); } // two-tone siren
}
// true while a crossing vehicle is on the street or one is about to be spawned at an approaching intersection: traffic.js plans and spawns no
// road car then (an oncoming car spawned this late would reach the cross street while the vehicle is still there). The look-ahead covers the
// time a car needs from its spawn (CAR_SPAWN_Z) to the rider, so cars that are already out have passed before the vehicle is created.
function xsVehBusy() {
  if (obstacles.some(o => o.veh && !o.got)) return true;
  const span = 6 * XS_BLOCK_ROWS, m0 = Math.floor(distance / span), sp = Math.max(speed, 1);
  const look = Math.max(xsTrig(sp, 'ambulance'), xsTrig(sp, 'suv')) + sp * (CAR_SPAWN_Z / (sp + 7) + 0.8);
  for (let m = m0 - 1; m <= m0 + 2; m++) {
    if (!xsHasAmb(m) || xsAmbDone.has(m)) continue;
    if (xsMake(m).mid < look) return true;
  }
  return false;
}
// rows of normal obstacles are not spawned around an intersection (the crossing vehicle and the cars of traffic.js are the only things there)
function xsRowBlocked(wz) {
  const span = 6 * XS_BLOCK_ROWS, m0 = Math.floor(wz / span);
  for (let m = m0 - 1; m <= m0 + 1; m++) {
    const w0 = (m * XS_BLOCK_ROWS + XS_AT) * 6;
    if (wz > w0 - 16 && wz < w0 + 6 * xsGapRows(m) + 6) return true;
  }
  return false;
}
// white small estate car (Fabia-Combi-like look-alike) seen from the side (heading +x), drawn once at 760x317 in design units of 420x175
// (1 unit = 1 cm of a 4.2 x 1.75 m box): low bonnet, raked windscreen, long flat roof with rails, four doors with B / C / D pillars and a
// narrow rear quarter window, nearly upright tailgate, short overhangs, small wheels with plain covers, drop-shaped head lamp, tall tail lamp
// on the rear pillar, red side stripe with a thin reflective line. No emblem, arrow, lettering or number plate. The roof light bar is drawn
// live in 3D (flashing). Smaller mips (380, 190 wide) are made from it once, so the one drawImage per frame downsamples by at most 2x.
function xsAmbSprite(w) {
  if (spriteReady(SPRITES.vehAmbSide)) return SPRITES.vehAmbSide;   // redesigned PNG; the painted sprite is only a fallback until it loads
  if (!xsAmbSpr) xsAmbSpr = xsAmbPaint();
  const L = xsAmbSpr;
  return w > L[1].width * 0.98 ? L[0] : (w > L[2].width * 0.98 ? L[1] : L[2]);
}
function xsAmbPaint() {
  const S = 760 / 420, c = document.createElement('canvas'); c.width = 760; c.height = 317;
  const g = c.getContext('2d'); g.scale(S, S);
  const lg = (x0, y0, x1, y1, st) => { const k = g.createLinearGradient(x0, y0, x1, y1); for (const [o, col] of st) k.addColorStop(o, col); return k; };
  const poly = p => { g.beginPath(); g.moveTo(p[0][0], p[0][1]); for (let i = 1; i < p.length; i++) g.lineTo(p[i][0], p[i][1]); g.closePath(); };
  const rr = (x, y, w, h, r) => { g.beginPath(); g.moveTo(x + r, y); g.arcTo(x + w, y, x + w, y + h, r); g.arcTo(x + w, y + h, x, y + h, r); g.arcTo(x, y + h, x, y, r); g.arcTo(x, y, x + w, y, r); g.closePath(); };
  const fade = (x0, x1, rgb, a) => lg(x0, 0, x1, 0, [[0, 'rgba(' + rgb + ',0)'], [0.12, 'rgba(' + rgb + ',' + a + ')'], [0.88, 'rgba(' + rgb + ',' + a + ')'], [1, 'rgba(' + rgb + ',0)']]);
  const CY = 144, WX = [95, 336];
  // dark underbody (the ground shadow itself is xsVehShadow, so the sprite has no contact ellipse)
  g.fillStyle = lg(0, 148, 0, 175, [[0, 'rgba(3,3,4,0.95)'], [0.55, 'rgba(3,3,4,0.45)'], [1, 'rgba(3,3,4,0)']]); g.fillRect(72, 148, 276, 27);
  // body silhouette: rear bumper, tailgate, long roof, raked windscreen, low bonnet, nose
  const body = () => { g.beginPath(); g.moveTo(12, 158); g.lineTo(5, 153); g.lineTo(2, 126); g.quadraticCurveTo(2, 119, 5, 110); g.lineTo(20, 35);
    g.quadraticCurveTo(23, 25, 36, 25); g.quadraticCurveTo(120, 21, 204, 26); g.lineTo(283, 88); g.bezierCurveTo(305, 88, 360, 92, 392, 99);
    g.quadraticCurveTo(414, 103, 417, 120); g.lineTo(418, 148); g.quadraticCurveTo(418, 158, 408, 158); g.closePath(); };
  body(); g.fillStyle = lg(0, 25, 0, 158, [[0, '#fdfdfd'], [0.3, '#f1f3f4'], [0.47, '#ffffff'], [0.53, '#e4e8ea'], [0.8, '#d2d6d9'], [1, '#9ea5ab']]); g.fill();
  g.save(); body(); g.clip();
  g.fillStyle = lg(0, 92, 0, 124, [[0, 'rgba(150,190,228,0.26)'], [1, 'rgba(150,190,228,0)']]); g.fillRect(34, 92, 300, 32);        // sky in the doors
  g.fillStyle = fade(10, 410, '255,255,255', 0.95); g.fillRect(10, 89.4, 400, 1.2);                                                  // shoulder highlight
  g.fillStyle = fade(10, 410, '70,80,92', 0.35); g.fillRect(10, 91, 400, 1.4);                                                       // crease below it
  g.fillStyle = fade(30, 400, '0,0,0', 0.07); g.fillRect(10, 126, 400, 9);                                                            // lower character line shade
  g.fillStyle = lg(0, 148, 0, 158, [[0, '#4a4f55'], [1, '#17191c']]); g.fillRect(10, 148, 410, 11);                                   // dark sill / bumper trim
  g.fillStyle = 'rgba(255,255,255,0.25)'; g.fillRect(10, 148, 410, 0.9);
  // red side stripe with a thin reflective line under it
  g.fillStyle = lg(0, 105, 0, 119, [[0, '#e2473f'], [0.4, '#c8322c'], [1, '#8f1d1a']]); g.fillRect(0, 105, 420, 14);
  g.fillStyle = 'rgba(255,255,255,0.45)'; g.fillRect(0, 105.4, 420, 1);
  g.fillStyle = lg(0, 120.4, 0, 123, [[0, '#f4f6f7'], [1, '#b4babf']]); g.fillRect(0, 120.4, 420, 2.2);
  g.restore();
  // roof: edge highlight, drip line, rails with posts, short aerial
  g.fillStyle = fade(36, 204, '255,255,255', 0.9); g.fillRect(36, 24.4, 168, 1.2);
  g.fillStyle = lg(0, 19.6, 0, 23.4, [[0, '#e6eaed'], [0.5, '#8a9298'], [1, '#41474c']]); rr(46, 19.6, 152, 3.6, 1.6); g.fill();
  g.fillStyle = '#1c1f22'; for (const x of [52, 122, 192]) g.fillRect(x - 1.8, 22.6, 3.6, 3);
  g.strokeStyle = '#17191b'; g.lineWidth = 1.1; g.beginPath(); g.moveTo(66, 24); g.lineTo(61, 9); g.stroke(); g.fillStyle = '#17191b'; g.beginPath(); g.arc(61, 9, 1.3, 0, 7); g.fill();
  // side windows: front door, rear door, rear quarter (tinted, diagonal glare) with black frames and B / C / D pillars
  const wins = [[[179, 34], [206, 34], [263, 81], [179, 81]], [[101, 34], [171, 34], [171, 81], [98, 81]], [[37, 37], [89, 34], [90, 81], [20, 81]]];
  g.fillStyle = '#0a0b0d'; for (const w of wins) { poly(w.map(([x, y], i) => [x + (i === 0 || i === 3 ? -1.8 : 1.8), y + (i < 2 ? -1.8 : 1.8)])); g.fill(); }
  g.fillRect(170, 30, 10, 54); g.fillRect(88, 30, 13, 54);
  g.save(); g.beginPath(); for (const w of wins) { g.moveTo(w[0][0], w[0][1]); for (let i = 1; i < 4; i++) g.lineTo(w[i][0], w[i][1]); g.closePath(); } g.clip();
  g.fillStyle = lg(0, 34, 0, 81, [[0, '#33444f'], [0.4, '#16212a'], [1, '#080b0e']]); g.fillRect(18, 30, 250, 54);
  g.fillStyle = 'rgba(255,255,255,0.17)'; poly([[150, 30], [188, 30], [110, 86], [72, 86]]); g.fill();
  g.fillStyle = 'rgba(255,255,255,0.10)'; poly([[196, 30], [208, 30], [130, 86], [118, 86]]); g.fill();
  g.fillStyle = 'rgba(255,255,255,0.13)'; poly([[250, 30], [276, 30], [198, 86], [172, 86]]); g.fill();
  g.fillStyle = 'rgba(150,190,230,0.12)'; g.fillRect(18, 34, 250, 6);
  g.fillStyle = 'rgba(0,0,0,0.5)'; for (const x of [200, 128]) { rr(x - 6, 54, 13, 28, 4); g.fill(); }                                   // head restraints
  g.restore();
  g.fillStyle = lg(0, 81, 0, 84.6, [[0, '#f1f4f6'], [0.5, '#8d949a'], [1, '#30353a']]); g.fillRect(19, 81, 247, 2.6);                     // chrome window sill strip
  g.fillStyle = 'rgba(0,0,0,0.5)'; g.fillRect(34, 31.6, 172, 1.1);
  // door seams (with a fine highlight): front door, B, C, tailgate / rear quarter, fuel flap
  const seam = (x, y0, y1) => { g.fillStyle = 'rgba(40,45,50,0.75)'; g.fillRect(x - 0.7, y0, 1.4, y1 - y0); g.fillStyle = 'rgba(255,255,255,0.7)'; g.fillRect(x + 0.7, y0, 0.8, y1 - y0); };
  seam(272, 92, 150); seam(175, 84, 150); seam(94, 84, 112);
  g.strokeStyle = 'rgba(40,45,50,0.7)'; g.lineWidth = 1.2; g.beginPath(); g.moveTo(33, 38); g.lineTo(24, 100); g.lineTo(11, 124); g.stroke();
  rr(42, 94, 17, 13, 2.5); g.strokeStyle = 'rgba(40,45,50,0.6)'; g.lineWidth = 0.9; g.stroke();
  g.fillStyle = 'rgba(40,45,50,0.7)'; g.fillRect(272, 150, 1.4, 2);
  // door handles (body colour with a shadow edge)
  for (const x of [203, 119]) { rr(x, 93.5, 19, 4.6, 2.2); g.fillStyle = lg(0, 93, 0, 98.5, [[0, '#ffffff'], [0.5, '#d4d8db'], [1, '#8d949a']]); g.fill();
    g.fillStyle = 'rgba(0,0,0,0.35)'; g.fillRect(x + 1, 98.1, 17, 1.3); g.strokeStyle = 'rgba(60,66,72,0.5)'; g.lineWidth = 0.6; g.stroke(); }
  // nose: drop-shaped head lamp (clear lens, reflector, bulb, amber indicator), fog-lamp slot, bumper lip, side repeater
  g.fillStyle = lg(0, 128, 0, 158, [[0, '#e9ecee'], [1, '#2a2d31']]); rr(386, 124, 33, 34, 4); g.fill();
  g.fillStyle = '#17191c'; rr(399, 138, 20, 8, 2); g.fill(); rr(392, 148, 26, 6, 2); g.fill();
  g.fillStyle = 'rgba(255,255,255,0.5)'; g.fillRect(396, 124.6, 22, 0.9);
  g.beginPath(); g.moveTo(416, 112); g.bezierCurveTo(418, 104, 412, 98, 402, 97.5); g.lineTo(372, 99.5); g.bezierCurveTo(369, 101, 371, 103, 376, 104.5); g.lineTo(404, 113.5); g.bezierCurveTo(410, 115, 415, 114.5, 416, 112); g.closePath();
  g.fillStyle = lg(0, 97, 0, 115, [[0, '#f8fafb'], [0.5, '#c9d0d5'], [1, '#8f979d']]); g.fill(); g.strokeStyle = 'rgba(60,66,72,0.85)'; g.lineWidth = 0.9; g.stroke();
  g.save(); g.clip(); g.fillStyle = lg(372, 0, 394, 0, [[0, 'rgba(255,163,40,0.9)'], [1, 'rgba(255,190,90,0.7)']]); g.fillRect(366, 96, 28, 20);
  g.fillStyle = 'rgba(70,76,82,0.55)'; g.fillRect(393, 96, 1, 20); g.restore();
  const bl = g.createRadialGradient(403, 104, 0.5, 404, 105, 6); bl.addColorStop(0, '#ffffff'); bl.addColorStop(0.5, '#fbf7e4'); bl.addColorStop(1, '#a9a07e');
  g.beginPath(); g.arc(404, 105, 5.2, 0, 7); g.fillStyle = bl; g.fill(); g.strokeStyle = 'rgba(80,85,90,0.8)'; g.lineWidth = 0.8; g.stroke();
  g.fillStyle = 'rgba(255,255,255,0.85)'; g.beginPath(); g.ellipse(397, 100.4, 5, 1.3, 0.1, 0, 7); g.fill();
  rr(338, 93, 9, 3.2, 1.4); g.fillStyle = '#d9871f'; g.fill();
  // door mirror and its foot
  g.fillStyle = '#1a1c1f'; g.fillRect(262, 71, 8, 4);
  rr(266, 59, 20, 14, 5.5); g.fillStyle = lg(0, 59, 0, 73, [[0, '#ffffff'], [0.5, '#dfe3e6'], [1, '#8d949a']]); g.fill(); g.strokeStyle = 'rgba(60,66,72,0.55)'; g.lineWidth = 0.8; g.stroke();
  g.fillStyle = 'rgba(255,255,255,0.9)'; g.fillRect(270, 60.6, 11, 1);
  // rear: tall tail lamp on the rear pillar (amber, red, reverse), bumper reflector
  const xr = y => 22 - 0.172 * (y - 27);
  g.beginPath(); g.moveTo(xr(46), 46); g.lineTo(xr(46) + 9.5, 46); g.lineTo(xr(112) + 11, 112); g.lineTo(xr(112), 112); g.closePath();
  g.fillStyle = lg(0, 46, 0, 112, [[0, '#e49a2e'], [0.16, '#d8352b'], [0.8, '#8f1712'], [0.92, '#7a2a24'], [1, '#e8edf0']]); g.fill();
  g.strokeStyle = 'rgba(40,10,10,0.75)'; g.lineWidth = 0.9; g.stroke();
  g.fillStyle = 'rgba(255,255,255,0.45)'; g.fillRect(xr(50) + 2, 50, 1.3, 38);
  g.fillStyle = '#b3261e'; g.fillRect(3.5, 135, 6, 3);
  // wheel arches, tyres, wheel covers (5 spokes over a brake disc), arch lips
  for (const wx of WX) { g.save(); g.beginPath(); g.rect(0, 0, 420, 159); g.clip(); g.fillStyle = '#060708'; g.beginPath(); g.arc(wx, CY, 34, 0, 7); g.fill(); g.restore(); }
  for (const wx of WX) {
    const tr = g.createRadialGradient(wx - 5, CY - 9, 3, wx, CY, 30); tr.addColorStop(0, '#34373b'); tr.addColorStop(0.5, '#18191b'); tr.addColorStop(1, '#060607');
    g.fillStyle = tr; g.beginPath(); g.arc(wx, CY, 30, 0, 7); g.fill();
    g.strokeStyle = 'rgba(255,255,255,0.07)'; g.lineWidth = 1; g.beginPath(); g.arc(wx, CY, 25.8, 0, 7); g.stroke();
    g.strokeStyle = '#000'; g.lineWidth = 1.1; g.beginPath(); g.arc(wx, CY, 29.6, 0, 7); g.stroke();
    g.fillStyle = lg(0, CY - 22, 0, CY + 22, [[0, '#f4f6f7'], [0.5, '#858c92'], [1, '#c9ced2']]); g.beginPath(); g.arc(wx, CY, 21.6, 0, 7); g.fill();   // rim lip
    g.fillStyle = '#131518'; g.beginPath(); g.arc(wx, CY, 19.8, 0, 7); g.fill();
    g.fillStyle = '#5f656b'; g.beginPath(); g.arc(wx, CY, 17.6, 0, 7); g.fill(); g.fillStyle = '#17191c'; g.beginPath(); g.arc(wx, CY, 11.5, 0, 7); g.fill();   // brake disc
    for (let i = 0; i < 5; i++) {
      const a = i * Math.PI * 2 / 5 + 0.2, v = Math.round(178 + 55 * -Math.sin(a));
      g.save(); g.translate(wx, CY); g.rotate(a); g.fillStyle = 'rgb(' + v + ',' + (v + 3) + ',' + (v + 6) + ')';
      poly([[5, -2.4], [19.6, -6.4], [19.6, 6.4], [5, 2.4]]); g.fill();
      g.fillStyle = 'rgba(0,0,0,0.3)'; g.fillRect(6, -0.1, 13, 0.2); g.restore();
    }
    g.strokeStyle = '#aeb4b9'; g.lineWidth = 1; g.beginPath(); g.arc(wx, CY, 19.6, 0, 7); g.stroke();
    g.fillStyle = '#2d3034'; g.beginPath(); g.arc(wx, CY, 5.6, 0, 7); g.fill(); g.fillStyle = '#9aa1a7'; g.beginPath(); g.arc(wx, CY, 3.2, 0, 7); g.fill();
    g.fillStyle = '#1d1f22'; for (let i = 0; i < 5; i++) { g.beginPath(); g.arc(wx + 4.1 * Math.cos(i * 1.2566 + 0.2), CY + 4.1 * Math.sin(i * 1.2566 + 0.2), 0.7, 0, 7); g.fill(); }
    g.save(); g.beginPath(); g.rect(0, 0, 420, 159); g.clip();
    g.strokeStyle = 'rgba(0,0,0,0.28)'; g.lineWidth = 2.6; g.beginPath(); g.arc(wx, CY, 35.6, Math.PI, 0); g.stroke();
    g.strokeStyle = 'rgba(255,255,255,0.8)'; g.lineWidth = 1; g.beginPath(); g.arc(wx, CY, 37.2, Math.PI * 1.05, Math.PI * 1.95); g.stroke();
    g.restore();
  }
  body(); g.strokeStyle = 'rgba(55,63,72,0.55)'; g.lineWidth = 1; g.stroke();
  const out = [c];
  for (const w of [380, 190]) { const m = document.createElement('canvas'); m.width = w; m.height = Math.round(w * 317 / 760); const mg = m.getContext('2d'); mg.imageSmoothingQuality = 'high'; mg.drawImage(out[out.length - 1], 0, 0, m.width, m.height); out.push(m); }
  return out;
}
// black boxy off-roader seen from the side (heading +x), drawn once at 2x (760x400) in design units of 380x200 (1 unit = 1 cm of
// a 3.8 x 2.0 m box): flat long roof with rails, steep windscreen, three tinted side windows with B/C/D pillars, short overhangs,
// flared arches, side steps, round head lamp with a chrome bezel, rear spare wheel with a plain cover, big low-profile wheels with
// multi-spoke rims. Generic look-alike - no emblem, star, lettering or number plate. Smaller mips (380, 190 wide) are made from it
// once, so the one drawImage per frame always downsamples by at most 2x.
function xsSuvSprite(w) {
  if (spriteReady(SPRITES.vehSuvSide)) return SPRITES.vehSuvSide;
  if (!xsSuvSpr) xsSuvSpr = xsSuvPaint();
  const L = xsSuvSpr;
  return w > L[1].width * 0.98 ? L[0] : (w > L[2].width * 0.98 ? L[1] : L[2]);
}
function xsSuvPaint() {
  const c = document.createElement('canvas'); c.width = 760; c.height = 400;
  const g = c.getContext('2d'); g.scale(2, 2);
  const lg = (x0, y0, x1, y1, st) => { const k = g.createLinearGradient(x0, y0, x1, y1); for (const [o, col] of st) k.addColorStop(o, col); return k; };
  const poly = p => { g.beginPath(); g.moveTo(p[0][0], p[0][1]); for (let i = 1; i < p.length; i++) g.lineTo(p[i][0], p[i][1]); g.closePath(); };
  const rr = (x, y, w, h, r) => { g.beginPath(); g.moveTo(x + r, y); g.arcTo(x + w, y, x + w, y + h, r); g.arcTo(x + w, y + h, x, y + h, r); g.arcTo(x, y + h, x, y, r); g.arcTo(x, y, x + w, y, r); g.closePath(); };
  const fade = (x0, x1, rgb, a) => lg(x0, 0, x1, 0, [[0, 'rgba(' + rgb + ',0)'], [0.15, 'rgba(' + rgb + ',' + a + ')'], [0.85, 'rgba(' + rgb + ',' + a + ')'], [1, 'rgba(' + rgb + ',0)']]);
  const CY = 161, WX = [90, 294];
  // dark underbody (the ground shadow itself is xsSuvShadow, so the sprite has no contact ellipse)
  g.fillStyle = lg(0, 150, 0, 194, [[0, 'rgba(3,3,4,0.96)'], [0.6, 'rgba(3,3,4,0.45)'], [1, 'rgba(3,3,4,0)']]); g.fillRect(76, 150, 238, 44);
  // body silhouette: tail, flat roof, steep windscreen, bonnet, nose
  const body = () => { g.beginPath(); g.moveTo(28, 156); g.lineTo(28, 30); g.arcTo(28, 24, 36, 24, 6); g.lineTo(268, 24); g.lineTo(302, 87); g.lineTo(368, 86); g.arcTo(377, 87, 377, 98, 6); g.lineTo(377, 150); g.arcTo(377, 156, 370, 156, 5); g.closePath(); };
  body(); g.fillStyle = lg(0, 24, 0, 156, [[0, '#2c3238'], [0.26, '#1c2025'], [0.40, '#3a4048'], [0.45, '#14171b'], [0.68, '#0c0e10'], [1, '#040405']]); g.fill();
  g.save(); body(); g.clip();
  g.fillStyle = fade(28, 377, '150,185,225', 0.30); g.fillRect(28, 89, 349, 4);                  // sharp shoulder-line highlight
  g.fillStyle = lg(0, 93, 0, 118, [[0, 'rgba(140,175,220,0.20)'], [1, 'rgba(140,175,220,0)']]); g.fillRect(34, 93, 262, 25);   // sky reflected in the doors
  g.fillStyle = fade(120, 300, '255,255,255', 0.07); g.fillRect(120, 118, 180, 10);
  g.fillStyle = lg(0, 138, 0, 156, [[0, '#1d2023'], [1, '#0a0b0c']]); g.fillRect(28, 138, 350, 19);   // satin lower cladding
  g.fillStyle = 'rgba(255,255,255,0.12)'; g.fillRect(28, 138, 350, 1);
  g.fillStyle = fade(36, 372, '255,255,255', 0.5); g.fillRect(28, 86, 349, 1.3);                  // top edge of the shoulder / bonnet
  g.restore();
  // roof: edge highlight, rails, antenna
  g.fillStyle = fade(34, 266, '255,255,255', 0.55); g.fillRect(34, 24, 232, 1.3);
  g.strokeStyle = '#26292d'; g.lineWidth = 2.6; g.beginPath(); g.moveTo(48, 18.5); g.lineTo(262, 18.5); g.stroke();
  g.strokeStyle = 'rgba(255,255,255,0.35)'; g.lineWidth = 0.8; g.beginPath(); g.moveTo(48, 17.4); g.lineTo(262, 17.4); g.stroke();
  g.fillStyle = '#101214'; for (const x of [52, 112, 196, 258]) g.fillRect(x - 2, 19, 4, 5);
  g.strokeStyle = '#17191b'; g.lineWidth = 1.2; g.beginPath(); g.moveTo(58, 24); g.lineTo(53, 3); g.stroke(); g.fillStyle = '#17191b'; g.beginPath(); g.arc(53, 3, 1.5, 0, 7); g.fill();
  // side windows (tinted, diagonal glare) – rear quarter, rear door, front door
  const wins = [[[42, 34], [112, 34], [112, 83], [42, 83]], [[124, 34], [190, 34], [190, 83], [124, 83]], [[202, 34], [261, 34], [288, 83], [202, 83]]];
  g.fillStyle = '#050607'; for (const w of wins) { poly(w.map(([x, y], i) => [x + (i === 0 || i === 3 ? -1.5 : 1.5), y + (i < 2 ? -1.5 : 1.5)])); g.fill(); }
  g.save(); g.beginPath(); for (const w of wins) { g.moveTo(w[0][0], w[0][1]); for (let i = 1; i < 4; i++) g.lineTo(w[i][0], w[i][1]); g.closePath(); } g.clip();
  g.fillStyle = lg(0, 34, 0, 83, [[0, '#2b3946'], [0.35, '#131c25'], [1, '#07090c']]); g.fillRect(40, 30, 252, 56);
  g.fillStyle = 'rgba(255,255,255,0.15)'; poly([[168, 30], [205, 30], [120, 90], [83, 90]]); g.fill();
  g.fillStyle = 'rgba(255,255,255,0.09)'; poly([[214, 30], [226, 30], [141, 90], [129, 90]]); g.fill();
  g.fillStyle = 'rgba(255,255,255,0.12)'; poly([[262, 30], [292, 30], [207, 90], [177, 90]]); g.fill();
  g.fillStyle = 'rgba(150,190,230,0.10)'; g.fillRect(40, 34, 252, 6);
  g.fillStyle = 'rgba(0,0,0,0.5)'; for (const x of [78, 156, 232]) { rr(x - 7, 52, 14, 31, 4); g.fill(); }  // dim head restraints
  g.restore();
  // chrome beltline strip under the windows, window-top drip rail
  g.fillStyle = lg(0, 84, 0, 88.5, [[0, '#f1f4f6'], [0.5, '#8a9197'], [1, '#2e3338']]); g.fillRect(39, 84, 258, 3.6);
  g.fillStyle = 'rgba(0,0,0,0.55)'; g.fillRect(36, 31.5, 230, 1.2);
  // door seams (with a fine highlight) and the front door line
  const seam = (x, y0, y1) => { g.fillStyle = 'rgba(0,0,0,0.9)'; g.fillRect(x - 0.8, y0, 1.6, y1 - y0); g.fillStyle = 'rgba(255,255,255,0.13)'; g.fillRect(x + 0.9, y0, 0.9, y1 - y0); };
  seam(196, 30, 153); seam(118, 30, 153); seam(33, 30, 153); seam(297, 90, 153);
  g.fillStyle = 'rgba(0,0,0,0.85)'; g.fillRect(34, 152, 264, 1.2);
  // handles, fuel flap
  for (const x of [205, 127]) { rr(x, 96.5, 19, 4.6, 2.2); g.fillStyle = lg(0, 96, 0, 101.5, [[0, '#f2f4f5'], [0.5, '#9aa0a6'], [1, '#4a4f55']]); g.fill();
    g.fillStyle = 'rgba(0,0,0,0.5)'; g.fillRect(x + 1, 101.4, 17, 1.4); rr(x - 3, 93.5, 4, 10, 1.5); g.fillStyle = 'rgba(0,0,0,0.55)'; g.fill(); }
  rr(58, 94, 22, 17, 3); g.strokeStyle = 'rgba(0,0,0,0.55)'; g.lineWidth = 0.9; g.stroke();
  // chrome side moulding (stops at the arches, which are drawn over it)
  g.fillStyle = lg(0, 128, 0, 131, [[0, 'rgba(232,236,239,0.9)'], [1, 'rgba(70,76,82,0.9)']]); g.fillRect(31, 128.5, 344, 2.2);
  // nose: head lamp with chrome bezel, amber indicator on the wing, bumper, grille edge
  g.fillStyle = lg(0, 132, 0, 156, [[0, '#272a2e'], [1, '#08090a']]); rr(366, 132, 13, 24, 3); g.fill();
  g.fillStyle = 'rgba(255,255,255,0.28)'; g.fillRect(367, 133, 11, 1);
  g.fillStyle = lg(366, 0, 378, 0, [[0, '#101214'], [1, '#2a2d31']]); g.fillRect(370, 112, 6, 18);                     // grille edge
  g.beginPath(); g.arc(365, 105, 14, 0, 7); g.fillStyle = lg(0, 91, 0, 119, [[0, '#f6f8f9'], [0.5, '#8a9096'], [1, '#d3d7da']]); g.fill();
  g.beginPath(); g.arc(365, 105, 11.2, 0, 7); g.fillStyle = '#2a2c2f'; g.fill();
  const hl = g.createRadialGradient(362, 101, 1, 365, 105, 10.5); hl.addColorStop(0, '#ffffff'); hl.addColorStop(0.45, '#fbf5dd'); hl.addColorStop(1, '#a29a74');
  g.beginPath(); g.arc(365, 105, 10.4, 0, 7); g.fillStyle = hl; g.fill();
  g.strokeStyle = 'rgba(110,100,70,0.7)'; g.lineWidth = 1; g.beginPath(); g.arc(365, 105, 6, 0, 7); g.stroke();
  g.fillStyle = 'rgba(255,255,255,0.85)'; g.beginPath(); g.arc(361.5, 101.5, 2, 0, 7); g.fill();
  rr(340, 79.5, 20, 7, 2); g.fillStyle = lg(0, 79, 0, 87, [[0, '#ffc766'], [1, '#a95d14']]); g.fill(); g.strokeStyle = '#a7adb2'; g.lineWidth = 0.9; g.stroke();
  rr(316, 100, 9, 3, 1.5); g.fillStyle = '#b8731f'; g.fill();                                                          // side repeater
  // door mirror and its arm
  g.fillStyle = '#0c0d0f'; g.fillRect(297, 79, 7, 5);
  rr(298, 56, 16, 25, 5.5); g.fillStyle = lg(0, 56, 0, 81, [[0, '#444b52'], [0.25, '#15181b'], [1, '#050506']]); g.fill();
  g.fillStyle = 'rgba(255,255,255,0.35)'; g.fillRect(301, 58.4, 9, 1);
  // rear: tail lamp, bumper
  rr(28, 92, 6, 24, 2); g.fillStyle = lg(0, 92, 0, 116, [[0, '#d63a2e'], [1, '#6e1511']]); g.fill();
  g.fillStyle = '#d99a3a'; g.fillRect(28, 86, 6, 5);
  g.fillStyle = lg(0, 134, 0, 156, [[0, '#2a2d31'], [1, '#08090a']]); rr(16, 134, 15, 22, 3); g.fill();
  // side steps
  g.fillStyle = '#0b0c0d'; g.fillRect(150, 149, 5, 8); g.fillRect(232, 149, 5, 8);
  rr(138, 155, 108, 9, 2.5); g.fillStyle = lg(0, 155, 0, 164, [[0, '#3a3e43'], [0.2, '#1b1d20'], [1, '#050506']]); g.fill();
  g.fillStyle = 'rgba(255,255,255,0.4)'; g.fillRect(140, 155.4, 104, 0.9); g.fillStyle = 'rgba(255,255,255,0.12)'; for (let x = 143; x < 243; x += 5) g.fillRect(x, 157.3, 1.6, 4);
  // wheel arches (dark), wheels, flared arch rims
  for (const wx of WX) { g.save(); g.beginPath(); g.rect(0, 0, 380, 158); g.clip(); g.fillStyle = '#020203'; g.beginPath(); g.arc(wx, CY, 44, 0, 7); g.fill(); g.restore(); }
  for (const wx of WX) {
    const tr = g.createRadialGradient(wx - 7, CY - 12, 4, wx, CY, 38); tr.addColorStop(0, '#2d2f33'); tr.addColorStop(0.5, '#151618'); tr.addColorStop(1, '#050506');
    g.fillStyle = tr; g.beginPath(); g.arc(wx, CY, 38, 0, 7); g.fill();                                              // low-profile tyre
    g.strokeStyle = 'rgba(255,255,255,0.07)'; g.lineWidth = 1; g.beginPath(); g.arc(wx, CY, 32.5, 0, 7); g.stroke();
    g.strokeStyle = '#000'; g.lineWidth = 1.2; g.beginPath(); g.arc(wx, CY, 37.5, 0, 7); g.stroke();
    g.fillStyle = lg(0, CY - 28, 0, CY + 28, [[0, '#f1f4f6'], [0.5, '#7f868c'], [1, '#c8cdd1']]); g.beginPath(); g.arc(wx, CY, 28, 0, 7); g.fill();   // rim lip
    const dk = g.createRadialGradient(wx - 5, CY - 7, 2, wx, CY, 25.5); dk.addColorStop(0, '#34383d'); dk.addColorStop(1, '#0a0b0d');
    g.fillStyle = dk; g.beginPath(); g.arc(wx, CY, 25.6, 0, 7); g.fill();
    g.fillStyle = '#6d7378'; g.beginPath(); g.arc(wx, CY, 19.5, 0, 7); g.fill(); g.fillStyle = '#1a1c1f'; g.beginPath(); g.arc(wx, CY, 12.5, 0, 7); g.fill();   // brake disc
    g.strokeStyle = 'rgba(0,0,0,0.35)'; g.lineWidth = 0.8; g.beginPath(); g.arc(wx, CY, 16, 0, 7); g.stroke();
    g.fillStyle = '#8f1d1d'; g.beginPath(); g.arc(wx, CY, 19.5, -0.75, 0.35); g.arc(wx, CY, 12.5, 0.35, -0.75, true); g.closePath(); g.fill();   // dark red caliper
    for (let i = 0; i < 10; i++) {                                                                                      // 10 double spokes
      const a = i * Math.PI / 5 + 0.31, v = Math.round(168 + 70 * -Math.sin(a));
      g.save(); g.translate(wx, CY); g.rotate(a); g.fillStyle = 'rgb(' + v + ',' + (v + 3) + ',' + (v + 6) + ')';
      poly([[6, -1.2], [24.5, -4.6], [24.5, -2], [6, -0.1]]); g.fill(); poly([[6, 0.1], [24.5, 2], [24.5, 4.6], [6, 1.2]]); g.fill();
      g.fillStyle = 'rgba(0,0,0,0.35)'; g.fillRect(8, -0.1, 16, 0.2); g.restore();
    }
    g.strokeStyle = '#a4aaaf'; g.lineWidth = 1.3; g.beginPath(); g.arc(wx, CY, 24.6, 0, 7); g.stroke();
    g.fillStyle = '#2a2d31'; g.beginPath(); g.arc(wx, CY, 6.2, 0, 7); g.fill(); g.fillStyle = '#8d949a'; g.beginPath(); g.arc(wx, CY, 3.4, 0, 7); g.fill();
    g.fillStyle = '#1d1f22'; for (let i = 0; i < 5; i++) { g.beginPath(); g.arc(wx + 4.7 * Math.cos(i * 1.2566), CY + 4.7 * Math.sin(i * 1.2566), 0.8, 0, 7); g.fill(); }
    g.save(); g.beginPath(); g.rect(0, 0, 380, 163); g.clip();                                                         // squared flare over the arch
    g.strokeStyle = lg(0, CY - 52, 0, CY, [[0, '#2f3338'], [1, '#0e0f11']]); g.lineWidth = 7; g.beginPath(); g.arc(wx, CY, 47.5, Math.PI, 0); g.stroke();
    g.strokeStyle = 'rgba(255,255,255,0.28)'; g.lineWidth = 0.9; g.beginPath(); g.arc(wx, CY, 51.2, Math.PI * 1.06, Math.PI * 1.94); g.stroke();
    g.restore();
  }
  // spare wheel on the tail door with a plain cover (no emblem)
  g.fillStyle = '#0c0d0f'; g.fillRect(22, 90, 7, 28);
  rr(2, 62, 24, 86, 10); g.fillStyle = lg(2, 0, 26, 0, [[0, '#2e3136'], [0.4, '#141517'], [1, '#050506']]); g.fill();
  g.save(); rr(2, 62, 24, 86, 10); g.clip(); g.fillStyle = lg(0, 62, 0, 148, [[0, 'rgba(255,255,255,0.20)'], [0.18, 'rgba(255,255,255,0)'], [0.8, 'rgba(0,0,0,0)'], [1, 'rgba(0,0,0,0.4)']]); g.fillRect(2, 62, 24, 86);
  g.fillStyle = 'rgba(0,0,0,0.55)'; g.fillRect(2, 104, 24, 1.3); g.fillStyle = 'rgba(255,255,255,0.10)'; g.fillRect(2, 105.3, 24, 0.8); g.restore();
  const out = [c];
  for (const w of [380, 190]) { const m = document.createElement('canvas'); m.width = w; m.height = w * 200 / 380; const mg = m.getContext('2d'); mg.imageSmoothingQuality = 'high'; mg.drawImage(out[out.length - 1], 0, 0, m.width, m.height); out.push(m); }
  return out;
}
// Vehicle ground shadow in the car's shape (SUV and ambulance, profile in XS_VEH[type].shd): footprint (3.8 x 1.8) darker right under the car + the side silhouette (box, roof,
// windscreen, bonnet, spare wheel, wheels) cast on the asphalt in the light direction of the trees' shadows (towards +x and the
// camera), soft edges and dark contact patches under the tyres. Baked once per driving direction into a plan-view alpha sprite
// (own box blur, no canvas filter); per frame it is drawn as 4 affine strips mapped onto the ground plane.
const XS_SHD = { lx: 0.3, lz: -0.24, ppu: 40, pad: 0.3, N: 2 };   // 2 affine strips (was 4): shadow / beam sprites are soft, the perspective error stays invisible
let xsVehShd = {};
function xsVehShadowSprite(type, dir) {
  const key = type + dir;
  if (xsVehShd[key]) return xsVehShd[key];
  const A = XS_VEH[type], V = A.shd, S = XS_SHD, L = A.L, D = A.D, hR = V.hMax;
  const X0 = -L / 2 - S.pad + Math.min(0, S.lx * hR), X1 = L / 2 + S.pad + Math.max(0, S.lx * hR);
  const Z0 = -D / 2 - S.pad + Math.min(0, S.lz * hR), Z1 = D / 2 + S.pad + Math.max(0, S.lz * hR);
  const w = Math.ceil((X1 - X0) * S.ppu), h = Math.ceil((Z1 - Z0) * S.ppu);
  const at = f => dir > 0 ? -L / 2 + f * L : L / 2 - f * L;
  const layer = draw => { const c = document.createElement('canvas'); c.width = w; c.height = h; const g = c.getContext('2d'); g.fillStyle = '#000'; draw(g); return c; };
  const pt = (g, X, y, Z, first) => { const u = (X + S.lx * y - X0) * S.ppu, v = (Z + S.lz * y - Z0) * S.ppu; if (first) g.moveTo(u, v); else g.lineTo(u, v); };
  const sweep = (g, prof, za, zb) => { for (let Z = za; Z <= zb + 1e-6; Z += 2 / S.ppu) { g.beginPath(); prof.forEach(([X, y], i) => pt(g, X, y, Z, i === 0)); g.closePath(); g.fill(); } };
  const circ = (fx, cy, r) => { const p = []; for (let i = 0; i < 18; i++) { const a = i * Math.PI / 9; p.push([at(fx) + r * Math.cos(a), cy + r * Math.sin(a)]); } return p; };
  const cast = layer(g => {                                                                             // side outline (box, roof, windscreen, bonnet, wheels)
    sweep(g, V.prof.map(([f, y]) => [at(f), y]), -D / 2 + 0.03, D / 2 - 0.03);
    if (V.spare) sweep(g, V.spare.map(([f, y]) => [at(f), y]), -0.4, 0.4);                             // spare wheel on the tail door
    for (const fx of V.wf) for (const zs of [-1, 1]) sweep(g, circ(fx, V.wy, V.wr), zs > 0 ? D / 2 - 0.28 : -D / 2 + 0.02, zs > 0 ? D / 2 - 0.02 : -D / 2 + 0.28);
  });
  const foot = layer(g => { const xa = Math.min(at(V.f0), at(V.f1)), xb = Math.max(at(V.f0), at(V.f1));
    g.fillRect((xa - X0) * S.ppu, (-D / 2 - Z0) * S.ppu, (xb - xa) * S.ppu, D * S.ppu); });
  const cont = layer(g => { for (const fx of V.wf) for (const Z of [-D / 2 + 0.15, D / 2 - 0.15]) {
    g.beginPath(); g.ellipse((at(fx) - X0) * S.ppu, (Z - Z0) * S.ppu, 0.3 * S.ppu, 0.13 * S.ppu, 0, 0, Math.PI * 2); g.fill(); } });
  const alpha = (c, rad) => xsBlurAlpha(c, w, h, rad);
  const aC = alpha(cast, Math.round(0.17 * S.ppu)), aF = alpha(foot, Math.round(0.13 * S.ppu)), aK = alpha(cont, Math.max(1, Math.round(0.03 * S.ppu)));
  const out = document.createElement('canvas'); out.width = w; out.height = h;
  const og = out.getContext('2d'), img = og.createImageData(w, h), px = img.data;
  for (let i = 0; i < w * h; i++) px[i * 4 + 3] = Math.round(255 * (1 - (1 - 0.55 * aC[i]) * (1 - 0.35 * aF[i]) * (1 - 0.75 * aK[i])));
  og.putImageData(img, 0, 0);
  return xsVehShd[key] = { c: out, X0, X1, Z0, Z1, w, h };
}
// SUV head lamp light on the asphalt: two faint, low cones (one per lamp) that start a little ahead of the nose, widen and fade
// out with soft edges (it is daytime). Baked once per direction into a plan-view sprite and mapped onto the ground like the shadow,
// so the perspective is right; drawn after the shadow so the shadow never darkens it.
const XS_BEAM = { len: 4.6, half: 0.2, a: 0.2, ppu: 40, zl: 0.6, blur: 0.12 };
let xsSuvBeamS = null;
function xsSuvBeamSprite(dir) {
  if (!xsSuvBeamS) xsSuvBeamS = {};
  if (xsSuvBeamS[dir]) return xsSuvBeamS[dir];
  const A = XS_VEH.suv, B = XS_BEAM, ppu = B.ppu, fx = dir * (A.L / 2 - 0.03);
  const reach = B.len + 0.5, side = B.zl + Math.tan(B.half) * B.len + 0.5;
  const X0 = dir > 0 ? fx - 0.3 : fx - reach, X1 = dir > 0 ? fx + reach : fx + 0.3, Z0 = -side, Z1 = side;
  const w = Math.ceil((X1 - X0) * ppu), h = Math.ceil((Z1 - Z0) * ppu);
  const c = document.createElement('canvas'); c.width = w; c.height = h; const g = c.getContext('2d');
  for (const zl of [-B.zl, B.zl]) {
    const ox = (fx - X0) * ppu, oy = (zl - Z0) * ppu, r = B.len * ppu, a0 = dir > 0 ? 0 : Math.PI;
    const k = g.createRadialGradient(ox, oy, 0, ox, oy, r);
    k.addColorStop(0, 'rgba(0,0,0,0)'); k.addColorStop(0.06, 'rgba(0,0,0,0.8)'); k.addColorStop(0.22, 'rgba(0,0,0,1)');
    k.addColorStop(0.55, 'rgba(0,0,0,0.35)'); k.addColorStop(1, 'rgba(0,0,0,0)');
    g.fillStyle = k; g.beginPath(); g.moveTo(ox, oy); g.arc(ox, oy, r, a0 - B.half, a0 + B.half); g.closePath(); g.fill();
  }
  const a = xsBlurAlpha(c, w, h, Math.round(B.blur * ppu));
  const img = g.createImageData(w, h), px = img.data;
  for (let i = 0; i < w * h; i++) { px[i * 4] = 255; px[i * 4 + 1] = 244; px[i * 4 + 2] = 214; px[i * 4 + 3] = Math.round(255 * B.a * Math.min(1, a[i])); }
  g.clearRect(0, 0, w, h); g.putImageData(img, 0, 0);
  return xsSuvBeamS[dir] = { c, X0, X1, Z0, Z1, w, h };
}
// alpha channel of a canvas, box-blurred twice in both axes (used once when baking, never per frame)
function xsBlurAlpha(c, w, h, rad) {
  const src = c.getContext('2d').getImageData(0, 0, w, h).data, a = new Float32Array(w * h), t = new Float32Array(w * h);
  for (let i = 0; i < w * h; i++) a[i] = src[i * 4 + 3] / 255;
  const pass = (inp, out, n, m, stride, step) => { for (let j = 0; j < m; j++) { let s = 0; const b = j * stride;
    for (let i = -rad; i <= rad; i++) s += inp[b + Math.min(n - 1, Math.max(0, i)) * step];
    for (let i = 0; i < n; i++) { out[b + i * step] = s / (2 * rad + 1); s += inp[b + Math.min(n - 1, i + rad + 1) * step] - inp[b + Math.max(0, i - rad) * step]; } } };
  for (let k = 0; k < 2; k++) { pass(a, t, w, h, w, 1); pass(t, a, h, w, 1, w); }
  return a;
}
// draws a baked plan-view sprite onto the ground around the vehicle as XS_SHD.N affine strips (keeps the perspective right)
function xsPlanDraw(o, s) {
  const N = XS_SHD.N, gp = (X, Z) => [sx(o.x + X, o.z + Z), projY(o.z + Z, 0.004)];
  for (let k = 0; k < N; k++) {
    const za = s.Z0 + (s.Z1 - s.Z0) * k / N, zb = s.Z0 + (s.Z1 - s.Z0) * (k + 1) / N;
    if (o.z + za + K_CAM < NEAR + 0.05) continue;
    const va = s.h * k / N, hs = s.h / N, A = gp(s.X0, za), B = gp(s.X1, za), C = gp(s.X0, zb);
    ctx.save(); ctx.transform((B[0] - A[0]) / s.w, (B[1] - A[1]) / s.w, (C[0] - A[0]) / hs, (C[1] - A[1]) / hs, A[0], A[1]);
    ctx.drawImage(s.c, 0, va, s.w, hs, 0, 0, s.w, hs); ctx.restore();
  }
}
function xsVehShadow(o) { xsPlanDraw(o, xsVehShadowSprite(o.veh, o.dir > 0 ? 1 : -1)); }
function xsSuvBeam(o) { xsPlanDraw(o, xsSuvBeamSprite(o.dir > 0 ? 1 : -1)); }
function xsDrawAmbulance(o) { xsDrawVehicle(o); }
function xsDrawVehicle(o) {
  const A = XS_VEH[o.veh], suv = o.veh === 'suv';
  if (o.wait > 0 || Math.abs(o.x) > A.X0 + 0.5) return;
  const zf = o.z - A.D / 2, zb = o.z + A.D / 2;
  if (zf + K_CAM < NEAR + 0.3) return;
  const x0 = o.x - A.L / 2, x1 = o.x + A.L / 2, AH = A.H;
  ctx.save();
  xsVehClip(o);
  xsVehShadow(o); if (suv) xsSuvBeam(o);
  // elevated-perspective PNG already shows the roof, windscreen, bonnet and both ends: skip every procedural 3D top / end-cap polygon
  const png = suv ? spriteReady(SPRITES.vehSuvSide) : spriteReady(SPRITES.vehAmbSide);
  if (!png) {   // procedural 3D tops only as a fallback until the PNG has loaded
  const fx = o.x > 0.05 ? x0 : (o.x < -0.05 ? x1 : null);                                       // end face towards the street axis
  if (suv) { // top surfaces that match the sprite outline exactly: roof (D pillar .. top of windscreen), sloped windscreen, bonnet
    const at = f => o.dir > 0 ? x0 + f * A.L : x1 - f * A.L, hRoof = AH * 0.88, hBon = AH * 0.57;   // sprite: roof y=24, bonnet y=86 (of 200)
    const fR0 = 0.074, fR1 = 0.705, fB0 = 0.795, fB1 = 0.992, zi = 0.22;                           // sprite x 28 / 268 / 302 / 377 (of 380)
    const scr = p => [sx(p[0], p[2]), projY(p[2], p[1])];
    const area = q => { let a = 0; for (let i = 0; i < 4; i++) { const u = scr(q[i]), v = scr(q[(i + 1) % 4]); a += u[0] * v[1] - v[0] * u[1]; } return a; };
    const roofQ = [P(at(fR0), hRoof, zf), P(at(fR1), hRoof, zf), P(at(fR1), hRoof, zb), P(at(fR0), hRoof, zb)];
    const wsAt = (u, v) => P(at(fR1 + (fB0 - fR1) * u), hRoof + (hBon - hRoof) * u, zf + (zb - zf) * v);
    const wsQ = [wsAt(0, 0), wsAt(1, 0), wsAt(1, 1), wsAt(0, 1)];
    const wsVisible = area(wsQ) * area(roofQ) > 0;                                                    // same winding as the roof = faces the camera
    const roof = () => { quad(roofQ, '#252a31');
      quad([P(at(0.11), hRoof, zf + zi), P(at(0.67), hRoof, zf + zi), P(at(0.67), hRoof, zb - zi), P(at(0.11), hRoof, zb - zi)], '#38414b'); };
    const bonnet = () => { quad([P(at(fB0), hBon, zf), P(at(fB1), hBon, zf), P(at(fB1), hBon, zb), P(at(fB0), hBon, zb)], '#22272d');
      quad([P(at(0.82), hBon, zf + zi), P(at(0.965), hBon, zf + zi), P(at(0.965), hBon, zb - zi), P(at(0.82), hBon, zb - zi)], '#333c46');
      quad([P(at(0.975), hBon, zf), P(at(fB1), hBon, zf), P(at(fB1), hBon, zb), P(at(0.975), hBon, zb)], 'rgba(190,205,220,0.35)'); };  // lit front edge
    const screen = () => { quad(wsQ, '#15181b');                                                       // A pillars + tinted glass + diagonal glare
      quad([wsAt(0.06, 0.07), wsAt(0.97, 0.07), wsAt(0.97, 0.93), wsAt(0.06, 0.93)], '#0e151c');
      quad([wsAt(0.06, 0.30), wsAt(0.97, 0.16), wsAt(0.97, 0.30), wsAt(0.06, 0.46)], 'rgba(255,255,255,0.16)');
      quad([wsAt(0.06, 0.52), wsAt(0.97, 0.38), wsAt(0.97, 0.43), wsAt(0.06, 0.57)], 'rgba(255,255,255,0.09)'); };
    if (wsVisible) { roof(); screen(); bonnet(); } else { bonnet(); roof(); }
    if (fx !== null) { const front = (fx === x1) === (o.dir > 0), ex = front ? at(fB1) : at(fR0), hh = front ? hBon : hRoof;
      quad([P(ex, 0.3, zf), P(ex, hh, zf), P(ex, hh, zb), P(ex, 0.3, zb)], '#202327');
      if (front) { // nose: grille with chrome slats between the head lamps, far head lamp
        quad([P(ex, 0.62, zf + 0.42), P(ex, 1.06, zf + 0.42), P(ex, 1.06, zb - 0.42), P(ex, 0.62, zb - 0.42)], '#0d0f12');
        for (const hy of [0.74, 0.86, 0.98]) quad([P(ex, hy, zf + 0.44), P(ex, hy + 0.025, zf + 0.44), P(ex, hy + 0.025, zb - 0.44), P(ex, hy, zb - 0.44)], 'rgba(200,208,215,0.55)');
        quad([P(ex, 0.8, zb - 0.36), P(ex, 1.07, zb - 0.36), P(ex, 1.07, zb - 0.1), P(ex, 0.8, zb - 0.1)], '#d9d3b4');
        quad([P(ex, 0.3, zf), P(ex, 0.5, zf), P(ex, 0.5, zb), P(ex, 0.3, zb)], '#141619'); } }
  } else { // estate car: top surfaces that match the sprite outline exactly: roof with rails, raked windscreen, sloping bonnet, tailgate, nose
    const at = f => o.dir > 0 ? x0 + f * A.L : x1 - f * A.L, hh = y => (175 - y) / 100;           // sprite y (of 175) -> height in m
    const hRoof = hh(24.5), hWs = hh(88), hBo = hh(99), hTg = hh(110), hNo = hh(120);
    const fR0 = 36 / 420, fR1 = 204 / 420, fB0 = 283 / 420, fB1 = 392 / 420, fN = 0.995, fT = 0.008, zi = 0.2;
    const hb = f => hWs + (hBo - hWs) * (f - fB0) / (fB1 - fB0);
    const scr = p => [sx(p[0], p[2]), projY(p[2], p[1])];
    const area = q => { let a = 0; for (let i = 0; i < 4; i++) { const u = scr(q[i]), v = scr(q[(i + 1) % 4]); a += u[0] * v[1] - v[0] * u[1]; } return a; };
    const roofQ = [P(at(fR0), hRoof, zf), P(at(fR1), hRoof, zf), P(at(fR1), hRoof, zb), P(at(fR0), hRoof, zb)];
    const wsAt = (u, v) => P(at(fR1 + (fB0 - fR1) * u), hRoof + (hWs - hRoof) * u, zf + (zb - zf) * v);
    const wsQ = [wsAt(0, 0), wsAt(1, 0), wsAt(1, 1), wsAt(0, 1)];
    const wsVisible = area(wsQ) * area(roofQ) > 0;
    const roof = () => { quad(roofQ, '#e6e9eb');
      quad([P(at(0.15), hRoof, zf + zi), P(at(0.46), hRoof, zf + zi), P(at(0.46), hRoof, zb - zi), P(at(0.15), hRoof, zb - zi)], '#f6f7f8');
      for (const zr of [zf + 0.17, zb - 0.2]) quad([P(at(0.11), hRoof + 0.005, zr), P(at(0.47), hRoof + 0.005, zr), P(at(0.47), hRoof + 0.005, zr + 0.035), P(at(0.11), hRoof + 0.005, zr + 0.035)], '#8c949a'); };
    const bonnet = () => { quad([P(at(fB0), hWs, zf), P(at(fB1), hBo, zf), P(at(fB1), hBo, zb), P(at(fB0), hWs, zb)], '#e4e7e9');
      quad([P(at(0.70), hb(0.70), zf + zi), P(at(0.92), hb(0.92), zf + zi), P(at(0.92), hb(0.92), zb - zi), P(at(0.70), hb(0.70), zb - zi)], '#f5f6f7');
      quad([P(at(0.9), hb(0.9), zf), P(at(fB1), hBo, zf), P(at(fB1), hBo, zb), P(at(0.9), hb(0.9), zb)], 'rgba(255,255,255,0.45)'); };
    const screen = () => { quad(wsQ, '#c9cdd0');                                                       // A pillars + tinted glass + diagonal glare
      quad([wsAt(0.05, 0.07), wsAt(0.97, 0.07), wsAt(0.97, 0.93), wsAt(0.05, 0.93)], '#17222b');
      quad([wsAt(0.05, 0.30), wsAt(0.97, 0.16), wsAt(0.97, 0.30), wsAt(0.05, 0.46)], 'rgba(255,255,255,0.18)');
      quad([wsAt(0.05, 0.52), wsAt(0.97, 0.38), wsAt(0.97, 0.43), wsAt(0.05, 0.57)], 'rgba(255,255,255,0.10)'); };
    if (wsVisible) { roof(); screen(); bonnet(); } else { bonnet(); roof(); }
    if (fx !== null) { const front = (fx === x1) === (o.dir > 0);
      if (front) { const ex = at(fN);
        quad([P(ex, 0.25, zf), P(ex, hNo, zf), P(ex, hNo, zb), P(ex, 0.25, zb)], '#d6d9dc');
        quad([P(at(fB1), hBo, zf), P(ex, hNo, zf), P(ex, hNo, zb), P(at(fB1), hBo, zb)], '#e8eaec');
        quad([P(ex, 0.5, zf + 0.34), P(ex, 0.74, zf + 0.34), P(ex, 0.74, zb - 0.34), P(ex, 0.5, zb - 0.34)], '#17191c');             // grille
        quad([P(ex, 0.28, zf + 0.3), P(ex, 0.42, zf + 0.3), P(ex, 0.42, zb - 0.3), P(ex, 0.28, zb - 0.3)], '#1b1d20');                // lower intake
        quad([P(ex, hh(113), zb - 0.5), P(ex, hh(98), zb - 0.5), P(ex, hh(98), zb - 0.08), P(ex, hh(113), zb - 0.08)], '#cfd6db');     // far head lamp
        quad([P(ex, hh(111), zb - 0.34), P(ex, hh(101), zb - 0.34), P(ex, hh(101), zb - 0.18), P(ex, hh(111), zb - 0.18)], '#fbf6e2');
      } else { const ex = at(fT), Pl = (t, z) => P(at(fT + (fR0 - fT) * t), hTg + (hRoof - hTg) * t, z);
        quad([P(ex, 0.25, zf), P(ex, hTg, zf), P(ex, hTg, zb), P(ex, 0.25, zb)], '#cdd1d4');
        quad([Pl(0, zf), Pl(1, zf), Pl(1, zb), Pl(0, zb)], '#dfe2e4');
        quad([Pl(0.25, zf + 0.2), Pl(0.88, zf + 0.2), Pl(0.88, zb - 0.2), Pl(0.25, zb - 0.2)], '#18222b');                              // tailgate window
        for (const [za, zb2] of [[zf + 0.03, zf + 0.17], [zb - 0.17, zb - 0.03]]) quad([Pl(0.02, za), Pl(0.5, za), Pl(0.5, zb2), Pl(0.02, zb2)], '#b8261f');   // tail lamps
        quad([P(ex, 0.3, zf + 0.2), P(ex, 0.4, zf + 0.2), P(ex, 0.4, zb - 0.2), P(ex, 0.3, zb - 0.2)], '#1b1d20'); } }
  }
  }
  const xl = sx(x0, zf), xr = sx(x1, zf), yt = projY(zf, AH), yb = projY(zf, 0);
  const spr = suv ? xsSuvSprite(xr - xl) : xsAmbSprite(xr - xl);
  const sw = xr - xl;
  // PNG: natural aspect ratio, bottom of the wheels on the ground line yb; painted fallback keeps the old box
  const sh = png ? sw * spr.naturalHeight / spr.naturalWidth : yb - yt, sy = png ? yb - sh : yt;
  ctx.save();
  if (o.dir > 0) ctx.drawImage(spr, xl, sy, sw, sh);
  else { ctx.translate(xr, 0); ctx.scale(-1, 1); ctx.drawImage(spr, 0, sy, sw, sh); }
  ctx.restore();
  const u = scaleX * persp(zf);
  if (!suv && spr === SPRITES.vehAmbSide) { // redesigned PNG already has the light bar: only the alternating blue / red flash glow on its two lenses
    const ph = Math.floor(time * 7) % 2;   // lens boxes in the 760x317 elevated sprite: blue x 298-322, red x 335-358, y 2-62
    [[298, 322, ph ? '#3d7bff' : '#ff4339'], [335, 358, ph ? '#ff4339' : '#3d7bff']].forEach(([xa, xb, col]) => {
      const fa = xa / 760, fb = xb / 760;
      const cxp = o.dir > 0 ? xl + (fa + fb) / 2 * sw : xr - (fa + fb) / 2 * sw;
      const cyp = sy + 32 / 317 * sh, rw = (fb - fa) * sw, rh = 60 / 317 * sh;
      ctx.fillStyle = col; ctx.globalAlpha = 0.38;
      ctx.beginPath(); ctx.ellipse(cxp, cyp, rw * 1.1, rh * 0.75, 0, 0, Math.PI * 2); ctx.fill();
      ctx.globalAlpha = 0.55;
      ctx.beginPath(); ctx.ellipse(cxp, cyp, rw * 0.55, rh * 0.4, 0, 0, Math.PI * 2); ctx.fill();
      ctx.globalAlpha = 1;
    });
  } else if (!suv) { // roof light bar (3D, standing on the roof): dark housing, two lenses flashing blue / red alternately, small halo
    const atF = f => o.dir > 0 ? x0 + f * A.L : x1 - f * A.L, zc = (zf + zb) / 2, zn = zc - 0.17, zr = zc + 0.17, y0 = 1.5, y1 = 1.6;
    const ph = Math.floor(time * 7) % 2, cols = [ph ? '#ff4339' : '#3d7bff', ph ? '#3d7bff' : '#ff4339'], bx0 = atF(0.267), bx1 = atF(0.467);
    quad([P(bx0, y0, zn), P(bx1, y0, zn), P(bx1, y1, zn), P(bx0, y1, zn)], '#1f2328');
    quad([P(bx0, y1, zn), P(bx1, y1, zn), P(bx1, y1, zr), P(bx0, y1, zr)], '#2b3137');
    const u = scaleX * persp(zn);
    [[0.28, 0.364], [0.37, 0.455]].forEach(([fa, fb], k) => { const la = atF(fa), lb = atF(fb);
      quad([P(la, 1.515, zn), P(lb, 1.515, zn), P(lb, 1.585, zn), P(la, 1.585, zn)], cols[k]);
      ctx.globalAlpha = 0.85; quad([P(la, y1, zn + 0.03), P(lb, y1, zn + 0.03), P(lb, y1, zr - 0.03), P(la, y1, zr - 0.03)], cols[k]); ctx.globalAlpha = 1;
      ctx.fillStyle = cols[k]; ctx.globalAlpha = 0.22; ctx.beginPath(); ctx.arc(sx((la + lb) / 2, zn), projY(zn, 1.55), 0.26 * u, 0, Math.PI * 2); ctx.fill(); ctx.globalAlpha = 1; });
  }
  ctx.restore();
}
// the houses in front of the cross street hide everything outside road + sidewalks
function xsVehClip(o) {
  const c0 = o.wc0 - distance;
  if (c0 + K_CAM > NEAR + 0.2) {
    const cl = sx(-(ROAD_HALF + SW_W), c0), cr = sx(ROAD_HALF + SW_W, c0);
    ctx.beginPath(); ctx.rect(cl, 0, cr - cl, H); ctx.clip();
  }
}
// warnings before the vehicle is visible: ambulance = flashing blue / red wash on the house wall on its side,
// SUV = its head lamp beams on the asphalt ahead of it (no flashing)
function xsAmbGlow() {
  for (const o of obstacles) {
    const C = XS_VEH[o.veh];
    if (!C || o.got) continue;
    const c0 = o.wc0 - distance;
    if (c0 + K_CAM < NEAR + 1 || c0 > 95) continue;
    if (o.veh === 'suv') { // while hidden: only its light cone shows (once visible it is drawn with the car, above its shadow)
      if (o.wait > 0 || Math.abs(o.x) > C.X0 + 0.5) { ctx.save(); xsVehClip(o); xsSuvBeam(o); ctx.restore(); }
      continue;
    }
    if (Math.abs(o.x) - C.L / 2 < ROAD_HALF + SW_W - 0.5) continue;   // (the car is in view: its own light bar flashes, no wash on the wall)
    const s = o.x < 0 ? -1 : 1, wx = s * (ROAD_HALF + SW_W), ph = Math.floor(time * 7) % 2;
    quad([P(wx, 0.3, c0 - 7), P(wx, 4.4, c0 - 7), P(wx, 4.4, c0 - 0.4), P(wx, 0.3, c0 - 0.4)], ph ? 'rgba(70,120,255,0.20)' : 'rgba(255,70,60,0.17)');
  }
}

// ----- extras drawn together with the houses (depth sorted with them) -----
function xsCityItems(items, zFar) {
  xsFrame();
  for (const q of XS_LIST) {
    if (q.c1 > zFar || q.c1 < -6) continue;
    items.push({ z: q.c1 + 0.1, kind: 'x', fn: () => xsDrawFrontage(q, q.c1 < 60) });
    if (q.v === 'A') xsItemsA(items, q); else xsItemsB(items, q);
  }
}

// ----- variant A: simple cross street -----
function xsGroundA(q) {
    // dashed centre line of the cross street
    for (const s of [-1, 1]) for (let x = ROAD_HALF + 2; x < 40; x += 3.2) {
      if (Math.max(sx(s * x, q.mid), sx(s * (x + 1.6), q.mid)) < -40 || Math.min(sx(s * x, q.mid), sx(s * (x + 1.6), q.mid)) > W + 40) continue;
      quad([P(s * x, 0.004, q.mid - 0.05), P(s * (x + 1.6), 0.004, q.mid - 0.05), P(s * (x + 1.6), 0.004, q.mid + 0.05), P(s * x, 0.004, q.mid + 0.05)], 'rgba(225,222,210,0.78)');
    }
}
function xsItemsA(items, q) {
    // parked cars at the far kerb of the cross street
    for (const s of [-1, 1]) {
      const id = q.m * 13 + (s > 0 ? 1 : 0);
      if (q.r0 > 90 || hsh(id * 7) < 0.3) continue;
      const cx = s * (8 + hsh(id * 3) * 3), zc = q.r1 - 1.15;
      const cols = XS_CAR_COLS[Math.floor(hsh(id * 11) * XS_CAR_COLS.length)];
      items.push({ z: zc, kind: 'x', fn: () => xsDrawCar(cx, zc, cols) });
    }
}

// ----- variant B: avenue with tram tracks -----
function xsGroundB(q) {
    // tram avenue: two tracks in a lighter cobbled bed, rails across the whole width
    for (const tz of [q.mid - 2.4, q.mid + 2.4]) {
      quad([P(-XS_XMAX, 0.003, tz - 1.25), P(XS_XMAX, 0.003, tz - 1.25), P(XS_XMAX, 0.003, tz + 1.25), P(-XS_XMAX, 0.003, tz + 1.25)], 'rgba(160,156,146,0.42)');
      for (const rz of [tz - 0.72, tz + 0.72]) {
        quad([P(-XS_XMAX, 0.012, rz - 0.05), P(XS_XMAX, 0.012, rz - 0.05), P(XS_XMAX, 0.012, rz + 0.05), P(-XS_XMAX, 0.012, rz + 0.05)], '#5d6064');
        quad([P(-XS_XMAX, 0.0125, rz - 0.015), P(XS_XMAX, 0.0125, rz - 0.015), P(XS_XMAX, 0.0125, rz + 0.015), P(-XS_XMAX, 0.0125, rz + 0.015)], 'rgba(235,235,240,0.55)');
      }
    }
}
function xsItemsB(items, q) {
    // a tram standing at the stop on the far track, right side
    if (q.r0 < 90) { const tz = q.mid + 2.4; items.push({ z: tz, kind: 'x', fn: () => xsDrawTram(18, tz) }); }
}

// ----- a generic parked car: two boxes, dark wheels, soft shadow -----
const XS_CAR_COLS = [['#7a2e2e', '#8d3b3b', '#5c2121'], ['#2f4f6f', '#3d6288', '#223a52'], ['#d8d4c8', '#ece8dc', '#a8a498'], ['#3b5d3a', '#4b7449', '#2a432a']];
function xsDrawCar(cx, z, c) {
  if (z + K_CAM < NEAR + 0.5) return;
  const zf = z - 0.9;
  shadow(cx, z, 2.4, 0.35);
  for (const dx of [-1.45, 1.45]) quad([P(cx + dx - 0.36, 0, zf - 0.01), P(cx + dx - 0.36, 0.55, zf - 0.01), P(cx + dx + 0.36, 0.55, zf - 0.01), P(cx + dx + 0.36, 0, zf - 0.01)], '#17191b');
  drawBox(cx, z, 4.3, 1.8, 0.75, 0.25, { front: c[0], top: c[1], side: c[2] });
  drawBox(cx - 0.15, z, 2.3, 1.6, 0.6, 1.0, { front: '#33475a', top: c[1], side: '#26333f' });
  quad([P(cx + 1.9, 0.5, zf - 0.01), P(cx + 1.9, 0.75, zf - 0.01), P(cx + 2.1, 0.75, zf - 0.01), P(cx + 2.1, 0.5, zf - 0.01)], '#f2e6b0'); // lamp
}

// ----- a generic tram standing in the cross street: cream body, red band, window strip -----
function xsDrawTram(cx, z) {
  if (z + K_CAM < NEAR + 0.5) return;
  const zf = z - 1.2, L = 18, x0 = cx - L / 2, x1 = cx + L / 2;
  shadow(cx, z, 9.5, 0.3);
  drawBox(cx, z, L, 2.4, 3.1, 0.45, { front: '#e6dfcf', top: '#bdb7a8', side: '#a9a395' });
  quad([P(x0, 0.45, zf - 0.01), P(x0, 1.1, zf - 0.01), P(x1, 1.1, zf - 0.01), P(x1, 0.45, zf - 0.01)], '#b83a2c');
  for (let i = 0; i < 8; i++) {
    const a = x0 + 0.5 + i * 2.2, b = a + 1.7;
    quad([P(a, 1.6, zf - 0.01), P(a, 2.9, zf - 0.01), P(b, 2.9, zf - 0.01), P(b, 1.6, zf - 0.01)], '#33475a');
    quad([P(a, 2.35, zf - 0.012), P(a, 2.9, zf - 0.012), P(b, 2.9, zf - 0.012), P(b, 2.35, zf - 0.012)], 'rgba(255,255,255,0.14)');
  }
  quad([P(x0, 3.4, zf - 0.01), P(x0, 3.55, zf - 0.01), P(x1, 3.55, zf - 0.01), P(x1, 3.4, zf - 0.01)], '#8f8a7d');
  for (const dx of [-6.2, -4.7, 4.7, 6.2]) quad([P(cx + dx - 0.45, 0, zf - 0.015), P(cx + dx - 0.45, 0.5, zf - 0.015), P(cx + dx + 0.45, 0.5, zf - 0.015), P(cx + dx + 0.45, 0, zf - 0.015)], '#222629');
}

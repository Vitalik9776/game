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
            drawGroundImage(ctx, asphaltTex, xa, xb, Math.max(za, -3), zb, 0, (xb - xa) / 2.083, 2.5, ph, 1);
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
      const w = 6 + hsh(id * 3) * 4, h = 4.5 + hsh(id * 5) * 7.5;
      const xa = s * x, xb = s * Math.min(x + w, XS_XMAX);
      x += w; j++;
      const sa = sx(xa, zw), sb = sx(xb, zw);
      if (Math.max(sa, sb) < -60 || Math.min(sa, sb) > W + 60) continue;
      const col = BLD_COLORS[Math.floor(hsh(id * 17) * BLD_COLORS.length)];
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
  for (const q of XS_LIST) {
    if (q.r0 > 95 || q.r0 - 4.9 + K_CAM < NEAR + 0.5) continue;
    const st = xsSignalState(q.m);
    for (const s of [-1, 1]) xsMast(s, q.r0 - 4.9, st);   // 0.5 before the stop line, on the side the rider arrives from
  }
}

// rows of normal obstacles are not spawned around an intersection (only oncoming cars pass there, see traffic.js)
function xsRowBlocked(wz) {
  const span = 6 * XS_BLOCK_ROWS, m0 = Math.floor(wz / span);
  for (let m = m0 - 1; m <= m0 + 1; m++) {
    const w0 = (m * XS_BLOCK_ROWS + XS_AT) * 6;
    if (wz > w0 - 16 && wz < w0 + 6 * xsGapRows(m) + 6) return true;
  }
  return false;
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

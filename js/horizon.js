'use strict';

// ---------- Horizon: how the far end of the street is closed ----------
// The city is only built up to DRAW_DIST + 10 (80 world units). Beyond that the road, the sidewalks and the
// house rows simply stop, and a grey strip of backdrop plus the skyline show through at the vanishing point.
// Hooks (called from world.js / hud.js): HZ_FAR, HZ_TEX_FAR, hzGroundFar, hzBeforeCity, hzAfterCity.
// Variant: B

const HZ_TEX_FAR = DRAW_DIST + 10; // textured ground / detailed houses stop here (as before)
const HZ_FAR = 900;                // flat road / sidewalks / ground continue almost to the horizon
const HZ_CITY_FAR = 330;           // far LOD houses are built up to here

const HZ_HAZE_RGB = [246, 215, 167]; // sky colour at the horizon (see drawBackground)

// ----- flat ground beyond the textured range -----
function hzMixRGB(a, b, k) { return [Math.round(a[0] + (b[0] - a[0]) * k), Math.round(a[1] + (b[1] - a[1]) * k), Math.round(a[2] + (b[2] - a[2]) * k)]; }
function hzRGB(c) { return 'rgb(' + c[0] + ',' + c[1] + ',' + c[2] + ')'; }
function hzHex(hex) { const n = parseInt(hex.slice(1), 16); return [(n >> 16) & 255, (n >> 8) & 255, n & 255]; }
function hzPoly(c, pts, fill) {
  c.beginPath();
  if (!pathWorld(c, pts)) return;
  c.fillStyle = fill; c.fill();
}
function hzGroundFar(c, z0) {
  // average colours of the textures, fading towards the haze colour at the horizon (aerial perspective)
  const yNear = projY(z0, 0), yFar = horizonY;
  const k1 = 0;
  function grad(rgb) {
    const g = c.createLinearGradient(0, yNear, 0, yFar);
    g.addColorStop(0, hzRGB(rgb)); g.addColorStop(1, hzRGB(hzMixRGB(rgb, HZ_HAZE_RGB, k1)));
    return g;
  }
  const sw = ROAD_HALF + SW_W;
  hzPoly(c, [P(-ROAD_HALF, 0, z0), P(ROAD_HALF, 0, z0), P(ROAD_HALF, 0, HZ_FAR), P(-ROAD_HALF, 0, HZ_FAR)], grad([75, 76, 79]));
  for (const s of [-1, 1])
    hzPoly(c, [P(s * ROAD_HALF, 0.12, z0), P(s * sw, 0.12, z0), P(s * sw, 0.12, HZ_FAR), P(s * ROAD_HALF, 0.12, HZ_FAR)], grad([186, 183, 175]));
}

// ----- far LOD houses and trees: flat shapes only, no windows, no gradients -----
const HZ_BLD_RGB = BLD_COLORS.map(hzHex), HZ_ROOF_RGB = ROOF_COLORS.map(hzHex);
function hzDrawFarBuilding(b, side, k) {
  const sw = ROAD_HALF + SW_W;
  const xin = side * (sw - 0.001), xf = side * sw, xb = side * (sw + b.depth);
  const z0 = b.z, z1 = b.z + b.len, h = b.h;
  const base = HZ_BLD_RGB[BLD_COLORS.indexOf(b.col)];
  const col = hzMixRGB(base, HZ_HAZE_RGB, k);
  const dark = hzMixRGB([base[0] * 0.78, base[1] * 0.78, base[2] * 0.78], HZ_HAZE_RGB, k);
  hzPoly(ctx, [P(xin, 0, z0), P(xin, h, z0), P(xin, h, z1), P(xin, 0, z1)], hzRGB(col));
  // the rows of windows, averaged into one darker band
  hzPoly(ctx, [P(xin, 1.2, z0), P(xin, h - 0.4, z0), P(xin, h - 0.4, z1), P(xin, 1.2, z1)], 'rgba(46,66,96,' + (0.26 * (1 - k * 0.7)).toFixed(2) + ')');
  hzPoly(ctx, [P(xf, 0, z0), P(xb, 0, z0), P(xb, h, z0), P(xf, h, z0)], hzRGB(dark));
  if (b.pitched) {
    const rc = hzMixRGB(HZ_ROOF_RGB[ROOF_COLORS.indexOf(b.roof)], HZ_HAZE_RGB, k), xm = side * (sw + b.depth / 2);
    hzPoly(ctx, [P(xin, h, z0), P(xm, h + b.roofH, z0), P(xm, h + b.roofH, z1), P(xin, h, z1)], hzRGB(rc));
  } else {
    hzPoly(ctx, [P(xf, h, z0), P(xb, h, z0), P(xb, h, z1), P(xf, h, z1)], hzRGB(hzMixRGB([base[0] * 0.6, base[1] * 0.6, base[2] * 0.6], HZ_HAZE_RGB, k)));
  }
}
function hzDrawFarTree(x, z, k) {
  if (nearD(x, 3.0, z) < 0) return;
  const u = scaleX * persp(z), bx = sx(x, z), yb = projY(z, 0.12);
  ctx.fillStyle = hzRGB(hzMixRGB([74, 52, 34], HZ_HAZE_RGB, k));
  ctx.fillRect(bx - 0.06 * u, projY(z, 1.7), 0.12 * u, yb - projY(z, 1.7));
  ctx.fillStyle = hzRGB(hzMixRGB([72, 120, 54], HZ_HAZE_RGB, k));
  ctx.beginPath(); ctx.ellipse(bx, projY(z, 2.5), 0.66 * u, 0.9 * u, 0, 0, Math.PI * 2); ctx.fill();
}
function hzFarCity() {
  const period = 6.0;
  const iNear = Math.floor((distance + DRAW_DIST + 10) / period) + 1; // first row beyond the detailed range
  const iFar = Math.floor((distance + HZ_CITY_FAR) / period);
  const trees = [];
  for (let i = iFar; i >= iNear; i--) {
    const z = i * period - distance;
    const k = Math.min(1, Math.max(0, (z - 40) / 260)) * 0;
    if (xsGapRow(i)) continue;
    for (const side of [-1, 1]) {
      const id = i * 2 + (side > 0 ? 1 : 0) + 1000;
      if (envOfRow(i) === 'market') mkFarRow(i, side, z); else hzDrawFarBuilding(cityBuilding(id, z, xsGapRow(i - 1)), side, k);
      if (swTreeHere(i, side)) trees.push({ x: side * SIDE_X, z: z + period * 0.5, k });
    }
    // first row after a cross street: its frontage wall goes right behind the nearer rows
    if (xsGapRow(i - 1)) xsDrawFrontage(xsMake(Math.floor((i - 1) / XS_BLOCK_ROWS)), false);
  }
  for (const t of trees) hzDrawFarTree(t.x, t.z, t.k);
}

function hzAfterCity() { }

function hzBeforeCity() { hzFarCity(); }

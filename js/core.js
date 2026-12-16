'use strict';

const canvas = document.getElementById('c');
let ctx = canvas.getContext('2d');   // let: bake.js temporarily redirects it to an offscreen canvas while it bakes a sprite

// ---------- Layout ----------
let W = 0, H = 0, DPR = 1;
let horizonY, groundY, scaleX, vpX, camH, f;
// Lanes: -1, 0, 1 are the three road lanes, -2 / +2 are the sidewalks (rideable, but lamps and trees stand there)
const LANES = [-2, -1, 0, 1, 2];
const ROAD_LANES = [-1, 0, 1];
// Road lane centres at x = -1.4, 0, 1.4; the sidewalk "lanes" run along the middle of each sidewalk
const LANE_W = 1.4;
const ROAD_HALF = LANE_W * 1.5; // 3 road lanes
const SW_W = 1.6; // sidewalk width
const SIDE_X = ROAD_HALF + SW_W / 2; // centre of a sidewalk
function laneX(l) { return Math.abs(l) >= 2 ? Math.sign(l) * SIDE_X : l * LANE_W; }
function isSidewalk(l) { return Math.abs(l) >= 2; }

// Chase camera: it sits behind and above the rider and looks down the street, so the horizon is in the
// upper part of the screen, the road converges to a vanishing point and the rider rides in the lower third.
// Shifted-lens projection: every point has the same depth (z + K_CAM) for x and y, verticals stay vertical.
// Horizontal and vertical scale are equal (scaleX === f), so the world is not stretched on any screen shape.
let VIS_HORIZON = 0;
let safeTop = 0;             // notch / status bar inset (px), HUD is drawn below it
const CAM_H = 6.5;           // camera height above the road (the rider is ~1.95 tall)
const K_CAM = 6;             // camera distance behind the rider (z = 0)
const F_PROJ = 7.4164;       // focal factor
const HORIZON_FRAC = 0.22;   // horizon line, fraction of the screen height from the top
const RIDER_FRAC = 0.185;    // rider height as a fraction of the screen height
let camLat = 0;              // lateral camera offset (world x)
let follow = 0;              // how much the camera follows the rider sideways (0 when all 5 lanes fit)
function resize() {
  DPR = Math.min(window.devicePixelRatio || 1, 2);
  W = window.innerWidth; H = window.innerHeight;
  safeTop = parseFloat(getComputedStyle(document.getElementById('ui')).paddingTop) || 0;
  canvas.width = Math.round(W * DPR); canvas.height = Math.round(H * DPR);
  ctx.setTransform(DPR, 0, 0, DPR, 0, 0);
  vpX = W / 2;
  const u = H * RIDER_FRAC / 1.95;        // px per world unit at the rider's depth
  scaleX = f = u * K_CAM / F_PROJ;
  camH = CAM_H;
  horizonY = VIS_HORIZON = H * HORIZON_FRAC;
  groundY = horizonY + CAM_H * u;         // screen y of the rider's wheel
  // narrow (portrait) screens cannot show both sidewalks: follow the rider just enough to keep him on screen
  follow = Math.max(0, Math.min(0.7, 1 - (W / 2 - 0.9 * u) / (SIDE_X * u)));
}
window.addEventListener('resize', resize);
window.addEventListener('orientationchange', function () { setTimeout(resize, 250); });
resize();

// perspective: z = distance ahead of the rider
function camDepth(z, y) { return z + K_CAM; } // horizontal distance; independent of height
function persp(z) { return F_PROJ / Math.max(NEAR, camDepth(z, 0)); }
function projY(z, y) { const Z = Math.max(NEAR, camDepth(z, y)); return horizonY + (camH - y) * f * F_PROJ / Z; }
function sx(x, z) { return vpX + (x + cvX(z) - camLat) * scaleX * F_PROJ / Math.max(NEAR, camDepth(z, 0)); }

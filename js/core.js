'use strict';

const canvas = document.getElementById('c');
const ctx = canvas.getContext('2d');

// ---------- Layout ----------
let W = 0, H = 0, DPR = 1;
let horizonY, groundY, scaleX, vpX, camH, f;
const LANES = [-2, -1, 0, 1, 2];

// Off-axis (shifted-lens) projection: the camera looks horizontally down the street, so every point
// has the same depth (z + K_CAM) for x and y, and verticals stay vertical. The horizon line (cy0)
// is placed above the top edge of the screen by shifting the lens.
let VIS_HORIZON = 0;
let safeTop = 0;       // notch / status bar inset (px), HUD is drawn below it
const CAM_H = 7.4164;  // camera height
const K_CAM_BASE = 11.559; // camera distance behind the player plane (z = 0), landscape/desktop
let K_CAM = K_CAM_BASE;
// Mobile portrait: move the camera closer so the rider is ~1.5x larger. Full effect for aspect <= 0.6,
// smoothly fading to none at aspect >= 1 (landscape/desktop unchanged).
const MOBILE_ZOOM = 1.5;
function mobileZoom() {
  const a = W / H;
  let t = Math.max(0, Math.min(1, (1 - a) / 0.4));
  t = t * t * (3 - 2 * t);
  return 1 + (MOBILE_ZOOM - 1) * t;
}
const LOW_CAM_H = 4.691;          // portrait: lower camera (grazing view)
const LOW_HORIZON_OFF = -95.162 / 844; // portrait: horizon line just above the top edge
const F_PROJ = 7.4164;   // focal factor (replaces old K_REF = 6)
const HORIZON_OFF = -97.344 / 576; // horizon line y as fraction of H (above the top edge)
function resize() {
  DPR = Math.min(window.devicePixelRatio || 1, 2);
  W = window.innerWidth; H = window.innerHeight;
  safeTop = parseFloat(getComputedStyle(document.getElementById('ui')).paddingTop) || 0;
  canvas.width = Math.round(W * DPR); canvas.height = Math.round(H * DPR);
  ctx.setTransform(DPR, 0, 0, DPR, 0, 0);
  vpX = W / 2;
  groundY = H * 0.90;
  f = (groundY - H * 0.30) / 2.6; // keep the original focal length (old horizon 30 %, old camH 2.6)
  VIS_HORIZON = H * 0.22;
  horizonY = H * HORIZON_OFF; // horizon line above the top edge
  camH = CAM_H;
  // closer camera on portrait screens; shift the horizon line up so the rider's feet stay at the same height
  const mz = mobileZoom();
  const t = (mz - 1) / (MOBILE_ZOOM - 1); // 0 = landscape/desktop, 1 = full portrait effect
  K_CAM = K_CAM_BASE / mz;               // rider ~1.5x larger on portrait
  camH = CAM_H + (LOW_CAM_H - CAM_H) * t; // lower camera on portrait
  horizonY = H * (HORIZON_OFF + (LOW_HORIZON_OFF - HORIZON_OFF) * t); // stays above the top edge
  // 3 lanes + sidewalks should fit comfortably
  scaleX = Math.min(W * 0.165, H * 0.30) * 0.78; // fit 5 lanes
}
window.addEventListener('resize', resize);
window.addEventListener('orientationchange', function () { setTimeout(resize, 250); });
resize();

// perspective: z = distance ahead (0 near camera)
const Z_CAM = 0; // objects at z=0 are at player plane? We'll put player at z=0 with depth offset
const Z_PLAYER = 1.2; // the player's depth
function camDepth(z, y) { return z + K_CAM; } // horizontal distance; independent of height
function persp(z) { return F_PROJ / Math.max(NEAR, camDepth(z, 0)); }
function projY(z, y) { const Z = Math.max(NEAR, camDepth(z, y)); return horizonY + (camH - y) * f * F_PROJ / Z; }
function sx(x, z) { return vpX + x * scaleX * F_PROJ / Math.max(NEAR, camDepth(z, 0)); }
// Lane centers at x = -1.25, 0, 1.25
const LANE_W = 1.25;
function laneX(l) { return l * LANE_W; }
const ROAD_HALF = LANE_W * 2.5; // 5 lanes
const SW_W = 1.5; // sidewalk width

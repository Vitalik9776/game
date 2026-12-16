'use strict';

// ---------- Offscreen sprite cache: bake a drawing once, then one drawImage per frame ----------
// bakeCanvas() runs a normal drawing function with the global ctx redirected to a new canvas, so the baked picture is made by exactly the
// same code as the live drawing. Sprites are cached by key (type / direction / scale bucket / animation frame); the whole cache is dropped
// when the screen size or DPR changes and the oldest sprites are dropped when it exceeds BAKE_MAX_BYTES.
const BAKE_MAX_BYTES = 32 * 1024 * 1024;
const bakeCache = new Map();
let bakeBytes = 0, bakeEnv = '';

function bakeGet(key) {
  const env = W + 'x' + H + '@' + DPR;
  if (env !== bakeEnv) { bakeCache.clear(); bakeBytes = 0; bakeEnv = env; }
  return bakeCache.get(key);
}
// cssW x cssH: size of the sprite in drawing units; pxScale device pixels per unit; (ox, oy): drawing coordinate of the sprite's top-left corner
function bakeCanvas(key, cssW, cssH, pxScale, ox, oy, fn) {
  const wPx = Math.ceil(cssW * pxScale), hPx = Math.ceil(cssH * pxScale);
  if (wPx < 1 || hPx < 1 || wPx * hPx > 1400000) return null;       // too big (very close): the caller draws it live instead
  const cv = document.createElement('canvas');
  cv.width = wPx; cv.height = hPx;
  const c = cv.getContext('2d');
  c.setTransform(pxScale, 0, 0, pxScale, -ox * pxScale, -oy * pxScale);
  const main = ctx;
  ctx = c;
  try { fn(); } finally { ctx = main; }
  const spr = { cv, w: cssW, h: cssH, ox, oy };
  bakeBytes += wPx * hPx * 4;
  bakeCache.set(key, spr);
  for (const k of bakeCache.keys()) {                                 // oldest first
    if (bakeBytes <= BAKE_MAX_BYTES) break;
    const old = bakeCache.get(k);
    if (old === spr) break;
    bakeBytes -= old.cv.width * old.cv.height * 4; bakeCache.delete(k);
  }
  return spr;
}

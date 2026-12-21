'use strict';

// ---------- Offscreen sprite cache: bake a drawing once, then one drawImage per frame ----------
// bakeCanvas() runs a normal drawing function with the global ctx redirected to a new canvas, so the baked picture is made by exactly the
// same code as the live drawing. Sprites are cached by key (type / direction / scale bucket / animation frame); the whole cache is dropped
// when the screen size or DPR changes and the oldest sprites are dropped when it exceeds BAKE_MAX_BYTES.
const BAKE_MAX_BYTES = 48 * 1024 * 1024;   // drunk frames (~14 MB, pre-baked) + road car sprites without evicting each other
const bakeCache = new Map();
let bakeBytes = 0, bakeEnv = '';

// Pre-warm: everything that would otherwise be baked the first time it appears mid-game (a 5-25 ms hitch on a phone) is baked here
// in small slices while the menu is shown (and during the countdown): the crossing ambulance / SUV sprites with their shadows and light
// cones, all drunk frames, and the glyph of the car warning "!". The queue is rebuilt when the screen size / DPR changes (bakeGet drops the
// cache then). Every job is idempotent: a sprite that is already cached costs nothing.
let bakeWarmEnv = '', bakeWarmJobs = [];
function bakeWarmList() {
  const J = [];
  // intersection vehicle shadows + SUV headlight beams first: baked right away in the menu, long before the first intersection
  for (const t of ['suv', 'ambulance']) for (const d of [1, -1]) J.push(() => xsVehShadowSprite(t, d));
  J.push(() => xsSuvBeamSprite(1), () => xsSuvBeamSprite(-1));
  J.push(() => xsSuvSprite(1e9), () => xsAmbSprite(1e9));
  J.push(() => cvSprites());                                           // blind-bend warning sign + chevron boards (curve.js)
  for (const j of mkJobs()) J.push(j);                                // farmers' market sprites (market.js): goods, figures, gate, bunting
  J.push(odoSprites, softShadowSprite, helmetSprite);
  J.push(likeGlowSprite, energyGlowSprite, magnetSprite, viralAuraSprite, overAuraSprite, critAuraSprite); // glows + Virál/Overcharge auras (entities.js)
  // rasterize the glyphs of in-game texts once: the first strokeText / fillText of a font size costs up to ~10 ms on a phone
  const glyphs = (list) => () => {
    const cv = document.createElement('canvas'); cv.width = cv.height = 8;
    const m = ctx; ctx = cv.getContext('2d'); ctx.setTransform(DPR, 0, 0, DPR, 0, 0);
    try { for (const g of list) text(g[0], 2, 2, g[1], '#fff'); } finally { ctx = m; }
  };
  J.push(glyphs([['!', 40 * ui()], ['Opilost! Olej! Klouže to! Helma tě zachránila! Patrona schladila baterii! Startovní VIRÁL! TURBO START! Brokolice! Banánová slupka klouže! VIRÁL! OVERCHARGE! PŘEBITÍ! Baterie vzplanula! Skoky ×() · Helma Patrona +0123456789 % m', 26 * ui()]]));
  for (let s = 9; s <= 40; s += 4) J.push(glyphs([s, s + 1, s + 2, s + 3].map(z => ['Haf!', z])));   // the dog's bark, whole px sizes
  for (const B of DRUNK_B) for (const flip of [false, true]) for (const parts of [1, 2])
    for (let k = 0; k < DRUNK_FRAMES[parts]; k++) J.push(() => drunkBake(parts, flip, B, k));
  return J;
}
function bakeWarm(budgetMs) {
  const env = W + 'x' + H + '@' + DPR;
  if (env !== bakeWarmEnv) { bakeWarmEnv = env; bakeWarmJobs = bakeWarmList(); bakeGet(''); }
  const t0 = performance.now();
  while (bakeWarmJobs.length && performance.now() - t0 < budgetMs) bakeWarmJobs.shift()();
}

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

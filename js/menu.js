'use strict';

// ---------- Menu / overlay UI (HTML on top of the canvas) ----------
const $ = id => document.getElementById(id);
const HEART = '<svg class="ic"><use href="#i-heart"/></svg>';
let sheetKind = '', statsTab = 'stats', resetArmed = false;
function sheetOpen() { return sheetKind !== ''; }
function syncUI() {
  $('menu').classList.toggle('on', state === STATE.START);
  $('over').classList.toggle('on', state === STATE.OVER && overShown);
  $('pause').classList.toggle('on', state === STATE.PAUSE);
  $('btnPause').classList.toggle('on', state === STATE.PLAY);
  $('sheet').classList.toggle('on', sheetOpen());
  $('wallet').textContent = save.likes;
  $('bestV').textContent = best;
  $('mDot').classList.toggle('on', MISSIONS.some((m, i) => save.m[i].p >= mTarget(i)));
}
function showOver() {
  overShown = true;
  $('overR').textContent = overReason;
  $('overS').textContent = score;
  $('overL').textContent = likeCount;
  $('overB').textContent = best;
  $('overNew').classList.toggle('on', newBest);
  syncUI();
  $('btnAgain').focus({ preventScroll: true });
}

const SHOP_COST = [100, 250, 600, 1500, 3500];
const SHOP = [
  { cat: 'perm', k: 'batt', name: 'Výdrž baterie', desc: 'Baterie se vybíjí o 5 % pomaleji za každou úroveň (až −25 %)', max: 5, cost: l => SHOP_COST[l] },
  { cat: 'perm', k: 'charge', name: 'Silnější powerbanka', desc: 'Každá powerbanka dobije o +4 % víc za úroveň (až 45 %)', max: 5, cost: l => SHOP_COST[l] },
  { cat: 'perm', k: 'viral', name: 'Delší Virál', desc: 'Magnet na lajky trvá o +1,5 s déle za úroveň (až 15 s)', max: 5, cost: l => SHOP_COST[l] },
  { cat: 'perm', k: 'cool', name: 'Chlazení baterie', desc: 'Posouvá limit vzplanutí o +3 % (až 145 %) a zmírňuje přehřívání', max: 5, cost: l => SHOP_COST[l] },
  { cat: 'perm', k: 'jump', name: 'Řetězení skoků', desc: 'Delší kombo (+0,8 s / lvl) a vyšší základ za skok (+10 b / lvl)', max: 5, cost: l => SHOP_COST[l] },
  { cat: 'perm', k: 'grip', name: 'Přilnavost kol', desc: 'Zkracuje klouzání na oleji a banánu o 12 % a zrychluje změnu pruhu', max: 5, cost: l => SHOP_COST[l] },
  { cat: 'perm', k: 'sober', name: 'Střízlivá hlava', desc: 'Zkracuje dobu opilosti po lahvi o 1,2 s za úroveň (až na 4 s)', max: 5, cost: l => SHOP_COST[l] },
  { cat: 'cons', k: 'shields', name: 'Helma', desc: 'Zachrání tě při jednom nárazu. Na jedno použití, max. 3 v zásobě', max: 3, cost: () => 150 },
  { cat: 'cons', k: 'coolants', name: 'Chladicí patrona', desc: 'Při přebití místo vzplanutí schladí baterii zpět na 90 %. Max. 3', max: 3, cost: () => 150 },
  { cat: 'cons', k: 'startViral', name: 'Startovní Virál', desc: 'Spustí magnet na lajky hned od prvního metru další jízdy. Max. 3', max: 3, cost: () => 120 },
  { cat: 'cons', k: 'turbo', name: 'Turbo start', desc: 'Prvních 150 m letíš nezranitelný v Overcharge přes rozjezd. Max. 3', max: 3, cost: () => 200 }
];
function renderShopSection(cat) {
  let out = '';
  SHOP.forEach(function (it, i) {
    if (it.cat !== cat) return;
    const lvl = save[it.k], full = lvl >= it.max, cost = full ? 0 : it.cost(lvl);
    out += '<div class="it"><div class="tx"><b>' + it.name + ' <span style="opacity:.6">' + lvl + '/' + it.max + '</span></b><small>' + it.desc + '</small>' +
      '<div class="bar"><i style="width:' + (100 * lvl / it.max) + '%"></i></div></div>' +
      (full ? '<button class="btn sm off" disabled>Max</button>'
            : '<button class="btn sm" data-buy="' + i + '"' + (save.likes < cost ? ' disabled' : '') + '>' + HEART + ' ' + cost + '</button>') + '</div>';
  });
  return out;
}
function permRefundTotal() {
  let total = 0;
  SHOP.forEach(function (it) {
    if (it.cat !== 'perm' || !(save[it.k] > 0)) return;
    for (let l = 0; l < save[it.k]; l++) total += it.cost(l);
  });
  return total;
}
function renderResetRow() {
  const refund = permRefundTotal();
  const desc = refund > 0 ? 'Vrátí všechny trvalé úrovně na 0 a připíše +' + refund + ' lajků zpět. Zásoby na jízdu zůstanou.'
                          : 'Nemáš žádná nakoupená trvalá vylepšení.';
  let btn;
  if (refund === 0) btn = '<button class="btn sm off" data-reset-perm="1" disabled>Reset</button>';
  else if (!resetArmed) btn = '<button class="btn sm" data-reset-perm="1">Reset</button>';
  else btn = '<button class="btn sm" data-reset-perm="1" style="background:#d93848;color:#fff">Potvrdit +' + HEART + ' ' + refund + '</button>';
  return '<h3>Testování / Reset</h3><div class="it"><div class="tx"><b>Reset trvalých vylepšení</b><small>' + desc +
    (resetArmed && refund > 0 ? ' <b style="color:#d93848">Klikni znovu pro potvrzení.</b>' : '') + '</small></div>' + btn + '</div>';
}
function renderSheet() {
  let title = '', html = '';
  if (sheetKind === 'shop') {
    title = 'Obchod';
    html = '<div class="it"><div class="tx"><small>Lajky z jízd tu utratíš za trvalá vylepšení i zásoby na jízdu.</small></div><div class="chip likes">' + HEART + save.likes + '</div></div>' +
      '<h3>Trvalá vylepšení</h3>' + renderShopSection('perm') +
      '<h3>Zásoby na jízdu</h3>' + renderShopSection('cons') + renderResetRow();
  } else if (sheetKind === 'missions') {
    title = 'Mise';
    MISSIONS.forEach(function (m, i) {
      const tg = mTarget(i), p = Math.min(save.m[i].p, tg), done = p >= tg;
      html += '<div class="it"><div class="tx"><b>' + m.text(tg) + '</b><small>' + p + ' / ' + tg + ' · úroveň ' + (save.m[i].l + 1) + '</small>' +
        '<div class="bar"><i style="width:' + (100 * p / tg) + '%"></i></div></div>' +
        '<button class="btn sm' + (done ? '' : ' off') + '" data-claim="' + i + '"' + (done ? '' : ' disabled') + '>' + HEART + ' +' + mReward(i) + '</button></div>';
    });
  } else if (sheetKind === 'stats') {
    title = 'Statistiky';
    html = renderStatsSheet(statsTab);
  } else if (sheetKind === 'help') {
    title = 'Jak hrát';
    html = '<h3>Na mobilu</h3><ul class="keys">' +
      '<li><em>Přejeď vlevo / vpravo</em> – změna pruhu (jde i klepnutím na kraj obrazovky)</li>' +
      '<li><em>Přejeď nahoru</em> nebo klepni doprostřed – skok přes opilce a díry v silnici</li>' +
      '<li><em>Přejeď dolů</em> – rychlý dopad ze skoku</li></ul>' +
      '<h3>Na klávesnici</h3><ul class="keys">' +
      '<li><em>← → / A D</em> – změna pruhu</li><li><em>↑ / W / mezerník</em> – skok, <em>↓ / S</em> – rychlý dopad</li><li><em>Esc / P</em> – pauza</li></ul>' +
      '<h3>Pravidla</h3><ul class="keys">' +
      '<li>Sbírej <em>lajky</em> (+100 bodů) – v obchodě za ně koupíš trvalá vylepšení i zásoby na další jízdu.</li>' +
      '<li>Baterie se vybíjí, dobíjej ji <em>powerbankami</em>.</li>' +
      '<li><em>Overcharge (100–120 %)</em>: rychlejší jízda a 2× body za lajky; nad <em>130 %</em> baterie vzplane (s chlazením až 145 %)!</li>' +
      '<li><em>Přeskočení překážky</em> (opilec, díra, skvrna): +50 bodů, řetězením skoků až <em>×5</em> (+250 bodů)!</li>' +
      '<li>Vyhýbej se lidem, popelnicím a autům v protisměru. <em>Lahve</em> tě opijí: zpomalí tě a prohodí ovládání.</li>' +
      '<li>Na <em>olejové skvrně</em> ti chvíli kloužou kola – pruh měníš pomalu.</li>' +
      '<li>Na <em>chodník</em> se dá vjet, ale stojí tam lampy a stromy.</li>' +
      '<li><em>Obtížnost</em> (v menu): Lehká – bez aut, která projíždějí křižovatkou napříč; Obtížná – i s nimi.</li></ul>';
  } else if (sheetKind === 'settings') {
    title = 'Nastavení';
    html = '<div class="it"><div class="tx"><b>Hudba</b></div><button class="btn sm' + (save.music ? '' : ' off') + '" data-toggle="music">' + (save.music ? 'Zapnuto' : 'Vypnuto') + '</button></div>' +
      '<div class="it"><div class="tx"><b>Zvukové efekty</b></div><button class="btn sm' + (save.sound ? '' : ' off') + '" data-toggle="sound">' + (save.sound ? 'Zapnuto' : 'Vypnuto') + '</button></div>' +
      '<div class="it"><div class="tx"><b>Vibrace</b><small>Jen na zařízeních, která je podporují</small></div><button class="btn sm' + (save.vib ? '' : ' off') + '" data-toggle="vib">' + (save.vib ? 'Zapnuto' : 'Vypnuto') + '</button></div>' +
      (document.documentElement.requestFullscreen ? '<div class="it"><div class="tx"><b>Celá obrazovka</b></div><button class="btn sm" data-toggle="fs">' + (document.fullscreenElement ? 'Ukončit' : 'Zapnout') + '</button></div>' : '');
  }
  $('sheetT').textContent = title;
  $('sheetB').innerHTML = html;
}
function openSheet(kind) { resetArmed = false; sheetKind = kind; renderSheet(); $('sheetB').scrollTop = 0; syncUI(); }
function closeSheet() { resetArmed = false; sheetKind = ''; syncUI(); }

// like in arcade runners: tap anywhere on the menu (outside its buttons) to start
$('menu').addEventListener('click', function (e) { if (!e.target.closest('button, .diff')) startGame(); });
// difficulty switch: one button per DIFFICULTIES row; click / tap, Enter / Space on a focused button, or ← → while one is focused
function renderDiff() {
  $('diffRow').querySelectorAll('.seg').forEach(function (b) {
    const on = b.dataset.diff === difficulty;
    b.classList.toggle('on', on); b.setAttribute('aria-checked', on ? 'true' : 'false'); b.tabIndex = on ? 0 : -1;
  });
}
DIFFICULTIES.forEach(function (d) {
  const b = document.createElement('button');
  b.className = 'btn seg'; b.type = 'button'; b.setAttribute('role', 'radio'); b.dataset.diff = d.id; b.textContent = d.label;
  b.addEventListener('click', function () { if (difficulty !== d.id) { setDifficulty(d.id); sfx.ui(); } renderDiff(); });
  $('diffRow').appendChild(b);
});
$('diffRow').addEventListener('keydown', function (e) {
  if (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight') return;
  e.preventDefault(); e.stopPropagation();                     // not a lane change
  const i = DIFFICULTIES.findIndex(x => x.id === difficulty), n = DIFFICULTIES.length;
  const d = DIFFICULTIES[(i + (e.key === 'ArrowRight' ? 1 : n - 1)) % n];
  setDifficulty(d.id); sfx.ui(); renderDiff();
  $('diffRow').querySelector('[data-diff="' + d.id + '"]').focus();
});
renderDiff();
$('btnAgain').addEventListener('click', function () { if (overTimer > 0.6) startGame(); });
$('btnRevive').addEventListener('click', function () { if (overTimer > 0.6) { sfx.ui(); reviveGame(); } });
$('btnMenu').addEventListener('click', function () { sfx.ui(); goMenu(); });
$('btnPause').addEventListener('click', function () { sfx.ui(); pauseGame(); });
$('btnResume').addEventListener('click', function () { sfx.ui(); resumeGame(); });
$('btnQuit').addEventListener('click', function () {
  // leaving a run from pause still banks the likes collected so far
  save.likes += likeCount - likesBanked; likesBanked = likeCount; bankRunStats(); persist();
  sfx.ui(); goMenu();
});
$('btnSettings').addEventListener('click', function () { sfx.ui(); openSheet('settings'); });
$('sheetX').addEventListener('click', function () { sfx.ui(); closeSheet(); });
$('sheet').addEventListener('click', function (e) { if (e.target === $('sheet')) closeSheet(); });
document.querySelectorAll('[data-sheet]').forEach(function (b) {
  b.addEventListener('click', function () { sfx.ui(); openSheet(b.dataset.sheet); });
});
$('sheetB').addEventListener('click', function (e) {
  const b = e.target.closest('button');
  if (!b || b.disabled) return;
  if (b.dataset.resetPerm !== undefined) {
    const refund = permRefundTotal();
    if (refund <= 0) { resetArmed = false; }
    else if (!resetArmed) { resetArmed = true; sfx.ui(); buzz(10); }
    else {
      SHOP.forEach(function (it) { if (it.cat === 'perm') save[it.k] = 0; });
      save.likes += refund; resetArmed = false; persist(); sfx.buy(); buzz(25);
    }
    renderSheet(); syncUI(); return;
  }
  resetArmed = false;
  if (b.dataset.buy !== undefined) {
    const it = SHOP[+b.dataset.buy], lvl = save[it.k];
    if (lvl >= it.max || save.likes < it.cost(lvl)) return;
    save.likes -= it.cost(lvl); save[it.k]++; persist(); sfx.buy(); buzz(20);
  } else if (b.dataset.claim !== undefined) {
    const i = +b.dataset.claim;
    if (save.m[i].p < mTarget(i)) return;
    save.likes += mReward(i); save.m[i].l++; save.m[i].p = 0; persist(); sfx.buy(); buzz(20);
  } else if (b.dataset.stab) { statsTab = b.dataset.stab; sfx.ui(); }
  else if (b.dataset.toggle === 'music') { save.music = !save.music; persist(); sfx.ui(); }
  else if (b.dataset.toggle === 'sound') { save.sound = !save.sound; persist(); sfx.ui(); }
  else if (b.dataset.toggle === 'vib') { save.vib = !save.vib; persist(); buzz(30); }
  else if (b.dataset.toggle === 'fs') {
    const p = document.fullscreenElement ? document.exitFullscreen() : document.documentElement.requestFullscreen();
    if (p && p.then) p.then(renderSheet, function () {});
    return;
  }
  renderSheet(); syncUI();
});
syncUI();

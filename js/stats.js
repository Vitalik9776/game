'use strict';

// ---------- Statistics & Achievements (rendered inside #sheet) ----------
const STATS_HIGHLIGHTS = [
  { k: 'runs',       ic: '🛴', label: 'Odehrané jízdy',   unit: '' },
  { k: 'totalDist',  ic: '🛣️', label: 'Celkem ujeto',     unit: ' m' },
  { k: 'bestDist',   ic: '🏆', label: 'Nejdelší jízda',   unit: ' m' },
  { k: 'totalLikes', ic: '❤️', label: 'Celkem lajků',     unit: '' }
];
const STATS_ROWS = [
  { k: 'drunksJumped',  ic: '🤸', label: 'Přeskočení opilci' },
  { k: 'bananasHit',    ic: '🍌', label: 'Přejeté banánové slupky' },
  { k: 'oilsHit',       ic: '🛢️', label: 'Přejeté olejové skvrny' },
  { k: 'broccoliEaten', ic: '🥦', label: 'Snědené brokolice' },
  { k: 'alcoholHit',    ic: '🍺', label: 'Vypitý alkohol' },
  { k: 'batteries',     ic: '🔋', label: 'Sebrané baterky' },
  { k: 'helmets',       ic: '⛑️', label: 'Sebrané helmy' },
  { k: 'helmetSaves',   ic: '🛡️', label: 'Záchrany helmou' },
  { k: 'revives',       ic: '📺', label: 'Oživení „Jet dál“' }
];

const ACHIEVEMENTS = [
  { ic: '🛣️', title: 'První kilák',         desc: 'Ujeď celkem 1 000 m',             val: s => s.totalDist,     target: 1000 },
  { ic: '🏁', title: 'Maratonec',           desc: 'Ujeď 1 500 m v jedné jízdě',      val: s => s.bestDist,      target: 1500 },
  { ic: '🤸', title: 'Akrobat',             desc: 'Přeskoč 15 opilců',               val: s => s.drunksJumped,  target: 15 },
  { ic: '⚡', title: 'Kaskadér',            desc: 'Přeskoč 50 opilců',               val: s => s.drunksJumped,  target: 50 },
  { ic: '🍌', title: 'Banánová kalamita',   desc: 'Přejeď 10 banánových slupek',     val: s => s.bananasHit,    target: 10 },
  { ic: '🥦', title: 'Zdravý životní styl', desc: 'Snez 10 brokolic',                val: s => s.broccoliEaten, target: 10 },
  { ic: '🛢️', title: 'Drift král',          desc: 'Přejeď 15 olejových skvrn',       val: s => s.oilsHit,       target: 15 },
  { ic: '❤️', title: 'Influencer',          desc: 'Nasbírej celkem 100 lajků',       val: s => s.totalLikes,    target: 100 },
  { ic: '🔋', title: 'Plná šťáva',          desc: 'Seber 25 powerbank',              val: s => s.batteries,     target: 25 },
  { ic: '🛡️', title: 'Tvrdá palice',        desc: 'Nech se 5× zachránit helmou',     val: s => s.helmetSaves,   target: 5 }
];

function fmtNum(n) { return Math.floor(n || 0).toLocaleString('cs-CZ'); }
function achCount() {
  let n = 0;
  for (const a of ACHIEVEMENTS) if (a.val(save.stats) >= a.target) n++;
  return n;
}

function renderStatsSheet(tab) {
  const unlocked = achCount(), total = ACHIEVEMENTS.length;
  let html = '<div class="stTabs" role="tablist">' +
    '<button class="stTab' + (tab === 'stats' ? ' on' : '') + '" data-stab="stats" role="tab" aria-selected="' + (tab === 'stats') + '">Statistiky</button>' +
    '<button class="stTab' + (tab === 'ach' ? ' on' : '') + '" data-stab="ach" role="tab" aria-selected="' + (tab === 'ach') + '">Achievementy <span class="stBadge">' + unlocked + ' / ' + total + '</span></button>' +
    '</div>';
  if (tab === 'ach') {
    html += '<div class="achSum"><span>Odemčeno <b>' + unlocked + ' / ' + total + '</b></span>' +
      '<div class="bar"><i style="width:' + (100 * unlocked / total) + '%"></i></div></div>';
    for (const a of ACHIEVEMENTS) {
      const cur = Math.floor(a.val(save.stats) || 0), done = cur >= a.target;
      const pct = Math.min(100, 100 * cur / a.target);
      html += '<div class="ach' + (done ? ' done' : '') + '">' +
        '<div class="achIc">' + a.ic + '</div>' +
        '<div class="tx"><b>' + a.title + (done ? ' <span class="achTag">★ SPLNĚNO</span>' : '') + '</b>' +
        '<small>' + a.desc + '</small>' +
        '<div class="achRow"><div class="bar"><i style="width:' + pct + '%"></i></div>' +
        '<span class="achVal">' + fmtNum(Math.min(cur, a.target)) + ' / ' + fmtNum(a.target) + '</span></div>' +
        '</div></div>';
    }
  } else {
    html += '<div class="stGrid">';
    for (const h of STATS_HIGHLIGHTS) {
      html += '<div class="stTile"><div class="stTop"><span>' + h.ic + '</span>' + h.label + '</div>' +
        '<div class="stNum">' + fmtNum(save.stats[h.k]) + h.unit + '</div></div>';
    }
    html += '</div><div class="stList">';
    for (const r of STATS_ROWS) {
      html += '<div class="stRow"><span class="stLbl"><i>' + r.ic + '</i>' + r.label + '</span>' +
        '<b class="stV">' + fmtNum(save.stats[r.k]) + '</b></div>';
    }
    html += '</div>';
  }
  return html;
}

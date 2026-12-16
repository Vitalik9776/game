'use strict';

// ---------- Sound effects (tiny synth, no audio files) + vibration ----------
let actx = null;
// Browsers only allow audio after a user gesture, so the context is created lazily.
function audioCtx() {
  try {
    if (!actx) actx = new (window.AudioContext || window.webkitAudioContext)();
    if (actx.state === 'suspended') actx.resume();
  } catch (e) { actx = null; }
  return actx;
}
function beep(freq, dur, type, vol, slideTo) {
  if (!save.sound || !audioCtx()) return;
  try {
    const t = actx.currentTime, o = actx.createOscillator(), g = actx.createGain();
    o.type = type; o.frequency.setValueAtTime(freq, t);
    if (slideTo) o.frequency.exponentialRampToValueAtTime(slideTo, t + dur);
    g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(0.001, t + dur);
    o.connect(g); g.connect(actx.destination); o.start(t); o.stop(t + dur + 0.02);
  } catch (e) {}
}
const sfx = {
  like: () => beep(880, 0.09, 'square', 0.04, 1320),
  energy: () => beep(440, 0.28, 'sawtooth', 0.05, 1320),
  jump: () => beep(300, 0.16, 'sine', 0.09, 620),
  drunk: () => beep(520, 0.4, 'triangle', 0.09, 170),
  crash: () => beep(170, 0.45, 'sawtooth', 0.12, 40),
  shield: () => beep(240, 0.3, 'square', 0.07, 900),
  ui: () => beep(660, 0.05, 'square', 0.035),
  buy: () => beep(520, 0.22, 'triangle', 0.09, 1040)
};
function buzz(ms) { if (save.vib && navigator.vibrate) { try { navigator.vibrate(ms); } catch (e) {} } }

// ---------- Short original march (announces the black SUV at an intersection) ----------
// Own melody (not an existing tune): D minor, 2/4, 100 BPM, 4 bars (4.8 s), strictly quantised, no ornaments. Low brass only
// (tenor sawtooth + bass sawtooth an octave lower through a dark low-pass), mostly quarter notes moving on tonic and fifth.
// Every beat a unison "boot stomp" (low thump + short muffled noise), bass drum on 1, hard snare + rimshot on the accents,
// a dark cymbal at the start and on the final bar. Scheduled once on the audio clock into its own gain node, so it never
// touches the music step sequencer; the music is only ducked while it plays.
const MARCH = {
  bpm: 100, vol: 0.09, lp: 950,
  lead: [[50, 0, 1], [45, 1, 1],                                           // bar 1   [midi, beat, length in beats]  D3 A2
         [50, 2, 1], [53, 3, 1],                                           // bar 2   D3 F3
         [52, 4, 1], [45, 5, 1],                                           // bar 3   E3 A2
         [50, 6, 0.5], [50, 6.5, 0.5], [38, 7, 1]],                        // bar 4   D3 D3 D2
  leadLen: 0.8, leadVol: 0.5, lowVol: 0.4, attack: 0.01,
  bass: [[38, 0], [33, 1], [38, 2], [33, 3], [40, 4], [33, 5], [38, 6], [38, 7]], bassVol: 0.7, bassLen: 0.5,
  boots: [0, 1, 2, 3, 4, 5, 6, 7], bootVol: 0.9, bootLen: 0.09, bootF0: 90, bootF1: 40, bootNoise: 0.5, bootNoiseLen: 0.06, bootLP: 600,
  snare: [1, 3, 5, 7], snareVol: 0.45, snareLen: 0.12, snareHP: 1200, rimVol: 0.25, rimF: 380, rimLen: 0.03,
  crash: [0, 6], crashVol: 0.12, crashLen: 0.45, crashHP: 5000,
  kick: [0, 2, 4, 6], kickVol: 1.0, kickLen: 0.22, kickF0: 70, kickF1: 35
};
const march = { out: null, until: 0, noise: null };
function marchPlay() {
  if (!save.sound || !audioCtx()) return;
  try {
    marchStop();
    const M = MARCH, b = 60 / M.bpm, t0 = actx.currentTime + 0.05;
    const out = actx.createGain(); out.gain.value = M.vol; out.connect(actx.destination);
    const lp = actx.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = M.lp; lp.connect(out);
    if (!march.noise) {
      const len = Math.floor(actx.sampleRate * 0.5), buf = actx.createBuffer(1, len, actx.sampleRate), d = buf.getChannelData(0);
      for (let i = 0; i < len; i++) d[i] = Math.random() * 2 - 1;
      march.noise = buf;
    }
    const note = (midi, t, dur, type, vol, dest) => {               // hard attack, flat sustain, short exponential cut-off
      const o = actx.createOscillator(), g = actx.createGain();
      o.type = type; o.frequency.value = hz(midi);
      g.gain.setValueAtTime(0.0001, t); g.gain.linearRampToValueAtTime(vol, t + M.attack);
      g.gain.setValueAtTime(vol, t + Math.max(0.02, dur - 0.04)); g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
      o.connect(g); g.connect(dest); o.start(t); o.stop(t + dur + 0.02);
    };
    const thump = (t, f0, f1, vol, len) => {                         // sine pitch drop (boot / bass drum)
      const o = actx.createOscillator(), g = actx.createGain();
      o.type = 'sine'; o.frequency.setValueAtTime(f0, t); o.frequency.exponentialRampToValueAtTime(f1, t + len);
      g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(0.0001, t + len);
      o.connect(g); g.connect(out); o.start(t); o.stop(t + len + 0.02);
    };
    const hiss = (t, type, f, vol, len) => {                         // filtered burst from the cached noise buffer
      const src = actx.createBufferSource(), fl = actx.createBiquadFilter(), g = actx.createGain();
      src.buffer = march.noise; fl.type = type; fl.frequency.value = f;
      g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(0.0001, t + len);
      src.connect(fl); fl.connect(g); g.connect(out); src.start(t); src.stop(t + len + 0.02);
    };
    for (const [m, s, d] of M.lead) { const dur = d * b * M.leadLen; note(m, t0 + s * b, dur, 'sawtooth', M.leadVol, lp); note(m - 12, t0 + s * b, dur, 'sawtooth', M.lowVol, lp); }
    for (const [m, s] of M.bass) note(m, t0 + s * b, b * M.bassLen, 'triangle', M.bassVol, out);
    for (const s of M.boots) { thump(t0 + s * b, M.bootF0, M.bootF1, M.bootVol, M.bootLen); hiss(t0 + s * b, 'lowpass', M.bootLP, M.bootNoise, M.bootNoiseLen); }
    for (const s of M.snare) { hiss(t0 + s * b, 'highpass', M.snareHP, M.snareVol, M.snareLen); const o = actx.createOscillator(), g = actx.createGain(), t = t0 + s * b;                  // rimshot click
      o.type = 'square'; o.frequency.value = M.rimF; g.gain.setValueAtTime(M.rimVol, t); g.gain.exponentialRampToValueAtTime(0.0001, t + M.rimLen);
      o.connect(g); g.connect(out); o.start(t); o.stop(t + M.rimLen + 0.02); }
    for (const s of M.crash) hiss(t0 + s * b, 'highpass', M.crashHP, M.crashVol, M.crashLen);
    for (const s of M.kick) thump(t0 + s * b, M.kickF0, M.kickF1, M.kickVol, M.kickLen);
    march.out = out; march.until = t0 + 8 * b;
  } catch (e) {}
}
function marchStop() {
  if (march.out && actx) { try { march.out.gain.setTargetAtTime(0, actx.currentTime, 0.03); } catch (e) {} }
  march.out = null; march.until = 0;
}

// ---------- Music ----------
// A generated 8-bar loop (Am – F – C – G) played by a small step sequencer: bass, lead melody,
// arpeggio and drums. In the menu it is a calm version without drums; during a run the full
// arrangement plays and the tempo rises with the scooter's speed. While drunk it sounds muffled.
const MUSIC_VOL = 0.5;
const CHORDS = [[45, 57, 60, 64], [41, 53, 57, 60], [48, 55, 60, 64], [43, 55, 59, 62]]; // MIDI: bass + chord tones
const MELODY = [
  [69, 0, 0, 72, 0, 76, 0, 0, 74, 0, 72, 0, 69, 0, 72, 0],
  [69, 0, 0, 72, 0, 77, 0, 0, 76, 0, 72, 0, 69, 0, 65, 0],
  [67, 0, 0, 72, 0, 76, 0, 0, 79, 0, 76, 0, 72, 0, 67, 0],
  [67, 0, 0, 71, 0, 74, 0, 0, 79, 0, 74, 0, 71, 0, 74, 0]
];
const BASS_STEPS = [0, 3, 6, 8, 11, 14];
const music = { out: null, filt: null, noise: null, step: 0, next: 0, timer: 0 };
function hz(midi) { return 440 * Math.pow(2, (midi - 69) / 12); }

function musicInit() {
  if (music.out || !audioCtx()) return;
  music.filt = actx.createBiquadFilter(); music.filt.type = 'lowpass'; music.filt.frequency.value = 16000;
  music.out = actx.createGain(); music.out.gain.value = 0;
  music.out.connect(music.filt); music.filt.connect(actx.destination);
  const len = Math.floor(actx.sampleRate * 0.25), buf = actx.createBuffer(1, len, actx.sampleRate), d = buf.getChannelData(0);
  for (let i = 0; i < len; i++) d[i] = Math.random() * 2 - 1;
  music.noise = buf;
  music.next = actx.currentTime + 0.1;
  music.timer = setInterval(musicTick, 40);
}
function tone(midi, t, dur, type, vol) {
  const o = actx.createOscillator(), g = actx.createGain();
  o.type = type; o.frequency.value = hz(midi);
  g.gain.setValueAtTime(0.0001, t); g.gain.linearRampToValueAtTime(vol, t + 0.008);
  g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
  o.connect(g); g.connect(music.out); o.start(t); o.stop(t + dur + 0.02);
}
function kick(t) {
  const o = actx.createOscillator(), g = actx.createGain();
  o.frequency.setValueAtTime(150, t); o.frequency.exponentialRampToValueAtTime(45, t + 0.12);
  g.gain.setValueAtTime(0.4, t); g.gain.exponentialRampToValueAtTime(0.0001, t + 0.16);
  o.connect(g); g.connect(music.out); o.start(t); o.stop(t + 0.18);
}
function noiseHit(t, dur, vol, cutoff) {
  const s = actx.createBufferSource(), fl = actx.createBiquadFilter(), g = actx.createGain();
  s.buffer = music.noise; fl.type = 'highpass'; fl.frequency.value = cutoff;
  g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
  s.connect(fl); fl.connect(g); g.connect(music.out); s.start(t); s.stop(t + dur + 0.02);
}
function musicStep(step, t, d, full) {
  const bar = Math.floor(step / 16) % 8, s = step % 16, ch = CHORDS[bar % 4];
  if (full ? BASS_STEPS.includes(s) : s % 8 === 0) tone(ch[0], t, d * (full ? 1.8 : 6), 'triangle', 0.2);
  const m = MELODY[bar % 4][s];
  if (m) tone(m, t, d * 2.4, 'square', full ? 0.05 : 0.03);
  if (!full) {
    if (s % 2 === 0) tone(ch[1 + (s / 2) % 3], t, d * 3, 'triangle', 0.06);   // soft arpeggio
    return;
  }
  if (bar >= 4 && s % 2 === 1) tone(ch[1 + ((s - 1) / 2) % 3] + 12, t, d * 1.2, 'square', 0.022); // second half: sparkle
  if (s % 4 === 0) kick(t);
  if (s % 8 === 4) noiseHit(t, 0.13, 0.13, 1500);                           // snare
  if (s % 2 === 0) noiseHit(t, 0.03, s % 4 === 2 ? 0.06 : 0.03, 7000);      // hi-hat
}
function musicTick() {
  if (!actx || !music.out) return;
  const t = actx.currentTime;
  const audible = save.music && state !== STATE.PAUSE && !document.hidden;
  const playing = state === STATE.PLAY && countdown <= 0;
  music.out.gain.setTargetAtTime((audible ? (playing ? MUSIC_VOL : MUSIC_VOL * 0.7) : 0) * (actx.currentTime < march.until ? 0.3 : 1), t, 0.08); // ducked under the SUV march
  music.filt.frequency.setTargetAtTime(playing && drunkK > 0.5 ? 700 : 16000, t, 0.25);
  if (!audible) { music.next = t + 0.1; return; }
  if (music.next < t) music.next = t + 0.05;            // timers were throttled: resynchronise
  const k = Math.max(0, Math.min(1, (speed - baseSpeed) / (maxSpeed - baseSpeed)));
  const stepDur = 60 / (playing ? 122 + 26 * k : 100) / 4; // sixteenth notes
  while (music.next < t + 0.14) {
    try { musicStep(music.step, music.next, stepDur, playing); } catch (e) {}
    music.next += stepDur;
    music.step = (music.step + 1) % 128;
  }
}
// first tap / key press unlocks audio and starts the music
function unlockAudio() { if (audioCtx()) musicInit(); }
document.addEventListener('pointerdown', unlockAudio);
document.addEventListener('keydown', unlockAudio);

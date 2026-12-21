class_name GameAudio
extends Node
# ===================== audio.js (+ the WebAudio parts of market.js) =====================
# Sound effects, the SUV march / V8 rev and the generated step-sequencer music, all synthesized (no audio files).
# The WebAudio graphs of the HTML game are rendered OFFLINE in GDScript into sample buffers (same oscillator shapes,
# exponential / linear automation, biquad filters, tanh waveshaper, PeriodicWave, noise bursts, setTimeout offsets
# merged into one buffer), once, in WorkerThreadPool tasks at startup, and cached:
#  * sound effects / march / V8 -> AudioStreamWAV (16 bit, 44.1 kHz) played through a pool of AudioStreamPlayers (bus "SFX");
#  * music notes / drum hits -> stereo PackedVector2Array buffers (22.05 kHz) mixed sample-accurately by a light mixer into
#    an AudioStreamGenerator on the bus "Music" (volume = fade / duck, AudioEffectLowPassFilter = drunk muffling).
# Tempo is continuous (steps are scheduled at the exact step length); note buffers are rendered for tempo levels of 2 BPM.
# The game creates it: var a = GameAudio.new(); a.game = self; add_child(a); sfx = a  -> sfx.like(), sfx.beep(...), ...

var game = null                       # the game node: save.music / save.sound, state, STATE, countdown, speed, baseSpeed, maxSpeed, drunkK

const SR = 44100                      # sample rate of the sound effects / march / V8
const MSR = 22050                     # sample rate of the music mixer (GDScript mixes it, so keep it low)
const MUSIC_VOL = 0.5
const POOL_SIZE = 14
const MUSIC_BUF_LEN = 0.12            # generator ring buffer (s): look-ahead of the music

const T_SINE = 0
const T_SQUARE = 1
const T_SAW = 2
const T_TRI = 3
const F_LP = 0                        # biquad types: low-pass / high-pass take Q in dB (WebAudio), band-pass a linear Q
const F_HP = 1
const F_BP = 2
const EV_SET = 0                      # automation events [kind, time, value]: setValueAtTime / linearRamp / exponentialRamp
const EV_LIN = 1
const EV_EXP = 2
const BUILTIN_NORM = 0.848            # WebAudio normalizes the built-in square / sawtooth to peak 1 incl. the Gibbs overshoot

# ---------- music data (audio.js) ----------
var CHORDS = [[45, 57, 60, 64], [41, 53, 57, 60], [48, 55, 60, 64], [43, 55, 59, 62]]  # MIDI: bass + chord tones
var MELODY = [
	[69, 0, 0, 72, 0, 76, 0, 0, 74, 0, 72, 0, 69, 0, 72, 0],
	[69, 0, 0, 72, 0, 77, 0, 0, 76, 0, 72, 0, 69, 0, 65, 0],
	[67, 0, 0, 72, 0, 76, 0, 0, 79, 0, 76, 0, 72, 0, 67, 0],
	[67, 0, 0, 71, 0, 74, 0, 0, 79, 0, 74, 0, 71, 0, 74, 0]
]
var BASS_STEPS = [0, 3, 6, 8, 11, 14]

# ---------- short original march (announces the black SUV at an intersection) ----------
var MARCH = {
	"bpm": 100, "vol": 0.09, "lp": 950,
	"lead": [[50, 0, 1], [45, 1, 1], [50, 2, 1], [53, 3, 1], [52, 4, 1], [45, 5, 1], [50, 6, 0.5], [50, 6.5, 0.5], [38, 7, 1]],
	"leadLen": 0.8, "leadVol": 0.5, "lowVol": 0.4, "attack": 0.01,
	"bass": [[38, 0], [33, 1], [38, 2], [33, 3], [40, 4], [33, 5], [38, 6], [38, 7]], "bassVol": 0.7, "bassLen": 0.5,
	"boots": [0, 1, 2, 3, 4, 5, 6, 7], "bootVol": 0.9, "bootLen": 0.09, "bootF0": 90, "bootF1": 40, "bootNoise": 0.5, "bootNoiseLen": 0.06, "bootLP": 600,
	"snare": [1, 3, 5, 7], "snareVol": 0.45, "snareLen": 0.12, "snareHP": 1200, "rimVol": 0.25, "rimF": 380, "rimLen": 0.03,
	"crash": [0, 6], "crashVol": 0.12, "crashLen": 0.45, "crashHP": 5000,
	"kick": [0, 2, 4, 6], "kickVol": 1.0, "kickLen": 0.22, "kickF0": 70, "kickF1": 35
}

# ---------- V8 rev (replaces the march at the intersection) ----------
var V8 = {
	"vol": 0.14, "dur": 4.5, "harm": 120, "pw": 0.03,
	"cyl": [[0, 1], [0.135, 0.78], [0.243, 0.95], [0.381, 0.84], [0.49, 0.8], [0.612, 1], [0.735, 0.82], [0.87, 0.92]],
	"rpm": [[0, 800, 0.25], [0.55, 800, 0.25], [0.8, 5400, 1], [0.92, 5600, 1], [1.45, 950, 0.2], [1.9, 820, 0.25], [2.1, 5900, 1], [2.22, 6000, 1],
		[2.8, 1000, 0.2], [3.1, 820, 0.25], [3.28, 5200, 0.95], [3.38, 5300, 0.95], [3.9, 900, 0.2], [4.2, 820, 0.2], [4.5, 800, 0]],
	"lpBase": 420, "lpK": 0.55, "lpQ": 1.2, "subVol": 0.55, "drive": 2.4, "preGain": 2.2, "postLP": 3200, "noiseVol": 0.22, "noiseBase": 600, "noiseK": 0.18,
	"pops": [[1.02, 1], [1.1, 0.6], [1.19, 0.9], [1.3, 0.5], [1.38, 0.7], [2.34, 1], [2.42, 0.6], [2.5, 0.9], [2.63, 0.6], [2.75, 0.8], [3.5, 0.9], [3.6, 0.6], [3.72, 0.8]],
	"popVol": 0.5, "popHP": 1300, "popLen": 0.03, "thumpVol": 0.35, "thumpF0": 140, "thumpF1": 60, "thumpLen": 0.05
}

const SFX_NAMES = ["like", "energy", "jump", "drunk", "crash", "shield", "viral", "overheat", "horn", "hornBack", "slip", "ui", "buy",
	"pumpkinBack", "pumpkinRoll", "squash", "peel"]
const CRUNCH_VARIANTS = 6
const BUMP_VARIANTS = 6

# ---------- runtime state ----------
var _nz = PackedFloat32Array()        # 1 s of white noise at SR (every JS noise buffer starts at its index 0)
var _mnz = PackedFloat32Array()       # same at MSR for the music drums
var _sfx = {}                         # name -> AudioStreamWAV
var _beeps = {}                       # beep() parameter key -> AudioStreamWAV
var _crunch = []                      # pre-rendered crunch variants (random offsets / frequencies)
var _bump = []                        # pumpkinBump variants (random pitch), rendered at v = 1
var _march_wav = null
var _v8_wav = null
var _mutex = Mutex.new()
var _pending = []                     # [kind, key, data] handed over by the worker tasks
var _tasks = {}                       # name -> WorkerThreadPool task id
var _pool = []
var _fading = []                      # [player, linear gain] fading out (setTargetAtTime(0, now, 0.03))
var _march_p = null
var _v8_p = null
var _march_until = 0.0
var _v8_until = 0.0
var _hidden = false
# music
var _steps = [[], []]                 # [menu, full][step 0..127] -> Array of [kind (0 tone, 1 drum), key, midi, type, vol, durMult]
var _levels = {}                      # bpm level (100 = menu) -> {key: PackedVector2Array}
var _drums = {}                       # key -> PackedVector2Array
var _sbus = 0
var _mbus = 0
var _lpf = null
var _mplayer = null
var _mpb = null
var _mframe = 0                       # frames pushed into the generator so far
var _mnext = 0.0                      # frame of the next sixteenth step
var _mstep = 0
var _voices = []                      # [buffer, start frame]
var _mgain = 0.0
var _mcut = 16000.0
var _empty_ok = true
var prof_fill_us = 0                  # last mixer fill time (µs), for profiling
var prof_tick_us = 0                  # last whole music tick time (µs)

func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	_sbus = _bus("SFX")
	_mbus = _bus("Music")
	if AudioServer.get_bus_effect_count(_mbus) > 0 and AudioServer.get_bus_effect(_mbus, 0) is AudioEffectLowPassFilter:
		_lpf = AudioServer.get_bus_effect(_mbus, 0)
	else:
		_lpf = AudioEffectLowPassFilter.new()
		_lpf.resonance = 1.12             # WebAudio default lowpass Q = 1 dB
		AudioServer.add_bus_effect(_mbus, _lpf, 0)
	_lpf.cutoff_hz = 16000.0
	AudioServer.set_bus_volume_db(_mbus, -80.0)
	var rng = RandomNumberGenerator.new()
	rng.seed = 7
	_nz.resize(SR)
	for i in SR:
		_nz[i] = rng.randf() * 2.0 - 1.0
	_mnz.resize(MSR)
	for i in MSR:
		_mnz[i] = rng.randf() * 2.0 - 1.0
	for i in POOL_SIZE:
		var p = AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool.append(p)
	_build_steps()
	var gen = AudioStreamGenerator.new()
	gen.mix_rate_mode = AudioStreamGenerator.MIX_RATE_CUSTOM
	gen.mix_rate = MSR
	gen.buffer_length = MUSIC_BUF_LEN
	_mplayer = AudioStreamPlayer.new()
	_mplayer.stream = gen
	_mplayer.bus = "Music"
	add_child(_mplayer)
	_mplayer.play()
	_mpb = _mplayer.get_stream_playback()
	_tasks["music"] = WorkerThreadPool.add_task(_task_music, false, "audio music")
	_tasks["sfx"] = WorkerThreadPool.add_task(_task_sfx, false, "audio sfx")
	_tasks["v8"] = WorkerThreadPool.add_task(_task_v8, false, "audio v8")
	_tasks["march"] = WorkerThreadPool.add_task(_task_march, false, "audio march")

func _exit_tree():
	for k in _tasks.keys():
		WorkerThreadPool.wait_for_task_completion(_tasks[k])
	_tasks.clear()

func _notification(what):
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_hidden = true
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_hidden = false

func _bus(bname):
	var i = AudioServer.get_bus_index(bname)
	if i < 0:
		AudioServer.add_bus()
		i = AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, bname)
		AudioServer.set_bus_send(i, "Master")
	return i

func _now():
	return Time.get_ticks_usec() / 1000000.0

func _sound_on():
	if game == null:
		return true
	return bool(game.save.sound)

# ---------- worker tasks: render everything once ----------
func _hand(kind, key, data):
	_mutex.lock()
	_pending.append([kind, key, data])
	_mutex.unlock()

func _task_sfx():
	for nm in SFX_NAMES:
		_hand("sfx", nm, _to_wav(_build_sfx(nm), SR))
	for f in [720.0, 960.0]:              # the two-tone siren of traffic.js / intersection.js
		_hand("beep", _beep_key(f, 0.45, "triangle", 0.035, null), _to_wav(_beep_buf(f, 0.45, T_TRI, 0.035, null), SR))
	var rng = RandomNumberGenerator.new()
	rng.seed = 11
	for i in CRUNCH_VARIANTS:
		_hand("crunch", i, _to_wav(_build_crunch(rng), SR))
	for i in BUMP_VARIANTS:
		_hand("bump", i, _to_wav(_build_bump(90.0 + 25.0 * (i + 0.5) / BUMP_VARIANTS), SR))

func _task_v8():
	_hand("v8", 0, _to_wav(_render_v8(), SR))

func _task_march():
	_hand("march", 0, _to_wav(_render_march(), SR))

func _task_music():
	_hand("drums", 0, _render_drums())
	_hand("level", 100, _render_level(100, false))
	_hand("level", 122, _render_level(122, true))
	var b = 124
	while b <= 148:
		_hand("level", b, _render_level(b, true))
		b += 2

func _drain():
	if _pending.is_empty() and _tasks.is_empty():
		return
	_mutex.lock()
	var got = _pending
	_pending = []
	_mutex.unlock()
	for it in got:
		_accept(it)
	for k in _tasks.keys():
		if WorkerThreadPool.is_task_completed(_tasks[k]):
			WorkerThreadPool.wait_for_task_completion(_tasks[k])
			_tasks.erase(k)
	if _tasks.is_empty():                 # results handed over after the last check
		_mutex.lock()
		got = _pending
		_pending = []
		_mutex.unlock()
		for it in got:
			_accept(it)

func _accept(it):
	match it[0]:
		"sfx":
			_sfx[it[1]] = it[2]
		"beep":
			_beeps[it[1]] = it[2]
		"crunch":
			_crunch.append(it[2])
		"bump":
			_bump.append(it[2])
		"v8":
			_v8_wav = it[2]
		"march":
			_march_wav = it[2]
		"drums":
			_drums = it[2]
		"level":
			_levels[it[1]] = it[2]

func _await_task(nm):                     # a sound is needed before its background render finished: wait for it
	if _tasks.has(nm):
		WorkerThreadPool.wait_for_task_completion(_tasks[nm])
		_tasks.erase(nm)
	_mutex.lock()
	var got = _pending
	_pending = []
	_mutex.unlock()
	for it in got:
		_accept(it)

# ---------- playback ----------
func _get_player():
	for p in _pool:
		if not p.playing and p != _march_p and p != _v8_p and not _is_fading(p):
			return p
	var best = null
	var bestPos = -1.0
	for p in _pool:                       # all busy: steal the one that has played longest
		if p == _march_p or p == _v8_p or _is_fading(p):
			continue
		var pos = p.get_playback_position()
		if pos > bestPos:
			bestPos = pos
			best = p
	return best

func _is_fading(p):
	for f in _fading:
		if f[0] == p:
			return true
	return false

func _play(stream, gain = 1.0):
	if stream == null:
		return null
	var p = _get_player()
	if p == null:
		return null
	p.stop()
	p.stream = stream
	p.volume_db = linear_to_db(maxf(gain, 0.00001))
	p.play()
	return p

func _play_sfx(nm):
	if not _sound_on():
		return
	if not _sfx.has(nm):
		_drain()
	if not _sfx.has(nm):                  # not rendered yet (first frames): render it now
		_sfx[nm] = _to_wav(_build_sfx(nm), SR)
	_play(_sfx[nm])

func like(): _play_sfx("like")
func energy(): _play_sfx("energy")
func jump(): _play_sfx("jump")
func drunk(): _play_sfx("drunk")
func crash(): _play_sfx("crash")
func shield(): _play_sfx("shield")
func viral(): _play_sfx("viral")
func overheat(): _play_sfx("overheat")
func horn(): _play_sfx("horn")
func hornBack(): _play_sfx("hornBack")
func slip(): _play_sfx("slip")
func ui(): _play_sfx("ui")
func buy(): _play_sfx("buy")
func pumpkinBack(): _play_sfx("pumpkinBack")
func pumpkinRoll(): _play_sfx("pumpkinRoll")
func squash(): _play_sfx("squash")
func peel(): _play_sfx("peel")

# a crunchy bite (market.js): random burst offsets / frequencies -> one of several pre-rendered variants
func crunch():
	if not _sound_on():
		return
	if _crunch.is_empty():
		_await_task("sfx")
	if _crunch.is_empty():
		var rng = RandomNumberGenerator.new()
		_crunch.append(_to_wav(_build_crunch(rng), SR))
	_play(_crunch[randi() % _crunch.size()])

# a single soft bump while a pumpkin rolls near the rider (vol 0..1)
func pumpkinBump(v = 1.0):
	if not _sound_on() or v == null or v <= 0:
		return
	if _bump.is_empty():
		_await_task("sfx")
	if _bump.is_empty():
		_bump.append(_to_wav(_build_bump(102.5), SR))
	# PORT: the random pitch 90..115 Hz is picked from 6 pre-rendered variants, and v scales the player volume
	# (JS scales the envelope peak 0.09 * v; the exponential tail to 0.0001 differs only below -60 dB).
	_play(_bump[randi() % _bump.size()], minf(float(v), 1.0))

func _beep_key(freq, dur, type, vol, slideTo):
	return "%s|%s|%s|%s|%s" % [freq, dur, type, vol, slideTo]

func beep(freq, dur, type, vol, slideTo = null):
	if not _sound_on():
		return
	var key = _beep_key(float(freq), float(dur), type, float(vol), (float(slideTo) if slideTo else null))
	if not _beeps.has(key):
		_drain()
	if not _beeps.has(key):
		_beeps[key] = _to_wav(_beep_buf(float(freq), float(dur), _wtype(type), float(vol), slideTo), SR)
	_play(_beeps[key])

func marchPlay():
	if not _sound_on():
		return
	marchStop()
	if _march_wav == null:
		_await_task("march")
	if _march_wav == null:
		_march_wav = _to_wav(_render_march(), SR)
	_march_p = _play(_march_wav)
	_march_until = _now() + 8 * 60.0 / MARCH.bpm + 0.05

func marchStop():
	if _march_p != null:
		_fading.append([_march_p, 1.0])
	_march_p = null
	_march_until = 0.0

func v8Play():
	if not _sound_on():
		return
	v8Stop()
	if _v8_wav == null:
		_await_task("v8")
	if _v8_wav == null:
		_v8_wav = _to_wav(_render_v8(), SR)
	_v8_p = _play(_v8_wav)
	_v8_until = _now() + V8.dur + 0.05

func v8Stop():
	if _v8_p != null:
		_fading.append([_v8_p, 1.0])
	_v8_p = null
	_v8_until = 0.0

func _process(dt):
	_drain()
	if not _fading.is_empty():            # out.gain.setTargetAtTime(0, now, 0.03)
		var keep = []
		var k = exp(-dt / 0.03)
		for f in _fading:
			f[1] *= k
			if f[1] < 0.0005 or not f[0].playing:
				f[0].stop()
				f[0].volume_db = 0.0
			else:
				f[0].volume_db = linear_to_db(f[1])
				keep.append(f)
		_fading = keep
	if _march_p != null and not _march_p.playing:
		_march_p = null
	if _v8_p != null and not _v8_p.playing:
		_v8_p = null
	_music_tick(dt)

# ---------- music: step sequencer + mixer ----------
func _build_steps():
	for full in [false, true]:
		var tbl = []
		for step in 128:
			var ev = []
			var bar = (step >> 4) % 8
			var s = step % 16
			var ch = CHORDS[bar % 4]
			if (s in BASS_STEPS) if full else (s % 8 == 0):
				ev.append(_tone_spec(ch[0], T_TRI, 0.2, 1.8 if full else 6.0))
			var m = MELODY[bar % 4][s]
			if m:
				ev.append(_tone_spec(m, T_SQUARE, 0.05 if full else 0.03, 2.4))
			if not full:
				if s % 2 == 0:
					ev.append(_tone_spec(ch[1 + (s >> 1) % 3], T_TRI, 0.06, 3.0))   # soft arpeggio
			else:
				if bar >= 4 and s % 2 == 1:
					ev.append(_tone_spec(ch[1 + ((s - 1) >> 1) % 3] + 12, T_SQUARE, 0.022, 1.2))   # second half: sparkle
				if s % 4 == 0:
					ev.append([1, "kick"])
				if s % 8 == 4:
					ev.append([1, "snare"])
				if s % 2 == 0:
					ev.append([1, "hat6" if s % 4 == 2 else "hat3"])
			tbl.append(ev)
		_steps[1 if full else 0] = tbl

func _tone_spec(midi, type, vol, mult):
	return [0, "%d|%d|%s|%s" % [midi, type, vol, mult], midi, type, vol, mult]

func _render_level(bpm, full):
	var d = 60.0 / bpm / 4.0
	var out = {}
	for ev in _steps[1 if full else 0]:
		for e in ev:
			if e[0] == 0 and not out.has(e[1]):
				out[e[1]] = _to_v2(_tone_buf(e[2], d * e[5], e[3], e[4]))
	return out

func _render_drums():
	return {
		"kick": _to_v2(_kick_buf()),
		"snare": _to_v2(_noise_hit_buf(0.13, 0.13, 1500.0)),
		"hat6": _to_v2(_noise_hit_buf(0.03, 0.06, 7000.0)),
		"hat3": _to_v2(_noise_hit_buf(0.03, 0.03, 7000.0))
	}

func _level_bufs(full, bpm):
	if not full:
		return _levels.get(100)
	var lv = 122 + 2 * clampi(roundi((bpm - 122.0) / 2.0), 0, 13)
	if _levels.has(lv):
		return _levels[lv]
	for dd in range(2, 28, 2):            # not rendered yet: nearest ready tempo level
		if _levels.has(lv - dd):
			return _levels[lv - dd]
		if _levels.has(lv + dd):
			return _levels[lv + dd]
	return null

func _music_tick(dt):
	if _mpb == null:
		return
	var t0 = Time.get_ticks_usec()
	var audible = true
	var playing = false
	var k = 0.0
	var drunkMuffle = false
	if game != null:
		var S = game.STATE
		audible = bool(game.save.music) and game.state != S["PAUSE"] and not _hidden
		playing = game.state == S["PLAY"] and game.countdown <= 0
		var span = float(game.maxSpeed) - float(game.baseSpeed)
		if span != 0.0:
			k = clampf((float(game.speed) - float(game.baseSpeed)) / span, 0.0, 1.0)
		drunkMuffle = playing and float(game.drunkK) > 0.5
	else:
		audible = not _hidden
	var target = ((MUSIC_VOL if playing else MUSIC_VOL * 0.7) if audible else 0.0)
	if _now() < maxf(_march_until, _v8_until):
		target *= 0.3                     # ducked under the SUV V8 rev (or the march)
	_mgain += (target - _mgain) * (1.0 - exp(-dt / 0.08))
	AudioServer.set_bus_volume_db(_mbus, linear_to_db(maxf(_mgain, 0.00001)))
	_mcut += ((700.0 if drunkMuffle else 16000.0) - _mcut) * (1.0 - exp(-dt / 0.25))
	_lpf.cutoff_hz = _mcut
	var n = _mpb.get_frames_available()
	if n <= 0:
		return
	var bpm = (122.0 + 26.0 * k) if playing else 100.0
	var bufs = _level_bufs(playing, bpm)
	if not audible or bufs == null or _drums.is_empty():
		_mnext = _mframe + 0.1 * MSR
	else:
		if _mnext < _mframe:
			_mnext = float(_mframe)
		var stepDur = 60.0 / bpm / 4.0 * MSR     # sixteenth notes, in frames
		var tbl = _steps[1 if playing else 0]
		while _mnext < _mframe + n:
			var st = int(_mnext)
			for e in tbl[_mstep]:
				var b = (_drums.get(e[1]) if e[0] == 1 else bufs.get(e[1]))
				if b != null:
					_voices.append([b, st])
			_mnext += stepDur
			_mstep = (_mstep + 1) % 128
	_mpb.push_buffer(_music_fill(n))
	prof_tick_us = Time.get_ticks_usec() - t0

# mixes the active voices into n stereo frames (the only per-sample GDScript work at runtime)
func _music_fill(n):
	var t0 = Time.get_ticks_usec()
	var acc = PackedVector2Array()
	acc.resize(n)
	var F = _mframe
	if not _voices.is_empty():
		var keep = []
		for v in _voices:
			var buf = v[0]
			var o = v[1] - F
			if o >= n:
				keep.append(v)
				continue
			var blen = buf.size()
			var i0 = maxi(o, 0)
			var j = i0 - o
			var cnt = mini(n - i0, blen - j)
			if cnt > 0:
				var d = j - i0
				for i in range(i0, i0 + cnt):
					acc[i] += buf[i + d]
			if o + blen > n:
				keep.append(v)
		_voices = keep
	_mframe += n
	prof_fill_us = Time.get_ticks_usec() - t0
	return acc

# ---------- offline renderers ----------
func _wtype(t):
	match t:
		"square":
			return T_SQUARE
		"sawtooth":
			return T_SAW
		"triangle":
			return T_TRI
	return T_SINE

func _hz(midi):
	return 440.0 * pow(2.0, (midi - 69) / 12.0)

# AudioParam automation (WebAudio semantics: a ramp runs from the previous event's time / value), one value per sample
func _curve(ev, n, rate, dflt):
	var out = PackedFloat32Array()
	out.resize(n)
	var cv = float(dflt)
	var ct = 0.0
	var i = 0
	for e in ev:
		var et = float(e[1])
		var vv = float(e[2])
		var endI = mini(n, int(ceil(et * rate - 0.000001)))
		if e[0] == EV_SET or et <= ct:
			while i < endI:
				out[i] = cv
				i += 1
		elif e[0] == EV_LIN:
			var span = et - ct
			while i < endI:
				out[i] = cv + (vv - cv) * ((float(i) / rate - ct) / span)
				i += 1
		else:
			var span2 = et - ct
			var ratio = vv / cv
			var x = cv * pow(ratio, (float(i) / rate - ct) / span2)
			var mul = pow(ratio, 1.0 / (rate * span2))
			while i < endI:
				out[i] = x
				x *= mul
				i += 1
		cv = vv
		ct = maxf(ct, et)
	while i < n:
		out[i] = cv
		i += 1
	return out

func _const(n, v):
	var out = PackedFloat32Array()
	out.resize(n)
	out.fill(v)
	return out

func _poly_blep(t, dt):
	if t < dt:
		t /= dt
		return t + t - t * t - 1.0
	if t > 1.0 - dt:
		t = (t - 1.0) / dt
		return t * t + t + t + 1.0
	return 0.0

# band-limited oscillator (poly-BLEP for square / sawtooth), phase as in WebAudio (sine series starting at 0)
func _osc(type, fc, rate, table = null):
	var n = fc.size()
	var out = PackedFloat32Array()
	out.resize(n)
	var ph = 0.0
	var inv = 1.0 / rate
	if table != null:
		var tl = table.size()
		for i in n:
			var p = ph * tl
			var j = int(p)
			var fr = p - j
			out[i] = table[j] + (table[(j + 1) % tl] - table[j]) * fr
			ph += fc[i] * inv
			ph -= floor(ph)
		return out
	match type:
		T_SINE:
			for i in n:
				out[i] = sin(TAU * ph)
				ph += fc[i] * inv
				ph -= floor(ph)
		T_SQUARE:
			for i in n:
				var dt = fc[i] * inv
				var t2 = ph + 0.5
				t2 -= floor(t2)
				out[i] = ((1.0 if ph < 0.5 else -1.0) + _poly_blep(ph, dt) - _poly_blep(t2, dt)) * BUILTIN_NORM
				ph += dt
				ph -= floor(ph)
		T_SAW:
			for i in n:
				var dt = fc[i] * inv
				var t2 = ph + 0.5
				t2 -= floor(t2)
				out[i] = (2.0 * t2 - 1.0 - _poly_blep(t2, dt)) * BUILTIN_NORM
				ph += dt
				ph -= floor(ph)
		_:
			for i in n:
				var t3 = ph + 0.75
				t3 -= floor(t3)
				out[i] = 4.0 * absf(t3 - 0.5) - 1.0
				ph += fc[i] * inv
				ph -= floor(ph)
	return out

# WebAudio BiquadFilterNode (Audio EQ cookbook as in the spec); fc = frequency curve, coefficients follow it every 16 samples
func _biquad(x, type, fc, q, rate):
	var n = x.size()
	var out = PackedFloat32Array()
	out.resize(n)
	var b0 = 0.0
	var b1 = 0.0
	var b2 = 0.0
	var a1 = 0.0
	var a2 = 0.0
	var x1 = 0.0
	var x2 = 0.0
	var y1 = 0.0
	var y2 = 0.0
	var lastF = -1.0
	for i in n:
		if (i & 15) == 0 and fc[i] != lastF:
			lastF = fc[i]
			var w0 = TAU * clampf(lastF, 1.0, rate * 0.4999) / rate
			var cs = cos(w0)
			var sn = sin(w0)
			var al = 0.0
			if type == F_BP:
				al = sn / (2.0 * q)
			else:
				al = sn / (2.0 * pow(10.0, q / 20.0))
			var a0 = 1.0 + al
			if type == F_LP:
				b0 = (1.0 - cs) * 0.5 / a0
				b1 = (1.0 - cs) / a0
				b2 = b0
			elif type == F_HP:
				b0 = (1.0 + cs) * 0.5 / a0
				b1 = -(1.0 + cs) / a0
				b2 = b0
			else:
				b0 = al / a0
				b1 = 0.0
				b2 = -al / a0
			a1 = -2.0 * cs / a0
			a2 = (1.0 - al) / a0
		var xi = x[i]
		var y = b0 * xi + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
		x2 = x1
		x1 = xi
		y2 = y1
		y1 = y
		out[i] = y
	return out

func _mul(x, g):
	var n = x.size()
	for i in n:
		x[i] *= g[i]
	return x

func _scale(x, k):
	for i in x.size():
		x[i] *= k
	return x

# dst += src starting at time t (s); returns the (possibly grown) dst
func _add(dst, src, t, rate = SR):
	var off = int(round(t * rate))
	var need = off + src.size()
	if dst.size() < need:
		dst.resize(need)
	for i in src.size():
		dst[off + i] += src[i]
	return dst

# a buffer source playing the cached noise buffer from its start (limit = buffer length, loop = ns.loop)
func _noise(n, src, limit, loop = false):
	var out = PackedFloat32Array()
	out.resize(n)
	var m = mini(limit, src.size())
	if loop:
		for i in n:
			out[i] = src[i % m]
	else:
		for i in mini(n, m):
			out[i] = src[i]
	return out

# beep(): oscillator with optional exponential slide, gain vol -> 0.001 exponentially over dur, stopped at dur + 0.02
func _beep_buf(freq, dur, type, vol, slideTo):
	var n = int((dur + 0.02) * SR)
	var fe = [[EV_SET, 0.0, freq]]
	if slideTo:
		fe.append([EV_EXP, dur, float(slideTo)])
	var x = _osc(type, _curve(fe, n, SR, freq), SR)
	return _mul(x, _curve([[EV_SET, 0.0, vol], [EV_EXP, dur, 0.001]], n, SR, vol))

func _build_sfx(nm):
	match nm:
		"like":
			return _beep_buf(880.0, 0.09, T_SQUARE, 0.04, 1320.0)
		"energy":
			return _beep_buf(440.0, 0.28, T_SAW, 0.05, 1320.0)
		"jump":
			return _beep_buf(300.0, 0.16, T_SINE, 0.09, 620.0)
		"drunk":
			return _beep_buf(520.0, 0.4, T_TRI, 0.09, 170.0)
		"crash":
			return _beep_buf(170.0, 0.45, T_SAW, 0.12, 40.0)
		"shield":
			return _beep_buf(240.0, 0.3, T_SQUARE, 0.07, 900.0)
		"viral":
			var a = _beep_buf(523.0, 0.11, T_TRI, 0.07, 784.0)
			return _add(a, _beep_buf(784.0, 0.18, T_TRI, 0.07, 1175.0), 0.09)
		"overheat":
			var b = _beep_buf(260.0, 0.35, T_SAW, 0.11, 55.0)
			return _add(b, _beep_buf(120.0, 0.45, T_SQUARE, 0.09, 32.0), 0.07)
		"horn":
			var h = _beep_buf(392.0, 0.38, T_SQUARE, 0.045, null)
			return _add(h, _beep_buf(494.0, 0.38, T_SQUARE, 0.035, null), 0.0)
		"hornBack":
			# car from behind: a deeper, harsher double honk (short + long)
			var hb = PackedFloat32Array()
			for p in [[0.0, 0.16], [0.23, 0.5]]:
				hb = _add(hb, _beep_buf(233.0, p[1], T_SAW, 0.05, null), p[0])
				hb = _add(hb, _beep_buf(233.0 * 1.26, p[1], T_SAW, 0.035, null), p[0])
			return hb
		"slip":
			return _beep_buf(1400.0, 0.35, T_SAW, 0.025, 600.0)
		"ui":
			return _beep_buf(660.0, 0.05, T_SQUARE, 0.035, null)
		"buy":
			return _beep_buf(520.0, 0.22, T_TRI, 0.09, 1040.0)
		"pumpkinBack":
			# rolling pumpkin from behind (with the "!" warning): a low rumble with bumps
			var pb = _mk_noise_burst(PackedFloat32Array(), 0.0, 1.0, 0.12, F_LP, 160.0, 90.0)
			var dl = [0.0, 0.2, 0.38, 0.62]
			for kk in 4:
				pb = _mk_thud(pb, dl[kk], 110.0 - kk * 8, 0.2, 0.16)
			return pb
		"pumpkinRoll":
			# oncoming pumpkin when the rider sits in its lane: two heavier bumps
			var pr = _mk_noise_burst(PackedFloat32Array(), 0.0, 0.6, 0.1, F_LP, 150.0, 80.0)
			pr = _mk_thud(pr, 0.0, 95.0, 0.22, 0.18)
			return _mk_thud(pr, 0.24, 85.0, 0.2, 0.2)
		"squash":
			# crash into a pumpkin: a wet squashy splat
			var sq = _mk_noise_burst(PackedFloat32Array(), 0.0, 0.35, 0.3, F_BP, 1100.0, 220.0)
			sq = _mk_thud(sq, 0.0, 130.0, 0.3, 0.3)
			return _mk_noise_burst(sq, 0.06, 0.25, 0.12, F_BP, 2400.0, 600.0)
		"peel":
			# banana peel: a short squish + a slide whistle up and down
			var pl = _mk_noise_burst(PackedFloat32Array(), 0.0, 0.09, 0.12, F_BP, 1600.0, 700.0)
			var n = int(0.55 * SR)
			var fc = _curve([[EV_SET, 0.04, 420.0], [EV_EXP, 0.24, 1500.0], [EV_EXP, 0.5, 560.0]], n, SR, 440.0)
			var g = _curve([[EV_SET, 0.0, 0.0001], [EV_LIN, 0.06, 0.05], [EV_EXP, 0.52, 0.0001]], n, SR, 1.0)
			return _add(pl, _mul(_osc(T_SINE, fc, SR), g), 0.0)
	return PackedFloat32Array()

func _build_crunch(rng):
	# a crunchy bite: a dull bite thump + 4 crackly high noise bursts
	var c = _mk_noise_burst(PackedFloat32Array(), 0.0, 0.07, 0.22, F_LP, 600.0, 0.0)
	var dl = [0.0, 0.05, 0.11, 0.18]
	for kk in 4:
		c = _mk_noise_burst(c, dl[kk] + rng.randf() * 0.015, 0.045, 0.18 - kk * 0.03, F_BP, 2600.0 + rng.randf() * 1600.0, 1400.0)
	return c

func _build_bump(f):
	return _mk_thud(PackedFloat32Array(), 0.0, f, 0.09, 0.12)

# a hollow pumpkin bump: falling sine + a dull low-passed knock
func _mk_thud(dst, t, f, vol, len):
	var n = int((len + 0.02) * SR)
	var fc = _curve([[EV_SET, 0.0, f], [EV_EXP, len, f * 0.55]], n, SR, f)
	var g = _curve([[EV_SET, 0.0, 0.0001], [EV_LIN, 0.008, vol], [EV_EXP, len, 0.0001]], n, SR, 1.0)
	dst = _add(dst, _mul(_osc(T_SINE, fc, SR), g), t)
	return _mk_noise_burst(dst, t, len * 0.5, vol * 0.5, F_LP, 380.0, 0.0)

func _mk_noise_burst(dst, t, len, vol, type, f, f2):
	var n = int((len + 0.02) * SR)
	var fe = [[EV_SET, 0.0, f]]
	if f2:
		fe.append([EV_EXP, len, f2])
	var x = _biquad(_noise(n, _nz, int(0.6 * SR)), type, _curve(fe, n, SR, f), 2.5 if type == F_BP else 0.7, SR)
	x = _mul(x, _curve([[EV_SET, 0.0, vol], [EV_EXP, len, 0.0001]], n, SR, vol))
	return _add(dst, x, t)

# music tone(): 8 ms linear attack, exponential decay to 0.0001 at dur, stopped at dur + 0.02
func _tone_buf(midi, dur, type, vol):
	var n = int((dur + 0.02) * MSR)
	var x = _osc(type, _const(n, _hz(midi)), MSR)
	return _mul(x, _curve([[EV_SET, 0.0, 0.0001], [EV_LIN, 0.008, vol], [EV_EXP, dur, 0.0001]], n, MSR, 1.0))

func _kick_buf():
	var n = int(0.18 * MSR)
	var x = _osc(T_SINE, _curve([[EV_SET, 0.0, 150.0], [EV_EXP, 0.12, 45.0]], n, MSR, 150.0), MSR)
	return _mul(x, _curve([[EV_SET, 0.0, 0.4], [EV_EXP, 0.16, 0.0001]], n, MSR, 0.4))

func _noise_hit_buf(dur, vol, cutoff):
	var n = int((dur + 0.02) * MSR)
	var x = _biquad(_noise(n, _mnz, int(0.25 * MSR)), F_HP, _const(n, cutoff), 1.0, MSR)
	return _mul(x, _curve([[EV_SET, 0.0, vol], [EV_EXP, dur, 0.0001]], n, MSR, vol))

func _to_v2(x):
	var out = PackedVector2Array()
	out.resize(x.size())
	for i in x.size():
		out[i] = Vector2(x[i], x[i])
	return out

func _to_wav(x, rate):
	var b = PackedByteArray()
	b.resize(x.size() * 2)
	for i in x.size():
		b.encode_s16(i * 2, clampi(int(round(x[i] * 32767.0)), -32768, 32767))
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = b
	return w

# ---------- march render (scheduled once on the audio clock in JS; here one buffer) ----------
func _march_note(dst, midi, t, dur, type, vol):     # hard attack, flat sustain, short exponential cut-off
	var n = int((dur + 0.02) * SR)
	var x = _osc(type, _const(n, _hz(midi)), SR)
	x = _mul(x, _curve([[EV_SET, 0.0, 0.0001], [EV_LIN, MARCH.attack, vol], [EV_SET, maxf(0.02, dur - 0.04), vol], [EV_EXP, dur, 0.0001]], n, SR, 1.0))
	return _add(dst, x, t)

func _march_thump(dst, t, f0, f1, vol, len):        # sine pitch drop (boot / bass drum)
	var n = int((len + 0.02) * SR)
	var x = _osc(T_SINE, _curve([[EV_SET, 0.0, f0], [EV_EXP, len, f1]], n, SR, f0), SR)
	return _add(dst, _mul(x, _curve([[EV_SET, 0.0, vol], [EV_EXP, len, 0.0001]], n, SR, vol)), t)

func _march_hiss(dst, t, type, f, vol, len):        # filtered burst from the cached noise buffer
	var n = int((len + 0.02) * SR)
	var x = _biquad(_noise(n, _nz, int(0.5 * SR)), type, _const(n, f), 1.0, SR)
	return _add(dst, _mul(x, _curve([[EV_SET, 0.0, vol], [EV_EXP, len, 0.0001]], n, SR, vol)), t)

func _render_march():
	var M = MARCH
	var b = 60.0 / M.bpm
	var lead = PackedFloat32Array()
	for e in M.lead:
		var dur = e[2] * b * M.leadLen
		lead = _march_note(lead, e[0], e[1] * b, dur, T_SAW, M.leadVol)
		lead = _march_note(lead, e[0] - 12, e[1] * b, dur, T_SAW, M.lowVol)
	var out = _biquad(lead, F_LP, _const(lead.size(), float(M.lp)), 1.0, SR)
	for e in M.bass:
		out = _march_note(out, e[0], e[1] * b, b * M.bassLen, T_TRI, M.bassVol)
	for s in M.boots:
		out = _march_thump(out, s * b, M.bootF0, M.bootF1, M.bootVol, M.bootLen)
		out = _march_hiss(out, s * b, F_LP, M.bootLP, M.bootNoise, M.bootNoiseLen)
	for s in M.snare:
		out = _march_hiss(out, s * b, F_HP, M.snareHP, M.snareVol, M.snareLen)
		var n = int((M.rimLen + 0.02) * SR)                                     # rimshot click
		var x = _osc(T_SQUARE, _const(n, float(M.rimF)), SR)
		out = _add(out, _mul(x, _curve([[EV_SET, 0.0, M.rimVol], [EV_EXP, M.rimLen, 0.0001]], n, SR, 1.0)), s * b)
	for s in M.crash:
		out = _march_hiss(out, s * b, F_HP, M.crashHP, M.crashVol, M.crashLen)
	for s in M.kick:
		out = _march_thump(out, s * b, M.kickF0, M.kickF1, M.kickVol, M.kickLen)
	return _scale(out, M.vol)

# ---------- V8 render ----------
func _v8_wave():
	# one 720° cycle: gaussian pulses -> Fourier coefficients -> PeriodicWave (normalized to peak 1 like WebAudio)
	var E = V8
	var TL = 2048
	var sm = PackedFloat32Array()
	sm.resize(E.harm + 1)
	for k in range(1, E.harm + 1):
		sm[k] = exp(-0.5 * pow(TAU * k * E.pw, 2))
	var G = PackedFloat32Array()             # G(u) = sum_k sm_k cos(2 pi k u); the wave = sum_cyl a * G(phase - p)
	G.resize(TL)
	for j in TL:
		var c1 = cos(TAU * j / TL)
		var cPrev = 1.0
		var cK = c1
		var s = 0.0
		for k in range(1, E.harm + 1):
			s += sm[k] * cK
			var nx = 2.0 * c1 * cK - cPrev
			cPrev = cK
			cK = nx
		G[j] = s
	var tab = PackedFloat32Array()
	tab.resize(TL)
	var mx = 0.0
	for j in TL:
		var v = 0.0
		for c in E.cyl:
			var u = fposmod(float(j) - c[0] * TL, float(TL))
			var i0 = int(u)
			var fr = u - i0
			v += c[1] * (G[i0] + (G[(i0 + 1) % TL] - G[i0]) * fr)
		tab[j] = v
		mx = maxf(mx, absf(v))
	if mx > 0.0:
		tab = _scale(tab, 1.0 / mx)
	return tab

func _v8_gain(thr):
	return 0.0001 if thr <= 0 else 0.25 + 0.75 * thr

func _render_v8():
	var E = V8
	var n = int((E.dur + 0.05) * SR)
	var evRpm = []
	var evPre = []
	var evEnv = [[EV_SET, 0.0, 0.0001]]
	var evNf = []
	var evNg = []
	for i in E.rpm.size():
		var r = E.rpm[i]
		var kind = EV_SET if i == 0 else EV_EXP
		evRpm.append([kind, r[0], float(r[1])])
		evPre.append([kind, r[0], E.lpBase + E.lpK * (r[1] - 800)])
		evEnv.append([kind, r[0], _v8_gain(r[2])])
		evNf.append([kind, r[0], E.noiseBase + E.noiseK * r[1]])
		evNg.append([kind, r[0], maxf(0.0001, E.noiseVol * r[2])])
	var rpm = _curve(evRpm, n, SR, 800.0)
	var fo = _scale(rpm.duplicate(), 1.0 / 120.0)
	var osc = _osc(T_SINE, fo, SR, _v8_wave())
	var pre = _biquad(osc, F_LP, _curve(evPre, n, SR, 420.0), E.lpQ, SR)
	var fs = _scale(rpm.duplicate(), 1.0 / 15.0)
	var sub = _osc(T_TRI, fs, SR)
	var drive = float(E.drive)
	var tn = tanh(drive)
	var preGain = float(E.preGain)
	var subVol = float(E.subVol)
	for i in n:                             # mix -> tanh waveshaper (curve input clamped to [-1, 1])
		var m = clampf((pre[i] + sub[i] * subVol) * preGain, -1.0, 1.0)
		pre[i] = tanh(drive * m) / tn
	var post = _biquad(pre, F_LP, _const(n, float(E.postLP)), 1.0, SR)
	var roar = _biquad(_noise(n, _nz, int(0.5 * SR), true), F_BP, _curve(evNf, n, SR, 600.0), 0.8, SR)   # intake / exhaust roar
	roar = _mul(roar, _curve(evNg, n, SR, 0.0001))
	var env = _curve(evEnv, n, SR, 1.0)
	var out = PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = (post[i] + roar[i]) * env[i]
	for p in E.pops:                        # exhaust crackle on the lift-offs: noise burst + low pop
		var tt = p[0]
		var s = p[1]
		var pn = int((E.popLen + 0.02) * SR)
		var x = _biquad(_noise(pn, _nz, int(0.5 * SR)), F_HP, _const(pn, float(E.popHP)), 1.0, SR)
		out = _add(out, _mul(x, _curve([[EV_SET, 0.0, E.popVol * s], [EV_EXP, E.popLen, 0.0001]], pn, SR, 1.0)), tt)
		var tn2 = int((E.thumpLen + 0.02) * SR)
		var o = _osc(T_SINE, _curve([[EV_SET, 0.0, float(E.thumpF0)], [EV_EXP, E.thumpLen, float(E.thumpF1)]], tn2, SR, 1.0), SR)
		out = _add(out, _mul(o, _curve([[EV_SET, 0.0, E.thumpVol * s], [EV_EXP, E.thumpLen, 0.0001]], tn2, SR, 1.0)), tt)
	return _scale(out, E.vol)

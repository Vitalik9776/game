extends Node
## Scootergame — Godot 4.8 port of the HTML5 canvas game (the original lives in ../js/*.js).
##
## The whole game is one class, like the original plain scripts that share globals: each section below is one
## original JS file, translated line by line with the same names. Drawing goes through `ctx`, a Canvas2D-compatible
## context (scripts/canvas2d.gd). The menu / overlays are in scripts/ui.gd, the synthesized sound in scripts/audio.gd.


# ===================== core.js =====================

var canvas = null                 # PORT: the main canvas is the "Canvas" Node2D; ctx draws into its canvas item
var ctx = null                    # Ctx2D; bake.js temporarily redirects it to an offscreen canvas while it bakes a sprite
var main_ctx = null               # PORT: the screen context (ctx is reset to it every frame)

# ---------- Layout ----------
var W = 0.0
var H = 0.0
var DPR = 1.0
var horizonY = 0.0
var groundY = 0.0
var scaleX = 0.0
var vpX = 0.0
var camH = 0.0
var f = 0.0
# Lanes: -1, 0, 1 are the three road lanes, -2 / +2 are the sidewalks (rideable, but lamps and trees stand there)
var LANES = [-2, -1, 0, 1, 2]
var ROAD_LANES = [-1, 0, 1]
# Road lane centres at x = -1.4, 0, 1.4; the sidewalk "lanes" run along the middle of each sidewalk
const LANE_W = 1.4
const ROAD_HALF = LANE_W * 1.5 # 3 road lanes
const SW_W = 1.6 # sidewalk width
const SIDE_X = ROAD_HALF + SW_W / 2.0 # centre of a sidewalk
func laneX(l): return signf(l) * SIDE_X if absf(l) >= 2 else l * LANE_W
func isSidewalk(l): return absf(l) >= 2

# Chase camera: it sits behind and above the rider and looks down the street, so the horizon is in the
# upper part of the screen, the road converges to a vanishing point and the rider rides in the lower third.
# Shifted-lens projection: every point has the same depth (z + K_CAM) for x and y, verticals stay vertical.
# Horizontal and vertical scale are equal (scaleX === f), so the world is not stretched on any screen shape.
var VIS_HORIZON = 0.0
var safeTop = 0.0                 # notch / status bar inset (px), HUD is drawn below it
const CAM_H = 6.5                 # camera height above the road (the rider is ~1.95 tall)
const K_CAM = 6.0                 # camera distance behind the rider (z = 0)
const F_PROJ = 7.4164             # focal factor
const HORIZON_FRAC = 0.22         # horizon line, fraction of the screen height from the top
const RIDER_FRAC = 0.185          # rider height as a fraction of the screen height
var camLat = 0.0                  # lateral camera offset (world x)
var follow = 0.0                  # how much the camera follows the rider sideways (0 when all 5 lanes fit)
func resize():
	# PORT: the project uses stretch mode canvas_items / expand, so the viewport size is in "CSS px" like the browser
	var vs = get_viewport().get_visible_rect().size
	W = vs.x
	H = vs.y
	var win = get_window().size
	DPR = minf(maxf(1.0, float(win.x) / maxf(1.0, W)), 2.0)
	safeTop = 0.0
	if OS.has_feature("mobile"):
		var sa = DisplayServer.get_display_safe_area()
		safeTop = maxf(0.0, float(sa.position.y)) * H / maxf(1.0, float(win.y))
	vpX = W / 2.0
	var u = H * RIDER_FRAC / 1.95        # px per world unit at the rider's depth
	scaleX = u * K_CAM / F_PROJ
	f = scaleX
	camH = CAM_H
	horizonY = H * HORIZON_FRAC
	VIS_HORIZON = horizonY
	groundY = horizonY + CAM_H * u       # screen y of the rider's wheel
	# narrow (portrait) screens cannot show both sidewalks: follow the rider just enough to keep him on screen
	follow = maxf(0.0, minf(0.7, 1.0 - (W / 2.0 - 0.9 * u) / (SIDE_X * u)))

# perspective: z = distance ahead of the rider
func camDepth(z, y = 0.0): return z + K_CAM # horizontal distance; independent of height
func persp(z): return F_PROJ / maxf(NEAR, camDepth(z, 0.0))
func projY(z, y = 0.0):
	var Z = maxf(NEAR, camDepth(z, y))
	return horizonY + (camH - y) * f * F_PROJ / Z
func sx(x, z): return vpX + (x + cvX(z) - camLat) * scaleX * F_PROJ / maxf(NEAR, camDepth(z, 0.0))


# ===================== Godot glue (replaces the browser APIs) =====================

var sfx = null                    # GameAudio (audio.gd): sfx.like(), sfx.jump(), ...
var gui = null                    # GameUI (ui.gd): the HTML menu / overlays
var _canvas_node: Node2D = null
var _img_cache = {}
var _ls = null                    # localStorage stand-in (user://storage.cfg)
const LS_PATH = "user://storage.cfg"

func make_canvas(w = 300, h = 150):
	return Ctx2D.Surface.new(int(w), int(h))

func load_img(path):
	if _img_cache.has(path):
		return _img_cache[path]
	var p = "res://" + path
	var t = null
	if ResourceLoader.exists(p):
		t = load(p)
	_img_cache[path] = t
	return t

func img_w(img): return Ctx2D.img_size(img).x
func img_h(img): return Ctx2D.img_size(img).y
func now_ms(): return Time.get_ticks_usec() / 1000.0
func rnd(): return randf()
func js_round(x): return floor(x + 0.5)
func js_str(n):
	if n is float and is_finite(n) and n == floor(n) and absf(n) < 1e15:
		return str(int(n))
	return str(n)
func to_fixed(x, digits):
	return ("%." + str(int(digits)) + "f") % float(x)

func set_timeout(fn, ms):
	get_tree().create_timer(maxf(0.0, float(ms)) / 1000.0, true).timeout.connect(fn)

func _ls_load():
	if _ls != null:
		return
	_ls = ConfigFile.new()
	_ls.load(LS_PATH)
func ls_get(key):
	_ls_load()
	if not _ls.has_section_key("ls", key): return null
	var v = _ls.get_value("ls", key)
	return null if v == null else str(v)
func ls_set(key, value):
	_ls_load()
	_ls.set_value("ls", key, str(value))
	_ls.save(LS_PATH)

# navigator.vibrate(ms | [on, off, on, ...])
func buzz(ms):
	if not save.vib:
		return
	if ms is Array:
		var t = 0.0
		for i in ms.size():
			if i % 2 == 0:
				var d = int(ms[i])
				if t <= 0.0:
					Input.vibrate_handheld(d)
				else:
					set_timeout(func(): Input.vibrate_handheld(d), t)
			t += float(ms[i])
	else:
		Input.vibrate_handheld(int(ms))

func beep(freq, dur, type, vol, slideTo = null):
	if sfx != null: sfx.beep(freq, dur, type, vol, slideTo)
func marchPlay():
	if sfx != null: sfx.marchPlay()
func marchStop():
	if sfx != null: sfx.marchStop()
func v8Play():
	if sfx != null: sfx.v8Play()
func v8Stop():
	if sfx != null: sfx.v8Stop()
func syncUI():
	if gui != null: gui.syncUI()
func showOver():
	if gui != null: gui.showOver()
func sheetOpen():
	return gui.sheetOpen() if gui != null else false
func closeSheet():
	if gui != null: gui.closeSheet()

const _INIT_ORDER = ["core", "sprites", "state", "game", "input", "logic", "world", "horizon", "intersection", "bake", "market", "curve", "traffic", "entities", "character", "rider", "hud", "odometer", "w3d"]

func _ready():
	randomize()
	var host = Node.new()
	host.name = "Offscreen"
	add_child(host)
	Ctx2D.host = host
	_canvas_node = Node2D.new()
	_canvas_node.name = "Canvas"
	add_child(_canvas_node)
	main_ctx = Ctx2D.new()
	main_ctx.bind_canvas_item(_canvas_node.get_canvas_item())
	ctx = main_ctx
	canvas = _canvas_node
	resize()
	get_viewport().size_changed.connect(_on_resize)
	sfx = GameAudio.new()
	sfx.name = "Audio"
	sfx.game = self
	gui = GameUI.new()
	gui.name = "UI"
	gui.game = self
	for n in _INIT_ORDER:
		if has_method("_init_" + n):
			call("_init_" + n)
	add_child(sfx)
	add_child(gui)
	reset()
	syncUI()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autotest="):
			var at = load("res://scripts/dev_autotest.gd").new()
			at.game = self
			at.out_dir = a.substr(11)
			add_child(at)

func _on_resize():
	resize()

func _exit_tree():   # PORT: free the cached world meshes
	for r in _wmTrash: RenderingServer.free_rid(r)
	_wmTrash.clear()
	for key in HZ_ROWS: RenderingServer.free_rid(HZ_ROWS[key])
	for key in BLD_MESH: RenderingServer.free_rid(BLD_MESH[key][0])
	HZ_ROWS.clear(); BLD_MESH.clear()
	if DASH_MESH != null: RenderingServer.free_rid(DASH_MESH)
	if GSTRIP_MESH != null: RenderingServer.free_rid(GSTRIP_MESH)
	for key in KERB_MESH: RenderingServer.free_rid(KERB_MESH[key])
	KERB_MESH.clear()
	for key in XS_FRONT_MESH: RenderingServer.free_rid(XS_FRONT_MESH[key])
	XS_FRONT_MESH.clear()
	if JOINT_MESH != null: RenderingServer.free_rid(JOINT_MESH)

func _notification(what):
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		pauseGame()      # document.visibilitychange (hidden)
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_key_escape()    # Android back button = Esc


# ===================== state.js =====================

# ---------- State ----------
var STATE = {"START": 0, "PLAY": 1, "OVER": 2, "PAUSE": 3}
var state = 0
var best = 0

# ---------- Persistent progress (wallet, upgrades, missions, settings) ----------
var STAT_KEYS = ["runs", "totalDist", "bestDist", "totalLikes", "drunksJumped", "bananasHit", "oilsHit", "broccoliEaten", "alcoholHit", "batteries", "helmets", "helmetSaves", "revives"]
var PERM_KEYS = ["batt", "charge", "viral", "cool", "jump", "grip", "sober"]
var CONS_KEYS = ["shields", "coolants", "startViral", "turbo"]
var save = {
	"likes": 0,
	"batt": 0, "charge": 0, "viral": 0, "cool": 0, "jump": 0, "grip": 0, "sober": 0,
	"shields": 0, "coolants": 0, "startViral": 0, "turbo": 0,
	"m": [{"l": 0, "p": 0}, {"l": 0, "p": 0}, {"l": 0, "p": 0}],
	"sound": true, "vib": true, "music": true,
	"skin": 0, "skins": [0],                                             # scooter colour chosen / bought in the garage (w3d section)
	"stats": {}
}
# ---------- Difficulty ----------
# One row per level, shown in the menu in this order. Game code never tests the id, only the flags of the current level (diff()),
# so a new level is just a new row here (plus its flags where they are read):
#   crossing - vehicles crossing at intersections (intersection.js); off = Vitalik's version: no crossing vehicles, the road cars of
#              traffic.js are never held back for them, lamps / trees also stand right before a cross street
var DIFFICULTIES = [
	{"id": "easy", "label": "Lehká", "crossing": false},
	{"id": "hard", "label": "Obtížná", "crossing": true}
]
const DIFF_KEY = "scootergame_difficulty"
var difficulty = "easy"    # default: Lehká

func _num_ok(v): return (v is float or v is int) and is_finite(float(v)) and v >= 0

func _init_state():
	var b = ls_get("scootergame_best")
	best = int(b.to_int()) if b != null else 0
	for k in STAT_KEYS:
		save.stats[k] = 0
	var txt = ls_get("scootergame_save")
	var raw = JSON.parse_string(txt) if txt != null else null
	if raw is Dictionary:
		for k in ["likes"] + PERM_KEYS + CONS_KEYS:
			if _num_ok(raw.get(k)):
				save[k] = int(floor(raw[k]))
		for k in ["sound", "vib", "music"]:
			if raw.get(k) is bool:
				save[k] = raw[k]
		if raw.get("m") is Array:
			var arr = raw.m.slice(0, 3)
			for i in arr.size():
				var q = arr[i]
				if q is Dictionary and (q.get("l") is float or q.get("l") is int) and (q.get("p") is float or q.get("p") is int):
					save.m[i] = {"l": int(q.l), "p": int(q.p)}
		if raw.get("stats") is Dictionary:
			for k in STAT_KEYS:
				if _num_ok(raw.stats.get(k)):
					save.stats[k] = int(floor(raw.stats[k]))
	for k in PERM_KEYS:
		save[k] = mini(5, save[k])
	for k in CONS_KEYS:
		save[k] = mini(3, save[k])
	var d = ls_get(DIFF_KEY)
	for x in DIFFICULTIES:
		if x.id == d:
			difficulty = d

func diff():
	for x in DIFFICULTIES:
		if x.id == difficulty:
			return x
	return DIFFICULTIES[0]
func setDifficulty(id):
	var ok = false
	for x in DIFFICULTIES:
		if x.id == id:
			ok = true
	if not ok:
		return
	difficulty = id
	ls_set(DIFF_KEY, id)
func persist(): ls_set("scootergame_save", JSON.stringify(save))

# Missions: three endless tracks, each level raises the target and the reward.
var MISSIONS = [
	{"base": 300, "text": func(n): return "Ujeď " + str(int(n)) + " m v jedné jízdě"},
	{"base": 20, "text": func(n): return "Nasbírej " + str(int(n)) + " lajků v jedné jízdě"},
	{"base": 8, "text": func(n): return "Seber celkem " + str(int(n)) + " powerbank"}
]
func mTarget(i): return MISSIONS[i].base * (save.m[i].l + 1)
func mReward(i): return 40 * (save.m[i].l + 1)


# ===================== game.js =====================

var player = {"lane": 0, "x": 0.0, "fromX": 0.0, "targetX": 0.0, "moveT": 1.0, "jumpY": 0.0, "vy": 0.0, "onGround": true, "lean": 0.0, "bob": 0.0}
var obstacles = []
var likes = []
var particles = []
var distance = 0.0
var likeCount = 0
var score = 0
var bonusScore = 0
var speed = 0.0
var baseSpeed = 9.0
var maxSpeed = 26.0
var energies = []
var floats = []
var helmetLastCycle = 0      # last block cycle that spawned a road helmet (0 = none yet; cycle 0 never spawns)
var viralLastBlock = -99     # magnet (Virál) spawn cadence
var viralCycle = -1
var viralCycleCount = 0
var spawnTimer = 0.0
var rowCount = 0
var time = 0.0
var overTimer = 0.0
var shake = 0.0
var battery = 100.0
var overReason = ""
# alcohol debuff ("Opilost"): picked up by riding over a bottle
const DEBUFF_T = 10.0         # seconds
const DEBUFF_SLOW = 0.7       # forward speed multiplier while active
const DEBUFF_EASE = 0.45      # s, smooth ease in/out of the slowdown
var drunkT = 0.0              # remaining debuff time (s)
var drunkK = 0.0
# broccoli debuff (farmers' market, market.js): the rider's head grows big; no swapped controls, no slowdown
const BROC_T = 5.0            # seconds
var brocT = 0.0               # remaining time
var brocK = 0.0               # 0..1 eased size
# oil stain: lane changes are slow (the wheels slide)
const OIL_T = 2.5             # seconds
const SLIP_LANE_T = 0.55      # s per lane change while slipping (normally LANE_CHANGE_T = 0.16)
var slipT = 0.0
var slipBanana = false        # the current slip comes from a banana peel (market), not an oil stain
# Virál power-up (like magnet): pulls nearby likes from all lanes toward the rider
const VIRAL_T = 7.5           # seconds
var viralT = 0.0              # remaining time
var viralK = 0.0              # 0..1 eased aura intensity
var invulnT = 0.0             # s of invulnerability after a helmet saved the rider
var countdown = 0.0           # s left of the 3-2-1 countdown after resuming from pause
var overShown = false
var newBest = false
var likesBanked = 0           # likes of this run already added to the wallet (a revived run must not add them twice)
var distBanked = 0
var menuK = 1.0               # 1 = menu camera (world lifted above the buttons), 0 = gameplay

# ---------- Battery tuning ----------
const BATT_DRAIN = 4.3         # % per second, constant regardless of speed -> ~23 s for a full battery
const ENERGY_CHARGE = 25.0     # % restored by one energy pickup
const ENERGY_EVERY = 2         # an energy pickup after every 2nd obstacle row
const BATT_OVERCHARGE = 100.0  # % above which Overcharge activates (+15 % speed, 2x like points)
const BATT_CRIT = 120.0        # % above which critical overheat zone starts (2x drain)
const BATT_MAX = 130.0         # % above which the battery catches fire
const OVERCHARGE_SPEED = 1.15  # +15 % speed while battery > 100 %
var overK = 0.0                # eased Overcharge aura intensity
var overSparkT = 0.0           # spark/smoke emit timer
# Jump-over combo: jumping over low obstacles awards 50 * combo pts (up to x5 within 6 s)
const JUMP_BASE_PTS = 50
const JUMP_COMBO_MAX = 5
const JUMP_COMBO_T = 6.0
var jumpCombo = 0
var jumpComboT = 0.0
const TURBO_DIST = 150.0       # m of invulnerable Overcharge boost from Turbo start
var turboDist = 0.0

# Upgrade-derived values (save.* clamped 0..5 in state.js)
func viralDur(): return VIRAL_T + 1.5 * save.viral
func battMax(): return BATT_MAX + 3.0 * save.cool
func critDrainMult(): return 1.4 - 0.05 * save.cool
func jumpComboDur(): return JUMP_COMBO_T + 0.8 * save.jump
func jumpBasePts(): return JUMP_BASE_PTS + 10 * save.jump
func oilDur(): return OIL_T * (1.0 - 0.12 * save.grip)
func slipLaneT(): return SLIP_LANE_T - 0.054 * save.grip
func drunkDur(): return DEBUFF_T - 1.2 * save.sober

const DRAW_DIST = 70.0
const GRAV = 30.0          # air time ~0.57 s, peak ~1.2 – clears low barriers (h 0.55)
const JUMP_V = 8.5

func reset():
	player.lane = 0; player.x = 0.0; player.targetX = 0.0; player.moveT = 1.0
	player.jumpY = 0.0; player.vy = 0.0; player.onGround = true; player.lean = 0.0
	obstacles = []; likes = []; particles = []; energies = []; floats = []
	trafficReset(); xsAmbReset()
	distCoinsBanked = 0
	distance = 0.0; likeCount = 0; score = 0; bonusScore = 0; overK = 0.0; overSparkT = 0.0; jumpCombo = 0; jumpComboT = 0.0; turboDist = 0.0
	speed = baseSpeed; spawnTimer = 0.8; rowCount = 0
	overTimer = 0.0; shake = 0.0
	battery = 100.0; overReason = ""
	drunkT = 0.0; drunkK = 0.0; slipT = 0.0; slipBanana = false; brocT = 0.0; brocK = 0.0; viralT = 0.0; viralK = 0.0
	invulnT = 0.0; countdown = 0.0; likesBanked = 0; distBanked = 0; helmetLastCycle = 0
	viralLastBlock = -99; viralCycle = -1; viralCycleCount = 0
	resetRiderAnim()

func bankRunStats():
	var d = int(floor(distance))
	if d > distBanked:
		save.stats.totalDist += d - distBanked
		distBanked = d
	if d > save.stats.bestDist:
		save.stats.bestDist = d
func startGame():
	reset()
	save.stats.runs += 1
	if save.startViral > 0:
		save.startViral -= 1
		viralT = viralDur(); viralK = 1.0
		floats.append({"x": player.x, "y": 1.6, "z": 0.0, "life": 1.0, "text": "Startovní VIRÁL!", "col": "#ff7ac8"})
	if save.turbo > 0:
		save.turbo -= 1
		turboDist = TURBO_DIST
		battery = 115.0; overK = 1.0
		floats.append({"x": player.x, "y": 1.6, "z": 0.0, "life": 1.35 if viralT > 0 else 1.15, "text": "TURBO START!", "col": "#38f6ff"})
	persist()
	prevPassable = null; prevRowDist = 0; state = STATE.PLAY; touch = null; syncUI()
func goMenu():
	reset(); state = STATE.START; syncUI()
func pauseGame():
	if state != STATE.PLAY: return
	state = STATE.PAUSE; touch = null; syncUI()
func resumeGame():
	if state != STATE.PAUSE: return
	state = STATE.PLAY; countdown = 1.5; syncUI()
# "Jet dál (reklama)" on the game over card: the rider gets up and the run goes on from the same spot (distance, likes, speed, world stay),
# with the 3-2-1 countdown of a resume from pause and the helmet's grace period (invulnT does not tick during the countdown, see update()).
func reviveGame():
	if state != STATE.OVER: return
	var i = obstacles.size() - 1
	while i >= 0:                                                       # the obstacle the rider crashed into: knocked away like after a helmet save
		var o = obstacles[i]
		if not (absf(o.z) > 2.5 or absf(o.x - player.x) > 1.6):
			if o.type == "woman" or o.type == "womanDog": obstacles.remove_at(i)   # the grace period never protects against a girl
			else: o.got = true
		i -= 1
	if battery < 50: battery = 100.0 if battery <= 0 else 50.0          # empty battery: recharge, so the rider does not die again right away
	if battery > BATT_OVERCHARGE: battery = 80.0                         # after battery fire: cool back into the safe normal zone
	player.jumpY = 0.0; player.vy = 0.0; player.onGround = true
	resetRiderAnim()                                                    # upright on the scooter again
	shake = 0.0; overTimer = 0.0; overReason = ""; overShown = false; newBest = false; touch = null
	save.stats.revives += 1; persist()
	viralT = 0.0; viralK = 0.0
	for c in likes:
		c.fly = false; c.trN = 0
	jumpCombo = 0; jumpComboT = 0.0; turboDist = 0.0
	invulnT = 1.5                                                       # same as after a helmet save (logic.js)
	state = STATE.PLAY; countdown = 1.5                                 # same as resumeGame()
	syncUI()
func gameOver(reason = null):
	state = STATE.OVER; overTimer = 0.0; overReason = reason if reason else "Náraz!"
	jumpCombo = 0; jumpComboT = 0.0; turboDist = 0.0
	shake = 0.0 if overReason == "Došla baterie!" else 0.5
	newBest = score > best and score > 0; overShown = false; touch = null
	save.likes += likeCount - likesBanked; likesBanked = likeCount
	bankDistCoins()   # coins for the distance (w3d section)
	bankRunStats()
	save.m[0].p = maxi(int(save.m[0].p), int(floor(distance)))
	save.m[1].p = maxi(int(save.m[1].p), int(likeCount))
	persist()
	riderCrashed(shake > 0)
	sfx_crash(); buzz([60, 40, 120] if shake > 0 else 80)
	syncUI()
	if score > best:
		best = score
		ls_set("scootergame_best", str(int(best)))
	for i in 24:
		particles.append({"x": player.x, "y": 0.6 + randf(), "z": 0.0, "vx": (randf() - 0.5) * 6, "vy": 3 + randf() * 5, "vz": (randf() - 0.5) * 4, "life": 0.8 + randf() * 0.5, "col": ["#ffcc33", "#ff6644", "#ffffff"][i % 3], "screen": true})
func sfx_crash():
	if sfx != null: sfx.crash()


# ===================== input.js =====================

# ---------- Input ----------
func moveLane(d):
	if state != STATE.PLAY: return
	if drunkT > 0: d = -d # debuff: controls swapped
	var nl = clampi(int(player.lane + d), -2, 2)
	if nl != player.lane:
		player.lane = nl; player.fromX = player.x; player.targetX = laneX(nl); player.moveT = 0.0
		player.lean = d
		riderSwerved()
func jump():
	if state != STATE.PLAY: return
	if countdown > 0: return
	if player.onGround:
		player.vy = JUMP_V; player.onGround = false
		if sfx != null: sfx.jump()
		riderJumped()
# fast landing: swipe down / arrow down while in the air
func drop():
	if state != STATE.PLAY or player.onGround: return
	player.vy = minf(player.vy, -18.0)
func action():
	if sheetOpen(): return
	if state == STATE.START: startGame()
	elif state == STATE.OVER:
		if overTimer > 0.6: startGame()
	elif state == STATE.PAUSE: resumeGame()
	else: jump()

func _key_escape():
	if sheetOpen(): closeSheet()
	elif state == STATE.PLAY: pauseGame()
	elif state == STATE.PAUSE: resumeGame()

# ---------- Touch / pointer controls ----------
# Swipe left/right = change lane, swipe up = jump, swipe down = fast landing.
# One finger can chain swipes without lifting (a repeat in the same direction needs a longer move,
# so one long swipe does not skip several lanes). A short tap also works:
# left / right third of the screen = change lane, middle = jump.
var touch = null
func swipeTh(): return maxf(18.0, minf(W, H) * 0.045)

# PORT: keyboard + touch arrive here (UI Controls consume the touches on their buttons first)
func _unhandled_input(e):
	if e is InputEventKey:
		if not e.pressed: return
		var k = e.keycode
		if e.echo and (k == KEY_SPACE or k == KEY_ENTER or k == KEY_KP_ENTER): return
		if k == KEY_ESCAPE or k == KEY_P:
			_key_escape()
		elif k == KEY_DOWN or k == KEY_S: drop()
		elif k == KEY_LEFT or k == KEY_A: moveLane(-1)
		elif k == KEY_RIGHT or k == KEY_D: moveLane(1)
		elif k == KEY_UP or k == KEY_W:
			if state == STATE.PLAY: jump()
			else: action()
		elif k == KEY_SPACE: action()
		elif k == KEY_ENTER or k == KEY_KP_ENTER:
			if state != STATE.PLAY: action()
		else:
			return
		get_viewport().set_input_as_handled()
	elif e is InputEventScreenTouch:
		if e.pressed:
			if state != STATE.PLAY or touch != null: return
			touch = {"id": e.index, "x": e.position.x, "y": e.position.y, "t": now_ms(), "swiped": false, "dir": ""}
		else:
			if touch == null or e.index != touch.id: return
			if not touch.swiped and state == STATE.PLAY and now_ms() - touch.t < 300:
				if e.position.x < W * 0.36: moveLane(-1)
				elif e.position.x > W * 0.64: moveLane(1)
				else: jump()
			touch = null
	elif e is InputEventScreenDrag:
		if touch == null or e.index != touch.id or state != STATE.PLAY: return
		var dx = e.position.x - touch.x
		var dy = e.position.y - touch.y
		var dir = ("r" if dx > 0 else "l") if absf(dx) > absf(dy) else ("u" if dy < 0 else "d")
		var th = swipeTh() * (4 if dir == touch.dir else 1)
		if maxf(absf(dx), absf(dy)) < th: return
		if dir == "l": moveLane(-1)
		elif dir == "r": moveLane(1)
		elif dir == "u": jump()
		else: drop()
		touch.swiped = true; touch.dir = dir; touch.x = e.position.x; touch.y = e.position.y


# ===================== bake.js =====================

# ---------- Offscreen sprite cache: bake a drawing once, then one drawImage per frame ----------
# bakeCanvas() runs a normal drawing function with the global ctx redirected to a new canvas, so the baked picture is made by exactly the
# same code as the live drawing. Sprites are cached by key (type / direction / scale bucket / animation frame); the whole cache is dropped
# when the screen size or DPR changes and the oldest sprites are dropped when it exceeds BAKE_MAX_BYTES.
const BAKE_MAX_BYTES = 48 * 1024 * 1024   # drunk frames (~14 MB, pre-baked) + road car sprites without evicting each other
var bakeCache = {}
var bakeBytes = 0
var bakeEnv = ""

# Pre-warm: everything that would otherwise be baked the first time it appears mid-game (a 5-25 ms hitch on a phone) is baked here
# in small slices while the menu is shown (and during the countdown): the crossing ambulance / SUV sprites with their shadows and light
# cones, all drunk frames, and the glyph of the car warning "!". The queue is rebuilt when the screen size / DPR changes (bakeGet drops the
# cache then). Every job is idempotent: a sprite that is already cached costs nothing.
var bakeWarmEnv = ""
var bakeWarmJobs = []
var _glyphSurf = null
func bakeWarmList():
	var J = []
	# intersection vehicle shadows + SUV headlight beams first: baked right away in the menu, long before the first intersection
	for t in ["suv", "ambulance"]:
		for d in [1, -1]:
			J.append(func(): xsVehShadowSprite(t, d))
	J.append(func(): xsSuvBeamSprite(1))
	J.append(func(): xsSuvBeamSprite(-1))
	J.append(func(): xsSuvSprite(1e9))
	J.append(func(): xsAmbSprite(1e9))
	J.append(func(): cvSprites())                                        # blind-bend warning sign + chevron boards (curve.js)
	for j in mkJobs(): J.append(j)                                       # farmers' market sprites (market.js): goods, figures, gate, bunting
	J.append(odoSprites); J.append(softShadowSprite); J.append(helmetSprite)
	J.append(likeGlowSprite); J.append(energyGlowSprite); J.append(magnetSprite); J.append(viralAuraSprite); J.append(overAuraSprite); J.append(critAuraSprite) # glows + Virál/Overcharge auras (entities.js)
	# rasterize the glyphs of in-game texts once: the first strokeText / fillText of a font size costs up to ~10 ms on a phone
	J.append(_glyphJob([["!", 40 * ui()], ["Opilost! Olej! Klouže to! Helma tě zachránila! Patrona schladila baterii! Startovní VIRÁL! TURBO START! Brokolice! Banánová slupka klouže! VIRÁL! OVERCHARGE! PŘEBITÍ! Baterie vzplanula! Skoky ×() · Helma Patrona +0123456789 % m", 26 * ui()]]))
	var s = 9
	while s <= 40:   # the dog's bark, whole px sizes
		J.append(_glyphJob([["Haf!", s], ["Haf!", s + 1], ["Haf!", s + 2], ["Haf!", s + 3]]))
		s += 4
	for B in DRUNK_B:
		for flip in [false, true]:
			for parts in [1, 2]:
				for k in range(DRUNK_FRAMES[parts]):
					J.append(func(): drunkBake(parts, flip, B, k))
	return J
func _glyphJob(list):
	return func():
		if _glyphSurf == null: _glyphSurf = make_canvas(8, 8)
		var m = ctx
		ctx = _glyphSurf.getContext("2d")
		ctx.setTransform(DPR, 0, 0, DPR, 0, 0)
		for g in list: text(g[0], 2, 2, g[1], "#fff")
		ctx.clearRect(0, 0, 8, 8)
		ctx = m
func bakeWarm(budgetMs):
	var env = str(W) + "x" + str(H) + "@" + str(DPR)
	if env != bakeWarmEnv:
		bakeWarmEnv = env; bakeWarmJobs = bakeWarmList(); bakeGet("")
	var t0 = now_ms()
	while bakeWarmJobs.size() > 0 and now_ms() - t0 < budgetMs:
		bakeWarmJobs.pop_front().call()

func bakeGet(key):
	var env = str(W) + "x" + str(H) + "@" + str(DPR)
	if env != bakeEnv:
		bakeCache.clear(); bakeBytes = 0; bakeEnv = env
	return bakeCache.get(key)
# cssW x cssH: size of the sprite in drawing units; pxScale device pixels per unit; (ox, oy): drawing coordinate of the sprite's top-left corner
func bakeCanvas(key, cssW, cssH, pxScale, ox, oy, fn):
	var wPx = int(ceil(cssW * pxScale))
	var hPx = int(ceil(cssH * pxScale))
	if wPx < 1 or hPx < 1 or wPx * hPx > 1400000: return null       # too big (very close): the caller draws it live instead
	var cv = make_canvas(wPx, hPx)
	var c = cv.getContext("2d")
	c.setTransform(pxScale, 0, 0, pxScale, -ox * pxScale, -oy * pxScale)
	var main = ctx
	ctx = c
	fn.call()
	ctx = main
	var spr = {"cv": cv, "w": cssW, "h": cssH, "ox": ox, "oy": oy}
	bakeBytes += wPx * hPx * 4
	bakeCache[key] = spr
	for k in bakeCache.keys():                                           # oldest first
		if bakeBytes <= BAKE_MAX_BYTES: break
		var old = bakeCache[k]
		if is_same(old, spr): break
		bakeBytes -= old.cv.width * old.cv.height * 4
		bakeCache.erase(k)
	return spr


# ===================== main.js =====================

# ---------- Loop ----------
func _process(delta):
	var dt = minf(delta, 0.05)
	if dt < 0: dt = 0.0
	# substeps for stable collisions at high speed
	var steps = 2
	for i in steps: update(dt / steps)
	menuK += ((1.0 if state == STATE.START else 0.0) - menuK) * minf(1.0, dt * 7.0)
	ctx = main_ctx
	main_ctx.begin_frame()
	for r in _wmTrash: RenderingServer.free_rid(r)
	_wmTrash.clear()
	w3dt = dt
	render()   # 3D scene + 2D HUD overlay (w3d section); the 2D street renderer and its sprite baking (bakeWarm) are no longer used
	ctx = main_ctx
	Ctx2D.flush_all()  # PORT: send the batched solid fills of this frame to the RenderingServer


# debug/testing hooks (window.__game of main.js; used by scripts/dev_autotest.gd)
func dev_jumpCurve(i = 0, u = null):    # i-th scheduled curve, u = progress along it (0..84)
	CV.force = null; distance = CV_BLK * cvBlock(i) + CV_U0 + (46 if u == null else u)
func dev_jumpBlind(side, u = null):     # blind bend (left: side < 0, right: side > 0), u = distance from the start of the bend
	CV.force = null
	var b = cvBlock(7 if side > 0 else 6)
	distance = CV_BLK * b + cvOfBlock(b).u0 + (-10 if u == null else u)
func dev_jumpMarket(back = null):
	mkNeed(); distance = 6 * (XS_BLOCK_ROWS * 5 + ENV_ROW0) - (55 if back == null else back)
func dev_setEnv(e = null): envForce = e if e else null
func dev_setCurve(k = null): CV.force = k


# ===================== sprites.js =====================

var SPRITES = {}
var SPRITE_SRC = {
	"woman1Body": 'assets/woman1Body.png',
	"woman1Arm": 'assets/woman1Arm.png',
	"woman2Body": 'assets/woman2Body.png',
	"woman2Arm": 'assets/woman2Arm.png',
	"woman3Body": 'assets/woman3Body.png',
	"woman3Arm": 'assets/woman3Arm.png',
	"bottleWine": 'assets/bottleWine.png',
	"bottleBeer": 'assets/bottleBeer.png',
	"bottleWhiskey": 'assets/bottleWhiskey.png',
	"bottleVodka": 'assets/bottleVodka.png',
	"bin": 'assets/bin.png',
	"energy": 'assets/energy.png',
	# redesigned vehicles: one right-facing side sprite each (the game mirrors it for the other direction) + lane rear / front views
	"vehSuvSide": 'assets/vehicles/suv-side.png',
	"vehAmbSide": 'assets/vehicles/ambulance-side.png',
	"vehSuvRear": 'assets/vehicles/suv-lane-rear.png',
	"vehSuvFront": 'assets/vehicles/suv-lane-front.png',
	"vehAmbRear": 'assets/vehicles/ambulance-lane-rear.png',
	"vehAmbFront": 'assets/vehicles/ambulance-lane-front.png',
}
func spriteReady(im):
	return im != null
var spritesReady = 0

func _init_sprites():
	# PORT: images load synchronously with load_img (no onload / onerror retries needed)
	for k in SPRITE_SRC:
		var url = SPRITE_SRC[k]
		var im = load_img(url)
		if im != null:
			spritesReady += 1
		SPRITES[k] = im


# ---------- v6: sprite objects ----------
func drawSpriteAt(img, x, z, worldH, anchorY = 0, shadowRx = null):
	if not spriteReady(img):
		return
	var u = scaleX * persp(z)
	var h = worldH * u
	var w = h * float(img_w(img)) / float(img_h(img))
	var cx = sx(x, z)
	var gy = projY(z, anchorY if anchorY else 0)
	ctx.drawImage(img, cx - w / 2.0, gy - h, w, h)

var softShadowCv = null
func softShadowSprite():
	if softShadowCv:
		return softShadowCv
	var cv = make_canvas(128, 64)
	var c = cv.getContext('2d')
	c.save(); c.translate(64, 32); c.scale(1, 0.5)
	var g = c.createRadialGradient(0, 0, 0, 0, 0, 62)
	g.addColorStop(0, 'rgba(0,0,0,1)')
	g.addColorStop(0.6, 'rgba(0,0,0,0.55)')
	g.addColorStop(1, 'rgba(0,0,0,0)')
	c.fillStyle = g; c.beginPath(); c.arc(0, 0, 62, 0, PI * 2); c.fill()
	c.restore()
	softShadowCv = cv
	return softShadowCv

func softShadow(x, z, rx, ry, alpha):
	var cx = sx(x, z)
	var cy = projY(z, 0.005)
	var w = rx * scaleX * persp(z)
	var h = ry * f * persp(z)
	if w <= 0 or h <= 0:
		return
	var prev = ctx.globalAlpha
	ctx.globalAlpha = prev * alpha
	ctx.drawImage(softShadowSprite(), cx - w, cy - h, w * 2, h * 2)
	ctx.globalAlpha = prev

var BOTTLE_SPRITES = ['bottleWine', 'bottleBeer', 'bottleWhiskey', 'bottleVodka']
var BOTTLE_ASPECT_H = [1.55, 1.5, 1.5, 1.5]

# Animated women: body layer + forearm/hand layer rotated around the elbow, plus hip sway (row shift).
var WOMAN_RIG = {
	1: {"w": 237, "h": 440, "padT": 30, "ex": 182.83, "ey": 159.45},
	2: {"w": 248, "h": 440, "padT": 30, "ex": 194.84, "ey": 155.24},
	3: {"w": 237, "h": 440, "padT": 30, "ex": 186.16, "ey": 162.54}
}
var WOMAN_FALLBACK_COL = {1: '#6e2c8a', 2: '#3f6a9c', 3: '#d86622'}
const WOMAN_STRIPS = 28
var womanOff = {}
var _swayPts = [[0, 0.15], [60, 0.2], [110, 0.35], [200, 1.0], [300, 0.55], [345, 0.12], [400, 0.0]]
func swayProfile(y): # y in figure coords (0 = top of head, 400 = feet)
	var pts = _swayPts   # PORT: the JS builds this array per call; hoisted to a member (same values)
	if y <= 0:
		return pts[0][1]
	for k in range(1, pts.size()):
		if y <= pts[k][0]:
			var a = pts[k - 1]
			var b = pts[k]
			return a[1] + (b[1] - a[1]) * (float(y) - a[0]) / float(b[0] - a[0])
	return 0

func pickWomanSpr(spr):
	var b0 = SPRITES.get('woman' + str(int(spr)) + 'Body')
	var a0 = SPRITES.get('woman' + str(int(spr)) + 'Arm')
	if spriteReady(b0) and spriteReady(a0):
		return spr
	if spriteReady(b0):
		return spr
	for k in range(1, 4):
		if spriteReady(SPRITES['woman' + str(k) + 'Body']) and spriteReady(SPRITES['woman' + str(k) + 'Arm']):
			return k
	for k in range(1, 4):
		if spriteReady(SPRITES['woman' + str(k) + 'Body']):
			return k
	return 0

func drawWomanFallback(cx, gy, h, spr): # cheap placeholder only if no woman PNG has loaded yet
	ctx.save()
	ctx.fillStyle = WOMAN_FALLBACK_COL.get(int(spr), '#c84b6e')
	ctx.beginPath(); ctx.moveTo(cx - 0.14 * h, gy - 0.22 * h); ctx.lineTo(cx + 0.14 * h, gy - 0.22 * h)
	ctx.lineTo(cx + 0.09 * h, gy - 0.75 * h); ctx.lineTo(cx - 0.09 * h, gy - 0.75 * h); ctx.closePath(); ctx.fill()
	ctx.fillStyle = '#f0c09a'
	ctx.fillRect(cx - 0.07 * h, gy - 0.22 * h, 0.045 * h, 0.22 * h)
	ctx.fillRect(cx + 0.025 * h, gy - 0.22 * h, 0.045 * h, 0.22 * h)
	ctx.beginPath(); ctx.arc(cx, gy - 0.85 * h, 0.085 * h, 0, PI * 2); ctx.fill()
	ctx.restore()

func drawWomanSprite(o):
	shadow(o.x, o.z, 0.32, 0.28)
	if o.get("spr") == null or not WOMAN_RIG.has(int(o.spr)):
		o.spr = 1 + int(floor(randf() * 3))
	if o.get("phWave") == null:
		o.phWave = randf() * PI * 2; o.phSway = randf() * PI * 2
	var u = scaleX * persp(o.z)
	var h = 1.75 * u             # woman figure height in px (figure is 400 px tall inside the padded layers)
	var cx = sx(o.x, o.z)
	var gy = projY(o.z, 0)
	var spr = int(pickWomanSpr(o.spr))
	if not spr:
		drawWomanFallback(cx, gy, h, o.spr)
		return
	var body = SPRITES['woman' + str(spr) + 'Body']
	var arm = SPRITES['woman' + str(spr) + 'Arm']
	var rig = WOMAN_RIG[spr]
	var sc = h / 400.0             # px per layer pixel
	var dx0 = cx - rig.w * sc / 2.0
	var dy0 = gy - h + 0.02 * u - rig.padT * sc
	var t = time
	# compose body + waving forearm at layer resolution
	# PORT: in the browser drawImage copies the offscreen canvas immediately; in Godot the screen draws the canvas'
	# final state of the frame, so one shared canvas per sprite would make every woman of that sprite wave in sync.
	# Each woman object gets its own layer canvas (o._wOff) instead of womanOff[spr].
	var off = o.get("_wOff")
	if off == null or off.width != rig.w or off.height != rig.h:
		off = make_canvas(rig.w, rig.h); o._wOff = off
	var oc = off.getContext('2d')
	if oc == null:
		ctx.drawImage(body, dx0, dy0, rig.w * sc, rig.h * sc)
		return
	oc.setTransform(1, 0, 0, 1, 0, 0)
	oc.clearRect(0, 0, rig.w, rig.h)
	oc.drawImage(body, 0, 0)
	if spriteReady(arm):
		var ang = 13 * sin(2 * PI * 1.7 * t + o.phWave) * PI / 180.0
		oc.save(); oc.translate(rig.ex, rig.ey); oc.rotate(ang); oc.translate(-rig.ex, -rig.ey)
		oc.drawImage(arm, 0, 0); oc.restore()
	# destination of the layer canvas: figure top at gy - h + 0.02u, figure centred on cx
	var swayAmp = 3.2 * sin(2 * PI * 1.0 * t + o.phSway)
	for k in WOMAN_STRIPS:
		var y0 = float(js_round(float(k) * rig.h / float(WOMAN_STRIPS)))
		var y1 = float(js_round(float(k + 1) * rig.h / float(WOMAN_STRIPS)))
		var sh = y1 - y0
		var dx = swayAmp * swayProfile(y0 + sh / 2.0 - rig.padT)
		ctx.drawImage(off, 0, y0, rig.w, sh, dx0 + dx * sc, dy0 + y0 * sc, rig.w * sc, sh * sc + 0.5)


# ===================== logic.js =====================

# ---------- Spawning ----------
# low: can be jumped over (h = height to clear); pass: never blocks (a pick-up or a slippery patch)
var TYPES = {
	"drunk":    { "low": true, "h": 0.45, "w": 1.05, "d": 0.6 },   # drunk lying across the lane with his PET bottle: jump over him
	"pothole":  { "low": true, "h": 0.1, "w": 0.95, "d": 0.9 },    # hole in the asphalt: jump over it
	"oil":      { "low": true, "pass": true, "h": 0.15, "w": 1.0, "d": 1.4 }, # oil stain: you can ride through, but the wheels slide
	"woman":    { "low": false, "h": 1.7, "w": 0.62, "d": 0.4 },
	"womanDog": { "low": false, "h": 1.7, "w": 1.05, "d": 0.5 },   # woman walking a dog: blocks the whole lane
	"bottle":   { "low": false, "pass": true, "h": 1.45, "w": 0.56, "d": 0.45 },
	"bin":      { "low": false, "h": 1.25, "w": 0.7, "d": 0.6 },
	"lamp":     { "low": false, "h": 3.4, "w": 0.26, "d": 0.26 },  # sidewalk furniture (see sidewalkItems in world.js), never in a row
	"tree":     { "low": false, "h": 3.0, "w": 0.44, "d": 0.44 },
	"ambulance": { "low": false, "h": 1.3, "w": 1.0, "d": 2.5 },   # oncoming cars (traffic.js), never in a row
	"suv":       { "low": false, "h": 1.5, "w": 1.1, "d": 2.55 },
	"pumpkin":   { "low": false, "h": 1.15, "w": 1.1, "d": 1.1 },  # farmers' market: rolling pumpkin instead of a car (traffic.js / market.js)
	"xamb":      { "low": false, "h": 1.75, "w": 4.2, "d": 1.7 },  # vehicles crossing at an intersection (intersection.js): w = length along x
	"xsuv":      { "low": false, "h": 2.0, "w": 3.8, "d": 1.8 }
}
# Game-over text per obstacle type
var CRASH_MSG = {
	"woman": "Konec volným jízdám!", "womanDog": "On nic nedělá!", "bin": "Vyneste odpadky!",
	"drunk": "Zátaras se sám nepřeskočí!", "pothole": "Vítej na českých silnicích!",
	"lamp": "Lampa se neuhne!", "tree": "Strom se neuhne!",
	"ambulance": "Nemáš reflexy závodníka!", "xamb": "Nemáš reflexy závodníka!",
	"suv": "Potkal jsi hranatou legendu!", "xsuv": "Potkal jsi hranatou legendu!",
	"pumpkin": "Převálcovala tě dýně!"
}
func crashReason(o):
	if CRASH_MSG.get(o.type): return CRASH_MSG[o.type]
	return "Hop!" if (TYPES.has(o.type) and TYPES[o.type].low) else "Náraz!"
func blocksLane(c): return not TYPES[c.type].low and not TYPES[c.type].get("pass", false)
# Reachability is only guaranteed on the three road lanes (the sidewalks are a bonus: lamps and trees stand there).
# Track which road lanes were passable (empty, jumpable or slippery) in the previous row and make sure the next row has
# a passable lane reachable from one of them. A lane change takes 0.16 s; rows are at least 13 units apart.
var prevPassable = null
var prevRowDist = 0.0
const LANE_CHANGE_T = 0.16
func pickW(table):
	var total = 0.0
	for t in table: total += t[1]
	var r = randf() * total
	for t in table:
		r -= t[1]
		if r <= 0: return t[0]
	return table[0][0]
var ROAD_MIX = [["drunk", 22], ["pothole", 18], ["oil", 14], ["womanDog", 16], ["woman", 9], ["bin", 7], ["bottle", 14]]
var MID_MIX = [] # women only walk at the edge of the road (filled in _init_logic)
var SIDE_MIX = [["woman", 45], ["bin", 40], ["bottle", 15]]

func _init_logic():
	MID_MIX = ROAD_MIX.filter(func(t): return t[0] != "woman" and t[0] != "womanDog")

# min distance of lane l to any lane of pp (Math.min(...pp.map(q => Math.abs(l - q))))
func _minLaneDist(l, pp):
	var m = INF
	for q in pp: m = minf(m, absf(l - q))
	return m

func spawnRow():
	var z = DRAW_DIST
	if xsRowBlocked(distance + z): return # no rows around an intersection
	var diff = minf(1.0, distance / 1500.0)
	var chosen = []
	# road: one or two of the three lanes get something
	var nb = 2 if randf() < 0.45 + 0.35 * diff else 1
	var shuffled = ROAD_LANES.duplicate()
	shuffled.shuffle() # PORT: JS sort(() => Math.random() - 0.5); Godot's sort_custom rejects inconsistent comparators -> shuffle()
	var keeps = carKeep()                        # lanes reserved for cars (traffic.js): nothing goes there
	var open = shuffled.filter(func(l): return not keeps.has(l))
	nb = mini(nb, open.size() - 1)             # always leave one open lane passable
	for i in range(nb): chosen.append({ "lane": open[i], "type": pickW(MID_MIX if open[i] == 0 else ROAD_MIX) })
	# sidewalks: pedestrians and bins belong here, but never right at a lamp or a tree
	for l in [-2, 2]:
		if randf() > 0.3 + 0.25 * diff: continue
		if swBlocked(signi(l), z, 2.2): continue
		chosen.append({ "lane": l, "type": pickW(SIDE_MIX) })

	# Reachability: how many lane changes fit between the previous row and this one
	var maxShift = 2
	if prevPassable != null:
		var gapZ = DRAW_DIST + (distance - prevRowDist)
		var tAvail = maxf(0.0, gapZ - 1.0) / maxf(1.0, speed)
		maxShift = maxf(1.0, minf(2.0, floor((tAvail - 0.05) / LANE_CHANGE_T)))
	var passable = func(): return ROAD_LANES.filter(func(l): return not keeps.has(l) and not chosen.any(func(c): return c.lane == l and blocksLane(c)))
	var reachable = func(pp): return passable.call().any(func(l): return pp.any(func(q): return absf(l - q) <= maxShift))
	if prevPassable != null:
		var guard = 0
		while true:
			if reachable.call(prevPassable): break
			var g_ok = guard < 10
			guard += 1
			if not g_ok: break
			var tall = chosen.filter(func(c): return blocksLane(c) and not isSidewalk(c.lane))
			if not tall.size(): break
			# stable sort by the distance to the nearest previously passable lane (index as tiebreak)
			var keyed = []
			for i in range(tall.size()): keyed.append([_minLaneDist(tall[i].lane, prevPassable), i, tall[i]])
			keyed.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
			chosen.remove_at(chosen.find(keyed[0][2]))
	# Safety: never block all road lanes
	while not passable.call().size():
		if chosen.is_empty(): break # PORT: JS would loop forever here (splice on an empty array); cannot happen in practice
		var idx = -1
		for i in range(chosen.size()):
			if blocksLane(chosen[i]) and not isSidewalk(chosen[i].lane):
				idx = i
				break
		chosen.remove_at(idx if idx >= 0 else chosen.size() - 1) # JS splice(-1, 1) removes the last element
	prevPassable = passable.call()
	prevRowDist = distance
	for c in chosen: obstacles.append({ "lane": c.lane, "x": laneX(c.lane), "z": z, "type": c.type, "hit": false,
			"variant": int(randf() * BOTTLE_SPRITES.size()), "seed": randf() * 1000, "flip": randf() < 0.5,
			"dog": int(randf() * 3), "banana": c.type == "oil" and envAtZ(distance + z) == "market", "broc": c.type == "bottle" and envAtZ(distance + z) == "market",   # ... and the bottle a broccoli   # in the market the oil stain is a banana peel
			"phWave": randf() * PI * 2, "phSway": randf() * PI * 2 })

	# likes: prefer a free road lane; now and then a line on a sidewalk (only where no lamp or tree stands)
	if randf() < 0.75:
		var n = 3 + int(randf() * 3)
		var startZ = z - 4 - n * 1.6
		var midZ = startZ - (n - 1) * 0.8
		var sideOk = [-2, 2].filter(func(l): return not chosen.any(func(c): return c.lane == l) and not swBlocked(signi(l), midZ, (n - 1) * 0.8 + 1.2))
		var free_ = ROAD_LANES.filter(func(l): return not keeps.has(l) and not chosen.any(func(c): return c.lane == l))
		var l = null
		if sideOk.size() and randf() < 0.25: l = sideOk[int(randf() * sideOk.size())]
		elif free_.size(): l = free_[int(randf() * free_.size())]
		else:
			var nk = ROAD_LANES.filter(func(q): return not keeps.has(q))
			l = nk[int(randf() * nk.size())]   # never into a lane reserved for a car
		for i in range(n): likes.append({ "lane": l, "x": laneX(l), "z": startZ - i * 1.6, "got": false, "t": randf() * 6 })

	# energy: every ENERGY_EVERY-th row, in a road lane that is free in this row (and in the previous one)
	rowCount += 1
	if rowCount % ENERGY_EVERY == 0:
		var free_ = ROAD_LANES.filter(func(l): return not keeps.has(l) and not chosen.any(func(c): return c.lane == l) and not obstacles.any(func(o): return o.lane == l and o.z < z - 0.5 and o.z > z - 13))
		var pool = free_ if free_.size() else ROAD_LANES.filter(func(l): return not keeps.has(l) and not chosen.any(func(c): return c.lane == l and blocksLane(c)))
		# never delete pick-ups that are already on the street: prefer a lane (and then a distance) where no pick-up sits at the power bank
		var ez0 = z - 7.5
		var likeAt = func(ll, e): return likes.any(func(c): return c.lane == ll and absf(c.z - e) < 1.2 and not c.got)
		var l = pool[int(randf() * pool.size())]
		var ez = ez0
		var clean = pool.filter(func(q): return not likeAt.call(q, ez0))
		if clean.size(): l = clean[int(randf() * clean.size())]
		else:
			for d in [1.4, -1.4, 2.8, -2.8, 4.2, -4.2]:
				if not likeAt.call(l, ez0 + d):
					ez = ez0 + d
					break
		energies.append({ "lane": l, "x": laneX(l), "z": ez, "got": false, "t": randf() * 6 })
	else:
		# rare road helmet: never in the first cycle (blocks 0..11), at most 1 per cycle from cycle 1 on (~60 % chance per cycle)
		var blockLen = XS_BLOCK_ROWS * 6
		var curBlock = floori((distance + z) / float(blockLen))
		var curCycle = floori(curBlock / float(ENV_CYCLE_LEN))
		var spawnedSpecial = false
		if curCycle >= 1 and curCycle > helmetLastCycle and randf() < 0.025:
			var free_ = ROAD_LANES.filter(func(l): return not keeps.has(l) and not chosen.any(func(c): return c.lane == l) and not obstacles.any(func(o): return o.lane == l and o.z < z - 0.5 and o.z > z - 13))
			var pool = free_ if free_.size() else ROAD_LANES.filter(func(l): return not keeps.has(l) and not chosen.any(func(c): return c.lane == l and blocksLane(c)))
			if pool.size():
				var l = pool[int(randf() * pool.size())]
				energies.append({ "lane": l, "x": laneX(l), "z": z - 7.5, "got": false, "t": randf() * 6, "helmet": true })
				helmetLastCycle = curCycle
				spawnedSpecial = true
		# Virál (like magnet): rarer than energy, more frequent than helmet — from block 3 onward, at most 3 per 12-block cycle, min 3 blocks apart
		if not spawnedSpecial:
			if curCycle != viralCycle:
				viralCycle = curCycle
				viralCycleCount = 0
			if curBlock >= 3 and viralCycleCount < 3 and curBlock - viralLastBlock >= 3 and randf() < 0.08:
				var free_ = ROAD_LANES.filter(func(l): return not keeps.has(l) and not chosen.any(func(c): return c.lane == l) and not obstacles.any(func(o): return o.lane == l and o.z < z - 0.5 and o.z > z - 13))
				var pool = free_ if free_.size() else ROAD_LANES.filter(func(l): return not keeps.has(l) and not chosen.any(func(c): return c.lane == l and blocksLane(c)))
				if pool.size():
					var ez0 = z - 7.5
					var likeAt = func(ll, e): return likes.any(func(c): return c.lane == ll and absf(c.z - e) < 1.2 and not c.got)
					var clean = pool.filter(func(q): return not likeAt.call(q, ez0))
					var l = (clean if clean.size() else pool)[int(randf() * (clean.size() if clean.size() else pool.size()))]
					energies.append({ "lane": l, "x": laneX(l), "z": ez0, "got": false, "t": randf() * 6, "viral": true })
					viralLastBlock = curBlock
					viralCycleCount += 1

# ---------- Update ----------
func update(dt):
	time += dt
	if shake > 0: shake -= dt
	if state == STATE.OVER:
		overTimer += dt
		var overDelay = 0.85 if (anim.crash != null and anim.crash.tumble) else 0.6
		if not overShown and overTimer > overDelay: showOver()

	# particles always
	for p in particles:
		p.life -= dt
		p.vy -= (-1.8 if p.get("smoke", false) else (3.5 if p.get("sparkle", false) else 14.0)) * dt
		p.x += p.vx * dt * 0.3
		p.y += p.vy * dt
		p.z += p.vz * dt
	particles = particles.filter(func(p): return p.life > 0)
	if state != STATE.PAUSE: updateRider(dt)

	if state != STATE.PLAY:
		player.bob += dt
		if state == STATE.START: distance += 3 * dt # the street slowly rolls by behind the menu
		return
	if countdown > 0:
		countdown -= dt
		return
	if invulnT > 0: invulnT -= dt

	speed = minf(maxSpeed, baseSpeed + distance / 240.0)
	# alcohol debuff timer + eased slowdown
	if drunkT > 0: drunkT = maxf(0.0, drunkT - dt)
	if true:
		var target = 1.0 if drunkT > 0 else 0.0
		var step_ = dt / DEBUFF_EASE
		drunkK = minf(target, drunkK + step_) if drunkK < target else maxf(target, drunkK - step_)
	speed *= 1 - (1 - DEBUFF_SLOW) * drunkK
	if battery > BATT_OVERCHARGE: speed *= OVERCHARGE_SPEED        # Overcharge (>100 %): +15 % speed (still respects drunk slowdown)
	if turboDist > 0: speed = maxf(speed, 22 * (1 - (1 - DEBUFF_SLOW) * drunkK))
	if brocT > 0: brocT = maxf(0.0, brocT - dt)                 # broccoli: head grows in / shrinks back in 0.4 s
	brocK = minf(1.0, brocK + dt / 0.4) if brocT > 0 else maxf(0.0, brocK - dt / 0.4)
	if viralT > 0: viralT = maxf(0.0, viralT - dt)               # Virál magnet aura eases in/out in 0.35 s
	viralK = minf(1.0, viralK + dt / 0.35) if viralT > 0 else maxf(0.0, viralK - dt / 0.35)
	overK = minf(1.0, overK + dt / 0.3) if battery > BATT_OVERCHARGE else maxf(0.0, overK - dt / 0.3)
	var dz = speed * dt
	if turboDist > 0:
		turboDist = maxf(0.0, turboDist - dz)
		if turboDist == 0: invulnT = maxf(invulnT, 1.0)
	var drain = (BATT_DRAIN * critDrainMult()                        # critical (>120 %): 1.4x..1.15x via save.cool, regardless of save.batt
		if battery > BATT_CRIT
		else BATT_DRAIN * (1 - 0.05 * save.batt))                    # normal & Overcharge (<=120 %): 1x drain
	if jumpComboT > 0:
		jumpComboT = maxf(0.0, jumpComboT - dt)
		if jumpComboT == 0: jumpCombo = 0
	battery -= drain * dt
	if battery <= 0:
		battery = 0
		gameOver("Došla baterie!")
		return
	if battery > BATT_OVERCHARGE:
		overSparkT += dt
		var crit = battery > BATT_CRIT
		var iv = 0.055 if crit else 0.11
		if overSparkT >= iv and particles.size() < 100:
			overSparkT = 0
			if crit:
				particles.append({
					"x": player.x + (randf() - 0.5) * 0.32, "y": 0.25 + randf() * 0.3, "z": 0.05,
					"vx": (randf() - 0.5) * 1.8, "vy": 0.9 + randf() * 1.1, "vz": -0.6,
					"life": 0.55, "col": "#2f2f36", "smoke": true
				})
				particles.append({
					"x": player.x + (randf() - 0.5) * 0.38, "y": 0.3 + randf() * 0.55, "z": 0.0,
					"vx": (randf() - 0.5) * 3.8, "vy": 1.4 + randf() * 2.0, "vz": 0.0,
					"life": 0.34, "col": "#ff4b2b" if randf() < 0.5 else "#ffd23f", "sparkle": true
				})
			else:
				particles.append({
					"x": player.x + (randf() - 0.5) * 0.48, "y": 0.35 + randf() * 0.75, "z": 0.0,
					"vx": (randf() - 0.5) * 2.4, "vy": 0.8 + randf() * 1.4, "vz": 0.0,
					"life": 0.30, "col": "#38f6ff" if randf() < 0.65 else "#ffffff", "sparkle": true
				})
	else:
		overSparkT = 0
	distance += dz * 1.0
	score = int(floor(distance)) + likeCount * 100 + bonusScore

	# oil on the tyres: lane changes are slow and wobbly for a while
	if slipT > 0: slipT = maxf(0.0, slipT - dt)
	# lane movement (smooth)
	if player.moveT < 1:
		player.moveT = minf(1.0, player.moveT + dt / (slipLaneT() if slipT > 0 else LANE_CHANGE_T))
		var t = player.moveT
		var e = 2 * t * t if t < 0.5 else 1 - pow(-2 * t + 2, 2) / 2.0
		player.x = player.fromX + (player.targetX - player.fromX) * e
		if player.moveT >= 1: player.lean = 0

	# jump
	if not player.onGround:
		player.vy -= GRAV * dt
		player.jumpY += player.vy * dt
		if player.jumpY <= 0:
			riderLanded(-player.vy)
			player.jumpY = 0
			player.vy = 0
			player.onGround = true
	player.bob += dt * speed * 0.6

	# spawn
	spawnTimer -= dt
	if spawnTimer <= 0:
		spawnRow()
		var gap = (1.55 - 0.35 * minf(1.0, distance / 1500.0)) # seconds between rows
		spawnTimer = gap * (0.85 + randf() * 0.3) * (baseSpeed / maxf(baseSpeed, speed)) * (speed / baseSpeed) * (baseSpeed / speed)
		spawnTimer = gap * (0.85 + randf() * 0.3)
		# keep a minimum distance between rows at high speed in world units
		var minGapZ = 13.0
		if spawnTimer * speed < minGapZ: spawnTimer = minGapZ / speed

	for o in obstacles: o.z -= dz
	trafficUpdate(dt) # oncoming cars: spawn / move
	xsAmbUpdate(dt)   # vehicle crossing at an intersection: spawn / move
	for c in likes:
		c.t += dt * 6
		if not c.get("fly", false) and viralT > 0 and not c.got and c.z <= 24 and c.z > -0.8:
			c.fly = true
			c.fy = 0.8 + sin(c.t) * 0.06
			c.ft = 0.0
			c.trT = 0.0
			c.spT = 0.0
			var tr0 = []
			tr0.resize(15)
			tr0.fill(0.0)
			c.tr = tr0   # 5 world-space trail points (x, y, z), updated in place with zero per-frame allocations  # PORT: Float32Array -> Array (reference type, updated in place)
			c.trN = 0
		if c.get("fly", false):
			c.trT += dt
			if c.trT >= 0.017 or c.trN == 0:
				c.trT = 0.0
				var tr = c.tr
				for i in range(11, -1, -1): tr[i + 3] = tr[i]
				tr[0] = c.x
				tr[1] = c.fy
				tr[2] = c.z
				if c.trN < 5: c.trN += 1
			c.ft += dt
			var tx = player.x
			var ty = 0.95 + player.jumpY
			var tz = 0.15
			var kx = minf(1.0, dt * (5.5 + c.ft * 14))
			var kz = minf(1.0, dt * (4.2 + c.ft * 12))
			c.x += (tx - c.x) * kx
			c.z = (c.z - dz * 0.35) + (tz - (c.z - dz * 0.35)) * kz
			var arc = 0.32 * sin(minf(1.0, c.ft * 2.2) * PI)
			c.fy += (ty + arc - c.fy) * minf(1.0, dt * 8)
			c.spT += dt
			if c.spT >= 0.042 and particles.size() < 90:
				c.spT = 0.0
				var cols = ["#ffffff", "#ff77cc", "#ffe066"]
				particles.append({
					"x": c.x + (randf() - 0.5) * 0.18, "y": c.fy + (randf() - 0.5) * 0.18, "z": c.z,
					"vx": (randf() - 0.5) * 1.4, "vy": 0.4 + randf() * 0.9, "vz": 0.0,
					"life": 0.32, "col": cols[int(randf() * 3)], "sparkle": true
				})
		else:
			c.z -= dz
	for e in energies:
		e.z -= dz
		e.t += dt * 4
	for ft in floats:
		ft.life -= dt
		ft.y += dt * 0.9
	floats = floats.filter(func(ft): return ft.life > 0)

	# collisions (obstacles + lamps and trees standing in the sidewalk lanes)
	var near = sidewalkItems(-1.5, 1.5) if absf(player.x) > ROAD_HALF - 0.5 else []
	for o in obstacles + near:
		var t = TYPES[o.type]
		# tight hitbox: object footprint (depth t.d around o.z) vs. rider footprint (~0.6 deep, ~0.36 wide)
		if o.z - t.d / 2.0 > 0.3 or o.z + t.d / 2.0 < -0.3: continue
		var dx = absf(o.x - player.x)
		if dx > (t.w / 2.0 + 0.18): continue
		if turboDist > 0:
			if not o.get("got", false) and not o.get("used", false):
				o.got = true
				o.used = true
				for i in range(10): particles.append({
					"x": o.x, "y": 0.7, "z": o.z,
					"vx": (randf() - 0.5) * 7, "vy": 2 + randf() * 4, "vz": 1 + randf() * 3,
					"life": 0.45, "col": "#38f6ff" if i % 2 else "#ffffff", "sparkle": true
				})
			continue
		if o.type == "bottle":
			# debuff pickup: collected whenever the player is in the lane, regardless of jump
			if o.get("got", false): continue
			o.got = true
			if o.get("broc", false):                                                 # broccoli: big head for BROC_T s (picking another one resets it)
				save.stats.broccoliEaten += 1
				brocT = BROC_T
				sfx.crunch()
				buzz(40)
				floats.append({ "x": o.x, "y": 1.6, "z": 0.0, "life": 0.9, "text": "Brokolice!", "col": "#a8f08a" })
				for i in range(10): particles.append({ "x": o.x, "y": 0.6, "z": o.z, "vx": (randf() - 0.5) * 5, "vy": 2 + randf() * 3, "vz": 0.0, "life": 0.5, "col": "#3f8a2c" if i % 2 else "#a8d870" })
				continue
			save.stats.alcoholHit += 1
			drunkT = drunkDur() # picking another bottle resets the timer
			sfx.drunk()
			buzz(40)
			floats.append({ "x": o.x, "y": 1.6, "z": 0.0, "life": 0.9, "text": "Opilost!", "col": "#d9a3ff" })
			for i in range(10): particles.append({ "x": o.x, "y": 0.6, "z": o.z, "vx": (randf() - 0.5) * 5, "vy": 2 + randf() * 3, "vz": 0.0, "life": 0.5, "col": "#b46bff" if i % 2 else "#ffb347" })
			continue
		if t.low and player.jumpY > t.h + 0.05:
			if not o.get("jumped", false):
				o.jumped = true
				if o.type == "drunk": save.stats.drunksJumped += 1
				jumpCombo = mini(JUMP_COMBO_MAX, jumpCombo + 1)
				jumpComboT = jumpComboDur()
				var pts = jumpBasePts() * jumpCombo
				bonusScore += pts
				score = int(floor(distance)) + likeCount * 100 + bonusScore
				floats.append({ "x": o.x, "y": 1.5, "z": 0.0, "life": 0.9, "text": ("+" + js_str(pts) + " (×" + js_str(jumpCombo) + ")") if jumpCombo > 1 else "+" + js_str(pts), "col": "#ffe36a" })
			continue
		if o.type == "oil":
			# slippery: no crash, but the wheels slide for a while
			if o.get("got", false) or o.get("used", false): continue
			o.used = true
			var banana = o.get("banana", false)
			if slipT <= 0:
				floats.append({ "x": player.x, "y": 1.6, "z": 0.0, "life": 1.0, "text": "Banánová slupka klouže!" if banana else "Olej! Klouže to!", "col": "#ffe36a" if banana else "#9fd3ff" })
				if banana: sfx.peel()
				else: sfx.slip()
				buzz(30)
			if banana: save.stats.bananasHit += 1
			else: save.stats.oilsHit += 1
			slipT = oilDur()
			slipBanana = bool(banana)
			continue
		var girl = o.type == "woman" or o.type == "womanDog" # the helmet (and its grace period) never protects against a girl
		if invulnT > 0 and not girl: continue
		if save.shields > 0 and not girl:
			# helmet: survive one crash, knock the obstacle away
			save.shields -= 1
			save.stats.helmetSaves += 1
			persist()
			o.got = true
			invulnT = 1.5
			shake = 0
			jumpCombo = 0
			jumpComboT = 0
			sfx.shield()
			buzz(70)
			floats.append({ "x": player.x, "y": 1.6, "z": 0.0, "life": 1.1, "text": "Helma tě zachránila!", "col": "#9fe8ff" })
			for i in range(14): particles.append({ "x": o.x, "y": 0.7, "z": o.z, "vx": (randf() - 0.5) * 7, "vy": 2 + randf() * 4, "vz": 0.0, "life": 0.6, "col": "#9fe8ff" if i % 2 else "#ffffff" })
			continue
		if o.type == "pumpkin": sfx.squash()
		gameOver(crashReason(o))
		break
	for c in likes:
		if c.got: continue
		var fly = c.get("fly", false)
		var hit = ((Vector2(c.x - player.x, c.z - 0.15).length() < 0.65) if fly
			else (absf(c.z) < 0.9 and absf(c.x - player.x) < 0.55 and player.jumpY < 1.3))
		if hit:
			c.got = true
			likeCount += 1
			save.stats.totalLikes += 1
			sfx.like()
			if battery > BATT_OVERCHARGE:
				bonusScore += 100
				floats.append({ "x": c.x, "y": 1.45, "z": 0.0, "life": 0.75, "text": "+200", "col": "#38f6ff" })
			score = int(floor(distance)) + likeCount * 100 + bonusScore
			var py = c.fy if fly else 0.8
			for i in range(6): particles.append({
				"x": c.x, "y": py, "z": maxf(0.0, c.z),
				"vx": (randf() - 0.5) * 5, "vy": 1.6 + randf() * 2.6, "vz": 0.0,
				"life": 0.42, "col": ("#ffffff" if i % 3 == 0 else ("#ff70c8" if i % 3 == 1 else "#ffe066")) if fly else "#ffe066",
				"sparkle": bool(fly)
			})

	for e in energies:
		if e.got: continue
		if absf(e.z) < 0.9 and absf(e.x - player.x) < 0.6 and player.jumpY < 1.6:
			e.got = true
			if e.get("viral", false):
				viralT = viralDur()
				sfx.viral()
				buzz(35)
				floats.append({ "x": e.x, "y": 1.6, "z": 0.0, "life": 1.0, "text": "VIRÁL!", "col": "#ff70c8" })
				for i in range(14): particles.append({
					"x": e.x, "y": 0.9, "z": e.z, "vx": (randf() - 0.5) * 6, "vy": 1.8 + randf() * 3.2, "vz": 0.0,
					"life": 0.55, "col": "#ffffff" if i % 3 == 0 else ("#ff55b8" if i % 3 == 1 else "#ffe066"), "sparkle": true
				})
			elif e.get("helmet", false):
				save.shields += 1
				save.stats.helmets += 1
				persist()
				sfx.shield()
				buzz(45)
				floats.append({ "x": e.x, "y": 1.6, "z": 0.0, "life": 1.0, "text": "+1 Helma!", "col": "#9fe8ff" })
				for i in range(14): particles.append({ "x": e.x, "y": 0.9, "z": e.z, "vx": (randf() - 0.5) * 6, "vy": 2 + randf() * 3.5, "vz": 0.0, "life": 0.55, "col": "#9fe8ff" if i % 2 else "#ffd23f" })
			else:
				var charge = ENERGY_CHARGE + 4 * save.charge
				var prevBatt = battery
				var newBattery = 0.0
				if battery < BATT_OVERCHARGE:
					var toFull = BATT_OVERCHARGE - battery
					if charge <= toFull: newBattery = battery + charge
					else:
						var overflow = charge - toFull
						var overAdd = minf(18.0, overflow * 0.65)
						newBattery = BATT_OVERCHARGE + overAdd
				else:
					var overAdd2 = minf(18.0, charge * 0.65)
					newBattery = battery + overAdd2
				save.m[2].p += 1
				save.stats.batteries += 1
				if newBattery > battMax():
					if save.coolants > 0:
						save.coolants -= 1
						persist()
						battery = 90
						overK = 0
						sfx.shield()
						buzz(60)
						floats.append({ "x": player.x, "y": 1.6, "z": 0.0, "life": 1.15, "text": "Patrona schladila baterii!", "col": "#80ecff" })
						for i in range(16): particles.append({
							"x": player.x + (randf() - 0.5) * 0.4, "y": 0.45 + randf() * 0.55, "z": 0.0,
							"vx": (randf() - 0.5) * 6.5, "vy": 2.0 + randf() * 3.5, "vz": (randf() - 0.5) * 2.5,
							"life": 0.55 + randf() * 0.25, "col": "#80ecff" if i % 2 else "#ffffff", "sparkle": true
						})
						continue
					battery = battMax()
					sfx.overheat()
					buzz([80, 40, 140])
					for i in range(24):
						var smk = i % 3 == 0
						particles.append({
							"x": player.x + (randf() - 0.5) * 0.35, "y": 0.35 + randf() * 0.5, "z": 0.0,
							"vx": (randf() - 0.5) * (2.4 if smk else 6.5), "vy": (1.4 + randf() * 1.6) if smk else (2.5 + randf() * 4.5), "vz": (randf() - 0.5) * 3,
							"life": (0.9 + randf() * 0.4) if smk else (0.65 + randf() * 0.35),
							"col": "#2b2b30" if smk else ("#ff4b2b" if i % 2 else "#ffd23f"),
							"smoke": smk, "sparkle": not smk
						})
					gameOver("Baterie vzplanula!")
					break
				var added = js_round(newBattery - prevBatt)
				battery = newBattery
				sfx.energy()
				buzz(25)
				if battery > BATT_CRIT:
					floats.append({ "x": e.x, "y": 1.6, "z": 0.0, "life": 1.0, "text": "+" + js_str(added) + " % PŘEBITÍ!", "col": "#ff6b4a" })
				elif battery > BATT_OVERCHARGE:
					floats.append({ "x": e.x, "y": 1.6, "z": 0.0, "life": 1.0, "text": "+" + js_str(added) + " % OVERCHARGE!", "col": "#38f6ff" })
				else:
					floats.append({ "x": e.x, "y": 1.6, "z": 0.0, "life": 0.9, "text": "+" + js_str(added) + " %" })
				for i in range(10): particles.append({
					"x": e.x, "y": 0.9, "z": e.z, "vx": (randf() - 0.5) * 5, "vy": 2 + randf() * 3, "vz": 0.0, "life": 0.5,
					"col": ("#ff4b2b" if i % 2 else "#ffd23f") if battery > BATT_CRIT else ((("#38f6ff" if i % 2 else "#ffffff")) if battery > BATT_OVERCHARGE else ("#b6ff4a" if i % 2 else "#fff35a")),
					"sparkle": battery > BATT_OVERCHARGE
				})
	energies = energies.filter(func(e): return e.z > -2.2 and not e.got)

	obstacles = obstacles.filter(func(o): return (o.z > -2.5 or (o.get("dir", 0) > 0 and o.z > -9)) and not o.get("got", false)) # a car from behind waits at z < 0
	likes = likes.filter(func(c): return c.z > -2.2 and not c.got)


# ===================== world.js =====================

# ---------- Drawing helpers ----------
# ---------- Near-plane clipping ----------
# World polygons are clipped against a near plane in camera space before projection, so faces whose
# near edge passes close to or behind the camera never stretch or fold.
const NEAR = 1.0

func nearD(x, y, z):
	return camDepth(z, y) - NEAR

func projW(v):
	var x = v[0]
	var y = v[1]
	var z = v[2]
	var Z = maxf(NEAR, camDepth(z, y))
	return [vpX + (x + cvX(z) - camLat) * scaleX * F_PROJ / Z, horizonY + (camH - y) * f * F_PROJ / Z]

# pts: world vertices [x, y, z]; returns clipped world polygon (possibly empty)
func clipNear(pts):
	var out = []
	var n = pts.size()
	for i in n:
		var a = pts[i]
		var b = pts[(i + 1) % n]
		var da = nearD(a[0], a[1], a[2])
		var db = nearD(b[0], b[1], b[2])
		if da >= 0:
			out.append(a)
		if (da >= 0) != (db >= 0):
			var t = da / (da - db)
			out.append([a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t])
	return out

# PORT: near-plane clip (only when needed) + bend subdivision + projection straight into a packed array (empty when clipped away)
func projPoly(pts):
	var cp = pts
	for v in pts:
		if v[2] + K_CAM < NEAR:
			cp = clipNear(pts)
			break
	var n = cp.size()
	var buf = PackedVector2Array()
	if n < 3:
		return buf
	var k = scaleX * F_PROJ
	var kf = f * F_PROJ
	if CV.on:
		cp = cvSubdiv(cp)                       # curving street: long strips follow the bend (curve.js)
		n = cp.size()
		buf.resize(n)
		for i in n:
			var v = cp[i]
			var Z = maxf(NEAR, v[2] + K_CAM)
			buf[i] = Vector2(vpX + (v[0] + cvX(v[2]) - camLat) * k / Z, horizonY + (camH - v[1]) * kf / Z)
	else:
		buf.resize(n)
		for i in n:
			var v = cp[i]
			var Z = maxf(NEAR, v[2] + K_CAM)
			buf[i] = Vector2(vpX + (v[0] - camLat) * k / Z, horizonY + (camH - v[1]) * kf / Z)
	return buf

func pathWorld(c, pts):
	var buf = projPoly(pts)
	if buf.size() < 3:
		return false
	c.addPoly(buf)
	return true

func quad(pts, fill):
	if _wmOn:   # PORT: capturing a world mesh (horizon section)
		_wmAdd(pts, fill)
		return
	ctx.beginPath()
	if _fBake:
		var q0 = _fMap(pts[0])
		ctx.moveTo(q0.x, q0.y)
		for i in range(1, pts.size()):
			var qi = _fMap(pts[i])
			ctx.lineTo(qi.x, qi.y)
		ctx.closePath()
		ctx.fillStyle = fill
		ctx.fill()
		return
	var buf = projPoly(pts)
	if buf.size() < 3:
		return
	ctx.fillStyle = fill
	ctx.fillPoly(buf, ctx.fillStyle)

func P(x, y, z):
	return [x, y, z]

# batched quads: many same-colour world quads in ONE path + ONE fill (windows of a building). Layers are flushed in insertion order,
# so the draw order between colours stays as with separate quad() calls (the quads of one layer never overlap each other).
# window batch: fixed slots (draw order = slot order), projected points go into preallocated typed arrays, so batching a building
# allocates nothing beyond what quad() did (no Map, no string keys, no retained point lists, no sort)
var WB_FILL = ['rgba(255,255,255,0.5)', '#ffffff', '#f3d488', '#4f6882', '#ffd76a', '#5ab4e6', '#fff0b8', '#9bdcf8',
	'rgba(255,255,255,0.38)', '#f4f8fb', '#f1ece2', 'rgba(0,0,0,0.12)']
const WB_N = 12   # WB_FILL.length
const WB_CAP = 16384
const WB_PCAP = 2048
# PORT: typed arrays (Float32Array / Uint16Array / Int32Array) -> plain Arrays (reference type), so writes through `xy = WB_XY[slot]` stay in place
var WB_XY = []
var WB_VC = []
var WB_LEN = []
var WB_PN = []

func wbAdd(slot, pts):
	var cp = pts if _fBake else clipNear(pts)
	if cp.size() < 3:
		return
	if CV.on and not _fBake:
		cp = cvSubdiv(cp)
	if WB_LEN[slot] + cp.size() * 2 > WB_CAP or WB_PN[slot] >= WB_PCAP:
		wbFlush()
	var xy = WB_XY[slot]
	var o = WB_LEN[slot]
	for i in cp.size():
		var q = [cp[i][2] - _fZ0, _fH - cp[i][1]] if _fBake else projW(cp[i])
		xy[o] = q[0]
		o += 1
		xy[o] = q[1]
		o += 1
	WB_LEN[slot] = o
	WB_VC[slot][WB_PN[slot]] = cp.size()
	WB_PN[slot] += 1

func wbFlush():
	for s in WB_N:
		var n = WB_PN[s]
		if not n:
			continue
		var xy = WB_XY[s]
		var vc = WB_VC[s]
		var o = 0
		ctx.beginPath()
		for p in n:
			var k = vc[p]
			ctx.moveTo(xy[o], xy[o + 1])
			o += 2
			for i in range(1, k):
				ctx.lineTo(xy[o], xy[o + 1])
				o += 2
			ctx.closePath()
		ctx.fillStyle = WB_FILL[s]
		ctx.fill()
		WB_PN[s] = 0
		WB_LEN[s] = 0

func rr(x, y, w, h, r):
	r = minf(r, minf(absf(w) / 2.0, absf(h) / 2.0))
	ctx.beginPath()
	ctx.moveTo(x + r, y)
	ctx.arcTo(x + w, y, x + w, y + h, r)
	ctx.arcTo(x + w, y + h, x, y + h, r)
	ctx.arcTo(x, y + h, x, y, r)
	ctx.arcTo(x, y, x + w, y, r)
	ctx.closePath()

func shadow(x, z, rx, alpha):
	var p = persp(z)
	ctx.save()
	ctx.globalAlpha = alpha
	ctx.fillStyle = '#000'
	ctx.beginPath()
	ctx.ellipse(sx(x, z), projY(z, 0) + 2 * p * f * 0.02, rx * scaleX * p, rx * scaleX * p * 0.28, 0, 0, PI * 2)
	ctx.fill()
	ctx.restore()

var skyG = null
var skyKey = -1
func drawBackground():
	# sky
	if not skyG or skyKey != horizonY:   # static screen-size gradient: rebuilt only on resize
		skyKey = horizonY
		skyG = ctx.createLinearGradient(0, 0, 0, horizonY + 10)
		skyG.addColorStop(0, '#2f8fe8')
		skyG.addColorStop(0.6, '#6cc4f7')
		skyG.addColorStop(1, '#d8f1ff')
	var sky = skyG
	ctx.fillStyle = sky
	ctx.fillRect(0, 0, W, VIS_HORIZON + 12)

	# sun
	ctx.fillStyle = 'rgba(255,240,190,0.9)'
	ctx.beginPath()
	ctx.arc(W * 0.72 + CV.sky * 0.5, VIS_HORIZON * 0.55, minf(W, H) * 0.06, 0, PI * 2)
	ctx.fill()

	# distant skyline, scrolling slowly sideways? static with slight parallax based on player x
	var par = -player.x * scaleX * 0.02 + CV.sky
	ctx.fillStyle = '#8aa4c8'
	var base = VIS_HORIZON + 2
	var bw = maxf(30.0, W / 22.0)
	var i = -1
	while i < W / bw + 2:
		var hgt = (20 + ((i * 7919) % 37)) * (H / 700.0)
		var x = i * bw + par + ((i * 31) % 11)
		ctx.fillRect(x, base - hgt - 10, bw * 0.7, hgt + 12)
		i += 1
	ctx.fillStyle = '#6f8bb3'
	i = -1
	while i < W / bw + 2:
		var hgt = (10 + ((i * 4441) % 29)) * (H / 700.0)
		var x = i * bw + bw * 0.45 + par * 1.4
		ctx.fillRect(x, base - hgt - 6, bw * 0.55, hgt + 8)
		i += 1

# ---------- v6: procedural textures ----------
func makeCanvas(w, h):
	return make_canvas(w, h)
var asphaltTex = null
var paveTex = null
func buildTextures():
	# asphalt: grey noise + fine speckles + subtle cracks/wear
	var c = makeCanvas(256, 256)
	var g = c.getContext('2d')
	g.fillStyle = '#5a5f7d'   # PORT (restyle): cleaner blue-grey cartoon asphalt
	g.fillRect(0, 0, 256, 256)
	var img = g.getImageData(0, 0, 256, 256)
	var d = img.data
	var seedH = [12345]   # holder: the lambda below must mutate it
	var rng = func():
		seedH[0] = (seedH[0] * 16807) % 2147483647
		return seedH[0] / 2147483647.0
	var i = 0
	while i < d.size():
		var n = (rng.call() - 0.5) * 10
		d[i] = clampi(roundi(d[i] + n), 0, 255)
		d[i + 1] = clampi(roundi(d[i + 1] + n), 0, 255)
		d[i + 2] = clampi(roundi(d[i + 2] + n * 0.95), 0, 255)
		i += 4
	img.data = d
	g.putImageData(img, 0, 0)
	# larger soft blotches (wear / patches)
	for _i in 26:
		var x = rng.call() * 256
		var y = rng.call() * 256
		var r = 12 + rng.call() * 40
		var grd = g.createRadialGradient(x, y, 0, x, y, r)
		var dark = rng.call() > 0.5
		grd.addColorStop(0, 'rgba(20,20,40,0.07)' if dark else 'rgba(200,200,225,0.05)')
		grd.addColorStop(1, 'rgba(0,0,0,0)')
		g.fillStyle = grd
		g.beginPath()
		g.arc(x, y, r, 0, PI * 2)
		g.fill()
	# small stones
	for _i in 160:
		g.fillStyle = 'rgba(255,255,255,0.10)' if rng.call() > 0.5 else 'rgba(0,0,0,0.16)'
		g.fillRect(rng.call() * 256, rng.call() * 256, 1 + rng.call() * 1.5, 1 + rng.call() * 1.5)
	# cracks
	g.strokeStyle = 'rgba(15,15,17,0.08)'
	g.lineWidth = 1
	for _i in 5:
		var x = rng.call() * 256
		var y = rng.call() * 256
		g.beginPath()
		g.moveTo(x, y)
		for k in 7:
			x += (rng.call() - 0.5) * 40
			y += rng.call() * 25
			g.lineTo(x, y)
		g.stroke()
	asphaltTex = c

	# paving: concrete slabs with subtle variation and grain
	var p = makeCanvas(256, 256)
	var q = p.getContext('2d')
	q.fillStyle = '#ecd2cc'   # PORT (restyle): warm pink promenade paving
	q.fillRect(0, 0, 256, 256)
	var pi = q.getImageData(0, 0, 256, 256)
	var pd = pi.data
	i = 0
	while i < pd.size():
		var n = (rng.call() - 0.5) * 6
		pd[i] = clampi(roundi(pd[i] + n), 0, 255)
		pd[i + 1] = clampi(roundi(pd[i + 1] + n), 0, 255)
		pd[i + 2] = clampi(roundi(pd[i + 2] + n), 0, 255)
		i += 4
	pi.data = pd
	q.putImageData(pi, 0, 0)
	# 2x2 slabs per tile
	for yy in 2:
		for xx in 2:
			q.fillStyle = 'rgba(' + ('255,255,255,' if rng.call() > 0.5 else '0,0,0,') + js_str(0.03 + rng.call() * 0.05) + ')'
			q.fillRect(xx * 128 + 2, yy * 128 + 2, 124, 124)
	q.strokeStyle = 'rgba(176,128,136,0.5)'
	q.lineWidth = 2
	for k in 3:
		q.beginPath(); q.moveTo(k * 128, 0); q.lineTo(k * 128, 256); q.stroke()
		q.beginPath(); q.moveTo(0, k * 128); q.lineTo(256, k * 128); q.stroke()
	q.strokeStyle = 'rgba(255,255,255,0.25)'
	q.lineWidth = 1
	for k in 3:
		q.beginPath(); q.moveTo(k * 128 + 2, 0); q.lineTo(k * 128 + 2, 256); q.stroke()
		q.beginPath(); q.moveTo(0, k * 128 + 2); q.lineTo(256, k * 128 + 2); q.stroke()
	paveTex = p

func _init_world():
	for i in WB_N:
		var a = []
		a.resize(WB_CAP)
		a.fill(0.0)
		WB_XY.append(a)
		var v = []
		v.resize(WB_PCAP)
		v.fill(0)
		WB_VC.append(v)
		WB_LEN.append(0)
		WB_PN.append(0)
	buildTextures()

func zAtScreenY(sy_, y):
	var d = (camH - y) * f * F_PROJ / (sy_ - horizonY)
	return d - K_CAM

# Perspective-correct ground texture. Original: one horizontal strip per screen scanline (rendered into a cache).
# Now: adaptive bands. Inside a band the texture uses one affine map (scale of the band's middle scanline, vertical scale fitted
# so the texture rows match the perspective at both band edges); a band grows while that map stays within GI_TOL device px of the
# true perspective map, so a few dozen bands replace hundreds of scanlines. The clip to the ground quad is unchanged.
const GI_TOL = 0.45          # device px
var GI_M = {"a": 1.0, "b": 0.0, "c": 0.0, "d": 1.0, "e": 0.0, "f": 0.0}   # DOMMatrix stand-in

# depth of the ground point drawn on boundary Y (css px)
# PORT: the JS arrow functions `dep` / `dev` inside drawGroundImage are member functions with the captured values as parameters
func _gi_dep(Y, y):
	var sy_ = Y
	return (camH - y) * f * F_PROJ / (sy_ - horizonY) if (sy_ - horizonY) > 0.5 else 1e6

# largest deviation inside (Ya, Yb) of the true perspective from the band approximation:
#  - lateral: scale held at the middle scanline  -> |1/d - 1/dm| * width
#  - depth: texture row linear in screen y between the edges -> |d - dl| / d * rows-per-depth (checked in caller units below)
func _gi_dev(Ya, Yb, y, W_, ih, tileLen, curved):
	var dA = _gi_dep(Ya, y)
	var dB = _gi_dep(Yb, y)
	var dm = _gi_dep((Ya + Yb) / 2.0, y)
	var worst = 0.0
	var Y = Ya + 1
	while Y < Yb:
		var d = _gi_dep(Y, y)
		var t = (Y - Ya) / float(Yb - Ya)
		var lat = absf(1.0 / d - 1.0 / dm) * d * W_
		var dl = dA + (dB - dA) * t
		var vert = absf(d - dl) / tileLen * ih * DPR       # texture rows
		var e = maxf(lat, vert)
		if curved:
			e = maxf(e, absf(cvX(d - K_CAM) - (cvX(dA - K_CAM) + (cvX(dB - K_CAM) - cvX(dA - K_CAM)) * t)) * scaleX * F_PROJ / d * DPR)
		if e > worst:
			worst = e
		Y += 1
	return worst

func drawGroundImage(c, img, x0, x1, z0, z1, y, tilesX, tileLen, scrollZ, alpha = null, noClip = false):
	# PORT: img._pattern -> object metadata "_pattern"
	if not img.has_meta("_pattern"):
		img.set_meta("_pattern", c.createPattern(img, 'repeat'))
	var pat = img.get_meta("_pattern")
	var iw = img_w(img)
	var ih = img_h(img)
	var top = maxf(0.0, floor(projY(z1, y)))
	var bot = minf(H, ceil(projY(z0, y)))
	c.save()
	if not noClip:
		c.beginPath()
		if not pathWorld(c, [P(x0, y, z0), P(x1, y, z0), P(x1, y, z1), P(x0, y, z1)]):
			c.restore()
			return
		c.clip()
	c.globalAlpha = 1 if alpha == null else alpha
	c.fillStyle = pat
	var curved = CV.on
	var W_ = absf(x1 - x0) * scaleX * F_PROJ * DPR
	var tol = GI_TOL
	var Y0 = top
	while Y0 < bot:
		var Y1 = Y0 + 1
		while Y1 < bot and Y1 - Y0 < 64 and _gi_dev(Y0, Y1 + 1, y, W_, ih, tileLen, curved) <= tol:
			Y1 += 1
		var dm = _gi_dep((Y0 + Y1) / 2.0, y)
		var dA = _gi_dep(Y0, y)
		var dB = _gi_dep(Y1, y)
		var zm = dm - K_CAM
		var xl = sx(x0, zm)
		var wpx = sx(x1, zm) - xl
		var k = wpx / (tilesX * iw)
		if k > 0:
			var hgt = Y1 - Y0
			var vA = (dA - K_CAM + scrollZ) / tileLen * ih
			var vB = (dB - K_CAM + scrollZ) / tileLen * ih
			var kv = (vA - vB) / hgt
			if not (kv > 0.02):
				kv = 0.02
			var vm = (zm + scrollZ) / tileLen * ih          # texture row at the band middle (as the old per-scanline mapping)
			var m = GI_M
			m.a = k; m.b = 0.0; m.c = 0.0; m.d = -1.0 / kv; m.e = xl; m.f = (Y0 + Y1) / 2.0 + vm / kv   # pattern scale 1/kv: kv texture rows per screen px
			pat.setTransform(m)
			c.fillRect(xl - 1, Y0, wpx + 2, hgt + (0.02 if Y1 < bot else 0.0))
		Y0 = Y1
	c.restore() # restores the caller's transform (the menu lift / shake / sway translate of the main ctx must survive; never setTransform here)

# The textured ground is static apart from scrolling, and scrolling is periodic, so pre-render
# PHASES frames of the textured ground (one per scroll phase) and blit the matching one each frame.
const GROUND_PERIOD = 7.5 # lcm of asphalt tile 2.5 and paving tile 1.5
var PHASES = 24 if OS.has_feature("mobile") else 48   # PORT: phones keep half as many cached ground frames (video memory)
var groundCache = []
var groundCacheKey = ''
var GM = 0
func buildGroundCache():
	var key = js_str(W) + 'x' + js_str(H) + 'x' + js_str(DPR) + 'x' + js_str(GM)
	if key == groundCacheKey and groundCache.size():
		return
	groundCacheKey = key
	groundCache = []
	var zFar = HZ_TEX_FAR # textured range; hzGroundFar() paints the rest
	var swOuter = ROAD_HALF + SW_W
	for i in PHASES:
		var cv = makeCanvas(int(js_round((W + 2 * GM) * DPR)), int(js_round(H * DPR)))
		var c = cv.getContext('2d')
		# cache is GM px wider than the screen on each side, so a laterally shifted blit still covers both edges
		c.setTransform(DPR, 0, 0, DPR, 0, 0)
		var ph = GROUND_PERIOD * i / float(PHASES)
		drawGroundImage(c, paveTex, -swOuter, -ROAD_HALF, -3, zFar, 0.12, SW_W / 1.5, 1.5, ph, 1)
		drawGroundImage(c, paveTex, ROAD_HALF, swOuter, -3, zFar, 0.12, SW_W / 1.5, 1.5, ph, 1)
		drawGroundImage(c, asphaltTex, -ROAD_HALF, ROAD_HALF, -3, zFar, 0, 2 * ROAD_HALF / 2.083, 2.5, ph, 1)
		hzGroundFar(c, zFar)
		groundCache.append(cv)

# PORT: the JS arrow function `dxAt` inside drawGround is a member function
func _gd_dxAt(sy_):
	var depth = (camH * f * F_PROJ) / (sy_ + 0.5 - horizonY) if (sy_ + 0.5 - horizonY) > 0.5 else 1e6
	return (cvX(depth - K_CAM) - camLat if CV.on else -camLat) * scaleX * F_PROJ / depth

var DASH_MESH = null    # PORT: one lane-divider dash pair / one kerb joint pair as world meshes (see _wmBegin)
var JOINT_MESH = null
var GSTRIP_MESH = null
var KERB_MESH = {}     # kerb of one block (between two cross streets), keyed by the intersection index
func _kerbGapStart(m): return (m * XS_BLOCK_ROWS + XS_AT) * 6.0 + 0.2 + XS_SW - XS_RAD
func _kerbGapEnd(m): return (m * XS_BLOCK_ROWS + XS_AT) * 6.0 + 6 * xsGapRows(m) - XS_SW + XS_RAD
func _kerbMesh(m):
	var km = KERB_MESH.get(m)
	if km == null:
		var L = _kerbGapStart(m) - _kerbGapEnd(m - 1)
		_wmStep = 2.0
		_wmBegin()
		for s in [-1, 1]:
			var x = s * ROAD_HALF
			var xo = s * (ROAD_HALF + 0.14)
			quad([P(x, 0, 0), P(x, 0.14, 0), P(x, 0.14, L), P(x, 0, L)], '#b9b6ae')
			quad([P(x, 0.14, 0), P(xo, 0.14, 0), P(xo, 0.14, L), P(x, 0.14, L)], '#cfccc4')
			quad([P(xo, 0.12, 0), P(xo, 0.14, 0), P(xo, 0.14, L), P(xo, 0.12, L)], '#9d9a93')
			var xg = s * (ROAD_HALF - 0.12)
			quad([P(xg, 0.002, 0), P(x, 0.002, 0), P(x, 0.002, L), P(xg, 0.002, L)], 'rgba(0,0,0,0.18)')
		km = _wmEnd()
		_wmStep = 0.75
		if KERB_MESH.size() > 24:
			for key in KERB_MESH.keys():
				_wmTrash.append(KERB_MESH[key])
			KERB_MESH.clear()
		KERB_MESH[m] = km
	return km
func drawGround():
	var zFar = HZ_FAR
	var zDash = HZ_TEX_FAR
	xsFrame()
	# sky/ground backdrop
	ctx.fillStyle = '#d9c2c0'
	ctx.fillRect(0, minf(VIS_HORIZON, H), W, H)

	var swOuter = ROAD_HALF + SW_W
	# ground beyond the sidewalks (under the buildings)
	quad([P(-40, 0, -3), P(-swOuter, 0, -3), P(-swOuter, 0, zFar), P(-40, 0, zFar)], '#e0c6c2')
	quad([P(swOuter, 0, -3), P(40, 0, -3), P(40, 0, zFar), P(swOuter, 0, zFar)], '#e0c6c2')
	# sidewalks with paving texture
	# Cache is rendered with camLat = 0. A lateral camera offset shifts every ground point on a
	# scanline by the same amount (same depth), so blit the cache one scanline at a time with that shift.
	var savedLat = camLat
	# margin: max lateral shift (outer lane, bottom scanline) plus room for screen shake / drunk sway
	if true:
		var depthB = maxf(0.5, (camH * f * F_PROJ) / (H + 0.5 - horizonY))
		GM = int(ceil(SIDE_X * follow * scaleX * F_PROJ / depthB)) + 16 + (CV_GM if CV.armed else 0)
	camLat = 0
	var cvOn = CV.on
	CV.on = false   # the cache is built straight; the bend is applied per scanline below
	vpX += GM # render the cache shifted right by the margin into the wider canvas
	buildGroundCache()
	vpX -= GM
	CV.on = cvOn
	camLat = savedLat
	var ph = fmod(fmod(distance, GROUND_PERIOD) + GROUND_PERIOD, GROUND_PERIOD)
	var ci = int(js_round(ph / GROUND_PERIOD * PHASES)) % PHASES
	var src = groundCache[ci]
	var cw = W + 2 * GM
	if absf(camLat) < 1e-6 and not CV.on:
		ctx.drawImage(src, -GM, 0, cw, H)
	else:
		# skip transparent sky above the horizon and batch consecutive scanlines whose horizontal shift differs by < 0.45 px
		# PORT: instead of one blit per band of scanlines, ONE triangle strip whose rows are shifted sideways (the GPU interpolates
		# between the rows). Without a bend the shift is linear in screen y, so two rows are exact; on a bend a row every 6 px.
		var syStart = maxf(0.0, floor(minf(VIS_HORIZON, horizonY)) - 1)
		var gStep = 6.0 if CV.on else maxf(1.0, H - syStart)
		var gP = PackedVector2Array()
		var gU = PackedVector2Array()
		var gI = PackedInt32Array()
		var gy = syStart
		while true:
			var dxr = _gd_dxAt(gy - 0.5)
			gP.append(Vector2(dxr - GM, gy)); gP.append(Vector2(dxr - GM + cw, gy))
			gU.append(Vector2(0.0, gy / H)); gU.append(Vector2(1.0, gy / H))
			if gy >= H:
				break
			gy = minf(H, gy + gStep)
		for r in range(0, gP.size() - 2, 2):
			gI.append(r); gI.append(r + 1); gI.append(r + 3)
			gI.append(r); gI.append(r + 3); gI.append(r + 2)
		ctx.drawTriangles(src, gP, gU, gI)

	# subtle darkening toward road edges (wear / dirt near gutters)
	# PORT: these full-length strips never change: one cached world mesh (see _wmBegin)
	if GSTRIP_MESH == null:
		_wmStep = 2.0
		_wmBegin()
		for s in [-1, 1]:
			var xa = s * (ROAD_HALF - 0.35)
			var xb = s * ROAD_HALF
			quad([P(xa, 0.002, -3), P(xb, 0.002, -3), P(xb, 0.002, zFar), P(xa, 0.002, zFar)], 'rgba(20,18,16,0.16)')
		# faint tyre wear tracks in lanes
		for l in ROAD_LANES:
			for k in [-0.32, 0.32]:
				var cx = laneX(l) + k
				quad([P(cx - 0.09, 0.002, -3), P(cx + 0.09, 0.002, -3), P(cx + 0.09, 0.002, zFar), P(cx - 0.09, 0.002, zFar)], 'rgba(15,15,17,0.07)')
		GSTRIP_MESH = _wmEnd()
		_wmStep = 0.75
	ctx.drawWorldMesh(GSTRIP_MESH, 0.0, 0.0)

	# lane divider dashed lines: faded paint
	for lx in [-LANE_W / 2.0, LANE_W / 2.0]:
		var dl = 1.6
		var gap = 1.6
		var o = fmod(distance, dl + gap)
		var z = -o - dl - gap
		while z < zDash:
			var zc = z
			z += dl + gap
			var z0 = maxf(zc, -2.9)
			var z1 = minf(zc + dl, zDash)
			if z1 <= z0 or xsDashBlocked(z0, z1):
				continue
			if z0 == zc and z1 == zc + dl:   # PORT: a whole dash: cached world mesh (both lane lines at once, drawn in the first pass)
				if lx < 0:
					if DASH_MESH == null:
						_wmBegin()
						for lxm in [-LANE_W / 2.0, LANE_W / 2.0]:
							quad([P(lxm - 0.065, 0.003, 0), P(lxm + 0.065, 0.003, 0), P(lxm + 0.065, 0.003, dl), P(lxm - 0.065, 0.003, dl)], 'rgba(255,255,255,0.95)')
							quad([P(lxm - 0.065, 0.0035, 0), P(lxm - 0.065 + 0.012, 0.0035, 0), P(lxm - 0.065 + 0.012, 0.0035, dl), P(lxm - 0.065, 0.0035, dl)], 'rgba(120,118,112,0.25)')
						DASH_MESH = _wmEnd()
					ctx.drawWorldMesh(DASH_MESH, 0.0, zc)
				continue
			var hw = 0.065
			quad([P(lx - hw, 0.003, z0), P(lx + hw, 0.003, z0), P(lx + hw, 0.003, z1), P(lx - hw, 0.003, z1)], 'rgba(255,255,255,0.95)')
			# worn edges
			quad([P(lx - hw, 0.0035, z0), P(lx - hw + 0.012, 0.0035, z0), P(lx - hw + 0.012, 0.0035, z1), P(lx - hw, 0.0035, z1)], 'rgba(120,118,112,0.25)')
	mkGround(zFar) # farmers' market: warm paving tint + shade of the awnings (only where the market is)
	xsGround() # intersections: cross street carriageway, sidewalks, markings

# gradients of drawCurbs(): identical for every segment (they depend only on screen x / y, not on z), so built once per frame and reused
# PORT: the cache keys are [a, b] Arrays (compared by value) instead of 'a,b' strings (same comparison, no string building)
var curbGradC = null
var curbGradKey = null
var bldGradC = [null, null]
var bldGradKey = [null, null]
func curbFaceGrad():
	var k = [projY(0, 0.14), projY(0, 0)]
	if not curbGradC or k != curbGradKey:
		curbGradKey = k
		curbGradC = ctx.createLinearGradient(0, projY(0, 0.14), 0, projY(0, 0))
		curbGradC.addColorStop(0, '#b9b6ae')
		curbGradC.addColorStop(1, '#7d7a74')
	return curbGradC

func bldShadowGrad(s, x1, x2):
	var i = 1 if s > 0 else 0
	var k = [x1, x2]
	if not bldGradC[i] or k != bldGradKey[i]:
		bldGradKey[i] = k
		var g = ctx.createLinearGradient(x1, 0, x2, 0)
		g.addColorStop(0, 'rgba(0,0,0,0.28)')
		g.addColorStop(1, 'rgba(0,0,0,0)')
		bldGradC[i] = g
	return bldGradC[i]

func drawCurbs():
	var zFar = HZ_FAR
	# concrete curb: vertical face (slightly shaded) + top surface + outer edge, with segment joints
	# PORT: the kerb of every block (face, top, step, gutter shade) is a cached world mesh; only the face next to the rider, where the
	# screen gradient of the original is visible, is still drawn directly on top
	var span = 6.0 * XS_BLOCK_ROWS
	for m in range(floori((distance - 3) / span), floori((distance + zFar) / span) + 2):
		var ka = _kerbGapEnd(m - 1) - distance
		var kb = _kerbGapStart(m) - distance
		if kb < -2.9 or ka > zFar:
			continue
		ctx.drawWorldMesh(_kerbMesh(m), 0.0, ka)
	for sg in xsMainSegs(-2.9, 0.5):
		var za = sg[0]
		var zb = sg[1]
		for s in [-1, 1]:
			var x = s * ROAD_HALF
			var gf = curbFaceGrad()   # one gradient per frame, shared by all kerb segments (same on screen for every z)
			quad([P(x, 0, za), P(x, 0.14, za), P(x, 0.14, zb), P(x, 0, zb)], gf)
	# curb segment joints
	var seg = 2.0
	var off = fmod(distance, seg)
	var zj = -off - seg
	while zj < HZ_TEX_FAR:
		var z = zj
		zj += seg
		if z < -2.9 or xsInKerbGap(z):
			continue
		# PORT: LOD - beyond the depth where the 0.04-deep joint is well under a pixel tall the strokes are invisible; stop there
		if 0.14 * scaleX * F_PROJ / (z + K_CAM) < 1.2:
			break
		if JOINT_MESH == null:
			_wmBegin()
			for s in [-1, 1]:
				var x = s * ROAD_HALF
				var xo = s * (ROAD_HALF + 0.14)
				quad([P(x, 0, 0), P(x, 0.14, 0), P(x, 0.14, 0.04), P(x, 0, 0.04)], 'rgba(60,58,54,0.55)')
				quad([P(x, 0.141, 0), P(xo, 0.141, 0), P(xo, 0.141, 0.04), P(x, 0.141, 0.04)], 'rgba(60,58,54,0.45)')
			JOINT_MESH = _wmEnd()
		ctx.drawWorldMesh(JOINT_MESH, 0.0, z)
	# building shadow on sidewalk (soft, along building base); none where a cross street interrupts the houses
	var bsegs = []
	for sg in xsBuildSegs(-2.9, zFar):
		bsegs.append_array(envSplit(sg[0], sg[1], 'city'))
	for bs in bsegs:
		var za = bs[0]
		var zb = bs[1]
		for s in [-1, 1]:
			var xb = s * (ROAD_HALF + SW_W)
			var xs = s * (ROAD_HALF + SW_W * 0.25)
			var x1 = sx(xb, 0)
			var x2 = sx(xs, 0)
			if CV.on:   # the horizontal gradient cannot follow the bend: three flat strips of decreasing darkness
				for q in 3:
					var xa = xb + (xs - xb) * q / 3.0
					var xe = xb + (xs - xb) * (q + 1) / 3.0
					quad([P(xa, 0.123, za), P(xe, 0.123, za), P(xe, 0.123, zb), P(xa, 0.123, zb)], 'rgba(0,0,0,' + to_fixed(0.24 - 0.08 * q, 2) + ')')
				continue
			var g = bldShadowGrad(s, x1, x2)   # one horizontal gradient per side and frame, shared by all segments
			quad([P(xb, 0.123, za), P(xs, 0.123, za), P(xs, 0.123, zb), P(xb, 0.123, zb)], g)
	xsKerbs() # rounded corners and cross street kerbs

# ---------- city buildings beside the sidewalks ----------
func hsh(n):
	var x = sin(n * 127.1 + 311.7) * 43758.5453
	return x - floor(x)
var BLD_COLORS = ['#f6b8c4', '#a8e0d0', '#fbe3b0', '#b9d8f4', '#f9c9a3', '#c8b8ec', '#fff1d6', '#9fd9e8', '#f7a8a0', '#d4ecb4', '#fde0e6', '#b5e4dc']   # PORT: pastel palette of the design mockups (was muted browns / greys)
var ROOF_COLORS = ['#e77f6a', '#5aa6b8', '#c96a80', '#6f7fb8']

func shade(hex, k):
	var n = hex.substr(1).hex_to_int()
	var r = mini(255, int(js_round(((n >> 16) & 255) * k)))
	var g = mini(255, int(js_round(((n >> 8) & 255) * k)))
	var b = mini(255, int(js_round((n & 255) * k)))
	return 'rgb(' + str(r) + ',' + str(g) + ',' + str(b) + ')'

const WIN_LOD_PX = 6
const BLD_GRAD_PX = 7   # css px: a ground-floor detail gradient shorter than this is drawn as its flat mean colour

# PORT: the JS arrow function `Q` inside drawBuilding is a member function
func _wbQ(fill, layer, pts):
	wbAdd(WB_FILL.find(fill, 0 if layer == 0 else 1), pts)

# PORT (performance): GDScript is much slower than the browser's JS, and the windows of the houses were ~90 % of all polygons of a
# frame. Everything that lies in the facade plane (x = xin: wall gradient, edge shading, plinth, windows, doors, shop windows) is
# therefore painted ONCE per house by the original drawing code below into a texture in facade coordinates (u = z - z0, v = h - y)
# and drawn every frame as a few perspective strips. The parts that stick out of the facade (front face, roof, eaves, cornice,
# awnings, canopies) are still drawn live as before.
var _fBake = false          # true while the facade texture is being painted: quad() / wbAdd() map P(x, y, z) -> (z - z0, h - y)
var _fZ0 = 0.0
var _fH = 0.0
var _fPpu = 48.0
var FACADE_CACHE = {}
var FACADE_ORDER = []
const FACADE_MAX = 48       # houses kept (2 textures each)
const FACADE_PPU = 48.0     # texture px per world unit of the near version; the far version is 4x smaller

func _fMap(v): return Vector2(v[2] - _fZ0, _fH - v[1])

func _facadeTex(b, far):
	var key = int(b.id)
	var e = FACADE_CACHE.get(key)
	if e == null:
		var w = maxi(1, ceili(b.len * FACADE_PPU))
		var hh = maxi(1, ceili(b.h * FACADE_PPU))
		var cv = make_canvas(w, hh)
		var c = cv.getContext("2d")
		c.setTransform(FACADE_PPU, 0, 0, FACADE_PPU, 0, 0)
		var main = ctx
		ctx = c
		_fBake = true; _fZ0 = b.z; _fH = b.h; _fPpu = FACADE_PPU
		_bldFacade(b, 1)
		_fBake = false
		ctx = main
		# far version: the near texture scaled down in two halving steps (no mipmaps on canvases)
		var half = make_canvas(maxi(1, w / 2), maxi(1, hh / 2))
		half.getContext("2d").drawImage(cv, 0, 0, half.width, half.height)
		var q = make_canvas(maxi(1, w / 4), maxi(1, hh / 4))
		q.getContext("2d").drawImage(half, 0, 0, q.width, q.height)
		e = [cv, q, half]
		FACADE_CACHE[key] = e
		FACADE_ORDER.append(key)
		while FACADE_ORDER.size() > FACADE_MAX:
			FACADE_CACHE.erase(FACADE_ORDER.pop_front())
	return e[1] if far else e[0]

# perspective strips of the baked facade (uniform in screen x: the strip edges are spaced evenly in 1 / depth)
func _drawFacade(b, xin):
	var z0 = b.z
	var z1 = b.z + b.len
	var zs = maxf(z0, NEAR - K_CAM + 0.02)
	if zs >= z1:
		return
	var pxu = scaleX * persp((zs + z1) / 2.0) * DPR
	var tex = _facadeTex(b, pxu < 16.0)
	var wpx = absf(sx(xin, zs) - sx(xin, z1))
	var n = clampi(ceili(wpx / 14.0), 1, 48)
	if CV.on:
		n = maxi(n, clampi(ceili((z1 - zs) / 1.5), 1, 48))
	var da = 1.0 / camDepth(zs)
	var db = 1.0 / camDepth(z1)
	var pts = PackedVector2Array()
	var uvs = PackedVector2Array()
	var idx = PackedInt32Array()
	pts.resize(2 * (n + 1))
	uvs.resize(2 * (n + 1))
	for k in n + 1:
		var z = 1.0 / (da + (db - da) * float(k) / n) - K_CAM
		if k == 0: z = zs
		elif k == n: z = z1
		var x = sx(xin, z)
		var u = (z - z0) / b.len
		pts[2 * k] = Vector2(x, projY(z, b.h))
		pts[2 * k + 1] = Vector2(x, projY(z, 0.0))
		uvs[2 * k] = Vector2(u, 0.0)
		uvs[2 * k + 1] = Vector2(u, 1.0)
		if k < n:
			var i = 2 * k
			idx.append_array([i, i + 2, i + 3, i, i + 3, i + 1])
	ctx.drawTriangles(tex, pts, uvs, idx)

func drawBuilding(b, side):
	var sw = ROAD_HALF + SW_W
	var xin = side * (sw - 0.001)
	_drawFacade(b, xin)
	if b.get("corner"):
		_bldRest(b, side)   # first house after a cross street: its side facade is drawn directly
	else:
		var bm = _bldMesh(b, side)
		ctx.drawWorldMesh(bm[0], 0.0, b.z - bm[1])

# PORT: everything of a house except the textured facade (front face, roof, cornice, awning) as a cached world mesh, see _wmBegin()
var BLD_MESH = {}
func _bldMesh(b, side):
	var bm = BLD_MESH.get(b.id)
	if bm == null:
		var b0 = cityBuilding(b.id, 0.0, false)
		_wmBegin()
		_bldRest(b0, side)
		bm = [_wmEnd(), b0.z]
		if BLD_MESH.size() > 120:
			var cur = floori(distance / 6.0)
			for key in BLD_MESH.keys():
				var row = (int(key) - 1000) >> 1
				if row < cur - 5 or row > cur + 40:
					_wmTrash.append(BLD_MESH[key][0])
					BLD_MESH.erase(key)
		BLD_MESH[b.id] = bm
	return bm

# the facade-plane part of the original drawBuilding (painted into the facade texture, see _facadeTex)
func _bldFacade(b, side):
	var sw = ROAD_HALF + SW_W
	var z0 = b.z
	var z1 = b.z + b.len
	var h = b.h
	var xin = side * (sw - 0.001)
	# facade with vertical gradient: darker near ground (ambient occlusion / dirt)
	var fg = ctx.createLinearGradient(0, 0, 0, h)
	fg.addColorStop(0, shade(b.col, 1.04))
	fg.addColorStop(0.75, b.col)
	fg.addColorStop(1, shade(b.col, 0.9))
	quad([P(xin, 0, z0), P(xin, h, z0), P(xin, h, z1), P(xin, 0, z1)], fg)
	# subtle vertical edge shading at building borders
	var edgeW = 0.12
	quad([P(xin, 0, z0), P(xin, h, z0), P(xin, h, z0 + edgeW), P(xin, 0, z0 + edgeW)], 'rgba(0,0,0,0.06)')
	quad([P(xin, 0, z1 - edgeW), P(xin, h, z1 - edgeW), P(xin, h, z1), P(xin, 0, z1)], 'rgba(0,0,0,0.04)')
	# plinth / ground floor base
	quad([P(xin, 0, z0), P(xin, 0.28, z0), P(xin, 0.28, z1), P(xin, 0, z1)], shade(b.col, 0.82))

	# windows with frames, sills, glass reflection: all panes of the building are collected per layer + colour and filled with ONE
	# beginPath / fill each (was one fill per pane piece: ~10 per near window, 20-40 windows per house)
	var floors = maxi(1, floori((h - 1.2) / 1.35))
	var cols = maxi(1, floori(b.len / 1.35))
	var stepZ = b.len / float(cols)
	for fl in floors:
		var y0 = 1.3 + fl * 1.35
		var wh = 0.95
		if y0 + wh > h - 0.35:
			break
		# floor ledge line
		_wbQ('rgba(255,255,255,0.5)', 0, [P(xin, y0 - 0.24, z0), P(xin, y0 - 0.15, z0), P(xin, y0 - 0.15, z1), P(xin, y0 - 0.24, z1)])
		for c in cols:
			var wz0 = z0 + c * stepZ + stepZ * 0.27
			var wz1 = z0 + (c + 1) * stepZ - stepZ * 0.27
			var rn = hsh(b.id * 13 + fl * 7 + c)
			var lit = rn > 0.82
			var fw = 0.08
			# outer frame / reveal
			_wbQ('#ffffff', 1, [P(xin, y0 - fw, wz0 - fw), P(xin, y0 + wh + fw, wz0 - fw), P(xin, y0 + wh + fw, wz1 + fw), P(xin, y0 - fw, wz1 + fw)])
			# glass (2-tone flat fill instead of per-window LinearGradient + geometric diagonal reflection without save/clip/restore)
			var ym = y0 + wh * 0.52
			if lit:
				_wbQ('#ffd76a', 2, [P(xin, y0, wz0), P(xin, y0 + wh, wz0), P(xin, y0 + wh, wz1), P(xin, y0, wz1)])
				_wbQ('#fff0b8', 3, [P(xin, ym, wz0), P(xin, y0 + wh, wz0), P(xin, y0 + wh, wz1), P(xin, ym, wz1)])
			else:
				_wbQ('#5ab4e6', 2, [P(xin, y0, wz0), P(xin, y0 + wh, wz0), P(xin, y0 + wh, wz1), P(xin, y0, wz1)])
				_wbQ('#9bdcf8', 3, [P(xin, ym, wz0), P(xin, y0 + wh, wz0), P(xin, y0 + wh, wz1), P(xin, ym, wz1)])
				var wm = (wz0 + wz1) / 2.0
				var b0 = maxf(wz0, wm - 0.16)
				var b1 = minf(wz1, wm - 0.05)
				var t0 = maxf(wz0, wm + 0.03)
				var t1 = minf(wz1, wm + 0.14)
				if b1 > b0 and t1 > t0:
					_wbQ('rgba(255,255,255,0.38)', 4, [P(xin, y0, b0), P(xin, y0 + wh, t0), P(xin, y0 + wh, t1), P(xin, y0, b1)])
			# mullion
			var wm2 = (wz0 + wz1) / 2.0
			_wbQ('#f4f8fb', 5, [P(xin, y0, wm2 - 0.015), P(xin, y0 + wh, wm2 - 0.015), P(xin, y0 + wh, wm2 + 0.015), P(xin, y0, wm2 + 0.015)])
			_wbQ('#f4f8fb', 5, [P(xin, y0 + wh * 0.62 - 0.012, wz0), P(xin, y0 + wh * 0.62 + 0.012, wz0), P(xin, y0 + wh * 0.62 + 0.012, wz1), P(xin, y0 + wh * 0.62 - 0.012, wz1)])
			# sill
			_wbQ('#f1ece2', 6, [P(xin, y0 - fw - 0.05, wz0 - fw - 0.04), P(xin, y0 - fw, wz0 - fw - 0.04), P(xin, y0 - fw, wz1 + fw + 0.04), P(xin, y0 - fw - 0.05, wz1 + fw + 0.04)])
			_wbQ('rgba(0,0,0,0.12)', 7, [P(xin, y0 - fw - 0.08, wz0 - fw - 0.04), P(xin, y0 - fw - 0.05, wz0 - fw - 0.04), P(xin, y0 - fw - 0.05, wz1 + fw + 0.04), P(xin, y0 - fw - 0.08, wz1 + fw + 0.04)])
	wbFlush()

	# ground floor
	var dz = z0 + b.len * 0.5
	if b.shop:
		# shopfront with frame
		quad([P(xin, 0.28, z0 + 0.3), P(xin, 1.12, z0 + 0.3), P(xin, 1.12, z1 - 0.3), P(xin, 0.28, z1 - 0.3)], '#ffffff')
		var sg = ctx.createLinearGradient(0, h - 1.05, 0, h - 0.34)
		sg.addColorStop(0, '#c9eeff')
		sg.addColorStop(0.5, '#86d0f4')
		sg.addColorStop(1, '#58b4e4')
		quad([P(xin, 0.34, z0 + 0.38), P(xin, 1.05, z0 + 0.38), P(xin, 1.05, z1 - 0.38), P(xin, 0.34, z1 - 0.38)], sg)
		# reflections
		ctx.save()
		ctx.globalAlpha = 0.18
		quad([P(xin, 0.34, dz - 0.5), P(xin, 1.05, dz - 0.1), P(xin, 1.05, dz + 0.05), P(xin, 0.34, dz - 0.35)], '#ffffff')
		ctx.restore()
	else:
		# door with frame and step
		quad([P(xin, 0.12, dz - 0.42), P(xin, 1.02, dz - 0.42), P(xin, 1.02, dz + 0.42), P(xin, 0.12, dz + 0.42)], '#d9d3c6')
		var dg = ctx.createLinearGradient(0, h - 0.98, 0, h - 0.12)
		dg.addColorStop(0, shade(b.door, 1.15))
		dg.addColorStop(1, shade(b.door, 0.8))
		quad([P(xin, 0.12, dz - 0.34), P(xin, 0.98, dz - 0.34), P(xin, 0.98, dz + 0.34), P(xin, 0.12, dz + 0.34)], dg)
		quad([P(xin, 0.52, dz - 0.26), P(xin, 0.9, dz - 0.26), P(xin, 0.9, dz + 0.26), P(xin, 0.52, dz + 0.26)], 'rgba(180,200,215,0.55)')
		if b.len > 3.5:
			for wp in [[z0 + 0.4, dz - 0.75], [dz + 0.75, z1 - 0.4]]:
				var wa = wp[0]
				var wb = wp[1]
				if wb - wa < 0.3:
					continue
				quad([P(xin, 0.38, wa - 0.04), P(xin, 1.0, wa - 0.04), P(xin, 1.0, wb + 0.04), P(xin, 0.38, wb + 0.04)], '#ffffff')
				var wg = ctx.createLinearGradient(0, h - 0.96, 0, h - 0.42)
				wg.addColorStop(0, '#a8e1fb')
				wg.addColorStop(1, '#5ab4e6')
				quad([P(xin, 0.42, wa), P(xin, 0.96, wa), P(xin, 0.96, wb), P(xin, 0.42, wb)], wg)

# the parts of the original drawBuilding that stick out of the facade plane (drawn live every frame)
func _bldRest(b, side):
	var sw = ROAD_HALF + SW_W
	var xf = side * sw
	var xb = side * (sw + b.depth)
	var z0 = b.z
	var z1 = b.z + b.len
	var h = b.h
	var xin = side * (sw - 0.001)
	# front face (toward camera)
	if z0 + K_CAM > NEAR:
		quad([P(xf, 0, z0), P(xb, 0, z0), P(xb, h, z0), P(xf, h, z0)], shade(b.col, 0.78))
		if b.get("corner"):
			xsCornerFace(b, side) # side facade of the first house after a cross street
	# roof
	if b.pitched:
		var rh = b.roofH
		var xm = side * (sw + b.depth / 2.0)
		var rg = ctx.createLinearGradient(0, projY((z0 + z1) / 2.0, h + rh), 0, projY((z0 + z1) / 2.0, h))
		rg.addColorStop(0, shade(b.roof, 1.1))
		rg.addColorStop(1, shade(b.roof, 0.8))
		if _wmOn:   # PORT: the vertical screen gradient is a gradient over the height of the roof: per-vertex colours
			var cLo = Ctx2D.parse_color(shade(b.roof, 0.8))
			var cHi = Ctx2D.parse_color(shade(b.roof, 1.1))
			_wmAddCols([P(xin, h, z0), P(xm, h + rh, z0), P(xm, h + rh, z1), P(xin, h, z1)], [cLo, cHi, cHi, cLo])
		else:
			quad([P(xin, h, z0), P(xm, h + rh, z0), P(xm, h + rh, z1), P(xin, h, z1)], rg)
		quad([P(xm, h + rh, z0), P(side * (sw + b.depth), h, z0), P(side * (sw + b.depth), h, z1), P(xm, h + rh, z1)], shade(b.roof, 0.8))
		if _wmOn:
			_wmAdd([P(xf, h, z0 - 0.001), P(xm, h + rh, z0 - 0.001), P(xb, h, z0 - 0.001)], shade(b.col, 0.66))
		elif z0 + K_CAM > NEAR:
			ctx.beginPath()
			if pathWorld(ctx, [P(xf, h, z0 - 0.001), P(xm, h + rh, z0 - 0.001), P(xb, h, z0 - 0.001)]):
				ctx.fillStyle = shade(b.col, 0.66)
				ctx.fill()
		# eaves
		var xe = side * (sw - 0.12)
		quad([P(xe, h - 0.06, z0 - 0.05), P(xin, h + 0.04, z0 - 0.05), P(xin, h + 0.04, z1 + 0.05), P(xe, h - 0.06, z1 + 0.05)], shade(b.roof, 0.6))
	else:
		quad([P(xf, h, z0), P(xb, h, z0), P(xb, h, z1), P(xf, h, z1)], shade(b.col, 0.6))
		# cornice / parapet with ledge
		var xl = side * (sw - 0.14)
		quad([P(xl, h - 0.18, z0), P(xl, h + 0.02, z0), P(xl, h + 0.02, z1), P(xl, h - 0.18, z1)], shade(b.col, 0.86))
		quad([P(xl, h - 0.22, z0), P(xl, h - 0.18, z0), P(xl, h - 0.18, z1), P(xl, h - 0.22, z1)], 'rgba(0,0,0,0.28)')
		quad([P(xl, h + 0.0, z0), P(xl, h + 0.02, z0), P(xl, h + 0.02, z1), P(xl, h + 0.0, z1)], 'rgba(255,255,255,0.25)')
	var dz = z0 + b.len * 0.5
	if b.shop:
		# awning with stripes
		var xa = side * (sw - 0.45)
		var aw = '#f5b400' if int(b.id) % 2 else '#19b8a6'
		quad([P(xa, 1.12, z0 + 0.25), P(xin, 1.36, z0 + 0.25), P(xin, 1.36, z1 - 0.25), P(xa, 1.12, z1 - 0.25)], aw)
		var n = maxi(2, floori(b.len / 0.6))
		for i in range(0, n, 2):
			var za = z0 + 0.25 + (z1 - z0 - 0.5) * i / float(n)
			var zb2 = z0 + 0.25 + (z1 - z0 - 0.5) * (i + 1) / float(n)
			quad([P(xa, 1.12, za), P(xin, 1.36, za), P(xin, 1.36, zb2), P(xa, 1.12, zb2)], '#e8e2d4')
		quad([P(xa, 1.02, z0 + 0.25), P(xa, 1.12, z0 + 0.25), P(xa, 1.12, z1 - 0.25), P(xa, 1.02, z1 - 0.25)], shade(aw, 0.8))
	else:
		# canopy above door
		var xc = side * (sw - 0.3)
		quad([P(xc, 1.08, dz - 0.55), P(xin, 1.14, dz - 0.55), P(xin, 1.14, dz + 0.55), P(xc, 1.08, dz + 0.55)], '#4a4642')

func drawLamp(x, z):
	if nearD(x, 3.4, z) < 0:
		return
	var p = persp(z)
	var u = scaleX * p
	var bx = sx(x, z)
	var yb = projY(z, 0.12)
	var yt = projY(z, 3.4)
	softShadow(x, z, 0.25, 0.1, 0.35)
	# base
	ctx.fillStyle = '#2b2f33'
	ctx.fillRect(bx - 0.08 * u, yb - 0.25 * f * p, 0.16 * u, 0.25 * f * p)
	# pole with slight taper and highlight
	var g = ctx.createLinearGradient(bx - 0.05 * u, 0, bx + 0.05 * u, 0)
	g.addColorStop(0, '#1d2124')
	g.addColorStop(0.45, '#555c62')
	g.addColorStop(1, '#23282b')
	ctx.fillStyle = g
	ctx.beginPath()
	ctx.moveTo(bx - 0.045 * u, yb - 0.2 * f * p)
	ctx.lineTo(bx + 0.045 * u, yb - 0.2 * f * p)
	ctx.lineTo(bx + 0.03 * u, yt)
	ctx.lineTo(bx - 0.03 * u, yt)
	ctx.closePath()
	ctx.fill()
	# curved arm toward the road
	var inward = -1 if x > 0 else 1
	ctx.strokeStyle = '#2c3135'
	ctx.lineWidth = maxf(1.0, 0.045 * u)
	ctx.beginPath()
	ctx.moveTo(bx, yt + 0.05 * f * p)
	ctx.quadraticCurveTo(bx + inward * 0.1 * u, yt - 0.25 * f * p, bx + inward * 0.55 * u, yt - 0.2 * f * p)
	ctx.stroke()
	# lamp head
	var hx = bx + inward * 0.58 * u
	var hy = yt - 0.17 * f * p
	ctx.fillStyle = '#30363a'
	ctx.beginPath()
	ctx.ellipse(hx, hy, 0.16 * u, 0.06 * f * p, 0, PI, 0)
	ctx.fill()
	ctx.fillStyle = '#fff4c8'
	ctx.beginPath()
	ctx.ellipse(hx, hy + 0.01 * f * p, 0.12 * u, 0.035 * f * p, 0, 0, PI)
	ctx.fill()

# ---------- Pre-rendered street trees (3 species) ----------
# Sprites are generated once into offscreen canvases; each tree is then a single drawImage.
# Sprite units: logical canvas TREE_W x TREE_H px, trunk base at (TREE_BX, TREE_BY).
# TREE_PXW logical px correspond to 1 world unit.
const TREE_W = 240
const TREE_H = 420
const TREE_BX = 120
const TREE_BY = 392
const TREE_PXW = 116
const TREE_SS = 2 # supersampling of the stored sprite
var TREE_SPRITES = null

# Math.imul on uint32 values (result as uint32); split so no product exceeds 2^48
func _imul32(a, b):
	return (a * (b & 0xFFFF) + (((a * (b >> 16)) & 0xFFFF) << 16)) & 0xFFFFFFFF

# PORT: returns a Callable (call it with rng.call()); its state lives in a one-element Array (lambdas capture by value)
func treeRng(seed_):
	var s = [(seed_ * 2654435761) & 0xFFFFFFFF]
	return func():
		s[0] = (s[0] + 0x6D2B79F5) & 0xFFFFFFFF
		var t = s[0]
		t = _imul32(t ^ (t >> 15), t | 1)
		t = t ^ ((t + _imul32(t ^ (t >> 7), t | 61)) & 0xFFFFFFFF)
		return float((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0

func treeRGB(c, a):
	return 'rgba(' + js_str(c[0]) + ',' + js_str(c[1]) + ',' + js_str(c[2]) + ',' + js_str(a) + ')'

func treeMix(a, b, t):
	return [js_round(a[0] + (b[0] - a[0]) * t), js_round(a[1] + (b[1] - a[1]) * t), js_round(a[2] + (b[2] - a[2]) * t)]

# irregular closed outline (leafy edge) around an ellipse
func treeBlobPath(c, cx, cy, rx, ry, rng, irr):
	var n = 40
	var ph = [rng.call() * 6.28, rng.call() * 6.28, rng.call() * 6.28]
	c.beginPath()
	for i in n + 1:
		var a = float(i) / n * PI * 2
		var k = 1 + irr * (0.55 * sin(3 * a + ph[0]) + 0.3 * sin(5 * a + ph[1]) + 0.18 * sin(9 * a + ph[2]))
		var x = cx + cos(a) * rx * k
		var y = cy + sin(a) * ry * k
		if i == 0:
			c.moveTo(x, y)
		else:
			c.lineTo(x, y)
	c.closePath()

# one leafy lobe: dark mass, mid tone, leaf dabs lit from upper left
func treeLobe(c, cx, cy, rx, ry, pal, rng, dabs):
	treeBlobPath(c, cx, cy + ry * 0.06, rx, ry, rng, 0.10)
	c.fillStyle = treeRGB(pal.dark, 1)
	c.fill()
	treeBlobPath(c, cx - rx * 0.04, cy - ry * 0.06, rx * 0.93, ry * 0.92, rng, 0.10)
	c.fillStyle = treeRGB(pal.mid, 1)
	c.fill()
	for i in dabs:
		var a = rng.call() * PI * 2
		var d = sqrt(rng.call()) * 0.9
		var x = cx + cos(a) * rx * d
		var y = cy + sin(a) * ry * d
		var lit = -cos(a) * d * 0.45 - sin(a) * d * 0.6 + (rng.call() - 0.5) * 0.5
		var col
		if lit > 0.28:
			col = pal.light
		elif lit > 0.02:
			col = treeMix(pal.mid, pal.light, 0.45)
		elif lit > -0.3:
			col = pal.mid
		else:
			col = treeMix(pal.mid, pal.dark, 0.7)
		var r = rx * (0.09 + rng.call() * 0.11)
		treeBlobPath(c, x, y, r, r * (0.7 + rng.call() * 0.3), rng, 0.3)
		c.fillStyle = treeRGB(col, 0.9)
		c.fill()

func treeTrunk(c, topY, baseW, topW, lean, cols, branches):
	var bx = TREE_BX
	var by = TREE_BY
	var h = by - topY
	var steps = 20
	var L = []
	var R = []
	for i in steps + 1:
		var t = float(i) / steps
		var y = by - h * t
		var w = baseW + (topW - baseW) * t
		if t < 0.12:
			w += baseW * 0.45 * (1 - t / 0.12) # root flare
		var cx = bx + lean * t * t * 14
		L.append([cx - w / 2.0, y])
		R.append([cx + w / 2.0, y])
	for br in branches: # branches first, partly hidden by the crown
		c.strokeStyle = treeRGB(cols[1], 1)
		c.lineWidth = br[4]
		c.lineCap = 'round'
		c.beginPath()
		c.moveTo(br[0], br[1])
		c.quadraticCurveTo((br[0] + br[2]) / 2.0, br[1] - 4, br[2], br[3])
		c.stroke()
	c.beginPath()
	for i in L.size():
		var p = L[i]
		if i:
			c.lineTo(p[0], p[1])
		else:
			c.moveTo(p[0], p[1])
	for i in range(R.size() - 1, -1, -1):
		c.lineTo(R[i][0], R[i][1])
	c.closePath()
	var g = c.createLinearGradient(bx - baseW * 0.7, 0, bx + baseW * 0.7, 0)
	g.addColorStop(0, treeRGB(cols[0], 1))
	g.addColorStop(0.32, treeRGB(cols[2], 1))
	g.addColorStop(0.55, treeRGB(cols[1], 1))
	g.addColorStop(1, treeRGB(cols[0], 1))
	c.fillStyle = g
	c.fill()
	# bark: short vertical cracks
	c.lineWidth = 1.1
	for k in 9:
		var t0 = 0.04 + (k % 5) * 0.17 + (0.08 if k > 4 else 0.0)
		var y0 = by - h * t0
		var y1 = y0 - h * (0.07 + (k % 3) * 0.03)
		var cx = bx + lean * t0 * t0 * 14 + ((k * 37) % 11 - 5) * baseW * 0.09
		c.strokeStyle = treeRGB(cols[2] if k % 3 == 0 else cols[0], 0.55)
		c.beginPath()
		c.moveTo(cx, y0)
		c.lineTo(cx + 0.8, y1)
		c.stroke()

func makeTreeSprite(variant):
	var cv = make_canvas(TREE_W * TREE_SS, TREE_H * TREE_SS)
	var c = cv.getContext('2d')
	c.scale(TREE_SS, TREE_SS)
	var rng = treeRng(17 + variant * 101)
	var bx = TREE_BX
	var by = TREE_BY
	# soft ground shadow, cast toward lower right
	c.save()
	c.translate(bx + 14, by + 4)
	c.scale(1, 0.24)
	var sg = c.createRadialGradient(0, 0, 0, 0, 0, 92)
	sg.addColorStop(0, 'rgba(10,14,8,0.42)')
	sg.addColorStop(0.6, 'rgba(10,14,8,0.22)')
	sg.addColorStop(1, 'rgba(10,14,8,0)')
	c.fillStyle = sg
	c.beginPath()
	c.arc(0, 0, 92, 0, PI * 2)
	c.fill()
	c.restore()
	# tree pit
	c.fillStyle = '#5b5147'
	c.beginPath()
	c.ellipse(bx, by, 30, 7, 0, 0, PI * 2)
	c.fill()
	c.strokeStyle = 'rgba(150,146,138,0.9)'
	c.lineWidth = 2.2
	c.beginPath()
	c.ellipse(bx, by, 31, 7.6, 0, 0, PI * 2)
	c.stroke()

	# PORT (restyle): cartoon palm trees as in the design mockups (three variants: lean / height), instead of the city trees
	var lean = [-16.0, 12.0, 26.0][variant]
	var topY = [118.0, 92.0, 140.0][variant]
	var tx = bx + lean
	var n = 13
	for i in n:
		var ta = i / float(n)
		var tb = (i + 1) / float(n)
		var xa = bx + lean * ta * ta
		var xb = bx + lean * tb * tb
		var ya = by + (topY - by) * ta
		var yb = by + (topY - by) * tb - 1.5
		var wa = 12.0 - 5.5 * ta
		var wb2 = 12.0 - 5.5 * tb
		c.fillStyle = '#c99763' if i % 2 == 0 else '#b3814f'
		c.beginPath(); c.moveTo(xa - wa, ya); c.lineTo(xa + wa, ya); c.lineTo(xb + wb2, yb); c.lineTo(xb - wb2, yb); c.closePath(); c.fill()
		c.fillStyle = 'rgba(255,236,190,0.35)'
		c.beginPath(); c.moveTo(xa - wa, ya); c.lineTo(xa - wa * 0.35, ya); c.lineTo(xb - wb2 * 0.35, yb); c.lineTo(xb - wb2, yb); c.closePath(); c.fill()
	# fronds: back row dark, front row light, each a curved drooping leaf
	for layer in 2:
		var cnt = 7 if layer == 0 else 6
		for k in cnt:
			var ang = -PI / 2.0 + (k - (cnt - 1) / 2.0) * (0.58 if layer == 0 else 0.62) + (rng.call() - 0.5) * 0.12
			var ln = (104.0 if layer == 0 else 92.0) * (0.9 + 0.2 * rng.call())
			var ex = tx + cos(ang) * ln
			var ey = topY + sin(ang) * ln * 0.5 + 44.0 * absf(cos(ang)) * absf(cos(ang)) + (6.0 if layer == 1 else 0.0)
			var mx = tx + cos(ang) * ln * 0.55
			var my = topY + sin(ang) * ln * 0.75 - 6.0
			c.fillStyle = '#2f9e5b' if layer == 0 else '#4bc56f'
			c.beginPath(); c.moveTo(tx, topY); c.quadraticCurveTo(mx, my - 15.0, ex, ey); c.quadraticCurveTo(mx, my + 13.0, tx, topY); c.closePath(); c.fill()
			if layer == 1:
				c.strokeStyle = 'rgba(190,245,160,0.8)'
				c.lineWidth = 2.0
				c.beginPath(); c.moveTo(tx, topY); c.quadraticCurveTo(mx, my - 3.0, ex, ey); c.stroke()
	for cc in [[-7.0, 7.0], [6.0, 9.0], [0.0, 13.0]]:
		c.fillStyle = '#8a5a34'
		c.beginPath(); c.arc(tx + cc[0], topY + cc[1], 6.0, 0, PI * 2); c.fill()
	return cv

func ensureTreeSprites():
	if TREE_SPRITES:
		return
	TREE_SPRITES = [makeTreeSprite(0), makeTreeSprite(1), makeTreeSprite(2)]

func drawTree(x, z, seed_):
	if nearD(x, 3.0, z) < 0:
		return
	ensureTreeSprites()
	var p = persp(z)
	var u = scaleX * p
	var bx = sx(x, z)
	var yb = projY(z, 0.12)
	# species, size and mirroring vary per tree, but stay fixed for a given tree
	var v = mini(2, floori(hsh(seed_ * 5 + 1) * 3))
	var k = (0.93 + 0.11 * hsh(seed_ * 9 + 2)) * u / TREE_PXW # max crown half-width 0.681 * 1.04 = 0.71 world
	var spr = TREE_SPRITES[v]
	if hsh(seed_ * 13 + 3) > 0.5:
		ctx.save()
		ctx.translate(bx, yb)
		ctx.scale(-k, k)
		ctx.drawImage(spr, -TREE_BX, -TREE_BY, TREE_W, TREE_H)
		ctx.restore()
	else:
		ctx.drawImage(spr, bx - TREE_BX * k, yb - TREE_BY * k, TREE_W * k, TREE_H * k)

# height of a house: some roofs stay below the camera, taller houses rise above the horizon; at a blind bend (curve.js) all houses are tall
func cityH(id):
	return 8.8 + hsh(id * 5) * 5.5 if cvTall(int(id - 1000) >> 1) else 4.5 + hsh(id * 5) * 7.5
# one house of the street; the same id always gives the same house (also used by the far LOD in horizon.js)
func cityBuilding(id, z, corner = false):
	var len_ = 6.0 - 0.15 - hsh(id * 3) * 0.9
	var h = cityH(id)
	return {
		"id": id, "z": z + hsh(id * 7) * 0.3, "len": len_, "h": h,
		"depth": 5 if corner else 3 + hsh(id * 11) * 2, # houses at a cross street are full depth so their side face reaches the frontage wall
		"col": BLD_COLORS[floori(hsh(id * 17) * BLD_COLORS.size())],
		"roof": ROOF_COLORS[floori(hsh(id * 19) * ROOF_COLORS.size())],
		"pitched": hsh(id * 23) > 0.55 and h < 7.5,
		"roofH": 0.8 + hsh(id * 29) * 0.6,
		"shop": hsh(id * 31) > 0.6,
		"door": ['#5a3420', '#2f4f6f', '#7a2e2e', '#3b5d3a'][floori(hsh(id * 37) * 4)],
		"corner": not not corner
	}

func drawCity():
	var zFar = DRAW_DIST + 10
	hzBeforeCity() # horizon hook: far backdrop / far LOD, drawn behind every detailed house
	var period = 6.0
	var first = floori((distance - 4) / period)
	var items = []
	var i = first - 1
	while true:
		i += 1
		var z = i * period - distance
		if z > zFar:
			break
		if xsGapRow(i):
			continue # cross street: no houses, trees or lamps here
		if envOfRow(i) == 'market':   # farmers' market (market.js): old-town backdrop + two stalls per side and row
			if not MK.bunting:
				mkNeed()
			for side in [-1, 1]:
				if z + 6 < -3:
					continue
				items.append({"z": z + 6, "kind": 'mb', "i": i, "side": side, "zz": z})
				for k in 2:
					items.append({"z": z + k * 3, "kind": 'ms', "st": mkStall(i, k, side), "side": side, "zz": z + k * 3})
			continue
		for side in [-1, 1]:
			var id = i * 2 + (1 if side > 0 else 0) + 1000
			var b = cityBuilding(id, z, xsGapRow(i - 1))
			if b.z + b.len < -3:
				continue
			items.append({"z": b.z, "kind": 'b', "b": b, "side": side})
	xsCityItems(items, zFar) # intersection: frontage wall, parked cars / tram
	# PORT: JS sort is stable; GDScript sort_custom is not -> tiebreak on the insertion index "_o"
	for n in items.size():
		items[n]["_o"] = n
	items.sort_custom(func(a, c): return a.z > c.z or (a.z == c.z and a._o < c._o))
	for it in items:
		if it.kind == 'b':
			drawBuilding(it.b, it.side)
		elif it.kind == 'ms':
			mkDrawStall(it.st, it.zz, it.side)
		elif it.kind == 'mb':
			mkBackdrop(it.i, it.side, it.zz)
		else:
			it.fn.call()
	# Lamps and trees are not drawn here: they stand in the sidewalk "lane" and are obstacles, so render()
	# depth-sorts them with the other obstacles and the rider (always in front of the facades).
	xsAfterCity() # traffic lights on the corners

# ---------- Sidewalk furniture (obstacles in the sidewalk lanes) ----------
# One slot per house row (6 units), in the middle of the row. Every second row has a lamp, the sides alternate,
# so each sidewalk has a lamp every 24 units. Some of the rows in between have one tree on one side.
# No furniture in the rows of a cross street. Everything is derived from the row index, so it never changes.
const SW_PERIOD = 6.0
func swLampSide(i):            # 0 = no lamp in this row
	i = int(i)
	if diff().get("crossing") and xsGapRow(i + 1):
		return 0
	return 0 if (i & 1) else (1 if ((i >> 1) & 1) else -1)
func swTreeSide(i):
	i = int(i)
	if not (i & 1) or (diff().get("crossing") and xsGapRow(i + 1)):
		return 0
	var h = hsh(i * 41 + 7)
	return -1 if h < 0.17 else (1 if h < 0.34 else 0)
func swTreeHere(i, side):
	return swTreeSide(i) == side
# furniture whose z (relative to the rider) lies in [z0, z1]
func sidewalkItems(z0, z1):
	var out = []
	var first = floori((distance + z0 - 3) / SW_PERIOD)
	var last = floori((distance + z1 - 3) / SW_PERIOD) + 1
	for i in range(first, last + 1):
		if xsGapRow(i):
			continue
		var z = i * SW_PERIOD + 3 - distance
		if z < z0 or z > z1:
			continue
		var ls = swLampSide(i)
		var ts = swTreeSide(i)
		if ls:
			out.append({"type": 'lamp', "side": ls, "x": ls * SIDE_X, "z": z})
		if ts:
			out.append({"type": 'tree', "side": ts, "x": ts * SIDE_X, "z": z, "seed": i * 2 + (1 if ts > 0 else 0) + 1000})
	return out
func swBlocked(side, z, margin):
	return sidewalkItems(z - margin, z + margin).any(func(it): return it.side == side)
func drawSidewalkItem(it):
	if it.type == 'lamp':
		drawLamp(it.x, it.z)
	else:
		drawTree(it.x, it.z, it.seed)


# ===================== horizon.js =====================

# ---------- Horizon: how the far end of the street is closed ----------
# The city is only built up to DRAW_DIST + 10 (80 world units). Beyond that the road, the sidewalks and the
# house rows simply stop, and a grey strip of backdrop plus the skyline show through at the vanishing point.
# Hooks (called from world.js / hud.js): HZ_FAR, HZ_TEX_FAR, hzGroundFar, hzBeforeCity, hzAfterCity.
# Variant: B

var HZ_TEX_FAR = DRAW_DIST + 10 # textured ground / detailed houses stop here (as before)
const HZ_FAR = 900                # flat road / sidewalks / ground continue almost to the horizon
const HZ_CITY_FAR = 330           # far LOD houses are built up to here

var HZ_HAZE_RGB = [216, 241, 255] # sky colour at the horizon (see drawBackground)

# ----- flat ground beyond the textured range -----
func hzMixRGB(a, b, k):
	return [js_round(a[0] + (b[0] - a[0]) * k), js_round(a[1] + (b[1] - a[1]) * k), js_round(a[2] + (b[2] - a[2]) * k)]
var _hzRGBMemo = {}
func hzRGB(c):
	# PORT: memoised (the same few colours every frame)
	var key = Vector3(c[0], c[1], c[2])
	var s = _hzRGBMemo.get(key)
	if s == null:
		s = 'rgb(' + js_str(c[0]) + ',' + js_str(c[1]) + ',' + js_str(c[2]) + ')'
		_hzRGBMemo[key] = s
	return s
func hzHex(hex):
	var n = hex.substr(1).hex_to_int()
	return [(n >> 16) & 255, (n >> 8) & 255, n & 255]
# PORT: world meshes. Static street geometry is captured once in street coordinates into a mesh (Ctx2D.make_world_mesh) and then
# drawn every frame by the GPU, which does the projection (same formulas as sx / projY). While _wmOn is set, hzPoly() captures.
var _wmOn = false
var _wmTrash = []     # meshes to free at the start of the next frame (this frame's draw commands may still use them)
var _wmStep = 0.75   # length of the pieces a long quad is cut into
var _wmP = PackedVector2Array()
var _wmU = PackedVector2Array()
var _wmC = PackedColorArray()
var _wmI = PackedInt32Array()
func _wmBegin():
	_wmP.clear(); _wmU.clear(); _wmC.clear(); _wmI.clear()
	_wmOn = true
func _wmAdd(pts, fill):
	var col = Ctx2D.parse_color(fill)
	var cols = []
	cols.resize(pts.size())
	cols.fill(col)
	_wmAddCols(pts, cols)
# convex polygon with one colour per vertex. A quad that runs along the street ([a, b] at one z, [b', a'] at another) is cut into
# short pieces so it follows a bend (as cvSubdiv does on the CPU).
func _wmAddCols(pts, cols):
	if pts.size() == 4 and pts[0][2] == pts[1][2] and pts[2][2] == pts[3][2] and absf(pts[2][2] - pts[0][2]) >= 1.5:
		var n = int(ceil(absf(pts[2][2] - pts[0][2]) / _wmStep))
		var zmaxq = maxf(pts[0][2], pts[2][2])
		var base0 = _wmP.size()
		for j in n + 1:
			var t = j / float(n)
			for e in 2:
				var a = pts[e]
				var b = pts[3 - e]
				_wmP.append(Vector2(a[0] + (b[0] - a[0]) * t, a[2] + (b[2] - a[2]) * t))
				_wmU.append(Vector2(a[1] + (b[1] - a[1]) * t, zmaxq))
				_wmC.append(cols[e].lerp(cols[3 - e], t))
		for j in n:
			var o = base0 + j * 2
			_wmI.append(o); _wmI.append(o + 1); _wmI.append(o + 3)
			_wmI.append(o); _wmI.append(o + 3); _wmI.append(o + 2)
		return
	var base = _wmP.size()
	var zmax = -1e9
	for v in pts:
		zmax = maxf(zmax, v[2])
	for k in pts.size():
		var v = pts[k]
		_wmP.append(Vector2(v[0], v[2]))
		_wmU.append(Vector2(v[1], zmax))
		_wmC.append(cols[k])
	for j in range(1, pts.size() - 1):
		_wmI.append(base); _wmI.append(base + j); _wmI.append(base + j + 1)
func _wmEnd():
	_wmOn = false
	return Ctx2D.make_world_mesh(_wmP, _wmU, _wmC, _wmI)

# the two far LOD houses of row i as one mesh (z relative to the start of the row); built once per row, freed when far behind
var HZ_ROWS = {}
func hzRowMesh(i):
	var m = HZ_ROWS.get(i)
	if m == null:
		_wmBegin()
		for side in [-1, 1]:
			var id = i * 2 + (1 if side > 0 else 0) + 1000
			hzDrawFarBuilding(cityBuilding(id, 0.0, xsGapRow(i - 1)), side, 0)
		m = _wmEnd()
		if HZ_ROWS.size() > 200:
			var cur = floori(distance / 6.0)
			for key in HZ_ROWS.keys():
				if key < cur - 5 or key > cur + 80:
					_wmTrash.append(HZ_ROWS[key])
					HZ_ROWS.erase(key)
		HZ_ROWS[i] = m
	return m

func hzPoly(c, pts, fill):
	if _wmOn:
		_wmAdd(pts, fill)
		return
	c.beginPath()
	var buf = projPoly(pts)   # PORT: fast path, same result as pathWorld + fill
	if buf.size() < 3:
		return
	c.fillStyle = fill
	c.fillPoly(buf, c.fillStyle)

# PORT: the nested JS function grad() of hzGroundFar is a member function with its captured values as parameters
func _hz_grad(c, yNear, yFar, k1, rgb):
	var g = c.createLinearGradient(0, yNear, 0, yFar)
	g.addColorStop(0, hzRGB(rgb))
	g.addColorStop(1, hzRGB(hzMixRGB(rgb, HZ_HAZE_RGB, k1)))
	return g

func hzGroundFar(c, z0):
	# average colours of the textures, fading towards the haze colour at the horizon (aerial perspective)
	var yNear = projY(z0, 0)
	var yFar = horizonY
	var k1 = 0
	var sw = ROAD_HALF + SW_W
	hzPoly(c, [P(-ROAD_HALF, 0, z0), P(ROAD_HALF, 0, z0), P(ROAD_HALF, 0, HZ_FAR), P(-ROAD_HALF, 0, HZ_FAR)], _hz_grad(c, yNear, yFar, k1, [90, 95, 125]))
	for s in [-1, 1]:
		hzPoly(c, [P(s * ROAD_HALF, 0.12, z0), P(s * sw, 0.12, z0), P(s * sw, 0.12, HZ_FAR), P(s * ROAD_HALF, 0.12, HZ_FAR)], _hz_grad(c, yNear, yFar, k1, [236, 210, 204]))

# ----- far LOD houses and trees: flat shapes only, no windows, no gradients -----
var HZ_BLD_RGB = []
var HZ_ROOF_RGB = []
func _init_horizon():
	HZ_BLD_RGB = BLD_COLORS.map(hzHex)
	HZ_ROOF_RGB = ROOF_COLORS.map(hzHex)

func hzDrawFarBuilding(b, side, k):
	var sw = ROAD_HALF + SW_W
	var xin = side * (sw - 0.001)
	var xf = side * sw
	var xb = side * (sw + b.depth)
	var z0 = b.z
	var z1 = b.z + b.len
	var h = b.h
	var base = HZ_BLD_RGB[BLD_COLORS.find(b.col)]
	var col = hzMixRGB(base, HZ_HAZE_RGB, k)
	var dark = hzMixRGB([base[0] * 0.78, base[1] * 0.78, base[2] * 0.78], HZ_HAZE_RGB, k)
	hzPoly(ctx, [P(xin, 0, z0), P(xin, h, z0), P(xin, h, z1), P(xin, 0, z1)], hzRGB(col))
	# the rows of windows, averaged into one darker band
	hzPoly(ctx, [P(xin, 1.2, z0), P(xin, h - 0.4, z0), P(xin, h - 0.4, z1), P(xin, 1.2, z1)], 'rgba(70,160,225,' + to_fixed(0.26 * (1 - k * 0.7), 2) + ')')
	hzPoly(ctx, [P(xf, 0, z0), P(xb, 0, z0), P(xb, h, z0), P(xf, h, z0)], hzRGB(dark))
	if b.pitched:
		var rc = hzMixRGB(HZ_ROOF_RGB[ROOF_COLORS.find(b.roof)], HZ_HAZE_RGB, k)
		var xm = side * (sw + b.depth / 2.0)
		hzPoly(ctx, [P(xin, h, z0), P(xm, h + b.roofH, z0), P(xm, h + b.roofH, z1), P(xin, h, z1)], hzRGB(rc))
	else:
		hzPoly(ctx, [P(xf, h, z0), P(xb, h, z0), P(xb, h, z1), P(xf, h, z1)], hzRGB(hzMixRGB([base[0] * 0.6, base[1] * 0.6, base[2] * 0.6], HZ_HAZE_RGB, k)))

func hzDrawFarTree(x, z, k):
	if nearD(x, 3.0, z) < 0:
		return
	var u = scaleX * persp(z)
	var bx = sx(x, z)
	var yb = projY(z, 0.12)
	ctx.fillStyle = hzRGB(hzMixRGB([74, 52, 34], HZ_HAZE_RGB, k))
	ctx.fillRect(bx - 0.06 * u, projY(z, 1.7), 0.12 * u, yb - projY(z, 1.7))
	ctx.fillStyle = hzRGB(hzMixRGB([72, 120, 54], HZ_HAZE_RGB, k))
	ctx.beginPath()
	ctx.ellipse(bx, projY(z, 2.5), 0.66 * u, 0.9 * u, 0, 0, PI * 2)
	ctx.fill()

func hzFarCity():
	var period = 6.0
	var iNear = floori((distance + DRAW_DIST + 10) / period) + 1 # first row beyond the detailed range
	var iFar = floori((distance + HZ_CITY_FAR) / period)
	var trees = []
	for i in range(iFar, iNear - 1, -1):
		var z = i * period - distance
		var k = minf(1.0, maxf(0.0, (z - 40) / 260.0)) * 0
		if xsGapRow(i):
			continue
		var market = envOfRow(i) == 'market'
		if not market:
			ctx.drawWorldMesh(hzRowMesh(i), 0.0, z)   # PORT: both houses of the row as one cached mesh, projected on the GPU
		for side in [-1, 1]:
			if market:
				mkFarRow(i, side, z)
			if swTreeHere(i, side):
				trees.append({"x": side * SIDE_X, "z": z + period * 0.5, "k": k})
		# first row after a cross street: its frontage wall goes right behind the nearer rows
		if xsGapRow(i - 1):
			xsDrawFrontage(xsMake(floori((i - 1) / float(XS_BLOCK_ROWS))), false)
	for t in trees:
		hzDrawFarTree(t.x, t.z, t.k)

func hzAfterCity():
	pass

func hzBeforeCity():
	hzFarCity()


# ===================== intersection.js =====================

# ---------- Intersections: a cross street every 20 house rows ----------
# Every XS_BLOCK_ROWS rows of houses (6 world units each) XS_GAP_ROWS rows are left out. Instead of houses and
# trees there is a cross street: carriageway, sidewalks, rounded kerb corners, zebra crossings, a stop line,
# traffic lights, the frontage of the next block and a few extras (see variants). All of it is drawn with the
# existing projection (sx / projY), nothing is pre-rendered per frame and everything is culled by distance.
# Two variants alternate pseudo-randomly (seeded by the intersection index m, so the near and far LOD agree):
# A = simple cross street (2 rows = 12 units, zebras, parked cars), B = wider avenue (3 rows = 18 units, tram tracks, tram).

const XS_BLOCK_ROWS = 20            # an intersection every 120 world units
const XS_AT = 16                    # first gap row inside a block (so the first one is 96 units ahead at the start)
const XS_GAP_MAX = 3                # widest variant (rows)
func xsVariant(m):
	return 'A' if m == 0 else ('A' if hsh(m * 25 + 17) < 0.5 else 'B') # the first one is always the simple one
func xsGapRows(m):
	return 2 if xsVariant(m) == 'A' else 3  # rows left out: cross street width = rows * 6
const XS_SW = 1.5                   # sidewalk width of the cross street
const XS_RAD = 1.3                  # kerb corner radius
const XS_XMAX = 60                  # lateral extent of the cross street surfaces
const XS_ASPHALT = '#5a5f7d'
const XS_PAVE = '#ecd2cc'

func xsGapRow(i):
	return false   # 3D version: no cross streets yet
	var m = int(floor(float(i) / XS_BLOCK_ROWS))
	var r = i - m * XS_BLOCK_ROWS
	return r >= XS_AT and r < XS_AT + xsGapRows(m)

# z values are relative to the rider: c0/c1 = building lines (near / far), r0/r1 = kerb lines of the carriageway
func xsMake(m):
	var w0 = (m * XS_BLOCK_ROWS + XS_AT) * 6.0
	var g = xsGapRows(m)
	var c0 = w0 + 0.2 - distance
	var c1 = w0 + 6 * g - distance
	return {"m": m, "v": xsVariant(m), "c0": c0, "c1": c1, "r0": c0 + XS_SW, "r1": c1 - XS_SW, "mid": (c0 + c1) / 2.0}
var XS_LIST = []
var xsKey = -1.0
func xsFrame():
	if xsKey == distance:
		return
	xsKey = distance
	XS_LIST = []
	var span = 6 * XS_BLOCK_ROWS
	var mMin = int(floor((distance - 6 * (XS_AT + XS_GAP_MAX) - 12) / float(span)))
	var mMax = int(floor((distance + HZ_CITY_FAR) / float(span))) + 1
	for m in range(mMin, mMax + 1):
		var q = xsMake(m)
		if q.c1 > -6 and q.c0 < HZ_CITY_FAR + 10:
			XS_LIST.append(q)
# [za, zb] minus the given gaps
func xsCut(za, zb, gaps):
	var segs = [[za, zb]]
	for gp in gaps:
		var a = gp[0]
		var b = gp[1]
		var nxt = []
		for sg in segs:
			var s0 = sg[0]
			var s1 = sg[1]
			if b <= s0 or a >= s1:
				nxt.append([s0, s1])
				continue
			if a > s0:
				nxt.append([s0, a])
			if b < s1:
				nxt.append([b, s1])
		segs = nxt
	return segs
func xsMainSegs(za, zb):
	xsFrame()
	return xsCut(za, zb, XS_LIST.map(func(q): return [q.r0 - XS_RAD, q.r1 + XS_RAD]))
func xsBuildSegs(za, zb):
	xsFrame()
	return xsCut(za, zb, XS_LIST.map(func(q): return [q.c0, q.c1]))
func xsInKerbGap(z):
	for q in XS_LIST:
		if z + 0.04 > q.r0 - XS_RAD and z < q.r1 + XS_RAD:
			return true
	return false
func xsDashBlocked(z0, z1):
	for q in XS_LIST:
		if z1 > q.r0 - 6 and z0 < q.r1 + 3.6:
			return true
	return false

# ----- ground: cross street carriageway, sidewalks, kerb corners, markings -----
func xsArc(sxn, cx, cz, rad, a0, a1, n): # points of a circle arc, a in radians, x mirrored by sxn
	var pts = []
	for k in n + 1:
		var a = a0 + (a1 - a0) * k / float(n)
		pts.append([sxn * (cx + rad * cos(a)), cz + rad * sin(a)])
	return pts
# the corner of the sidewalk at (sx*ROAD_HALF, zEdge); near = the corner before the cross street (z < r0)
func xsCornerArc(s, zEdge, near, rad):
	var cx = ROAD_HALF + XS_RAD
	var cz = zEdge - XS_RAD if near else zEdge + XS_RAD
	# arc from (RH, cz) to (cx, zEdge); in unmirrored x the first point is at angle PI
	return xsArc(s, cx, cz, rad, PI, PI / 2.0, 8) if near else xsArc(s, cx, cz, rad, PI, 1.5 * PI, 8)
func xsGround():
	xsFrame()
	var ph = fmod(fmod(distance, GROUND_PERIOD) + GROUND_PERIOD, GROUND_PERIOD)
	for q in XS_LIST:
		if q.c1 < -3 or q.c0 > HZ_CITY_FAR:
			continue
		var tex = false   # PORT (restyle + speed): the clean cartoon ground needs no per-frame texturing of the cross street (was: q.r1 <= HZ_TEX_FAR + 10)
		var z0 = maxf(q.c0, -3)
		var z1 = q.c1
		# sidewalk strips across the side streets (both sides of the main road)
		for s in [-1, 1]:
			var xa = -XS_XMAX if s < 0 else ROAD_HALF
			var xb = -ROAD_HALF if s < 0 else XS_XMAX
			for pr in [[q.c0, q.r0], [q.r1, q.c1]]:
				var za = pr[0]
				var zb = pr[1]
				var a = maxf(za, -3)
				if zb <= a:
					continue
				if tex:
					drawGroundImage(ctx, paveTex, xa, xb, a, zb, 0.12, (xb - xa) / 1.5, 1.5, ph, 1)
				else:
					quad([P(xa, 0.12, a), P(xb, 0.12, a), P(xb, 0.12, zb), P(xa, 0.12, zb)], XS_PAVE)
		# carriageway of the cross street, straight across the main road
		var ra = maxf(q.r0, -3)
		if q.r1 > ra:
			if tex:
				drawGroundImage(ctx, asphaltTex, -XS_XMAX, XS_XMAX, ra, q.r1, 0, 2 * XS_XMAX / 2.083, 2.5, ph, 1)
			else:
				quad([P(-XS_XMAX, 0, ra), P(XS_XMAX, 0, ra), P(XS_XMAX, 0, q.r1), P(-XS_XMAX, 0, q.r1)], XS_ASPHALT)
		# rounded sidewalk corners: asphalt fillets between the kerb arc and the square corner
		for s in [-1, 1]:
			for near in [true, false]:
				var zE = q.r0 if near else q.r1
				if zE < -3:
					continue
				var arc = xsCornerArc(s, zE, near, XS_RAD)
				var pts = [P(s * ROAD_HALF, 0, zE)]
				for p in arc:
					pts.append(P(p[0], 0, p[1]))
				if tex: # same asphalt texture as the road, clipped to the fillet
					ctx.save()
					ctx.beginPath()
					if pathWorld(ctx, pts):
						ctx.clip()
						var xa = -(ROAD_HALF + XS_RAD) if s < 0 else ROAD_HALF
						var xb = -ROAD_HALF if s < 0 else ROAD_HALF + XS_RAD
						var za = zE - XS_RAD if near else zE
						var zb = zE if near else zE + XS_RAD
						drawGroundImage(ctx, asphaltTex, xa, xb, maxf(za, -3), zb, 0, (xb - xa) / 2.083, 2.5, ph, 1, not CV.on)   # already clipped to the fillet (straight street)
					ctx.restore()
				else:
					quad(pts, XS_ASPHALT)
		if q.r0 > 100:
			continue
		# markings: stop line and zebra crossings on the main road, before and after the cross street
		var ink = 'rgba(238,235,224,0.88)'
		var zx0 = -ROAD_HALF + 0.15
		var zx1 = ROAD_HALF - 0.15
		if q.r0 - 4.4 > -2.9:
			quad([P(-ROAD_HALF + 0.1, 0.004, q.r0 - 4.4), P(ROAD_HALF - 0.1, 0.004, q.r0 - 4.4), P(ROAD_HALF - 0.1, 0.004, q.r0 - 4.05), P(-ROAD_HALF + 0.1, 0.004, q.r0 - 4.05)], ink)
		for pr in [[q.r0 - 3.1, q.r0 - 1.4], [q.r1 + 1.4, q.r1 + 3.1]]:
			var za = pr[0]
			var zb = pr[1]
			if zb < -2.9:
				continue
			var a = maxf(za, -2.9)
			var x = zx0
			while x < zx1:
				quad([P(x, 0.004, a), P(x + 0.5, 0.004, a), P(x + 0.5, 0.004, zb), P(x, 0.004, zb)], ink)
				x += 0.9
		if q.v == 'A':
			xsGroundA(q)
		else:
			xsGroundB(q)

# ----- kerbs: rounded corners and the cross street kerbs -----
func xsKerbs():
	for q in XS_LIST:
		if q.c1 < -3 or q.c0 > HZ_TEX_FAR + 20:
			continue
		for s in [-1, 1]:
			for near in [true, false]:
				var zE = q.r0 if near else q.r1
				if zE < -2.9:
					continue
				var outer = xsCornerArc(s, zE, near, XS_RAD)
				var inner = xsCornerArc(s, zE, near, XS_RAD - 0.14)
				# vertical faces first, tops over them
				for k in outer.size() - 1:
					quad([P(outer[k][0], 0, outer[k][1]), P(outer[k][0], 0.14, outer[k][1]), P(outer[k + 1][0], 0.14, outer[k + 1][1]), P(outer[k + 1][0], 0, outer[k + 1][1])], '#8f8c85')
				# straight kerb along the cross street
				var xa = s * (ROAD_HALF + XS_RAD)
				var xb = s * XS_XMAX
				var zt = zE - 0.14 if near else zE + 0.14
				if not near:
					quad([P(xa, 0, zE), P(xa, 0.14, zE), P(xb, 0.14, zE), P(xb, 0, zE)], '#a9a69e')
				quad([P(xa, 0.14, zE), P(xb, 0.14, zE), P(xb, 0.14, zt), P(xa, 0.14, zt)], '#cfccc4')
				for k in outer.size() - 1:
					quad([P(outer[k][0], 0.14, outer[k][1]), P(outer[k + 1][0], 0.14, outer[k + 1][1]), P(inner[k + 1][0], 0.14, inner[k + 1][1]), P(inner[k][0], 0.14, inner[k][1])], '#cfccc4')

# ----- windows on a face that looks towards the camera (plane z = zp) -----
func xsWindowsZ(xa, xb, zp, h, seed):
	var floors = maxi(1, int(floor((h - 1.2) / 1.35)))
	var cols = maxi(1, int(floor(absf(xb - xa) / 1.35)))
	var step = float(xb - xa) / cols
	for fl in floors:
		var y0 = 1.3 + fl * 1.35
		var wh = 0.85
		if y0 + wh > h - 0.35:
			break
		for c in cols:
			var w0 = xa + c * step + step * 0.27
			var w1 = xa + (c + 1) * step - step * 0.27
			var lit = hsh(seed * 13 + fl * 7 + c) > 0.82
			quad([P(w0 - 0.05, y0 - 0.05, zp), P(w0 - 0.05, y0 + wh + 0.05, zp), P(w1 + 0.05, y0 + wh + 0.05, zp), P(w1 + 0.05, y0 - 0.05, zp)], '#ffffff')
			quad([P(w0, y0, zp), P(w0, y0 + wh, zp), P(w1, y0 + wh, zp), P(w1, y0, zp)], '#ffd76a' if lit else '#5ab4e6')
			if not lit:
				quad([P(w0, y0 + wh * 0.55, zp), P(w0, y0 + wh, zp), P(w1, y0 + wh, zp), P(w1, y0 + wh * 0.55, zp)], 'rgba(255,255,255,0.35)')
# the side facade of the first house after a cross street (called from drawBuilding)
func xsCornerFace(b, side):
	var sw = ROAD_HALF + SW_W
	var xa = side * (sw + 0.35)
	var xb = side * (sw + b.depth - 0.35)
	if b.z + K_CAM < NEAR:
		return
	xsWindowsZ(minf(xa, xb), maxf(xa, xb), b.z - 0.01, b.h, b.id + 5)
	quad([P(side * sw, 0, b.z - 0.01), P(side * sw, 0.3, b.z - 0.01), P(side * (sw + b.depth), 0.3, b.z - 0.01), P(side * (sw + b.depth), 0, b.z - 0.01)], 'rgba(0,0,0,0.3)')

# ----- frontage of the next block along the cross street (far side), one wall of houses on each side -----
# PORT: the wall is static per intersection: one cached world mesh (see _wmBegin), projected on the GPU
var XS_FRONT_MESH = {}
func xsDrawFrontage(q, detail = false):
	var zw = q.c1 + 0.15
	if zw + K_CAM < NEAR + 0.5:
		return
	var mk = envAtZ(distance + zw + 1) == 'market'
	var key = [q.m, detail, mk]
	var fm = XS_FRONT_MESH.get(key)
	if fm == null:
		_wmBegin()
		_xsFrontageGeom(q.m, detail, mk)
		fm = _wmEnd()
		if XS_FRONT_MESH.size() > 16:
			for k2 in XS_FRONT_MESH.keys():
				_wmTrash.append(XS_FRONT_MESH[k2])
			XS_FRONT_MESH.clear()
		XS_FRONT_MESH[key] = fm
	ctx.drawWorldMesh(fm, 0.0, zw)
func _xsFrontageGeom(m, detail, mk):
	var zw = 0.0
	var sw = ROAD_HALF + SW_W
	var xStart = sw + 5 # the corner houses are 5 deep (see cityBuilding)
	for s in [-1, 1]:
		var x = xStart
		var j = 0
		while x < XS_XMAX:
			var id = m * 977 + j * 31 + (7 if s > 0 else 0)
			var w = 6 + hsh(id * 3) * 4
			var h = 4.5 + hsh(id * 5) * 7.5
			var xa = s * x
			var xb = s * minf(x + w, XS_XMAX)
			x += w
			j += 1
			var col = MK_BACK[int(floor(hsh(id * 17) * MK_BACK.size()))] if mk else BLD_COLORS[int(floor(hsh(id * 17) * BLD_COLORS.size()))]
			if mk:
				h = 5.2 + hsh(id * 5) * 3.6                         # farmers' market: the corner houses are the low old-town ones (market.js)
			quad([P(xa, 0, zw), P(xa, h, zw), P(xb, h, zw), P(xb, 0, zw)], shade(col, 0.92))
			quad([P(xa, h, zw), P(xb, h, zw), P(xb, h, zw + 4), P(xa, h, zw + 4)], shade(col, 0.6))
			quad([P(xa, h - 0.2, zw), P(xa, h, zw), P(xb, h, zw), P(xb, h - 0.2, zw)], shade(col, 1.12))
			quad([P(xa, 0, zw), P(xa, 0.3, zw), P(xb, 0.3, zw), P(xb, 0, zw)], shade(col, 0.5))
			if detail:
				xsWindowsZ(minf(xa, xb) + 0.4, maxf(xa, xb) - 0.4, zw - 0.01, h, id)
				if hsh(id * 31) > 0.5:
					quad([P(xa, 0.3, zw - 0.01), P(xa, 1.1, zw - 0.01), P(xb, 1.1, zw - 0.01), P(xb, 0.3, zw - 0.01)], '#86d0f4') # shopfront
			else:
				quad([P(xa, 1.2, zw), P(xa, h - 0.4, zw), P(xb, h - 0.4, zw), P(xb, 1.2, zw)], 'rgba(70,160,225,0.26)')

# ----- traffic lights: a signal mast on each side of the road just BEFORE the stop line (generic heads, no brands) -----
func xsSignalState(m):
	var t = fmod(time + m * 3.7, 13.0)
	return 0 if t < 6 else (1 if t < 7.5 else 2) # 0 green, 1 amber, 2 red
func xsHead(bx, z, state, u): # signal head hanging under the arm, lenses face the rider
	var hy0 = projY(z, 3.65)
	var hy1 = projY(z, 2.65)
	var hw = 0.17 * u
	ctx.fillStyle = '#23272a'
	ctx.fillRect(bx - hw, hy0, 2 * hw, hy1 - hy0)
	var cols = [['#2aa84a', '#0f3d1c'], ['#f2b63a', '#4a3410'], ['#e04a3a', '#4a1812']]
	var ys = [0.2, 0.5, 0.8]
	for k in 3:
		var idx = 2 - k
		var on = idx == state
		var cy = hy0 + (hy1 - hy0) * ys[k]
		var r = 0.095 * u # lens order top to bottom: red, amber, green
		if on:
			ctx.fillStyle = cols[idx][0]
			ctx.globalAlpha = 0.28
			ctx.beginPath()
			ctx.arc(bx, cy, r * 2.2, 0, PI * 2)
			ctx.fill()
			ctx.globalAlpha = 1
		ctx.fillStyle = cols[idx][0] if on else cols[idx][1]
		ctx.beginPath()
		ctx.arc(bx, cy, r, 0, PI * 2)
		ctx.fill()
	ctx.fillStyle = '#16191b'
	ctx.fillRect(bx - hw * 1.15, hy0 - 0.03 * u, 2.3 * hw, 0.05 * u) # sun visor
func xsMast(s, z, state):
	var px = s * (ROAD_HALF + SW_W - 0.22)
	var ax = s * (ROAD_HALF - 0.9) # pole at the back of the sidewalk, clear of the sidewalk lane
	if nearD(px, 3.8, z) < 0:
		return
	var u = scaleX * persp(z)
	var bx = sx(px, z)
	var axs = sx(ax, z)
	var yb = projY(z, 0.12)
	var yt = projY(z, 3.8)
	softShadow(px, z, 0.25, 0.1, 0.3)
	ctx.fillStyle = '#2b2f33'
	ctx.fillRect(bx - 0.045 * u, yt, 0.09 * u, yb - yt)                              # pole on the sidewalk
	ctx.fillRect(minf(bx, axs), yt, absf(axs - bx), 0.07 * u)                # arm over the carriageway
	xsHead(bx, z, state, u)
	xsHead(axs, z, state, u)
func xsAfterCity():
	xsAmbGlow() # flashing warning on the house wall (below the masts)
# traffic light masts, depth-sorted with the other street objects in render() (hud.js): a like, lamp, tree or car farther than the
# mast must not cover it, a nearer one may. One entry per mast; z = the mast's own depth.
func xsSignalItems(list):
	xsFrame()
	for q in XS_LIST:
		var z = q.r0 - 4.9
		if q.r0 > 95 or z + K_CAM < NEAR + 0.5:
			continue
		var st = xsSignalState(q.m)
		for s in [-1, 1]:
			list.append({"z": z, "kind": 7, "s": s, "st": st})
func xsDrawSignal(it):
	var z = it.z
	cvClip(it.s * 3.4, z, 2.0, func(): xsMast(it.s, z, it.st))   # 0.5 before the stop line, on the side the rider arrives from

# ----- crossing vehicles: an ambulance (white estate car with a roof light bar) or a black boxy SUV drives along the cross street (obstacle) -----
# Pre-rendered side-view sprites (no text, emblem, star or plate), one drawImage each; beacons are drawn live.
# They live in the normal obstacles list (type 'xamb' / 'xsuv', .veh = 'ambulance' / 'suv' = key into XS_VEH), move in x and use the normal collision test in update().
# (The cars of traffic.js are the separate types 'ambulance' / 'suv'.) Road: 3 lanes + 2 rideable sidewalk lanes at x = +-2.9.
# Why they can always be avoided: the two outer (sidewalk) lane centres are 5.8 apart (+-2.9) and the rider's hit box adds 0.18 per side, so a vehicle
# shorter than 5.8 - 0.36 = 5.44 always leaves an outer lane free (ambulance 4.2 long: lane +2 free while its centre is left of x = +0.62,
# lane -2 once it is right of x = -0.62; SUV 3.8: +-1.02). The cross street has no lamps or trees in the rows next to it (world.js swLampSide / swTreeSide), so
# that sidewalk lane is really rideable. Each shows up (sound + light cue right away, in the cross street ~3 s before the rider arrives);
# speeds are those of PR #4 (4.0 / 4.4); with slower vehicles (3.2 / 3.5) the hidden start X0 / V got longer than the planned lead, so the
# wait below was clamped to 0 and the vehicle reached the road earlier than planned (see xsAmbUpdate).
# Passability (simulated with all start lanes -2..2, rider speed 9..26, both directions, both vehicles, both street variants, lane change 0.16 s,
# 0.2 s between swipes, 0.3 s reaction after the vehicle shows up in the gap between the houses - see patches / xsim.js): the opening between the houses is
# narrow (xsVehClip) and shrinks as the rider approaches, so the vehicle is seen only ~1 s before it crosses; with the PR #4 arrival offsets
# (up to 0.2 s AFTER the centre crossed the axis) a rider on one pavement had to reach the opposite pavement (4 lane changes) in less time than it
# takes, and 2-3 % of all cases were impossible. Now the centre has always crossed the axis 0.7 s .. 1.3 s before the rider
# arrives at speed 9 (0.4 s at speed 26; the SUV uses the ambulance's speed and timing; dMax / XS_OFF_MIN / XS_OFF_K): worst-case spare time >= 0.65 s, no case impossible.
var XS_VEH = {
	"ambulance": { "L": 4.2, "H": 1.75, "D": 1.7, "V": 4.0, "X0": 8.5, "dMax": -0.7,  # length (x), height, depth (z), speed (u/s), hidden start |x|,
		"shd": { "hMax": 1.5, "f0": 0.01, "f1": 0.995, "wf": [0.226, 0.8], "wy": 0.3, "wr": 0.3,   # shadow profile (fraction of length from the rear, height in m)
			"prof": [[0.008, 0.2], [0.008, 0.52], [0.0857, 1.5], [0.486, 1.5], [0.674, 0.87], [0.933, 0.76], [0.995, 0.57], [0.995, 0.2]] } },
	"suv":       { "L": 3.8, "H": 2.0, "D": 1.8, "V": 4.0, "X0": 8.5, "dMax": -0.7,     # latest arrival offset (s) of the centre crossing the axis, relative to the rider's arrival (negative = before)
		"shd": { "hMax": 1.76, "f0": 0.02, "f1": 0.992, "wf": [0.237, 0.774], "wy": 0.39, "wr": 0.38,
			"prof": [[0.074, 0.44], [0.074, 1.76], [0.705, 1.76], [0.795, 1.14], [0.992, 1.14], [0.992, 0.44]], "spare": [[0.005, 0.52], [0.005, 1.38], [0.074, 1.38], [0.074, 0.52]] } }
}
var XS_AMB   # = XS_VEH.ambulance (set in _init_intersection)
# earliest arrival offset (s) of the centre crossing the axis relative to the rider's arrival; XS_OFF_K: the latest offset moves 0.3 s later from
# speed 9 to speed 26 (more threat where there is more spare time)
const XS_OFF_MIN = -1.3
const XS_OFF_K = 0.3
# distance (u) of the cross street at which the vehicle is created: it needs X0 / V s to come from its hidden start to the axis plus ~1.6 s of lead;
# scaled with the rider speed (was 3.2 s of travel = 38 .. 84 u, too short at speed for the slower vehicles)
func xsTrig(sp, type):
	var C = XS_VEH[type]
	return minf(110, maxf(38, sp * (C.X0 / C.V + 1.6) + 6))
func xsHasAmb(m):
	return diff().get("crossing", false) and m > 0 and hsh(m * 7 + 10) < 0.5   # a vehicle at about every second intersection (never the first one); none on Lehká
func xsVehicle(m):
	return 'suv' if hsh(m * 29 + 9) < 0.5 else 'ambulance' # which one: seeded 50/50 (S A S A A S A S S A ...)
var xsAmbDone = {}   # Set -> Dictionary {m: true}
var xsAmbSirenT = 0.0
var xsAmbSpr = null
var xsSuvSpr = null
func xsAmbReset():
	xsAmbDone = {}
	xsAmbSirenT = 0.0
	marchStop()
	v8Stop()
func xsAmbCreate(q, dir, wait, type = null):
	type = type if type else 'ambulance'
	var off = 2.3 if q.v == 'A' else 5.6                        # lane centre, right-hand traffic: +x runs on the near half
	var z = q.mid - off if dir > 0 else q.mid + off
	obstacles.append({"type": 'xsuv' if type == 'suv' else 'xamb', "veh": type, "lane": 0, "x": -dir * XS_VEH[type].X0, "z": z, "dir": dir, "wait": wait, "hit": false, "wc0": q.c0 + distance})
# called every update step while playing: spawns the vehicle for an approaching intersection and moves it
func xsAmbUpdate(dt):
	return   # 3D version: no cross streets yet
	var span = 6 * XS_BLOCK_ROWS
	var m0 = int(floor(distance / float(span)))
	for m in range(m0 - 1, m0 + 3):
		if not xsHasAmb(m) or xsAmbDone.has(m):
			continue
		var q = xsMake(m)
		var type = xsVehicle(m)
		var C = XS_VEH[type]
		if q.mid > xsTrig(speed, type):
			continue                 # creation: X0 / V + ~1.6 s before the rider arrives (38 .. 110 u)
		if q.mid >= 22 and obstacles.any(isCar):
			continue          # one of the road cars (traffic.js) is still on the street: wait, never both at once
		xsAmbDone[m] = true
		if q.mid < 22:
			continue                                   # too close already (e.g. after a long pause): skip
		var dir = 1 if hsh(m * 17 + 3) > 0.5 else -1
		# the centre crosses x = 0 at (expected arrival + offset in XS_OFF_MIN..dMax s), always BEFORE the rider arrives: the rider meets the vehicle's
		# tail, never its nose; at least one outer lane is always free (see the note above XS_VEH)
		var ta = (q.mid + (-1 if dir > 0 else 1) * (2.3 if q.v == 'A' else 5.6)) / maxf(speed, 1)
		var dMax = C.dMax + XS_OFF_K * minf(1, maxf(0, (speed - 9) / 17.0))
		var wait = ta + XS_OFF_MIN + hsh(m * 37 + 9) * (dMax - XS_OFF_MIN) - C.X0 / C.V
		if wait < 0:
			continue                                    # created too late (a road car held it back): it could no longer arrive at the planned time, skip it
		xsAmbCreate(q, dir, wait, type)
		if type == 'suv':
			v8Play()                                # V8 rev announces the SUV (plays ~4.5 s, then stops); marchPlay() is the old march
	var siren = false
	for o in obstacles:
		var C = XS_VEH.get(o.get("veh"))
		if not C:
			continue
		if o.wait > 0:
			o.wait -= dt
		else:
			o.x += o.dir * C.V * dt
		if o.x * o.dir > C.X0 + 1:
			o.got = true                   # left the visible street
		elif o.z > -3 and o.veh == 'ambulance':
			siren = true
	xsAmbSirenT -= dt
	if siren and xsAmbSirenT <= 0:
		xsAmbSirenT = 0.5
		beep(960 if (int(floor(time * 2)) % 2) else 720, 0.45, 'triangle', 0.035) # two-tone siren
# true while a crossing vehicle is on the street or one is about to be spawned at an approaching intersection: traffic.js plans and spawns no
# road car then (an oncoming car spawned this late would reach the cross street while the vehicle is still there). The look-ahead covers the
# time a car needs from its spawn (CAR_SPAWN_Z) to the rider, so cars that are already out have passed before the vehicle is created.
func xsVehBusy():
	if obstacles.any(func(o): return o.get("veh") != null and not o.get("got", false)):
		return true
	var span = 6 * XS_BLOCK_ROWS
	var m0 = int(floor(distance / float(span)))
	var sp = maxf(speed, 1)
	var look = maxf(xsTrig(sp, 'ambulance'), xsTrig(sp, 'suv')) + sp * (CAR_SPAWN_Z / (sp + 7) + 0.8)
	for m in range(m0 - 1, m0 + 3):
		if not xsHasAmb(m) or xsAmbDone.has(m):
			continue
		if xsMake(m).mid < look:
			return true
	return false
# rows of normal obstacles are not spawned around an intersection (the crossing vehicle and the cars of traffic.js are the only things there)
func xsRowBlocked(wz):
	return false   # 3D version: no cross streets yet
	var span = 6 * XS_BLOCK_ROWS
	var m0 = int(floor(wz / float(span)))
	for m in range(m0 - 1, m0 + 2):
		var w0 = (m * XS_BLOCK_ROWS + XS_AT) * 6
		if wz > w0 - 16 and wz < w0 + 6 * xsGapRows(m) + 6:
			return true
	return false

# --- local helpers of xsAmbPaint / xsSuvPaint (lg, poly, rr, fade in JS) ---
func _xsLg(g, x0, y0, x1, y1, st):
	var k = g.createLinearGradient(x0, y0, x1, y1)
	for e in st:
		k.addColorStop(e[0], e[1])
	return k
func _xsPoly(g, p):
	g.beginPath()
	g.moveTo(p[0][0], p[0][1])
	for i in range(1, p.size()):
		g.lineTo(p[i][0], p[i][1])
	g.closePath()
func _xsRr(g, x, y, w, h, r):
	g.beginPath()
	g.moveTo(x + r, y)
	g.arcTo(x + w, y, x + w, y + h, r)
	g.arcTo(x + w, y + h, x, y + h, r)
	g.arcTo(x, y + h, x, y, r)
	g.arcTo(x, y, x + w, y, r)
	g.closePath()
func _xsFade(g, x0, x1, rgb, a, e0, e1):
	return _xsLg(g, x0, 0, x1, 0, [[0, 'rgba(' + rgb + ',0)'], [e0, 'rgba(' + rgb + ',' + js_str(a) + ')'], [e1, 'rgba(' + rgb + ',' + js_str(a) + ')'], [1, 'rgba(' + rgb + ',0)']])
# window outline grown by d (frame), JS: w.map(([x, y], i) => [x + (i === 0 || i === 3 ? -d : d), y + (i < 2 ? -d : d)])
func _xsGrow(w, d):
	var r = []
	for i in w.size():
		r.append([w[i][0] + (-d if (i == 0 or i == 3) else d), w[i][1] + (-d if i < 2 else d)])
	return r

# white small estate car (Fabia-Combi-like look-alike) seen from the side (heading +x), drawn once at 760x317 in design units of 420x175
# (1 unit = 1 cm of a 4.2 x 1.75 m box): low bonnet, raked windscreen, long flat roof with rails, four doors with B / C / D pillars and a
# narrow rear quarter window, nearly upright tailgate, short overhangs, small wheels with plain covers, drop-shaped head lamp, tall tail lamp
# on the rear pillar, red side stripe with a thin reflective line. No emblem, arrow, lettering or number plate. The roof light bar is drawn
# live in 3D (flashing). Smaller mips (380, 190 wide) are made from it once, so the one drawImage per frame downsamples by at most 2x.
func xsAmbSprite(w = 1e9):
	if spriteReady(SPRITES.get("vehAmbSide")):
		return SPRITES.get("vehAmbSide")   # redesigned PNG; the painted sprite is only a fallback until it loads
	if not xsAmbSpr:
		xsAmbSpr = xsAmbPaint()
	var L = xsAmbSpr
	return L[0] if w > L[1].width * 0.98 else (L[1] if w > L[2].width * 0.98 else L[2])
# body silhouette: rear bumper, tailgate, long roof, raked windscreen, low bonnet, nose
func _xsAmbBody(g):
	g.beginPath(); g.moveTo(12, 158); g.lineTo(5, 153); g.lineTo(2, 126); g.quadraticCurveTo(2, 119, 5, 110); g.lineTo(20, 35)
	g.quadraticCurveTo(23, 25, 36, 25); g.quadraticCurveTo(120, 21, 204, 26); g.lineTo(283, 88); g.bezierCurveTo(305, 88, 360, 92, 392, 99)
	g.quadraticCurveTo(414, 103, 417, 120); g.lineTo(418, 148); g.quadraticCurveTo(418, 158, 408, 158); g.closePath()
func _xsAmbSeam(g, x, y0, y1):
	g.fillStyle = 'rgba(40,45,50,0.75)'; g.fillRect(x - 0.7, y0, 1.4, y1 - y0); g.fillStyle = 'rgba(255,255,255,0.7)'; g.fillRect(x + 0.7, y0, 0.8, y1 - y0)
func xsAmbPaint():
	var S = 760.0 / 420.0
	var c = make_canvas(760, 317)
	var g = c.getContext('2d'); g.scale(S, S)
	var CY = 144
	var WX = [95, 336]
	# dark underbody (the ground shadow itself is xsVehShadow, so the sprite has no contact ellipse)
	g.fillStyle = _xsLg(g, 0, 148, 0, 175, [[0, 'rgba(3,3,4,0.95)'], [0.55, 'rgba(3,3,4,0.45)'], [1, 'rgba(3,3,4,0)']]); g.fillRect(72, 148, 276, 27)
	_xsAmbBody(g); g.fillStyle = _xsLg(g, 0, 25, 0, 158, [[0, '#fdfdfd'], [0.3, '#f1f3f4'], [0.47, '#ffffff'], [0.53, '#e4e8ea'], [0.8, '#d2d6d9'], [1, '#9ea5ab']]); g.fill()
	g.save(); _xsAmbBody(g); g.clip()
	g.fillStyle = _xsLg(g, 0, 92, 0, 124, [[0, 'rgba(150,190,228,0.26)'], [1, 'rgba(150,190,228,0)']]); g.fillRect(34, 92, 300, 32)        # sky in the doors
	g.fillStyle = _xsFade(g, 10, 410, '255,255,255', 0.95, 0.12, 0.88); g.fillRect(10, 89.4, 400, 1.2)                                                  # shoulder highlight
	g.fillStyle = _xsFade(g, 10, 410, '70,80,92', 0.35, 0.12, 0.88); g.fillRect(10, 91, 400, 1.4)                                                       # crease below it
	g.fillStyle = _xsFade(g, 30, 400, '0,0,0', 0.07, 0.12, 0.88); g.fillRect(10, 126, 400, 9)                                                            # lower character line shade
	g.fillStyle = _xsLg(g, 0, 148, 0, 158, [[0, '#4a4f55'], [1, '#17191c']]); g.fillRect(10, 148, 410, 11)                                   # dark sill / bumper trim
	g.fillStyle = 'rgba(255,255,255,0.25)'; g.fillRect(10, 148, 410, 0.9)
	# red side stripe with a thin reflective line under it
	g.fillStyle = _xsLg(g, 0, 105, 0, 119, [[0, '#e2473f'], [0.4, '#c8322c'], [1, '#8f1d1a']]); g.fillRect(0, 105, 420, 14)
	g.fillStyle = 'rgba(255,255,255,0.45)'; g.fillRect(0, 105.4, 420, 1)
	g.fillStyle = _xsLg(g, 0, 120.4, 0, 123, [[0, '#f4f6f7'], [1, '#b4babf']]); g.fillRect(0, 120.4, 420, 2.2)
	g.restore()
	# roof: edge highlight, drip line, rails with posts, short aerial
	g.fillStyle = _xsFade(g, 36, 204, '255,255,255', 0.9, 0.12, 0.88); g.fillRect(36, 24.4, 168, 1.2)
	g.fillStyle = _xsLg(g, 0, 19.6, 0, 23.4, [[0, '#e6eaed'], [0.5, '#8a9298'], [1, '#41474c']]); _xsRr(g, 46, 19.6, 152, 3.6, 1.6); g.fill()
	g.fillStyle = '#1c1f22'
	for x in [52, 122, 192]:
		g.fillRect(x - 1.8, 22.6, 3.6, 3)
	g.strokeStyle = '#17191b'; g.lineWidth = 1.1; g.beginPath(); g.moveTo(66, 24); g.lineTo(61, 9); g.stroke(); g.fillStyle = '#17191b'; g.beginPath(); g.arc(61, 9, 1.3, 0, 7); g.fill()
	# side windows: front door, rear door, rear quarter (tinted, diagonal glare) with black frames and B / C / D pillars
	var wins = [[[179, 34], [206, 34], [263, 81], [179, 81]], [[101, 34], [171, 34], [171, 81], [98, 81]], [[37, 37], [89, 34], [90, 81], [20, 81]]]
	g.fillStyle = '#0a0b0d'
	for w in wins:
		_xsPoly(g, _xsGrow(w, 1.8)); g.fill()
	g.fillRect(170, 30, 10, 54); g.fillRect(88, 30, 13, 54)
	g.save(); g.beginPath()
	for w in wins:
		g.moveTo(w[0][0], w[0][1])
		for i in range(1, 4):
			g.lineTo(w[i][0], w[i][1])
		g.closePath()
	g.clip()
	g.fillStyle = _xsLg(g, 0, 34, 0, 81, [[0, '#33444f'], [0.4, '#16212a'], [1, '#080b0e']]); g.fillRect(18, 30, 250, 54)
	g.fillStyle = 'rgba(255,255,255,0.17)'; _xsPoly(g, [[150, 30], [188, 30], [110, 86], [72, 86]]); g.fill()
	g.fillStyle = 'rgba(255,255,255,0.10)'; _xsPoly(g, [[196, 30], [208, 30], [130, 86], [118, 86]]); g.fill()
	g.fillStyle = 'rgba(255,255,255,0.13)'; _xsPoly(g, [[250, 30], [276, 30], [198, 86], [172, 86]]); g.fill()
	g.fillStyle = 'rgba(150,190,230,0.12)'; g.fillRect(18, 34, 250, 6)
	g.fillStyle = 'rgba(0,0,0,0.5)'
	for x in [200, 128]:
		_xsRr(g, x - 6, 54, 13, 28, 4); g.fill()                                   # head restraints
	g.restore()
	g.fillStyle = _xsLg(g, 0, 81, 0, 84.6, [[0, '#f1f4f6'], [0.5, '#8d949a'], [1, '#30353a']]); g.fillRect(19, 81, 247, 2.6)                     # chrome window sill strip
	g.fillStyle = 'rgba(0,0,0,0.5)'; g.fillRect(34, 31.6, 172, 1.1)
	# door seams (with a fine highlight): front door, B, C, tailgate / rear quarter, fuel flap
	_xsAmbSeam(g, 272, 92, 150); _xsAmbSeam(g, 175, 84, 150); _xsAmbSeam(g, 94, 84, 112)
	g.strokeStyle = 'rgba(40,45,50,0.7)'; g.lineWidth = 1.2; g.beginPath(); g.moveTo(33, 38); g.lineTo(24, 100); g.lineTo(11, 124); g.stroke()
	_xsRr(g, 42, 94, 17, 13, 2.5); g.strokeStyle = 'rgba(40,45,50,0.6)'; g.lineWidth = 0.9; g.stroke()
	g.fillStyle = 'rgba(40,45,50,0.7)'; g.fillRect(272, 150, 1.4, 2)
	# door handles (body colour with a shadow edge)
	for x in [203, 119]:
		_xsRr(g, x, 93.5, 19, 4.6, 2.2); g.fillStyle = _xsLg(g, 0, 93, 0, 98.5, [[0, '#ffffff'], [0.5, '#d4d8db'], [1, '#8d949a']]); g.fill()
		g.fillStyle = 'rgba(0,0,0,0.35)'; g.fillRect(x + 1, 98.1, 17, 1.3); g.strokeStyle = 'rgba(60,66,72,0.5)'; g.lineWidth = 0.6; g.stroke()
	# nose: drop-shaped head lamp (clear lens, reflector, bulb, amber indicator), fog-lamp slot, bumper lip, side repeater
	g.fillStyle = _xsLg(g, 0, 128, 0, 158, [[0, '#e9ecee'], [1, '#2a2d31']]); _xsRr(g, 386, 124, 33, 34, 4); g.fill()
	g.fillStyle = '#17191c'; _xsRr(g, 399, 138, 20, 8, 2); g.fill(); _xsRr(g, 392, 148, 26, 6, 2); g.fill()
	g.fillStyle = 'rgba(255,255,255,0.5)'; g.fillRect(396, 124.6, 22, 0.9)
	g.beginPath(); g.moveTo(416, 112); g.bezierCurveTo(418, 104, 412, 98, 402, 97.5); g.lineTo(372, 99.5); g.bezierCurveTo(369, 101, 371, 103, 376, 104.5); g.lineTo(404, 113.5); g.bezierCurveTo(410, 115, 415, 114.5, 416, 112); g.closePath()
	g.fillStyle = _xsLg(g, 0, 97, 0, 115, [[0, '#f8fafb'], [0.5, '#c9d0d5'], [1, '#8f979d']]); g.fill(); g.strokeStyle = 'rgba(60,66,72,0.85)'; g.lineWidth = 0.9; g.stroke()
	g.save(); g.clip(); g.fillStyle = _xsLg(g, 372, 0, 394, 0, [[0, 'rgba(255,163,40,0.9)'], [1, 'rgba(255,190,90,0.7)']]); g.fillRect(366, 96, 28, 20)
	g.fillStyle = 'rgba(70,76,82,0.55)'; g.fillRect(393, 96, 1, 20); g.restore()
	var bl = g.createRadialGradient(403, 104, 0.5, 404, 105, 6); bl.addColorStop(0, '#ffffff'); bl.addColorStop(0.5, '#fbf7e4'); bl.addColorStop(1, '#a9a07e')
	g.beginPath(); g.arc(404, 105, 5.2, 0, 7); g.fillStyle = bl; g.fill(); g.strokeStyle = 'rgba(80,85,90,0.8)'; g.lineWidth = 0.8; g.stroke()
	g.fillStyle = 'rgba(255,255,255,0.85)'; g.beginPath(); g.ellipse(397, 100.4, 5, 1.3, 0.1, 0, 7); g.fill()
	_xsRr(g, 338, 93, 9, 3.2, 1.4); g.fillStyle = '#d9871f'; g.fill()
	# door mirror and its foot
	g.fillStyle = '#1a1c1f'; g.fillRect(262, 71, 8, 4)
	_xsRr(g, 266, 59, 20, 14, 5.5); g.fillStyle = _xsLg(g, 0, 59, 0, 73, [[0, '#ffffff'], [0.5, '#dfe3e6'], [1, '#8d949a']]); g.fill(); g.strokeStyle = 'rgba(60,66,72,0.55)'; g.lineWidth = 0.8; g.stroke()
	g.fillStyle = 'rgba(255,255,255,0.9)'; g.fillRect(270, 60.6, 11, 1)
	# rear: tall tail lamp on the rear pillar (amber, red, reverse), bumper reflector
	var xr = func(y): return 22 - 0.172 * (y - 27)
	g.beginPath(); g.moveTo(xr.call(46), 46); g.lineTo(xr.call(46) + 9.5, 46); g.lineTo(xr.call(112) + 11, 112); g.lineTo(xr.call(112), 112); g.closePath()
	g.fillStyle = _xsLg(g, 0, 46, 0, 112, [[0, '#e49a2e'], [0.16, '#d8352b'], [0.8, '#8f1712'], [0.92, '#7a2a24'], [1, '#e8edf0']]); g.fill()
	g.strokeStyle = 'rgba(40,10,10,0.75)'; g.lineWidth = 0.9; g.stroke()
	g.fillStyle = 'rgba(255,255,255,0.45)'; g.fillRect(xr.call(50) + 2, 50, 1.3, 38)
	g.fillStyle = '#b3261e'; g.fillRect(3.5, 135, 6, 3)
	# wheel arches, tyres, wheel covers (5 spokes over a brake disc), arch lips
	for wx in WX:
		g.save(); g.beginPath(); g.rect(0, 0, 420, 159); g.clip(); g.fillStyle = '#060708'; g.beginPath(); g.arc(wx, CY, 34, 0, 7); g.fill(); g.restore()
	for wx in WX:
		var tr = g.createRadialGradient(wx - 5, CY - 9, 3, wx, CY, 30); tr.addColorStop(0, '#34373b'); tr.addColorStop(0.5, '#18191b'); tr.addColorStop(1, '#060607')
		g.fillStyle = tr; g.beginPath(); g.arc(wx, CY, 30, 0, 7); g.fill()
		g.strokeStyle = 'rgba(255,255,255,0.07)'; g.lineWidth = 1; g.beginPath(); g.arc(wx, CY, 25.8, 0, 7); g.stroke()
		g.strokeStyle = '#000'; g.lineWidth = 1.1; g.beginPath(); g.arc(wx, CY, 29.6, 0, 7); g.stroke()
		g.fillStyle = _xsLg(g, 0, CY - 22, 0, CY + 22, [[0, '#f4f6f7'], [0.5, '#858c92'], [1, '#c9ced2']]); g.beginPath(); g.arc(wx, CY, 21.6, 0, 7); g.fill()   # rim lip
		g.fillStyle = '#131518'; g.beginPath(); g.arc(wx, CY, 19.8, 0, 7); g.fill()
		g.fillStyle = '#5f656b'; g.beginPath(); g.arc(wx, CY, 17.6, 0, 7); g.fill(); g.fillStyle = '#17191c'; g.beginPath(); g.arc(wx, CY, 11.5, 0, 7); g.fill()   # brake disc
		for i in 5:
			var a = i * PI * 2 / 5.0 + 0.2
			var v = int(js_round(178 + 55 * -sin(a)))
			g.save(); g.translate(wx, CY); g.rotate(a); g.fillStyle = 'rgb(' + str(v) + ',' + str(v + 3) + ',' + str(v + 6) + ')'
			_xsPoly(g, [[5, -2.4], [19.6, -6.4], [19.6, 6.4], [5, 2.4]]); g.fill()
			g.fillStyle = 'rgba(0,0,0,0.3)'; g.fillRect(6, -0.1, 13, 0.2); g.restore()
		g.strokeStyle = '#aeb4b9'; g.lineWidth = 1; g.beginPath(); g.arc(wx, CY, 19.6, 0, 7); g.stroke()
		g.fillStyle = '#2d3034'; g.beginPath(); g.arc(wx, CY, 5.6, 0, 7); g.fill(); g.fillStyle = '#9aa1a7'; g.beginPath(); g.arc(wx, CY, 3.2, 0, 7); g.fill()
		g.fillStyle = '#1d1f22'
		for i in 5:
			g.beginPath(); g.arc(wx + 4.1 * cos(i * 1.2566 + 0.2), CY + 4.1 * sin(i * 1.2566 + 0.2), 0.7, 0, 7); g.fill()
		g.save(); g.beginPath(); g.rect(0, 0, 420, 159); g.clip()
		g.strokeStyle = 'rgba(0,0,0,0.28)'; g.lineWidth = 2.6; g.beginPath(); g.arc(wx, CY, 35.6, PI, 0); g.stroke()
		g.strokeStyle = 'rgba(255,255,255,0.8)'; g.lineWidth = 1; g.beginPath(); g.arc(wx, CY, 37.2, PI * 1.05, PI * 1.95); g.stroke()
		g.restore()
	_xsAmbBody(g); g.strokeStyle = 'rgba(55,63,72,0.55)'; g.lineWidth = 1; g.stroke()
	var out = [c]
	for w in [380, 190]:
		var m = make_canvas(w, int(js_round(w * 317.0 / 760.0)))
		var mg = m.getContext('2d'); mg.imageSmoothingQuality = 'high'; mg.drawImage(out[out.size() - 1], 0, 0, m.width, m.height); out.append(m)
	return out
# black boxy off-roader seen from the side (heading +x), drawn once at 2x (760x400) in design units of 380x200 (1 unit = 1 cm of
# a 3.8 x 2.0 m box): flat long roof with rails, steep windscreen, three tinted side windows with B/C/D pillars, short overhangs,
# flared arches, side steps, round head lamp with a chrome bezel, rear spare wheel with a plain cover, big low-profile wheels with
# multi-spoke rims. Generic look-alike - no emblem, star, lettering or number plate. Smaller mips (380, 190 wide) are made from it
# once, so the one drawImage per frame always downsamples by at most 2x.
func xsSuvSprite(w = 1e9):
	if spriteReady(SPRITES.get("vehSuvSide")):
		return SPRITES.get("vehSuvSide")
	if not xsSuvSpr:
		xsSuvSpr = xsSuvPaint()
	var L = xsSuvSpr
	return L[0] if w > L[1].width * 0.98 else (L[1] if w > L[2].width * 0.98 else L[2])
# body silhouette: tail, flat roof, steep windscreen, bonnet, nose
func _xsSuvBody(g):
	g.beginPath(); g.moveTo(28, 156); g.lineTo(28, 30); g.arcTo(28, 24, 36, 24, 6); g.lineTo(268, 24); g.lineTo(302, 87); g.lineTo(368, 86); g.arcTo(377, 87, 377, 98, 6); g.lineTo(377, 150); g.arcTo(377, 156, 370, 156, 5); g.closePath()
func _xsSuvSeam(g, x, y0, y1):
	g.fillStyle = 'rgba(0,0,0,0.9)'; g.fillRect(x - 0.8, y0, 1.6, y1 - y0); g.fillStyle = 'rgba(255,255,255,0.13)'; g.fillRect(x + 0.9, y0, 0.9, y1 - y0)
func xsSuvPaint():
	var c = make_canvas(760, 400)
	var g = c.getContext('2d'); g.scale(2, 2)
	var CY = 161
	var WX = [90, 294]
	# dark underbody (the ground shadow itself is xsSuvShadow, so the sprite has no contact ellipse)
	g.fillStyle = _xsLg(g, 0, 150, 0, 194, [[0, 'rgba(3,3,4,0.96)'], [0.6, 'rgba(3,3,4,0.45)'], [1, 'rgba(3,3,4,0)']]); g.fillRect(76, 150, 238, 44)
	_xsSuvBody(g); g.fillStyle = _xsLg(g, 0, 24, 0, 156, [[0, '#2c3238'], [0.26, '#1c2025'], [0.40, '#3a4048'], [0.45, '#14171b'], [0.68, '#0c0e10'], [1, '#040405']]); g.fill()
	g.save(); _xsSuvBody(g); g.clip()
	g.fillStyle = _xsFade(g, 28, 377, '150,185,225', 0.30, 0.15, 0.85); g.fillRect(28, 89, 349, 4)                  # sharp shoulder-line highlight
	g.fillStyle = _xsLg(g, 0, 93, 0, 118, [[0, 'rgba(140,175,220,0.20)'], [1, 'rgba(140,175,220,0)']]); g.fillRect(34, 93, 262, 25)   # sky reflected in the doors
	g.fillStyle = _xsFade(g, 120, 300, '255,255,255', 0.07, 0.15, 0.85); g.fillRect(120, 118, 180, 10)
	g.fillStyle = _xsLg(g, 0, 138, 0, 156, [[0, '#1d2023'], [1, '#0a0b0c']]); g.fillRect(28, 138, 350, 19)   # satin lower cladding
	g.fillStyle = 'rgba(255,255,255,0.12)'; g.fillRect(28, 138, 350, 1)
	g.fillStyle = _xsFade(g, 36, 372, '255,255,255', 0.5, 0.15, 0.85); g.fillRect(28, 86, 349, 1.3)                  # top edge of the shoulder / bonnet
	g.restore()
	# roof: edge highlight, rails, antenna
	g.fillStyle = _xsFade(g, 34, 266, '255,255,255', 0.55, 0.15, 0.85); g.fillRect(34, 24, 232, 1.3)
	g.strokeStyle = '#26292d'; g.lineWidth = 2.6; g.beginPath(); g.moveTo(48, 18.5); g.lineTo(262, 18.5); g.stroke()
	g.strokeStyle = 'rgba(255,255,255,0.35)'; g.lineWidth = 0.8; g.beginPath(); g.moveTo(48, 17.4); g.lineTo(262, 17.4); g.stroke()
	g.fillStyle = '#101214'
	for x in [52, 112, 196, 258]:
		g.fillRect(x - 2, 19, 4, 5)
	g.strokeStyle = '#17191b'; g.lineWidth = 1.2; g.beginPath(); g.moveTo(58, 24); g.lineTo(53, 3); g.stroke(); g.fillStyle = '#17191b'; g.beginPath(); g.arc(53, 3, 1.5, 0, 7); g.fill()
	# side windows (tinted, diagonal glare) – rear quarter, rear door, front door
	var wins = [[[42, 34], [112, 34], [112, 83], [42, 83]], [[124, 34], [190, 34], [190, 83], [124, 83]], [[202, 34], [261, 34], [288, 83], [202, 83]]]
	g.fillStyle = '#050607'
	for w in wins:
		_xsPoly(g, _xsGrow(w, 1.5)); g.fill()
	g.save(); g.beginPath()
	for w in wins:
		g.moveTo(w[0][0], w[0][1])
		for i in range(1, 4):
			g.lineTo(w[i][0], w[i][1])
		g.closePath()
	g.clip()
	g.fillStyle = _xsLg(g, 0, 34, 0, 83, [[0, '#2b3946'], [0.35, '#131c25'], [1, '#07090c']]); g.fillRect(40, 30, 252, 56)
	g.fillStyle = 'rgba(255,255,255,0.15)'; _xsPoly(g, [[168, 30], [205, 30], [120, 90], [83, 90]]); g.fill()
	g.fillStyle = 'rgba(255,255,255,0.09)'; _xsPoly(g, [[214, 30], [226, 30], [141, 90], [129, 90]]); g.fill()
	g.fillStyle = 'rgba(255,255,255,0.12)'; _xsPoly(g, [[262, 30], [292, 30], [207, 90], [177, 90]]); g.fill()
	g.fillStyle = 'rgba(150,190,230,0.10)'; g.fillRect(40, 34, 252, 6)
	g.fillStyle = 'rgba(0,0,0,0.5)'
	for x in [78, 156, 232]:
		_xsRr(g, x - 7, 52, 14, 31, 4); g.fill()  # dim head restraints
	g.restore()
	# chrome beltline strip under the windows, window-top drip rail
	g.fillStyle = _xsLg(g, 0, 84, 0, 88.5, [[0, '#f1f4f6'], [0.5, '#8a9197'], [1, '#2e3338']]); g.fillRect(39, 84, 258, 3.6)
	g.fillStyle = 'rgba(0,0,0,0.55)'; g.fillRect(36, 31.5, 230, 1.2)
	# door seams (with a fine highlight) and the front door line
	_xsSuvSeam(g, 196, 30, 153); _xsSuvSeam(g, 118, 30, 153); _xsSuvSeam(g, 33, 30, 153); _xsSuvSeam(g, 297, 90, 153)
	g.fillStyle = 'rgba(0,0,0,0.85)'; g.fillRect(34, 152, 264, 1.2)
	# handles, fuel flap
	for x in [205, 127]:
		_xsRr(g, x, 96.5, 19, 4.6, 2.2); g.fillStyle = _xsLg(g, 0, 96, 0, 101.5, [[0, '#f2f4f5'], [0.5, '#9aa0a6'], [1, '#4a4f55']]); g.fill()
		g.fillStyle = 'rgba(0,0,0,0.5)'; g.fillRect(x + 1, 101.4, 17, 1.4); _xsRr(g, x - 3, 93.5, 4, 10, 1.5); g.fillStyle = 'rgba(0,0,0,0.55)'; g.fill()
	_xsRr(g, 58, 94, 22, 17, 3); g.strokeStyle = 'rgba(0,0,0,0.55)'; g.lineWidth = 0.9; g.stroke()
	# chrome side moulding (stops at the arches, which are drawn over it)
	g.fillStyle = _xsLg(g, 0, 128, 0, 131, [[0, 'rgba(232,236,239,0.9)'], [1, 'rgba(70,76,82,0.9)']]); g.fillRect(31, 128.5, 344, 2.2)
	# nose: head lamp with chrome bezel, amber indicator on the wing, bumper, grille edge
	g.fillStyle = _xsLg(g, 0, 132, 0, 156, [[0, '#272a2e'], [1, '#08090a']]); _xsRr(g, 366, 132, 13, 24, 3); g.fill()
	g.fillStyle = 'rgba(255,255,255,0.28)'; g.fillRect(367, 133, 11, 1)
	g.fillStyle = _xsLg(g, 366, 0, 378, 0, [[0, '#101214'], [1, '#2a2d31']]); g.fillRect(370, 112, 6, 18)                     # grille edge
	g.beginPath(); g.arc(365, 105, 14, 0, 7); g.fillStyle = _xsLg(g, 0, 91, 0, 119, [[0, '#f6f8f9'], [0.5, '#8a9096'], [1, '#d3d7da']]); g.fill()
	g.beginPath(); g.arc(365, 105, 11.2, 0, 7); g.fillStyle = '#2a2c2f'; g.fill()
	var hl = g.createRadialGradient(362, 101, 1, 365, 105, 10.5); hl.addColorStop(0, '#ffffff'); hl.addColorStop(0.45, '#fbf5dd'); hl.addColorStop(1, '#a29a74')
	g.beginPath(); g.arc(365, 105, 10.4, 0, 7); g.fillStyle = hl; g.fill()
	g.strokeStyle = 'rgba(110,100,70,0.7)'; g.lineWidth = 1; g.beginPath(); g.arc(365, 105, 6, 0, 7); g.stroke()
	g.fillStyle = 'rgba(255,255,255,0.85)'; g.beginPath(); g.arc(361.5, 101.5, 2, 0, 7); g.fill()
	_xsRr(g, 340, 79.5, 20, 7, 2); g.fillStyle = _xsLg(g, 0, 79, 0, 87, [[0, '#ffc766'], [1, '#a95d14']]); g.fill(); g.strokeStyle = '#a7adb2'; g.lineWidth = 0.9; g.stroke()
	_xsRr(g, 316, 100, 9, 3, 1.5); g.fillStyle = '#b8731f'; g.fill()                                                          # side repeater
	# door mirror and its arm
	g.fillStyle = '#0c0d0f'; g.fillRect(297, 79, 7, 5)
	_xsRr(g, 298, 56, 16, 25, 5.5); g.fillStyle = _xsLg(g, 0, 56, 0, 81, [[0, '#444b52'], [0.25, '#15181b'], [1, '#050506']]); g.fill()
	g.fillStyle = 'rgba(255,255,255,0.35)'; g.fillRect(301, 58.4, 9, 1)
	# rear: tail lamp, bumper
	_xsRr(g, 28, 92, 6, 24, 2); g.fillStyle = _xsLg(g, 0, 92, 0, 116, [[0, '#d63a2e'], [1, '#6e1511']]); g.fill()
	g.fillStyle = '#d99a3a'; g.fillRect(28, 86, 6, 5)
	g.fillStyle = _xsLg(g, 0, 134, 0, 156, [[0, '#2a2d31'], [1, '#08090a']]); _xsRr(g, 16, 134, 15, 22, 3); g.fill()
	# side steps
	g.fillStyle = '#0b0c0d'; g.fillRect(150, 149, 5, 8); g.fillRect(232, 149, 5, 8)
	_xsRr(g, 138, 155, 108, 9, 2.5); g.fillStyle = _xsLg(g, 0, 155, 0, 164, [[0, '#3a3e43'], [0.2, '#1b1d20'], [1, '#050506']]); g.fill()
	g.fillStyle = 'rgba(255,255,255,0.4)'; g.fillRect(140, 155.4, 104, 0.9); g.fillStyle = 'rgba(255,255,255,0.12)'
	for x in range(143, 243, 5):
		g.fillRect(x, 157.3, 1.6, 4)
	# wheel arches (dark), wheels, flared arch rims
	for wx in WX:
		g.save(); g.beginPath(); g.rect(0, 0, 380, 158); g.clip(); g.fillStyle = '#020203'; g.beginPath(); g.arc(wx, CY, 44, 0, 7); g.fill(); g.restore()
	for wx in WX:
		var tr = g.createRadialGradient(wx - 7, CY - 12, 4, wx, CY, 38); tr.addColorStop(0, '#2d2f33'); tr.addColorStop(0.5, '#151618'); tr.addColorStop(1, '#050506')
		g.fillStyle = tr; g.beginPath(); g.arc(wx, CY, 38, 0, 7); g.fill()                                              # low-profile tyre
		g.strokeStyle = 'rgba(255,255,255,0.07)'; g.lineWidth = 1; g.beginPath(); g.arc(wx, CY, 32.5, 0, 7); g.stroke()
		g.strokeStyle = '#000'; g.lineWidth = 1.2; g.beginPath(); g.arc(wx, CY, 37.5, 0, 7); g.stroke()
		g.fillStyle = _xsLg(g, 0, CY - 28, 0, CY + 28, [[0, '#f1f4f6'], [0.5, '#7f868c'], [1, '#c8cdd1']]); g.beginPath(); g.arc(wx, CY, 28, 0, 7); g.fill()   # rim lip
		var dk = g.createRadialGradient(wx - 5, CY - 7, 2, wx, CY, 25.5); dk.addColorStop(0, '#34383d'); dk.addColorStop(1, '#0a0b0d')
		g.fillStyle = dk; g.beginPath(); g.arc(wx, CY, 25.6, 0, 7); g.fill()
		g.fillStyle = '#6d7378'; g.beginPath(); g.arc(wx, CY, 19.5, 0, 7); g.fill(); g.fillStyle = '#1a1c1f'; g.beginPath(); g.arc(wx, CY, 12.5, 0, 7); g.fill()   # brake disc
		g.strokeStyle = 'rgba(0,0,0,0.35)'; g.lineWidth = 0.8; g.beginPath(); g.arc(wx, CY, 16, 0, 7); g.stroke()
		g.fillStyle = '#8f1d1d'; g.beginPath(); g.arc(wx, CY, 19.5, -0.75, 0.35); g.arc(wx, CY, 12.5, 0.35, -0.75, true); g.closePath(); g.fill()   # dark red caliper
		for i in 10:                                                                                      # 10 double spokes
			var a = i * PI / 5.0 + 0.31
			var v = int(js_round(168 + 70 * -sin(a)))
			g.save(); g.translate(wx, CY); g.rotate(a); g.fillStyle = 'rgb(' + str(v) + ',' + str(v + 3) + ',' + str(v + 6) + ')'
			_xsPoly(g, [[6, -1.2], [24.5, -4.6], [24.5, -2], [6, -0.1]]); g.fill(); _xsPoly(g, [[6, 0.1], [24.5, 2], [24.5, 4.6], [6, 1.2]]); g.fill()
			g.fillStyle = 'rgba(0,0,0,0.35)'; g.fillRect(8, -0.1, 16, 0.2); g.restore()
		g.strokeStyle = '#a4aaaf'; g.lineWidth = 1.3; g.beginPath(); g.arc(wx, CY, 24.6, 0, 7); g.stroke()
		g.fillStyle = '#2a2d31'; g.beginPath(); g.arc(wx, CY, 6.2, 0, 7); g.fill(); g.fillStyle = '#8d949a'; g.beginPath(); g.arc(wx, CY, 3.4, 0, 7); g.fill()
		g.fillStyle = '#1d1f22'
		for i in 5:
			g.beginPath(); g.arc(wx + 4.7 * cos(i * 1.2566), CY + 4.7 * sin(i * 1.2566), 0.8, 0, 7); g.fill()
		g.save(); g.beginPath(); g.rect(0, 0, 380, 163); g.clip()                                                         # squared flare over the arch
		g.strokeStyle = _xsLg(g, 0, CY - 52, 0, CY, [[0, '#2f3338'], [1, '#0e0f11']]); g.lineWidth = 7; g.beginPath(); g.arc(wx, CY, 47.5, PI, 0); g.stroke()
		g.strokeStyle = 'rgba(255,255,255,0.28)'; g.lineWidth = 0.9; g.beginPath(); g.arc(wx, CY, 51.2, PI * 1.06, PI * 1.94); g.stroke()
		g.restore()
	# spare wheel on the tail door with a plain cover (no emblem)
	g.fillStyle = '#0c0d0f'; g.fillRect(22, 90, 7, 28)
	_xsRr(g, 2, 62, 24, 86, 10); g.fillStyle = _xsLg(g, 2, 0, 26, 0, [[0, '#2e3136'], [0.4, '#141517'], [1, '#050506']]); g.fill()
	g.save(); _xsRr(g, 2, 62, 24, 86, 10); g.clip(); g.fillStyle = _xsLg(g, 0, 62, 0, 148, [[0, 'rgba(255,255,255,0.20)'], [0.18, 'rgba(255,255,255,0)'], [0.8, 'rgba(0,0,0,0)'], [1, 'rgba(0,0,0,0.4)']]); g.fillRect(2, 62, 24, 86)
	g.fillStyle = 'rgba(0,0,0,0.55)'; g.fillRect(2, 104, 24, 1.3); g.fillStyle = 'rgba(255,255,255,0.10)'; g.fillRect(2, 105.3, 24, 0.8); g.restore()
	var out = [c]
	for w in [380, 190]:
		var m = make_canvas(w, int(w * 200 / 380))
		var mg = m.getContext('2d'); mg.imageSmoothingQuality = 'high'; mg.drawImage(out[out.size() - 1], 0, 0, m.width, m.height); out.append(m)
	return out
# Vehicle ground shadow in the car's shape (SUV and ambulance, profile in XS_VEH[type].shd): footprint (3.8 x 1.8) darker right under the car + the side silhouette (box, roof,
# windscreen, bonnet, spare wheel, wheels) cast on the asphalt in the light direction of the trees' shadows (towards +x and the
# camera), soft edges and dark contact patches under the tyres. Baked once per driving direction into a plan-view alpha sprite
# (own box blur, no canvas filter); per frame it is drawn as 4 affine strips mapped onto the ground plane.
var XS_SHD = { "lx": 0.3, "lz": -0.24, "ppu": 40, "pad": 0.3, "N": 2 }   # 2 affine strips (was 4): shadow / beam sprites are soft, the perspective error stays invisible
var xsVehShd = {}
func xsVehShadowSprite(type, dir):
	var key = type + str(int(dir))
	if xsVehShd.has(key):
		return xsVehShd[key]
	var A = XS_VEH[type]
	var V = A.shd
	var S = XS_SHD
	var L = A.L
	var D = A.D
	var hR = V.hMax
	var X0 = -L / 2.0 - S.pad + minf(0, S.lx * hR)
	var X1 = L / 2.0 + S.pad + maxf(0, S.lx * hR)
	var Z0 = -D / 2.0 - S.pad + minf(0, S.lz * hR)
	var Z1 = D / 2.0 + S.pad + maxf(0, S.lz * hR)
	var w = ceili((X1 - X0) * S.ppu)
	var h = ceili((Z1 - Z0) * S.ppu)
	var at = func(fr): return (-L / 2.0 + fr * L) if dir > 0 else (L / 2.0 - fr * L)
	var layer = func(draw):
		var cv = make_canvas(w, h)
		var g = cv.getContext('2d')
		g.fillStyle = '#000'
		draw.call(g)
		return cv
	var pt = func(g, X, y, Z, first):
		var u = (X + S.lx * y - X0) * S.ppu
		var v = (Z + S.lz * y - Z0) * S.ppu
		if first:
			g.moveTo(u, v)
		else:
			g.lineTo(u, v)
	var sweep = func(g, prof, za, zb):
		var Z = za
		while Z <= zb + 1e-6:
			g.beginPath()
			for i in prof.size():
				pt.call(g, prof[i][0], prof[i][1], Z, i == 0)
			g.closePath()
			g.fill()
			Z += 2.0 / S.ppu
	var circ = func(fx, cy, r):
		var p = []
		for i in 18:
			var a = i * PI / 9.0
			p.append([at.call(fx) + r * cos(a), cy + r * sin(a)])
		return p
	var draw_cast = func(g):                                                                             # side outline (box, roof, windscreen, bonnet, wheels)
		var pr = []
		for e in V.prof:
			pr.append([at.call(e[0]), e[1]])
		sweep.call(g, pr, -D / 2.0 + 0.03, D / 2.0 - 0.03)
		if V.get("spare"):                                                                           # spare wheel on the tail door
			var sp = []
			for e in V.spare:
				sp.append([at.call(e[0]), e[1]])
			sweep.call(g, sp, -0.4, 0.4)
		for fx in V.wf:
			for zs in [-1, 1]:
				sweep.call(g, circ.call(fx, V.wy, V.wr), D / 2.0 - 0.28 if zs > 0 else -D / 2.0 + 0.02, D / 2.0 - 0.02 if zs > 0 else -D / 2.0 + 0.28)
	var cast = layer.call(draw_cast)
	var draw_foot = func(g):
		var xa = minf(at.call(V.f0), at.call(V.f1))
		var xb = maxf(at.call(V.f0), at.call(V.f1))
		g.fillRect((xa - X0) * S.ppu, (-D / 2.0 - Z0) * S.ppu, (xb - xa) * S.ppu, D * S.ppu)
	var foot = layer.call(draw_foot)
	var draw_cont = func(g):
		for fx in V.wf:
			for Z in [-D / 2.0 + 0.15, D / 2.0 - 0.15]:
				g.beginPath(); g.ellipse((at.call(fx) - X0) * S.ppu, (Z - Z0) * S.ppu, 0.3 * S.ppu, 0.13 * S.ppu, 0, 0, PI * 2); g.fill()
	var cont = layer.call(draw_cont)
	var aC = xsBlurAlpha(cast, w, h, int(js_round(0.17 * S.ppu)))
	var aF = xsBlurAlpha(foot, w, h, int(js_round(0.13 * S.ppu)))
	var aK = xsBlurAlpha(cont, w, h, maxi(1, int(js_round(0.03 * S.ppu))))
	var out = make_canvas(w, h)
	var og = out.getContext('2d')
	var img = og.createImageData(w, h)
	var px = img.data
	for i in w * h:
		px[i * 4 + 3] = clampi(int(js_round(255 * (1 - (1 - 0.55 * aC[i]) * (1 - 0.35 * aF[i]) * (1 - 0.75 * aK[i])))), 0, 255)
	img.data = px
	og.putImageData(img, 0, 0)
	xsVehShd[key] = {"c": out, "X0": X0, "X1": X1, "Z0": Z0, "Z1": Z1, "w": w, "h": h}
	return xsVehShd[key]
# SUV head lamp light on the asphalt: two faint, low cones (one per lamp) that start a little ahead of the nose, widen and fade
# out with soft edges (it is daytime). Baked once per direction into a plan-view sprite and mapped onto the ground like the shadow,
# so the perspective is right; drawn after the shadow so the shadow never darkens it.
var XS_BEAM = { "len": 4.6, "half": 0.2, "a": 0.2, "ppu": 40, "zl": 0.6, "blur": 0.12 }
var xsSuvBeamS = null
func xsSuvBeamSprite(dir):
	if not xsSuvBeamS:
		xsSuvBeamS = {}
	dir = int(dir)
	if xsSuvBeamS.has(dir):
		return xsSuvBeamS[dir]
	var A = XS_VEH.suv
	var B = XS_BEAM
	var ppu = B.ppu
	var fx = dir * (A.L / 2.0 - 0.03)
	var reach = B.len + 0.5
	var side = B.zl + tan(B.half) * B.len + 0.5
	var X0 = fx - 0.3 if dir > 0 else fx - reach
	var X1 = fx + reach if dir > 0 else fx + 0.3
	var Z0 = -side
	var Z1 = side
	var w = ceili((X1 - X0) * ppu)
	var h = ceili((Z1 - Z0) * ppu)
	var c = make_canvas(w, h)
	var g = c.getContext('2d')
	for zl in [-B.zl, B.zl]:
		var ox = (fx - X0) * ppu
		var oy = (zl - Z0) * ppu
		var r = B.len * ppu
		var a0 = 0.0 if dir > 0 else PI
		var k = g.createRadialGradient(ox, oy, 0, ox, oy, r)
		k.addColorStop(0, 'rgba(0,0,0,0)'); k.addColorStop(0.06, 'rgba(0,0,0,0.8)'); k.addColorStop(0.22, 'rgba(0,0,0,1)')
		k.addColorStop(0.55, 'rgba(0,0,0,0.35)'); k.addColorStop(1, 'rgba(0,0,0,0)')
		g.fillStyle = k; g.beginPath(); g.moveTo(ox, oy); g.arc(ox, oy, r, a0 - B.half, a0 + B.half); g.closePath(); g.fill()
	var a = xsBlurAlpha(c, w, h, int(js_round(B.blur * ppu)))
	var img = g.createImageData(w, h)
	var px = img.data
	for i in w * h:
		px[i * 4] = 255; px[i * 4 + 1] = 244; px[i * 4 + 2] = 214; px[i * 4 + 3] = clampi(int(js_round(255 * B.a * minf(1, a[i]))), 0, 255)
	img.data = px
	g.clearRect(0, 0, w, h); g.putImageData(img, 0, 0)
	xsSuvBeamS[dir] = {"c": c, "X0": X0, "X1": X1, "Z0": Z0, "Z1": Z1, "w": w, "h": h}
	return xsSuvBeamS[dir]
# alpha channel of a canvas, box-blurred twice in both axes (used once when baking, never per frame)
func xsBlurAlpha(c, w, h, rad):
	var src = c.getContext('2d').getImageData(0, 0, w, h).data
	var a = PackedFloat32Array(); a.resize(w * h)
	var t = PackedFloat32Array(); t.resize(w * h)
	for i in w * h:
		a[i] = src[i * 4 + 3] / 255.0
	# PORT: the JS inner helper `pass` filled its output array in place; PackedFloat32Array is a value type, so it returns it
	for k in 2:
		t = _xsBlurPass(a, t, w, h, w, 1, rad)
		a = _xsBlurPass(t, a, h, w, 1, w, rad)
	return a
func _xsBlurPass(inp, out, n, m, stride, step, rad):
	var dv = float(2 * rad + 1)
	for j in m:
		var s = 0.0
		var b = j * stride
		for i in range(-rad, rad + 1):
			s += inp[b + mini(n - 1, maxi(0, i)) * step]
		for i in n:
			out[b + i * step] = s / dv
			s += inp[b + mini(n - 1, i + rad + 1) * step] - inp[b + maxi(0, i - rad) * step]
	return out
# draws a baked plan-view sprite onto the ground around the vehicle as XS_SHD.N affine strips (keeps the perspective right)
func xsPlanDraw(o, s):
	var N = XS_SHD.N
	var gp = func(X, Z): return [sx(o.x + X, o.z + Z), projY(o.z + Z, 0.004)]
	for k in N:
		var za = s.Z0 + (s.Z1 - s.Z0) * k / float(N)
		var zb = s.Z0 + (s.Z1 - s.Z0) * (k + 1) / float(N)
		if o.z + za + K_CAM < NEAR + 0.05:
			continue
		var va = float(s.h) * k / N
		var hs = float(s.h) / N
		var A = gp.call(s.X0, za)
		var B = gp.call(s.X1, za)
		var C = gp.call(s.X0, zb)
		ctx.save(); ctx.transform((B[0] - A[0]) / s.w, (B[1] - A[1]) / s.w, (C[0] - A[0]) / hs, (C[1] - A[1]) / hs, A[0], A[1])
		ctx.drawImage(s.c, 0, va, s.w, hs, 0, 0, s.w, hs); ctx.restore()
func xsVehShadow(o):
	xsPlanDraw(o, xsVehShadowSprite(o.veh, 1 if o.dir > 0 else -1))
func xsSuvBeam(o):
	xsPlanDraw(o, xsSuvBeamSprite(1 if o.dir > 0 else -1))
func xsDrawAmbulance(o):
	xsDrawVehicle(o)
func xsDrawVehicle(o):
	var A = XS_VEH[o.veh]
	var suv = o.veh == 'suv'
	if o.wait > 0 or absf(o.x) > A.X0 + 0.5:
		return
	var zf = o.z - A.D / 2.0
	var zb = o.z + A.D / 2.0
	if zf + K_CAM < NEAR + 0.3:
		return
	var x0 = o.x - A.L / 2.0
	var x1 = o.x + A.L / 2.0
	var AH = A.H
	ctx.save()
	xsVehClip(o)
	xsVehShadow(o)
	if suv:
		xsSuvBeam(o)
	# elevated-perspective PNG already shows the roof, windscreen, bonnet and both ends: skip every procedural 3D top / end-cap polygon
	var png = spriteReady(SPRITES.get("vehSuvSide")) if suv else spriteReady(SPRITES.get("vehAmbSide"))
	if not png:   # procedural 3D tops only as a fallback until the PNG has loaded
		var fx = x0 if o.x > 0.05 else (x1 if o.x < -0.05 else null)                                       # end face towards the street axis
		var scr = func(p): return [sx(p[0], p[2]), projY(p[2], p[1])]
		var area = func(q):
			var ar = 0.0
			for i in 4:
				var pu = scr.call(q[i])
				var pv = scr.call(q[(i + 1) % 4])
				ar += pu[0] * pv[1] - pv[0] * pu[1]
			return ar
		if suv: # top surfaces that match the sprite outline exactly: roof (D pillar .. top of windscreen), sloped windscreen, bonnet
			var at = func(fr): return (x0 + fr * A.L) if o.dir > 0 else (x1 - fr * A.L)
			var hRoof = AH * 0.88
			var hBon = AH * 0.57   # sprite: roof y=24, bonnet y=86 (of 200)
			var fR0 = 0.074
			var fR1 = 0.705
			var fB0 = 0.795
			var fB1 = 0.992
			var zi = 0.22                           # sprite x 28 / 268 / 302 / 377 (of 380)
			var roofQ = [P(at.call(fR0), hRoof, zf), P(at.call(fR1), hRoof, zf), P(at.call(fR1), hRoof, zb), P(at.call(fR0), hRoof, zb)]
			var wsAt = func(u, v): return P(at.call(fR1 + (fB0 - fR1) * u), hRoof + (hBon - hRoof) * u, zf + (zb - zf) * v)
			var wsQ = [wsAt.call(0, 0), wsAt.call(1, 0), wsAt.call(1, 1), wsAt.call(0, 1)]
			var wsVisible = area.call(wsQ) * area.call(roofQ) > 0                                                    # same winding as the roof = faces the camera
			var roof = func():
				quad(roofQ, '#252a31')
				quad([P(at.call(0.11), hRoof, zf + zi), P(at.call(0.67), hRoof, zf + zi), P(at.call(0.67), hRoof, zb - zi), P(at.call(0.11), hRoof, zb - zi)], '#38414b')
			var bonnet = func():
				quad([P(at.call(fB0), hBon, zf), P(at.call(fB1), hBon, zf), P(at.call(fB1), hBon, zb), P(at.call(fB0), hBon, zb)], '#22272d')
				quad([P(at.call(0.82), hBon, zf + zi), P(at.call(0.965), hBon, zf + zi), P(at.call(0.965), hBon, zb - zi), P(at.call(0.82), hBon, zb - zi)], '#333c46')
				quad([P(at.call(0.975), hBon, zf), P(at.call(fB1), hBon, zf), P(at.call(fB1), hBon, zb), P(at.call(0.975), hBon, zb)], 'rgba(190,205,220,0.35)')  # lit front edge
			var screen = func():
				quad(wsQ, '#15181b')                                                       # A pillars + tinted glass + diagonal glare
				quad([wsAt.call(0.06, 0.07), wsAt.call(0.97, 0.07), wsAt.call(0.97, 0.93), wsAt.call(0.06, 0.93)], '#0e151c')
				quad([wsAt.call(0.06, 0.30), wsAt.call(0.97, 0.16), wsAt.call(0.97, 0.30), wsAt.call(0.06, 0.46)], 'rgba(255,255,255,0.16)')
				quad([wsAt.call(0.06, 0.52), wsAt.call(0.97, 0.38), wsAt.call(0.97, 0.43), wsAt.call(0.06, 0.57)], 'rgba(255,255,255,0.09)')
			if wsVisible:
				roof.call(); screen.call(); bonnet.call()
			else:
				bonnet.call(); roof.call()
			if fx != null:
				var front = (fx == x1) == (o.dir > 0)
				var ex = at.call(fB1) if front else at.call(fR0)
				var hh = hBon if front else hRoof
				quad([P(ex, 0.3, zf), P(ex, hh, zf), P(ex, hh, zb), P(ex, 0.3, zb)], '#202327')
				if front: # nose: grille with chrome slats between the head lamps, far head lamp
					quad([P(ex, 0.62, zf + 0.42), P(ex, 1.06, zf + 0.42), P(ex, 1.06, zb - 0.42), P(ex, 0.62, zb - 0.42)], '#0d0f12')
					for hy in [0.74, 0.86, 0.98]:
						quad([P(ex, hy, zf + 0.44), P(ex, hy + 0.025, zf + 0.44), P(ex, hy + 0.025, zb - 0.44), P(ex, hy, zb - 0.44)], 'rgba(200,208,215,0.55)')
					quad([P(ex, 0.8, zb - 0.36), P(ex, 1.07, zb - 0.36), P(ex, 1.07, zb - 0.1), P(ex, 0.8, zb - 0.1)], '#d9d3b4')
					quad([P(ex, 0.3, zf), P(ex, 0.5, zf), P(ex, 0.5, zb), P(ex, 0.3, zb)], '#141619')
		else: # estate car: top surfaces that match the sprite outline exactly: roof with rails, raked windscreen, sloping bonnet, tailgate, nose
			var at = func(fr): return (x0 + fr * A.L) if o.dir > 0 else (x1 - fr * A.L)
			var hh = func(y): return (175 - y) / 100.0           # sprite y (of 175) -> height in m
			var hRoof = hh.call(24.5)
			var hWs = hh.call(88)
			var hBo = hh.call(99)
			var hTg = hh.call(110)
			var hNo = hh.call(120)
			var fR0 = 36 / 420.0
			var fR1 = 204 / 420.0
			var fB0 = 283 / 420.0
			var fB1 = 392 / 420.0
			var fN = 0.995
			var fT = 0.008
			var zi = 0.2
			var hb = func(fr): return hWs + (hBo - hWs) * (fr - fB0) / (fB1 - fB0)
			var roofQ = [P(at.call(fR0), hRoof, zf), P(at.call(fR1), hRoof, zf), P(at.call(fR1), hRoof, zb), P(at.call(fR0), hRoof, zb)]
			var wsAt = func(u, v): return P(at.call(fR1 + (fB0 - fR1) * u), hRoof + (hWs - hRoof) * u, zf + (zb - zf) * v)
			var wsQ = [wsAt.call(0, 0), wsAt.call(1, 0), wsAt.call(1, 1), wsAt.call(0, 1)]
			var wsVisible = area.call(wsQ) * area.call(roofQ) > 0
			var roof = func():
				quad(roofQ, '#e6e9eb')
				quad([P(at.call(0.15), hRoof, zf + zi), P(at.call(0.46), hRoof, zf + zi), P(at.call(0.46), hRoof, zb - zi), P(at.call(0.15), hRoof, zb - zi)], '#f6f7f8')
				for zr in [zf + 0.17, zb - 0.2]:
					quad([P(at.call(0.11), hRoof + 0.005, zr), P(at.call(0.47), hRoof + 0.005, zr), P(at.call(0.47), hRoof + 0.005, zr + 0.035), P(at.call(0.11), hRoof + 0.005, zr + 0.035)], '#8c949a')
			var bonnet = func():
				quad([P(at.call(fB0), hWs, zf), P(at.call(fB1), hBo, zf), P(at.call(fB1), hBo, zb), P(at.call(fB0), hWs, zb)], '#e4e7e9')
				quad([P(at.call(0.70), hb.call(0.70), zf + zi), P(at.call(0.92), hb.call(0.92), zf + zi), P(at.call(0.92), hb.call(0.92), zb - zi), P(at.call(0.70), hb.call(0.70), zb - zi)], '#f5f6f7')
				quad([P(at.call(0.9), hb.call(0.9), zf), P(at.call(fB1), hBo, zf), P(at.call(fB1), hBo, zb), P(at.call(0.9), hb.call(0.9), zb)], 'rgba(255,255,255,0.45)')
			var screen = func():
				quad(wsQ, '#c9cdd0')                                                       # A pillars + tinted glass + diagonal glare
				quad([wsAt.call(0.05, 0.07), wsAt.call(0.97, 0.07), wsAt.call(0.97, 0.93), wsAt.call(0.05, 0.93)], '#17222b')
				quad([wsAt.call(0.05, 0.30), wsAt.call(0.97, 0.16), wsAt.call(0.97, 0.30), wsAt.call(0.05, 0.46)], 'rgba(255,255,255,0.18)')
				quad([wsAt.call(0.05, 0.52), wsAt.call(0.97, 0.38), wsAt.call(0.97, 0.43), wsAt.call(0.05, 0.57)], 'rgba(255,255,255,0.10)')
			if wsVisible:
				roof.call(); screen.call(); bonnet.call()
			else:
				bonnet.call(); roof.call()
			if fx != null:
				var front = (fx == x1) == (o.dir > 0)
				if front:
					var ex = at.call(fN)
					quad([P(ex, 0.25, zf), P(ex, hNo, zf), P(ex, hNo, zb), P(ex, 0.25, zb)], '#d6d9dc')
					quad([P(at.call(fB1), hBo, zf), P(ex, hNo, zf), P(ex, hNo, zb), P(at.call(fB1), hBo, zb)], '#e8eaec')
					quad([P(ex, 0.5, zf + 0.34), P(ex, 0.74, zf + 0.34), P(ex, 0.74, zb - 0.34), P(ex, 0.5, zb - 0.34)], '#17191c')             # grille
					quad([P(ex, 0.28, zf + 0.3), P(ex, 0.42, zf + 0.3), P(ex, 0.42, zb - 0.3), P(ex, 0.28, zb - 0.3)], '#1b1d20')                # lower intake
					quad([P(ex, hh.call(113), zb - 0.5), P(ex, hh.call(98), zb - 0.5), P(ex, hh.call(98), zb - 0.08), P(ex, hh.call(113), zb - 0.08)], '#cfd6db')     # far head lamp
					quad([P(ex, hh.call(111), zb - 0.34), P(ex, hh.call(101), zb - 0.34), P(ex, hh.call(101), zb - 0.18), P(ex, hh.call(111), zb - 0.18)], '#fbf6e2')
				else:
					var ex = at.call(fT)
					var Pl = func(t, z): return P(at.call(fT + (fR0 - fT) * t), hTg + (hRoof - hTg) * t, z)
					quad([P(ex, 0.25, zf), P(ex, hTg, zf), P(ex, hTg, zb), P(ex, 0.25, zb)], '#cdd1d4')
					quad([Pl.call(0, zf), Pl.call(1, zf), Pl.call(1, zb), Pl.call(0, zb)], '#dfe2e4')
					quad([Pl.call(0.25, zf + 0.2), Pl.call(0.88, zf + 0.2), Pl.call(0.88, zb - 0.2), Pl.call(0.25, zb - 0.2)], '#18222b')                              # tailgate window
					for pr in [[zf + 0.03, zf + 0.17], [zb - 0.17, zb - 0.03]]:
						quad([Pl.call(0.02, pr[0]), Pl.call(0.5, pr[0]), Pl.call(0.5, pr[1]), Pl.call(0.02, pr[1])], '#b8261f')   # tail lamps
					quad([P(ex, 0.3, zf + 0.2), P(ex, 0.4, zf + 0.2), P(ex, 0.4, zb - 0.2), P(ex, 0.3, zb - 0.2)], '#1b1d20')
	var xl = sx(x0, zf)
	var xr = sx(x1, zf)
	var yt = projY(zf, AH)
	var yb = projY(zf, 0)
	var spr = xsSuvSprite(xr - xl) if suv else xsAmbSprite(xr - xl)
	var sw = xr - xl
	# PNG: natural aspect ratio, bottom of the wheels on the ground line yb; painted fallback keeps the old box
	var sh = sw * img_h(spr) / float(img_w(spr)) if png else yb - yt
	var sy = yb - sh if png else yt
	ctx.save()
	if o.dir > 0:
		ctx.drawImage(spr, xl, sy, sw, sh)
	else:
		ctx.translate(xr, 0); ctx.scale(-1, 1); ctx.drawImage(spr, 0, sy, sw, sh)
	ctx.restore()
	var u = scaleX * persp(zf)
	if not suv and spr == SPRITES.get("vehAmbSide"): # redesigned PNG already has the light bar: only the alternating blue / red flash glow on its two lenses
		var ph = int(floor(time * 7)) % 2   # lens boxes in the 760x317 elevated sprite: blue x 298-322, red x 335-358, y 2-62
		for e in [[298, 322, '#3d7bff' if ph else '#ff4339'], [335, 358, '#ff4339' if ph else '#3d7bff']]:
			var fa = e[0] / 760.0
			var fb = e[1] / 760.0
			var col = e[2]
			var cxp = xl + (fa + fb) / 2.0 * sw if o.dir > 0 else xr - (fa + fb) / 2.0 * sw
			var cyp = sy + 32 / 317.0 * sh
			var rw = (fb - fa) * sw
			var rh = 60 / 317.0 * sh
			ctx.fillStyle = col; ctx.globalAlpha = 0.38
			ctx.beginPath(); ctx.ellipse(cxp, cyp, rw * 1.1, rh * 0.75, 0, 0, PI * 2); ctx.fill()
			ctx.globalAlpha = 0.55
			ctx.beginPath(); ctx.ellipse(cxp, cyp, rw * 0.55, rh * 0.4, 0, 0, PI * 2); ctx.fill()
			ctx.globalAlpha = 1
	elif not suv: # roof light bar (3D, standing on the roof): dark housing, two lenses flashing blue / red alternately, small halo
		var atF = func(fr): return (x0 + fr * A.L) if o.dir > 0 else (x1 - fr * A.L)
		var zc = (zf + zb) / 2.0
		var zn = zc - 0.17
		var zr = zc + 0.17
		var y0 = 1.5
		var y1 = 1.6
		var ph = int(floor(time * 7)) % 2
		var cols = ['#ff4339' if ph else '#3d7bff', '#3d7bff' if ph else '#ff4339']
		var bx0 = atF.call(0.267)
		var bx1 = atF.call(0.467)
		quad([P(bx0, y0, zn), P(bx1, y0, zn), P(bx1, y1, zn), P(bx0, y1, zn)], '#1f2328')
		quad([P(bx0, y1, zn), P(bx1, y1, zn), P(bx1, y1, zr), P(bx0, y1, zr)], '#2b3137')
		var u2 = scaleX * persp(zn)
		var lens = [[0.28, 0.364], [0.37, 0.455]]
		for k in 2:
			var la = atF.call(lens[k][0])
			var lb = atF.call(lens[k][1])
			quad([P(la, 1.515, zn), P(lb, 1.515, zn), P(lb, 1.585, zn), P(la, 1.585, zn)], cols[k])
			ctx.globalAlpha = 0.85; quad([P(la, y1, zn + 0.03), P(lb, y1, zn + 0.03), P(lb, y1, zr - 0.03), P(la, y1, zr - 0.03)], cols[k]); ctx.globalAlpha = 1
			ctx.fillStyle = cols[k]; ctx.globalAlpha = 0.22; ctx.beginPath(); ctx.arc(sx((la + lb) / 2.0, zn), projY(zn, 1.55), 0.26 * u2, 0, PI * 2); ctx.fill(); ctx.globalAlpha = 1
	ctx.restore()
# the houses in front of the cross street hide everything outside road + sidewalks
func xsVehClip(o):
	var c0 = o.wc0 - distance
	if c0 + K_CAM > NEAR + 0.2:
		var cl = sx(-(ROAD_HALF + SW_W), c0)
		var cr = sx(ROAD_HALF + SW_W, c0)
		ctx.beginPath(); ctx.rect(cl, 0, cr - cl, H); ctx.clip()
# warnings before the vehicle is visible: ambulance = flashing blue / red wash on the house wall on its side,
# SUV = its head lamp beams on the asphalt ahead of it (no flashing)
func xsAmbGlow():
	for o in obstacles:
		var C = XS_VEH.get(o.get("veh"))
		if not C or o.get("got", false):
			continue
		var c0 = o.wc0 - distance
		if c0 + K_CAM < NEAR + 1 or c0 > 95:
			continue
		if o.veh == 'suv': # while hidden: only its light cone shows (once visible it is drawn with the car, above its shadow)
			if o.wait > 0 or absf(o.x) > C.X0 + 0.5:
				ctx.save(); xsVehClip(o); xsSuvBeam(o); ctx.restore()
			continue
		if absf(o.x) - C.L / 2.0 < ROAD_HALF + SW_W - 0.5:
			continue   # (the car is in view: its own light bar flashes, no wash on the wall)
		var s = -1 if o.x < 0 else 1
		var wx = s * (ROAD_HALF + SW_W)
		var ph = int(floor(time * 7)) % 2
		quad([P(wx, 0.3, c0 - 7), P(wx, 4.4, c0 - 7), P(wx, 4.4, c0 - 0.4), P(wx, 0.3, c0 - 0.4)], 'rgba(70,120,255,0.20)' if ph else 'rgba(255,70,60,0.17)')

# ----- extras drawn together with the houses (depth sorted with them) -----
func xsCityItems(items, zFar):
	xsFrame()
	for q in XS_LIST:
		if q.c1 > zFar or q.c1 < -6:
			continue
		items.append({"z": q.c1 + 0.1, "kind": 'x', "fn": func(): xsDrawFrontage(q, q.c1 < 60)})
		if q.v == 'A':
			xsItemsA(items, q)
		else:
			xsItemsB(items, q)

# ----- variant A: simple cross street -----
func xsGroundA(q):
	# dashed centre line of the cross street
	for s in [-1, 1]:
		var x = ROAD_HALF + 2
		while x < 40:
			if not (maxf(sx(s * x, q.mid), sx(s * (x + 1.6), q.mid)) < -40 or minf(sx(s * x, q.mid), sx(s * (x + 1.6), q.mid)) > W + 40):
				quad([P(s * x, 0.004, q.mid - 0.05), P(s * (x + 1.6), 0.004, q.mid - 0.05), P(s * (x + 1.6), 0.004, q.mid + 0.05), P(s * x, 0.004, q.mid + 0.05)], 'rgba(225,222,210,0.78)')
			x += 3.2
func xsItemsA(items, q):
	# parked cars at the far kerb of the cross street
	for s in [-1, 1]:
		var id = q.m * 13 + (1 if s > 0 else 0)
		if q.r0 > 90 or hsh(id * 7) < 0.3:
			continue
		var cx = s * (8 + hsh(id * 3) * 3)
		var zc = q.r1 - 1.15
		var cols = XS_CAR_COLS[int(floor(hsh(id * 11) * XS_CAR_COLS.size()))]
		items.append({"z": zc, "kind": 'x', "fn": func(): xsDrawCar(cx, zc, cols)})

# ----- variant B: avenue with tram tracks -----
func xsGroundB(q):
	# tram avenue: two tracks in a lighter cobbled bed, rails across the whole width
	for tz in [q.mid - 2.4, q.mid + 2.4]:
		quad([P(-XS_XMAX, 0.003, tz - 1.25), P(XS_XMAX, 0.003, tz - 1.25), P(XS_XMAX, 0.003, tz + 1.25), P(-XS_XMAX, 0.003, tz + 1.25)], 'rgba(160,156,146,0.42)')
		for rz in [tz - 0.72, tz + 0.72]:
			quad([P(-XS_XMAX, 0.012, rz - 0.05), P(XS_XMAX, 0.012, rz - 0.05), P(XS_XMAX, 0.012, rz + 0.05), P(-XS_XMAX, 0.012, rz + 0.05)], '#5d6064')
			quad([P(-XS_XMAX, 0.0125, rz - 0.015), P(XS_XMAX, 0.0125, rz - 0.015), P(XS_XMAX, 0.0125, rz + 0.015), P(-XS_XMAX, 0.0125, rz + 0.015)], 'rgba(235,235,240,0.55)')
func xsItemsB(items, q):
	# a tram standing at the stop on the far track, right side
	if q.r0 < 90:
		var tz = q.mid + 2.4
		items.append({"z": tz, "kind": 'x', "fn": func(): xsDrawTram(18, tz)})

# ----- a generic parked car: two boxes, dark wheels, soft shadow -----
var XS_CAR_COLS = [['#7a2e2e', '#8d3b3b', '#5c2121'], ['#2f4f6f', '#3d6288', '#223a52'], ['#d8d4c8', '#ece8dc', '#a8a498'], ['#3b5d3a', '#4b7449', '#2a432a']]
func xsDrawCar(cx, z, c):
	if z + K_CAM < NEAR + 0.5:
		return
	var zf = z - 0.9
	shadow(cx, z, 2.4, 0.35)
	for dx in [-1.45, 1.45]:
		quad([P(cx + dx - 0.36, 0, zf - 0.01), P(cx + dx - 0.36, 0.55, zf - 0.01), P(cx + dx + 0.36, 0.55, zf - 0.01), P(cx + dx + 0.36, 0, zf - 0.01)], '#17191b')
	drawBox(cx, z, 4.3, 1.8, 0.75, 0.25, {"front": c[0], "top": c[1], "side": c[2]})
	drawBox(cx - 0.15, z, 2.3, 1.6, 0.6, 1.0, {"front": '#33475a', "top": c[1], "side": '#26333f'})
	quad([P(cx + 1.9, 0.5, zf - 0.01), P(cx + 1.9, 0.75, zf - 0.01), P(cx + 2.1, 0.75, zf - 0.01), P(cx + 2.1, 0.5, zf - 0.01)], '#f2e6b0') # lamp

# ----- a generic tram standing in the cross street: cream body, red band, window strip -----
func xsDrawTram(cx, z):
	if z + K_CAM < NEAR + 0.5:
		return
	var zf = z - 1.2
	var L = 18
	var x0 = cx - L / 2.0
	var x1 = cx + L / 2.0
	shadow(cx, z, 9.5, 0.3)
	drawBox(cx, z, L, 2.4, 3.1, 0.45, {"front": '#e6dfcf', "top": '#bdb7a8', "side": '#a9a395'})
	quad([P(x0, 0.45, zf - 0.01), P(x0, 1.1, zf - 0.01), P(x1, 1.1, zf - 0.01), P(x1, 0.45, zf - 0.01)], '#b83a2c')
	for i in 8:
		var a = x0 + 0.5 + i * 2.2
		var b = a + 1.7
		quad([P(a, 1.6, zf - 0.01), P(a, 2.9, zf - 0.01), P(b, 2.9, zf - 0.01), P(b, 1.6, zf - 0.01)], '#33475a')
		quad([P(a, 2.35, zf - 0.012), P(a, 2.9, zf - 0.012), P(b, 2.9, zf - 0.012), P(b, 2.35, zf - 0.012)], 'rgba(255,255,255,0.14)')
	quad([P(x0, 3.4, zf - 0.01), P(x0, 3.55, zf - 0.01), P(x1, 3.55, zf - 0.01), P(x1, 3.4, zf - 0.01)], '#8f8a7d')
	for dx in [-6.2, -4.7, 4.7, 6.2]:
		quad([P(cx + dx - 0.45, 0, zf - 0.015), P(cx + dx - 0.45, 0.5, zf - 0.015), P(cx + dx + 0.45, 0.5, zf - 0.015), P(cx + dx + 0.45, 0, zf - 0.015)], '#222629')

func _init_intersection():
	XS_AMB = XS_VEH.ambulance


# ===================== market.js =====================

# ---------- Environments + the farmers' market ----------
# The street is divided into segments of XS_BLOCK_ROWS rows; a segment starts right after the cross street of the previous intersection
# (row XS_AT + 2). ENV_CYCLE says which environment the segments have, in order, repeating: 5 city segments (~700 u = about 60 s of riding),
# then 4 segments of the farmers' market (~480 u), then 3 of city again. More environments: add an entry to ENVIRONMENTS (flags such as
# traffic / ground tint) and a draw function pair like mkRow / mkFarRow, then list it in ENV_CYCLE.
var ENVIRONMENTS = {
	"city": {"id": 'city', "traffic": true},
	"market": {"id": 'market', "traffic": 'pumpkin', "tint": 'rgba(190,140,90,0.22)', "road": 'rgba(146,112,80,0.34)', "joint": 'rgba(36,24,12,0.30)'}   # road "cars" are rolling pumpkins (traffic.js), oil is a banana peel (logic.js)
}
var ENV_CYCLE = [['city', 5], ['market', 4], ['city', 3]]
var ENV_CYCLE_LEN = 12                                              # PORT: = sum of ENV_CYCLE counts; recomputed in _init_market()
var ENV_ROW0 = 0                                                    # = XS_AT + 2, set in _init_market()
var envForce = null                                                 # debug: 'market' / 'city' everywhere
func envSeg(i):
	return floori((i - ENV_ROW0) / float(XS_BLOCK_ROWS))
func envOfSeg(s):
	if envForce: return envForce
	if s < 0: return 'city'
	var k = int(s) % ENV_CYCLE_LEN
	for c in ENV_CYCLE:
		if k < c[1]: return c[0]
		k -= c[1]
	return 'city'
func envOfRow(i): return 'city'   # 3D version: no farmers' market yet (was: envOfSeg(envSeg(i)))
func envAtZ(zw): return envOfRow(floor(zw / 6.0))                  # zw = world z (distance + z)
# market stretches (z relative to the rider) that intersect [zNear, zFar]
func mkIntervals(zNear, zFar):
	var out = []
	var s0 = envSeg(floor((distance + zNear) / 6.0))
	var s1 = envSeg(floor((distance + zFar) / 6.0))
	for s in range(s0, s1 + 1):
		if envOfSeg(s) == 'market':
			var za = 6 * (XS_BLOCK_ROWS * s + ENV_ROW0) - distance
			var zb = 6 * (XS_BLOCK_ROWS * s + ENV_ROW0 + XS_BLOCK_ROWS) - distance
			out.append([maxf(za, zNear), minf(zb, zFar), s, za])
	return out
# the parts of [za, zb] that are market / not market
func envSplit(za, zb, want):
	var out = []
	var cur = za
	for iv in mkIntervals(za, zb):
		if want == 'market': out.append([iv[0], iv[1]])
		else:
			if iv[0] > cur: out.append([cur, iv[0]])
			cur = maxf(cur, iv[1])
	if want != 'market' and cur < zb: out.append([cur, zb])
	return out

# ---------- palettes (natural, partly faded canvas; produce in real colours) ----------
var MK_AWN = [['#c4473a', '#efe6d4'], ['#3f7a52', '#ece4cf'], ['#d9a43c', '#f3ead0'], ['#3c6a96', '#e9e4d6'], ['#a85a3a', '#eadccb'],
	['#8a9a6a', '#ece6d2'], ['#6b7d8a', '#e8e4da'], ['#b46a78', '#efe1dc'], ['#7a5a46', '#e6dccb'], ['#2f7f7a', '#e7e3d3']]
var MK_TARP = ['#ebe6d8', '#5d7a8c', '#56704c', '#cdb88e', '#9a4a3a', '#e2ddd0', '#7d8b6a']          # plain tarps: canvas white, blue, green, beige, rust
var MK_BACK = ['#e6cfa9', '#e3bca2', '#efe0b6', '#cfd8b6', '#c9d4de', '#e3cfcc', '#e8c991', '#d6c3a8', '#d9d2c2', '#c8b9a0']
var MK_BACK_DARK = []                                               # MK_BACK shaded 0.78 / 0.62 / 1.08, filled in _init_market()
var MK_BACK_TOP = []
var MK_BACK_CORN = []
var MK_ROOF = ['#9c5a43', '#8a4d3d', '#a86a4a', '#7d5a4a']
var MK_SHUT = ['#3f6b4a', '#4a5f78', '#7a4a32', '#6b6b5a']
var MK_COL = {"back": '#5b4636', "wood": '#a8774a', "woodTop": '#cfa774', "post": '#6e4c30', "metal": '#8f969c', "shade": 'rgba(30,18,6,0.24)'}
var MK_GOODS = ['tomato', 'apple', 'pumpkin', 'cabbage', 'carrot', 'citrus', 'potato', 'pepper', 'flowers', 'bread']
var MK_GOODS_COL = {"tomato": '#b8321f', "apple": '#b4382c', "pumpkin": '#d97a22', "cabbage": '#8fb460', "carrot": '#e07a22', "citrus": '#e9b52e', "potato": '#b08a5c', "pepper": '#c23a22', "flowers": '#d46b92', "bread": '#c08440'}

# ---------- sprites (made once, in the menu: see bakeWarmList in bake.js) ----------
var MK = {"goods": {}, "fig": [], "gate": null, "bunting": null, "lights": null, "umb": [], "stack": [], "pumpkin": [], "banana": null, "broc": null}
const MK_PPU = 150
func mkSprite(wU, hU, ppu, draw):
	var cv = make_canvas(int(ceil(wU * ppu)), int(ceil(hU * ppu)))
	var c = cv.getContext('2d')
	c.setTransform(ppu, 0, 0, ppu, cv.width / 2.0, cv.height)       # origin: bottom centre, y runs down (up = negative)
	c.lineJoin = 'round'; c.lineCap = 'round'
	draw.call(c)
	return {"cv": cv, "w": float(cv.width) / ppu, "h": float(cv.height) / ppu}
func mkBall(c, x, y, r, col, hi, line = null):
	var g = c.createRadialGradient(x - r * 0.35, y - r * 0.4, r * 0.08, x, y, r * 1.05)
	g.addColorStop(0, hi); g.addColorStop(0.7, col); g.addColorStop(1, shade(col, 0.7))
	c.beginPath(); c.arc(x, y, r, 0, 6.2832); c.fillStyle = g; c.fill()
	c.lineWidth = 0.01; c.strokeStyle = line if line else 'rgba(40,10,0,0.35)'; c.stroke()
func mkCrate(c, w, h, seed):                                        # worn slatted crate (or a wicker basket for odd seeds)
	if int(seed) % 2 != 0:
		c.beginPath(); c.moveTo(-w / 2.0, -h); c.lineTo(w / 2.0, -h); c.lineTo(w / 2.0 - 0.06, 0); c.lineTo(-w / 2.0 + 0.06, 0); c.closePath()
		var gw = c.createLinearGradient(0, -h, 0, 0); gw.addColorStop(0, '#c9a066'); gw.addColorStop(1, '#8a6436'); c.fillStyle = gw; c.fill()
		c.save(); c.clip(); c.strokeStyle = 'rgba(80,50,20,0.55)'; c.lineWidth = 0.012
		var x = -w / 2.0
		while x < w / 2.0:
			c.beginPath(); c.moveTo(x, -h); c.lineTo(x + 0.03, 0); c.stroke()
			x += 0.05
		var y = -h + 0.05
		while y < 0:
			c.beginPath(); c.moveTo(-w / 2.0, y); c.lineTo(w / 2.0, y); c.stroke()
			y += 0.06
		c.restore(); c.fillStyle = '#a87c46'; c.fillRect(-w / 2.0 - 0.02, -h - 0.03, w + 0.04, 0.05)
		return
	var g = c.createLinearGradient(0, -h, 0, 0); g.addColorStop(0, '#c99a62'); g.addColorStop(1, '#8a603e')
	c.fillStyle = g; c.fillRect(-w / 2.0, -h, w, h)
	c.fillStyle = 'rgba(40,22,8,0.35)'; c.fillRect(-w / 2.0, -h, w, 0.04)                       # shadow under the produce
	c.strokeStyle = 'rgba(60,35,15,0.7)'; c.lineWidth = 0.012
	for k in [0.36, 0.68]:
		c.beginPath(); c.moveTo(-w / 2.0, -h * k); c.lineTo(w / 2.0, -h * k); c.stroke()
	c.strokeStyle = 'rgba(70,45,20,0.25)'; c.lineWidth = 0.006                                 # wood grain
	for k in 6:
		var y = -h * (0.1 + k * 0.15)
		c.beginPath(); c.moveTo(-w / 2.0 + 0.05, y); c.quadraticCurveTo(0, y + 0.012 * ((k % 2) * 2 - 1), w / 2.0 - 0.05, y); c.stroke()
	c.fillStyle = '#6f4a2a'; c.fillRect(-w / 2.0, -h, 0.05, h); c.fillRect(w / 2.0 - 0.05, -h, 0.05, h)
	c.lineWidth = 0.014; c.strokeStyle = '#3d2412'; c.strokeRect(-w / 2.0, -h, w, h)
func mkSlate(c, x, y, seed):                                        # little price board on a stick: chalk squiggles, nothing readable
	c.fillStyle = '#6b4a2a'; c.fillRect(x - 0.012, y, 0.024, 0.22)
	c.fillStyle = '#8a6238'; c.fillRect(x - 0.15, y - 0.17, 0.3, 0.2); c.fillStyle = '#2b2d2c'; c.fillRect(x - 0.13, y - 0.15, 0.26, 0.16)
	c.strokeStyle = 'rgba(240,240,230,0.85)'; c.lineWidth = 0.012
	for l in 2:
		c.beginPath()
		var yy = y - 0.11 + l * 0.07
		var n = 3 + (int(seed) + l) % 3
		c.moveTo(x - 0.1, yy)
		for k in range(1, n + 1): c.quadraticCurveTo(x - 0.1 + (k - 0.5) * 0.2 / n, yy - 0.025, x - 0.1 + k * 0.2 / n, yy)
		c.stroke()
func mkMound(c, type, seed):
	var rndk = func(k): return hsh(seed * 31 + k * 7.3)
	for r in range(3, -1, -1):
		var n = 6 - r
		var y = -0.27 - r * 0.115
		var span = 0.36 - r * 0.05
		for j in n:
			var x = -span + (2 * span) * (0.5 if n == 1 else float(j) / (n - 1)) + (rndk.call(r * 9 + j) - 0.5) * 0.04
			var yy = y + (rndk.call(r * 5 + j + 40) - 0.5) * 0.04
			var v = rndk.call(r * 3 + j)
			if type == 'tomato':
				mkBall(c, x, yy, 0.08 + v * 0.012, '#d8582a' if v > 0.8 else '#b8281a', '#f07a5e'); c.fillStyle = '#3f7a2c'; c.beginPath(); c.arc(x, yy - 0.072, 0.022, 0, 6.28); c.fill()
			elif type == 'apple':
				var gr = v > 0.65
				mkBall(c, x, yy, 0.083, '#8bb03a' if gr else '#a8302a', '#d8e88a' if gr else '#e8806a')
				if not gr:
					c.fillStyle = 'rgba(240,200,80,0.35)'; c.beginPath(); c.arc(x + 0.03, yy + 0.02, 0.035, 0, 6.28); c.fill()
				c.strokeStyle = '#5a3a1a'; c.lineWidth = 0.012; c.beginPath(); c.moveTo(x, yy - 0.07); c.lineTo(x + 0.01, yy - 0.105); c.stroke()
			elif type == 'citrus':
				var o = v > 0.5
				mkBall(c, x, yy, 0.085, '#e07d12' if o else '#e3bb24', '#ffbe6a' if o else '#fbe98a')
			elif type == 'potato':
				c.save(); c.translate(x, yy); c.rotate(v * 3); c.beginPath(); c.ellipse(0, 0, 0.095, 0.07, 0, 0, 6.28)
				var g = c.createRadialGradient(-0.03, -0.03, 0.01, 0, 0, 0.1); g.addColorStop(0, '#d9b98a'); g.addColorStop(1, '#94703f'); c.fillStyle = g; c.fill()
				c.fillStyle = 'rgba(90,60,30,0.5)'; c.beginPath(); c.arc(0.03, 0.01, 0.008, 0, 6.28); c.arc(-0.03, -0.015, 0.007, 0, 6.28); c.fill(); c.restore()
			elif type == 'pepper':
				var col = '#c22a1c' if v < 0.4 else ('#e8b21e' if v < 0.7 else '#3f8a2c')
				c.beginPath(); c.ellipse(x, yy, 0.075, 0.09, (v - 0.5) * 0.6, 0, 6.28)
				var g = c.createLinearGradient(x - 0.07, 0, x + 0.07, 0); g.addColorStop(0, shade(col, 1.25)); g.addColorStop(1, shade(col, 0.75)); c.fillStyle = g; c.fill()
				c.fillStyle = '#3a6a22'; c.fillRect(x - 0.012, yy - 0.115, 0.024, 0.04)
			elif type == 'cabbage':
				if r > 2: continue
				mkBall(c, x, yy - 0.03, 0.125, '#7ea64e', '#d4ec9e'); c.strokeStyle = 'rgba(225,245,195,0.75)'; c.lineWidth = 0.013; c.beginPath(); c.arc(x - 0.02, yy - 0.03, 0.07, 3.6, 5.6); c.stroke(); c.beginPath(); c.arc(x + 0.03, yy - 0.01, 0.09, 4.1, 6.0); c.stroke()
			elif type == 'pumpkin':
				if r > 1: continue
				var px = x * 1.25
				c.beginPath(); c.ellipse(px, yy - 0.05, 0.16, 0.125, 0, 0, 6.28)
				var g = c.createRadialGradient(px - 0.05, yy - 0.1, 0.02, px, yy - 0.05, 0.18); g.addColorStop(0, '#f6a248'); g.addColorStop(1, '#c4600f'); c.fillStyle = g; c.fill(); c.lineWidth = 0.012; c.strokeStyle = 'rgba(110,40,0,0.5)'; c.stroke()
				for k in [-0.07, 0.07]:
					c.beginPath(); c.ellipse(px + k, yy - 0.05, 0.05, 0.12, 0, 0, 6.28); c.stroke()
				c.fillStyle = '#4b6a2a'; c.fillRect(px - 0.012, yy - 0.19, 0.025, 0.05)
			elif type == 'carrot':
				if r > 2: continue
				var a = (v - 0.5) * 0.7
				c.save(); c.translate(x, yy + 0.05); c.rotate(a)
				c.fillStyle = '#e07a1c'; c.beginPath(); c.moveTo(-0.045, -0.02); c.lineTo(0.045, -0.02); c.lineTo(0, -0.30); c.closePath(); c.fill(); c.strokeStyle = 'rgba(120,50,0,0.45)'; c.lineWidth = 0.008; c.stroke()
				c.fillStyle = '#4d8a32'
				for k in [-0.05, 0, 0.05]:
					c.beginPath(); c.ellipse(k, 0.03, 0.022, 0.07, k * 4, 0, 6.28); c.fill()
				c.restore()
			elif type == 'bread':
				if r > 2: continue
				c.save(); c.translate(x, yy - 0.03); c.rotate((v - 0.5) * 0.6); c.beginPath(); c.ellipse(0, 0, 0.13, 0.07, 0, 0, 6.28)
				var g = c.createLinearGradient(0, -0.07, 0, 0.07); g.addColorStop(0, '#e2a85e'); g.addColorStop(1, '#9e5f24'); c.fillStyle = g; c.fill()
				c.strokeStyle = 'rgba(250,225,170,0.75)'; c.lineWidth = 0.012
				for k in [-0.05, 0, 0.05]:
					c.beginPath(); c.moveTo(k - 0.02, -0.04); c.lineTo(k + 0.02, 0.04); c.stroke()
				c.restore()
func mkGoodsSprite(type, seed):
	if type == 'flowers': return mkSprite(1.0, 1.25, MK_PPU, _mkDrawFlowers.bind(seed))     # zinc bucket with flowers (stands on the ground)
	return mkSprite(1.0, 1.0, MK_PPU, _mkDrawGoods.bind(type, seed))
func _mkDrawFlowers(c, seed):                                       # (the draw callback of mkGoodsSprite('flowers'))
	var cols = ['#d9487a', '#eebc32', '#f4f1ea', '#8a56c0', '#e0693a', '#f2a0b4', '#c8303a']
	for k in 15:
		var a = -0.62 + 1.24 * hsh(seed * 5 + k)
		var L = 0.55 + hsh(seed * 9 + k) * 0.4
		var x1 = sin(a) * L * 0.8
		var y1 = -0.3 - cos(a) * L
		c.strokeStyle = '#3e7a2e'; c.lineWidth = 0.02; c.beginPath(); c.moveTo(sin(a) * 0.05, -0.3); c.lineTo(x1, y1); c.stroke()
		c.fillStyle = '#4f8a3a'; c.beginPath(); c.ellipse((sin(a) * 0.05 + x1) / 2.0 + 0.03, (y1 - 0.3) / 2.0, 0.035, 0.012, a + 0.6, 0, 6.28); c.fill()
	for k in 15:
		var a = -0.62 + 1.24 * hsh(seed * 5 + k)
		var L = 0.55 + hsh(seed * 9 + k) * 0.4
		var x1 = sin(a) * L * 0.8
		var y1 = -0.3 - cos(a) * L
		var col = cols[int(floor(hsh(seed * 13 + k) * cols.size()))]
		for p in 6:
			var pa = p * 1.047
			c.beginPath(); c.arc(x1 + cos(pa) * 0.04, y1 + sin(pa) * 0.04, 0.038, 0, 6.28); c.fillStyle = col; c.fill()
		c.beginPath(); c.arc(x1, y1, 0.026, 0, 6.28); c.fillStyle = '#e8c44a'; c.fill()
	var g = c.createLinearGradient(-0.3, 0, 0.3, 0); g.addColorStop(0, '#7f8892'); g.addColorStop(0.45, '#d3d9de'); g.addColorStop(1, '#646c76')
	c.beginPath(); c.moveTo(-0.27, -0.46); c.lineTo(0.27, -0.46); c.lineTo(0.21, 0); c.lineTo(-0.21, 0); c.closePath(); c.fillStyle = g; c.fill(); c.lineWidth = 0.018; c.strokeStyle = '#3a4048'; c.stroke()
	c.beginPath(); c.ellipse(0, -0.46, 0.27, 0.04, 0, 0, 6.28); c.fillStyle = '#a2aab3'; c.fill(); c.stroke()
func _mkDrawGoods(c, type, seed):                                   # (the draw callback of mkGoodsSprite for counter goods)
	mkMound(c, type, seed); mkCrate(c, 0.86, 0.3, seed)
	if hsh(seed * 3.3) > 0.45: mkSlate(c, 0.3, -0.5, seed)
func mkStackSprite(seed):                                           # empty crates stacked on the ground
	return mkSprite(1.1, 1.2, 120, _mkDrawStack.bind(seed))
func _mkDrawStack(c, seed):
	var off = (hsh(seed) - 0.5) * 0.12
	c.fillStyle = 'rgba(20,12,4,0.25)'; c.beginPath(); c.ellipse(0, -0.01, 0.48, 0.05, 0, 0, 6.28); c.fill()
	c.save(); mkCrate(c, 0.8, 0.32, 0); c.translate(off, -0.33); mkCrate(c, 0.8, 0.32, 0)
	if int(seed) % 2 == 0:
		c.translate(-off * 1.6, -0.33); mkCrate(c, 0.76, 0.3, 0)
	c.restore()
func mkUmbrellaSprite(col, col2):                                   # square market umbrella seen from the street: canopy panels + pole
	return mkSprite(2.8, 2.7, 70, _mkDrawUmbrella.bind(col, col2))
func _mkDrawUmbrella(c, col, col2):
	c.fillStyle = '#6a6e72'; c.fillRect(-0.035, -2.3, 0.07, 2.3)
	var top = -2.62
	var ey = -1.95
	var ex = 1.32
	for k in 4:
		var x0 = -ex + k * ex / 2.0
		var x1 = x0 + ex / 2.0
		c.beginPath(); c.moveTo(0, top); c.lineTo(x0, ey); c.quadraticCurveTo((x0 + x1) / 2.0, ey + 0.08, x1, ey); c.closePath(); c.fillStyle = col if k % 2 != 0 else col2; c.fill()
	c.beginPath(); c.moveTo(0, top); c.lineTo(-ex, ey); c.lineTo(ex, ey); c.closePath(); c.lineWidth = 0.02; c.strokeStyle = 'rgba(30,20,10,0.5)'; c.stroke()
	var g = c.createLinearGradient(0, top, 0, ey); g.addColorStop(0, 'rgba(255,255,255,0.18)'); g.addColorStop(1, 'rgba(0,0,0,0.18)')
	c.beginPath(); c.moveTo(0, top); c.lineTo(-ex, ey); c.lineTo(ex, ey); c.closePath(); c.fillStyle = g; c.fill()
	for k in 8:
		var x0 = -ex + k * ex / 4.0
		c.beginPath(); c.moveTo(x0, ey); c.quadraticCurveTo(x0 + ex / 8.0, ey + 0.16, x0 + ex / 4.0, ey); c.closePath(); c.fillStyle = shade(col, 0.85); c.fill()
	c.fillStyle = '#4a4e52'; c.beginPath(); c.arc(0, top - 0.03, 0.05, 0, 6.28); c.fill()
func mkPerson(c, o):                                                # a simple figure, ~1.75 u tall, origin = feet
	var OUT = '#2a1f2e'
	c.lineWidth = 0.02; c.strokeStyle = OUT
	if o.get("skirt"):
		c.fillStyle = o.skin
		for sx0 in [-0.08, 0.02]: c.fillRect(sx0, -0.5, 0.06, 0.48)
		c.beginPath(); c.moveTo(-0.16, -0.86); c.lineTo(0.16, -0.86); c.lineTo(0.22, -0.42); c.lineTo(-0.22, -0.42); c.closePath(); c.fillStyle = o.skirt; c.fill(); c.stroke()
	else:
		c.fillStyle = o.pants
		for sx0 in [-0.095, 0.005]:
			c.beginPath(); c.rect(sx0, -0.86, 0.09, 0.84); c.fill(); c.stroke()
	c.fillStyle = '#2f2a2c'
	for sx0 in [-0.11, 0.0]:
		c.beginPath(); c.ellipse(sx0 + 0.055, -0.02, 0.07, 0.035, 0, 0, 6.28); c.fill()
	if o.get("pack"):
		c.fillStyle = o.pack; c.beginPath(); c.rect(-0.2, -1.34, 0.4, 0.42); c.fill(); c.stroke()
	c.beginPath(); c.moveTo(-0.2, -1.36); c.quadraticCurveTo(0, -1.44, 0.2, -1.36); c.lineTo(0.18, -0.8); c.lineTo(-0.18, -0.8); c.closePath(); c.fillStyle = o.shirt; c.fill(); c.stroke()
	if o.get("jacket"):
		c.fillStyle = o.jacket
		for s in [-1, 1]:
			c.beginPath(); c.moveTo(s * 0.2, -1.36); c.lineTo(s * 0.05, -1.38); c.lineTo(s * 0.03, -0.76); c.lineTo(s * 0.2, -0.76); c.closePath(); c.fill(); c.stroke()
	if o.get("apron"):
		c.beginPath(); c.moveTo(-0.13, -1.22); c.lineTo(0.13, -1.22); c.lineTo(0.15, -0.55); c.lineTo(-0.15, -0.55); c.closePath(); c.fillStyle = o.apron; c.fill(); c.stroke()
		c.fillStyle = 'rgba(0,0,0,0.15)'; c.fillRect(-0.08, -0.95, 0.16, 0.1)
	if o.get("scarf"):
		c.fillStyle = o.scarf; c.fillRect(-0.12, -1.42, 0.24, 0.07); c.fillRect(0.02, -1.38, 0.06, 0.22)
	var sl = o.jacket if o.get("jacket") else o.shirt
	for s in [-1, 1]:
		c.strokeStyle = OUT; c.lineWidth = 0.1; c.beginPath(); c.moveTo(s * 0.2, -1.32); c.lineTo(s * 0.25, -0.92); c.stroke(); c.strokeStyle = sl; c.lineWidth = 0.075; c.beginPath(); c.moveTo(s * 0.2, -1.32); c.lineTo(s * 0.25, -0.92); c.stroke()
		c.fillStyle = o.skin; c.beginPath(); c.arc(s * 0.255, -0.88, 0.045, 0, 6.28); c.fill()
	c.fillStyle = o.skin; c.fillRect(-0.04, -1.5, 0.08, 0.1)
	if o.get("longHair"):
		c.beginPath(); c.ellipse(0, -1.53, 0.16, 0.19, 0, 0, 6.28); c.fillStyle = o.hair; c.fill()
	c.beginPath(); c.arc(0, -1.6, 0.115, 0, 6.28); c.fillStyle = o.skin; c.fill(); c.lineWidth = 0.018; c.strokeStyle = OUT; c.stroke()
	if not o.get("longHair"):
		c.beginPath(); c.arc(0, -1.62, 0.118, 3.35, 6.07); c.fillStyle = o.hair; c.fill()
	else:
		c.beginPath(); c.arc(0, -1.63, 0.12, 3.2, 6.22); c.fillStyle = o.hair; c.fill()
	c.fillStyle = OUT
	for e in [-0.04, 0.04]:
		c.beginPath(); c.arc(e, -1.6, 0.01, 0, 6.28); c.fill()
	c.strokeStyle = 'rgba(120,50,40,0.7)'; c.lineWidth = 0.011; c.beginPath(); c.arc(0, -1.575, 0.032, 0.4, 2.75); c.stroke()
	var hat = o.get("hat")
	var band = o.get("band")
	if hat == 'straw':
		c.beginPath(); c.ellipse(0, -1.69, 0.23, 0.045, 0, 0, 6.28); c.fillStyle = '#d9c084'; c.fill(); c.lineWidth = 0.016; c.strokeStyle = OUT; c.stroke(); c.beginPath(); c.arc(0, -1.71, 0.1, 3.14, 6.28); c.fill(); c.stroke(); c.fillStyle = band if band else '#7a4a32'; c.fillRect(-0.1, -1.75, 0.2, 0.035)
	elif hat == 'cap':
		c.beginPath(); c.arc(0, -1.65, 0.12, 3.14, 6.28); c.fillStyle = band if band else '#3c5a7a'; c.fill(); c.lineWidth = 0.016; c.strokeStyle = OUT; c.stroke(); c.fillRect(0.0, -1.66, 0.18, 0.03)
	elif hat == 'flat':
		c.beginPath(); c.ellipse(0, -1.69, 0.14, 0.06, 0, 3.14, 6.28); c.fillStyle = band if band else '#5a5048'; c.fill(); c.fillRect(-0.14, -1.7, 0.3, 0.035)
	var item = o.get("item")
	if item == 'basket':
		c.beginPath(); c.ellipse(0.29, -0.72, 0.13, 0.085, 0, 0, 6.28); c.fillStyle = '#b8935a'; c.fill(); c.lineWidth = 0.018; c.strokeStyle = '#5a3a14'; c.stroke(); c.beginPath(); c.arc(0.29, -0.76, 0.12, 3.14, 6.28); c.stroke(); mkBall(c, 0.26, -0.78, 0.04, '#b8321f', '#f07a5e'); c.fillStyle = '#5f9a3a'; c.beginPath(); c.ellipse(0.33, -0.8, 0.05, 0.03, 0.4, 0, 6.28); c.fill()
	elif item == 'bag':
		c.fillStyle = o.bag if o.get("bag") else '#e2d2a8'; c.beginPath(); c.moveTo(0.22, -0.9); c.lineTo(0.4, -0.9); c.lineTo(0.42, -0.52); c.lineTo(0.2, -0.52); c.closePath(); c.fill(); c.lineWidth = 0.018; c.strokeStyle = OUT; c.stroke(); c.beginPath(); c.moveTo(0.25, -0.9); c.quadraticCurveTo(0.31, -1.05, 0.37, -0.9); c.stroke(); c.fillStyle = '#4f8a3a'; c.fillRect(0.27, -0.98, 0.03, 0.09); c.fillRect(0.33, -1.0, 0.02, 0.1)
	elif item == 'net':
		c.strokeStyle = '#3a3a3a'; c.lineWidth = 0.01; c.beginPath(); c.moveTo(-0.26, -0.9); c.lineTo(-0.36, -0.6); c.lineTo(-0.18, -0.6); c.closePath(); c.stroke(); mkBall(c, -0.29, -0.67, 0.045, '#e07d12', '#ffbe6a'); mkBall(c, -0.23, -0.7, 0.04, '#8bb03a', '#d8e88a')
var MK_VENDORS = [
	{"skin": '#e2ad8a', "hair": '#4a2c1a', "shirt": '#ece8de', "pants": '#3b4d6b', "apron": '#3f6a4a', "hat": 'straw', "band": '#7a4a32'},
	{"skin": '#c48a62', "hair": '#1f1612', "shirt": '#b9c9d6', "pants": '#4b4036', "apron": '#8a3a2e', "hat": 'cap', "band": '#3c5a7a'},
	{"skin": '#eec2a0', "hair": '#8b6a45', "shirt": '#e8d9b0', "pants": '#5a4a3a', "apron": '#4a5f78', "longHair": true, "scarf": '#b46a78'},
	{"skin": '#8d5a3c', "hair": '#1a1210', "shirt": '#dcd6c8', "pants": '#3a3a3f', "apron": '#a6844a', "hat": 'flat', "band": '#4a4038'},
	{"skin": '#e8b898', "hair": '#c8c2b8', "shirt": '#7a8a6a', "pants": '#3f3a36', "jacket": '#5a6a4a', "apron": '#d8d0c0'},
	{"skin": '#d9a07a', "hair": '#5a3a22', "shirt": '#c96a4a', "pants": '#2f3a4f', "apron": '#2f3a4a', "longHair": true}
]
var MK_SHOPPERS = [
	{"skin": '#e2ad8a', "hair": '#7a3b22', "shirt": '#b8606a', "skirt": '#3f4a5a', "item": 'basket', "longHair": true},
	{"skin": '#c48a62', "hair": '#241812', "shirt": '#4f7a5b', "pants": '#6b5b49', "item": 'bag', "bag": '#e2d2a8'},
	{"skin": '#eec2a0', "hair": '#b9b3a8', "shirt": '#e6dccb', "pants": '#3b3b44', "jacket": '#6a5a78', "item": 'basket', "hat": 'straw', "band": '#5a4a6a'},
	{"skin": '#8d5a3c', "hair": '#14100e', "shirt": '#d8823a', "pants": '#2d3d5c', "item": 'bag', "bag": '#7fa3a0'},
	{"skin": '#f0caa8', "hair": '#d8b46a', "shirt": '#e8e2d2', "pants": '#4a6a8a', "pack": '#a84a3a', "longHair": true},
	{"skin": '#d9a07a', "hair": '#3a2a20', "shirt": '#cfd6da', "pants": '#4a4a4a', "jacket": '#3c4a5a', "hat": 'flat', "band": '#6a5a4a', "item": 'net'},
	{"skin": '#e8b898', "hair": '#6a4a30', "shirt": '#c8a24a', "skirt": '#7a3a3a', "item": 'bag', "bag": '#d8c8a0', "longHair": true, "scarf": '#3f6a7a'},
	{"skin": '#b67a52', "hair": '#1a1410', "shirt": '#9ab08a', "pants": '#5a4a3a', "pack": '#3f5a4a'},
	{"skin": '#e2ad8a', "hair": '#9a9a9a', "shirt": '#c8b8a0', "pants": '#5a5450', "jacket": '#7a6048', "hat": 'cap', "band": '#4a4a52', "item": 'net'},
	{"skin": '#c48a62', "hair": '#2a1a12', "shirt": '#7a5a8a', "pants": '#3a3f4a', "item": 'basket', "longHair": true}
]
var MK_PEOPLE = []                                                  # MK_VENDORS + MK_SHOPPERS, set in _init_market()
var MK_NV = 6                                                       # MK_VENDORS.size() (set again in _init_market())
var MK_NS = 10                                                      # MK_SHOPPERS.size()
func mkGateSprite():                                                # timber gate with a garland, produce on the beam, no lettering
	return mkSprite(8.8, 5.3, 88, _mkDrawGate)
func _mkDrawGate(c):
	var OUT = '#3d2412'
	var cols = ['#b8473a', '#d9a43c', '#3f7a52', '#3c6a96', '#b46a78', '#e9e4d6']
	for s in [-1, 1]:
		var g = c.createLinearGradient(s * 3.85 - 0.14, 0, s * 3.85 + 0.14, 0); g.addColorStop(0, '#9a7048'); g.addColorStop(1, '#5e3c22')
		c.fillStyle = g; c.fillRect(s * 3.85 - 0.14, -4.9, 0.28, 4.9); c.lineWidth = 0.03; c.strokeStyle = OUT; c.strokeRect(s * 3.85 - 0.14, -4.9, 0.28, 4.9)
		for k in 14:
			var y = -0.4 - k * 0.32
			var x = s * 3.85 + sin(k * 1.7) * 0.14
			mkBall(c, x, y, 0.13, '#4a8a3a' if k % 2 != 0 else '#3a7a2e', '#8fc27a')
			if k % 3 == 0: mkBall(c, x + 0.05, y - 0.04, 0.05, cols[k % 6], '#ffffff')
	var g2 = c.createLinearGradient(0, -5.1, 0, -4.35); g2.addColorStop(0, '#d8a466'); g2.addColorStop(1, '#a06c3a')
	c.fillStyle = g2; c.fillRect(-4.15, -5.1, 8.3, 0.75); c.lineWidth = 0.035; c.strokeStyle = OUT; c.strokeRect(-4.15, -5.1, 8.3, 0.75)
	c.strokeStyle = 'rgba(70,40,15,0.35)'; c.lineWidth = 0.02
	for y in [-4.85, -4.6]:
		c.beginPath(); c.moveTo(-4.1, y); c.lineTo(4.1, y); c.stroke()
	var em = [['#b8281a', '#f07a5e'], ['#a8302a', '#e8806a'], ['#d97a22', '#f6a248'], ['#e3bb24', '#fbe98a'], ['#7ea64e', '#d4ec9e']]
	for k in 9:
		var x = -3.6 + k * 0.9
		var e = em[k % em.size()]
		mkBall(c, x, -4.72, 0.24, e[0], e[1]); c.fillStyle = '#3e7a2e'; c.beginPath(); c.ellipse(x + 0.04, -4.97, 0.07, 0.035, -0.5, 0, 6.28); c.fill()
	for k in 33:
		var x = -4.0 + k * 0.25
		c.fillStyle = cols[k % 6]; c.beginPath(); c.moveTo(x - 0.125, -4.35); c.lineTo(x + 0.125, -4.35); c.lineTo(x, -3.95 - (k % 2) * 0.08); c.closePath(); c.fill()
	for k in 17:
		var x = -4.0 + k * 0.5
		mkBall(c, x, -5.12, 0.1, '#4a8a3a', '#8fc27a', 'rgba(20,50,10,0.5)')
func mkRope(x): return -1.0 + 0.5 * (1 - (x / 4.15) * (x / 4.15))  # rope: -1.0 at the posts, sagging to -0.5 in the middle
func mkBuntingSprite():                                             # faded cotton pennants, uneven spacing
	return mkSprite(8.4, 1.1, 84, _mkDrawBunting)
func _mkDrawBunting(c):
	var cols = ['#b8473a', '#d9b45a', '#5a8a62', '#5a7a9a', '#c48a8a', '#ece4d2', '#8a7a9a']
	var N = 17
	c.strokeStyle = '#4a3a2c'; c.lineWidth = 0.025; c.beginPath()
	for k in 41:
		var x = -4.15 + k * 8.3 / 40
		if k: c.lineTo(x, mkRope(x))
		else: c.moveTo(x, mkRope(x))
	c.stroke()
	for k in N:
		var x = -3.9 + k * 7.8 / (N - 1) + (hsh(k * 3.7) - 0.5) * 0.12
		var y = mkRope(x)
		var L = 0.36 + hsh(k * 1.9) * 0.1
		var tw = (hsh(k * 5.1) - 0.5) * 0.08
		c.fillStyle = cols[int(floor(hsh(k * 7.3) * cols.size()))]; c.globalAlpha = 0.9; c.beginPath(); c.moveTo(x - 0.14, y); c.lineTo(x + 0.14, y); c.lineTo(x + tw, y + L); c.closePath(); c.fill(); c.globalAlpha = 1
func mkLightsSprite():                                              # string of warm bulbs on a wire
	return mkSprite(8.4, 1.0, 84, _mkDrawLights)
func _mkDrawLights(c):
	c.strokeStyle = '#2e2a26'; c.lineWidth = 0.02; c.beginPath()
	for k in 41:
		var x = -4.15 + k * 8.3 / 40
		if k: c.lineTo(x, mkRope(x) + 0.2)
		else: c.moveTo(x, mkRope(x) + 0.2)
	c.stroke()
	for k in 15:
		var x = -3.8 + k * 7.6 / 14
		var y = mkRope(x) + 0.2
		c.fillStyle = 'rgba(255,214,120,0.25)'; c.beginPath(); c.arc(x, y + 0.12, 0.13, 0, 6.28); c.fill()
		c.fillStyle = '#2e2a26'; c.fillRect(x - 0.02, y, 0.04, 0.06); c.fillStyle = '#ffe3a0'; c.beginPath(); c.ellipse(x, y + 0.12, 0.045, 0.06, 0, 0, 6.28); c.fill()
# ---------- rolling pumpkin (the market's "traffic", traffic.js) and banana peel (the market's oil, logic.js) ----------
const PUMPKIN_R = 0.52
const PUMPKIN_FR = 8
const PUMPKIN_RIBS = 12
func mkPumpkinFrame(fr):                                            # rolls like a wheel (stem axis across the lane): the lobes move over the face
	return mkSprite(1.45, 1.2, 120, _mkDrawPumpkin.bind(fr))
func _mkDrawPumpkin(c, fr):
	var R = 0.5
	var rx = 0.62
	var cy = -0.55
	var ph = float(fr) / PUMPKIN_FR
	var N = PUMPKIN_RIBS
	var gy = func(th, x): return cy - R * sin(th) * sqrt(maxf(0, 1 - (x / rx) * (x / rx)))
	c.beginPath()                                                    # slightly lobed silhouette
	for j in 73:
		var a = float(j) / 72 * 6.2832
		var x = cos(a) * rx
		var yy = sin(a)
		var th = asin(maxf(-1, minf(1, yy)))
		var lob = 1 - 0.035 * pow(absf(cos((th / 6.2832 * N - ph) * 3.1416)), 6) * absf(yy)
		var y = cy + R * yy * lob
		if j: c.lineTo(x, y)
		else: c.moveTo(x, y)
	c.closePath()
	var g = c.createRadialGradient(-0.15, cy - 0.18, 0.04, 0, cy, 0.7); g.addColorStop(0, '#f39a3a'); g.addColorStop(0.6, '#d9681a'); g.addColorStop(1, '#8e3a08')
	c.fillStyle = g; c.fill(); c.save(); c.clip()
	for k in N:                                                      # lobes: a light band between two grooves, brightest facing the camera
		var t0 = (k + ph) / N * 6.2832 - 3.1416
		var t1 = t0 + 6.2832 / N
		var tm = (t0 + t1) / 2.0
		var cs = cos(tm)
		if cs <= 0.05: continue
		var a = t0 + (t1 - t0) * 0.22
		var b = t1 - (t1 - t0) * 0.22
		c.beginPath()
		for j in 17:
			var x = -rx + j * 2 * rx / 16
			if j: c.lineTo(x, gy.call(a, x))
			else: c.moveTo(x, gy.call(a, x))
		for j in range(16, -1, -1):
			var x = -rx + j * 2 * rx / 16
			c.lineTo(x, gy.call(b, x))
		c.closePath(); c.fillStyle = 'rgba(255,178,92,' + to_fixed(0.42 * cs * cs, 2) + ')'; c.fill()
		var tg = t0
		if cos(tg) > 0.05:
			c.beginPath()
			for j in 17:
				var x = -rx + j * 2 * rx / 16
				if j: c.lineTo(x, gy.call(tg, x))
				else: c.moveTo(x, gy.call(tg, x))
			c.lineWidth = 0.008 + 0.02 * cos(tg); c.strokeStyle = 'rgba(110,40,4,' + to_fixed(0.2 + 0.35 * cos(tg), 2) + ')'; c.stroke()
	var g2 = c.createLinearGradient(-rx, 0, rx, 0); g2.addColorStop(0, 'rgba(70,25,0,0.35)'); g2.addColorStop(0.3, 'rgba(0,0,0,0)'); g2.addColorStop(0.75, 'rgba(0,0,0,0)'); g2.addColorStop(1, 'rgba(70,25,0,0.4)')
	c.fillStyle = g2; c.fillRect(-rx, cy - R, 2 * rx, 2 * R)
	var g3 = c.createLinearGradient(0, cy - R, 0, cy + R); g3.addColorStop(0.65, 'rgba(0,0,0,0)'); g3.addColorStop(1, 'rgba(50,18,0,0.35)')
	c.fillStyle = g3; c.fillRect(-rx, cy - R, 2 * rx, 2 * R)
	c.restore()
	# stem at the end of the axis (right), dimple on the left
	c.fillStyle = 'rgba(90,40,5,0.5)'; c.beginPath(); c.ellipse(-rx + 0.035, cy, 0.03, 0.06, 0, 0, 6.28); c.fill()
	c.fillStyle = '#6b6a2e'; c.strokeStyle = '#3e3a16'; c.lineWidth = 0.012
	c.beginPath(); c.moveTo(rx - 0.04, cy - 0.06); c.lineTo(rx + 0.1, cy - 0.08); c.quadraticCurveTo(rx + 0.17, cy - 0.1, rx + 0.16, cy - 0.04); c.lineTo(rx + 0.1, cy + 0.02); c.lineTo(rx - 0.04, cy + 0.05); c.closePath(); c.fill(); c.stroke()
	c.strokeStyle = '#4f7a2a'; c.lineWidth = 0.014; c.beginPath(); c.moveTo(rx + 0.05, cy - 0.07); c.bezierCurveTo(rx + 0.05, cy - 0.2, rx + 0.18, cy - 0.2, rx + 0.14, cy - 0.12); c.stroke()
func mkBananaSprite():                                              # a peel lying on the cobbles, seen from above at the camera's angle
	return mkSprite(1.1, 0.55, 140, _mkDrawBanana)
func _mkBananaFlap(c, a, L, w, col):                                # (the `flap` helper of mkBananaSprite)
	c.save(); c.translate(0, -0.18); c.rotate(a); c.beginPath(); c.moveTo(-w, 0); c.quadraticCurveTo(-w * 1.3, -L * 0.6, 0, -L); c.quadraticCurveTo(w * 1.3, -L * 0.6, w, 0); c.closePath()
	var g = c.createLinearGradient(-w, 0, w, 0); g.addColorStop(0, shade(col, 0.8)); g.addColorStop(0.5, col); g.addColorStop(1, shade(col, 0.88)); c.fillStyle = g; c.fill()
	c.lineWidth = 0.008; c.strokeStyle = 'rgba(110,80,10,0.6)'; c.stroke(); c.fillStyle = '#4a3416'; c.beginPath(); c.arc(0, -L + 0.012, 0.014, 0, 6.28); c.fill(); c.restore()
func _mkDrawBanana(c):
	c.fillStyle = 'rgba(20,14,6,0.16)'; c.beginPath(); c.ellipse(0, -0.13, 0.36, 0.08, 0, 0, 6.28); c.fill()
	_mkBananaFlap(c, -1.75, 0.33, 0.06, '#f2d24a'); _mkBananaFlap(c, 1.7, 0.31, 0.06, '#efcd42'); _mkBananaFlap(c, -0.5, 0.2, 0.055, '#f6e27a')
	_mkBananaFlap(c, 0.45, 0.22, 0.055, '#f0d650')
	c.save(); c.translate(0, -0.18); c.beginPath(); c.ellipse(0, 0, 0.075, 0.055, 0, 0, 6.28); c.fillStyle = '#e8c43a'; c.fill(); c.fillStyle = '#f8efc8'; c.beginPath(); c.ellipse(0, -0.01, 0.045, 0.03, 0, 0, 6.28); c.fill(); c.restore()
	c.fillStyle = '#5a4a1a'; c.fillRect(-0.02, -0.17, 0.04, 0.08)
	c.fillStyle = 'rgba(90,60,20,0.55)'
	for k in 9:
		c.beginPath(); c.arc(-0.3 + hsh(k * 2.1) * 0.6, -0.22 + hsh(k * 4.3) * 0.12, 0.008 + hsh(k) * 0.008, 0, 6.28); c.fill()
func drawPumpkin(o):
	if MK.pumpkin.is_empty(): mkNeed()
	if o.z - PUMPKIN_R + K_CAM < NEAR + 0.3: return
	var roll = o.get("roll") if o.get("roll") else 0.0
	var stp = 6.2832 / PUMPKIN_RIBS / PUMPKIN_FR
	var fi = ((int(floor(roll / stp)) % PUMPKIN_FR) + PUMPKIN_FR) % PUMPKIN_FR
	var spr = MK.pumpkin[fi]
	var hop = 0.05 * absf(sin(roll * 0.9))
	softShadow(o.x, o.z, 0.62, 0.24, 0.55)
	var u = scaleX * persp(o.z)
	var w = spr.w * u
	var h = spr.h * u
	var cx = sx(o.x, o.z)
	var gy = projY(o.z, hop)
	ctx.drawImage(spr.cv, cx - w / 2.0, gy - h + 0.05 * u, w, h)
func drawBanana(o):
	if not MK.banana: mkNeed()
	if o.z - 0.4 + K_CAM < NEAR + 0.2: return
	var spr = MK.banana
	var u = scaleX * persp(o.z)
	var w = 1.3 * u
	var h = w * float(spr.cv.height) / spr.cv.width * minf(1.3, maxf(0.6, (projY(o.z - 0.3, 0) - projY(o.z + 0.3, 0)) / (0.42 * u)))
	ctx.drawImage(spr.cv, sx(o.x, o.z) - w / 2.0, projY(o.z, 0) - h * 0.75, w, h)
func mkPumpkinZone(): return mkIntervals(-8, DRAW_DIST + 6).size() > 0     # cars become pumpkins while any market is on the street

# one job per sprite for bakeWarm (bake.js); anything missing is made on demand (mkNeed)
func mkJobs():
	var J = []
	for i in MK_GOODS.size():
		J.append(_mkJobGoods.bind(MK_GOODS[i], i))
	J.append(_mkJobFig)
	J.append(_mkJobGate); J.append(_mkJobLights)
	J.append(_mkJobUmb)
	J.append(_mkJobStack)
	J.append(_mkJobPumpkin); J.append(_mkJobBanana)
	J.append(_mkJobBroc); J.append_array(brocHairJobs())
	J.append(_mkJobBunting)                                          # last: mkNeed() checks it
	return J
func _mkJobGoods(t, i):
	if not MK.goods.get(t): MK.goods[t] = [mkGoodsSprite(t, i * 2 + 1), mkGoodsSprite(t, i * 2 + 12)]
func _mkJobFig():
	if MK.fig.is_empty():
		var a = []
		for o in MK_PEOPLE: a.append(mkSprite(0.9, 1.8, 140, mkPerson.bind(o)))
		MK.fig = a
func _mkJobGate():
	if not MK.gate: MK.gate = mkGateSprite()
func _mkJobLights():
	if not MK.lights: MK.lights = mkLightsSprite()
func _mkJobUmb():
	if MK.umb.is_empty():
		var a = []
		for p in [['#e9e4d6', '#d9d2c2'], ['#3f7a52', '#35694a'], ['#c4473a', '#e9e2d2'], ['#3c6a96', '#e6e1d4']]: a.append(mkUmbrellaSprite(p[0], p[1]))
		MK.umb = a
func _mkJobStack():
	if MK.stack.is_empty(): MK.stack = [mkStackSprite(0), mkStackSprite(1)]
func _mkJobPumpkin():
	if MK.pumpkin.is_empty():
		var a = []
		for fr in PUMPKIN_FR: a.append(mkPumpkinFrame(fr))
		MK.pumpkin = a
func _mkJobBanana():
	if not MK.banana: MK.banana = mkBananaSprite()
func _mkJobBroc():
	if not MK.broc: MK.broc = mkBroccoliSprite()
func _mkJobBunting():
	if not MK.bunting: MK.bunting = mkBuntingSprite()
func mkNeed():
	if not MK.bunting:
		for j in mkJobs(): j.call()

# ---------- stalls: striped / plain canvas on wooden or metal frames, umbrellas, gaps; varied width ----------
var mkMemo = {}
func mkStall(i, k, side):
	var id = i * 4 + k * 2 + (1 if side > 0 else 0)
	var key = id
	var st = mkMemo.get(key)
	if st: return st
	if mkMemo.size() > 800: mkMemo.clear()
	var h = func(n): return hsh(id * 13.7 + n * 3.1)
	var NG = MK_GOODS.size() - 2                                     # counter goods: no flowers / bread pairs mixed in randomly
	var g0 = int(floor(h.call(1) * MK_GOODS.size()))
	var g1 = (g0 + 1 + int(floor(h.call(2) * (MK_GOODS.size() - 1)))) % MK_GOODS.size()
	var r = h.call(20)
	var w = 2.1 + h.call(21) * 0.85
	st = {"id": id, "kind": 'gap' if r < 0.1 else ('stripe' if r < 0.52 else ('plain' if r < 0.82 else 'umb')), "w": w, "o": h.call(22) * (3 - w),
		"awn": int(floor(h.call(3) * MK_AWN.size())), "tarp": int(floor(h.call(23) * MK_TARP.size())), "umb": int(floor(h.call(24) * 4)), "nst": 3 if h.call(25) > 0.5 else 4, "metal": h.call(26) > 0.55,
		"g": [MK_GOODS[g0], MK_GOODS[g1], MK_GOODS[g0 if h.call(27) > 0.5 else int(floor(h.call(28) * NG))]], "gi": [1 if h.call(4) > 0.5 else 0, 1 if h.call(5) > 0.5 else 0, 1 if h.call(6) > 0.5 else 0],
		"vendor": int(floor(h.call(8) * MK_NV)) if h.call(7) < 0.85 else -1, "vz": 0.6 + h.call(9) * 1.2, "shopper": MK_NV + int(floor(h.call(11) * MK_NS)) if h.call(10) < 0.5 else -1, "sz": 0.4 + h.call(12) * 2.0, "sw": 0.8 + h.call(13) * 0.1, "sa": 3.38 + h.call(29) * 0.1,
		"floor": (('flowers' if h.call(15) < 0.3 else ('stack' if h.call(15) < 0.6 else MK_GOODS[int(floor(h.call(16) * 8))])) if h.call(14) < 0.6 else ''), "fz": 0.3 + h.call(17) * 2.2, "fi": 1 if h.call(18) > 0.5 else 0}
	mkMemo[key] = st
	return st
func mkSpr(spr, side, a, y, z, wU):                                 # billboard standing at (side * a, y, z), wU wide in world units
	if not spr: return
	var u = scaleX * persp(z)
	var w = wU * u
	var h = w * float(spr.cv.height) / spr.cv.width
	var cx = sx(side * a, z)
	var gy = projY(z, y)
	ctx.drawImage(spr.cv, cx - w / 2.0, gy - h, w, h)
func mkStripes(pts4, z0, z1, n, col):                               # n stripes (alternate bands along z) on a slanted/vertical strip, batched in one path
	var L = (z1 - z0) / (2.0 * n)
	ctx.beginPath()
	var ok = false
	for q in n:
		var za = z0 + L * (2 * q + 1)
		var zb = za + L
		ok = pathWorld(ctx, pts4.call(za, zb)) or ok
	if ok:
		ctx.fillStyle = col; ctx.fill()
func mkFloor(st, s, z0, u):
	if u <= 26 or not st.floor: return
	if st.floor == 'stack': mkSpr(MK.stack[st.fi], s, 3.55, 0, z0 + st.fz, 0.85)
	else:
		var arr = MK.goods.get(st.floor)
		if arr: mkSpr(arr[st.fi], s, 3.5, 0, z0 + st.fz, 0.9 if st.floor == 'flowers' else 0.85)
func mkDrawStall(st, zs, side):
	var z0 = zs + st.o
	var z1 = z0 + st.w
	var zm = (z0 + z1) / 2.0
	if z1 + K_CAM < NEAR + 0.4: return
	var s = side                                                     # (X(a) = s * a is written out inline)
	var u = scaleX * persp(maxf(zm, -3))
	if st.kind == 'gap':
		if u > 20: mkSpr(MK.stack[st.fi], s, 4.0, 0, zm, 0.9)
		if u > 26 and st.shopper >= 0: mkSpr(MK.fig[st.shopper], s, st.sa, 0, z0 + 0.3, st.sw)
		return
	var umb = st.kind == 'umb'
	# shade on the pavement under the canvas
	quad([P(s * 3.3, 0.123, z0), P(s * 4.95, 0.123, z0), P(s * 4.95, 0.123, z1), P(s * 3.3, 0.123, z1)], MK_COL.shade)
	# booth: back cloth (not under an umbrella), vendor, counter (front + top)
	if not umb: quad([P(s * 4.9, 0, z0), P(s * 4.9, 2.5, z0), P(s * 4.9, 2.5, z1), P(s * 4.9, 0, z1)], '#4a4a48' if st.metal else MK_COL.back)
	if u > 22 and st.vendor >= 0: mkSpr(MK.fig[st.vendor], s, 4.35, 0, minf(z0 + st.vz, z1 - 0.4), 0.88)
	quad([P(s * 3.35, 0, z0), P(s * 3.35, 0.95, z0), P(s * 3.35, 0.95, z1), P(s * 3.35, 0, z1)], '#d8d2c4' if st.metal else MK_COL.wood)
	if st.metal: quad([P(s * 3.349, 0, z0), P(s * 3.349, 0.1, z0), P(s * 3.349, 0.1, z1), P(s * 3.349, 0, z1)], '#8f969c')
	quad([P(s * 3.35, 0.95, z0), P(s * 4.4, 0.95, z0), P(s * 4.4, 0.95, z1), P(s * 3.35, 0.95, z1)], MK_COL.woodTop)
	# goods on the counter, far LOD: just a coloured band
	var ng = 3 if st.w > 2.6 else 2
	var gap = st.w / ng
	if u > 17:
		for c in ng:
			var t = st.g[c]
			var arr = MK.goods.get(t)
			if arr: mkSpr(arr[st.gi[c]], s, 3.85, 0.95, z0 + gap * (c + 0.5), 0.92)
	else: quad([P(s * 3.5, 0.97, z0 + 0.1), P(s * 4.2, 0.97, z0 + 0.1), P(s * 4.2, 0.97, z1 - 0.1), P(s * 3.5, 0.97, z1 - 0.1)], MK_GOODS_COL[st.g[0]])
	if umb:
		if not MK.umb.is_empty(): mkSpr(MK.umb[st.umb], s, 4.1, 0, zm, minf(2.8, st.w + 0.2))
		mkFloor(st, s, z0, u)
		return
	# canvas: slanted top + hanging valance; striped (3 / 4 stripes) or a plain tarp; posts (wood or metal)
	var yf = 2.3
	var yb = 2.78
	var af = 3.45
	var ab = 4.95
	var pal = MK_AWN[st.awn]
	var plain = st.kind == 'plain'
	var col = MK_TARP[st.tarp] if plain else pal[0]
	quad([P(s * af, yf, z0), P(s * ab, yb, z0), P(s * ab, yb, z1), P(s * af, yf, z1)], col)
	if not plain: mkStripes(func(za, zb): return [P(s * af, yf, za), P(s * ab, yb, za), P(s * ab, yb, zb), P(s * af, yf, zb)], z0, z1, st.nst, pal[1])
	else: quad([P(s * (af + 0.5), yf + 0.16, z0), P(s * (af + 0.6), yf + 0.19, z0), P(s * (af + 0.6), yf + 0.19, z1), P(s * (af + 0.5), yf + 0.16, z1)], 'rgba(0,0,0,0.12)')   # a sagging fold
	var yv = 2.12 if plain else 2.02
	quad([P(s * af, yv, z0), P(s * af, yf, z0), P(s * af, yf, z1), P(s * af, yv, z1)], shade(col, 0.9))
	if not plain: mkStripes(func(za, zb): return [P(s * af, yv, za), P(s * af, yf, za), P(s * af, yf, zb), P(s * af, yv, zb)], z0, z1, st.nst, shade(pal[1], 0.92))
	if u > 20:
		for zp in [z0 + 0.06, z1 - 0.06]: quad([P(s * (af - 0.03), 0, zp - 0.035), P(s * (af - 0.03), yv + 0.03, zp - 0.035), P(s * (af - 0.03), yv + 0.03, zp + 0.035), P(s * (af - 0.03), 0, zp + 0.035)], MK_COL.metal if st.metal else MK_COL.post)
	mkFloor(st, s, z0, u)
	if u > 26 and st.shopper >= 0 and MK.fig[st.shopper]: mkSpr(MK.fig[st.shopper], s, st.sa, 0, minf(z0 + st.sz, z1 - 0.2), st.sw)

# ---------- backdrop: old-town houses behind the stalls: plaster, cornice, framed windows with shutters ----------
func mkWindow(X, af, y0, y1, za, zb, id, near):                     # X: Callable a -> side * a
	var xf = X.call(af - 0.004)
	var xg = X.call(af - 0.006)
	if near: quad([P(xf, y0 - 0.1, za - 0.1), P(xf, y1 + 0.08, za - 0.1), P(xf, y1 + 0.08, zb + 0.1), P(xf, y0 - 0.1, zb + 0.1)], '#f1ece2')
	quad([P(xg, y0, za), P(xg, y1, za), P(xg, y1, zb), P(xg, y0, zb)], 'rgba(250,220,150,0.95)' if hsh(id) > 0.82 else '#4f6274')
	if near:
		quad([P(xg, y0, (za + zb) / 2.0 - 0.03), P(xg, y1, (za + zb) / 2.0 - 0.03), P(xg, y1, (za + zb) / 2.0 + 0.03), P(xg, y0, (za + zb) / 2.0 + 0.03)], '#e8e2d6')
		if hsh(id * 3) > 0.45:
			var c = MK_SHUT[int(floor(hsh(id * 5) * MK_SHUT.size()))]
			quad([P(xf, y0, za - 0.42), P(xf, y1, za - 0.42), P(xf, y1, za - 0.1), P(xf, y0, za - 0.1)], c)
			quad([P(xf, y0, zb + 0.1), P(xf, y1, zb + 0.1), P(xf, y1, zb + 0.42), P(xf, y0, zb + 0.42)], c)
func mkBackdrop(i, side, z):
	var id = int(i) * 2 + (1 if side > 0 else 0) + 3000
	var ci = int(floor(hsh(id * 7) * MK_BACK.size()))
	var h = 5.2 + hsh(id * 5) * 3.6
	var len = 6.02
	var z1 = z + len
	var af = 5.3
	var ab = 8.2
	var X = func(a): return side * a
	var s = side                                                     # (X(a) = s * a is written out inline below)
	quad([P(s * af, 0, z), P(s * af, h, z), P(s * af, h, z1), P(s * af, 0, z1)], MK_BACK[ci])
	quad([P(s * (af - 0.002), 0, z), P(s * (af - 0.002), 0.4, z), P(s * (af - 0.002), 0.4, z1), P(s * (af - 0.002), 0, z1)], MK_BACK_DARK[ci])         # plinth
	if z < 95:
		var near = z < 45
		var nf = 2 if h > 7.4 else 1
		var nw = 2 if hsh(id * 9) > 0.5 else 3
		for fl in nf:
			for wi in nw:
				var zc = z + len * (wi + 0.5) / nw
				var y0 = 3.35 + fl * 2.05
				mkWindow(X, af, y0, y0 + 1.25, zc - 0.35, zc + 0.35, id * 7 + fl * 3 + wi, near)
		if near: quad([P(s * (af - 0.003), h - 0.32, z), P(s * (af - 0.003), h - 0.12, z), P(s * (af - 0.003), h - 0.12, z1), P(s * (af - 0.003), h - 0.32, z1)], MK_BACK_CORN[ci])   # cornice
		if near and hsh(id * 41) > 0.5: quad([P(s * (af - 0.003), 0, z1 - 0.06), P(s * (af - 0.003), h, z1 - 0.06), P(s * (af - 0.003), h, z1), P(s * (af - 0.003), 0, z1)], MK_BACK_DARK[ci])  # party wall line
	if z + K_CAM > NEAR: quad([P(s * af, 0, z), P(s * ab, 0, z), P(s * ab, h, z), P(s * af, h, z)], MK_BACK_DARK[ci])
	if hsh(id * 23) > 0.4:
		var xm = s * ((af + ab) / 2.0)
		var rh = 1.3
		quad([P(s * af, h, z), P(xm, h + rh, z), P(xm, h + rh, z1), P(s * af, h, z1)], MK_ROOF[id & 3]); quad([P(xm, h + rh, z), P(s * ab, h, z), P(s * ab, h, z1), P(xm, h + rh, z1)], shade(MK_ROOF[id & 3], 0.75))
		if z + K_CAM > NEAR: quad([P(s * af, h, z), P(xm, h + rh, z), P(s * ab, h, z)], MK_BACK_DARK[ci])
	else: quad([P(s * af, h, z), P(s * ab, h, z), P(s * ab, h, z1), P(s * af, h, z1)], MK_BACK_TOP[ci])
func mkFarRow(i, side, z):                                          # beyond the detailed range: flat house + one canvas band + counter band
	var id = int(i) * 2 + (1 if side > 0 else 0) + 3000
	var ci = int(floor(hsh(id * 7) * MK_BACK.size()))
	var h = 5.2 + hsh(id * 5) * 3.6
	var z1 = z + 6.02
	var s = side                                                     # (X(a) = s * a is written out inline)
	hzPoly(ctx, [P(s * 5.3, 0, z), P(s * 5.3, h, z), P(s * 5.3, h, z1), P(s * 5.3, 0, z1)], MK_BACK[ci])
	hzPoly(ctx, [P(s * 5.3, h, z), P(s * 8.2, h, z), P(s * 8.2, h, z1), P(s * 5.3, h, z1)], MK_BACK_TOP[ci])
	var st = mkStall(i, 0, side)
	hzPoly(ctx, [P(s * 3.35, 0, z), P(s * 3.35, 0.95, z), P(s * 3.35, 0.95, z1), P(s * 3.35, 0, z1)], MK_COL.wood)
	hzPoly(ctx, [P(s * 3.45, 2.3, z), P(s * 4.95, 2.78, z), P(s * 4.95, 2.78, z1), P(s * 3.45, 2.3, z1)], MK_TARP[st.tarp] if st.kind == 'plain' else MK_AWN[st.awn][0])

# ---------- overhead: entrance gate, then sparse bunting / string lights across the road (depth-sorted with the rider, see render()) ----------
func mkOverhead(z0, z1):
	var out = []
	for iv in mkIntervals(z0 - 8, z1):
		var zs = iv[3]                                               # zs = z of the first row of the stretch
		if zs >= z0 - 8 and zs <= z1 and envOfSeg(iv[2] - 1) != 'market': out.append({"z": zs + 0.4, "gate": true})   # gate only where the market begins
		var k = 1
		while zs + k * 21 < iv[1] + 1e-6:
			var z = zs + k * 21 + 0.4
			if z >= z0 - 8 and z <= z1: out.append({"z": z, "gate": false, "lights": k % 2 == 0})
			k += 1
	return out
func drawMkOverhead(o):
	var spr = MK.gate if o.gate else (MK.lights if o.get("lights") else MK.bunting)
	if not spr or o.z + K_CAM < NEAR + 0.6: return
	var u = scaleX * persp(o.z)
	var w = spr.w * u
	var h = spr.h * u
	var cx = sx(0, o.z)
	var gy = projY(o.z, 0 if o.gate else 3.65)
	ctx.drawImage(spr.cv, cx - w / 2.0, gy - h, w, h)
# ground: the road becomes worn setts (a warm tint + joint lines near the rider), the pavement gets a warm tint
func mkGround(zFar):
	var E = ENVIRONMENTS.market
	for iv in mkIntervals(-3, zFar):
		for s in [-1, 1]: quad([P(s * ROAD_HALF, 0.121, iv[0]), P(s * 7.5, 0.121, iv[0]), P(s * 7.5, 0.121, iv[1]), P(s * ROAD_HALF, 0.121, iv[1])], E.tint)
		quad([P(-ROAD_HALF, 0.002, iv[0]), P(ROAD_HALF, 0.002, iv[0]), P(ROAD_HALF, 0.002, iv[1]), P(-ROAD_HALF, 0.002, iv[1])], E.road)
		var za = maxf(iv[0], -K_CAM + NEAR + 0.2)
		var zb = minf(iv[1], 30)
		var RS = 0.34
		var CW = 0.42                                                # setts: rows RS deep, stones CW wide, staggered
		if zb <= za: continue
		ctx.beginPath()
		var n = ceili(za / RS)
		while n * RS < zb:
			var z = n * RS
			ctx.moveTo(sx(-ROAD_HALF, z), projY(z, 0.003)); ctx.lineTo(sx(ROAD_HALF, z), projY(z, 0.003))
			if z < 14:
				var z2 = minf(z + RS, zb)
				var off = (((n % 2) + 2) % 2) * CW / 2.0
				var x = -ROAD_HALF + off
				while x < ROAD_HALF:
					ctx.moveTo(sx(x, z), projY(z, 0.003)); ctx.lineTo(sx(x, z2), projY(z2, 0.003))
					x += CW
			n += 1
		ctx.strokeStyle = E.joint; ctx.lineWidth = maxf(1, scaleX * 0.012); ctx.stroke()

# ---------- market sounds (synthesized, no samples): pumpkin rolling thuds, squash, banana-peel slide ----------
# PORT: mkNB, mkNoise, mkSfxOk, mkThud, mkNoiseBurst and sfx.pumpkinBack / pumpkinRoll / pumpkinBump / squash / peel are ported in the audio class

# ---------- broccoli: the market's debuff instead of alcohol (logic.js): the rider's head grows big for BROC_T s ----------
func mkBroccoliSprite():                                            # a broccoli head on a pale stalk, no lettering
	return mkSprite(0.9, 1.05, 160, _mkDrawBroccoli)
func _mkDrawBroccoli(c):
	c.fillStyle = 'rgba(20,30,10,0.0)'
	var st = c.createLinearGradient(-0.12, 0, 0.12, 0); st.addColorStop(0, '#9fbf6a'); st.addColorStop(0.5, '#d4e8a4'); st.addColorStop(1, '#86a85a')
	c.beginPath(); c.moveTo(-0.1, -0.02); c.lineTo(0.1, -0.02); c.lineTo(0.14, -0.42); c.lineTo(-0.14, -0.42); c.closePath(); c.fillStyle = st; c.fill(); c.lineWidth = 0.012; c.strokeStyle = 'rgba(50,80,20,0.6)'; c.stroke()
	for s in [-1, 1]:
		c.beginPath(); c.moveTo(s * 0.04, -0.3); c.quadraticCurveTo(s * 0.14, -0.4, s * 0.22, -0.5); c.lineWidth = 0.05; c.strokeStyle = '#a9c878'; c.stroke()
	var fls = [[0, -0.78, 0.2], [-0.2, -0.66, 0.17], [0.2, -0.66, 0.17], [-0.11, -0.86, 0.15], [0.12, -0.87, 0.15], [-0.28, -0.52, 0.12], [0.28, -0.52, 0.12], [0, -0.58, 0.16]]
	for e in fls:
		var x = e[0]
		var y = e[1]
		var r = e[2]
		var g = c.createRadialGradient(x - r * 0.3, y - r * 0.35, r * 0.1, x, y, r * 1.05); g.addColorStop(0, '#7cc04e'); g.addColorStop(0.7, '#3f8a2c'); g.addColorStop(1, '#2a5e1c')
		c.beginPath(); c.arc(x, y, r, 0, 6.2832); c.fillStyle = g; c.fill()
	for k in 90:
		var a = hsh(k * 1.3) * 6.2832
		var rr_ = sqrt(hsh(k * 2.7)) * 0.3
		var x = cos(a) * rr_
		var y = -0.72 + sin(a) * rr_ * 0.72
		c.beginPath(); c.arc(x, y, 0.016 + hsh(k) * 0.012, 0, 6.2832); c.fillStyle = 'rgba(160,215,110,0.7)' if hsh(k * 5.1) > 0.5 else 'rgba(25,60,15,0.55)'; c.fill()
func drawBroccoli(o):
	if not MK.broc: mkNeed()
	if not MK.broc or o.z - 0.3 + K_CAM < NEAR + 0.2: return
	softShadow(o.x, o.z + 0.05, 0.4, 0.15, 0.5)
	var spr = MK.broc
	var u = scaleX * persp(o.z)
	var w = 0.72 * u
	var h = w * float(spr.cv.height) / spr.cv.width
	var hop = 0.06 * (1 + sin(time * 3 + (o.get("seed") if o.get("seed") else 0)))
	ctx.drawImage(spr.cv, sx(o.x, o.z) - w / 2.0, projY(o.z, hop) - h, w, h)
# big hair: only the curly top grows (ears, the faded sides and the neck stay as they are). The afro is baked in BROC_NST growth stages
# at ~1.25 px per rider-sprite px (crisp when enlarged), in the rider's own hair colours (sampled from rider2-rider-body.png), and drawn
# with its bottom on the hairline (sprite px BROC_HAIR.px / py); between two stages the nearest one is scaled a little.
var BROC_HAIR = {"px": 58, "py": 6}                                # hairline centre on the rider sprite (the curly top ends here)
const BROC_NST = 6
const BROC_Q = 1.25
var BROC_HAIR_COL = {"base": '#1f1511', "dark": ['#100603', '#170f0c', '#1d1310'], "mid": ['#2a1c17', '#33221c', '#3a2a23'], "hi": ['#4a352c', '#5a4236', '#40302a']}
var brocHairCv = [null, null, null, null, null, null]               # BROC_NST entries (JS: a sparse array)
func brocHairSize(g): return {"rx": 22 + 170 * g, "H": 30 + 300 * g}   # half-width / height in sprite px; g = 1: full effect
func brocHairStage(k):
	var g = float(k + 1) / BROC_NST
	var bs = brocHairSize(g)
	var rx = bs.rx
	var HH = bs.H                                                    # (JS: H)
	var Q = BROC_Q
	var R = 2.4 + 3.6 * g
	var pad = R * 2.5
	var hb = 19                                                      # hb: half-width of the real hairline
	var cw = int(ceil((2 * rx + 2 * pad) * Q))
	var ch = int(ceil((HH + pad + 4) * Q))
	var cv = make_canvas(cw, ch)
	var c = cv.getContext('2d')
	c.setTransform(Q, 0, 0, Q, cw / 2.0, ch - 4 * Q)                 # origin = hairline centre, sprite px units, y up = negative
	c.lineCap = 'round'
	var C = BROC_HAIR_COL
	var n = [0]
	var rnd2 = func():
		var v = hsh(k * 977 + n[0] * 1.618)
		n[0] += 1
		return v
	var pick = func(a): return a[int(floor(rnd2.call() * a.size()))]
	# silhouette: sits on the hairline with the hairline's width, swells out to rx within the lower ~22 % of the height, round on top; lumpy outline
	var wAt = func(t): return (hb + (rx - hb) * pow(sin(t / 0.22 * PI / 2), 0.7)) if t < 0.22 else (rx if t < 0.5 else rx * sqrt(maxf(0, 1 - pow((t - 0.5) / 0.5, 2))))
	var lump = func(t, s): return 1 + 0.05 * sin(t * 23 + s * 1.3 + k) + 0.035 * sin(t * 41 + s * 2.1)
	var pts = []
	for i in 61:
		var t = i / 60.0
		pts.append([wAt.call(t) * lump.call(t, 1) + (0 if t > 0.97 else 0), -t * HH])
	for i in range(60, -1, -1):
		var t = i / 60.0
		pts.append([-wAt.call(t) * lump.call(t, -1), -t * HH])
	var shape = func():
		c.beginPath()
		for i in pts.size():
			var p = pts[i]
			if i: c.lineTo(p[0], p[1])
			else: c.moveTo(p[0], p[1])
		c.closePath()
	var curl = func(x, y, r):
		var a0 = rnd2.call() * 6.2832
		var dk = rnd2.call()
		c.beginPath(); c.arc(x, y, r, a0, a0 + 4.2 + rnd2.call()); c.lineWidth = r * 0.62; c.strokeStyle = pick.call(C.dark) if dk < 0.5 else pick.call(C.mid); c.stroke()
		if rnd2.call() < 0.7:
			c.beginPath(); c.arc(x - r * 0.15, y - r * 0.25, r * 0.7, 3.6, 4.9); c.lineWidth = r * 0.26; c.strokeStyle = pick.call(C.hi); c.stroke()
	shape.call(); c.fillStyle = C.base; c.fill()
	# puffy outline: clumps of coils along the edge (not along the bottom, which sits on the head)
	for i in range(2, pts.size() - 2):
		var p = pts[i]
		if -p[1] < HH * 0.06: continue
		for q in 2:
			var x = p[0] + (rnd2.call() - 0.5) * R
			var y = p[1] + (rnd2.call() - 0.5) * R
			c.beginPath(); c.arc(x, y, R * 0.9, 0, 6.2832); c.fillStyle = C.base; c.fill(); curl.call(x, y, R * (0.7 + 0.4 * rnd2.call()))
	c.save(); shape.call(); c.clip()
	var N = int(ceil(0.8 * 2 * rx * HH / (R * R) * 1.1))
	for i in N:
		var t = rnd2.call()
		if rnd2.call() > wAt.call(t) / rx: t = rnd2.call()
		var x = (rnd2.call() * 2 - 1) * wAt.call(t)
		curl.call(x, -t * HH, R * (0.6 + 0.5 * rnd2.call()))
	var g2 = c.createRadialGradient(-rx * 0.35, -HH * 0.72, R, 0, -HH * 0.5, maxf(rx, HH) * 0.9)
	g2.addColorStop(0, 'rgba(255,220,190,0.12)'); g2.addColorStop(0.55, 'rgba(0,0,0,0)'); g2.addColorStop(1, 'rgba(0,0,0,0.38)')
	c.fillStyle = g2; c.fillRect(-rx - pad, -HH - pad, 2 * rx + 2 * pad, HH + 2 * pad)
	c.restore()
	return cv
func brocHairJobs():
	var J = []
	for k in BROC_NST: J.append(_mkJobBrocHair.bind(k))
	return J
func _mkJobBrocHair(k):
	if not brocHairCv[k]: brocHairCv[k] = brocHairStage(k)
# called from drawPlayer() inside the rider's transform: top = screen y of sprite row 0 (incl. the bob), left = x of sprite column 0, rs = sprite px -> screen px
func drawBrocHead(left, top, rs):
	if not (brocK > 0): return
	var g = brocK * brocK * (3 - 2 * brocK)
	var k = int(maxf(0, minf(BROC_NST - 1, js_round(g * BROC_NST) - 1)))
	if not brocHairCv[k]: brocHairCv[k] = brocHairStage(k)
	var cv = brocHairCv[k]
	var sc = brocHairSize(g).H / brocHairSize(float(k + 1) / BROC_NST).H * rs / BROC_Q
	var ax = left + BROC_HAIR.px * rs
	var ay = top + BROC_HAIR.py * rs
	ctx.drawImage(cv, ax - cv.width / 2.0 * sc, ay - (cv.height - 4 * BROC_Q) * sc, cv.width * sc, cv.height * sc)
# PORT: sfx.crunch is ported in the audio class

func _init_market():
	ENV_CYCLE_LEN = 0
	for c in ENV_CYCLE: ENV_CYCLE_LEN += c[1]
	ENV_ROW0 = XS_AT + 2
	MK_BACK_DARK = []
	MK_BACK_TOP = []
	MK_BACK_CORN = []
	for c in MK_BACK:
		MK_BACK_DARK.append(shade(c, 0.78)); MK_BACK_TOP.append(shade(c, 0.62)); MK_BACK_CORN.append(shade(c, 1.08))
	MK_PEOPLE = MK_VENDORS + MK_SHOPPERS
	MK_NV = MK_VENDORS.size()
	MK_NS = MK_SHOPPERS.size()


# ===================== curve.js =====================

# ---------- Curving street (visual only: gameplay, lanes and hitboxes stay straight) ----------
# The street bends smoothly left / right: 4 gentle curves in the first cycle, the full schedule (up to blind bends) from block 12 on. OutRun-style, but in world units: every world point (x, z) is drawn at
# x + cvX(z), where cvX(z) is the lateral offset of the street's centre line at depth z relative to the rider's tangent: cvX = double integral of
# the curvature k(s) along the street (s = distance + z; k > 0 bends right, k < 0 left). So the rider and the camera stay upright and
# level, the street under the rider is straight and only the part ahead swings away. Everything that projects through sx() / projW() bends with it
# (strips, kerbs, dashes, houses, stalls, trees, lamps, obstacles, pick-ups, cars); long polygons are subdivided along z (pathWorld), the textured
# ground cache is blitted one scanline at a time with the offset (as it already is for the lateral camera follow).
const CV_B0 = 12                    # first block of the full curve schedule (blocks are XS_BLOCK_ROWS * 6 = 120 u long, one cross street each at 96..114)
# the first cycle (blocks 0..11) gets 4 gentle curves, left / right pairs inside the 4-block heading groups: block 0 stays straight (the run starts
# straight), 1 left + 2 right, block 3 straight, 4 left + 5 right - all in the first city stretch (the market starts at u 708, inside block 5's cross street)
var CV_FIRST = [1, 2, 4, 5]
var CV_BLK = XS_BLOCK_ROWS * 6
const CV_U0 = 4
const CV_E = 22
const CV_H = 40
const CV_LEN = CV_U0 + 2 * CV_E + CV_H   # a curve occupies u = 4..88 of its block (the cross street at 96.. stays straight)
var CV_XIN = ROAD_HALF + SW_W     # lateral position of the house facades (inner edge of the sidewalks)
const CV_GM = 120                     # extra ground-cache margin (px) for the bend
# kinds of curve (curvature 1/u, easing length E and hold length H in u; start u0 in the block; 2E + H = 84, for the blind bend 52: an ~85 degree turn): gentle, medium, strong and the BLIND bend (tight, with tall houses on both sides:
# the far road disappears behind the houses on the inside of the turn). Groups of 4 blocks: left, right (blind: left, straight block, right, straight block).
var CV_KINDS = [{"amp": 0.0022, "E": 22, "H": 40}, {"amp": 0.0034, "E": 22, "H": 40}, {"amp": 0.0048, "E": 22, "H": 40}, {"amp": 0.04, "E": 8, "H": 36, "u0": 16, "blind": true}]
const CV_SIGN_LEAD = 56             # the warning sign stands this far (u) before the start of a blind bend
const CV_TALL = 7                   # houses at least this tall hide the road behind them (their roof is above the line of sight of the camera)
const CV_N1 = 86
const CV_N2 = 27
const CV_STEP1 = 4
const CV_STEP2 = 24
const CV_Z0 = -8  # sample table: z = -8..332 step 4, then step 24 to ~956
# PORT: the Float32Array tables (ml, mr, c, th, k) are plain Arrays (reference type), sized and zero-filled in _init_curve()
var CV = {"yaw": 0.2, "on": false, "armed": false, "occ": false, "ml": [], "mr": [], "force": null, "c": [], "th": [], "k": [], "sky": 0}
func cvSm(t): return 0.0 if t <= 0 else (1.0 if t >= 1 else t * t * (3 - 2 * t))
func cvZ(i): return float(CV_Z0 + i * CV_STEP1) if i < CV_N1 else float(CV_Z0 + (CV_N1 - 1) * CV_STEP1 + (i - CV_N1 + 1) * CV_STEP2)
# curve number i (0 = left gentle, 1 = right gentle, 2 = left medium, ...): pairs of opposite curves, so the street's net heading returns to 0
func cvBlock(i):     # i = 6 / 7: the blind bends left / right (blocks 24 / 26)
	i = int(i)
	return (CV_B0 + 4 * (i >> 1) + (i & 1)) if i < 6 else (CV_B0 + 12 + 2 * (i - 6))
func cvOfBlock(b):
	return null   # 3D version: the street is straight
	b = int(b)
	if b < CV_B0:
		var i = CV_FIRST.find(b); var K0 = CV_KINDS[0]
		return null if i < 0 else {"amp": K0.amp * (1 if i & 1 else -1), "E": K0.E, "H": K0.H, "u0": CV_U0, "blind": false}
	var j = b - CV_B0
	var g = j >> 2; var ph = j & 3; var K = CV_KINDS[g % CV_KINDS.size()]
	var blind = K.get("blind", false)
	if (((ph & 1) != 0) if blind else ph > 1): return null
	var s = (1 if ph else -1) if blind else (1 if ph else -1)
	return {"amp": K.amp * s, "E": K.E, "H": K.H, "u0": CV_U0 if K.get("u0") == null else K.u0, "blind": bool(blind)}
func cvTall(row):     # rows of a blind bend: tall houses on both sides
	var cb = cvOfBlock(floori(float(row) / XS_BLOCK_ROWS))
	return cb != null and cb.blind
func cvK(s):                                                    # curvature of the scheduled street at world distance s
	var b = floori(s / float(CV_BLK)); var cb = cvOfBlock(b)
	if cb == null: return 0.0
	var E = cb.E; var Hh = cb.H; var u = s - b * CV_BLK - cb.u0
	if u <= 0 or u >= 2 * E + Hh: return 0.0
	return cb.amp * (cvSm(float(u) / E) if u < E else (1.0 if u < E + Hh else cvSm(float(2 * E + Hh - u) / E)))
func cvPart(u, E, Hh):                                           # integral of the unit curve profile (easing E, hold H) from its start to u
	if u <= 0: return 0.0
	var ei = func(t): return E * (t * t * t - t * t * t * t / 2.0)
	if u < E: return ei.call(float(u) / E)
	if u < E + Hh: return E / 2.0 + (u - E)
	var v = minf(u - E - Hh, E); return E / 2.0 + Hh + v - ei.call(v / E)
func cvHeading(s):                                              # accumulated heading (rad) of the street at s, 0 outside the curve groups
	var b = floori(s / float(CV_BLK))
	if b < 0: return 0.0
	var th = 0.0; var g0 = (b >> 2) << 2                              # groups of 4 blocks (CV_B0 is a multiple of 4)
	for q in range(g0, b + 1):
		var cb = cvOfBlock(q)
		if cb == null: continue
		th += cb.amp * (cvPart(s - b * CV_BLK - cb.u0, cb.E, cb.H) if q == b else cvPart(1e9, cb.E, cb.H))
	return th
# called once per frame before drawing: fills the offset table for z = -8..956 ahead of the rider and the horizon (sky) shift
func curveFrame():
	var n = CV_N1 + CV_N2; var k = CV.k; var th = CV.th; var c = CV.c; var mx = 0.0
	for i in n:
		var z = cvZ(i)
		k[i] = CV.force * (1 - cvSm((z - 160) / 160.0)) if CV.force != null else cvK(distance + z)   # a forced constant curve fades out beyond ~160 u
		if absf(k[i]) > mx: mx = absf(k[i])
	CV.on = mx > 1e-7; CV.armed = CV.force != null or distance > CV_FIRST[0] * CV_BLK - 200   # armed: from shortly before the first curve on, the ground cache keeps its wider margin
	if not CV.on:
		CV.sky = 0; CV.occ = false; return
	var i0 = int(js_round(-CV_Z0 / float(CV_STEP1)))                          # sample at z = 0
	th[i0] = 0.0; c[i0] = 0.0
	for i in range(i0, n - 1):
		var h = cvZ(i + 1) - cvZ(i); th[i + 1] = th[i] + 0.5 * (k[i] + k[i + 1]) * h; c[i + 1] = c[i] + 0.5 * (th[i] + th[i + 1]) * h
	for i in range(i0, 0, -1):
		var h = cvZ(i - 1) - cvZ(i); th[i - 1] = th[i] + 0.5 * (k[i] + k[i - 1]) * h; c[i - 1] = c[i] + 0.5 * (th[i] + th[i - 1]) * h
	if CV.yaw != 0:   # look-ahead pan (camera yaw, no roll): the view turns towards the bend, the rider stays put
		var a = -CV.yaw * th[int(js_round((36 - CV_Z0) / float(CV_STEP1)))]
		for i in n: c[i] += a * cvZ(i)
	var hd = CV.force * 45 if CV.force != null else cvHeading(distance)
	hd = 0.5 * tanh(hd / 0.5)                                    # soft limit: a 55 degree turn must not carry the sun off the screen
	CV.sky = -hd * scaleX * F_PROJ                                    # distant things (sun, skyline) swing the other way as the rider turns
	cvOccFrame()
# ---------- Inner-house occlusion ----------
# Everything that stands on the street (cars, obstacles, pick-ups, lamps, trees, signs, traffic lights) is drawn after the houses, in front of them. Where
# the street bends, the houses on the inside of the turn must hide what is around the corner: an object at depth z is hidden by the facade of any house nearer than z
# whose screen position lies beyond the object. So per frame the table CV.ml / CV.mr holds, for every depth sample, the running maximum (left facade) / minimum (right
# facade) of the facade's screen x over all nearer tall houses (the silhouette of the inner corner); cvClip() clips an object to the free part of the screen.
func cvOccFrame():
	var n = CV_N1 + CV_N2; var cl = player.x * follow; var sc = scaleX * F_PROJ; var ml = -1e5; var mr = 1e5
	var cml = CV.ml; var cmr = CV.mr; var cc = CV.c
	for i in n:
		var z = cvZ(i)
		if z > -3 and z < 345:
			var Z = maxf(NEAR, z + K_CAM); var row = floori((distance + z) / 6.0)
			if not xsGapRow(row) and envOfRow(row) != "market":
				if cityH(row * 2 + 1000) >= CV_TALL:
					var x = vpX + (-CV_XIN + cc[i] - cl) * sc / Z
					if x > ml: ml = x
				if cityH(row * 2 + 1001) >= CV_TALL:
					var x2 = vpX + (CV_XIN + cc[i] - cl) * sc / Z
					if x2 < mr: mr = x2
		cml[i] = ml; cmr[i] = mr
	# the occluders only matter once a silhouette has moved over the road: check that the running extremes reach the road's edge somewhere
	CV.occ = false
	for i in n:
		if CV.occ: break
		var z = cvZ(i)
		if z > 0 and z < 100:
			var Z = z + K_CAM
			if cml[i] > vpX + (-ROAD_HALF - cl) * sc / Z - 40 or cmr[i] < vpX + (ROAD_HALF - cl) * sc / Z + 40: CV.occ = true
func cvOccAt(a, z):
	var f
	if z <= CV_Z0: f = 0.0
	elif z < 332: f = (z - CV_Z0) / float(CV_STEP1)
	else: f = CV_N1 - 1 + (z - 332) / float(CV_STEP2)
	if f >= CV_N1 + CV_N2 - 1: return a[CV_N1 + CV_N2 - 1]
	var i = int(f); var t = f - i; return a[i] + (a[i + 1] - a[i]) * t
# draw fn() (an object centred at world x, depth z, half-width hw) only where the houses on the inside of the bend do not hide it
func cvClip(x, z, hw, fn):
	if not CV.on or not CV.occ or z < 1:
		fn.call(); return
	var l = cvOccAt(CV.ml, z); var r = cvOccAt(CV.mr, z); var w = hw * scaleX * F_PROJ / maxf(NEAR, z + K_CAM); var c = sx(x, z)
	if c - w >= l and c + w <= r:
		fn.call(); return
	if c + w <= l or c - w >= r: return                              # completely behind the corner
	ctx.save(); ctx.beginPath(); ctx.rect(l, -200, r - l, H + 400); ctx.clip(); fn.call(); ctx.restore()
func cvX(z):                                                    # lateral offset of the street centre line at depth z (world units)
	if not CV.on: return 0.0
	var f
	if z <= CV_Z0: f = 0.0
	elif z < 332: f = (z - CV_Z0) / float(CV_STEP1)
	else: f = CV_N1 - 1 + (z - 332) / float(CV_STEP2)
	var c = CV.c
	if f >= CV_N1 + CV_N2 - 1: return c[CV_N1 + CV_N2 - 1]
	var i = int(f); var t = f - i; return c[i] + (c[i + 1] - c[i]) * t
# subdivide the edges of a world polygon along z (geometric steps in depth) so a long strip follows the bend
func cvSubdiv(pts):
	var out = []; var n = pts.size()
	for i in n:
		var a = pts[i]; var b = pts[(i + 1) % n]; out.append(a)
		var d0 = camDepth(a[2], 0); var d1 = camDepth(b[2], 0)
		if absf(b[2] - a[2]) < 1.5: continue
		var lo = maxf(NEAR, minf(d0, d1)); var hi = maxf(d0, d1); var m = int(min(90, ceil(log(hi / lo) / 0.07), ceil((hi - lo) / 3.0)))
		if m < 2: continue
		for j in range(1, m):
			var dj = lo * pow(hi / lo, float(j) / m) if d0 < d1 else hi / pow(hi / lo, float(j) / m); var t = (dj - d0) / (d1 - d0)
			out.append([a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t])
	return out

# ---------- Warning sign + chevron boards (pre-rendered sprites; no text, no logos) ----------
# A red-bordered warning triangle with a bend arrow stands on the right-hand pavement CV_SIGN_LEAD u before every blind bend; chevron boards (yellow, black chevrons)
# stand on the outer pavement along the bend. They are baked once (cvSprites(), warmed up in the menu by bakeWarm) in 4 mip levels so far signs do not shimmer.
const CV_SIGN_X = 3.25
const CV_SPX = 200
var CV_SPR = null
func cvSignItems(z0, z1):                                       # signs / chevrons whose z (relative to the rider) lies in [z0, z1]
	var out = []; var b0 = floori((distance + z0) / float(CV_BLK)) - 1; var b1 = floori((distance + z1) / float(CV_BLK)) + 2
	for b in range(b0, b1 + 1):
		var cb = cvOfBlock(b)
		if cb == null or not cb.blind: continue
		var dir = -1 if cb.amp < 0 else 1; var s0 = b * CV_BLK + cb.u0
		var z = s0 - CV_SIGN_LEAD - distance
		if z >= z0 and z <= z1: out.append({"type": "sign", "dir": dir, "x": CV_SIGN_X, "z": z})
		var s = ceil((s0 + cb.E - 4) / 6.0) * 6 + 0.4
		while s < s0 + cb.E + cb.H + 6:      # on the row borders (lamps stand in the middle of the rows)
			z = s - distance
			if z >= z0 and z <= z1: out.append({"type": "chev", "dir": dir, "x": -dir * CV_SIGN_X, "z": z})
			s += 12
	return out
func cvSprites():
	if CV_SPR: return CV_SPR
	var res = []
	for spr in [cvMakeSign(-1), cvMakeSign(1), cvMakeChev(-1), cvMakeChev(1)]:
		var lv = [spr]
		for j in range(1, 4):                                    # mip levels, each half the size of the previous one
			var p = lv[j - 1]; var cv = makeCanvas(maxf(1, js_round(p.cv.width / 2.0)), maxf(1, js_round(p.cv.height / 2.0))); var c = cv.getContext("2d")
			c.imageSmoothingQuality = "high"; c.drawImage(p.cv, 0, 0, cv.width, cv.height)
			lv.append({"cv": cv, "ax": p.ax / 2.0, "ay": p.ay / 2.0})
		res.append(lv)
	CV_SPR = res
	return CV_SPR
func cvTri(c, cx, cy, R):
	c.beginPath()
	for k in 3:
		var a = -PI / 2 + k * 2 * PI / 3; var x = cx + R * cos(a); var y = cy + R * sin(a)
		if k: c.lineTo(x, y)
		else: c.moveTo(x, y)
	c.closePath()
func cvMakeSign(dir):                                           # dir -1: dangerous bend to the left, 1: to the right
	var w = 300; var h = 640; var ax = 150; var ay = 620; var cv = makeCanvas(w, h); var c = cv.getContext("2d")
	if dir > 0:
		c.translate(w, 0); c.scale(-1, 1)
	c.fillStyle = "rgba(0,0,0,0.22)"; c.beginPath(); c.ellipse(ax + 16, ay + 2, 48, 10, 0, 0, PI * 2); c.fill()
	var pg = c.createLinearGradient(ax - 7, 0, ax + 7, 0); pg.addColorStop(0, "#d5d8dc"); pg.addColorStop(0.5, "#9ea3a9"); pg.addColorStop(1, "#6d7278")
	c.fillStyle = pg; c.fillRect(ax - 7, 330, 14, ay - 330 + 2)
	c.fillStyle = "#5f646a"; c.fillRect(ax - 11, ay - 4, 22, 6)
	var cy = 268
	c.lineJoin = "round"
	c.save(); c.translate(6, 7); c.fillStyle = "rgba(0,0,0,0.22)"; c.strokeStyle = "rgba(0,0,0,0.22)"; c.lineWidth = 30; cvTri(c, ax, cy, 128); c.fill(); c.stroke(); c.restore()
	c.fillStyle = "#d6221d"; c.strokeStyle = "#d6221d"; c.lineWidth = 30; cvTri(c, ax, cy, 128); c.fill(); c.stroke()
	c.fillStyle = "#fefefc"; c.strokeStyle = "#fefefc"; c.lineWidth = 16; cvTri(c, ax, cy, 106); c.fill(); c.stroke()
	# bend arrow: stem from the bottom, curving to the left, arrow head
	c.save(); c.translate(ax, cy + 12); c.scale(0.9, 0.9)
	c.strokeStyle = "#16161a"; c.fillStyle = "#16161a"; c.lineWidth = 15; c.lineCap = "butt"; c.lineJoin = "round"
	c.beginPath(); c.moveTo(14, 50); c.lineTo(14, 10); c.quadraticCurveTo(14, -17, -14, -31); c.stroke()
	var dx = -0.92; var dy = -0.40; var ex = -14; var ey = -31; var nx = -dy; var ny = dx     # head: tip ahead of the stem end
	c.beginPath(); c.moveTo(ex + dx * 24, ey + dy * 24); c.lineTo(ex + nx * 21, ey + ny * 21); c.lineTo(ex - nx * 21, ey - ny * 21); c.closePath(); c.fill()
	c.restore()
	return {"cv": cv, "ax": ax, "ay": ay}
func cvMakeChev(dir):                                           # yellow board with two black chevrons pointing in the direction of the bend
	var w = 220; var h = 420; var ax = 110; var ay = 400; var cv = makeCanvas(w, h); var c = cv.getContext("2d")
	if dir > 0:
		c.translate(w, 0); c.scale(-1, 1)
	c.fillStyle = "rgba(0,0,0,0.2)"; c.beginPath(); c.ellipse(ax + 12, ay + 2, 38, 8, 0, 0, PI * 2); c.fill()
	var pg = c.createLinearGradient(ax - 6, 0, ax + 6, 0); pg.addColorStop(0, "#cfd2d6"); pg.addColorStop(0.5, "#979ca2"); pg.addColorStop(1, "#6a6f75")
	c.fillStyle = pg; c.fillRect(ax - 6, 230, 12, ay - 230 + 2)
	var rrc = func(x, y, w2, h2, r):
		c.beginPath(); c.moveTo(x + r, y); c.arcTo(x + w2, y, x + w2, y + h2, r); c.arcTo(x + w2, y + h2, x, y + h2, r); c.arcTo(x, y + h2, x, y, r); c.arcTo(x, y, x + w2, y, r); c.closePath()
	c.save(); c.translate(5, 6); c.fillStyle = "rgba(0,0,0,0.2)"; rrc.call(ax - 88, 90, 176, 150, 12); c.fill(); c.restore()
	c.fillStyle = "#f4c20d"; rrc.call(ax - 88, 90, 176, 150, 12); c.fill(); c.lineWidth = 8; c.strokeStyle = "#1c1c1f"; c.stroke()
	c.strokeStyle = "#1c1c1f"; c.lineWidth = 26; c.lineJoin = "miter"; c.lineCap = "butt"; c.miterLimit = 6
	c.beginPath(); c.moveTo(ax + 26, 165 - 46); c.lineTo(ax - 28, 165); c.lineTo(ax + 26, 165 + 46); c.stroke()
	return {"cv": cv, "ax": ax, "ay": ay}
func cvDrawSign(it):
	if nearD(it.x, 1, it.z) < 0: return
	var lv = cvSprites()[(0 if it.type == "sign" else 2) + (1 if it.dir > 0 else 0)]; var u = scaleX * persp(it.z)
	var j = int(maxf(0, minf(3, floor(log(CV_SPX / maxf(1, u * DPR)) / log(2.0))))); var S = lv[j]; var k = u * DPR / (CV_SPX / float(1 << j)) / DPR   # sprite px -> css px
	ctx.drawImage(S.cv, sx(it.x, it.z) - S.ax * k, projY(it.z, 0) - S.ay * k, S.cv.width * k, S.cv.height * k)

func _init_curve():
	for key in ["ml", "mr", "c", "th", "k"]:
		var a = []
		a.resize(CV_N1 + CV_N2)
		a.fill(0.0)
		CV[key] = a


# ===================== traffic.js =====================

# ---------- Traffic: small cars on the road ----------
# Two kinds: a white estate car with a flashing roof light bar (ambulance) and a black boxy SUV. They live in the normal
# obstacles list (type 'ambulance' / 'suv') and use the normal collision test in update(); a hit ends the run ("Nemáš reflexy závodníka!" / "Potkal jsi hranatou legendu!").
# Two directions:
#  - oncoming (dir -1): appears far ahead and drives towards the rider;
#  - from behind (dir +1): a "!" shows at the bottom of the screen in its lane and the car honks, then (after CAR_WARN s)
#    it drives past the rider and on down the street.
# Fairness:
#  - a car is planned first: from then on spawnRow() keeps its lane empty (and keeps another road lane passable in every row);
#    the car spawns once nothing (obstacle, oil, pothole, power bank) is left in that lane, so it never drives through other
#    obstacles. A car from behind keeps its lane reserved until it has left the street ahead.
#  - an oncoming car spawns just in front of the row spawn distance, so every row spawned later is behind it;
#  - at most two cars at a time, never two in one lane, never both reserved lanes plus a blocked third one.
var CARS = {
	"ambulance": { "w": 1.0, "L": 2.5, "H": 1.3, "hB": 0.72, "V": 7.0, "ws": [0.78, 1.15], "tail": [0.04, 0.22] },
	"suv":       { "w": 1.1, "L": 2.55, "H": 1.5, "hB": 0.82, "V": 8.0, "ws": [0.62, 0.82], "tail": [0.02, 0.07] },
	"pumpkin":   { "w": 1.1, "L": 1.1, "H": 1.15, "hB": 0.6, "V": 7.0 }          # farmers' market (market.js): a big rolling pumpkin instead of a car, same mechanic
}
var CAR_SPAWN_Z = 69.0        # = DRAW_DIST - 1 (assigned again in _init_traffic)
const CAR_BACK_Z = -7.6      # a car from behind waits here (behind the camera, out of view)
const CAR_WARN = 1.4         # s between the "!" + horn and the car setting off
# A car from behind overtakes the rider at a speed RELATIVE to the rider: CAR_PASS_V + CAR_PASS_K * speed (u/s). With a fixed 8 u/s it took ~12 s to
# leave the street at any game speed (the faster the game, the more street the rider covered meanwhile), the lane stayed reserved the whole time
# and spawnRow() could not use it. Now it takes ~5.4 s at speed 9, ~4 s at 17 and ~3.4 s at 26, the "!" warning (CAR_WARN) is unchanged.
const CAR_PASS_V = 10.0
const CAR_PASS_K = 0.6
func carRelSpeed(): return CAR_PASS_V + CAR_PASS_K * speed
var carTimer = 0.0
var carSirenT = 0.0
var carPlan = null           # { lane, type, dir, t }: lane reserved for the next car

func _init_traffic():
	CAR_SPAWN_Z = DRAW_DIST - 1

func trafficReset():
	carTimer = 3 + randf() * 2
	carSirenT = 0.0
	carPlan = null
	v8Stop()
func isCar(o): return CARS.has(o.type)
# lanes spawnRow() must keep empty: the planned car's lane and the lanes of cars from behind still on the street
func carKeep():
	var k = obstacles.filter(func(o): return isCar(o) and o.dir > 0).map(func(o): return o.lane)
	if carPlan != null: k.append(carPlan.lane)
	return k

# lane L is clear between the rider and the far end, and every obstacle row ahead still has a passable road lane
# outside L and the other reserved lanes
func carLaneClear(L):
	if xsVehBusy(): return false                                  # a vehicle crosses / is about to cross at an intersection (intersection.js)
	if obstacles.any(func(o): return o.lane == L and o.z > -2.6 and o.z < CAR_SPAWN_Z + 3): return false
	if energies.any(func(e): return e.lane == L and e.z > -1 and not e.got): return false
	if likes.any(func(c): return c.lane == L and c.z > -1 and not c.got): return false   # pick-ups already on the street stay: the car waits until they are collected / passed
	var excl = carKeep() + [L]
	var rows = {}
	for o in obstacles:
		if o.z > -1 and not isCar(o):
			var k = to_fixed(o.z, 2)
			if not rows.has(k): rows[k] = []
			rows[k].append(o)
	for row in rows.values():
		if not ROAD_LANES.any(func(l): return not excl.has(l) and not row.any(func(o): return o.lane == l and blocksLane(o))): return false
	return true
func trySpawnCar():
	var P0 = carPlan
	var L = P0.lane
	if obstacles.any(func(o): return isCar(o) and o.lane == L) or not carLaneClear(L): return false
	var back = P0.dir > 0
	var type = "pumpkin" if mkPumpkinZone() else P0.type   # in the market the planned car comes as a pumpkin
	obstacles.append({ "type": type, "dir": P0.dir, "lane": L, "x": laneX(L), "z": CAR_BACK_Z if back else CAR_SPAWN_Z,
		"wait": CAR_WARN if back else 0.0, "hit": false, "honked": back, "ph": randf() * 6 })
	if back:   # from behind: its own double honk (pumpkin: rumble + bumps) together with the "!" warning
		if type == "pumpkin": sfx.pumpkinBack()
		else: sfx.hornBack()
	if type == "suv": v8Play()        # V8 rev announces the SUV
	carPlan = null
	return true

# farthest object (obstacle, pick-up, power bank) in lane L ahead of the rider (-1 = empty); the `load` helper of trafficUpdate()
func _carLaneLoad(L):
	var m = -1.0
	for o in obstacles:
		if o.lane == L and o.z > -1: m = maxf(m, o.z)
	for c in likes:
		if c.lane == L and c.z > -1: m = maxf(m, c.z)
	for e in energies:
		if e.lane == L and e.z > -1: m = maxf(m, e.z)
	return m

# called every update step while playing (after the common scroll by speed * dt)
func trafficUpdate(dt):
	var diff = minf(1.0, distance / 1500.0)
	if carPlan != null:
		carPlan.t += dt
		if trySpawnCar() or (carPlan != null and carPlan.t > 10):
			carPlan = null
			carTimer = (4.2 - 2 * diff) * (0.75 + randf() * 0.5)
	elif obstacles.filter(isCar).size() < 2 and not xsVehBusy() and carKeep().size() == 0:   # only ONE lane is ever reserved: with two, spawnRow() had no free lane left for obstacles
		carTimer -= dt
		if carTimer <= 0 and distance > 50:
			var busy = obstacles.filter(isCar).map(func(o): return o.lane) + carKeep()
			var lanes = ROAD_LANES.filter(func(l): return not busy.has(l))
			if lanes.size() >= 2: # always leave a lane without any car
				# the lane that clears first: the one whose farthest object (obstacle, pick-up, power bank) is nearest to the rider (-1 = empty)
				# PORT: JS shuffles with sort(() => Math.random() - 0.5), then stable-sorts by load; here shuffle() + sort by load with the shuffled index as tiebreak
				lanes.shuffle()
				var keyed = []
				for i in range(lanes.size()): keyed.append([_carLaneLoad(lanes[i]), i, lanes[i]])
				keyed.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
				var ls = keyed.map(func(q): return q[2])
				# reserve a lane only when it clears within ~3 s (everything in it is near the rider); otherwise look again in 0.4 s - the reservation
				# would keep that lane empty of obstacles and pick-ups for the whole wait
				if _carLaneLoad(ls[0]) > maxf(20.0, 3 * speed): carTimer = 0.4
				else: carPlan = { "lane": ls[0], "type": "ambulance" if randf() < 0.5 else "suv", "dir": 1 if randf() < 0.35 else -1, "t": 0.0 }
			else: carTimer = 0.5
	var siren = false
	for o in obstacles:
		var C = CARS.get(o.type)
		if C == null: continue
		o.ph += dt
		if o.dir > 0:
			if o.wait > 0:
				o.wait -= dt
				o.z = CAR_BACK_Z
			else: o.z += (speed + carRelSpeed()) * dt       # undo the common scroll and overtake (relative speed carRelSpeed())
			if o.z > DRAW_DIST + 6: o.got = true           # gone down the street: frees its lane
		else:
			o.z -= C.V * dt
			# horn when the rider sits in its lane
			if not o.honked and o.z < 26 and o.z > 4 and absf(player.x - o.x) < 0.7:
				o.honked = true
				if o.type == "pumpkin": sfx.pumpkinRoll()
				else: sfx.horn()
		if o.type == "pumpkin" and not (o.wait > 0):                  # roll angle for the sprite frames + soft bumps while near the rider
			o.roll = o.get("roll", 0.0) + ((speed + carRelSpeed()) if o.dir > 0 else -C.V) * dt / PUMPKIN_R
			o.bumpT = o.get("bumpT", 0.0) - dt
			if o.bumpT <= 0 and o.z > -6 and o.z < 30:
				o.bumpT = 0.3 + randf() * 0.15
				sfx.pumpkinBump(1 - maxf(0.0, o.z) / 32.0)
		if o.type == "ambulance" and o.z < 60 and o.z > -8: siren = true
	carSirenT -= dt
	if siren and carSirenT <= 0: # two-tone siren
		carSirenT = 0.5
		beep(960 if (int(floor(time * 2)) % 2) else 720, 0.45, "triangle", 0.035)

# warning for a car coming from behind: a blinking "!" sign at the bottom of the screen in its lane
func drawCarWarnings():
	for o in obstacles:
		if not isCar(o) or not (o.dir > 0) or o.z > -1.5: continue
		if int(floor(time * 6)) % 2 and o.wait < CAR_WARN - 0.3: continue
		var s = ui()
		var x = w3sx(o.x, -1.6)
		var y = H - 70 * s
		var r = 30 * s
		ctx.save()
		ctx.beginPath(); ctx.moveTo(x, y - r); ctx.lineTo(x + r * 1.1, y + r * 0.8); ctx.lineTo(x - r * 1.1, y + r * 0.8); ctx.closePath()
		ctx.fillStyle = "#ffd23f"; ctx.fill(); ctx.lineJoin = "round"; ctx.lineWidth = 5 * s; ctx.strokeStyle = "#e0352b"; ctx.stroke()
		ctx.restore()
		text("!", x, y + r * 0.22, 40 * s, "#1b1233")

# ---------- drawing: a small car, oncoming (front towards the camera) or from behind (rear towards the camera) ----------
# Drawn directly (~0.1 ms): avoids mid-game on-demand bakeCanvas() allocations and bakeCache evictions as cars pass close.
# redesigned PNG views (top-down rear / front). Sprite geometry as fractions of the PNG: content width, and for the ambulance the two light-bar lenses.
var CAR_PNG = {
	"suv": { "rear": "vehSuvRear", "front": "vehSuvFront", "cw": 300.0 / 308.0 },
	"ambulance": { "rear": "vehAmbRear", "front": "vehAmbFront", "cw": 300.0 / 308.0,
		"lens": { "rear": [[83, 147, 50, 77], [161, 222, 50, 77]], "front": [[85, 147, 68, 94], [160, 220, 68, 94]] } }
}
const CAR_PNG_BODY_W = 1.12   # world width of the body incl. wheel arches, mapped to the sprite's content width (mirrors stick out a little)
const CAR_SHEAR_MAX = 0.45    # lane alignment of the lane sprites: max shear (px x per px y, ~24 deg) and share of the lane's screen slope
const CAR_SHEAR_K = 1.0
func drawCarSprite(o):
	var C = CARS[o.type]
	var amb = o.type == "ambulance"
	var back = o.dir > 0
	var G = CAR_PNG[o.type]
	var img = SPRITES.get(G.rear if back else G.front)
	if not spriteReady(img): return false
	var near = o.z - C.L / 2.0
	if near + K_CAM < NEAR + 0.2: return true
	var bounce = sin(o.ph * 17) * 0.012
	softShadow(o.x, o.z, C.w * 0.85, C.L * 0.35, 0.45)
	# size from the near face (where the sprite is anchored on the ground), not the centre: scaleX * persp(z) = px per world unit at z,
	# so the sprite grows exactly like the road / lane markings under it as the car approaches (centre z made it ~20 % too small close by)
	var u = scaleX * persp(near)
	var iw = float(img_w(img))
	var ih = float(img_h(img))
	var dw = CAR_PNG_BODY_W / G.cw * u
	var dh = dw * ih / iw
	var cxp = sx(o.x, near)
	var gy = projY(near, bounce)
	var left = -dw / 2.0
	var top = -dh
	# lane alignment: the sprite is sheared along the TRUE screen direction of its lane centre line between the car's near and far ground
	# points. That holds the perspective convergence of a straight street (left lane leans /, centre |, right lane \) and the bend of a curve.
	# shear = screen x shift per px of height (applied around the ground contact point, so the bumper stays put and the roof follows the lane).
	var shear = 0.0
	var far = o.z + C.L / 2.0
	if far + K_CAM > NEAR + 0.2:
		var dxs = sx(o.x, far) - cxp
		var dys = projY(near, 0) - projY(far, 0)
		if dys > 0.5: shear = maxf(-CAR_SHEAR_MAX, minf(CAR_SHEAR_MAX, dxs / dys * CAR_SHEAR_K))
	ctx.save()
	ctx.translate(cxp, gy)
	if shear: ctx.transform(1, 0, -shear, 1, 0, 0)   # y < 0 is up: x' = x - shear * y moves the top towards the lane's far end
	ctx.drawImage(img, left, top, dw, dh)
	if amb: # alternating blue / red flash on the light-bar lenses (left lens red, right lens blue in the PNG)
		var ph = int(floor(time * 7)) % 2
		var cols = ["#ff4339" if ph else "#3d7bff", "#3d7bff" if ph else "#ff4339"]
		var lens = G.lens["rear" if back else "front"]
		for k in range(lens.size()):
			var xa = lens[k][0]
			var xb = lens[k][1]
			var ya = lens[k][2]
			var yb = lens[k][3]
			var lx = left + (xa + xb) / 2.0 / iw * dw
			var ly = top + (ya + yb) / 2.0 / ih * dh
			var rw = (xb - xa) / iw * dw
			var rh = (yb - ya) / ih * dh
			ctx.fillStyle = cols[k]
			ctx.globalAlpha = 0.32; ctx.beginPath(); ctx.ellipse(lx, ly, rw * 1.15, rh * 1.5, 0, 0, PI * 2); ctx.fill()
			ctx.globalAlpha = 0.5; ctx.beginPath(); ctx.ellipse(lx, ly, rw * 0.55, rh * 0.6, 0, 0, PI * 2); ctx.fill()
			ctx.globalAlpha = 1
	ctx.restore()
	return true
func drawCar(o):
	if CAR_PNG.has(o.type) and drawCarSprite(o): return
	drawCarProc(o)
func drawCarProc(o):
	var C = CARS[o.type]
	var amb = o.type == "ambulance"
	var back = o.dir > 0
	var near = o.z - C.L / 2.0
	var far = o.z + C.L / 2.0
	if near + K_CAM < NEAR + 0.2: return
	var bounce = sin(o.ph * 17) * 0.012
	var x0 = o.x - C.w / 2.0
	var x1 = o.x + C.w / 2.0
	var yb0 = 0.2 + bounce
	var hB = C.hB + bounce
	var hR = C.H + bounce
	var ci = 0.07                                                  # cabin inset at the sides
	var cx0 = x0 + ci
	var cx1 = x1 - ci
	# cabin outline along the car: n0 -> n1 is the slope towards the camera (windscreen or rear window), f1 -> f0 the far one
	# PORT: the pumpkin has no ws / tail; JS reads undefined[0] there too (drawCarProc is never called for the pumpkin)
	var nS = C.tail if back else C.ws
	var fS = C.ws if back else C.tail
	var n0 = near + nS[0]
	var n1 = near + nS[1]
	var f1 = far - fS[1]
	var f0 = far - fS[0]
	var col = ({ "top": "#eef1f3", "side": "#cfd5d9", "front": "#f7f8f9", "glass": "#1b2833", "cab": "#dfe3e6", "pillar": "#c9cdd0" } if amb
			else { "top": "#2a3037", "side": "#121519", "front": "#1b1f24", "glass": "#0c1117", "cab": "#181c21", "pillar": "#15181b" })
	softShadow(o.x, o.z, C.w * 0.85, C.L * 0.35, 0.45)
	var sideX = x0 if o.x > camLat else x1 # the side facing the camera axis
	var cabX = cx0 if o.x > camLat else cx1
	var wheel = func(wz, wx): quad([P(wx, 0, wz - 0.27), P(wx, 0.44, wz - 0.27), P(wx, 0.44, wz + 0.27), P(wx, 0, wz + 0.27)], "#0d0e10")
	wheel.call(far - 0.5, sideX); wheel.call(near + 0.5, sideX)
	# body: side, top (bonnet + deck), cabin side, roof, slope towards the camera
	quad([P(sideX, yb0, near), P(sideX, hB, near), P(sideX, hB, far), P(sideX, yb0, far)], col.side)
	if amb: quad([P(sideX, 0.44, near), P(sideX, 0.56, near), P(sideX, 0.56, far), P(sideX, 0.44, far)], "#c8322c") # red side stripe
	quad([P(x0, hB, near), P(x1, hB, near), P(x1, hB, far), P(x0, hB, far)], col.top)
	quad([P(cabX, hB, n0), P(cabX, hR, n1), P(cabX, hR, f1), P(cabX, hB, f0)], col.cab)
	quad([P(cabX, hB + 0.08, n0 + 0.1), P(cabX, hR - 0.06, n1 + 0.02), P(cabX, hR - 0.06, f1 - 0.02), P(cabX, hB + 0.08, f0 - 0.1)], col.glass) # side windows
	quad([P(cx0, hR, n1), P(cx1, hR, n1), P(cx1, hR, f1), P(cx0, hR, f1)], col.top)
	if amb:
		for xr in [cx0 + 0.1, cx1 - 0.13]: quad([P(xr, hR + 0.01, n1 + 0.12), P(xr + 0.03, hR + 0.01, n1 + 0.12), P(xr + 0.03, hR + 0.01, f1 - 0.1), P(xr, hR + 0.01, f1 - 0.1)], "#8c949a") # roof rails
	quad([P(cx0, hB, n0), P(cx1, hB, n0), P(cx1, hR, n1), P(cx0, hR, n1)], col.pillar)
	var gl = func(gu, v): return P(cx0 + 0.05 + (cx1 - cx0 - 0.1) * gu, hB + 0.04 + (hR - hB - 0.08) * v, n0 + (n1 - n0) * (0.04 + 0.92 * v))
	if back: quad([gl.call(0, 0.35), gl.call(1, 0.35), gl.call(1, 1), gl.call(0, 1)], col.glass)                        # rear window (upper part of the tailgate)
	else: quad([gl.call(0, 0), gl.call(1, 0), gl.call(1, 1), gl.call(0, 1)], col.glass)                                    # windscreen
	quad([gl.call(0.12, 0.35 if back else 0.0), gl.call(0.34, 0.35 if back else 0.0), gl.call(0.56, 1), gl.call(0.34, 1)], "rgba(255,255,255,0.16)") # glare
	# wheels at the near end and the near face
	for wx in [x0 + 0.02, x1 - 0.2]: quad([P(wx, 0, near + 0.25), P(wx, 0.38, near + 0.25), P(wx + 0.18, 0.38, near + 0.25), P(wx + 0.18, 0, near + 0.25)], "#0a0b0c")
	quad([P(x0, yb0, near), P(x1, yb0, near), P(x1, hB, near), P(x0, hB, near)], col.front)
	quad([P(x0, yb0, near - 0.01), P(x1, yb0, near - 0.01), P(x1, yb0 + 0.14, near - 0.01), P(x0, yb0 + 0.14, near - 0.01)], "#2a2d31" if amb else "#08090a") # bumper
	var u = scaleX * persp(near)
	var zN = near - 0.012
	if back:
		# tail: plain plate recess (no text), tail lamps, SUV spare wheel
		quad([P(o.x - 0.18, yb0 + 0.17, zN), P(o.x + 0.18, yb0 + 0.17, zN), P(o.x + 0.18, yb0 + 0.29, zN), P(o.x - 0.18, yb0 + 0.29, zN)], "#d9dcde")
		if amb: quad([P(x0, 0.44, zN), P(x1, 0.44, zN), P(x1, 0.5, zN), P(x0, 0.5, zN)], "#c8322c")
		for s in [-1, 1]:
			var lx = x0 + 0.03 if s < 0 else x1 - 0.17
			quad([P(lx, hB - 0.26, zN), P(lx + 0.14, hB - 0.26, zN), P(lx + 0.14, hB - 0.05, zN), P(lx, hB - 0.05, zN)], "#c0231b")
			ctx.fillStyle = "rgba(255,60,40,0.28)"; ctx.beginPath(); ctx.arc(sx(lx + 0.07, zN), projY(zN, hB - 0.15), 0.13 * u, 0, PI * 2); ctx.fill()
		if not amb:
			var p = [sx(o.x, zN - 0.08), projY(zN - 0.08, (yb0 + hB) / 2.0 + 0.05)]
			ctx.fillStyle = "#0c0d0f"; ctx.beginPath(); ctx.arc(p[0], p[1], 0.2 * u, 0, PI * 2); ctx.fill()
			ctx.strokeStyle = "#3a3f45"; ctx.lineWidth = maxf(1.0, 0.03 * u); ctx.stroke()
	else:
		var gx0 = o.x - C.w * 0.22
		var gx1 = o.x + C.w * 0.22
		quad([P(gx0, yb0 + 0.2, zN), P(gx1, yb0 + 0.2, zN), P(gx1, hB - 0.12, zN), P(gx0, hB - 0.12, zN)], "#1b1d20" if amb else "#0b0c0e") # grille
		if not amb:
			for k in range(1, 4):
				var y = yb0 + 0.2 + (hB - 0.32 - yb0) * k / 4.0
				quad([P(gx0, y, zN - 0.002), P(gx1, y, zN - 0.002), P(gx1, y + 0.02, zN - 0.002), P(gx0, y + 0.02, zN - 0.002)], "rgba(200,208,215,0.6)")
		if amb: quad([P(x0, 0.44, zN + 0.001), P(x1, 0.44, zN + 0.001), P(x1, 0.5, zN + 0.001), P(x0, 0.5, zN + 0.001)], "#c8322c")
		for s in [-1, 1]: # head lamps with a soft daytime glow
			var lx = o.x + s * (C.w / 2.0 - 0.15)
			var ly = hB - 0.15
			var px = sx(lx, zN)
			var py = projY(zN, ly)
			ctx.fillStyle = "rgba(255,244,200,0.35)"; ctx.beginPath(); ctx.arc(px, py, 0.17 * u, 0, PI * 2); ctx.fill()
			ctx.fillStyle = "#fffbe8"
			if amb:
				ctx.beginPath(); ctx.ellipse(px, py, 0.11 * u, 0.055 * u, 0, 0, PI * 2); ctx.fill()
			else:
				ctx.beginPath(); ctx.arc(px, py, 0.075 * u, 0, PI * 2); ctx.fill(); ctx.strokeStyle = "#aeb4b9"; ctx.lineWidth = maxf(1.0, 0.02 * u); ctx.stroke()
	# door mirrors at the windscreen foot
	var zm = f0 if back else n0
	for s in [-1, 1]:
		var mx = x0 - 0.1 if s < 0 else x1 + 0.1
		ctx.fillStyle = "#e7eaec" if amb else "#111316"
		var p = [sx(mx, zm), projY(zm, hB + 0.12)]
		ctx.fillRect(p[0] - 0.06 * u, p[1] - 0.05 * u, 0.12 * u, 0.09 * u)
	if amb: # roof light bar flashing blue / red, at the front of the roof
		var zl = f1 - 0.36 if back else n1 + 0.12
		var zl1 = zl + 0.22
		var y1 = hR + 0.11
		var ph = int(floor(time * 7)) % 2
		var cols = ["#ff4339" if ph else "#3d7bff", "#3d7bff" if ph else "#ff4339"]
		quad([P(o.x - 0.32, hR, zl), P(o.x + 0.32, hR, zl), P(o.x + 0.32, y1, zl), P(o.x - 0.32, y1, zl)], "#1f2328")
		quad([P(o.x - 0.32, y1, zl), P(o.x + 0.32, y1, zl), P(o.x + 0.32, y1, zl1), P(o.x - 0.32, y1, zl1)], "#2b3137")
		var bars = [[-0.3, -0.03], [0.03, 0.3]]
		for k in range(2):
			var a = bars[k][0]
			var b = bars[k][1]
			quad([P(o.x + a, hR + 0.02, zl - 0.01), P(o.x + b, hR + 0.02, zl - 0.01), P(o.x + b, y1 - 0.01, zl - 0.01), P(o.x + a, y1 - 0.01, zl - 0.01)], cols[k])
			ctx.fillStyle = cols[k]; ctx.globalAlpha = 0.25; ctx.beginPath(); ctx.arc(sx(o.x + (a + b) / 2.0, zl), projY(zl, hR + 0.06), 0.3 * u, 0, PI * 2); ctx.fill(); ctx.globalAlpha = 1


# ===================== entities.js =====================

# Draw a 3D box: front face, top face, side face (facing center)
func drawBox(cx, z, w, d, h, y0, cols):
	var zf = z - d / 2.0
	var zb = z + d / 2.0
	var x0 = cx - w / 2.0
	var x1 = cx + w / 2.0
	var y1 = y0 + h
	# side face (the one toward the camera center)
	if cx > 0.05:
		quad([P(x0, y0, zf), P(x0, y1, zf), P(x0, y1, zb), P(x0, y0, zb)], cols.side)
	elif cx < -0.05:
		quad([P(x1, y0, zf), P(x1, y1, zf), P(x1, y1, zb), P(x1, y0, zb)], cols.side)
	# top
	quad([P(x0, y1, zf), P(x1, y1, zf), P(x1, y1, zb), P(x0, y1, zb)], cols.top)
	# front
	quad([P(x0, y0, zf), P(x1, y0, zf), P(x1, y1, zf), P(x0, y1, zf)], cols.front)

func drawObstacle(o):
	var _t = TYPES.get(o.type)
	if o.type == 'drunk':
		drawDrunk(o)
	elif o.type == 'pothole':
		drawPothole(o)
	elif o.type == 'oil':
		drawOil(o)
	elif o.type == 'woman':
		drawWomanSprite(o)
	elif o.type == 'womanDog':
		drawWomanDog(o)
	elif o.type == 'bottle' and o.get("broc"):
		drawBroccoli(o)                       # farmers' market (market.js)
	elif o.type == 'bottle':
		var v = int(o.get("variant") if o.get("variant") else 0) % 4
		softShadow(o.x, o.z + 0.05, 0.42, 0.16, 0.5)
		drawSpriteAt(SPRITES[BOTTLE_SPRITES[v]], o.x, o.z, BOTTLE_ASPECT_H[v])
	elif o.type == 'pumpkin':
		drawPumpkin(o)                        # farmers' market (market.js)
	elif o.type == 'ambulance' or o.type == 'suv':
		drawCar(o)
	elif o.get("veh"):                      # crossing vehicle at an intersection (intersection.js)
		xsDrawVehicle(o)
	elif o.type == 'bin':
		softShadow(o.x, o.z + 0.1, 0.62, 0.22, 0.5)
		drawSpriteAt(SPRITES.bin, o.x, o.z, 1.35)

# ---------- ground patches: pothole and oil stain ----------
# an irregular blob on the road, seeded per obstacle so it keeps its shape
func blobPts(o, rx, rz, y, irr):
	var pts = []
	var s = o.get("seed") if o.get("seed") else 0
	for i in 18:
		var a = i / 18.0 * PI * 2
		var k = 1 + irr * (0.6 * sin(3 * a + s) + 0.4 * sin(5 * a + s * 1.7))
		pts.append(P(o.x + cos(a) * rx * k, y, o.z + sin(a) * rz * k))
	return pts

func fillWorld(pts, fill):
	ctx.beginPath()
	if pathWorld(ctx, pts):
		ctx.fillStyle = fill; ctx.fill(); return true
	return false

func drawPothole(o):
	if o.z - 0.5 + K_CAM < NEAR:
		return
	var sd = o.get("seed") if o.get("seed") else 0
	# 1. Bright crumbled asphalt lip (high contrast against dark road even at 25-35 m)
	fillWorld(blobPts(o, 0.54, 0.45, 0.004, 0.13), '#d4ccbc')
	# 2. Stepped broken concrete/asphalt inner rim
	fillWorld(blobPts(o, 0.47, 0.39, 0.005, 0.14), '#8a7f70')
	# 3. Deep shadowed cut wall (vertical drop into the hole)
	fillWorld(blobPts(o, 0.42, 0.34, 0.006, 0.14), '#2b221a')
	# 4. Warm ochre-terracotta exposed roadbed / gravel bottom (shifted slightly back so the near lip casts a deep 3D shadow)
	fillWorld(blobPts({"x": o.x, "z": o.z + 0.045, "seed": sd + 1.3}, 0.35, 0.25, 0.007, 0.15), '#b8763c')
	fillWorld(blobPts({"x": o.x + 0.02, "z": o.z + 0.075, "seed": sd + 2.7}, 0.25, 0.16, 0.008, 0.18), '#dca362')
	# 5. Cracks radiating out of the broken rim + scattered light asphalt/gravel chunks
	var lw = maxf(1, 0.018 * scaleX * persp(o.z))
	ctx.strokeStyle = 'rgba(25,22,20,0.72)'; ctx.lineWidth = lw
	ctx.beginPath()
	for k in 5:
		var ang = sd + k * 1.26
		var x1 = o.x + cos(ang) * 0.48
		var z1 = o.z + sin(ang) * 0.39
		var x2 = o.x + cos(ang + 0.18) * 0.74
		var z2 = o.z + sin(ang + 0.18) * 0.56
		if minf(z1, z2) + K_CAM < NEAR:
			continue
		ctx.moveTo(sx(x1, z1), projY(z1, 0.005))
		ctx.lineTo(sx(x2, z2), projY(z2, 0.005))
	ctx.stroke()
	# small pebbles inside the pit and light broken chips around the edge
	var ps = maxf(1.5, 0.042 * scaleX * persp(o.z))
	ctx.fillStyle = '#ebe4d4'
	for k in 5:
		var ang = sd * 1.3 + k * 1.28 + 0.4
		var px = o.x + cos(ang) * 0.58
		var pz = o.z + sin(ang) * 0.48
		if pz + K_CAM < NEAR:
			continue
		ctx.fillRect(sx(px, pz) - ps * 0.6, projY(pz, 0.006) - ps * 0.4, ps * 1.2, ps * 0.8)
	ctx.fillStyle = '#6b4222'
	for k in 4:
		var ang = sd + k * 1.55 + 0.2
		var px = o.x + cos(ang) * 0.18
		var pz = o.z + 0.05 + sin(ang) * 0.11
		if pz + K_CAM < NEAR:
			continue
		ctx.fillRect(sx(px, pz) - ps * 0.5, projY(pz, 0.008) - ps * 0.35, ps, ps * 0.7)

func drawOil(o):
	if o.get("banana"):
		drawBanana(o); return   # farmers' market: a banana peel instead (market.js)
	if o.z - 0.7 + K_CAM < NEAR:
		return
	var pts = blobPts(o, 0.52, 0.68, 0.004, 0.16)
	fillWorld(pts, 'rgba(12,12,16,0.82)')
	ctx.save(); ctx.beginPath()
	if pathWorld(ctx, pts):
		ctx.clip()
		# rainbow sheen + a sky highlight
		var xl = sx(o.x - 0.6, o.z)
		var xr = sx(o.x + 0.6, o.z)
		var yt = projY(o.z + 0.7, 0)
		var yb = projY(o.z - 0.7, 0)
		var g = ctx.createLinearGradient(xl, yt, xr, yb)
		g.addColorStop(0, 'rgba(80,60,200,0.0)'); g.addColorStop(0.35, 'rgba(70,170,255,0.11)'); g.addColorStop(0.5, 'rgba(90,230,140,0.09)')
		g.addColorStop(0.62, 'rgba(255,220,80,0.08)'); g.addColorStop(0.75, 'rgba(255,80,170,0.1)'); g.addColorStop(1, 'rgba(80,60,200,0.0)')
		ctx.fillStyle = g; ctx.fillRect(xl, yt, xr - xl, yb - yt)
		fillWorld(blobPts({"x": o.x - 0.12, "z": o.z + 0.15, "seed": (o.get("seed") if o.get("seed") else 0) + 5}, 0.16, 0.24, 0.005, 0.2), 'rgba(220,235,255,0.18)')
	ctx.restore()

# ---------- a drunk lying across the lane, sleeping it off with a big brown PET bottle of beer (generic, no label text) ----------
# Drawn in 2D at the obstacle's depth (1 unit = 1 world unit): limbs are thick round strokes with a dark outline, the body
# and the head have soft gradients; the belly rises and falls as he snores, Zzz float up.
# Baked sprites (bake.js): the figure is drawn by drunkFigure() into offscreen canvases once and then drawn with drawImage. The body is baked in 16
# animation frames (breathing, bottle sway and snoring mouth share one 5.7 s cycle), the "Zzz" in 12 frames (2 s cycle), mirrored or not, at
# scale buckets of 32 .. 256 device px per world unit (the last bucket is stretched a little when he passes under the camera). Each part
# has its own tight box (the body lies low, the Zzz is a small column above his head), so all frames fit in ~14 MB and are pre-baked in the menu
# (bakeWarm in bake.js) instead of mid-game. drawDrunkLive() is the original per-frame drawing (kept for comparison / fallback).
var drunkSpritesOn = true
var DRUNK_BOXES = {                                                # measured extents of each part (+ a margin), world units around the origin
	1: {"x0": -0.9, "y0": -0.56, "w": 1.8, "h": 0.64},                       # body: x -0.83 .. 0.82, y -0.50 .. 0.03
	2: {"x0": 0.42, "y0": -0.9, "w": 0.38, "h": 0.66},                       # Zzz: x 0.47 .. 0.75, y -0.85 .. -0.29 (mirrored when flipped)
}
var DRUNK_FRAMES = {1: 16, 2: 12}
var DRUNK_B = [32, 64, 128, 256]
func drunkBox(parts, flip):
	var b = DRUNK_BOXES[int(parts)]
	return {"x0": -b.x0 - b.w, "y0": b.y0, "w": b.w, "h": b.h} if (flip and parts == 2) else b

func drunkBake(parts, flip, B, kb):
	var key = 'drunk' + str(int(parts)) + ('f' if flip else 'n') + '|' + str(int(B)) + '|' + str(int(kb))
	var spr = bakeGet(key)
	if not spr:
		var tf = (float(kb) / 16.0 * 2 * PI / 1.1) if parts == 1 else float(kb) / 6.0     # the animation time of this frame
		var bx = drunkBox(parts, flip)
		spr = bakeCanvas(key, bx.w, bx.h, B, bx.x0, bx.y0, func(): drunkFigure(tf, flip, parts))
	return spr

func drunkFrame(t, flip, parts, B):
	var kb
	if parts == 1:
		kb = int(js_round(fmod(fmod(t * 1.1, 2 * PI) + 2 * PI, 2 * PI) / (2 * PI) * 16)) % 16
	else:
		kb = int(js_round(fmod(fmod(t * 0.5, 1.0) + 1, 1.0) * 12)) % 12
	return drunkBake(parts, flip, B, kb)

func drawDrunk(o):
	if not drunkSpritesOn:
		drawDrunkLive(o); return
	if o.z - 0.3 + K_CAM < NEAR:
		return
	var u = scaleX * persp(o.z)
	var cx = sx(o.x, o.z)
	var gy = projY(o.z, 0)
	var t = time + (o.get("seed") if o.get("seed") else 0)
	var flip = bool(o.get("flip"))
	var B = 32
	while B < u * DPR and B < 256:
		B *= 2
	var body = drunkFrame(t, flip, 1, B)
	var zzz = drunkFrame(t, flip, 2, B)
	if not body or not zzz:
		drawDrunkLive(o); return
	softShadow(o.x, o.z, 0.75, 0.24, 0.5)
	for s in [body, zzz]:
		ctx.drawImage(s.cv, cx + s.ox * u, gy + s.oy * u, s.w * u, s.h * u)

func drawDrunkLive(o):
	if o.z - 0.3 + K_CAM < NEAR:
		return
	var u = scaleX * persp(o.z)
	var cx = sx(o.x, o.z)
	var gy = projY(o.z, 0)
	softShadow(o.x, o.z, 0.75, 0.24, 0.5)
	ctx.save()
	ctx.translate(cx, gy); ctx.scale(u, u)
	drunkFigure(time + (o.get("seed") if o.get("seed") else 0), bool(o.get("flip")), 3)
	ctx.restore()

# the figure in world units around its origin (the point on the ground under the middle); parts: 1 = body, 2 = Zzz
func drunkFigure(t, flip, parts):
	var br = sin(t * 2.2) * 0.012     # breathing
	if flip:
		ctx.scale(-1, 1)
	ctx.lineJoin = 'round'; ctx.lineCap = 'round'
	if int(parts) & 1:
		var OUT = '#2a1f2e'
		var dlimb = func(pts, w, fill):
			ctx.beginPath(); ctx.moveTo(pts[0][0], pts[0][1])
			for i in range(1, pts.size()):
				ctx.lineTo(pts[i][0], pts[i][1])
			ctx.strokeStyle = OUT; ctx.lineWidth = w + 0.035; ctx.stroke(); ctx.strokeStyle = fill; ctx.lineWidth = w; ctx.stroke()
		var ell = func(x, y, rx, ry, rot, fill, line):
			ctx.beginPath(); ctx.ellipse(x, y, rx, ry, rot, 0, PI * 2); ctx.fillStyle = fill; ctx.fill()
			if line != false:
				ctx.lineWidth = 0.022; ctx.strokeStyle = OUT; ctx.stroke()
		var vg = func(y0, y1, c0, c1):
			var g = ctx.createLinearGradient(0, y0, 0, y1); g.addColorStop(0, c0); g.addColorStop(1, c1); return g
		# PORT: ell's optional 7th argument (line) is passed explicitly as true where the JS omits it
		# spilled beer
		ell.call(0.2, -0.005, 0.3, 0.045, 0, 'rgba(214,150,40,0.45)', false)
		ell.call(0.16, -0.01, 0.12, 0.018, 0, 'rgba(255,230,150,0.35)', false)
		# far leg: knee up (jeans, a bit darker)
		dlimb.call([[-0.06, -0.13], [-0.27, -0.36], [-0.5, -0.12]], 0.13, '#34507a')
		ell.call(-0.56, -0.1, 0.09, 0.05, -0.2, '#e6e6e6', true); ell.call(-0.56, -0.07, 0.09, 0.02, -0.2, '#6b6b6b', true)   # sneaker
		# near leg straight
		dlimb.call([[-0.04, -0.09], [-0.3, -0.08], [-0.58, -0.07]], 0.14, '#46699c')
		ctx.strokeStyle = 'rgba(255,255,255,0.18)'; ctx.lineWidth = 0.025; ctx.beginPath(); ctx.moveTo(-0.08, -0.12); ctx.lineTo(-0.5, -0.11); ctx.stroke()
		ell.call(-0.66, -0.07, 0.1, 0.055, 0.1, '#ececec', true); ctx.fillStyle = '#666'; ctx.fillRect(-0.76, -0.035, 0.2, 0.02)
		# body: open tracksuit jacket over a stained vest, belly up
		ctx.beginPath(); ctx.moveTo(-0.1, -0.02); ctx.quadraticCurveTo(-0.14, -0.2, 0.02, -0.25 - br); ctx.quadraticCurveTo(0.2, -0.3 - br, 0.34, -0.22)
		ctx.quadraticCurveTo(0.38, -0.08, 0.3, -0.02); ctx.closePath()
		ctx.fillStyle = vg.call(-0.3, 0, '#3f7fc0', '#244f82'); ctx.fill(); ctx.lineWidth = 0.022; ctx.strokeStyle = OUT; ctx.stroke()
		ctx.beginPath(); ctx.ellipse(0.1, -0.2 - br, 0.15, 0.1 + br, 0, PI, 0); ctx.fillStyle = vg.call(-0.32, -0.12, '#f5f1e6', '#d8d2c2'); ctx.fill() # vest
		ctx.lineWidth = 0.018; ctx.strokeStyle = OUT; ctx.stroke()
		ell.call(0.14, -0.24 - br, 0.04, 0.022, 0.4, 'rgba(170,120,50,0.45)', false)                                          # beer stain
		ctx.strokeStyle = '#ffffff'; ctx.lineWidth = 0.014                                                               # white piping
		ctx.beginPath(); ctx.moveTo(-0.08, -0.06); ctx.quadraticCurveTo(0.1, -0.05, 0.32, -0.05); ctx.stroke()
		# belt
		ctx.fillStyle = '#3b2a1e'; ctx.fillRect(-0.12, -0.15, 0.05, 0.13)
		# far arm flung up beside the head
		dlimb.call([[0.3, -0.2], [0.36, -0.38], [0.5, -0.44]], 0.085, '#3577b8')
		ell.call(0.54, -0.45, 0.045, 0.04, 0, '#e3b08a', true)
		# the bottle lying on his belly, tilted, beer sloshing inside
		ctx.save(); ctx.translate(0.06, -0.33 - br); ctx.rotate(-0.25 + sin(t * 1.1) * 0.04)
		ctx.beginPath(); ctx.moveTo(-0.17, -0.055); ctx.lineTo(0.1, -0.055); ctx.quadraticCurveTo(0.15, -0.05, 0.17, -0.022); ctx.lineTo(0.22, -0.022)
		ctx.lineTo(0.22, 0.022); ctx.lineTo(0.17, 0.022); ctx.quadraticCurveTo(0.15, 0.05, 0.1, 0.055); ctx.lineTo(-0.17, 0.055); ctx.closePath()
		ctx.fillStyle = vg.call(-0.055, 0.055, '#a05a1c', '#5e2f0a'); ctx.fill(); ctx.lineWidth = 0.018; ctx.strokeStyle = '#2a1405'; ctx.stroke()
		ctx.fillStyle = 'rgba(255,190,80,0.35)'; ctx.fillRect(-0.16, 0.0, 0.24, 0.05)                    # beer level
		ctx.fillStyle = '#e8c66a'; ctx.fillRect(-0.1, -0.055, 0.1, 0.11)                                   # plain label
		ctx.fillStyle = '#b8352a'; ctx.fillRect(-0.1, -0.012, 0.1, 0.024)
		ctx.fillStyle = 'rgba(255,255,255,0.4)'; ctx.fillRect(-0.15, -0.042, 0.24, 0.012)                  # highlight
		ctx.fillStyle = '#d23b2a'; ctx.fillRect(0.22, -0.028, 0.035, 0.056)                                # cap
		ctx.restore()
		# near arm hugging the bottle
		dlimb.call([[0.28, -0.12], [0.18, -0.2 - br], [0.02, -0.3 - br]], 0.09, '#3f86c8')
		ell.call(0.0, -0.31 - br, 0.045, 0.04, 0, '#e3b08a', true)
		# head: round, balding, stubble, red nose, open snoring mouth
		ctx.beginPath(); ctx.arc(0.45, -0.15, 0.115, 0, PI * 2)
		var hg = ctx.createRadialGradient(0.42, -0.19, 0.02, 0.45, -0.15, 0.12); hg.addColorStop(0, '#f2c6a2'); hg.addColorStop(1, '#d79a72')
		ctx.fillStyle = hg; ctx.fill(); ctx.lineWidth = 0.022; ctx.strokeStyle = OUT; ctx.stroke()
		ctx.save(); ctx.beginPath(); ctx.arc(0.45, -0.15, 0.115, 0, PI * 2); ctx.clip()
		ctx.fillStyle = 'rgba(80,66,60,0.45)'; ctx.beginPath(); ctx.ellipse(0.47, -0.07, 0.11, 0.06, 0, 0, PI * 2); ctx.fill()   # stubble
		ctx.fillStyle = '#5b4a40'; ctx.beginPath(); ctx.ellipse(0.36, -0.2, 0.05, 0.08, 0.3, 0, PI * 2); ctx.fill()             # hair at the back
		ctx.restore()
		ell.call(0.41, -0.15, 0.03, 0.035, 0, '#d48f68', true)                                                                                   # ear
		ell.call(0.56, -0.16, 0.035, 0.03, 0, '#e0584a', true)                                                                                   # red nose
		ctx.fillStyle = '#5a1f1f'; ctx.beginPath(); ctx.ellipse(0.53, -0.09, 0.025, 0.012 + 0.008 * (0.5 + 0.5 * sin(t * 2.2)), 0, 0, PI * 2); ctx.fill()
		ctx.strokeStyle = OUT; ctx.lineWidth = 0.014
		ctx.beginPath(); ctx.arc(0.5, -0.2, 0.022, 0.2, PI - 0.2); ctx.stroke()                                                  # closed eye
		ctx.beginPath(); ctx.moveTo(0.47, -0.245); ctx.lineTo(0.53, -0.235); ctx.stroke()                                              # brow
		# flat cap fallen next to him
		ell.call(0.7, -0.035, 0.1, 0.035, 0.1, '#5a5f52', true); ell.call(0.77, -0.025, 0.05, 0.018, 0.1, '#43473d', true)
	# Zzz
	if int(parts) & 2:
		if flip:
			ctx.scale(-1, 1)
		var zx = -0.5 if flip else 0.5
		ctx.textAlign = 'center'; ctx.textBaseline = 'middle'; ctx.lineWidth = 0.025; ctx.strokeStyle = 'rgba(27,18,51,0.7)'; ctx.fillStyle = '#ffffff'
		for k in 3:
			var p = fmod(t * 0.5 + k / 3.0, 1.0)
			ctx.globalAlpha = sin(p * PI)
			ctx.font = '800 ' + to_fixed(0.1 + 0.08 * p, 3) + 'px ' + FONT
			var X = zx + (-1 if flip else 1) * p * 0.2
			var Y = -0.32 - p * 0.45
			ctx.strokeText('Z', X, Y); ctx.fillText('Z', X, Y)
		ctx.globalAlpha = 1

# ---------- woman walking a small dog on a lead ----------
var DOG_COLS = [['#8a5a2b', '#6b431e'], ['#2b2523', '#151211'], ['#d9c4a0', '#b39a72']]
func drawWomanDog(o):
	var ox = o.x
	o.x = ox - 0.22; drawWomanSprite(o); o.x = ox
	if o.z + K_CAM < NEAR + 0.3:
		return
	var u = scaleX * persp(o.z)
	var dx = sx(ox + 0.32, o.z)
	var gy = projY(o.z, 0)
	var dc = DOG_COLS[int(o.get("dog") if o.get("dog") else 0)]
	var c1 = dc[0]
	var c2 = dc[1]
	var t = time + (o.get("phWave") if o.get("phWave") else 0)
	softShadow(ox + 0.32, o.z, 0.26, 0.1, 0.4)
	# lead from her hand to the collar
	var hx = sx(ox - 0.05, o.z)
	var hy = projY(o.z, 0.85)
	var kx = dx - 0.1 * u
	var ky = gy - 0.33 * u
	ctx.strokeStyle = '#c0392b'; ctx.lineWidth = maxf(1, 0.018 * u)
	ctx.beginPath(); ctx.moveTo(hx, hy); ctx.quadraticCurveTo((hx + kx) / 2.0, maxf(hy, ky) + 0.12 * u, kx, ky); ctx.stroke()
	ctx.save(); ctx.translate(dx, gy); ctx.scale(u, u)
	ctx.lineJoin = 'round'; ctx.lineCap = 'round'
	var stp = sin(t * 9) * 0.03
	ctx.fillStyle = c2                                            # legs
	for lp in [[-0.14, 1], [-0.08, -1], [0.08, -1], [0.14, 1]]:
		var lx = lp[0]
		var ph = lp[1]
		ctx.fillRect(lx - 0.02 + ph * stp, -0.17, 0.04, 0.17)
	ctx.strokeStyle = c1; ctx.lineWidth = 0.035                   # wagging tail
	ctx.beginPath(); ctx.moveTo(0.17, -0.24); ctx.quadraticCurveTo(0.26, -0.3, 0.25 + sin(t * 14) * 0.06, -0.4); ctx.stroke()
	ctx.fillStyle = c1; ctx.beginPath(); ctx.ellipse(0, -0.23, 0.2, 0.09, 0, 0, PI * 2); ctx.fill()   # body
	ctx.beginPath(); ctx.arc(-0.2, -0.33, 0.085, 0, PI * 2); ctx.fill()                                # head
	ctx.beginPath(); ctx.ellipse(-0.28, -0.31, 0.06, 0.04, 0.2, 0, PI * 2); ctx.fill()                  # snout
	ctx.fillStyle = c2; ctx.beginPath(); ctx.ellipse(-0.16, -0.36, 0.035, 0.07, 0.4, 0, PI * 2); ctx.fill() # ear
	ctx.fillStyle = '#111'; ctx.beginPath(); ctx.arc(-0.33, -0.32, 0.018, 0, PI * 2); ctx.fill()          # nose
	ctx.beginPath(); ctx.arc(-0.22, -0.35, 0.013, 0, PI * 2); ctx.fill()                                 # eye
	ctx.fillStyle = '#c0392b'; ctx.fillRect(-0.14, -0.33, 0.03, 0.1)                                          # collar
	ctx.restore()
	# now and then a bark
	if o.z < 30 and fmod(t, 2.2) < 0.55:
		text('Haf!', dx - 0.35 * u, gy - 0.62 * u, js_round(maxf(9, 0.2 * u)), '#fff') # whole px: every new font size re-rasterizes the glyphs

func heartPath(cx, cy, size):
	# size = half width
	var s = size
	ctx.beginPath()
	ctx.moveTo(cx, cy + s * 0.95)
	ctx.bezierCurveTo(cx - s * 1.25, cy + s * 0.15, cx - s * 0.95, cy - s * 0.85, cx - s * 0.45, cy - s * 0.85)
	ctx.bezierCurveTo(cx - s * 0.15, cy - s * 0.85, cx, cy - s * 0.6, cx, cy - s * 0.4)
	ctx.bezierCurveTo(cx, cy - s * 0.6, cx + s * 0.15, cy - s * 0.85, cx + s * 0.45, cy - s * 0.85)
	ctx.bezierCurveTo(cx + s * 0.95, cy - s * 0.85, cx + s * 1.25, cy + s * 0.15, cx, cy + s * 0.95)
	ctx.closePath()

# gold coin with a star (pick-up and HUD icon)
var _starPts = null
func coinDraw(x, y, r):
	ctx.fillStyle = '#e59a00'
	ctx.beginPath(); ctx.arc(x, y + r * 0.08, r, 0, PI * 2); ctx.fill()
	ctx.fillStyle = '#ffc61a'
	ctx.beginPath(); ctx.arc(x, y, r, 0, PI * 2); ctx.fill()
	ctx.fillStyle = '#ffe066'
	ctx.beginPath(); ctx.arc(x, y, r * 0.76, 0, PI * 2); ctx.fill()
	if _starPts == null:
		_starPts = PackedVector2Array()
		for i in 10:
			var a = -PI / 2.0 + i * PI / 5.0
			var rad = 1.0 if i % 2 == 0 else 0.45
			_starPts.append(Vector2(cos(a) * rad, sin(a) * rad))
	var sp = PackedVector2Array()
	sp.resize(10)
	var sr = r * 0.52
	for i in 10:
		sp[i] = Vector2(x + _starPts[i].x * sr, y + _starPts[i].y * sr)
	ctx.fillPoly(sp, '#fff6c9')

func igGradient(x0, y0, x1, y1):
	var g = ctx.createLinearGradient(x0, y0, x1, y1)
	g.addColorStop(0, '#feda75'); g.addColorStop(0.25, '#fa7e1e'); g.addColorStop(0.5, '#d62976')
	g.addColorStop(0.75, '#962fbf'); g.addColorStop(1, '#4f5bd5')
	return g

# pre-baked glows of likes / energies (bake.js warms them in the menu): one drawImage instead of a radial gradient per pick-up per frame
var likeGlowCv = null
var energyGlowCv = null
func glowSprite(r0, stops):
	var S = 128
	var cv = make_canvas(S, S)
	var c = cv.getContext('2d')
	var g = c.createRadialGradient(S / 2.0, S / 2.0, S / 2.0 * r0, S / 2.0, S / 2.0, S / 2.0)
	for st in stops:
		g.addColorStop(st[0], st[1])
	c.fillStyle = g; c.beginPath(); c.arc(S / 2.0, S / 2.0, S / 2.0, 0, PI * 2); c.fill()
	return cv

func likeGlowSprite():
	if not likeGlowCv:
		likeGlowCv = glowSprite(0.6 / 1.9, [[0, 'rgba(255,214,70,0.4)'], [1, 'rgba(255,214,70,0)']])
	return likeGlowCv

func energyGlowSprite():
	if not energyGlowCv:
		energyGlowCv = glowSprite(0.3 / 1.8, [[0, 'rgba(120,255,90,0.55)'], [0.5, 'rgba(120,255,90,0.22)'], [1, 'rgba(120,255,90,0)']])
	return energyGlowCv

# Like: white heart on a pink/purple gradient rounded badge (Instagram-like look, not the logo)
func drawLike(c):
	var p = persp(c.z)
	var ly = c.fy if c.get("fly") else 0.8 + sin(c.t) * 0.06
	var x = sx(c.x, c.z)
	var y = projY(c.z, ly)
	var r = 0.32 * scaleX * p
	if not c.get("fly"):
		softShadow(c.x, c.z, 0.3, 0.12, 0.35)
	else:
		softShadow(c.x, c.z, 0.24, 0.09, 0.18)
	ctx.save()
	# Virál magnet flight trail: sleek tapered pink-gold comet tail (narrows & fades smoothly to tip; zero per-frame gradients)
	var trN = c.get("trN", 0)
	if c.get("fly") and c.get("tr") != null and trN != null and trN > 0:
		var n = int(trN)
		var tr = c.tr
		ctx.lineCap = 'round'
		var px = x
		var py = y
		for i in n:
			var tz = tr[i * 3 + 2]
			var tx = sx(tr[i * 3], tz)
			var ty = projY(tz, tr[i * 3 + 1])
			var k = float(n - i) / float(n)   # 1 near the like -> 1/n at the tail tip
			var k2 = k * k
			ctx.globalAlpha = 0.36 * k2
			ctx.strokeStyle = '#ffb300'
			ctx.lineWidth = maxf(1.2, r * 1.05 * k)
			ctx.beginPath(); ctx.moveTo(px, py); ctx.lineTo(tx, ty); ctx.stroke()
			ctx.globalAlpha = 0.62 * k2
			ctx.strokeStyle = '#ffe999'
			ctx.lineWidth = maxf(0.8, r * 0.38 * k)
			ctx.beginPath(); ctx.moveTo(px, py); ctx.lineTo(tx, ty); ctx.stroke()
			px = tx; py = ty
		ctx.globalAlpha = 1
	ctx.drawImage(likeGlowSprite(), x - r * 1.9, y - r * 1.9, r * 3.8, r * 3.8)   # pre-baked glow (was a radial gradient per like per frame)
	coinDraw(x, y, r)   # PORT (restyle): gold star coin as in the design mockups (was a heart badge)
	ctx.restore()

func boltPath(cx, cy, h):
	var w = h * 0.55
	ctx.beginPath()
	ctx.moveTo(cx + w * 0.15, cy - h / 2.0)
	ctx.lineTo(cx - w * 0.55, cy + h * 0.08)
	ctx.lineTo(cx - w * 0.05, cy + h * 0.08)
	ctx.lineTo(cx - w * 0.2, cy + h / 2.0)
	ctx.lineTo(cx + w * 0.55, cy - h * 0.12)
	ctx.lineTo(cx + w * 0.05, cy - h * 0.12)
	ctx.closePath()

# Rare collectible skate/scooter helmet sprite (baked once to an offscreen canvas, pre-warmed in bake.js)
var helmetCv = null
func helmetSprite():
	if helmetCv:
		return helmetCv
	var cv = make_canvas(128, 128)
	var c = cv.getContext('2d')
	# soft cyan/gold rare-pickup aura baked into the sprite (zero per-frame gradients)
	var au = c.createRadialGradient(64, 66, 16, 64, 66, 60)
	au.addColorStop(0, 'rgba(130,235,255,0.65)')
	au.addColorStop(0.55, 'rgba(70,200,255,0.28)')
	au.addColorStop(1, 'rgba(70,200,255,0)')
	c.fillStyle = au; c.beginPath(); c.arc(64, 66, 60, 0, PI * 2); c.fill()
	# chin strap (underneath)
	c.strokeStyle = '#1b1233'; c.lineWidth = 5; c.lineCap = 'round'
	c.beginPath(); c.moveTo(34, 78); c.quadraticCurveTo(64, 108, 94, 78); c.stroke()
	c.strokeStyle = '#ffd23f'; c.lineWidth = 2.5
	c.beginPath(); c.moveTo(54, 94); c.lineTo(74, 94); c.stroke()
	# helmet shell (rounded dome with slight rear drop)
	var sh = c.createLinearGradient(32, 24, 96, 86)
	sh.addColorStop(0, '#7ef0ff'); sh.addColorStop(0.45, '#26b6f6'); sh.addColorStop(1, '#0e66a8')
	c.beginPath()
	c.moveTo(24, 70)
	c.bezierCurveTo(22, 34, 44, 20, 66, 20)
	c.bezierCurveTo(92, 20, 106, 40, 104, 72)
	c.quadraticCurveTo(104, 82, 92, 82)
	c.lineTo(36, 82)
	c.quadraticCurveTo(24, 82, 24, 70)
	c.closePath()
	c.fillStyle = sh; c.fill()
	c.lineWidth = 4.5; c.strokeStyle = '#1b1233'; c.lineJoin = 'round'; c.stroke()
	# sporty white racing stripe + glossy highlight
	c.save(); c.clip()
	c.fillStyle = 'rgba(255,255,255,0.88)'
	c.beginPath(); c.moveTo(58, 18); c.lineTo(70, 18); c.lineTo(75, 84); c.lineTo(63, 84); c.closePath(); c.fill()
	c.fillStyle = 'rgba(255,255,255,0.42)'
	c.beginPath(); c.ellipse(47, 37, 16, 8, -0.45, 0, PI * 2); c.fill()
	# dark lower rim / foam edge
	c.fillStyle = '#1b2638'
	c.fillRect(20, 73, 88, 12)
	c.restore()
	# vent slots
	c.fillStyle = '#12324d'
	for vent in [[42, 54, -0.25], [86, 52, 0.25], [80, 36, 0.45]]:
		var vx = vent[0]
		var vy = vent[1]
		var rot = vent[2]
		c.save(); c.translate(vx, vy); c.rotate(rot)
		c.beginPath(); c.roundRect(-7, -3, 14, 6, 3); c.fill(); c.restore()
	# crisp outer outline over rim
	c.beginPath()
	c.moveTo(24, 70)
	c.bezierCurveTo(22, 34, 44, 20, 66, 20)
	c.bezierCurveTo(92, 20, 106, 40, 104, 72)
	c.quadraticCurveTo(104, 82, 92, 82)
	c.lineTo(36, 82)
	c.quadraticCurveTo(24, 82, 24, 70)
	c.closePath()
	c.lineWidth = 4; c.strokeStyle = '#1b1233'; c.stroke()
	helmetCv = cv
	return helmetCv

# Virál power-up magnet sprite (baked once to an offscreen canvas, pre-warmed in bake.js; zero per-frame gradients)
var magnetCv = null
var viralAuraCv = null
var overAuraCv = null
var critAuraCv = null
func magnetSprite():
	if magnetCv:
		return magnetCv
	var cv = make_canvas(128, 128)
	var c = cv.getContext('2d')
	# soft viral pink-magenta aura baked right into the sprite
	var au = c.createRadialGradient(64, 64, 14, 64, 64, 60)
	au.addColorStop(0, 'rgba(255,95,190,0.72)')
	au.addColorStop(0.55, 'rgba(255,50,150,0.28)')
	au.addColorStop(1, 'rgba(255,50,150,0)')
	c.fillStyle = au; c.beginPath(); c.arc(64, 64, 60, 0, PI * 2); c.fill()

	c.save()
	c.translate(64, 66)
	c.rotate(-0.28)   # lively arcade tilt

	# horseshoe magnet path (U-shape opening upward)
	var uPath = func():
		c.beginPath()
		c.moveTo(-26, -28)
		c.lineTo(-26, 4)
		c.arc(0, 4, 26, PI, 0, true)
		c.lineTo(26, -28)
		c.lineTo(10, -28)
		c.lineTo(10, 4)
		c.arc(0, 4, 10, 0, PI, false)
		c.lineTo(-10, -28)
		c.closePath()

	# viral pink-red gradient body
	var bg = c.createLinearGradient(-26, -28, 26, 30)
	bg.addColorStop(0, '#ff3385')
	bg.addColorStop(0.5, '#ff2667')
	bg.addColorStop(1, '#b81268')
	uPath.call()
	c.fillStyle = bg; c.fill()

	# silver metallic pole tips + glossy arch highlight clipped to magnet body
	c.save()
	uPath.call()
	c.clip()
	var tipG = c.createLinearGradient(-26, -28, 26, -10)
	tipG.addColorStop(0, '#f7f9fc')
	tipG.addColorStop(0.55, '#cfd8e6')
	tipG.addColorStop(1, '#98a6ba')
	c.fillStyle = tipG
	c.fillRect(-28, -30, 56, 17)
	# dark seam below pole tips
	c.fillStyle = '#1b1233'
	c.fillRect(-28, -13, 56, 3.5)
	# glossy highlight along left leg & arch
	c.strokeStyle = 'rgba(255,255,255,0.45)'
	c.lineWidth = 4; c.lineCap = 'round'
	c.beginPath(); c.moveTo(-20, -6); c.lineTo(-20, 4); c.arc(0, 4, 20, PI, PI * 0.62, true); c.stroke()
	c.restore()

	# crisp dark outline
	uPath.call()
	c.lineWidth = 4.5; c.strokeStyle = '#1b1233'; c.lineJoin = 'round'; c.stroke()

	# golden-white magnetic waves & mini sparkles above the poles
	c.strokeStyle = '#ffe566'; c.lineWidth = 3; c.lineCap = 'round'
	c.beginPath(); c.arc(0, -30, 12, PI * 1.18, PI * 1.82); c.stroke()
	c.strokeStyle = 'rgba(255,245,190,0.85)'; c.lineWidth = 2.4
	c.beginPath(); c.arc(0, -31, 19, PI * 1.24, PI * 1.76); c.stroke()
	# tiny white-gold sparkle stars
	var star = func(sx0, sy0, sr):
		c.fillStyle = '#fff9d6'
		c.fillRect(sx0 - sr, sy0 - 1.2, sr * 2, 2.4)
		c.fillRect(sx0 - 1.2, sy0 - sr, 2.4, sr * 2)
	star.call(-33, -24, 5); star.call(33, -18, 4.5); star.call(0, -48, 4)
	c.restore()
	magnetCv = cv
	return magnetCv

# Soft pulsing aura sprite drawn behind the rider while Virál is active (single drawImage, zero per-frame gradients)
func viralAuraSprite():
	if viralAuraCv:
		return viralAuraCv
	var S = 192
	var cv = make_canvas(S, S)
	var c = cv.getContext('2d')
	var h = S / 2.0
	var g = c.createRadialGradient(h, h, h * 0.12, h, h, h)
	g.addColorStop(0, 'rgba(255,155,220,0.34)')
	g.addColorStop(0.45, 'rgba(255,65,175,0.28)')
	g.addColorStop(0.75, 'rgba(255,190,90,0.14)')
	g.addColorStop(1, 'rgba(255,65,175,0)')
	c.fillStyle = g; c.beginPath(); c.arc(h, h, h, 0, PI * 2); c.fill()
	# subtle luminous outer ring
	c.strokeStyle = 'rgba(255,170,230,0.26)'
	c.lineWidth = 3
	c.beginPath(); c.arc(h, h, h * 0.72, 0, PI * 2); c.stroke()
	viralAuraCv = cv
	return viralAuraCv

# Pre-baked electric cyan Overcharge aura drawn behind the rider when battery > 100 % (single drawImage, zero per-frame gradients)
func overAuraSprite():
	if overAuraCv:
		return overAuraCv
	var S = 192
	var cv = make_canvas(S, S)
	var c = cv.getContext('2d')
	var h = S / 2.0
	var g = c.createRadialGradient(h, h, h * 0.10, h, h, h)
	g.addColorStop(0, 'rgba(130,252,255,0.38)')
	g.addColorStop(0.45, 'rgba(0,229,255,0.28)')
	g.addColorStop(0.78, 'rgba(0,180,255,0.12)')
	g.addColorStop(1, 'rgba(0,229,255,0)')
	c.fillStyle = g; c.beginPath(); c.arc(h, h, h, 0, PI * 2); c.fill()
	c.strokeStyle = 'rgba(140,252,255,0.34)'
	c.lineWidth = 3
	c.beginPath(); c.arc(h, h, h * 0.68, 0, PI * 2); c.stroke()
	overAuraCv = cv
	return overAuraCv

# Pre-baked crimson-red warning aura drawn behind the rider during critical overheat (> 120 %, zero per-frame gradients)
func critAuraSprite():
	if critAuraCv:
		return critAuraCv
	var S = 192
	var cv = make_canvas(S, S)
	var c = cv.getContext('2d')
	var h = S / 2.0
	var g = c.createRadialGradient(h, h, h * 0.10, h, h, h)
	g.addColorStop(0, 'rgba(255,140,80,0.44)')
	g.addColorStop(0.45, 'rgba(255,35,35,0.36)')
	g.addColorStop(0.78, 'rgba(190,10,20,0.16)')
	g.addColorStop(1, 'rgba(190,10,20,0)')
	c.fillStyle = g; c.beginPath(); c.arc(h, h, h, 0, PI * 2); c.fill()
	c.strokeStyle = 'rgba(255,95,65,0.48)'
	c.lineWidth = 3.5
	c.beginPath(); c.arc(h, h, h * 0.68, 0, PI * 2); c.stroke()
	critAuraCv = cv
	return critAuraCv

# Energy pickup: realistic glowing power bank sprite (or rare road helmet / Virál magnet)
func drawEnergy(e):
	if e.get("viral"):
		var p0 = persp(e.z)
		var u0 = scaleX * p0
		var x0 = sx(e.x, e.z)
		var y0 = projY(e.z, 0.78 + sin(e.t) * 0.09)
		var sz = 1.48 * u0 * (1 + 0.05 * sin(e.t * 2))
		softShadow(e.x, e.z, 0.34, 0.13, 0.4)
		ctx.drawImage(magnetSprite(), x0 - sz / 2.0, y0 - sz / 2.0, sz, sz)
		return
	if e.get("helmet"):
		var p1 = persp(e.z)
		var u1 = scaleX * p1
		var x1 = sx(e.x, e.z)
		var y1 = projY(e.z, 0.78 + sin(e.t) * 0.09)
		var sz1 = 1.45 * u1
		softShadow(e.x, e.z, 0.34, 0.13, 0.4)
		ctx.drawImage(helmetSprite(), x1 - sz1 / 2.0, y1 - sz1 / 2.0, sz1, sz1)
		return
	var p = persp(e.z)
	var x = sx(e.x, e.z)
	var y = projY(e.z, 0.75 + sin(e.t) * 0.08)
	var r = 0.42 * scaleX * p
	var pulse = 1 + 0.08 * sin(e.t * 2)
	softShadow(e.x, e.z, 0.3, 0.12, 0.35)
	ctx.save()
	var gr = r * 1.8 * pulse
	ctx.drawImage(energyGlowSprite(), x - gr, y - gr, 2 * gr, 2 * gr)   # pre-baked glow (inner radius 1/6 of the outer, as before)
	var img = SPRITES.energy
	if img != null and img_w(img) > 0:
		var h = 2 * r * 1.25
		var w = h * float(img_w(img)) / float(img_h(img))
		ctx.drawImage(img, x - w / 2.0, y - h / 2.0, w, h)
	ctx.restore()

func drawParticles():
	for p in particles:
		var pz = maxf(-1, p.z)
		var x = sx(p.x, pz)
		var y = projY(pz, p.y)
		ctx.globalAlpha = maxf(0, minf(1, p.life * 2.4))
		ctx.fillStyle = p.col
		var s = maxf(2, 0.06 * scaleX * persp(pz))
		if p.get("smoke"):
			ctx.globalAlpha = maxf(0, minf(0.65, p.life * 0.9))
			ctx.beginPath(); ctx.arc(x, y, s * (2.6 - minf(1.2, p.life)), 0, PI * 2); ctx.fill()
		elif p.get("sparkle"):
			var r = s * 1.85
			var t = maxf(1.4, s * 0.42)
			ctx.fillRect(x - r, y - t / 2.0, r * 2, t)
			ctx.fillRect(x - t / 2.0, y - r, t, r * 2)
		else:
			ctx.fillRect(x - s / 2.0, y - s / 2.0, s, s)
	ctx.globalAlpha = 1


# ===================== character.js =====================

# ---------- Rider character (vector cartoon, seen from behind) ----------
# Drawn from shapes instead of a picture, so the parts can move on their own: the torso and head
# lean into turns, one leg pushes off the road, the knees bend in the air and the curls bounce.
# Units: 1 = one world unit at the rider's depth; origin = the point where the wheel touches the road.
const INK = '#1b1233'
const C_SKIN = '#f0c09a'
const C_HOOD = '#c3c6ce'
const C_HOOD_DARK = '#a4a8b3'
const C_JEANS = '#2c4a7c'
const C_RED = '#e23b3b'
const C_HAIR = '#8a4a1c'
const C_HAIR_LIGHT = '#b96d2b'
const C_HAIR_DARK = '#5e2f10'
# curly top: x, y (relative to the middle of the mop), radius
var CURLS = [
	[-0.13, -0.21, 0.065], [0, -0.24, 0.075], [0.13, -0.21, 0.065],
	[-0.17, -0.10, 0.075], [-0.06, -0.15, 0.085], [0.07, -0.15, 0.085], [0.17, -0.10, 0.075],
	[-0.21, -0.02, 0.06], [-0.11, -0.05, 0.08], [0, -0.07, 0.09], [0.11, -0.05, 0.08], [0.21, -0.02, 0.06],
	[-0.05, 0.01, 0.07], [0.06, 0.01, 0.07]
]

func inkFill(col):
	ctx.fillStyle = col; ctx.fill()
	ctx.strokeStyle = INK; ctx.lineWidth = 0.028; ctx.lineJoin = 'round'; ctx.stroke()

# thick rounded limb with an ink outline
func limb(pts, w, col):
	ctx.lineCap = 'round'; ctx.lineJoin = 'round'
	ctx.beginPath(); ctx.moveTo(pts[0][0], pts[0][1])
	for i in range(1, pts.size()):
		ctx.lineTo(pts[i][0], pts[i][1])
	ctx.strokeStyle = INK; ctx.lineWidth = w + 0.05; ctx.stroke()
	ctx.strokeStyle = col; ctx.lineWidth = w; ctx.stroke()

func shoe(a):
	rr(a[0] - 0.085, a[1] - 0.02, 0.17, 0.11, 0.04); inkFill('#f6f6f2')
	ctx.fillStyle = C_RED; ctx.fillRect(a[0] - 0.07, a[1] + 0.052, 0.14, 0.024)

# pose: lean (rad-ish, + = right), kick 0..1 (leg pushing off the road), air 0..1 (knees bent), hair (bounce offset)
func drawRiderFigure(u, pose):
	var a = pose.lean * 0.45
	var air = pose.air
	var k = pose.kick
	var hipY = -0.95 + 0.1 * air
	var ca = cos(a)
	var sa = sin(a)
	var T = func(x, y): return [x * ca - (y + 0.95) * sa, hipY + x * sa + (y + 0.95) * ca] # torso point -> figure space

	ctx.save()
	ctx.scale(u, u)

	# handlebar and stem (in front of the rider, so they are drawn first)
	limb([[0, -0.3], [0, -1.2]], 0.05, '#3a3f4a')
	limb([[-0.33, -1.2], [0.33, -1.2]], 0.055, '#3a3f4a')
	limb([[-0.34, -1.2], [-0.26, -1.2]], 0.07, '#ff3d8b')
	limb([[0.26, -1.2], [0.34, -1.2]], 0.07, '#ff3d8b')

	# arms reach from the (leaning) shoulders to the grips
	for s in [-1, 1]:
		var sh = T.call(s * 0.23, -1.46)
		var grip = [s * 0.3, -1.2]
		limb([sh, [(sh[0] + grip[0]) / 2.0 + s * 0.05, (sh[1] + grip[1]) / 2.0 + 0.02], grip], 0.11, C_HOOD)
		ctx.beginPath(); ctx.arc(grip[0], grip[1], 0.055, 0, PI * 2); inkFill(C_SKIN)

	# rear wheel and deck
	rr(-0.05, -0.27, 0.1, 0.27, 0.045); inkFill('#22242b')
	ctx.fillStyle = '#7d8594'; ctx.fillRect(-0.018, -0.17, 0.036, 0.07)
	rr(-0.12, -0.34, 0.24, 0.08, 0.03); inkFill('#4b5261')

	# legs: the left one stays on the deck, the right one pushes off the road
	var ankleL = [-0.06, -0.4]
	var ankleR = [0.06 + 0.17 * k, -0.4 + 0.33 * k]
	var kneeL = [-0.11 - 0.07 * air, (hipY + ankleL[1]) / 2.0]
	var kneeR = [0.11 + 0.07 * air + 0.1 * k, (hipY + ankleR[1]) / 2.0 - 0.03 * k]
	limb([[-0.09, hipY], kneeL, ankleL], 0.15, C_JEANS)
	limb([[0.09, hipY], kneeR, ankleR], 0.15, C_JEANS)
	shoe(ankleL); shoe(ankleR)

	# torso: grey hoodie under a red jacket, leaning around the hips
	ctx.save()
	ctx.translate(0, hipY); ctx.rotate(a); ctx.translate(0, 0.95)
	ctx.beginPath()
	ctx.moveTo(-0.19, -0.9); ctx.lineTo(-0.26, -1.42); ctx.quadraticCurveTo(-0.26, -1.54, -0.12, -1.55)
	ctx.lineTo(0.12, -1.55); ctx.quadraticCurveTo(0.26, -1.54, 0.26, -1.42); ctx.lineTo(0.19, -0.9)
	ctx.quadraticCurveTo(0, -0.86, -0.19, -0.9); ctx.closePath()
	inkFill(C_HOOD)
	ctx.save(); ctx.clip()
	ctx.fillStyle = C_RED; ctx.fillRect(-0.3, -1.6, 0.1, 0.8); ctx.fillRect(0.2, -1.6, 0.1, 0.8)
	ctx.fillStyle = '#ffffff'; ctx.fillRect(-0.2, -1.6, 0.014, 0.8); ctx.fillRect(0.186, -1.6, 0.014, 0.8)
	ctx.fillStyle = 'rgba(0,0,0,0.14)'; ctx.fillRect(-0.3, -0.98, 0.6, 0.12)
	ctx.restore()
	# lightning bolt print on the back
	ctx.beginPath()
	ctx.moveTo(0.03, -1.3); ctx.lineTo(-0.07, -1.15); ctx.lineTo(-0.01, -1.15); ctx.lineTo(-0.04, -1.03)
	ctx.lineTo(0.07, -1.2); ctx.lineTo(0.01, -1.2); ctx.closePath()
	ctx.fillStyle = '#ffd23f'; ctx.fill(); ctx.strokeStyle = INK; ctx.lineWidth = 0.016; ctx.stroke()
	# hood lying on the shoulders
	ctx.beginPath(); ctx.ellipse(0, -1.47, 0.17, 0.11, 0, 0, PI * 2); inkFill(C_HOOD_DARK)

	# head tilts a little further than the torso
	ctx.translate(0, -1.55); ctx.rotate(a * 0.5); ctx.translate(0, 1.55)
	ctx.fillStyle = C_SKIN; ctx.fillRect(-0.05, -1.62, 0.1, 0.1)
	for s in [-1, 1]:
		ctx.beginPath(); ctx.arc(s * 0.155, -1.7, 0.035, 0, PI * 2); inkFill(C_SKIN)
	ctx.beginPath(); ctx.arc(0, -1.71, 0.155, 0, PI * 2); inkFill(C_SKIN)
	# faded sides and back: dark at the hairline, fading to skin at the neck
	ctx.save(); ctx.clip()
	var fade = ctx.createLinearGradient(0, -1.82, 0, -1.6)
	fade.addColorStop(0, 'rgba(70,40,22,0.8)'); fade.addColorStop(1, 'rgba(70,40,22,0)')
	ctx.fillStyle = fade; ctx.fillRect(-0.2, -1.9, 0.4, 0.34)
	ctx.restore()
	# curly top
	var hx = 0
	var hy = -1.8 + pose.hair
	ctx.beginPath()
	for c in CURLS:
		ctx.moveTo(hx + c[0] + c[2] + 0.025, hy + c[1]); ctx.arc(hx + c[0], hy + c[1], c[2] + 0.025, 0, PI * 2)
	ctx.fillStyle = INK; ctx.fill()
	ctx.beginPath()
	for c in CURLS:
		ctx.moveTo(hx + c[0] + c[2], hy + c[1]); ctx.arc(hx + c[0], hy + c[1], c[2], 0, PI * 2)
	ctx.fillStyle = C_HAIR; ctx.fill()
	ctx.fillStyle = C_HAIR_LIGHT
	for c in CURLS:
		ctx.beginPath(); ctx.arc(hx + c[0] - 0.018, hy + c[1] - 0.02, c[2] * 0.55, 0, PI * 2); ctx.fill()
	ctx.strokeStyle = C_HAIR_DARK; ctx.lineWidth = 0.014; ctx.lineCap = 'round'
	for i in CURLS.size():
		var c = CURLS[i]
		ctx.beginPath(); ctx.arc(hx + c[0], hy + c[1], c[2] * 0.5, i * 1.3, i * 1.3 + 3.6); ctx.stroke()
	ctx.restore()

	ctx.restore()


# ===================== rider.js =====================

# ---------- Rider animation ----------
# The rider is a single sprite, so all motion is procedural:
# The figure itself is drawn in character.js; this file drives its pose:
#  - lean:   a spring follows the sideways speed, the body leans into lane changes and settles with
#            a little overshoot (plus a sway while drunk and a gentle idle sway in the menu)
#  - squash: a second spring stretches the rider on take-off and squashes him on landing
#  - kick:   a short periodic dip while riding, like pushing off
#  - crash:  on a hit the rider is thrown up and tumbles onto his side; with an empty battery he just slumps
var anim = {"lean": 0.0, "leanV": 0.0, "sq": 1.0, "sqV": 0.0, "prevX": 0.0, "crash": null}

func resetRiderAnim():
	anim.lean = 0.0; anim.leanV = 0.0; anim.sq = 1.0; anim.sqV = 0.0; anim.prevX = player.x; anim.crash = null
	rider2BobT = 0.0

func dust(n, spread):
	for i in int(n):
		particles.append({"x": player.x + (randf() - 0.5) * spread, "y": 0.06, "z": 0.0, "vx": (randf() - 0.5) * 5,
			"vy": 0.8 + randf() * 1.8, "vz": 0.0, "life": 0.3 + randf() * 0.25, "col": '#d8d2c4' if i % 2 else '#a9a59c'})

func riderJumped():
	anim.sqV += 4.5; dust(3, 0.3)

func riderLanded(impact):
	anim.sqV -= 3 + impact * 0.3; dust(6 + mini(6, int(floor(impact / 3.0))), 0.5)

func riderSwerved():
	if player.onGround:
		dust(2, 0.25)

func riderCrashed(tumble):
	# fall rightward normally, mirror leftward when near the right edge so the rider stays inside a narrow mobile screen
	var dir = -1 if player.x > 0.4 else 1
	anim.crash = {"t": 0.0, "y": 0.0, "vy": 7.0 if tumble else 0.0, "k": 0.0, "dir": dir, "tumble": tumble}

func updateRider(dt):
	if dt <= 0:
		return
	if player.onGround:
		rider2BobT += dt   # bob pauses while airborne
	var vx = (player.x - anim.prevX) / dt
	anim.prevX = player.x
	var target = maxf(-0.3, minf(0.3, vx * 0.028))
	if state == STATE.PLAY and drunkK > 0:
		target += sin(time * 3.1) * 0.09 * drunkK
	if state == STATE.START:
		target += sin(time * 1.2) * 0.02
	anim.leanV += ((target - anim.lean) * 190 - anim.leanV * 15) * dt
	anim.lean += anim.leanV * dt
	anim.sqV += ((1 - anim.sq) * 260 - anim.sqV * 13) * dt
	anim.sq = maxf(0.8, minf(1.2, anim.sq + anim.sqV * dt))
	var c = anim.crash
	if c:
		c.t += dt
		c.k = minf(1, c.t / (0.45 if c.tumble else 0.9))
		if c.tumble:
			c.vy -= 22 * dt; c.y += c.vy * dt
			if c.y < 0:
				c.y = 0.0; c.vy = -c.vy * 0.3 if c.vy < -3 else 0.0 # one small bounce

# ---------- Rider variant A (layered, from our preview-rider2-anim.html / index.html) ----------
# Replaces the vector cartoon rider (character.js is kept but no longer drawn).
# Layers 133x400: rider2Scooter (rigid), rider2Body, rider2Arm (left hand locked on grip).
# Draw order: shadow -> scooter -> body -> arm.
# Bob: body +-2.5 px at 141 px rider height (scaled with rendered size), 0.9 Hz sine, only while riding on the ground.
var R2_SRC = {
	"scooter": 'assets/rider2/rider2-scooter.png',
	"body": 'assets/rider2/rider2-rider-body.png',
	"arm": 'assets/rider2/rider2-rider-arm.png',
	"shadow": 'assets/rider2/rider2-shadow-shape.png',
	"shadowRider": 'assets/rider2/rider2-shadow-rider.png',
	"crash": 'assets/rider2/rider2-crash.png'
}
const R2_CRASH_N = 8
const R2_CRASH_FPS = 10   # 8 frames over 0.8 s, then holds the fallen pose
var R2 = {}
func _init_rider():
	for k in R2_SRC:
		var im = load_img(R2_SRC[k])
		R2[k] = im
# PORT: the sizes below are float literals so every division stays a float division (as in JS)
const R2_SPR_H = 400.0
const R2_KNEE_Y = 232.0
const R2_ANKLE_Y = 300.0
const R2_GAME_H = 141.0
const R2_AMP = 2.5
const R2_FREQ = 0.9
const R2_ARM_X = 27.0
const R2_ELBOW_Y = 120.0
const R2_HAND_Y0 = 140.0
const R2_HAND_Y1 = 155.0
const R2_BLEND_Y1 = 165.0
const R2_SH_PAD_X = 40.0
const R2_SH_PAD_Y = 20.0
# r2disp / r2dispArm are piecewise linear between these knots: drawing one slice per segment
# directly onto ctx avoids 800 overlapping 1 px strips and offscreen double-resampling (which caused shimmer/flicker)
var R2_BODY_SEGS = [0.0, R2_KNEE_Y, R2_ANKLE_Y, R2_SPR_H]
var R2_ARM_SEGS = [0.0, R2_ELBOW_Y, R2_HAND_Y0, R2_HAND_Y1, R2_BLEND_Y1]
var rider2BobT = 0.0
func r2ready(im):
	return im != null and img_w(im) > 0

func r2disp(y, d):
	if y <= R2_KNEE_Y:
		return d
	if y >= R2_ANKLE_Y:
		return 0.0
	return d * (R2_ANKLE_Y - y) / (R2_ANKLE_Y - R2_KNEE_Y)

func r2dispArm(y, d):
	var k
	if y <= R2_ELBOW_Y:
		k = 1.0
	elif y < R2_HAND_Y0:
		k = (R2_HAND_Y0 - y) / (R2_HAND_Y0 - R2_ELBOW_Y)
	elif y <= R2_HAND_Y1:
		k = 0.0
	elif y < R2_BLEND_Y1:
		k = (y - R2_HAND_Y1) / (R2_BLEND_Y1 - R2_HAND_Y1)
	else:
		k = 1.0
	return r2disp(y, d) * k

func r2drawSegs(img, sw, segs, fn, d, ox, oy, sc):
	for i in segs.size() - 1:
		var y0 = segs[i]
		var y1 = segs[i + 1]
		var dy0 = y0 + fn.call(y0, d)
		var dy1 = y1 + fn.call(y1, d)
		if dy1 > dy0:
			ctx.drawImage(img, 0, y0, sw, y1 - y0, ox, oy + dy0 * sc, sw * sc, (dy1 - dy0) * sc)

# Player: rider on a scooter seen from behind (layered rider2 sprite)
func drawPlayer():
	var z = 0
	var p = persp(z)
	var u = scaleX * p
	var uy = f * p # pixels per world unit at the player's depth (horizontal / vertical)
	# on a sidewalk the rider rides on the raised paving (kerb 0.12 high)
	var curb = 0.12 * maxf(0, minf(1, (absf(player.x) - ROAD_HALF + 0.15) / 0.3))
	var groundPix = projY(z, curb)
	# oil: the back wheel slides from side to side
	var slip = minf(1, slipT / 0.4) if (slipT > 0 and state == STATE.PLAY) else 0.0
	var cx = sx(player.x + slip * sin(time * 11) * 0.1, z)
	var c = anim.crash
	var jy = player.jumpY + (c.y if c else 0.0)

	var S = u
	var h = 1.95 * S           # rider + scooter height in px = this version's rider height (RIDER_FRAC of screen)
	var img = R2.scooter
	var w = h * float(img_w(img)) / float(img_h(img)) if r2ready(img) else h * 133.0 / 400.0
	var rs = h / R2_SPR_H      # sprite px -> screen px
	var riding = player.onGround and state == STATE.PLAY
	var ph = sin(2 * PI * R2_FREQ * rider2BobT) if riding else 0.0
	var d = R2_AMP * (R2_SPR_H / R2_GAME_H) * ph   # sprite px

	# 8-frame sprite-sheet crash animation on obstacle hit (empty battery keeps the gentle slump below)
	if c and c.tumble and r2ready(R2.crash):
		var fi = mini(R2_CRASH_N - 1, int(floor(c.t * R2_CRASH_FPS)))
		var cw = float(img_w(R2.crash)) / R2_CRASH_N
		var ch = float(img_h(R2.crash))
		var dw = cw * rs
		var dh = ch * rs
		var fallK = float(fi) / (R2_CRASH_N - 1)
		# soft ground shadow widens as the rider & scooter land on the asphalt
		softShadow(player.x + c.dir * 0.22 * fallK, z, 0.38 + 0.42 * fallK, 0.16 + 0.1 * fallK, 0.42)
		ctx.save()
		ctx.translate(cx, groundPix - player.jumpY * uy)
		if c.dir < 0:
			ctx.scale(-1, 1)
		ctx.drawImage(R2.crash, fi * cw, 0, cw, ch, -dw / 2.0, -dh + 0.02 * S, dw, dh)
		ctx.restore()
		return

	# shaped shadow on the ground (not rotated / squashed); fades with jump height
	var shScale = 1.0 / (1 + jy * 0.6)
	if r2ready(img) and r2ready(R2.shadow):
		ctx.save()
		ctx.globalAlpha *= shScale
		var top0 = groundPix - h + 0.02 * S   # shadow stays on the ground while jumping
		var shx = cx - w / 2.0 - R2_SH_PAD_X * rs
		var shy = top0 - R2_SH_PAD_Y * rs
		ctx.drawImage(R2.shadow, shx, shy, img_w(R2.shadow) * rs, img_h(R2.shadow) * rs)
		if r2ready(R2.shadowRider):
			ctx.drawImage(R2.shadowRider, shx, shy + d * 0.25 * rs, img_w(R2.shadowRider) * rs, img_h(R2.shadowRider) * rs)
		ctx.restore()

	var bobY = 0 # scooter stays rigid; only the rider bobs
	var sy = anim.sq
	var sxk = 1.0 / sqrt(anim.sq) # keep the volume: taller = thinner

	ctx.save()
	ctx.translate(cx, groundPix - (jy + bobY) * uy)
	if c:
		var e = 1 - pow(1 - c.k, 3)
		if c.tumble:
			ctx.translate(c.dir * e * 0.45 * u, -0.25 * u * e) # ends lying on his side on the road
			ctx.rotate(c.dir * e * PI / 2.0)
		else:
			ctx.rotate(c.dir * e * 0.1); sy *= 1 - 0.07 * e   # out of battery: slump
	else:
		ctx.rotate(anim.lean * 0.5 + slip * sin(time * 11 + 0.8) * 0.12)
	ctx.scale(sxk, sy)
	if r2ready(img) and r2ready(R2.body) and r2ready(R2.arm):
		# rigid scooter
		ctx.drawImage(img, -w / 2.0, -h + 0.02 * S, w, h)
		# rider: body + arm, drawn directly as piecewise-linear segments (no 1 px strip shimmer)
		r2drawSegs(R2.body, img_w(R2.body), R2_BODY_SEGS, r2disp, d, -w / 2.0, -h + 0.02 * S, rs)
		r2drawSegs(R2.arm, R2_ARM_X, R2_ARM_SEGS, r2dispArm, d, -w / 2.0, -h + 0.02 * S, rs)
		drawBrocHead(-w / 2.0, -h + 0.02 * S + d * rs, rs)              # broccoli debuff: big curly hair (market.js)
	ctx.restore()


# ===================== hud.js =====================

# ---------- UI ----------
const FONT = 'system-ui, -apple-system, "Segoe UI", Roboto, Arial, sans-serif'
func text(str_, x, y, size, color, align = null, weight = null):
	ctx.font = (weight if weight else "700") + " " + js_str(size) + "px " + FONT
	ctx.textAlign = align if align else "center"; ctx.textBaseline = "middle"
	ctx.lineJoin = "round"
	ctx.lineWidth = maxf(2, size * 0.14); ctx.strokeStyle = "rgba(36,29,92,0.85)"
	ctx.strokeText(str_, x, y)
	ctx.fillStyle = color; ctx.fillText(str_, x, y)
func ui():
	var base = maxf(0.6, min(W / 900.0, H / 650.0, 1.6))
	if float(W) / H >= 1: return base
	return maxf(base, minf(0.8, W / 480.0)) # portrait: ~0.8 on a 390 px phone, still fits the battery row

func drawHUD(): ctx.save(); ctx.translate(0, safeTop); drawHUDInner(); ctx.restore()
func drawBatteryBar(s):
	# full-width 3-zone bar (0..130 %) along the top edge, vertically centred with #btnPause (PORT: the restyled pause button is top-left now: x 10..54, y 8..52)
	var bx = maxf(62, js_round(14 * s))
	var bh = maxf(24, js_round(24 * s))
	var by = maxf(10, 30 - bh / 2.0)
	var nubW = maxf(4, js_round(4 * s))
	var bw = maxf(80, W - 12 - nubW - 1 - bx)
	var pad = maxf(2.5, 2.5 * s)
	var ix = bx + pad; var iy = by + pad; var iw = bw - 2 * pad; var ih = bh - 2 * pad
	var bMax = battMax()
	var z1 = iw * (float(BATT_OVERCHARGE) / bMax)     # 100 % tick
	var z2 = iw * (float(BATT_CRIT) / bMax)           # 120 % tick
	var low = battery < 20; var over = battery > BATT_OVERCHARGE; var crit = battery > BATT_CRIT
	var blinkOn = (not low) or int(floor(time * 4)) % 2 == 0
	var pct = int(ceil(battery))

	# subtle outer warning / electric rim (cheap stroke, zero shadowBlur/radialGradient overhead)
	if crit:
		ctx.strokeStyle = "rgba(255,75,43,0.65)" if sin(time * 14) > 0 else "rgba(255,210,63,0.65)"
		ctx.lineWidth = 4; rr(bx - 3, by - 3, bw + 6, bh + 6, 7); ctx.stroke()
	elif over:
		ctx.strokeStyle = "rgba(0,229,255,0.42)"
		ctx.lineWidth = 3.5; rr(bx - 2.5, by - 2.5, bw + 5, bh + 5, 6.5); ctx.stroke()
	ctx.fillStyle = "rgba(0,0,0,0.52)"; rr(bx - 2, by - 2, bw + 4, bh + 4, 6); ctx.fill()

	ctx.save()
	rr(ix, iy, iw, ih, 3); ctx.clip()
	# background tints for Overcharge (100..120 %) & critical overheat (120..130 %) zones
	ctx.fillStyle = "rgba(0,229,255,0.16)"
	ctx.fillRect(ix + z1, iy, z2 - z1, ih)
	ctx.fillStyle = "rgba(255,60,35,0.28)"
	ctx.fillRect(ix + z2, iy, iw - z2, ih)
	ctx.strokeStyle = "rgba(0,0,0,0.45)"; ctx.lineWidth = 2.5
	var sx0 = ix + z2 - ih
	while sx0 < ix + iw + ih:
		ctx.beginPath(); ctx.moveTo(sx0, iy + ih); ctx.lineTo(sx0 + ih, iy); ctx.stroke()
		sx0 += 7

	if blinkOn and battery > 0:
		var f1 = minf(1, float(battery) / BATT_OVERCHARGE) * z1
		ctx.fillStyle = "#3ccf4e" if battery > 50 else ("#ffd23f" if battery > 20 else "#ff4d4d")
		ctx.fillRect(ix, iy, f1, ih)
		if over:
			var f2 = minf(1, float(battery - BATT_OVERCHARGE) / (BATT_CRIT - BATT_OVERCHARGE)) * (z2 - z1)
			ctx.fillStyle = "#00e5ff"
			ctx.fillRect(ix + z1, iy, f2, ih)
			ctx.fillStyle = "rgba(255,255,255,0.28)"
			ctx.fillRect(ix + z1, iy, f2, ih * 0.35)
		if crit:
			var f3 = minf(1, float(battery - BATT_CRIT) / (bMax - BATT_CRIT)) * (iw - z2)
			ctx.fillStyle = "#ff4b2b"
			ctx.fillRect(ix + z2, iy, f3, ih)
	# crisp zone divider ticks at 100 % and 120 %
	ctx.fillStyle = "rgba(255,255,255,0.92)"
	ctx.fillRect(ix + z1 - 0.8, iy, 1.6, ih)
	ctx.fillRect(ix + z2 - 0.8, iy, 1.6, ih)
	ctx.restore()

	var bCol = ("#ffd23f" if sin(time * 14) > 0 else "#ff4b2b") if crit else ("#5cf7ff" if over else "rgba(255,255,255,0.85)")
	ctx.strokeStyle = bCol; ctx.lineWidth = maxf(1.6, (2.1 if over else 1.8) * s); rr(bx, by, bw, bh, 5); ctx.stroke()
	ctx.fillStyle = bCol; rr(bx + bw + 1, by + bh * 0.28, nubW, bh * 0.44, 1.5); ctx.fill()

	var fs = maxf(13, 14.5 * s)
	if crit: text("🔥 PŘEBITÍ " + str(pct) + " %", bx + bw / 2.0, by + bh / 2.0 + 0.5, fs, "#fff4d6")
	elif over: text("⚡ OVERCHARGE " + str(pct) + " %", bx + bw / 2.0, by + bh / 2.0 + 0.5, fs, "#e8ffff")
	else: text("Baterie " + str(pct) + " %", bx + bw / 2.0, by + bh / 2.0 + 0.5, fs, "#ffd0c8" if low else "#fff")
	return {"bx": bx, "by": by, "bw": bw, "bh": bh}

func drawHUDInner():
	var s = ui()
	var batt = drawBatteryBar(s)
	var lx = batt.bx
	var row2Y = maxf(60, batt.by + batt.bh + 22 * s)

	# left column below battery: Skóre, Lajky, optional Helma (labels stay fixed on the left)
	text("Skóre: " + js_str(score), lx, row2Y, 26 * s, "#fff", "left")
	var ly = row2Y + 30 * s; var hr = 10 * s
	ctx.save()
	heartPath(lx + hr, ly, hr * 0.95); ctx.fillStyle = "#ff4f8b"; ctx.fill()
	ctx.restore()
	text("Lajky: " + js_str(likeCount), lx + hr * 2 + 7 * s, ly, 22 * s, "#ffd0e4", "left")
	var items = []
	if save.shields > 0: items.append("Helma ×" + js_str(save.shields))
	if save.coolants > 0: items.append("Patrona ×" + js_str(save.coolants))
	if items.size(): text(" · ".join(PackedStringArray(items)), lx, row2Y + 56 * s, 19 * s, "#9fe8ff", "left")

	# right column below #btnPause: mechanical odometer (odometer.js) + optional jump combo badge directly underneath
	w3DistPill()   # distance travelled
	if state == STATE.PLAY and jumpCombo > 0 and jumpComboT > 0:
		var og = odoGeom()
		var bw = maxf(og.fw + og.uw, 96 * s); var bh = 28 * s
		var bx = W - 10 - bw; var by = og.y + og.fh + 6 * s
		var maxC = jumpCombo >= JUMP_COMBO_MAX
		ctx.fillStyle = "rgba(55,34,4,0.72)" if maxC else "rgba(0,0,0,0.52)"
		rr(bx, by, bw, bh, 5 * s); ctx.fill()
		ctx.strokeStyle = "#ffe97d" if maxC else "rgba(255,227,106,0.82)"
		ctx.lineWidth = (1.8 if maxC else 1.3) * s
		rr(bx, by, bw, bh, 5 * s); ctx.stroke()
		text("Skoky ×" + js_str(jumpCombo), bx + bw / 2.0, by + bh * 0.40, 15.5 * s, "#fff4a3" if maxC else "#ffe36a")
		# thin countdown bar along the bottom of the badge
		var px = bx + 5 * s; var py = by + bh - 6 * s; var pw = bw - 10 * s; var ph = 3.2 * s
		ctx.fillStyle = "rgba(255,255,255,0.18)"; rr(px, py, pw, ph, ph / 2.0); ctx.fill()
		ctx.fillStyle = "#ffae24" if maxC else "#ffe36a"
		rr(px, py, maxf(2, pw * minf(1, float(jumpComboT) / jumpComboDur())), ph, ph / 2.0); ctx.fill()

	# buff/debuff bars: positioned halfway between top HUD and the old 1/3-height spot so 2-3 bars stay clear of the road
	if state == STATE.PLAY:
		var row = 0
		if turboDist > 0:
			debuffBar("TURBO START", "#80f4ff", "#0099cc", "#38f6ff", turboDist, TURBO_DIST, row, null, " m"); row += 1
		if viralT > 0:
			debuffBar("VIRÁL", "#ff9ae0", "#d91b7a", "#ff5eb8", viralT, viralDur(), row, "magnet"); row += 1
		if drunkT > 0:
			debuffBar("Opilost", "#e0b3ff", "#8e44d6", "#f0a23a", drunkT, drunkDur(), row); row += 1
		if brocT > 0:
			debuffBar("Brokolice", "#b6f29a", "#2f7f2a", "#9be15d", brocT, BROC_T, row); row += 1
		if slipT > 0:
			if slipBanana: debuffBar("Banánová slupka klouže!", "#ffe36a", "#5c4b14", "#f2c94c", slipT, oilDur(), row)
			else: debuffBar("Olej – klouže to", "#9fd3ff", "#1f3b5c", "#6fc3ff", slipT, oilDur(), row)
			row += 1
func debuffBar(label, labelCol, c0, c1, tLeft, tFull, row, icon = null, unit = null):
	var s = ui(); var dw = W * 0.8; var dh = maxf(24, minf(40, dw * 0.045))
	var bh = maxf(24, js_round(24 * s)); var by = maxf(10, 26 - bh / 2.0)
	var row2Y = maxf(60, by + bh + 22 * s)
	var hasItems = save.shields > 0 or save.coolants > 0
	var hudBottom = row2Y + (66 if hasItems else 42) * s # clears Lajky / Helma / Patrona on the left and odometer on the right
	var refTop = 121.1 * s # approved mobile reference height
	var oldDy = H / 3.0 - 2 * dh - safeTop
	var baseDy = maxf(hudBottom + dh * 1.15, (refTop + oldDy) / 2.0)
	var dx = (W - dw) / 2.0; var dy = baseDy + row * dh * 2.15
	var dk = dh / 16.0 # scale of radii and insets relative to the original 16 px bar
	if icon == "magnet":
		var isz = dh * 1.15
		ctx.font = "700 " + js_str(dh * 0.75) + "px " + FONT
		var tw = ctx.measureText(label).width
		ctx.drawImage(magnetSprite(), W / 2.0 - tw / 2.0 - isz * 0.92, dy - dh * 0.55 - isz * 0.52, isz, isz)
		text(label, W / 2.0 + isz * 0.25, dy - dh * 0.55, dh * 0.75, labelCol, "center")
	else:
		text(label, W / 2.0, dy - dh * 0.55, dh * 0.75, labelCol, "center")
	ctx.fillStyle = "rgba(0,0,0,0.45)"; rr(dx - 2, dy - 2, dw + 4, dh + 4, 5 * dk); ctx.fill()
	ctx.strokeStyle = "rgba(255,255,255,0.8)"; ctx.lineWidth = minf(3, 1.5 * dk); rr(dx, dy, dw, dh, 4 * dk); ctx.stroke()
	var g = ctx.createLinearGradient(dx, 0, dx + dw, 0)
	g.addColorStop(0, c0); g.addColorStop(1, c1)
	ctx.fillStyle = g
	rr(dx + 2 * dk, dy + 2 * dk, maxf(2, (dw - 4 * dk) * minf(1, float(tLeft) / tFull)), dh - 4 * dk, 2 * dk); ctx.fill()
	var valTxt = (str(int(ceil(tLeft))) + " m") if unit == " m" else (to_fixed(tLeft, 1).replace(".", ",") + " s")
	text(valTxt, W / 2.0, dy + dh / 2.0 + 0.5, dh * 0.58, "#fff")

# Overcharge radial speed lines: precomputed ray table (zero per-frame allocations, 2 batched strokes, center stays clear)
var SPEED_RAYS = []

func drawSpeedLines():
	if overK <= 0.01 or state != STATE.PLAY: return
	var crit = battery > BATT_CRIT
	var vpX_ = W / 2.0; var vpY = horizonY
	var spd = 2.6 if crit else 1.9
	ctx.save()
	ctx.lineCap = "round"
	for pass_ in 2:
		ctx.beginPath()
		for i in SPEED_RAYS.size():
			var r = SPEED_RAYS[i]
			if r["pass"] != pass_: continue
			var tx = (W - vpX_) / r.cx if r.cx > 0 else (-vpX_ / r.cx if r.cx < 0 else 1e9)
			var ty = (H - vpY) / r.cy if r.cy > 0 else (-vpY / r.cy if r.cy < 0 else 1e9)
			var rMax = minf(tx, ty)
			var u = fmod(time * spd * r.sp + r.ph, 1.0)
			var r0 = (0.48 + 0.50 * u * u) * rMax   # starts well outside the central road/rider zone
			var r1 = r0 + r.len * (0.60 + 0.70 * u) * rMax
			ctx.moveTo(vpX_ + r.cx * r0, vpY + r.cy * r0)
			ctx.lineTo(vpX_ + r.cx * r1, vpY + r.cy * r1)
		if pass_ == 0:
			ctx.strokeStyle = "#ffffff"
			ctx.globalAlpha = overK * (0.56 if crit else 0.46)
			ctx.lineWidth = 2.5 if crit else 2.1
		else:
			ctx.strokeStyle = "#ff9a3c" if crit else "#4ef2ff"
			ctx.globalAlpha = overK * (0.72 if crit else 0.58)
			ctx.lineWidth = 3.2 if crit else 2.6
		ctx.stroke()
	ctx.restore()

func render2D():   # the 2D street renderer of the HTML version (unused since the 3D scene; see render() in the w3d section)
	curveFrame() # curving street: offset table for this frame (curve.js)
	camLat = player.x * follow # narrow screens: the camera follows the rider sideways (player.x is eased)
	Ctx2D.set_world_params(Vector4(vpX, horizonY, scaleX * F_PROJ, f * F_PROJ), Vector4(camLat, camH, K_CAM, NEAR), CV.on, PackedFloat32Array(CV.c))   # PORT: camera of the GPU-projected world meshes
	ctx.save()
	if shake > 0 and state == STATE.OVER:
		ctx.translate((rnd() - 0.5) * 12 * shake, (rnd() - 0.5) * 12 * shake)
	if drunkK > 0 and state == STATE.PLAY:
		ctx.translate(sin(time * 2.2) * 3 * ui() * drunkK, sin(time * 1.7) * 1.2 * ui() * drunkK)
	drawBackground()
	if menuK > 0.002: ctx.translate(0, -H * 0.1 * menuK) # menu: lift the street so the rider stands above the buttons
	drawGround()
	drawCurbs()
	drawCity()
	hzAfterCity() # horizon hook: haze over the end of the street

	# objects far-to-near
	var list = []
	for o in obstacles: list.append({"z": o.z, "kind": 0, "o": o})
	for c in likes: list.append({"z": c.z, "kind": 1, "o": c})
	for e in energies: list.append({"z": e.z, "kind": 3, "o": e})
	for it in sidewalkItems(-3, DRAW_DIST + 10): list.append({"z": it.z, "kind": 4, "o": it})
	if CV.on or CV.armed:
		for it in cvSignItems(-3, DRAW_DIST + 10): list.append({"z": it.z, "kind": 6, "o": it})   # blind bends: warning sign + chevron boards (curve.js)
	for o in mkOverhead(-8, DRAW_DIST + 10): list.append({"z": o.z, "kind": 5, "o": o})   # market: entrance gate / bunting over the road
	xsSignalItems(list)   # intersection traffic lights, depth-sorted with likes, lamps, trees, cars
	list.append({"z": 0, "kind": 2})
	# PORT: list.sort((a, b) => b.z - a.z) is stable in JS; sort an index list with an insertion-order tiebreak
	var ord = range(list.size())
	ord.sort_custom(func(a, b): return list[a].z > list[b].z or (list[a].z == list[b].z and a < b))
	for oi in ord:
		var it = list[oi]
		var o = it.get("o")
		if it.kind == 0: cvClip(o.x, o.z, 1.6, func(): drawObstacle(o))          # cvClip: houses on the inside of a bend hide what is around the corner
		elif it.kind == 1: cvClip(o.x, o.z, 1.0, func(): drawLike(o))
		elif it.kind == 3: cvClip(o.x, o.z, 1.0, func(): drawEnergy(o))
		elif it.kind == 4: cvClip(o.x, o.z, 1.0, func(): drawSidewalkItem(o))
		elif it.kind == 5: drawMkOverhead(o)
		elif it.kind == 6: cvClip(o.x, o.z, 0.9, func(): cvDrawSign(o))
		elif it.kind == 7: xsDrawSignal(it)
		else:
			if overK > 0 and state == STATE.PLAY:
				var crit = battery > BATT_CRIT
				var pu = scaleX * persp(0)
				var ax = sx(player.x, 0); var ay = projY(0, 0.92 + player.jumpY)
				var pulse = sin(time * 12) if crit else sin(time * 10)
				var ar = (1.46 if crit else 1.38) * pu * (1 + (0.11 if crit else 0.05) * pulse)
				ctx.save()
				ctx.globalAlpha = overK * ((0.72 + 0.26 * pulse) if crit else (0.76 + 0.14 * sin(time * 8)))
				ctx.drawImage(critAuraSprite() if crit else overAuraSprite(), ax - ar, ay - ar, 2 * ar, 2 * ar)
				ctx.restore()
			if viralK > 0 and state == STATE.PLAY:
				var pu2 = scaleX * persp(0)
				var ax2 = sx(player.x, 0); var ay2 = projY(0, 0.92 + player.jumpY)
				var ar2 = 1.48 * pu2 * (1 + 0.06 * sin(time * 7))
				ctx.save()
				ctx.globalAlpha = viralK * (0.82 + 0.14 * sin(time * 5))
				ctx.drawImage(viralAuraSprite(), ax2 - ar2, ay2 - ar2, 2 * ar2, 2 * ar2)
				ctx.restore()
			if invulnT > 0 and int(floor(time * 14)) % 2 != 0: ctx.globalAlpha = 0.35 # blink while the helmet protects
			drawPlayer()
			ctx.globalAlpha = 1
	drawParticles()
	if state == STATE.PLAY: drawCarWarnings()
	for ft in floats:
		var x = sx(ft.x, 0); var y = projY(0, 0) - 1.75 * scaleX * persp(0) - (0.9 - ft.life) * 50 * ui()
		ctx.globalAlpha = minf(1, ft.life * 2)
		text(ft.text, x, y, 26 * ui(), ft.get("col") if ft.get("col") else "#c8ff4d")
	ctx.globalAlpha = 1
	ctx.restore()


	if drunkK > 0 and (state == STATE.PLAY or state == STATE.OVER):
		ctx.fillStyle = "rgba(150,70,200," + to_fixed(0.10 * drunkK, 3) + ")"
		ctx.fillRect(-20, -20, W + 40, H + 40)
		var vg = ctx.createRadialGradient(W / 2.0, H / 2.0, minf(W, H) * 0.35, W / 2.0, H / 2.0, maxf(W, H) * 0.7)
		vg.addColorStop(0, "rgba(255,170,60,0)"); vg.addColorStop(1, "rgba(120,40,160," + to_fixed(0.28 * drunkK, 3) + ")")
		ctx.fillStyle = vg; ctx.fillRect(-20, -20, W + 40, H + 40)
	if brocK > 0 and (state == STATE.PLAY or state == STATE.OVER):   # broccoli: green tint + green vignette
		ctx.fillStyle = "rgba(70,170,50," + to_fixed(0.10 * brocK, 3) + ")"
		ctx.fillRect(-20, -20, W + 40, H + 40)
		var vg2 = ctx.createRadialGradient(W / 2.0, H / 2.0, minf(W, H) * 0.35, W / 2.0, H / 2.0, maxf(W, H) * 0.7)
		vg2.addColorStop(0, "rgba(160,230,90,0)"); vg2.addColorStop(1, "rgba(30,110,30," + to_fixed(0.28 * brocK, 3) + ")")
		ctx.fillStyle = vg2; ctx.fillRect(-20, -20, W + 40, H + 40)
	drawSpeedLines()
	if state != STATE.START: drawHUD()
	if state == STATE.PLAY and countdown > 0:
		var n = maxi(1, int(ceil(countdown / 0.5))); var k = fmod(countdown / 0.5, 1.0)
		text(str(n), W / 2.0, H * 0.4, (90 + 40 * k) * ui(), "#ffd23f")

func _init_hud():
	# SPEED_RAYS (JS IIFE):
	# 22 rays radiating from the vanishing point, denser along left/right/lower peripheral edges; central road+rider cone stays clear
	var angles = [
		-2.75, -2.35, -1.95, -1.18, -0.78, -0.38,     # upper sky & upper corners
		-0.12, 0.14, 0.36, 0.56, 0.74, 0.90, 1.06, 1.18, # right facades & lower-right edge
		1.96, 2.08, 2.24, 2.40, 2.58, 2.78, 3.00, 3.26   # left facades & lower-left edge
	]
	SPEED_RAYS = []
	for i in angles.size():
		var ang = angles[i]
		var h = sin(i * 12.9898 + 78.233) * 43758.5453
		SPEED_RAYS.append({
			"cx": cos(ang), "cy": sin(ang),
			"ph": h - floor(h),
			"sp": 0.85 + ((i * 7) % 11) * 0.05,
			"len": 0.26 + ((i * 5) % 9) * 0.028,
			"pass": i & 1
		})


# ===================== odometer.js =====================

# ---------- Odometer under "Lajky": a mechanical car-style drum counter of the driven metres ----------
# Scale: 1 world unit = 1 m (the rider is ~1.75 u tall, a lane is 1.4 u; speed 9-26 u/s = 32-94 km/h), so the odometer shows
# Math.floor(distance) - the same metres that make up the base of the score. 5 wheels = 00000-99999 m, then it wraps like a real one.
# Drawing is 7 drawImage calls per frame: the bezel / window / "m" label, one slice of a pre-rendered digit strip per wheel and the
# cylinder shading over all wheels. All three sprites are baked once per screen size (bake.js, pre-warmed in the menu).
const ODO_N = 5          # number of digit wheels
const ODO_ROLL = 0.35    # the units wheel rolls into the next digit during the last 35 % of each metre; a carry rides on that roll
var ODO_INK = {"w": ["#17191d", "#f1efe6"], "r": ["#a8231b", "#fff6ee"]}   # [drum, digit]: white-on-black wheels, white-on-red last one

func odoGeom():
	var s = ui()
	var cw = 15.5 * s; var ch = 23 * s; var gap = 1.7 * s; var pad = 3.6 * s
	var ww = ODO_N * cw + (ODO_N - 1) * gap
	var fw = ww + 2 * pad; var fh = ch + 2 * pad; var uw = 20 * s
	var bh = maxf(24, js_round(24 * s))
	var by = maxf(10, 26 - bh / 2.0)
	var row2Y = maxf(60, by + bh + 22 * s)
	# right-aligned flush with #btnPause (right: 10 px), level with the Skóre row on the left
	return {"s": s, "cw": cw, "ch": ch, "gap": gap, "pad": pad, "ww": ww, "fw": fw, "fh": fh, "x": W - 10 - (fw + uw), "y": row2Y - fh / 2.0, "uw": uw, "key": to_fixed(s, 3)}

# wheel positions (0..10, fractional = between two digits), index 0 = units. A higher wheel turns only while every lower one goes 9 -> 0.
func odoPositions(d):
	var m = maxf(0, d); var n = floor(m); var f = m - n
	var r = (f - (1 - ODO_ROLL)) / ODO_ROLL if f > 1 - ODO_ROLL else 0.0
	var carry = r * r * (3 - 2 * r)   # smoothstep: the drum starts and settles softly
	var pos = []
	var v = int(n)
	for i in ODO_N:
		var dg = v % 10
		pos.append(dg + carry)
		if dg != 9: carry = 0.0
		v = int(floor(v / 10.0))
	return pos

func odoFrameLive(g):
	var s = g.s; var r = 4.5 * s
	ctx.fillStyle = "rgba(0,0,0,0.45)"; rr(-0.5 * s, 1.6 * s, g.fw + s, g.fh + s, r); ctx.fill()          # drop shadow
	var gr = ctx.createLinearGradient(0, 0, 0, g.fh)                                                    # brushed metal bezel
	gr.addColorStop(0, "#a3a9b1"); gr.addColorStop(0.45, "#5a6068"); gr.addColorStop(1, "#25282d")
	ctx.fillStyle = gr; rr(0, 0, g.fw, g.fh, r); ctx.fill()
	ctx.strokeStyle = "rgba(255,255,255,0.35)"; ctx.lineWidth = 0.8 * s; rr(0.5 * s, 0.5 * s, g.fw - s, g.fh - s, r); ctx.stroke()
	var ip = g.pad * 0.5                                                                             # recessed inner lip
	gr = ctx.createLinearGradient(0, ip, 0, g.fh - ip)
	gr.addColorStop(0, "#08090b"); gr.addColorStop(1, "#3b3f46")
	ctx.fillStyle = gr; rr(ip, ip, g.fw - 2 * ip, g.fh - 2 * ip, r * 0.7); ctx.fill()
	ctx.fillStyle = "#040405"; rr(g.pad - 0.7 * s, g.pad - 0.7 * s, g.ww + 1.4 * s, g.ch + 1.4 * s, 1.6 * s); ctx.fill()   # drum window
	text("m", g.fw + 5 * s, g.fh / 2.0 + 0.5 * s, 17 * s, "#e9e6dc", "left")                              # unit label
func odoStripLive(g, ink):                                                                       # digits 0 1 ... 9 0 stacked
	var c = ODO_INK[ink]
	ctx.fillStyle = c[0]; ctx.fillRect(0, 0, g.cw, 11 * g.ch)
	ctx.font = "700 " + js_str(g.ch * 0.8) + "px " + FONT; ctx.textAlign = "center"; ctx.textBaseline = "middle"
	ctx.fillStyle = c[1]
	for i in 11: ctx.fillText(str(i % 10), g.cw / 2.0, (i + 0.54) * g.ch)
func odoShadeLive(g):                                                                            # curved-drum shading + glass glint
	var gr = ctx.createLinearGradient(0, 0, 0, g.ch)
	gr.addColorStop(0, "rgba(0,0,0,0.88)"); gr.addColorStop(0.2, "rgba(0,0,0,0.35)"); gr.addColorStop(0.36, "rgba(255,255,255,0.10)")
	gr.addColorStop(0.5, "rgba(0,0,0,0)"); gr.addColorStop(0.78, "rgba(0,0,0,0.3)"); gr.addColorStop(1, "rgba(0,0,0,0.9)")
	ctx.fillStyle = gr
	for i in ODO_N: ctx.fillRect(i * (g.cw + g.gap), 0, g.cw, g.ch)
	ctx.fillStyle = "rgba(255,255,255,0.07)"; ctx.fillRect(0, g.ch * 0.08, g.ww, g.ch * 0.22)
func odoSprites():
	var g = odoGeom(); var k = g.key; var m = 2 * g.s
	var fr = bakeGet("odo:f" + k)
	if not fr: fr = bakeCanvas("odo:f" + k, g.fw + g.uw + m, g.fh + 2 * m, DPR, -m, -m, func(): odoFrameLive(g))
	var w = bakeGet("odo:w" + k)
	if not w: w = bakeCanvas("odo:w" + k, g.cw, 11 * g.ch, DPR, 0, 0, func(): odoStripLive(g, "w"))
	var r = bakeGet("odo:r" + k)
	if not r: r = bakeCanvas("odo:r" + k, g.cw, 11 * g.ch, DPR, 0, 0, func(): odoStripLive(g, "r"))
	var sh = bakeGet("odo:s" + k)
	if not sh: sh = bakeCanvas("odo:s" + k, g.ww, g.ch, DPR, 0, 0, func(): odoShadeLive(g))
	return {"g": g, "fr": fr, "w": w, "r": r, "sh": sh}
func drawOdometer():
	var S = odoSprites(); var g = S.g
	if not S.fr or not S.w or not S.r or not S.sh: return
	ctx.drawImage(S.fr.cv, g.x + S.fr.ox, g.y + S.fr.oy, S.fr.w, S.fr.h)
	var pos = odoPositions(distance); var wx = g.x + g.pad; var wy = g.y + g.pad
	var sw = S.w.cv.width; var k = S.w.cv.height / (11 * g.ch)                                              # device px per unit of the strip
	for i in ODO_N:
		var spr = S.r if i == 0 else S.w; var p = pos[i]
		ctx.drawImage(spr.cv, 0, p * g.ch * k, sw, g.ch * k, wx + (ODO_N - 1 - i) * (g.cw + g.gap), wy, g.cw, g.ch)
	ctx.drawImage(S.sh.cv, wx, wy, g.ww, g.ch)


# ===================== w3d: the 3D street (models of PopRide_CZ) =====================
# The game logic above is unchanged (lanes, rows, cars, battery ...). This section shows its state as a real 3D scene:
# road blocks, houses, ocean and the chase camera come from the PopRide prototype (models/*.glb), the objects of the logic
# (obstacles, likes, power banks, sidewalk lamps / palms) get one 3D node each and are moved every frame.
# Logic coordinates -> metres: x through X3() (road lanes at -3 / 0 / 3 m, sidewalk lanes at +-5.6 m), z * W3_SZ, y * W3_SY.

const W3_SZ = 1.5
const W3_SY = 1.15
const W3_SKINS = ["Koral", "Meta", "Citron", "Ocean", "Broskev", "Limetka"]
const W3_SKIN_NAMES = ["Korál", "Máta", "Citron", "Oceán", "Broskev", "Limetka"]
const W3_SKIN_COST = [0, 650, 750, 850, 950, 1100]
var w3root = null
var w3cam = null
var w3player = null
var w3scooter = null
var w3skinShown = -1
var w3blocks = []
var w3live = []          # [node] of every object node; a node not touched in a frame is freed
var w3frame = 0
var w3sw = {}            # sidewalk furniture: key -> node
var w3mats = {}
var w3packed = {}
var w3tex = {}
var w3heartMesh = null
var w3prevX = 0.0
var w3lean = 0.0
var w3crashT = 0.0
var w3dt = 0.016

func X3(x):
	var a = absf(x)
	if a <= LANE_W:
		return x * 3.0 / LANE_W
	return signf(x) * (3.0 + (a - LANE_W) * (2.6 / (SIDE_X - LANE_W)))
func w3pos(x, y, z):
	return Vector3(X3(x), y * W3_SY, -z * W3_SZ)
# screen position (canvas units) of a logic point; used by the 2D overlays (floating texts, warnings, particles)
func w3screen(x, y, z):
	return w3cam.unproject_position(w3pos(x, y, z))
func w3sx(x, z):
	return w3screen(x, 0.0, z).x

func w3Model(name_):
	if not w3packed.has(name_):
		w3packed[name_] = load("res://models/" + name_ + ".glb")
	return w3packed[name_].instantiate()
func w3Mat(col, emit = 0.0):
	var key = str(col) + "/" + str(emit)
	if not w3mats.has(key):
		var m = StandardMaterial3D.new()
		m.albedo_color = Color(col)
		m.roughness = 0.9
		if emit > 0.0:
			m.emission_enabled = true
			m.emission = Color(col)
			m.emission_energy_multiplier = emit
		w3mats[key] = m
	return w3mats[key]
func w3Prim(mesh, col, pos, parent, emit = 0.0):
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = w3Mat(col, emit)
	mi.position = pos
	parent.add_child(mi)
	return mi
func w3Box(sx_, sy_, sz_):
	var b = BoxMesh.new()
	b.size = Vector3(sx_, sy_, sz_)
	return b
func w3Cyl(rTop, rBot, h, seg = 12):
	var c = CylinderMesh.new()
	c.top_radius = rTop; c.bottom_radius = rBot; c.height = h; c.radial_segments = seg; c.rings = 1
	return c
func w3Ball(r, seg = 12):
	var s = SphereMesh.new()
	s.radius = r; s.height = r * 2.0; s.radial_segments = seg; s.rings = int(seg / 2.0)
	return s

# billboard sprite standing on the ground: img (Texture2D), figure height in metres, footY = image row of the feet
func w3Sprite(tex, heightM, figPx, footY):
	var s = Sprite3D.new()
	s.texture = tex
	s.pixel_size = heightM / float(figPx)
	s.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	s.shaded = false
	s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	s.offset = Vector2(0, footY - tex.get_height() / 2.0)
	return s
# woman: body + waving arm layers merged into one texture
func w3WomanTex(k):
	var key = "woman" + str(k)
	if not w3tex.has(key):
		var body = load_img("assets/woman" + str(k) + "Body.png").get_image()
		var arm = load_img("assets/woman" + str(k) + "Arm.png").get_image()
		if body.is_compressed(): body.decompress()
		if arm.is_compressed(): arm.decompress()
		body.clear_mipmaps(); arm.clear_mipmaps()
		body.convert(Image.FORMAT_RGBA8); arm.convert(Image.FORMAT_RGBA8)
		body.blend_rect(arm, Rect2i(0, 0, arm.get_width(), arm.get_height()), Vector2i(0, 0))
		body.generate_mipmaps()
		w3tex[key] = ImageTexture.create_from_image(body)
	return w3tex[key]

# extruded heart (the "like" pick-up)
func w3Heart():
	if w3heartMesh != null:
		return w3heartMesh
	var pts = PackedVector2Array()
	var n = 28
	for i in n:
		var t = TAU * i / float(n)
		var s3 = sin(t)
		pts.append(Vector2(16.0 * s3 * s3 * s3, 13.0 * cos(t) - 5.0 * cos(2 * t) - 2.0 * cos(3 * t) - cos(4 * t)) * (0.36 / 17.0))
	var tri = Geometry2D.triangulate_polygon(pts)
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var d = 0.09
	for sgn in [1.0, -1.0]:
		var k = 0
		while k < tri.size():
			var a = pts[tri[k]]; var b = pts[tri[k + 1]]; var c = pts[tri[k + 2]]
			if sgn > 0:
				st.add_vertex(Vector3(a.x, a.y, d)); st.add_vertex(Vector3(c.x, c.y, d)); st.add_vertex(Vector3(b.x, b.y, d))
			else:
				st.add_vertex(Vector3(a.x, a.y, -d)); st.add_vertex(Vector3(b.x, b.y, -d)); st.add_vertex(Vector3(c.x, c.y, -d))
			k += 3
	for i in n:
		var a = pts[i]; var b = pts[(i + 1) % n]
		st.add_vertex(Vector3(a.x, a.y, d)); st.add_vertex(Vector3(a.x, a.y, -d)); st.add_vertex(Vector3(b.x, b.y, -d))
		st.add_vertex(Vector3(a.x, a.y, d)); st.add_vertex(Vector3(b.x, b.y, -d)); st.add_vertex(Vector3(b.x, b.y, d))
	st.generate_normals()
	w3heartMesh = st.commit()
	# make sure the faces point outwards whatever the winding of the outline is
	var m = StandardMaterial3D.new()
	m.albedo_color = Color("#ff4f8b")
	m.roughness = 0.5
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.emission_enabled = true
	m.emission = Color("#ff2f7a")
	m.emission_energy_multiplier = 0.35
	w3heartMesh.surface_set_material(0, m)
	return w3heartMesh

func _init_w3d():
	w3root = Node3D.new()
	w3root.name = "World3D"
	add_child(w3root)
	move_child(w3root, 0)
	w3cam = Camera3D.new()
	w3root.add_child(w3cam)
	var e = Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("73cdfd")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.WHITE
	e.ambient_light_energy = 0.72
	e.fog_enabled = true
	e.fog_light_color = Color("bdeaff")
	e.fog_density = 0.009
	w3cam.environment = e
	w3cam.far = 220.0
	w3cam.current = true
	var sun = DirectionalLight3D.new()
	w3root.add_child(sun)
	sun.rotation_degrees = Vector3(-48, -34, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.25
	sun.directional_shadow_max_distance = 70.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if OS.has_feature("mobile") else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	w3player = Node3D.new()
	w3root.add_child(w3player)
	w3player.add_child(w3Model("Jezdec"))
	var world = Node3D.new()
	w3root.add_child(world)
	var kinds = ["Hotel", "Kavarna", "Byty", "Dum"]
	for i in 12:
		var blok = w3Model("Silnice")
		world.add_child(blok)
		for j in [-3, 3]:
			var dum = w3Model(kinds[(i + (1 if j > 0 else 0)) % 4])
			blok.add_child(dum)
			dum.position = Vector3(9.5, 0, j)
			dum.rotation.y = -PI / 2.0
			dum.scale.y = 1.0 + 0.21 * (i % 3)
		# a palm on the beach side, outside the lanes (decoration only)
		if i % 2 == 0:
			var palm = w3Model("Palma")
			blok.add_child(palm)
			palm.position = Vector3(-7.4, -0.3, 1.5)
			palm.rotation.y = i * 1.3
		w3blocks.append(blok)
	# beach strip + ocean on the left
	var sand = w3Prim(w3Box(6.0, 0.2, 400.0), "#ffe9b8", Vector3(-9.4, -0.16, -60.0), w3root)
	sand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sea = w3Prim(w3Box(300.0, 0.2, 400.0), "#13bdd4", Vector3(-162.0, -0.45, -60.0), w3root)
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# ground behind the houses on the right
	var back = w3Prim(w3Box(200.0, 0.2, 400.0), "#e9dccb", Vector3(106.0, -0.2, -60.0), w3root)
	back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func w3Track(n):
	w3root.add_child(n)
	n.set_meta("seen", w3frame)
	w3live.append(n)
	return n

func w3MakeObstacle(o):
	var t = o.type
	var n = null
	if t == "ambulance" or t == "suv":
		n = w3Model(["Auto", "Taxi", "Mini"][int(floor(o.get("ph", 0.0) * 7.0)) % 3])
		if o.get("dir", -1) < 0:
			n.rotation.y = PI          # oncoming: its front faces the rider
	elif t == "drunk":
		n = w3Model("Zataras")          # low barrier across the lane: jump over it
	elif t == "pothole":
		n = Node3D.new()
		var disc = w3Prim(w3Cyl(0.85, 0.85, 0.03, 14), "#2a2940", Vector3(0, 0.02, 0), n)
		disc.scale = Vector3(1.0, 1.0, 0.75)
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for cx in [-1.05, 1.05]:
			var cone = w3Model("Kuzel")
			n.add_child(cone)
			cone.position = Vector3(cx, 0, 0.9)
			cone.scale = Vector3.ONE * 0.6
	elif t == "oil":
		n = Node3D.new()
		var blob = w3Prim(w3Cyl(0.95, 0.95, 0.012, 16), "#2e2147", Vector3(0, 0.012, 0), n)
		blob.scale = Vector3(1.0, 1.0, 1.5)
		blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var shine = w3Prim(w3Cyl(0.3, 0.3, 0.012, 10), "#6b55a8", Vector3(-0.3, 0.02, -0.5), n)
		shine.scale = Vector3(1.0, 1.0, 1.6)
		shine.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif t == "woman" or t == "womanDog":
		n = Node3D.new()
		var k = int(o.get("spr", 0))
		if k < 1 or k > 3:
			k = 1 + int(floor(o.get("seed", 0.0))) % 3
		var tex = w3WomanTex(k)
		var spr = w3Sprite(tex, 1.95, 400, 429)
		n.add_child(spr)
		if t == "womanDog":
			spr.position.x = -0.45
			var dog = Node3D.new()
			n.add_child(dog)
			dog.position = Vector3(0.65, 0, 0.1)
			var dc = ["#b5793f", "#f2efe6", "#4a3a2e"][int(o.get("dog", 0)) % 3]
			w3Prim(w3Box(0.3, 0.3, 0.7), dc, Vector3(0, 0.42, 0), dog)
			w3Prim(w3Ball(0.2, 8), dc, Vector3(0, 0.66, 0.42), dog)
			for lx in [-0.1, 0.1]:
				for lz in [-0.25, 0.25]:
					w3Prim(w3Box(0.09, 0.3, 0.09), dc, Vector3(lx, 0.15, lz), dog)
			w3Prim(w3Box(0.06, 0.06, 0.25), dc, Vector3(0, 0.6, -0.42), dog)
	elif t == "bottle":
		var names = ["bottleWine", "bottleBeer", "bottleWhiskey", "bottleVodka"]
		var tex = load_img("assets/" + names[int(o.get("variant", 0)) % 4] + ".png")
		n = w3Sprite(tex, 1.35, tex.get_height(), tex.get_height() - 2)
	elif t == "bin":
		n = Node3D.new()
		w3Prim(w3Cyl(0.42, 0.34, 1.05, 10), "#19b8a6", Vector3(0, 0.53, 0), n)
		w3Prim(w3Cyl(0.46, 0.46, 0.12, 10), "#0f8f82", Vector3(0, 1.1, 0), n)
	else:
		n = Node3D.new()
		w3Prim(w3Box(0.9, 1.0, 0.9), "#ff8a5c", Vector3(0, 0.5, 0), n)
	return n

func w3MakeSidewalk(it):
	var n = null
	if it.type == "tree":
		n = w3Model("Palma")
		n.rotation.y = it.seed * 1.7
		n.scale = Vector3.ONE * 0.85
	else:
		n = Node3D.new()
		var inward = -1.0 if it.x > 0 else 1.0
		w3Prim(w3Cyl(0.06, 0.09, 4.2, 8), "#3a3f5c", Vector3(0, 2.1, 0), n)
		w3Prim(w3Box(1.3, 0.09, 0.09), "#3a3f5c", Vector3(inward * 0.6, 4.2, 0), n)
		w3Prim(w3Ball(0.2, 8), "#fff4c8", Vector3(inward * 1.2, 4.08, 0), n, 1.2)
		w3Prim(w3Cyl(0.16, 0.2, 0.3, 8), "#2b2f47", Vector3(0, 0.15, 0), n)
	return n

func w3Sync():
	var dt = w3dt
	w3frame += 1
	var d3 = distance * W3_SZ
	for i in w3blocks.size():
		w3blocks[i].position.z = fposmod(12.0 - 12.0 * i + d3 + 126.0, 144.0) - 126.0
	# rider + scooter (the colour bought in the garage)
	var skin = clampi(int(save.get("skin", 0)), 0, W3_SKINS.size() - 1)
	if skin != w3skinShown:
		if w3scooter != null:
			w3scooter.queue_free()
		w3scooter = w3Model(W3_SKINS[skin])
		w3player.add_child(w3scooter)
		w3skinShown = skin
	var px = X3(player.x)
	var lean = clampf((px - w3prevX) / maxf(dt, 0.001) * -0.022, -0.38, 0.38)
	w3prevX = px
	w3lean += (lean - w3lean) * minf(1.0, dt * 12.0)
	var rz = w3lean
	if drunkK > 0 and state == STATE.PLAY:
		rz += sin(time * 2.2) * 0.1 * drunkK
	w3crashT = minf(1.0, w3crashT + dt * 2.6) if (state == STATE.OVER and shake >= 0 and overReason != "Došla baterie!") else 0.0
	var ck = 1.0 - (1.0 - w3crashT) * (1.0 - w3crashT)
	w3player.position = Vector3(px, player.jumpY * W3_SY + 0.12 * sin(ck * PI), -0.8 * ck)
	w3player.rotation = Vector3(-1.45 * ck, 2.38 * menuK, rz)
	w3player.visible = not (state == STATE.PLAY and invulnT > 0 and int(floor(time * 14)) % 2 != 0)
	# camera: chase view in play, close three-quarter view in the menu
	var cx = px * 0.82
	var k = menuK
	var cp = Vector3(cx, 2.51, 3.44).lerp(Vector3(0.35, 1.5, 3.9), k)
	var cl = Vector3(cx, 1.23, -3.6).lerp(Vector3(0, 0.95, 0), k)
	if shake > 0 and state == STATE.OVER:
		cp += Vector3(rnd() - 0.5, rnd() - 0.5, 0) * 0.3 * shake
	w3cam.position = cp
	w3cam.look_at(cl)
	# objects of the logic
	for o in obstacles:
		var n = o.get("_n3")
		if n == null or not is_instance_valid(n):
			n = w3Track(w3MakeObstacle(o))
			o["_n3"] = n
		n.set_meta("seen", w3frame)
		n.position = w3pos(o.x, 0.0, o.z)
		n.visible = not o.get("got", false)
	for c in likes:
		var n = c.get("_n3")
		if n == null or not is_instance_valid(n):
			n = MeshInstance3D.new()
			n.mesh = w3Heart()
			w3Track(n)
			c["_n3"] = n
		n.set_meta("seen", w3frame)
		var ly = c.fy if c.get("fly") else 0.8 + sin(c.t) * 0.06
		n.position = w3pos(c.x, ly, c.z)
		n.rotation.y = time * 2.6 + c.t
	for en in energies:
		var n = en.get("_n3")
		if n == null or not is_instance_valid(n):
			if en.get("helmet"):
				n = Node3D.new()
				w3Prim(w3Ball(0.36, 10), "#ff5a4d", Vector3.ZERO, n, 0.25)
				w3Prim(w3Box(0.12, 0.4, 0.74), "#ffffff", Vector3(0, 0.12, 0), n)
			elif en.get("viral"):
				n = Node3D.new()
				w3Prim(w3Ball(0.34, 10), "#b46bff", Vector3.ZERO, n, 0.8)
				w3Prim(w3Cyl(0.5, 0.5, 0.06, 12), "#ffd23f", Vector3.ZERO, n, 0.5)
			else:
				n = w3Model("Baterie")
				n.scale = Vector3.ONE * 1.25
			w3Track(n)
			en["_n3"] = n
		n.set_meta("seen", w3frame)
		n.position = w3pos(en.x, 0.85 + sin(en.t) * 0.06, en.z)
		n.rotation.y = time * 2.0 + en.t
	for it in sidewalkItems(-6, DRAW_DIST + 12):
		var key = int(round((distance + it.z - 3) / SW_PERIOD)) * 4 + (0 if it.type == "lamp" else 2) + (1 if it.side > 0 else 0)
		var n = w3sw.get(key)
		if n == null or not is_instance_valid(n):
			n = w3Track(w3MakeSidewalk(it))
			w3sw[key] = n
		n.set_meta("seen", w3frame)
		n.position = w3pos(it.x, 0.0, it.z)
	# free what the logic no longer has
	var j = 0
	while j < w3live.size():
		var n = w3live[j]
		if n.get_meta("seen") != w3frame:
			n.queue_free()
			w3live[j] = w3live[w3live.size() - 1]
			w3live.pop_back()
		else:
			j += 1
	if w3sw.size() > 80:
		for key in w3sw.keys():
			if not is_instance_valid(w3sw[key]) or w3sw[key].is_queued_for_deletion():
				w3sw.erase(key)

# 2D overlay: sparks / dust of the logic as small squares at their projected place
func w3Particles():
	for p in particles:
		var v = w3pos(p.x, p.y, maxf(-1.0, p.z))
		if w3cam.is_position_behind(v):
			continue
		var q = w3cam.unproject_position(v)
		ctx.globalAlpha = maxf(0.0, minf(1.0, p.life * 2.4))
		ctx.fillStyle = p.col
		var s = maxf(2.5, 26.0 / maxf(1.0, w3cam.position.distance_to(v)))
		ctx.fillRect(q.x - s, q.y - s, s * 2, s * 2)
	ctx.globalAlpha = 1

# distance pill of the HUD (replaces the mechanical odometer of the 2D version)
func w3DistPill():
	var og = odoGeom()
	var s = og.s
	var w = og.fw + og.uw
	var h = og.fh
	rr(og.x, og.y, w, h, h / 2.0)
	ctx.fillStyle = "#fff2df"; ctx.fill()
	ctx.lineWidth = maxf(1.5, 2 * s); ctx.strokeStyle = "rgba(36,29,92,0.25)"; ctx.stroke()
	ctx.font = "800 " + js_str(17 * s) + "px " + FONT
	ctx.textAlign = "center"; ctx.textBaseline = "middle"
	ctx.fillStyle = "#211949"
	ctx.fillText(js_str(int(floor(distance))) + " m", og.x + w / 2.0, og.y + h / 2.0 + 1)

# coins: the currency (save.likes). A run pays 1 coin per like and 1 per W3_COIN_M metres.
const W3_COIN_M = 25.0
var distCoinsBanked = 0
func runCoins():
	return int(likeCount) + int(floor(distance / W3_COIN_M))
func bankDistCoins():
	var c = int(floor(distance / W3_COIN_M))
	save.likes += c - distCoinsBanked
	distCoinsBanked = c
func buySkin(i):
	i = int(i)
	var owned = save.get("skins", [0])
	if owned.has(i) or owned.has(float(i)):
		save.skin = i
		persist()
		return true
	if save.likes < W3_SKIN_COST[i]:
		return false
	save.likes -= W3_SKIN_COST[i]
	owned.append(i)
	save.skins = owned
	save.skin = i
	persist()
	return true
func skinOwned(i):
	var owned = save.get("skins", [0])
	return owned.has(int(i)) or owned.has(float(i))

func render():
	camLat = 0.0
	w3Sync()
	ctx.save()
	w3Particles()
	if state == STATE.PLAY:
		drawCarWarnings()
	for ft in floats:
		var q = w3screen(ft.x, 1.75, 0.0)
		ctx.globalAlpha = minf(1, ft.life * 2)
		text(ft.text, q.x, q.y - (0.9 - ft.life) * 50 * ui(), 26 * ui(), ft.get("col") if ft.get("col") else "#c8ff4d")
	ctx.globalAlpha = 1
	ctx.restore()
	drawSpeedLines()
	if state != STATE.START:
		drawHUD()
	if state == STATE.PLAY and countdown > 0:
		var n = maxi(1, int(ceil(countdown / 0.5)))
		var k = fmod(countdown / 0.5, 1.0)
		text(str(n), W / 2.0, H * 0.4, (90 + 40 * k) * ui(), "#ffd23f")


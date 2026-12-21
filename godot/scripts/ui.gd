class_name GameUI
extends CanvasLayer

# ===================== menu.js + stats.js + index.html / style.css (menu & overlay UI) =====================
# Port of the HTML/CSS menu and overlay UI. Every node is built in code; sizes are the CSS px of style.css
# (stretch mode canvas_items, base size 390x844, so 1 Control unit ~ 1 CSS px).
# The game does: var u = GameUI.new(); u.game = self; add_child(u)
# and calls syncUI(), showOver(), sheetOpen(), closeSheet(), openSheet(kind) where the JS did.

var game = null

# palette of the design mockups: cream panels, navy ink, yellow primary, teal accents
const NAVY = Color("#241d5c")
const NAVY_HI = Color("#5d55ad")     # thin light edge of the navy icon buttons
const INK = NAVY
const CREAM = Color("#f6efe0")
const CREAM_HI = Color("#fffaf0")    # light rim of cream panels
const CREAM_E = Color("#cdbf9f")     # bottom edge of cream tiles
const ROW = Color("#fffaf0")
const ROW_BC = Color("#e7dcc3")
const SOFT = Color("#ece3cf")        # muted (off) controls
const SOFT_BC = Color("#d9cdb2")
const SOFT_E = Color("#c9bc9d")
const PALE = Color("#ffeaa6")        # reward chips
const PALE_BC = Color("#f2cb55")
const YEL = Color("#ffd23f")
const YEL_A = Color("#ffd83a")
const YEL_B = Color("#f6b400")
const YEL_BC = Color("#eea200")
const YEL_E = Color("#dd8500")
const TEAL = Color("#1fc8b4")
const TEAL_D = Color("#0b8f84")
const GREEN = Color("#4ccb52")
const HEART = Color("#f0336f")
const SHADE = Color(0.07, 0.05, 0.2, 0.3)
const PINK = Color("#ff3d8b")
const WHITE = Color(1, 1, 1)
const PAUSE_SZ = 44.0
const CENTER_W = 316.0
const UI_DIR = "res://assets/ui/"

# ---------- menu.js state ----------
var sheetKind = ""
var statsTab = "stats"
var resetArmed = false

# garage swatches, in the order of game.W3_SKIN_NAMES
const SKIN_COLORS = ["#ff6b5e", "#3fd0b0", "#ffd83a", "#2fa8e8", "#ffb38a", "#a6e04a"]
const SHOP_COST = [100, 250, 600, 1500, 3500]
var SHOP = [
	{"cat": "perm", "k": "batt", "name": "Výdrž baterie", "desc": "Baterie se vybíjí o 5 % pomaleji za každou úroveň (až −25 %)", "max": 5, "fixed": -1},
	{"cat": "perm", "k": "charge", "name": "Silnější powerbanka", "desc": "Každá powerbanka dobije o +4 % víc za úroveň (až 45 %)", "max": 5, "fixed": -1},
	{"cat": "perm", "k": "viral", "name": "Delší Virál", "desc": "Magnet na lajky trvá o +1,5 s déle za úroveň (až 15 s)", "max": 5, "fixed": -1},
	{"cat": "perm", "k": "cool", "name": "Chlazení baterie", "desc": "Posouvá limit vzplanutí o +3 % (až 145 %) a zmírňuje přehřívání", "max": 5, "fixed": -1},
	{"cat": "perm", "k": "jump", "name": "Řetězení skoků", "desc": "Delší kombo (+0,8 s / lvl) a vyšší základ za skok (+10 b / lvl)", "max": 5, "fixed": -1},
	{"cat": "perm", "k": "grip", "name": "Přilnavost kol", "desc": "Zkracuje klouzání na oleji a banánu o 12 % a zrychluje změnu pruhu", "max": 5, "fixed": -1},
	{"cat": "perm", "k": "sober", "name": "Střízlivá hlava", "desc": "Zkracuje dobu opilosti po lahvi o 1,2 s za úroveň (až na 4 s)", "max": 5, "fixed": -1},
	{"cat": "cons", "k": "shields", "name": "Helma", "desc": "Zachrání tě při jednom nárazu. Na jedno použití, max. 3 v zásobě", "max": 3, "fixed": 150},
	{"cat": "cons", "k": "coolants", "name": "Chladicí patrona", "desc": "Při přebití místo vzplanutí schladí baterii zpět na 90 %. Max. 3", "max": 3, "fixed": 150},
	{"cat": "cons", "k": "startViral", "name": "Startovní Virál", "desc": "Spustí magnet na lajky hned od prvního metru další jízdy. Max. 3", "max": 3, "fixed": 120},
	{"cat": "cons", "k": "turbo", "name": "Turbo start", "desc": "Prvních 150 m letíš nezranitelný v Overcharge přes rozjezd. Max. 3", "max": 3, "fixed": 200}
]

# ---------- stats.js ----------
var STATS_HIGHLIGHTS = [
	{"k": "runs", "ic": "🛴", "label": "Odehrané jízdy", "unit": ""},
	{"k": "totalDist", "ic": "🛣️", "label": "Celkem ujeto", "unit": " m"},
	{"k": "bestDist", "ic": "🏆", "label": "Nejdelší jízda", "unit": " m"},
	{"k": "totalLikes", "ic": "❤️", "label": "Celkem lajků", "unit": ""}
]
var STATS_ROWS = [
	{"k": "drunksJumped", "ic": "🤸", "label": "Přeskočení opilci"},
	{"k": "bananasHit", "ic": "🍌", "label": "Přejeté banánové slupky"},
	{"k": "oilsHit", "ic": "🛢️", "label": "Přejeté olejové skvrny"},
	{"k": "broccoliEaten", "ic": "🥦", "label": "Snědené brokolice"},
	{"k": "alcoholHit", "ic": "🍺", "label": "Vypitý alkohol"},
	{"k": "batteries", "ic": "🔋", "label": "Sebrané baterky"},
	{"k": "helmets", "ic": "⛑️", "label": "Sebrané helmy"},
	{"k": "helmetSaves", "ic": "🛡️", "label": "Záchrany helmou"},
	{"k": "revives", "ic": "📺", "label": "Oživení „Jet dál“"}
]
# val: s => s.<key>  ->  "key"
var ACHIEVEMENTS = [
	{"ic": "🛣️", "title": "První kilák", "desc": "Ujeď celkem 1 000 m", "key": "totalDist", "target": 1000},
	{"ic": "🏁", "title": "Maratonec", "desc": "Ujeď 1 500 m v jedné jízdě", "key": "bestDist", "target": 1500},
	{"ic": "🤸", "title": "Akrobat", "desc": "Přeskoč 15 opilců", "key": "drunksJumped", "target": 15},
	{"ic": "⚡", "title": "Kaskadér", "desc": "Přeskoč 50 opilců", "key": "drunksJumped", "target": 50},
	{"ic": "🍌", "title": "Banánová kalamita", "desc": "Přejeď 10 banánových slupek", "key": "bananasHit", "target": 10},
	{"ic": "🥦", "title": "Zdravý životní styl", "desc": "Snez 10 brokolic", "key": "broccoliEaten", "target": 10},
	{"ic": "🛢️", "title": "Drift král", "desc": "Přejeď 15 olejových skvrn", "key": "oilsHit", "target": 15},
	{"ic": "❤️", "title": "Influencer", "desc": "Nasbírej celkem 100 lajků", "key": "totalLikes", "target": 100},
	{"ic": "🔋", "title": "Plná šťáva", "desc": "Seber 25 powerbank", "key": "batteries", "target": 25},
	{"ic": "🛡️", "title": "Tvrdá palice", "desc": "Nech se 5× zachránit helmou", "key": "helmetSaves", "target": 5}
]

# ---------- nodes ----------
var built = false
var root: Control
var menu: Control
var menuBg: TextureRect
var menuMargin: MarginContainer
var logoHolder: Control
var logoTex: TextureRect
var tapLbl: Label
var tapWrap: MarginContainer
var diffWrap: MarginContainer
var diffRow: Box
var diffBtns = []
var bottomRow: HBoxContainer
var wideBtns = []
var tileInners = []
var playBtn: Btn
var playLbl: Label
var playWrap: MarginContainer
var walletLbl: Label
var bestLbl: Label
var mDot: Control
var btnPause: Btn
var pauseScr: Control
var overScr: Control
var sheetScr: Control
var cards = []       # [{"scr", "card", "scroll", "content", "head"}]
var centerPads = []  # MarginContainers of the .center cards
var centerBtns = []  # .center .btn
var overT = []       # the .overT labels
var overR: Label
var overS: Label
var overSWrap: Ribbon
var overSub: Label
var overBig: MarginContainer
var overNew: Box
var overNewWrap: MarginContainer
var overStatsWrap: MarginContainer
var overL: Label
var overD: Label
var overC: Label
var overStats: BoxContainer
var overRows = []    # [{"box", "name"}] stat rows of the results card
var overB: Label
var reviveWrap: MarginContainer
var ghostWraps = []
var sheetT: Label
var sheetScroll: ScrollContainer
var sheetB: VBoxContainer
var land = false
var vpSize = Vector2(390, 844)
var inset = Vector4.ZERO   # safe area in viewport units: left, top, right, bottom
var fitQueued = false
var overSet = false
var tapT = 0.0
var menuDown = false
var fonts = {}
var icons = {}

static var EMU = true   # input_devices/pointing/emulate_mouse_from_touch


# ======================================================================
# Drawing helpers: a container that paints a CSS box (gradient fill, border, radius, solid "0 Npx 0" shadow)
# ======================================================================
static func rr_points(r: Rect2, rad: Vector4) -> PackedVector2Array:
	# rounded rect outline; rad = top-left, top-right, bottom-right, bottom-left
	var pts = PackedVector2Array()
	var lim = minf(r.size.x, r.size.y) * 0.5
	var cs = [
		[Vector2(r.position.x, r.position.y), minf(rad.x, lim), PI, 1.5 * PI],
		[Vector2(r.end.x, r.position.y), minf(rad.y, lim), 1.5 * PI, 2.0 * PI],
		[Vector2(r.end.x, r.end.y), minf(rad.z, lim), 0.0, 0.5 * PI],
		[Vector2(r.position.x, r.end.y), minf(rad.w, lim), 0.5 * PI, PI]
	]
	var sgn = [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]
	for i in 4:
		var c = cs[i]
		var rr = c[1]
		if rr <= 0.01:
			pts.append(c[0])
			continue
		var ctr = c[0] + sgn[i] * rr
		var n = 10
		for k in n + 1:
			var a = lerpf(c[2], c[3], float(k) / n)
			pts.append(ctr + Vector2(cos(a), sin(a)) * rr)
	return pts


static func sbox(bg: Color, rad: Vector4, bw := 0.0, bc := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var s = StyleBoxFlat.new()
	s.bg_color = bg
	s.corner_radius_top_left = int(rad.x)
	s.corner_radius_top_right = int(rad.y)
	s.corner_radius_bottom_right = int(rad.z)
	s.corner_radius_bottom_left = int(rad.w)
	s.corner_detail = 10
	s.anti_aliasing_size = 0.6
	if bw > 0:
		s.set_border_width_all(int(bw))
		s.border_color = bc
	return s


static func grayed(c: Color) -> Color:
	# CSS filter: grayscale(.85)
	var l = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
	return Color(lerpf(c.r, l, 0.85), lerpf(c.g, l, 0.85), lerpf(c.b, l, 0.85), c.a)


class Box extends Container:
	var fill_a = Color(0, 0, 0, 0)
	var fill_b = null           # Color: end of a 2-stop linear gradient (top->bottom, or left->right when horiz)
	var horiz = false
	var rad = Vector4.ZERO      # corner radii tl, tr, br, bl (clamped to half the size -> 999 = pill)
	var bw = 0.0                # border width
	var bc = Color(0, 0, 0, 0)
	var shadow = 0.0            # box-shadow: 0 <shadow>px 0 <shadow_c>
	var shadow_c = Color("#241d5c")
	var blur = false            # extra soft drop shadow (cards)
	var gloss = false           # thin light strip near the top (yellow pills)
	var pad = Vector4.ZERO      # padding l, t, r, b (inside the border)
	var shift = 0.0             # translateY of the whole box (press effect)
	var line_c = Color(0, 0, 0, 0)  # border-bottom line
	var line_w = 0.0
	var bleed = 0.0             # fill drawn beyond the rect (header inside a card whose border is drawn on top)
	var border_on_top = false
	var gray = false

	func _init():
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func setup(d: Dictionary) -> Box:
		for k in d:
			set(k, d[k])
		if border_on_top:
			var fr = Frame.new()
			fr.set_meta("abs_full", true)
			add_child(fr)
		update_minimum_size()
		queue_sort()
		queue_redraw()
		return self

	func refresh():
		update_minimum_size()
		queue_sort()
		queue_redraw()
		for c in get_children():
			if c is Frame:
				c.queue_redraw()

	func _get_minimum_size() -> Vector2:
		var m = Vector2.ZERO
		for c in get_children():
			if c is Control and c.visible and not c.has_meta("abs_tr") and not c.has_meta("abs_full"):
				m = m.max(c.get_combined_minimum_size())
		return m + Vector2(pad.x + pad.z + 2.0 * bw, pad.y + pad.w + 2.0 * bw)

	func _notification(what):
		if what == NOTIFICATION_SORT_CHILDREN:
			var r = Rect2(Vector2(bw + pad.x, bw + pad.y + shift), size - Vector2(pad.x + pad.z + 2.0 * bw, pad.y + pad.w + 2.0 * bw))
			for c in get_children():
				if not (c is Control):
					continue
				if c.has_meta("abs_full"):
					c.position = Vector2.ZERO
					c.size = size
				elif c.has_meta("abs_tr"):
					var o = c.get_meta("abs_tr")
					c.size = c.get_combined_minimum_size()
					c.position = Vector2(size.x + o.x - c.size.x, o.y + shift)
				else:
					fit_child_in_rect(c, r)

	func col(c: Color) -> Color:
		return GameUI.grayed(c) if gray else c

	func _draw():
		var r = Rect2(Vector2(0, shift), size)
		if blur:
			var sb = StyleBoxFlat.new()
			sb.bg_color = Color(0, 0, 0, 0)
			sb.shadow_color = Color(0.06, 0.04, 0.2, 0.4)
			sb.shadow_size = 18
			sb.shadow_offset = Vector2(0, 10)
			sb.set_corner_radius_all(int(rad.x))
			draw_style_box(sb, r)
		if shadow > 0:
			draw_style_box(GameUI.sbox(col(shadow_c), rad), Rect2(r.position + Vector2(0, shadow), r.size))
		if fill_b == null:
			if fill_a.a > 0 or bw > 0:
				var s = GameUI.sbox(col(fill_a), rad, 0.0 if border_on_top else bw, col(bc))
				if fill_a.a <= 0:
					s.draw_center = false
				draw_style_box(s, r)
		else:
			var g = bw - 1.0 if bw > 1 else 0.0
			var fr = r.grow(-g)
			if bleed > 0:
				fr = fr.grow_individual(bleed, bleed, bleed, 0)
			var rd = Vector4(maxf(rad.x - g + bleed, 0), maxf(rad.y - g + bleed, 0), maxf(rad.z - g, 0), maxf(rad.w - g, 0))
			var pts = GameUI.rr_points(fr, rd)
			var cols = PackedColorArray()
			var a = col(fill_a)
			var b = col(fill_b)
			for p in pts:
				var t = (p.x - fr.position.x) / fr.size.x if horiz else (p.y - fr.position.y) / fr.size.y
				cols.append(a.lerp(b, clampf(t, 0, 1)))
			draw_polygon(pts, cols)
			if bw > 0 and not border_on_top:
				var s = GameUI.sbox(Color(0, 0, 0, 0), rad, bw, col(bc))
				s.draw_center = false
				draw_style_box(s, r)
		if gloss and r.size.y > 20:
			var gx = minf(rad.x, r.size.y * 0.5) * 0.55 + 4.0
			draw_style_box(GameUI.sbox(Color(1, 1, 1, 0.4), Vector4(2, 2, 2, 2)), Rect2(r.position.x + gx, r.position.y + 4.0, r.size.x - 2.0 * gx, 3.0))
		if line_w > 0:
			draw_rect(Rect2(r.position.x - bleed, r.end.y - line_w, r.size.x + 2 * bleed, line_w), line_c)


class Frame extends Control:
	# border of the parent Box drawn above its children (card: overflow hidden + border)
	func _init():
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw():
		var p = get_parent()
		var s = GameUI.sbox(Color(0, 0, 0, 0), p.rad, p.bw, p.bc)
		s.draw_center = false
		draw_style_box(s, Rect2(Vector2.ZERO, size))


class Btn extends Box:
	# a <button>: press (= :active) moves it down by press_shift and shrinks the shadow; 'clicked' on release inside
	signal clicked
	var press_shift = 4.0
	var press_shadow = 1.0
	var base_shadow = 0.0
	var disabled = false
	var down = false
	var down_pos = Vector2.ZERO
	var stop = true      # false inside the scrollable sheet body: the ScrollContainer must see the drag too
	var lbls = []        # [Label, base colour]
	var ics = []         # [TextureRect, base colour]

	func _init():
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func set_disabled(d: bool):
		disabled = d
		gray = d
		modulate.a = 0.55 if d else 1.0
		mouse_default_cursor_shape = Control.CURSOR_ARROW if d else Control.CURSOR_POINTING_HAND
		recolor()

	func recolor():
		for e in lbls:
			e[0].add_theme_color_override("font_color", GameUI.grayed(e[1]) if gray else e[1])
		for e in ics:
			e[0].self_modulate = GameUI.grayed(e[1]) if gray else e[1]
		queue_redraw()

	func _set_down(d: bool):
		down = d
		if base_shadow == 0.0 and shadow > 0:
			base_shadow = shadow
		shift = press_shift if d else 0.0
		if base_shadow > 0:
			shadow = press_shadow if d else base_shadow
		queue_sort()
		queue_redraw()

	func _gui_input(e):
		var handled = false
		var p = null
		var rel = false
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
			if GameUI.EMU or e.device != InputEvent.DEVICE_ID_EMULATION:
				p = e.position
				rel = not e.pressed
				handled = true
		elif e is InputEventScreenTouch and not GameUI.EMU:
			p = e.position
			rel = not e.pressed
			handled = true
		elif (e is InputEventMouseMotion or e is InputEventScreenDrag) and down:
			if e.position.distance_to(down_pos) > 10.0 and not stop:
				_set_down(false)     # became a scroll drag
		if handled:
			if not rel:
				if not disabled:
					down_pos = p
					_set_down(true)
			elif down:
				_set_down(false)
				if Rect2(Vector2(0, -6), size + Vector2(0, 12)).has_point(p) and not disabled:
					clicked.emit()
		if stop:
			accept_event()


class Bar extends Control:
	# progress bar: green pill on a soft navy track
	var frac = 0.0
	var c = Color("#4ccb52")

	func _init():
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(0, 10)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL

	func _draw():
		var r4 = Vector4(5, 5, 5, 5)
		draw_style_box(GameUI.sbox(Color(0.141, 0.114, 0.361, 0.14), r4), Rect2(Vector2.ZERO, size))
		var w = maxf(size.x * clampf(frac, 0, 1), size.y if frac > 0.0 else 0.0)
		if w > 0.5:
			draw_style_box(GameUI.sbox(c, r4), Rect2(0, 0, w, size.y))


class Swatch extends Control:
	# colour sample of the garage: filled circle with a darker rim and a soft highlight; 'on' adds a white check
	var c = Color.WHITE
	var on = false

	func _init():
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(50, 50)

	func _draw():
		var ctr = size * 0.5
		var r = minf(size.x, size.y) * 0.5
		draw_circle(ctr + Vector2(0, 2), r - 1.0, c.darkened(0.42), true, -1.0, true)
		draw_circle(ctr, r - 1.0, c.darkened(0.2), true, -1.0, true)
		draw_circle(ctr, r - 4.0, c, true, -1.0, true)
		draw_circle(ctr + Vector2(-r * 0.3, -r * 0.34), r * 0.17, Color(1, 1, 1, 0.55), true, -1.0, true)
		if on:
			var k = r / 25.0
			var pts = PackedVector2Array([ctr + Vector2(-9, 1) * k, ctr + Vector2(-3, 7) * k, ctr + Vector2(9, -6) * k])
			draw_polyline(pts, GameUI.NAVY, 8.0 * k, true)
			draw_polyline(pts, GameUI.WHITE, 4.5 * k, true)


class Dot extends Control:
	# red notification dot with a light rim
	func _init():
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(18, 18)

	func _draw():
		draw_style_box(GameUI.sbox(Color("#ff3b3b"), Vector4(9, 9, 9, 9), 3, Color("#fffaf0")), Rect2(Vector2.ZERO, size))


class Sparks extends Control:
	# three short "spark" dashes next to a title (flip = right side)
	var flip = false
	var mid = Color("#f6b400")
	var c = Color("#1fc8b4")

	func _init():
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(20, 30)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _dash(a: Vector2, b: Vector2, col: Color):
		if flip:
			a.x = size.x - a.x
			b.x = size.x - b.x
		draw_line(a, b, col, 4.0, true)
		draw_circle(a, 2.0, col, true, -1.0, true)
		draw_circle(b, 2.0, col, true, -1.0, true)

	func _draw():
		var cy = size.y * 0.5
		_dash(Vector2(17, cy - 8), Vector2(10, cy - 14), c)
		_dash(Vector2(13, cy + 1), Vector2(2, cy), mid)
		_dash(Vector2(17, cy + 10), Vector2(11, cy + 15), c)


class Ribbon extends Box:
	# yellow score plate with folded ribbon tails on both sides
	func _draw():
		var h = size.y
		var tc = Color("#e39a00")
		for sx in 2:
			var d = -1.0 if sx == 0 else 1.0
			var x0 = 0.0 if sx == 0 else size.x
			var o = x0 + d * 18.0
			var i = x0 - d * 12.0
			draw_colored_polygon(PackedVector2Array([Vector2(i, 9), Vector2(o, 9), Vector2(o - d * 8.0, 9 + (h - 4) * 0.5), Vector2(o, h + 5), Vector2(i, h + 5)]), tc)
		super._draw()


class Switch extends Control:
	# teal on/off toggle
	var on = false

	func _init():
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(52, 30)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw():
		var r = Vector4(15, 15, 15, 15)
		draw_style_box(GameUI.sbox(Color("#1fc8b4") if on else Color("#cfc5ae"), r, 2, Color("#12a797") if on else Color("#b9ad93")), Rect2(Vector2.ZERO, size))
		var k = Vector4(11, 11, 11, 11)
		draw_style_box(GameUI.sbox(Color(1, 1, 1), k), Rect2(size.x - 26.0 if on else 4.0, 4.0, 22, 22))


# ======================================================================
# Fonts / labels / icons
# ======================================================================
func F(weight: int, italic := false, spacing := 0, size := 0) -> Font:
	var key = str(weight) + ("i" if italic else "") + "s" + str(spacing) + "z" + str(size)
	if fonts.has(key):
		return fonts[key]
	var base = _sysfont(weight, italic)
	var fv = FontVariation.new()
	fv.base_font = base
	fv.spacing_glyph = spacing
	if size > 0:
		# CSS line-height: normal of Segoe UI is 1.33 em; trim taller faces (the Black face) to that line box
		var h = base.get_height(size)
		var tgt = round(size * 1.33)
		if h > tgt + 0.5:
			var d = int(round(h - tgt))
			fv.spacing_top = -int(d / 2.0)
			fv.spacing_bottom = -(d - int(d / 2.0))
	fonts[key] = fv
	return fv


func _sysfont(weight: int, italic: bool) -> Font:
	var key = "sys" + str(weight) + ("i" if italic else "")
	if fonts.has(key):
		return fonts[key]
	var w = weight
	if w == 800:
		w = 900          # Chrome picks the Black face for 800 (Segoe UI has 700 and 900)
	if w == 500:
		w = 600          # system-ui 500 renders semibold-ish in Chrome (Segoe UI Variable)
	var names = ["Segoe UI", "Roboto", "SF Pro Text", ".SF UI Text", "Helvetica Neue", "Arial", "sans-serif"]
	if w >= 900:
		names.push_front("Segoe UI Black")      # Windows lists the heavy faces as their own families
	elif w == 600:
		names.push_front("Segoe UI Semibold")
	var sf = SystemFont.new()
	sf.font_names = PackedStringArray(names)
	sf.font_weight = w
	sf.font_italic = italic
	sf.allow_system_fallback = true
	fonts[key] = sf
	return sf


func lbl(text: String, size: float, color := WHITE, weight := 800, italic := false, o := {}) -> Label:
	var l = Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", F(weight, italic, o.get("spacing", 0), int(round(size))))
	l.add_theme_font_size_override("font_size", int(round(size)))
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("line_spacing", 0)
	if o.get("upper", false):
		l.uppercase = true
	if o.has("outline"):
		l.add_theme_constant_override("outline_size", o.outline)
		l.add_theme_color_override("font_outline_color", INK)
	if o.has("shadow"):
		# text-shadow: 0 <y>px 0 rgba(27,18,51,a)
		l.add_theme_constant_override("shadow_offset_x", 0)
		l.add_theme_constant_override("shadow_offset_y", o.shadow[0])
		l.add_theme_constant_override("shadow_outline_size", 0)
		l.add_theme_color_override("font_shadow_color", Color(INK, o.shadow[1]))
	if o.get("wrap", false):
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.custom_minimum_size.x = 1
	if o.has("align"):
		l.horizontal_alignment = o.align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func rich(bb: String, size: float, normal_w := 600, bold_w := 900) -> RichTextLabel:
	var r = RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_theme_font_override("normal_font", F(normal_w, false, 0, int(round(size))))
	r.add_theme_font_override("bold_font", F(bold_w, false, 0, int(round(size))))
	r.add_theme_font_size_override("normal_font_size", int(round(size)))
	r.add_theme_font_size_override("bold_font_size", int(round(size)))
	r.add_theme_color_override("default_color", NAVY)
	r.text = bb
	return r


func icon(nm: String, size: float, color := WHITE) -> TextureRect:
	if not icons.has(nm):
		icons[nm] = load(UI_DIR + "icon_" + nm + ".svg")
	var t = TextureRect.new()
	t.texture = icons[nm]
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(size, size)
	t.self_modulate = color
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return t


func hbox(sep: int, kids := []) -> HBoxContainer:
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k in kids:
		h.add_child(k)
	return h


func vbox(sep: int, kids := []) -> VBoxContainer:
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k in kids:
		v.add_child(k)
	return v


func marg(c: Control, l := 0, t := 0, r := 0, b := 0) -> MarginContainer:
	var m = MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_marg(m, l, t, r, b)
	if c != null:
		m.add_child(c)
	return m


func set_marg(m: MarginContainer, l, t, r, b):
	m.add_theme_constant_override("margin_left", int(l))
	m.add_theme_constant_override("margin_top", int(t))
	m.add_theme_constant_override("margin_right", int(r))
	m.add_theme_constant_override("margin_bottom", int(b))


func box(d: Dictionary, kids := []) -> Box:
	var b = Box.new()
	for k in kids:
		b.add_child(k)
	return b.setup(d)


# a .btn: d = Box props; parts = [Control...] laid out in a centered row with 'gap'
func btn(d: Dictionary, parts: Array, gap := 6) -> Btn:
	var b = Btn.new()
	var row = hbox(gap, parts)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	b.add_child(row)
	b.setup(d)
	b.base_shadow = b.shadow
	for p in parts:
		if p is Label:
			b.lbls.append([p, p.get_theme_color("font_color")])
		elif p is TextureRect:
			b.ics.append([p, p.self_modulate])
	return b


func pill(rad := 999.0) -> Vector4:
	return Vector4(rad, rad, rad, rad)


# currency pill: cream pill with an icon and a navy value
func chip(ic: String, icColor: Color, parts: Array) -> Box:
	var kids = [icon(ic, 20, icColor)]
	for p in parts:
		kids.append(lbl(p, 17, NAVY, 900))
	var b = box({"fill_a": CREAM, "bw": 2.0, "bc": CREAM_HI, "shadow": 3.0, "shadow_c": SHADE, "rad": pill(), "pad": Vector4(8, 3, 13, 3)}, [hbox(6, kids)])
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


# button styles
func st_primary(pad: Vector4) -> Dictionary:
	return {"fill_a": YEL_A, "fill_b": YEL_B, "bw": 2.0, "bc": YEL_BC, "shadow": 5.0, "shadow_c": YEL_E, "rad": pill(), "pad": pad, "gloss": true}


func st_secondary(pad: Vector4) -> Dictionary:
	return {"fill_a": CREAM_HI, "bw": 3.0, "bc": NAVY, "shadow": 3.0, "shadow_c": NAVY, "rad": pill(), "pad": pad}


func st_navy() -> Dictionary:
	return {"fill_a": NAVY, "bw": 2.0, "bc": NAVY_HI, "shadow": 3.0, "shadow_c": SHADE, "rad": pill(14)}


# ======================================================================
# Build
# ======================================================================
func _ready():
	_ensure_built()


func _ensure_built():
	if built:
		return
	built = true
	layer = 10
	EMU = ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	root = Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_menu()
	_build_pause_btn()
	_build_pause()
	_build_over()
	_build_sheet()
	get_viewport().size_changed.connect(_layout)
	_layout()
	syncUI()


func _full(c: Control) -> Control:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.offset_left = 0
	c.offset_top = 0
	c.offset_right = 0
	c.offset_bottom = 0
	return c


func _build_menu():
	menu = _full(Control.new())
	menu.mouse_filter = Control.MOUSE_FILTER_STOP
	menu.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	menu.gui_input.connect(_menu_input)
	root.add_child(menu)
	# soft dark fade at the bottom so the buttons read on any background
	var g = Gradient.new()
	g.offsets = PackedFloat32Array([0.62, 1.0])
	g.colors = PackedColorArray([Color(22 / 255.0, 14 / 255.0, 60 / 255.0, 0), Color(22 / 255.0, 14 / 255.0, 60 / 255.0, 0.5)])
	var gt = GradientTexture2D.new()
	gt.gradient = g
	gt.width = 4
	gt.height = 256
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	menuBg = TextureRect.new()
	menuBg.texture = gt
	menuBg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	menuBg.stretch_mode = TextureRect.STRETCH_SCALE
	menuBg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(_full(menuBg))

	menuMargin = _full(MarginContainer.new())
	menuMargin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(menuMargin)
	var col = vbox(0)
	menuMargin.add_child(col)

	# top bar: settings (navy rounded square) on the left, currency / best pills on the right
	var sq = btn(st_navy(), [icon("gear", 22)])
	sq.press_shift = 2.0
	sq.custom_minimum_size = Vector2(46, 46)
	sq.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	sq.clicked.connect(func(): _sfx("ui"); openSheet("settings"))
	var chL = chip("coin", WHITE, ["0"])
	walletLbl = chL.get_child(0).get_child(1)
	var chB = chip("cup", Color("#f0a400"), ["0"])
	bestLbl = chB.get_child(0).get_child(1)
	var chips = HFlowContainer.new()
	chips.alignment = FlowContainer.ALIGNMENT_END
	chips.add_theme_constant_override("h_separation", 6)
	chips.add_theme_constant_override("v_separation", 6)
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chips.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chips.add_child(chL)
	chips.add_child(chB)
	col.add_child(hbox(8, [sq, chips]))

	# logo (rendered SVG, viewBox -30 -30 460 300 at 2x)
	logoHolder = Control.new()
	logoHolder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logoTex = TextureRect.new()
	logoTex.texture = load(UI_DIR + "logo.png")
	logoTex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logoTex.stretch_mode = TextureRect.STRETCH_SCALE
	logoTex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logoHolder.add_child(logoTex)
	logoHolder.resized.connect(_place_logo)
	col.add_child(logoHolder)

	var grow = Control.new()
	grow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(grow)

	# "Klepni a hraj" hint (pulses): tapping anywhere on the menu still starts a run
	tapLbl = lbl("Klepni a hraj", 20, WHITE, 900, false, {"outline": 10})
	tapLbl.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tapLbl.resized.connect(func(): tapLbl.pivot_offset = tapLbl.size * 0.5)
	tapWrap = marg(tapLbl, 0, 0, 0, 12)
	col.add_child(tapWrap)

	# difficulty switch
	var segs = hbox(6, [marg(lbl("Obtížnost", 14, Color(NAVY, 0.8), 800), 0, 0, 2, 0)])
	for dd in game_difficulties():
		var b = btn({"fill_a": SOFT, "bw": 2.0, "bc": SOFT_BC, "shadow": 3.0, "shadow_c": SOFT_E, "rad": pill(), "pad": Vector4(14, 6, 14, 6)},
			[lbl(str(dd.label), 15, NAVY, 900)])
		b.press_shift = 2.0
		b.set_meta("diff", dd.id)
		var id = dd.id
		b.clicked.connect(func(): _diff_click(id))
		segs.add_child(b)
		diffBtns.append(b)
	diffRow = box({"fill_a": CREAM, "bw": 2.0, "bc": CREAM_HI, "shadow": 3.0, "shadow_c": SHADE, "rad": pill(), "pad": Vector4(14, 5, 6, 8)}, [segs])
	diffRow.mouse_filter = Control.MOUSE_FILTER_STOP     # taps on the difficulty pill never start a run
	diffRow.mouse_default_cursor_shape = Control.CURSOR_ARROW
	diffRow.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	diffWrap = marg(diffRow, 0, 0, 0, 14)
	col.add_child(diffWrap)
	renderDiff()

	# primary: big yellow HRÁT pill (same action as the tap-anywhere start)
	var pd = st_primary(Vector4(20, 4, 20, 6))
	pd.shadow = 6.0
	playLbl = lbl("HRÁT", 36, NAVY, 900, true)
	playBtn = btn(pd, [playLbl])
	playBtn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	playBtn.clicked.connect(_play_click)
	playWrap = marg(playBtn, 0, 0, 0, 18)
	col.add_child(playWrap)

	# secondary cream tiles: missions / help / stats / garage / shop
	bottomRow = hbox(8)
	bottomRow.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var defs = [["target", "Mise", "missions", Color("#ef3d6f")],
		["help", "Jak hrát", "help", Color("#6f4df0")],
		["chart", "Statistiky", "stats", Color("#0fa596")],
		["scooter", "Garáž", "garage", Color("#2f8fe8")],
		["cart", "Obchod", "shop", Color("#f08a00")]]
	for w in defs:
		var ic = icon(w[0], 26, w[3])
		ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var l = lbl(w[1], 14, NAVY, 900)
		l.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var inner = BoxContainer.new()
		inner.vertical = true
		inner.alignment = BoxContainer.ALIGNMENT_CENTER
		inner.add_theme_constant_override("separation", 1)
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(ic)
		inner.add_child(l)
		var b = btn({"fill_a": CREAM, "bw": 3.0, "bc": CREAM_HI, "shadow": 5.0, "shadow_c": CREAM_E, "rad": pill(18), "pad": Vector4(4, 7, 4, 7)}, [inner])
		b.lbls = [[l, NAVY]]
		b.ics = [[ic, w[3]]]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var kind = w[2]
		b.clicked.connect(func(): _sfx("ui"); openSheet(kind))
		if kind == "missions":
			mDot = Dot.new()
			mDot.set_meta("abs_tr", Vector2(5, -7))
			b.add_child(mDot)
		bottomRow.add_child(b)
		wideBtns.append(b)
		tileInners.append(inner)
	col.add_child(marg(bottomRow, 0, 0, 0, 5))


func _play_click():
	if game != null and game.state == game.STATE["START"] and not sheetOpen():
		game.startGame()


func _gap(w, h) -> Control:
	var c = Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.custom_minimum_size = Vector2(w, h)
	return c


func game_difficulties() -> Array:
	if game != null and game.get("DIFFICULTIES") != null:
		return game.DIFFICULTIES
	return [{"id": "easy", "label": "Lehká", "crossing": false}, {"id": "hard", "label": "Obtížná", "crossing": true}]


func _build_pause_btn():
	# in-game pause: navy rounded square at the top-left
	btnPause = btn(st_navy(), [icon("pause", 20)])
	btnPause.shadow = 0.0
	btnPause.base_shadow = 0.0
	btnPause.press_shift = 0.0
	btnPause.custom_minimum_size = Vector2(PAUSE_SZ, PAUSE_SZ)
	btnPause.size = Vector2(PAUSE_SZ, PAUSE_SZ)
	btnPause.clicked.connect(func(): _sfx("ui"); game.pauseGame())
	root.add_child(btnPause)


func _dim() -> ColorRect:
	var d = ColorRect.new()
	d.color = Color(16 / 255.0, 12 / 255.0, 48 / 255.0, 0.5)
	d.mouse_filter = Control.MOUSE_FILTER_STOP
	_full(d)
	root.add_child(d)
	return d


# a card: cream rounded panel with a soft shadow; content in a ScrollContainer (overflow-y: auto)
func _card(scr: Control, head: Control, content: Control, maxw := 420.0) -> Dictionary:
	var card = box({"fill_a": CREAM, "bw": 3.0, "bc": CREAM_HI, "rad": pill(28), "blur": true})
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var v = vbox(0)
	card.add_child(v)
	if head != null:
		v.add_child(head)
	var sc = ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.mouse_filter = Control.MOUSE_FILTER_PASS
	sc.follow_focus = false
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_style_scrollbar(sc.get_v_scroll_bar())
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(content)
	v.add_child(sc)
	scr.add_child(card)
	content.minimum_size_changed.connect(_queue_fit)
	var e = {"scr": scr, "card": card, "scroll": sc, "content": content, "head": head, "w": maxw}
	cards.append(e)
	return e


func _style_scrollbar(sb: ScrollBar):
	var bg = StyleBoxFlat.new()
	bg.bg_color = Color(NAVY, 0.07)
	bg.set_corner_radius_all(3)
	bg.content_margin_left = 3
	bg.content_margin_right = 3
	var gr = sbox(Color(NAVY, 0.3), pill(3))
	gr.content_margin_left = 3
	gr.content_margin_right = 3
	var gr2 = sbox(Color(NAVY, 0.5), pill(3))
	sb.add_theme_stylebox_override("scroll", bg)
	sb.add_theme_stylebox_override("scroll_focus", bg)
	sb.add_theme_stylebox_override("grabber", gr)
	sb.add_theme_stylebox_override("grabber_highlight", gr2)
	sb.add_theme_stylebox_override("grabber_pressed", gr2)


# chunky white title with a thick navy outline and "spark" dashes on both sides
func title(text: String, size: float, mid := YEL_B) -> HBoxContainer:
	var l = lbl(text, size, WHITE, 900, false, {"outline": 12, "align": HORIZONTAL_ALIGNMENT_CENTER})
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 3)
	l.add_theme_constant_override("shadow_outline_size", 12)
	l.add_theme_color_override("font_shadow_color", NAVY)
	var a = Sparks.new()
	a.mid = mid
	var b = Sparks.new()
	b.mid = mid
	b.flip = true
	var h = hbox(12, [a, l, b])
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	return h


func _over_title(text: String, mid: Color) -> HBoxContainer:
	var h = title(text, 34, mid)
	overT.append(h.get_child(1))
	return h


func _play_btn(text: String) -> Btn:
	var b = btn(st_primary(Vector4(24, 11, 24, 11)), [lbl(text, 20, NAVY, 900)])
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.set_meta("py", 11.0)
	centerBtns.append(b)
	return b


func _ghost_btn(text: String) -> MarginContainer:
	var b = btn(st_secondary(Vector4(18, 8, 18, 8)), [lbl(text, 18, NAVY, 900)])
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.set_meta("py", 8.0)
	centerBtns.append(b)
	var m = marg(b, 0, 9, 0, 4)
	m.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ghostWraps.append(m)
	return m


func _center_content(kids: Array) -> MarginContainer:
	var v = vbox(4, kids)
	v.alignment = BoxContainer.ALIGNMENT_BEGIN
	for k in kids:
		if k.size_flags_horizontal != Control.SIZE_EXPAND_FILL:
			k.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var m = marg(v, 18, 22, 18, 22)
	centerPads.append(m)
	return m


func _build_pause():
	pauseScr = _dim()
	var resume = _play_btn("Pokračovat")
	resume.clicked.connect(func(): _sfx("ui"); game.resumeGame())
	var quit = _ghost_btn("Do menu")
	quit.get_child(0).clicked.connect(_quit_click)
	_card(pauseScr, null, _center_content([_over_title("Pauza", TEAL), _gap(0, 14), resume, quit]), CENTER_W)


# one stat row of the results card: icon + name on the left, value on the right (landscape: compact pill, no name)
func _over_stat(ic: String, icColor: Color, text: String) -> Label:
	var nm = lbl(text, 15, NAVY, 800)
	var val = lbl("0", 17, NAVY, 900)
	var sp = Control.new()
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b = box({"fill_a": ROW, "bw": 2.0, "bc": ROW_BC, "rad": pill(), "pad": Vector4(10, 3, 14, 3)}, [hbox(8, [icon(ic, 21, icColor), nm, sp, val])])
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	overRows.append({"box": b, "name": nm})
	overStats.add_child(b)
	return val


func _build_over():
	overScr = _dim()
	overR = lbl("", 15, Color(NAVY, 0.78), 800, false, {"align": HORIZONTAL_ALIGNMENT_CENTER, "wrap": true})
	overS = lbl("0", 50, NAVY, 900, false, {"align": HORIZONTAL_ALIGNMENT_CENTER})
	# big score on a yellow ribbon plate (the label's line box is trimmed by the negative padding)
	overSWrap = Ribbon.new()
	overSWrap.add_child(overS)
	overSWrap.setup({"fill_a": YEL_A, "fill_b": YEL_B, "bw": 2.0, "bc": YEL_BC, "shadow": 4.0, "shadow_c": YEL_E, "rad": pill(14), "pad": Vector4(26, -6, 26, -6)})
	overSWrap.custom_minimum_size.x = 170
	overSub = lbl("skóre", 12, Color(NAVY, 0.6), 900, false, {"upper": true, "spacing": 1, "align": HORIZONTAL_ALIGNMENT_CENTER})
	overNew = box({"fill_a": PALE, "bw": 2.0, "bc": PALE_BC, "rad": pill(), "pad": Vector4(14, 2, 14, 2)}, [lbl("★ Nový rekord!", 15, NAVY, 900)])
	overNewWrap = marg(overNew, 0, 6, 0, 0)
	# best score: small line under the "skóre" caption (hidden on a new record: the chip says it)
	overB = lbl("", 13, Color(NAVY, 0.7), 800, false, {"align": HORIZONTAL_ALIGNMENT_CENTER})
	overStats = BoxContainer.new()
	overStats.vertical = true
	overStats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overStats.add_theme_constant_override("separation", 5)
	overStats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	overD = _over_stat("pin", TEAL, "Vzdálenost")
	overL = _over_stat("heart", HEART, "Lajky")
	overC = _over_stat("coin", WHITE, "Mince")
	overStatsWrap = marg(overStats, 0, 12, 0, 14)
	overStatsWrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var revive = btn({"fill_a": Color("#3fe0cd"), "fill_b": Color("#17bfad"), "bw": 2.0, "bc": Color("#10a595"), "shadow": 5.0, "shadow_c": Color("#0b8577"), "rad": pill(), "pad": Vector4(18, 8, 18, 8), "gloss": true},
		[lbl("Jet dál (reklama)", 18, NAVY, 900)])
	revive.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	revive.set_meta("py", 8.0)
	centerBtns.append(revive)
	revive.clicked.connect(func():
		if game.overTimer > 0.6:
			_sfx("ui")
			game.reviveGame())
	reviveWrap = marg(revive, 0, 0, 0, 9)
	var again = _play_btn("Hrát znovu")
	again.clicked.connect(func():
		if game.overTimer > 0.6:
			game.startGame())
	var mn = _ghost_btn("Menu")
	mn.get_child(0).clicked.connect(func(): _sfx("ui"); game.goMenu())
	overBig = marg(overSWrap, 0, 10, 0, 6)
	_card(overScr, null, _center_content([_over_title("Konec hry", Color("#ff6b5b")), _gap(0, 2), overR, overBig, overSub, overB, overNewWrap, overStatsWrap, reviveWrap, again, mn]), CENTER_W)


func _build_sheet():
	sheetScr = _dim()
	sheetScr.gui_input.connect(_sheet_dim_input)
	var tr = title("", 28)
	tr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheetT = tr.get_child(1)
	var x = btn({"fill_a": NAVY, "bw": 2.0, "bc": NAVY_HI, "rad": pill()}, [icon("x", 16)])
	x.press_shift = 0.0
	x.custom_minimum_size = Vector2(36, 36)
	x.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	x.clicked.connect(func(): _sfx("ui"); closeSheet())
	var tm = marg(tr, 0, 6, 0, 0)
	tm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head = box({"pad": Vector4(10, 10, 10, 8)}, [hbox(0, [_gap(36, 0), tm, x])])
	sheetB = vbox(0)
	var m = marg(sheetB, 14, 4, 14, 8)
	m.mouse_filter = Control.MOUSE_FILTER_PASS
	sheetB.mouse_filter = Control.MOUSE_FILTER_PASS
	var e = _card(sheetScr, head, m)
	sheetScroll = e.scroll

# ======================================================================
# Layout (resize, safe area, landscape media query)
# ======================================================================
func _safe_insets(vp: Vector2) -> Vector4:
	# env(safe-area-inset-*) in viewport units (only meaningful on phones / tablets)
	if not OS.has_feature("mobile"):
		return Vector4.ZERO
	var win = DisplayServer.window_get_size()
	if win.x <= 0 or win.y <= 0:
		return Vector4.ZERO
	var wp = DisplayServer.window_get_position()
	var sa = DisplayServer.get_display_safe_area()
	var sx = vp.x / win.x
	var sy = vp.y / win.y
	return Vector4(maxf(0, sa.position.x - wp.x) * sx, maxf(0, sa.position.y - wp.y) * sy,
		maxf(0, (wp.x + win.x) - sa.end.x) * sx, maxf(0, (wp.y + win.y) - sa.end.y) * sy)


func _layout():
	if not built:
		return
	var vp = get_viewport().get_visible_rect().size
	if vp.x <= 0 or vp.y <= 0:
		return
	# PORT: the project stretches a 390x844 base (canvas_items, expand); in landscape that would make 1 unit much smaller
	# than a CSS px, so the layer is scaled to keep the UI space at least 844x390 there (= CSS px of a landscape phone)
	var k = minf(vp.x / 844.0, vp.y / 390.0) if vp.x > vp.y else minf(vp.x / 390.0, vp.y / 844.0)
	k = maxf(k, 0.05)
	scale = Vector2(k, k)
	vpSize = vp / k
	root.position = Vector2.ZERO
	root.size = vpSize
	inset = _safe_insets(vp) / k
	# fonts are rasterized for the viewport's stretch scale only: raise it by the layer scale so the text stays sharp
	var phys = Vector2(DisplayServer.window_get_size())
	if k > 1.01 and phys.x > 0:
		get_viewport().oversampling_override = phys.x / vp.x * k
		overSet = true
	elif overSet:
		get_viewport().oversampling_override = 0.0
		overSet = false
	land = vpSize.y <= 460.0
	# .screen padding: calc(10px + st) 12px calc(14px + sb)
	set_marg(menuMargin, 12 + inset.x, 10 + inset.y, 12 + inset.z, 14 + inset.w)
	var vw = vpSize.x / 100.0
	tapLbl.add_theme_font_size_override("font_size", int(round(clampf(5.0 * vw, 17, 24))))
	set_marg(tapWrap, 0, 0, 0, 4 if land else 12)
	set_marg(diffWrap, 0, 0, 0, 8 if land else 14)
	set_marg(playWrap, 0, 0, 0, 13 if land else 18)
	var pfs = 26 if land else 36
	playLbl.add_theme_font_override("font", F(900, true, 0, pfs))
	playLbl.add_theme_font_size_override("font_size", pfs)
	playBtn.custom_minimum_size = Vector2(minf(vpSize.x - 24 - inset.x - inset.z, 320), 46 if land else 66)
	playBtn.refresh()
	for i in wideBtns.size():
		var b = wideBtns[i]
		tileInners[i].vertical = not land
		tileInners[i].add_theme_constant_override("separation", 6 if land else 1)
		b.pad = Vector4(8, 5, 8, 6) if land else Vector4(4, 7, 4, 7)
		b.refresh()
	bottomRow.custom_minimum_size.x = minf(vpSize.x - 24 - inset.x - inset.z, 560 if land else 420)
	_fit_bottom()
	_size_logo()
	# pause button: top-left corner (as in the mockups)
	btnPause.position = Vector2(10 + inset.x, 8 + inset.y)
	btnPause.size = Vector2(PAUSE_SZ, PAUSE_SZ)
	# .center cards (pause / game over) in landscape
	for m in centerPads:
		set_marg(m, 18, 8 if land else 22, 18, 8 if land else 22)
	for l in overT:
		l.add_theme_font_size_override("font_size", 26 if land else 34)
	overS.add_theme_font_size_override("font_size", 32 if land else 50)
	overSub.visible = not land
	overStats.vertical = not land
	overStats.add_theme_constant_override("separation", 6 if land else 5)
	for e in overRows:
		e.name.visible = not land
		e.box.pad = Vector4(8, 2, 10, 2) if land else Vector4(10, 3, 14, 3)
		e.box.refresh()
	set_marg(overBig, 0, 4 if land else 10, 0, 6)
	set_marg(reviveWrap, 0, 0, 0, 7 if land else 9)
	for gw in ghostWraps:
		set_marg(gw, 0, 7 if land else 9, 0, 4)
	var trim = -5 if land else -6
	overSWrap.pad = Vector4(26, trim, 26, trim)
	overSWrap.refresh()
	set_marg(overNewWrap, 0, 2 if land else 6, 0, 0)
	set_marg(overStatsWrap, 0, 5 if land else 12, 0, 9 if land else 14)
	var cw = minf(vpSize.x - 24 - inset.x - inset.z, CENTER_W)
	for b in centerBtns:
		var py = 3.0 if land else float(b.get_meta("py", 8.0))
		b.pad = Vector4(b.pad.x, py, b.pad.z, py)
		b.custom_minimum_size.x = minf(cw - 6 - 36, 280)
		b.refresh()
	_queue_fit()


func _fit_bottom():
	# the tile labels shrink (14px down to 10px) until the row of tiles fits the available width
	var avail = bottomRow.custom_minimum_size.x
	for fs in [14, 13, 12, 11, 10]:
		var tot = 8.0 * (wideBtns.size() - 1)
		var isz = fs * 1.4 if land else 26.0
		for b in wideBtns:
			var l = b.lbls[0][0]
			l.add_theme_font_override("font", F(900, false, 0, fs))
			l.add_theme_font_size_override("font_size", fs)
			b.ics[0][0].custom_minimum_size = Vector2(isz, isz)
			b.custom_minimum_size.x = 0
			tot += b.get_combined_minimum_size().x
		if tot <= avail:
			break
	# equal tile widths when every tile fits its share of the row
	var share = floorf((avail - 8.0 * (wideBtns.size() - 1)) / wideBtns.size())
	var eq = true
	for b in wideBtns:
		if b.get_combined_minimum_size().x > share:
			eq = false
	if eq:
		for b in wideBtns:
			b.custom_minimum_size.x = share


func _size_logo():
	# .logo { width: min(94%, 520px); max-height: 36vh; margin-top: 1.5vh } (landscape: margin-top -4px)
	var cw = vpSize.x - 24 - inset.x - inset.z
	var w = minf(0.94 * cw, 520)
	var h = w * 226.0 / 400.0
	var hmax = (0.3 if land else 0.36) * vpSize.y
	if h > hmax:
		h = hmax
	var mt = -4.0 if land else 0.015 * vpSize.y
	logoHolder.custom_minimum_size = Vector2(0, maxf(h + mt, 0))
	logoHolder.set_meta("lh", h)
	logoHolder.set_meta("mt", mt)
	_place_logo()


func _place_logo():
	if not logoHolder.has_meta("lh"):
		return
	var h = logoHolder.get_meta("lh")
	var mt = logoHolder.get_meta("mt")
	var s = h / 226.0     # the SVG keeps its aspect ratio (preserveAspectRatio meet): scale by the height
	var sw = minf(0.94 * (vpSize.x - 24 - inset.x - inset.z), 520) / 400.0
	s = minf(s, sw)
	var ctr = Vector2(logoHolder.size.x * 0.5, mt + h * 0.5)
	logoTex.size = Vector2(460, 300) * s
	logoTex.position = ctr + (Vector2(-30, -30) - Vector2(200, 113)) * s


func _queue_fit():
	if fitQueued:
		return
	fitQueued = true
	_fit_cards.call_deferred()


func _fit_cards():
	fitQueued = false
	var avail = Rect2(12 + inset.x, 10 + inset.y, vpSize.x - 24 - inset.x - inset.z, vpSize.y - 24 - inset.y - inset.w)
	for e in cards:
		var card = e.card
		var cw = minf(avail.size.x, e.w)
		var hh = 0.0
		if e.head != null:
			hh = e.head.get_combined_minimum_size().y
		var ch = e.content.get_combined_minimum_size().y
		var sh = minf(ch, avail.size.y - 6 - hh)
		e.scroll.custom_minimum_size.y = maxf(sh, 0)
		var sz = Vector2(cw, 6 + hh + maxf(sh, 0))
		card.size = sz
		card.position = (avail.position + (avail.size - sz) * 0.5).round()


# ======================================================================
# Input helpers
# ======================================================================
func _press_kind(e) -> int:
	# 1 = press, 2 = release, 0 = other (mouse emulated from touch OR real touch, never both)
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if EMU or e.device != InputEvent.DEVICE_ID_EMULATION:
			return 1 if e.pressed else 2
	elif e is InputEventScreenTouch and not EMU:
		return 1 if e.pressed else 2
	return 0


# like in arcade runners: tap anywhere on the menu (outside its buttons) to start
func _menu_input(e):
	var k = _press_kind(e)
	if k == 1:
		menuDown = true
	elif k == 2 and menuDown:
		menuDown = false
		if game != null and game.state == game.STATE["START"] and not sheetOpen():
			game.startGame()


func _sheet_dim_input(e):
	var k = _press_kind(e)
	if k == 2:
		closeSheet()


func _sfx(snd: String):
	if game == null:
		return
	var s = game.get("sfx")
	if s == null:
		return
	if s is Dictionary:
		if s.has(snd) and s[snd] is Callable:
			s[snd].call()
	elif s is Object and s.has_method(snd):
		s.call(snd)


func _buzz(ms):
	if game != null and game.has_method("buzz"):
		game.buzz(ms)


# ======================================================================
# menu.js
# ======================================================================
func sheetOpen() -> bool:
	return sheetKind != ""


func syncUI():
	_ensure_built()
	if game == null:
		return
	var st = game.state
	var S = game.STATE
	menu.visible = st == S["START"]
	overScr.visible = st == S["OVER"] and game.overShown
	pauseScr.visible = st == S["PAUSE"]
	btnPause.visible = st == S["PLAY"]
	sheetScr.visible = sheetOpen()
	walletLbl.text = str(int(game.save.likes))
	bestLbl.text = str(int(game.best))
	var any = false
	for i in game.MISSIONS.size():
		if game.save.m[i].p >= game.mTarget(i):
			any = true
	mDot.visible = any
	if not menu.visible:
		menuDown = false
	_queue_fit()


func showOver():
	_ensure_built()
	game.overShown = true
	overR.text = str(game.overReason)
	overS.text = str(int(game.score))
	overD.text = fmtNum(game.distance) + "\u00a0m"
	overL.text = "+" + fmtNum(game.likeCount)
	overC.text = "+" + fmtNum(game.runCoins())
	overB.text = "Rekord " + fmtNum(game.best)
	overB.visible = not bool(game.newBest)
	overNew.visible = bool(game.newBest)
	syncUI()


func shopCost(it: Dictionary, l) -> int:
	if it.fixed >= 0:
		return it.fixed
	return SHOP_COST[int(l)]


func _coin_parts(color: Color, text: String, size := 16.0) -> Array:
	return [icon("coin", size * 1.15), lbl(text, size, color, 900)]


# small pill button in a sheet row: yellow (on) / muted cream (off); bg = custom flat colour
func smBtn(parts: Array, on: bool, disabled: bool, cb = null, bg = null) -> Btn:
	var d = {"fill_a": SOFT, "bw": 2.0, "bc": SOFT_BC, "shadow": 4.0, "shadow_c": SOFT_E, "rad": pill(), "pad": Vector4(13, 6, 13, 6)}
	if bg != null:
		d.fill_a = bg
		d.bc = bg.darkened(0.18)
		d.shadow_c = bg.darkened(0.38)
	elif on:
		d.fill_a = YEL_A
		d.fill_b = YEL_B
		d.bc = YEL_BC
		d.shadow_c = YEL_E
	var b = btn(d, parts, 4)
	b.stop = false
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.set_disabled(disabled)
	if cb != null:
		b.clicked.connect(cb)
	return b


func smText(text: String, on: bool) -> Label:
	return lbl(text, 15, NAVY if on else Color(NAVY, 0.6), 900)


# pale yellow reward chip (a mission reward that cannot be claimed yet)
func rewardChip(parts: Array) -> Btn:
	var b = btn({"fill_a": PALE, "bw": 2.0, "bc": PALE_BC, "rad": pill(), "pad": Vector4(13, 6, 13, 6)}, parts, 4)
	b.stop = false
	b.disabled = true
	b.mouse_default_cursor_shape = Control.CURSOR_ARROW
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


# teal on/off switch with its state text
func switchBtn(on: bool, text: String, cb: Callable) -> Btn:
	var sw = Switch.new()
	sw.on = on
	var b = btn({"pad": Vector4(4, 4, 0, 4)}, [lbl(text, 13, Color(NAVY, 0.65), 800), sw], 8)
	b.press_shift = 0.0
	b.stop = false
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.clicked.connect(cb)
	return b


# a row of a sheet: white rounded row with a subtle border; text column + optional control on the right
func itRow(tx: Control, right: Control) -> MarginContainer:
	tx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tx.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var kids = [tx]
	if right != null:
		kids.append(right)
	var h = hbox(10, kids)
	return marg(box({"fill_a": ROW, "bw": 2.0, "bc": ROW_BC, "rad": pill(16), "pad": Vector4(12, 8, 10, 10)}, [h]), 0, 0, 0, 8)


func txCol(bText, small = null, barFrac = null) -> VBoxContainer:
	var v = vbox(0)
	if bText != null:
		if bText is Control:
			v.add_child(bText)
		else:
			v.add_child(lbl(bText, 16, NAVY, 900, false, {"wrap": true}))
	if small != null:
		var s = small if small is Control else lbl(small, 13, Color(NAVY, 0.72), 600, false, {"wrap": true})
		v.add_child(marg(s, 0, 1 if bText != null else 0, 0, 0))
	if barFrac != null:
		var bar = Bar.new()
		bar.frac = barFrac
		v.add_child(marg(bar, 0, 6, 0, 0))
	return v


func h3(text: String) -> Control:
	return marg(lbl(text, 13, TEAL_D, 900, false, {"upper": true, "spacing": 1}), 4, 8, 0, 6)


func renderShopSection(cat: String) -> Array:
	var out = []
	for i in SHOP.size():
		var it = SHOP[i]
		if it.cat != cat:
			continue
		var lvl = int(game.save[it.k])
		var full = lvl >= it.max
		var cost = 0 if full else shopCost(it, lvl)
		var title = rich(it.name + " [color=#241d5c88]" + str(lvl) + "/" + str(it.max) + "[/color]", 16, 900, 900)
		var tx = txCol(title, it.desc, float(lvl) / it.max)
		var b
		if full:
			b = smBtn([smText("Max", false)], false, true)
		else:
			var idx = i
			b = smBtn(_coin_parts(NAVY, str(cost)), true, game.save.likes < cost, func(): _buy(idx))
		out.append(itRow(tx, b))
	return out


# pale pill with the coin bank (top row of the shop / garage sheets)
func _bank_chip() -> Box:
	var ch = chip("coin", WHITE, [fmtNum(game.save.likes)])
	ch.shadow = 0.0
	ch.fill_a = PALE
	ch.bc = PALE_BC
	return ch


# garage: 2-column grid of scooter colours (game.W3_SKIN_NAMES / W3_SKIN_COST)
func renderGarage() -> Array:
	var sel = int(game.save.get("skin", 0))
	var grid = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 10)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in game.W3_SKIN_NAMES.size():
		var owned = bool(game.skinOwned(i))
		var cost = int(game.W3_SKIN_COST[i])
		var cant = not owned and game.save.likes < cost
		var sw = Swatch.new()
		sw.c = Color(SKIN_COLORS[i % SKIN_COLORS.size()])
		sw.on = i == sel
		sw.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var nm = lbl(str(game.W3_SKIN_NAMES[i]), 16, NAVY, 900)
		nm.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var tag: Box
		if i == sel:
			tag = box({"fill_a": TEAL, "bw": 2.0, "bc": TEAL_D, "rad": pill(), "pad": Vector4(12, 2, 12, 3)}, [lbl("Vybráno", 14, WHITE, 900)])
		elif owned:
			tag = box({"fill_a": YEL_A, "fill_b": YEL_B, "bw": 2.0, "bc": YEL_BC, "rad": pill(), "pad": Vector4(14, 2, 14, 3)}, [lbl("Vybrat", 14, NAVY, 900)])
		else:
			var d = {"fill_a": SOFT, "bw": 2.0, "bc": SOFT_BC, "rad": pill(), "pad": Vector4(9, 2, 12, 3)}
			if not cant:
				d = {"fill_a": YEL_A, "fill_b": YEL_B, "bw": 2.0, "bc": YEL_BC, "rad": pill(), "pad": Vector4(9, 2, 12, 3)}
			tag = box(d, [hbox(4, _coin_parts(NAVY, fmtNum(cost), 14))])
		tag.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var st = {"fill_a": ROW, "bw": 2.0, "bc": ROW_BC, "shadow": 4.0, "shadow_c": SOFT_BC, "rad": pill(18), "pad": Vector4(6, 10, 6, 10)}
		if i == sel:
			st.fill_a = Color("#e3f7f3")
			st.bc = TEAL
			st.bw = 3.0
			st.pad = Vector4(5, 9, 5, 9)
			st.shadow_c = TEAL_D
		var b = btn(st, [vbox(5, [sw, nm, marg(tag, 0, 2, 0, 0)])])
		b.lbls = [[nm, NAVY]]
		b.ics = []
		b.stop = false
		b.press_shift = 3.0
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.set_disabled(cant)
		var idx = i
		b.clicked.connect(func(): _skin_click(idx))
		grid.add_child(b)
	return [itRow(txCol(null, "Vyber barvu skútru. Nové barvy koupíš za mince z jízd."), _bank_chip()), marg(grid, 0, 2, 0, 8)]


func _skin_click(i: int):
	var sel = int(game.save.get("skin", 0))
	var had = bool(game.skinOwned(i))
	if i == sel and had:
		return
	if game.buySkin(i):
		_sfx("ui" if had else "buy")
		_buzz(10 if had else 20)
	renderSheet()
	syncUI()


func permRefundTotal() -> int:
	var total = 0
	for it in SHOP:
		if it.cat != "perm" or not (game.save[it.k] > 0):
			continue
		for l in int(game.save[it.k]):
			total += shopCost(it, l)
	return total


func renderResetRow() -> Array:
	var refund = permRefundTotal()
	var desc = ("Vrátí všechny trvalé úrovně na 0 a připíše +" + str(refund) + " mincí zpět. Zásoby na jízdu zůstanou.") if refund > 0 else "Nemáš žádná nakoupená trvalá vylepšení."
	var b
	if refund == 0:
		b = smBtn([smText("Reset", false)], false, true)
	elif not resetArmed:
		b = smBtn([smText("Reset", true)], true, false, _reset_click)
	else:
		b = smBtn([lbl("Potvrdit +", 15, WHITE, 900), icon("coin", 18), lbl(str(refund), 15, WHITE, 900)],
			true, false, _reset_click, Color("#e0364a"))
	var small = vbox(0, [lbl(desc, 13, Color(NAVY, 0.72), 600, false, {"wrap": true})])
	if resetArmed and refund > 0:
		small.add_child(lbl("Klikni znovu pro potvrzení.", 14, Color("#d02b40"), 900, false, {"wrap": true}))
	return [h3("Testování / Reset"), itRow(txCol("Reset trvalých vylepšení", small), b)]


func helpText() -> String:
	return "[NM]Na mobilu" + \
		"|[em]Přejeď vlevo / vpravo[/em] – změna pruhu (jde i klepnutím na kraj obrazovky)" + \
		"|[em]Přejeď nahoru[/em] nebo klepni doprostřed – skok přes opilce a díry v silnici" + \
		"|[em]Přejeď dolů[/em] – rychlý dopad ze skoku" + \
		"|[NM]Na klávesnici" + \
		"|[em]← → / A D[/em] – změna pruhu|[em]↑ / W / mezerník[/em] – skok, [em]↓ / S[/em] – rychlý dopad|[em]Esc / P[/em] – pauza" + \
		"|[NM]Pravidla" + \
		"|Sbírej [em]lajky[/em] (+100 bodů). Za každý lajk a každých 25 m jízdy dostaneš [em]minci[/em] – za mince koupíš v obchodě trvalá vylepšení i zásoby na další jízdu a v garáži barvy skútru." + \
		"|Baterie se vybíjí, dobíjej ji [em]powerbankami[/em]." + \
		"|[em]Overcharge (100–120 %)[/em]: rychlejší jízda a 2× body za lajky; nad [em]130 %[/em] baterie vzplane (s chlazením až 145 %)!" + \
		"|[em]Přeskočení překážky[/em] (opilec, díra, skvrna): +50 bodů, řetězením skoků až [em]×5[/em] (+250 bodů)!" + \
		"|Vyhýbej se lidem, popelnicím a autům v protisměru. [em]Lahve[/em] tě opijí: zpomalí tě a prohodí ovládání." + \
		"|Na [em]olejové skvrně[/em] ti chvíli kloužou kola – pruh měníš pomalu." + \
		"|Na [em]chodník[/em] se dá vjet, ale stojí tam lampy a stromy." + \
		"|[em]Obtížnost[/em] (v menu): Lehká – bez aut, která projíždějí křižovatkou napříč; Obtížná – i s nimi."


func renderHelp() -> Array:
	var out = []
	var items = helpText().split("|")
	for i in items.size():
		var s = items[i]
		if s.begins_with("[NM]"):
			out.append(h3(s.substr(4)))
			continue
		var bb = s.replace("[em]", "[b][color=#c2410c]").replace("[/em]", "[/color][/b]")
		var r = rich(bb, 15, 600, 900)
		r.add_theme_constant_override("line_separation", 1)
		out.append(marg(box({"fill_a": ROW, "bw": 2.0, "bc": ROW_BC, "rad": pill(14), "pad": Vector4(12, 6, 12, 7)}, [r]), 0, 0, 0, 6))
	return out


func renderSettings() -> Array:
	var out = []
	var defs = [["music", "Hudba", null], ["sound", "Zvukové efekty", null], ["vib", "Vibrace", "Jen na zařízeních, která je podporují"]]
	for d in defs:
		var on = bool(game.save[d[0]])
		var key = d[0]
		out.append(itRow(txCol(d[1], d[2]), switchBtn(on, "Zapnuto" if on else "Vypnuto", func(): _toggle(key))))
	if OS.has_feature("pc"):
		var fs = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN or DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
		out.append(itRow(txCol("Celá obrazovka"), smBtn([smText("Ukončit" if fs else "Zapnout", true)], true, false, func(): _toggle("fs"))))
	return out


func renderMissions() -> Array:
	var out = []
	for i in game.MISSIONS.size():
		var m = game.MISSIONS[i]
		var tg = int(game.mTarget(i))
		var p = int(minf(game.save.m[i].p, tg))
		var done = p >= tg
		var idx = i
		var tx = txCol(str(m.text.call(tg)), str(p) + " / " + str(tg) + " · úroveň " + str(int(game.save.m[i].l) + 1), float(p) / tg)
		var parts = _coin_parts(NAVY, "+" + str(int(game.mReward(i))))
		out.append(itRow(tx, smBtn(parts, true, false, func(): _claim(idx)) if done else rewardChip(parts)))
	return out


func renderSheet():
	var title = ""
	var kids = []
	if sheetKind == "shop":
		title = "Obchod"
		kids.append(itRow(txCol(null, "Mince z jízd tu utratíš za trvalá vylepšení i zásoby na jízdu."), _bank_chip()))
		kids.append(h3("Trvalá vylepšení"))
		kids.append_array(renderShopSection("perm"))
		kids.append(h3("Zásoby na jízdu"))
		kids.append_array(renderShopSection("cons"))
		kids.append_array(renderResetRow())
	elif sheetKind == "garage":
		title = "Garáž"
		kids = renderGarage()
	elif sheetKind == "missions":
		title = "Mise"
		kids = renderMissions()
	elif sheetKind == "stats":
		title = "Statistiky"
		kids = renderStatsSheet(statsTab)
	elif sheetKind == "help":
		title = "Jak hrát"
		kids = renderHelp()
	elif sheetKind == "settings":
		title = "Nastavení"
		kids = renderSettings()
	sheetT.text = title
	var keep = sheetScroll.scroll_vertical
	for c in sheetB.get_children():
		sheetB.remove_child(c)
		c.queue_free()
	for k in kids:
		_pass_mouse(k)
		sheetB.add_child(k)
	_restore_scroll.call_deferred(keep)
	_queue_fit()


func _restore_scroll(v):
	await get_tree().process_frame
	sheetScroll.scroll_vertical = v


func _pass_mouse(c: Control):
	# everything inside the scrollable body lets the drag reach the ScrollContainer (touch scrolling)
	if c is Btn:
		pass
	elif c.mouse_filter == Control.MOUSE_FILTER_STOP:
		c.mouse_filter = Control.MOUSE_FILTER_PASS
	for k in c.get_children():
		if k is Control:
			_pass_mouse(k)


func openSheet(kind: String):
	_ensure_built()
	resetArmed = false
	sheetKind = kind
	renderSheet()
	sheetScroll.scroll_vertical = 0
	_restore_scroll.call_deferred(0)
	syncUI()


func closeSheet():
	_ensure_built()
	resetArmed = false
	sheetKind = ""
	syncUI()


# difficulty switch: one button per DIFFICULTIES row
func renderDiff():
	for b in diffBtns:
		var on = game != null and b.get_meta("diff") == game.difficulty
		b.fill_a = YEL_A if on else SOFT
		b.fill_b = YEL_B if on else null
		b.bc = YEL_BC if on else SOFT_BC
		b.shadow_c = YEL_E if on else SOFT_E
		var c = NAVY if on else Color(NAVY, 0.6)
		b.lbls[0][1] = c
		b.lbls[0][0].add_theme_color_override("font_color", c)
		b.queue_redraw()


func _diff_click(id):
	if game.difficulty != id:
		game.setDifficulty(id)
		_sfx("ui")
	renderDiff()


func _quit_click():
	# leaving a run from pause still banks the coins earned so far (likes + distance)
	game.save.likes += game.likeCount - game.likesBanked
	game.likesBanked = game.likeCount
	if game.has_method("bankDistCoins"):
		game.bankDistCoins()
	game.bankRunStats()
	game.persist()
	_sfx("ui")
	game.goMenu()


func _reset_click():
	var refund = permRefundTotal()
	if refund <= 0:
		resetArmed = false
	elif not resetArmed:
		resetArmed = true
		_sfx("ui")
		_buzz(10)
	else:
		for it in SHOP:
			if it.cat == "perm":
				game.save[it.k] = 0
		game.save.likes += refund
		resetArmed = false
		game.persist()
		_sfx("buy")
		_buzz(25)
	renderSheet()
	syncUI()


func _buy(i: int):
	resetArmed = false
	var it = SHOP[i]
	var lvl = int(game.save[it.k])
	if lvl >= it.max or game.save.likes < shopCost(it, lvl):
		return
	game.save.likes -= shopCost(it, lvl)
	game.save[it.k] = lvl + 1
	game.persist()
	_sfx("buy")
	_buzz(20)
	renderSheet()
	syncUI()


func _claim(i: int):
	resetArmed = false
	if game.save.m[i].p < game.mTarget(i):
		return
	game.save.likes += game.mReward(i)
	game.save.m[i].l += 1
	game.save.m[i].p = 0
	game.persist()
	_sfx("buy")
	_buzz(20)
	renderSheet()
	syncUI()


func _tab_click(t: String):
	resetArmed = false
	statsTab = t
	_sfx("ui")
	renderSheet()
	syncUI()


func _toggle(k: String):
	resetArmed = false
	if k == "music":
		game.save.music = not game.save.music
		game.persist()
		_sfx("ui")
	elif k == "sound":
		game.save.sound = not game.save.sound
		game.persist()
		_sfx("ui")
	elif k == "vib":
		game.save.vib = not game.save.vib
		game.persist()
		_buzz(30)
	elif k == "fs":
		var m = DisplayServer.window_get_mode()
		if m == DisplayServer.WINDOW_MODE_FULLSCREEN or m == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	renderSheet()
	syncUI()


# ======================================================================
# stats.js
# ======================================================================
func fmtNum(n) -> String:
	# Math.floor(n || 0).toLocaleString('cs-CZ'): groups of 3 separated by a non-breaking space
	var v = int(floor(float(n) if n != null else 0.0))
	var neg = v < 0
	var s = str(absi(v))
	var out = ""
	while s.length() > 3:
		out = "\u00a0" + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	out = s + out
	return ("-" + out) if neg else out


func _stat(k: String):
	var s = game.save.stats
	return s.get(k, 0) if s is Dictionary else 0


func achCount() -> int:
	var n = 0
	for a in ACHIEVEMENTS:
		if _stat(a.key) >= a.target:
			n += 1
	return n


func renderStatsSheet(tab: String) -> Array:
	var out = []
	var unlocked = achCount()
	var total = ACHIEVEMENTS.size()
	# tabs
	var tabs = hbox(6)
	for t in [["stats", "Statistiky"], ["ach", "Achievementy"]]:
		var on = tab == t[0]
		var parts = [lbl(t[1], 15, WHITE if on else Color(NAVY, 0.75), 900)]
		if t[0] == "ach":
			parts.append(box({"fill_a": YEL_A, "rad": pill(), "pad": Vector4(7, 1, 7, 1)}, [lbl(str(unlocked) + " / " + str(total), 11.5, NAVY, 900)]))
		var b = btn({"fill_a": NAVY if on else Color(0, 0, 0, 0), "rad": pill(), "pad": Vector4(6, 6, 6, 6)}, parts, 5)
		b.press_shift = 0.0
		b.stop = false
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var id = t[0]
		b.clicked.connect(func(): _tab_click(id))
		tabs.add_child(b)
	var tabBox = box({"fill_a": SOFT, "bw": 2.0, "bc": SOFT_BC, "rad": pill(), "pad": Vector4(3, 3, 3, 3)}, [tabs])
	out.append(marg(tabBox, 0, 4, 0, 10))
	if tab == "ach":
		var sumL = rich("Odemčeno [b][color=#c2410c]" + str(unlocked) + " / " + str(total) + "[/color][/b]", 14, 800, 900)
		var bar = Bar.new()
		bar.frac = float(unlocked) / total
		out.append(marg(box({"fill_a": ROW, "bw": 2.0, "bc": ROW_BC, "rad": pill(14), "pad": Vector4(12, 8, 12, 10)}, [vbox(0, [sumL, marg(bar, 0, 6, 0, 0)])]), 0, 0, 0, 10))
		for i in ACHIEVEMENTS.size():
			var a = ACHIEVEMENTS[i]
			var cur = int(floor(float(_stat(a.key))))
			var done = cur >= a.target
			var pct = minf(1.0, float(cur) / a.target)
			var ic = box({"fill_a": PALE if done else SOFT, "bw": 2.0,
				"bc": PALE_BC if done else SOFT_BC, "rad": pill(12)}, [lbl(a.ic, 21, WHITE, 400, false, {"align": HORIZONTAL_ALIGNMENT_CENTER})])
			ic.custom_minimum_size = Vector2(40, 40)
			ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var titleRow = HFlowContainer.new()
			titleRow.mouse_filter = Control.MOUSE_FILTER_IGNORE
			titleRow.add_theme_constant_override("h_separation", 6)
			titleRow.add_theme_constant_override("v_separation", 2)
			titleRow.add_child(lbl(a.title, 15, NAVY, 900))
			if done:
				var tg = box({"fill_a": GREEN, "rad": pill(), "pad": Vector4(6, 1, 6, 1)}, [lbl("★ SPLNĚNO", 10.5, WHITE, 900, false, {"spacing": 0})])
				tg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				titleRow.add_child(tg)
			var bar2 = Bar.new()
			bar2.frac = pct
			bar2.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var val = lbl(fmtNum(mini(cur, a.target)) + " / " + fmtNum(a.target), 12, Color(NAVY, 0.85), 900)
			var tx = vbox(0, [titleRow, marg(lbl(a.desc, 12.5, Color(NAVY, 0.72), 600, false, {"wrap": true}), 0, 1, 0, 0), marg(hbox(8, [bar2, val]), 0, 5, 0, 0)])
			tx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var row = box({"fill_a": Color("#e9f8e4") if done else ROW, "bw": 2.0,
				"bc": Color("#9bdc9a") if done else ROW_BC, "rad": pill(16), "pad": Vector4(10, 8, 10, 10)}, [hbox(11, [ic, tx])])
			out.append(marg(row, 0, 0, 0, 8))
	else:
		var grid = GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 8)
		grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for h in STATS_HIGHLIGHTS:
			var top = hbox(5, [lbl(h.ic, 12, WHITE, 700), lbl(h.label, 12, Color(NAVY, 0.72), 800)])
			var num = lbl(fmtNum(_stat(h.k)) + h.unit, 22, NAVY, 900)
			var t = box({"fill_a": ROW, "bw": 2.0, "bc": ROW_BC, "rad": pill(16), "pad": Vector4(12, 7, 12, 8)}, [vbox(0, [top, marg(num, 0, 1, 0, 0)])])
			t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(t)
		out.append(marg(grid, 0, 0, 0, 10))
		var lst = vbox(0)
		for i in STATS_ROWS.size():
			var r = STATS_ROWS[i]
			var ico = lbl(r.ic, 14, WHITE, 700, false, {"align": HORIZONTAL_ALIGNMENT_CENTER})
			ico.custom_minimum_size.x = 22
			var nm = lbl(r.label, 14, Color(NAVY, 0.85), 700, false, {"wrap": true})
			var v = lbl(fmtNum(_stat(r.k)), 16, NAVY, 900)
			var last = i == STATS_ROWS.size() - 1
			out_row(lst, hbox(10, [hbox(8, [ico, nm]), v]), last)
		out.append(marg(box({"fill_a": ROW, "bw": 2.0, "bc": ROW_BC, "rad": pill(16), "pad": Vector4(12, 2, 12, 2)}, [lst]), 0, 0, 0, 8))
	return out


func out_row(lst: VBoxContainer, h: HBoxContainer, last: bool):
	h.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lst.add_child(box({"pad": Vector4(0, 7, 0, 8 + (0 if last else 1)), "line_c": Color(NAVY, 0.1), "line_w": 0.0 if last else 1.0}, [h]))


# ======================================================================
func _process(delta):
	if not built:
		return
	if menu.visible:
		# @keyframes pulse { 50% { transform: scale(1.06) } }  1.3s ease-in-out infinite
		tapT = fmod(tapT + delta, 1.3)
		var k = 0.5 - 0.5 * cos(TAU * tapT / 1.3)
		tapLbl.scale = Vector2.ONE * (1.0 + 0.06 * k)

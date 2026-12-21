class_name Ctx2D
extends RefCounted
## A small HTML5 Canvas 2D compatible drawing context on top of RenderingServer canvas items.
##
## The game was written for <canvas>; this class keeps the same method / property names
## (fillStyle, beginPath, arc, fill, drawImage, createLinearGradient, save / restore, clip, ...)
## so the ported game code reads like the original. Paths are flattened to polygons in device
## space (the current transform is applied when a point is added, as in a browser), filled with
## Geometry2D triangulation and sent to the RenderingServer as triangle arrays.
##
## Offscreen canvases (document.createElement('canvas')) are Ctx2D.Surface objects: a SubViewport
## that renders its draw commands once and exposes the result as a texture.

# ---------------------------------------------------------------- shared resources
static var host: Node = null                  # node the SubViewports of surfaces are added to (set by the game)
static var _color_cache := {}
static var _grad_cache := {}
static var _grad_order: Array = []
static var _fonts := {}
static var _mats := []                         # [null, premult CanvasItemMaterial, radial ShaderMaterial]
static var _keep_res: Array = []

const GRAD_TEX_W := 256
const GRAD_CACHE_MAX := 600

static func _mat_rid(kind: int) -> RID:
	if _mats.is_empty():
		var pm := CanvasItemMaterial.new()
		pm.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
		var sh := Shader.new()
		sh.code = "shader_type canvas_item;\nvarying vec4 v_col;\nvoid vertex() { v_col = COLOR; }\nvoid fragment() {\n\tfloat t = clamp(length(UV), 0.0, 1.0);\n\tCOLOR = texture(TEXTURE, vec2(t, 0.5)) * v_col;\n}\n"
		var rm := ShaderMaterial.new()
		rm.shader = sh
		# kind 3: "world" meshes. Vertices are street coordinates (VERTEX = x, z; UV.x = height y; UV.y = the farthest z of the
		# polygon, for near culling); the perspective projection of the game (sx / projY, with the bend table) runs on the GPU.
		var wsh := Shader.new()
		wsh.code = """shader_type canvas_item;
render_mode skip_vertex_transform, unshaded;
uniform vec4 cam;    // vpX, horizonY, scaleX * F_PROJ, f * F_PROJ
uniform vec4 cam2;   // camLat, camH, K_CAM, NEAR
uniform vec4 xf_a;   // context transform: x axis, y axis
uniform vec2 xf_o;   // context transform: origin
uniform float cv_on;
uniform float cv[113];
float cvx(float z) {
	if (cv_on < 0.5) return 0.0;
	float f;
	if (z <= -8.0) f = 0.0;
	else if (z < 332.0) f = (z + 8.0) / 4.0;
	else f = 85.0 + (z - 332.0) / 24.0;
	if (f >= 112.0) return cv[112];
	int i = int(f);
	return mix(cv[i], cv[i + 1], f - float(i));
}
void vertex() {
	vec2 w = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	float zoff = w.y - VERTEX.y;
	float Z = max(cam2.w, w.y + cam2.z);
	vec2 s = vec2(cam.x + (w.x + cvx(w.y) - cam2.x) * cam.z / Z, cam.y + (cam2.y - UV.x) * cam.w / Z);
	if (UV.y + zoff + cam2.z < cam2.w) s = vec2(-1e5, -1e5);   // the whole polygon is behind the near plane
	VERTEX = vec2(xf_a.x * s.x + xf_a.z * s.y + xf_o.x, xf_a.y * s.x + xf_a.w * s.y + xf_o.y);
}
"""
		var wm := ShaderMaterial.new()
		wm.shader = wsh
		_mats = [null, pm, rm, wm]
	if kind == 0:
		return RID()
	return _mats[kind].get_rid()

## per-frame parameters of the world shader (kind 3)
static func set_world_params(cam: Vector4, cam2: Vector4, cv_on: bool, cv: PackedFloat32Array) -> void:
	var m: RID = _mat_rid(3)
	RenderingServer.material_set_param(m, "cam", cam)
	RenderingServer.material_set_param(m, "cam2", cam2)
	RenderingServer.material_set_param(m, "cv_on", 1.0 if cv_on else 0.0)
	if cv_on:
		RenderingServer.material_set_param(m, "cv", cv)

## builds a world mesh: pts = (x, z), uv = (y, farthest z of the polygon), triangle indices
static func make_world_mesh(pts: PackedVector2Array, uv: PackedVector2Array, cols: PackedColorArray, idx: PackedInt32Array) -> RID:
	var mesh := RenderingServer.mesh_create()
	var arr: Array = []
	arr.resize(RenderingServer.ARRAY_MAX)
	arr[RenderingServer.ARRAY_VERTEX] = pts
	arr[RenderingServer.ARRAY_TEX_UV] = uv
	arr[RenderingServer.ARRAY_COLOR] = cols
	arr[RenderingServer.ARRAY_INDEX] = idx
	RenderingServer.mesh_add_surface_from_arrays(mesh, RenderingServer.PRIMITIVE_TRIANGLES, arr)
	return mesh

## draws a world mesh shifted by (x_off, z_off) in street coordinates, in paint order with everything else
func drawWorldMesh(mesh: RID, x_off: float, z_off: float) -> void:
	var r := _ci(3)
	if not _world_xf_set:
		_world_xf_set = true
		var m: RID = Ctx2D._mat_rid(3)
		RenderingServer.material_set_param(m, "xf_a", Vector4(_xf.x.x, _xf.x.y, _xf.y.x, _xf.y.y))
		RenderingServer.material_set_param(m, "xf_o", _xf.origin)
	RenderingServer.canvas_item_add_mesh(r, mesh, Transform2D(Vector2(1, 0), Vector2(0, 1), Vector2(x_off, z_off)))

# ---------------------------------------------------------------- colors
static func parse_color(v) -> Color:
	if v is Color:
		return v
	if v == null:
		return Color(0, 0, 0, 0)
	var s: String = str(v)
	if _color_cache.has(s):
		return _color_cache[s]
	var c := _parse_css(s)
	if _color_cache.size() > 6000:
		_color_cache.clear()
	_color_cache[s] = c
	return c

static func _parse_css(s0: String) -> Color:
	var s := s0.strip_edges().to_lower()
	if s.begins_with("#"):
		var h := s.substr(1)
		if h.length() == 3 or h.length() == 4:
			var e := ""
			for ch in h:
				e += ch + ch
			h = e
		if h.length() == 6:
			return Color.html(h)
		if h.length() == 8:
			return Color.html(h)
		return Color.BLACK
	var p := s.find("(")
	if p > 0:
		var fn := s.substr(0, p).strip_edges()
		var inner := s.substr(p + 1, s.rfind(")") - p - 1).replace("/", ",")
		var parts := inner.split(",", false)
		if parts.size() < 3:
			parts = inner.split(" ", false)
		var vals: Array[float] = []
		var pct: Array[bool] = []
		for q in parts:
			var t := (q as String).strip_edges()
			if t.is_empty():
				continue
			pct.append(t.ends_with("%"))
			vals.append(t.trim_suffix("%").to_float())
		while vals.size() < 4:
			vals.append(1.0)
			pct.append(false)
		var a := vals[3] / 100.0 if pct[3] else vals[3]
		if fn.begins_with("rgb"):
			var r := vals[0] * 2.55 if pct[0] else vals[0]
			var g := vals[1] * 2.55 if pct[1] else vals[1]
			var b := vals[2] * 2.55 if pct[2] else vals[2]
			return Color(clampf(r / 255.0, 0, 1), clampf(g / 255.0, 0, 1), clampf(b / 255.0, 0, 1), clampf(a, 0, 1))
		if fn.begins_with("hsl"):
			return _hsl(vals[0], vals[1] / 100.0, vals[2] / 100.0, clampf(a, 0, 1))
	if s == "transparent":
		return Color(0, 0, 0, 0)
	return Color.from_string(s, Color.BLACK)

static func _hsl(h: float, sat: float, l: float, a: float) -> Color:
	h = fposmod(h, 360.0) / 360.0
	var q := l * (1.0 + sat) if l < 0.5 else l + sat - l * sat
	var p := 2.0 * l - q
	return Color(_hue(p, q, h + 1.0 / 3.0), _hue(p, q, h), _hue(p, q, h - 1.0 / 3.0), a)

static func _hue(p: float, q: float, t: float) -> float:
	t = fposmod(t, 1.0)
	if t < 1.0 / 6.0:
		return p + (q - p) * 6.0 * t
	if t < 0.5:
		return q
	if t < 2.0 / 3.0:
		return p + (q - p) * (2.0 / 3.0 - t) * 6.0
	return p

# ---------------------------------------------------------------- gradients / patterns
class Grad extends RefCounted:
	var radial := false
	var x0 := 0.0
	var y0 := 0.0
	var r0 := 0.0
	var x1 := 0.0
	var y1 := 0.0
	var r1 := 0.0
	var stops: Array = []      # [offset, Color]
	func addColorStop(o, c) -> void:
		stops.append([clampf(float(o), 0.0, 1.0), Ctx2D.parse_color(c)])

class Pattern extends RefCounted:
	var ctex: CanvasTexture
	var size := Vector2.ONE
	var xf := Transform2D.IDENTITY   # pattern space -> user space
	var premult := false
	## m: a Transform2D or anything with a, b, c, d, e, f (a DOMMatrix stand-in)
	func setTransform(m = null) -> void:
		if m == null:
			xf = Transform2D.IDENTITY
		elif m is Transform2D:
			xf = m
		else:
			xf = Transform2D(Vector2(m.a, m.b), Vector2(m.c, m.d), Vector2(m.e, m.f))

static func _grad_texture(g: Grad, remap_r0: float) -> Texture2D:
	var key := str(remap_r0)
	for s in g.stops:
		key += "|" + str(snappedf(s[0], 0.0001)) + ":" + (s[1] as Color).to_html(true)
	if _grad_cache.has(key):
		return _grad_cache[key]
	var st: Array = g.stops.duplicate()
	if remap_r0 > 0.0:
		for i in st.size():
			st[i] = [remap_r0 + st[i][0] * (1.0 - remap_r0), st[i][1]]
	# stable sort by offset (later stops with the same offset stay later)
	for i in range(1, st.size()):
		var j := i
		while j > 0 and st[j - 1][0] > st[j][0]:
			var tmp = st[j - 1]
			st[j - 1] = st[j]
			st[j] = tmp
			j -= 1
	var data := PackedByteArray()
	data.resize(GRAD_TEX_W * 4)
	var n := st.size()
	for i in GRAD_TEX_W:
		var t := float(i) / float(GRAD_TEX_W - 1)
		var c: Color
		if n == 0:
			c = Color(0, 0, 0, 0)
		elif t <= st[0][0]:
			c = st[0][1]
		elif t >= st[n - 1][0]:
			c = st[n - 1][1]
		else:
			var k := 1
			while k < n - 1 and st[k][0] < t:
				k += 1
			var a: Color = st[k - 1][1]
			var b: Color = st[k][1]
			var span: float = st[k][0] - st[k - 1][0]
			var u: float = 0.0 if span <= 0.0 else (t - st[k - 1][0]) / span
			# interpolate premultiplied (no dark fringes towards transparent stops)
			var pa := Color(a.r * a.a, a.g * a.a, a.b * a.a, a.a)
			var pb := Color(b.r * b.a, b.g * b.a, b.b * b.a, b.a)
			var pc := pa.lerp(pb, u)
			c = Color(pc.r / pc.a, pc.g / pc.a, pc.b / pc.a, pc.a) if pc.a > 0.0001 else Color(0, 0, 0, 0)
		data[i * 4] = clampi(int(c.r * 255.0 + 0.5), 0, 255)
		data[i * 4 + 1] = clampi(int(c.g * 255.0 + 0.5), 0, 255)
		data[i * 4 + 2] = clampi(int(c.b * 255.0 + 0.5), 0, 255)
		data[i * 4 + 3] = clampi(int(c.a * 255.0 + 0.5), 0, 255)
	var img := Image.create_from_data(GRAD_TEX_W, 1, false, Image.FORMAT_RGBA8, data)
	var tex := ImageTexture.create_from_image(img)
	_grad_cache[key] = tex
	_grad_order.append(key)
	if _grad_order.size() > GRAD_CACHE_MAX:
		_grad_cache.erase(_grad_order.pop_front())
	return tex

# ---------------------------------------------------------------- fonts / text
static func _font(weight: int, italic: bool) -> Font:
	var k := weight * 2 + (1 if italic else 0)
	if _fonts.has(k):
		return _fonts[k]
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Segoe UI", "Roboto", "Helvetica Neue", "Arial", "sans-serif"])
	f.font_weight = weight
	f.font_italic = italic
	f.allow_system_fallback = true
	f.oversampling = 1.0
	_fonts[k] = f
	return f

class ImgData extends RefCounted:
	var width := 0
	var height := 0
	var data := PackedByteArray()   # RGBA8; a value type in GDScript: write it back (img.data = d) after changing a copy

# ---------------------------------------------------------------- offscreen canvas
class Surface extends RefCounted:
	var vp: SubViewport
	var node: Node2D
	var texture: Texture2D
	var width := 0:
		set(v):
			width = maxi(0, int(v))
			_resize()
	var height := 0:
		set(v):
			height = maxi(0, int(v))
			_resize()
	var _ctx: Ctx2D = null
	var _keep: Array = []
	var _ready := false

	func _init(w: int = 300, h: int = 150) -> void:
		vp = SubViewport.new()
		vp.transparent_bg = true
		vp.disable_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
		vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
		node = Node2D.new()
		vp.add_child(node)
		if Ctx2D.host != null:
			Ctx2D.host.add_child(vp)
		texture = vp.get_texture()
		_ready = true
		width = w
		height = h

	func _resize() -> void:
		if not _ready:
			return
		vp.size = Vector2i(maxi(1, width), maxi(1, height))
		if _ctx != null:
			_ctx._clear_layers()
			_ctx._reset_state()
		_keep.clear()
		mark()

	func getContext(_type = "2d") -> Ctx2D:
		if _ctx == null:
			_ctx = Ctx2D.new()
			_ctx._bind(node.get_canvas_item(), self)
		return _ctx

	func mark() -> void:
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE

	## pixels of the canvas (renders it right away; slow, for one-off texture generation only)
	func read_image() -> Image:
		if _ctx != null:
			_ctx._flush_batch()
		mark()
		RenderingServer.force_draw(false)
		var img := texture.get_image()
		if img == null:
			img = Image.create_empty(maxi(1, width), maxi(1, height), false, Image.FORMAT_RGBA8)
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		return img

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE:
			if is_instance_valid(vp):
				vp.queue_free()

# ---------------------------------------------------------------- context state
var fillStyle = Color.BLACK:
	set(v):
		fillStyle = _paint(v)
var strokeStyle = Color.BLACK:
	set(v):
		strokeStyle = _paint(v)
var lineWidth := 1.0:
	set(v):
		var f := float(v)
		if f > 0.0 and is_finite(f):
			lineWidth = f
var lineCap := "butt"
var lineJoin := "miter"
var miterLimit := 10.0
var globalAlpha := 1.0:
	set(v):
		var f := float(v)
		if f >= 0.0 and f <= 1.0:
			globalAlpha = f
var font := "10px sans-serif"
var textAlign := "start"
var textBaseline := "alphabetic"
var direction := "ltr"
var imageSmoothingEnabled := true
var imageSmoothingQuality := "low"
var shadowBlur := 0.0
var shadowColor = "rgba(0,0,0,0)"
var shadowOffsetX := 0.0
var shadowOffsetY := 0.0
var globalCompositeOperation := "source-over"
var filter := "none"
var lineDashOffset := 0.0
var _surf: WeakRef = null
var canvas:                # the Surface this context draws into (null for the main screen)
	get:
		return _surf.get_ref() if _surf != null else null

var _xf := Transform2D.IDENTITY
var _clip = null           # null = no clip, else Array of PackedVector2Array in device space
var _stack: Array = []

var _root := RID()
var _layers: Array[RID] = []
var _layer_kind: Array[int] = []
var _li := -1
var _kind := -1

var _subs: Array = []      # finished subpaths: [PackedVector2Array, closed]
var _cur := PackedVector2Array()

# batch of solid-colour triangles (one RenderingServer call for many fills; flushed before any other draw)
var _bp := PackedVector2Array()
var _bc := PackedColorArray()
var _bi := PackedInt32Array()
var _bcol := PackedColorArray()
var _world_xf_set := false
static var _dirty: Array = []
const _B_MAX := 30000

## sends every pending batch to the RenderingServer (call once per frame after drawing)
static func flush_all() -> void:
	for c in _dirty:
		c._flush_batch()
	_dirty.clear()

func _flush_batch() -> void:
	if _bp.is_empty():
		return
	if _li >= 0:
		RenderingServer.canvas_item_add_triangle_array(_layers[_li], _bi, _bp, _bc)
	_bp.clear()
	_bc.clear()
	_bi.clear()

func _solid(p: PackedVector2Array, idx: PackedInt32Array, c: Color) -> void:
	if _kind != 0 or _li < 0:
		_ci(0)
	elif _surf != null:
		var cv = _surf.get_ref()
		if cv != null:
			cv.mark()
	var base := _bp.size()
	if base == 0:
		Ctx2D._dirty.append(self)
	elif base > _B_MAX:
		_flush_batch()
		base = 0
		Ctx2D._dirty.append(self)
	_bp.append_array(p)
	var n := p.size()
	if _bcol.size() != n:
		_bcol.resize(n)
	_bcol.fill(c)
	_bc.append_array(_bcol)
	if base == 0:
		_bi.append_array(idx)
	else:
		for i in idx:
			_bi.append(i + base)

func _bind(parent_item: RID, surface = null) -> void:
	_root = parent_item
	_surf = weakref(surface) if surface != null else null

## main screen: draw into children of this canvas item
func bind_canvas_item(parent_item: RID) -> void:
	_bind(parent_item, null)

## start a new frame on the main screen: drop last frame's commands and reset the state
func begin_frame() -> void:
	_world_xf_set = false
	_clear_layers()
	_reset_state()

func _reset_state() -> void:
	_xf = Transform2D.IDENTITY
	_clip = null
	_stack.clear()
	_subs.clear()
	_cur = PackedVector2Array()
	globalAlpha = 1.0
	fillStyle = Color.BLACK
	strokeStyle = Color.BLACK
	lineWidth = 1.0
	lineCap = "butt"
	lineJoin = "miter"
	textAlign = "start"
	textBaseline = "alphabetic"
	font = "10px sans-serif"

func _clear_layers() -> void:
	_bp.clear()
	_bc.clear()
	_bi.clear()
	for r in _layers:
		RenderingServer.canvas_item_clear(r)
	_li = -1
	_kind = -1

func _free_layers() -> void:
	for r in _layers:
		RenderingServer.free_rid(r)
	_layers.clear()
	_layer_kind.clear()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for r in _layers:
			if r.is_valid():
				RenderingServer.free_rid(r)

func _ci(kind: int) -> RID:
	if not _bp.is_empty():
		_flush_batch()
	if _surf != null:
		var cv = _surf.get_ref()
		if cv != null:
			cv.mark()
	if kind != _kind or _li < 0:
		_li += 1
		if _li >= _layers.size():
			var r := RenderingServer.canvas_item_create()
			RenderingServer.canvas_item_set_parent(r, _root)
			RenderingServer.canvas_item_set_draw_index(r, _li)
			_layers.append(r)
			_layer_kind.append(-1)
		if _layer_kind[_li] != kind:
			RenderingServer.canvas_item_set_material(_layers[_li], Ctx2D._mat_rid(kind))
			# world meshes are in street coordinates: their bounds say nothing about the screen, so never cull them
			RenderingServer.canvas_item_set_custom_rect(_layers[_li], kind == 3, Rect2(-1e6, -1e6, 2e6, 2e6))
			_layer_kind[_li] = kind
		_kind = kind
	return _layers[_li]

func _paint(v):
	if v is Grad or v is Pattern or v is Color:
		return v
	return Ctx2D.parse_color(v)

# ---------------------------------------------------------------- save / restore / transform
func save() -> void:
	_stack.append([_xf, _clip, fillStyle, strokeStyle, lineWidth, lineCap, lineJoin, globalAlpha, font, textAlign, textBaseline, shadowBlur, shadowColor, globalCompositeOperation, filter, imageSmoothingEnabled, miterLimit])

func restore() -> void:
	if _stack.is_empty():
		return
	var s: Array = _stack.pop_back()
	_xf = s[0]; _clip = s[1]; fillStyle = s[2]; strokeStyle = s[3]; lineWidth = s[4]; lineCap = s[5]
	lineJoin = s[6]; globalAlpha = s[7]; font = s[8]; textAlign = s[9]; textBaseline = s[10]; shadowBlur = s[11]
	shadowColor = s[12]; globalCompositeOperation = s[13]; filter = s[14]; imageSmoothingEnabled = s[15]; miterLimit = s[16]

func translate(x, y) -> void:
	_xf = _xf * Transform2D(Vector2(1, 0), Vector2(0, 1), Vector2(x, y))

func rotate(a) -> void:
	_xf = _xf * Transform2D(float(a), Vector2.ZERO)

func scale(x, y) -> void:
	_xf = _xf * Transform2D(Vector2(x, 0), Vector2(0, y), Vector2.ZERO)

## setTransform(a, b, c, d, e, f) or setTransform(matrix) with a Transform2D / {a,b,c,d,e,f}
func setTransform(a = null, b = 0.0, c = 0.0, d = 1.0, e = 0.0, f = 0.0) -> void:
	if a == null:
		_xf = Transform2D.IDENTITY
	elif a is Transform2D:
		_xf = a
	elif a is Dictionary or a is Object:
		_xf = Transform2D(Vector2(a.a, a.b), Vector2(a.c, a.d), Vector2(a.e, a.f))
	else:
		_xf = Transform2D(Vector2(a, b), Vector2(c, d), Vector2(e, f))

func transform(a, b, c, d, e, f) -> void:
	_xf = _xf * Transform2D(Vector2(a, b), Vector2(c, d), Vector2(e, f))

func resetTransform() -> void:
	_xf = Transform2D.IDENTITY

## returns {a, b, c, d, e, f} like DOMMatrix
func getTransform() -> Dictionary:
	return {"a": _xf.x.x, "b": _xf.x.y, "c": _xf.y.x, "d": _xf.y.y, "e": _xf.origin.x, "f": _xf.origin.y}

func _sc() -> float:
	return sqrt(absf(_xf.determinant()))

# ---------------------------------------------------------------- paths
func beginPath() -> void:
	_subs.clear()
	_cur = PackedVector2Array()

func _flush(closed: bool = false) -> void:
	if _cur.size() > 0:
		_subs.append([_cur, closed])
	_cur = PackedVector2Array()

func moveTo(x, y) -> void:
	_flush()
	_cur.append(_xf * Vector2(x, y))

func lineTo(x, y) -> void:
	_cur.append(_xf * Vector2(x, y))

func closePath() -> void:
	if _cur.size() > 0:
		var first := _cur[0]
		_flush(true)
		_cur.append(first)

## fast path (not in Canvas2D): moveTo(p[0]) + lineTo(p[1..]) + closePath() in one call
func addPoly(p: PackedVector2Array) -> void:
	if p.is_empty():
		return
	_flush()
	_cur = _xf * p
	var first := _cur[0]
	_flush(true)
	_cur.append(first)

func rect(x, y, w, h) -> void:
	_flush()
	_cur.append(_xf * Vector2(x, y))
	_cur.append(_xf * Vector2(x + w, y))
	_cur.append(_xf * Vector2(x + w, y + h))
	_cur.append(_xf * Vector2(x, y + h))
	_flush(true)
	_cur.append(_xf * Vector2(x, y))

func _segs(r_dev: float, sweep: float) -> int:
	if r_dev <= 0.5:
		return maxi(2, int(ceil(absf(sweep) / (PI / 3.0))))
	var th := 2.0 * sqrt(0.6 / r_dev)
	return clampi(int(ceil(absf(sweep) / th)), 2, 160)

func _sweep(a0: float, a1: float, ccw: bool) -> float:
	var d := a1 - a0
	if not ccw:
		if d >= TAU:
			return TAU
		d = fposmod(d, TAU)
		return d
	else:
		if -d >= TAU:
			return -TAU
		d = fposmod(-d, TAU)
		return -d

func arc(x, y, r, a0, a1, ccw = false) -> void:
	ellipse(x, y, r, r, 0.0, a0, a1, ccw)

func ellipse(x, y, rx, ry, rot, a0, a1, ccw = false) -> void:
	rx = maxf(0.0, float(rx))
	ry = maxf(0.0, float(ry))
	var sw := _sweep(float(a0), float(a1), bool(ccw))
	var n := _segs(maxf(rx, ry) * _sc(), sw)
	var cr := cos(float(rot))
	var sr := sin(float(rot))
	var c := Vector2(x, y)
	for i in n + 1:
		var a: float = a0 + sw * float(i) / float(n)
		var lx: float = rx * cos(a)
		var ly: float = ry * sin(a)
		_cur.append(_xf * (c + Vector2(lx * cr - ly * sr, lx * sr + ly * cr)))

func arcTo(x1, y1, x2, y2, r) -> void:
	var p1 := Vector2(x1, y1)
	var p2 := Vector2(x2, y2)
	if _cur.size() == 0:
		moveTo(x1, y1)
		return
	var p0: Vector2 = _xf.affine_inverse() * _cur[_cur.size() - 1]
	r = float(r)
	var v1 := p0 - p1
	var v2 := p2 - p1
	if r <= 0.0 or v1.length() < 1e-9 or v2.length() < 1e-9 or absf(v1.normalized().cross(v2.normalized())) < 1e-6:
		lineTo(x1, y1)
		return
	var n1 := v1.normalized()
	var n2 := v2.normalized()
	var ang := acos(clampf(n1.dot(n2), -1.0, 1.0))
	var d: float = r / tan(ang / 2.0)
	var t1 := p1 + n1 * d
	var t2 := p1 + n2 * d
	var bis := (n1 + n2).normalized()
	var c: Vector2 = p1 + bis * (r / sin(ang / 2.0))
	var s0: float = (t1 - c).angle()
	var s1: float = (t2 - c).angle()
	var sw := wrapf(s1 - s0, -PI, PI)
	lineTo(t1.x, t1.y)
	var n := _segs(r * _sc(), sw)
	for i in range(1, n + 1):
		var a: float = s0 + sw * float(i) / float(n)
		_cur.append(_xf * (c + Vector2(cos(a), sin(a)) * r))

func quadraticCurveTo(cx, cy, x, y) -> void:
	if _cur.size() == 0:
		_cur.append(_xf * Vector2(cx, cy))
	var p0 := _cur[_cur.size() - 1]
	var c := _xf * Vector2(cx, cy)
	var p := _xf * Vector2(x, y)
	var n := clampi(int((p0.distance_to(c) + c.distance_to(p)) / 6.0), 2, 40)
	for i in range(1, n + 1):
		var t := float(i) / float(n)
		var u := 1.0 - t
		_cur.append(p0 * (u * u) + c * (2.0 * u * t) + p * (t * t))

func bezierCurveTo(c1x, c1y, c2x, c2y, x, y) -> void:
	if _cur.size() == 0:
		_cur.append(_xf * Vector2(c1x, c1y))
	var p0 := _cur[_cur.size() - 1]
	var c1 := _xf * Vector2(c1x, c1y)
	var c2 := _xf * Vector2(c2x, c2y)
	var p := _xf * Vector2(x, y)
	var n := clampi(int((p0.distance_to(c1) + c1.distance_to(c2) + c2.distance_to(p)) / 6.0), 2, 48)
	for i in range(1, n + 1):
		var t := float(i) / float(n)
		var u := 1.0 - t
		_cur.append(p0 * (u * u * u) + c1 * (3.0 * u * u * t) + c2 * (3.0 * u * t * t) + p * (t * t * t))

func roundRect(x, y, w, h, radii = 0.0) -> void:
	var r: float = 0.0
	if radii is Array:
		r = float(radii[0]) if radii.size() > 0 else 0.0
	else:
		r = float(radii)
	r = minf(r, minf(absf(w), absf(h)) / 2.0)
	moveTo(x + r, y)
	lineTo(x + w - r, y)
	arc(x + w - r, y + r, r, -PI / 2.0, 0.0)
	lineTo(x + w, y + h - r)
	arc(x + w - r, y + h - r, r, 0.0, PI / 2.0)
	lineTo(x + r, y + h)
	arc(x + r, y + h - r, r, PI / 2.0, PI)
	lineTo(x, y + r)
	arc(x + r, y + r, r, PI, PI * 1.5)
	closePath()

func _polys() -> Array:
	var out: Array = []
	for s in _subs:
		if s[0].size() >= 3:
			out.append(s[0])
	if _cur.size() >= 3:
		out.append(_cur)
	return out

# ---------------------------------------------------------------- fill / stroke / clip
func fill(_rule = "nonzero") -> void:
	var polys := _polys()
	if polys.is_empty():
		return
	_fill_polys(polys, fillStyle, globalAlpha)

func stroke() -> void:
	for s in _subs:
		_stroke_pts(s[0], s[1])
	if _cur.size() > 1:
		_stroke_pts(_cur, false)

func clip(_rule = "nonzero") -> void:
	var polys := _polys()
	var region: Array = []
	if polys.size() == 1:
		region = [polys[0]]
	elif polys.size() > 1:
		region = [polys[0]]
		for i in range(1, polys.size()):
			var merged: Array = []
			for a in region:
				merged.append_array(Geometry2D.merge_polygons(a, polys[i]))
			region = _outer_only(merged)
	if _clip == null:
		_clip = region
	else:
		var out: Array = []
		for a in _clip:
			for b in region:
				out.append_array(_outer_only(Geometry2D.intersect_polygons(a, b)))
		_clip = out

func _outer_only(res: Array) -> Array:
	if res.size() <= 1:
		return res
	var cw := Geometry2D.is_polygon_clockwise(res[0])
	var out: Array = []
	for p in res:
		if Geometry2D.is_polygon_clockwise(p) == cw:
			out.append(p)
	return out

func _apply_clip(polys: Array) -> Array:
	if _clip == null:
		return polys
	var out: Array = []
	for p in polys:
		for c in _clip:
			out.append_array(_outer_only(Geometry2D.intersect_polygons(p, c)))
	return out

func fillRect(x, y, w, h) -> void:
	if w == 0 or h == 0:
		return
	var p := PackedVector2Array([_xf * Vector2(x, y), _xf * Vector2(x + w, y), _xf * Vector2(x + w, y + h), _xf * Vector2(x, y + h)])
	if _clip == null and fillStyle is Color and _xf.x.y == 0.0 and _xf.y.x == 0.0:
		var c: Color = fillStyle
		c.a *= globalAlpha
		if c.a <= 0.0:
			return
		_solid(p, _TRI_RECT, c)
		return
	_fill_polys([p], fillStyle, globalAlpha)

## fast path (not in Canvas2D): fill one polygon given in user space, without building a path.
## Same result as beginPath + moveTo/lineTo... + fillStyle = paint + fill().
func fillPoly(p: PackedVector2Array, paint) -> void:
	if p.size() < 3:
		return
	if not (paint is Color or paint is Grad or paint is Pattern):
		paint = Ctx2D.parse_color(paint)
	p = _xf * p
	if _clip == null and paint is Color:
		var c: Color = paint
		c.a *= globalAlpha
		if c.a <= 0.0:
			return
		var idx := _tri(p)
		if not idx.is_empty():
			_solid(p, idx, c)
			return
	_fill_polys([p], paint, globalAlpha)

func strokeRect(x, y, w, h) -> void:
	var p := PackedVector2Array([_xf * Vector2(x, y), _xf * Vector2(x + w, y), _xf * Vector2(x + w, y + h), _xf * Vector2(x, y + h)])
	_stroke_pts(p, true)

func clearRect(x, y, w, h) -> void:
	# only a clear of the whole canvas is supported (that is all the game uses)
	if canvas != null:
		_clear_layers()
		canvas._keep.clear()
		canvas.mark()

static var _TRI_RECT := PackedInt32Array([0, 1, 2, 0, 2, 3])

func _tri(p: PackedVector2Array) -> PackedInt32Array:
	if p.size() == 4:
		# convex quad fast path (most rects / strips)
		var a := (p[1] - p[0]).cross(p[2] - p[1])
		var b := (p[2] - p[1]).cross(p[3] - p[2])
		var c := (p[3] - p[2]).cross(p[0] - p[3])
		var d := (p[0] - p[3]).cross(p[1] - p[0])
		if (a > 0 and b > 0 and c > 0 and d > 0) or (a < 0 and b < 0 and c < 0 and d < 0):
			return _TRI_RECT
	return Geometry2D.triangulate_polygon(p)

func _fill_polys(polys: Array, paint, alpha: float) -> void:
	if alpha <= 0.0:
		return
	polys = _apply_clip(polys)
	for p0 in polys:
		var p: PackedVector2Array = p0
		if p.size() < 3:
			continue
		var idx := _tri(p)
		if idx.is_empty():
			# self-intersecting outline: let Clipper untangle it, then fill the pieces
			for q in Geometry2D.merge_polygons(p, PackedVector2Array()):
				var qi := Geometry2D.triangulate_polygon(q)
				if not qi.is_empty():
					_emit(q, qi, paint, alpha)
			continue
		_emit(p, idx, paint, alpha)

func _emit(p: PackedVector2Array, idx: PackedInt32Array, paint, alpha: float) -> void:
	if paint is Color:
		var c: Color = paint
		c.a *= alpha
		if c.a > 0.0:
			_solid(p, idx, c)
		return
	var cols := PackedColorArray()
	cols.resize(p.size())
	if paint is Grad:
		var g: Grad = paint
		if g.stops.is_empty():
			return
		cols.fill(Color(1, 1, 1, alpha))
		var inv := _xf.affine_inverse()
		if not g.radial:
			var d := Vector2(g.x1 - g.x0, g.y1 - g.y0)
			var l2 := d.length_squared()
			if l2 <= 0.0:
				return
			var m := Transform2D(Vector2(d.x / l2, 0), Vector2(d.y / l2, 0), Vector2(-(g.x0 * d.x + g.y0 * d.y) / l2, 0.5))
			var uv := (m * inv) * p
			var tex := Ctx2D._grad_texture(g, 0.0)
			RenderingServer.canvas_item_add_triangle_array(_ci(0), idx, p, cols, uv, PackedInt32Array(), PackedFloat32Array(), tex.get_rid())
		else:
			# concentric approximation (the outer circle's centre); the inner radius shifts the stops
			var r1 := maxf(0.0001, g.r1)
			var k := 1.0 / r1
			var m := Transform2D(Vector2(k, 0), Vector2(0, k), Vector2(-g.x1 * k, -g.y1 * k))
			var uv := (m * inv) * p
			var tex := Ctx2D._grad_texture(g, clampf(g.r0 / r1, 0.0, 0.999))
			RenderingServer.canvas_item_add_triangle_array(_ci(2), idx, p, cols, uv, PackedInt32Array(), PackedFloat32Array(), tex.get_rid())
	elif paint is Pattern:
		var pt: Pattern = paint
		var m := Transform2D(Vector2(1.0 / pt.size.x, 0), Vector2(0, 1.0 / pt.size.y), Vector2.ZERO) * pt.xf.affine_inverse() * _xf.affine_inverse()
		var uv := m * p
		if pt.premult:
			cols.fill(Color(alpha, alpha, alpha, alpha))
		else:
			cols.fill(Color(1, 1, 1, alpha))
		RenderingServer.canvas_item_add_triangle_array(_ci(1 if pt.premult else 0), idx, p, cols, uv, PackedInt32Array(), PackedFloat32Array(), pt.ctex.get_rid())

func _stroke_pts(src: PackedVector2Array, closed: bool) -> void:
	var n := src.size()
	if n < 2:
		return
	var w := lineWidth * _sc()
	if w <= 0.0:
		return
	var pts := src
	if closed and src[0] != src[n - 1]:
		pts = src.duplicate()
		pts.append(src[0])
		n += 1
	if strokeStyle is Color and _clip == null:
		var c: Color = strokeStyle
		c.a *= globalAlpha
		if c.a <= 0.0:
			return
		var ci := _ci(0)
		if lineCap == "square" and not closed:
			pts = pts.duplicate()
			pts[0] = pts[0] + (pts[0] - pts[1]).normalized() * w * 0.5
			pts[n - 1] = pts[n - 1] + (pts[n - 1] - pts[n - 2]).normalized() * w * 0.5
		RenderingServer.canvas_item_add_polyline(ci, pts, PackedColorArray([c]), w, w < 6.0)
		if w > 2.0:
			if lineCap == "round" and not closed:
				RenderingServer.canvas_item_add_circle(ci, pts[0], w * 0.5, c, w < 6.0)
				RenderingServer.canvas_item_add_circle(ci, pts[n - 1], w * 0.5, c, w < 6.0)
			if lineJoin == "round" and c.a > 0.98:
				for i in range(1, n - 1):
					RenderingServer.canvas_item_add_circle(ci, pts[i], w * 0.5, c, false)
		return
	# gradient / pattern stroke or clipped stroke: one quad per segment, filled like a shape
	var quads: Array = []
	var h := w * 0.5
	for i in n - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var d := b - a
		if d.length_squared() < 1e-8:
			continue
		var nn := Vector2(-d.y, d.x).normalized() * h
		var e := Vector2.ZERO
		if lineCap == "square" and not closed:
			e = d.normalized() * h
		quads.append(PackedVector2Array([a + nn - (e if i == 0 else Vector2.ZERO), b + nn + (e if i == n - 2 else Vector2.ZERO), b - nn + (e if i == n - 2 else Vector2.ZERO), a - nn - (e if i == 0 else Vector2.ZERO)]))
	if lineCap == "round" and not closed and w > 2.0:
		for q in [pts[0], pts[n - 1]]:
			var circ := PackedVector2Array()
			for k in 12:
				circ.append(q + Vector2(cos(k * TAU / 12.0), sin(k * TAU / 12.0)) * h)
			quads.append(circ)
	_fill_polys(quads, strokeStyle, globalAlpha)

# ---------------------------------------------------------------- gradients / patterns API
func createLinearGradient(x0, y0, x1, y1) -> Grad:
	var g := Grad.new()
	g.x0 = x0; g.y0 = y0; g.x1 = x1; g.y1 = y1
	return g

func createRadialGradient(x0, y0, r0, x1, y1, r1) -> Grad:
	var g := Grad.new()
	g.radial = true
	g.x0 = x0; g.y0 = y0; g.r0 = r0; g.x1 = x1; g.y1 = y1; g.r1 = r1
	return g

## img: a Texture2D or a Surface; only 'repeat' is supported
func createPattern(img, _rep = "repeat") -> Pattern:
	var p := Pattern.new()
	p.ctex = CanvasTexture.new()
	p.ctex.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	if img is Surface:
		p.ctex.diffuse_texture = img.texture
		p.size = Vector2(maxi(1, img.width), maxi(1, img.height))
		p.premult = true
	elif img is Texture2D:
		p.ctex.diffuse_texture = img
		p.size = img.get_size()
	return p

# ---------------------------------------------------------------- images
static func img_size(img) -> Vector2:
	if img is Surface:
		return Vector2(img.width, img.height)
	if img is Texture2D:
		return img.get_size()
	return Vector2.ZERO

## drawImage(img, dx, dy) / (img, dx, dy, dw, dh) / (img, sx, sy, sw, sh, dx, dy, dw, dh); img: Texture2D or Surface
func drawImage(img, a = null, b = null, c = null, d = null, e = null, f = null, g = null, h = null) -> void:
	if img == null or a == null or globalAlpha <= 0.0:
		return
	var tex: Texture2D
	var premult := false
	var size: Vector2
	if img is Surface:
		tex = img.texture
		premult = true
		size = Vector2(img.width, img.height)
	elif img is Texture2D:
		tex = img
		size = img.get_size()
	else:
		return
	if size.x <= 0 or size.y <= 0:
		return
	var s := Rect2(0, 0, size.x, size.y)
	var dr: Rect2
	if c == null:
		dr = Rect2(a, b, size.x, size.y)
	elif e == null:
		dr = Rect2(a, b, c, d)
	else:
		s = Rect2(a, b, c, d)
		dr = Rect2(e, f, g, h)
	if s.size.x == 0 or s.size.y == 0 or dr.size.x == 0 or dr.size.y == 0:
		return
	# clip the source rect to the image (and the destination with it), like a browser
	var s2 := Rect2(s.position.x, s.position.y, s.size.x, s.size.y)
	if s.size.x > 0 and s.size.y > 0:
		var cl := s.intersection(Rect2(Vector2.ZERO, size))
		if cl.size.x <= 0 or cl.size.y <= 0:
			return
		if cl != s:
			var kx := dr.size.x / s.size.x
			var ky := dr.size.y / s.size.y
			dr = Rect2(dr.position.x + (cl.position.x - s.position.x) * kx, dr.position.y + (cl.position.y - s.position.y) * ky, cl.size.x * kx, cl.size.y * ky)
			s2 = cl
	var pts := PackedVector2Array([_xf * dr.position, _xf * Vector2(dr.end.x, dr.position.y), _xf * dr.end, _xf * Vector2(dr.position.x, dr.end.y)])
	var u0 := s2.position.x / size.x
	var v0 := s2.position.y / size.y
	var ku := (s2.size.x / size.x) / dr.size.x
	var kv := (s2.size.y / size.y) / dr.size.y
	var m := Transform2D(Vector2(ku, 0), Vector2(0, kv), Vector2(u0 - dr.position.x * ku, v0 - dr.position.y * kv)) * _xf.affine_inverse()
	var polys: Array = _apply_clip([pts]) if _clip != null else [pts]
	var col := Color(globalAlpha, globalAlpha, globalAlpha, globalAlpha) if premult else Color(1, 1, 1, globalAlpha)
	var ci := _ci(1 if premult else 0)
	for p0 in polys:
		var p: PackedVector2Array = p0
		var idx := _tri(p)
		if idx.is_empty():
			continue
		var cols := PackedColorArray()
		cols.resize(p.size())
		cols.fill(col)
		RenderingServer.canvas_item_add_triangle_array(ci, idx, p, cols, m * p, PackedInt32Array(), PackedFloat32Array(), tex.get_rid())
	if canvas != null and img is Texture2D:
		canvas._keep.append(img)

## textured triangles (PORT extension, not in the browser API): pts in user space, uvs 0..1; img: Texture2D or Surface
func drawTriangles(img, pts: PackedVector2Array, uvs: PackedVector2Array, idx: PackedInt32Array) -> void:
	if img == null or pts.is_empty() or globalAlpha <= 0.0:
		return
	var premult: bool = img is Surface
	var tex: Texture2D = img.texture if premult else img
	var cols := PackedColorArray()
	cols.resize(pts.size())
	cols.fill(Color(globalAlpha, globalAlpha, globalAlpha, globalAlpha) if premult else Color(1, 1, 1, globalAlpha))
	RenderingServer.canvas_item_add_triangle_array(_ci(1 if premult else 0), idx, _xf * pts, cols, uvs, PackedInt32Array(), PackedFloat32Array(), tex.get_rid())

# ---------------------------------------------------------------- pixels
func createImageData(w, h) -> ImgData:
	var d := ImgData.new()
	d.width = int(w)
	d.height = int(h)
	d.data.resize(d.width * d.height * 4)
	return d

## reads the pixels of this context's Surface (renders it now; slow, use only when building textures)
func getImageData(x, y, w, h) -> ImgData:
	var d := ImgData.new()
	d.width = int(w)
	d.height = int(h)
	if canvas == null:
		d.data.resize(d.width * d.height * 4)
		return d
	var img: Image = canvas.read_image()
	var part := img.get_region(Rect2i(int(x), int(y), d.width, d.height))
	d.data = part.get_data()
	return d

func putImageData(d: ImgData, x, y) -> void:
	if d == null or d.width <= 0 or d.height <= 0:
		return
	var img := Image.create_from_data(d.width, d.height, false, Image.FORMAT_RGBA8, d.data)
	var tex := ImageTexture.create_from_image(img)
	var ci := _ci(0)
	RenderingServer.canvas_item_add_texture_rect(ci, Rect2(x, y, d.width, d.height), tex.get_rid())
	if canvas != null:
		canvas._keep.append(tex)
	else:
		Ctx2D._keep_res.append(tex)

# ---------------------------------------------------------------- text
var _font_key := ""
var _font_px := 10.0
var _font_obj: Font = null

func _font_now() -> Font:
	if _font_key != font or _font_obj == null:
		_font_key = font
		var weight := 400
		var italic := false
		var px := 10.0
		for tok in font.split(" ", false):
			var t: String = tok
			if t.ends_with("px"):
				px = t.trim_suffix("px").to_float()
			elif t == "bold" or t == "bolder":
				weight = 700
			elif t == "italic" or t == "oblique":
				italic = true
			elif t.is_valid_int():
				var wv := t.to_int()
				if wv >= 100 and wv <= 1000:
					weight = wv
		_font_px = maxf(1.0, px)
		_font_obj = Ctx2D._font(weight, italic)
	return _font_obj

func measureText(t) -> Dictionary:
	var f := _font_now()
	var s := str(t)
	var px := _font_px
	var size := maxi(1, int(round(px * 4.0)))
	return {"width": f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x / 4.0}

func _text(t, x, y, outline: bool) -> void:
	var s := str(t)
	if s.is_empty() or globalAlpha <= 0.0:
		return
	var f := _font_now()
	var k := maxf(0.05, _sc())
	var size := maxi(1, int(round(_font_px * k)))
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var ax := 0.0
	if textAlign == "center":
		ax = -w / 2.0
	elif textAlign == "right" or textAlign == "end":
		ax = -w
	var asc := f.get_ascent(size)
	var des := f.get_descent(size)
	var ay := 0.0
	if textBaseline == "middle":
		ay = (asc - des) / 2.0
	elif textBaseline == "top" or textBaseline == "hanging":
		ay = asc
	elif textBaseline == "bottom" or textBaseline == "ideographic":
		ay = -des
	var paint = strokeStyle if outline else fillStyle
	var c: Color
	if paint is Color:
		c = paint
	elif paint is Grad and not paint.stops.is_empty():
		c = paint.stops[0][1]
	else:
		c = Color.WHITE
	c.a *= globalAlpha
	var ci := _ci(0)
	# draw at device resolution: the transform is applied with the font scale taken out
	var xf := _xf * Transform2D(Vector2(1.0 / k, 0), Vector2(0, 1.0 / k), Vector2(x, y))
	RenderingServer.canvas_item_add_set_transform(ci, xf)
	var pos := Vector2(ax, ay)
	if outline:
		f.draw_string_outline(ci, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(1, int(round(lineWidth * k))), c)
	else:
		f.draw_string(ci, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, c)
	RenderingServer.canvas_item_add_set_transform(ci, Transform2D.IDENTITY)

func fillText(t, x, y, _max_w = null) -> void:
	_text(t, x, y, false)

func strokeText(t, x, y, _max_w = null) -> void:
	_text(t, x, y, true)

func setLineDash(_segments) -> void:
	pass

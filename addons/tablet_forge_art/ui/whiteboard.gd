# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 完整画板引擎：可作提醒手写板、简易图像编辑器（背景图 + 多工具 + 撤销）和快速画板。
## 笔画以 0..1 归一化坐标保存，窗口尺寸变化不丢位置；可离线导出合成图片。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")

signal strokes_changed
signal stroke_ended

const PALETTE := [Color("#F4F4F5"), Color("#9BE8CF"), Color("#9CC2FF"), Color("#FFCF7A"), Color("#FF8080"), Color("#D7B8FF")]

var allow_shapes: bool = true
var allow_eraser: bool = true
var allow_clear: bool = true
var show_grid: bool = true
var bg_color: Color = Color("#0A0B0D")
var bg_texture: Texture2D = null
var bg_image: Image = null
var bg_path: String = ""

var tool: String = "brush"
var color: Color = Color("#F4F4F5")
var brush_size: float = 4.0
var fill_shapes: bool = false
var strokes: Array = []
var undo_stack: Array = []

var _drawing: bool = false
var _active: Dictionary = {}
var _shape_start: Vector2 = Vector2.ZERO
var _shape_cur: Vector2 = Vector2.ZERO
var _eraser_pushed: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	clip_contents = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(200, 220)
	set_process_unhandled_input(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func set_tool(t: String) -> void:
	if t in ["line", "rect", "ellipse"] and not allow_shapes:
		t = "brush"
	if t == "eraser" and not allow_eraser:
		t = "brush"
	tool = t


func set_color(c: Color) -> void:
	color = c


func set_brush_size(s: float) -> void:
	brush_size = clampf(s, 1.0, 40.0)


func _norm(pos: Vector2) -> Vector2:
	if size.x <= 1.0 or size.y <= 1.0:
		return Vector2.ZERO
	return Vector2(clampf(pos.x / size.x, 0.0, 1.0), clampf(pos.y / size.y, 0.0, 1.0))


func _denorm(n: Vector2) -> Vector2:
	return Vector2(n.x * size.x, n.y * size.y)


func _size_n() -> float:
	var d := maxf(minf(size.x, size.y), 1.0)
	return brush_size / d


func _push_undo() -> void:
	undo_stack.append(strokes.duplicate(true))
	while undo_stack.size() > 40:
		undo_stack.pop_front()


func undo() -> bool:
	if undo_stack.is_empty():
		return false
	strokes = undo_stack.pop_back()
	queue_redraw()
	strokes_changed.emit()
	stroke_ended.emit()
	return true


func clear_strokes() -> void:
	if strokes.is_empty():
		return
	_push_undo()
	strokes = []
	queue_redraw()
	strokes_changed.emit()
	stroke_ended.emit()


func has_strokes() -> bool:
	return not strokes.is_empty()


func set_background_image(img: Image, source_path: String = "") -> void:
	bg_image = img.duplicate()
	bg_texture = ImageTexture.create_from_image(bg_image)
	bg_path = source_path
	strokes = []
	undo_stack.clear()
	queue_redraw()
	strokes_changed.emit()


func clear_background() -> void:
	bg_image = null
	bg_texture = null
	bg_path = ""
	queue_redraw()


func reset_board() -> void:
	strokes = []
	undo_stack.clear()
	bg_image = null
	bg_texture = null
	bg_path = ""
	_drawing = false
	_active = {}
	queue_redraw()


# ---------------------------------------------------------------------------
# 输入
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	# 原生触控：单指绘制/擦除映射为左键，双指忽略以免误画
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.index != 0:
			accept_event()
			return
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = st.pressed
		mb.position = st.position
		_gui_input(mb)
		accept_event()
		return
	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index != 0:
			accept_event()
			return
		var mm := InputEventMouseMotion.new()
		mm.position = sd.position
		mm.relative = sd.relative
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT
		_gui_input(mm)
		accept_event()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin(mb.position)
			else:
				_end(mb.position)
			accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _drawing and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_move(mm.position)
			accept_event()


func _begin(pos: Vector2) -> void:
	if _drawing:
		return
	var n := _norm(pos)
	_drawing = true
	if tool == "eraser":
		_active = {"tool": "eraser"}
		_eraser_pushed = false
		_erase_at(pos)
		return
	if tool == "brush":
		_active = {"tool": "brush", "color": color, "size_n": _size_n(), "points": [n]}
		queue_redraw()
		return
	_shape_start = n
	_shape_cur = n
	queue_redraw()


func _move(pos: Vector2) -> void:
	if not _drawing:
		return
	if tool == "eraser":
		_erase_at(pos)
		return
	var n := _norm(pos)
	if tool == "brush":
		var pts: Array = _active.get("points", [])
		if pts.is_empty() or _denorm(pts[pts.size() - 1]).distance_to(_denorm(n)) >= 1.2:
			pts.append(n)
			_active["points"] = pts
			queue_redraw()
	else:
		_shape_cur = n
		queue_redraw()


func _end(pos: Vector2) -> void:
	if not _drawing:
		return
	_drawing = false
	if tool == "eraser":
		if _eraser_pushed:
			stroke_ended.emit()
		_active = {}
		return
	if tool == "brush":
		var pts: Array = _active.get("points", [])
		if not pts.is_empty():
			_push_undo()
			strokes.append(_active.duplicate(true))
			_active = {}
			queue_redraw()
			strokes_changed.emit()
			stroke_ended.emit()
		_active = {}
		return
	_shape_cur = _norm(pos)
	if _shape_start.distance_to(_shape_cur) >= 0.004:
		_push_undo()
		strokes.append({"tool": tool, "color": color, "size_n": _size_n(), "filled": fill_shapes, "points": [_shape_start, _shape_cur]})
		queue_redraw()
		strokes_changed.emit()
		stroke_ended.emit()
	_shape_start = _shape_cur


func _erase_at(pos: Vector2) -> void:
	var n := _norm(pos)
	var rad := maxf(_size_n() * 1.3, 0.016)
	var kept: Array = []
	var removed := false
	for s in strokes:
		if _stroke_hit(s, n, rad):
			removed = true
		else:
			kept.append(s)
	if not removed:
		return
	if not _eraser_pushed:
		_push_undo()
		_eraser_pushed = true
	strokes = kept
	queue_redraw()
	strokes_changed.emit()


func _stroke_hit(s: Dictionary, n: Vector2, rad: float) -> bool:
	var thresh := rad + float(s.get("size_n", 0.01))
	var pts: Array = s.get("points", [])
	if pts.is_empty():
		return false
	if str(s.get("tool", "brush")) == "brush":
		for p in pts:
			if (p as Vector2).distance_to(n) <= thresh:
				return true
		return false
	if pts.size() < 2:
		return (pts[0] as Vector2).distance_to(n) <= thresh
	var a: Vector2 = pts[0]
	var b: Vector2 = pts[1]
	if str(s.get("tool", "")) == "line":
		return _dist_point_segment(n, a, b) <= thresh
	var r := Rect2(a, b - a).abs().grow(thresh)
	return r.has_point(n)


func _dist_point_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 <= 0.0000001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


# ---------------------------------------------------------------------------
# 预览绘制
# ---------------------------------------------------------------------------

func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, bg_color, true)
	if bg_texture != null:
		draw_texture_rect(bg_texture, rect, false)
	elif show_grid:
		var step := 28.0
		var dot := Color(1, 1, 1, 0.055)
		var y := step
		while y < size.y:
			var x := step
			while x < size.x:
				draw_circle(Vector2(x, y), 1.1, dot)
				x += step
			y += step
	for s in strokes:
		_draw_stroke(s)
	if _drawing and tool == "brush" and not _active.is_empty():
		_draw_stroke(_active)
	if _drawing and tool in ["line", "rect", "ellipse"]:
		var col := color
		if fill_shapes:
			col.a = 0.86
		_draw_shape(tool, _denorm(_shape_start), _denorm(_shape_cur), col, maxf(1.5, _size_n() * minf(size.x, size.y)), fill_shapes)
	# 细边框
	draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2(1, 1)), Color(1, 1, 1, 0.1), false, 1.0)


func _draw_stroke(s: Dictionary) -> void:
	var pts: Array = s.get("points", [])
	if pts.is_empty():
		return
	var col: Color = s.get("color", Color.WHITE)
	var width := maxf(1.5, float(s.get("size_n", 0.005)) * minf(size.x, size.y))
	var t := str(s.get("tool", "brush"))
	var raw: Array = []
	for p in pts:
		raw.append(_denorm(p))
	if t == "brush":
		if raw.size() == 1:
			draw_circle(raw[0], width * 0.5, col)
			return
		draw_polyline(PackedVector2Array(raw), col, width, true)
		for p in raw:
			draw_circle(p, width * 0.5, col)
	elif raw.size() >= 2:
		_draw_shape(t, raw[0], raw[1], col, width, bool(s.get("filled", false)))


func _draw_shape(t: String, p0: Vector2, p1: Vector2, col: Color, width: float, filled: bool) -> void:
	if t == "line":
		draw_line(p0, p1, col, width, true)
		return
	var r := Rect2(p0, p1 - p0).abs()
	if r.size.x < 0.5 and r.size.y < 0.5:
		return
	if t == "rect":
		if filled:
			draw_rect(r, col, true)
		else:
			draw_rect(r, col, false, width)
	elif t == "ellipse":
		var c := r.position + r.size * 0.5
		var rx := maxf(r.size.x * 0.5, 0.5)
		var ry := maxf(r.size.y * 0.5, 0.5)
		var poly := PackedVector2Array()
		var n := 56
		for i in range(n):
			var a := TAU * float(i) / n
			poly.append(Vector2(c.x + cos(a) * rx, c.y + sin(a) * ry))
		if filled:
			draw_colored_polygon(poly, col)
		else:
			var closed := PackedVector2Array(poly)
			closed.append(poly[0])
			draw_polyline(closed, col, width, true)


# ---------------------------------------------------------------------------
# 序列化 / 载入
# ---------------------------------------------------------------------------

func serialize_strokes() -> Array:
	var out: Array = []
	for s in strokes:
		var pts: Array = []
		for p in s.get("points", []):
			pts.append([float((p as Vector2).x), float((p as Vector2).y)])
		out.append({
			"tool": str(s.get("tool", "brush")),
			"color": (s.get("color", Color.WHITE) as Color).to_html(true),
			"size_n": float(s.get("size_n", 0.006)),
			"filled": bool(s.get("filled", false)),
			"points": pts
		})
	return out


func load_strokes(arr) -> void:
	strokes = []
	undo_stack.clear()
	if typeof(arr) != TYPE_ARRAY:
		queue_redraw()
		return
	for s in arr:
		if typeof(s) != TYPE_DICTIONARY:
			continue
		var pts: Array = []
		for p in s.get("points", []):
			if typeof(p) == TYPE_ARRAY and p.size() >= 2:
				pts.append(Vector2(clampf(float(p[0]), 0.0, 1.0), clampf(float(p[1]), 0.0, 1.0)))
			elif p is Vector2:
				pts.append(p)
		if pts.is_empty():
			continue
		var col := Color.from_string(str(s.get("color", "#ffffff")), Color.WHITE)
		strokes.append({
			"tool": str(s.get("tool", "brush")),
			"color": col,
			"size_n": float(s.get("size_n", 0.006)),
			"filled": bool(s.get("filled", false)),
			"points": pts
		})
	queue_redraw()


# ---------------------------------------------------------------------------
# 导出：背景图 + 笔画合成
# ---------------------------------------------------------------------------

func export_image(canvas_size: Vector2 = Vector2.ZERO) -> Image:
	var out_w := 0
	var out_h := 0
	var img: Image
	if canvas_size == Vector2.ZERO:
		canvas_size = size
	if bg_image != null:
		out_w = bg_image.get_width()
		out_h = bg_image.get_height()
		var mx := maxi(out_w, out_h)
		if mx > 2048:
			var sc := 2048.0 / float(mx)
			out_w = maxi(1, int(round(out_w * sc)))
			out_h = maxi(1, int(round(out_h * sc)))
		img = bg_image.duplicate()
		img.convert(Image.FORMAT_RGBA8)
		if img.get_width() != out_w or img.get_height() != out_h:
			img.resize(out_w, out_h, Image.INTERPOLATE_BILINEAR)
	else:
		var sw := maxf(canvas_size.x, 320.0)
		var sh := maxf(canvas_size.y, 200.0)
		var base_w := clampf(sw * 2.0, 640.0, 2048.0)
		out_w = int(round(base_w))
		out_h = int(round(base_w * sh / sw))
		if out_h > 2048:
			out_h = 2048
			out_w = maxi(1, int(round(2048.0 * sw / sh)))
		img = Image.create(out_w, out_h, false, Image.FORMAT_RGBA8)
		img.fill(bg_color)
	var scale_px := Vector2(float(out_w), float(out_h))
	for s in strokes:
		var col: Color = s.get("color", Color.WHITE)
		var width := maxf(1.0, float(s.get("size_n", 0.005)) * float(mini(out_w, out_h)))
		var raw: Array = []
		for p in s.get("points", []):
			raw.append((p as Vector2) * scale_px)
		var t := str(s.get("tool", "brush"))
		if t == "brush":
			if raw.size() == 1:
				_raster_disc(img, raw[0].x, raw[0].y, width * 0.5, col)
			else:
				for i in range(raw.size() - 1):
					_raster_line(img, raw[i], raw[i + 1], width, col)
		elif raw.size() >= 2:
			var filled := bool(s.get("filled", false))
			if filled:
				col.a *= 0.86
			if t == "line":
				_raster_line(img, raw[0], raw[1], width, col)
			elif t == "rect":
				var r := Rect2(raw[0], raw[1] - raw[0]).abs()
				_raster_rect(img, r, col, filled, width)
			elif t == "ellipse":
				var r2 := Rect2(raw[0], raw[1] - raw[0]).abs()
				_raster_ellipse(img, r2, col, filled, width)
	return img


func export_png_bytes() -> PackedByteArray:
	return export_image().save_png_to_buffer()


func _blend_px(img: Image, x: int, y: int, c: Color) -> void:
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
		return
	if c.a >= 0.999:
		img.set_pixel(x, y, Color(c.r, c.g, c.b, 1.0))
		return
	if c.a <= 0.001:
		return
	var base := img.get_pixel(x, y)
	var sa := c.a
	var da := base.a
	var oa := sa + da * (1.0 - sa)
	if oa <= 0.0001:
		img.set_pixel(x, y, Color(0, 0, 0, 0))
		return
	img.set_pixel(x, y, Color(
		(c.r * sa + base.r * da * (1.0 - sa)) / oa,
		(c.g * sa + base.g * da * (1.0 - sa)) / oa,
		(c.b * sa + base.b * da * (1.0 - sa)) / oa,
		oa
	))


func _raster_disc(img: Image, cx: float, cy: float, radius: float, col: Color) -> void:
	var r := maxf(radius, 0.5)
	for py in range(int(floor(cy - r)), int(ceil(cy + r)) + 1):
		for px in range(int(floor(cx - r)), int(ceil(cx + r)) + 1):
			if Vector2(px + 0.5 - cx, py + 0.5 - cy).length_squared() <= r * r:
				_blend_px(img, px, py, col)


func _raster_line(img: Image, p0: Vector2, p1: Vector2, width: float, col: Color) -> void:
	var dist := p0.distance_to(p1)
	var steps := maxi(1, int(ceil(dist)))
	var r := maxf(width * 0.5, 0.5)
	for i in range(steps + 1):
		var p := p0.lerp(p1, float(i) / steps)
		_raster_disc(img, p.x, p.y, r, col)


func _raster_rect(img: Image, r: Rect2, col: Color, filled: bool, width: float) -> void:
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	if filled:
		for py in range(int(ceil(r.position.y)), int(floor(r.end.y))):
			for px in range(int(ceil(r.position.x)), int(floor(r.end.x))):
				_blend_px(img, px, py, col)
		return
	var a := r.position
	var b := Vector2(r.end.x - 1, r.position.y)
	var c := r.end - Vector2(1, 1)
	var d := Vector2(r.position.x, r.end.y - 1)
	_raster_line(img, a, b, width, col)
	_raster_line(img, b, c, width, col)
	_raster_line(img, c, d, width, col)
	_raster_line(img, d, a, width, col)


func _raster_ellipse(img: Image, r: Rect2, col: Color, filled: bool, width: float) -> void:
	var cx := r.position.x + r.size.x * 0.5
	var cy := r.position.y + r.size.y * 0.5
	var rx := maxf(r.size.x * 0.5, 0.5)
	var ry := maxf(r.size.y * 0.5, 0.5)
	if filled:
		for py in range(int(floor(r.position.y)), int(ceil(r.end.y))):
			for px in range(int(floor(r.position.x)), int(ceil(r.end.x))):
				var nx := (px + 0.5 - cx) / rx
				var ny := (py + 0.5 - cy) / ry
				if nx * nx + ny * ny <= 1.0:
					_blend_px(img, px, py, col)
		return
	var perim := PI * (3.0 * (rx + ry) - sqrt((3.0 * rx + ry) * (rx + 3.0 * ry)))
	var steps := maxi(36, int(perim / 1.5))
	var prev := Vector2(cx + rx, cy)
	for i in range(1, steps + 1):
		var ang := TAU * float(i) / steps
		var pt := Vector2(cx + cos(ang) * rx, cy + sin(ang) * ry)
		_raster_line(img, prev, pt, width, col)
		prev = pt

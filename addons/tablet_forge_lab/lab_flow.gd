# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 开发 v3 · 空白画布：只有点阵纸面，不预置任何示例节点。
## 工具栏两个工具：
##   arrow  —— 点节点选中；点第一个目标再点第二个目标连成箭头；按住目标拖动。
##   create —— 点空白创建一个框；点框输入文字（由上层弹输入框）。
## 节点坐标 x / y 用 0..100 的百分比，换屏幕 / 换缩放都不跑偏。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")

signal node_clicked(id: String)
signal node_linked(a: String, b: String)
## 连线起点变化（箭头工具点第一个节点 / 取消时）——让上层始终与画布内部状态一致。
signal link_from_changed(from_id: String)
signal node_moved(id: String, nx: float, ny: float)
signal node_dblclick(id: String)
signal node_created(id: String)
signal blank_clicked()
signal blank_clicked_at(nx: float, ny: float)
## 长按（约 0.5 秒，没有移动）：上层用来就地弹出删除 / 操作确认
signal node_long_pressed(id: String)
signal blank_long_pressed(nx: float, ny: float)

const NODE_H_NORMAL := 54.0
const NODE_H_SUB := 68.0
const NODE_H_SMALL := 36.0
const ACCENT := Color("#4FA8E0")
const BLUE := Color("#9CC2FF")
const EDGE := Color("#59616E")

var nodes: Array = []
var edges: Array = []
var sel_id: String = ""
var tool: String = "arrow"
var editable: bool = false

var _font: Font
var _link_from: String = ""
var _pressed: bool = false
var _pressed_id: String = ""
var _pressed_pos: Vector2 = Vector2.ZERO
var _drag_active: bool = false
var _drag_grab: Vector2 = Vector2.ZERO
var _hover_id: String = ""
var _mouse_pos: Vector2 = Vector2.ZERO
var _dots_cache: Texture2D = null
var _dots_key: String = ""
var _sb_cache: Dictionary = {}
## 长按判定：按住不放且不移动即触发；触发后本次按压不再当点击处理
const HOLD_SECONDS := 0.5
const TAP_SLOP := 9.0
var _pressed_secs: float = 0.0
var _hold_done: bool = false
var _pending_create_id: String = ""
var _emulated_mouse: bool = true


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	focus_mode = Control.FOCUS_NONE
	_emulated_mouse = bool(ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true))
	# 只有按住待判定长按 / 待刷新进度环时才需要每帧；抬手即停，别在 60 帧预算里白跑
	set_process(false)


## 单指按住不动 = 长按（触发后就地弹操作条）；单指拖动 = 直接移动节点，不需要先切工具。
func _process(delta: float) -> void:
	# 只在「按住待判定长按」这段时间里跑，其他时候自己关掉，别占 60 帧预算
	if _drag_active or _hold_done or _pressed_secs >= HOLD_SECONDS:
		set_process(false)
	if not editable or not _pressed or _drag_active or _hold_done:
		return
	_pressed_secs += delta
	if _pressed_secs < HOLD_SECONDS:
		queue_redraw()
		return
	_hold_done = true
	set_process(false)
	var s: Vector2 = size
	if s.x <= 1.0 or s.y <= 1.0:
		return
	if _pressed_id != "":
		node_long_pressed.emit(_pressed_id)
	elif _pending_create_id == "":
		blank_long_pressed.emit(clampf(_pressed_pos.x / s.x * 100.0, 2.0, 84.0), clampf(_pressed_pos.y / s.y * 100.0, 2.0, 78.0))
	queue_redraw()


func set_state(p_nodes: Array, p_edges: Array, p_sel: String, p_link_from: String, p_tool: String, p_editable: bool) -> void:
	nodes = p_nodes
	edges = p_edges
	sel_id = p_sel
	_link_from = p_link_from
	match p_tool:
		"select", "link", "arrow":
			tool = "arrow"
		_:
			tool = p_tool
	editable = p_editable
	queue_redraw()


func refresh() -> void:
	queue_redraw()


func on_ui_scale_changed() -> void:
	queue_redraw()


# ---------------------------------------------------------------------------
# 对外接口
# ---------------------------------------------------------------------------

## 在指定百分比位置新建一个条目，返回其 id（兼容上层已有的 n1/n2 编号）
func add_node(nx: float, ny: float, title: String = "新条目") -> String:
	var mx: int = 0
	for n in nodes:
		if typeof(n) != TYPE_DICTIONARY:
			continue
		var sid: String = str(n.get("id", ""))
		if sid.begins_with("n") and sid.substr(1).is_valid_int():
			mx = maxi(mx, sid.substr(1).to_int())
	var id := "n%d" % (mx + 1)
	nodes.append({"id": id, "x": nx, "y": ny, "w": 190.0, "title": title, "sub": ""})
	sel_id = id
	queue_redraw()
	return id


func set_node_title(id: String, title: String) -> void:
	var n: Dictionary = _node_by_id(id)
	if not n.is_empty():
		n["title"] = title
		queue_redraw()


func set_node_sub(id: String, sub: String) -> void:
	var n: Dictionary = _node_by_id(id)
	if not n.is_empty():
		n["sub"] = sub
		queue_redraw()


func get_sel_id() -> String:
	return sel_id


# ---------------------------------------------------------------------------
# 几何
# ---------------------------------------------------------------------------

func _node_w(n: Dictionary) -> float:
	return float(n.get("w", 190.0)) * UIKit.ui_scale


func _node_size(n: Dictionary) -> Vector2:
	var fsz: int = UIKit.fs(14)
	var f: Font = UIKit.draw_font(self)
	var w: float = _node_w(n)
	var title := str(n.get("title", ""))
	var tw: float = f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x + 26.0 * UIKit.ui_scale
	var small: bool = bool(n.get("small", false))
	if small:
		return Vector2(maxf(w, tw), NODE_H_SMALL * UIKit.ui_scale)
	var sub := str(n.get("sub", ""))
	var h: float = (NODE_H_SUB if sub != "" else NODE_H_NORMAL) * UIKit.ui_scale
	if not small and w < tw and tw < 320.0 * UIKit.ui_scale:
		w = tw
	return Vector2(w, h)


func _node_rect(n: Dictionary) -> Rect2:
	var s: Vector2 = size
	var r: Vector2 = _node_size(n)
	return Rect2(float(n.get("x", 10.0)) / 100.0 * s.x, float(n.get("y", 10.0)) / 100.0 * s.y, r.x, r.y)


func _node_by_id(id: String) -> Dictionary:
	for n in nodes:
		if typeof(n) == TYPE_DICTIONARY and str(n.get("id", "")) == id:
			return n
	return {}


func node_at(pos: Vector2) -> String:
	for i in range(nodes.size() - 1, -1, -1):
		var n = nodes[i]
		if typeof(n) != TYPE_DICTIONARY:
			continue
		if _node_rect(n).has_point(pos):
			return str(n.get("id", ""))
	return ""


# ---------------------------------------------------------------------------
# 绘制
# ---------------------------------------------------------------------------

func _draw() -> void:
	var sc: float = UIKit.ui_scale
	var f: Font = UIKit.draw_font(self)
	_font = f
	var w: float = size.x
	var h: float = size.y
	if w < 40.0 or h < 40.0:
		return
	# 空白纸面 + 点阵网格：点阵缓存成一格小纹理，一次平铺绘制（原来每帧上千个 draw_rect，
	# 无显卡时就是这里的开销把帧率拖下去的）；性能受限模式直接只铺底色。
	draw_rect(Rect2(0, 0, w, h), Color("#0D0E11"), true)
	if not UIKit.perf_low:
		var tile: Texture2D = _dots_tile(sc)
		if tile != null:
			draw_texture_rect(tile, Rect2(0, 0, w, h), true)
	# 连线
	for e in edges:
		if typeof(e) != TYPE_ARRAY or (e as Array).size() < 2:
			continue
		var a: Dictionary = _node_by_id(str(e[0]))
		var b: Dictionary = _node_by_id(str(e[1]))
		if a.is_empty() or b.is_empty():
			continue
		_draw_edge(_node_rect(a), _node_rect(b), EDGE)
	# 连接预览线：从起点到鼠标
	if editable and _link_from != "" and _mouse_pos != Vector2.ZERO:
		var a: Dictionary = _node_by_id(_link_from)
		if not a.is_empty():
			var ar: Rect2 = _node_rect(a)
			var c: Vector2 = Vector2(ar.position.x + ar.size.x, ar.position.y + ar.size.y * 0.5)
			draw_dashed_line(c, _mouse_pos, Color(BLUE.r, BLUE.g, BLUE.b, 0.55), 1.5 * sc, 6.0 * sc, 4.0 * sc)
	# 节点
	for n in nodes:
		if typeof(n) == TYPE_DICTIONARY:
			_draw_node(n, f)


## 一格点阵（点 + 透明底），用 tiling 平铺整张画布
func _dots_tile(sc: float) -> Texture2D:
	var key: String = "%.3f" % sc
	if _dots_cache != null and _dots_key == key:
		return _dots_cache
	var cell: int = maxi(6, int(round(22.0 * sc)))
	var img := Image.create(cell, cell, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var d: int = maxi(1, int(round(1.5 * sc)))
	var ox: int = int(cell * 0.5)
	var oy: int = int(cell * 0.5)
	img.fill_rect(Rect2i(ox, oy, d, d), Color(1, 1, 1, 0.055))
	_dots_cache = ImageTexture.create_from_image(img)
	_dots_key = key
	return _dots_cache


## 样式盒缓存：key 含缩放，界面大小变了自然重建
func _sb(sc: float, key: String) -> StyleBoxFlat:
	var k: String = "%.3f|%s" % [sc, key]
	if _sb_cache.has(k):
		return _sb_cache[k]
	var sb := StyleBoxFlat.new()
	if key == "glow":
		sb.bg_color = Color(0, 0, 0, 0)
		sb.border_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.16)
		sb.set_border_width_all(int(5.0 * sc))
		sb.set_corner_radius_all(int(13.0 * sc))
	else:
		var parts: PackedStringArray = key.split("|")
		var bw: int = int(parts[1]) if parts.size() > 1 else 1
		var rad: int = int(parts[2]) if parts.size() > 2 else 10
		var bd: Color = Color(str(parts[3])) if parts.size() > 3 else Color("#25272C")
		var bg: Color = Color(str(parts[4])) if parts.size() > 4 else Color("#16181B")
		sb.bg_color = bg
		sb.border_color = bd
		sb.set_border_width_all(bw)
		sb.set_corner_radius_all(rad)
		sb.draw_center = sb.bg_color.a > 0.0 or bw == 0
		if _sb_cache.size() > 96:
			_sb_cache = {}
	_sb_cache[k] = sb
	return sb


func _draw_edge(ra: Rect2, rb: Rect2, col: Color) -> void:
	var p0: Vector2
	var p1: Vector2
	var c0: Vector2
	var c1: Vector2
	var sc: float = UIKit.ui_scale
	var gap: float = 3.0 * sc
	if rb.position.y > ra.position.y + ra.size.y - 6.0 * sc:
		p0 = Vector2(ra.position.x + ra.size.x * 0.5, ra.position.y + ra.size.y)
		p1 = Vector2(rb.position.x + rb.size.x * 0.5, rb.position.y - gap)
		var mid: float = (p0.y + p1.y) * 0.5
		c0 = Vector2(p0.x, mid)
		c1 = Vector2(p1.x, mid)
	elif rb.position.x >= ra.position.x + ra.size.x - 6.0 * sc:
		p0 = Vector2(ra.position.x + ra.size.x, ra.position.y + ra.size.y * 0.5)
		p1 = Vector2(rb.position.x - gap, rb.position.y + rb.size.y * 0.5)
		var mx: float = (p0.x + p1.x) * 0.5
		c0 = Vector2(mx, p0.y)
		c1 = Vector2(mx, p1.y)
	else:
		p0 = Vector2(ra.position.x + ra.size.x * 0.5, ra.position.y + ra.size.y)
		p1 = Vector2(rb.position.x + rb.size.x * 0.5, rb.position.y - gap)
		c0 = p0.lerp(p1, 0.33)
		c1 = p0.lerp(p1, 0.66)
	var pts: PackedVector2Array = PackedVector2Array()
	var seg: int = 18
	for i in range(seg + 1):
		var t: float = float(i) / float(seg)
		pts.append(p0.bezier_interpolate(c0, c1, p1, t))
	draw_polyline(pts, col, 1.7 * UIKit.ui_scale, true)
	var dir: Vector2 = (p1 - pts[pts.size() - 2]).normalized()
	if dir.length() < 0.01:
		dir = Vector2.DOWN
	var nrm := Vector2(-dir.y, dir.x)
	var a_len: float = 8.0 * UIKit.ui_scale
	var a_w: float = 4.5 * UIKit.ui_scale
	var tip: Vector2 = p1 + dir * 1.0
	draw_colored_polygon(PackedVector2Array([tip, p1 - dir * a_len + nrm * a_w, p1 - dir * a_len - nrm * a_w]), col)


func _draw_node(n: Dictionary, f: Font) -> void:
	var sc: float = UIKit.ui_scale
	var r: Rect2 = _node_rect(n)
	var id := str(n.get("id", ""))
	var small: bool = bool(n.get("small", false))
	var is_sel: bool = id == sel_id
	var is_from: bool = id == _link_from
	var bg: Color = Color("#16181B")
	var bd: Color = Color("#25272C")
	var bw: int = 1
	if is_from:
		bd = BLUE
		bw = 2
	elif is_sel:
		bd = ACCENT
		bw = 2
	elif id == _hover_id:
		bd = Color("#454A54")
	# 长按进度环：按住不动时就在节点右下角长出来，一眼看得出“再按一下就出删除条”
	if _pressed and id == _pressed_id and not _drag_active and _pressed_secs > 0.08:
		var prog: float = clampf(_pressed_secs / HOLD_SECONDS, 0.0, 1.0)
		var cc: Vector2 = Vector2(r.end.x - 11.0 * sc, r.end.y - 11.0 * sc)
		draw_circle(cc, 11.0 * sc, Color(0, 0, 0, 0.42))
		draw_arc(cc, 8.5 * sc, -PI / 2.0, -PI / 2.0 + TAU * prog, 24, ACCENT, 3.0 * sc, true)
	# 样式盒按「缩放 + 状态」缓存复用，避免每帧每个节点 new 两个 StyleBoxFlat
	if is_sel and not UIKit.perf_low:
		draw_style_box(_sb(sc, "glow"), r.grow(4.0 * sc))
	draw_style_box(_sb(sc, "bg|%d|%d|%s|%s" % [bw, int(10.0 * sc), bd.to_html(), bg.to_html()]), r)
	var pad_x: float = (10.0 if small else 12.0) * sc
	var title := str(n.get("title", ""))
	var sub := str(n.get("sub", ""))
	if small:
		var fsz: int = UIKit.fs(16)
		draw_string(f, Vector2(r.position.x, r.position.y + r.size.y * 0.5 + fsz * 0.36), title, HORIZONTAL_ALIGNMENT_CENTER, int(r.size.x), fsz, Color("#F2B84B"))
	else:
		var tsz: int = UIKit.fs(14)
		var ssz: int = UIKit.fs(11)
		var ty: float = r.position.y + 23.0 * sc if sub != "" else r.position.y + r.size.y * 0.5 + tsz * 0.36
		draw_string(f, Vector2(r.position.x + pad_x, ty), title, HORIZONTAL_ALIGNMENT_LEFT, int(r.size.x - pad_x * 2.0), tsz, Color("#F4F4F5"))
		if sub != "":
			var shown: String = sub
			var maxw: float = r.size.x - pad_x * 2.0
			if f.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, ssz).x > maxw:
				while shown.length() > 1 and f.get_string_size(shown + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, ssz).x > maxw:
					shown = shown.substr(0, shown.length() - 1)
				shown += "…"
			draw_string(f, Vector2(r.position.x + pad_x, ty + 16.0 * sc), shown, HORIZONTAL_ALIGNMENT_LEFT, int(maxw), ssz, Color("#858A94"))


# ---------------------------------------------------------------------------
# 交互：箭头 = 选中 / 连接 / 拖动；创建 = 点空白建框 / 点框输入
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if not editable:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		_handle_press(mb.position, mb.pressed)
		accept_event()
	elif event is InputEventMouseMotion:
		_handle_motion((event as InputEventMouseMotion).position)
	elif event is InputEventScreenTouch:
		# 没有开「触摸模拟鼠标」时才自己吃触摸事件，避免一次触摸被处理两遍
		if not _emulated_mouse:
			var st := event as InputEventScreenTouch
			_handle_press(st.position, st.pressed)
			accept_event()
	elif event is InputEventScreenDrag:
		if not _emulated_mouse:
			_handle_motion((event as InputEventScreenDrag).position)


## 单指 / 鼠标按住节点直接移动，不需要先切「箭头」工具
func _handle_motion(pos: Vector2) -> void:
	_mouse_pos = pos
	if _pressed and _pressed_id != "":
		if not _drag_active and pos.distance_to(_pressed_pos) > TAP_SLOP * UIKit.ui_scale:
			_drag_active = true
			var nd0: Dictionary = _node_by_id(_pressed_id)
			if not nd0.is_empty():
				# 抓取偏移必须用按下点算，否则第一帧移动节点会原地不动
				_drag_grab = _pressed_pos - _node_rect(nd0).position
		if _drag_active:
			var nd: Dictionary = _node_by_id(_pressed_id)
			var s: Vector2 = size
			if not nd.is_empty() and s.x > 10.0 and s.y > 10.0:
				var pt: Vector2 = pos - _drag_grab
				nd["x"] = clampf(pt.x / s.x * 100.0, 0.0, 86.0)
				nd["y"] = clampf(pt.y / s.y * 100.0, 0.0, 80.0)
				queue_redraw()
			accept_event()
			return
	var h: String = node_at(pos)
	if h != _hover_id:
		_hover_id = h
		queue_redraw()


## 统一的按下 / 抬起：点空白就地新建、点节点就地编辑、按住 0.5 秒 = 长按
func _handle_press(pos: Vector2, is_down: bool) -> void:
	if is_down:
		set_process(true)
		var id: String = node_at(pos)
		_pressed = true
		_pressed_id = id
		_pressed_pos = pos
		_pressed_secs = 0.0
		_hold_done = false
		_drag_active = false
		if tool == "create" and id == "":
			var s: Vector2 = size
			var nx: float = clampf(pos.x / maxf(s.x, 1.0) * 100.0, 2.0, 84.0)
			var ny: float = clampf(pos.y / maxf(s.y, 1.0) * 100.0, 2.0, 78.0)
			_pending_create_id = add_node(nx, ny)
			node_created.emit(_pending_create_id)
		queue_redraw()
		return
	if not _pressed:
		return
	var pid: String = _pressed_id
	if _drag_active and pid != "":
		var n: Dictionary = _node_by_id(pid)
		if not n.is_empty():
			node_moved.emit(pid, float(n.get("x", 0.0)), float(n.get("y", 0.0)))
	elif not _hold_done:
		if pid == "":
			if _pending_create_id == "":
				if _link_from != "":
					_link_from = ""
					link_from_changed.emit("")
				blank_clicked.emit()
		elif tool == "create":
			node_dblclick.emit(pid)
		elif _link_from == "" or _link_from == pid:
			_link_from = pid
			link_from_changed.emit(_link_from)
			sel_id = pid
			node_clicked.emit(pid)
		else:
			var a: String = _link_from
			_link_from = ""
			link_from_changed.emit("")
			node_linked.emit(a, pid)
	_pending_create_id = ""
	set_process(false)
	_pressed = false
	_pressed_id = ""
	_pressed_secs = 0.0
	_hold_done = false
	_drag_active = false
	queue_redraw()


## 外部指定连线起点（节点操作条上的「连线」按钮）
func begin_link(id: String) -> void:
	_link_from = id
	link_from_changed.emit(id)
	sel_id = id
	queue_redraw()


func clear_press() -> void:
	_pressed = false
	_pressed_id = ""
	_pressed_secs = 0.0
	_hold_done = false
	_drag_active = false

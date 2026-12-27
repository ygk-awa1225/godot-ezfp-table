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


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	focus_mode = Control.FOCUS_NONE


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
	# 空白纸面 + 点阵网格
	draw_rect(Rect2(0, 0, w, h), Color("#0D0E11"), true)
	var step: float = 22.0 * sc
	var dot := Color(1, 1, 1, 0.055)
	var y: float = step * 0.5
	while y < h:
		var x: float = step * 0.5
		while x < w:
			draw_rect(Rect2(x, y, 1.5, 1.5), dot, true)
			x += step
		y += step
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
	if is_sel:
		var glow := StyleBoxFlat.new()
		glow.bg_color = Color(0, 0, 0, 0)
		glow.border_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.16)
		glow.set_border_width_all(int(5.0 * sc))
		glow.set_corner_radius_all(int(13.0 * sc))
		draw_style_box(glow, r.grow(4.0 * sc))
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = bd
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(int(10.0 * sc))
	draw_style_box(sb, r)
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
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_mouse_pos = mm.position
		if tool == "arrow" and _pressed and _pressed_id != "":
			if not _drag_active and (mm.position - _pressed_pos).length() > 6.0 * UIKit.ui_scale:
				_drag_active = true
				var nd: Dictionary = _node_by_id(_pressed_id)
				if not nd.is_empty():
					# 抓取偏移必须用按下点算，否则第一帧移动节点会原地不动
					_drag_grab = _pressed_pos - _node_rect(nd).position
			if _drag_active:
				var nd: Dictionary = _node_by_id(_pressed_id)
				if not nd.is_empty():
					var s: Vector2 = size
					if s.x > 10.0 and s.y > 10.0:
						var p: Vector2 = mm.position - _drag_grab
						var nx: float = clampf(p.x / s.x * 100.0, 0.0, 86.0)
						var ny: float = clampf(p.y / s.y * 100.0, 0.0, 80.0)
						nd["x"] = nx
						nd["y"] = ny
						queue_redraw()
			accept_event()
			return
		var h: String = node_at(mm.position)
		if h != _hover_id:
			_hover_id = h
			queue_redraw()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			var id: String = node_at(mb.position)
			if tool == "create":
				if id == "":
					var nx: float = clampf(mb.position.x / maxf(size.x, 1.0) * 100.0, 2.0, 84.0)
					var ny: float = clampf(mb.position.y / maxf(size.y, 1.0) * 100.0, 2.0, 78.0)
					var nid: String = add_node(nx, ny)
					node_created.emit(nid)
				else:
					node_dblclick.emit(id)
				accept_event()
				return
			# arrow
			_pressed = true
			_pressed_id = id
			_pressed_pos = mb.position
			_drag_active = false
			accept_event()
		else:
			if tool == "arrow" and _pressed:
				var id: String = _pressed_id
				if _drag_active and id != "":
					var n: Dictionary = _node_by_id(id)
					if not n.is_empty():
						node_moved.emit(id, float(n.get("x", 0.0)), float(n.get("y", 0.0)))
				elif id == "":
					if _link_from != "":
						_link_from = ""
						link_from_changed.emit("")
					blank_clicked.emit()
				else:
					if _link_from == "" or _link_from == id:
						_link_from = id
						link_from_changed.emit(_link_from)
						sel_id = id
						node_clicked.emit(id)
					else:
						var a: String = _link_from
						_link_from = ""
						link_from_changed.emit("")
						node_linked.emit(a, id)
				queue_redraw()
			_pressed = false
			_pressed_id = ""
			_drag_active = false
			accept_event()

# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 开发 v2 · 节点流程图（自绘控件）：节点圆角块 + 贝塞尔连线箭头。
## 默认栏只读展示（可点选）；编辑栏可选中拖动 / 依次点两节点连线 / 显示连接手柄与「示例」角标。
## 节点坐标 x / y 用 0..100 的百分比（相对本控件左上角），这样换屏幕 / 换缩放都不跑偏。

const UIKit = preload("res://addons/tablet_forge/ui/ui_kit.gd")

signal node_clicked(id: String)
signal node_moved(id: String, nx: float, ny: float)
signal blank_clicked()

const NODE_H_NORMAL := 54.0
const NODE_H_SUB := 68.0
const NODE_H_SMALL := 36.0
const ACCENT := Color("#9BE8CF")
const BLUE := Color("#9CC2FF")
const EDGE := Color("#59616E")

var nodes: Array = []
var edges: Array = []
var sel_id: String = ""
var link_from: String = ""
var tool: String = "select"
var editable: bool = false
var show_rail_pad: bool = true

var _font: Font
var _drag_id: String = ""
var _drag_grab: Vector2 = Vector2.ZERO
var _drag_moved: bool = false
var _hover_id: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	focus_mode = Control.FOCUS_NONE


func set_state(p_nodes: Array, p_edges: Array, p_sel: String, p_link_from: String, p_tool: String, p_editable: bool) -> void:
	nodes = p_nodes
	edges = p_edges
	sel_id = p_sel
	link_from = p_link_from
	tool = p_tool
	editable = p_editable
	queue_redraw()


func refresh() -> void:
	queue_redraw()


func on_ui_scale_changed() -> void:
	queue_redraw()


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
	# 画布底 + 点阵网格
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
	# 节点
	for n in nodes:
		if typeof(n) == TYPE_DICTIONARY:
			_draw_node(n, f)
	# 选中节点时：编辑态在顶部给一句简短提示（不堆长说明）
	if editable and sel_id != "" and _node_by_id(sel_id).size() > 0:
		var tip := "已选中 · 右上角可改名 / 删除" if tool == "select" else ("连接：再点终点" if tool == "link" else "点节点选中")
		draw_string(f, Vector2(14.0 * sc, h - 12.0 * sc), tip, HORIZONTAL_ALIGNMENT_LEFT, int(w - 28.0 * sc), UIKit.fs(10), Color(1, 1, 1, 0.34))


func _draw_edge(ra: Rect2, rb: Rect2, col: Color) -> void:
	var p0: Vector2
	var p1: Vector2
	var c0: Vector2
	var c1: Vector2
	var sc: float = UIKit.ui_scale
	var gap: float = 3.0 * sc
	if rb.position.y > ra.position.y + ra.size.y - 6.0 * sc:
		# 目标在下方：从下边中点 → 上边中点，竖向 S 曲线
		p0 = Vector2(ra.position.x + ra.size.x * 0.5, ra.position.y + ra.size.y)
		p1 = Vector2(rb.position.x + rb.size.x * 0.5, rb.position.y - gap)
		var mid: float = (p0.y + p1.y) * 0.5
		c0 = Vector2(p0.x, mid)
		c1 = Vector2(p1.x, mid)
	elif rb.position.x >= ra.position.x + ra.size.x - 6.0 * sc:
		# 目标在右侧：右边中点 → 左边中点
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
	# 箭头：沿末端切线方向的小三角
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
	var is_from: bool = id == link_from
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
		# 选中柔光（画两层低透明描边代替 box-shadow）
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
		draw_string(f, Vector2(r.position.x, r.position.y + r.size.y * 0.5 + fsz * 0.36), title, HORIZONTAL_ALIGNMENT_CENTER, int(r.size.x), fsz, Color("#FFCF7A"))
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
	# 「示例」角标（仅示范占位节点；改名后自动消失）
	if bool(n.get("sample", false)):
		var tag := "示例"
		var tsz2: int = UIKit.fs(9)
		var tw: float = f.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, tsz2).x + 10.0 * sc
		var th: float = 15.0 * sc
		var tr := Rect2(r.position.x + r.size.x - tw * 0.55, r.position.y - th * 0.6, tw, th)
		var tsb := StyleBoxFlat.new()
		tsb.bg_color = Color("#1C1F23")
		tsb.border_color = Color("#25272C")
		tsb.set_border_width_all(1)
		tsb.set_corner_radius_all(int(th * 0.5))
		draw_style_box(tsb, tr)
		draw_string(f, Vector2(tr.position.x, tr.position.y + th * 0.5 + tsz2 * 0.36), tag, HORIZONTAL_ALIGNMENT_CENTER, int(tw), tsz2, Color("#858A94"))
	# 编辑态连接手柄（右侧小圆点）
	if editable and not small:
		var c: Vector2 = Vector2(r.position.x + r.size.x, r.position.y + r.size.y * 0.5)
		draw_circle(c, 5.0 * sc, Color("#101114"))
		draw_arc(c, 5.0 * sc, 0.0, TAU, 20, Color("#5D6673"), 1.5 * sc, true)


# ---------------------------------------------------------------------------
# 交互
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _drag_id != "" and editable and tool == "select":
			var n: Dictionary = _node_by_id(_drag_id)
			if n.is_empty():
				_drag_id = ""
				return
			var pos: Vector2 = mm.position - _drag_grab
			var s: Vector2 = size
			if s.x > 10.0 and s.y > 10.0:
				var nx: float = clampf(pos.x / s.x * 100.0, 0.0, 86.0)
				var ny: float = clampf(pos.y / s.y * 100.0, 0.0, 80.0)
				if absf(nx - float(n.get("x", 0.0))) > 0.01 or absf(ny - float(n.get("y", 0.0))) > 0.01:
					n["x"] = nx
					n["y"] = ny
					_drag_moved = true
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
			if id == "":
				blank_clicked.emit()
				accept_event()
				return
			node_clicked.emit(id)
			if editable and tool == "select":
				var n: Dictionary = _node_by_id(id)
				if not n.is_empty():
					_drag_id = id
					_drag_moved = false
					_drag_grab = mb.position - _node_rect(n).position
			accept_event()
		else:
			if _drag_id != "":
				var did: String = _drag_id
				var moved: bool = _drag_moved
				_drag_id = ""
				_drag_moved = false
				if moved:
					var n2: Dictionary = _node_by_id(did)
					if not n2.is_empty():
						node_moved.emit(did, float(n2.get("x", 0.0)), float(n2.get("y", 0.0)))
				accept_event()

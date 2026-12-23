# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 快速关卡画布：按比例自适应绘制瓦片与实体；左键 / 单指拖动绘制，右键擦除。
## 只在交互时重绘（没有 _process），大面积关卡也只画有颜色的格子，保持流畅。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const LevelStore = preload("res://addons/tablet_forge_core/core/level_store.gd")

signal edited

var app
var level_id: String = ""
var tool: String = "paint"   # paint / erase / object
var tile: int = 1
var obj_kind: String = "spawn"
var _hover := Vector2i(-1, -1)
var _painting: bool = false
var _touched: bool = false
var _last_cell := Vector2i(-2, -2)
var _cell_px: float = 16.0
var _origin: Vector2 = Vector2.ZERO
var _drag_tool: String = ""


func _init() -> void:
	focus_mode = Control.FOCUS_CLICK
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL


func setup(p_app, p_level_id: String) -> void:
	app = p_app
	level_id = p_level_id
	queue_redraw()


func set_level(p_level_id: String) -> void:
	level_id = p_level_id
	_last_cell = Vector2i(-2, -2)
	queue_redraw()


func set_tool(p_tool: String, p_tile: int = -1, p_kind: String = "") -> void:
	tool = p_tool
	if p_tile >= 0:
		tile = p_tile
	if p_kind != "":
		obj_kind = p_kind
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED or what == NOTIFICATION_VISIBILITY_CHANGED:
		queue_redraw()


func _lv() -> Dictionary:
	if app == null or app.levels == null or level_id == "":
		return {}
	return app.levels.get_level(level_id)


func _compute_fit(lv: Dictionary) -> void:
	var w := int(lv.get("width", 0))
	var h := int(lv.get("height", 0))
	if w <= 0 or h <= 0:
		return
	var pad := 8.0
	var avail_w := maxf(16.0, size.x - pad * 2.0)
	var avail_h := maxf(16.0, size.y - pad * 2.0)
	_cell_px = minf(avail_w / float(w), avail_h / float(h))
	_cell_px = maxf(_cell_px, 1.5)
	var board := Vector2(_cell_px * float(w), _cell_px * float(h))
	_origin = Vector2(round((size.x - board.x) * 0.5), round((size.y - board.y) * 0.5))


func _cell_at(pos: Vector2) -> Vector2i:
	var lv := _lv()
	if lv.is_empty():
		return Vector2i(-1, -1)
	var w := int(lv.get("width", 0))
	var h := int(lv.get("height", 0))
	var lp := pos - _origin
	if lp.x < 0.0 or lp.y < 0.0:
		return Vector2i(-1, -1)
	var cx := int(lp.x / _cell_px)
	var cy := int(lp.y / _cell_px)
	if cx < 0 or cy < 0 or cx >= w or cy >= h:
		return Vector2i(-1, -1)
	return Vector2i(cx, cy)


func _draw() -> void:
	var lv := _lv()
	if lv.is_empty():
		return
	_compute_fit(lv)
	var w := int(lv.get("width", 0))
	var h := int(lv.get("height", 0))
	var board := Rect2(_origin, Vector2(_cell_px * float(w), _cell_px * float(h)))
	# 画板底 + 边框
	draw_rect(board, Color("#0D131B"), true)
	draw_rect(board, UIKit.BORDER, false, 1.0)
	# 瓦片：只画非空格
	var tiles: Array = lv.get("tiles", [])
	for y in range(h):
		for x in range(w):
			var t := int(tiles[y * w + x])
			if t <= 0:
				continue
			var col := Color.from_string(LevelStore.tile_color(t), Color("#64748B"))
			var r := Rect2(_origin + Vector2(float(x) * _cell_px, float(y) * _cell_px), Vector2(_cell_px + 0.5, _cell_px + 0.5))
			draw_rect(r, col, true)
	# 网格线（格子够大才画，避免密到糊）
	if _cell_px >= 5.0:
		var grid_col := Color(0.55, 0.68, 0.82, 0.10)
		for x in range(w + 1):
			var gx := _origin.x + float(x) * _cell_px
			draw_line(Vector2(gx, _origin.y), Vector2(gx, _origin.y + float(h) * _cell_px), grid_col, 1.0)
		for y in range(h + 1):
			var gy := _origin.y + float(y) * _cell_px
			draw_line(Vector2(_origin.x, gy), Vector2(_origin.x + float(w) * _cell_px, gy), grid_col, 1.0)
	# 实体
	var font := get_theme_default_font()
	var fsize := clampi(int(_cell_px * 0.55), 8, 22)
	for o in lv.get("objects", []):
		var info: Dictionary = LevelStore.obj_info(str(o.get("kind", "")))
		var cx := _origin.x + (float(int(o.get("x", 0))) + 0.5) * _cell_px
		var cy := _origin.y + (float(int(o.get("y", 0))) + 0.5) * _cell_px
		var col2 := Color.from_string(str(info.get("color", "#94A3B8")), Color("#94A3B8"))
		var rad := maxf(3.0, _cell_px * 0.36)
		draw_circle(Vector2(cx, cy), rad, col2)
		draw_arc(Vector2(cx, cy), rad, 0.0, TAU, 20, Color(0.05, 0.07, 0.10, 0.85), maxf(1.0, rad * 0.12))
		var mark := str(info.get("mark", "?"))
		if _cell_px >= 10.0 and font != null:
			var ts := font.get_string_size(mark, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
			draw_string(font, Vector2(cx - ts.x * 0.5, cy + ts.y * 0.32), mark, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color("#050506"))
	# 悬停 / 正在绘制的格子高亮
	var hc := _cell_at(get_local_mouse_position()) if not _painting else _last_cell
	if hc.x >= 0 and hc.x < w and hc.y >= 0 and hc.y < h:
		var hr := Rect2(_origin + Vector2(float(hc.x) * _cell_px, float(hc.y) * _cell_px), Vector2(_cell_px, _cell_px + 0.5))
		if tool == "erase":
			draw_rect(hr, Color(1.0, 0.5, 0.5, 0.85), false, 2.0)
		elif tool == "object":
			var info2: Dictionary = LevelStore.obj_info(obj_kind)
			var col3 := Color.from_string(str(info2.get("color", "#94A3B8")), Color("#94A3B8"))
			draw_rect(hr, Color(col3.r, col3.g, col3.b, 0.35), true)
			draw_rect(hr, col3, false, 2.0)
		else:
			draw_rect(hr, UIKit.ACCENT, false, 2.0)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var cell := _cell_at(mm.position)
		if cell != _hover:
			_hover = cell
			queue_redraw()
		if _painting and _drag_tool != "object" and cell.x >= 0 and cell != _last_cell:
			_last_cell = cell
			_apply_cell(cell, false)
			_touched = true
			queue_redraw()
		accept_event()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var pos := mb.position
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var cell2 := _cell_at(pos)
				if cell2.x >= 0:
					_painting = true
					_drag_tool = tool
					_last_cell = cell2
					_apply_cell(cell2, tool == "erase")
					_touched = true
					queue_redraw()
			else:
				_end_stroke()
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			var cell3 := _cell_at(pos)
			if cell3.x >= 0:
				_erase_cell(cell3)
				_touched = true
				queue_redraw()
				_end_stroke()
			accept_event()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			var cell4 := _cell_at(st.position)
			if cell4.x >= 0:
				_painting = true
				_drag_tool = tool
				_last_cell = cell4
				_apply_cell(cell4, tool == "erase")
				_touched = true
				queue_redraw()
		else:
			_end_stroke()
		accept_event()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if _painting and _drag_tool != "object":
			var cell5 := _cell_at(sd.position)
			if cell5.x >= 0 and cell5 != _last_cell:
				_last_cell = cell5
				_apply_cell(cell5, _drag_tool == "erase")
				_touched = true
				queue_redraw()
		accept_event()


func _end_stroke() -> void:
	if not _painting:
		return
	_painting = false
	_last_cell = Vector2i(-2, -2)
	if _touched:
		_touched = false
		app.levels.save_data()
		edited.emit()
	queue_redraw()


func _apply_cell(cell: Vector2i, erase: bool) -> void:
	if app == null or app.levels == null or level_id == "":
		return
	if erase:
		_erase_cell(cell)
		return
	if tool == "object":
		app.levels.place_object(level_id, obj_kind, cell.x, cell.y, "", false)
		return
	var val: int = 0 if tool == "erase" else clampi(tile, 0, LevelStore.TILES.size() - 1)
	app.levels.set_tile(level_id, cell.x, cell.y, val, false)


func _erase_cell(cell: Vector2i) -> void:
	if app == null or app.levels == null or level_id == "":
		return
	# 右键 / 橡皮：优先擦掉该格实体，没有实体再清瓦片
	if app.levels.remove_object_at(level_id, cell.x, cell.y, false):
		return
	app.levels.set_tile(level_id, cell.x, cell.y, 0, false)

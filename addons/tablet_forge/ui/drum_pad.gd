# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 鼓分区（页面最下面的独立一条，不进卷帘）。
## 底鼓 / 军鼓 / 闭镲 / 开镲 × 每小节 16 步：点一格点亮 / 熄灭，按住横向划动可连涂（一次只记一步撤销）。
## 数据落在当前 Pattern 的鼓组轨道（instrument = drumkit）；没有鼓组轨道时第一次点会按需创建。

signal painted(edits: Array)

const UIKit = preload("res://addons/tablet_forge/ui/ui_kit.gd")

const LANES := [["kick", "底鼓"], ["snare", "军鼓"], ["hat", "闭镲"], ["openhat", "开镲"]]
const RULER_H := 16.0
const ROW_H := 21.0
const LABEL_W := 54.0
const COL_ACCENT := Color("#FFCF7A")

var grid: Dictionary = {}
var steps: int = 16
var play_step: int = -1
var active: bool = true

var _font: Font
var _painting: bool = false
var _paint_on: bool = true
var _stroke: Array = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_update_min_size()


func on_ui_scale_changed() -> void:
	_update_min_size()
	queue_redraw()


func label_w() -> float:
	return LABEL_W * UIKit.ui_scale


func row_h() -> float:
	return ROW_H * UIKit.ui_scale


func ruler_h() -> float:
	return RULER_H * UIKit.ui_scale


func _update_min_size() -> void:
	var h: float = ruler_h() + float(LANES.size()) * row_h() + 6.0
	var ms := Vector2(label_w() + 16 * 22.0 * UIKit.ui_scale, h)
	if custom_minimum_size != ms:
		custom_minimum_size = ms


## p_grid：{"kick": [bool × steps], ...}；缺的键自动补空。
func set_state(p_grid: Dictionary, p_steps: int, p_active: bool = true) -> void:
	steps = clampi(p_steps, 16, 128)
	active = p_active
	grid = {}
	for ln in LANES:
		var k: String = str(ln[0])
		var arr = p_grid.get(k, [])
		var out: Array = []
		for s in range(steps):
			out.append(bool(arr[s]) if typeof(arr) == TYPE_ARRAY and s < arr.size() else false)
		grid[k] = out
	_update_min_size()
	queue_redraw()


func set_grid(p_grid: Dictionary) -> void:
	var old_steps: int = steps
	set_state(p_grid, old_steps, active)


func set_play_step(step: int) -> void:
	if step == play_step:
		return
	play_step = step
	queue_redraw()


func _cell_w() -> float:
	return maxf((size.x - label_w() - 4.0) / float(maxi(steps, 1)), 4.0)


func _cell_at(pos: Vector2) -> Dictionary:
	if pos.x < label_w() or pos.y < ruler_h():
		return {}
	var cw: float = _cell_w()
	var col: int = int((pos.x - label_w()) / cw)
	var row: int = int((pos.y - ruler_h()) / row_h())
	if col < 0 or col >= steps or row < 0 or row >= LANES.size():
		return {}
	return {"row": row, "col": col, "key": str(LANES[row][0])}


func _is_on(key: String, col: int) -> bool:
	if not grid.has(key):
		return false
	var arr: Array = grid[key]
	return col >= 0 and col < arr.size() and bool(arr[col])


func _set_on(key: String, col: int, on: bool) -> void:
	if not grid.has(key):
		return
	var arr: Array = grid[key]
	if col >= 0 and col < arr.size():
		arr[col] = on


func _gui_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			var hit: Dictionary = _cell_at(mb.position)
			if hit.is_empty():
				return
			_painting = true
			_stroke = []
			_paint_on = not _is_on(str(hit["key"]), int(hit["col"]))
			_paint_cell(hit)
			accept_event()
		elif _painting:
			_painting = false
			var edits: Array = _stroke.duplicate(true)
			_stroke = []
			queue_redraw()
			if not edits.is_empty():
				painted.emit(edits)
			accept_event()
	elif event is InputEventMouseMotion and _painting:
		var mm := event as InputEventMouseMotion
		var hit2: Dictionary = _cell_at(mm.position)
		if not hit2.is_empty():
			_paint_cell(hit2)
		accept_event()


func _paint_cell(hit: Dictionary) -> void:
	var key: String = str(hit["key"])
	var col: int = int(hit["col"])
	if _is_on(key, col) == _paint_on:
		return
	_set_on(key, col, _paint_on)
	# 同格只记一次（这一笔里覆盖写最终状态）
	var found := false
	for e in _stroke:
		if str(e["drum"]) == key and int(e["step"]) == col:
			e["on"] = _paint_on
			found = true
			break
	if not found:
		_stroke.append({"drum": key, "step": col, "on": _paint_on})
	queue_redraw()


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 30.0 or h < 20.0:
		return
	var sc: float = UIKit.ui_scale
	var font: Font = _font if _font != null else UIKit.draw_font(self)
	_font = font
	var lw: float = label_w()
	var ruh: float = ruler_h()
	var rh: float = row_h()
	var cw: float = _cell_w()
	draw_rect(Rect2(0, 0, w, h), Color("#0D0C0A"), true)
	# 步号
	for s in range(steps):
		if s % 4 == 0:
			draw_string(font, Vector2(lw + float(s) * cw, ruh - 4.0 * sc), str(s), HORIZONTAL_ALIGNMENT_LEFT, cw * 2.0, UIKit.fs(9), Color(1, 1, 1, 0.45))
	for r in range(LANES.size()):
		var key: String = str(LANES[r][0])
		var y: float = ruh + float(r) * rh
		if r % 2 == 1:
			draw_rect(Rect2(lw, y, w - lw, rh), Color(1, 1, 1, 0.02), true)
		draw_string(font, Vector2(6.0 * sc, y + rh * 0.68), str(LANES[r][1]), HORIZONTAL_ALIGNMENT_LEFT, int(lw - 8.0 * sc), UIKit.fs(11), Color("#FFE2B0"))
		for s in range(steps):
			var x: float = lw + float(s) * cw
			var cell := Rect2(x + 1.0, y + 2.0, cw - 2.0, rh - 4.0)
			var on: bool = _is_on(key, s)
			var is_beat: bool = s % 4 == 0
			if on:
				draw_rect(cell, COL_ACCENT if is_beat else COL_ACCENT.darkened(0.12), true)
				draw_rect(cell, Color(1, 1, 1, 0.35), false, 1.0)
			else:
				draw_rect(cell, Color(1, 1, 1, 0.07 if is_beat else 0.04), true)
		draw_line(Vector2(lw, y + rh), Vector2(w, y + rh), Color(1, 1, 1, 0.05), 1.0)
	# 小节线
	var bar_h: float = float(LANES.size()) * rh
	for s in range(0, steps + 1, 16):
		var x2: float = lw + float(s) * cw
		draw_line(Vector2(x2, ruh), Vector2(x2, ruh + bar_h), Color(1, 1, 1, 0.2), 1.5)
	draw_line(Vector2(lw, ruh), Vector2(lw, ruh + bar_h), Color(1, 1, 1, 0.16), 1.0)
	# 播放头
	if play_step >= 0 and play_step < steps:
		var px: float = lw + float(play_step) * cw
		draw_rect(Rect2(px, ruh, cw, bar_h), Color(1, 1, 1, 0.1), true)
	if not active:
		draw_rect(Rect2(0, 0, w, h), Color(0, 0, 0, 0.35), true)
		draw_string(font, Vector2(lw + 8.0 * sc, ruh + rh * 2.0), "当前轨道不是鼓组：点下面的鼓格会自动切到鼓组轨道", HORIZONTAL_ALIGNMENT_LEFT, int(w - lw - 12.0), UIKit.fs(11), Color(1, 1, 1, 0.55))

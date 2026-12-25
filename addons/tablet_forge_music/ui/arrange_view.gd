# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## Main 编排（卷帘的特殊模式）—— 与卷帘共用同一块网格区、同一种深色网格与标尺：
## 第一行 Main 主旋律：把下面每个「乐段 n 旋律」素材块按住拖进 Main（按步自由定位，重叠拒绝），
## 松手处生成 clip；已有 clip 可左右拖动，长按打开该乐段去卷帘编辑；
## Main 与乐段旋律行高完全一致；时间轴支持横向滚动，拖到头自动加长。

signal clip_selected(idx: int)
signal src_selected(pat: int)
signal clip_move_requested(idx: int, new_start: int)
signal clip_add_requested(pat: int, start: int)
signal pattern_open_requested(pat: int)
signal notice(text: String)
signal view_changed(px: float)

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const MusicStudio = preload("res://addons/tablet_forge_core/core/music_studio.gd")

const BAR_STEPS := 16  # 仅作每 16 步一条的拍组标尺线，不用于拖动吸附
## 统一轨道尺寸：Main（主旋律）与乐段 1..N（旋律）行高完全一致，触控命中 ≥52px。
const LABEL_W := 96.0
const RULER_H := 26.0
const MAIN_H := 56.0
const SRC_H := 56.0
const LANE_GAP := 4.0
const BAR_MIN_W := 52.0
const BARS_BASE := 32
const BARS_MAX := 256

var clips: Array = []
var pats: Array = []
var pat_colors: Array = []
var tracks: Array = []
var steps: int = 16
var sel_clip: int = -1
var sel_src: int = 0
var play_step: int = -1
## 循环区间（A/B 点，单位：步）：与卷帘/波形共用同一时间轴，叠在标尺上。
var loop_enabled: bool = false
var loop_start_step: int = 0
var loop_end_step: int = 16
var bars: int = BARS_BASE
var extra_bars: int = 0
var view_px: float = 0.0
var zoom_mul: float = 1.0
var _touch_pts: Dictionary = {}
var _pinch_active: bool = false
var _pinch_dist: float = 0.0
var _pinch_mid: Vector2 = Vector2.ZERO

var _font: Font
var _drag: Dictionary = {}
var _drag_px: float = 0.0
## 触屏长按打开旋律卷帘（替代双击）
var _open_timer: Timer
var _open_pos: Vector2 = Vector2.ZERO
var _open_pat: int = -1
var _open_fired: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	resized.connect(_on_resized)
	_open_timer = Timer.new()
	_open_timer.one_shot = true
	_open_timer.wait_time = 0.55
	_open_timer.timeout.connect(_on_open_timer_timeout)
	add_child(_open_timer)


func _cancel_open_timer() -> void:
	if _open_timer != null:
		_open_timer.stop()
	_open_fired = false
	_open_pat = -1


func _on_open_timer_timeout() -> void:
	if _open_pat >= 0:
		_open_fired = true
		pattern_open_requested.emit(_open_pat)
		_drag = {}
		queue_redraw()


func _start_open_timer(pos: Vector2, pat: int) -> void:
	_cancel_open_timer()
	_open_pos = pos
	_open_pat = pat
	_open_timer.start()


func _on_resized() -> void:
	view_px = clampf(view_px, 0.0, max_view_px())
	view_changed.emit(view_px)
	queue_redraw()


func on_ui_scale_changed() -> void:
	view_px = clampf(view_px, 0.0, max_view_px())
	queue_redraw()


func label_w() -> float:
	return LABEL_W * UIKit.ui_scale


func ruler_h() -> float:
	return RULER_H * UIKit.ui_scale


func main_h() -> float:
	return MAIN_H * UIKit.ui_scale


func src_h() -> float:
	return SRC_H * UIKit.ui_scale


func bar_w() -> float:
	return BAR_MIN_W * UIKit.ui_scale * zoom_mul


func _bars_update() -> void:
	var mx: int = BARS_BASE
	for c in clips:
		if typeof(c) == TYPE_DICTIONARY:
			mx = maxi(mx, int(ceil(float(int(c.get("start", 0)) + int(c.get("len", BAR_STEPS))) / float(BAR_STEPS))) + 4)
	if loop_enabled:
		mx = maxi(mx, int(ceil(float(loop_end_step) / float(BAR_STEPS))) + 1)
	bars = clampi(mx + extra_bars, BARS_BASE, BARS_MAX)


## 所有素材行 + Main 需要的高度。
func content_h() -> float:
	return ruler_h() + main_h() + 8.0 * UIKit.ui_scale + float(maxi(pats.size(), 1)) * (src_h() + LANE_GAP * UIKit.ui_scale) + 4.0


func _update_min_size() -> void:
	var ms := Vector2(120.0, content_h())
	if not is_equal_approx(custom_minimum_size.y, ms.y) or not is_equal_approx(custom_minimum_size.x, ms.x):
		custom_minimum_size = ms


func set_state(p_clips: Array, p_pats: Array, p_steps: int, p_tracks: Array, p_colors: Array, p_sel_clip: int, p_sel_src: int, p_play_step: int = -1, p_extra_bars: int = -1) -> void:
	clips = p_clips
	pats = p_pats
	steps = clampi(p_steps, 16, MusicStudio.MAX_STEPS)
	tracks = p_tracks
	pat_colors = p_colors
	sel_clip = p_sel_clip
	sel_src = p_sel_src
	play_step = p_play_step
	if p_extra_bars >= 0:
		extra_bars = clampi(p_extra_bars, 0, BARS_MAX)
	_bars_update()
	_update_min_size()
	view_px = clampf(view_px, 0.0, max_view_px())
	queue_redraw()


func set_play_step(step: int) -> void:
	if step == play_step:
		return
	play_step = step
	queue_redraw()


## 设置循环区间（A/B 点，步为单位；end 为独占终点）。
func set_loop(enabled: bool, start_step: int, end_step: int) -> void:
	var ns: int = maxi(0, int(start_step))
	var ne: int = maxi(ns + 1, int(end_step))
	if loop_enabled == enabled and loop_start_step == ns and loop_end_step == ne:
		return
	loop_enabled = enabled
	loop_start_step = ns
	loop_end_step = ne
	_bars_update()
	_update_min_size()
	view_px = clampf(view_px, 0.0, max_view_px())
	queue_redraw()


func _view_w() -> float:
	return maxf(size.x - label_w() - 2.0, 10.0)


func content_w() -> float:
	return float(bars) * bar_w()


func max_view_px() -> float:
	return maxf(content_w() - _view_w(), 0.0)


func set_view_px(px: float) -> void:
	var nv: float = clampf(px, 0.0, max_view_px())
	if is_equal_approx(nv, view_px):
		return
	view_px = nv
	view_changed.emit(view_px)
	queue_redraw()


## 当前可视时间窗（步）：起始步、跨度步数（给顶部波形条对齐用）。
func visible_step_span() -> Vector2:
	var bw: float = bar_w()
	return Vector2(view_px / bw * float(BAR_STEPS), _view_w() / bw * float(BAR_STEPS))


func _main_y() -> float:
	return ruler_h() + 3.0 * UIKit.ui_scale


func _src_y(i: int) -> float:
	return _main_y() + main_h() + 6.0 * UIKit.ui_scale + float(i) * (src_h() + LANE_GAP * UIKit.ui_scale)


func _x_of_step(st: float) -> float:
	return label_w() + st / float(BAR_STEPS) * bar_w() - view_px


func _in_grid(pos: Vector2) -> bool:
	return pos.x >= label_w() and pos.x <= size.x - 2.0


func _bar_at(x: float) -> int:
	if x < label_w() or x > size.x - 2.0:
		return -1
	var bw: float = bar_w()
	return clampi(int(floor((x - label_w() + view_px) / bw)), 0, bars - 1)


## 自由步定位：不再按 16 步小节吸附，按住拖到哪一步就落在哪一步。
func _step_at(x: float) -> int:
	if x < label_w() or x > size.x - 2.0:
		return -1
	var step_w: float = bar_w() / float(BAR_STEPS)
	return maxi(0, int(floor((x - label_w() + view_px) / maxf(step_w, 0.01))))


func _in_main(pos: Vector2) -> bool:
	var y0: float = _main_y()
	return _in_grid(pos) and pos.y >= y0 and pos.y <= y0 + main_h()


func _src_lane_at(pos: Vector2) -> int:
	if not _in_grid(pos):
		return -1
	for i in range(pats.size()):
		var y0: float = _src_y(i)
		if pos.y >= y0 and pos.y <= y0 + src_h():
			return i
	return -1


func _clip_at(pos: Vector2) -> int:
	if not _in_main(pos):
		return -1
	var bw: float = bar_w()
	for i in range(clips.size()):
		var c: Dictionary = clips[i]
		var x0: float = _x_of_step(float(int(c.get("start", 0))))
		var w: float = maxf(float(int(c.get("len", BAR_STEPS))) / float(BAR_STEPS) * bw, 10.0)
		if pos.x >= x0 and pos.x <= x0 + w:
			return i
	return -1


func _can_place(start: int, len_steps: int, ignore_idx: int = -1) -> bool:
	for i in range(clips.size()):
		if i == ignore_idx:
			continue
		var c: Dictionary = clips[i]
		var cs: int = int(c.get("start", 0))
		var ce: int = cs + int(c.get("len", BAR_STEPS))
		if start < ce and cs < start + len_steps:
			return false
	return true


func _pat_name(pat_idx: int) -> String:
	if pat_idx >= 0 and pat_idx < pats.size():
		return "乐段 %d" % (pat_idx + 1)
	return "乐段"


func _pat_inst(pat_idx: int) -> String:
	if pat_idx >= 0 and pat_idx < pats.size():
		var d = (pats[pat_idx] as Dictionary).get("inst", "")
		return str(d)
	return ""


func _pat_color(pat_idx: int) -> Color:
	if pat_colors.is_empty():
		return Color("#4FA8E0")
	return pat_colors[abs(pat_idx) % pat_colors.size()]


func _pat_len(_pat_idx: int) -> int:
	return clampi(steps, 16, MusicStudio.MAX_STEPS)


func _src_block_rect(i: int) -> Rect2:
	var bw: float = bar_w()
	var pat_bars: int = maxi(1, int(ceil(float(_pat_len(i)) / float(BAR_STEPS))))
	var w: float = maxf(float(pat_bars) * bw, 64.0 * UIKit.ui_scale)
	return Rect2(label_w() + 1.0 - view_px, _src_y(i) + 2.0, minf(w - 2.0, _view_w()), src_h() - 4.0 * UIKit.ui_scale)


var _last_touch_ms: int = -10000


func _gui_input(event: InputEvent) -> void:
	# 原生触控：按住拖入轨道行、长按打开乐段，不依赖双击/右键
	if event is InputEventScreenTouch:
		_last_touch_ms = Time.get_ticks_msec()
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touch_pts[st.index] = st.position
		else:
			_touch_pts.erase(st.index)
		if _touch_pts.size() >= 2:
			_pinch_active = true
			_cancel_open_timer()
			var pts: Array = _touch_pts.values()
			_pinch_dist = (pts[0] as Vector2).distance_to(pts[1] as Vector2)
			_pinch_mid = ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5
			accept_event()
			return
		if _pinch_active:
			# 捏合后抬起一指即结束捏合，剩余手指的下一次拖动可直接生效
			_pinch_active = false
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
		_last_touch_ms = Time.get_ticks_msec()
		var sd := event as InputEventScreenDrag
		if _touch_pts.has(sd.index):
			_touch_pts[sd.index] = sd.position
		if _pinch_active and _touch_pts.size() >= 2:
			var pts: Array = _touch_pts.values()
			var d: float = (pts[0] as Vector2).distance_to(pts[1] as Vector2)
			var mid: Vector2 = ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5
			if _pinch_dist > 1.0:
				zoom_mul = clampf(zoom_mul * (d / _pinch_dist), 0.6, 2.5)
			_pinch_dist = d
			set_view_px(view_px - (mid.x - _pinch_mid.x))
			_pinch_mid = mid
			queue_redraw()
			accept_event()
			return
		var mm := InputEventMouseMotion.new()
		mm.position = sd.position
		mm.relative = sd.relative
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT
		_gui_input(mm)
		accept_event()
		return
	if Time.get_ticks_msec() - _last_touch_ms < 350:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			grab_focus()
			var ci: int = _clip_at(mb.position)
			if ci >= 0:
				var c: Dictionary = clips[ci]
				sel_clip = ci
				clip_selected.emit(ci)
				if mb.double_click:
					_cancel_open_timer()
					pattern_open_requested.emit(int(c.get("pat", 0)))
					accept_event()
					return
				_start_open_timer(mb.position, int(c.get("pat", 0)))
				var cur_step: int = int(c.get("start", 0))
				_drag = {"kind": "move", "clip": ci, "grab": _step_at(mb.position.x) - cur_step, "start_x": mb.position.x, "press_x": view_px, "moved": false}
				queue_redraw()
				accept_event()
				return
			if _in_main(mb.position):
				var stp: int = _step_at(mb.position.x)
				if stp >= 0 and sel_src >= 0 and sel_src < pats.size():
					var ln: int = _pat_len(sel_src)
					if _can_place(stp, ln):
						clip_add_requested.emit(sel_src, stp)
				accept_event()
				return
			var li: int = _src_lane_at(mb.position)
			if li >= 0:
				var r: Rect2 = _src_block_rect(li)
				if r.has_point(mb.position):
					sel_src = li
					src_selected.emit(li)
					_start_open_timer(mb.position, li)
					_drag = {"kind": "add", "pat": li, "start_x": mb.position.x, "press_x": view_px, "moved": false}
					queue_redraw()
				accept_event()
				return
		else:
			_cancel_open_timer()
			if not _open_fired:
				_finish_drag(mb.position)
			_open_fired = false
			accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _open_pat >= 0 and mm.position.distance_to(_open_pos) > 10.0 * UIKit.ui_scale:
			_cancel_open_timer()
		if not _drag.is_empty():
			if mm.position.distance_to(Vector2(float(_drag.get("start_x", 0.0)), mm.position.y)) > 6.0 * UIKit.ui_scale:
				_drag["moved"] = true
			_drag["px"] = clampf(float(_drag.get("press_x", 0.0)) - (mm.position.x - float(_drag.get("start_x", 0.0))), 0.0, max_view_px())
			queue_redraw()
			accept_event()
			return


func _finish_drag(pos: Vector2) -> void:
	if _drag.is_empty():
		return
	var d: Dictionary = _drag
	_drag = {}
	if not bool(d.get("moved", false)):
		queue_redraw()
		return
	var stp: int = _step_at(pos.x)
	if str(d["kind"]) == "move" and _in_main(pos) and stp >= 0:
		var ci: int = int(d["clip"])
		if ci >= 0 and ci < clips.size():
			var c: Dictionary = clips[ci]
			var target: int = maxi(0, stp - int(d.get("grab", 0)))
			if target != int(c.get("start", 0)) and _can_place(target, int(c.get("len", BAR_STEPS)), ci):
				clip_move_requested.emit(ci, target)
	elif str(d["kind"]) == "add":
		var pat: int = int(d["pat"])
		if _in_main(pos) and stp >= 0:
			var ln: int = _pat_len(pat)
			if _can_place(stp, ln):
				clip_add_requested.emit(pat, stp)
	queue_redraw()


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 40.0 or h < 30.0:
		return
	var sc: float = UIKit.ui_scale
	var font: Font = _font if _font != null else UIKit.draw_font(self)
	_font = font
	var lw: float = label_w()
	var ruh: float = ruler_h()
	var bw: float = bar_w()
	draw_rect(Rect2(0, 0, w, h), Color("#0C0D10"), true)
	draw_rect(Rect2(0, 0, w, ruh), Color("#0A0B0E"), true)
	# 时间轴标尺（按步编号，随横向滚动）
	var badge_xs: Array = []
	if loop_enabled:
		badge_xs = [_x_of_step(float(loop_start_step)), _x_of_step(float(loop_end_step))]
	var first_bar: int = int(floor(view_px / bw))
	var last_bar: int = mini(bars, int(ceil((view_px + _view_w()) / bw)) + 1)
	for b in range(first_bar, last_bar + 1):
		if b < 0 or b >= bars:
			continue
		var x: float = lw + float(b) * bw - view_px
		var is4: bool = b % 4 == 0
		var covered: bool = false
		for fx in badge_xs:
			if fx >= lw - 2.0 and fx <= w + 2.0:
				var bc: float = clampf(fx - 9.0 * sc, lw + 1.0, w - 18.0 * sc)
				if x + 3.0 * sc >= bc - 1.0 and x + 3.0 * sc <= bc + 18.0 * sc:
					covered = true
		if not covered:
			draw_string(font, Vector2(x + 3.0 * sc, ruh - 6.0 * sc), ("第 %d 步" % (b * BAR_STEPS + 1)) if is4 else str(b * BAR_STEPS + 1), HORIZONTAL_ALIGNMENT_LEFT, bw * 3.0, UIKit.fs(9), Color("#E6EDF3") if is4 else Color(1, 1, 1, 0.45))
		if b > 0:
			draw_line(Vector2(x, ruh), Vector2(x, h), Color(1, 1, 1, 0.2 if is4 else 0.07), 1.5 if is4 else 1.0)
	draw_line(Vector2(lw, ruh), Vector2(w, ruh), Color(1, 1, 1, 0.14), 1.0)
	# ---- 循环区间 A/B（BeepBox / FamiStudio 式区间括号）：标尺高亮 + 贯穿虚线与端点标记 ----
	if loop_enabled:
		var lx0: float = _x_of_step(float(loop_start_step))
		var lx1: float = _x_of_step(float(loop_end_step))
		var lx0c: float = clampf(lx0, lw, w)
		var lx1c: float = clampf(lx1, lw, w)
		if lx1c > lx0c:
			draw_rect(Rect2(lx0c, 0.0, lx1c - lx0c, ruh), Color(0.31, 0.66, 0.88, 0.20), true)
			draw_rect(Rect2(lx0c, ruh - 3.0 * sc, lx1c - lx0c, 3.0 * sc), Color("#4FA8E0"), true)
			draw_line(Vector2(lx0c, ruh), Vector2(lx0c, h), Color(0.31, 0.66, 0.88, 0.55), 1.0)
			draw_line(Vector2(lx1c, ruh), Vector2(lx1c, h), Color(0.31, 0.66, 0.88, 0.55), 1.0)
		for pair in [[lx0, "A"], [lx1, "B"]]:
			var fx: float = float(pair[0])
			if fx >= lw - 2.0 and fx <= w + 2.0:
				var fx_c: float = clampf(fx - 9.0 * sc, lw + 1.0, w - 18.0 * sc)
				draw_rect(Rect2(fx_c, 2.0 * sc, 18.0 * sc, ruh - 6.0 * sc), Color("#4FA8E0"), true)
				draw_string(font, Vector2(fx_c, ruh - 8.0 * sc), str(pair[1]), HORIZONTAL_ALIGNMENT_CENTER, 18.0 * sc, UIKit.fs(9), Color("#03101A"))

	# ---- Main 行（成品编排）----
	var my: float = _main_y()
	var mh: float = main_h()
	draw_rect(Rect2(lw, my, w - lw, mh), Color("#10131A"), true)
	for i in range(clips.size()):
		var c2: Dictionary = clips[i]
		var pat: int = int(c2.get("pat", 0))
		var x0: float = _x_of_step(float(int(c2.get("start", 0))))
		var cw: float = maxf(float(int(c2.get("len", BAR_STEPS))) / float(BAR_STEPS) * bw - 2.0, 10.0)
		if x0 + cw < lw or x0 > w:
			continue
		var cr := Rect2(maxf(x0 + 1.0, lw), my + 4.0 * sc, cw - (maxf(x0 + 1.0, lw) - (x0 + 1.0)), mh - 8.0 * sc)
		var col: Color = _pat_color(pat)
		draw_rect(cr, Color(col.r, col.g, col.b, 0.22), true)
		draw_rect(cr, col.lightened(0.2) if i == sel_clip else Color(col.r, col.g, col.b, 0.55), false, 2.0 if i == sel_clip else 1.0)
		draw_rect(Rect2(cr.position.x, cr.position.y, 3.0, cr.size.y), col, true)
		_draw_pat_ticks(cr, pat, int(c2.get("start", 0)), int(c2.get("len", BAR_STEPS)), col, 0.6)
		if cr.size.x >= 44.0 * sc:
			draw_string(font, Vector2(cr.position.x + 6.0 * sc, cr.position.y + 13.0 * sc), _pat_name(pat), HORIZONTAL_ALIGNMENT_LEFT, int(cr.size.x - 10.0), UIKit.fs(10), Color("#F2F6FC"))
	# 拖动中的落点预览（只在网格内画，不写文字）
	if not _drag.is_empty() and bool(_drag.get("moved", false)):
		var dk: String = str(_drag.get("kind", ""))
		if dk == "add":
			var pat2: int = int(_drag.get("pat", 0))
			var stp2: int = _step_at(float(_drag.get("start_x", 0.0)))
			if stp2 >= 0:
				var glen: int = _pat_len(pat2)
				var stt: int = stp2
				var okc: bool = _can_place(stt, glen)
				var gx0: float = _x_of_step(float(stt))
				var gw: float = float(glen) / float(BAR_STEPS) * bw
				var gcol: Color = Color("#4FA8E0") if okc else Color("#F2B84B")
				draw_rect(Rect2(maxf(gx0, lw), my + 4.0 * sc, minf(gw, w - maxf(gx0, lw)), mh - 8.0 * sc), Color(gcol.r, gcol.g, gcol.b, 0.14), true)
				draw_rect(Rect2(maxf(gx0, lw), my + 4.0 * sc, minf(gw, w - maxf(gx0, lw)), mh - 8.0 * sc), gcol, false, 1.5)

	# ---- 素材行：每个「调」一条（调里有哪些乐器就在左列写明）----
	for i in range(pats.size()):
		var sy: float = _src_y(i)
		var sh: float = src_h()
		if sy > h:
			break
		draw_rect(Rect2(lw, sy, w - lw, sh), Color(1, 1, 1, 0.028 if i % 2 == 0 else 0.012), true)
		var br: Rect2 = _src_block_rect(i)
		var pc: Color = _pat_color(i)
		draw_rect(br, Color(pc.r, pc.g, pc.b, 0.2), true)
		draw_rect(br, Color("#FFFFFF") if i == sel_src else Color(pc.r, pc.g, pc.b, 0.55), false, 2.0 if i == sel_src else 1.0)
		draw_rect(Rect2(br.position.x, br.position.y, 3.0, br.size.y), pc, true)
		_draw_pat_ticks(br, i, 0, _pat_len(i), pc, 0.7 if i == sel_src else 0.45)
		if br.size.x >= 82.0 * sc:
			draw_string(font, Vector2(br.position.x + 7.0 * sc, br.position.y + 14.0 * sc), "%s · %d 步" % [_pat_name(i), _pat_len(i)], HORIZONTAL_ALIGNMENT_LEFT, int(br.size.x - 12.0), UIKit.fs(10), Color("#EDF1F7"))
		elif br.size.x >= 30.0 * sc:
			draw_string(font, Vector2(br.position.x + 7.0 * sc, br.position.y + 14.0 * sc), _pat_name(i), HORIZONTAL_ALIGNMENT_LEFT, int(br.size.x - 8.0), UIKit.fs(10), Color("#EDF1F7"))
		draw_line(Vector2(lw, sy + sh), Vector2(w, sy + sh), Color(1, 1, 1, 0.05), 1.0)
	# 左列（固定，最后画，盖住滚到左边的轨道内容）
	draw_rect(Rect2(0, 0, lw, h), Color("#0E1015"), true)
	draw_rect(Rect2(0, 0, lw, ruh), Color("#0A0B0E"), true)
	draw_line(Vector2(lw, 0), Vector2(lw, h), Color(1, 1, 1, 0.18), 1.0)
	draw_line(Vector2(0, ruh), Vector2(lw, ruh), Color(1, 1, 1, 0.14), 1.0)
	draw_string(font, Vector2(6.0 * sc, my + mh * 0.5 + 4.0 * sc), "Main 主旋律", HORIZONTAL_ALIGNMENT_LEFT, int(lw - 8.0 * sc), UIKit.fs(11), Color("#E6EDF3"))
	for i in range(pats.size()):
		var sy2: float = _src_y(i)
		if sy2 > h:
			break
		var nm: String = "%s 旋律" % _pat_name(i)
		draw_string(font, Vector2(6.0 * sc, sy2 + src_h() * 0.5 + 4.0 * sc), nm, HORIZONTAL_ALIGNMENT_LEFT, int(lw - 8.0 * sc), UIKit.fs(10), _pat_color(i).lightened(0.15))
	# 播放头（跟随 Main）
	if play_step >= 0 and play_step < bars * BAR_STEPS + 4096:
		var px: float = _x_of_step(float(play_step))
		if px >= lw and px <= w:
			draw_line(Vector2(px, ruh), Vector2(px, h), Color("#4FA8E0"), 1.5)
	draw_line(Vector2(lw, ruh), Vector2(w, ruh), Color(1, 1, 1, 0.14), 1.0)


func _draw_pat_ticks(rect: Rect2, pat_idx: int, start_step: int, len_steps: int, col: Color, alpha: float) -> void:
	if pat_idx < 0 or pat_idx >= pats.size() or len_steps <= 0:
		return
	var data = (pats[pat_idx] as Dictionary).get("data", {})
	if typeof(data) != TYPE_DICTIONARY:
		return
	var n_tracks: int = maxi(tracks.size(), 1)
	var area_x: float = rect.position.x + 5.0
	var area_w: float = maxf(rect.size.x - 10.0, 1.0)
	var step_px: float = area_w / float(maxi(len_steps, 1))
	var ty0: float = rect.position.y + 17.0
	var area_h: float = maxf(rect.size.y - 19.0, 2.0)
	var lane: float = area_h / float(max(1, n_tracks))
	for ti in range(tracks.size()):
		var tid: String = str((tracks[ti] as Dictionary).get("id", ""))
		var d = data.get(tid, {})
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var notes: Array = d.get("notes", [])
		var ry: float = ty0 + float(ti) * lane
		for i in range(mini(len_steps, 4096)):
			var in_pat: int = (start_step + i) % maxi(steps, 1)
			if in_pat >= notes.size():
				continue
			if MusicStudio._note_list(notes[in_pat]).is_empty():
				continue
			draw_rect(Rect2(area_x + float(i) * step_px, ry, maxf(step_px - 0.4, 1.0), maxf(lane - 1.0, 1.0)), Color(col.r, col.g, col.b, alpha), true)

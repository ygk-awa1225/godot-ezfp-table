# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 钢琴卷帘（自绘控件，独立原创实现）—— v2「单声部卷帘」。
## 只画「当前打开」这个调、当前轨道自己的音符：一条声部、一个音色；
## 左侧是真正的半音钢琴键盘（白键满宽 / 黑键短一截，C 音标名，高音在上）；
## 不再把所有轨道叠进同一张卷帘，也不显示幽灵音符；鼓不进卷帘（在页面最下面鼓分区里点）。
## 连续绘制：按住拖动，笔经过的空格连续点亮并合并成一条长音符（长度 = 本次笔画长度，至少「步长」步）；
## 合并只发生在本次笔画内——画到已有音符边上就停，不吞并已有音符；步长在卷帘上方 ± 微调；
## 点已有音符选中后用步长 ± 改它的时值（拖右缘也行），拖音符本体移调/移位，右键删除；

signal cell_clicked(row_idx: int, step: int)
signal note_clicked(step: int, pitch: String)
signal note_foreign_clicked(step: int, track: int, pitch: String)
signal note_right_clicked(step: int, pitch: String)
signal note_drag_committed(step: int, new_step: int, new_len: int, pitch: String)
signal velocity_committed(step: int, vel: int)
## 每项 {"step": 起始步, "pitch": 音名, "len": 步数}：一条合并好的长音符
signal paint_committed(cells: Array)

const UIKit = preload("res://addons/tablet_forge/ui/ui_kit.gd")
const MusicStudio = preload("res://addons/tablet_forge/core/music_studio.gd")

const LABEL_W := 52.0
const RULER_H := 22.0
const VEL_H := 56.0
const CELL_MIN_W := 26.0
const ROW_H_MIN := 16.0
const ROW_H_MAX := 32.0
const RANGE_LOW_DEFAULT := 60   # C4
const RANGE_HIGH_DEFAULT := 72  # C5

var pattern: Dictionary = {}
var track_index: int = 0
var tracks: Array = []
var track_colors: Array = []
var steps: int = 16
## 纵轴 = 半音钢琴键盘，从低到高存放音名（如 C4, C#4, D4 ...）；视觉上高音在上。
var rows: Array = []
var notes: Array = []
var lens: Array = []
var vels: Array = []
var instrument: String = "pluck"
## 当前轨道自定义占空比（0 = 音色预设）；用于音符块上的波形纹路。
var duty_pct: float = 0.0
## 步长：新音符的基础时值（1..16 步）；按住拖得更长按拖出来的长度。
var paint_len: int = 2
var track_color: Color = Color("#9BE8CF")
var selected_step: int = -1
var play_step: int = -1
var show_velocity: bool = false
## 鼓组轨道：卷帘不画鼓（鼓在页面最下面的鼓分区），这里只显示提示。
var drum_mode: bool = false
var range_low: int = RANGE_LOW_DEFAULT
var range_high: int = RANGE_HIGH_DEFAULT

var _row_map: Dictionary = {}
var _hover_row: int = -1
var _hover_col: int = -1
var _press_step: int = -1
var _press_row: int = -1
var _press_pitch: String = ""
var _press_x: float = 0.0
var _press_mode: String = ""
var _press_offset: int = 0
var _press_len: int = 1
var _drag_active: bool = false
var _drag_delta: int = 0
var _vel_press: bool = false
var _vel_step: int = -1
var _vel_start: int = 100
var _vel_val: int = 100
var _painting: bool = false
var _paint_cells: Array = []
var _paint_last_row: int = -1
var _paint_last_col: int = -1
var _force_range: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_CLICK
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func label_w() -> float:
	return LABEL_W * UIKit.ui_scale


func ruler_h() -> float:
	return RULER_H * UIKit.ui_scale


func vel_h() -> float:
	return VEL_H * UIKit.ui_scale


func set_show_velocity(on: bool) -> void:
	if show_velocity == on:
		return
	show_velocity = on
	_update_min_size()
	queue_redraw()


func set_step_len(n: int) -> void:
	var nv: int = clampi(n, 1, 16)
	if nv != paint_len:
		paint_len = nv
		queue_redraw()


## 手动指定卷帘音域（MIDI 低/高）；不调用则按当前音符自动取 C4–C5 起步、够用就扩到完整八度。
func set_roll_range(low_midi: int, high_midi: int) -> void:
	_force_range = true
	range_low = clampi(mini(low_midi, high_midi), 12, 108)
	range_high = clampi(maxi(low_midi, high_midi), range_low, 120)


func on_ui_scale_changed() -> void:
	_update_min_size()
	queue_redraw()


func _update_min_size() -> void:
	var vis_rows: int = maxi(rows.size(), 13)
	var min_h: float = ruler_h() + vis_rows * ROW_H_MIN * UIKit.ui_scale + (vel_h() if show_velocity else 0.0) + 4.0
	var ms := Vector2(label_w() + steps * CELL_MIN_W * UIKit.ui_scale + 2.0, min_h)
	if custom_minimum_size != ms:
		custom_minimum_size = ms


static func _is_black(name: String) -> bool:
	return name.find("#") >= 0 or name.find("b") >= 0 and name.length() >= 2 and name.substr(1, 1) == "b"


## 根据当前轨道音符算卷帘音域：C4–C5 起步，音符超出时按完整八度向外扩（C 到 C）。
func _compute_range(track_notes: Array) -> Vector2i:
	if _force_range:
		return Vector2i(range_low, range_high)
	var lo: int = RANGE_LOW_DEFAULT
	var hi: int = RANGE_HIGH_DEFAULT
	for cell in track_notes:
		for nm in MusicStudio._note_list(cell):
			var m: int = MusicStudio.note_to_midi(str(nm))
			if m < 0:
				continue
			if m < lo:
				lo = int(floor(float(m) / 12.0)) * 12
			if m > hi:
				hi = int(floor(float(m) / 12.0)) * 12 + 12
	lo = clampi(lo, 12, 96)
	hi = clampi(hi, lo + 12, 108)
	return Vector2i(lo, hi)


func set_model(p_pattern: Dictionary, p_track: int, p_selected: int = -1, color: Color = Color("#9BE8CF"), p_colors: Array = []) -> void:
	pattern = p_pattern
	track_index = p_track
	track_color = color
	track_colors = p_colors
	selected_step = p_selected
	steps = clampi(int(pattern.get("steps", 16)), 16, 128)
	tracks = pattern.get("tracks", [])
	notes = []
	lens = []
	vels = []
	instrument = "pluck"
	drum_mode = false
	duty_pct = 0.0
	if track_index >= 0 and track_index < tracks.size():
		var tr: Dictionary = tracks[track_index]
		notes = tr.get("notes", [])
		lens = tr.get("lens", [])
		vels = tr.get("vels", [])
		instrument = str(tr.get("instrument", "pluck"))
		duty_pct = float(tr.get("duty", 0.0))
		drum_mode = instrument == "drumkit"
	var mel_notes: Array = [] if drum_mode else notes
	# ---- 单声部：纵轴只放当前轨道的半音钢琴键盘（高音在上）----
	rows = []
	if not drum_mode:
		var rng: Vector2i = _compute_range(mel_notes)
		range_low = rng.x
		range_high = rng.y
		for m in range(range_low, range_high + 1):
			rows.append(MusicStudio.midi_to_note(m))
	_row_map = {}
	for i in range(rows.size()):
		_row_map[str(rows[i])] = i
	_vel_press = false
	_vel_step = -1
	_painting = false
	_press_step = -1
	_drag_active = false
	_paint_cells.clear()
	_paint_last_row = -1
	_paint_last_col = -1
	_update_min_size()
	queue_redraw()


func set_selected(step: int) -> void:
	selected_step = step
	queue_redraw()


func set_play_step(step: int) -> void:
	if step == play_step:
		return
	play_step = step
	queue_redraw()


func _row_h() -> float:
	var sc: float = UIKit.ui_scale
	var extra: float = vel_h() if show_velocity else 0.0
	var avail: float = maxf(size.y - ruler_h() - extra - 4.0, 1.0)
	return clampf(avail / float(maxi(rows.size(), 1)), ROW_H_MIN * sc, ROW_H_MAX * sc)


func _cell_w() -> float:
	return maxf(CELL_MIN_W * UIKit.ui_scale, (size.x - label_w() - 2.0) / float(maxi(steps, 1)))


func _grid_bottom() -> float:
	return ruler_h() + float(rows.size()) * _row_h()


## 高音在上：数据行（升序）→ 视觉行（0 在最上）。
func _data_to_vis(r: int) -> int:
	return rows.size() - 1 - r


func _vis_to_data(vr: int) -> int:
	return rows.size() - 1 - vr


func _note_len_at(step: int, ti: int = -1) -> int:
	var ls: Array = lens if ti < 0 or ti == track_index else tracks[ti].get("lens", [])
	if step >= 0 and step < ls.size():
		return clampi(int(ls[step]), 1, MusicStudio.MAX_NOTE_LEN)
	return 1


func _note_vel_at(step: int) -> int:
	if step >= 0 and step < vels.size():
		return clampi(int(vels[step]), 1, 127)
	return 100


func _row_label(r: int) -> String:
	if r < 0 or r >= rows.size():
		return ""
	return str(rows[r])


func _row_color(ti: int) -> Color:
	if ti >= 0 and ti < track_colors.size():
		return track_colors[ti]
	return track_color


## 当前轨道「实际有音符」的视觉行范围（用于把音符滚进视野）；没有音符时返回整张卷帘。
func vis_range_for_track(ti: int) -> Vector2i:
	if drum_mode or rows.is_empty() or ti != track_index:
		return Vector2i(-1, -1)
	var lo_m: int = 999
	var hi_m: int = -1
	for cell in notes:
		for nm in MusicStudio._note_list(cell):
			var m: int = MusicStudio.note_to_midi(str(nm))
			if m >= 0:
				lo_m = mini(lo_m, m)
				hi_m = maxi(hi_m, m)
	if hi_m < 0:
		return Vector2i(0, rows.size() - 1)
	var top_vis: int = _data_to_vis(clampi(hi_m - range_low, 0, rows.size() - 1))
	var bot_vis: int = _data_to_vis(clampi(lo_m - range_low, 0, rows.size() - 1))
	return Vector2i(mini(top_vis, bot_vis), maxi(top_vis, bot_vis))


## 某个音高在 col 这一格是否已被已有音符占着（算上它向前延伸的时值）。
func _occupied(pitch: String, col: int) -> bool:
	if col < 0 or col >= steps:
		return false
	var max_l: int = MusicStudio.MAX_NOTE_LEN
	for s in range(maxi(0, col - max_l + 1), mini(col + 1, notes.size())):
		var cell: Array = MusicStudio._note_list(notes[s])
		if cell.is_empty() or not cell.has(pitch):
			continue
		if col < s + _note_len_at(s):
			return true
	return false


func _stroke_has(row: int, col: int) -> bool:
	for pc in _paint_cells:
		if int(pc["row"]) == row and int(pc["step"]) == col:
			return true
	return false


func _vel_col_at(pos: Vector2) -> int:
	if not show_velocity or rows.is_empty() or pos.x < label_w():
		return -1
	if pos.y < _grid_bottom() or pos.y > size.y:
		return -1
	var cw: float = _cell_w()
	var col: int = int((pos.x - label_w()) / cw)
	if col < 0 or col >= steps:
		return -1
	return col


func _update_vel_from_y(y: float) -> void:
	var gb: float = _grid_bottom()
	var lane_h: float = maxf(size.y - gb - 8.0, 1.0)
	var t: float = clampf((size.y - 4.0 - y) / lane_h, 0.0, 1.0)
	_vel_val = clampi(int(round(1.0 + t * 126.0)), 1, 127)


func _vel_display(s: int) -> int:
	if _vel_press and s == _vel_step:
		return _vel_val
	return _note_vel_at(s)


## 命中测试：只看当前轨道自己的音符。
func _hit(pos: Vector2) -> Dictionary:
	if drum_mode or rows.is_empty() or pos.x < label_w() or pos.y < ruler_h() or pos.y >= _grid_bottom():
		return {"ok": false}
	var cw: float = _cell_w()
	var rh: float = _row_h()
	var col: int = int((pos.x - label_w()) / cw)
	var vr: int = int((pos.y - ruler_h()) / rh)
	if col < 0 or col >= steps or vr < 0 or vr >= rows.size():
		return {"ok": false}
	var row: int = _vis_to_data(vr)
	var pitch := str(rows[row])
	for s in range(mini(steps, notes.size()) - 1, -1, -1):
		var cell: Array = MusicStudio._note_list(notes[s])
		if not cell.has(pitch):
			continue
		var ln: int = _note_len_at(s)
		if col >= s and col < mini(s + ln, steps):
			return {"ok": true, "row": row, "col": col, "pitch": pitch, "note_step": s, "note_len": ln, "note_track": track_index}
	return {"ok": true, "row": row, "col": col, "pitch": pitch, "note_step": -1, "note_len": 1, "note_track": -1}


## 连续绘制：把手指经过的空格加入本次笔画。
## 已有音符所在的格子不碰（不合并、不越过）：画到已有音符边上就停。
func _paint_add(row: int, col: int) -> bool:
	if col < 0 or col >= steps or row < 0 or row >= rows.size():
		return false
	var pitch := str(rows[row])
	if _occupied(pitch, col) or _stroke_has(row, col):
		return false
	_paint_cells.append({"step": col, "pitch": pitch, "row": row})
	queue_redraw()
	return true


## 手指移动时：同一行跨过多个格子自动补齐经过的每一步；遇到已有音符就停（不跨越）。换行则另起一条。
func _paint_to(row: int, col: int) -> void:
	if _paint_last_row == row and _paint_last_col >= 0 and absi(col - _paint_last_col) > 1:
		var dir: int = 1 if col > _paint_last_col else -1
		var c: int = _paint_last_col + dir
		while true:
			if not _paint_add(row, c):
				break
			if c == col:
				break
			c += dir
	else:
		_paint_add(row, col)
	if row >= 0 and row < rows.size() and (col < 0 or col >= steps or not _occupied(str(rows[row]), col)):
		_paint_last_row = row
		_paint_last_col = col


func _gui_input(event: InputEvent) -> void:
	if drum_mode:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				grab_focus()
				var vcol: int = _vel_col_at(mb.position)
				if vcol >= 0:
					if vcol < notes.size() and not MusicStudio._note_list(notes[vcol]).is_empty():
						_vel_press = true
						_vel_step = vcol
						_vel_start = _note_vel_at(vcol)
						_update_vel_from_y(mb.position.y)
						selected_step = vcol
						queue_redraw()
					accept_event()
					return
				var h: Dictionary = _hit(mb.position)
				if not bool(h.get("ok", false)):
					return
				var row: int = int(h["row"])
				var col: int = int(h["col"])
				var nstep: int = int(h["note_step"])
				var npitch: String = str(h.get("pitch", ""))
				if nstep < 0:
					# 空网格：开始长按连续绘制（只画本次笔画；已有音符边上就停）
					_press_step = -1
					_press_row = -1
					_painting = true
					_paint_cells.clear()
					_paint_last_row = -1
					_paint_last_col = -1
					_paint_to(row, col)
					accept_event()
					return
				var cw: float = _cell_w()
				_press_step = nstep
				_press_row = row
				_press_pitch = npitch
				_press_x = mb.position.x
				_press_len = int(h["note_len"])
				_press_offset = col - nstep
				_drag_active = false
				_drag_delta = 0
				var block_right: float = label_w() + float(nstep + _press_len) * cw
				var handle_w: float = minf(18.0 * UIKit.ui_scale, cw * 0.6)
				if mb.position.x > block_right - handle_w:
					_press_mode = "resize"
				else:
					_press_mode = "move"
				note_clicked.emit(nstep, npitch)
				accept_event()
			else:
				if _vel_press:
					var vs: int = _vel_step
					var vv: int = _vel_val
					var changed: bool = vv != _vel_start
					_vel_press = false
					_vel_step = -1
					queue_redraw()
					if changed:
						velocity_committed.emit(vs, vv)
					accept_event()
					return
				if _painting:
					_painting = false
					var cells: Array = _build_paint_notes()
					_paint_cells.clear()
					queue_redraw()
					if not cells.is_empty():
						paint_committed.emit(cells)
					accept_event()
					return
				_finish_drag()
				accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			var h2: Dictionary = _hit(mb.position)
			if bool(h2.get("ok", false)) and int(h2["note_step"]) >= 0:
				note_right_clicked.emit(int(h2["note_step"]), str(h2.get("pitch", "")))
				accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _vel_press:
			_update_vel_from_y(mm.position.y)
			queue_redraw()
			accept_event()
			return
		if _painting:
			var hp: Dictionary = _hit(mm.position)
			if bool(hp.get("ok", false)):
				_paint_to(int(hp["row"]), int(hp["col"]))
			accept_event()
			return
		if _press_step >= 0:
			var cw2: float = _cell_w()
			var delta: int = int(round((mm.position.x - _press_x) / cw2))
			if delta != _drag_delta:
				_drag_delta = delta
				_drag_active = delta != 0
			queue_redraw()
			accept_event()
			return
		var h3: Dictionary = _hit(mm.position)
		var nr: int = int(h3["row"]) if bool(h3.get("ok", false)) else -1
		var nc: int = int(h3["col"]) if bool(h3.get("ok", false)) else -1
		if nr != _hover_row or nc != _hover_col:
			_hover_row = nr
			_hover_col = nc
			queue_redraw()
		var vc: int = _vel_col_at(mm.position)
		if vc >= 0 and (vc != _hover_col or _hover_row >= 0):
			_hover_row = -1
			_hover_col = vc
			queue_redraw()


## 把本次笔画画过的格子按行拆成连续段 → 每段 1 条新音符；长度 = max(步长, 段长)，往右只补空位。
func _build_paint_notes() -> Array:
	var out: Array = []
	if _paint_cells.is_empty():
		return out
	var by_row: Dictionary = {}
	for pc in _paint_cells:
		var r: int = int(pc["row"])
		if not by_row.has(r):
			by_row[r] = []
		(by_row[r] as Array).append(int(pc["step"]))
	for rk in by_row.keys():
		var rr: int = int(rk)
		var cols: Array = by_row[rk]
		cols.sort()
		var pitch := str(rows[rr])
		var i: int = 0
		while i < cols.size():
			var s0: int = int(cols[i])
			var e0: int = s0
			while i + 1 < cols.size() and int(cols[i + 1]) == e0 + 1:
				i += 1
				e0 = int(cols[i])
			var run_len: int = e0 - s0 + 1
			var want: int = maxi(clampi(paint_len, 1, 16), run_len)
			var end: int = e0
			while end - s0 + 1 < want and end + 1 < steps and not _occupied(pitch, end + 1):
				end += 1
			out.append({"step": s0, "pitch": pitch, "len": end - s0 + 1})
			i += 1
	return out


func _finish_drag() -> void:
	if _press_step < 0:
		return
	var pstep: int = _press_step
	var mode: String = _press_mode
	var orig_len: int = _press_len
	var delta: int = _drag_delta
	var moved: bool = _drag_active and delta != 0
	_press_step = -1
	_press_row = -1
	_press_mode = ""
	_drag_active = false
	_drag_delta = 0
	if not moved:
		queue_redraw()
		return
	if mode == "resize":
		var max_len: int = mini(MusicStudio.MAX_NOTE_LEN, steps - pstep)
		var new_len: int = clampi(orig_len + delta, 1, max_len)
		if new_len != orig_len:
			note_drag_committed.emit(pstep, pstep, new_len, _press_pitch)
	else:
		var new_step: int = clampi(pstep + delta, 0, steps - 1)
		if new_step != pstep:
			note_drag_committed.emit(pstep, new_step, orig_len, _press_pitch)
	queue_redraw()


func _draw_note_block(font: Font, gx: float, gy: float, cw: float, rh: float, draw_start: int, draw_len: int, r_idx: int, col: Color, vel: int, is_sel: bool, alpha: float, with_text: bool, inst_kind: String = "", preview: bool = false) -> void:
	var nx: float = gx + float(draw_start) * cw + 1.0
	var ny: float = gy + float(_data_to_vis(r_idx)) * rh + 1.5
	var nw: float = float(draw_len) * cw - 2.0
	var nh: float = rh - 3.0
	if nw <= 0.0 or nh <= 0.0:
		return
	var bright: float = 0.62 + 0.38 * clampf(float(vel) / 127.0, 0.0, 1.0)
	var base_col: Color = col.darkened(1.0 - bright)
	var under: Color = base_col.darkened(0.28)
	var face: Color = base_col
	var edge: Color = Color(0, 0, 0, 0.55)
	if alpha < 1.0:
		under = under.darkened(0.35)
		face = face.darkened(0.35)
		edge = Color(0, 0, 0, 1.0 - alpha)
	draw_rect(Rect2(nx, ny, nw, nh), under, true)
	draw_rect(Rect2(nx + 1.0, ny + 1.0, nw - 2.0, maxf(nh * 0.55, 1.0)), face, true)
	draw_rect(Rect2(nx, ny, minf(2.5 * UIKit.ui_scale, nw * 0.3), nh), base_col.lightened(0.42), true)
	# 右缘时值手柄（能拖长 / 缩短）
	if nw >= 14.0 * UIKit.ui_scale:
		draw_rect(Rect2(nx + nw - 2.5, ny + 1.0, 2.5, nh - 2.0), base_col.lightened(0.18), true)
	# 力度条
	var vw: float = maxf((nw - 6.0) * (float(vel) / 127.0), 2.0)
	draw_rect(Rect2(nx + 3.0, ny + nh - 2.5, vw, 1.5), Color(1, 1, 1, 0.3 if alpha < 1.0 else 0.38), true)
	# 8bit / 芯片音色：音符块上铺一层该音色的波形纹路
	var wkind: String = wave_kind(inst_kind)
	if wkind != "" and nw >= 10.0 * UIKit.ui_scale and nh >= 7.0 * UIKit.ui_scale:
		var wduty: float = duty_pct if inst_kind == instrument else 0.0
		_draw_block_wave(wkind, nx, ny, nw, nh, base_col, 0.34 if alpha >= 1.0 else 0.2, wduty)
	if preview:
		draw_rect(Rect2(nx, ny, nw, nh), Color(1, 1, 1, 0.7), false, 1.0)
	else:
		draw_rect(Rect2(nx, ny, nw, nh), Color(1, 1, 1, 0.96) if is_sel else edge, false, 1.5 if is_sel else 1.0)
	if with_text and nw >= 20.0 * UIKit.ui_scale and nh >= 9.0 * UIKit.ui_scale:
		var txt_col: Color = Color("#07100C") if base_col.get_luminance() > 0.55 else Color("#F4F4F5")
		if alpha < 1.0:
			txt_col.a = 0.55
		var label_txt: String = _row_label(r_idx)
		if draw_len > 1 and nw >= 44.0 * UIKit.ui_scale:
			label_txt += " · %d步" % draw_len
		draw_string(font, Vector2(nx + 5.0, ny + nh * 0.68), label_txt, HORIZONTAL_ALIGNMENT_LEFT, int(nw - 9.0), UIKit.fs(9), txt_col)


## 芯片音色对应的波形种类（非芯片音色返回空串）。
func wave_kind(inst: String) -> String:
	match inst:
		"square", "pulse25", "pulse12", "triangle", "saw", "sine":
			return inst
		"drumkit":
			return "noise"
	return ""


## 一个周期内波形幅度（-1..1），t 为周期进度（可大于 1，自动取小数部分）。
func wave_sample(kind: String, t_in: float, duty_pct: float = 0.0) -> float:
	var t: float = t_in - floor(t_in)
	var duty: float = MusicStudio.duty_effective(kind, duty_pct)
	match kind:
		"square":
			return 1.0 if t < duty else -1.0
		"pulse25":
			return 1.0 if t < duty else -1.0
		"pulse12":
			return 1.0 if t < duty else -1.0
		"triangle":
			if t < 0.25:
				return t / 0.25
			if t < 0.75:
				return 1.0 - (t - 0.25) * 4.0
			return -1.0 + (t - 0.75) / 0.25
		"saw":
			return 1.0 - 2.0 * t
		"sine":
			return sin(t * TAU)
		"noise":
			var idx: int = int(t * 8.0) % 8
			return [0.9, -0.7, 0.5, -0.95, 0.75, -0.4, 0.85, -0.6][idx]
	return 0.0


## 把音色波形铺满音符块（绘制在块的亮面之上、文字之下）。
func _draw_block_wave(kind: String, nx: float, ny: float, nw: float, nh: float, base_col: Color, wa: float, duty_pct: float = 0.0) -> void:
	var x0: float = nx + 2.5
	var x1: float = nx + nw - 3.0
	if x1 - x0 < 4.0:
		return
	var cy: float = ny + nh * 0.5
	var amp: float = maxf(nh * 0.30, 1.0)
	var period: float = maxf(nh * 1.05, 7.0 * UIKit.ui_scale)
	var total_w: float = x1 - x0
	var cycles: float = total_w / period
	var spc: int = 16
	var n_pts: int = maxi(int(ceil(cycles * float(spc))) + 1, 2)
	var pts := PackedVector2Array()
	pts.resize(n_pts)
	for i in range(n_pts):
		var t: float = float(i) / float(spc)
		var px: float = clampf(x0 + minf(t, cycles) * period, x0, x1)
		pts[i] = Vector2(px, cy - wave_sample(kind, t, duty_pct) * amp)
	var ink: Color = Color("#07100C") if base_col.get_luminance() > 0.55 else Color("#FFFFFF")
	ink.a = wa
	draw_polyline(pts, ink, 1.0)


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 20.0 or h < 20.0:
		return
	var sc: float = UIKit.ui_scale
	var cw: float = _cell_w()
	var rh: float = _row_h()
	var lw: float = label_w()
	var ruh: float = ruler_h()
	var gx: float = lw
	var gy: float = ruh
	var font := UIKit.draw_font(self)
	# 背景
	draw_rect(Rect2(0, 0, w, h), Color("#0C0D10"), true)
	draw_rect(Rect2(0, 0, w, ruh), Color("#0A0B0E"), true)
	draw_line(Vector2(0, ruh), Vector2(w, ruh), Color(1, 1, 1, 0.12), 1.0)
	if drum_mode:
		draw_string(font, Vector2(14.0 * sc, ruh + 28.0 * sc), "鼓组不画在卷帘里：在页面最下面的「鼓」分区点鼓点", HORIZONTAL_ALIGNMENT_LEFT, int(w - 28.0 * sc), UIKit.fs(13), Color(1, 1, 1, 0.62))
		draw_string(font, Vector2(14.0 * sc, ruh + 52.0 * sc), "需要旋律音色时：点上方「音色」换回旋律乐器；鼓分区对应当前 Pattern", HORIZONTAL_ALIGNMENT_LEFT, int(w - 28.0 * sc), UIKit.fs(11), Color(1, 1, 1, 0.4))
		return
	if rows.is_empty():
		return
	var nrows: int = rows.size()
	var grid_w: float = float(steps) * cw
	var grid_h: float = float(nrows) * rh
	var vty: float = gy + grid_h
	# 键盘列底色
	draw_rect(Rect2(0, gy, gx, grid_h), Color("#101217"), true)

	# 键盘高亮行：正在画的音高 / 鼠标悬停 / 播放头音符所在行
	var active_row: int = -1
	if _painting and _paint_last_row >= 0:
		active_row = _paint_last_row
	elif play_step >= 0 and play_step < notes.size():
		var acell: Array = MusicStudio._note_list(notes[play_step])
		if not acell.is_empty():
			active_row = int(_row_map.get(str(acell[0]), -1))
	if _hover_row >= 0 and _press_step < 0 and not _painting:
		active_row = _hover_row

	# ---- 左侧：半音钢琴键盘（白键满宽、黑键短一截，C 音标名）----
	for vr in range(nrows):
		var r: int = _vis_to_data(vr)
		var ry: float = gy + float(vr) * rh
		var nm: String = str(rows[r])
		var black: bool = _is_black(nm)
		if black:
			draw_rect(Rect2(gx, ry, grid_w, rh), Color(0, 0, 0, 0.28), true)
			var kw: float = gx * 0.62
			var kx: float = gx - kw - 1.0
			var kb: Color = track_color.lightened(0.18) if r == active_row else Color("#15171E")
			draw_rect(Rect2(kx, ry + 0.5, kw, rh - 1.0), kb, true)
			draw_rect(Rect2(kx, ry + 0.5, kw, rh - 1.0), Color(1, 1, 1, 0.14 if r != active_row else 0.4), false, 1.0)
			if rh >= 12.0 * sc:
				draw_string(font, Vector2(kx + 1.0, ry + rh * 0.68), nm, HORIZONTAL_ALIGNMENT_RIGHT, int(kw - 5.0), UIKit.fs(8), Color("#AEB9CC") if r != active_row else Color("#F4F8FF"))
		else:
			if vr % 2 == 1:
				draw_rect(Rect2(gx, ry, grid_w, rh), Color(1, 1, 1, 0.022), true)
			var wb: Color = track_color.lightened(0.42) if r == active_row else Color("#E2E6EE")
			draw_rect(Rect2(0.0, ry + 0.5, gx - 1.0, rh - 1.0), wb, true)
			draw_line(Vector2(0.0, ry + rh - 0.5), Vector2(gx - 1.0, ry + rh - 0.5), Color(0, 0, 0, 0.34), 1.0)
			if rh >= 11.0 * sc and nm.begins_with("C"):
				draw_string(font, Vector2(8.0 * sc, ry + rh * 0.68), nm, HORIZONTAL_ALIGNMENT_LEFT, int(gx - 12.0 * sc), UIKit.fs(10), Color("#171A21"))
		draw_line(Vector2(gx, ry + rh), Vector2(gx + grid_w, ry + rh), Color(1, 1, 1, 0.045), 1.0)
	draw_line(Vector2(gx, gy), Vector2(gx, gy + grid_h), Color(1, 1, 1, 0.16), 1.0)

	# ---- 标尺与竖向网格：每 16 步一条小节线，每 4 步一拍 ----
	for s in range(steps):
		var x0: float = gx + float(s) * cw
		var is_beat: bool = s % 4 == 0
		var is_barline: bool = s % 16 == 0
		if is_barline:
			draw_string(font, Vector2(x0 + 3.0 * sc, ruh - 6.0 * sc), "小节 %d" % (int(s / 16) + 1), HORIZONTAL_ALIGNMENT_LEFT, cw * 3.0, UIKit.fs(10), Color("#E6EDF3"))
		elif is_beat:
			draw_string(font, Vector2(x0, ruh - 6.0 * sc), str(s), HORIZONTAL_ALIGNMENT_CENTER, cw, UIKit.fs(10), Color(1, 1, 1, 0.72))
		elif steps <= 32:
			draw_string(font, Vector2(x0, ruh - 6.0 * sc), str(s), HORIZONTAL_ALIGNMENT_CENTER, cw, UIKit.fs(9), Color(1, 1, 1, 0.3))
		if s > 0:
			var lc: Color = Color(1, 1, 1, 0.2) if is_barline else (Color(1, 1, 1, 0.1) if is_beat else Color(1, 1, 1, 0.04))
			draw_line(Vector2(x0, gy), Vector2(x0, gy + grid_h), lc, 1.5 if is_barline else 1.0)
	# 播放头
	if play_step >= 0 and play_step < steps:
		var px0: float = gx + float(play_step) * cw
		draw_rect(Rect2(px0, gy, cw, grid_h), Color(1, 1, 1, 0.09), true)
		draw_rect(Rect2(px0, gy - 3.0, cw, 3.0), track_color, true)
	# 悬停格
	if _press_step < 0 and not _painting and _hover_row >= 0 and _hover_col >= 0 and _hover_col < steps:
		draw_rect(Rect2(gx + float(_hover_col) * cw, gy + float(_data_to_vis(_hover_row)) * rh, cw, rh), Color(1, 1, 1, 0.07), true)

	# ---- 当前轨道自己的音符（单声部：不再叠别的轨道幽灵音符）----
	for s in range(mini(steps, notes.size())):
		var cell: Array = MusicStudio._note_list(notes[s])
		if cell.is_empty():
			continue
		var len_s: int = _note_len_at(s)
		var vel: int = _note_vel_at(s)
		for note_pitch in cell:
			var r_idx: int = int(_row_map.get(str(note_pitch), -1))
			if r_idx < 0:
				continue
			var draw_start: int = s
			var draw_len: int = len_s
			if s == _press_step and _drag_active:
				if _press_mode == "resize":
					draw_len = clampi(_press_len + _drag_delta, 1, MusicStudio.MAX_NOTE_LEN)
					draw_len = mini(draw_len, steps - draw_start)
				else:
					draw_start = clampi(s + _drag_delta, 0, steps - 1)
			var is_sel2: bool = s == selected_step or (s == _press_step and _drag_active)
			_draw_note_block(font, gx, gy, cw, rh, draw_start, draw_len, r_idx, track_color, vel, is_sel2, 1.0, true, instrument)
	# 连续绘制中的预览：按「本次笔画」合并后的长音符显示（和已有音符分开）
	var pv: Array = _build_paint_notes()
	for pc in pv:
		var pr_idx: int = int(_row_map.get(str(pc["pitch"]), -1))
		if pr_idx < 0:
			continue
		_draw_note_block(font, gx, gy, cw, rh, int(pc["step"]), int(pc["len"]), pr_idx, track_color.lightened(0.12), 110, false, 0.72, true, instrument, true)
	# 外框
	draw_rect(Rect2(gx, gy, grid_w, grid_h), Color(1, 1, 1, 0.12), false, 1.0)

	# ---------------- 底部力度通道（默认收起，可展开） ----------------
	if not show_velocity:
		return
	var lane_top: float = vty + 5.0 * sc
	var lane_bot: float = maxf(h - 4.0, lane_top + 8.0)
	var lane_h: float = maxf(lane_bot - lane_top, 1.0)
	draw_rect(Rect2(0, vty, w, maxf(h - vty, 0.0)), Color("#090A0E"), true)
	draw_rect(Rect2(0, vty, gx, maxf(h - vty, 0.0)), Color("#101217"), true)
	draw_line(Vector2(0, vty), Vector2(w, vty), Color(1, 1, 1, 0.16), 1.0)
	draw_string(font, Vector2(8.0, vty + 21.0 * sc), "力度", HORIZONTAL_ALIGNMENT_LEFT, int(gx - 10.0), UIKit.fs(11), Color(1, 1, 1, 0.55))
	if play_step >= 0 and play_step < steps:
		draw_rect(Rect2(gx + float(play_step) * cw, vty + 1.0, cw, maxf(h - vty - 1.0, 0.0)), Color(1, 1, 1, 0.055), true)
	for s in range(mini(steps, notes.size())):
		if MusicStudio._note_list(notes[s]).is_empty():
			continue
		var bx0: float = gx + float(s) * cw
		var vv: int = _vel_display(s)
		var bh: float = maxf(lane_h * float(vv) / 127.0, 3.0)
		var bw: float = maxf(cw - 5.0 * sc, 3.0)
		var bx: float = bx0 + 2.5 * sc
		var by: float = lane_bot - bh
		var is_vsel: bool = (s == selected_step and _hover_row < 0) or (_vel_press and s == _vel_step)
		var bcol: Color = track_color if is_vsel else track_color.darkened(0.34)
		draw_rect(Rect2(bx, by, bw, bh), bcol, true)
		draw_rect(Rect2(bx, by, bw, minf(2.0, bh)), track_color.lightened(0.25), true)
		if is_vsel:
			draw_rect(Rect2(bx, by, bw, bh), Color(1, 1, 1, 0.9), false, 1.0)
		if _vel_press and s == _vel_step:
			draw_string(font, Vector2(bx0 - 8.0, maxf(by - 4.0, lane_top + 9.0)), str(vv), HORIZONTAL_ALIGNMENT_CENTER, cw + 16.0, UIKit.fs(10), Color("#F2F6FC"))
	draw_rect(Rect2(gx, vty, grid_w, maxf(h - vty, 0.0)), Color(1, 1, 1, 0.12), false, 1.0)

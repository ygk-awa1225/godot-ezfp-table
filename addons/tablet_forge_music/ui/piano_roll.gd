# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 钢琴卷帘（自绘控件，独立原创实现）—— v3。
## - 左侧半音钢琴键盘固定不动（白键亮 / 黑键暗且短，C 音标名，高音在上）；
## - 卷帘只画「当前打开」这个调、当前轨道自己的音符；横向滚动在控件内部处理，
##   滚动时键盘列不动，只滚动右侧网格（滚动条由外层 music_view 的横向滚动条驱动）；
## - 鼓组也是一种乐器：选到鼓组轨道时，同样的网格按 16 件鼓（底鼓 / 军鼓 / 闭镲 / 开镲 …）排成 16 行，
##   点 / 横向划动点亮或熄灭鼓点；
## - 连续绘制：按住拖动，本次笔画经过的空格合并成一条长音符（长度 = max(步长, 拖过格数)），
##   画到已有音符边上就停，不吞已有音符；音符长度直接由连续绘制的拖过格数决定，点音符可拖右缘改时值。

signal cell_clicked(row_idx: int, step: int)
signal note_clicked(step: int, pitch: String)
signal note_foreign_clicked(step: int, track: int, pitch: String)
signal note_right_clicked(step: int, pitch: String)
signal note_drag_committed(step: int, new_step: int, new_len: int, pitch: String)
signal velocity_committed(step: int, vel: int)
## 每项 {"step": 起始步, "pitch": 音名, "len": 步数}：一条合并好的长音符
signal paint_committed(cells: Array)
## 鼓组轨：每项 {"drum": 鼓件键, "step": 步, "on": 开/关}
signal drum_edits(edits: Array)
## 横向视图位置变了（子类/外层同步滚动条与波形）
signal view_changed(px: float)
signal pan_y_request(delta: float)

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const MusicStudio = preload("res://addons/tablet_forge_core/core/music_studio.gd")

const LABEL_W := 64.0
const RULER_H := 26.0
const VEL_H := 56.0
const CELL_MIN_W := 28.0
const ROW_H_MIN := 20.0
const ROW_H_MAX := 30.0
const RANGE_LOW_DEFAULT := 60   # C4
const RANGE_HIGH_DEFAULT := 72  # C5
const DRUM_LANES := [["kick", "底鼓"], ["snare", "军鼓"], ["hat", "闭镲"], ["openhat", "开镲"], ["clap", "拍手"], ["tom", "通鼓"], ["rim", "边击"], ["cowbell", "牛铃"], ["shaker", "沙锤"], ["crash", "吊镲"], ["ride", "叮叮镲"], ["clave", "响棒"], ["woodblock", "木块"], ["conga", "康加"], ["zap", "激光"], ["sub808", "808鼓"]]

var pattern: Dictionary = {}
var track_index: int = 0
var tracks: Array = []
var track_colors: Array = []
var steps: int = 16
## 纵轴：旋律轨 = 半音音名（如 C4, C#4 …）；鼓组轨 = 鼓件键（kick / snare …）。
var rows: Array = []
var notes: Array = []
var lens: Array = []
var vels: Array = []
var instrument: String = "pluck"
var duty_pct: float = 0.0
var paint_len: int = 2
var track_color: Color = Color("#4FA8E0")
var selected_step: int = -1
var play_step: int = -1
var show_velocity: bool = false
var drum_mode: bool = false
## 调式锁定（Bosca Ceoil Blue 式音阶约束）：in-scale 音级在键盘/网格上高亮，开启锁定时绘制自动吸附到调内音。
var scale_pcs: Array = []
var scale_lock: bool = false
var range_low: int = RANGE_LOW_DEFAULT
var range_high: int = RANGE_HIGH_DEFAULT
## 网格横向滚动（像素）：只滚右侧网格，键盘列固定。
var view_px: float = 0.0
var zoom_mul: float = 1.0
var _touch_pts: Dictionary = {}
var _pinch_active: bool = false
var _pinch_dist: float = 0.0
var _pinch_mid: Vector2 = Vector2.ZERO

var _row_map: Dictionary = {}
var _hover_row: int = -1
var _hover_col: int = -1
var _press_step: int = -1
var _press_note_step: int = -1
var _press_row: int = -1
var _press_pitch: String = ""
var _press_x: float = 0.0
var _press_mode: String = ""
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
var _drum_painting: bool = false
var _drum_on: bool = true
var _drum_touched: Array = []
var _drum_last: Dictionary = {}
## 触屏长按删除音符（替代桌面右键）
var _long_press_timer: Timer
var _long_press_fired: bool = false
var _press_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_CLICK
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	resized.connect(_on_resized)
	_long_press_timer = Timer.new()
	_long_press_timer.one_shot = true
	_long_press_timer.wait_time = 0.48
	_long_press_timer.timeout.connect(_on_long_press_timeout)
	add_child(_long_press_timer)


func _on_long_press_timeout() -> void:
	if _press_step >= 0 and not _painting:
		_long_press_fired = true
		_press_step = -1
		note_right_clicked.emit(_press_note_step, _press_pitch)
		queue_redraw()


func _cancel_long_press() -> void:
	if _long_press_timer != null:
		_long_press_timer.stop()
	_long_press_fired = false


func _on_resized() -> void:
	view_px = clampf(view_px, 0.0, max_view_px())
	view_changed.emit(view_px)
	queue_redraw()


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


## 设置调式音级（0-11 数组）与是否锁定；空 / chromatic 时关闭高亮。
func set_scale_guide(pcs: Array, lock: bool) -> void:
	var changed: bool = scale_lock != lock or scale_pcs != pcs
	scale_pcs = pcs.duplicate()
	scale_lock = lock
	if changed:
		queue_redraw()


## 开启调式锁定时，把行吸附到最近的调内音所在行。
func _snap_row(row: int) -> int:
	if not scale_lock or drum_mode or scale_pcs.is_empty() or row < 0 or row >= rows.size():
		return row
	var midi: int = MusicStudio.note_to_midi(str(rows[row]))
	if midi < 0 or ((midi % 12 + 12) % 12) in scale_pcs:
		return row
	for d in range(1, rows.size()):
		for sgn in [1, -1]:
			var r2: int = row + sgn * d
			if r2 < 0 or r2 >= rows.size():
				continue
			var m2: int = MusicStudio.note_to_midi(str(rows[r2]))
			if m2 >= 0 and ((m2 % 12 + 12) % 12) in scale_pcs:
				return r2
	return row


func set_step_len(n: int) -> void:
	var nv: int = clampi(n, 1, 16)
	if nv != paint_len:
		paint_len = nv
		queue_redraw()


## 完整 MIDI 0–127 音域窗口（25 个半音可视窗，low 可在 0–103 间滑动）。
func set_pitch_window(low_midi: int, span: int = 24) -> void:
	_force_range = true
	var lo: int = clampi(low_midi, 0, 127 - span)
	range_low = lo
	range_high = mini(127, lo + span)
	rows = []
	_row_map = {}
	for m in range(range_low, range_high + 1):
		rows.append(MusicStudio.midi_to_note(m))
	for i in range(rows.size()):
		_row_map[str(rows[i])] = i
	_reset_input()
	_update_min_size()
	queue_redraw()


func set_auto_range() -> void:
	_force_range = false
	set_model(pattern, track_index, selected_step, track_color, track_colors)


func set_roll_range(low_midi: int, high_midi: int) -> void:
	_force_range = true
	range_low = clampi(mini(low_midi, high_midi), 0, 127)
	range_high = clampi(maxi(low_midi, high_midi), range_low, 127)


func on_ui_scale_changed() -> void:
	_update_min_size()
	view_px = clampf(view_px, 0.0, max_view_px())
	queue_redraw()


func _update_min_size() -> void:
	# 可视高度控制在约 12-16 行（触屏 20px/行），更多音高由纵向滚动 / 音域滑块覆盖，
	# 保证编辑区最大化同时底部抽屉不会被撑出屏幕。
	# 注意：custom_minimum_size 在 UIKit 缩放体系里存的是「设计基准值」（`_cms_base` 会再乘 ui_scale），
	# 这里必须同步基准值，否则每次 apply_tree 都会把已缩放的屏幕像素再放大一次。
	var vis_rows: int = clampi(rows.size(), 7, 8)
	var sc: float = maxf(UIKit.ui_scale, 0.01)
	var base_h: float = RULER_H + float(vis_rows) * ROW_H_MIN + (VEL_H if show_velocity else 0.0) + 4.0 / sc
	var target_h: float = round(base_h * sc)
	if has_meta("_cms_base"):
		var old: Vector2 = get_meta("_cms_base")
		if not is_equal_approx(old.y, base_h):
			set_meta("_cms_base", Vector2(old.x, base_h))
	else:
		set_meta("_cms_base", Vector2(custom_minimum_size.x, base_h))
	if not is_equal_approx(custom_minimum_size.y, target_h):
		custom_minimum_size.y = target_h


static func _is_black(name: String) -> bool:
	return name.find("#") >= 0 or name.substr(1, 1) == "b"


## 根据当前轨道音符算卷帘音域：C4–C5 起步，音符超出时按完整八度向外扩（C 到 C）。
func _compute_range(track_notes: Array) -> Vector2i:
	if _force_range:
		return Vector2i(range_low, range_high)
	var lo_m: int = RANGE_LOW_DEFAULT
	var hi_m: int = RANGE_HIGH_DEFAULT
	for cell in track_notes:
		for nm in MusicStudio._note_list(cell):
			var m: int = MusicStudio.note_to_midi(str(nm))
			if m < 0:
				continue
			if m < lo_m:
				lo_m = int(floor(float(m) / 12.0)) * 12
			if m > hi_m:
				hi_m = int(floor(float(m) / 12.0)) * 12 + 12
	lo_m = clampi(lo_m, 0, 116)
	hi_m = clampi(hi_m, lo_m + 12, 127)
	return Vector2i(lo_m, hi_m)


func set_model(p_pattern: Dictionary, p_track: int, p_selected: int = -1, color: Color = Color("#4FA8E0"), p_colors: Array = []) -> void:
	pattern = p_pattern
	track_index = p_track
	track_color = color
	track_colors = p_colors
	selected_step = p_selected
	var max_steps: int = MusicStudio.MAX_STEPS
	steps = clampi(int(pattern.get("steps", 16)), 16, max_steps)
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
	rows = []
	_row_map = {}
	if drum_mode:
		for dl in DRUM_LANES:
			rows.append(str(dl[0]))
		for i in range(rows.size()):
			_row_map[str(rows[i])] = i
	else:
		if not _force_range:
			var rng: Vector2i = _compute_range(notes)
			range_low = rng.x
			range_high = rng.y
		for m in range(range_low, range_high + 1):
			rows.append(MusicStudio.midi_to_note(m))
		for i in range(rows.size()):
			_row_map[str(rows[i])] = i
	_reset_input()
	view_px = clampf(view_px, 0.0, max_view_px())
	_update_min_size()
	queue_redraw()


func _reset_input() -> void:
	_cancel_long_press()
	_vel_press = false
	_vel_step = -1
	_painting = false
	_drum_painting = false
	_drum_touched = []
	_drum_last = {}
	_press_step = -1
	_press_row = -1
	_press_mode = ""
	_drag_active = false
	_drag_delta = 0
	_paint_cells.clear()
	_paint_last_row = -1
	_paint_last_col = -1


func set_selected(step: int) -> void:
	selected_step = step
	queue_redraw()


func set_play_step(step: int) -> void:
	if step == play_step:
		return
	play_step = step
	queue_redraw()


func _view_w() -> float:
	return maxf(size.x - label_w() - 2.0, 10.0)


func _cell_w() -> float:
	return maxf(CELL_MIN_W * UIKit.ui_scale, _view_w() / float(maxi(steps, 1))) * zoom_mul


func cell_w() -> float:
	return _cell_w()


## 整个卷帘网格宽度（像素）。
func content_w() -> float:
	return float(maxi(steps, 1)) * _cell_w()


## 最多能横向滚动多少像素。
func max_view_px() -> float:
	return maxf(content_w() - _view_w(), 0.0)


func set_view_px(px: float) -> void:
	var nv: float = clampf(px, 0.0, max_view_px())
	if is_equal_approx(nv, view_px):
		return
	view_px = nv
	view_changed.emit(view_px)
	queue_redraw()


## 让某个步滚进可见区域（播放头跟随）。
func scroll_to_step(step: int) -> void:
	var cw: float = _cell_w()
	var vw: float = _view_w()
	var sx: float = float(step) * cw
	if sx < view_px + 1.0 or sx + cw > view_px + vw - 4.0:
		set_view_px(maxf(0.0, sx - vw * 0.28))


## 当前可见的步区间（起始步, 跨度步数），用来把波形条对齐到卷帘时间轴。
func visible_step_span() -> Vector2:
	var cw: float = _cell_w()
	return Vector2(view_px / cw, _view_w() / cw)


func _row_h() -> float:
	var sc: float = UIKit.ui_scale
	var extra: float = vel_h() if show_velocity else 0.0
	var avail: float = maxf(size.y - ruler_h() - extra - 4.0, 1.0)
	return clampf(avail / float(maxi(rows.size(), 1)), ROW_H_MIN * sc, ROW_H_MAX * sc)


func _grid_bottom() -> float:
	return ruler_h() + float(rows.size()) * _row_h()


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


func _drum_label(key: String) -> String:
	for dl in DRUM_LANES:
		if str(dl[0]) == key:
			return str(dl[1])
	return key


## 当前轨道「实际有音符」的视觉行范围（用于把音符滚进视野）；没有音符时返回整张卷帘。
func vis_range_for_track(ti: int) -> Vector2i:
	if rows.is_empty() or ti != track_index or drum_mode:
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
	var col: int = int((pos.x - label_w() + view_px) / _cell_w())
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


## 网格坐标（像素）→ {row, col}；鼓组与旋律共用。
func _cell_at_pos(pos: Vector2) -> Dictionary:
	if rows.is_empty() or pos.x < label_w() or pos.x > size.x - 2.0 or pos.y < ruler_h() or pos.y >= _grid_bottom():
		return {}
	var cw: float = _cell_w()
	var rh: float = _row_h()
	var col: int = int((pos.x - label_w() + view_px) / cw)
	var vr: int = int((pos.y - ruler_h()) / rh)
	if col < 0 or col >= steps or vr < 0 or vr >= rows.size():
		return {}
	return {"ok": true, "row": _vis_to_data(vr), "col": col}


## 旋律轨的命中测试：看是否落在已有音符（含它的长条）上。
func _hit(pos: Vector2) -> Dictionary:
	var c: Dictionary = _cell_at_pos(pos)
	if c.is_empty():
		return {"ok": false}
	var row: int = int(c["row"])
	var col: int = int(c["col"])
	var pitch := str(rows[row])
	if drum_mode:
		return {"ok": true, "row": row, "col": col, "pitch": pitch, "note_step": -1, "note_len": 1, "note_track": -1}
	for s in range(mini(steps, notes.size()) - 1, -1, -1):
		var cell: Array = MusicStudio._note_list(notes[s])
		if not cell.has(pitch):
			continue
		var ln: int = _note_len_at(s)
		if col >= s and col < mini(s + ln, steps):
			return {"ok": true, "row": row, "col": col, "pitch": pitch, "note_step": s, "note_len": ln, "note_track": track_index}
	return {"ok": true, "row": row, "col": col, "pitch": pitch, "note_step": -1, "note_len": 1, "note_track": -1}


func _paint_add(row: int, col: int) -> bool:
	row = _snap_row(row)
	if col < 0 or col >= steps or row < 0 or row >= rows.size():
		return false
	var pitch := str(rows[row])
	if _occupied(pitch, col) or _stroke_has(row, col):
		return false
	_paint_cells.append({"step": col, "pitch": pitch, "row": row})
	queue_redraw()
	return true


func _paint_to(row: int, col: int) -> void:
	row = _snap_row(row)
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


# ---------------- 鼓组轨：8 行鼓件，点 / 划动开关 ----------------

func _drum_has(key: String, col: int) -> bool:
	if col < 0 or col >= mini(steps, notes.size()):
		return false
	return MusicStudio._note_list(notes[col]).has(key)


func _drum_toggle_local(key: String, col: int, on: bool) -> bool:
	if col < 0 or col >= steps:
		return false
	while notes.size() <= col:
		notes.append([])
	while lens.size() <= col:
		lens.append(1)
	while vels.size() <= col:
		vels.append(100)
	var cell: Array = notes[col] if notes[col] is Array else []
	if on and not cell.has(key):
		cell.append(key)
	elif not on and cell.has(key):
		cell.erase(key)
	notes[col] = cell
	if cell.is_empty():
		lens[col] = 1
		vels[col] = 100
	else:
		lens[col] = 1
		vels[col] = _new_vel_or(100)
	queue_redraw()
	return true


func _new_vel_or(v: int) -> int:
	return clampi(v, 1, 127)


func _drum_apply(key: String, col: int, on: bool) -> void:
	if _drum_has(key, col) == on:
		return
	if not _drum_toggle_local(key, col, on):
		return
	for e in _drum_touched:
		if str(e["drum"]) == key and int(e["step"]) == col:
			e["on"] = on
			return
	_drum_touched.append({"drum": key, "step": col, "on": on})


var _last_touch_ms: int = -10000


func _gui_input(event: InputEvent) -> void:
	# 原生触控：把单指点/拖/抬映射为左键事件，沿用长按删除与连续绘制逻辑
	if event is InputEventScreenTouch:
		_last_touch_ms = Time.get_ticks_msec()
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touch_pts[st.index] = st.position
		else:
			_touch_pts.erase(st.index)
		if _touch_pts.size() >= 2:
			_pinch_active = true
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
				zoom_mul = clampf(zoom_mul * (d / _pinch_dist), 0.6, 3.0)
			_pinch_dist = d
			set_view_px(view_px - (mid.x - _pinch_mid.x))
			pan_y_request.emit(mid.y - _pinch_mid.y)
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
	if drum_mode:
		_gui_input_drum(event)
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
				_cancel_long_press()
				_press_note_step = nstep
				_press_pos = mb.position
				_long_press_timer.start()
				_press_step = nstep
				_press_row = row
				_press_pitch = npitch
				_press_x = mb.position.x
				_press_mode = "move"
				_drag_active = false
				_drag_delta = 0
				var block_right: float = label_w() + float(nstep + _note_len_at(nstep)) * cw - view_px
				var handle_w: float = minf(18.0 * UIKit.ui_scale, cw * 0.6)
				if mb.position.x > block_right - handle_w and _note_len_at(nstep) > 1:
					_press_mode = "resize"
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
				if _long_press_fired:
					_cancel_long_press()
					accept_event()
					return
				_cancel_long_press()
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
			if mm.position.distance_to(_press_pos) > 8.0 * UIKit.ui_scale:
				_cancel_long_press()
			var cw2: float = _cell_w()
			var delta: int = int(round((mm.position.x - _press_x) / cw2))
			if delta != _drag_delta:
				_drag_delta = delta
				_drag_active = delta != 0
			queue_redraw()
			accept_event()
			return
		var h3: Dictionary = _hit(mm.position)
		if bool(h3.get("ok", false)):
			var dr := int(h3["row"])
			var dc := int(h3["col"])
			if dc != _hover_col or dr != _hover_row:
				_hover_row = dr
				_hover_col = dc
				queue_redraw()
		if _hover_row != -1 and _vel_col_at(mm.position) >= 0:
			_hover_row = -1
			_hover_col = -1
			queue_redraw()


func _gui_input_drum(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			grab_focus()
			var c: Dictionary = _cell_at_pos(mb.position)
			if c.is_empty():
				return
			var row: int = int(c["row"])
			var col: int = int(c["col"])
			var key := str(rows[row])
			_drum_painting = true
			_drum_touched = []
			_drum_on = not _drum_has(key, col)
			_drum_last = {"row": row, "col": col}
			_drum_apply(key, col, _drum_on)
			accept_event()
		elif _drum_painting:
			_drum_painting = false
			var edits: Array = _drum_touched.duplicate(true)
			_drum_touched = []
			_drum_last = {}
			queue_redraw()
			if not edits.is_empty():
				drum_edits.emit(edits)
			accept_event()
	elif event is InputEventMouseMotion and _drum_painting:
		var mm := event as InputEventMouseMotion
		var c2: Dictionary = _cell_at_pos(mm.position)
		if c2.is_empty():
			return
		var row2: int = int(c2["row"])
		var col2: int = int(c2["col"])
		if not _drum_last.is_empty() and int(_drum_last["row"]) == row2:
			var last_col: int = int(_drum_last["col"])
			if col2 != last_col:
				var dir: int = 1 if col2 > last_col else -1
				var cc: int = last_col + dir
				while true:
					_drum_apply(str(rows[row2]), cc, _drum_on)
					if cc == col2:
						break
					cc += dir
		else:
			_drum_apply(str(rows[row2]), col2, _drum_on)
		_drum_last = {"row": row2, "col": col2}
		accept_event()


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
			var end2: int = e0
			while end2 - s0 + 1 < want and end2 + 1 < steps and not _occupied(pitch, end2 + 1):
				end2 += 1
			out.append({"step": s0, "pitch": pitch, "len": end2 - s0 + 1})
			i += 1
	return out


func _finish_drag() -> void:
	if _press_step < 0:
		return
	var pstep: int = _press_step
	var mode: String = _press_mode
	var orig_len: int = _note_len_at(pstep)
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
	if nw >= 14.0 * UIKit.ui_scale:
		draw_rect(Rect2(nx + nw - 2.5, ny + 1.0, 2.5, nh - 2.0), base_col.lightened(0.18), true)
	var vw: float = maxf((nw - 6.0) * (float(vel) / 127.0), 2.0)
	draw_rect(Rect2(nx + 3.0, ny + nh - 2.5, vw, 1.5), Color(1, 1, 1, 0.3 if alpha < 1.0 else 0.38), true)
	var wkind: String = wave_kind(inst_kind)
	if wkind != "" and nw >= 10.0 * UIKit.ui_scale and nh >= 7.0 * UIKit.ui_scale:
		var wduty: float = duty_pct if inst_kind == instrument else 0.0
		_draw_block_wave(wkind, nx, ny, nw, nh, base_col, 0.34 if alpha >= 1.0 else 0.2, wduty)
	if preview:
		draw_rect(Rect2(nx, ny, nw, nh), Color(1, 1, 1, 0.7), false, 1.0)
	else:
		draw_rect(Rect2(nx, ny, nw, nh), Color(1, 1, 1, 0.96) if is_sel else edge, false, 1.5 if is_sel else 1.0)
	if with_text and nw >= 24.0 * UIKit.ui_scale and nh >= 9.0 * UIKit.ui_scale:
		var txt_col: Color = Color("#07100C") if base_col.get_luminance() > 0.55 else Color("#F4F4F5")
		if alpha < 1.0:
			txt_col.a = 0.55
		var label_txt: String = _row_label(r_idx)
		if draw_len > 1 and nw >= 52.0 * UIKit.ui_scale:
			label_txt += " · %d步" % draw_len
		draw_string(font, Vector2(nx + 5.0, ny + nh * 0.68), label_txt, HORIZONTAL_ALIGNMENT_LEFT, int(nw - 9.0), UIKit.fs(9), txt_col)


func wave_kind(inst: String) -> String:
	match inst:
		"square", "pulse25", "pulse12", "triangle", "saw", "sine", "lead", "noise":
			return inst
		"chipbass":
			return "triangle"
		"drumkit":
			return "noise"
	return ""


func wave_sample(kind: String, t_in: float, duty_pct: float = 0.0) -> float:
	var t: float = t_in - floor(t_in)
	var duty: float = MusicStudio.duty_effective(kind, duty_pct)
	match kind:
		"square", "pulse25", "pulse12", "lead":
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


func _draw_keyboard(font: Font, gy: float, rh: float, nrows: int, active_row: int) -> void:
	var sc: float = UIKit.ui_scale
	var lw: float = label_w()
	draw_rect(Rect2(0.0, gy, lw, float(nrows) * rh), Color("#0E1015"), true)
	for vr in range(nrows):
		var r: int = _vis_to_data(vr)
		var ry: float = gy + float(vr) * rh
		var nm: String = str(rows[r])
		var active: bool = r == active_row
		if drum_mode:
			draw_rect(Rect2(2.0, ry + 0.5, lw - 4.0, rh - 1.0), Color("#2A2015") if active else Color("#1B1712"), true)
			draw_rect(Rect2(lw - 3.0, ry + 0.5, 2.0, rh - 1.0), Color("#F2B84B") if active else Color("#6E5A3C"), true)
			draw_string(font, Vector2(8.0 * sc, ry + rh * 0.68), _drum_label(nm), HORIZONTAL_ALIGNMENT_LEFT, int(lw - 16.0 * sc), UIKit.fs(11), Color("#FFE3B8") if active else Color("#D9B98C"))
			continue
		var black: bool = _is_black(nm)
		var in_scale: bool = true
		if not scale_pcs.is_empty():
			var km: int = MusicStudio.note_to_midi(nm)
			in_scale = km < 0 or ((km % 12 + 12) % 12) in scale_pcs
		if black:
			# 黑键：深色短键，只占键盘宽度约 62%，右侧露出白键底色
			var kw: float = lw * 0.64
			var kb: Color = track_color.lightened(0.16) if active else Color("#111319")
			draw_rect(Rect2(0.0, ry + 1.0, kw, rh - 2.0), kb, true)
			draw_rect(Rect2(kw, ry, lw - kw, rh), Color("#DDE1E9") if active else Color("#C9CED8"), true)
			draw_rect(Rect2(0.0, ry + 0.5, lw - 0.5, rh - 1.0), Color(0, 0, 0, 0.4), false, 1.0)
			if rh >= 13.0 * sc:
				draw_string(font, Vector2(3.0 * sc, ry + rh * 0.66), nm, HORIZONTAL_ALIGNMENT_LEFT, int(kw - 6.0 * sc), UIKit.fs(8), Color("#C7D3E6") if not active else Color("#FFFFFF"))
		else:
			# 白键：亮色满宽键，底部有细分隔线；C 音标名
			var wb: Color = track_color.lightened(0.45) if active else Color("#E4E7EE")
			if not scale_pcs.is_empty() and not in_scale:
				wb = wb.darkened(0.35)
			draw_rect(Rect2(0.0, ry + 0.5, lw - 0.5, rh - 1.0), wb, true)
			draw_line(Vector2(0.0, ry + rh - 0.5), Vector2(lw - 1.0, ry + rh - 0.5), Color(0, 0, 0, 0.42), 1.0)
			if rh >= 11.0 * sc and nm.begins_with("C"):
				draw_string(font, Vector2(8.0 * sc, ry + rh * 0.68), nm, HORIZONTAL_ALIGNMENT_LEFT, int(lw - 12.0 * sc), UIKit.fs(10), Color("#16181E"))
			if not scale_pcs.is_empty() and in_scale:
				draw_circle(Vector2(lw - 8.0 * sc, ry + rh * 0.5), maxf(2.2 * sc, 1.5), Color("#4FA8E0"))
	draw_line(Vector2(lw, gy), Vector2(lw, gy + float(nrows) * rh), Color(1, 1, 1, 0.22), 1.0)
	# 键盘左上角
	draw_rect(Rect2(0.0, 0.0, lw, ruler_h()), Color("#0A0B0E"), true)
	draw_line(Vector2(lw, 0.0), Vector2(lw, ruler_h()), Color(1, 1, 1, 0.18), 1.0)
	draw_line(Vector2(0.0, ruler_h()), Vector2(lw, ruler_h()), Color(1, 1, 1, 0.14), 1.0)


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 40.0 or h < 20.0:
		return
	var sc: float = UIKit.ui_scale
	var cw: float = _cell_w()
	var rh: float = _row_h()
	var lw: float = label_w()
	var ruh: float = ruler_h()
	var gx: float = lw - view_px
	var gy: float = ruh
	var font := UIKit.draw_font(self)
	var nrows: int = rows.size()
	var grid_h: float = float(nrows) * rh
	var vty: float = gy + grid_h
	# 背景
	draw_rect(Rect2(0, 0, w, h), Color("#0C0D10"), true)
	draw_rect(Rect2(0, 0, w, ruh), Color("#0A0B0E"), true)
	if nrows == 0:
		return
	# 网格底色（只画可见范围）
	var vis_start: float = view_px
	var vis_end: float = view_px + (w - lw)
	# 黑白行底色（调式开启时：调内音轻微提亮、离调音压暗，方便看清可用音）
	if not drum_mode:
		var scale_on: bool = not scale_pcs.is_empty()
		var midi_map: Dictionary = {}
		if scale_on:
			for r in range(nrows):
				var mm: int = MusicStudio.note_to_midi(str(rows[r]))
				midi_map[r] = mm >= 0 and ((mm % 12 + 12) % 12) in scale_pcs
		for vr in range(nrows):
			var r: int = _vis_to_data(vr)
			var ry: float = gy + float(vr) * rh
			if _is_black(str(rows[r])):
				draw_rect(Rect2(lw, ry, w - lw, rh), Color(0, 0, 0, 0.30), true)
			elif vr % 2 == 1:
				draw_rect(Rect2(lw, ry, w - lw, rh), Color(1, 1, 1, 0.022), true)
			if scale_on:
				if bool(midi_map.get(r, false)):
					draw_rect(Rect2(lw, ry, w - lw, rh), Color(0.31, 0.66, 0.88, 0.075), true)
				else:
					draw_rect(Rect2(lw, ry, w - lw, rh), Color(0, 0, 0, 0.22), true)
	else:
		for vr in range(nrows):
			if vr % 2 == 1:
				draw_rect(Rect2(lw, gy + float(vr) * rh, w - lw, rh), Color(1, 1, 1, 0.025), true)
	# 当前行高亮（悬停 / 正在画）
	var active_row: int = -1
	if drum_mode:
		if not _drum_last.is_empty():
			active_row = int(_drum_last["row"])
	elif _painting and _paint_last_row >= 0:
		active_row = _paint_last_row
	elif _hover_row >= 0 and _press_step < 0 and not _painting:
		active_row = _hover_row
	if active_row >= 0 and active_row < nrows:
		draw_rect(Rect2(lw, gy + float(_data_to_vis(active_row)) * rh, w - lw, rh), Color(track_color.r, track_color.g, track_color.b, 0.08), true)

	# ---- 竖线 / 步组 / 拍（只画可见列）----
	var col0: int = clampi(int(floor(vis_start / cw)), 0, steps)
	var col1: int = clampi(int(ceil(vis_end / cw)), 0, steps)
	for s in range(col0, col1 + 1):
		var x0: float = gx + float(s) * cw
		if s >= steps and s != 0:
			continue
		var is_bar: bool = s % 16 == 0
		var is_beat: bool = s % 4 == 0
		if s > 0:
			var lc: Color = Color(1, 1, 1, 0.22) if is_bar else (Color(1, 1, 1, 0.09) if is_beat else Color(1, 1, 1, 0.035))
			draw_line(Vector2(x0, gy), Vector2(x0, gy + grid_h), lc, 1.5 if is_bar else 1.0)
		# 鼓组：每步小方格底
		if drum_mode and s < steps:
			for vr in range(nrows):
				var cell_r := Rect2(x0 + 1.5, gy + float(vr) * rh + 2.0, maxf(cw - 3.0, 2.0), maxf(rh - 4.0, 2.0))
				draw_rect(cell_r, Color(1, 1, 1, 0.06 if is_beat else 0.035), true)

	# ---- 音符 ----
	if drum_mode:
		for s in range(maxi(col0 - 1, 0), mini(col1 + 1, mini(steps, notes.size()))):
			var cell: Array = MusicStudio._note_list(notes[s])
			if cell.is_empty():
				continue
			for key in cell:
				var r_idx: int = int(_row_map.get(str(key), -1))
				if r_idx < 0:
					continue
				var nx: float = gx + float(s) * cw + 2.0
				var ny: float = gy + float(_data_to_vis(r_idx)) * rh + 3.0
				var nw: float = maxf(cw - 4.0, 2.0)
				var nh: float = maxf(rh - 6.0, 2.0)
				var on: bool = true
				draw_rect(Rect2(nx, ny, nw, nh), Color("#F2B84B").darkened(0.08), true)
				draw_rect(Rect2(nx, ny, nw, nh), Color(1, 1, 1, 0.45), false, 1.0)
				if band_ok(active_row, r_idx) and false:
					pass
	else:
		for s in range(maxi(col0 - 1, 0), mini(col1 + 1, mini(steps, notes.size()))):
			var cell2: Array = MusicStudio._note_list(notes[s])
			if cell2.is_empty():
				continue
			var len_s: int = _note_len_at(s)
			var vel: int = _note_vel_at(s)
			for note_pitch in cell2:
				var r_idx2: int = int(_row_map.get(str(note_pitch), -1))
				if r_idx2 < 0:
					continue
				var draw_start: int = s
				var draw_len: int = len_s
				if s == _press_step and _drag_active:
					if _press_mode == "resize":
						draw_len = clampi(len_s + _drag_delta, 1, MusicStudio.MAX_NOTE_LEN)
						draw_len = mini(draw_len, steps - draw_start)
					else:
						draw_start = clampi(s + _drag_delta, 0, steps - 1)
				var is_sel2: bool = s == selected_step or (s == _press_step and _drag_active)
				_draw_note_block(font, gx, gy, cw, rh, draw_start, draw_len, r_idx2, track_color, vel, is_sel2, 1.0, true, instrument)
		# 本次笔画预览
		var pv: Array = _build_paint_notes()
		for pc in pv:
			var pr_idx: int = int(_row_map.get(str(pc["pitch"]), -1))
			if pr_idx < 0:
				continue
			_draw_note_block(font, gx, gy, cw, rh, int(pc["step"]), int(pc["len"]), pr_idx, track_color.lightened(0.12), 110, false, 0.72, true, instrument, true)
	# 播放头
	if play_step >= 0 and play_step < steps:
		var px0: float = gx + float(play_step) * cw
		if px0 + cw > lw and px0 < w:
			draw_rect(Rect2(px0, gy, cw, grid_h), Color(1, 1, 1, 0.10), true)
	# 悬停格
	if _press_step < 0 and not _painting and not _drum_painting and _hover_row >= 0 and _hover_col >= 0 and _hover_col < steps:
		var hx0: float = gx + float(_hover_col) * cw
		if hx0 + cw > lw and hx0 < w:
			draw_rect(Rect2(hx0, gy + float(_data_to_vis(_hover_row)) * rh, cw, rh), Color(1, 1, 1, 0.07), true)
	# ---- 标尺（随网格滚动）----
	var label_until_x: float = -1.0
	for s in range(col0, col1 + 1):
		if s < 0 or s >= steps:
			continue
		var x1: float = gx + float(s) * cw
		var is_bar2: bool = s % 16 == 0
		var is_beat2: bool = s % 4 == 0
		if is_bar2:
			var btxt: String = ("第 %d 步" % (s + 1)) if cw >= 20.0 * sc else str(s + 1)
			draw_string(font, Vector2(x1 + 3.0 * sc, ruh - 6.0 * sc), btxt, HORIZONTAL_ALIGNMENT_LEFT, cw * 4.0, UIKit.fs(10), Color("#E6EDF3"))
			label_until_x = x1 + 3.0 * sc + font.get_string_size(btxt, HORIZONTAL_ALIGNMENT_LEFT, -1, UIKit.fs(10)).x + 3.0 * sc
		elif is_beat2:
			if x1 >= label_until_x:
				draw_string(font, Vector2(x1, ruh - 6.0 * sc), str(s), HORIZONTAL_ALIGNMENT_CENTER, cw, UIKit.fs(9), Color(1, 1, 1, 0.62))
		elif cw >= 24.0 * sc and x1 >= label_until_x:
			draw_string(font, Vector2(x1, ruh - 6.0 * sc), str(s), HORIZONTAL_ALIGNMENT_CENTER, cw, UIKit.fs(8), Color(1, 1, 1, 0.25))
		if is_bar2 and s > 0:
			draw_line(Vector2(x1, gy), Vector2(x1, gy + grid_h), Color(1, 1, 1, 0.22), 1.5)
	if play_step >= 0 and play_step < steps:
		var ppx: float = gx + float(play_step) * cw
		draw_rect(Rect2(ppx, ruh - 3.0, cw, 3.0), track_color, true)
	draw_line(Vector2(lw, ruh), Vector2(w, ruh), Color(1, 1, 1, 0.14), 1.0)
	# ---- 左侧钢琴键盘 / 鼓件列（固定，最后画，盖住滚到左边的网格）----
	_draw_keyboard(font, gy, rh, nrows, active_row)
	# 网格外框（右、下）
	draw_line(Vector2(lw, gy + grid_h), Vector2(w, gy + grid_h), Color(1, 1, 1, 0.14), 1.0)

	# ---------------- 底部力度通道 ----------------
	if not show_velocity:
		return
	var lane_top: float = vty + 5.0 * sc
	var lane_bot: float = maxf(h - 4.0, lane_top + 8.0)
	var lane_h: float = maxf(lane_bot - lane_top, 1.0)
	draw_rect(Rect2(0, vty, w, maxf(h - vty, 0.0)), Color("#090A0E"), true)
	draw_rect(Rect2(0, vty, lw, maxf(h - vty, 0.0)), Color("#101217"), true)
	draw_line(Vector2(0, vty), Vector2(w, vty), Color(1, 1, 1, 0.16), 1.0)
	draw_string(font, Vector2(8.0, vty + 21.0 * sc), "力度", HORIZONTAL_ALIGNMENT_LEFT, int(lw - 10.0), UIKit.fs(11), Color(1, 1, 1, 0.55))
	if play_step >= 0 and play_step < steps:
		var vpx: float = gx + float(play_step) * cw
		if vpx + cw > lw and vpx < w:
			draw_rect(Rect2(vpx, vty + 1.0, cw, maxf(h - vty - 1.0, 0.0)), Color(1, 1, 1, 0.055), true)
	for s in range(maxi(col0, 0), mini(col1 + 1, mini(steps, notes.size()))):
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
	draw_rect(Rect2(lw, vty, w - lw, maxf(h - vty, 0.0)), Color(1, 1, 1, 0.12), false, 1.0)


func band_ok(a: int, b: int) -> bool:
	return a >= 0 and a == b

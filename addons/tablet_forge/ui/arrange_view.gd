# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 编排视图（Main）—— 类 FL Playlist 的「Main + 素材调」时间轴（自绘控件）。
## 上面一行是 Main：把下面的「调 1 / 调 2 …」素材块按住拖进 Main，松手处生成 clip（按小节吸附，重叠拒绝）；
## 已有 clip 可以左右拖到别的小节，双击打开该调去卷帘编辑；
## 点 Main 行的空位也能把当前选中的素材放进来（拖拽的快捷替代）。

signal clip_selected(idx: int)
signal src_selected(pat: int)
signal clip_move_requested(idx: int, new_start: int)
signal clip_add_requested(pat: int, start: int)
signal pattern_open_requested(pat: int)
signal notice(text: String)

const UIKit = preload("res://addons/tablet_forge/ui/ui_kit.gd")
const MusicStudio = preload("res://addons/tablet_forge/core/music_studio.gd")

const BAR_STEPS := 16
const RULER_H := 22.0
const MAIN_H := 52.0
const SRC_H := 38.0
const LANE_GAP := 5.0
const LABEL_W := 92.0
const HINT_H := 18.0
const BARS_MIN := 16

var clips: Array = []
var pats: Array = []
var pat_colors: Array = []
var tracks: Array = []
var steps: int = 16
var sel_clip: int = -1
var sel_src: int = 0
var play_step: int = -1
var bars: int = BARS_MIN

var _font: Font
var _drag: Dictionary = {}
var _hover_bar: int = -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_bars_update()


func on_ui_scale_changed() -> void:
	_update_min_size()
	queue_redraw()


func label_w() -> float:
	return LABEL_W * UIKit.ui_scale


func ruler_h() -> float:
	return RULER_H * UIKit.ui_scale


func main_h() -> float:
	return MAIN_H * UIKit.ui_scale


func src_h() -> float:
	return SRC_H * UIKit.ui_scale


func _bars_update() -> void:
	var mx: int = BARS_MIN
	for c in clips:
		if typeof(c) == TYPE_DICTIONARY:
			mx = maxi(mx, int(ceil(float(int(c.get("start", 0)) + int(c.get("len", BAR_STEPS))) / float(BAR_STEPS))) + 2)
	bars = clampi(mx, BARS_MIN, 64)


func _update_min_size() -> void:
	var h: float = ruler_h() + main_h() + 8.0 * UIKit.ui_scale + float(maxi(pats.size(), 1)) * (src_h() + LANE_GAP * UIKit.ui_scale) + HINT_H * UIKit.ui_scale + 8.0
	var ms := Vector2(label_w() + 320.0 * UIKit.ui_scale, h)
	if custom_minimum_size != ms:
		custom_minimum_size = ms


func set_state(p_clips: Array, p_pats: Array, p_steps: int, p_tracks: Array, p_colors: Array, p_sel_clip: int, p_sel_src: int, p_play_step: int = -1) -> void:
	clips = p_clips
	pats = p_pats
	steps = clampi(p_steps, 16, 128)
	tracks = p_tracks
	pat_colors = p_colors
	sel_clip = p_sel_clip
	sel_src = p_sel_src
	play_step = p_play_step
	_bars_update()
	_update_min_size()
	queue_redraw()


func set_play_step(step: int) -> void:
	if step == play_step:
		return
	play_step = step
	queue_redraw()


func _bar_w() -> float:
	return maxf((size.x - label_w() - 6.0) / float(maxi(bars, 1)), 6.0)


func _main_y() -> float:
	return ruler_h() + 3.0 * UIKit.ui_scale


func _src_y(i: int) -> float:
	return _main_y() + main_h() + 6.0 * UIKit.ui_scale + float(i) * (src_h() + LANE_GAP * UIKit.ui_scale)


func _bar_at(x: float) -> int:
	if x < label_w():
		return -1
	var bw: float = _bar_w()
	return clampi(int(floor((x - label_w()) / bw)), 0, bars - 1)


func _in_main(pos: Vector2) -> bool:
	var y0: float = _main_y()
	return pos.x >= label_w() and pos.y >= y0 and pos.y <= y0 + main_h()


func _src_lane_at(pos: Vector2) -> int:
	if pos.x < label_w():
		return -1
	for i in range(pats.size()):
		var y0: float = _src_y(i)
		if pos.y >= y0 and pos.y <= y0 + src_h():
			return i
	return -1


func _clip_at(pos: Vector2) -> int:
	if not _in_main(pos):
		return -1
	var bw: float = _bar_w()
	for i in range(clips.size()):
		var c: Dictionary = clips[i]
		var x0: float = label_w() + float(int(c.get("start", 0))) / float(BAR_STEPS) * bw
		var w: float = maxf(float(int(c.get("len", BAR_STEPS))) / float(BAR_STEPS) * bw, 10.0)
		if pos.x >= x0 and pos.x <= x0 + w:
			return i
	return -1


## 起点 start（步）+ 长度 len（步）是否和别的 clip 重叠（忽略 ignore_idx）。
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
		return str((pats[pat_idx] as Dictionary).get("name", "调 %d" % (pat_idx + 1)))
	return "?"


func _pat_color(pat_idx: int) -> Color:
	if pat_colors.is_empty():
		return Color("#9BE8CF")
	return pat_colors[abs(pat_idx) % pat_colors.size()]


## 调在 Main 里的默认长度：就是它自己的步数（各 Pattern 共用 steps：16 步 = 1 小节，32 步 = 2 小节…）
func _pat_len(_pat_idx: int) -> int:
	return clampi(steps, BAR_STEPS, BAR_STEPS * MusicStudio.MAX_CLIP_BARS)


func _src_block_rect(i: int) -> Rect2:
	var bw: float = _bar_w()
	var pat_bars: int = maxi(1, int(ceil(float(_pat_len(i)) / float(BAR_STEPS))))
	var w: float = maxf(minf(float(pat_bars) * bw, bw * float(BARS_MIN) * 0.5), 64.0 * UIKit.ui_scale)
	return Rect2(label_w() + 2.0, _src_y(i) + 2.0, w - 4.0, src_h() - 4.0 * UIKit.ui_scale)


func _gui_input(event: InputEvent) -> void:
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
					pattern_open_requested.emit(int(c.get("pat", 0)))
					accept_event()
					return
				var cur_bar: int = int(c.get("start", 0)) / BAR_STEPS
				_drag = {"kind": "move", "clip": ci, "grab": _bar_at(mb.position.x) - cur_bar, "press": mb.position, "moved": false, "over": true}
				queue_redraw()
				accept_event()
				return
			if _in_main(mb.position):
				# Main 行空位：把当前选中的素材放进来（拖拽的快捷替代）
				var bar: int = _bar_at(mb.position.x)
				if bar >= 0 and sel_src >= 0 and sel_src < pats.size():
					var ln: int = _pat_len(sel_src)
					if _can_place(bar * BAR_STEPS, ln):
						clip_add_requested.emit(sel_src, bar * BAR_STEPS)
					else:
						notice.emit("这一小节已有 clip，换个位置")
				accept_event()
				return
			var li: int = _src_lane_at(mb.position)
			if li >= 0:
				var r: Rect2 = _src_block_rect(li)
				if r.has_point(mb.position):
					sel_src = li
					src_selected.emit(li)
					_drag = {"kind": "add", "pat": li, "press": mb.position, "moved": false, "over": false}
					queue_redraw()
				accept_event()
				return
		else:
			_finish_drag(mb.position)
			accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if not _drag.is_empty():
			var p0: Vector2 = _drag.get("press", mm.position)
			if mm.position.distance_to(p0) > 6.0 * UIKit.ui_scale:
				_drag["moved"] = true
			_drag["over"] = _in_main(mm.position)
			_hover_bar = _bar_at(mm.position.x)
			_drag["hover"] = _hover_bar
			queue_redraw()
			accept_event()
			return
		var hb: int = _bar_at(mm.position.x) if _in_main(mm.position) else -1
		if hb != _hover_bar:
			_hover_bar = hb
			queue_redraw()


func _finish_drag(pos: Vector2) -> void:
	if _drag.is_empty():
		return
	var d: Dictionary = _drag
	_drag = {}
	_hover_bar = -1
	if not bool(d.get("moved", false)):
		queue_redraw()
		return
	var bar: int = _bar_at(pos.x)
	if d["kind"] == "move" and _in_main(pos) and bar >= 0:
		var ci: int = int(d["clip"])
		if ci >= 0 and ci < clips.size():
			var c: Dictionary = clips[ci]
			var target: int = clampi(bar - int(d.get("grab", 0)), 0, bars - 1) * BAR_STEPS
			if target != int(c.get("start", 0)):
				if _can_place(target, int(c.get("len", BAR_STEPS)), ci):
					clip_move_requested.emit(ci, target)
				else:
					notice.emit("第 %d 小节已有别的 clip，不能移到那里" % (target / BAR_STEPS + 1))
	elif d["kind"] == "add":
		var pat: int = int(d["pat"])
		if bool(d.get("over", false)) and bar >= 0:
			var ln: int = _pat_len(pat)
			if _can_place(bar * BAR_STEPS, ln):
				clip_add_requested.emit(pat, bar * BAR_STEPS)
			else:
				notice.emit("这一小节已有 clip，换个空位（拖到 Main 行的空位再松手）")
		else:
			notice.emit("拖到 Main 行的时间轴上再松手，才会加进来")
	queue_redraw()


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 40.0 or h < 40.0:
		return
	var sc: float = UIKit.ui_scale
	var font: Font = _font if _font != null else UIKit.draw_font(self)
	_font = font
	var lw: float = label_w()
	var ruh: float = ruler_h()
	var bw: float = _bar_w()
	draw_rect(Rect2(0, 0, w, h), Color("#0C0D10"), true)
	# 标尺
	draw_rect(Rect2(0, 0, w, ruh), Color("#0A0B0E"), true)
	for b in range(bars):
		var x: float = lw + float(b) * bw
		if b % 4 == 0 or bw >= 34.0 * sc:
			draw_string(font, Vector2(x + 2.0, ruh - 5.0 * sc), "%d" % (b + 1), HORIZONTAL_ALIGNMENT_LEFT, bw, UIKit.fs(9), Color(1, 1, 1, 0.7 if b % 4 == 0 else 0.4))
		if b > 0:
			draw_line(Vector2(x, 0.0), Vector2(x, h), Color(1, 1, 1, 0.16 if b % 4 == 0 else 0.05), 1.0)
	draw_line(Vector2(0, ruh), Vector2(w, ruh), Color(1, 1, 1, 0.12), 1.0)

	# ---- Main 行 ----
	var my: float = _main_y()
	var mh: float = main_h()
	draw_rect(Rect2(lw, my, w - lw, mh), Color("#10131A"), true)
	draw_rect(Rect2(lw, my, w - lw, mh), Color(1, 1, 1, 0.08), false, 1.0)
	draw_string(font, Vector2(8.0 * sc, my + mh * 0.5 + 4.0 * sc), "Main", HORIZONTAL_ALIGNMENT_LEFT, int(lw - 12.0 * sc), UIKit.fs(13), Color("#E6EDF3"))
	draw_string(font, Vector2(8.0 * sc, my + mh * 0.5 + 17.0 * sc), "成品编排", HORIZONTAL_ALIGNMENT_LEFT, int(lw - 12.0 * sc), UIKit.fs(9), Color(1, 1, 1, 0.4))
	if clips.is_empty() or (clips.size() == 1 and false):
		pass
	for i in range(clips.size()):
		var c2: Dictionary = clips[i]
		var pat: int = int(c2.get("pat", 0))
		var x0: float = lw + float(int(c2.get("start", 0))) / float(BAR_STEPS) * bw
		var cw: float = maxf(float(int(c2.get("len", BAR_STEPS))) / float(BAR_STEPS) * bw - 2.0, 10.0)
		var cr := Rect2(x0 + 1.0, my + 5.0 * sc, cw, mh - 10.0 * sc)
		var col: Color = _pat_color(pat)
		draw_rect(cr, Color(col.r, col.g, col.b, 0.24), true)
		draw_rect(cr, col.lightened(0.15) if i == sel_clip else Color(col.r, col.g, col.b, 0.6), false, 2.0 if i == sel_clip else 1.0)
		draw_rect(Rect2(cr.position.x, cr.position.y, minf(3.0, cr.size.x), cr.size.y), col, true)
		_draw_pat_ticks(cr, pat, int(c2.get("start", 0)), int(c2.get("len", BAR_STEPS)), col, 0.55)
		var cap: String = "%s · %d 小节" % [_pat_name(pat), int(c2.get("len", BAR_STEPS)) / BAR_STEPS]
		draw_string(font, Vector2(cr.position.x + 6.0 * sc, cr.position.y + 14.0 * sc), cap, HORIZONTAL_ALIGNMENT_LEFT, int(cr.size.x - 10.0), UIKit.fs(10), Color("#F2F6FC"))
	# 悬停小节提示 + 拖拽落点预览
	if not _drag.is_empty() and bool(_drag.get("moved", false)):
		var dk: String = str(_drag.get("kind", ""))
		var hb: int = int(_drag.get("hover", -1))
		if bool(_drag.get("over", false)) and hb >= 0:
			var glen: int = BAR_STEPS
			var ign: int = -1
			if dk == "move":
				ign = int(_drag["clip"])
				glen = int((clips[ign] as Dictionary).get("len", BAR_STEPS))
				hb = clampi(hb - int(_drag.get("grab", 0)), 0, bars - 1)
			elif dk == "add":
				glen = _pat_len(int(_drag["pat"]))
			var stt: int = hb * BAR_STEPS
			var okc: bool = _can_place(stt, glen, ign) and stt + glen <= bars * BAR_STEPS
			var gx0: float = lw + float(hb) * bw
			var gw: float = float(glen) / float(BAR_STEPS) * bw
			var gcol: Color = Color("#9BE8CF") if okc else Color("#FF8F8F")
			draw_rect(Rect2(gx0, my + 4.0 * sc, gw, mh - 8.0 * sc), Color(gcol.r, gcol.g, gcol.b, 0.16), true)
			draw_rect(Rect2(gx0, my + 4.0 * sc, gw, mh - 8.0 * sc), gcol, false, 1.5)
			var tip: String = ("第 %d–%d 小节 · 松手放入" % [hb + 1, hb + glen / BAR_STEPS]) if okc else ("第 %d 小节 · 重叠" % (hb + 1))
			draw_string(font, Vector2(gx0 + 5.0 * sc, my + 20.0 * sc), tip, HORIZONTAL_ALIGNMENT_LEFT, int(gw - 8.0), UIKit.fs(10), gcol.lightened(0.2))

	# ---- 素材行：每个「调」一条 ----
	for i in range(pats.size()):
		var sy: float = _src_y(i)
		var sh: float = src_h()
		draw_string(font, Vector2(8.0 * sc, sy + sh * 0.5 + 4.0 * sc), _pat_name(i), HORIZONTAL_ALIGNMENT_LEFT, int(lw - 10.0 * sc), UIKit.fs(12), Color("#E6EDF3"))
		draw_string(font, Vector2(8.0 * sc, sy + sh * 0.5 + 16.0 * sc), "%d 步" % _pat_len(i), HORIZONTAL_ALIGNMENT_LEFT, int(lw - 10.0 * sc), UIKit.fs(9), Color(1, 1, 1, 0.4))
		# 轨道背景
		draw_rect(Rect2(lw, sy, w - lw, sh), Color(1, 1, 1, 0.025 if i % 2 == 0 else 0.012), true)
		var br: Rect2 = _src_block_rect(i)
		var pc: Color = _pat_color(i)
		var dim: bool = not _drag.is_empty() and str(_drag.get("kind", "")) == "add" and int(_drag.get("pat", -1)) == i and bool(_drag.get("moved", false))
		draw_rect(br, Color(pc.r, pc.g, pc.b, 0.12 if dim else 0.26), true)
		draw_rect(br, Color("#FFFFFF") if i == sel_src else Color(pc.r, pc.g, pc.b, 0.65), false, 2.0 if i == sel_src else 1.0)
		draw_rect(Rect2(br.position.x, br.position.y, 3.0, br.size.y), pc, true)
		_draw_pat_ticks(br, i, 0, _pat_len(i), pc, 0.7 if i == sel_src else 0.45)
		var nm: String = "%s · %d 步 · ⠿ 拖进 Main" % [_pat_name(i), _pat_len(i)]
		draw_string(font, Vector2(br.position.x + 7.0 * sc, br.position.y + 15.0 * sc), nm, HORIZONTAL_ALIGNMENT_LEFT, int(br.size.x - 12.0), UIKit.fs(10), Color("#EDF1F7"))
	# 播放头
	if play_step >= 0 and play_step < bars * BAR_STEPS:
		var px: float = lw + float(play_step) / float(BAR_STEPS) * bw
		draw_line(Vector2(px, ruh), Vector2(px, _src_y(pats.size() - 1) + src_h() if not pats.is_empty() else my + mh), Color("#9BE8CF"), 1.5)
	# 底部提示
	var hint_y: float = h - 4.0 * sc
	draw_string(font, Vector2(8.0 * sc, hint_y), "按住素材块拖进 Main；点 Main 空位加入所选；拖 clip 改位置；双击 clip 打开该调画音符", HORIZONTAL_ALIGNMENT_LEFT, int(w - 16.0 * sc), UIKit.fs(10), Color(1, 1, 1, 0.42))


## 在矩形里给某个 Pattern 画音符缩略刻度（按 clip 的 start/len 循环取该 Pattern 的音符）。
func _draw_pat_ticks(rect: Rect2, pat_idx: int, start_step: int, len_steps: int, col: Color, alpha: float) -> void:
	if pat_idx < 0 or pat_idx >= pats.size() or len_steps <= 0:
		return
	var data = (pats[pat_idx] as Dictionary).get("data", {})
	if typeof(data) != TYPE_DICTIONARY:
		return
	var n_tracks: int = maxi(tracks.size(), 1)
	var tick_h: float = clampf((rect.size.y - 22.0) / float(n_tracks + 1), 1.5, 4.0)
	var ty0: float = rect.position.y + 18.0
	var x0: float = rect.position.x + 5.0
	var tw: float = maxf(rect.size.x - 10.0, 1.0)
	var st_span: int = len_steps
	var step_px: float = tw / float(maxi(st_span, 1))
	var tick_w: float = maxf(step_px - 0.6, 1.0)
	for ti in range(tracks.size()):
		var tid: String = str((tracks[ti] as Dictionary).get("id", ""))
		var d = data.get(tid, {})
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var notes: Array = d.get("notes", [])
		if notes.is_empty():
			continue
		for i in range(mini(st_span, 1024)):
			var in_pat: int = (start_step + i) % maxi(steps, 1)
			if in_pat >= notes.size():
				continue
			var cell: Array = MusicStudio._note_list(notes[in_pat])
			if cell.is_empty():
				continue
			var ry: float = ty0 + float(ti) * (tick_h + 1.5)
			draw_rect(Rect2(x0 + float(i) * step_px, ry, tick_w, tick_h), Color(col.r, col.g, col.b, alpha), true)

# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 整段双声道波形条（上 L / 下 R），v3：时间轴与下方卷帘/编排完全对齐。
## - set_window(start_step, span_steps, left_pad)：只画当前可视时间窗（步单位），
##   左侧留出与卷帘键盘列相同的宽度，网格区的横坐标与下方卷帘逐像素对应；
##   卷帘横向滚动 / 加长时由 music_view 同步调用，拍组线与拍线与卷帘标尺重合。
## - 未调用 set_window 时退化为画完整 0..total_steps。
## - 8bit 模式用琥珀色显示，标准模式用薄荷色；播放时已播放段提亮并走播放头。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")

var peaks: PackedFloat32Array = PackedFloat32Array()
var peaks_l: PackedFloat32Array = PackedFloat32Array()
var peaks_r: PackedFloat32Array = PackedFloat32Array()
var has_playhead: bool = false
var play_frac: float = 0.0
var wave_key: String = ""
var accent: Color = Color("#4FA8E0")
var hint_text: String = "波形将在后台生成…"
var total_steps: int = 16
var steps_per_bar: int = 16
## 可视时间窗（步）：span<=0 表示整段。
var view_start: float = 0.0
var view_span: float = 0.0
var left_pad: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


func set_wave(p_peaks: PackedFloat32Array, key: String = "") -> void:
	set_wave_lr(p_peaks, p_peaks, key)


func set_wave_lr(p_l: PackedFloat32Array, p_r: PackedFloat32Array, key: String = "", p_total_steps: int = 0) -> void:
	peaks_l = p_l
	peaks_r = p_r if p_r.size() == p_l.size() else p_l
	var n: int = peaks_l.size()
	peaks = PackedFloat32Array()
	peaks.resize(n)
	for i in range(n):
		peaks[i] = maxf(peaks_l[i], peaks_r[i] if i < peaks_r.size() else 0.0)
	if p_total_steps > 0:
		total_steps = maxi(p_total_steps, 1)
	wave_key = key
	queue_redraw()


func set_grid(p_total_steps: int, p_steps_per_bar: int = 16) -> void:
	total_steps = maxi(p_total_steps, 1)
	steps_per_bar = maxi(p_steps_per_bar, 1)
	queue_redraw()


## 可视时间窗：从 start_step 步开始，宽 span_steps 步；left_pad 像素为左侧标签/键盘列宽。
func set_window(start_step: float, span_steps: float, p_left_pad: float) -> void:
	var ns: float = maxf(start_step, 0.0)
	var nsp: float = maxf(span_steps, 0.0)
	var np: float = maxf(p_left_pad, 0.0)
	if is_equal_approx(ns, view_start) and is_equal_approx(nsp, view_span) and is_equal_approx(np, left_pad):
		return
	view_start = ns
	view_span = nsp
	left_pad = np
	queue_redraw()


func set_play_frac(f: float) -> void:
	play_frac = clampf(f, 0.0, 1.0)
	has_playhead = true
	queue_redraw()


func clear_playhead() -> void:
	has_playhead = false
	play_frac = 0.0
	queue_redraw()


func set_accent(c: Color) -> void:
	accent = c
	queue_redraw()


func on_ui_scale_changed() -> void:
	queue_redraw()


## 在峰值数组里按全局时间比例 frac（0..1）线性取值。
func _sample_at(arr: PackedFloat32Array, frac: float) -> float:
	var n: int = arr.size()
	if n <= 0:
		return 0.0
	if n == 1:
		return arr[0]
	var fi: float = clampf(frac, 0.0, 1.0) * float(n - 1)
	var i0: int = clampi(int(floor(fi)), 0, n - 1)
	var i1: int = mini(i0 + 1, n - 1)
	return lerpf(arr[i0], arr[i1], fi - float(i0))


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 20.0 or h < 8.0:
		return
	var sc: float = UIKit.ui_scale
	var font := UIKit.draw_font(self)
	draw_rect(Rect2(0, 0, w, h), Color("#0A0B0E"), true)
	var lw: float = clampf(left_pad, 0.0, w * 0.5)
	var x0: float = lw + 1.0
	var x1: float = w - 2.0
	var usable: float = maxf(x1 - x0, 4.0)
	var total: int = maxi(total_steps, 1)
	var spb: int = clampi(steps_per_bar, 1, total)
	var span: float = view_span if view_span > 0.0 else float(total)
	var start: float = view_start if view_span > 0.0 else 0.0
	var n: int = peaks_l.size()
	# 波形区（上 L / 下 R）
	var py0: float = 3.0
	var py1: float = h - 3.0
	var mid: float = (py0 + py1) * 0.5
	var half: float = maxf((py1 - py0) * 0.5 - 1.5, 3.0)
	if lw > 12.0 * sc:
		draw_string(font, Vector2(4.0 * sc, mid + 4.0 * sc), "波形", HORIZONTAL_ALIGNMENT_LEFT, int(lw - 8.0 * sc), UIKit.fs(10), Color(1, 1, 1, 0.4))
	# 与卷帘一致的时间刻度：每 16 步交替底与步组线（x 与下方网格同一映射）
	var first_bar: int = int(floor(start / float(spb)))
	var last_step: float = start + span
	for b in range(first_bar, int(ceil(last_step / float(spb))) + 1):
		var bs: float = float(b * spb)
		var be: float = float((b + 1) * spb)
		if be <= start or bs >= last_step:
			continue
		var bx0: float = x0 + (maxf(bs, start) - start) / span * usable
		var bx1: float = x0 + (minf(be, last_step) - start) / span * usable
		if b % 2 == 1:
			draw_rect(Rect2(bx0, py0, maxf(bx1 - bx0, 1.0), py1 - py0), Color(1, 1, 1, 0.028), true)
		if bs >= start:
			draw_line(Vector2(bx0, py0), Vector2(bx0, py1), Color(1, 1, 1, 0.2), 1.0)
			if (bx1 - bx0) >= 14.0 * sc:
				draw_string(font, Vector2(bx0 + 3.0 * sc, py0 + 10.0 * sc), "第 %d 步" % (int(bs) + 1), HORIZONTAL_ALIGNMENT_LEFT, int(maxf(bx1 - bx0 - 4.0, 12.0)), UIKit.fs(9), Color(1, 1, 1, 0.55))
		# 拍线（每 4 步）
		var beat_step: int = maxi(spb / 4, 1)
		var q: int = int(ceil(maxf(bs, start) / float(beat_step))) * beat_step
		while float(q) < minf(be, last_step):
			if float(q) > start + 0.001:
				var qx: float = x0 + (float(q) - start) / span * usable
				draw_line(Vector2(qx, py0), Vector2(qx, py1), Color(1, 1, 1, 0.055), 1.0)
			q += beat_step
	draw_line(Vector2(x0, mid), Vector2(x1, mid), Color(1, 1, 1, 0.14), 1.0)
	# 逐像素包络（按时间窗取峰值）
	if n > 0:
		var max_p: float = 0.0
		for i in range(n):
			max_p = maxf(max_p, maxf(peaks_l[i], peaks_r[i] if i < peaks_r.size() else 0.0))
		var gain: float = 0.94 / max_p if max_p > 0.001 else 1.0
		var px_n: int = maxi(int(round(usable)), 2)
		var cont_l := PackedVector2Array()
		var cont_r := PackedVector2Array()
		cont_l.resize(px_n)
		cont_r.resize(px_n)
		for px in range(px_n):
			var x: float = x0 + usable * float(px) / float(px_n - 1)
			var step_pos: float = start + span * float(px) / float(px_n - 1)
			var frac: float = clampf(step_pos / float(total), 0.0, 1.0)
			var lv: float = clampf(_sample_at(peaks_l, frac) * gain, 0.0, 1.0)
			var rv: float = clampf(_sample_at(peaks_r, frac) * gain, 0.0, 1.0)
			cont_l[px] = Vector2(x, mid - maxf(lv * half, 0.9))
			cont_r[px] = Vector2(x, mid + maxf(rv * half, 0.9))
		var col_dim := Color(accent.r, accent.g, accent.b, 0.42)
		draw_colored_polygon(_fill_poly(cont_l, x0, x1, mid, px_n, true), col_dim)
		draw_colored_polygon(_fill_poly(cont_r, x0, x1, mid, px_n, false), col_dim)
		draw_polyline(cont_l, Color(accent.r, accent.g, accent.b, 0.36), 1.0)
		draw_polyline(cont_r, Color(accent.r, accent.g, accent.b, 0.36), 1.0)
		# 已播放段提亮
		if has_playhead and play_frac > 0.0:
			var play_step: float = play_frac * float(total)
			if play_step > start:
				var play_px: int = clampi(int(round(clampf((minf(play_step, start + span) - start) / span, 0.0, 1.0) * float(px_n - 1))), 0, px_n - 1)
				if play_px > 0:
					var pl := PackedVector2Array()
					var pr := PackedVector2Array()
					for p2 in range(play_px + 1):
						pl.append(cont_l[p2])
						pr.append(cont_r[p2])
					var end_x: float = pl[pl.size() - 1].x
					draw_colored_polygon(_fill_poly(pl, x0, end_x, mid, pl.size(), true), Color(accent.r, accent.g, accent.b, 0.95))
					draw_colored_polygon(_fill_poly(pr, x0, end_x, mid, pr.size(), false), Color(accent.r, accent.g, accent.b, 0.95))
	else:
		if lw > 60.0 * sc:
			draw_string(font, Vector2(x0 + 8.0 * sc, mid + 4.0 * sc), hint_text, HORIZONTAL_ALIGNMENT_LEFT, int(usable - 16.0 * sc), UIKit.fs(10), Color(1, 1, 1, 0.35))
	# 播放头（对齐时间窗）
	if has_playhead and n > 0:
		var ps: float = play_frac * float(total)
		if ps >= start and ps <= start + span:
			var pxp: float = x0 + (ps - start) / span * usable
			draw_line(Vector2(pxp, 1.0), Vector2(pxp, h - 1.0), Color("#FFFFFF"), 1.6)
			draw_rect(Rect2(pxp - 3.0, 1.0, 6.0, 4.0), Color("#FFFFFF"), true)
	# 外框
	draw_line(Vector2(0, h - 0.5), Vector2(w, h - 0.5), Color(1, 1, 1, 0.12), 1.0)


func _fill_poly(contour: PackedVector2Array, fx0: float, fx1: float, mid: float, count: int, _upper: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(mini(count, contour.size())):
		out.append(contour[i])
	out.append(Vector2(fx1, mid))
	out.append(Vector2(fx0, mid))
	return out

# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 整段双声道波形条：上半 L、下半 R 两条独立包络（各自镜像），
## 带小节交替底色、小节分隔线、每拍细刻度与小节序号，播放时已播放部分提亮并走播放头。
## 8bit 模式用琥珀色显示，标准模式用薄荷色。数据由配乐视图在后台渲染线程里生成后写入。

const UIKit = preload("res://addons/tablet_forge/ui/ui_kit.gd")

## 合成单声道峰值（L/R 取大），保留给旧测试与简单用途；绘制用 peaks_l / peaks_r。
var peaks: PackedFloat32Array = PackedFloat32Array()
var peaks_l: PackedFloat32Array = PackedFloat32Array()
var peaks_r: PackedFloat32Array = PackedFloat32Array()
## 播放头：显式布尔状态，不再用 -1 哨兵表示「未播放」（未播放时 play_frac 为 0）。
var has_playhead: bool = false
var play_frac: float = 0.0
var wave_key: String = ""
var accent: Color = Color("#9BE8CF")
var hint_text: String = "波形将在后台生成…"
## 时间轴细分：总步数与每小节步数（默认 16 步 = 1 小节）。
var total_steps: int = 16
var steps_per_bar: int = 16


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


## 兼容旧调用：单声道峰值上下都画。
func set_wave(p_peaks: PackedFloat32Array, key: String = "") -> void:
	set_wave_lr(p_peaks, p_peaks, key)


## 写入左右声道峰值与时间轴；total 用于画小节/拍刻度。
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


## 取第 px 列（共 px_n 列）在 [0..n-1] 的线性插值峰值；空数组返回 0。
func _sample(arr: PackedFloat32Array, px: int, px_n: int) -> float:
	var n: int = arr.size()
	if n <= 0:
		return 0.0
	if n == 1 or px_n <= 1:
		return arr[0]
	var fi: float = float(px) / float(px_n - 1) * float(n - 1)
	var i0: int = clampi(int(floor(fi)), 0, n - 1)
	var i1: int = mini(i0 + 1, n - 1)
	return lerpf(arr[i0], arr[i1], fi - float(i0))


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 20.0 or h < 10.0:
		return
	var sc: float = UIKit.ui_scale
	var font := UIKit.draw_font(self)
	var n: int = peaks_l.size()
	# 背景 + 顶部信息条
	draw_rect(Rect2(0, 0, w, h), Color("#0A0B0E"), true)
	var head_h: float = 14.0 * sc
	draw_rect(Rect2(1, 1, w - 2, head_h), Color(1, 1, 1, 0.028), true)
	var is_chip: bool = accent.r > accent.b + 0.1
	var tag := "波形 · 8bit" if is_chip else "波形 · 立体声"
	draw_string(font, Vector2(8.0 * sc, head_h - 3.5 * sc), tag, HORIZONTAL_ALIGNMENT_LEFT, int(w * 0.5), UIKit.fs(10), Color(accent.r, accent.g, accent.b, 0.95))
	if n > 0:
		var legend := "上 L · 下 R · %d 小节 · 每小节 %d 步" % [maxi(1, int(ceil(float(total_steps) / float(maxi(steps_per_bar, 1))))), steps_per_bar]
		if has_playhead:
			legend = "播放 %d%% · 上 L / 下 R" % int(round(clampf(play_frac, 0.0, 1.0) * 100.0))
		draw_string(font, Vector2(w * 0.5, head_h - 3.5 * sc), legend, HORIZONTAL_ALIGNMENT_RIGHT, int(w * 0.5 - 8.0 * sc), UIKit.fs(10), Color(1, 1, 1, 0.45))
	draw_line(Vector2(1, head_h), Vector2(w - 1, head_h), Color(1, 1, 1, 0.1), 1.0)
	if n <= 0:
		draw_string(font, Vector2(10.0 * sc, head_h + (h - head_h) * 0.5 + 4.0 * sc), hint_text, HORIZONTAL_ALIGNMENT_LEFT, int(w - 20.0), UIKit.fs(11), Color(1, 1, 1, 0.45))
		return
	var pad_l: float = 4.0
	var usable: float = maxf(w - pad_l * 2.0, 10.0)
	var py0: float = head_h + 2.0
	var py1: float = h - 2.0
	var mid: float = (py0 + py1) * 0.5
	var half: float = maxf((py1 - py0) * 0.5 - 1.5, 4.0)
	var right_x: float = pad_l + usable
	# 归一化：按当前整段最大峰值放大到约 94%，不同模式/音量下都清晰
	var max_p: float = 0.0
	for i in range(n):
		max_p = maxf(max_p, maxf(peaks_l[i], peaks_r[i] if i < peaks_r.size() else 0.0))
	var gain: float = 0.94 / max_p if max_p > 0.001 else 1.0
	var steps_total: int = maxi(total_steps, 1)
	var spb: int = clampi(steps_per_bar, 1, steps_total)
	var bars: int = maxi(1, int(ceil(float(steps_total) / float(spb))))
	# ---- 时间轴细分：小节交替底色 + 每拍刻度 + 小节分隔线 ----
	for b in range(bars):
		var st0: int = b * spb
		var st1: int = mini(st0 + spb, steps_total)
		var bx0: float = pad_l + usable * float(st0) / float(steps_total)
		var bx1: float = pad_l + usable * float(st1) / float(steps_total)
		if b % 2 == 1:
			draw_rect(Rect2(bx0, py0, maxf(bx1 - bx0, 1.0), py1 - py0), Color(1, 1, 1, 0.024), true)
		var beats: int = maxi(spb / 4, 1)
		for q in range(1, beats):
			var qx: float = bx0 + (bx1 - bx0) * float(q) / float(beats)
			draw_line(Vector2(qx, py0), Vector2(qx, py1), Color(1, 1, 1, 0.055), 1.0)
		if b > 0:
			draw_line(Vector2(bx0, py0), Vector2(bx0, py1), Color(1, 1, 1, 0.2), 1.0)
	# 每步细分刻度：底边短刻度（16 步也能看出每一步的位置），整拍处加高
	var step_px: float = usable / float(steps_total)
	if step_px >= 6.0:
		for s_i in range(1, steps_total):
			var tx: float = pad_l + usable * float(s_i) / float(steps_total)
			var tick_h: float = (8.0 if s_i % 4 == 0 else 4.0) * sc
			draw_line(Vector2(tx, py1 - tick_h), Vector2(tx, py1), Color(1, 1, 1, 0.2 if s_i % 4 == 0 else 0.13), 1.0)
	# 中轴（L/R 分界）
	draw_line(Vector2(pad_l, mid), Vector2(right_x, mid), Color(1, 1, 1, 0.16), 1.0)
	# ---- 逐像素包络：左右声道各一条连续填充剪影 ----
	var px_n: int = maxi(int(round(usable)), 2)
	var cont_l := PackedVector2Array()
	var cont_r := PackedVector2Array()
	cont_l.resize(px_n)
	cont_r.resize(px_n)
	for px in range(px_n):
		var x: float = pad_l + usable * float(px) / float(px_n - 1) + 0.5
		var lv: float = clampf(_sample(peaks_l, px, px_n) * gain, 0.0, 1.0)
		var rv: float = clampf(_sample(peaks_r, px, px_n) * gain, 0.0, 1.0)
		cont_l[px] = Vector2(x, mid - maxf(lv * half, 0.9))
		cont_r[px] = Vector2(x, mid + maxf(rv * half, 0.9))
	var col_dim := Color(accent.r, accent.g, accent.b, 0.5)
	var col_lit := Color(accent.r, accent.g, accent.b, 0.96)
	var col_edge := Color(accent.r, accent.g, accent.b, 0.85)
	draw_colored_polygon(_fill_poly(cont_l, pad_l, right_x, mid, px_n, true), col_dim)
	draw_colored_polygon(_fill_poly(cont_r, pad_l, right_x, mid, px_n, false), col_dim)
	draw_polyline(cont_l, Color(accent.r, accent.g, accent.b, 0.4), 1.0)
	draw_polyline(cont_r, Color(accent.r, accent.g, accent.b, 0.4), 1.0)
	# 已播放部分：同一条包络用亮色重画到播放头位置
	if has_playhead and play_frac > 0.0:
		var play_px: int = clampi(int(round(clampf(play_frac, 0.0, 1.0) * float(px_n - 1))), 0, px_n - 1)
		if play_px > 0:
			var pl_pts := PackedVector2Array()
			var pr_pts := PackedVector2Array()
			for px2 in range(play_px + 1):
				pl_pts.append(cont_l[px2])
				pr_pts.append(cont_r[px2])
			var end_x: float = pl_pts[pl_pts.size() - 1].x
			draw_colored_polygon(_fill_poly(pl_pts, pad_l, end_x, mid, pl_pts.size(), true), col_lit)
			draw_colored_polygon(_fill_poly(pr_pts, pad_l, end_x, mid, pr_pts.size(), false), col_lit)
			draw_polyline(pl_pts, col_edge, 1.0)
			draw_polyline(pr_pts, col_edge, 1.0)
	# 小节序号（压在波形上方，带一点阴影保证可读）+ L / R 角标
	for b2 in range(bars):
		var sx0: float = pad_l + usable * float(b2 * spb) / float(steps_total)
		var sx1: float = pad_l + usable * float(mini((b2 + 1) * spb, steps_total)) / float(steps_total)
		if (sx1 - sx0) >= 16.0 * sc:
			var lab := str(b2 + 1)
			var lx: float = sx0 + 3.0 * sc
			draw_string(font, Vector2(lx + 1.0, py0 + 10.0 * sc + 1.0), lab, HORIZONTAL_ALIGNMENT_LEFT, int(maxf(sx1 - sx0 - 4.0, 12.0)), UIKit.fs(9), Color(0, 0, 0, 0.6))
			draw_string(font, Vector2(lx, py0 + 10.0 * sc), lab, HORIZONTAL_ALIGNMENT_LEFT, int(maxf(sx1 - sx0 - 4.0, 12.0)), UIKit.fs(9), Color(1, 1, 1, 0.62))
	# 每拍步号（压在波形上方，黑色描边 + 亮字保证可读）+ L / R 角标
	if step_px >= 22.0 * sc:
		for s2 in range(0, steps_total, 4):
			var nx2: float = pad_l + usable * float(s2) / float(steps_total) + 3.0 * sc
			# 步号与音序器内部索引一致，从 0 开始（0/4/8/12…）
			var sn := str(s2)
			for off in [Vector2(-1.0, 0.0), Vector2(1.0, 0.0), Vector2(0.0, -1.0), Vector2(1.0, 1.0)]:
				draw_string(font, Vector2(nx2 + off.x, py1 - 4.0 * sc + off.y), sn, HORIZONTAL_ALIGNMENT_LEFT, int(step_px * 3.2), UIKit.fs(9), Color(0, 0, 0, 0.75))
			draw_string(font, Vector2(nx2, py1 - 4.0 * sc), sn, HORIZONTAL_ALIGNMENT_LEFT, int(step_px * 3.2), UIKit.fs(9), Color(1, 1, 1, 0.8))
	draw_string(font, Vector2(right_x - 18.0 * sc, py0 + 10.0 * sc), "L", HORIZONTAL_ALIGNMENT_LEFT, 16, UIKit.fs(9), Color(1, 1, 1, 0.34))
	draw_string(font, Vector2(right_x - 18.0 * sc, mid + 10.0 * sc), "R", HORIZONTAL_ALIGNMENT_LEFT, 16, UIKit.fs(9), Color(1, 1, 1, 0.34))
	# 播放头
	if has_playhead:
		var pxp: float = pad_l + usable * clampf(play_frac, 0.0, 1.0)
		draw_line(Vector2(pxp, head_h + 1.0), Vector2(pxp, h - 1.0), Color("#FFFFFF"), 1.6)
		draw_rect(Rect2(pxp - 3.0, head_h + 1.0, 6.0, 4.0), Color("#FFFFFF"), true)
	draw_rect(Rect2(0, 0, w, h), Color(1, 1, 1, 0.1), false, 1.0)


## 把一条轮廓（上轮廓或下轮廓）闭合成填充多边形：轮廓 + 回到中轴基线。
func _fill_poly(contour: PackedVector2Array, x0: float, x1: float, mid: float, count: int, upper: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(mini(count, contour.size())):
		out.append(contour[i])
	out.append(Vector2(x1, mid))
	out.append(Vector2(x0, mid))
	return out

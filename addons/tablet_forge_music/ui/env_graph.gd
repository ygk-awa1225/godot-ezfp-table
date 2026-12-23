# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 轨道包络预览（FamiStudio 式乐器包络示意）：上半部分画起音 / 释音音量包络，
## 下半部分画颤音（Vibrato）深度与延迟；纯示意，不参与合成。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")

var atk_ms: float = 0.0
var rel_ms: float = 0.0
var vib_depth: float = 0.0
var vib_rate: float = 0.0
var vib_delay: float = 0.0
var accent: Color = Color("#4FA8E0")

const TOTAL_SEC := 0.8


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


func set_params(p_atk: float, p_rel: float, p_vib_depth: float, p_vib_rate: float, p_vib_delay: float, p_color: Color = Color.TRANSPARENT) -> void:
	atk_ms = p_atk
	rel_ms = p_rel
	vib_depth = p_vib_depth
	vib_rate = p_vib_rate
	vib_delay = p_vib_delay
	if p_color.a > 0.0:
		accent = p_color
	queue_redraw()


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 20.0 or h < 16.0:
		return
	var sc: float = UIKit.ui_scale
	var font := UIKit.draw_font(self)
	draw_rect(Rect2(0, 0, w, h), Color("#0C1016"), true)
	draw_rect(Rect2(0, 0, w, h), Color(1, 1, 1, 0.08), false, 1.0)
	var pad: float = 6.0 * sc
	var x0: float = pad
	var x1: float = w - pad
	var mid_y: float = h * 0.48
	var top_y: float = pad
	var bot_y: float = h - pad
	var usable_w: float = maxf(x1 - x0, 4.0)
	# 网格：4 拍参考线
	for i in range(5):
		var gx: float = x0 + usable_w * float(i) / 4.0
		draw_line(Vector2(gx, top_y), Vector2(gx, bot_y), Color(1, 1, 1, 0.07), 1.0)
	# 音量包络（上半区，顶部留一行给标题）
	var env_top: float = top_y + 12.0 * sc
	var env_bot: float = mid_y - 2.0 * sc
	var env_h: float = maxf(env_bot - env_top, 6.0)
	var atk_sec: float = (atk_ms / 1000.0) if atk_ms > 0.5 else 0.02
	var rel_sec: float = (rel_ms / 1000.0) if rel_ms > 0.5 else 0.06
	atk_sec = minf(atk_sec, TOTAL_SEC * 0.45)
	rel_sec = minf(rel_sec, TOTAL_SEC * 0.6)
	var rel_start: float = maxf(TOTAL_SEC - rel_sec, atk_sec)
	var pts := PackedVector2Array()
	var steps: int = 36
	for i in range(steps + 1):
		var tt: float = TOTAL_SEC * float(i) / float(steps)
		var lv: float = 1.0
		if tt < atk_sec:
			lv = tt / maxf(atk_sec, 0.001)
		if tt > rel_start:
			lv *= clampf((TOTAL_SEC - tt) / maxf(rel_sec, 0.001), 0.0, 1.0)
		lv = clampf(lv * 0.92, 0.0, 1.0)
		pts.append(Vector2(x0 + usable_w * tt / TOTAL_SEC, env_bot - env_h * lv))
	if pts.size() >= 2:
		var fill := PackedVector2Array()
		fill.append(Vector2(x0, env_bot))
		for p in pts:
			fill.append(p)
		fill.append(Vector2(x1, env_bot))
		draw_colored_polygon(fill, Color(accent.r, accent.g, accent.b, 0.18))
		for i in range(0, pts.size() - 2, 2):
			draw_line(pts[i], pts[i + 1], accent, 1.8 * sc, true)
	draw_line(Vector2(x0, env_bot), Vector2(x1, env_bot), Color(1, 1, 1, 0.16), 1.0)
	draw_string(font, Vector2(x0, top_y + 8.0 * sc), "音量包络", HORIZONTAL_ALIGNMENT_LEFT, int(usable_w), UIKit.fs(9), Color(1, 1, 1, 0.42))
	# 颤音（下半区）：延迟段压暗，之后按 rate 画正弦
	var vib_top: float = mid_y + 10.0 * sc
	var vib_mid: float = (vib_top + bot_y) * 0.5
	var vib_amp: float = minf((bot_y - vib_top) * 0.42, maxf((vib_depth / 200.0) * (bot_y - vib_top) * 0.48, 0.0))
	draw_line(Vector2(x0, vib_mid), Vector2(x1, vib_mid), Color(1, 1, 1, 0.10), 1.0)
	if vib_depth > 0.5:
		var delay_sec: float = minf(vib_delay / 1000.0, TOTAL_SEC * 0.7)
		var hz: float = vib_rate if vib_rate > 0.05 else 5.5
		var dx: float = x0 + usable_w * delay_sec / TOTAL_SEC
		if dx > x0 + 1.0:
			draw_rect(Rect2(x0, vib_top, dx - x0, maxf(bot_y - vib_top, 1.0)), Color(0, 0, 0, 0.35), true)
			draw_line(Vector2(dx, vib_top), Vector2(dx, bot_y), Color(1, 1, 1, 0.22), 1.0)
		var vpts := PackedVector2Array()
		var vsteps: int = 96
		for i in range(vsteps + 1):
			var f: float = float(i) / float(vsteps)
			var vt: float = TOTAL_SEC * f
			var amp: float = 0.0
			if vt > delay_sec:
				amp = vib_amp * minf((vt - delay_sec) / 0.12, 1.0)
			var vv: float = sin(TAU * hz * maxf(vt - delay_sec, 0.0) * -1.0) * amp
			vpts.append(Vector2(x0 + usable_w * f, vib_mid + vv))
		if vpts.size() >= 2:
			draw_polyline(vpts, Color(accent.r, accent.g, accent.b, 0.9), 1.5 * sc, true)
		draw_string(font, Vector2(x0, mid_y + 8.0 * sc), "颤音 %d 分 · %.1fHz" % [int(round(vib_depth)), hz], HORIZONTAL_ALIGNMENT_LEFT, int(usable_w), UIKit.fs(9), Color(1, 1, 1, 0.42))
	else:
		draw_string(font, Vector2(x0, mid_y + 8.0 * sc), "颤音 关闭", HORIZONTAL_ALIGNMENT_LEFT, int(usable_w), UIKit.fs(9), Color(1, 1, 1, 0.28))

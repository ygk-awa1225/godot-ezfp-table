# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 音色波形预览：画一个周期的音色波形（与配乐渲染同一套形状），
## 方波 / 脉冲波按当前占空比（波比）实时改变；鼓组画噪声包络。
## 用于「音色」栏目里选择音色 / 调占空比时的直观反馈。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const MusicStudio = preload("res://addons/tablet_forge_core/core/music_studio.gd")

var inst: String = "square"
var duty_pct: float = 0.0
var accent: Color = Color("#9BE8CF")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


func set_inst(p_inst: String, p_duty: float = 0.0, p_accent: Color = Color("#9BE8CF")) -> void:
	inst = p_inst
	duty_pct = p_duty
	accent = p_accent
	queue_redraw()


func on_ui_scale_changed() -> void:
	queue_redraw()


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 24.0 or h < 16.0:
		return
	var sc: float = UIKit.ui_scale
	var font := UIKit.draw_font(self)
	draw_rect(Rect2(0, 0, w, h), Color("#0A0B0E"), true)
	draw_rect(Rect2(0, 0, w, h), Color(1, 1, 1, 0.1), false, 1.0)
	var pad := 8.0
	var gx0: float = pad + 34.0 * sc
	var gx1: float = w - pad
	var cy: float = h * 0.5
	var amp: float = maxf(h * 0.5 - 16.0 * sc, 6.0)
	if gx1 - gx0 < 8.0:
		return
	# 中线
	draw_line(Vector2(gx0, cy), Vector2(gx1, cy), Color(1, 1, 1, 0.14), 1.0)
	# 左侧标签
	var label := _label_for(inst)
	draw_string(font, Vector2(8.0, cy - 4.0 * sc), label, HORIZONTAL_ALIGNMENT_LEFT, int(gx0 - 10.0), UIKit.fs(11), Color(1, 1, 1, 0.6))
	var sub := _sub_for(inst)
	if sub != "":
		draw_string(font, Vector2(8.0, cy + 9.0 * sc), sub, HORIZONTAL_ALIGNMENT_LEFT, int(gx0 - 10.0), UIKit.fs(9), Color(accent.r, accent.g, accent.b, 0.85))
	# 波形（两个周期，更直观）
	var pts_in: PackedFloat32Array = MusicStudio.instrument_wave_preview(inst, duty_pct, 72)
	if pts_in.size() < 8:
		return
	var cycles := 2
	var total_pts: int = pts_in.size() * cycles
	var pts := PackedVector2Array()
	pts.resize(total_pts + 1)
	for i in range(total_pts):
		var t: float = float(i) / float(total_pts - 1)
		var v: float = pts_in[int(float(i) / float(total_pts) * float(pts_in.size())) % pts_in.size()]
		pts[i] = Vector2(gx0 + (gx1 - gx0) * t, cy - v * amp * 0.82)
	pts[total_pts] = Vector2(gx1, cy)
	draw_polyline(pts, Color(accent.r, accent.g, accent.b, 0.95), 1.6)
	# 占空比标注
	if inst == "square" or inst == "pulse25" or inst == "pulse12":
		var d_pct: float = MusicStudio.duty_effective(inst, duty_pct) * 100.0
		draw_string(font, Vector2(gx1 - 96.0 * sc, h - 5.0 * sc), "占空比 %s" % _fmt_pct(d_pct), HORIZONTAL_ALIGNMENT_RIGHT, int(96.0 * sc), UIKit.fs(9), Color(1, 1, 1, 0.5))


func _fmt_pct(v: float) -> String:
	if absf(v - round(v)) < 0.05:
		return "%d%%" % int(round(v))
	return "%.1f%%" % v


func _label_for(inst_v: String) -> String:
	for it in [["pluck", "拨弦"], ["bass", "贝斯"], ["pad", "柔和"], ["sine", "正弦"], ["triangle", "三角"], ["square", "方波"], ["saw", "锯齿"], ["pulse25", "脉冲25"], ["pulse12", "脉冲12"], ["bell", "钟琴"], ["organ", "风琴"], ["lead", "主音"], ["chipbass", "芯片贝斯"], ["sub", "次低音"], ["fm", "电钢"], ["brass", "铜管"], ["strings", "弦乐"], ["flute", "长笛"], ["marimba", "马林巴"], ["koto", "古筝"], ["noise", "噪声"], ["drumkit", "鼓组"], ["sampler", "采样"]]:
		if str(it[0]) == inst_v:
			return str(it[1])
	return inst_v


func _sub_for(inst_v: String) -> String:
	if inst_v == "drumkit":
		return "噪声"
	if inst_v == "square" or inst_v == "pulse25" or inst_v == "pulse12" or inst_v == "lead":
		return "可调波比"
	return ""

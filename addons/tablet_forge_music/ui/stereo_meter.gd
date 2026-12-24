# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 立体声电平表（自绘）：显示播放时的左 / 右声道峰值，带衰减回落。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const BG := Color("#0A0B0F")
const BORDER := Color(1, 1, 1, 0.14)
const LOW := Color("#6FD6A8")
const MID := Color("#E8D27A")
const HIGH := Color("#FF8A8A")

var _l: float = 0.0
var _r: float = 0.0
var _tl: float = 0.0
var _tr: float = 0.0
var _idle: bool = true
var _sb: StyleBoxFlat = null


func _ready() -> void:
	custom_minimum_size = Vector2(104, 42)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sb = StyleBoxFlat.new()
	_sb.bg_color = Color("#0E1015")
	_sb.border_color = BORDER
	_sb.set_border_width_all(1)
	_sb.set_corner_radius_all(8)
	_sb.content_margin_left = 0
	_sb.content_margin_right = 0
	_sb.content_margin_top = 0
	_sb.content_margin_bottom = 0
	set_process(false)


func set_levels(l: float, r: float) -> void:
	_tl = clampf(l, 0.0, 1.2)
	_tr = clampf(r, 0.0, 1.2)
	if _tl > 0.001 or _tr > 0.001:
		_idle = false
		set_process(true)
	queue_redraw()


func reset() -> void:
	_l = 0.0
	_r = 0.0
	_tl = 0.0
	_tr = 0.0
	_idle = true
	set_process(false)
	queue_redraw()


func _process(delta: float) -> void:
	var fall: float = exp(-delta * 7.5)
	var hold: float = exp(-delta * 16.0)
	_l = maxf(_tl, _l * fall)
	_r = maxf(_tr, _r * fall)
	_tl *= hold
	_tr *= hold
	if _l < 0.002 and _r < 0.002 and _tl < 0.004 and _tr < 0.004:
		_l = 0.0
		_r = 0.0
		_tl = 0.0
		_tr = 0.0
		if _idle:
			set_process(false)
	queue_redraw()


func _bar_color(v: float) -> Color:
	if v > 0.92:
		return HIGH
	if v > 0.68:
		return MID
	return LOW


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if _sb == null:
		_sb = StyleBoxFlat.new()
		_sb.bg_color = Color("#0E1015")
		_sb.border_color = BORDER
		_sb.set_border_width_all(1)
		_sb.set_corner_radius_all(8)
	draw_style_box(_sb, Rect2(0, 0, w, h))
	var font := UIKit.draw_font(self)
	var bx: float = 22.0
	var bw: float = w - bx - 8.0
	var bar_h: float = 7.0
	for row in range(2):
		var val: float = _l if row == 0 else _r
		var y: float = 6.0 + float(row) * (bar_h + 6.0)
		draw_string(font, Vector2(7.0, y + bar_h + 1.0), "L" if row == 0 else "R", HORIZONTAL_ALIGNMENT_LEFT, 12, 10, Color(1, 1, 1, 0.62))
		draw_rect(Rect2(bx, y, bw, bar_h), BG, true)
		var frac: float = clampf(val, 0.0, 1.0)
		if frac > 0.001:
			var fw: float = maxf(bw * frac, 1.5)
			var col: Color = _bar_color(val)
			draw_rect(Rect2(bx, y, fw, bar_h), col, true)
			draw_rect(Rect2(bx, y, fw, 1.5), col.lightened(0.35), true)
		# 刻度：-12dB / -6dB / 0dB 附近的分隔
		for mark in [0.25, 0.5, 0.75]:
			draw_rect(Rect2(bx + bw * float(mark), y, 1.0, bar_h), Color(0, 0, 0, 0.35), true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()

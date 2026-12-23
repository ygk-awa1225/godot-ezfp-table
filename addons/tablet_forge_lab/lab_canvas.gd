# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 开发 · 参考图画布：等比显示参考图（草图/截图/笔记照片），并在图上画带编号的标注点。
## 支持点选已有标注点、在「加标注点」模式下点图添加标注；标注坐标以归一化 (0..1) 保存，随项目规格一起持久化。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")

signal marker_selected(idx: int)
signal canvas_clicked(nx: float, ny: float)

var texture: Texture2D = null
var annotations: Array = []
var selected: int = -1
var add_mode: bool = false
var accent: Color = Color("#4FA8E0")
var hint_text: String = "还没有参考图：点上方「选择图片 / 拍照」，或粘贴图片路径后回车。"


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func set_state(tex: Texture2D, anns: Array, sel: int, p_add_mode: bool) -> void:
	texture = tex
	annotations = anns
	selected = sel
	add_mode = p_add_mode
	queue_redraw()


func refresh() -> void:
	queue_redraw()


func on_ui_scale_changed() -> void:
	queue_redraw()


## 图片在画布里的显示矩形（等比 contain）。
func image_rect() -> Rect2:
	if texture == null:
		return Rect2()
	var tex_size: Vector2 = texture.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return Rect2()
	var pad := 8.0
	var avail := Vector2(maxf(size.x - pad * 2.0, 10.0), maxf(size.y - pad * 2.0, 10.0))
	var sc: float = minf(avail.x / tex_size.x, avail.y / tex_size.y)
	var draw_size: Vector2 = tex_size * sc
	return Rect2(Vector2((size.x - draw_size.x) * 0.5, (size.y - draw_size.y) * 0.5), draw_size)


func _norm_to_point(nx: float, ny: float) -> Vector2:
	var r: Rect2 = image_rect()
	return r.position + Vector2(clampf(nx, 0.0, 1.0), clampf(ny, 0.0, 1.0)) * r.size


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 20.0 or h < 20.0:
		return
	var sc: float = UIKit.ui_scale
	var font := UIKit.draw_font(self)
	draw_rect(Rect2(0, 0, w, h), Color("#0A0B0E"), true)
	draw_rect(Rect2(0.5, 0.5, w - 1.0, h - 1.0), Color(1, 1, 1, 0.1), false, 1.0)
	if texture == null:
		draw_string(font, Vector2(12.0 * sc, h * 0.5), hint_text, HORIZONTAL_ALIGNMENT_CENTER, int(w - 24.0 * sc), UIKit.fs(12), Color(1, 1, 1, 0.45))
		return
	var r: Rect2 = image_rect()
	draw_texture_rect(texture, r, false)
	draw_rect(r, Color(1, 1, 1, 0.22), false, 1.0)
	# 标注点：编号圆点 + 标签条（选中的加白边高亮）
	var pin_r: float = 12.0 * sc
	for i in range(annotations.size()):
		if typeof(annotations[i]) != TYPE_DICTIONARY:
			continue
		var a: Dictionary = annotations[i]
		var p: Vector2 = _norm_to_point(float(a.get("x", 0.5)), float(a.get("y", 0.5)))
		var is_sel: bool = i == selected
		var col: Color = Color("#FFFFFF") if is_sel else accent
		draw_circle(p, pin_r + (3.0 * sc if is_sel else 1.5 * sc), Color(0, 0, 0, 0.72))
		draw_circle(p, pin_r, col)
		if is_sel:
			draw_arc(p, pin_r + 3.0 * sc, 0.0, TAU, 24, Color("#FFFFFF"), 2.0)
		draw_string(font, Vector2(p.x - pin_r, p.y + 4.5 * sc), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, int(pin_r * 2.0), UIKit.fs(11), Color("#07100C"))
		var label := str(a.get("label", ""))
		if label != "":
			var lw: float = minf(float(font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, UIKit.fs(10)).x) + 12.0 * sc, w - p.x - pin_r - 8.0)
			if lw > 24.0 * sc:
				var ly: float = clampf(p.y - 9.0 * sc, 4.0, h - 22.0 * sc)
				var lx: float = clampf(p.x + pin_r + 5.0 * sc, 4.0, w - lw - 4.0)
				draw_rect(Rect2(lx, ly, lw, 18.0 * sc), Color(0, 0, 0, 0.72), true)
				draw_rect(Rect2(lx, ly, lw, 18.0 * sc), Color(col.r, col.g, col.b, 0.55), false, 1.0)
				draw_string(font, Vector2(lx + 5.0 * sc, ly + 13.0 * sc), label, HORIZONTAL_ALIGNMENT_LEFT, int(lw - 8.0 * sc), UIKit.fs(10), Color("#F2F6FC"))
	if add_mode:
		draw_rect(Rect2(2, 2, w - 4, h - 4), Color(accent.r, accent.g, accent.b, 0.55), false, 2.0)
		draw_string(font, Vector2(10.0 * sc, 18.0 * sc), "点图添加标注点（Esc / 再点按钮结束）", HORIZONTAL_ALIGNMENT_LEFT, int(w - 20.0), UIKit.fs(11), accent)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if texture == null:
				return
			var r: Rect2 = image_rect()
			if r.size.x <= 0.0 or r.size.y <= 0.0:
				return
			var pos: Vector2 = mb.position
			# 先判定是否点中了已有标注点（触屏放大判定半径）
			if not add_mode:
				var hit: int = -1
				var best: float = 22.0 * UIKit.ui_scale
				for i in range(annotations.size()):
					if typeof(annotations[i]) != TYPE_DICTIONARY:
						continue
					var a: Dictionary = annotations[i]
					var p: Vector2 = _norm_to_point(float(a.get("x", 0.5)), float(a.get("y", 0.5)))
					var d: float = pos.distance_to(p)
					if d <= best:
						best = d
						hit = i
				marker_selected.emit(hit)
				accept_event()
				return
			var nx: float = clampf((pos.x - r.position.x) / r.size.x, 0.0, 1.0)
			var ny: float = clampf((pos.y - r.position.y) / r.size.y, 0.0, 1.0)
			if r.has_point(pos):
				canvas_clicked.emit(nx, ny)
			accept_event()

# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 快速像素画板：AI 提问时弹出，带选项 + 可编辑像素画布 + 文字框。
## AI 可通过 initial_image 给出当前画面，用户直接在画面上改；提交后返回文字与合成截图。
## 完整创作在顶栏「画板」主屏幕，不在这里。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const PixelCanvas = preload("res://addons/tablet_forge_art/ui/pixel_canvas.gd")

signal closed

var app
var panel: PanelContainer
var kicker_lbl: Label
var question_lbl: Label
var hint_lbl: Label
var options_flow: HFlowContainer
var option_buttons: Array = []
var selected_option: int = -1
var canvas
var canvas_tools: HBoxContainer
var color_row: HFlowContainer
var eraser_btn: Button
var text_edit: TextEdit
var error_lbl: Label
var submit_btn: Button
var cancel_btn: Button
var _result: Dictionary = {}
var _eraser_on: bool = false
var _draw_color: Color = Color("#4FA8E0")
var _allow_draw: bool = true
var _allow_text: bool = true
var _has_initial: bool = false
var _restoring: bool = false


func build(p_app) -> void:
	app = p_app
	visible = false
	z_index = 80
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	panel = UIKit.panel(UIKit.PANEL, 16, UIKit.BORDER, 1, Vector4(16, 14, 16, 14))
	panel.custom_minimum_size = Vector2(620, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)
	var v := UIKit.vbox(9)
	panel.add_child(v)

	var head := UIKit.hbox(8)
	kicker_lbl = UIKit.label("AI 快速画板", 12, UIKit.ACCENT)
	kicker_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(kicker_lbl)
	cancel_btn = UIKit.button("取消", "ghost", true)
	head.add_child(cancel_btn)
	v.add_child(head)

	question_lbl = UIKit.label("", 17, UIKit.TEXT, true)
	v.add_child(question_lbl)
	hint_lbl = UIKit.label("", 12, UIKit.MUTED, true)
	v.add_child(hint_lbl)
	options_flow = UIKit.flow(8, 6)
	v.add_child(options_flow)

	canvas = PixelCanvas.new(32, 32)
	canvas.bg_color = Color("#08090B")
	canvas.custom_minimum_size = Vector2(0, 220)
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(canvas)

	var tools_box := UIKit.vbox(6)
	canvas_tools = UIKit.hbox(6)
	color_row = UIKit.flow(4, 4)
	color_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas_tools.add_child(color_row)
	eraser_btn = UIKit.button("橡皮", "secondary", true)
	eraser_btn.pressed.connect(_toggle_eraser)
	canvas_tools.add_child(eraser_btn)
	var undo_btn := UIKit.button("撤销", "secondary", true)
	undo_btn.pressed.connect(func(): canvas.undo())
	canvas_tools.add_child(undo_btn)
	var clear_btn := UIKit.button("清空", "ghost", true)
	clear_btn.pressed.connect(func(): canvas.clear_content())
	canvas_tools.add_child(clear_btn)
	tools_box.add_child(canvas_tools)
	var size_row := UIKit.hbox(6)
	size_row.add_child(UIKit.label("笔刷", 11, UIKit.FAINT))
	for n in [1, 2, 3]:
		var b := UIKit.button("%d" % n, "secondary", true)
		b.toggle_mode = true
		b.button_pressed = n == 1
		b.custom_minimum_size = Vector2(34, 42)
		b.pressed.connect(_set_brush.bind(n))
		size_row.add_child(b)
	tools_box.add_child(size_row)
	v.add_child(tools_box)

	text_edit = UIKit.text_edit("写下选择、想法或补充…")
	text_edit.custom_minimum_size = Vector2(0, 64)
	v.add_child(text_edit)
	error_lbl = UIKit.label("", 12, UIKit.DANGER)
	error_lbl.visible = false
	v.add_child(error_lbl)

	var actions := UIKit.hbox(8)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(sp)
	submit_btn = UIKit.button("提交给 AI", "primary")
	submit_btn.pressed.connect(_on_submit)
	actions.add_child(submit_btn)
	v.add_child(actions)

	cancel_btn.pressed.connect(_on_cancel)
	_rebuild_colors()
	canvas.set_color(_draw_color)


func _rebuild_colors() -> void:
	UIKit.clear_children(color_row)
	var count: int = mini(8, PixelCanvas.PALETTE.size())
	for i in range(count):
		var c: Color = PixelCanvas.PALETTE[i]
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(24, 42)
		var border: Color = UIKit.TEXT if c.to_rgba32() == _draw_color.to_rgba32() else Color(1, 1, 1, 0.14)
		b.add_theme_stylebox_override("normal", UIKit.style(c, 12, border, 2 if c.to_rgba32() == _draw_color.to_rgba32() else 1, Vector4(0, 0, 0, 0)))
		b.add_theme_stylebox_override("hover", UIKit.style(c.lightened(0.12), 12, UIKit.TEXT, 2, Vector4(0, 0, 0, 0)))
		b.add_theme_stylebox_override("pressed", UIKit.style(c.darkened(0.1), 12, UIKit.TEXT, 2, Vector4(0, 0, 0, 0)))
		b.pressed.connect(_pick_color.bind(c))
		color_row.add_child(b)


func _pick_color(c: Color) -> void:
	_draw_color = c
	_eraser_on = false
	eraser_btn.text = "橡皮"
	eraser_btn.add_theme_color_override("font_color", UIKit.TEXT2)
	canvas.set_tool("pen")
	canvas.set_color(c)
	_rebuild_colors()


func _toggle_eraser() -> void:
	_eraser_on = not _eraser_on
	canvas.set_tool("eraser" if _eraser_on else "pen")
	canvas.set_color(_draw_color)
	eraser_btn.text = "橡皮：开" if _eraser_on else "橡皮"
	eraser_btn.add_theme_color_override("font_color", UIKit.ACCENT if _eraser_on else UIKit.TEXT2)


func _set_brush(n: int) -> void:
	canvas.set_brush_size(n)


func ask(args: Dictionary) -> Dictionary:
	questions_setup(args)
	visible = true
	_result = {}
	await closed
	return _result


func _allowed_image(raw: String) -> String:
	var p := raw.strip_edges()
	if p == "":
		return ""
	var abs_path := ""
	if p.begins_with("res://") or p.begins_with("user://"):
		abs_path = ProjectSettings.globalize_path(p)
	elif p.is_absolute_path():
		abs_path = Util.canonical_path(p)
	else:
		abs_path = Util.canonical_path(p, app.project_root)
	if abs_path == "" or not FileAccess.file_exists(abs_path):
		return ""
	# 只允许项目内或插件自己的数据目录（AI 生成的草稿图），避免被当作读取任意本机文件的通道
	var canon: String = Util.norm_for_compare(Util.canonical_path(abs_path))
	var in_project: bool = Util.is_inside(canon, app.project_root)
	var in_data: bool = Util.is_inside(canon, app.data_dir)
	if not in_project and not in_data:
		return ""
	return canon


func questions_setup(args: Dictionary) -> void:
	error_lbl.visible = false
	selected_option = -1
	_eraser_on = false
	_has_initial = false
	_draw_color = PixelCanvas.PALETTE[1]
	canvas.set_tool("pen")
	canvas.set_brush_size(1)
	canvas.set_color(_draw_color)
	eraser_btn.text = "橡皮"
	eraser_btn.add_theme_color_override("font_color", UIKit.TEXT2)
	_rebuild_colors()
	question_lbl.text = str(args.get("question", "有什么想法？"))
	var hint := str(args.get("hint", ""))
	_allow_draw = bool(args.get("allow_draw", true))
	_allow_text = bool(args.get("allow_text", true))

	_restoring = true
	canvas.reset_blank(32, 32)
	_restoring = false
	var init_raw := str(args.get("initial_image", "")).strip_edges()
	if init_raw != "" and _allow_draw:
		var abs_path := _allowed_image(init_raw)
		if abs_path != "":
			var img := Image.new()
			if img.load(abs_path) == OK:
				_has_initial = true
				canvas.load_from_image(img, 64)
				_rebuild_colors()
				if hint == "":
					hint = "这是 AI 给出的当前画面，直接在画布上改，或选选项 / 写文字。"

	if hint != "":
		hint_lbl.text = hint
		hint_lbl.visible = true
	elif _allow_draw:
		hint_lbl.text = "可直接在画布上画像素草图，或选选项 / 写文字。"
		hint_lbl.visible = true
	else:
		hint_lbl.visible = false

	UIKit.clear_children(options_flow)
	option_buttons.clear()
	var opts = args.get("options", [])
	if typeof(opts) == TYPE_ARRAY:
		for i in range(mini(opts.size(), 5)):
			var text := str(opts[i]).strip_edges()
			if text == "":
				continue
			var b := UIKit.button(text, "secondary", true)
			b.toggle_mode = true
			b.custom_minimum_size = Vector2(0, 40)
			b.pressed.connect(_on_option_pressed.bind(option_buttons.size()))
			options_flow.add_child(b)
			option_buttons.append(b)
	options_flow.visible = not option_buttons.is_empty()

	canvas.visible = _allow_draw
	canvas_tools.visible = _allow_draw
	canvas_tools.get_parent().visible = _allow_draw
	text_edit.visible = _allow_text
	if not _allow_draw and not _allow_text and option_buttons.is_empty():
		text_edit.visible = true
		_allow_text = true
	text_edit.text = ""
	call_deferred("_resize_after_show")


func _resize_after_show() -> void:
	if not visible:
		return
	var w_avail: float = size.x if size.x > 10.0 else 700.0
	panel.custom_minimum_size = Vector2(clampf(w_avail - 36.0, 300.0, 700.0), 0)
	canvas.custom_minimum_size = Vector2(0, 250 if size.y > 700.0 else 180)


func _on_option_pressed(idx: int) -> void:
	for i in range(option_buttons.size()):
		var b: Button = option_buttons[i]
		b.set_pressed_no_signal(i == idx)
		_style_option(b, i == idx)
	selected_option = idx


func _style_option(b: Button, selected: bool) -> void:
	var m := Vector4(12, 6, 12, 6)
	var clear_style := UIKit.style(Color(0, 0, 0, 0), 9, Color(0, 0, 0, 0), 0, m)
	if selected:
		b.add_theme_stylebox_override("normal", UIKit.style(UIKit.ACCENT_BG, 9, UIKit.ACCENT, 1, m))
		b.add_theme_stylebox_override("hover", UIKit.style(Color("#163229"), 9, UIKit.ACCENT, 1, m))
		b.add_theme_stylebox_override("pressed", UIKit.style(Color("#163229"), 9, UIKit.ACCENT, 1, m))
		b.add_theme_stylebox_override("focus", clear_style)
		for cn in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(cn, UIKit.ACCENT)
	else:
		b.add_theme_stylebox_override("normal", UIKit.style(UIKit.CARD2, 9, UIKit.BORDER, 1, m))
		b.add_theme_stylebox_override("hover", UIKit.style(UIKit.CARD3, 9, UIKit.BORDER, 1, m))
		b.add_theme_stylebox_override("pressed", UIKit.style(UIKit.CARD, 9, UIKit.BORDER, 1, m))
		b.add_theme_stylebox_override("focus", clear_style)
		for cn in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(cn, UIKit.TEXT)


func _on_submit() -> void:
	var parts: Array = []
	if selected_option >= 0 and selected_option < option_buttons.size():
		parts.append("选项：" + str(option_buttons[selected_option].text))
	var t := text_edit.text.strip_edges() if _allow_text else ""
	var image_path := ""
	if _allow_draw and canvas.has_content():
		var mx: int = maxi(canvas.pixel_width, canvas.pixel_height)
		var sc: int = clampi(int(512 / maxi(mx, 1)), 1, 12)
		var img: Image = canvas.to_snapshot_image(sc)
		image_path = app.boards_dir.path_join("ask_%d.png" % Time.get_ticks_msec())
		var err := img.save_png(image_path)
		if err != OK:
			image_path = ""
	if t != "":
		parts.append(t)
	if parts.is_empty() and image_path == "":
		error_lbl.text = "请先选择一项、写点文字，或在画布上画内容再提交。"
		error_lbl.visible = true
		return
	error_lbl.visible = false
	_result = {"ok": true, "cancelled": false, "text": "\n".join(parts), "image_path": image_path, "canvas_size": [canvas.pixel_width, canvas.pixel_height]}
	visible = false
	closed.emit()


func _on_cancel() -> void:
	_result = {"ok": false, "cancelled": true, "text": "", "image_path": ""}
	visible = false
	closed.emit()

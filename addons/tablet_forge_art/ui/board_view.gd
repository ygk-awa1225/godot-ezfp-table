# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 完整像素画板（Godot 顶栏「画板」主屏幕）：像素画工作室 + 整图图像编辑器。
## 像素画：真像素画布、多图层（可见性/不透明度/合并/排序）、多帧动画（缩略图帧条、洋葱皮、播放）、
## 多工具（铅笔/橡皮/油漆桶/直线/矩形/椭圆/渐变/取色/矩形选区/移动/抓手）、复制粘贴与变换、
## 双轴镜像、撤销/重做、整数倍最近邻导出与精灵表。全部为本项目独立实现。
## 整图编辑：打开任意图片作底图，用画笔/橡皮/形状继续改，保存合成结果。
## AI 只通过工具在对话区给出可编辑预览；人类在这里完整创作，两者共用同一份项目文件。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const PixelCanvas = preload("res://addons/tablet_forge_art/ui/pixel_canvas.gd")
const Whiteboard = preload("res://addons/tablet_forge_art/ui/whiteboard.gd")

signal notify(text: String)
signal fullscreen_requested(on: bool)

const SIZE_PRESETS := [16, 32, 64, 128, 256]
const EXPORT_SCALES := [1, 4, 8]
const RASTER_TOOLS := [["pen", "铅笔", "B"], ["eraser", "橡皮", "E"], ["fill", "填充", "G"], ["line", "直线", "L"], ["rect", "矩形", "R"], ["ellipse", "椭圆", "O"], ["gradient", "渐变", "T"], ["picker", "取色", "I"], ["select", "选区", "S"], ["move", "移动", "V"], ["hand", "抓手", "H"]]
const LEGACY_TOOLS := ["pen", "eraser", "fill", "line", "rect", "ellipse", "picker", "hand"]

var app
var submode: String = "pixel"
var mode_btns: Dictionary = {}
var pixel_root: VBoxContainer
var image_root: VBoxContainer

# ---- 像素画 ----
var px_path_edit: LineEdit
var px_size_opt: OptionButton
var px_export_opt: OptionButton
var px_brush_opt: OptionButton
var px_fill_check: CheckBox
var px_grid_check: CheckBox
var px_canvas
var px_status: Label
var px_hover: Label
var px_palette_row: HBoxContainer
var px_picker: ColorPickerButton
var px_second_picker: ColorPickerButton
var px_color: Color = Color("#F4F4F5")
var px_color2: Color = Color("#1B1E27")
var px_tool_btns: Dictionary = {}
var px_layer_list: VBoxContainer
var px_layer_count_lbl: Label
var px_layer_scroll: ScrollContainer
var px_layer_opacity: HSlider
var px_layer_opacity_lbl: Label
var px_frame_scroll: ScrollContainer
var px_frame_count_lbl: Label
var _pending_size: int = 0
var _restoring: bool = false
var px_frames_flow: VBoxContainer
var px_play_btn: Button
var px_onion_check: CheckBox
var px_sym_check: CheckBox
var px_sym_y_check: CheckBox
var px_zoom_label: Label
var px_timer: Timer
var _play_backup_frame: int = -1
var px_confirm: ConfirmationDialog
var _updating_layer_ui: bool = false
var _frames_ui_dirty: bool = false
var _frame_buttons: Array = []
var _active_tool: String = "pen"
var send_btn: Button
var send_popup: PopupPanel
var send_panel: PanelContainer
var send_note: TextEdit
var fs_btn: Button
var is_fullscreen: bool = false

# ---- 整图编辑 ----
var path_edit: LineEdit
var image_board
var tool_opt: OptionButton
var paint_color: Color = Color("#F4F4F5")
var paint_color_row: HBoxContainer
var size_slider: HSlider
var size_label: Label
var fill_check: CheckBox
var image_status: Label
var file_dialog: FileDialog
var _img_fill_picker: ColorPickerButton = null


func build(p_app) -> void:
	app = p_app
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	_build_top()
	pixel_root = UIKit.vbox(6)
	pixel_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	image_root = UIKit.vbox(8)
	image_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	image_root.visible = false
	add_child(pixel_root)
	add_child(image_root)
	_build_pixel_editor()
	_build_image_editor()
	_build_bottom_bar()
	_restore_state()
	set_submode("pixel")
	UIKit.auto_scale(self)
	UIKit.apply_tree(self)
	UIKit.refresh_font(self)
	if app != null and not app.ui_scale_changed.is_connected(_on_app_ui_scale_changed):
		app.ui_scale_changed.connect(_on_app_ui_scale_changed)
	if app != null and not app.ui_font_changed.is_connected(_on_app_ui_font_changed):
		app.ui_font_changed.connect(_on_app_ui_font_changed)


func _on_app_ui_scale_changed() -> void:
	UIKit.apply_tree(self)


func _on_app_ui_font_changed() -> void:
	UIKit.refresh_font(self)


func _shortcut_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_ESCAPE and is_fullscreen:
			fullscreen_requested.emit(false)
			get_viewport().set_input_as_handled()


func _build_top() -> void:
	var row := UIKit.hbox(8)
	var title := UIKit.label("画板", 16, UIKit.TEXT)
	row.add_child(title)
	var sub := UIKit.label("像素画 / 整图编辑", 12, UIKit.MUTED)
	sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(sub)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	for item in [["pixel", "像素画"], ["image", "图像编辑"]]:
		var b := UIKit.button(item[1], "tab")
		b.custom_minimum_size = Vector2(88, 34)
		b.pressed.connect(set_submode.bind(item[0]))
		row.add_child(b)
		mode_btns[item[0]] = b
	fs_btn = UIKit.button("全屏", "secondary", true)
	fs_btn.custom_minimum_size = Vector2(56, 34)
	fs_btn.tooltip_text = "全屏画板（盖住编辑器两侧面板）；再点或按 Esc 退出"
	fs_btn.pressed.connect(func(): fullscreen_requested.emit(not is_fullscreen))
	row.add_child(fs_btn)
	add_child(row)
	add_child(UIKit.hline())


func set_fullscreen_state(on: bool) -> void:
	is_fullscreen = on
	if fs_btn != null and is_instance_valid(fs_btn):
		fs_btn.text = "退出全屏" if on else "全屏"


func set_submode(mode: String) -> void:
	submode = "image" if mode == "image" else "pixel"
	if pixel_root != null:
		pixel_root.visible = submode == "pixel"
	if image_root != null:
		image_root.visible = submode == "image"
	for k in mode_btns.keys():
		if k == submode:
			UIKit.set_tab_active(mode_btns[k])
		else:
			UIKit.set_tab_inactive(mode_btns[k])


func _color_dot(col: Color, selected: bool, cb: Callable, size_px: int = 26) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(size_px, size_px)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var border: Color = UIKit.TEXT if selected else Color(1, 1, 1, 0.14)
	b.add_theme_stylebox_override("normal", UIKit.style(col, int(size_px / 2.0), border, 2 if selected else 1, Vector4(0, 0, 0, 0)))
	b.add_theme_stylebox_override("hover", UIKit.style(col.lightened(0.12), int(size_px / 2.0), UIKit.TEXT, 2, Vector4(0, 0, 0, 0)))
	b.add_theme_stylebox_override("pressed", UIKit.style(col.darkened(0.1), int(size_px / 2.0), UIKit.TEXT, 2, Vector4(0, 0, 0, 0)))
	b.pressed.connect(cb)
	return b


# ===========================================================================
# 像素画工作室
# ===========================================================================

func _build_pixel_editor() -> void:
	# 文件与导出行
	var file_row := UIKit.hbox(6)
	px_path_edit = UIKit.line_edit("res://art/pixel.png")
	px_path_edit.text = "res://art/pixel.png"
	px_path_edit.custom_minimum_size = Vector2(200, 36)
	px_path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	file_row.add_child(px_path_edit)
	var open_btn := UIKit.button("打开", "secondary", true)
	open_btn.pressed.connect(_pixel_open)
	file_row.add_child(open_btn)
	var save_btn := UIKit.button("保存 PNG", "primary", true)
	save_btn.pressed.connect(_pixel_save)
	file_row.add_child(save_btn)
	var sheet_btn := UIKit.button("导出精灵表", "secondary", true)
	sheet_btn.tooltip_text = "所有帧横向拼成一张 PNG（按导出倍率最近邻放大）"
	sheet_btn.pressed.connect(_pixel_export_sheet)
	file_row.add_child(sheet_btn)
	px_size_opt = UIKit.option_button()
	px_size_opt.custom_minimum_size = Vector2(104, 36)
	px_size_opt.tooltip_text = "画布尺寸"
	for n in SIZE_PRESETS:
		px_size_opt.add_item("%d × %d" % [n, n])
		px_size_opt.set_item_metadata(px_size_opt.item_count - 1, n)
	px_size_opt.item_selected.connect(_on_px_size_selected)
	file_row.add_child(px_size_opt)
	px_export_opt = UIKit.option_button()
	px_export_opt.custom_minimum_size = Vector2(76, 36)
	px_export_opt.tooltip_text = "导出时的整数倍最近邻放大"
	for s in EXPORT_SCALES:
		px_export_opt.add_item("×%d" % s)
		px_export_opt.set_item_metadata(px_export_opt.item_count - 1, s)
	px_export_opt.select(0)
	px_export_opt.item_selected.connect(func(_i): _save_pixel_state())
	file_row.add_child(px_export_opt)

	# 选区 / 变换 / 历史行
	var edit_row := UIKit.hbox(5)
	edit_row.add_child(_small_action("全选", func(): px_canvas.select_all(), "选中整张画布 (Ctrl+A)"))
	edit_row.add_child(_small_action("取消选区", func(): px_canvas.clear_selection(), "取消当前选区 (Esc)"))
	edit_row.add_child(_small_action("复制", func(): _px_clip("copy"), "复制选区或整层 (Ctrl+C)"))
	edit_row.add_child(_small_action("剪切", func(): _px_clip("cut"), "剪切选区或整层 (Ctrl+X)"))
	edit_row.add_child(_small_action("粘贴", func(): _px_clip("paste"), "粘贴到选区或画布中央 (Ctrl+V)"))
	edit_row.add_child(_small_action("删除", func(): _px_delete_sel(), "清除选区像素 (Delete)"))
	edit_row.add_child(_small_action("水平翻转", func(): px_canvas.flip_h(), "翻转选区或当前图层"))
	edit_row.add_child(_small_action("垂直翻转", func(): px_canvas.flip_v(), "翻转选区或当前图层"))
	edit_row.add_child(_small_action("旋转 90°", func(): px_canvas.rotate90_cw(), "顺时针旋转选区；无选区时旋转整张画布"))
	var sp_edit := Control.new()
	sp_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit_row.add_child(sp_edit)
	edit_row.add_child(_small_action("撤销", func(): px_canvas.undo(), "撤销 (Ctrl+Z)"))
	edit_row.add_child(_small_action("重做", func(): px_canvas.redo(), "重做 (Ctrl+Shift+Z / Ctrl+Y)"))

	# 主区域：左工具列 / 中画布 / 右图层与帧
	var main_row := UIKit.hbox(8)
	main_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pixel_root.add_child(main_row)

	# ---- 左工具列（放进纵向滚动，放大界面或在手机上也不会把底部操作行挤出屏幕）----
	var left_scroll := ScrollContainer.new()
	left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	main_row.add_child(left_scroll)
	var left_col := UIKit.vbox(6)
	left_col.custom_minimum_size = Vector2(138, 0)
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_scroll.add_child(left_col)
	var tool_grid := GridContainer.new()
	tool_grid.columns = 2
	tool_grid.add_theme_constant_override("h_separation", 4)
	tool_grid.add_theme_constant_override("v_separation", 4)
	for item in RASTER_TOOLS:
		var tname: String = item[0]
		var b := Button.new()
		b.text = item[1]
		b.tooltip_text = "%s（%s）" % [item[1], item[2]]
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.custom_minimum_size = Vector2(65, 38)
		b.add_theme_font_size_override("font_size", 12)
		b.pressed.connect(_select_tool.bind(tname))
		UIKit.set_tab_inactive(b)
		tool_grid.add_child(b)
		px_tool_btns[tname] = b
	left_col.add_child(tool_grid)

	px_brush_opt = UIKit.option_button()
	px_brush_opt.custom_minimum_size = Vector2(132, 36)
	px_brush_opt.add_theme_font_size_override("font_size", 12)
	px_brush_opt.tooltip_text = "笔刷粗细（像素）"
	for n in [1, 2, 3, 4, 6, 8, 12, 16]:
		px_brush_opt.add_item("%d px" % n)
		px_brush_opt.set_item_metadata(px_brush_opt.item_count - 1, n)
	px_brush_opt.select(0)
	px_brush_opt.item_selected.connect(_on_px_brush_selected)
	left_col.add_child(px_brush_opt)

	px_fill_check = UIKit.check_box("填充形状", false)
	px_fill_check.custom_minimum_size = Vector2(0, 30)
	px_fill_check.add_theme_font_size_override("font_size", 12)
	px_fill_check.toggled.connect(func(p): px_canvas.fill_shapes = p)
	left_col.add_child(px_fill_check)
	px_grid_check = UIKit.check_box("像素网格", true)
	px_grid_check.custom_minimum_size = Vector2(0, 30)
	px_grid_check.add_theme_font_size_override("font_size", 12)
	px_grid_check.toggled.connect(func(p): px_canvas.set_grid_visible(p))
	left_col.add_child(px_grid_check)
	px_sym_check = UIKit.check_box("左右对称", false)
	px_sym_check.custom_minimum_size = Vector2(0, 30)
	px_sym_check.add_theme_font_size_override("font_size", 12)
	px_sym_check.tooltip_text = "左右镜像落笔"
	px_sym_check.toggled.connect(func(p): px_canvas.set_symmetry_x(p))
	left_col.add_child(px_sym_check)
	px_sym_y_check = UIKit.check_box("上下对称", false)
	px_sym_y_check.custom_minimum_size = Vector2(0, 30)
	px_sym_y_check.add_theme_font_size_override("font_size", 12)
	px_sym_y_check.tooltip_text = "上下镜像落笔"
	px_sym_y_check.toggled.connect(func(p): px_canvas.set_symmetry_y(p))
	left_col.add_child(px_sym_y_check)
	px_onion_check = UIKit.check_box("洋葱皮", false)
	px_onion_check.custom_minimum_size = Vector2(0, 30)
	px_onion_check.add_theme_font_size_override("font_size", 12)
	px_onion_check.tooltip_text = "叠加显示上一帧"
	px_onion_check.toggled.connect(func(p): px_canvas.set_onion_skin(p))
	left_col.add_child(px_onion_check)

	var hint := UIKit.label("右键用副色落笔 · Esc 取消选区", 10, UIKit.FAINT, true)
	left_col.add_child(hint)

	# ---- 中间画布 ----
	px_canvas = PixelCanvas.new(64, 64)
	px_canvas.bg_color = Color("#0B0C10")
	px_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	px_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_canvas.custom_minimum_size = Vector2(180, 160)
	px_canvas.set_color(px_color)
	px_canvas.set_secondary_color(px_color2)
	main_row.add_child(px_canvas)
	px_canvas.changed.connect(_on_px_changed)
	px_canvas.stroke_ended.connect(_on_px_stroke_ended)
	px_canvas.color_picked.connect(_on_px_color_picked)
	px_canvas.cursor_info.connect(func(t): px_hover.text = t)
	px_canvas.frames_changed.connect(_on_frames_changed)
	px_canvas.layers_changed.connect(_on_layers_changed)
	px_canvas.view_changed.connect(_update_zoom_label)
	px_canvas.selection_changed.connect(_on_selection_changed)

	# ---- 右侧：图层 + 帧（同样纵向滚动）----
	var right_scroll := ScrollContainer.new()
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	main_row.add_child(right_scroll)
	var right_col := UIKit.vbox(6)
	right_col.custom_minimum_size = Vector2(208, 0)
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.add_child(right_col)

	var layer_head := UIKit.hbox(4)
	px_layer_count_lbl = UIKit.label("图层", 12, UIKit.TEXT, true)
	px_layer_count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layer_head.add_child(px_layer_count_lbl)
	layer_head.add_child(_mini_btn("＋", func(): px_canvas.add_layer(), "新建图层"))
	layer_head.add_child(_mini_btn("副本", func(): px_canvas.duplicate_layer(), "复制当前图层"))
	right_col.add_child(layer_head)

	px_layer_scroll = ScrollContainer.new()
	px_layer_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_layer_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	px_layer_scroll.custom_minimum_size = Vector2(0, 40)
	px_layer_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	px_layer_list = UIKit.vbox(4)
	px_layer_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_layer_scroll.add_child(px_layer_list)
	right_col.add_child(px_layer_scroll)

	var op_row := UIKit.hbox(5)
	op_row.add_child(UIKit.label("不透明", 11, UIKit.MUTED))
	px_layer_opacity = HSlider.new()
	px_layer_opacity.min_value = 0
	px_layer_opacity.max_value = 100
	px_layer_opacity.step = 1
	px_layer_opacity.value = 100
	px_layer_opacity.custom_minimum_size = Vector2(0, 26)
	px_layer_opacity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_layer_opacity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	px_layer_opacity.value_changed.connect(_on_layer_opacity_changed)
	px_layer_opacity.drag_started.connect(func(): px_canvas.begin_layer_opacity_drag(px_canvas.current_layer))
	px_layer_opacity.drag_ended.connect(func(_c): px_canvas.end_layer_opacity_drag())
	op_row.add_child(px_layer_opacity)
	px_layer_opacity_lbl = UIKit.label("100%", 11, UIKit.MUTED)
	px_layer_opacity_lbl.custom_minimum_size = Vector2(36, 0)
	px_layer_opacity_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	op_row.add_child(px_layer_opacity_lbl)
	right_col.add_child(op_row)

	var layer_btns := UIKit.hbox(4)
	layer_btns.add_child(_mini_btn("上移", func(): px_canvas.move_layer(px_canvas.current_layer, 1), "当前图层上移一层"))
	layer_btns.add_child(_mini_btn("下移", func(): px_canvas.move_layer(px_canvas.current_layer, -1), "当前图层下移一层"))
	layer_btns.add_child(_mini_btn("合并", func(): px_canvas.merge_down(), "与下方图层合并"))
	layer_btns.add_child(_mini_btn("删除", func(): px_canvas.delete_layer(), "删除当前图层"))
	right_col.add_child(layer_btns)

	right_col.add_child(UIKit.hline())

	var frame_head := UIKit.hbox(4)
	px_frame_count_lbl = UIKit.label("帧", 12, UIKit.TEXT, true)
	px_frame_count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame_head.add_child(px_frame_count_lbl)
	px_play_btn = UIKit.button("播放", "secondary", true)
	px_play_btn.custom_minimum_size = Vector2(56, 30)
	px_play_btn.tooltip_text = "按 8 帧/秒循环预览所有帧"
	px_play_btn.pressed.connect(_toggle_frame_play)
	frame_head.add_child(px_play_btn)
	right_col.add_child(frame_head)

	px_frame_scroll = ScrollContainer.new()
	px_frame_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_frame_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	px_frame_scroll.custom_minimum_size = Vector2(0, 40)
	px_frame_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	px_frames_flow = UIKit.vbox(4)
	px_frames_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_frame_scroll.add_child(px_frames_flow)
	right_col.add_child(px_frame_scroll)

	var frame_btns := UIKit.hbox(4)
	frame_btns.add_child(_mini_btn("复制帧", func(): _on_add_frame(true), "复制当前帧（所有图层）"))
	frame_btns.add_child(_mini_btn("空白帧", func(): _on_add_frame(false), "新增空白帧"))
	frame_btns.add_child(_mini_btn("删帧", func(): _on_delete_frame(), "删除当前帧"))
	right_col.add_child(frame_btns)

	# ---- 状态行 ----
	var status_row := UIKit.hbox(6)
	px_hover = UIKit.label("", 11, UIKit.FAINT)
	px_hover.custom_minimum_size = Vector2(150, 0)
	status_row.add_child(px_hover)
	px_status = UIKit.label("", 12, UIKit.MUTED, true)
	px_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_status.clip_text = true
	status_row.add_child(px_status)
	var zoom_fit_btn := UIKit.button("适应", "ghost", true)
	zoom_fit_btn.pressed.connect(func(): px_canvas.zoom_to_fit())
	status_row.add_child(zoom_fit_btn)
	var zoom_out_btn := UIKit.button("－", "secondary", true)
	zoom_out_btn.custom_minimum_size = Vector2(30, 28)
	zoom_out_btn.tooltip_text = "缩小（滚轮 / 双指捏合）"
	zoom_out_btn.pressed.connect(func(): px_canvas.zoom_out())
	status_row.add_child(zoom_out_btn)
	px_zoom_label = UIKit.label("适应", 11, UIKit.MUTED)
	px_zoom_label.custom_minimum_size = Vector2(62, 0)
	px_zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_row.add_child(px_zoom_label)
	var zoom_in_btn := UIKit.button("＋", "secondary", true)
	zoom_in_btn.custom_minimum_size = Vector2(30, 28)
	zoom_in_btn.tooltip_text = "放大（滚轮 / 双指捏合）"
	zoom_in_btn.pressed.connect(func(): px_canvas.zoom_in())
	status_row.add_child(zoom_in_btn)
	# 平板布局：文件 / 选区与变换操作都放到底部，拇指够得到，上方只留标题
	pixel_root.add_child(_hscroll(edit_row))
	pixel_root.add_child(_hscroll(file_row))
	pixel_root.add_child(status_row)

	# ---- 底部调色板 ----
	var pal_row := UIKit.hbox(6)
	var pal_scroll := ScrollContainer.new()
	pal_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pal_scroll.custom_minimum_size = Vector2(0, 32)
	pal_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pal_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	px_palette_row = UIKit.hbox(4)
	px_palette_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pal_scroll.add_child(px_palette_row)
	pal_row.add_child(pal_scroll)
	pal_row.add_child(UIKit.label("主", 11, UIKit.MUTED))
	px_picker = ColorPickerButton.new()
	px_picker.custom_minimum_size = Vector2(28, 28)
	px_picker.edit_alpha = false
	px_picker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	px_picker.tooltip_text = "主色（左键落笔 / 左键点色块选择）"
	px_picker.color_changed.connect(_on_px_picker_changed)
	pal_row.add_child(px_picker)
	pal_row.add_child(UIKit.label("副", 11, UIKit.MUTED))
	px_second_picker = ColorPickerButton.new()
	px_second_picker.custom_minimum_size = Vector2(28, 28)
	px_second_picker.edit_alpha = false
	px_second_picker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	px_second_picker.tooltip_text = "副色（右键落笔 / 右键点色块选择 / 渐变终点）"
	px_second_picker.color_changed.connect(_pick_px_secondary)
	pal_row.add_child(px_second_picker)
	pal_row.add_child(_mini_btn("⇄", func(): _swap_colors(), "交换主色与副色 (X)"))
	pal_row.add_child(_mini_btn("＋色", func(): _palette_add(), "把主色加入调色板"))
	pal_row.add_child(_mini_btn("－色", func(): _palette_remove(), "从调色板移除主色"))
	pal_row.add_child(_mini_btn("默认", func(): _palette_reset(), "恢复默认调色板"))
	pixel_root.add_child(pal_row)

	px_timer = Timer.new()
	px_timer.wait_time = 0.125
	px_timer.timeout.connect(_on_frame_tick)
	add_child(px_timer)

	px_confirm = ConfirmationDialog.new()
	px_confirm.title = "改变画布尺寸"
	px_confirm.ok_button_text = "清空并应用"
	px_confirm.cancel_button_text = "取消"
	px_confirm.confirmed.connect(_apply_pending_size)
	px_confirm.canceled.connect(_on_size_canceled)
	add_child(px_confirm)

	_rebuild_px_palette()
	_select_tool("pen")


func _small_action(text: String, cb: Callable, tip: String = "") -> Button:
	var b := UIKit.button(text, "secondary", true)
	b.custom_minimum_size = Vector2(0, 32)
	b.add_theme_font_size_override("font_size", 11)
	if tip != "":
		b.tooltip_text = tip
	b.pressed.connect(cb)
	return b


func _mini_btn(text: String, cb: Callable, tip: String = "") -> Button:
	var b := UIKit.button(text, "secondary", true)
	b.custom_minimum_size = Vector2(0, 26)
	b.add_theme_font_size_override("font_size", 11)
	b.add_theme_stylebox_override("normal", UIKit.style(UIKit.CARD2, 7, UIKit.BORDER, 1, Vector4(6, 2, 6, 2)))
	b.add_theme_stylebox_override("hover", UIKit.style(UIKit.CARD3, 7, UIKit.BORDER, 1, Vector4(6, 2, 6, 2)))
	b.add_theme_stylebox_override("pressed", UIKit.style(UIKit.CARD, 7, UIKit.BORDER, 1, Vector4(6, 2, 6, 2)))
	if tip != "":
		b.tooltip_text = tip
	b.pressed.connect(cb)
	return b


## 横向滚动条容器：窄屏/放大界面下，底部按钮行可以左右滑动而不会把别的行挤出屏幕。
func _hscroll(row: Control) -> ScrollContainer:
	var sc := ScrollContainer.new()
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	var rh: float = row.get_combined_minimum_size().y
	if rh < 20.0:
		rh = 40.0
	sc.custom_minimum_size = Vector2(0, rh + 14.0)
	sc.add_child(row)
	return sc


func _select_tool(tname: String) -> void:
	if px_canvas == null:
		return
	if not (tname in PixelCanvas.TOOLS):
		return
	_active_tool = tname
	px_canvas.set_tool(tname)
	for k in px_tool_btns.keys():
		if str(k) == tname:
			UIKit.set_tab_active(px_tool_btns[k])
		else:
			UIKit.set_tab_inactive(px_tool_btns[k])


func _on_px_tool_selected(idx: int) -> void:
	if idx >= 0 and idx < LEGACY_TOOLS.size():
		_select_tool(LEGACY_TOOLS[idx])


func _on_px_brush_selected(idx: int) -> void:
	px_canvas.set_brush_size(int(px_brush_opt.get_item_metadata(idx)))


func _rebuild_px_palette() -> void:
	if px_palette_row == null or px_canvas == null:
		return
	UIKit.clear_children(px_palette_row)
	for c in px_canvas.palette:
		var col: Color = c
		var dot := _color_dot(col, col.to_rgba32() == px_color.to_rgba32(), _pick_px_color.bind(col), 22)
		dot.tooltip_text = col.to_html(false) + "（左键主色 / 右键副色）"
		dot.gui_input.connect(func(ev): _on_dot_input(ev, col))
		px_palette_row.add_child(dot)
	_sync_pickers()


func _on_dot_input(ev: InputEvent, col: Color) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			_pick_px_secondary(col)
			accept_event()


func _sync_pickers() -> void:
	if px_picker != null:
		px_picker.set_block_signals(true)
		px_picker.color = px_color
		px_picker.set_block_signals(false)
	if px_second_picker != null:
		px_second_picker.set_block_signals(true)
		px_second_picker.color = px_color2
		px_second_picker.set_block_signals(false)


func _pick_px_color(c: Color) -> void:
	px_color = c
	if px_canvas != null:
		px_canvas.set_color(c)
		if px_canvas.tool == "picker":
			_select_tool("pen")
	_sync_pickers()
	_rebuild_px_palette()


func _pick_px_secondary(c: Color) -> void:
	px_color2 = c
	if px_canvas != null:
		px_canvas.set_secondary_color(c)
	_sync_pickers()


func _swap_colors() -> void:
	var tmp: Color = px_color
	px_color = px_color2
	px_color2 = tmp
	if px_canvas != null:
		px_canvas.set_color(px_color)
		px_canvas.set_secondary_color(px_color2)
	_sync_pickers()
	_rebuild_px_palette()


func _on_px_picker_changed(c: Color) -> void:
	px_color = c
	px_canvas.set_color(c)
	_rebuild_px_palette()


func _on_px_color_picked(c: Color) -> void:
	_pick_px_color(c)
	_select_tool("pen")


func _palette_add() -> void:
	px_canvas.add_palette_color(px_color)
	_rebuild_px_palette()
	px_status.text = "已加入调色板 " + px_color.to_html(false)


func _palette_remove() -> void:
	px_canvas.remove_palette_color(px_color)
	_rebuild_px_palette()
	px_status.text = "已从调色板移除 " + px_color.to_html(false)


func _palette_reset() -> void:
	px_canvas.reset_palette()
	_rebuild_px_palette()
	px_status.text = "已恢复默认调色板"


# ---------------------------------------------------------------------------
# 图层 / 帧界面同步
# ---------------------------------------------------------------------------

func _on_layers_changed() -> void:
	_rebuild_layers_ui()
	_frames_ui_dirty = true


func _on_frames_changed() -> void:
	_rebuild_frames_ui()


func _on_px_stroke_ended() -> void:
	_on_px_changed()
	_frames_ui_dirty = true
	call_deferred("_flush_frame_thumbs")


func _flush_frame_thumbs() -> void:
	if not _frames_ui_dirty:
		return
	_frames_ui_dirty = false
	if px_canvas == null or px_frames_flow == null:
		return
	if _frame_buttons.size() != px_canvas.frame_count():
		_rebuild_frames_ui()
		return
	# 帧数没变时只刷新当前帧的缩略图，避免每笔画结束后重建全部帧按钮
	var i: int = clampi(px_canvas.current_frame, 0, _frame_buttons.size() - 1)
	var b = _frame_buttons[i]
	if b != null and is_instance_valid(b):
		b.icon = ImageTexture.create_from_image(px_canvas.frame_thumbnail(i, 28, Color("#0E0F12")))


func _rebuild_layers_ui() -> void:
	if px_layer_list == null or px_canvas == null:
		return
	_updating_layer_ui = true
	UIKit.clear_children(px_layer_list)
	var n: int = px_canvas.layer_count()
	for i in range(n - 1, -1, -1):
		var lay: Dictionary = px_canvas.layers[i]
		var row := UIKit.hbox(4)
		row.custom_minimum_size = Vector2(0, 30)
		var visible_on: bool = bool(lay.get("visible", true))
		var eye := _mini_btn("●" if visible_on else "○", func(): _toggle_layer_visible(i), "显示 / 隐藏图层")
		eye.custom_minimum_size = Vector2(26, 26)
		eye.add_theme_color_override("font_color", UIKit.ACCENT if visible_on else UIKit.FAINT)
		row.add_child(eye)
		var nm := str(lay.get("name", "图层"))
		var nb := UIKit.button(nm, "tab")
		nb.custom_minimum_size = Vector2(0, 26)
		nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nb.clip_text = true
		nb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		nb.add_theme_font_size_override("font_size", 12)
		if i == px_canvas.current_layer:
			UIKit.set_tab_active(nb)
		else:
			UIKit.set_tab_inactive(nb)
		nb.pressed.connect(func(): _select_layer(i))
		row.add_child(nb)
		px_layer_list.add_child(row)
	px_layer_count_lbl.text = "图层 %d" % n
	if n < px_canvas.MAX_LAYERS:
		px_layer_count_lbl.text += " / %d" % px_canvas.MAX_LAYERS
	var cur: Dictionary = px_canvas.current_layer_data()
	var op_pct: int = int(round(float(cur.get("opacity", 1.0)) * 100.0))
	px_layer_opacity.set_value_no_signal(op_pct)
	px_layer_opacity_lbl.text = "%d%%" % op_pct
	_updating_layer_ui = false


func _toggle_layer_visible(i: int) -> void:
	if i < 0 or i >= px_canvas.layer_count():
		return
	var on: bool = bool(px_canvas.layers[i].get("visible", true))
	px_canvas.set_layer_visible(i, not on)


func _select_layer(i: int) -> void:
	px_canvas.select_layer(i)


func _on_layer_opacity_changed(v: float) -> void:
	if _updating_layer_ui or px_canvas == null:
		return
	px_layer_opacity_lbl.text = "%d%%" % int(v)
	px_canvas.set_layer_opacity(px_canvas.current_layer, v / 100.0, false)


func _rebuild_frames_ui() -> void:
	if px_frames_flow == null or px_canvas == null:
		return
	UIKit.clear_children(px_frames_flow)
	_frame_buttons.clear()
	var n: int = px_canvas.frame_count()
	for i in range(n):
		var b := Button.new()
		_frame_buttons.append(b)
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.custom_minimum_size = Vector2(0, 38)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 12)
		var th: Image = px_canvas.frame_thumbnail(i, 28, Color("#0E0F12"))
		b.icon = ImageTexture.create_from_image(th)
		b.text = "  帧 %d" % (i + 1)
		b.tooltip_text = "第 %d 帧" % (i + 1)
		if i == px_canvas.current_frame:
			UIKit.set_tab_active(b)
		else:
			UIKit.set_tab_inactive(b)
		b.pressed.connect(_on_frame_pressed.bind(i))
		px_frames_flow.add_child(b)
	px_frame_count_lbl.text = "帧 %d" % n


func _on_frame_pressed(idx: int) -> void:
	_stop_frame_play()
	px_canvas.set_frame_index(idx)


func _on_add_frame(duplicate_current: bool) -> void:
	_stop_frame_play()
	px_canvas.add_frame(duplicate_current)


func _on_delete_frame() -> void:
	_stop_frame_play()
	if px_canvas.frame_count() <= 1:
		notify.emit("至少保留一帧")
		return
	px_canvas.delete_frame()


func _toggle_frame_play() -> void:
	if not px_timer.is_stopped():
		_stop_frame_play()
		return
	if px_canvas.frame_count() <= 1:
		notify.emit("至少两帧才能播放预览")
		return
	px_play_btn.text = "停止"
	if px_canvas != null:
		_play_backup_frame = px_canvas.current_frame
	px_timer.start()


func _stop_frame_play() -> void:
	if px_timer != null and not px_timer.is_stopped():
		px_timer.stop()
	if px_play_btn != null:
		px_play_btn.text = "播放"
	if px_canvas != null:
		# 预览播放会临时切帧；停下后回到播放前那一帧，避免「播完就停在了别的帧上」。
		if _play_backup_frame >= 0:
			var back := _play_backup_frame
			_play_backup_frame = -1
			px_canvas.set_frame_index(back)
		_save_pixel_state()


func _on_frame_tick() -> void:
	var n: int = px_canvas.frame_count()
	if n <= 1:
		_stop_frame_play()
		return
	var nxt: int = (px_canvas.current_frame + 1) % n
	px_canvas.set_frame_index(nxt)


func _on_selection_changed() -> void:
	if px_canvas == null or px_status == null:
		return
	if px_canvas.has_selection():
		px_status.text = "选区 %d×%d @ (%d, %d)" % [px_canvas.sel_rect.size.x, px_canvas.sel_rect.size.y, px_canvas.sel_rect.position.x, px_canvas.sel_rect.position.y]


func _update_zoom_label() -> void:
	if px_zoom_label == null or px_canvas == null:
		return
	if px_canvas.view_zoom <= 0.0:
		px_zoom_label.text = "适应 %d%%" % int(round(px_canvas.zoom_level() * 100.0))
	else:
		px_zoom_label.text = "缩放 %d%%" % int(round(px_canvas.zoom_level() * 100.0))


# ---------------------------------------------------------------------------
# 选区操作 / 尺寸 / 文件
# ---------------------------------------------------------------------------

func _px_clip(kind: String) -> void:
	if kind == "copy":
		if px_canvas.copy_selection():
			px_status.text = "已复制" + ("选区" if px_canvas.has_selection() else "当前图层")
	elif kind == "cut":
		if px_canvas.cut_selection():
			px_status.text = "已剪切"
	elif kind == "paste":
		if px_canvas.paste():
			px_status.text = "已粘贴"
		else:
			notify.emit("剪贴板为空")


func _px_delete_sel() -> void:
	if px_canvas.delete_selection():
		px_status.text = "已清除选区像素"


func _size_index_of(w: int, h: int) -> int:
	if w != h:
		return -1
	for i in range(SIZE_PRESETS.size()):
		if int(SIZE_PRESETS[i]) == w:
			return i
	return -1


func _on_px_size_selected(idx: int) -> void:
	var target: int = int(px_size_opt.get_item_metadata(idx))
	if target == px_canvas.pixel_width and target == px_canvas.pixel_height:
		return
	if px_canvas.has_content() or px_canvas.frame_count() > 1:
		_pending_size = target
		px_confirm.dialog_text = "当前 %d×%d 的像素画含有内容，改成 %d×%d 会清空所有图层与帧（可先保存）。" % [px_canvas.pixel_width, px_canvas.pixel_height, target, target]
		px_confirm.popup_centered()
		var cur_idx := _size_index_of(px_canvas.pixel_width, px_canvas.pixel_height)
		px_size_opt.select(cur_idx)
		return
	_apply_size(target)


func _apply_size(target: int) -> void:
	_restoring = true
	px_canvas.reset_blank(target, target)
	_restoring = false
	px_size_opt.select(_size_index_of(target, target))
	_rebuild_layers_ui()
	_rebuild_frames_ui()
	_save_pixel_state()
	px_status.text = "%d×%d" % [target, target]


func _apply_pending_size() -> void:
	if _pending_size > 0:
		var t := _pending_size
		_pending_size = 0
		_apply_size(t)


func _on_size_canceled() -> void:
	_pending_size = 0
	var cur_idx := _size_index_of(px_canvas.pixel_width, px_canvas.pixel_height)
	px_size_opt.select(cur_idx)


func _abs_of(raw: String) -> String:
	var p := raw.strip_edges()
	if p == "":
		return ""
	if p.begins_with("res://") or p.begins_with("user://"):
		return ProjectSettings.globalize_path(p)
	return Util.canonical_path(p, app.project_root)


func _pixel_open() -> void:
	var raw := px_path_edit.text.strip_edges()
	if raw == "":
		notify.emit("先填写 PNG 路径")
		return
	var abs_path := _abs_of(raw)
	if abs_path == "" or not FileAccess.file_exists(abs_path):
		notify.emit("文件不存在：" + raw)
		return
	var img := Image.new()
	if img.load(abs_path) != OK:
		notify.emit("无法读取图片：" + raw)
		return
	var ow: int = img.get_width()
	var oh: int = img.get_height()
	_restoring = true
	px_canvas.load_from_image(img, 256)
	_restoring = false
	px_size_opt.select(_size_index_of(px_canvas.pixel_width, px_canvas.pixel_height))
	px_path_edit.text = raw
	_rebuild_px_palette()
	_rebuild_layers_ui()
	_rebuild_frames_ui()
	_save_pixel_state()
	px_status.text = "已打开 %s · %d×%d%s" % [raw, px_canvas.pixel_width, px_canvas.pixel_height, ("（源 %d×%d）" % [ow, oh]) if (ow != px_canvas.pixel_width or oh != px_canvas.pixel_height) else ""]
	notify.emit("已载入像素画：" + raw)


func _pixel_save() -> void:
	var raw := px_path_edit.text.strip_edges()
	if raw == "":
		raw = "res://art/pixel.png"
		px_path_edit.text = raw
	if raw.get_extension().to_lower() != "png":
		notify.emit("像素画导出请使用 .png")
		return
	var abs_path := _abs_of(raw)
	var parent := abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var scale_f: int = int(px_export_opt.get_item_metadata(maxi(px_export_opt.selected, 0)))
	var img: Image = px_canvas.to_image(scale_f)
	var err: int = img.save_png(abs_path)
	if err != OK:
		px_status.text = "保存失败（%d）" % err
		notify.emit("保存失败")
		return
	px_status.text = "已保存 %s · %d×%d%s" % [raw, img.get_width(), img.get_height(), "" if scale_f == 1 else "（源 %d×%d，最近邻 ×%d）" % [px_canvas.pixel_width, px_canvas.pixel_height, scale_f]]
	_save_pixel_state()
	app.notify_files_changed()
	notify.emit("像素画已保存：" + raw)


func _save_pixel_state() -> void:
	if _restoring or px_canvas == null:
		return
	if px_timer != null and not px_timer.is_stopped():
		return   # 播放预览临时切帧时不落盘
	var state: Dictionary = px_canvas.serialize_state()
	state["path"] = px_path_edit.text.strip_edges() if px_path_edit != null else ""
	state["export_idx"] = maxi(px_export_opt.selected, 0) if px_export_opt != null else 0
	Util.write_json(app.data_path("boards/pixel_canvas.json"), state)


func _on_px_changed() -> void:
	_save_pixel_state()


func _pixel_export_sheet() -> void:
	_stop_frame_play()
	var raw := px_path_edit.text.strip_edges()
	if raw == "":
		raw = "res://art/sprite.png"
	if raw.get_extension().to_lower() != "png":
		notify.emit("精灵表请使用 .png 路径")
		return
	var base := raw.substr(0, raw.length() - 4)
	var sheet_raw := base + "_sheet.png"
	var abs_path := _abs_of(sheet_raw)
	var parent := abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var scale_f: int = int(px_export_opt.get_item_metadata(maxi(px_export_opt.selected, 0)))
	var sheet: Image = px_canvas.export_spritesheet(scale_f, 0)
	var err: int = sheet.save_png(abs_path)
	if err != OK:
		notify.emit("精灵表导出失败（%d）" % err)
		return
	app.notify_files_changed()
	px_status.text = "已导出精灵表 %s · %d 帧 · %d×%d" % [sheet_raw, px_canvas.frame_count(), sheet.get_width(), sheet.get_height()]
	notify.emit("精灵表已导出：" + sheet_raw)


# ===========================================================================
# 整图编辑（底图 + 画笔/形状）
# ===========================================================================

func _build_image_editor() -> void:
	var top := UIKit.flow(8, 6)
	path_edit = UIKit.line_edit("res://art/drawing.png")
	path_edit.text = "res://art/drawing.png"
	path_edit.custom_minimum_size = Vector2(240, 36)
	path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(path_edit)
	var open_btn := UIKit.button("打开", "secondary", true)
	open_btn.pressed.connect(_on_open_path)
	top.add_child(open_btn)
	var fd_btn := UIKit.button("设备图片…", "secondary", true)
	fd_btn.pressed.connect(_open_file_dialog)
	top.add_child(fd_btn)
	var save_btn := UIKit.button("保存", "primary", true)
	save_btn.pressed.connect(_on_save_image)
	top.add_child(save_btn)
	image_root.add_child(top)

	image_board = Whiteboard.new()
	image_board.allow_shapes = true
	image_board.show_grid = true
	image_board.bg_color = Color("#0A0B0D")
	image_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	image_board.custom_minimum_size = Vector2(0, 280)
	image_root.add_child(image_board)

	var tools := UIKit.hbox(8)
	tool_opt = UIKit.option_button()
	tool_opt.custom_minimum_size = Vector2(104, 36)
	for t in [["画笔", "brush"], ["橡皮", "eraser"], ["直线", "line"], ["矩形", "rect"], ["椭圆", "ellipse"]]:
		tool_opt.add_item(t[0])
		tool_opt.set_item_metadata(tool_opt.item_count - 1, t[1])
	tool_opt.select(0)
	tool_opt.item_selected.connect(_on_tool_selected)
	tools.add_child(tool_opt)
	paint_color_row = UIKit.hbox(5)
	paint_color_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tools.add_child(paint_color_row)
	_img_fill_picker = ColorPickerButton.new()
	_img_fill_picker.custom_minimum_size = Vector2(28, 28)
	_img_fill_picker.edit_alpha = false
	_img_fill_picker.tooltip_text = "自定义颜色"
	_img_fill_picker.color_changed.connect(_on_img_picker_changed)
	tools.add_child(_img_fill_picker)
	size_slider = HSlider.new()
	size_slider.min_value = 1
	size_slider.max_value = 48
	size_slider.step = 1
	size_slider.value = 4
	size_slider.custom_minimum_size = Vector2(120, 36)
	size_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	size_slider.value_changed.connect(_on_size_changed)
	tools.add_child(size_slider)
	size_label = UIKit.label("4 px", 12, UIKit.MUTED)
	size_label.custom_minimum_size = Vector2(40, 0)
	tools.add_child(size_label)
	fill_check = UIKit.check_box("填充形状", false)
	fill_check.toggled.connect(func(p): image_board.set_fill_shapes(p))
	tools.add_child(fill_check)
	var undo_b := UIKit.button("撤销", "secondary", true)
	undo_b.pressed.connect(func(): image_board.undo())
	tools.add_child(undo_b)
	var clear_b := UIKit.button("清空笔画", "ghost", true)
	clear_b.pressed.connect(func(): image_board.clear_strokes())
	tools.add_child(clear_b)
	image_root.add_child(_hscroll(tools))
	image_status = UIKit.label("", 12, UIKit.FAINT, true)
	image_root.add_child(image_status)
	# 平板布局：图片路径与保存放到工具行下方
	image_root.move_child(top, 2)

	image_board.strokes_changed.connect(_save_image_state)
	image_board.stroke_ended.connect(_save_image_state)
	_rebuild_paint_colors()

	file_dialog = FileDialog.new()
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.use_native_dialog = true
	file_dialog.title = "选择要编辑的图片"
	file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.bmp ; 图片"])
	file_dialog.file_selected.connect(_on_device_file_selected)
	add_child(file_dialog)


func _rebuild_paint_colors() -> void:
	if paint_color_row == null:
		return
	UIKit.clear_children(paint_color_row)
	for c in Whiteboard.PALETTE:
		paint_color_row.add_child(_color_dot(c, c.to_rgba32() == paint_color.to_rgba32(), _pick_paint_color.bind(c), 24))
	if _img_fill_picker != null:
		_img_fill_picker.set_block_signals(true)
		_img_fill_picker.color = paint_color
		_img_fill_picker.set_block_signals(false)


func _pick_paint_color(c: Color) -> void:
	paint_color = c
	image_board.set_color(c)
	if _img_fill_picker != null:
		_img_fill_picker.set_block_signals(true)
		_img_fill_picker.color = c
		_img_fill_picker.set_block_signals(false)
	_rebuild_paint_colors()


func _on_img_picker_changed(c: Color) -> void:
	paint_color = c
	image_board.set_color(c)
	_rebuild_paint_colors()


func _on_tool_selected(idx: int) -> void:
	var t := str(tool_opt.get_item_metadata(idx))
	image_board.set_tool(t)
	image_board.set_color(paint_color)


func _on_size_changed(v: float) -> void:
	image_board.set_brush_size(v)
	size_label.text = "%d px" % int(v)


func _on_open_path() -> void:
	var raw := path_edit.text.strip_edges()
	if raw == "":
		notify.emit("先填写图片路径")
		return
	if not _load_image_into_editor(raw, true):
		notify.emit("无法打开图片：" + raw)


func _load_image_into_editor(raw: String, set_path: bool) -> bool:
	var abs_path := _abs_of(raw)
	if abs_path == "" or not FileAccess.file_exists(abs_path):
		return false
	var img := Image.new()
	if img.load(abs_path) != OK:
		return false
	image_board.set_background_image(img, raw)
	if set_path:
		path_edit.text = raw
	image_status.text = "%s · %d×%d" % [raw, img.get_width(), img.get_height()]
	_save_image_state()
	return true


func _open_file_dialog() -> void:
	file_dialog.popup_centered_ratio(0.8)


func _on_device_file_selected(path: String) -> void:
	if not FileAccess.file_exists(path):
		notify.emit("无法读取所选文件")
		return
	if _load_image_into_editor(Util.canonical_path(path), false):
		var suggested := "res://art/" + Util.sanitize_filename(path.get_file())
		path_edit.text = suggested
		image_status.text = "已载入 %s，保存到 %s" % [path.get_file(), suggested]
	else:
		notify.emit("这个文件无法解码为图片")


func _on_save_image() -> void:
	var raw := path_edit.text.strip_edges()
	if raw == "":
		notify.emit("先填写保存路径")
		return
	var ext := raw.get_extension().to_lower()
	if not (ext in ["png", "jpg", "jpeg", "webp"]):
		notify.emit("保存格式只支持 png / jpg / webp")
		return
	var abs_path := _abs_of(raw)
	var parent := abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var img: Image = image_board.export_image()
	if img.get_width() < 8 or img.get_height() < 8:
		notify.emit("画布太小，无法保存")
		return
	var err := OK
	if ext == "jpg" or ext == "jpeg":
		img.convert(Image.FORMAT_RGB8)
		err = img.save_jpg(abs_path, 0.92)
	elif ext == "webp":
		err = img.save_webp(abs_path, false, 0.92)
	else:
		err = img.save_png(abs_path)
	if err != OK:
		image_status.text = "保存失败（%d）：%s" % [err, raw]
		notify.emit("保存失败")
		return
	image_status.text = "已保存 %s · %d×%d" % [raw, img.get_width(), img.get_height()]
	_save_image_state()
	app.notify_files_changed()
	notify.emit("图片已保存：" + raw)


func _save_image_state() -> void:
	if image_board == null:
		return
	Util.write_json(app.data_path("boards/image_canvas.json"), {
		"bg_path": image_board.bg_path,
		"strokes": image_board.serialize_strokes()
	})


# ===========================================================================
# 状态恢复与外部打开
# ===========================================================================

func _restore_state() -> void:
	_restoring = true
	var state = Util.read_json(app.data_path("boards/pixel_canvas.json"), {})
	var loaded := false
	if typeof(state) == TYPE_DICTIONARY:
		loaded = px_canvas.load_state(state)
		if loaded:
			px_path_edit.text = str(state.get("path", "res://art/pixel.png"))
			if px_path_edit.text == "":
				px_path_edit.text = "res://art/pixel.png"
			var eidx: int = clampi(int(state.get("export_idx", 0)), 0, EXPORT_SCALES.size() - 1)
			px_export_opt.select(eidx)
	if not loaded:
		px_canvas.reset_blank(64, 64)
	px_size_opt.select(_size_index_of(px_canvas.pixel_width, px_canvas.pixel_height))
	if loaded:
		px_status.text = "%d×%d" % [px_canvas.pixel_width, px_canvas.pixel_height]
	else:
		px_status.text = "64×64"
	_restoring = false
	_rebuild_px_palette()
	_rebuild_layers_ui()
	_rebuild_frames_ui()
	_update_zoom_label()

	# 整图编辑状态
	var st2 = Util.read_json(app.data_path("boards/image_canvas.json"), {})
	var bg_path := ""
	if typeof(st2) == TYPE_DICTIONARY:
		bg_path = str(st2.get("bg_path", ""))
	if bg_path != "":
		var abs_bg := _abs_of(bg_path)
		if abs_bg != "" and FileAccess.file_exists(abs_bg):
			var img := Image.new()
			if img.load(abs_bg) == OK:
				image_board.bg_image = img
				image_board.bg_texture = ImageTexture.create_from_image(img)
				image_board.bg_path = bg_path
				path_edit.text = bg_path if (bg_path.begins_with("res://") or bg_path.begins_with("/")) else path_edit.text
		elif bg_path.begins_with("res://"):
			path_edit.text = bg_path
	if typeof(st2) == TYPE_DICTIONARY and typeof(st2.get("strokes", null)) == TYPE_ARRAY:
		image_board.load_strokes(st2["strokes"])
	image_board.set_color(paint_color)


# ===========================================================================
# 底部工具栏：箭头发送给 AI
# ===========================================================================

func _build_bottom_bar() -> void:
	add_child(UIKit.hline())
	var bar := UIKit.hbox(8)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(sp)
	send_btn = UIKit.button("↑", "primary", true)
	send_btn.custom_minimum_size = Vector2(46, 36)
	send_btn.tooltip_text = "发送当前画布给 AI"
	send_btn.pressed.connect(_open_send_popup)
	bar.add_child(send_btn)
	add_child(bar)

	send_popup = PopupPanel.new()
	send_popup.name = "SendToAIPopup"
	send_panel = UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(14, 12, 14, 12))
	var pv := UIKit.vbox(8)
	var title := UIKit.label("发送给 AI", 14, UIKit.TEXT)
	pv.add_child(title)
	send_note = UIKit.text_edit("补充说明（可选），例如：帮我把配色改成夜晚风格")
	send_note.custom_minimum_size = Vector2(300, 66)
	pv.add_child(send_note)
	var row := UIKit.hbox(8)
	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp2)
	var cancel_b := UIKit.button("取消", "ghost", true)
	cancel_b.pressed.connect(func(): send_popup.hide())
	row.add_child(cancel_b)
	var go_b := UIKit.button("发送 ↑", "primary", true)
	go_b.pressed.connect(_do_send_to_ai)
	row.add_child(go_b)
	pv.add_child(row)
	send_panel.add_child(pv)
	send_popup.add_child(send_panel)
	add_child(send_popup)


func _open_send_popup() -> void:
	if send_popup == null:
		return
	if send_note != null:
		send_note.text = ""
	var w: int = 340
	var h: int = 186
	send_popup.popup_centered(Vector2i(w, h))


func _do_send_to_ai() -> void:
	if not app.ui_handler.is_valid():
		notify.emit("AI 面板未启用，无法发送")
		if send_popup != null:
			send_popup.hide()
		return
	var res: Dictionary = _export_current_for_ai()
	if not bool(res.get("ok", false)):
		notify.emit(str(res.get("error", "无法导出当前画布")))
		return
	var note := send_note.text.strip_edges() if send_note != null else ""
	if send_popup != null:
		send_popup.hide()
	app.focus_panel_requested.emit("chat")
	app.ui_request.emit("art_to_ai", {"path": str(res.get("path", "")), "note": note, "kind": str(res.get("kind", "pixel"))})


func _export_current_for_ai() -> Dictionary:
	if submode == "pixel":
		_stop_frame_play()
		var raw := px_path_edit.text.strip_edges()
		if raw == "":
			raw = "res://art/pixel.png"
		if raw.get_extension().to_lower() != "png":
			raw = raw.get_base_dir().path_join(raw.get_file().get_basename() + ".png")
		var abs_path := _abs_of(raw)
		if not Util.is_inside(abs_path, app.project_root):
			raw = "res://art/pixel.png"
			abs_path = _abs_of(raw)
		var parent := abs_path.get_base_dir()
		if not DirAccess.dir_exists_absolute(parent):
			DirAccess.make_dir_recursive_absolute(parent)
		var img: Image = px_canvas.to_image(1)
		var err: int = img.save_png(abs_path)
		if err != OK:
			return {"ok": false, "error": "导出像素画失败（%d）" % err}
		px_path_edit.text = raw
		_save_pixel_state()
		app.notify_files_changed()
		return {"ok": true, "path": Util.abs_to_res(abs_path, app.project_root), "kind": "pixel"}
	# 整图编辑：导出合成结果
	var raw2 := path_edit.text.strip_edges()
	var ext := raw2.get_extension().to_lower()
	if raw2 == "" or not (ext in ["png", "jpg", "jpeg", "webp"]):
		raw2 = "res://art/image_export.png"
		ext = "png"
	var abs2 := _abs_of(raw2)
	if not Util.is_inside(abs2, app.project_root):
		raw2 = "res://art/image_export.png"
		ext = "png"
		abs2 = _abs_of(raw2)
	var parent2 := abs2.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent2):
		DirAccess.make_dir_recursive_absolute(parent2)
	var out: Image = image_board.export_image()
	if out.get_width() < 8 or out.get_height() < 8:
		return {"ok": false, "error": "画布太小"}
	var err2 := OK
	if ext == "jpg" or ext == "jpeg":
		out.convert(Image.FORMAT_RGB8)
		err2 = out.save_jpg(abs2, 0.92)
	elif ext == "webp":
		err2 = out.save_webp(abs2, false, 0.92)
	else:
		err2 = out.save_png(abs2)
	if err2 != OK:
		return {"ok": false, "error": "导出图片失败（%d）" % err2}
	path_edit.text = raw2
	image_status.text = "已导出并发送：%s · %d×%d" % [raw2, out.get_width(), out.get_height()]
	_save_image_state()
	app.notify_files_changed()
	return {"ok": true, "path": Util.abs_to_res(abs2, app.project_root), "kind": "image"}


func open_image(path: String) -> void:
	var raw := path.strip_edges()
	if raw == "":
		return
	var abs_path := _abs_of(raw)
	if abs_path == "" or not FileAccess.file_exists(abs_path):
		set_submode("pixel")
		px_path_edit.text = raw
		notify.emit("找不到图片：" + raw)
		return
	var img := Image.new()
	if img.load(abs_path) != OK:
		notify.emit("无法读取图片：" + raw)
		return
	if maxi(img.get_width(), img.get_height()) <= 256:
		set_submode("pixel")
		_restoring = true
		px_canvas.load_from_image(img)
		_restoring = false
		px_path_edit.text = raw
		px_size_opt.select(_size_index_of(px_canvas.pixel_width, px_canvas.pixel_height))
		_rebuild_px_palette()
		_rebuild_layers_ui()
		_rebuild_frames_ui()
		px_status.text = "已打开 %s · %d×%d" % [raw, px_canvas.pixel_width, px_canvas.pixel_height]
		_save_pixel_state()
	else:
		set_submode("image")
		if _load_image_into_editor(raw, true):
			image_status.text = "已打开 %s · %d×%d" % [raw, img.get_width(), img.get_height()]
	notify.emit("已打开：" + raw)


func on_shown() -> void:
	# 外部可能改过画布状态时保持现有内容，不主动重载。
	pass

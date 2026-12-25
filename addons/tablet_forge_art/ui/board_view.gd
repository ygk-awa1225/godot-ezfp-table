# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 完整像素画板（Godot 顶栏「画板」主屏幕）：像素画工作室 + 整图图像编辑器 + 像素场景烘焙。
## 像素画：真像素画布、多图层（可见性/不透明度/合并/排序）、多帧动画（缩略图帧条、洋葱皮、播放）、
## 多工具（铅笔/橡皮/油漆桶/直线/矩形/椭圆/渐变/取色/矩形选区/移动/抓手）、复制粘贴与变换、
## 双轴镜像、撤销/重做、整数倍最近邻导出与精灵表。全部为本项目独立实现。
## 整图编辑：打开任意图片作底图，用画笔/橡皮/形状继续改，保存合成结果。
## 画布与右侧常驻栏目（工具 / 颜色 / 图层 / 动画 / 文件）全部展开；导出结果直接写进工程目录。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const PixelCanvas = preload("res://addons/tablet_forge_art/ui/pixel_canvas.gd")
const Whiteboard = preload("res://addons/tablet_forge_art/ui/whiteboard.gd")
const BakeView = preload("res://addons/tablet_forge_art/ui/bake_view.gd")

signal notify(text: String)
signal fullscreen_requested(on: bool)

const SIZE_PRESETS := [16, 32, 64, 128, 256]
const EXPORT_SCALES := [1, 4, 8]
const RASTER_TOOLS := [["pen", "铅笔", "B"], ["eraser", "橡皮", "E"], ["fill", "填充", "G"], ["line", "直线", "L"], ["rect", "矩形", "R"], ["ellipse", "椭圆", "O"], ["gradient", "渐变", "T"], ["picker", "取色", "I"], ["select", "选区", "S"], ["move", "移动", "V"], ["hand", "抓手", "H"]]
const LEGACY_TOOLS := ["pen", "eraser", "fill", "line", "rect", "ellipse", "picker", "hand"]
## 右侧常驻栏目（全部展开，不折叠、不弹窗）。
const PX_SECTIONS := [["color", "颜色"], ["tool", "工具"], ["layer", "图层"], ["anim", "动画"], ["file", "文件"]]

var app
var submode: String = "pixel"
var mode_btns: Dictionary = {}
var pixel_root: VBoxContainer
var image_root: VBoxContainer
var bake_root: VBoxContainer
var bake_view

# ---- 像素画 ----
var px_path_edit: LineEdit
var px_export_opt: OptionButton
var px_brush_slider: HSlider
var px_brush_lbl: Label
var px_size_slider: HSlider
var px_size_lbl: Label
var px_drawer_bodies: Dictionary = {}
var px_sidebar: PanelContainer
var px_use_secondary: bool = false
var _size_before_drag: int = 64
var px_fill_check: CheckBox
var px_grid_check: CheckBox
var px_canvas
var px_status: Label
var px_hover: Label
var px_palette_row: HFlowContainer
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
var _restoring: bool = false
var px_frames_flow: HBoxContainer
var px_play_btn: Button
var px_frame_move_grp: HBoxContainer
var px_del_frame_btn: Button
var _px_cancel_sel_btn: Button
var _px_delete_sel_btn: Button
var px_onion_check: CheckBox
var px_sym_check: CheckBox
var px_sym_y_check: CheckBox
var px_zoom_label: Label
var px_undo_btn: Button
var px_redo_btn: Button
var px_blend_opt: OptionButton
var px_fps_opt: OptionButton
var px_preset_opt: OptionButton
var px_sheet_mode_opt: OptionButton
var px_color_hex: Label
var px_help_popup: PopupPanel
var px_timer: Timer
var _play_backup_frame: int = -1
var send_popup: PopupPanel
var send_panel: PanelContainer
var send_note: TextEdit
var send_confirm: ConfirmationDialog
var _pending_ai_send: Dictionary = {}
var _updating_layer_ui: bool = false
var _frames_ui_dirty: bool = false
var _frame_buttons: Array = []
var _active_tool: String = "pen"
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
	resized.connect(_on_art_resized)
	_build_top()
	_build_send_dialog()
	send_confirm = ConfirmationDialog.new()
	send_confirm.title = "确认发送给 AI"
	send_confirm.ok_button_text = "确认发送（会发起 AI 请求）"
	send_confirm.cancel_button_text = "取消"
	send_confirm.confirmed.connect(_confirm_send_to_ai)
	add_child(send_confirm)
	pixel_root = UIKit.vbox(6)
	pixel_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	image_root = UIKit.vbox(8)
	image_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	image_root.visible = false
	bake_root = UIKit.vbox(8)
	bake_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bake_root.visible = false
	add_child(pixel_root)
	add_child(image_root)
	add_child(bake_root)
	_build_pixel_editor()
	_build_image_editor()
	bake_view = BakeView.new()
	bake_view.build(app)
	bake_root.add_child(bake_view)
	_restore_state()
	set_submode("pixel")
	_on_art_resized()
	UIKit.auto_scale(self)
	UIKit.apply_tree(self)
	UIKit.refresh_font(self)
	if app != null and not app.ui_scale_changed.is_connected(_on_app_ui_scale_changed):
		app.ui_scale_changed.connect(_on_app_ui_scale_changed)
	if app != null and not app.ui_font_changed.is_connected(_on_app_ui_font_changed):
		app.ui_font_changed.connect(_on_app_ui_font_changed)


func _on_art_resized() -> void:
	# 窄屏/平板横屏下压缩侧栏而不是把画布挤到 128px；五栏仍全部展开可滚动。
	if px_sidebar == null or not is_instance_valid(px_sidebar):
		return
	var w: int = clampi(int(size.x * 0.30), 216, 300)
	var cms: Vector2 = px_sidebar.custom_minimum_size
	if int(cms.x) == w:
		return
	cms.x = float(w)
	px_sidebar.custom_minimum_size = cms
	if px_sidebar.has_meta("_cms_base"):
		var b: Vector2 = px_sidebar.get_meta("_cms_base")
		b.x = float(w)
		px_sidebar.set_meta("_cms_base", b)


func _on_app_ui_scale_changed() -> void:
	UIKit.apply_tree(self)


func _on_app_ui_font_changed() -> void:
	UIKit.refresh_font(self)


func _shortcut_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			if k.keycode == KEY_ESCAPE and is_fullscreen:
				if px_help_popup != null and px_help_popup.visible:
					px_help_popup.hide()
					get_viewport().set_input_as_handled()
					return
				fullscreen_requested.emit(false)
				get_viewport().set_input_as_handled()
				return
			# F1 或 ? 打开 / 关闭快捷键帮助（输入框聚焦时不拦截）
			if k.keycode == KEY_F1 or (k.keycode == KEY_SLASH and k.shift_pressed) or k.unicode == 63:
				var fo: Control = get_viewport().gui_get_focus_owner()
				if fo is LineEdit or fo is TextEdit:
					return
				if px_help_popup != null and px_help_popup.visible:
					px_help_popup.hide()
				else:
					_open_help()
				get_viewport().set_input_as_handled()


func _build_top() -> void:
	var row := UIKit.hbox(6)
	row.custom_minimum_size = Vector2(0, 44)
	var title := UIKit.label("画板", 16, UIKit.TEXT)
	row.add_child(title)
	for item in [["pixel", "像素画"], ["image", "图像编辑"], ["bake", "烘焙"]]:
		var b := UIKit.button(item[1], "tab", true)
		b.custom_minimum_size = Vector2(78, 40)
		b.pressed.connect(set_submode.bind(item[0]))
		row.add_child(b)
		mode_btns[item[0]] = b
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	var save_b := UIKit.button("保存到项目", "primary", true)
	save_b.custom_minimum_size = Vector2(96, 40)
	save_b.tooltip_text = "立即把当前画布导出到项目目录：像素画导出 PNG，图像编辑导出当前图片"
	save_b.pressed.connect(_save_current_to_project)
	row.add_child(save_b)
	var send_b := UIKit.button("发送给 AI", "primary", true)
	send_b.custom_minimum_size = Vector2(92, 40)
	send_b.tooltip_text = "导出当前画布并发送到右侧 AI 助手对话（可附补充说明）"
	send_b.pressed.connect(_open_send_popup)
	row.add_child(send_b)
	fs_btn = UIKit.button("全屏", "secondary", true)
	fs_btn.custom_minimum_size = Vector2(70, 40)
	fs_btn.pressed.connect(func(): fullscreen_requested.emit(not is_fullscreen))
	row.add_child(fs_btn)
	add_child(row)


func set_fullscreen_state(on: bool) -> void:
	is_fullscreen = on
	if fs_btn != null and is_instance_valid(fs_btn):
		fs_btn.text = "退出全屏" if on else "全屏"


func set_submode(mode: String) -> void:
	submode = mode if mode in ["pixel", "image", "bake"] else "pixel"
	if pixel_root != null:
		pixel_root.visible = submode == "pixel"
	if image_root != null:
		image_root.visible = submode == "image"
	if bake_root != null:
		bake_root.visible = submode == "bake"
	for k in mode_btns.keys():
		if k == submode:
			UIKit.set_tab_active(mode_btns[k])
		else:
			UIKit.set_tab_inactive(mode_btns[k])


func _color_dot(col: Color, selected: bool, cb: Callable, size_px: int = 42) -> Button:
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

const HELP_LINES := [
	"工具  B 铅笔 · E 橡皮 · G 填充 · L 直线 · R 矩形 · O 椭圆 · T 渐变",
	"      I 取色 · S 选区 · V 移动 · H 抓手",
	"触控  右侧栏目常驻展开：工具 / 颜色 / 图层 / 动画 / 文件，全部可见",
	"      单指绘制 · 长按画布取色 · 双指捏合缩放与平移 · 颜色栏目切换主 / 副色",
	"      笔刷粗细与画布尺寸均为拖动条；图层与动画直接列在右侧栏目里",
	"桌面  右键 / Alt+左键取色 · 滚轮缩放 · 中键 / 抓手 / 空格平移 · 0 适应画布",
	"      快捷键 Ctrl+Z 撤销 · Ctrl+Shift+Z 重做 · Ctrl+C / X / V 复制 / 剪切 / 粘贴",
]


func _build_pixel_editor() -> void:
	# 画布 + 右侧常驻栏目：工具 / 颜色 / 图层 / 动画 / 文件全部展开可见，不折叠不弹窗。
	var row := UIKit.hbox(8)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pixel_root.add_child(row)

	var center := UIKit.vbox(0)
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(center)

	px_canvas = PixelCanvas.new(64, 64)
	px_canvas.bg_color = Color("#0B0C10")
	px_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	px_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_canvas.custom_minimum_size = Vector2(260, 200)
	px_canvas.set_color(px_color)
	px_canvas.set_secondary_color(px_color2)
	center.add_child(px_canvas)
	px_canvas.changed.connect(_on_px_changed)
	px_canvas.stroke_ended.connect(_on_px_stroke_ended)
	px_canvas.color_picked.connect(_on_px_color_picked)
	px_canvas.cursor_info.connect(func(t): px_hover.text = t)
	px_canvas.frames_changed.connect(_on_frames_changed)
	px_canvas.layers_changed.connect(_on_layers_changed)
	px_canvas.view_changed.connect(_update_zoom_label)
	px_canvas.selection_changed.connect(_on_selection_changed)
	px_status = UIKit.label("", 11, UIKit.FAINT, true)
	px_status.clip_text = true
	px_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_hover = UIKit.label("", 11, UIKit.FAINT)
	var status_row := UIKit.hbox(8)
	status_row.add_child(px_status)
	status_row.add_child(px_hover)
	center.add_child(status_row)

	px_timer = Timer.new()
	px_timer.wait_time = 0.125
	px_timer.timeout.connect(_on_frame_tick)
	add_child(px_timer)


	_build_px_drawers()
	row.add_child(px_sidebar)
	_build_help_popup()
	_rebuild_px_palette()
	_select_tool("pen")


func _drawer_slider(min_v: float, max_v: float, step_v: float, init_v: float, lbl: Label, cb: Callable) -> HSlider:
	var sl := HSlider.new()
	sl.min_value = min_v
	sl.max_value = max_v
	sl.step = step_v
	sl.value = init_v
	sl.custom_minimum_size = Vector2(0, 44)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.value_changed.connect(cb)
	return sl


func _slider_row(sl: HSlider, step_v: float, on_commit: Callable = Callable()) -> Control:
	var box := UIKit.hbox(4)
	var minus := _mini_btn("－", func(): sl.value = clampf(sl.value - step_v, sl.min_value, sl.max_value))
	minus.custom_minimum_size = Vector2(40, 44)
	box.add_child(minus)
	box.add_child(sl)
	var plus := _mini_btn("＋", func(): sl.value = clampf(sl.value + step_v, sl.min_value, sl.max_value))
	plus.custom_minimum_size = Vector2(40, 44)
	box.add_child(plus)
	if on_commit.is_valid():
		var fire := func(): on_commit.call()
		minus.pressed.connect(fire)
		plus.pressed.connect(fire)
	return box


func _build_px_drawers() -> void:
	# 右侧常驻侧栏：五个栏目按顺序全部展开，不再使用弹出抽屉或页签切换。
	px_sidebar = PanelContainer.new()
	px_sidebar.name = "ArtSidebar"
	px_sidebar.add_theme_stylebox_override("panel", UIKit.style(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(12, 10, 12, 10)))
	px_sidebar.custom_minimum_size = Vector2(316, 0)
	px_sidebar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	px_sidebar.add_child(scroll)
	var root := UIKit.vbox(12)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(root)
	for item in PX_SECTIONS:
		var key := str(item[0])
		if key != str(PX_SECTIONS[0][0]):
			root.add_child(UIKit.hline())
		var body := UIKit.vbox(8)
		body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		root.add_child(body)
		px_drawer_bodies[key] = body

	_build_drawer_tool(px_drawer_bodies["tool"])
	_build_drawer_color(px_drawer_bodies["color"])
	_build_drawer_layer(px_drawer_bodies["layer"])
	_build_drawer_anim(px_drawer_bodies["anim"])
	_build_drawer_file(px_drawer_bodies["file"])


func _drawer_header(body: VBoxContainer, title: String) -> void:
	body.add_child(UIKit.label(title, 14, UIKit.TEXT, true))


func _build_drawer_tool(body: VBoxContainer) -> void:
	_drawer_header(body, "绘制工具")
	var undoredo := UIKit.hbox(6)
	px_undo_btn = UIKit.button("撤销", "secondary", true)
	px_undo_btn.custom_minimum_size = Vector2(0, 42)
	px_undo_btn.pressed.connect(func(): px_canvas.undo())
	undoredo.add_child(px_undo_btn)
	px_redo_btn = UIKit.button("重做", "secondary", true)
	px_redo_btn.custom_minimum_size = Vector2(0, 42)
	px_redo_btn.pressed.connect(func(): px_canvas.redo())
	undoredo.add_child(px_redo_btn)
	body.add_child(undoredo)

	var tool_grid := GridContainer.new()
	tool_grid.columns = 3
	tool_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tool_grid.add_theme_constant_override("h_separation", 6)
	tool_grid.add_theme_constant_override("v_separation", 6)
	for item in RASTER_TOOLS:
		var tname: String = item[0]
		var b := UIKit.button(str(item[1]), "secondary", true)
		b.custom_minimum_size = Vector2(0, 44)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_select_tool.bind(tname))
		UIKit.set_tab_inactive(b)
		tool_grid.add_child(b)
		px_tool_btns[tname] = b
	body.add_child(tool_grid)

	body.add_child(UIKit.hline())
	_drawer_header(body, "笔刷与画布")
	px_brush_lbl = UIKit.label("1 px", 13, UIKit.MUTED)
	body.add_child(px_brush_lbl)
	px_brush_slider = _drawer_slider(1, 16, 1, 1, px_brush_lbl, _on_px_brush_changed)
	body.add_child(_slider_row(px_brush_slider, 1.0))

	px_fill_check = UIKit.check_box("填充形状", false)
	px_fill_check.custom_minimum_size = Vector2(0, 42)
	px_fill_check.toggled.connect(func(p): px_canvas.fill_shapes = p)
	body.add_child(px_fill_check)

	var opt_grid := UIKit.vbox(4)
	px_grid_check = UIKit.check_box("像素网格", true)
	px_grid_check.custom_minimum_size = Vector2(0, 42)
	px_grid_check.toggled.connect(func(p): px_canvas.set_grid_visible(p))
	opt_grid.add_child(px_grid_check)
	px_sym_check = UIKit.check_box("左右对称", false)
	px_sym_check.custom_minimum_size = Vector2(0, 42)
	px_sym_check.toggled.connect(func(p): px_canvas.set_symmetry_x(p))
	opt_grid.add_child(px_sym_check)
	px_sym_y_check = UIKit.check_box("上下对称", false)
	px_sym_y_check.custom_minimum_size = Vector2(0, 42)
	px_sym_y_check.toggled.connect(func(p): px_canvas.set_symmetry_y(p))
	opt_grid.add_child(px_sym_y_check)
	px_onion_check = UIKit.check_box("洋葱皮", false)
	px_onion_check.custom_minimum_size = Vector2(0, 42)
	px_onion_check.toggled.connect(func(p): px_canvas.set_onion_skin(p))
	opt_grid.add_child(px_onion_check)
	body.add_child(opt_grid)

	body.add_child(UIKit.hline())
	_drawer_header(body, "选区与变换")
	var edit_flow := UIKit.flow(6, 6)
	edit_flow.add_child(_small_action("全选", func(): px_canvas.select_all()))
	_px_cancel_sel_btn = _small_action("取消选区", func(): px_canvas.clear_selection())
	_px_cancel_sel_btn.visible = false
	edit_flow.add_child(_px_cancel_sel_btn)
	edit_flow.add_child(_small_action("复制", func(): _px_clip("copy")))
	edit_flow.add_child(_small_action("剪切", func(): _px_clip("cut")))
	edit_flow.add_child(_small_action("粘贴", func(): _px_clip("paste")))
	_px_delete_sel_btn = _small_action("删除", func(): _px_delete_sel())
	_px_delete_sel_btn.visible = false
	edit_flow.add_child(_px_delete_sel_btn)
	edit_flow.add_child(_small_action("水平翻转", func(): px_canvas.flip_h()))
	edit_flow.add_child(_small_action("垂直翻转", func(): px_canvas.flip_v()))
	edit_flow.add_child(_small_action("旋转 90°", func(): px_canvas.rotate90_cw()))
	body.add_child(edit_flow)

	body.add_child(UIKit.hline())
	_drawer_header(body, "视图")
	var zoom_row := UIKit.hbox(6)
	zoom_row.add_child(_small_action("适应", func(): px_canvas.zoom_to_fit()))
	zoom_row.add_child(_small_action("－", func(): px_canvas.zoom_out()))
	px_zoom_label = UIKit.label("100%", 13, UIKit.MUTED)
	px_zoom_label.custom_minimum_size = Vector2(64, 42)
	px_zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	px_zoom_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	zoom_row.add_child(px_zoom_label)
	zoom_row.add_child(_small_action("＋", func(): px_canvas.zoom_in()))
	body.add_child(zoom_row)


func _build_drawer_color(body: VBoxContainer) -> void:
	_drawer_header(body, "调色板")
	px_preset_opt = UIKit.option_button()
	px_preset_opt.custom_minimum_size = Vector2(0, 42)
	px_preset_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for pn in PixelCanvas.PRESET_ORDER:
		px_preset_opt.add_item(str(pn))
	px_preset_opt.select(0)
	px_preset_opt.item_selected.connect(_on_preset_selected)
	body.add_child(px_preset_opt)
	px_palette_row = UIKit.flow(6, 6)
	body.add_child(px_palette_row)

	body.add_child(UIKit.hline())
	_drawer_header(body, "当前颜色")
	var main_row := UIKit.hbox(6)
	main_row.add_child(UIKit.label("主", 13, UIKit.MUTED))
	px_picker = ColorPickerButton.new()
	px_picker.custom_minimum_size = Vector2(44, 42)
	px_picker.edit_alpha = false
	px_picker.color_changed.connect(_on_px_picker_changed)
	main_row.add_child(px_picker)
	px_color_hex = UIKit.label("#F4F4F5", 12, UIKit.MUTED)
	px_color_hex.custom_minimum_size = Vector2(76, 42)
	px_color_hex.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	main_row.add_child(px_color_hex)
	main_row.add_child(_small_action("用主色", func(): _set_use_secondary(false)))
	body.add_child(main_row)

	var sec_row := UIKit.hbox(6)
	sec_row.add_child(UIKit.label("副", 13, UIKit.MUTED))
	px_second_picker = ColorPickerButton.new()
	px_second_picker.custom_minimum_size = Vector2(44, 42)
	px_second_picker.edit_alpha = false
	px_second_picker.color_changed.connect(_pick_px_secondary)
	sec_row.add_child(px_second_picker)
	sec_row.add_child(_small_action("用副色", func(): _set_use_secondary(true)))
	sec_row.add_child(_small_action("⇄", func(): _swap_colors()))
	body.add_child(sec_row)

	var pal_btns := UIKit.flow(6, 6)
	pal_btns.add_child(_small_action("＋色", func(): _palette_add()))
	pal_btns.add_child(_small_action("－色", func(): _palette_remove()))
	pal_btns.add_child(_small_action("重置色板", func(): _palette_reset()))
	body.add_child(pal_btns)


func _build_drawer_layer(body: VBoxContainer) -> void:
	_drawer_header(body, "图层")
	var layer_head := UIKit.hbox(6)
	px_layer_count_lbl = UIKit.label("图层", 13, UIKit.TEXT, true)
	px_layer_count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layer_head.add_child(px_layer_count_lbl)
	layer_head.add_child(_small_action("＋", func(): px_canvas.add_layer()))
	layer_head.add_child(_small_action("副本", func(): px_canvas.duplicate_layer()))
	body.add_child(layer_head)

	px_layer_scroll = ScrollContainer.new()
	px_layer_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_layer_scroll.custom_minimum_size = Vector2(0, 100)
	px_layer_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	px_layer_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	px_layer_list = UIKit.vbox(6)
	px_layer_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_layer_scroll.add_child(px_layer_list)
	body.add_child(px_layer_scroll)

	var op_row := UIKit.hbox(6)
	op_row.add_child(UIKit.label("不透明", 12, UIKit.MUTED))
	px_layer_opacity_lbl = UIKit.label("100%", 12, UIKit.MUTED)
	px_layer_opacity_lbl.custom_minimum_size = Vector2(42, 0)
	px_layer_opacity_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	op_row.add_child(px_layer_opacity_lbl)
	body.add_child(op_row)
	px_layer_opacity = _drawer_slider(0, 100, 1, 100, px_layer_opacity_lbl, _on_layer_opacity_changed)
	px_layer_opacity.drag_started.connect(func(): px_canvas.begin_layer_opacity_drag(px_canvas.current_layer))
	px_layer_opacity.drag_ended.connect(func(_c): px_canvas.end_layer_opacity_drag())
	body.add_child(_slider_row(px_layer_opacity, 5.0))

	var blend_row := UIKit.hbox(6)
	blend_row.add_child(UIKit.label("混合", 12, UIKit.MUTED))
	px_blend_opt = UIKit.option_button()
	px_blend_opt.custom_minimum_size = Vector2(0, 42)
	px_blend_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for bm in PixelCanvas.BLENDS:
		px_blend_opt.add_item(str(PixelCanvas.BLEND_LABELS.get(bm, bm)))
	px_blend_opt.select(0)
	px_blend_opt.item_selected.connect(_on_blend_selected)
	blend_row.add_child(px_blend_opt)
	body.add_child(blend_row)

	var layer_btns := UIKit.flow(6, 6)
	layer_btns.add_child(_small_action("上移", func(): px_canvas.move_layer(px_canvas.current_layer, 1)))
	layer_btns.add_child(_small_action("下移", func(): px_canvas.move_layer(px_canvas.current_layer, -1)))
	layer_btns.add_child(_small_action("合并", func(): px_canvas.merge_down()))
	layer_btns.add_child(_small_action("删除", func(): px_canvas.delete_layer()))
	body.add_child(layer_btns)


func _build_drawer_anim(body: VBoxContainer) -> void:
	_drawer_header(body, "动画帧")
	var play_row := UIKit.hbox(6)
	px_play_btn = UIKit.button("▶ 播放", "secondary", true)
	px_play_btn.custom_minimum_size = Vector2(90, 42)
	px_play_btn.pressed.connect(_toggle_frame_play)
	play_row.add_child(px_play_btn)
	px_fps_opt = UIKit.option_button()
	px_fps_opt.custom_minimum_size = Vector2(110, 42)
	for fv in [4, 6, 8, 12, 16, 24]:
		px_fps_opt.add_item("%d 帧/秒" % fv)
		px_fps_opt.set_item_metadata(px_fps_opt.item_count - 1, fv)
	px_fps_opt.select(2)
	px_fps_opt.item_selected.connect(_on_fps_selected)
	play_row.add_child(px_fps_opt)
	body.add_child(play_row)

	px_frame_scroll = ScrollContainer.new()
	px_frame_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_frame_scroll.custom_minimum_size = Vector2(0, 62)
	px_frame_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	px_frame_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	px_frames_flow = UIKit.hbox(6)
	px_frame_scroll.add_child(px_frames_flow)
	body.add_child(px_frame_scroll)

	px_frame_move_grp = UIKit.hbox(6)
	px_frame_move_grp.add_child(_small_action("◀ 左移", func(): _on_move_frame(-1)))
	px_frame_move_grp.add_child(_small_action("▶ 右移", func(): _on_move_frame(1)))
	px_frame_move_grp.visible = false
	body.add_child(px_frame_move_grp)

	var frame_btns := UIKit.flow(6, 6)
	frame_btns.add_child(_small_action("＋复制", func(): _on_add_frame(true)))
	frame_btns.add_child(_small_action("＋空白", func(): _on_add_frame(false)))
	px_del_frame_btn = _small_action("删帧", func(): _on_delete_frame())
	px_del_frame_btn.visible = false
	frame_btns.add_child(px_del_frame_btn)
	body.add_child(frame_btns)


func _build_drawer_file(body: VBoxContainer) -> void:
	_drawer_header(body, "画布尺寸（拖动条）")
	px_size_lbl = UIKit.label("64 × 64", 13, UIKit.MUTED)
	body.add_child(px_size_lbl)
	px_size_slider = _drawer_slider(8, 256, 8, 64, px_size_lbl, _on_px_size_changed)
	px_size_slider.drag_started.connect(func(): _size_before_drag = int(round(px_size_slider.value)))
	px_size_slider.drag_ended.connect(func(_c): _on_px_size_commit())
	body.add_child(_slider_row(px_size_slider, 8.0, _on_px_size_commit))
	body.add_child(_small_action("应用当前尺寸", func(): _on_px_size_commit()))

	body.add_child(UIKit.hline())
	_drawer_header(body, "文件与导出")
	px_path_edit = UIKit.line_edit("res://art/pixel.png")
	px_path_edit.text = "res://art/pixel.png"
	px_path_edit.custom_minimum_size = Vector2(0, 42)
	px_path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(px_path_edit)

	var file_btns := UIKit.flow(6, 6)
	var open_b := UIKit.button("打开", "secondary", true)
	open_b.pressed.connect(_pixel_open)
	file_btns.add_child(open_b)
	var save_b := UIKit.button("保存 PNG", "primary", true)
	save_b.pressed.connect(_pixel_save)
	file_btns.add_child(save_b)
	var sheet_b := UIKit.button("导出精灵表", "secondary", true)
	sheet_b.pressed.connect(_pixel_export_sheet)
	file_btns.add_child(sheet_b)
	body.add_child(file_btns)

	var opt_row := UIKit.hbox(6)
	px_export_opt = UIKit.option_button()
	px_export_opt.custom_minimum_size = Vector2(0, 42)
	px_export_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for s2 in EXPORT_SCALES:
		px_export_opt.add_item("×%d" % s2)
		px_export_opt.set_item_metadata(px_export_opt.item_count - 1, s2)
	px_export_opt.select(0)
	px_export_opt.item_selected.connect(func(_i): _save_pixel_state())
	opt_row.add_child(px_export_opt)
	px_sheet_mode_opt = UIKit.option_button()
	px_sheet_mode_opt.custom_minimum_size = Vector2(0, 42)
	px_sheet_mode_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_sheet_mode_opt.add_item("横排")
	px_sheet_mode_opt.add_item("方阵")
	px_sheet_mode_opt.select(0)
	px_sheet_mode_opt.item_selected.connect(func(_i): _save_pixel_state())
	opt_row.add_child(px_sheet_mode_opt)
	body.add_child(opt_row)


func _set_use_secondary(on: bool) -> void:
	px_use_secondary = on
	if px_canvas != null:
		px_canvas.set_color(px_color2 if on else px_color)
	_sync_pickers()
	px_status.text = "当前使用%s绘制" % ("副色" if on else "主色")


var _dot_hold_col: Color = Color.WHITE
var _dot_hold_ms: int = 0
var _dot_holding: bool = false
var _dot_hold_fired: bool = false


func _process(_delta: float) -> void:
	if _dot_holding and Time.get_ticks_msec() - _dot_hold_ms >= 420:
		_dot_holding = false
		_dot_hold_fired = true
		_pick_px_secondary(_dot_hold_col)
		px_status.text = "长按设为副色 #" + px_color2.to_html(false).to_upper()


func _begin_dot_hold(col: Color) -> void:
	_dot_hold_col = col
	_dot_hold_ms = Time.get_ticks_msec()
	_dot_holding = true
	_dot_hold_fired = false


func _end_dot_hold() -> void:
	_dot_holding = false


func _build_help_popup() -> void:
	px_help_popup = PopupPanel.new()
	px_help_popup.name = "ArtHelpPopup"
	var pn := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(18, 14, 18, 14))
	var v := UIKit.vbox(6)
	v.add_child(UIKit.label("画板快捷键与操作", 14, UIKit.TEXT))
	for line in HELP_LINES:
		v.add_child(UIKit.label(line, 12, UIKit.MUTED))
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp)
	var close_b := UIKit.button("知道了", "primary", true)
	close_b.pressed.connect(func(): px_help_popup.hide())
	v.add_child(close_b)
	pn.add_child(v)
	px_help_popup.add_child(pn)
	pn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(px_help_popup)


func _open_help() -> void:
	if px_help_popup == null:
		return
	px_help_popup.popup_centered(Vector2i(700, 380))


func _sync_history_btns() -> void:
	if px_canvas == null:
		return
	if px_undo_btn != null and is_instance_valid(px_undo_btn):
		px_undo_btn.disabled = not px_canvas.can_undo()
	if px_redo_btn != null and is_instance_valid(px_redo_btn):
		px_redo_btn.disabled = not px_canvas.can_redo()


func _on_blend_selected(idx: int) -> void:
	if _updating_layer_ui or px_canvas == null or px_canvas.layers.is_empty():
		return
	var mode: String = str(PixelCanvas.BLENDS[clampi(idx, 0, PixelCanvas.BLENDS.size() - 1)])
	px_canvas.set_layer_blend(px_canvas.current_layer, mode)
	px_status.text = "图层混合：" + str(PixelCanvas.BLEND_LABELS.get(mode, mode))


func _fps_index_of(v: float) -> int:
	if px_fps_opt == null:
		return -1
	for i in range(px_fps_opt.item_count):
		if absf(float(px_fps_opt.get_item_metadata(i)) - v) < 0.5:
			return i
	return -1


func _on_fps_selected(idx: int) -> void:
	if px_canvas == null or px_timer == null:
		return
	var v: float = float(px_fps_opt.get_item_metadata(idx))
	px_canvas.set_fps(v)
	px_timer.wait_time = 1.0 / maxf(v, 1.0)
	if not px_timer.is_stopped():
		px_timer.start()
	_save_pixel_state()
	px_status.text = "动画帧率 %d 帧/秒" % int(v)


func _on_preset_selected(idx: int) -> void:
	if px_canvas == null or px_preset_opt == null:
		return
	var pname: String = str(px_preset_opt.get_item_text(idx))
	if px_canvas.set_palette_preset(pname):
		_rebuild_px_palette()
		px_status.text = "调色板：%s（%d 色）" % [pname, px_canvas.palette.size()]


func _on_move_frame(delta: int) -> void:
	if px_canvas == null:
		return
	_stop_frame_play()
	if px_canvas.move_frame(px_canvas.current_frame, delta):
		px_status.text = "当前帧移到第 %d 帧" % (px_canvas.current_frame + 1)


func _small_action(text: String, cb: Callable, tip: String = "") -> Button:
	var b := UIKit.button(text, "secondary", true)
	b.custom_minimum_size = Vector2(0, 42)
	b.add_theme_font_size_override("font_size", 12)
	if tip != "":
		b.tooltip_text = tip
	b.pressed.connect(cb)
	return b


func _mini_btn(text: String, cb: Callable, tip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(0, 40)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", 11)
	var m := Vector4(5, 2, 5, 2)
	b.add_theme_stylebox_override("normal", UIKit.style(UIKit.CARD2, 7, UIKit.BORDER, 1, m))
	b.add_theme_stylebox_override("hover", UIKit.style(UIKit.CARD3, 7, UIKit.BORDER, 1, m))
	b.add_theme_stylebox_override("pressed", UIKit.style(UIKit.CARD, 7, UIKit.ACCENT_BORDER, 1, m))
	b.add_theme_stylebox_override("disabled", UIKit.style(UIKit.CARD2, 7, UIKit.BORDER_SOFT, 1, m))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for cn in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(cn, UIKit.TEXT2)
	b.add_theme_color_override("font_disabled_color", UIKit.FAINT)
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
	sc.custom_minimum_size = Vector2(0, rh + 8.0)
	sc.add_child(row)
	return sc


func _select_tool(tname: String) -> void:
	if px_canvas == null:
		return
	if not (tname in PixelCanvas.TOOLS):
		return
	_active_tool = tname
	px_canvas.set_tool(tname)
	if px_fill_check != null and is_instance_valid(px_fill_check):
		px_fill_check.visible = tname in ["rect", "ellipse"]
	for k in px_tool_btns.keys():
		if str(k) == tname:
			UIKit.set_tab_active(px_tool_btns[k])
		else:
			UIKit.set_tab_inactive(px_tool_btns[k])


func _on_px_tool_selected(idx: int) -> void:
	if idx >= 0 and idx < LEGACY_TOOLS.size():
		_select_tool(LEGACY_TOOLS[idx])


func _on_px_brush_changed(v: float) -> void:
	var n: int = clampi(int(round(v)), 1, 16)
	if px_brush_lbl != null:
		px_brush_lbl.text = "%d px" % n
	if px_canvas != null:
		px_canvas.set_brush_size(n)


func _rebuild_px_palette() -> void:
	if px_palette_row == null or px_canvas == null:
		return
	UIKit.clear_children(px_palette_row)
	for c in px_canvas.palette:
		var col: Color = c
		var dot := _color_dot(col, col.to_rgba32() == px_color.to_rgba32(), _pick_px_color.bind(col), 42)
		dot.tooltip_text = col.to_html(false) + "（点按主色 / 长按副色）"
		dot.button_down.connect(_begin_dot_hold.bind(col))
		dot.button_up.connect(_end_dot_hold)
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
	if px_color_hex != null:
		var cur: Color = px_color2 if px_use_secondary else px_color
		px_color_hex.text = "#" + cur.to_html(false).to_upper()


func _pick_px_color(c: Color) -> void:
	if _dot_hold_fired:
		_dot_hold_fired = false
		return
	px_use_secondary = false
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
		b.icon = ImageTexture.create_from_image(px_canvas.frame_thumbnail(i, 26, Color("#20242C")))


func _rebuild_layers_ui() -> void:
	if px_layer_list == null or px_canvas == null:
		return
	_updating_layer_ui = true
	UIKit.clear_children(px_layer_list)
	var n: int = px_canvas.layer_count()
	for i in range(n - 1, -1, -1):
		var lay: Dictionary = px_canvas.layers[i]
		var row := UIKit.hbox(4)
		row.custom_minimum_size = Vector2(0, 42)
		var visible_on: bool = bool(lay.get("visible", true))
		var eye := _mini_btn("●" if visible_on else "○", func(): _toggle_layer_visible(i), "显示 / 隐藏图层")
		eye.custom_minimum_size = Vector2(24, 42)
		eye.add_theme_color_override("font_color", UIKit.ACCENT if visible_on else UIKit.FAINT)
		row.add_child(eye)
		var th_holder := UIKit.panel(UIKit.CARD2, 4, UIKit.BORDER, 1, Vector4(1, 1, 1, 1))
		th_holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		th_holder.tooltip_text = "点击选中该图层"
		th_holder.gui_input.connect(func(ev):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				_select_layer(i))
		var th_rect := TextureRect.new()
		th_rect.custom_minimum_size = Vector2(26, 42)
		th_rect.texture = ImageTexture.create_from_image(px_canvas.layer_thumbnail(i, 26, Color("#20242C")))
		th_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		th_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		th_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		th_holder.add_child(th_rect)
		row.add_child(th_holder)
		var nm := str(lay.get("name", "图层"))
		var nb := UIKit.button(nm, "tab")
		nb.icon = null
		nb.custom_minimum_size = Vector2(0, 42)
		nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nb.clip_text = true
		nb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		nb.add_theme_font_size_override("font_size", 12)
		nb.tooltip_text = "双击重命名图层"
		if i == px_canvas.current_layer:
			UIKit.set_tab_active(nb)
		else:
			UIKit.set_tab_inactive(nb)
		nb.pressed.connect(func(): _select_layer(i))
		nb.gui_input.connect(_on_layer_name_input.bind(i, nb))
		row.add_child(nb)
		px_layer_list.add_child(row)
	px_layer_count_lbl.text = "图层 %d" % n
	if n < px_canvas.MAX_LAYERS:
		px_layer_count_lbl.text += " / %d" % px_canvas.MAX_LAYERS
	var cur: Dictionary = px_canvas.current_layer_data()
	var op_pct: int = int(round(float(cur.get("opacity", 1.0)) * 100.0))
	px_layer_opacity.set_value_no_signal(op_pct)
	px_layer_opacity_lbl.text = "%d%%" % op_pct
	if px_blend_opt != null:
		var bi: int = PixelCanvas.BLENDS.find(str(cur.get("blend", "normal")))
		px_blend_opt.select(maxi(bi, 0))
	_updating_layer_ui = false
	_sync_history_btns()


func _on_layer_name_input(ev: InputEvent, i: int, nb: Button) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and mb.double_click:
			_begin_layer_rename(i, nb)
			accept_event()


func _begin_layer_rename(i: int, btn: Button) -> void:
	if px_canvas == null or i < 0 or i >= px_canvas.layer_count():
		return
	var parent := btn.get_parent()
	if parent == null:
		return
	var le := UIKit.line_edit("图层名称")
	le.text = str(px_canvas.layers[i].get("name", "图层"))
	le.custom_minimum_size = Vector2(0, 42)
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.add_theme_font_size_override("font_size", 12)
	var col_i: int = btn.get_index()
	parent.remove_child(btn)
	parent.add_child(le)
	parent.move_child(le, col_i)
	btn.queue_free()
	le.select_all()
	le.call_deferred("grab_focus")
	le.text_submitted.connect(func(t: String):
		if is_instance_valid(le) and le.is_inside_tree():
			px_canvas.rename_layer(i, t))
	le.focus_exited.connect(func():
		if is_instance_valid(le) and le.is_inside_tree():
			var cur_nm: String = str(px_canvas.layers[i].get("name", "")) if i < px_canvas.layer_count() else ""
			if le.text.strip_edges() != "" and le.text.strip_edges() != cur_nm:
				px_canvas.rename_layer(i, le.text)
			else:
				call_deferred("_rebuild_layers_ui"))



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
		b.custom_minimum_size = Vector2(42, 48)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.clip_text = true
		b.text = str(i + 1)
		b.icon = ImageTexture.create_from_image(px_canvas.frame_thumbnail(i, 26, Color("#20242C")))
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_font_size_override("font_size", 9)
		var active: bool = i == px_canvas.current_frame
		var sn := UIKit.style(UIKit.CARD if active else UIKit.CARD2, 8, UIKit.ACCENT if active else UIKit.BORDER, 2 if active else 1, Vector4(4, 2, 4, 0))
		var sh := UIKit.style(UIKit.CARD3, 8, UIKit.ACCENT_BORDER, 1, Vector4(4, 2, 4, 0))
		b.add_theme_stylebox_override("normal", sn)
		b.add_theme_stylebox_override("hover", sh)
		b.add_theme_stylebox_override("pressed", sn)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var fg: Color = UIKit.ACCENT if active else UIKit.MUTED
		for cn in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(cn, fg)
		b.tooltip_text = "第 %d 帧（点击切换）" % (i + 1)
		b.pressed.connect(_on_frame_pressed.bind(i))
		px_frames_flow.add_child(b)
	var multi: bool = n > 1
	if px_frame_move_grp != null and is_instance_valid(px_frame_move_grp):
		px_frame_move_grp.visible = multi
	if px_del_frame_btn != null and is_instance_valid(px_del_frame_btn):
		px_del_frame_btn.visible = multi
	if px_play_btn != null and is_instance_valid(px_play_btn):
		px_play_btn.disabled = not multi
	if px_onion_check != null and is_instance_valid(px_onion_check):
		px_onion_check.disabled = not multi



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
	px_play_btn.text = "■ 停止"
	if px_canvas != null:
		_play_backup_frame = px_canvas.current_frame
	px_timer.wait_time = 1.0 / maxf(px_canvas.fps, 1.0)
	px_timer.start()


func _stop_frame_play() -> void:
	if px_timer != null and not px_timer.is_stopped():
		px_timer.stop()
	if px_play_btn != null:
		px_play_btn.text = "▶ 播放"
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
	var hs: bool = px_canvas.has_selection()
	if _px_cancel_sel_btn != null and is_instance_valid(_px_cancel_sel_btn):
		_px_cancel_sel_btn.visible = hs
	if _px_delete_sel_btn != null and is_instance_valid(_px_delete_sel_btn):
		_px_delete_sel_btn.visible = hs
	if hs:
		px_status.text = "选区 %d×%d @ (%d, %d)" % [px_canvas.sel_rect.size.x, px_canvas.sel_rect.size.y, px_canvas.sel_rect.position.x, px_canvas.sel_rect.position.y]


func _update_zoom_label() -> void:
	if px_zoom_label == null or px_canvas == null:
		return
	if px_canvas.view_zoom <= 0.0:
		px_zoom_label.text = "%d%%" % int(round(px_canvas.zoom_level() * 100.0))
		px_zoom_label.tooltip_text = "已适应窗口 · 点击“适应”按钮或按 0 保持适应"
	else:
		px_zoom_label.text = "%d%%" % int(round(px_canvas.zoom_level() * 100.0))
		px_zoom_label.tooltip_text = "当前缩放 · 点击“适应”按钮或按 0 恢复适应窗口"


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


func _sync_size_slider() -> void:
	var cur: int = clampi(px_canvas.pixel_width, 8, 256)
	if px_size_slider != null:
		px_size_slider.set_value_no_signal(cur)
	if px_size_lbl != null:
		px_size_lbl.text = "%d × %d" % [cur, px_canvas.pixel_height]


func _on_px_size_changed(v: float) -> void:
	var target: int = clampi(int(round(v / 8.0) * 8), 8, 256)
	if px_size_lbl != null:
		px_size_lbl.text = "%d × %d" % [target, target]


func _on_px_size_commit() -> void:
	if px_canvas == null:
		return
	var target: int = clampi(int(round(px_size_slider.value / 8.0) * 8), 8, 256)
	_apply_size(target)


func _apply_size(target: int) -> void:
	if px_canvas == null or (px_canvas.pixel_width == target and px_canvas.pixel_height == target):
		return
	# 改变画布尺寸时保留已画内容（可撤销），绝不静默清空作品。
	var before: Dictionary = px_canvas._doc_snapshot()
	px_canvas.set_size_px(target, target, true)
	px_canvas._commit_doc_edit(before)
	_sync_size_slider()
	_rebuild_layers_ui()
	_rebuild_frames_ui()
	_save_pixel_state()
	px_status.text = "%d×%d · 已保留内容" % [target, target]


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
	if maxi(img.get_width(), img.get_height()) > 256:
		notify.emit("图片大于 256px，已切到整图编辑（不静默缩小）")
		open_image(raw)
		return
	_restoring = true
	px_canvas.load_from_image(img)
	_restoring = false
	_sync_size_slider()
	px_path_edit.text = raw
	_rebuild_px_palette()
	_rebuild_layers_ui()
	_rebuild_frames_ui()
	_save_pixel_state()
	px_status.text = "已打开 %s · %d×%d" % [raw, px_canvas.pixel_width, px_canvas.pixel_height]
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
	state["sheet_mode"] = maxi(px_sheet_mode_opt.selected, 0) if px_sheet_mode_opt != null else 0
	Util.write_json(app.data_path("boards/pixel_canvas.json"), state)


func _on_px_changed() -> void:
	_sync_history_btns()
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
	var cols: int = 0
	if px_sheet_mode_opt != null and px_sheet_mode_opt.selected == 1:
		cols = int(ceil(sqrt(float(px_canvas.frame_count()))))
	var sheet: Image = px_canvas.export_spritesheet(scale_f, cols)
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
	path_edit.custom_minimum_size = Vector2(240, 42)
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
	tool_opt.custom_minimum_size = Vector2(104, 42)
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
	_img_fill_picker.custom_minimum_size = Vector2(28, 42)
	_img_fill_picker.edit_alpha = false
	_img_fill_picker.tooltip_text = "自定义颜色"
	_img_fill_picker.color_changed.connect(_on_img_picker_changed)
	tools.add_child(_img_fill_picker)
	size_slider = HSlider.new()
	size_slider.min_value = 1
	size_slider.max_value = 48
	size_slider.step = 1
	size_slider.value = 4
	size_slider.custom_minimum_size = Vector2(120, 42)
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
			if px_sheet_mode_opt != null:
				px_sheet_mode_opt.select(clampi(int(state.get("sheet_mode", 0)), 0, 1))
	if not loaded:
		px_canvas.reset_blank(64, 64)
	_sync_size_slider()
	if loaded:
		px_status.text = "%d×%d" % [px_canvas.pixel_width, px_canvas.pixel_height]
	else:
		px_status.text = "64×64"
	_restoring = false
	_rebuild_px_palette()
	_rebuild_layers_ui()
	_rebuild_frames_ui()
	_update_zoom_label()
	if px_fps_opt != null:
		px_fps_opt.select(maxi(_fps_index_of(px_canvas.fps), 0))
	if px_timer != null:
		px_timer.wait_time = 1.0 / maxf(px_canvas.fps, 1.0)
	_sync_history_btns()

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
# 发送给 AI：顶栏弹出补充说明，导出当前画布到项目后交给右侧 AI 面板
# ===========================================================================

func _build_send_dialog() -> void:
	send_popup = PopupPanel.new()
	send_popup.name = "SendToAIPopup"
	send_panel = UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(14, 12, 14, 12))
	var pv := UIKit.vbox(8)
	pv.add_child(UIKit.label("发送给 AI", 14, UIKit.TEXT))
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
	send_popup.popup_centered(Vector2i(340, 186))


func _do_send_to_ai() -> void:
	if not app.ui_handler.is_valid():
		notify.emit("AI 面板未启用，无法发送")
		if send_popup != null:
			send_popup.hide()
		return
	var res: Dictionary = await _export_current_to_project()
	if not bool(res.get("ok", false)):
		notify.emit(str(res.get("error", "无法导出当前画布")))
		return
	var note := send_note.text.strip_edges() if send_note != null else ""
	if send_popup != null:
		send_popup.hide()
	_pending_ai_send = {"path": str(res.get("path", "")), "note": note, "kind": str(res.get("kind", "pixel"))}
	send_confirm.dialog_text = "将把当前画布导出文件发给 AI 助手并立即发起一次请求：\n%s\n\n补充说明：%s\n\n请确认后再发送。" % [str(_pending_ai_send["path"]), note if note != "" else "（无）"]
	send_confirm.popup_centered(Vector2i(440, 220))


func _confirm_send_to_ai() -> void:
	if _pending_ai_send.is_empty():
		return
	var payload := _pending_ai_send
	_pending_ai_send = {}
	app.focus_panel_requested.emit("chat")
	app.ui_request.emit("art_to_ai", payload)


# ===========================================================================
# 保存到项目：顶栏按钮立即导出当前画布
# ===========================================================================

func _save_current_to_project() -> void:
	var res: Dictionary = await _export_current_to_project()
	if bool(res.get("ok", false)):
		notify.emit("已保存到项目：" + str(res.get("path", "")))
	else:
		notify.emit(str(res.get("error", "无法导出当前画布")))


func _export_current_to_project() -> Dictionary:
	if submode == "pixel":
		_stop_frame_play()
		var raw := px_path_edit.text.strip_edges()
		if raw == "":
			raw = "res://art/pixel.png"
		if raw.get_extension().to_lower() != "png":
			raw = raw.get_base_dir().path_join(raw.get_file().get_basename() + ".png")
		var abs_path := _abs_of(raw)
		if not Util.is_inside(abs_path, app.project_root):
			return {"ok": false, "error": "只能导出到工程目录内（res://）的 PNG 路径：" + raw}
		var parent := abs_path.get_base_dir()
		if not DirAccess.dir_exists_absolute(parent):
			DirAccess.make_dir_recursive_absolute(parent)
		var scale_f: int = int(px_export_opt.get_item_metadata(maxi(px_export_opt.selected, 0))) if px_export_opt != null else 1
		var img: Image = px_canvas.to_image(scale_f)
		var err: int = img.save_png(abs_path)
		if err != OK:
			return {"ok": false, "error": "导出像素画失败（%d）" % err}
		var res_path := Util.abs_to_res(abs_path, app.project_root)
		var sheet_path := ""
		if px_canvas.frame_count() > 1:
			# 多帧作品同时输出精灵表，避免「保存到项目」只落一帧
			var cols: int = 0
			if px_sheet_mode_opt != null and px_sheet_mode_opt.selected == 1:
				cols = int(ceil(sqrt(float(px_canvas.frame_count()))))
			var sheet: Image = px_canvas.export_spritesheet(scale_f, cols)
			var sheet_raw := raw.get_basename() + "_sheet.png"
			var sheet_abs := _abs_of(sheet_raw)
			if sheet.save_png(sheet_abs) == OK:
				sheet_path = Util.abs_to_res(sheet_abs, app.project_root)
		px_path_edit.text = raw
		px_status.text = "已保存到项目：%s · %d×%d%s" % [res_path, img.get_width(), img.get_height(), (" + 精灵表 " + sheet_path) if sheet_path != "" else ""]
		_save_pixel_state()
		app.notify_files_changed()
		return {"ok": true, "path": res_path, "kind": "pixel"}
	# 整图编辑：导出合成结果
	var raw2 := path_edit.text.strip_edges()
	var ext := raw2.get_extension().to_lower()
	if raw2 == "" or not (ext in ["png", "jpg", "jpeg", "webp"]):
		raw2 = "res://art/image_export.png"
		ext = "png"
	var abs2 := _abs_of(raw2)
	if not Util.is_inside(abs2, app.project_root):
		return {"ok": false, "error": "只能导出到工程目录内（res://）的图片路径：" + raw2}
	var parent2 := abs2.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent2):
		DirAccess.make_dir_recursive_absolute(parent2)
	# 光栅化放到工作线程，避免大图导出时编辑器界面卡死数秒
	var wb = image_board
	var view_size: Vector2 = wb.size
	var box: Array = []
	var tid: int = WorkerThreadPool.add_task(func(): box.append(wb.export_image(view_size)))
	while not WorkerThreadPool.is_task_completed(tid):
		await get_tree().process_frame
	var out: Image = box[0] if not box.is_empty() else Image.new()
	if out.is_empty() or out.get_width() < 8 or out.get_height() < 8:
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
	image_status.text = "已保存到项目：%s · %d×%d" % [raw2, out.get_width(), out.get_height()]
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
		_sync_size_slider()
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

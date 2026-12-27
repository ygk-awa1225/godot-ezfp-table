# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 完整像素画板（Godot 顶栏「画板」主屏幕）：像素画工作室。
## 像素画：真像素画布、多图层（可见性/不透明度/合并/排序）、多帧动画（缩略图帧条、洋葱皮、播放）、
## 多工具（铅笔/橡皮/油漆桶/直线/矩形/椭圆/渐变/取色/矩形选区/移动/抓手）、复制粘贴与变换、
## 双轴镜像、撤销/重做、整数倍最近邻导出与精灵表。全部为本项目独立实现。
## 左侧一栏（色卡方块 + 工具，最下端撤销 / 重做）、右侧常驻栏（预设与色板维护 / 笔刷 / 图层 / 图集 / 文件）；导出只有一个入口。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const PixelCanvas = preload("res://addons/tablet_forge_art/ui/pixel_canvas.gd")

signal notify(text: String)
signal fullscreen_requested(on: bool)

const SIZE_PRESETS := [16, 32, 64, 128, 256]
const EXPORT_SCALES := [1, 4, 8]
## 绘制工具的自绘图标（画板左侧只显示图标，不显示文字）
const TOOL_ICONS := {"pen": "pen", "eraser": "eraser", "fill": "bucket", "line": "line", "rect": "rect",
	"ellipse": "ellipse", "gradient": "gradient", "picker": "picker", "select": "select",
	"move": "move", "hand": "hand"}

const RASTER_TOOLS := [["pen", "铅笔", "B"], ["eraser", "橡皮", "E"], ["fill", "填充", "G"], ["line", "直线", "L"], ["rect", "矩形", "R"], ["ellipse", "椭圆", "O"], ["gradient", "渐变", "T"], ["picker", "取色", "I"], ["select", "选区", "S"], ["move", "移动", "V"], ["hand", "抓手", "H"]]
## 色卡相对界面默认缩放再减小的量（默认 1.5 → 色卡实际 1.2）；工具栏仍按全局缩放。
const PAL_SCALE_MINUS := 0.3

const LEGACY_TOOLS := ["pen", "eraser", "fill", "line", "rect", "ellipse", "picker", "hand"]
## 右侧常驻栏目（全部展开，不折叠、不弹窗）。
const PX_SECTIONS := [["color", "颜色"], ["tool", "工具"], ["layer", "图层"], ["atlas", "图集"], ["file", "文件"]]

var app
var pixel_root: VBoxContainer

# ---- 像素画 ----
var px_path_edit: LineEdit
var px_export_opt: OptionButton
var px_brush_slider: HSlider
var px_brush_lbl: Label
var px_size_slider: HSlider
var px_size_lbl: Label
var px_drawer_bodies: Dictionary = {}
var px_sidebar: PanelContainer
## 左侧工具轨：只有一栏绘制工具（色板已移到右侧「颜色」栏方形排开）。
var px_tool_rail: VBoxContainer
var px_tool_rail_wrap: PanelContainer
## 左栏最下端的撤销 / 重做（固定，不跟工具一起滚动）
var px_history_foot: VBoxContainer
var px_grid_btn: Button
var px_fill_btn: Button
var px_sym_btn: Button
var px_sym_y_btn: Button
var _size_before_drag: int = 64
var _palette_last_w: float = -1.0
var _palette_last_n: int = -1
var _palette_last_mul: float = -1.0
var px_zoom_bar: PanelContainer
## 画布下方的「选区与变换」条：只有存在选区（或正在用选区 / 移动工具）时才显示。
var px_sel_bar: PanelContainer
var px_sel_flow: HFlowContainer

var px_canvas
var px_status: Label
var px_hover: Label
## 右侧「颜色」栏里的色卡网格：4 列方形色块，随栏宽排开，不再是竖排滑动条。
var px_palette_row: GridContainer
var px_color: Color = Color("#F4F4F5")
var px_tool_btns: Dictionary = {}
var px_layer_list: VBoxContainer
var px_layer_count_lbl: Label
var px_layer_scroll: ScrollContainer
var px_layer_opacity: HSlider
var px_layer_opacity_lbl: Label
var px_frame_scroll: ScrollContainer
var _restoring: bool = false
var px_frames_flow: HBoxContainer
var px_frame_move_grp: HBoxContainer
var px_del_frame_btn: Button
var _px_cancel_sel_btn: Button
var _px_delete_sel_btn: Button
var px_zoom_label: Label
var px_undo_btn: Button
var px_redo_btn: Button
var px_blend_opt: OptionButton
var px_preset_opt: OptionButton
var px_sheet_mode_opt: OptionButton
var export_dialog: FileDialog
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
	add_child(pixel_root)
	_build_pixel_editor()
	_restore_state()
	_on_art_resized()
	UIKit.auto_scale(self)
	UIKit.apply_tree(self)
	UIKit.refresh_font(self)
	if app != null and not app.ui_scale_changed.is_connected(_on_app_ui_scale_changed):
		app.ui_scale_changed.connect(_on_app_ui_scale_changed)
	if app != null and not app.ui_font_changed.is_connected(_on_app_ui_font_changed):
		app.ui_font_changed.connect(_on_app_ui_font_changed)


## 视图离开场景树（关闭工程 / 插件卸载）时把还没写盘的画布状态立即落盘。
func _exit_tree() -> void:
	_flush_pixel_state()


func _on_art_resized() -> void:
	_rail_resized()
	_layout_palette()


func _rail_resized() -> void:
	# 窄屏/平板横屏下压缩侧栏而不是把画布挤到 128px；五栏仍全部展开可滚动。
	if px_sidebar == null or not is_instance_valid(px_sidebar):
		return
	# `_cms_base` 永远存未缩放的设计值，实际宽度 = 设计值 × 界面缩放（默认 2 倍基准）。
	# 直接把算出来的像素宽写进 meta，会被 UIKit.apply_tree 再乘一次缩放，侧栏就越改越窄、内容裁切。
	var mul: float = UIKit.ui_scale
	var design: float = clampf(size.x * 0.30 / mul, 216.0, 300.0)
	var w: float = round(design * mul)
	var cms: Vector2 = px_sidebar.custom_minimum_size
	if absf(cms.x - w) < 1.0:
		return
	var base: Vector2 = px_sidebar.get_meta("_cms_base") if px_sidebar.has_meta("_cms_base") else cms
	base.x = design
	px_sidebar.set_meta("_cms_base", base)
	px_sidebar.custom_minimum_size = Vector2(w, round(base.y * mul))


func _on_app_ui_scale_changed() -> void:
	UIKit.apply_tree(self)
	_layout_palette()


## 色卡：**横向一排铺开**（有几个色就几列，不换行堆叠），并且比界面默认再小 0.3。
## 块径按右侧栏当前宽度反算，撑满一整行；缩放系数记在色卡节点的缩放组上，
## 之后重建色板 / 新增颜色都沿用同一系数。
func _layout_palette() -> void:
	if px_palette_row == null or not is_instance_valid(px_palette_row):
		return
	var n: int = 8
	if px_canvas != null:
		n = clampi(px_canvas.palette.size(), 1, 12)
	var mul: float = clampf(UIKit.ui_scale - PAL_SCALE_MINUS, 0.7, 4.0)
	var side_real: float = float(px_sidebar.size.x) if (px_sidebar != null and float(px_sidebar.size.x) > 60.0) else 0.0
	if side_real <= 0.0:
		# 还没完成首次布局：按右侧栏的设计宽度估算，等 px_sidebar 尺寸就绪后 resized 会再算一次
		side_real = round(clampf(size.x * 0.30 / UIKit.ui_scale, 216.0, 300.0) * UIKit.ui_scale)
	if absf(side_real - _palette_last_w) < 0.5 and px_palette_row.get_child_count() == _palette_last_n and absf(mul - _palette_last_mul) < 0.01:
		return
	_palette_last_w = side_real
	_palette_last_mul = mul
	_palette_last_n = px_palette_row.get_child_count()
	var inner: float = maxf(60.0, side_real - 2.0 * 12.0 * UIKit.ui_scale)
	var gap: float = 4.0
	var chip: float = clampf((inner / mul - gap * float(maxi(n - 1, 0))) / float(n), 16.0, 30.0)
	px_palette_row.columns = n
	px_palette_row.set_meta("_const_base", {"h_separation": int(gap), "v_separation": int(gap)})
	var row_base := Vector2(round(chip * float(n) + gap * float(n - 1)), round(chip))
	px_palette_row.set_meta("_cms_base", row_base)
	for ch in px_palette_row.get_children():
		var c := ch as Control
		if c == null:
			continue
		var cs := Vector2(round(chip), round(chip))
		c.set_meta("_cms_base", cs)
		c.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UIKit.apply_tree(px_palette_row, mul)


func _on_app_ui_font_changed() -> void:
	UIKit.refresh_font(self)


func _shortcut_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			# Ctrl/Cmd + S = 直接保存到当前路径（不弹框）；换路径用顶栏「导出」
			if k.keycode == KEY_S and (k.ctrl_pressed or k.meta_pressed):
				_pixel_save()
				get_viewport().set_input_as_handled()
				return
			if k.keycode == KEY_ESCAPE and is_fullscreen:
				fullscreen_requested.emit(false)
				get_viewport().set_input_as_handled()
				return


func _build_top() -> void:
	var row := UIKit.hbox(6)
	row.custom_minimum_size = Vector2(0, 44)
	var title := UIKit.label("画板", 16, UIKit.TEXT)
	row.add_child(title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	var save_b := UIKit.button("导出", "primary", true)
	UIKit.set_button_icon(save_b, "export", UIKit.ON_ACCENT, 15)
	save_b.custom_minimum_size = Vector2(80, 40)
	save_b.tooltip_text = "导出 PNG（可选任意路径）"
	save_b.pressed.connect(_open_export_dialog)
	row.add_child(save_b)
	var send_b := UIKit.button("发送给 AI", "primary", true)
	UIKit.set_button_icon(send_b, "send", UIKit.ON_ACCENT, 15)
	send_b.custom_minimum_size = Vector2(92, 40)
	send_b.tooltip_text = "发送当前画板给 AI"
	send_b.pressed.connect(_open_send_popup)
	row.add_child(send_b)
	fs_btn = UIKit.button("全屏", "secondary", true)
	UIKit.set_button_icon(fs_btn, "fit")
	fs_btn.custom_minimum_size = Vector2(70, 40)
	fs_btn.pressed.connect(func(): fullscreen_requested.emit(not is_fullscreen))
	row.add_child(fs_btn)
	add_child(row)


func set_fullscreen_state(on: bool) -> void:
	is_fullscreen = on
	if fs_btn != null and is_instance_valid(fs_btn):
		fs_btn.text = "退出全屏" if on else "全屏"
		UIKit.set_button_icon(fs_btn, "fit")


## radius_px < 0 时按 size/2 取圆点（旧的窄色板形态）；>= 0 时是方形色块（右侧「颜色」栏用）。
func _color_dot(col: Color, selected: bool, cb: Callable, size_px: int = 42, radius_px: int = -1) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(size_px, size_px)
	b.set_meta("_no_compact", true)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var rad: int = int(size_px / 2.0) if radius_px < 0 else radius_px
	var border: Color = UIKit.TEXT if selected else Color(1, 1, 1, 0.14)
	b.add_theme_stylebox_override("normal", UIKit.style(col, rad, border, 2 if selected else 1, Vector4(0, 0, 0, 0)))
	b.add_theme_stylebox_override("hover", UIKit.style(col.lightened(0.12), rad, UIKit.TEXT, 2, Vector4(0, 0, 0, 0)))
	b.add_theme_stylebox_override("pressed", UIKit.style(col.darkened(0.1), rad, UIKit.TEXT, 2, Vector4(0, 0, 0, 0)))
	b.pressed.connect(cb)
	return b


# ===========================================================================
# 像素画工作室
# ===========================================================================



func _build_pixel_editor() -> void:
	# 画布 + 右侧常驻栏目：工具 / 颜色 / 图层 / 动画 / 文件全部展开可见，不折叠不弹窗。
	var row := UIKit.hbox(8)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pixel_root.add_child(row)

	# 左侧这一栏**只放工具图标**：自绘图标、不用文字、不做可滚动的工具栏（一屏铺得下）。
	# 色卡回到右侧栏「颜色」里方形排开；撤销 / 重做钉在左栏**最下端**（不抢第一个工具位）。
	# 工具按全局缩放；只有色卡单独小 0.3（见 _layout_palette）。
	var rail_panel := PanelContainer.new()
	rail_panel.name = "ArtToolRail"
	px_tool_rail_wrap = rail_panel
	rail_panel.add_theme_stylebox_override("panel", UIKit.style(UIKit.CARD, 10, UIKit.BORDER, 1, Vector4(6, 6, 6, 6)))
	rail_panel.custom_minimum_size = Vector2(104, 0)
	rail_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var rail_col := UIKit.vbox(4)
	rail_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rail_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rail_panel.add_child(rail_col)
	px_tool_rail = UIKit.vbox(4)
	px_tool_rail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_tool_rail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rail_col.add_child(px_tool_rail)
	px_history_foot = UIKit.vbox(4)
	px_history_foot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_history_foot.add_child(UIKit.hline())
	var foot_row := GridContainer.new()
	foot_row.columns = 2
	foot_row.add_theme_constant_override("h_separation", 4)
	foot_row.add_theme_constant_override("v_separation", 4)
	foot_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_undo_btn = _icon_btn("undo", "撤销（Ctrl/Cmd + Z）", func(): px_canvas.undo())
	foot_row.add_child(px_undo_btn)
	px_redo_btn = _icon_btn("redo", "重做（Ctrl/Cmd + Shift + Z）", func(): px_canvas.redo())
	foot_row.add_child(px_redo_btn)
	px_grid_btn = _icon_toggle("grid", "像素网格", bool(_art_cfg("grid", true)), func(on: bool): px_canvas.set_grid_visible(on))
	foot_row.add_child(px_grid_btn)
	px_fill_btn = _icon_toggle("bucket", "形状填充（矩形 / 椭圆画实心）", bool(_art_cfg("fill", false)), func(on: bool): px_canvas.fill_shapes = on)
	foot_row.add_child(px_fill_btn)
	px_sym_btn = _icon_toggle("mirror_h", "左右镜像绘制", bool(_art_cfg("mirror_x", false)), func(on: bool): px_canvas.set_symmetry_x(on))
	foot_row.add_child(px_sym_btn)
	px_sym_y_btn = _icon_toggle("mirror_v", "上下镜像绘制", bool(_art_cfg("mirror_y", false)), func(on: bool): px_canvas.set_symmetry_y(on))
	foot_row.add_child(px_sym_y_btn)
	px_history_foot.add_child(foot_row)
	rail_col.add_child(px_history_foot)
	row.add_child(rail_panel)

	var center := UIKit.vbox(0)
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(center)

	var canvas_wrap := Control.new()
	canvas_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas_wrap.custom_minimum_size = Vector2(260, 200)
	canvas_wrap.clip_contents = true
	center.add_child(canvas_wrap)
	px_canvas = PixelCanvas.new(64, 64)
	px_canvas.bg_color = Color("#0B0C10")
	px_canvas.set_color(px_color)
	canvas_wrap.add_child(px_canvas)
	px_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 缩放控件独立在画布右下角（不占右侧栏目）
	_build_zoom_overlay(canvas_wrap)
	px_canvas.changed.connect(_on_px_changed)
	px_canvas.stroke_ended.connect(_on_px_stroke_ended)
	px_canvas.color_picked.connect(_on_px_color_picked)
	px_canvas.cursor_info.connect(func(t): px_hover.text = t)
	px_canvas.frames_changed.connect(_on_frames_changed)
	px_canvas.layers_changed.connect(_on_layers_changed)
	px_canvas.view_changed.connect(_update_zoom_label)
	px_canvas.selection_changed.connect(_on_selection_changed)
	_build_selection_bar(center)
	px_status = UIKit.label("", 11, UIKit.FAINT, true)
	px_status.clip_text = true
	px_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_hover = UIKit.label("", 11, UIKit.FAINT)
	var status_row := UIKit.hbox(8)
	status_row.add_child(px_status)
	status_row.add_child(px_hover)
	center.add_child(status_row)

	_build_px_drawers()
	row.add_child(px_sidebar)
	_rebuild_px_palette()
	_select_tool("pen")
	if not app.data_changed.is_connected(_on_data_changed):
		app.data_changed.connect(_on_data_changed)
	apply_art_settings()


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
	minus.custom_minimum_size = Vector2(36, 34)
	box.add_child(minus)
	box.add_child(sl)
	var plus := _mini_btn("＋", func(): sl.value = clampf(sl.value + step_v, sl.min_value, sl.max_value))
	plus.custom_minimum_size = Vector2(36, 34)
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
	px_sidebar.custom_minimum_size = Vector2(268, 0)
	px_sidebar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	px_sidebar.add_child(scroll)
	var root := UIKit.vbox(6)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(root)
	for item in PX_SECTIONS:
		var key := str(item[0])
		if key != str(PX_SECTIONS[0][0]):
			root.add_child(UIKit.hline())
		var body := UIKit.vbox(5)
		body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		root.add_child(body)
		px_drawer_bodies[key] = body

	_build_drawer_tool(px_drawer_bodies["tool"])
	_build_drawer_color(px_drawer_bodies["color"])
	_build_drawer_layer(px_drawer_bodies["layer"])
	_build_drawer_atlas(px_drawer_bodies["atlas"])
	_build_drawer_file(px_drawer_bodies["file"])
	_compact_controls(px_sidebar)
	if not px_sidebar.resized.is_connected(_layout_palette):
		px_sidebar.resized.connect(_layout_palette)
	if px_tool_rail_wrap != null:
		_compact_controls(px_tool_rail_wrap)


func _drawer_header(body: VBoxContainer, title: String) -> void:
	body.add_child(UIKit.label(title, 12, UIKit.TEXT, true))


## 平板端紧凑摆放：统一压缩侧栏内按钮/勾选/滑块的高度，一屏容纳更多控件。
func _compact_controls(n: Node) -> void:
	if n is Button or n is CheckBox or n is OptionButton:
		var c := n as Control
		var ms: Vector2 = c.custom_minimum_size
		# 色卡等方块控件带 _no_compact：保持正方形，不按按钮统一压到 32 高。
		if ms.y >= 38.0 and not c.has_meta("_no_compact"):
			var compact := Vector2(ms.x, 32)
			c.custom_minimum_size = compact
			# 同步 UIKit 记录的基准，否则用户改界面大小后会被还原成 42/44 高。
			c.set_meta("_cms_base", compact)
	elif n is HSlider:
		var c := n as Control
		var ms: Vector2 = c.custom_minimum_size
		if ms.y >= 34.0 and not c.has_meta("_no_compact"):
			var compact := Vector2(ms.x, 24)
			c.custom_minimum_size = compact
			c.set_meta("_cms_base", compact)
	for ch in n.get_children():
		_compact_controls(ch)


func _build_drawer_tool(body: VBoxContainer) -> void:
	# 左侧只放工具图标：2 列 ×（11 个工具）网格，一屏铺满不用滚动；文字只留在 tooltip 里。
	var rail_box: VBoxContainer = px_tool_rail if px_tool_rail != null else body
	var tool_grid := GridContainer.new()
	tool_grid.name = "ArtToolGrid"
	tool_grid.columns = 2
	tool_grid.add_theme_constant_override("h_separation", 4)
	tool_grid.add_theme_constant_override("v_separation", 4)
	tool_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for item in RASTER_TOOLS:
		var tname: String = item[0]
		var b := _icon_btn(TOOL_ICONS.get(tname, tname), "%s（快捷键 %s）" % [str(item[1]), str(item[2])], _select_tool.bind(tname))
		b.custom_minimum_size = Vector2(44, 40)
		b.set_meta("_no_compact", true)
		if str(b.get_meta("_pf_text", "")) == "":
			b.set_meta("_pf_text", str(item[1]))
		UIKit.set_tab_inactive(b)
		tool_grid.add_child(b)
		px_tool_btns[tname] = b
	rail_box.add_child(tool_grid)

	# 工具图标与开关都在左栏；这里只剩笔刷大小
	_drawer_header(body, "笔刷与画布")
	px_brush_lbl = UIKit.label("1 px", 13, UIKit.MUTED)
	body.add_child(px_brush_lbl)
	px_brush_slider = _drawer_slider(1, 16, 1, 1, px_brush_lbl, _on_px_brush_changed)
	body.add_child(_slider_row(px_brush_slider, 1.0))

	# 像素网格 / 形状填充 / 上下左右镜像已改成左栏的图标开关（并且记住上次的值）

	# 「选区与变换」不在右侧栏常驻：变换只在有选区时才有效，因此整条移到画布下方，出现选区才显示。
	_fill_selection_bar()





## 画布下方的选区条容器（默认隐藏）。
func _build_selection_bar(parent: Control) -> void:
	px_sel_bar = PanelContainer.new()
	px_sel_bar.name = "ArtSelBar"
	px_sel_bar.visible = false
	px_sel_bar.add_theme_stylebox_override("panel", UIKit.style(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(12, 8, 12, 8)))
	px_sel_flow = UIKit.flow(6, 6)
	px_sel_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_sel_bar.add_child(px_sel_flow)
	parent.add_child(px_sel_bar)


## 选区与变换按钮：只有在画布上存在选区（或正用选区 / 移动工具）时才随条显示。
func _fill_selection_bar() -> void:
	if px_sel_flow == null:
		return
	px_sel_flow.add_child(UIKit.label("选区与变换", 12, UIKit.MUTED))
	px_sel_flow.add_child(_small_action("全选", func(): px_canvas.select_all()))
	_px_cancel_sel_btn = _small_action("取消选区", func(): px_canvas.clear_selection())
	_px_cancel_sel_btn.visible = false
	px_sel_flow.add_child(_px_cancel_sel_btn)
	px_sel_flow.add_child(_small_action("复制", func(): _px_clip("copy")))
	px_sel_flow.add_child(_small_action("剪切", func(): _px_clip("cut")))
	px_sel_flow.add_child(_small_action("粘贴", func(): _px_clip("paste")))
	_px_delete_sel_btn = _small_action("删除", func(): _px_delete_sel())
	_px_delete_sel_btn.visible = false
	px_sel_flow.add_child(_px_delete_sel_btn)
	px_sel_flow.add_child(_small_action("水平翻转", func(): px_canvas.flip_h()))
	px_sel_flow.add_child(_small_action("垂直翻转", func(): px_canvas.flip_v()))
	px_sel_flow.add_child(_small_action("旋转 90°", func(): px_canvas.rotate90_cw()))


func _update_sel_bar() -> void:
	if px_sel_bar == null or not is_instance_valid(px_sel_bar):
		return
	var hs: bool = px_canvas != null and px_canvas.has_selection()
	px_sel_bar.visible = hs or _active_tool == "select"


func _build_drawer_color(body: VBoxContainer) -> void:
	# 色卡在右侧栏顶部横向一排铺开（列数由 _layout_palette 按栏宽算，4–12 个方块一排），单独比默认小 0.3；左栏只有工具图标。平板端不设主 / 副颜色。
	px_palette_row = GridContainer.new()
	px_palette_row.name = "ArtPalette"
	px_palette_row.columns = 8
	px_palette_row.add_theme_constant_override("h_separation", 6)
	px_palette_row.add_theme_constant_override("v_separation", 6)
	px_palette_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(px_palette_row)

	px_preset_opt = UIKit.option_button()
	px_preset_opt.custom_minimum_size = Vector2(0, 34)
	px_preset_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for pn in PixelCanvas.PRESET_ORDER:
		px_preset_opt.add_item(str(pn))
	px_preset_opt.select(0)
	px_preset_opt.item_selected.connect(_on_preset_selected)
	body.add_child(px_preset_opt)

	var pal_btns := UIKit.flow(4, 4)
	pal_btns.add_child(_icon_btn("plus", "把当前画笔色加入色板", _palette_add, 40))
	pal_btns.add_child(_icon_btn("minus", "移除当前画笔所在的色块", _palette_remove, 40))
	pal_btns.add_child(_icon_btn("close", "按预设重置色板", _palette_reset, 40))
	body.add_child(pal_btns)


func _build_drawer_layer(body: VBoxContainer) -> void:
	# 图层节不再重复画「图层」大标题：下面的图层计数标签本身就带图层名，省一行空间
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










## 设置页（设置 → 画板）与左栏图标开关共用 config.art：任一侧改动都会重新应用到画布。
func _on_data_changed(kind: String) -> void:
	if kind == "art":
		apply_art_settings()


func apply_art_settings() -> void:
	if app == null or px_canvas == null:
		return
	var g: bool = bool(_art_cfg("grid", true))
	px_canvas.set_grid_visible(g)
	_set_toggle(px_grid_btn, g)
	var f: bool = bool(_art_cfg("fill", false))
	px_canvas.fill_shapes = f
	_set_toggle(px_fill_btn, f)
	var mx: bool = bool(_art_cfg("mirror_x", false))
	px_canvas.set_symmetry_x(mx)
	_set_toggle(px_sym_btn, mx)
	var my: bool = bool(_art_cfg("mirror_y", false))
	px_canvas.set_symmetry_y(my)
	_set_toggle(px_sym_y_btn, my)
	if px_export_opt != null and px_export_opt.item_count > 0:
		px_export_opt.select(clampi(int(_art_cfg("export_idx", px_export_opt.selected)), 0, px_export_opt.item_count - 1))
	if px_sheet_mode_opt != null and px_sheet_mode_opt.item_count > 0:
		px_sheet_mode_opt.select(clampi(int(_art_cfg("sheet_mode", px_sheet_mode_opt.selected)), 0, px_sheet_mode_opt.item_count - 1))
	if px_path_edit != null:
		var path := str(_art_cfg("path", "")).strip_edges()
		if px_path_edit.text.strip_edges() != path:
			px_path_edit.text = path


func _set_toggle(b: Button, on: bool) -> void:
	if b == null or not is_instance_valid(b):
		return
	b.set_meta("_on", on)
	if on:
		UIKit.set_tab_active(b)
	else:
		UIKit.set_tab_inactive(b)


## 需要一个导出路径但当前为空：提示并要求指定（不猜默认值）。
func _export_as_path_required() -> void:
	notify.emit("还没有导出路径：请在右侧「路径」填写，或在弹出窗口里选择保存位置")
	_open_export_dialog()


## 画板开关（像素网格 / 形状填充 / 镜像）持久在 config 的 art 段，设置页与画板共用；
## 读不到时沿用当前画布状态，不额外塞默认机制。
func _on_path_text_changed(t: String) -> void:
	if _restoring:
		return
	var clean := t.strip_edges()
	if clean == str(_art_cfg("path", "")):
		return
	_set_art_cfg("path", clean)


func _art_cfg(key: String, fallback):
	var seg = app.config_store.config.get("art", {})
	if typeof(seg) != TYPE_DICTIONARY:
		return fallback
	return seg.get(key, fallback)


func _set_art_cfg(key: String, value) -> void:
	var seg = app.config_store.config.get("art", {})
	if typeof(seg) != TYPE_DICTIONARY:
		seg = {}
	seg[key] = value
	app.config_store.config["art"] = seg
	app.save_config()
	app.data_changed.emit("art")


func alias_to_art_key(alias: String) -> String:
	match alias:
		"grid": return "grid"
		"bucket": return "fill"
		"mirror_h": return "mirror_x"
		"mirror_v": return "mirror_y"
	return ""


## 图标开关按钮：按下切换高亮，cb 收到新开关值，并把开关写进 config.art
func _icon_toggle(alias: String, tip: String, on: bool, cb: Callable) -> Button:
	var b := _icon_btn(alias, tip, Callable())
	b.set_meta("_on", on)
	b.set_meta("_pf_icon", alias)
	if on:
		UIKit.set_tab_active(b)
	else:
		UIKit.set_tab_inactive(b)
	b.pressed.connect(func():
		var next: bool = not bool(b.get_meta("_on", false))
		b.set_meta("_on", next)
		if next:
			UIKit.set_tab_active(b)
		else:
			UIKit.set_tab_inactive(b)
		if cb.is_valid():
			cb.call(next)
		var k := alias_to_art_key(alias)
		if k != "":
			_set_art_cfg(k, next)
		_save_pixel_state())
	return b


## 纯图标按钮：自绘图形 + tooltip，不用文字；尺寸记设计值交给界面缩放。
func _icon_btn(alias: String, tip: String, cb: Callable, w: int = 0, h: int = 40) -> Button:
	var b := UIKit.button("", "secondary", true)
	b.custom_minimum_size = Vector2(w if w > 0 else 40, h)
	b.set_meta("_no_compact", true)
	# 兜底：图标纹理万一画不出来（老引擎 / 空 shape），退回显示文字
	b.set_meta("_pf_text", tip.split("（")[0].split("(")[0].strip_edges())
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if tip != "":
		b.tooltip_text = tip
	UIKit.set_button_icon(b, alias)
	if cb.is_valid():
		b.pressed.connect(cb)
	return b


## 画布右下角的缩放悬浮条（适应 / － / 比例 / ＋）：独立在右下角，不占右侧栏目。
## 位置只钉住右下角，尺寸交给 custom_minimum_size × 界面缩放（apply_tree 负责放大），
## 否则 2 倍基准下按钮会撑破固定的 offset 框，文字被切。
func _build_zoom_overlay(wrap: Control) -> void:
	var zoom_bar := PanelContainer.new()
	zoom_bar.name = "ArtZoomBar"
	px_zoom_bar = zoom_bar
	zoom_bar.add_theme_stylebox_override("panel", UIKit.style(Color(0.05, 0.06, 0.08, 0.86), 10, UIKit.BORDER, 1, Vector4(6, 4, 6, 4)))
	zoom_bar.anchor_left = 1.0
	zoom_bar.anchor_right = 1.0
	zoom_bar.anchor_top = 1.0
	zoom_bar.anchor_bottom = 1.0
	zoom_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	zoom_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_layout_zoom_overlay()
	wrap.add_child(zoom_bar)
	var zoom_row := UIKit.hbox(4)
	zoom_bar.add_child(zoom_row)
	var fit_b := _small_action("适应", func(): px_canvas.zoom_to_fit(), "适应窗口（快捷键 0）")
	fit_b.custom_minimum_size = Vector2(0, 30)
	fit_b.set_meta("_cms_base", Vector2(0, 30))
	zoom_row.add_child(fit_b)
	var out_b := _small_action("－", func(): px_canvas.zoom_out(), "缩小")
	out_b.custom_minimum_size = Vector2(34, 30)
	out_b.set_meta("_cms_base", Vector2(34, 30))
	zoom_row.add_child(out_b)
	px_zoom_label = UIKit.label("100%", 12, UIKit.MUTED)
	px_zoom_label.custom_minimum_size = Vector2(52, 30)
	px_zoom_label.set_meta("_cms_base", Vector2(52, 30))
	px_zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	px_zoom_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	px_zoom_label.clip_text = true
	zoom_row.add_child(px_zoom_label)
	var in_b := _small_action("＋", func(): px_canvas.zoom_in(), "放大")
	in_b.custom_minimum_size = Vector2(34, 30)
	in_b.set_meta("_cms_base", Vector2(34, 30))
	zoom_row.add_child(in_b)


## 缩放条的钉边距离与最小尺寸：一律写「设计值」，实际尺寸由 UIKit.apply_tree 按界面缩放放大
## （offset_* 与 custom_minimum_size 的基准会被记进 _ofs_base / _cms_base，改大小时整体重算）。
func _layout_zoom_overlay() -> void:
	if px_zoom_bar == null or not is_instance_valid(px_zoom_bar):
		return
	px_zoom_bar.offset_right = -10.0
	px_zoom_bar.offset_bottom = -10.0
	px_zoom_bar.offset_left = -10.0
	px_zoom_bar.offset_top = -10.0
	var base := Vector2(200, 44)
	px_zoom_bar.set_meta("_cms_base", base)
	px_zoom_bar.set_meta("_ofs_base", Vector4(-10.0, -10.0, -10.0, -10.0))
	px_zoom_bar.custom_minimum_size = Vector2(round(base.x * UIKit.ui_scale), round(base.y * UIKit.ui_scale))


## 「图集」栏目：和动画帧一样管理图块列表，但用途是拼图集并导出，不含播放 / 帧率 / 洋葱皮。
func _build_drawer_atlas(body: VBoxContainer) -> void:
	_drawer_header(body, "图集制作")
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
	frame_btns.add_child(_small_action("＋复制", func(): _on_add_frame(true), "复制图块"))
	frame_btns.add_child(_small_action("＋空白", func(): _on_add_frame(false), "空白图块"))
	px_del_frame_btn = _small_action("删帧", func(): _on_delete_frame(), "删除图块")
	px_del_frame_btn.visible = false
	frame_btns.add_child(px_del_frame_btn)
	body.add_child(frame_btns)

	var opt_row := UIKit.hbox(6)
	px_sheet_mode_opt = UIKit.option_button()
	px_sheet_mode_opt.custom_minimum_size = Vector2(0, 42)
	px_sheet_mode_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_sheet_mode_opt.add_item("横排")
	px_sheet_mode_opt.add_item("方阵")
	px_sheet_mode_opt.select(0)
	px_sheet_mode_opt.tooltip_text = "图集排版"
	px_sheet_mode_opt.item_selected.connect(func(i: int):
		_set_art_cfg("sheet_mode", i)
		_save_pixel_state())
	opt_row.add_child(px_sheet_mode_opt)
	body.add_child(opt_row)

	# 图集不单独放导出按钮：顶栏「导出」多帧时按当前排版拼版输出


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
	_drawer_header(body, "路径")
	# 导出路径默认为空：不预设文件名，避免忘了改就和上一次 / AI 给的写到一起
	px_path_edit = UIKit.line_edit("导出路径（留空 = 每次导出时选择）")
	px_path_edit.text = str(_art_cfg("path", ""))
	px_path_edit.custom_minimum_size = Vector2(0, 42)
	px_path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	px_path_edit.text_changed.connect(_on_path_text_changed)
	body.add_child(px_path_edit)

	var file_btns := UIKit.flow(6, 6)
	var open_b := UIKit.button("打开", "secondary", true)
	UIKit.set_button_icon(open_b, "folder")
	open_b.pressed.connect(_pixel_open)
	file_btns.add_child(open_b)
	body.add_child(file_btns)

	var opt_row := UIKit.hbox(6)
	px_export_opt = UIKit.option_button()
	px_export_opt.custom_minimum_size = Vector2(0, 42)
	px_export_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for s2 in EXPORT_SCALES:
		px_export_opt.add_item("×%d" % s2)
		px_export_opt.set_item_metadata(px_export_opt.item_count - 1, s2)
	px_export_opt.select(0)
	px_export_opt.item_selected.connect(func(i: int):
		_set_art_cfg("export_idx", i)
		_save_pixel_state())
	opt_row.add_child(px_export_opt)
	body.add_child(opt_row)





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
	if px_canvas.move_frame(px_canvas.current_frame, delta):
		px_status.text = "图块移到第 %d 位" % (px_canvas.current_frame + 1)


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
	# 形状填充开关在左栏图标上；切到用不上的工具时淡化提示（不隐藏，位置固定更好点）
	if px_fill_btn != null and is_instance_valid(px_fill_btn):
		px_fill_btn.modulate = Color(1, 1, 1, 1) if tname in ["rect", "ellipse", "line"] else Color(1, 1, 1, 0.55)
	for k in px_tool_btns.keys():
		if str(k) == tname:
			UIKit.set_tab_active(px_tool_btns[k])
		else:
			UIKit.set_tab_inactive(px_tool_btns[k])
	_update_sel_bar()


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
		# 方形色块：44×44 基准 + 横向填满网格列，右侧栏里整片排开（高亮描边 = 当前颜色）
		var dot := _color_dot(col, col.to_rgba32() == px_color.to_rgba32(), _pick_px_color.bind(col), 30, 6)
		dot.set_meta("_no_compact", true)
		dot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dot.tooltip_text = col.to_html(false)
		px_palette_row.add_child(dot)
	_layout_palette()


func _pick_px_color(c: Color) -> void:
	px_color = c
	if px_canvas != null:
		px_canvas.set_color(c)
		if px_canvas.tool == "picker":
			_select_tool("pen")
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
		th_holder.tooltip_text = "选中图层"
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
		nb.tooltip_text = "双击重命名"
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
		b.tooltip_text = "%d" % (i + 1)
		b.pressed.connect(_on_frame_pressed.bind(i))
		px_frames_flow.add_child(b)
	var multi: bool = n > 1
	if px_frame_move_grp != null and is_instance_valid(px_frame_move_grp):
		px_frame_move_grp.visible = multi
	if px_del_frame_btn != null and is_instance_valid(px_del_frame_btn):
		px_del_frame_btn.visible = multi


func _on_frame_pressed(idx: int) -> void:
	px_canvas.set_frame_index(idx)


func _on_add_frame(duplicate_current: bool) -> void:
	px_canvas.add_frame(duplicate_current)


func _on_delete_frame() -> void:
	if px_canvas.frame_count() <= 1:
		notify.emit("至少保留一个图块")
		return
	px_canvas.delete_frame()


func _on_selection_changed() -> void:
	if px_canvas == null or px_status == null:
		return
	var hs: bool = px_canvas.has_selection()
	_update_sel_bar()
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
		px_zoom_label.tooltip_text = "适应窗口"
	else:
		px_zoom_label.text = "%d%%" % int(round(px_canvas.zoom_level() * 100.0))
		px_zoom_label.tooltip_text = "当前缩放"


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
	open_image(raw)


func _pixel_save() -> void:
	var raw := px_path_edit.text.strip_edges()
	if raw == "":
		# 没有路径就要求指定，绝不自动编一个默认文件
		_export_as_path_required()
		return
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


## 状态落盘做了「合并 + 延后」：serialize_state 会把每个图层每一帧的原始位图 base64 化，
## 96×96 × 多图层多帧时一次就是 MB 级的字符串 + 写文件，画一笔就同步写会直接掉帧。
## 所以这里只在停手之后写一次；性能受限（无显卡）设备把窗口拉长到 2.2 秒。
var _state_gen: int = 0


func _save_pixel_state() -> void:
	if _restoring or px_canvas == null or not is_inside_tree():
		return
	_state_gen += 1
	var my: int = _state_gen
	var wait: float = 2.2 if UIKit.perf_low else 0.7
	await get_tree().create_timer(wait).timeout
	if my != _state_gen or not is_instance_valid(self):
		return
	_write_pixel_state()


## 立即落盘（切后台 / 退出 / 导出前后调用）
func _flush_pixel_state() -> void:
	_state_gen += 1
	_write_pixel_state()


func _write_pixel_state() -> void:
	if _restoring or px_canvas == null:
		return
	var state: Dictionary = px_canvas.serialize_state()
	state["path"] = px_path_edit.text.strip_edges() if px_path_edit != null else ""
	state["export_idx"] = maxi(px_export_opt.selected, 0) if px_export_opt != null else 0
	state["sheet_mode"] = maxi(px_sheet_mode_opt.selected, 0) if px_sheet_mode_opt != null else 0
	Util.write_json(app.data_path("boards/pixel_canvas.json"), state)


func _on_px_changed() -> void:
	_sync_history_btns()
	_save_pixel_state()


## 把全部图块按「图集排版」拼成一张 PNG 写到 path_raw（res:// 或绝对路径）。
func _export_sheet_to(path_raw: String) -> Dictionary:
	if px_canvas == null:
		return {"ok": false, "error": "画布未就绪"}
	var sheet_raw := path_raw.strip_edges()
	if sheet_raw == "":
		return {"ok": false, "error": "图集路径为空：请填写路径或用顶栏「导出」指定"}
	if sheet_raw.get_extension().to_lower() != "png":
		sheet_raw += ".png"
	var abs_path := _abs_of(sheet_raw)
	var parent := abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var scale_f: int = int(px_export_opt.get_item_metadata(maxi(px_export_opt.selected, 0))) if px_export_opt != null else 1
	var cols: int = 0
	if px_sheet_mode_opt != null and px_sheet_mode_opt.selected == 1:
		cols = int(ceil(sqrt(float(px_canvas.frame_count()))))
	var sheet: Image = px_canvas.export_spritesheet(scale_f, cols)
	var err: int = sheet.save_png(abs_path)
	if err != OK:
		return {"ok": false, "error": "图集导出失败（%d）" % err}
	app.notify_files_changed()
	px_status.text = "已导出图集 %s · %d 图块 · %d×%d" % [sheet_raw, px_canvas.frame_count(), sheet.get_width(), sheet.get_height()]
	return {"ok": true, "path": sheet_raw, "width": sheet.get_width(), "height": sheet.get_height()}


# ===========================================================================
# 打开 / 导出
# ===========================================================================

func _restore_state() -> void:
	_restoring = true
	var state = Util.read_json(app.data_path("boards/pixel_canvas.json"), {})
	var loaded := false
	if typeof(state) == TYPE_DICTIONARY:
		loaded = px_canvas.load_state(state)
		if loaded:
			# 路径 / 导出倍率 / 图集排版以 config.art 为唯一来源；config 里没有时沿用旧画布状态并写回。
			var art_seg = app.config_store.config.get("art", {})
			var has_art: bool = typeof(art_seg) == TYPE_DICTIONARY
			var p_raw := str(state.get("path", ""))
			if has_art and (art_seg as Dictionary).has("path"):
				p_raw = str(art_seg["path"])
			elif p_raw != "":
				_set_art_cfg("path", p_raw)
			# 路径也遵循「默认为空」：状态里没有就留空，不回填默认文件
			px_path_edit.text = p_raw
			var eidx: int = int(state.get("export_idx", 0))
			if has_art and (art_seg as Dictionary).has("export_idx"):
				eidx = int(art_seg["export_idx"])
			elif eidx != 0:
				_set_art_cfg("export_idx", eidx)
			eidx = clampi(eidx, 0, EXPORT_SCALES.size() - 1)
			px_export_opt.select(eidx)
			if px_sheet_mode_opt != null:
				var sm: int = int(state.get("sheet_mode", 0))
				if has_art and (art_seg as Dictionary).has("sheet_mode"):
					sm = int(art_seg["sheet_mode"])
				elif sm != 0:
					_set_art_cfg("sheet_mode", sm)
				px_sheet_mode_opt.select(clampi(sm, 0, 1))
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
	_sync_history_btns()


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

## 画板唯一的导出入口：点击后只要求指定输出路径。像素画有多个图块时按「图集排版」拼版输出，否则输出当前图块。
func _open_export_dialog() -> void:
	if export_dialog == null:
		export_dialog = FileDialog.new()
		export_dialog.title = "指定导出路径"
		export_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		export_dialog.access = FileDialog.ACCESS_FILESYSTEM
		export_dialog.use_native_dialog = true
		export_dialog.add_filter("*.png", "PNG 图片")
		export_dialog.file_selected.connect(_on_export_path_selected)
		add_child(export_dialog)
	var cur := px_path_edit.text.strip_edges() if px_path_edit != null else ""
	var abs_cur: String = _abs_of(cur) if cur != "" else ""
	var base_dir: String = abs_cur.get_base_dir() if abs_cur != "" else ProjectSettings.globalize_path("res://")
	export_dialog.current_dir = base_dir if DirAccess.dir_exists_absolute(base_dir) else ProjectSettings.globalize_path("res://")
	export_dialog.current_file = abs_cur.get_file() if abs_cur != "" else ""
	export_dialog.title = "指定导出路径"
	export_dialog.popup_centered_ratio(0.72)


func _on_export_path_selected(path: String) -> void:
	var p := path.strip_edges()
	if p == "":
		return
	if p.get_extension().to_lower() == "":
		p += ".png"
	if p.get_extension().to_lower() != "png":
		p = p.get_base_dir().path_join(p.get_file().get_basename() + ".png")
	px_path_edit.text = p
	_set_art_cfg("path", p)
	if px_canvas != null and px_canvas.frame_count() > 1:
		var sres: Dictionary = _export_sheet_to(p)
		notify.emit(("图集已导出：" + str(sres.get("path", p))) if bool(sres.get("ok", false)) else str(sres.get("error", "图集导出失败")))
		return
	var res: Dictionary = await _export_current_to_project(true)
	if bool(res.get("ok", false)):
		notify.emit("已导出：" + str(res.get("path", p)))
	else:
		notify.emit(str(res.get("error", "导出失败")))


func _save_current_to_project() -> void:
	var res: Dictionary = await _export_current_to_project()
	if bool(res.get("ok", false)):
		notify.emit("已保存到项目：" + str(res.get("path", "")))
	else:
		notify.emit(str(res.get("error", "无法导出当前画布")))


func _export_current_to_project(allow_outside: bool = false) -> Dictionary:
	var raw := px_path_edit.text.strip_edges()
	if raw == "":
		return {"ok": false, "error": "导出路径为空：请先在「路径」里填写，或在顶栏「导出」的选择框里指定"}
	if raw.get_extension().to_lower() != "png":
		raw = raw.get_base_dir().path_join(raw.get_file().get_basename() + ".png")
	var abs_path := _abs_of(raw)
	if not allow_outside and not Util.is_inside(abs_path, app.project_root):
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
		# 多块作品同时输出图集，避免只落一块
		var cols: int = 0
		if px_sheet_mode_opt != null and px_sheet_mode_opt.selected == 1:
			cols = int(ceil(sqrt(float(px_canvas.frame_count()))))
		var sheet: Image = px_canvas.export_spritesheet(scale_f, cols)
		var sheet_abs := _abs_of(raw.get_basename() + "_sheet.png")
		if sheet.save_png(sheet_abs) == OK:
			sheet_path = Util.abs_to_res(sheet_abs, app.project_root)
	px_path_edit.text = raw
	px_status.text = "已导出：%s · %d×%d%s" % [res_path, img.get_width(), img.get_height(), (" + 图集 " + sheet_path) if sheet_path != "" else ""]
	_save_pixel_state()
	app.notify_files_changed()
	return {"ok": true, "path": res_path, "kind": "pixel"}


## 外部（开发页参考图 / AI 预览 / 文件拖入）让画板打开一张图：直接进像素画布继续画。
func open_image(path: String) -> void:
	var raw := path.strip_edges()
	if raw == "":
		return
	var abs_path := _abs_of(raw)
	if abs_path == "" or not FileAccess.file_exists(abs_path):
		px_path_edit.text = raw
		notify.emit("找不到图片：" + raw)
		return
	var img := Image.new()
	if img.load(abs_path) != OK:
		notify.emit("无法读取图片：" + raw)
		return
	var over: bool = maxi(img.get_width(), img.get_height()) > 512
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
	if over:
		notify.emit("原图大于画布上限，已按最近邻缩到 %d×%d 导入" % [px_canvas.pixel_width, px_canvas.pixel_height])
	else:
		notify.emit("已打开：" + raw)


func on_shown() -> void:
	# 外部可能改过画布状态时保持现有内容，不主动重载。
	pass

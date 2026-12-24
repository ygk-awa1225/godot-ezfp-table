# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 工具 → 像素场景：声明式像素场景（层/表面/材质/光照/灯/循环动画）的预览、环境调参、
## 循环播放、自检结果、JSON 编辑与 PNG / 精灵表导出（pixelcore 风格）。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const PixelScene = preload("res://addons/tablet_forge_core/core/pixel_scene.gd")

const SIZE_PRESETS := [[160, 90], [240, 135], [320, 180], [480, 270]]

var app
var preview: TextureRect
var status_lbl: Label
var info_lbl: Label
var checks_flow: HFlowContainer
var checks_detail_lbl: Label
var metrics_lbl: Label
var palette_flow: HFlowContainer
var play_btn: Button
var export_btn: Button
var sheet_btn: Button
var demo_btn: Button
var refresh_btn: Button

var size_opt: OptionButton
var frames_spin: SpinBox
var fps_spin: SpinBox
var az_spin: SpinBox
var elev_spin: SpinBox
var key_i_spin: SpinBox
var key_color_btn: ColorPickerButton
var fill_i_spin: SpinBox
var amb_spin: SpinBox
var haze_spin: SpinBox
var bloom_spin: SpinBox
var snap_check: CheckBox
var dither_check: CheckBox
var autoplay_check: CheckBox
var palette_opt: OptionButton
var json_toggle_btn: Button
var json_box: VBoxContainer
var json_edit: TextEdit
var json_status: Label
var json_apply_btn: Button

var export_dialog: FileDialog
var overwrite_dialog: ConfirmationDialog

var _built: bool = false
var _loaded: bool = false
var _syncing: bool = false
var _rendering: bool = false
var _rerender_pending: bool = false
var _render_token: int = 0
var _pending_export: String = ""
var _pending_sheet: bool = false
var _json_open: bool = false

var images: Array = []
var textures: Array = []
var frame_idx: int = 0
var playing: bool = false
var _play_acc: float = 0.0
var _last_res: Dictionary = {}
var _info_base: String = ""


func build(p_app) -> void:
	app = p_app
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)

	add_child(UIKit.label("像素场景渲染（pixelcore 风格）：用「层 → 表面（形状/形态/材质/图案）+ 主光/填充光/点光源/雾/泛光」声明画面，本机逐像素算光并吸附到色板，支持循环帧动画与无头自检，可导出 PNG 与精灵表。", 12, UIKit.MUTED, true))

	# ---- 顶部工具条 ----
	var bar := UIKit.flow(6, 5)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	refresh_btn = UIKit.button("刷新渲染", "primary", true)
	refresh_btn.tooltip_text = "重新用当前场景数据渲染全部帧并跑自检"
	refresh_btn.pressed.connect(_on_refresh)
	bar.add_child(refresh_btn)
	play_btn = UIKit.button("暂停", "secondary", true)
	play_btn.tooltip_text = "播放 / 暂停循环帧预览"
	play_btn.pressed.connect(_on_toggle_play)
	bar.add_child(play_btn)
	export_btn = UIKit.button("导出 PNG…", "secondary", true)
	export_btn.tooltip_text = "导出首帧（单帧 PNG）到项目 res:// 内"
	export_btn.pressed.connect(_open_export.bind(false))
	bar.add_child(export_btn)
	sheet_btn = UIKit.button("导出精灵表…", "secondary", true)
	sheet_btn.tooltip_text = "把全部循环帧拼成一张横向/网格精灵表 PNG（每帧按原尺寸）"
	sheet_btn.pressed.connect(_open_export.bind(true))
	bar.add_child(sheet_btn)
	demo_btn = UIKit.button("重置示例", "ghost", true)
	demo_btn.tooltip_text = "恢复内置的「黄昏小屋」示例场景（覆盖当前场景，渲染前请确认已无需保留）"
	demo_btn.pressed.connect(_on_reset_demo)
	bar.add_child(demo_btn)
	status_lbl = UIKit.clip_label(UIKit.label("尚未渲染", 12, UIKit.MUTED))
	status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(status_lbl)
	add_child(bar)

	# ---- 主体：左预览 / 右参数 ----
	var main := HBoxContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 10)
	add_child(main)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 8)
	main.add_child(left)

	var pv_panel := UIKit.panel(UIKit.PANEL, 12, UIKit.BORDER, 1, Vector4(8, 8, 8, 8))
	pv_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pv_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pv_panel.custom_minimum_size = Vector2(0, 300)
	left.add_child(pv_panel)
	preview = TextureRect.new()
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pv_panel.add_child(preview)

	info_lbl = UIKit.label("", 12, UIKit.TEXT2, true)
	left.add_child(info_lbl)

	var check_card := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(12, 8, 12, 8))
	check_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 6)
	check_card.add_child(cv)
	var ch_head := UIKit.flow(6, 4)
	ch_head.add_child(UIKit.label("无头自检", 13, UIKit.TEXT))
	checks_flow = UIKit.flow(5, 4)
	checks_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ch_head.add_child(checks_flow)
	cv.add_child(ch_head)
	metrics_lbl = UIKit.label("", 12, UIKit.TEXT2, true)
	cv.add_child(metrics_lbl)
	checks_detail_lbl = UIKit.label("", 11, UIKit.MUTED, true)
	cv.add_child(checks_detail_lbl)
	left.add_child(check_card)

	# 右侧参数（可滚动）
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(326, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main.add_child(scroll)
	var rv := VBoxContainer.new()
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.add_theme_constant_override("separation", 8)
	scroll.add_child(rv)

	var env_card := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(12, 10, 12, 10))
	env_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.add_child(env_card)
	var ev := VBoxContainer.new()
	ev.add_theme_constant_override("separation", 6)
	env_card.add_child(ev)
	ev.add_child(UIKit.label("光照与环境", 13, UIKit.TEXT))

	# 尺寸
	var size_row := _ctl_row(ev, "画布尺寸")
	size_opt = UIKit.option_button()
	size_opt.custom_minimum_size = Vector2(128, 42)
	for sp in SIZE_PRESETS:
		size_opt.add_item("%d×%d" % [int(sp[0]), int(sp[1])])
	size_opt.item_selected.connect(func(_i): _apply_controls())
	size_row.add_child(size_opt)

	# 循环
	var loop_row := _ctl_row(ev, "循环帧 / 帧率")
	frames_spin = UIKit.spin_box(1, PixelScene.MAX_FRAMES, 1, 4)
	frames_spin.custom_minimum_size = Vector2(78, 42)
	frames_spin.tooltip_text = "循环总帧数（1 为单帧静态图）"
	frames_spin.value_changed.connect(func(_v): _apply_controls())
	loop_row.add_child(frames_spin)
	fps_spin = UIKit.spin_box(2, 24, 1, 6)
	fps_spin.custom_minimum_size = Vector2(72, 42)
	fps_spin.suffix = "fps"
	fps_spin.tooltip_text = "循环播放帧率"
	fps_spin.value_changed.connect(func(_v): _apply_controls())
	loop_row.add_child(fps_spin)

	# 主光
	var key_row := _ctl_row(ev, "主光 方位/高度")
	az_spin = UIKit.spin_box(0, 355, 5, 135)
	az_spin.custom_minimum_size = Vector2(82, 42)
	az_spin.suffix = "°"
	az_spin.tooltip_text = "主光水平方位：0° 从右侧来，90° 从上方来，180° 从左侧来"
	az_spin.value_changed.connect(func(_v): _apply_controls())
	key_row.add_child(az_spin)
	elev_spin = UIKit.spin_box(5, 85, 1, 26)
	elev_spin.custom_minimum_size = Vector2(74, 42)
	elev_spin.suffix = "°"
	elev_spin.tooltip_text = "主光仰角：越高越接近顶光，越低越像黄昏长影"
	elev_spin.value_changed.connect(func(_v): _apply_controls())
	key_row.add_child(elev_spin)

	var keyi_row := _ctl_row(ev, "主光强度 / 颜色")
	key_i_spin = UIKit.spin_box(0, 2.5, 0.05, 0.95)
	key_i_spin.custom_minimum_size = Vector2(88, 42)
	key_i_spin.value_changed.connect(func(_v): _apply_controls())
	keyi_row.add_child(key_i_spin)
	key_color_btn = ColorPickerButton.new()
	key_color_btn.custom_minimum_size = Vector2(36, 42)
	key_color_btn.edit_alpha = false
	key_color_btn.tooltip_text = "主光颜色"
	key_color_btn.color_changed.connect(func(_c): _apply_controls())
	keyi_row.add_child(key_color_btn)

	var fill_row := _ctl_row(ev, "填充光强度")
	fill_i_spin = UIKit.spin_box(0, 2, 0.05, 0.32)
	fill_i_spin.custom_minimum_size = Vector2(96, 42)
	fill_i_spin.tooltip_text = "来自主光反方向的冷色补光，避免暗面死黑"
	fill_i_spin.value_changed.connect(func(_v): _apply_controls())
	fill_row.add_child(fill_i_spin)

	var amb_row := _ctl_row(ev, "环境光强度")
	amb_spin = UIKit.spin_box(0, 1.5, 0.05, 0.48)
	amb_spin.custom_minimum_size = Vector2(96, 42)
	amb_spin.value_changed.connect(func(_v): _apply_controls())
	amb_row.add_child(amb_spin)

	var haze_row := _ctl_row(ev, "雾浓度")
	haze_spin = UIKit.spin_box(0, 0.9, 0.02, 0.15)
	haze_spin.custom_minimum_size = Vector2(96, 42)
	haze_spin.tooltip_text = "按图层深度混合氛围雾色（越远越浓）"
	haze_spin.value_changed.connect(func(_v): _apply_controls())
	haze_row.add_child(haze_spin)

	var bloom_row := _ctl_row(ev, "泛光强度")
	bloom_spin = UIKit.spin_box(0, 1.5, 0.05, 0.45)
	bloom_spin.custom_minimum_size = Vector2(96, 42)
	bloom_spin.tooltip_text = "亮部（发光材质、灯、太阳）向四周溢出的柔光"
	bloom_spin.value_changed.connect(func(_v): _apply_controls())
	bloom_row.add_child(bloom_spin)

	var toggles := UIKit.vbox(2)
	snap_check = UIKit.check_box("色板吸附", true)
	snap_check.tooltip_text = "把每个像素吸附到下方色板中最近的颜色（色板外像素应为 0）"
	snap_check.toggled.connect(func(_on): _apply_controls())
	toggles.add_child(snap_check)
	dither_check = UIKit.check_box("抖动", true)
	dither_check.tooltip_text = "吸附前加 4×4 Bayer 抖动，让渐变更有像素颗粒感"
	dither_check.toggled.connect(func(_on): _apply_controls())
	toggles.add_child(dither_check)
	autoplay_check = UIKit.check_box("自动播放", true)
	autoplay_check.tooltip_text = "渲染完成后自动循环播放各帧"
	toggles.add_child(autoplay_check)
	ev.add_child(toggles)

	var pal_row := _ctl_row(ev, "色板")
	palette_opt = UIKit.option_button()
	palette_opt.custom_minimum_size = Vector2(178, 42)
	for pp in PixelScene.PALETTE_PRESETS:
		palette_opt.add_item(str(pp[0]))
	palette_opt.item_selected.connect(_on_palette_preset)
	pal_row.add_child(palette_opt)
	palette_flow = UIKit.flow(3, 3)
	ev.add_child(palette_flow)

	# JSON 编辑
	var json_card := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(12, 10, 12, 10))
	json_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.add_child(json_card)
	var jv := VBoxContainer.new()
	jv.add_theme_constant_override("separation", 6)
	json_card.add_child(jv)
	var jhead := UIKit.flow(6, 4)
	jhead.add_child(UIKit.label("场景 JSON", 13, UIKit.TEXT))
	json_toggle_btn = UIKit.button("展开编辑", "ghost", true)
	json_toggle_btn.tooltip_text = "直接查看/编辑完整场景 JSON（层、表面、灯光、环境）后点「应用 JSON」"
	json_toggle_btn.pressed.connect(_on_toggle_json)
	jhead.add_child(json_toggle_btn)
	jv.add_child(jhead)
	json_box = VBoxContainer.new()
	json_box.visible = false
	json_box.add_theme_constant_override("separation", 6)
	jv.add_child(json_box)
	json_edit = UIKit.text_edit("")
	json_edit.custom_minimum_size = Vector2(0, 190)
	json_box.add_child(json_edit)
	json_apply_btn = UIKit.button("应用 JSON", "primary", true)
	json_apply_btn.tooltip_text = "解析 JSON 并覆盖当前场景（越界值会被自动规范）"
	json_apply_btn.pressed.connect(_on_apply_json)
	json_box.add_child(json_apply_btn)
	json_status = UIKit.label("", 11, UIKit.MUTED, true)
	json_box.add_child(json_status)

	# 导出对话框
	export_dialog = FileDialog.new()
	export_dialog.title = "导出像素场景 PNG"
	export_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	export_dialog.access = FileDialog.ACCESS_FILESYSTEM
	export_dialog.use_native_dialog = false
	export_dialog.current_dir = ProjectSettings.globalize_path("res://")
	export_dialog.file_selected.connect(_on_export_selected)
	add_child(export_dialog)
	overwrite_dialog = ConfirmationDialog.new()
	overwrite_dialog.title = "覆盖已有文件"
	overwrite_dialog.ok_button_text = "覆盖并导出"
	overwrite_dialog.cancel_button_text = "取消"
	overwrite_dialog.confirmed.connect(_do_pending_export)
	add_child(overwrite_dialog)

	if app != null and app.pixel_scene != null:
		if not app.pixel_scene.changed.is_connected(_on_data_changed):
			app.pixel_scene.changed.connect(_on_data_changed)
	_built = true
	UIKit.auto_scale(self)
	UIKit.apply_tree(self)
	UIKit.refresh_font(self)


func _ctl_row(parent: VBoxContainer, title: String) -> HFlowContainer:
	var row := UIKit.flow(6, 4)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tl := UIKit.label(title, 12, UIKit.TEXT2)
	tl.custom_minimum_size = Vector2(116, 0)
	row.add_child(tl)
	parent.add_child(row)
	return row


# ===========================================================================
# 生命周期 / 数据同步
# ===========================================================================

func on_shown() -> void:
	if not _built or app == null or app.pixel_scene == null:
		return
	if not _loaded:
		_loaded = true
		app.pixel_scene.ensure_default(true)
		_sync_controls()
		_render_now()


func _on_data_changed() -> void:
	if not _loaded or _syncing:
		return
	_sync_controls()
	_schedule_render()


func _sync_controls() -> void:
	if not _built or app == null or app.pixel_scene == null:
		return
	_syncing = true
	var sc: Dictionary = app.pixel_scene.get_scene()
	var env: Dictionary = sc.get("environment", {})
	var key: Dictionary = env.get("key", {})
	var fill: Dictionary = env.get("fill", {})
	var haze: Dictionary = env.get("haze", {})
	var sz: Array = sc.get("size", [320, 180])
	var best_i := 0
	var best_d := 1.0e9
	for i in range(SIZE_PRESETS.size()):
		var sp: Array = SIZE_PRESETS[i]
		var dd: float = absf(float(sp[0]) - float(sz[0])) + absf(float(sp[1]) - float(sz[1]))
		if dd < best_d:
			best_d = dd
			best_i = i
	size_opt.select(best_i)
	var lp: Dictionary = sc.get("loop", {})
	frames_spin.set_value_no_signal(float(lp.get("frames", 1)))
	fps_spin.set_value_no_signal(float(lp.get("fps", 6)))
	az_spin.set_value_no_signal(float(key.get("azimuth", 135)))
	elev_spin.set_value_no_signal(float(key.get("elevation", 28)))
	key_i_spin.set_value_no_signal(float(key.get("intensity", 0.9)))
	key_color_btn.color = Color.from_string(str(key.get("color", "#ffcd75")), Color("#ffcd75"))
	fill_i_spin.set_value_no_signal(float(fill.get("intensity", 0.22)))
	amb_spin.set_value_no_signal(float(env.get("ambient_strength", 0.35)))
	haze_spin.set_value_no_signal(float(haze.get("density", 0.16)))
	bloom_spin.set_value_no_signal(float(env.get("bloom", 0.35)))
	snap_check.set_pressed_no_signal(bool(env.get("snap", true)))
	dither_check.set_pressed_no_signal(bool(env.get("dither", true)))
	autoplay_check.set_pressed_no_signal(true)
	var pal: Array = sc.get("palette", [])
	var pal_idx := -1
	for pi in range(PixelScene.PALETTE_PRESETS.size()):
		var preset: Array = PixelScene.PALETTE_PRESETS[pi][1]
		if preset == pal:
			pal_idx = pi
			break
	if pal_idx >= 0:
		palette_opt.select(pal_idx)
	_refresh_palette_swatches(pal)
	if _json_open and json_edit != null and not json_edit.has_focus():
		json_edit.text = JSON.stringify(sc, "  ")
	_syncing = false


func _refresh_palette_swatches(pal: Array) -> void:
	UIKit.clear_children(palette_flow)
	for c in pal:
		var sw := ColorRect.new()
		sw.color = Color.from_string(str(c), Color("#b13e53"))
		sw.custom_minimum_size = Vector2(36, 36)
		sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		palette_flow.add_child(sw)


func _selected_size() -> Array:
	var i := size_opt.selected
	if i < 0 or i >= SIZE_PRESETS.size():
		i = 2
	return [int(SIZE_PRESETS[i][0]), int(SIZE_PRESETS[i][1])]


func _apply_controls() -> void:
	if _syncing or not _loaded or app == null or app.pixel_scene == null:
		return
	var sc: Dictionary = app.pixel_scene.get_scene()
	var env: Dictionary = sc.get("environment", {})
	var key: Dictionary = (env.get("key", {}) as Dictionary).duplicate(true)
	key["azimuth"] = az_spin.value
	key["elevation"] = elev_spin.value
	key["intensity"] = key_i_spin.value
	key["color"] = key_color_btn.color.to_html(false)
	var fill: Dictionary = (env.get("fill", {}) as Dictionary).duplicate(true)
	fill["intensity"] = fill_i_spin.value
	var haze: Dictionary = (env.get("haze", {}) as Dictionary).duplicate(true)
	haze["density"] = haze_spin.value
	env["key"] = key
	env["fill"] = fill
	env["haze"] = haze
	env["ambient_strength"] = amb_spin.value
	env["bloom"] = bloom_spin.value
	env["snap"] = snap_check.button_pressed
	env["dither"] = dither_check.button_pressed
	_syncing = true
	app.pixel_scene.patch_scene({
		"size": _selected_size(),
		"loop": {"frames": int(frames_spin.value), "fps": int(fps_spin.value)},
		"environment": env
	})
	_syncing = false
	if _json_open and json_edit != null and not json_edit.has_focus():
		json_edit.text = JSON.stringify(app.pixel_scene.get_scene(), "  ")
	_schedule_render()


func _on_palette_preset(idx: int) -> void:
	if _syncing or not _loaded or idx < 0 or idx >= PixelScene.PALETTE_PRESETS.size():
		return
	_syncing = true
	app.pixel_scene.set_palette((PixelScene.PALETTE_PRESETS[idx][1] as Array).duplicate())
	_syncing = false
	_sync_controls()
	_schedule_render()


func _on_reset_demo() -> void:
	if not _loaded:
		return
	_syncing = true
	app.pixel_scene.reset_demo()
	_syncing = false
	_sync_controls()
	if json_status != null:
		json_status.text = "已恢复内置示例场景"
	_schedule_render()


# ===========================================================================
# 渲染 / 播放 / 自检展示
# ===========================================================================

func _on_refresh() -> void:
	if not _loaded:
		return
	_render_token += 1
	_render_now()


func _schedule_render() -> void:
	if not _loaded:
		return
	_render_token += 1
	var token := _render_token
	_set_status("待渲染…")
	if not is_inside_tree():
		_render_now()
		return
	await get_tree().create_timer(0.22).timeout
	if token != _render_token:
		return
	if is_inside_tree():
		_render_now()


func _render_now() -> void:
	if not _loaded or app == null or app.pixel_scene == null:
		return
	if _rendering:
		_rerender_pending = true
		return
	_rendering = true
	_set_status("渲染中…")
	if is_inside_tree():
		await get_tree().process_frame
	var eng = app.pixel_scene
	var res: Dictionary = {}
	if is_inside_tree():
		var box: Array = []
		var tid: int = WorkerThreadPool.add_task(func(): box.append(eng.render()))
		while not WorkerThreadPool.is_task_completed(tid):
			if not is_inside_tree():
				_rendering = false
				return
			await get_tree().process_frame
		res = box[0] if not box.is_empty() else {"ok": false, "error": "渲染线程未返回结果"}
	else:
		res = eng.render()
	_rendering = false
	if not bool(res.get("ok", false)):
		_set_status("渲染失败：" + str(res.get("error", "未知错误")))
		if _rerender_pending:
			_rerender_pending = false
			_render_now()
		return
	_last_res = res
	images = res.get("images", [])
	textures = []
	for im in images:
		textures.append(ImageTexture.create_from_image(im))
	frame_idx = 0
	_play_acc = 0.0
	if preview != null and textures.size() > 0:
		preview.texture = textures[0]
	_update_report(res)
	_update_play_state()
	if _rerender_pending:
		_rerender_pending = false
		_render_now()


func _update_report(res: Dictionary) -> void:
	var ms := int(res.get("ms", 0))
	var frames := int(res.get("frames", 1))
	var verdict := str(res.get("verdict", ""))
	var ok := verdict == "pass"
	_info_base = "渲染 %d ms · %d×%d · %d 帧 @ %d fps" % [ms, int((res.get("size", [0, 0]) as Array)[0]), int((res.get("size", [0, 0]) as Array)[1]), frames, int(res.get("fps", 6))]
	_set_status("%s · 自检%s" % [_info_base, "通过" if ok else "未通过"])
	if info_lbl != null:
		var m: Dictionary = res.get("metrics", {})
		var extra := ""
		if m.has("motion_ratio"):
			extra = " · 动态像素 %.2f%%" % (float(m.get("motion_ratio", 0.0)) * 100.0)
		info_lbl.text = "平均亮度 %.1f%% · 对比度 %.3f · 颜色 %d 种 · 色板外 %d%s" % [
			float(m.get("mean_luma", 0.0)) * 100.0, float(m.get("contrast", 0.0)), int(m.get("unique_colors", 0)), int(m.get("colors_outside_palette", 0)), extra]
	if checks_flow != null:
		UIKit.clear_children(checks_flow)
		var vchip := UIKit.chip("✓ 自检通过" if ok else "✗ 自检未通过",
			UIKit.SUCCESS if ok else UIKit.WARN,
			UIKit.SUCCESS_BG if ok else UIKit.WARN_BG,
			UIKit.ACCENT_BORDER if ok else UIKit.WARN_BORDER)
		checks_flow.add_child(vchip)
		for c in res.get("checks", []):
			var cok := bool(c.get("ok", false))
			var chip := UIKit.chip(("✓ " if cok else "✗ ") + str(c.get("name", "")),
				UIKit.SUCCESS if cok else UIKit.WARN,
				UIKit.SUCCESS_BG if cok else UIKit.WARN_BG,
				UIKit.ACCENT_BORDER if cok else UIKit.WARN_BORDER)
			chip.tooltip_text = str(c.get("detail", ""))
			checks_flow.add_child(chip)
		if metrics_lbl != null:
			var failed: Array = res.get("failed", [])
			metrics_lbl.text = ("全部检查项通过，可以继续导出或微调光照。" if ok else ("未通过检查项：" + "、".join(failed) + "。可参考下方详情调整环境/材质/色板。"))
		if checks_detail_lbl != null:
			var lines: Array = []
			for c in res.get("checks", []):
				lines.append("%s %s：%s" % ["✓" if bool(c.get("ok", false)) else "✗", str(c.get("name", "")), str(c.get("detail", ""))])
			checks_detail_lbl.text = "\n".join(lines)


func _set_status(text: String) -> void:
	if status_lbl != null:
		status_lbl.text = text


func _update_play_state() -> void:
	var multi := textures.size() > 1
	playing = multi and autoplay_check != null and autoplay_check.button_pressed
	if play_btn != null:
		play_btn.disabled = not multi
		play_btn.text = ("暂停" if playing else "播放") if multi else "单帧"
	set_process(true)


func _on_toggle_play() -> void:
	if textures.size() <= 1:
		return
	playing = not playing
	if play_btn != null:
		play_btn.text = "暂停" if playing else "播放"


func _process(delta: float) -> void:
	if not _loaded or not playing or textures.size() <= 1:
		return
	if not is_visible_in_tree():
		return
	var fps := 6.0
	if app != null and app.pixel_scene != null:
		var lp: Dictionary = app.pixel_scene.get_scene().get("loop", {})
		fps = maxf(2.0, float(lp.get("fps", 6)))
	_play_acc += delta
	var step := 1.0 / fps
	if _play_acc < step:
		return
	_play_acc = fmod(_play_acc, step)
	frame_idx = (frame_idx + 1) % textures.size()
	if preview != null and frame_idx < textures.size():
		preview.texture = textures[frame_idx]
	if status_lbl != null and _last_res.size() > 0:
		_set_status("%s · 帧 %d/%d · 自检%s" % [_info_base, frame_idx + 1, textures.size(), "通过" if str(_last_res.get("verdict", "")) == "pass" else "未通过"])


# ===========================================================================
# JSON 编辑
# ===========================================================================

func _on_toggle_json() -> void:
	_json_open = not _json_open
	json_box.visible = _json_open
	json_toggle_btn.text = "收起" if _json_open else "展开编辑"
	if _json_open and app != null and app.pixel_scene != null:
		json_edit.text = JSON.stringify(app.pixel_scene.get_scene(), "  ")
		json_status.text = "修改后点「应用 JSON」覆盖场景"


func _on_apply_json() -> void:
	if app == null or app.pixel_scene == null:
		return
	var parsed = JSON.parse_string(json_edit.text)
	if typeof(parsed) != TYPE_DICTIONARY:
		json_status.text = "JSON 解析失败：需要一个 { ... } 场景对象"
		return
	_syncing = true
	var res: Dictionary = app.pixel_scene.set_scene_data(parsed)
	_syncing = false
	if not bool(res.get("ok", false)):
		json_status.text = "应用失败：" + str(res.get("error", ""))
		return
	json_status.text = "已应用 JSON 并保存"
	_sync_controls()
	_schedule_render()


# ===========================================================================
# 导出 PNG / 精灵表
# ===========================================================================

func _open_export(sheet: bool) -> void:
	if not _loaded:
		return
	_pending_sheet = sheet
	export_dialog.title = "导出像素场景精灵表" if sheet else "导出像素场景 PNG"
	export_dialog.filters = PackedStringArray(["*.png ; PNG 图片"])
	var base := "pixel_scene"
	if app != null and app.pixel_scene != null:
		base = PixelScene._safe_name(str(app.pixel_scene.get_scene().get("name", "pixel_scene")))
	export_dialog.current_file = (base + ("_sheet" if sheet else "") + ".png")
	export_dialog.popup_centered(Vector2(760, 520))


func _on_export_selected(abs_path: String) -> void:
	var root_abs := ProjectSettings.globalize_path("res://")
	var res_path := abs_path
	if abs_path.begins_with(root_abs):
		res_path = "res://" + abs_path.substr(root_abs.length())
	if not res_path.begins_with("res://"):
		_set_status("只能导出到项目目录内（res://）")
		return
	if not res_path.to_lower().ends_with(".png"):
		res_path += ".png"
	var target_abs: String = ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(target_abs):
		_pending_export = res_path
		overwrite_dialog.dialog_text = "文件已存在：\n%s\n\n覆盖后原文件会被替换。" % res_path
		overwrite_dialog.popup_centered()
		return
	_export_to(res_path)


func _do_pending_export() -> void:
	if _pending_export == "":
		return
	var p := _pending_export
	_pending_export = ""
	_export_to(p)


func _export_to(res_path: String) -> void:
	if app == null or app.pixel_scene == null:
		return
	var res: Dictionary = app.pixel_scene.export_png(res_path, _pending_sheet)
	if not bool(res.get("ok", false)):
		_set_status("导出失败：" + str(res.get("error", "")))
		return
	_set_status("已导出 %s（%d×%d%s）" % [str(res.get("path", res_path)), int(res.get("size", [0, 0])[0]), int(res.get("size", [0, 0])[1]), "，精灵表" if bool(res.get("sheet", false)) else ""])
	if app.has_method("notify_files_changed"):
		app.notify_files_changed()

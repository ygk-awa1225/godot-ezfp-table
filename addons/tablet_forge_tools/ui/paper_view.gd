# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或素材。
# =============================================================================
extends VBoxContainer
## 工具 → 纸艺场景：纸艺立体书场景（纸片/折痕立起/印刷地面/柔和投影/循环动效）的预览、
## 光照与循环调参、自检结果、JSON 编辑与 PNG / 精灵表导出（papercraft 风格）。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const PaperScene = preload("res://addons/tablet_forge_core/core/paper_scene.gd")

const SIZE_PRESETS := [[240, 135], [320, 180], [400, 225], [480, 270]]
const MODE_ITEMS := [["sway", "摆动（可无缝循环）"], ["rise", "折痕立起（逐帧展开）"]]

var app
var preview: TextureRect
var status_lbl: Label
var info_lbl: Label
var checks_flow: HFlowContainer
var checks_detail_lbl: Label
var metrics_lbl: Label
var pieces_flow: HFlowContainer
var play_btn: Button
var export_btn: Button
var sheet_btn: Button
var demo_btn: Button
var refresh_btn: Button
var add_btn: Button

var size_opt: OptionButton
var mode_opt: OptionButton
var horizon_spin: SpinBox
var frames_spin: SpinBox
var fps_spin: SpinBox
var az_spin: SpinBox
var elev_spin: SpinBox
var inten_spin: SpinBox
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

	add_child(UIKit.label("纸艺场景渲染（papercraft 风格）：印刷卡纸剪片从地面折痕立起，带纸边厚度、受光浅边、同色系柔和投影、俯视暗角与纸纹颗粒；支持摆动循环与立起动画，可导出 PNG 与精灵表。", 12, UIKit.MUTED, true))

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
	sheet_btn.tooltip_text = "把全部循环帧拼成一张网格精灵表 PNG（每帧按原尺寸）"
	sheet_btn.pressed.connect(_open_export.bind(true))
	bar.add_child(sheet_btn)
	demo_btn = UIKit.button("重置示例", "ghost", true)
	demo_btn.tooltip_text = "恢复内置的「纸艺黄昏村庄」示例场景（覆盖当前场景）"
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
	pv_panel.custom_minimum_size = Vector2(0, 290)
	left.add_child(pv_panel)
	preview = TextureRect.new()
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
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
	scroll.custom_minimum_size = Vector2(310, 0)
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
	ev.add_child(UIKit.label("画面与光照", 13, UIKit.TEXT))

	var size_row := _ctl_row(ev, "画布尺寸")
	size_opt = UIKit.option_button()
	size_opt.custom_minimum_size = Vector2(130, 42)
	for sp in SIZE_PRESETS:
		size_opt.add_item("%d×%d" % [int(sp[0]), int(sp[1])])
	size_opt.item_selected.connect(func(_i): _apply_controls())
	size_row.add_child(size_opt)

	var hz_row := _ctl_row(ev, "地平线位置")
	horizon_spin = UIKit.spin_box(0.4, 0.82, 0.01, 0.66)
	horizon_spin.custom_minimum_size = Vector2(86, 42)
	horizon_spin.tooltip_text = "印纹地面从画面高度的这个比例开始（越大地面越多）"
	horizon_spin.value_changed.connect(func(_v): _apply_controls())
	hz_row.add_child(horizon_spin)

	var loop_row := _ctl_row(ev, "循环 / 帧率")
	frames_spin = UIKit.spin_box(1, PaperScene.MAX_FRAMES, 1, 4)
	frames_spin.custom_minimum_size = Vector2(74, 42)
	frames_spin.tooltip_text = "循环总帧数（1 为单帧静态图）"
	frames_spin.value_changed.connect(func(_v): _apply_controls())
	loop_row.add_child(frames_spin)
	fps_spin = UIKit.spin_box(2, 24, 1, 8)
	fps_spin.custom_minimum_size = Vector2(70, 42)
	fps_spin.suffix = "fps"
	fps_spin.value_changed.connect(func(_v): _apply_controls())
	loop_row.add_child(fps_spin)

	var mode_row := _ctl_row(ev, "动效模式")
	mode_opt = UIKit.option_button()
	mode_opt.custom_minimum_size = Vector2(196, 42)
	for mi in MODE_ITEMS:
		mode_opt.add_item(str(mi[1]))
	mode_opt.item_selected.connect(func(_i): _apply_controls())
	mode_row.add_child(mode_opt)

	var az_row := _ctl_row(ev, "光 方位/高度")
	az_spin = UIKit.spin_box(0, 355, 5, 142)
	az_spin.custom_minimum_size = Vector2(82, 42)
	az_spin.suffix = "°"
	az_spin.tooltip_text = "光水平方位：0° 从右，90° 从上，180° 从左；决定投影方向"
	az_spin.value_changed.connect(func(_v): _apply_controls())
	az_row.add_child(az_spin)
	elev_spin = UIKit.spin_box(8, 88, 1, 44)
	elev_spin.custom_minimum_size = Vector2(74, 42)
	elev_spin.suffix = "°"
	elev_spin.tooltip_text = "光仰角：越低投影越长"
	elev_spin.value_changed.connect(func(_v): _apply_controls())
	az_row.add_child(elev_spin)

	var in_row := _ctl_row(ev, "光强度 / 投影")
	inten_spin = UIKit.spin_box(0.2, 1.8, 0.05, 1.0)
	inten_spin.custom_minimum_size = Vector2(88, 42)
	inten_spin.tooltip_text = "同时影响纸面明暗与投影深浅/长度"
	inten_spin.value_changed.connect(func(_v): _apply_controls())
	in_row.add_child(inten_spin)

	# 纸片列表
	var pc_card := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(12, 10, 12, 10))
	pc_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.add_child(pc_card)
	var pcv := VBoxContainer.new()
	pcv.add_theme_constant_override("separation", 6)
	pc_card.add_child(pcv)
	var phead := UIKit.flow(6, 4)
	phead.add_child(UIKit.label("纸片（由远到近）", 13, UIKit.TEXT))
	add_btn = UIKit.button("添加卡纸", "ghost", true)
	add_btn.tooltip_text = "在画面中央加一张通用卡纸（之后可在 JSON 或属性里细化）"
	add_btn.pressed.connect(_on_add_card)
	phead.add_child(add_btn)
	pcv.add_child(phead)
	pieces_flow = UIKit.flow(4, 4)
	pcv.add_child(pieces_flow)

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
	json_toggle_btn.tooltip_text = "直接查看/编辑完整场景 JSON（天空、地面、光、纸片、循环）后点「应用 JSON」"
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
	export_dialog.title = "导出纸艺场景 PNG"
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

	if app != null and app.paper_scene != null:
		if not app.paper_scene.changed.is_connected(_on_data_changed):
			app.paper_scene.changed.connect(_on_data_changed)
	_built = true
	UIKit.auto_scale(self)
	UIKit.apply_tree(self)
	UIKit.refresh_font(self)


func _ctl_row(parent: VBoxContainer, title: String) -> HFlowContainer:
	var row := UIKit.flow(6, 4)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tl := UIKit.label(title, 12, UIKit.TEXT2)
	tl.custom_minimum_size = Vector2(108, 0)
	row.add_child(tl)
	parent.add_child(row)
	return row


# ===========================================================================
# 生命周期 / 数据同步
# ===========================================================================

func on_shown() -> void:
	if not _built or app == null or app.paper_scene == null:
		return
	if not _loaded:
		_loaded = true
		app.paper_scene.ensure_default(true)
		_sync_controls()
		_render_now()


func _on_data_changed() -> void:
	if not _loaded or _syncing:
		return
	_sync_controls()
	_schedule_render()


func _selected_size() -> Array:
	var i := size_opt.selected
	if i < 0 or i >= SIZE_PRESETS.size():
		i = 2
	return [int(SIZE_PRESETS[i][0]), int(SIZE_PRESETS[i][1])]


func _sync_controls() -> void:
	if not _built or app == null or app.paper_scene == null:
		return
	_syncing = true
	var sc: Dictionary = app.paper_scene.get_scene()
	var sz: Array = sc.get("size", [400, 225])
	var best_i := 0
	var best_d := 1.0e9
	for i in range(SIZE_PRESETS.size()):
		var sp: Array = SIZE_PRESETS[i]
		var dd: float = absf(float(sp[0]) - float(sz[0])) + absf(float(sp[1]) - float(sz[1]))
		if dd < best_d:
			best_d = dd
			best_i = i
	size_opt.select(best_i)
	horizon_spin.set_value_no_signal(float(sc.get("horizon", 0.66)))
	var lp: Dictionary = sc.get("loop", {})
	frames_spin.set_value_no_signal(float(lp.get("frames", 4)))
	fps_spin.set_value_no_signal(float(lp.get("fps", 8)))
	var mode := str(lp.get("mode", "sway"))
	mode_opt.select(1 if mode == "rise" else 0)
	var lt: Dictionary = sc.get("light", {})
	az_spin.set_value_no_signal(float(lt.get("azimuth", 142.0)))
	elev_spin.set_value_no_signal(float(lt.get("elevation", 44.0)))
	inten_spin.set_value_no_signal(float(lt.get("intensity", 1.0)))
	_refresh_pieces(sc.get("pieces", []))
	if _json_open and json_edit != null and not json_edit.has_focus():
		json_edit.text = JSON.stringify(sc, "  ")
	_syncing = false


func _refresh_pieces(pieces: Array) -> void:
	if pieces_flow == null:
		return
	UIKit.clear_children(pieces_flow)
	for i in range(pieces.size()):
		var p: Dictionary = pieces[i]
		var label := "%s·%s" % [str(p.get("name", "片%d" % i)), str(p.get("kind", "card"))]
		var chip := UIKit.chip(label, UIKit.TEXT2, UIKit.PANEL, UIKit.BORDER)
		chip.tooltip_text = "P%d：%s\n位置 (%d, %d) 尺寸 %d×%d 深度 %.2f" % [
			i, str(p.get("kind", "")), int(float(p.get("x", 0))), int(float(p.get("y", 0))),
			int(float(p.get("w", 0))), int(float(p.get("h", 0))), float(p.get("depth", 0.5))]
		pieces_flow.add_child(chip)


func _apply_controls() -> void:
	if _syncing or not _loaded or app == null or app.paper_scene == null:
		return
	var mode_key: String = str(MODE_ITEMS[mode_opt.selected][0]) if mode_opt.selected >= 0 else "sway"
	_syncing = true
	app.paper_scene.patch_scene({
		"size": _selected_size(),
		"horizon": horizon_spin.value,
		"loop": {"frames": int(frames_spin.value), "fps": int(fps_spin.value), "mode": mode_key},
		"light": {"azimuth": az_spin.value, "elevation": elev_spin.value, "intensity": inten_spin.value},
	})
	_syncing = false
	if _json_open and json_edit != null and not json_edit.has_focus():
		json_edit.text = JSON.stringify(app.paper_scene.get_scene(), "  ")
	_schedule_render()


func _on_reset_demo() -> void:
	if not _loaded:
		return
	_syncing = true
	app.paper_scene.reset_demo()
	_syncing = false
	_sync_controls()
	if json_status != null:
		json_status.text = "已恢复内置示例场景"
	_schedule_render()


func _on_add_card() -> void:
	if not _loaded:
		return
	var sc: Dictionary = app.paper_scene.get_scene()
	var sz: Array = sc.get("size", [400, 225])
	var r: Dictionary = app.paper_scene.add_piece({
		"name": "卡纸", "kind": "card", "x": int(float(sz[0]) * 0.5), "y": int(float(sz[1]) * 0.8),
		"w": 46, "h": 40, "depth": 0.6, "color": "#c98a55", "accent": "#8a5632", "second": "#f1e2c4",
	})
	if not bool(r.get("ok", false)):
		_set_status("添加失败：" + str(r.get("error", "")))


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
	if not _loaded or app == null or app.paper_scene == null:
		return
	if _rendering:
		_rerender_pending = true
		return
	_rendering = true
	_set_status("渲染中…")
	if is_inside_tree():
		await get_tree().process_frame
	var eng = app.paper_scene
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
	_info_base = "渲染 %d ms · %d×%d · %d 帧 @ %d fps" % [ms, int((res.get("size", [0, 0]) as Array)[0]), int((res.get("size", [0, 0]) as Array)[1]), frames, int(res.get("fps", 8))]
	_set_status("%s · 自检%s" % [_info_base, "通过" if ok else "未通过"])
	if info_lbl != null:
		var m: Dictionary = res.get("metrics", {})
		var extra := ""
		if m.has("motion_ratio"):
			extra = " · 动态像素 %.2f%%" % (float(m.get("motion_ratio", 0.0)) * 100.0)
		info_lbl.text = "平均亮度 %.1f%% · 对比度 %.3f · 色块 %d 种 · 纸片 %d 个 · 投影覆盖 %.2f%%%s" % [
			float(m.get("mean_luma", 0.0)) * 100.0, float(m.get("contrast", 0.0)), int(m.get("unique_colors", 0)),
			int(m.get("pieces", 0)), float(m.get("shadow_ratio", 0.0)) * 100.0, extra]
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
			metrics_lbl.text = ("全部检查项通过，可以继续导出或微调光照/纸片。" if ok else ("未通过检查项：" + "、".join(failed) + "。可参考下方详情调整光照、纸片或投影。"))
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
	playing = multi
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
	var fps := 8.0
	if app != null and app.paper_scene != null:
		var lp: Dictionary = app.paper_scene.get_scene().get("loop", {})
		fps = maxf(2.0, float(lp.get("fps", 8)))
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
	if _json_open and app != null and app.paper_scene != null:
		json_edit.text = JSON.stringify(app.paper_scene.get_scene(), "  ")
		json_status.text = "修改后点「应用 JSON」覆盖场景"


func _on_apply_json() -> void:
	if app == null or app.paper_scene == null:
		return
	var parsed = JSON.parse_string(json_edit.text)
	if typeof(parsed) != TYPE_DICTIONARY:
		json_status.text = "JSON 解析失败：需要一个 { ... } 场景对象"
		return
	_syncing = true
	var res: Dictionary = app.paper_scene.set_scene_data(parsed)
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
	export_dialog.title = "导出纸艺场景精灵表" if sheet else "导出纸艺场景 PNG"
	export_dialog.filters = PackedStringArray(["*.png ; PNG 图片"])
	var base := "paper_scene"
	if app != null and app.paper_scene != null:
		base = PaperScene._safe_name(str(app.paper_scene.get_scene().get("name", "paper_scene")))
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
	if app == null or app.paper_scene == null:
		return
	var res: Dictionary = app.paper_scene.export_png(res_path, _pending_sheet)
	if not bool(res.get("ok", false)):
		_set_status("导出失败：" + str(res.get("error", "")))
		return
	_set_status("已导出 %s（%d×%d%s）" % [str(res.get("path", res_path)), int(res.get("size", [0, 0])[0]), int(res.get("size", [0, 0])[1]), "，精灵表" if bool(res.get("sheet", false)) else ""])
	if app.has_method("notify_files_changed"):
		app.notify_files_changed()

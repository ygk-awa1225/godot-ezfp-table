# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends PanelContainer
## FPMakers 总控面板（纯文字、触控优先）：展示六个独立模块的实时开关、统一设置与快捷入口。
## 模块开关直接调用 EditorInterface.set_plugin_enabled，切换立即生效并写回 project.godot。

const Hub = preload("res://addons/fpmakers/hub.gd")
const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Version = preload("res://addons/tablet_forge_core/version.gd")

const SCALE_VALUES := [0.0, 0.8, 0.9, 1.0, 1.1, 1.2, 1.3, 1.4, 1.5, 1.7, 2.0]
const SCALE_NAMES := ["自动（触屏 130% / 桌面 100%）", "80%", "90%", "100%", "110%", "120%", "130%", "140%", "150%", "170%", "200%"]

var app = null
var scroll: ScrollContainer
var body: VBoxContainer
var status_label: Label
var scale_opt: OptionButton
var scale_info: Label
var font_opt: OptionButton
var font_edit: LineEdit
var font_info: Label
var keep_check: CheckBox
var autosave_check: CheckBox
var start_lab_check: CheckBox
var auto_fs_check: CheckBox
var font_dialog: FileDialog

var _status_text: String = ""
var _busy: bool = false
var _connected: bool = false


func build(p_app) -> void:
	app = p_app
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_stylebox_override("panel", UIKit.style(UIKit.BG, 12, UIKit.BORDER_SOFT, 1, Vector4(10, 8, 10, 8)))
	scroll = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	body = UIKit.vbox(10)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	_connect_app()
	_rebuild_body()
	visibility_changed.connect(_on_visibility_changed)


func _connect_app() -> void:
	if app == null or _connected:
		return
	_connected = true
	if not app.ui_scale_changed.is_connected(_on_ui_changed):
		app.ui_scale_changed.connect(_on_ui_changed)
	if not app.ui_font_changed.is_connected(_on_ui_changed):
		app.ui_font_changed.connect(_on_ui_changed)


func _on_ui_changed() -> void:
	call_deferred("_rebuild_body")


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		call_deferred("refresh")


func refresh() -> void:
	_rebuild_body()


# ---------------------------------------------------------------------------
# 统一设置读取 / 写入
# ---------------------------------------------------------------------------

func _settings() -> Dictionary:
	if app != null:
		return Hub.settings_from_config(app.config_store.config)
	return Hub.settings_from_config(Hub.read_config())


func _set_config_value(dotted: String, value) -> bool:
	if app != null:
		Hub.set_nested(app.config_store.config, dotted, value)
		return bool(app.save_config())
	var cfg := Hub.read_config()
	Hub.set_nested(cfg, dotted, value)
	return Hub.write_config(cfg)


func _effective_scale(raw: float) -> float:
	if raw <= 0.01:
		if OS.get_name() == "Android" or DisplayServer.is_touchscreen_available():
			return 1.3
		return 1.0
	return clampf(raw, 0.7, 2.0)


func _set_status(text: String) -> void:
	_status_text = text
	if status_label != null and is_instance_valid(status_label):
		status_label.text = text


# ---------------------------------------------------------------------------
# 构建面板
# ---------------------------------------------------------------------------

func _rebuild_body() -> void:
	if body == null or not is_instance_valid(body):
		return
	var keep_scroll: int = scroll.scroll_vertical
	UIKit.clear_children(body)
	scale_opt = null
	scale_info = null
	font_opt = null
	font_edit = null
	font_info = null
	status_label = null
	_build_header()
	_build_modules()
	_build_settings()
	_build_shortcuts()
	UIKit.apply_tree(self)
	UIKit.refresh_font(self)
	call_deferred("_restore_scroll", keep_scroll)


func _restore_scroll(v: int) -> void:
	if scroll != null and is_instance_valid(scroll):
		scroll.scroll_vertical = v


func _build_header() -> void:
	var row := UIKit.hbox(8)
	row.add_child(UIKit.label("FPMakers", 19, UIKit.TEXT))
	var chip := UIKit.chip("总控", UIKit.ACCENT, UIKit.ACCENT_BG, UIKit.ACCENT_BORDER)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(chip)
	var vchip := UIKit.chip(Version.text(), UIKit.FAINT, UIKit.BG, UIKit.BORDER_SOFT)
	vchip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(vchip)
	body.add_child(row)
	body.add_child(UIKit.label("六个功能模块拆成独立插件，由这里统一粘合、实时开关与集中设置。", 11, UIKit.MUTED, true))
	if _status_text != "":
		var st := UIKit.panel(UIKit.ACCENT_BG, 9, UIKit.ACCENT_BORDER, 1, Vector4(10, 7, 10, 7))
		status_label = UIKit.label(_status_text, 11, UIKit.ACCENT, true)
		st.add_child(status_label)
		body.add_child(st)


func _build_modules() -> void:
	body.add_child(UIKit.hline())
	var tr := UIKit.hbox(8)
	tr.add_child(UIKit.label("模块开关", 15, UIKit.TEXT))
	tr.add_child(UIKit.label("实时启停 · 无需重启", 10, UIKit.FAINT))
	body.add_child(tr)

	# 共享内核始终开启，不提供关闭按钮，避免误操作让全部模块失效
	var core_on: bool = Hub.plugin_enabled(Hub.CORE_CFG)
	var core_card := UIKit.panel(UIKit.CARD, 10, UIKit.BORDER_SOFT, 1, Vector4(10, 8, 10, 8))
	var ch := UIKit.hbox(8)
	var cv := UIKit.vbox(2)
	cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cv.add_child(UIKit.label("共享内核 tablet_forge_core", 13, UIKit.TEXT))
	cv.add_child(UIKit.label("公共运行时 / 配置 / 沙箱 / UIKit（必需，常开）", 10, UIKit.FAINT, true))
	ch.add_child(cv)
	var cchip := UIKit.chip("常开" if core_on else "待启用", UIKit.ACCENT if core_on else UIKit.WARN, UIKit.ACCENT_BG if core_on else UIKit.WARN_BG, UIKit.ACCENT_BORDER if core_on else UIKit.WARN_BORDER)
	cchip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ch.add_child(cchip)
	core_card.add_child(ch)
	body.add_child(core_card)

	for m in Hub.available_modules():
		body.add_child(_module_card(m))

	var acts := UIKit.flow(6, 6)
	var all_on := UIKit.button("全部开启", "primary", true)
	all_on.custom_minimum_size = Vector2(96, 44)
	all_on.pressed.connect(_enable_all)
	acts.add_child(all_on)
	var all_off := UIKit.button("全部停用", "secondary", true)
	all_off.custom_minimum_size = Vector2(96, 44)
	all_off.pressed.connect(_disable_all)
	acts.add_child(all_off)
	var reload_btn := UIKit.button("刷新状态", "ghost", true)
	reload_btn.custom_minimum_size = Vector2(96, 44)
	reload_btn.pressed.connect(refresh)
	acts.add_child(reload_btn)
	body.add_child(acts)


func _module_card(m: Dictionary) -> Control:
	var on: bool = Hub.plugin_enabled(str(m.get("cfg", "")))
	var card := UIKit.panel(UIKit.CARD, 10, UIKit.ACCENT_BORDER if on else UIKit.BORDER_SOFT, 1, Vector4(10, 9, 10, 9))
	var v := UIKit.vbox(6)
	var head := UIKit.hbox(8)
	var name_lbl := UIKit.label(str(m.get("name", "")), 14, UIKit.TEXT)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_lbl)
	head.add_child(UIKit.chip("运行中" if on else "已停用", UIKit.ACCENT if on else UIKit.MUTED, UIKit.ACCENT_BG if on else UIKit.CARD2, UIKit.ACCENT_BORDER if on else UIKit.BORDER))
	v.add_child(head)
	v.add_child(UIKit.label(str(m.get("desc", "")), 11, UIKit.MUTED, true))
	var btn := UIKit.button("停用「%s」" % str(m.get("name", "")) if on else "启用「%s」" % str(m.get("name", "")), "secondary" if on else "primary", false)
	btn.custom_minimum_size = Vector2(0, 44)
	btn.pressed.connect(_toggle_module.bind(str(m.get("id", ""))))
	v.add_child(btn)
	card.add_child(v)
	return card


func _toggle_module(id: String) -> void:
	if _busy:
		return
	var m := Hub.module(id)
	if m.is_empty():
		return
	var cur: bool = Hub.plugin_enabled(str(m.get("cfg", "")))
	var now: bool = Hub.set_module_enabled(id, not cur)
	if now == cur:
		_set_status("「%s」切换失败，请检查插件文件是否存在" % str(m.get("name", "")))
	else:
		_set_status("「%s」已%s" % [str(m.get("name", "")), "启用" if now else "停用"])
	call_deferred("_rebuild_body")


func _enable_all() -> void:
	for m in Hub.available_modules():
		if not Hub.plugin_enabled(str(m.get("cfg", ""))):
			Hub.set_module_enabled(str(m.get("id", "")), true)
	_set_status("已开启全部可用模块")
	call_deferred("_rebuild_body")


func _disable_all() -> void:
	for m in Hub.available_modules():
		if Hub.plugin_enabled(str(m.get("cfg", ""))):
			Hub.set_module_enabled(str(m.get("id", "")), false)
	_set_status("已停用全部功能模块；总控与共享内核保持运行")
	call_deferred("_rebuild_body")


func _build_settings() -> void:
	body.add_child(UIKit.hline())
	body.add_child(UIKit.label("统一设置", 15, UIKit.TEXT))
	body.add_child(UIKit.label("全部模块共用项目配置 res://.tablet_forge/config.json；界面与字体立即生效。", 10, UIKit.FAINT, true))
	var vals := _settings()

	body.add_child(UIKit.label("界面大小（触控建议 120%–150%）", 12, UIKit.TEXT2))
	scale_opt = UIKit.option_button()
	scale_opt.custom_minimum_size = Vector2(0, 44)
	for i in range(SCALE_VALUES.size()):
		scale_opt.add_item(SCALE_NAMES[i])
		scale_opt.set_item_metadata(i, SCALE_VALUES[i])
	var cur_scale: float = float(vals.get("ui.scale", 0.0))
	var cur_idx: int = 0
	for i in range(SCALE_VALUES.size()):
		if absf(float(SCALE_VALUES[i]) - cur_scale) < 0.01:
			cur_idx = i
	scale_opt.select(cur_idx)
	scale_opt.item_selected.connect(_on_scale_selected)
	body.add_child(scale_opt)
	scale_info = UIKit.label("", 10, UIKit.FAINT, true)
	body.add_child(scale_info)
	_update_scale_info()

	body.add_child(UIKit.label("字体包", 12, UIKit.TEXT2))
	font_opt = UIKit.option_button()
	font_opt.custom_minimum_size = Vector2(0, 44)
	for i in range(UIKit.FONT_PACKS.size()):
		font_opt.add_item(str(UIKit.FONT_PACKS[i][1]))
		font_opt.set_item_metadata(i, str(UIKit.FONT_PACKS[i][0]))
	var cur_pack: String = str(vals.get("ui.font", "default"))
	var pack_idx: int = 0
	for i in range(UIKit.FONT_PACKS.size()):
		if str(UIKit.FONT_PACKS[i][0]) == cur_pack:
			pack_idx = i
	font_opt.select(pack_idx)
	font_opt.item_selected.connect(_on_font_selected)
	body.add_child(font_opt)
	font_edit = UIKit.line_edit("自定义字体文件：res://fonts/my.ttf 或绝对路径")
	font_edit.text = str(vals.get("ui.font_file", ""))
	font_edit.text_submitted.connect(func(t: String): _apply_font("custom", t))
	body.add_child(font_edit)
	var frow := UIKit.flow(6, 6)
	var fbtn := UIKit.button("应用该字体文件", "secondary", true)
	fbtn.custom_minimum_size = Vector2(0, 44)
	fbtn.pressed.connect(func(): _apply_font("custom", font_edit.text if font_edit != null and is_instance_valid(font_edit) else ""))
	frow.add_child(fbtn)
	var fpick := UIKit.button("选择字体文件…", "ghost", true)
	fpick.custom_minimum_size = Vector2(0, 44)
	fpick.pressed.connect(_open_font_dialog)
	frow.add_child(fpick)
	body.add_child(frow)
	font_info = UIKit.label("", 10, UIKit.FAINT, true)
	body.add_child(font_info)
	_update_font_info()

	keep_check = UIKit.check_box("保持屏幕常亮（切后台不熄屏停跑）", bool(vals.get("background.keep_screen_on", true)))
	keep_check.toggled.connect(_on_keep_toggled)
	body.add_child(keep_check)
	autosave_check = UIKit.check_box("切到后台自动保存会话 / 工程", bool(vals.get("background.autosave_on_focus_out", true)))
	autosave_check.toggled.connect(_on_autosave_toggled)
	body.add_child(autosave_check)
	start_lab_check = UIKit.check_box("打开编辑器默认进入「开发」页", bool(vals.get("fpmakers.start_in_lab", true)))
	start_lab_check.toggled.connect(_on_start_lab_toggled)
	body.add_child(start_lab_check)
	auto_fs_check = UIKit.check_box("触屏 / Android 首次进主屏自动全屏", bool(vals.get("fpmakers.auto_fullscreen_touch", true)))
	auto_fs_check.toggled.connect(_on_auto_fs_toggled)
	body.add_child(auto_fs_check)
	body.add_child(UIKit.label("启动项与全屏项在下次打开编辑器 / 进入主屏时生效；界面大小与字体立即应用到所有模块。", 10, UIKit.FAINT, true))


func _update_scale_info() -> void:
	if scale_info == null or not is_instance_valid(scale_info):
		return
	var raw: float = 0.0
	if app != null:
		raw = float(app.config_store.config.get("ui", {}).get("scale", 0.0))
	else:
		raw = float(_settings().get("ui.scale", 0.0))
	scale_info.text = "当前生效：%d%%（自动模式按设备决定）" % int(round(_effective_scale(raw) * 100.0))


func _update_font_info() -> void:
	if font_info == null or not is_instance_valid(font_info):
		return
	var cur: String = UIKit.font_pack if UIKit.font_pack != "" else str(_settings().get("ui.font", "default"))
	var f: String = str(_settings().get("ui.font_file", ""))
	var txt := "当前字体：%s" % UIKit.font_pack_label(cur)
	if cur == "custom":
		txt += "（%s）" % (f if f != "" else "未选择文件")
	font_info.text = txt


func _on_scale_selected(idx: int) -> void:
	var v: float = float(scale_opt.get_item_metadata(idx))
	if app != null:
		app.set_ui_scale(v)
	else:
		var cfg := Hub.read_config()
		Hub.set_nested(cfg, "ui.scale", v)
		Hub.write_config(cfg)
		UIKit.set_ui_scale(_effective_scale(v))
	_set_status("界面大小已设为 %d%%" % int(round(_effective_scale(v) * 100.0)))
	call_deferred("_rebuild_body")


func _on_font_selected(idx: int) -> void:
	if _busy:
		return
	var pack: String = str(font_opt.get_item_metadata(idx))
	var file_path: String = str(_settings().get("ui.font_file", ""))
	if font_edit != null and is_instance_valid(font_edit) and font_edit.text.strip_edges() != "":
		file_path = font_edit.text.strip_edges()
	if pack == "custom":
		if file_path == "" or not UIKit.font_file_exists(file_path):
			if file_path == "":
				_open_font_dialog()
				return
		_apply_font("custom", file_path)
		return
	_apply_font(pack, file_path)


func _apply_font(pack: String, file_path: String) -> void:
	var cleaned: String = file_path.strip_edges()
	var ok: bool = false
	if app != null:
		ok = bool(app.set_ui_font(pack, cleaned))
	else:
		ok = UIKit.set_font_pack(pack, cleaned)
		if ok:
			var cfg := Hub.read_config()
			Hub.set_nested(cfg, "ui.font", pack)
			Hub.set_nested(cfg, "ui.font_file", cleaned)
			Hub.write_config(cfg)
	if ok:
		_set_status("字体已切换：" + UIKit.font_pack_label(pack))
	else:
		_set_status("字体切换失败：" + UIKit.last_font_error)
	if app == null:
		call_deferred("_rebuild_body")


func _open_font_dialog() -> void:
	if font_dialog == null or not is_instance_valid(font_dialog):
		font_dialog = FileDialog.new()
		font_dialog.title = "选择字体文件（ttf / otf / ttc / woff）"
		font_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		font_dialog.access = FileDialog.ACCESS_FILESYSTEM
		font_dialog.use_native_dialog = false
		font_dialog.filters = PackedStringArray(["*.ttf, *.otf, *.ttc, *.woff, *.woff2 ; 字体文件"])
		font_dialog.file_selected.connect(_on_font_file_selected)
		add_child(font_dialog)
	var cur_file: String = str(_settings().get("ui.font_file", ""))
	var abs_f: String = UIKit.font_file_abs(cur_file)
	if abs_f != "":
		font_dialog.current_dir = abs_f.get_base_dir()
	font_dialog.popup_centered_ratio(0.6)


func _on_font_file_selected(path: String) -> void:
	var p: String = path
	var loc: String = ProjectSettings.localize_path(path)
	if loc.begins_with("res://"):
		p = loc
	if font_edit != null and is_instance_valid(font_edit):
		font_edit.text = p
	_apply_font("custom", p)


func _on_keep_toggled(pressed: bool) -> void:
	_set_config_value("background.keep_screen_on", pressed)
	DisplayServer.screen_set_keep_on(pressed)
	_set_status("屏幕常亮已%s" % ("开启" if pressed else "关闭"))


func _on_autosave_toggled(pressed: bool) -> void:
	_set_config_value("background.autosave_on_focus_out", pressed)
	_set_status("切后台自动保存已%s" % ("开启" if pressed else "关闭"))


func _on_start_lab_toggled(pressed: bool) -> void:
	_set_config_value("fpmakers.start_in_lab", pressed)
	_set_status("默认主页已设为「%s」（下次打开编辑器生效）" % ("开发" if pressed else "上次退出时的界面"))


func _on_auto_fs_toggled(pressed: bool) -> void:
	_set_config_value("fpmakers.auto_fullscreen_touch", pressed)
	_set_status("触屏自动全屏已%s（下次进入主屏幕生效）" % ("开启" if pressed else "关闭"))


func _build_shortcuts() -> void:
	body.add_child(UIKit.hline())
	body.add_child(UIKit.label("快捷入口", 15, UIKit.TEXT))
	var flow := UIKit.flow(6, 6)
	for m in Hub.available_modules():
		var screen_name: String = str(m.get("screen", ""))
		if screen_name == "":
			continue
		var on: bool = Hub.plugin_enabled(str(m.get("cfg", "")))
		var b := UIKit.button(screen_name, "secondary" if on else "ghost", true)
		b.custom_minimum_size = Vector2(72, 44)
		b.disabled = not on
		b.pressed.connect(_goto_screen.bind(screen_name))
		flow.add_child(b)
	if Hub.module_enabled("ai"):
		var ai_btn := UIKit.button("AI 设置", "secondary", true)
		ai_btn.custom_minimum_size = Vector2(84, 44)
		ai_btn.pressed.connect(_open_ai_settings)
		flow.add_child(ai_btn)
	var dir_btn := UIKit.button("配置目录", "ghost", true)
	dir_btn.custom_minimum_size = Vector2(84, 44)
	dir_btn.pressed.connect(func(): OS.shell_open(ProjectSettings.globalize_path("res://").path_join(".tablet_forge")))
	flow.add_child(dir_btn)
	body.add_child(flow)
	body.add_child(UIKit.label("每个模块都是独立 EditorPlugin，可单独启停；fpmakers 只做登记、开关、统一设置与跨模块约定。", 10, UIKit.FAINT, true))


func _goto_screen(screen_name: String) -> void:
	if not Hub.focus_screen(screen_name):
		_set_status("无法切换到「%s」主屏幕（请确认对应模块已启用）" % screen_name)
		return
	_set_status("已切换到顶栏「%s」" % screen_name)


func _open_ai_settings() -> void:
	if app == null:
		_set_status("共享运行时尚未就绪，无法打开 AI 设置")
		return
	app.ui_request.emit("ai_settings", {"section": "models"})
	_set_status("已请求打开 AI 设置")

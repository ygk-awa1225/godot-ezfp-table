# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends PanelContainer
## FPMakers 总控页（顶栏主屏幕，全屏）：只负责各独立模块的启停开关与快捷跳转，
## 不承载任何配置项（界面大小 / 字体 / 后台 / 启动等统一设置位于「设置」页）。
## 模块开关直接调用 EditorInterface.set_plugin_enabled，切换立即生效并写回 project.godot。

const Hub = preload("res://addons/fpmakers/hub.gd")
const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Version = preload("res://addons/tablet_forge_core/version.gd")

var app = null
var scroll: ScrollContainer
var body: VBoxContainer
var status_label: Label

var _status_text: String = ""
var _busy: bool = false
var _connected: bool = false


func build(p_app) -> void:
	app = p_app
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_stylebox_override("panel", UIKit.style(UIKit.BG, 0, Color(0, 0, 0, 0), 0, Vector4(0, 0, 0, 0)))
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)
	scroll = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	margin.add_child(scroll)
	body = UIKit.vbox(10)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	_connect_app()
	_rebuild_body()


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


func refresh() -> void:
	_rebuild_body()


func _set_status(text: String) -> void:
	_status_text = text
	if status_label != null and is_instance_valid(status_label):
		status_label.text = text


# ---------------------------------------------------------------------------
# 构建页面（仅开关 + 快捷入口，无任何配置项）
# ---------------------------------------------------------------------------

func _rebuild_body() -> void:
	if body == null or not is_instance_valid(body):
		return
	var keep_scroll: int = scroll.scroll_vertical if scroll != null and is_instance_valid(scroll) else 0
	UIKit.clear_children(body)
	status_label = null
	_build_header()
	_build_modules()
	_build_shortcuts()
	UIKit.apply_tree(self)
	UIKit.refresh_font(self)
	call_deferred("_restore_scroll", keep_scroll)


func _restore_scroll(v: int) -> void:
	if scroll != null and is_instance_valid(scroll):
		scroll.scroll_vertical = v


func _build_header() -> void:
	var row := UIKit.flow(8, 4)
	row.add_child(UIKit.label("FPMakers 总控", 21, UIKit.TEXT))
	var chip := UIKit.chip("总控", UIKit.ACCENT, UIKit.ACCENT_BG, UIKit.ACCENT_BORDER)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(chip)
	var vchip := UIKit.chip(Version.text(), UIKit.MUTED, UIKit.CARD, UIKit.BORDER_SOFT)
	vchip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(vchip)
	body.add_child(row)
	body.add_child(UIKit.label("总控只负责各模块的开关（启用 / 停用，立即生效并写回 project.godot）；界面大小、字体、后台与启动等设置请到「设置」页。", 12, UIKit.MUTED, true))
	if _status_text != "":
		var st := UIKit.panel(UIKit.ACCENT_BG, 9, UIKit.ACCENT_BORDER, 1, Vector4(12, 7, 12, 7))
		status_label = UIKit.label(_status_text, 12, UIKit.ACCENT, true)
		st.add_child(status_label)
		body.add_child(st)


func _build_modules() -> void:
	body.add_child(UIKit.hline())
	var head := UIKit.hbox(8)
	head.add_child(UIKit.label("模块开关", 16, UIKit.TEXT))
	head.add_child(UIKit.label("独立插件实时启停 · 立即生效并写回 project.godot", 11, UIKit.FAINT))
	body.add_child(head)
	var card := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(14, 8, 14, 8))
	var v := UIKit.vbox(0)
	card.add_child(v)
	body.add_child(card)

	# 共享内核始终开启，不提供关闭按钮
	var core_on: bool = Hub.plugin_enabled(Hub.CORE_CFG)
	v.add_child(_module_row("共享内核 tablet_forge_core", "公共运行时 / 配置 / 沙箱 / UIKit（必需，常开）", core_on, false, ""))

	for m in Hub.available_modules():
		var on: bool = Hub.plugin_enabled(str(m.get("cfg", "")))
		v.add_child(UIKit.hline())
		v.add_child(_module_row(str(m.get("name", "")), str(m.get("desc", "")), on, true, str(m.get("id", ""))))

	var acts := UIKit.flow(6, 6)
	var all_on := UIKit.button("全部开启", "primary", true)
	all_on.custom_minimum_size = Vector2(96, 40)
	all_on.pressed.connect(_enable_all)
	acts.add_child(all_on)
	var all_off := UIKit.button("全部停用", "ghost", true)
	all_off.custom_minimum_size = Vector2(96, 40)
	all_off.pressed.connect(_disable_all)
	acts.add_child(all_off)
	var reload_btn := UIKit.button("刷新状态", "ghost", true)
	reload_btn.custom_minimum_size = Vector2(96, 40)
	reload_btn.pressed.connect(refresh)
	acts.add_child(reload_btn)
	body.add_child(acts)


func _module_row(title: String, desc: String, on: bool, can_toggle: bool, module_id: String) -> Control:
	var row := UIKit.hbox(10)
	var tv := UIKit.vbox(2)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_lbl := UIKit.label(title, 14, UIKit.TEXT)
	name_lbl.clip_text = true
	tv.add_child(name_lbl)
	var desc_lbl := UIKit.label(desc, 11, UIKit.MUTED, true)
	desc_lbl.clip_text = true
	tv.add_child(desc_lbl)
	row.add_child(tv)
	var chip := UIKit.chip("运行中" if on else "已停用", UIKit.ACCENT if on else UIKit.MUTED, UIKit.ACCENT_BG if on else UIKit.CARD2, UIKit.ACCENT_BORDER if on else UIKit.BORDER)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(chip)
	if can_toggle:
		var btn := UIKit.button("停用" if on else "启用", "secondary" if on else "primary", true)
		btn.custom_minimum_size = Vector2(72, 40)
		btn.tooltip_text = ("停用「%s」" if on else "启用「%s」") % title
		btn.pressed.connect(_toggle_module.bind(module_id))
		row.add_child(btn)
	else:
		var always := UIKit.chip("常开", UIKit.MUTED, UIKit.BG, UIKit.BORDER_SOFT)
		always.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(always)
	return row


func _build_shortcuts() -> void:
	body.add_child(UIKit.hline())
	var head := UIKit.hbox(8)
	head.add_child(UIKit.label("快捷入口", 16, UIKit.TEXT))
	body.add_child(head)
	var flow := UIKit.flow(6, 6)
	for m in Hub.available_modules():
		var screen_name: String = str(m.get("screen", ""))
		if screen_name == "":
			continue
		var on: bool = Hub.plugin_enabled(str(m.get("cfg", "")))
		var b := UIKit.button(screen_name, "secondary" if on else "ghost", true)
		b.custom_minimum_size = Vector2(84, 40)
		b.disabled = not on
		b.pressed.connect(_goto_screen.bind(screen_name))
		flow.add_child(b)
	var set_btn := UIKit.button("设置", "secondary", true)
	set_btn.custom_minimum_size = Vector2(72, 40)
	set_btn.tooltip_text = "打开「设置」页（界面大小 / 字体 / 后台与启动等统一设置）"
	set_btn.pressed.connect(_open_settings)
	flow.add_child(set_btn)
	if Hub.module_enabled("ai"):
		var ai_btn := UIKit.button("AI 设置", "secondary", true)
		ai_btn.custom_minimum_size = Vector2(92, 40)
		ai_btn.pressed.connect(_open_ai_settings)
		flow.add_child(ai_btn)
	body.add_child(flow)
	body.add_child(UIKit.label("本页只做开关；统一设置位于「设置」页，各模块内部的专属设置仍在各自页面（如 AI 设置、配乐属性、画板工具）。", 11, UIKit.FAINT, true))


# ---------------------------------------------------------------------------
# 模块开关
# ---------------------------------------------------------------------------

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


# ---------------------------------------------------------------------------
# 快捷入口
# ---------------------------------------------------------------------------

func _goto_screen(screen_name: String) -> void:
	if not Hub.focus_screen(screen_name):
		_set_status("无法切换到「%s」主屏幕（请确认对应模块已启用）" % screen_name)
		return
	_set_status("已切换到顶栏「%s」" % screen_name)


func _open_settings() -> void:
	if app == null:
		_set_status("共享运行时尚未就绪，无法打开设置")
		return
	# 设置页位于 AI 助手（tablet_forge）右侧面板内，由 main_panel 的 ui_request 路由切到「设置」页
	if Hub.module_enabled("ai"):
		app.ui_request.emit("settings", {"section": "background"})
		_set_status("已打开右侧面板「设置」页（界面大小 / 字体 / 后台等）")
	else:
		_set_status("「AI 助手」模块已停用，启用后才能打开设置页")


func _open_ai_settings() -> void:
	if app == null:
		_set_status("共享运行时尚未就绪，无法打开 AI 设置")
		return
	app.ui_request.emit("ai_settings", {"section": "models"})
	_set_status("已请求打开 AI 设置")

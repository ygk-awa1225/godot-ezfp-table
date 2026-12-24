# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## 黑色极简 AI 面板：右侧停靠（半屏）/ 全屏；只负责 AI 对话、文字提醒、记忆、沙箱与设置。
## 项目规格 / 参考图标注 / 开发流程 / 七宗罪守则 在顶栏「开发」独立主屏幕（tablet_forge_lab）。
## 完整像素画板与配乐是 Godot 顶栏的独立主屏幕（由配套插件提供）。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const ChatView = preload("res://addons/tablet_forge/ui/chat_view.gd")
const DesignView = preload("res://addons/tablet_forge/ui/design_view.gd")
const MemoryView = preload("res://addons/tablet_forge/ui/memory_view.gd")
const SandboxView = preload("res://addons/tablet_forge/ui/sandbox_view.gd")
const SettingsView = preload("res://addons/tablet_forge/ui/settings_view.gd")
const QuickBoard = preload("res://addons/tablet_forge/ui/quick_board.gd")

signal mode_requested(mode: String)
signal close_requested
signal attention_needed
signal config_changed

const TAB_DEFS := [
	["chat", "对话"],
	["design", "提醒"],
	["memory", "记忆"],
	["sandbox", "沙箱"],
	["settings", "设置"]
]

var app
var bg_panel: PanelContainer
var header_title: Label
var model_btn: Button
var cost_btn: Button
var mcp_btn: Button
var mode_btn: Button
var close_btn: Button
var tab_btns: Dictionary = {}
var content_box: VBoxContainer
var chat
var design
var memory
var sandbox
var settings
var quick_board
var toast_panel: PanelContainer
var toast_label: Label
var views: Dictionary = {}

var current_tab: String = "chat"
var is_full: bool = false
var _toast_seq: int = 0
var _max_checked_approval: int = -1
var _fit_scale: float = -1.0


## 右侧停靠栏的基准设计宽度：面板内容按 320px 宽排版；实际停靠栏更窄或全局缩放调大时，
## 面板按自身宽度取「全局缩放」与「能放下的缩放」的较小值，保证不裁切、不横向溢出。
const DOCK_FIT_WIDTH := 330.0


func build(p_app) -> void:
	app = p_app
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	custom_minimum_size = Vector2(320, 260)
	_build_background()
	_build_header()
	_build_tabs()
	_build_content()
	_build_toast()
	_build_quick_board()
	_connect_signals()
	_refresh_chrome()
	var saved_tab := str(app.config_store.config.get("ui", {}).get("tab", "chat"))
	set_mode(str(app.config_store.config.get("ui", {}).get("mode", "half")))
	set_tab(saved_tab if views.has(saved_tab) else "chat")
	UIKit.auto_scale(self)
	UIKit.apply_tree(self)
	UIKit.refresh_font(self)
	call_deferred("_apply_responsive_scale")


func _ready() -> void:
	call_deferred("_refresh_chrome")
	if not visibility_changed.is_connected(_on_visibility_changed):
		visibility_changed.connect(_on_visibility_changed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_apply_responsive_scale.call_deferred()


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		_apply_responsive_scale.call_deferred()


func _apply_responsive_scale() -> void:
	if not is_inside_tree():
		return
	var w: float = size.x
	if w <= 0.0:
		return
	var target: float = minf(UIKit.ui_scale, maxf(0.78, w / DOCK_FIT_WIDTH))
	if absf(target - _fit_scale) < 0.004:
		return
	_fit_scale = target
	UIKit.apply_tree(self, target)


func _build_background() -> void:
	bg_panel = PanelContainer.new()
	bg_panel.add_theme_stylebox_override("panel", UIKit.style(UIKit.BG, 18, UIKit.BORDER, 1, Vector4(18, 12, 18, 14)))
	add_child(bg_panel)
	bg_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root_v := UIKit.vbox(10)
	bg_panel.add_child(root_v)


func _build_header() -> void:
	var root_v: VBoxContainer = bg_panel.get_child(0)
	var row := UIKit.hbox(10)
	var mark := PanelContainer.new()
	mark.add_theme_stylebox_override("panel", UIKit.style(UIKit.ACCENT, 9, Color(0, 0, 0, 0), 0, Vector4(0, 0, 0, 0)))
	mark.custom_minimum_size = Vector2(32, 42)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ml := UIKit.label("像", 16, UIKit.ON_ACCENT)
	ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ml.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ml.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.add_child(ml)
	row.add_child(mark)
	var tv := UIKit.vbox(0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title_lbl := UIKit.clip_label(UIKit.label("像素工坊", 16, UIKit.TEXT))
	title_lbl.tooltip_text = "像素工坊 Pixel Forge：顶栏「开发 · 画板 · 配乐 · 3D · 工具」+ 右侧 AI 助手"
	tv.add_child(title_lbl)
	row.add_child(tv)
	mode_btn = UIKit.button("全屏", "secondary", true)
	mode_btn.tooltip_text = "全屏专注；再点回到右侧停靠"
	mode_btn.pressed.connect(_toggle_mode)
	row.add_child(mode_btn)
	close_btn = UIKit.button("收起", "ghost", true)
	close_btn.tooltip_text = "回到右侧停靠栏"
	close_btn.pressed.connect(func(): close_requested.emit())
	close_btn.visible = false
	row.add_child(close_btn)
	root_v.add_child(row)

	var chips := UIKit.flow(6, 6)
	model_btn = UIKit.button("模型", "chip")
	model_btn.tooltip_text = "打开模型与计费设置"
	model_btn.pressed.connect(func(): _open_settings("models"))
	chips.add_child(model_btn)
	cost_btn = UIKit.button("本会话 $0.0000", "chip")
	cost_btn.tooltip_text = "本会话与累计花费（按设置里的单价估算）"
	cost_btn.pressed.connect(func(): _open_settings("models"))
	chips.add_child(cost_btn)
	mcp_btn = UIKit.button("MCP 0/0", "chip")
	mcp_btn.tooltip_text = "已连接 MCP 服务器数与可用工具数；点击管理"
	mcp_btn.pressed.connect(func(): _open_settings("mcp"))
	chips.add_child(mcp_btn)
	root_v.add_child(chips)


func _build_tabs() -> void:
	var root_v: VBoxContainer = bg_panel.get_child(0)
	# 五个页签固定一行均分宽度（图标 + 文字在窄停靠栏里不换行）。
	var nav := UIKit.hbox(2)
	nav.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for item in TAB_DEFS:
		var key := str(item[0])
		var b := UIKit.button(str(item[1]), "tab")
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(set_tab.bind(key))
		nav.add_child(b)
		tab_btns[key] = b
	root_v.add_child(nav)
	root_v.add_child(UIKit.hline())


func _build_content() -> void:
	var root_v: VBoxContainer = bg_panel.get_child(0)
	content_box = UIKit.vbox(0)
	content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_child(content_box)

	chat = ChatView.new()
	chat.build(app)
	content_box.add_child(chat)
	views["chat"] = chat

	design = DesignView.new()
	design.build(app)
	content_box.add_child(design)
	views["design"] = design

	memory = MemoryView.new()
	memory.build(app)
	content_box.add_child(memory)
	views["memory"] = memory

	sandbox = SandboxView.new()
	sandbox.build(app)
	content_box.add_child(sandbox)
	views["sandbox"] = sandbox

	settings = SettingsView.new()
	settings.build(app)
	content_box.add_child(settings)
	views["settings"] = settings


func _build_toast() -> void:
	toast_panel = UIKit.panel(UIKit.CARD3, 12, UIKit.BORDER, 1, Vector4(16, 10, 16, 10))
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_panel.z_index = 95
	toast_panel.anchor_left = 0.18
	toast_panel.anchor_right = 0.82
	toast_panel.anchor_top = 1.0
	toast_panel.anchor_bottom = 1.0
	toast_panel.offset_top = -64
	toast_panel.offset_bottom = -22
	toast_label = UIKit.label("", 13, UIKit.TEXT)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.clip_text = true
	toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_panel.add_child(toast_label)
	toast_panel.visible = false
	add_child(toast_panel)


func _build_quick_board() -> void:
	quick_board = QuickBoard.new()
	quick_board.build(app)
	add_child(quick_board)
	app.ui_handler = Callable(self, "_handle_ui_call")


func _handle_ui_call(method: String, args: Dictionary) -> Dictionary:
	if method == "quick_board":
		return await quick_board.ask(args)
	return {"ok": false, "error": "未知的界面调用：" + method}


func _connect_signals() -> void:
	chat.notify.connect(show_toast)
	design.notify.connect(show_toast)
	memory.notify.connect(show_toast)
	sandbox.notify.connect(show_toast)
	settings.notify.connect(show_toast)
	settings.config_changed.connect(_on_external_config_changed)
	chat.open_full_tool.connect(_open_full_tool)

	app.ui_request.connect(_on_ui_request)
	app.ledger.changed.connect(_refresh_chrome)
	app.agent.session_updated.connect(_refresh_chrome)
	app.agent.state_changed.connect(_on_agent_state)
	app.agent.turn_finished.connect(_on_turn_finished)
	app.memory.changed.connect(_refresh_chrome)
	app.mcp.changed.connect(_refresh_chrome)
	app.security.approval_changed.connect(_on_approval_changed)
	if not app.ui_scale_changed.is_connected(_on_ui_scale_changed):
		app.ui_scale_changed.connect(_on_ui_scale_changed)
	if not app.ui_font_changed.is_connected(_on_ui_font_changed):
		app.ui_font_changed.connect(_on_ui_font_changed)


func _on_ui_scale_changed() -> void:
	_fit_scale = -1.0
	_apply_responsive_scale()
	UIKit.auto_scale(self)
	_refresh_chrome()
	config_changed.emit()


func _on_ui_font_changed() -> void:
	UIKit.refresh_font(self)


func _on_external_config_changed() -> void:
	_refresh_chrome()
	config_changed.emit()


func _open_settings(section: String) -> void:
	set_tab("settings")
	settings._set_section(section)


func _toggle_mode() -> void:
	var target := "half" if is_full else "full"
	set_mode(target)
	app.config_store.config["ui"]["mode"] = target
	app.save_config()
	mode_requested.emit(target)


func set_mode(mode: String) -> void:
	is_full = mode == "full"
	if mode_btn != null:
		mode_btn.text = "半屏" if is_full else "全屏"
		mode_btn.tooltip_text = "当前全屏，点击回到右侧停靠" if is_full else "全屏专注模式"
	if close_btn != null:
		close_btn.visible = is_full


func set_tab(name: String) -> void:
	if not views.has(name):
		name = "chat"
	current_tab = name
	app.config_store.config["ui"]["tab"] = name
	for k in views.keys():
		views[k].visible = k == name
	for k in tab_btns.keys():
		if k == name:
			UIKit.set_tab_active(tab_btns[k])
		else:
			UIKit.set_tab_inactive(tab_btns[k])
	var v = views[name]
	if v.has_method("on_shown"):
		v.on_shown()
	_refresh_chrome()


func _on_ui_request(action: String, payload: Dictionary) -> void:
	if action == "ai_artifact":
		var kind := str(payload.get("kind", ""))
		var data: Dictionary = payload.get("data", {})
		set_tab("chat")
		chat.show_artifact(kind, data)
		show_toast("AI 更新了%s，对话区预览可直接修改" % ("图片" if kind == "image" else "配乐"))
	elif action == "ai_settings":
		_open_settings(str(payload.get("section", "models")))
		app.focus_panel_requested.emit("settings")
	elif action == "settings":
		_open_settings(str(payload.get("section", "models")))
		app.focus_panel_requested.emit("settings")
	elif action == "art_to_ai":
		app.focus_panel_requested.emit("chat")
		set_tab("chat")
		chat.send_art_to_ai(str(payload.get("path", "")), str(payload.get("note", "")), str(payload.get("kind", "pixel")))
	elif action == "music_changed":
		pass


func _open_full_tool(kind: String, payload: Dictionary) -> void:
	# 完整工具在 Godot 顶栏主屏幕；先把 AI 面板收回右侧停靠，再把对应文件交给工具。
	app.config_store.config["ui"]["mode"] = "half"
	app.save_config()
	set_mode("half")
	mode_requested.emit("half")
	app.open_tool.emit(kind, payload)


func _on_agent_state(_running: bool) -> void:
	_refresh_chrome()


func _on_turn_finished(_info: Dictionary) -> void:
	_refresh_chrome()


func _on_approval_changed() -> void:
	if app.security.has_pending():
		attention_needed.emit()
		if current_tab != "chat":
			set_tab("chat")
		chat.refresh_approval()
		show_toast("AI 正在请求权限或高危操作确认，请在对话区处理")
	_refresh_chrome()


func _refresh_chrome() -> void:
	if not is_inside_tree() or model_btn == null or app == null:
		return
	var cur: String = str(app.config_store.currency())
	var primary_id: String = app.config_store.primary_profile_id()
	var prof: Dictionary = app.config_store.profile(primary_id)
	var model_txt := str(prof.get("label", primary_id)) + " · " + str(prof.get("model", "?"))
	model_btn.text = "模型 · " + Util.truncate(model_txt, 26)
	model_btn.tooltip_text = "当前主模型：" + model_txt + "\n点击打开模型与计费设置"
	var session_cost := float(app.agent.session.get("cost", 0.0))
	cost_btn.text = "本会话 " + Util.format_money(session_cost, cur)
	for cn in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		cost_btn.add_theme_color_override(cn, UIKit.WARN)
	for cn in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		cost_btn.add_theme_color_override(cn, UIKit.WARN)
	var total_cost := float(app.ledger.data.get("total_cost", 0.0))
	var tokens: Dictionary = app.ledger.data.get("tokens", {})
	var hcalls := int(app.ledger.data.get("helper_calls", 0))
	cost_btn.tooltip_text = "本会话：%s\n累计：%s\n累计 tokens：输入 %d / 输出 %d（缓存命中 %d）\n省钱代理已处理 %d 次调用，花费 %s\n按设置中的单价估算，请以账单为准。" % [Util.format_money(session_cost, cur), Util.format_money(total_cost, cur), int(tokens.get("input", 0)), int(tokens.get("output", 0)), int(tokens.get("cached", 0)), hcalls, Util.format_money(float(app.ledger.data.get("helper_cost", 0.0)), cur)]
	var mcp_s: Dictionary = app.mcp.status_summary()
	mcp_btn.text = "MCP %d/%d · %d 工具" % [int(mcp_s.get("ready", 0)), int(mcp_s.get("enabled", 0)), int(mcp_s.get("tools", 0))]
	if tab_btns.has("memory"):
		tab_btns["memory"].text = "记忆 %d" % app.memory.count()


func show_toast(text: String, seconds: float = 2.8) -> void:
	if toast_panel == null or not is_inside_tree():
		return
	_toast_seq += 1
	var seq := _toast_seq
	toast_label.text = Util.truncate(text, 86)
	toast_panel.visible = true
	await get_tree().create_timer(seconds).timeout
	if seq == _toast_seq and is_instance_valid(toast_panel):
		toast_panel.visible = false


func on_shown_overlay() -> void:
	_refresh_chrome()
	_apply_tab_visibility()


func _apply_tab_visibility() -> void:
	# 期间 AI 可能更新过配乐/记忆，切回时让当前页刷新一次
	var v = views.get(current_tab, null)
	if v != null and v.has_method("on_shown"):
		v.on_shown()
	_refresh_chrome()


func before_hide() -> void:
	app.config_store.config["ui"]["tab"] = current_tab
	app.save_config()

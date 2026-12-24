# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
@tool
extends EditorPlugin
## 像素工坊 AI 插件：半屏 = Godot 右侧停靠面板（与检查器同区），全屏 = 覆盖编辑区的专注浮层。
## 完整画板 / 配乐由顶栏主屏幕插件提供（addons/tablet_forge_art、addons/tablet_forge_music），共用同一个 App。
## 本插件自身不占主屏幕标签。

const AppScript = preload("res://addons/tablet_forge_core/core/app.gd")
const MainPanel = preload("res://addons/tablet_forge/ui/main_panel.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")

const DOCK_TITLE := "AI 助手"
const MENU_DOCK := "打开 AI 助手（右侧停靠）"
const MENU_FULL := "全屏打开 AI 助手"

var app
var overlay: CanvasLayer
var panel
var _in_dock: bool = false
var _mode: String = "half"
var _keep_on_active: bool = false


func _enter_tree() -> void:
	AppScript.retain(self)
	add_tool_menu_item(MENU_DOCK, _open_dock_from_menu)
	add_tool_menu_item(MENU_FULL, _open_full_from_menu)
	call_deferred("_deferred_setup")


func _deferred_setup() -> void:
	if not is_inside_tree() or panel != null:
		return
	app = AppScript.shared()
	if app == null:
		push_error("像素工坊：无法创建共享运行时")
		return
	var base: Control = EditorInterface.get_base_control()
	if base == null:
		push_error("像素工坊：无法获取编辑器根控件")
		return
	overlay = CanvasLayer.new()
	overlay.name = "TabletForgeOverlay"
	overlay.layer = 140  # 高于五个主屏全屏层 130，主屏全屏时 AI 全屏仍可见
	overlay.visible = false
	base.add_child(overlay)

	panel = MainPanel.new()
	panel.name = DOCK_TITLE
	panel.visible = false
	panel.build(app)
	panel.close_requested.connect(_on_close_requested)
	panel.mode_requested.connect(_on_mode_requested)
	panel.attention_needed.connect(_on_attention_needed)
	panel.config_changed.connect(_on_config_changed)
	app.focus_panel_requested.connect(_on_focus_panel_requested)
	get_viewport().size_changed.connect(_layout_overlay)

	var cfg_mode := str(app.config_store.config.get("ui", {}).get("mode", "half"))
	_apply_mode("full" if cfg_mode == "full" else "half")
	call_deferred("_start_mcp")


func _start_mcp() -> void:
	if app == null:
		return
	await app.mcp.refresh_all()


# ---------------------------------------------------------------------------
# 模式：右侧停靠（半屏）/ 全屏浮层
# ---------------------------------------------------------------------------

func _apply_mode(mode: String) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	_mode = "full" if mode == "full" else "half"
	if _mode == "full":
		if _in_dock:
			remove_control_from_docks(panel)
			_in_dock = false
		if panel.get_parent() != overlay:
			if panel.get_parent() != null:
				panel.get_parent().remove_child(panel)
			overlay.add_child(panel)
		panel.set_mode("full")
		panel.visible = true
		overlay.visible = true
		_layout_overlay()
		panel.on_shown_overlay()
	else:
		overlay.visible = false
		if panel.get_parent() == overlay:
			overlay.remove_child(panel)
		if not _in_dock:
			panel.name = DOCK_TITLE
			panel.set_mode("half")
			panel.visible = true
			add_control_to_dock(DOCK_SLOT_RIGHT_UL, panel)
			_in_dock = true
		else:
			panel.set_mode("half")
			panel.visible = true
		panel.on_shown_overlay()
		call_deferred("_focus_dock_tab")
	_sync_keep_on()


func _focus_dock_tab() -> void:
	# 编辑器停靠区在插件进入后还要若干帧才建好，重试直到能把「AI 助手」页签切到前台。
	for _i in 12:
		await get_tree().process_frame
		if panel == null or not is_instance_valid(panel) or not _in_dock:
			return
		# 兼容 Godot 4.6 的 TabContainer 与 4.7 的 SideDockTabContainer（都有 set_current_tab）。
		var n: Node = panel.get_parent()
		while n != null:
			if n.has_method("set_current_tab"):
				var child: Node = panel
				while child != null and child.get_parent() != n:
					child = child.get_parent()
				if child != null and child.get_parent() == n:
					var idx := child.get_index()
					if n.has_method("get_tab_idx_from_control"):
						var real_idx: int = int(n.call("get_tab_idx_from_control", child))
						if real_idx >= 0:
							idx = real_idx
					n.call("set_current_tab", idx)
					if is_instance_valid(child) and (child as CanvasItem).visible:
						return
				break
			n = n.get_parent()


func _on_mode_requested(mode: String) -> void:
	_apply_mode(mode)


func _on_close_requested() -> void:
	if _mode == "full":
		app.config_store.config["ui"]["mode"] = "half"
		app.save_config()
		_apply_mode("half")


func _open_dock_from_menu() -> void:
	if app == null:
		return
	app.config_store.config["ui"]["mode"] = "half"
	app.save_config()
	_apply_mode("half")
	call_deferred("_focus_dock_tab")


func _open_full_from_menu() -> void:
	if app == null:
		return
	app.config_store.config["ui"]["mode"] = "full"
	app.save_config()
	_apply_mode("full")


func _on_focus_panel_requested(_tab: String) -> void:
	if app == null:
		return
	# 尊重用户当前的全屏 / 半屏选择，不因切标签强制改模式。
	if _mode != "full":
		_apply_mode("half")
	call_deferred("_focus_dock_tab")


func _on_attention_needed() -> void:
	if _mode == "full":
		overlay.visible = true
		_layout_overlay()
	else:
		if app != null:
			app.config_store.config["ui"]["mode"] = "half"
		_apply_mode("half")
		call_deferred("_focus_dock_tab")
	_sync_keep_on()


func _on_config_changed() -> void:
	_sync_keep_on()
	if panel != null and overlay != null and overlay.visible and _mode == "full":
		_layout_overlay()


# ---------------------------------------------------------------------------
# 全屏布局：占满编辑器主区域，上方让出主屏幕标签栏
# ---------------------------------------------------------------------------

func _layout_overlay() -> void:
	if panel == null or not is_instance_valid(panel) or overlay == null or _mode != "full":
		return
	var vp := get_viewport()
	if vp == null:
		return
	var sz: Vector2 = vp.get_visible_rect().size
	var bar_top := 44.0
	var ms := EditorInterface.get_editor_main_screen()
	if ms != null and is_instance_valid(ms):
		var gr: Rect2 = ms.get_global_rect()
		if gr.position.y > 4.0 and gr.position.y < sz.y * 0.35:
			bar_top = gr.position.y
		elif gr.size.y > 0.0:
			bar_top = maxf(sz.y - gr.size.y, 0.0)
	bar_top = clampf(bar_top, 0.0, sz.y * 0.3)
	var margin := 6.0
	var top := bar_top + 4.0
	panel.position = Vector2(margin, top)
	panel.size = Vector2(maxf(sz.x - margin * 2.0, 300.0), maxf(sz.y - top - margin, 260.0))


# ---------------------------------------------------------------------------
# 亮屏守护与生命周期
# ---------------------------------------------------------------------------

func _sync_keep_on() -> void:
	if app == null:
		return
	var bg_cfg: Dictionary = app.config_store.config.get("background", {})
	var keep_enabled: bool = bool(bg_cfg.get("keep_screen_on", true))
	var panel_visible: bool = panel != null and is_instance_valid(panel) and panel.is_visible_in_tree()
	var overlay_visible: bool = overlay != null and overlay.visible
	var agent_running: bool = bool(app.agent.running)
	var want: bool = keep_enabled and (overlay_visible or panel_visible or agent_running)
	if want:
		DisplayServer.screen_set_keep_on(true)
		_keep_on_active = true
	elif _keep_on_active:
		DisplayServer.screen_set_keep_on(false)
		_keep_on_active = false


func _notification(what: int) -> void:
	if app == null:
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if bool(app.config_store.config.get("background", {}).get("autosave_on_focus_out", true)):
			app.agent.save_now()
			app.save_config()
		_sync_keep_on()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_sync_keep_on()
		if panel != null and is_instance_valid(panel):
			panel._refresh_chrome()


func _exit_tree() -> void:
	remove_tool_menu_item(MENU_DOCK)
	remove_tool_menu_item(MENU_FULL)
	if app != null:
		if app.focus_panel_requested.is_connected(_on_focus_panel_requested):
			app.focus_panel_requested.disconnect(_on_focus_panel_requested)
		if panel != null and is_instance_valid(panel) and overlay != null and overlay.visible:
			panel.before_hide()
		app.agent.save_now()
		app.agent.cancel()
		app.ui_handler = Callable()
	if _keep_on_active:
		DisplayServer.screen_set_keep_on(false)
		_keep_on_active = false
	if panel != null and is_instance_valid(panel):
		if _in_dock:
			remove_control_from_docks(panel)
			_in_dock = false
		if panel.get_parent() != null:
			panel.get_parent().remove_child(panel)
		panel.free()
	panel = null
	if overlay != null and is_instance_valid(overlay):
		overlay.free()
	overlay = null
	app = null
	AppScript.release(self)

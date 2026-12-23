# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
@tool
extends EditorPlugin
## FPMakers 总控：像素工坊的粘合层，本身是顶栏「总控」主屏幕（不再是左侧停靠面板）。
## 六个功能模块各自是独立 EditorPlugin（tablet_forge / _lab / _art / _music / _3d / _tools）；
## 本插件负责：模块登记、实时开关（写回 project.godot）与主屏幕跳转；
## 界面 / 字体 / 后台 / 启动等统一设置位于「设置」页，总控页只留开关。首次启用会自动开启共享内核与所有已安装模块，之后只需启用本插件。

const Hub = preload("res://addons/fpmakers/hub.gd")
const HubPanel = preload("res://addons/fpmakers/hub_panel.gd")
const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const AppScript = preload("res://addons/tablet_forge_core/core/app.gd")

const SCREEN_NAME := "总控"
const SCREEN_TITLE := "PixelForgeFpmakersScreen"
const MENU_OPEN := "FPMakers 总控（模块开关）"
const SETUP_MARK := "fpmakers/setup_done"

var app
var panel: PanelContainer
var root: PanelContainer
var _margin: MarginContainer
var _ds_ready: bool = false


func _has_main_screen() -> bool:
	return true


func _get_plugin_name() -> String:
	return SCREEN_NAME


func _get_plugin_icon():
	return null


func _enter_tree() -> void:
	AppScript.retain(self)
	app = AppScript.shared()
	add_tool_menu_item(MENU_OPEN, _open_hub)
	_build_view()
	call_deferred("_deferred_setup")


func _deferred_setup() -> void:
	if not is_inside_tree():
		return
	_ds_ready = true
	_bootstrap_plugins()
	if app != null and not app.ui_request.is_connected(_on_ui_request):
		app.ui_request.connect(_on_ui_request)


## 首次启用时自动开通内核与全部已安装模块；同时保证共享内核处于开启状态。
func _bootstrap_plugins() -> void:
	if not Engine.is_editor_hint():
		return
	if Hub.cfg_exists(Hub.CORE_CFG) and not Hub.plugin_enabled(Hub.CORE_CFG):
		Hub.set_plugin_enabled(Hub.CORE_CFG, true)
	var first_run: bool = not ProjectSettings.has_setting(SETUP_MARK)
	if first_run:
		# 只有当目前一个功能模块都没开启时，才按「只启用了 FPMakers」处理并自动全开；
		# 已有用户手动选择则保持原样。
		if Hub.none_modules_enabled():
			for m in Hub.available_modules():
				if not Hub.plugin_enabled(str(m.get("cfg", ""))):
					Hub.set_module_enabled(str(m.get("id", "")), true)
		ProjectSettings.set_setting(SETUP_MARK, true)
		ProjectSettings.save()


func _build_view() -> void:
	if root != null and is_instance_valid(root):
		return
	root = PanelContainer.new()
	root.name = SCREEN_TITLE
	root.add_theme_stylebox_override("panel", UIKit.style(UIKit.BG, 0, Color(0, 0, 0, 0), 0, Vector4(0, 0, 0, 0)))
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.visible = false
	_margin = MarginContainer.new()
	_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_margin.add_theme_constant_override("margin_left", 12)
	_margin.add_theme_constant_override("margin_right", 12)
	_margin.add_theme_constant_override("margin_top", 8)
	_margin.add_theme_constant_override("margin_bottom", 8)
	root.add_child(_margin)
	panel = HubPanel.new()
	panel.name = "FPMakersHub"
	panel.build(app)
	_margin.add_child(panel)
	EditorInterface.get_editor_main_screen().add_child(root)


func _make_visible(visible: bool) -> void:
	if root != null and is_instance_valid(root):
		root.visible = visible
	if visible and panel != null and is_instance_valid(panel):
		panel.refresh()


func _open_hub() -> void:
	if root == null or not is_instance_valid(root):
		return
	if Engine.is_editor_hint() and EditorInterface.has_method("set_main_screen_editor"):
		EditorInterface.set_main_screen_editor(SCREEN_NAME)
	root.visible = true
	if panel != null and is_instance_valid(panel):
		panel.refresh()


func _on_ui_request(action: String, _payload: Dictionary) -> void:
	if action == "open_fpmakers":
		call_deferred("_open_hub")


func _exit_tree() -> void:
	remove_tool_menu_item(MENU_OPEN)
	if app != null and app.ui_request.is_connected(_on_ui_request):
		app.ui_request.disconnect(_on_ui_request)
	if panel != null and is_instance_valid(panel):
		if panel.get_parent() != null:
			panel.get_parent().remove_child(panel)
		panel.free()
	panel = null
	if root != null and is_instance_valid(root):
		if root.get_parent() != null:
			root.get_parent().remove_child(root)
		root.free()
	root = null
	app = null
	AppScript.release(self)

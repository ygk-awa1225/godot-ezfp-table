# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
@tool
extends EditorPlugin
## 顶栏「开发」主屏幕：工作台主页面。先在「项目」页定项目主要内容 / 范围 / 发布标准，
## 再到「画布」拆节点与步骤；另有参考图标注、AI 与统计。打开编辑器默认切到本页。
## 支持全屏（盖住编辑器两侧面板），与 AI 助手 / 画板 / 配乐共用同一个 App。

const AppScript = preload("res://addons/tablet_forge_core/core/app.gd")
const LabView = preload("res://addons/tablet_forge_lab/lab_view.gd")
const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")

var app
var root: PanelContainer
var view
var _fs_layer: CanvasLayer
var _fs_bg: PanelContainer
var _fs_margin: MarginContainer
var _fs_on: bool = false
var _orig_parent: Node
var _orig_index: int = 0
var _auto_fs_done: bool = false
var _user_exited_fs: bool = false


func _has_main_screen() -> bool:
	return true


func _get_plugin_name() -> String:
	return "开发"


func _get_plugin_icon():
	# 不在主屏幕放图标，避免占空间；关于信息在 AI 面板「设置 → 关于」。
	return null


func _enter_tree() -> void:
	AppScript.retain(self)
	app = AppScript.shared()
	root = PanelContainer.new()
	root.name = "PixelForgeLabScreen"
	root.add_theme_stylebox_override("panel", UIKit.style(UIKit.BG, 0, Color(0, 0, 0, 0), 0, Vector4(0, 0, 0, 0)))
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.visible = false
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 6)
	root.add_child(margin)
	view = LabView.new()
	margin.add_child(view)
	EditorInterface.get_editor_main_screen().add_child(root)
	if app != null:
		view.build(app)
		app.dev_page_view = view
		view.fullscreen_requested.connect(_on_view_fullscreen)
		app.open_tool.connect(_on_open_tool)
		if not app.ui_scale_changed.is_connected(_on_ui_scale_changed):
			app.ui_scale_changed.connect(_on_ui_scale_changed)
		if not app.data_changed.is_connected(_on_data_changed):
			app.data_changed.connect(_on_data_changed)
	# 开发页是整个工作台的主页面：编辑器打开后默认切到「开发」。
	call_deferred("_select_lab_as_main_screen")


func _select_lab_as_main_screen() -> void:
	# 是否默认进「开发」由设置页 startup.start_in_lab 控制（默认开启）。
	if app != null and not bool(app.app_setting("start_in_lab", false)):
		return
	# 编辑器会在插件进入后恢复上次布局（可能切回原生 2D/3D），等布局就绪再切回开发页。
	await get_tree().process_frame
	await get_tree().create_timer(0.35).timeout
	if is_inside_tree() and root != null and is_instance_valid(root):
		EditorInterface.set_main_screen_editor("开发")


func _on_data_changed(_kind: String) -> void:
	if view != null and is_instance_valid(view):
		view._refresh_all()


func _make_visible(visible: bool) -> void:
	if root == null or not is_instance_valid(root):
		return
	root.visible = visible
	if not visible:
		if _fs_on:
			_set_fullscreen(false)
		_auto_fs_done = false
	if visible and view != null:
		view.on_shown()
		_maybe_auto_fullscreen()


func _maybe_auto_fullscreen() -> void:
	if _auto_fs_done or _user_exited_fs or _fs_on:
		return
	_auto_fs_done = true
	if app != null and not bool(app.app_setting("auto_fullscreen_touch", true)):
		return
	if OS.get_name() == "Android" or DisplayServer.is_touchscreen_available():
		call_deferred("_set_fullscreen", true)


func _on_ui_scale_changed() -> void:
	if root != null and is_instance_valid(root):
		UIKit.apply_tree(root)
	if view != null and is_instance_valid(view):
		UIKit.apply_tree(view)


func _ensure_fs() -> void:
	if _fs_layer != null and is_instance_valid(_fs_layer):
		return
	var base: Control = EditorInterface.get_base_control()
	if base == null:
		return
	_fs_layer = CanvasLayer.new()
	_fs_layer.name = "PixelForgeLabFullscreen"
	_fs_layer.layer = 130
	base.add_child(_fs_layer)
	_fs_bg = PanelContainer.new()
	_fs_bg.add_theme_stylebox_override("panel", UIKit.style(UIKit.BG, 0, Color(0, 0, 0, 0), 0, Vector4(0, 0, 0, 0)))
	_fs_bg.mouse_filter = Control.MOUSE_FILTER_STOP
	_fs_layer.add_child(_fs_bg)
	_fs_margin = MarginContainer.new()
	_fs_margin.add_theme_constant_override("margin_left", 10)
	_fs_margin.add_theme_constant_override("margin_right", 10)
	_fs_margin.add_theme_constant_override("margin_top", 8)
	_fs_margin.add_theme_constant_override("margin_bottom", 8)
	_fs_bg.add_child(_fs_margin)
	_fs_layer.visible = false
	if not get_viewport().size_changed.is_connected(_sync_fs_size):
		get_viewport().size_changed.connect(_sync_fs_size)


func _sync_fs_size() -> void:
	if _fs_bg == null or not is_instance_valid(_fs_bg) or _fs_layer == null or not is_instance_valid(_fs_layer):
		return
	var base: Control = EditorInterface.get_base_control()
	if base == null:
		return
	_fs_bg.position = Vector2.ZERO
	_fs_bg.size = base.size
	_fs_margin.position = Vector2.ZERO
	_fs_margin.size = base.size


func _on_view_fullscreen(on: bool) -> void:
	if not on:
		_user_exited_fs = true
	_set_fullscreen(on)


func _set_fullscreen(on: bool) -> void:
	_ensure_fs()
	if _fs_layer == null or view == null or not is_instance_valid(view):
		return
	if on == _fs_on:
		return
	if on:
		if root == null or not is_instance_valid(root):
			return
		# 移动整个 root 容器（view 始终留在场景树里，不会触发 _exit_tree 等收尾）
		_orig_parent = root.get_parent()
		_orig_index = root.get_index()
		if root.get_parent() != null:
			root.get_parent().remove_child(root)
		root.visible = true
		_fs_margin.add_child(root)
		_fs_layer.visible = true
		_sync_fs_size()
		_fs_on = true
	else:
		_fs_layer.visible = false
		if root != null and is_instance_valid(root):
			if root.get_parent() == _fs_margin:
				_fs_margin.remove_child(root)
			var target: Node = _orig_parent if (_orig_parent != null and is_instance_valid(_orig_parent)) else EditorInterface.get_editor_main_screen()
			if root.get_parent() != target:
				target.add_child(root)
				target.move_child(root, clampi(_orig_index, 0, target.get_child_count() - 1))
		_fs_on = false
	if view != null:
		view.set_fullscreen_state(_fs_on)
	UIKit.apply_tree(root)


func _on_open_tool(kind: String, _payload: Dictionary) -> void:
	if kind != "lab":
		return
	call_deferred("_open_pending")


func _open_pending() -> void:
	if root == null or not is_instance_valid(root):
		return
	EditorInterface.set_main_screen_editor("开发")
	root.visible = true
	if view != null:
		await get_tree().process_frame
		view.on_shown()
	_maybe_auto_fullscreen()


func _exit_tree() -> void:
	if app != null:
		if app.open_tool.is_connected(_on_open_tool):
			app.open_tool.disconnect(_on_open_tool)
		if app.ui_scale_changed.is_connected(_on_ui_scale_changed):
			app.ui_scale_changed.disconnect(_on_ui_scale_changed)
		if app.data_changed.is_connected(_on_data_changed):
			app.data_changed.disconnect(_on_data_changed)
	if view != null and is_instance_valid(view):
		if view.get_parent() != null:
			view.get_parent().remove_child(view)
		view.free()
	if _fs_layer != null and is_instance_valid(_fs_layer):
		if _fs_layer.get_parent() != null:
			_fs_layer.get_parent().remove_child(_fs_layer)
		_fs_layer.free()
	_fs_layer = null
	_fs_bg = null
	_fs_margin = null
	if root != null and is_instance_valid(root):
		if root.get_parent() != null:
			root.get_parent().remove_child(root)
		root.free()
	root = null
	view = null
	if app != null:
		app.dev_page_view = null
	app = null
	AppScript.release(self)

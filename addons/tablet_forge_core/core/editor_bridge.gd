# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Node
## 编辑器与核心层之间的薄桥：承载异步请求节点，并把文件系统/场景/设置刷新回调接到 App。
## 由主插件与顶栏工具插件共用（挂在 EditorInterface.get_base_control() 下，名称为 TabletForgeHost）。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")


static func obtain(base: Control) -> Node:
	if base == null:
		return null
	var existing: Node = base.get_node_or_null("TabletForgeHost")
	if existing != null:
		return existing
	var bridge: Node = new()
	bridge.name = "TabletForgeHost"
	base.add_child(bridge)
	return bridge


var _bound_app = null


func _ready() -> void:
	# 帧率守卫的唯一心跳来源：桥节点常驻，插件全关也不会有人重复统计
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	probe_audio.call_deferred()


func _process(delta: float) -> void:
	UIKit.perf_tick(delta)
	_probe_cd -= delta
	if _probe_cd <= 0.0:
		_probe_cd = 5.0
		UIKit.probe_audio_output()


var _probe_cd: float = 10.0


func probe_audio() -> void:
	UIKit.probe_audio_output()


func bind_app(p_app) -> void:
	_bound_app = p_app
	p_app.set_editor_callbacks(Callable(self, "_on_scan"), Callable(self, "_on_reload_scene"), Callable(self, "_on_settings_changed"))


func _notification(what: int) -> void:
	# 不依赖 AI 插件：只启用顶栏工具插件时，切后台同样自动保存工程数据。
	if _bound_app == null:
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		var bg: Dictionary = _bound_app.config_store.config.get("background", {})
		if typeof(bg) == TYPE_DICTIONARY and bool(bg.get("autosave_on_focus_out", true)):
			if _bound_app.get("agent") != null and _bound_app.agent != null:
				_bound_app.agent.save_now()
			# 配乐等延迟保存的改动在切后台时必须立即落盘，避免移动端丢数据
			for key in ["music", "blockout3d", "levels", "sfx", "namespaces", "pixel_scene", "paper_scene", "vcmd", "memory", "ledger"]:
				var obj = _bound_app.get(key)
				if obj == null:
					continue
				if key == "music":
					obj.save_pattern()
				elif obj.has_method("save_data"):
					obj.save_data()
				elif obj.has_method("save_items"):
					obj.save_items()
				elif obj.has_method("save_store"):
					obj.save_store()
			_bound_app.save_config()


func _on_scan() -> void:
	call_deferred("_do_scan_files")


func _do_scan_files() -> void:
	if not is_inside_tree():
		return
	var fs = EditorInterface.get_resource_filesystem()
	if fs != null:
		fs.scan()


func _on_reload_scene(res_path: String) -> void:
	call_deferred("_do_reload_scene", res_path)


func _do_reload_scene(res_path: String) -> void:
	if not is_inside_tree():
		return
	var open_scenes: PackedStringArray = EditorInterface.get_open_scenes()
	if res_path == "":
		for p in open_scenes:
			EditorInterface.reload_scene_from_path(p)
		return
	var res_ready := res_path
	if not res_ready.begins_with("res://"):
		res_ready = Util.abs_to_res(Util.canonical_path(res_path), Util.canonical_path(ProjectSettings.globalize_path("res://")))
	if open_scenes.has(res_ready):
		EditorInterface.reload_scene_from_path(res_ready)


func _on_settings_changed() -> void:
	call_deferred("_do_settings_changed")


func _do_settings_changed() -> void:
	# AI 改了项目设置后，让编辑器重新扫描并刷新打开的场景。
	if not is_inside_tree():
		return
	var fs = EditorInterface.get_resource_filesystem()
	if fs != null:
		fs.scan()
	for p in EditorInterface.get_open_scenes():
		EditorInterface.reload_scene_from_path(p)
	if _bound_app != null:
		_bound_app.notify_files_changed()

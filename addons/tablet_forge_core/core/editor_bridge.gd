# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Node
## 编辑器与核心层之间的薄桥：承载异步请求节点，并把文件系统/场景/设置刷新回调接到 App。
## 由主插件与顶栏工具插件共用（挂在 EditorInterface.get_base_control() 下，名称为 TabletForgeHost）。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")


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


func bind_app(p_app) -> void:
	p_app.set_editor_callbacks(Callable(self, "_on_scan"), Callable(self, "_on_reload_scene"), Callable(self, "_on_settings_changed"))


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
	# 顶栏工具的刷新由各自插件负责；这里只需触发 settings 自定义通知，供面板同步。
	pass

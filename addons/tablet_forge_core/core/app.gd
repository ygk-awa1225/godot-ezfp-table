# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 像素工坊共享运行时：每个打开的工程一份上下文，统一管理配置、项目内数据目录
## 与配乐 / 3D 白盒 / 音效库 / 关卡 / 命名空间 / 像素场景 / 纸艺场景引擎。
## 所有工具数据都写在工程目录 res://.tablet_forge/ 下，随项目一起提交与迁移。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const ConfigStore = preload("res://addons/tablet_forge_core/core/config.gd")
const MusicStudio = preload("res://addons/tablet_forge_core/core/music_studio.gd")
const Blockout3D = preload("res://addons/tablet_forge_core/core/blockout3d.gd")
const PixelScene = preload("res://addons/tablet_forge_core/core/pixel_scene.gd")
const PaperScene = preload("res://addons/tablet_forge_core/core/paper_scene.gd")
const SfxLibrary = preload("res://addons/tablet_forge_core/core/sfx_library.gd")
const LevelStore = preload("res://addons/tablet_forge_core/core/level_store.gd")
const NamespaceRegistry = preload("res://addons/tablet_forge_core/core/namespace_registry.gd")
const EditorBridge = preload("res://addons/tablet_forge_core/core/editor_bridge.gd")
const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")

signal ui_request(action: String, payload: Dictionary)
signal files_changed
signal open_tool(kind: String, payload: Dictionary)
signal ui_scale_changed
signal ui_font_changed

var host: Node
var project_root: String = ""
var data_dir: String = ""
var boards_dir: String = ""
var config_store
var music
var blockout3d
var sfx
var levels
var namespaces
var pixel_scene
var paper_scene

var _scan_cb: Callable = Callable()
var _reload_scene_cb: Callable = Callable()
var _settings_changed_cb: Callable = Callable()

static var _shared = null
static var _users: Array = []


static func shared():
	# 顶栏各工具插件共用同一个 App（同一份配置、数据目录与引擎）。
	if _shared != null and _shared.host != null and is_instance_valid(_shared.host) and _shared.host.is_inside_tree():
		return _shared
	var base: Control = EditorInterface.get_base_control()
	if base == null:
		return null
	var bridge: Node = EditorBridge.obtain(base)
	if bridge == null:
		return null
	_shared = new(bridge)
	bridge.bind_app(_shared)
	return _shared


## 每个启用插件进入时登记自己；最后一个插件退出时统一释放共享运行时，避免静态持有造成退出泄漏。
static func retain(plugin: Object) -> void:
	if plugin != null and not _users.has(plugin):
		_users.append(plugin)


static func release(plugin: Object) -> void:
	_users.erase(plugin)
	if _users.is_empty() and _shared != null:
		var dead = _shared
		_shared = null
		if dead != null and is_instance_valid(dead):
			dead.dispose()
		UIKit.cleanup_static()


func dispose() -> void:
	_scan_cb = Callable()
	_reload_scene_cb = Callable()
	_settings_changed_cb = Callable()
	if host != null and is_instance_valid(host):
		if host.get_parent() != null:
			host.get_parent().remove_child(host)
		host.free()
	host = null
	config_store = null
	music = null
	blockout3d = null
	sfx = null
	levels = null
	namespaces = null
	pixel_scene = null
	paper_scene = null


func _init(p_host: Node) -> void:
	host = p_host
	project_root = Util.norm_for_compare(ProjectSettings.globalize_path("res://"))
	# 插件数据全部写进工程目录 res://.tablet_forge/（随项目提交、换机不丢）。
	data_dir = project_root.path_join(".tablet_forge")
	boards_dir = data_dir.path_join("boards")
	if not DirAccess.dir_exists_absolute(data_dir):
		DirAccess.make_dir_recursive_absolute(data_dir)
	if not DirAccess.dir_exists_absolute(boards_dir):
		DirAccess.make_dir_recursive_absolute(boards_dir)
	config_store = ConfigStore.new(project_root)
	UIKit.set_ui_scale(ui_scale())
	UIKit.set_font_pack(ui_font_pack(), ui_font_file())
	music = MusicStudio.new(data_dir)
	sfx = SfxLibrary.new(project_root)
	levels = LevelStore.new(project_root)
	namespaces = NamespaceRegistry.new(project_root)
	blockout3d = Blockout3D.new(project_root)
	pixel_scene = PixelScene.new(project_root)
	paper_scene = PaperScene.new(project_root)


func set_editor_callbacks(on_scan: Callable, on_reload_scene: Callable, on_settings_changed: Callable) -> void:
	_scan_cb = on_scan
	_reload_scene_cb = on_reload_scene
	_settings_changed_cb = on_settings_changed


func notify_files_changed() -> void:
	if _scan_cb.is_valid():
		_scan_cb.call()
	files_changed.emit()


func notify_scene_changed(res_path: String) -> void:
	if _reload_scene_cb.is_valid():
		_reload_scene_cb.call(res_path)


func notify_project_settings_changed() -> void:
	if _settings_changed_cb.is_valid():
		_settings_changed_cb.call()


func save_config() -> bool:
	return config_store.save()


## 界面缩放：配置值 0 = 自动（Android / 触屏 130%，桌面 100%）；范围 70%–200%。
func ui_scale() -> float:
	var raw: float = float(config_store.config.get("ui", {}).get("scale", 0))
	if raw <= 0.01:
		if OS.get_name() == "Android" or DisplayServer.is_touchscreen_available():
			raw = 1.3
		else:
			raw = 1.0
	return clampf(raw, 0.7, 2.0)


func set_ui_scale(v: float) -> void:
	var ui: Dictionary = config_store.config.get("ui", {})
	ui["scale"] = clampf(v, 0.0, 2.0)
	config_store.config["ui"] = ui
	save_config()
	UIKit.set_ui_scale(ui_scale())
	ui_scale_changed.emit()


## 字体包：default / sans / serif / kai / mono / custom；字体文件写 ui.font_file。
func ui_font_pack() -> String:
	return str(config_store.config.get("ui", {}).get("font", "default"))


func ui_font_file() -> String:
	return str(config_store.config.get("ui", {}).get("font_file", ""))


## 切换字体包；失败时保留原字体并回滚 UIKit 状态，last_font_error 在 UIKit.last_font_error。
func set_ui_font(pack: String, file_path: String = "") -> bool:
	var ok: bool = UIKit.set_font_pack(pack, file_path)
	if not ok:
		return false
	var ui: Dictionary = config_store.config.get("ui", {})
	ui["font"] = pack if pack != "" else "default"
	ui["font_file"] = file_path.strip_edges()
	config_store.config["ui"] = ui
	save_config()
	ui_font_changed.emit()
	return true


func data_path(rel: String) -> String:
	return data_dir.path_join(rel)

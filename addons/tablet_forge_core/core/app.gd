# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 插件运行时总装：一份项目上下文，把权限、沙箱、记忆、会话、模型、MCP、内置工具与配乐/图像能力接在一起。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const ConfigStore = preload("res://addons/tablet_forge_core/core/config.gd")
const Security = preload("res://addons/tablet_forge_core/core/security.gd")
const Sandbox = preload("res://addons/tablet_forge_core/core/sandbox.gd")
const Ledger = preload("res://addons/tablet_forge_core/core/ledger.gd")
const MemoryStore = preload("res://addons/tablet_forge_core/core/memory.gd")
const SessionStore = preload("res://addons/tablet_forge_core/core/session_store.gd")
const McpClient = preload("res://addons/tablet_forge_core/core/mcp.gd")
const Providers = preload("res://addons/tablet_forge_core/core/providers.gd")
const MusicStudio = preload("res://addons/tablet_forge_core/core/music_studio.gd")
const VirtualCmd = preload("res://addons/tablet_forge_core/core/vcmd.gd")
const Blockout3D = preload("res://addons/tablet_forge_core/core/blockout3d.gd")
const PixelScene = preload("res://addons/tablet_forge_core/core/pixel_scene.gd")
const PaperScene = preload("res://addons/tablet_forge_core/core/paper_scene.gd")
const SkillsLibrary = preload("res://addons/tablet_forge_core/core/skills_library.gd")
const SfxLibrary = preload("res://addons/tablet_forge_core/core/sfx_library.gd")
const LevelStore = preload("res://addons/tablet_forge_core/core/level_store.gd")
const Updater = preload("res://addons/tablet_forge_core/core/updater.gd")
const NamespaceRegistry = preload("res://addons/tablet_forge_core/core/namespace_registry.gd")
const ToolRegistry = preload("res://addons/tablet_forge_core/core/tools.gd")
const AgentLoop = preload("res://addons/tablet_forge_core/core/agent.gd")
const EditorBridge = preload("res://addons/tablet_forge_core/core/editor_bridge.gd")
const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")

signal ui_request(action: String, payload: Dictionary)
signal files_changed
signal data_changed(kind: String)
signal open_tool(kind: String, payload: Dictionary)
signal focus_panel_requested(tab: String)
signal ui_scale_changed
signal ui_font_changed
## 在线更新状态变化（设置页「安装更新」与各插件共用同一份进度）。
signal update_state_changed(info: Dictionary)

var host: Node
var project_root: String = ""
var data_dir: String = ""
var boards_dir: String = ""
var config_store
var security
var sandbox
var ledger
var memory
var session_store
var mcp
var providers
var music
var vcmd
var blockout3d
var sfx
var levels
var namespaces
var updater
var pixel_scene
var paper_scene
var skills
var tools
var agent
var dev_page_view = null ## 顶栏「开发」主屏幕实例，供 AI 每轮读取整个开发页数据
var ui_handler: Callable = Callable()

var _scan_cb: Callable = Callable()
var _reload_scene_cb: Callable = Callable()
var _settings_changed_cb: Callable = Callable()

static var _shared = null
static var _users: Array = []


static func shared():
	# 主插件与顶栏「画板 / 配乐」插件共用同一个 App（同一份配置、沙箱、配乐与 AI 会话）。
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
	# 断开 RefCounted 之间的循环引用（App <-> Agent / Tools）并释放节点与回调。
	if agent != null:
		agent.cancel()
		agent.save_now()
		agent.app = null
		agent = null
	if tools != null:
		tools.app = null
		tools = null
	ui_handler = Callable()
	_scan_cb = Callable()
	_reload_scene_cb = Callable()
	_settings_changed_cb = Callable()
	if host != null and is_instance_valid(host):
		if host.get_parent() != null:
			host.get_parent().remove_child(host)
		host.free()
	host = null
	config_store = null
	security = null
	sandbox = null
	ledger = null
	memory = null
	session_store = null
	mcp = null
	providers = null
	music = null
	vcmd = null
	blockout3d = null
	sfx = null
	levels = null
	namespaces = null
	pixel_scene = null
	paper_scene = null
	skills = null
	updater = null


func _init(p_host: Node) -> void:
	host = p_host
	project_root = Util.norm_for_compare(ProjectSettings.globalize_path("res://"))
	data_dir = project_root.path_join(".tablet_forge")
	boards_dir = data_dir.path_join("boards")
	if not DirAccess.dir_exists_absolute(data_dir):
		DirAccess.make_dir_recursive_absolute(data_dir)
	if not DirAccess.dir_exists_absolute(boards_dir):
		DirAccess.make_dir_recursive_absolute(boards_dir)
	config_store = ConfigStore.new(project_root)
	UIKit.set_ui_scale(ui_scale())
	UIKit.set_font_pack(ui_font_pack(), ui_font_file())
	_apply_perf_setting()
	ledger = Ledger.new(data_dir)
	sandbox = Sandbox.new(config_store, data_dir)
	security = Security.new(config_store, data_dir)
	memory = MemoryStore.new(config_store, data_dir)
	session_store = SessionStore.new(data_dir)
	mcp = McpClient.new(config_store, host)
	providers = Providers.new(config_store, host, ledger)
	music = MusicStudio.new(data_dir)
	vcmd = VirtualCmd.new(data_dir)
	sfx = SfxLibrary.new(project_root)
	levels = LevelStore.new(project_root)
	namespaces = NamespaceRegistry.new(project_root)
	blockout3d = Blockout3D.new(project_root)
	pixel_scene = PixelScene.new(project_root)
	paper_scene = PaperScene.new(project_root)
	skills = SkillsLibrary.new(project_root)
	updater = Updater.new(self)
	updater.state_changed.connect(_on_updater_state)
	tools = ToolRegistry.new(self)
	agent = AgentLoop.new(self)
	agent.load_or_create()


func _on_updater_state(info: Dictionary) -> void:
	update_state_changed.emit(info)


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


## 启动时把「性能模式」设置交给 UIKit（强制开启 / 自动判定）；掉帧守卫本身由 EditorBridge 每帧喂入。
func _apply_perf_setting() -> void:
	var bg = config_store.config.get("background", {})
	var forced := bool(bg.get("perf_low", false)) if typeof(bg) == TYPE_DICTIONARY else false
	UIKit.set_perf_force(forced)


## 设置页改性能模式时调用
func set_perf_low(on: bool) -> void:
	_apply_perf_setting()
	ui_scale_changed.emit()


## 共用启动 / 全屏等行为开关（写入 config 的 startup 段，设置页与各顶栏插件共用）。
func app_setting(key: String, fallback = null):
	var seg: Dictionary = config_store.config.get("startup", {})
	if typeof(seg) != TYPE_DICTIONARY:
		return fallback
	return seg.get(key, fallback)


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
		# UIKit.set_font_pack 失败时不改动已生效字体，这里也不写配置（last_font_error 留给调用方提示）
		return false
	var ui: Dictionary = config_store.config.get("ui", {})
	ui["font"] = pack if pack != "" else "default"
	ui["font_file"] = file_path.strip_edges()
	config_store.config["ui"] = ui
	save_config()
	ui_font_changed.emit()
	return true


func set_ui_preview(kind: String, payload: Dictionary) -> void:
	ui_request.emit("ai_artifact", {"kind": kind, "data": payload})


func data_path(rel: String) -> String:
	return data_dir.path_join(rel)

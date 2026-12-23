# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## FPMakers 胶水核心：独立模块注册表、实时开关、主屏幕跳转与统一设置的读写约定。
## 不依赖任何功能模块的界面代码；模块只是各自目录里的 EditorPlugin，由这里统一登记。

const CORE_CFG := "res://addons/tablet_forge_core/plugin.cfg"

## 模块清单：id / 显示名 / 插件入口 / 说明 / 顶栏主屏幕名（空 = 无主屏幕，如 AI 停靠面板）。
const MODULES := [
	{
		"id": "ai",
		"name": "AI 助手",
		"cfg": "res://addons/tablet_forge/plugin.cfg",
		"desc": "右侧停靠 AI 对话、模型与计费、权限、MCP、记忆与沙箱、设置",
		"screen": ""
	},
	{
		"id": "lab",
		"name": "开发",
		"cfg": "res://addons/tablet_forge_lab/plugin.cfg",
		"desc": "顶栏「开发」主屏幕：项目内容 + 节点画布 + 想法 + 参考图 + 统计（默认主页）",
		"screen": "开发"
	},
	{
		"id": "art",
		"name": "画板",
		"cfg": "res://addons/tablet_forge_art/plugin.cfg",
		"desc": "顶栏「画板」主屏幕：最小化界面像素画编辑器（图层 / 帧 / 洋葱皮 / 精灵表）",
		"screen": "画板"
	},
	{
		"id": "music",
		"name": "配乐",
		"cfg": "res://addons/tablet_forge_music/plugin.cfg",
		"desc": "顶栏「配乐」主屏幕：触控轨道编辑器（Main 主旋律 / 乐段旋律、卷帘、完整音域）",
		"screen": "配乐"
	},
	{
		"id": "3d",
		"name": "3D 白盒",
		"cfg": "res://addons/tablet_forge_3d/plugin.cfg",
		"desc": "顶栏「3D」主屏幕：体块白盒编辑器，可导出 .tscn 继续细化",
		"screen": "3D"
	},
	{
		"id": "tools",
		"name": "工具链",
		"cfg": "res://addons/tablet_forge_tools/plugin.cfg",
		"desc": "顶栏「工具」主屏幕：音效库 / 快速关卡 / 命名空间 / 像素场景 / 纸艺场景",
		"screen": "工具"
	}
]

const DEFAULT_SETTINGS := {
	"start_in_lab": true,
	"auto_fullscreen_touch": true
}


static func module(id: String) -> Dictionary:
	for m in MODULES:
		if str(m.get("id", "")) == id:
			return m
	return {}


static func module_by_cfg(cfg: String) -> Dictionary:
	for m in MODULES:
		if str(m.get("cfg", "")) == cfg:
			return m
	return {}


static func cfg_exists(cfg: String) -> bool:
	return cfg != "" and FileAccess.file_exists(cfg)


static func available_modules() -> Array:
	var out: Array = []
	for m in MODULES:
		if cfg_exists(str(m.get("cfg", ""))):
			out.append(m)
	return out


## 单个插件当前是否启用（编辑器里读 EditorInterface，脚本单测里退回读项目设置）。
static func plugin_enabled(cfg: String) -> bool:
	if not cfg_exists(cfg):
		return false
	if Engine.is_editor_hint() and EditorInterface.has_method("is_plugin_enabled"):
		return bool(EditorInterface.is_plugin_enabled(cfg))
	var list: PackedStringArray = ProjectSettings.get_setting("editor_plugins/enabled", PackedStringArray())
	return list.has(cfg)


## 实时启停单个插件并写回 project.godot；返回切换后的实际状态。
static func set_plugin_enabled(cfg: String, on: bool) -> bool:
	if not cfg_exists(cfg):
		return false
	if Engine.is_editor_hint() and EditorInterface.has_method("set_plugin_enabled"):
		EditorInterface.set_plugin_enabled(cfg, on)
	else:
		var list: PackedStringArray = ProjectSettings.get_setting("editor_plugins/enabled", PackedStringArray())
		var arr: Array = []
		for p in list:
			if str(p) != cfg:
				arr.append(str(p))
		if on:
			arr.append(cfg)
		ProjectSettings.set_setting("editor_plugins/enabled", PackedStringArray(arr))
	return plugin_enabled(cfg)


static func module_enabled(id: String) -> bool:
	var m := module(id)
	if m.is_empty():
		return false
	return plugin_enabled(str(m.get("cfg", "")))


static func set_module_enabled(id: String, on: bool) -> bool:
	var m := module(id)
	if m.is_empty():
		return false
	return set_plugin_enabled(str(m.get("cfg", "")), on)


static func none_modules_enabled() -> bool:
	for m in available_modules():
		if plugin_enabled(str(m.get("cfg", ""))):
			return false
	return true


static func all_modules_enabled() -> bool:
	for m in available_modules():
		if not plugin_enabled(str(m.get("cfg", ""))):
			return false
	return true


## 跳转到顶栏主屏幕（模块停用时不报错，返回 false）。
static func focus_screen(screen_name: String) -> bool:
	if screen_name == "" or not Engine.is_editor_hint():
		return false
	if not EditorInterface.has_method("set_main_screen_editor"):
		return false
	EditorInterface.set_main_screen_editor(screen_name)
	return true


# ---------------------------------------------------------------------------
# 统一设置：项目级 res://.tablet_forge/config.json
#   ui.scale / ui.font / ui.font_file  — 界面大小、字体包（全模块共用）
#   background.keep_screen_on / autosave_on_focus_out — 后台行为
#   fpmakers.start_in_lab / auto_fullscreen_touch — 总控启动行为
# ---------------------------------------------------------------------------


static func config_path() -> String:
	return ProjectSettings.globalize_path("res://").path_join(".tablet_forge").path_join("config.json")


static func read_config() -> Dictionary:
	var path := config_path()
	if FileAccess.file_exists(path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(parsed) == TYPE_DICTIONARY:
			return parsed
	return {}


static func write_config(cfg: Dictionary) -> bool:
	var path := config_path()
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(cfg, "\t"))
	f.close()
	return true


static func get_nested(cfg: Dictionary, dotted: String, fallback = null):
	var cur = cfg
	for part in dotted.split("."):
		if typeof(cur) != TYPE_DICTIONARY or not cur.has(part):
			return fallback
		cur = cur[part]
	return cur


static func set_nested(cfg: Dictionary, dotted: String, value) -> void:
	var parts := dotted.split(".")
	var cur: Dictionary = cfg
	for i in range(parts.size() - 1):
		var k := parts[i]
		if not cur.has(k) or typeof(cur[k]) != TYPE_DICTIONARY:
			cur[k] = {}
		cur = cur[k]
	cur[parts[parts.size() - 1]] = value


## 把配置文件整理成统一设置页直接使用的扁平字典（缺省值与原默认配置一致）。
static func settings_from_config(cfg: Dictionary) -> Dictionary:
	var ui: Dictionary = cfg.get("ui", {}) if typeof(cfg.get("ui", {})) == TYPE_DICTIONARY else {}
	var bg: Dictionary = cfg.get("background", {}) if typeof(cfg.get("background", {})) == TYPE_DICTIONARY else {}
	var fpm: Dictionary = cfg.get("fpmakers", {}) if typeof(cfg.get("fpmakers", {})) == TYPE_DICTIONARY else {}
	return {
		"ui.scale": float(ui.get("scale", 0.0)),
		"ui.font": str(ui.get("font", "default")),
		"ui.font_file": str(ui.get("font_file", "")),
		"background.keep_screen_on": bool(bg.get("keep_screen_on", true)),
		"background.autosave_on_focus_out": bool(bg.get("autosave_on_focus_out", true)),
		"fpmakers.start_in_lab": bool(fpm.get("start_in_lab", true)),
		"fpmakers.auto_fullscreen_touch": bool(fpm.get("auto_fullscreen_touch", true))
	}

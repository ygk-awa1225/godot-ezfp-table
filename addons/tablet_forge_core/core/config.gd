# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 项目级配置（res://.tablet_forge/config.json）：界面缩放 / 字体、设计规格与项目提醒。
## 随工程保存；可直接手改，所有工具插件共用。

var project_root: String = ""
var config_path: String = ""
var config: Dictionary = {}
var last_error: String = ""


static func default_config() -> Dictionary:
	return {
		"version": 2,
		"ui": {"scale": 0, "font": "default", "font_file": ""},
		"background": {"keep_screen_on": true, "autosave_on_focus_out": true},
		"design": {},
		"board": {"notes": []}
	}


func _init(p_project_root: String) -> void:
	project_root = p_project_root
	config_path = project_root.path_join(".tablet_forge").path_join("config.json")
	reload()


static func deep_merge(base: Dictionary, override: Dictionary) -> Dictionary:
	var out: Dictionary = base.duplicate(true)
	for k in override.keys():
		var v = override[k]
		if out.has(k) and typeof(out[k]) == TYPE_DICTIONARY and typeof(v) == TYPE_DICTIONARY:
			out[k] = deep_merge(out[k], v)
		else:
			out[k] = v
	return out


func reload() -> void:
	var loaded = {}
	if FileAccess.file_exists(config_path):
		loaded = _read_json_with_error(config_path, {})
		if typeof(loaded) != TYPE_DICTIONARY:
			loaded = {}
	config = _filter_known(default_config(), loaded)


## 只保留当前版本认识的字段（丢弃旧版本遗留的 AI / 权限 / 总控等配置键）；
## 默认值为空字典的字段（如 design）视为自由结构，整块保留。
static func _filter_known(defaults: Dictionary, loaded: Dictionary) -> Dictionary:
	var out: Dictionary = defaults.duplicate(true)
	for k in defaults.keys():
		if not loaded.has(k):
			continue
		var dv = defaults[k]
		var lv = loaded[k]
		if typeof(dv) == TYPE_DICTIONARY and typeof(lv) == TYPE_DICTIONARY:
			if (dv as Dictionary).is_empty():
				out[k] = (lv as Dictionary).duplicate(true)
			else:
				out[k] = _filter_known(dv, lv)
		else:
			out[k] = lv
	return out


func _read_json_with_error(path: String, fallback):
	if not FileAccess.file_exists(path):
		return fallback
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		last_error = "无法读取 " + path
		return fallback
	var txt := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	if parsed == null:
		last_error = "JSON 格式错误: " + path
		return fallback
	return parsed


func save() -> bool:
	last_error = ""
	var dir := config_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(config_path, FileAccess.WRITE)
	if f == null:
		last_error = "无法写入配置文件：" + config_path
		return false
	f.store_string(JSON.stringify(config, "\t"))
	f.close()
	return true

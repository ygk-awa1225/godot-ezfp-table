# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 项目级配置（res://.tablet_forge/config.json）与凭据（user://tablet_ai_forge/secrets.json）。
## 配置里永远不保存 API Key / MCP Token，密钥单独存放，避免随项目提交泄露。

var project_root: String = ""
var config_path: String = ""
var secrets_path: String = ""
var config: Dictionary = {}
var secrets: Dictionary = {}
var last_error: String = ""


static func default_config() -> Dictionary:
	return {
		"version": 1,
		"ui": {"mode": "half", "tab": "chat", "scale": 0, "font": "default", "font_file": ""},
		"background": {"keep_screen_on": true, "autosave_on_focus_out": true},
		"billing": {"currency": "$"},
		"plugins": {
			"files": true,
			"scenes": true,
			"project_settings": true,
			"web": true,
			"helper": true,
			"mcp": true,
			"memory": true,
			"image": true,
			"music": true,
			"quick_board": true,
			"vcmds": true,
			"shell": false
		},
		"providers": {
			"primary": "deepseek",
			"profiles": {
				"deepseek": {
					"label": "DeepSeek 官方",
					"base_url": "https://api.deepseek.com",
					"model": "deepseek-flash",
					"api_key_ref": "deepseek",
					"require_key": true,
					"supports_tools": true,
					"timeout": 120,
					"temperature": 0.2,
					"pricing": {
						"mode": "peak",
						"off_peak": {"input": 0.15, "cached_input": 0.003, "output": 0.60},
						"peak": {"input": 0.30, "cached_input": 0.006, "output": 1.20},
						"flat": {"input": 0.15, "cached_input": 0.003, "output": 0.60},
						"peak_multiplier": 2.0,
						"peak_windows_utc": [[1, 4], [6, 10]]
					}
				},
				"ollama": {
					"label": "本地 Ollama（省钱代理）",
					"base_url": "http://127.0.0.1:11434/v1",
					"model": "qwen2.5-coder:7b",
					"api_key_ref": "",
					"require_key": false,
					"supports_tools": true,
					"timeout": 180,
					"temperature": 0.2,
					"pricing": {
						"mode": "flat",
						"off_peak": {"input": 0.0, "cached_input": 0.0, "output": 0.0},
						"peak": {"input": 0.0, "cached_input": 0.0, "output": 0.0},
						"flat": {"input": 0.0, "cached_input": 0.0, "output": 0.0},
						"peak_multiplier": 1.0,
						"peak_windows_utc": [[1, 4], [6, 10]]
					}
				}
			}
		},
		"helper": {
			"enabled": true,
			"profile": "ollama",
			"max_steps": 4,
			"max_tokens": 1536,
			"max_preload_kb": 64
		},
		"limits": {
			"max_tool_steps": 16,
			"max_tokens": 4096,
			"max_read_kb": 192,
			"max_tool_result_chars": 18000,
			"max_download_mb": 25,
			"max_extract_mb": 120,
			"max_snapshots": 12,
			"max_snapshot_mb": 256,
			"max_pinned": 40,
			"max_search_results": 60
		},
		"security": {
			"outside_project": "ask",
			"high_risk": {
				"overwrite_existing": "ask",
				"delete": "ask",
				"scene_edit": "ask",
				"project_settings": "ask",
				"network_download": "ask",
				"mcp_call": "ask",
				"shell": "ask"
			},
			"grant_ttl_minutes": 30,
			"deny_private_network_downloads": true
		},
		"mcp": {"servers": []},
		"design": {
			"resolution": "320×180",
			"tile_size": "16",
			"core_loop": "先做 5 分钟内可玩的核心循环，再扩展内容",
			"style": "像素风；色板控制在 16 色以内；整数倍最近邻缩放；素材对齐像素网格"
		},
		"board": {
			"title": "项目范围提醒",
			"guard_mode": true,
			"notes": [
				"先做丑陋但可玩的原型：核心循环 5 分钟内能玩。",
				"一次只做一个引擎/技术栈，不反复换。",
				"先定「可发布标准」，再决定打磨什么。",
				"新点子先写进「以后再说」，不立刻加进当前版本。",
				"每加一个功能前先问：它是否直接服务核心循环？"
			]
		}
	}


static func plugin_catalog() -> Array:
	return [
		{"key": "files", "name": "文件读写", "desc": "读取、搜索、写入、移动、删除项目文件；访问项目外路径必须经过审批。"},
		{"key": "scenes", "name": "场景编辑", "desc": "读取场景树，结构化添加/删除节点、改属性、挂脚本，保存 .tscn。"},
		{"key": "project_settings", "name": "项目设置", "desc": "读取并修改 project.godot 里的项目设置，默认每次确认。"},
		{"key": "web", "name": "联网下载", "desc": "把网页资源下载到项目并解压 zip；默认拦截内网与 localhost 地址。"},
		{"key": "helper", "name": "本地省钱代理", "desc": "主模型可通过 ask_helper 把只读检索、摘要、草稿交给 Ollama 等第二个模型。"},
		{"key": "mcp", "name": "MCP 工具", "desc": "连接 Streamable HTTP MCP 服务器，把远端工具交给 AI，默认每次调用需确认。"},
		{"key": "memory", "name": "固定记忆", "desc": "AI 可主动记住事实；固定内容每轮进入系统提示，删除后立即遗忘。"},
		{"key": "image", "name": "AI 像素与图像编辑", "desc": "AI 可用图像编辑器读取、修改项目图片并导出；结果在对话区显示可编辑预览。关闭后人类仍可用顶栏「画板」全部功能。"},
		{"key": "music", "name": "AI 像素配乐", "desc": "AI 可读取、改写 16 步芯片配乐并导出 WAV；结果在对话区可点格子修改。关闭后人类仍可用顶栏「配乐」完整工作台。"},
		{"key": "quick_board", "name": "AI 快速像素画板提问", "desc": "AI 可弹出快速像素画板提问（选项、草图、文字），用户可修改画面并答复。关闭后 AI 不能主动弹窗打断你。"},
		{"key": "vcmds", "name": "虚拟命令", "desc": "AI 可调用你在设置页「虚拟命令」里自定义的命令（每条命令可写输入文本、勾选所需权限）。调用前按命令声明的权限逐项确认。"},
		{"key": "shell", "name": "终端命令（高危）", "desc": "允许执行 shell 命令。默认关闭；开启后每次执行仍需人工确认，命令可绕过路径限制。"}
	]


func _init(p_project_root: String) -> void:
	project_root = p_project_root
	config_path = project_root.path_join(".tablet_forge").path_join("config.json")
	secrets_path = ProjectSettings.globalize_path("user://tablet_ai_forge/secrets.json")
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
	config = deep_merge(default_config(), loaded)
	var sec = _read_json_with_error(secrets_path, {})
	if typeof(sec) != TYPE_DICTIONARY:
		sec = {}
	secrets = sec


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


func save_secrets() -> bool:
	last_error = ""
	var dir := secrets_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(secrets_path, FileAccess.WRITE)
	if f == null:
		last_error = "无法写入凭据文件：" + secrets_path
		return false
	f.store_string(JSON.stringify(secrets, "\t"))
	f.close()
	return true


func get_secret(ref: String) -> String:
	if ref == "":
		return ""
	return str(secrets.get(ref, ""))


func set_secret(ref: String, value: String) -> bool:
	if ref == "":
		return false
	if value == "":
		secrets.erase(ref)
	else:
		secrets[ref] = value
	return save_secrets()


func get_plugin_enabled(key: String) -> bool:
	return bool(config.get("plugins", {}).get(key, false))


func set_plugin_enabled(key: String, enabled: bool) -> void:
	if not config.has("plugins"):
		config["plugins"] = {}
	config["plugins"][key] = enabled


func profile(profile_id: String) -> Dictionary:
	var profiles: Dictionary = config.get("providers", {}).get("profiles", {})
	return profiles.get(profile_id, {})


func primary_profile_id() -> String:
	return str(config.get("providers", {}).get("primary", "deepseek"))


func helper_profile_id() -> String:
	return str(config.get("helper", {}).get("profile", "ollama"))


func currency() -> String:
	var c := str(config.get("billing", {}).get("currency", "$"))
	return c if c != "" else "$"

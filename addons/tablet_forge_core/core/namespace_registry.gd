# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 快速命名空间：把音效（sfx.xxx）、关卡（level.xxx）与用户自定义键（如 ui.title）统一成
## 点分 id，并生成两份可直接在游戏里用的脚本：
##   res://scripts/pf_namespace.gd  —— 统一 id → 值/路径（PFNamespace.resolve("sfx.hit")）
##   res://scripts/pf_audio.gd      —— 按 id 播放音效（PFAudio.play(self, "sfx.hit")）

signal changed

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

const RESERVED_NAMESPACES := ["sfx", "level"]
const MAX_CUSTOM := 200

var project_root: String = ""
var path: String = ""
var custom: Dictionary = {}
var last_error: String = ""


func _init(p_project_root: String = "") -> void:
	project_root = Util.norm_for_compare(p_project_root) if p_project_root != "" else ""
	if project_root != "":
		path = project_root.path_join(".tablet_forge").path_join("namespaces.json")
	load_data()


func load_data() -> void:
	custom = {}
	if path == "" or not FileAccess.file_exists(path):
		return
	var raw = Util.read_json(path, {})
	if typeof(raw) != TYPE_DICTIONARY:
		return
	var entries = raw.get("entries", {})
	if typeof(entries) == TYPE_DICTIONARY:
		for k in entries.keys():
			var key := normalize_key(str(k))
			if key == "":
				continue
			var e = entries[k]
			if typeof(e) == TYPE_DICTIONARY:
				custom[key] = {"value": str(e.get("value", "")).substr(0, 300), "note": str(e.get("note", "")).substr(0, 120)}
	# 旧版本或异常数据：去掉保留前缀
	for k in custom.keys():
		if str(k).split(".")[0] in RESERVED_NAMESPACES:
			custom.erase(k)


func save_data() -> bool:
	if path == "":
		return false
	var out_custom: Dictionary = {}
	for k in custom.keys():
		var e: Dictionary = custom[k]
		out_custom[k] = {"value": str(e.get("value", "")), "note": str(e.get("note", ""))}
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var ok: bool = Util.write_json(path, {"version": 1, "entries": out_custom, "updated": Util.now_iso()})
	if ok:
		changed.emit()
	return ok


## 规范化为「命名空间.名字」：小写、只保留 a-z 0-9 _ 和单个点；没有点时补 app. 前缀。
static func normalize_key(raw: String) -> String:
	var s := raw.strip_edges().to_lower()
	var out := ""
	for ch in s:
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "." or ch == " " or ch == "-":
			out += ch if ch != " " and ch != "-" else "_"
	while out.find("..") >= 0:
		out = out.replace("..", ".")
	out = out.strip_edges().lstrip(".").rstrip(".")
	if out == "":
		return ""
	var parts := out.split(".")
	if parts.size() == 1:
		parts = ["app", parts[0]]
	var ns := parts[0]
	var nm := "_".join(parts.slice(1))
	ns = _clean_part(ns)
	nm = _clean_part(nm)
	if ns == "":
		ns = "app"
	if nm == "":
		return ""
	var key := ns + "." + nm
	if key.length() > 64:
		key = key.substr(0, 64).rstrip("._")
	return key


static func _clean_part(s: String) -> String:
	var out := ""
	for ch in s:
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_":
			out += ch
	while out.find("__") >= 0:
		out = out.replace("__", "_")
	out = out.lstrip("_").rstrip("_")
	if out.length() > 32:
		out = out.substr(0, 32)
	return out


func set_entry(raw_id: String, value: String, note: String = "") -> Dictionary:
	last_error = ""
	var key := normalize_key(raw_id)
	if key == "":
		return {"ok": false, "error": "命名空间键无效：例如 hit_area 或 ui.title"}
	var ns := str(key.split(".")[0])
	if ns in RESERVED_NAMESPACES:
		return {"ok": false, "error": "sfx.* 与 level.* 由音效库 / 关卡编辑器自动生成，请换一个命名空间（如 ui.title、gfx.player）"}
	if not custom.has(key) and custom.size() >= MAX_CUSTOM:
		return {"ok": false, "error": "自定义命名空间已满（上限 %d 条）" % MAX_CUSTOM}
	custom[key] = {"value": value.strip_edges().substr(0, 300), "note": note.strip_edges().substr(0, 120)}
	save_data()
	return {"ok": true, "id": key, "entry": custom[key].duplicate(true)}


func remove_entry(raw_id: String) -> bool:
	var key := normalize_key(raw_id)
	if not custom.has(key):
		return false
	custom.erase(key)
	save_data()
	return true


## 合并自动条目（sfx / level）与自定义条目，返回按 id 排序的数组。
func list_merged(sfx_items: Array, level_items: Array) -> Array:
	var map: Dictionary = {}
	var root_cmp := Util.norm_for_compare(project_root) if project_root != "" else ""
	for it in sfx_items:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		var sid := str(it.get("id", ""))
		if sid == "":
			continue
		map["sfx." + sid] = {
			"id": "sfx." + sid, "namespace": "sfx", "name": sid,
			"value": str(it.get("path", "")),
			"note": "音效：" + str(it.get("title", sid)),
			"source": "sfx", "volume": float(it.get("volume", 1.0)), "pitch": float(it.get("pitch", 1.0)), "loop": bool(it.get("loop", false))
		}
	for lv in level_items:
		if typeof(lv) != TYPE_DICTIONARY:
			continue
		var lid := str(lv.get("id", ""))
		if lid == "":
			continue
		map["level." + lid] = {
			"id": "level." + lid, "namespace": "level", "name": lid,
			"value": "res://.tablet_forge/levels.json#" + lid,
			"note": "关卡：%s（%d×%d）" % [str(lv.get("name", lid)), int(lv.get("width", 0)), int(lv.get("height", 0))],
			"source": "level"
		}
	for k in custom.keys():
		var e: Dictionary = custom[k]
		var parts := str(k).split(".")
		map[str(k)] = {
			"id": str(k), "namespace": str(parts[0]) if parts.size() > 0 else "app", "name": "_".join(parts.slice(1)),
			"value": str(e.get("value", "")), "note": str(e.get("note", "")), "source": "custom"
		}
	var keys := map.keys()
	keys.sort()
	var out: Array = []
	for k in keys:
		out.append(map[k])
	return out


func export_code(sfx_items: Array, level_items: Array, allow_overwrite: bool = true) -> Dictionary:
	last_error = ""
	if project_root == "":
		return {"ok": false, "error": "未设置项目根目录"}
	var merged := list_merged(sfx_items, level_items)
	var entries: Dictionary = {}
	var sfx_map: Dictionary = {}
	for e in merged:
		var d: Dictionary = e
		var id := str(d.get("id", ""))
		var entry := {"namespace": str(d.get("namespace", "")), "value": str(d.get("value", "")), "note": str(d.get("note", "")), "source": str(d.get("source", ""))}
		entries[id] = entry
		if str(d.get("source", "")) == "sfx":
			sfx_map[id] = {"path": str(d.get("value", "")), "volume": float(d.get("volume", 1.0)), "pitch": float(d.get("pitch", 1.0)), "loop": bool(d.get("loop", false))}
	var scripts_dir := project_root.path_join("scripts")
	if not DirAccess.dir_exists_absolute(scripts_dir):
		var mk := DirAccess.make_dir_recursive_absolute(scripts_dir)
		if mk != OK and mk != ERR_ALREADY_EXISTS:
			return {"ok": false, "error": "无法创建 scripts 目录"}
	var ns_code := '''extends RefCounted
class_name PFNamespace
## 由像素工坊自动生成（顶栏「工具 → 命名空间」）。重新生成会覆盖本文件。
## 用法：PFNamespace.resolve("sfx.hit") 取路径 / 值；PFNamespace.ids("sfx") 列出某命名空间全部 id。

const ENTRIES := %s


static func resolve(id: String) -> String:
	var e = ENTRIES.get(id, {})
	if typeof(e) != TYPE_DICTIONARY:
		return ""
	return str(e.get("value", ""))


static func has(id: String) -> bool:
	return ENTRIES.has(id)


static func ids(ns: String = "") -> Array:
	var out: Array = []
	for k in ENTRIES.keys():
		var e = ENTRIES[k]
		if typeof(e) == TYPE_DICTIONARY and (ns == "" or str(e.get("namespace", "")) == ns):
			out.append(k)
	return out
''' % JSON.stringify(entries, "\t")
	var audio_code := '''extends Node
## 由像素工坊自动生成（顶栏「工具 → 命名空间」）。重新生成会覆盖本文件。
## 用法：PFAudio.play(self, "sfx.hit") / PFAudio.play(self, "sfx.hit", 0.8, 1.1)（音量倍率、音高倍率）。
## 需要作为自动加载 AutoLoad 或直接调用静态方法（无需实例化）。

class_name PFAudio

const SFX := %s

static var _streams: Dictionary = {}


static func stream(id: String) -> AudioStream:
	if not SFX.has(id):
		return null
	if not _streams.has(id):
		var info: Dictionary = SFX[id]
		var p := str(info.get("path", ""))
		var s: AudioStream = null
		if ResourceLoader.exists(p):
			var res = ResourceLoader.load(p)
			if res is AudioStream:
				s = res
		if s == null and FileAccess.file_exists(ProjectSettings.globalize_path(p)):
			var abs_p := ProjectSettings.globalize_path(p)
			match abs_p.get_extension().to_lower():
				"wav":
					s = AudioStreamWAV.load_from_file(abs_p)
				"ogg":
					s = AudioStreamOggVorbis.load_from_file(abs_p)
				"mp3":
					s = AudioStreamMP3.load_from_file(abs_p)
		_streams[id] = s
	return _streams[id] as AudioStream


static func _on_finished_loop(pl: AudioStreamPlayer) -> void:
	if is_instance_valid(pl):
		pl.play()


static func play(parent: Node, id: String, volume_scale: float = 1.0, pitch_scale: float = 1.0) -> AudioStreamPlayer:
	if parent == null or not is_instance_valid(parent):
		return null
	var s := stream(id)
	if s == null:
		push_warning("PFAudio: 找不到音效 " + id)
		return null
	var info: Dictionary = SFX.get(id, {})
	var pl := AudioStreamPlayer.new()
	pl.stream = s
	pl.volume_db = linear_to_db(maxf(0.0001, float(info.get("volume", 1.0)) * maxf(0.0, volume_scale)))
	pl.pitch_scale = clampf(float(info.get("pitch", 1.0)) * pitch_scale, 0.1, 4.0)
	if bool(info.get("loop", false)):
		pl.finished.connect(_on_finished_loop.bind(pl))
	else:
		pl.finished.connect(pl.queue_free)
	parent.add_child(pl)
	pl.play()
	return pl
''' % JSON.stringify(sfx_map, "\t")
	var ns_abs := scripts_dir.path_join("pf_namespace.gd")
	var au_abs := scripts_dir.path_join("pf_audio.gd")
	if not allow_overwrite:
		if FileAccess.file_exists(ns_abs) and FileAccess.get_file_as_string(ns_abs) != ns_code:
			return {"ok": false, "error": "scripts/pf_namespace.gd 已被手工修改，自动导出不覆盖；请点「导出脚本」手动更新", "needs_confirm": true}
		if FileAccess.file_exists(au_abs) and FileAccess.get_file_as_string(au_abs) != audio_code:
			return {"ok": false, "error": "scripts/pf_audio.gd 已被手工修改，自动导出不覆盖；请点「导出脚本」手动更新", "needs_confirm": true}
		if FileAccess.file_exists(ns_abs) and FileAccess.file_exists(au_abs):
			return {"ok": true, "count": entries.size(), "sfx_count": sfx_map.size(), "unchanged": true}
	var f1 := FileAccess.open(ns_abs, FileAccess.WRITE)
	if f1 == null:
		return {"ok": false, "error": "无法写入 scripts/pf_namespace.gd"}
	f1.store_string(ns_code)
	f1.close()
	var f2 := FileAccess.open(au_abs, FileAccess.WRITE)
	if f2 == null:
		return {"ok": false, "error": "无法写入 scripts/pf_audio.gd"}
	f2.store_string(audio_code)
	f2.close()
	return {"ok": true, "count": entries.size(), "sfx_count": sfx_map.size(), "files": ["res://scripts/pf_namespace.gd", "res://scripts/pf_audio.gd"]}

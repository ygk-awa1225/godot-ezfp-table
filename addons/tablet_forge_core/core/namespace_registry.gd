# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 快速命名空间：把音效（sfx.xxx）与用户自定义键（如 ui.title）统一成
## 点分 id，并生成两份可直接在游戏里用的脚本：
##   res://scripts/pf_namespace.gd  —— 统一 id → 值/路径（PFNamespace.resolve("sfx.hit")）
##   res://scripts/pf_audio.gd      —— 按 id 播放音效（PFAudio.play(self, "sfx.hit")）

signal changed

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

const RESERVED_NAMESPACES := ["sfx"]
const MAX_CUSTOM := 200

var project_root: String = ""
var dir_path: String = ""
var custom: Dictionary = {}
var last_error: String = ""


func _init(p_project_root: String = "") -> void:
	project_root = Util.norm_for_compare(p_project_root) if p_project_root != "" else ""
	if project_root != "":
		dir_path = project_root.path_join("conf").path_join("namespace")
	load_data()


func load_data() -> void:
	custom = {}
	if dir_path == "" or not DirAccess.dir_exists_absolute(dir_path):
		return
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	for fname in da.get_files():
		if not fname.ends_with(".ns"):
			continue
		var domain := fname.trim_suffix(".ns")
		var txt := FileAccess.get_file_as_string(dir_path.path_join(fname))
		for line in txt.split("\n"):
			var raw := line.strip_edges()
			if raw == "" or raw.begins_with("#"):
				continue
			var eq := raw.find("=")
			if eq <= 0:
				continue
			var kid := raw.substr(0, eq).strip_edges()
			var rest := raw.substr(eq + 1).strip_edges()
			var note := ""
			var hash_pos := rest.find(" #")
			if hash_pos >= 0:
				note = rest.substr(hash_pos + 2).strip_edges()
				rest = rest.substr(0, hash_pos).strip_edges()
			var key := normalize_key(kid if kid.contains(".") else domain + "." + kid)
			if key == "" or rest == "":
				continue
			custom[key] = {"value": rest.substr(0, 300), "note": note.substr(0, 120)}


## 把 custom 条目按域名写回 conf/namespace/<domain>.ns；auto_entries 为音效库等自动条目（写入 music.ns 自动区）。
func save_data(auto_entries: Array = []) -> bool:
	if dir_path == "":
		return false
	if not DirAccess.dir_exists_absolute(dir_path):
		var mk := DirAccess.make_dir_recursive_absolute(dir_path)
		if mk != OK and mk != ERR_ALREADY_EXISTS:
			last_error = "无法创建 " + dir_path
			return false
	var groups: Dictionary = {}
	for k in custom.keys():
		var domain := str(k).split(".")[0]
		if not groups.has(domain):
			groups[domain] = []
		groups[domain].append([k, custom[k]])
	var auto: Dictionary = {}
	for e in auto_entries:
		if typeof(e) != TYPE_DICTIONARY or str(e.get("source", "")) != "sfx":
			continue
		auto[str(e.get("id", ""))] = {"value": str(e.get("value", "")), "note": "音效库"}
	var music_keys: Array = auto.keys()
	music_keys.sort()
	var written: Array = []
	for domain in groups.keys():
		var fname := dir_path.path_join(str(domain) + ".ns")
		if domain == "music":
			var lines: Array = ["# 像素工坊命名空间 · music（id = 路径，# 后为备注）", "# 自动区：音效库同步（重新生成会更新）"]
			for aid in music_keys:
				var info: Dictionary = auto[aid]
				lines.append("%s = %s" % [str(aid), str(info.get("value", ""))])
			lines.append("")
			lines.append("# 自定义区")
			var rows: Array = groups[domain]
			rows.sort_custom(func(a, b): return str(a[0]) < str(b[0]))
			for r in rows:
				lines.append(_ns_line(str(r[0]), r[1]))
			if Util.write_text_atomic(fname, "\n".join(lines) + "\n"):
				written.append(fname)
		else:
			var lines2: Array = ["# 像素工坊命名空间 · " + str(domain) + "（id = 路径，# 后为备注）"]
			var rows2: Array = groups[domain]
			rows2.sort_custom(func(a, b): return str(a[0]) < str(b[0]))
			for r2 in rows2:
				lines2.append(_ns_line(str(r2[0]), r2[1]))
			if Util.write_text_atomic(fname, "\n".join(lines2) + "\n"):
				written.append(fname)
	var ok := written.size() == groups.size()
	if ok:
		changed.emit()
	else:
		last_error = "部分 .ns 文件写入失败"
	return ok


static func _ns_line(key: String, e: Dictionary) -> String:
	var note := str(e.get("note", ""))
	var line := "%s = %s" % [key, str(e.get("value", ""))]
	return line + ("    # " + note if note != "" else "")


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
		return {"ok": false, "error": "sfx.* 由音效库自动生成，请换一个命名空间（如 ui.title、gfx.player）"}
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
	# 同步 conf/namespace/*.ns（自定义键按域名分文件，音效自动条目进 music.ns 自动区）
	if not save_data(merged):
		return {"ok": false, "error": "无法写 conf/namespace/*.ns：" + last_error}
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
## 由像素工坊自动生成（顶栏「工具 → 命名空间」，数据源 conf/namespace/*.ns）。重新生成会覆盖本文件。
## 用法：PFNamespace.resolve("sfx.hit") 取路径 / 值；PFNamespace.ids("music") 列出某域全部 id；
##       PFNamespace.substitute(text) 把文本里的 id 批量替换成地址（导出替换）。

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


## 导出替换：把文本里出现的命名空间 id（music.bgm / sfx.hit / ui.title 等）替换成实际地址。
## 按 id 长度从长到短替换，避免短 id 误替换长 id 的一部分。
static func substitute(text: String) -> String:
	var out := text
	var order: Array = ENTRIES.keys()
	order.sort_custom(func(a, b): return a.length() > b.length())
	for k in order:
		var v = ENTRIES[k].get("value", "") if typeof(ENTRIES[k]) == TYPE_DICTIONARY else ""
		if v != null and str(v) != "":
			out = out.replace(k, str(v))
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
	if not Util.write_text_atomic(ns_abs, ns_code):
		return {"ok": false, "error": "无法写入 scripts/pf_namespace.gd"}
	if not Util.write_text_atomic(au_abs, audio_code):
		return {"ok": false, "error": "无法写入 scripts/pf_audio.gd"}
	return {"ok": true, "count": entries.size(), "sfx_count": sfx_map.size(), "files": ["res://conf/namespace/*.ns", "res://scripts/pf_namespace.gd", "res://scripts/pf_audio.gd"]}

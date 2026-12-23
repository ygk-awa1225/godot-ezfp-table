# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 音效库：登记项目内（或导入到 res://audio/sfx/）的音效文件，每条有短 id，
## 可用命名空间 id（如 sfx.hit）在代码里引用与播放。数据存 res://.tablet_forge/sfx_library.json。

signal changed

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

const EXTS := ["wav", "ogg", "mp3"]
const DEFAULT_DIR := "res://audio/sfx"
const MAX_FILE_MB := 30

var project_root: String = ""
var path: String = ""
var items: Array = []
var last_error: String = ""


func _init(p_project_root: String = "") -> void:
	project_root = Util.norm_for_compare(p_project_root) if p_project_root != "" else ""
	if project_root != "":
		path = project_root.path_join(".tablet_forge").path_join("sfx_library.json")
	load_data()


func load_data() -> void:
	items = []
	if path == "" or not FileAccess.file_exists(path):
		return
	var raw = Util.read_json(path, {})
	if typeof(raw) != TYPE_DICTIONARY:
		return
	var arr = raw.get("items", [])
	if typeof(arr) == TYPE_ARRAY:
		for it in arr:
			if typeof(it) == TYPE_DICTIONARY and str(it.get("id", "")) != "":
				items.append(_sanitize_item(it))


func save_data() -> bool:
	if path == "":
		return false
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var ok: bool = Util.write_json(path, {"version": 1, "items": items.duplicate(true), "updated": Util.now_iso()})
	if ok:
		changed.emit()
	return ok


func _sanitize_item(src: Dictionary) -> Dictionary:
	var id := normalize_id(str(src.get("id", "")))
	if id == "":
		id = "sfx"
	var title := str(src.get("title", "")).strip_edges()
	if title == "":
		title = id
	if title.length() > 48:
		title = title.substr(0, 48)
	return {
		"id": id,
		"title": title,
		"path": str(src.get("path", "")),
		"volume": clampf(float(src.get("volume", 1.0)), 0.0, 2.0),
		"pitch": clampf(float(src.get("pitch", 1.0)), 0.25, 4.0),
		"loop": bool(src.get("loop", false)),
		"tags": str(src.get("tags", "")).substr(0, 60),
		"size_bytes": int(src.get("size_bytes", 0)),
		"created_at": str(src.get("created_at", ""))
	}


## id 只允许小写字母 / 数字 / 下划线，≤ 32 字；空串返回 ""。
static func normalize_id(raw: String) -> String:
	var out := ""
	for ch in raw.strip_edges().to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_":
			out += ch
		elif ch == " " or ch == "-" or ch == ".":
			out += "_"
	while out.find("__") >= 0:
		out = out.replace("__", "_")
	out = out.strip_edges().lstrip("_").rstrip("_")
	if out.length() > 32:
		out = out.substr(0, 32)
	return out


func list_items() -> Array:
	return items.duplicate(true)


func get_item(id: String) -> Dictionary:
	var key := normalize_id(id)
	for it in items:
		if str(it.get("id", "")) == key:
			return (it as Dictionary).duplicate(true)
	return {}


func has_id(id: String) -> bool:
	return not get_item(id).is_empty()


func _unique_id(base: String) -> String:
	var b := normalize_id(base)
	if b == "":
		b = "sfx"
	if not has_id(b):
		return b
	var i := 2
	while has_id("%s_%d" % [b, i]):
		i += 1
	return "%s_%d" % [b, i]


## 导入 / 登记一个音频文件。
## src：项目内 res:// 路径或磁盘绝对路径；copy_into_project=true 时复制到 res://audio/sfx/<id>.<ext>。
## opts：id、title、copy（默认：源在项目外时为 true，在项目内时为 false）、overwrite、volume、pitch、loop、tags
func import_file(src: String, opts: Dictionary = {}) -> Dictionary:
	last_error = ""
	var raw := src.strip_edges()
	if raw == "":
		return {"ok": false, "error": "没有选择音频文件"}
	var ext := raw.get_extension().to_lower()
	if not (ext in EXTS):
		return {"ok": false, "error": "只支持 wav / ogg / mp3 音效文件，当前是 ." + ext}
	var src_abs := ""
	if raw.begins_with("res://"):
		src_abs = ProjectSettings.globalize_path(raw)
	elif raw.begins_with("user://"):
		src_abs = ProjectSettings.globalize_path(raw)
	else:
		src_abs = raw
	src_abs = Util.canonical_path(src_abs)
	if not FileAccess.file_exists(src_abs):
		return {"ok": false, "error": "音频文件不存在：" + raw}
	var size_bytes := 0
	var fa := FileAccess.open(src_abs, FileAccess.READ)
	if fa != null:
		size_bytes = fa.get_length()
		fa.close()
	if size_bytes > MAX_FILE_MB * 1024 * 1024:
		return {"ok": false, "error": "音频文件超过 %d MB 上限" % MAX_FILE_MB}
	var root_cmp := Util.norm_for_compare(project_root) if project_root != "" else ""
	var src_in_project: bool = root_cmp != "" and Util.norm_for_compare(src_abs).begins_with(root_cmp + "/")
	var base_name := raw.get_file().get_basename()
	var want_id := normalize_id(str(opts.get("id", "")))
	if want_id == "":
		want_id = normalize_id(base_name)
	# 指定了已存在的 id：只有 overwrite=true 才替换旧条目，否则自动加后缀
	var replace_existing := bool(opts.get("overwrite", false)) and want_id != "" and has_id(want_id)
	var final_id := want_id if replace_existing else _unique_id(want_id)
	if final_id == "":
		final_id = _unique_id("sfx")
	var copy_mode := bool(opts.get("copy", not src_in_project))
	var final_res_path := ""
	var dest_abs := ""
	if copy_mode:
		var dir_res := str(opts.get("dir", DEFAULT_DIR)).strip_edges()
		if not dir_res.begins_with("res://"):
			dir_res = DEFAULT_DIR
		final_res_path = "%s/%s.%s" % [dir_res.rstrip("/"), final_id, ext]
		dest_abs = ProjectSettings.globalize_path(final_res_path)
		if Util.norm_for_compare(dest_abs) == Util.norm_for_compare(src_abs):
			copy_mode = false
			final_res_path = "res://" + src_abs.substr(ProjectSettings.globalize_path("res://").length()) if src_in_project else final_res_path
		else:
			var can_replace_file := bool(opts.get("allow_replace_file", false)) or replace_existing
			if FileAccess.file_exists(dest_abs):
				if can_replace_file:
					DirAccess.remove_absolute(dest_abs)
				else:
					# 不覆盖磁盘上的旧文件：给 id 加后缀另存
					final_id = _unique_id(final_id)
					final_res_path = "%s/%s.%s" % [dir_res.rstrip("/"), final_id, ext]
					dest_abs = ProjectSettings.globalize_path(final_res_path)
			var mk := DirAccess.make_dir_recursive_absolute(dest_abs.get_base_dir())
			if mk != OK and mk != ERR_ALREADY_EXISTS:
				return {"ok": false, "error": "无法创建音效目录：" + dest_abs.get_base_dir()}
			var cp := DirAccess.copy_absolute(src_abs, dest_abs)
			if cp != OK:
				return {"ok": false, "error": "复制音频文件失败（错误码 %d）" % cp}
	if final_res_path == "":
		if not src_in_project:
			return {"ok": false, "error": "项目外文件必须复制到项目内（copy=true）"}
		final_res_path = "res://" + Util.norm_for_compare(src_abs).substr(root_cmp.length() + 1)
	# 写条目
	var item := _sanitize_item({
		"id": final_id,
		"title": str(opts.get("title", base_name)).strip_edges(),
		"path": final_res_path,
		"volume": opts.get("volume", 1.0),
		"pitch": opts.get("pitch", 1.0),
		"loop": opts.get("loop", false),
		"tags": opts.get("tags", ""),
		"size_bytes": size_bytes,
		"created_at": Util.now_iso()
	})
	if replace_existing:
		for i in range(items.size()):
			if str((items[i] as Dictionary).get("id", "")) == final_id:
				items[i] = item
				break
	else:
		items.append(item)
	if not save_data():
		return {"ok": false, "error": "保存音效库失败"}
	return {"ok": true, "id": final_id, "item": item.duplicate(true), "copied": copy_mode, "path": final_res_path}


func update_item(id: String, patch: Dictionary) -> Dictionary:
	var key := normalize_id(id)
	for i in range(items.size()):
		var cur: Dictionary = items[i]
		if str(cur.get("id", "")) != key:
			continue
		var merged: Dictionary = cur.duplicate(true)
		for k in patch.keys():
			if k in ["title", "volume", "pitch", "loop", "tags", "path"]:
				merged[str(k)] = patch[k]
		merged["id"] = key
		items[i] = _sanitize_item(merged)
		save_data()
		return {"ok": true, "item": (items[i] as Dictionary).duplicate(true)}
	return {"ok": false, "error": "音效 id 不存在：" + key}


func remove_item(id: String) -> bool:
	var key := normalize_id(id)
	for i in range(items.size()):
		if str((items[i] as Dictionary).get("id", "")) == key:
			items.remove_at(i)
			save_data()
			return true
	return false


## 读取音频流用于试听 / 运行时：先走 Godot 资源导入，失败时直接按文件解码。
func load_stream(res_path: String) -> AudioStream:
	if res_path == "":
		return null
	var abs_path := ProjectSettings.globalize_path(res_path) if res_path.begins_with("res://") or res_path.begins_with("user://") else res_path
	if not FileAccess.file_exists(abs_path):
		return null
	if ResourceLoader.exists(res_path):
		var res = ResourceLoader.load(res_path)
		if res is AudioStream:
			return res as AudioStream
	var ext := abs_path.get_extension().to_lower()
	match ext:
		"wav":
			return AudioStreamWAV.load_from_file(abs_path)
		"ogg":
			return AudioStreamOggVorbis.load_from_file(abs_path)
		"mp3":
			return AudioStreamMP3.load_from_file(abs_path)
	return null


func summary_text() -> String:
	return "%d 个音效" % items.size()

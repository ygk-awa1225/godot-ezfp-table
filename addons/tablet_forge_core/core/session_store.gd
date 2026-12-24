# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 会话历史：每个项目独立保存，切换/新建会话不丢历史；进程重启后自动恢复上次会话。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

signal changed

var data_dir: String = ""
var sessions_dir: String = ""
var state_path: String = ""


func _init(p_data_dir: String) -> void:
	data_dir = Util.canonical_path(p_data_dir)
	sessions_dir = data_dir.path_join("sessions")
	state_path = data_dir.path_join("state.json")
	if not DirAccess.dir_exists_absolute(sessions_dir):
		DirAccess.make_dir_recursive_absolute(sessions_dir)


func new_session_dict() -> Dictionary:
	var id := "s_%d_%d" % [Util.now_unix(), randi_range(1000, 9999)]
	var now := Util.now_iso()
	return {
		"id": id,
		"title": "新对话",
		"created_at": now,
		"updated_at": now,
		"updated_unix": Util.now_unix(),
		"messages": [],
		"cost": 0.0,
		"tokens": {"input": 0, "output": 0},
		"helper_calls": 0
	}


func _session_path(id: String) -> String:
	return sessions_dir.path_join(id + ".json")


func _valid_id(id: String) -> bool:
	if not id.begins_with("s_"):
		return false
	for ch in id:
		if not ((ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_"):
			return false
	return true


func get_current_id() -> String:
	var st = Util.read_json(state_path, {})
	if typeof(st) == TYPE_DICTIONARY:
		return str(st.get("current_session", ""))
	return ""


func set_current_id(id: String) -> void:
	Util.write_json(state_path, {"current_session": id})


func create_session() -> Dictionary:
	var s := new_session_dict()
	save_session(s)
	set_current_id(s["id"])
	changed.emit()
	return s


func save_session(session: Dictionary) -> bool:
	if not _valid_id(str(session.get("id", ""))):
		return false
	session["updated_unix"] = Util.now_unix()
	session["updated_at"] = Util.now_iso()
	var ok := Util.write_json(_session_path(str(session["id"])), session)
	changed.emit()
	return ok


func load_session(id: String) -> Dictionary:
	if not _valid_id(id):
		return {}
	var data = Util.read_json(_session_path(id), null)
	if typeof(data) != TYPE_DICTIONARY:
		return {}
	if typeof(data.get("messages", null)) != TYPE_ARRAY:
		data["messages"] = []
	if typeof(data.get("tokens", null)) != TYPE_DICTIONARY:
		data["tokens"] = {"input": 0, "output": 0}
	return data


func list_sessions() -> Array:
	var out: Array = []
	var d := DirAccess.open(sessions_dir)
	if d == null:
		return out
	for name in d.get_files():
		if not name.ends_with(".json"):
			continue
		var data = Util.read_json(sessions_dir.path_join(name), null)
		if typeof(data) != TYPE_DICTIONARY:
			continue
		out.append({
			"id": str(data.get("id", name.get_basename())),
			"title": str(data.get("title", "新对话")),
			"updated_at": str(data.get("updated_at", "")),
			"updated_unix": int(data.get("updated_unix", 0)),
			"message_count": data.get("messages", []).size(),
			"cost": float(data.get("cost", 0.0))
		})
	out.sort_custom(func(a, b): return int(a.get("updated_unix", 0)) > int(b.get("updated_unix", 0)))
	return out


func load_or_create_current() -> Dictionary:
	var id := get_current_id()
	if id != "":
		var s := load_session(id)
		if not s.is_empty():
			return s
	return create_session()


func delete_session(id: String) -> bool:
	if not _valid_id(id):
		return false
	var p := _session_path(id)
	if not FileAccess.file_exists(p):
		return false
	var err := DirAccess.remove_absolute(p)
	if err == OK and get_current_id() == id:
		set_current_id("")
	changed.emit()
	return err == OK

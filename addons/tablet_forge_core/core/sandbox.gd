# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 沙箱快照与恢复。快照保存在 user:// 下，不污染项目目录，也不进版本控制。
## 恢复前会自动为当前状态再做一份“恢复前自动备份”。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

signal changed

const IGNORED_NAMES := [".godot", ".tablet_forge", ".git", ".svn", ".hg"]
const ID_PREFIX := "snap_"

var project_root: String = ""
var snapshots_root: String = ""
var config_store
var _seq: int = 0


func _init(p_config_store, p_data_dir: String) -> void:
	config_store = p_config_store
	project_root = Util.norm_for_compare(p_config_store.project_root)
	snapshots_root = Util.canonical_path(p_data_dir).path_join("snapshots")
	if not DirAccess.dir_exists_absolute(snapshots_root):
		DirAccess.make_dir_recursive_absolute(snapshots_root)


func _max_bytes() -> int:
	return int(config_store.config.get("limits", {}).get("max_snapshot_mb", 256)) * 1024 * 1024


func _max_snapshots() -> int:
	return maxi(1, int(config_store.config.get("limits", {}).get("max_snapshots", 12)))


func _new_id() -> String:
	_seq += 1
	return "%s%d_%d_%04d" % [ID_PREFIX, Util.now_unix(), Time.get_ticks_msec() % 1000, _seq % 10000]


func _valid_id(id: String) -> bool:
	if not id.begins_with(ID_PREFIX):
		return false
	for ch in id:
		if not ((ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_"):
			return false
	return true


func _snapshot_dir(id: String) -> String:
	return snapshots_root.path_join(id)


func create_snapshot(label: String = "手动快照", auto: bool = false, do_prune: bool = true) -> Dictionary:
	if not DirAccess.dir_exists_absolute(snapshots_root):
		DirAccess.make_dir_recursive_absolute(snapshots_root)
	var id := _new_id()
	var snap_dir := _snapshot_dir(id)
	var files_dir := snap_dir.path_join("files")
	DirAccess.make_dir_recursive_absolute(files_dir)
	var stats := {"count": 0, "bytes": 0}
	var err := _copy_tree(project_root, files_dir, stats, _max_bytes())
	if err != "":
		_remove_tree(snap_dir)
		return {"ok": false, "error": err}
	var meta := {
		"id": id,
		"created_at": Util.now_iso(),
		"created_unix": Util.now_unix(),
		"label": label,
		"auto": auto,
		"file_count": int(stats["count"]),
		"total_bytes": int(stats["bytes"])
	}
	if not Util.write_json(snap_dir.path_join("meta.json"), meta):
		_remove_tree(snap_dir)
		return {"ok": false, "error": "无法写入快照元数据"}
	if do_prune:
		_prune()
	changed.emit()
	return {"ok": true, "snapshot": meta}


func ensure_auto_snapshot(label: String = "回合开始自动快照") -> Dictionary:
	return create_snapshot(label, true)


func list_snapshots() -> Array:
	var out: Array = []
	if not DirAccess.dir_exists_absolute(snapshots_root):
		return out
	var d := DirAccess.open(snapshots_root)
	if d == null:
		return out
	for name in d.get_directories():
		if not _valid_id(name):
			continue
		var meta = Util.read_json(_snapshot_dir(name).path_join("meta.json"), null)
		if typeof(meta) == TYPE_DICTIONARY:
			meta["id"] = name
			out.append(meta)
	out.sort_custom(func(a, b): return int(a.get("created_unix", 0)) > int(b.get("created_unix", 0)) or (int(a.get("created_unix", 0)) == int(b.get("created_unix", 0)) and str(a.get("id", "")) > str(b.get("id", ""))))
	return out


func latest_snapshot() -> Dictionary:
	var all := list_snapshots()
	return all[0] if all.size() > 0 else {}


func _prune() -> void:
	var all := list_snapshots()
	var keep := _max_snapshots()
	if all.size() <= keep:
		return
	for i in range(keep, all.size()):
		_remove_tree(_snapshot_dir(str(all[i].get("id", ""))))


func remove_snapshot(id: String) -> bool:
	if not _valid_id(id):
		return false
	var dir := _snapshot_dir(id)
	if not DirAccess.dir_exists_absolute(dir):
		return false
	_remove_tree(dir)
	changed.emit()
	return true


func restore_snapshot(id: String) -> Dictionary:
	if not _valid_id(id):
		return {"ok": false, "error": "快照 ID 非法"}
	var snap_dir := _snapshot_dir(id)
	var files_dir := snap_dir.path_join("files")
	if not DirAccess.dir_exists_absolute(files_dir):
		return {"ok": false, "error": "快照不存在或已损坏"}
	var meta = Util.read_json(snap_dir.path_join("meta.json"), {})
	# 1) 先给当前状态做一份救援快照，恢复失败或反悔时还能回来
	# 先不裁剪，避免把即将恢复的目标快照从最旧一端删掉；恢复完成后再统一裁剪。
	var rescue := create_snapshot("恢复前自动备份", true, false)
	if not bool(rescue.get("ok", false)):
		return {"ok": false, "error": "无法创建恢复前备份，已中止恢复：" + str(rescue.get("error", ""))}
	var rescue_id := str(rescue.get("snapshot", {}).get("id", ""))
	# 2) 清空项目工作文件（保留 .godot / .tablet_forge / .git 等内部目录）
	var clear_err := _clear_project()
	if clear_err != "":
		return {"ok": false, "error": "清理当前项目文件失败：" + clear_err, "rescue_id": rescue_id}
	# 3) 写回快照内容
	var stats := {"count": 0, "bytes": 0}
	var copy_err := _copy_tree(files_dir, project_root, stats, -1)
	if copy_err != "":
		return {"ok": false, "error": "写回快照失败：" + copy_err + "；可用救援快照 " + rescue_id + " 恢复", "rescue_id": rescue_id}
	_prune()
	changed.emit()
	return {
		"ok": true,
		"restored_id": id,
		"rescue_id": rescue_id,
		"file_count": int(stats["count"]),
		"label": str(meta.get("label", "")),
		"time": str(meta.get("created_at", ""))
	}


func _skip_name(name: String) -> bool:
	return name in IGNORED_NAMES


func _copy_tree(src_dir: String, dst_dir: String, stats: Dictionary, max_bytes: int) -> String:
	if not DirAccess.dir_exists_absolute(dst_dir):
		var mk := DirAccess.make_dir_recursive_absolute(dst_dir)
		if mk != OK:
			return "无法创建目录：" + dst_dir
	var d := DirAccess.open(src_dir)
	if d == null:
		return "无法读取目录：" + src_dir
	d.include_hidden = true
	d.include_navigational = false
	for name in d.get_files():
		if _skip_name(name):
			continue
		var src := src_dir.path_join(name)
		var dst := dst_dir.path_join(name)
		var f := FileAccess.open(src, FileAccess.READ)
		if f == null:
			continue
		var size := f.get_length()
		f.close()
		if max_bytes > 0 and int(stats["bytes"]) + size > max_bytes:
			return "超过快照体积上限（%d MB）；可在配置 limits.max_snapshot_mb 调大" % int(max_bytes / 1048576)
		if DirAccess.dir_exists_absolute(dst):
			_remove_tree(dst)
		var err := DirAccess.copy_absolute(src, dst)
		if err != OK:
			return "复制文件失败：%s（错误码 %d）" % [src, err]
		stats["count"] = int(stats["count"]) + 1
		stats["bytes"] = int(stats["bytes"]) + size
	for sub in d.get_directories():
		if _skip_name(sub) or d.is_link(sub):
			continue
		var sub_src := src_dir.path_join(sub)
		var sub_dst := dst_dir.path_join(sub)
		var e := _copy_tree(sub_src, sub_dst, stats, max_bytes)
		if e != "":
			return e
	return ""


func _clear_project() -> String:
	var d := DirAccess.open(project_root)
	if d == null:
		return "无法打开项目目录"
	d.include_hidden = true
	d.include_navigational = false
	for name in d.get_files():
		if _skip_name(name):
			continue
		var err := DirAccess.remove_absolute(project_root.path_join(name))
		if err != OK and err != ERR_FILE_NOT_FOUND:
			return "无法删除 %s（错误码 %d）" % [name, err]
	for sub in d.get_directories():
		if _skip_name(sub):
			continue
		if d.is_link(sub):
			d.remove(sub)
			continue
		var err2 := _remove_tree(project_root.path_join(sub))
		if err2 != "":
			return err2
	return ""


func _remove_tree(path: String) -> String:
	if not DirAccess.dir_exists_absolute(path):
		if FileAccess.file_exists(path):
			var errf := DirAccess.remove_absolute(path)
			if errf != OK and errf != ERR_FILE_NOT_FOUND:
				return "无法删除文件：" + path
		return ""
	var parent := path.get_base_dir()
	var base := path.get_file()
	var pd := DirAccess.open(parent)
	if pd != null and pd.is_link(base):
		pd.remove(base)
		return ""
	var d := DirAccess.open(path)
	if d == null:
		return "无法打开目录：" + path
	d.include_hidden = true
	d.include_navigational = false
	for name in d.get_files():
		var e := DirAccess.remove_absolute(path.path_join(name))
		if e != OK and e != ERR_FILE_NOT_FOUND:
			return "无法删除：" + path.path_join(name)
	for sub in d.get_directories():
		var e2 := _remove_tree(path.path_join(sub))
		if e2 != "":
			return e2
	var err := DirAccess.remove_absolute(path)
	if err != OK and err != ERR_FILE_NOT_FOUND:
		return "无法删除目录：" + path
	return ""

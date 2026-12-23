# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 沙箱快照与恢复。快照保存在 user:// 下，不污染项目目录，也不进版本控制。
## 两种模式：
##   incremental（AI 回合自动快照）：开始时只建空清单，真正改某个文件/目录前才备份该路径，
##     因此大型项目也瞬间开始、不因资源体积大而拒绝一切修改；恢复时只还原被改动的路径，
##     不会清空项目，也不会丢符号链接。
##   full（手动整项目快照）：完整复制项目树，适合版本发布前的整体存档。
## 恢复前会自动为当前状态再做一份“恢复前自动备份”。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

signal changed

const IGNORED_NAMES := [".godot", ".tablet_forge", ".git", ".svn", ".hg"]
const ID_PREFIX := "snap_"
const META_FILE := "meta.json"
const MANIFEST_FILE := "manifest.json"
const BACKUP_DIR := "backups"

var project_root: String = ""
var snapshots_root: String = ""
var config_store
var _seq: int = 0
## 进行中的增量快照：id -> {dir, meta, manifest:{entries:{}}, bytes}
var _turns: Dictionary = {}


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



func _is_link(path: String) -> bool:
	var parent := path.get_base_dir()
	var d := DirAccess.open(parent)
	return d != null and d.is_link(path)


func _read_link(path: String) -> String:
	var parent := path.get_base_dir()
	var d := DirAccess.open(parent)
	return d.read_link(path) if d != null else ""


func _create_link(target: String, link_path: String) -> int:
	var parent := link_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var d := DirAccess.open(parent)
	if d == null:
		return ERR_CANT_OPEN
	return d.create_link(target, link_path)


func _skip_name(name: String) -> bool:
	return name in IGNORED_NAMES


func _is_ignored_path(abs_path: String) -> bool:
	if not Util.is_inside(abs_path, project_root):
		return true
	var rel := Util.rel_from_project(abs_path, project_root).replace("\\", "/")
	if rel == "" or rel == ".":
		return true
	for part in rel.split("/"):
		if part == "" or part == ".":
			continue
		if _skip_name(part):
			return true
	return false


func _inside_project(abs_path: String) -> bool:
	return Util.is_inside(Util.norm_for_compare(abs_path), project_root)


func _write_meta(id: String, meta: Dictionary) -> bool:
	return Util.write_json(_snapshot_dir(id).path_join(META_FILE), meta)


# ===========================================================================
# 增量回合快照（AI 自动快照）
# ===========================================================================

func begin_turn(label: String = "回合开始自动快照", auto: bool = true) -> Dictionary:
	if not DirAccess.dir_exists_absolute(snapshots_root):
		DirAccess.make_dir_recursive_absolute(snapshots_root)
	var id := _new_id()
	var snap_dir := _snapshot_dir(id)
	if DirAccess.dir_exists_absolute(snap_dir):
		_remove_tree(snap_dir)
	DirAccess.make_dir_recursive_absolute(snap_dir)
	var meta := {
		"id": id,
		"created_at": Util.now_iso(),
		"created_unix": Util.now_unix(),
		"label": label,
		"auto": auto,
		"mode": "incremental",
		"file_count": 0,
		"total_bytes": 0,
		"complete": true
	}
	if not _write_meta(id, meta):
		_remove_tree(snap_dir)
		return {"ok": false, "error": "无法写入快照元数据"}
	if not Util.write_json(snap_dir.path_join(MANIFEST_FILE), {"entries": {}, "next": 1}):
		_remove_tree(snap_dir)
		return {"ok": false, "error": "无法写入快照清单"}
	_turns[id] = {"dir": snap_dir, "meta": meta, "manifest": {"entries": {}, "next": 1}, "bytes": 0}
	return {"ok": true, "snapshot": meta.duplicate(true)}


func ensure_auto_snapshot(label: String = "回合开始自动快照") -> Dictionary:
	# 兼容旧调用：自动快照现在按需增量记录，不再整包复制项目。
	return begin_turn(label, true)


## 在改动之前备份单个路径（文件 / 目录 / 符号链接 / 原本不存在）。超上限或失败时返回 ok=false，调用方必须中止改动。
func backup_for_turn(snapshot_id: String, abs_path: String) -> Dictionary:
	if snapshot_id == "" or not _turns.has(snapshot_id):
		return {"ok": true, "skipped": true}
	return backup_path(snapshot_id, abs_path)


func backup_path(snapshot_id: String, abs_path: String) -> Dictionary:
	if not _turns.has(snapshot_id):
		return {"ok": false, "error": "快照不存在或已结束：" + snapshot_id}
	var abs_norm := Util.norm_for_compare(abs_path)
	if not _inside_project(abs_norm):
		return {"ok": false, "error": "快照只记录项目内路径：" + abs_path}
	if _is_ignored_path(abs_norm):
		return {"ok": true, "skipped": true}
	var rel := Util.rel_from_project(abs_norm, project_root).replace("\\", "/")
	var turn: Dictionary = _turns[snapshot_id]
	var entries: Dictionary = turn["manifest"]["entries"]
	if entries.has(rel):
		return {"ok": true, "already": true}
	var backup_root := str(turn["dir"]).path_join(BACKUP_DIR)
	if not DirAccess.dir_exists_absolute(backup_root):
		DirAccess.make_dir_recursive_absolute(backup_root)
	var idx := int(turn["manifest"].get("next", 1))
	var entry: Dictionary = {}
	if not _path_exists_abs(abs_norm):
		entry = {"type": "absent"}
	elif _is_link(abs_norm):
		entry = {"type": "symlink", "target": str(_read_link(abs_norm))}
	elif DirAccess.dir_exists_absolute(abs_norm):
		var stats := {"count": 0, "bytes": 0}
		var sz := _tree_size(abs_norm)
		if int(turn["bytes"]) + int(sz["bytes"]) > _max_bytes():
			return {"ok": false, "error": "本次改动要备份的目录超过快照上限 %d MB（可在 limits.max_snapshot_mb 调大）" % int(_max_bytes() / 1048576)}
		var name := "dir_%06d" % idx
		var e := _copy_tree(abs_norm, backup_root.path_join(name), stats, -1)
		if e != "":
			return {"ok": false, "error": e}
		entry = {"type": "dir", "backup": name}
		turn["bytes"] = int(turn["bytes"]) + int(stats["bytes"])
	else:
		var f := FileAccess.open(abs_norm, FileAccess.READ)
		if f == null:
			return {"ok": false, "error": "无法读取待备份文件：" + rel}
		var size := f.get_length()
		f.close()
		if int(turn["bytes"]) + size > _max_bytes():
			return {"ok": false, "error": "本次回合改动累计备份超过上限 %d MB（可在 limits.max_snapshot_mb 调大）" % int(_max_bytes() / 1048576)}
		var bname := "file_%06d.bin" % idx
		var dst := backup_root.path_join(bname)
		if FileAccess.file_exists(dst):
			DirAccess.remove_absolute(dst)
		if DirAccess.copy_absolute(abs_norm, dst) != OK:
			return {"ok": false, "error": "备份文件失败：" + rel}
		entry = {"type": "file", "backup": bname}
		turn["bytes"] = int(turn["bytes"]) + size
	entries[rel] = entry
	turn["manifest"]["next"] = idx + 1
	if not _save_turn(snapshot_id):
		return {"ok": false, "error": "无法写入快照清单"}
	return {"ok": true, "recorded": rel, "type": str(entry.get("type", ""))}


## 终端命令等无法预知改动范围的工具：把当前整个项目纳入增量快照（受体积上限约束）。
func backup_project_full(snapshot_id: String) -> Dictionary:
	if not _turns.has(snapshot_id):
		return {"ok": true, "skipped": true}
	var err := _walk_backup_project(snapshot_id, project_root)
	if err != "":
		return {"ok": false, "error": err}
	return {"ok": true}


func _walk_backup_project(snapshot_id: String, dir_abs: String) -> String:
	var d := DirAccess.open(dir_abs)
	if d == null:
		return "无法读取目录：" + dir_abs
	d.include_hidden = true
	d.include_navigational = false
	for name in d.get_files():
		if _skip_name(name):
			continue
		var res: Dictionary = backup_path(snapshot_id, dir_abs.path_join(name))
		if not bool(res.get("ok", false)):
			return str(res.get("error", "备份失败"))
	for sub in d.get_directories():
		if _skip_name(sub):
			continue
		var sub_abs := dir_abs.path_join(sub)
		if d.is_link(sub):
			var res2: Dictionary = backup_path(snapshot_id, sub_abs)
			if not bool(res2.get("ok", false)):
				return str(res2.get("error", "备份失败"))
			continue
		var e := _walk_backup_project(snapshot_id, sub_abs)
		if e != "":
			return e
	return ""


func _save_turn(snapshot_id: String) -> bool:
	if not _turns.has(snapshot_id):
		return false
	var turn: Dictionary = _turns[snapshot_id]
	var snap_dir := str(turn["dir"])
	if not Util.write_json(snap_dir.path_join(MANIFEST_FILE), turn["manifest"]):
		return false
	var meta: Dictionary = turn["meta"]
	meta["file_count"] = (turn["manifest"]["entries"] as Dictionary).size()
	meta["total_bytes"] = int(turn["bytes"])
	turn["meta"] = meta
	Util.write_json(snap_dir.path_join(META_FILE), meta)
	return true


func commit_turn(snapshot_id: String, do_prune: bool = true) -> void:
	if snapshot_id == "":
		return
	if _turns.has(snapshot_id):
		_save_turn(snapshot_id)
		_turns.erase(snapshot_id)
		if do_prune:
			_prune()
		changed.emit()


func _tree_size(dir_abs: String) -> Dictionary:
	var files := 0
	var bytes := 0
	var d := DirAccess.open(dir_abs)
	if d == null:
		return {"count": 0, "bytes": 0}
	d.include_hidden = true
	d.include_navigational = false
	for name in d.get_files():
		files += 1
		var fa := FileAccess.open(dir_abs.path_join(name), FileAccess.READ)
		if fa != null:
			bytes += fa.get_length()
			fa.close()
	for sub in d.get_directories():
		var st := _tree_size(dir_abs.path_join(sub))
		files += int(st["count"])
		bytes += int(st["bytes"])
	return {"count": files, "bytes": bytes}


# ===========================================================================
# 手动整项目快照（full 模式）
# ===========================================================================

func create_snapshot(label: String = "手动快照", auto: bool = false, do_prune: bool = true) -> Dictionary:
	if not DirAccess.dir_exists_absolute(snapshots_root):
		DirAccess.make_dir_recursive_absolute(snapshots_root)
	var id := _new_id()
	var snap_dir := _snapshot_dir(id)
	var files_dir := snap_dir.path_join("files")
	DirAccess.make_dir_recursive_absolute(files_dir)
	var stats := {"count": 0, "bytes": 0, "links": {}}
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
		"mode": "full",
		"file_count": int(stats["count"]),
		"total_bytes": int(stats["bytes"]),
		"links": stats.get("links", {})
	}
	if not Util.write_json(snap_dir.path_join(META_FILE), meta):
		_remove_tree(snap_dir)
		return {"ok": false, "error": "无法写入快照元数据"}
	if do_prune:
		_prune()
	changed.emit()
	return {"ok": true, "snapshot": meta}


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
		var snap_dir := _snapshot_dir(name)
		if _turns.has(name):
			continue
		var meta = Util.read_json(snap_dir.path_join(META_FILE), null)
		if typeof(meta) == TYPE_DICTIONARY:
			meta["id"] = name
			out.append(meta)
	out.sort_custom(func(a, b): return int(a.get("created_unix", 0)) > int(b.get("created_unix", 0)) or (int(a.get("created_unix", 0)) == int(b.get("created_unix", 0)) and str(a.get("id", "")) > str(b.get("id", ""))))
	return out


func latest_snapshot() -> Dictionary:
	var all := list_snapshots()
	return all[0] if all.size() > 0 else {}


func _prune() -> void:
	var keep := _max_snapshots()
	# 进行中的回合快照不参与裁剪
	var all: Array = []
	for s in list_snapshots():
		if not _turns.has(str(s.get("id", ""))):
			all.append(s)
	if all.size() <= keep:
		return
	for i in range(keep, all.size()):
		_remove_tree(_snapshot_dir(str(all[i].get("id", ""))))


func remove_snapshot(id: String) -> bool:
	if not _valid_id(id):
		return false
	_turns.erase(id)
	var dir := _snapshot_dir(id)
	if not DirAccess.dir_exists_absolute(dir):
		return false
	_remove_tree(dir)
	changed.emit()
	return true


# ===========================================================================
# 恢复
# ===========================================================================

func restore_snapshot(id: String) -> Dictionary:
	if not _valid_id(id):
		return {"ok": false, "error": "快照 ID 非法"}
	var snap_dir := _snapshot_dir(id)
	if not DirAccess.dir_exists_absolute(snap_dir):
		return {"ok": false, "error": "快照不存在或已损坏"}
	var meta = Util.read_json(snap_dir.path_join(META_FILE), {})
	if typeof(meta) != TYPE_DICTIONARY:
		meta = {}
	if str(meta.get("mode", "")) == "incremental" or FileAccess.file_exists(snap_dir.path_join(MANIFEST_FILE)):
		return _restore_incremental(id, snap_dir, meta)
	return _restore_full(id, snap_dir, meta)


func _restore_incremental(id: String, snap_dir: String, meta: Dictionary) -> Dictionary:
	var manifest = Util.read_json(snap_dir.path_join(MANIFEST_FILE), {})
	var entries: Dictionary = {}
	if typeof(manifest) == TYPE_DICTIONARY and typeof(manifest.get("entries", null)) == TYPE_DICTIONARY:
		entries = manifest["entries"]
	# 1) 给将被还原的路径建立救援快照（只备份这些路径的当前状态）
	var rescue_id := ""
	if not entries.is_empty():
		var rb: Dictionary = begin_turn("恢复前自动备份", true)
		if bool(rb.get("ok", false)):
			rescue_id = str(rb.get("snapshot", {}).get("id", ""))
			for rel in entries.keys():
				var abs_p: String = project_root.path_join(str(rel))
				var br: Dictionary = backup_path(rescue_id, abs_p)
				if not bool(br.get("ok", false)):
					# 救援快照无法覆盖时仍继续恢复，但记住原因
					meta["rescue_warning"] = str(br.get("error", ""))
			commit_turn(rescue_id, false)
	# 2) 逐项还原（只动清单里记录的路径，不全量清空项目，保留其它文件与符号链接）
	var backup_root := snap_dir.path_join(BACKUP_DIR)
	var restored := 0
	var errors: Array = []
	for rel in entries.keys():
		var entry: Dictionary = entries[rel]
		var abs_path: String = project_root.path_join(str(rel))
		var etype := str(entry.get("type", ""))
		var err := ""
		match etype:
			"absent":
				err = _remove_any(abs_path)
			"file":
				err = _restore_file(backup_root.path_join(str(entry.get("backup", ""))), abs_path)
			"symlink":
				_remove_any(abs_path)
				var parent := abs_path.get_base_dir()
				if not DirAccess.dir_exists_absolute(parent):
					DirAccess.make_dir_recursive_absolute(parent)
				var lerr := _create_link(str(entry.get("target", "")), abs_path)
				if lerr != OK:
					err = "重建符号链接失败：" + rel
			"dir":
				_remove_any(abs_path)
				var stats := {"count": 0, "bytes": 0, "links": {}}
				err = _copy_tree(backup_root.path_join(str(entry.get("backup", ""))), abs_path, stats, -1)
			_:
				err = "未知备份类型：" + etype
		if err != "":
			errors.append(err)
		else:
			restored += 1
	_prune()
	changed.emit()
	if not errors.is_empty():
		return {"ok": false, "error": "部分文件恢复失败：" + "；".join(errors.slice(0, 4)), "rescue_id": rescue_id, "restored": restored}
	return {
		"ok": true,
		"restored_id": id,
		"rescue_id": rescue_id,
		"file_count": restored,
		"label": str(meta.get("label", "")),
		"time": str(meta.get("created_at", ""))
	}


func _restore_file(backup_abs: String, abs_path: String) -> String:
	if not FileAccess.file_exists(backup_abs):
		return "备份文件缺失：" + backup_abs.get_file()
	_remove_any(abs_path)
	var parent := abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var e := DirAccess.copy_absolute(backup_abs, abs_path)
	if e != OK:
		return "写回文件失败（错误码 %d）：%s" % [e, abs_path]
	return ""


func _remove_any(abs_path: String) -> String:
	if _is_link(abs_path) or FileAccess.file_exists(abs_path):
		var e := DirAccess.remove_absolute(abs_path)
		return "" if (e == OK or e == ERR_FILE_NOT_FOUND) else "无法删除文件：" + abs_path
	if DirAccess.dir_exists_absolute(abs_path):
		return _remove_tree(abs_path)
	return ""


func _restore_full(id: String, snap_dir: String, meta: Dictionary) -> Dictionary:
	var files_dir := snap_dir.path_join("files")
	if not DirAccess.dir_exists_absolute(files_dir):
		return {"ok": false, "error": "快照不存在或已损坏"}
	# 1) 先给当前状态做一份救援快照，恢复失败或反悔时还能回来
	var rescue := create_snapshot("恢复前自动备份", true, false)
	if not bool(rescue.get("ok", false)):
		return {"ok": false, "error": "无法创建恢复前备份，已中止恢复：" + str(rescue.get("error", ""))}
	var rescue_id := str(rescue.get("snapshot", {}).get("id", ""))
	# 2) 清空项目工作文件（保留 .godot / .tablet_forge / .git 等内部目录）
	var clear_err := _clear_project()
	if clear_err != "":
		return {"ok": false, "error": "清理当前项目文件失败：" + clear_err, "rescue_id": rescue_id}
	# 3) 写回快照内容
	var stats := {"count": 0, "bytes": 0, "links": {}}
	var copy_err := _copy_tree(files_dir, project_root, stats, -1)
	if copy_err != "":
		return {"ok": false, "error": "写回快照失败：" + copy_err + "；可用救援快照 " + rescue_id + " 恢复", "rescue_id": rescue_id}
	# 4) 还原符号链接（full 快照在 meta.links 记录相对路径 -> 目标）
	var links = meta.get("links", {})
	if typeof(links) == TYPE_DICTIONARY:
		for rel in links.keys():
			var lp := project_root.path_join(str(rel))
			if not _is_link(lp):
				var parent := lp.get_base_dir()
				if not DirAccess.dir_exists_absolute(parent):
					DirAccess.make_dir_recursive_absolute(parent)
				_create_link(str(links[rel]), lp)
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


func _path_exists_abs(abs_path: String) -> bool:
	return FileAccess.file_exists(abs_path) or DirAccess.dir_exists_absolute(abs_path) or _is_link(abs_path)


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
		if d.is_link(name):
			var rel_link := Util.rel_from_project(src, project_root) if _inside_project(src) else src
			if not stats.has("links"):
				stats["links"] = {}
			(stats["links"] as Dictionary)[rel_link] = str(_read_link(src))
			continue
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
		if _skip_name(sub):
			continue
		var sub_src := src_dir.path_join(sub)
		if d.is_link(sub):
			var rel_link2 := Util.rel_from_project(sub_src, project_root) if _inside_project(sub_src) else sub_src
			if not stats.has("links"):
				stats["links"] = {}
			(stats["links"] as Dictionary)[rel_link2] = str(_read_link(sub_src))
			continue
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
	if _is_link(path):
		var le := DirAccess.remove_absolute(path)
		return "" if (le == OK or le == ERR_FILE_NOT_FOUND) else "无法删除链接：" + path
	if not DirAccess.dir_exists_absolute(path):
		if FileAccess.file_exists(path):
			var errf := DirAccess.remove_absolute(path)
			if errf != OK and errf != ERR_FILE_NOT_FOUND:
				return "无法删除文件：" + path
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
		if d.is_link(sub):
			d.remove(sub)
			continue
		var e2 := _remove_tree(path.path_join(sub))
		if e2 != "":
			return e2
	var err := DirAccess.remove_absolute(path)
	if err != OK and err != ERR_FILE_NOT_FOUND:
		return "无法删除目录：" + path
	return ""

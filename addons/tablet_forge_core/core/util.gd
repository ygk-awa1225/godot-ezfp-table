# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 通用路径、JSON 与格式化工具。所有路径判断都基于规范化后的绝对路径。

const APP_DIR := "user://tablet_ai_forge"


static func now_iso() -> String:
	return Time.get_datetime_string_from_system(false, true)


static func now_unix() -> int:
	return int(Time.get_unix_time_from_system())


static func human_time(iso: String) -> String:
	if iso.length() >= 16:
		return iso.substr(5, 11)
	return iso


static func format_bytes(n: int) -> String:
	if n < 1024:
		return "%d B" % n
	if n < 1024 * 1024:
		return "%.1f KB" % (float(n) / 1024.0)
	return "%.1f MB" % (float(n) / 1048576.0)


static func format_money(v: float, currency: String = "$") -> String:
	if absf(v) >= 1.0:
		return "%s%.2f" % [currency, v]
	return "%s%.4f" % [currency, v]


static func truncate(s: String, max_chars: int, suffix: String = "…") -> String:
	if s.length() <= max_chars:
		return s
	if max_chars <= suffix.length():
		return s.substr(0, max_chars)
	return s.substr(0, max_chars - suffix.length()) + suffix


static func title_from_text(text: String, max_len: int = 22) -> String:
	var t := text.strip_edges().replace("\n", " ").replace("\r", " ")
	while t.find("  ") >= 0:
		t = t.replace("  ", " ")
	if t == "":
		return "新对话"
	return truncate(t, max_len)


static func slug(s: String, fallback: String = "x") -> String:
	var out := ""
	for ch in s.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_":
			out += ch
		else:
			out += "_"
	while out.find("__") >= 0:
		out = out.replace("__", "_")
	out = out.strip_edges().lstrip("_").rstrip("_")
	if out == "":
		return fallback
	return out


static func mcp_tool_name(server_id: String, tool_name: String) -> String:
	return "mcp__" + slug(server_id, "srv") + "__" + slug(tool_name, "tool")


static func _resolve_links(abs_path: String, depth: int) -> String:
	if depth > 8:
		return abs_path
	var drive := ""
	var rest := abs_path
	if rest.begins_with("/"):
		rest = rest.substr(1)
	else:
		var idx := rest.find("/")
		if idx >= 0:
			drive = rest.substr(0, idx)
			rest = rest.substr(idx + 1)
	var parts := rest.split("/", false)
	var cur := "/" if drive == "" else drive + "/"
	for i in range(parts.size()):
		var part: String = parts[i]
		if part == "" or part == ".":
			continue
		var next_path: String = ("/" + part) if cur == "/" else cur.path_join(part)
		var dir := DirAccess.open(cur)
		if dir != null and dir.is_link(part):
			var target := dir.read_link(part)
			if target != "":
				var new_path := target
				if not new_path.is_absolute_path():
					new_path = cur.path_join(new_path)
				new_path = new_path.simplify_path()
				var tail := ""
				if i + 1 < parts.size():
					tail = "/".join(parts.slice(i + 1))
				var combined := new_path if tail == "" else new_path.path_join(tail)
				combined = combined.simplify_path()
				if combined == abs_path:
					return combined
				return _resolve_links(combined, depth + 1)
		cur = next_path
	return abs_path


static func canonical_path(raw: String, base_dir: String = "") -> String:
	var p := raw.strip_edges()
	if p == "":
		p = "."
	if p == "~" or p.begins_with("~/") or p.begins_with("~\\"):
		var home := OS.get_environment("HOME")
		if home == "":
			home = OS.get_environment("USERPROFILE")
		if home != "":
			p = home if p == "~" else home.path_join(p.substr(2))
	var abs_path := p
	if p.begins_with("res://") or p.begins_with("user://"):
		abs_path = ProjectSettings.globalize_path(p)
	elif not p.is_absolute_path():
		var base := base_dir
		if base == "":
			base = ProjectSettings.globalize_path("res://")
		abs_path = base.path_join(p)
	abs_path = abs_path.simplify_path()
	if abs_path == "":
		abs_path = "/"
	return _resolve_links(abs_path, 0)


static func norm_for_compare(p: String) -> String:
	var out := p.simplify_path()
	while out.length() > 1 and out.ends_with("/"):
		out = out.substr(0, out.length() - 1)
	if OS.get_name() == "Windows":
		out = out.to_lower()
	return out


static func is_inside(path: String, root: String) -> bool:
	var p := norm_for_compare(path)
	var r := norm_for_compare(root)
	if p == r:
		return true
	if r == "/":
		return p.begins_with("/")
	return p.begins_with(r + "/")


static func abs_to_res(abs_path: String, project_root: String) -> String:
	if not is_inside(abs_path, project_root):
		return abs_path
	var root := norm_for_compare(project_root)
	var p := norm_for_compare(abs_path)
	if p == root:
		return "res://"
	var rel := p.substr(root.length() + 1)
	return "res://" + rel


static func display_path(abs_path: String, project_root: String) -> String:
	if is_inside(abs_path, project_root):
		return abs_to_res(abs_path, project_root)
	return abs_path


static func rel_from_project(abs_path: String, project_root: String) -> String:
	if not is_inside(abs_path, project_root):
		return ""
	var root := norm_for_compare(project_root)
	var p := norm_for_compare(abs_path)
	if p == root:
		return ""
	return p.substr(root.length() + 1)


static func read_json(path: String, fallback):
	if not FileAccess.file_exists(path):
		return fallback
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return fallback
	var txt := f.get_as_text()
	f.close()
	if txt.strip_edges() == "":
		return fallback
	var data = JSON.parse_string(txt)
	if data == null:
		push_warning("Tablet Forge: JSON 解析失败: " + path)
		return fallback
	return data


static func write_text_atomic(path: String, txt: String) -> bool:
	var dir := path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		if DirAccess.make_dir_recursive_absolute(dir) != OK:
			push_error("Tablet Forge: 无法创建目录 " + dir)
			return false
	# 先写临时文件再原子替换，避免移动端被系统杀进程时留下半截文件导致数据损坏
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("Tablet Forge: 无法写入 " + path + " (" + str(FileAccess.get_open_error()) + ")")
		return false
	f.store_string(txt)
	f.close()
	if DirAccess.rename_absolute(tmp, path) == OK:
		return true
	# Windows 等不允许覆盖重命名的平台回退为直接写入
	var f2 := FileAccess.open(path, FileAccess.WRITE)
	if f2 == null:
		DirAccess.remove_absolute(tmp)
		push_error("Tablet Forge: 无法写入 " + path + " (" + str(FileAccess.get_open_error()) + ")")
		return false
	f2.store_string(txt)
	f2.close()
	DirAccess.remove_absolute(tmp)
	return true


static func write_json(path: String, data) -> bool:
	return write_text_atomic(path, JSON.stringify(data, "\t"))


static func sanitize_filename(name: String) -> String:
	var base := name.get_file().strip_edges()
	if base == "" or base == "." or base == "..":
		return "download.bin"
	var out := ""
	for ch in base:
		var code := ch.unicode_at(0)
		var ok := (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122)
		ok = ok or ch in [".", "-", "_", " ", "(", ")"]
		if code > 127:
			ok = true
		out += ch if ok else "_"
	out = out.strip_edges().lstrip(".")
	if out == "":
		return "download.bin"
	return out


static func expand_user_path(raw: String) -> String:
	var s := raw.strip_edges()
	if s.begins_with("res://") or s.begins_with("user://"):
		return ProjectSettings.globalize_path(s)
	return s

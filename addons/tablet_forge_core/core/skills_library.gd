extends RefCounted
## 内置 AI Skill 库：pixelcore / papercraft / atlas 等 Agent Skills 原文 + 用户自定义技能。
## 只做“发现 + 分段读取 + 检索”，供系统提示给目录、由 AI 用 skill_read 按需读全文，避免撑爆上下文。

signal changed

const BUILTIN_DIR := "res://addons/tablet_forge_core/skills"
const CUSTOM_DIR := "res://.tablet_forge/skills"
const DEFAULT_LIMIT := 6000
const MAX_LIMIT := 12000

var _skills: Dictionary = {}


func _init(_project_root: String = "") -> void:
	reload()


func reload() -> void:
	_skills.clear()
	_scan(ProjectSettings.globalize_path(BUILTIN_DIR), true)
	_scan(ProjectSettings.globalize_path(CUSTOM_DIR), false)
	changed.emit()


func _scan(base_abs: String, builtin: bool) -> void:
	if base_abs == "" or not DirAccess.dir_exists_absolute(base_abs):
		return
	var root_d := DirAccess.open(base_abs)
	if root_d == null:
		return
	for f in root_d.get_files():
		var low := f.to_lower()
		if low.ends_with(".md") and low != "notice.md" and low != "readme.md":
			_register_single(base_abs.path_join(f), builtin)
	for sub in root_d.get_directories():
		if sub.begins_with("."):
			continue
		_scan_dir(base_abs.path_join(sub), builtin, 0)


func _scan_dir(dir_abs: String, builtin: bool, depth: int) -> void:
	if depth > 3:
		return
	var skill_md := dir_abs.path_join("SKILL.md")
	if FileAccess.file_exists(skill_md):
		_register_dir(dir_abs, skill_md, builtin)
		return
	var d := DirAccess.open(dir_abs)
	if d == null:
		return
	for sub in d.get_directories():
		if sub.begins_with("."):
			continue
		_scan_dir(dir_abs.path_join(sub), builtin, depth + 1)


func _register_dir(dir_abs: String, skill_md: String, builtin: bool) -> void:
	var text := _read_text_file(skill_md)
	var meta := _parse_front(text)
	var id := _slug(str(meta.get("name", "")))
	if id == "":
		id = _slug(dir_abs.get_file())
	if id == "":
		return
	var files: Array = []
	_collect_md(dir_abs, dir_abs, files)
	files.sort()
	_skills[id] = {
		"id": id,
		"name": str(meta.get("name", id)),
		"description": str(meta.get("description", "")),
		"dir": dir_abs,
		"entry": "SKILL.md",
		"builtin": builtin,
		"group": _group_of(dir_abs, builtin),
		"files": files,
		"chars": text.strip_edges().length(),
	}


func _register_single(file_abs: String, builtin: bool) -> void:
	var text := _read_text_file(file_abs)
	var meta := _parse_front(text)
	var fname := file_abs.get_file()
	var id := _slug(str(meta.get("name", "")))
	if id == "":
		id = _slug(fname.get_basename())
	if id == "" or _skills.has(id):
		return
	_skills[id] = {
		"id": id,
		"name": str(meta.get("name", id)),
		"description": str(meta.get("description", "")),
		"dir": file_abs.get_base_dir(),
		"entry": fname,
		"builtin": builtin,
		"group": _group_of(file_abs.get_base_dir(), builtin),
		"files": [fname],
		"chars": text.strip_edges().length(),
	}


func _collect_md(root_abs: String, cur_abs: String, out: Array) -> void:
	var d := DirAccess.open(cur_abs)
	if d == null:
		return
	for f in d.get_files():
		if f.to_lower().ends_with(".md"):
			var full := cur_abs.path_join(f)
			out.append(full.trim_prefix(root_abs + "/"))
	for sub in d.get_directories():
		if sub.begins_with("."):
			continue
		_collect_md(root_abs, cur_abs.path_join(sub), out)


static func _group_of(dir_abs: String, builtin: bool) -> String:
	var low := dir_abs.replace("\\", "/").to_lower()
	if low.find("/pixelcore") >= 0:
		return "pixelcore"
	if low.find("/papercraft") >= 0:
		return "papercraft"
	if low.find("/atlas") >= 0:
		return "atlas"
	return "builtin" if builtin else "custom"


static func _slug(raw: String) -> String:
	var s := raw.strip_edges().to_lower()
	var out := ""
	for i in range(s.length()):
		var ch := s[i]
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "-" or ch == "_":
			out += ch
		elif ch == " " or ch == ".":
			out += "-"
	return out.strip_edges()


static func _read_text_file(abs_path: String) -> String:
	var fa := FileAccess.open(abs_path, FileAccess.READ)
	if fa == null:
		return ""
	var txt := fa.get_as_text()
	fa.close()
	return txt


static func _unquote(s: String) -> String:
	var t := s.strip_edges()
	if t.length() >= 2 and ((t.begins_with("\"") and t.ends_with("\"")) or (t.begins_with("'") and t.ends_with("'"))):
		return t.substr(1, t.length() - 2)
	return t


static func _parse_front(text: String) -> Dictionary:
	var meta := {"name": "", "description": ""}
	var lines := text.split("\n")
	if lines.size() == 0 or lines[0].strip_edges() != "---":
		return meta
	var key := ""
	var i := 1
	while i < lines.size() and i < 60:
		var ln: String = lines[i]
		var st := ln.strip_edges()
		if st == "---":
			break
		if ln.begins_with(" ") or ln.begins_with("\t"):
			# 多行值续行（description: >- 等）
			if key == "name" or key == "description":
				if st != "":
					meta[key] = (str(meta[key]) + " " + st).strip_edges()
		else:
			var c := ln.find(":")
			if c > 0:
				var k := ln.substr(0, c).strip_edges().to_lower()
				if k == "name" or k == "description":
					var v := ln.substr(c + 1).strip_edges()
					if v == ">" or v == ">-" or v == "|" or v == "|-":
						v = ""
					meta[k] = v
					key = k
				else:
					key = ""
		i += 1
	meta["name"] = _unquote(str(meta["name"]))
	meta["description"] = _unquote(str(meta["description"]))
	return meta


static func _clip(s: String, max_chars: int) -> String:
	var t := s.replace("\r", " ").replace("\n", " ").strip_edges()
	if t.length() <= max_chars:
		return t
	return t.substr(0, max_chars) + "…"


func list_skills() -> Array:
	var ids: Array = _skills.keys()
	ids.sort()
	var out: Array = []
	for id in ids:
		var s: Dictionary = _skills[id]
		out.append({
			"id": s["id"],
			"name": s["name"],
			"description": s["description"],
			"group": s["group"],
			"builtin": s["builtin"],
			"chars": s["chars"],
			"files": (s["files"] as Array).size(),
		})
	return out


func get_skill(id: String) -> Dictionary:
	return _skills.get(str(id).strip_edges().to_lower(), {})


func list_parts(id: String) -> Array:
	var s: Dictionary = get_skill(id)
	if s.is_empty():
		return []
	return (s["files"] as Array).duplicate()


func resolve_part(id: String, part: String) -> String:
	var s: Dictionary = get_skill(id)
	if s.is_empty():
		return ""
	var p := part.strip_edges()
	if p == "" or p.to_lower() == "skill" or p.to_lower() == "skill.md":
		return str(s["entry"])
	var files: Array = s["files"]
	var cands := [p, p + ".md", "references/" + p, "references/" + p + ".md"]
	for c in cands:
		if files.has(c):
			return c
	for c in cands:
		for f in files:
			if str(f).to_lower() == c.to_lower():
				return str(f)
	return ""


func read(id: String, part: String = "skill", offset: int = 0, limit: int = DEFAULT_LIMIT) -> Dictionary:
	var s: Dictionary = get_skill(id)
	if s.is_empty():
		return {"ok": false, "error": "未知技能：%s" % id}
	var rel := resolve_part(id, part)
	if rel == "":
		var names: Array = []
		for f in s["files"]:
			if str(f) != str(s["entry"]):
				names.append(str(f))
		return {"ok": false, "error": "技能 %s 里没有文件「%s」。可用参考文件：%s" % [id, part, "、".join(names) if not names.is_empty() else "（无）"]}
	var abs_path: String = str(s["dir"]).path_join(rel)
	var full := _read_text_file(abs_path)
	var total := full.length()
	var off := clampi(offset, 0, total)
	var lim := clampi(limit, 400, MAX_LIMIT)
	var chunk := full.substr(off, lim)
	var next_off := off + chunk.length()
	return {
		"ok": true,
		"id": s["id"],
		"name": s["name"],
		"part": rel,
		"offset": off,
		"limit": lim,
		"total": total,
		"next_offset": next_off,
		"done": next_off >= total,
		"text": chunk,
	}


func search(query: String, id: String = "", limit: int = 30) -> Dictionary:
	var q := query.strip_edges().to_lower()
	if q == "":
		return {"ok": false, "error": "query 不能为空"}
	var only := id.strip_edges().to_lower()
	var matches: Array = []
	var ids: Array = _skills.keys()
	ids.sort()
	var capped := false
	for sid in ids:
		if only != "" and str(sid) != only:
			continue
		var s: Dictionary = _skills[sid]
		for rel in s["files"]:
			var full := _read_text_file(str(s["dir"]).path_join(str(rel)))
			var lines := full.split("\n")
			for li in range(lines.size()):
				var ln: String = lines[li]
				if ln.to_lower().find(q) >= 0:
					if matches.size() >= limit:
						capped = true
						break
					matches.append({
						"id": s["id"],
						"part": str(rel),
						"line": li + 1,
						"text": _clip(ln, 220),
					})
			if capped:
				break
		if capped:
			break
	return {"ok": true, "query": query, "matches": matches, "count": matches.size(), "truncated": capped}


func catalog_text(max_desc: int = 150) -> String:
	var items: Array = list_skills()
	var groups := {}
	for it in items:
		var g := str(it["group"])
		if not groups.has(g):
			groups[g] = []
		(groups[g] as Array).append(it)
	var order := ["pixelcore", "papercraft", "atlas", "builtin", "custom"]
	var titles := {
		"pixelcore": "像素画 / 像素场景（pixelcore）",
		"papercraft": "纸艺立体书 / 纸模型（papercraft）",
		"atlas": "游戏素材生成与质检规范（atlas）",
		"builtin": "其他内置",
		"custom": "用户自定义（res://.tablet_forge/skills）",
	}
	var out: Array = []
	for g in order:
		if not groups.has(g):
			continue
		out.append("【%s】" % str(titles.get(g, g)))
		for it in groups[g]:
			out.append("- %s：%s（%d 字 / %d 文件）" % [str(it["id"]), _clip(str(it["description"]), max_desc), int(it["chars"]), int(it["files"])])
	return "\n".join(out)

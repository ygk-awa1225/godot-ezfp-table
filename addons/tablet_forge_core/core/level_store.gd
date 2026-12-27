# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 快速关卡编辑器数据（res://.tablet_forge/levels.json）。
## 网格瓦片（内置 8 种像素原型色块）+ 实体标记（出生点 / 敌人 / 金币 / 道具 / 门 / NPC / 存档点 / 触发器）。
## 快速原型关卡数据（供 AI 工具调用）；支持导出 .tscn 快速原型场景。

signal changed

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

const DEFAULT_W := 40
const DEFAULT_H := 22
const DEFAULT_TILE := 32
const MAX_W := 120
const MAX_H := 80
const MAX_LEVELS := 80

const TILES := [
	{"name": "空", "color": "#00000000"},
	{"name": "草", "color": "#2F6B4F"},
	{"name": "土", "color": "#7A5A3A"},
	{"name": "石", "color": "#6B7280"},
	{"name": "水", "color": "#2F6FA8"},
	{"name": "木", "color": "#8A6A3E"},
	{"name": "墙", "color": "#475569"},
	{"name": "路", "color": "#A08A6A"},
	{"name": "危险", "color": "#B23A48"}
]

const OBJ_KINDS := [
	{"kind": "spawn", "name": "出生点", "color": "#5EEAD4", "mark": "S"},
	{"kind": "enemy", "name": "敌人", "color": "#FF8A8A", "mark": "E"},
	{"kind": "coin", "name": "金币", "color": "#FDE68A", "mark": "C"},
	{"kind": "item", "name": "道具", "color": "#C4B5FD", "mark": "I"},
	{"kind": "door", "name": "出口/门", "color": "#7DD3FC", "mark": "D"},
	{"kind": "npc", "name": "NPC", "color": "#F6C177", "mark": "N"},
	{"kind": "checkpoint", "name": "存档点", "color": "#6EE7B7", "mark": "P"},
	{"kind": "trigger", "name": "触发器", "color": "#F0ABFC", "mark": "T"}
]

var project_root: String = ""
var path: String = ""
var levels: Array = []
var active_id: String = ""
var last_error: String = ""


func _init(p_project_root: String = "") -> void:
	project_root = Util.norm_for_compare(p_project_root) if p_project_root != "" else ""
	if project_root != "":
		path = project_root.path_join(".tablet_forge").path_join("levels.json")
	load_data()


static func tile_name(t: int) -> String:
	if t >= 0 and t < TILES.size():
		return str(TILES[t].get("name", ""))
	return "空"


static func tile_color(t: int) -> String:
	if t >= 0 and t < TILES.size():
		return str(TILES[t].get("color", "#00000000"))
	return "#00000000"


static func obj_info(kind: String) -> Dictionary:
	for k in OBJ_KINDS:
		if str(k.get("kind", "")) == kind:
			return k
	return {"kind": kind, "name": kind, "color": "#94A3B8", "mark": "?"}


func load_data() -> void:
	levels = []
	active_id = ""
	if path == "" or not FileAccess.file_exists(path):
		return
	var raw = Util.read_json(path, {})
	if typeof(raw) != TYPE_DICTIONARY:
		return
	var arr = raw.get("levels", [])
	if typeof(arr) == TYPE_ARRAY:
		for it in arr:
			if typeof(it) == TYPE_DICTIONARY and str(it.get("id", "")) != "":
				if levels.size() < MAX_LEVELS:
					levels.append(_sanitize_level(it))
	active_id = str(raw.get("active_id", ""))
	if active_id == "" or not has_level(active_id):
		active_id = str((levels[0] as Dictionary).get("id", "")) if not levels.is_empty() else ""


func save_data() -> bool:
	if path == "":
		return false
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var ok: bool = Util.write_json(path, {"version": 1, "active_id": active_id, "levels": levels.duplicate(true), "updated": Util.now_iso()})
	if ok:
		changed.emit()
	return ok


func _sanitize_level(src: Dictionary) -> Dictionary:
	var id := str(src.get("id", "")).strip_edges().to_lower()
	if id == "":
		id = "level"
	var name := str(src.get("name", id)).strip_edges()
	if name == "":
		name = id
	if name.length() > 48:
		name = name.substr(0, 48)
	var w := clampi(int(src.get("width", DEFAULT_W)), 8, MAX_W)
	var h := clampi(int(src.get("height", DEFAULT_H)), 6, MAX_H)
	var ts := clampi(int(src.get("tile_size", DEFAULT_TILE)), 8, 128)
	var tiles: Array = []
	var raw_tiles = src.get("tiles", [])
	if typeof(raw_tiles) == TYPE_ARRAY:
		for i in range(raw_tiles.size()):
			var v: int = clampi(int(raw_tiles[i]), 0, TILES.size() - 1)
			tiles.append(v)
	while tiles.size() < w * h:
		tiles.append(0)
	if tiles.size() > w * h:
		tiles.resize(w * h)
	var objs: Array = []
	var obj_seq := 1
	var raw_objs = src.get("objects", [])
	if typeof(raw_objs) == TYPE_ARRAY:
		for o in raw_objs:
			if typeof(o) != TYPE_DICTIONARY:
				continue
			var kind := str(o.get("kind", "spawn")).to_lower()
			if obj_info(kind).get("mark", "?") == "?":
				kind = "trigger"
			var ox := clampi(int(o.get("x", 0)), 0, w - 1)
			var oy := clampi(int(o.get("y", 0)), 0, h - 1)
			var oid := str(o.get("id", ""))
			if oid == "":
				oid = "o%d" % obj_seq
			obj_seq += 1
			objs.append({"id": oid, "kind": kind, "x": ox, "y": oy, "name": str(o.get("name", "")).substr(0, 40)})
			if objs.size() >= 400:
				break
	return {"id": id, "name": name, "width": w, "height": h, "tile_size": ts, "tiles": tiles, "objects": objs}


func has_level(id: String) -> bool:
	return not id.is_empty() and _index_of(id) >= 0


func _index_of(id: String) -> int:
	for i in range(levels.size()):
		if str((levels[i] as Dictionary).get("id", "")) == id:
			return i
	return -1


func list_levels() -> Array:
	var out: Array = []
	for lv in levels:
		var d: Dictionary = lv
		var tiles: Array = d.get("tiles", [])
		var filled := 0
		for t in tiles:
			if int(t) != 0:
				filled += 1
		out.append({
			"id": str(d.get("id", "")),
			"name": str(d.get("name", "")),
			"width": int(d.get("width", 0)),
			"height": int(d.get("height", 0)),
			"tile_size": int(d.get("tile_size", 32)),
			"filled": filled,
			"objects": (d.get("objects", []) as Array).size(),
			"active": str(d.get("id", "")) == active_id
		})
	return out


func summary_text() -> String:
	return "%d 个关卡" % levels.size()


func get_level(id: String = "") -> Dictionary:
	var key := id if id != "" else active_id
	var idx := _index_of(key)
	if idx < 0:
		return {}
	return (levels[idx] as Dictionary).duplicate(true)


func _unique_level_id(base: String) -> String:
	var b := ""
	for ch in base.strip_edges().to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_":
			b += ch
		elif ch == " " or ch == "-" or ch == ".":
			b += "_"
	while b.find("__") >= 0:
		b = b.replace("__", "_")
	b = b.strip_edges().lstrip("_").rstrip("_")
	if b == "":
		b = "level"
	if b.length() > 28:
		b = b.substr(0, 28)
	if not has_level(b):
		return b
	var i := 2
	while has_level("%s_%d" % [b, i]):
		i += 1
	return "%s_%d" % [b, i]


func create_level(name: String, width: int = DEFAULT_W, height: int = DEFAULT_H, tile_size: int = DEFAULT_TILE, store: bool = true) -> Dictionary:
	if levels.size() >= MAX_LEVELS:
		return {"ok": false, "error": "关卡数量已达上限 %d" % MAX_LEVELS}
	var id := _unique_level_id(name)
	var nm := name.strip_edges()
	if nm == "":
		nm = id
	var lv := _sanitize_level({"id": id, "name": nm, "width": width, "height": height, "tile_size": tile_size, "tiles": [], "objects": []})
	levels.append(lv)
	active_id = id
	if store:
		save_data()
	return {"ok": true, "id": id, "level": lv.duplicate(true)}


## 没有关卡时创建一张空白默认关卡（界面打开时使用，方便直接开画）。
func ensure_default() -> Dictionary:
	if not levels.is_empty():
		return levels[_index_of(active_id)] if _index_of(active_id) >= 0 else levels[0]
	return create_level("level1", DEFAULT_W, DEFAULT_H, DEFAULT_TILE, true)


func select_level(id: String) -> bool:
	if not has_level(id):
		return false
	active_id = id
	save_data()
	return true


func update_level_meta(id: String, patch: Dictionary) -> Dictionary:
	var idx := _index_of(id)
	if idx < 0:
		return {"ok": false, "error": "关卡不存在：" + id}
	var cur: Dictionary = levels[idx]
	if patch.has("name"):
		var nm := str(patch["name"]).strip_edges()
		if nm != "":
			cur["name"] = nm.substr(0, 48)
	if patch.has("width") or patch.has("height"):
		var nw := clampi(int(patch.get("width", cur.get("width", DEFAULT_W))), 8, MAX_W)
		var nh := clampi(int(patch.get("height", cur.get("height", DEFAULT_H))), 6, MAX_H)
		_resize_level(cur, nw, nh)
	if patch.has("tile_size"):
		cur["tile_size"] = clampi(int(patch.get("tile_size", DEFAULT_TILE)), 8, 128)
	levels[idx] = cur
	save_data()
	return {"ok": true, "level": (levels[idx] as Dictionary).duplicate(true)}


func _resize_level(lv: Dictionary, nw: int, nh: int) -> void:
	var ow := int(lv.get("width", DEFAULT_W))
	var oh := int(lv.get("height", DEFAULT_H))
	if ow == nw and oh == nh:
		return
	var old: Array = lv.get("tiles", [])
	var fresh: Array = []
	for i in range(nw * nh):
		fresh.append(0)
	for y in range(mini(oh, nh)):
		for x in range(mini(ow, nw)):
			fresh[y * nw + x] = int(old[y * ow + x])
	lv["width"] = nw
	lv["height"] = nh
	lv["tiles"] = fresh
	var kept: Array = []
	for o in lv.get("objects", []):
		var ox := int(o.get("x", 0))
		var oy := int(o.get("y", 0))
		if ox >= 0 and oy >= 0 and ox < nw and oy < nh:
			kept.append(o)
	lv["objects"] = kept


func remove_level(id: String) -> bool:
	var idx := _index_of(id)
	if idx < 0:
		return false
	levels.remove_at(idx)
	if active_id == id:
		active_id = str((levels[0] as Dictionary).get("id", "")) if not levels.is_empty() else ""
	save_data()
	return true


func _level_ref(id: String) -> Dictionary:
	var idx := _index_of(id if id != "" else active_id)
	if idx < 0:
		return {}
	return levels[idx]


func get_tile(id: String, x: int, y: int) -> int:
	var lv := _level_ref(id)
	if lv.is_empty():
		return -1
	var w := int(lv.get("width", 0))
	var h := int(lv.get("height", 0))
	if x < 0 or y < 0 or x >= w or y >= h:
		return -1
	return int((lv.get("tiles", []) as Array)[y * w + x])


func set_tile(id: String, x: int, y: int, tile: int, autosave: bool = true) -> bool:
	var lv := _level_ref(id)
	if lv.is_empty():
		last_error = "关卡不存在：" + id
		return false
	var w := int(lv.get("width", 0))
	var h := int(lv.get("height", 0))
	if x < 0 or y < 0 or x >= w or y >= h:
		return false
	var v := clampi(tile, 0, TILES.size() - 1)
	var tiles: Array = lv.get("tiles", [])
	var need: int = w * h
	# 数据文件损坏 / 手工编辑导致 tiles 变短时补齐，避免直接索引越界崩溃
	while tiles.size() < need:
		tiles.append(0)
	lv["tiles"] = tiles
	tiles[y * w + x] = v
	if autosave:
		save_data()
	return true


func paint_rect(id: String, x: int, y: int, w: int, h: int, tile: int, autosave: bool = true) -> int:
	var lv := _level_ref(id)
	if lv.is_empty():
		last_error = "关卡不存在：" + id
		return 0
	var lw := int(lv.get("width", 0))
	var lh := int(lv.get("height", 0))
	var v := clampi(tile, 0, TILES.size() - 1)
	var changed_n := 0
	for yy in range(maxi(0, y), mini(lh, y + h)):
		for xx in range(maxi(0, x), mini(lw, x + w)):
			var tiles: Array = lv.get("tiles", [])
			if int(tiles[yy * lw + xx]) != v:
				tiles[yy * lw + xx] = v
				changed_n += 1
	if autosave:
		save_data()
	return changed_n


func clear_level(id: String, autosave: bool = true) -> bool:
	var lv := _level_ref(id)
	if lv.is_empty():
		return false
	var n := int(lv.get("width", 0)) * int(lv.get("height", 0))
	var fresh: Array = []
	for i in range(n):
		fresh.append(0)
	lv["tiles"] = fresh
	lv["objects"] = []
	if autosave:
		save_data()
	return true


func place_object(id: String, kind: String, x: int, y: int, name: String = "", autosave: bool = true) -> Dictionary:
	var lv := _level_ref(id)
	if lv.is_empty():
		return {"ok": false, "error": "关卡不存在：" + id}
	if obj_info(kind).get("mark", "?") == "?":
		return {"ok": false, "error": "不支持的实体类型：" + kind}
	var lw := int(lv.get("width", 0))
	var lh := int(lv.get("height", 0))
	if x < 0 or y < 0 or x >= lw or y >= lh:
		return {"ok": false, "error": "坐标超出关卡范围"}
	var objs: Array = lv.get("objects", [])
	# 同一格只保留一个实体：先移除同格旧实体
	var kept: Array = []
	for o in objs:
		if int(o.get("x", -1)) != x or int(o.get("y", -1)) != y:
			kept.append(o)
	var seq := kept.size() + 1
	var oid := "o%d" % seq
	var used := {}
	for o in kept:
		used[str(o.get("id", ""))] = true
	while used.has(oid):
		seq += 1
		oid = "o%d" % seq
	var ob := {"id": oid, "kind": kind, "x": x, "y": y, "name": name.strip_edges().substr(0, 40)}
	kept.append(ob)
	lv["objects"] = kept
	if autosave:
		save_data()
	return {"ok": true, "object": ob.duplicate(true)}


func remove_object_at(id: String, x: int, y: int, autosave: bool = true) -> bool:
	var lv := _level_ref(id)
	if lv.is_empty():
		return false
	var objs: Array = lv.get("objects", [])
	var kept: Array = []
	var removed := false
	for o in objs:
		if int(o.get("x", -1)) == x and int(o.get("y", -1)) == y:
			removed = true
		else:
			kept.append(o)
	if removed:
		lv["objects"] = kept
		if autosave:
			save_data()
	return removed


func remove_object_by_id(id: String, obj_id: String, autosave: bool = true) -> bool:
	var lv := _level_ref(id)
	if lv.is_empty():
		return false
	var kept: Array = []
	var removed := false
	for o in lv.get("objects", []):
		if str(o.get("id", "")) == obj_id:
			removed = true
		else:
			kept.append(o)
	if removed:
		lv["objects"] = kept
		if autosave:
			save_data()
	return removed


# ---------------------------------------------------------------------------
# 导出场景 / JSON
# ---------------------------------------------------------------------------

func export_scene(id: String, res_path: String) -> Dictionary:
	var lv := get_level(id)
	if lv.is_empty():
		return {"ok": false, "error": "关卡不存在：" + id}
	var target := res_path.strip_edges()
	if target == "":
		target = "res://levels/%s.tscn" % str(lv.get("id", "level"))
	if not target.begins_with("res://"):
		return {"ok": false, "error": "只能导出到项目内（res:// 开头）的路径"}
	if not target.ends_with(".tscn"):
		return {"ok": false, "error": "导出路径必须以 .tscn 结尾"}
	if target.begins_with("res://.tablet_forge") or target.begins_with("res://addons/tablet_forge"):
		return {"ok": false, "error": "不能导出到受保护目录"}
	var loop = Engine.get_main_loop()
	if not (loop is SceneTree) or (loop as SceneTree).root == null:
		return {"ok": false, "error": "当前没有可用的场景树"}
	var root := Node2D.new()
	root.name = _safe_name(str(lv.get("name", lv.get("id", "Level"))), "Level")
	(loop as SceneTree).root.add_child(root)
	var ts := int(lv.get("tile_size", DEFAULT_TILE))
	var w := int(lv.get("width", 0))
	var h := int(lv.get("height", 0))
	var tiles: Array = lv.get("tiles", [])
	var collision_root := StaticBody2D.new()
	collision_root.name = "TileCollision"
	root.add_child(collision_root)
	collision_root.owner = root
	# 按行做同色合并，减少节点数
	var tile_nodes := 0
	for y in range(h):
		var x := 0
		while x < w:
			var t := int(tiles[y * w + x])
			if t == 0:
				x += 1
				continue
			var run := 1
			while x + run < w and int(tiles[y * w + (x + run)]) == t:
				run += 1
			var poly := Polygon2D.new()
			poly.name = "T_%d_%d_%d" % [t, x, y]
			poly.polygon = PackedVector2Array([Vector2(0, 0), Vector2(ts * run, 0), Vector2(ts * run, ts), Vector2(0, ts)])
			poly.color = Color.from_string(tile_color(t), Color("#64748B"))
			poly.position = Vector2(x * ts, y * ts)
			root.add_child(poly)
			poly.owner = root
			var cp := CollisionPolygon2D.new()
			cp.name = "C_" + poly.name
			cp.polygon = poly.polygon
			cp.position = poly.position
			collision_root.add_child(cp)
			cp.owner = root
			tile_nodes += 1
			x += run
	var obj_nodes := 0
	for o in lv.get("objects", []):
		var kind := str(o.get("kind", "trigger"))
		var info := obj_info(kind)
		var mk := Marker2D.new()
		mk.name = _safe_name("%s_%d_%d" % [kind, int(o.get("x", 0)), int(o.get("y", 0))], "Obj")
		mk.position = Vector2((float(int(o.get("x", 0))) + 0.5) * ts, (float(int(o.get("y", 0))) + 0.5) * ts)
		mk.set_meta("kind", kind)
		if str(o.get("name", "")) != "":
			mk.set_meta("obj_name", str(o.get("name", "")))
		root.add_child(mk)
		mk.owner = root
		var dot := Polygon2D.new()
		dot.name = "Dot"
		var r := maxf(4.0, ts * 0.28)
		dot.polygon = PackedVector2Array([Vector2(0, -r), Vector2(r, 0), Vector2(0, r), Vector2(-r, 0)])
		dot.color = Color.from_string(str(info.get("color", "#94A3B8")), Color("#94A3B8"))
		mk.add_child(dot)
		dot.owner = root
		obj_nodes += 1
	var cam := Camera2D.new()
	cam.name = "LevelCamera"
	cam.position = Vector2(float(w) * float(ts) * 0.5, float(h) * float(ts) * 0.5)
	root.add_child(cam)
	cam.owner = root
	var packed := PackedScene.new()
	var perr := packed.pack(root)
	if root.get_parent() != null:
		root.get_parent().remove_child(root)
	root.free()
	if perr != OK:
		return {"ok": false, "error": "打包场景失败（错误码 %d）" % perr}
	var abs_path: String = ProjectSettings.globalize_path(target)
	var dir := abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var err := ResourceSaver.save(packed, target)
	if err != OK:
		return {"ok": false, "error": "保存 .tscn 失败（错误码 %d）" % err}
	return {"ok": true, "path": target, "tile_nodes": tile_nodes, "object_nodes": obj_nodes, "size": [w, h], "tile_size": ts}


func export_json(id: String, res_path: String) -> Dictionary:
	var lv := get_level(id)
	if lv.is_empty():
		return {"ok": false, "error": "关卡不存在：" + id}
	var target := res_path.strip_edges()
	if target == "":
		target = "res://levels/%s.json" % str(lv.get("id", "level"))
	if not target.begins_with("res://") or not target.ends_with(".json"):
		return {"ok": false, "error": "JSON 只能导出到项目内 res:// 且以 .json 结尾"}
	if target.begins_with("res://.tablet_forge") or target.begins_with("res://addons/tablet_forge"):
		return {"ok": false, "error": "不能导出到受保护目录"}
	var abs_path: String = ProjectSettings.globalize_path(target)
	if not Util.write_json(abs_path, lv):
		return {"ok": false, "error": "写入 JSON 失败：" + target}
	return {"ok": true, "path": target}


func _safe_name(raw: String, fallback: String) -> String:
	var out := ""
	for ch in raw.strip_edges():
		var code := ch.unicode_at(0)
		var ok_char: bool = (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or ch == "_" or code >= 128
		out += ch if ok_char else "_"
	if out.strip_edges() == "":
		out = fallback
	if out.length() > 40:
		out = out.substr(0, 40)
	return out

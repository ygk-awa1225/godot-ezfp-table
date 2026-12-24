# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 3D 白盒设计数据（res://.tablet_forge/blockout3d.json）。
## 用最少的方块 / 球体 / 圆柱 / 胶囊 / 平面 / 棱柱搭出 3D 关卡或场景布局，
## 顶栏「3D」编辑器使用；可一键导出为 .tscn 继续在 Godot 里细化。

signal changed

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

const KINDS := {
	"box": "方块",
	"sphere": "球体",
	"cylinder": "圆柱",
	"capsule": "胶囊",
	"plane": "平面",
	"prism": "棱柱"
}
const MAX_OBJECTS := 160
const DEFAULT_COLOR := "#7DD3FC"
const DEFAULT_CAMERA := {"yaw": 42.0, "pitch": -26.0, "distance": 16.0, "target": [0.0, 1.0, 0.0]}

var path: String = ""
var objects: Array = []
var camera: Dictionary = DEFAULT_CAMERA.duplicate(true)
var last_error: String = ""
var _seq: int = 1


func _init(project_root: String = "") -> void:
	if project_root != "":
		path = project_root.path_join(".tablet_forge").path_join("blockout3d.json")
	load_data()


func data_path() -> String:
	return path


func load_data() -> void:
	objects = []
	camera = DEFAULT_CAMERA.duplicate(true)
	last_error = ""
	if path == "" or not FileAccess.file_exists(path):
		return
	var raw = Util.read_json(path, {})
	if typeof(raw) != TYPE_DICTIONARY:
		return
	var arr = raw.get("objects", [])
	if typeof(arr) == TYPE_ARRAY:
		for item in arr:
			if objects.size() >= MAX_OBJECTS:
				break
			if typeof(item) == TYPE_DICTIONARY:
				objects.append(_sanitize(item))
	var cam = raw.get("camera", {})
	if typeof(cam) == TYPE_DICTIONARY:
		camera = _sanitize_camera(cam)
	_reindex()


func save_data() -> bool:
	if path == "":
		last_error = "未设置白盒数据路径"
		return false
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var ok: bool = Util.write_json(path, {"version": 1, "camera": camera.duplicate(true), "objects": objects.duplicate(true), "updated": Util.now_iso()})
	if not ok:
		last_error = "写入 .tablet_forge/blockout3d.json 失败"
	changed.emit()
	return ok


func summary_text() -> String:
	return "%d 个白盒对象 · %s" % [objects.size(), Util.format_bytes(FileAccess.get_file_as_bytes(path).size() if FileAccess.file_exists(path) else 0)]


func list_objects() -> Array:
	return objects.duplicate(true)


func get_object(id: String) -> Dictionary:
	for o in objects:
		if str(o.get("id", "")) == id:
			return (o as Dictionary).duplicate(true)
	return {}


func add_object(spec: Dictionary) -> Dictionary:
	if objects.size() >= MAX_OBJECTS:
		return {"ok": false, "error": "白盒对象已达上限 %d 个" % MAX_OBJECTS}
	var item := _sanitize(spec)
	var existing_ids := {}
	for o in objects:
		existing_ids[str(o.get("id", ""))] = true
	if str(item.get("id", "")) == "" or existing_ids.has(str(item.get("id", ""))):
		item["id"] = _new_id()
	objects.append(item)
	save_data()
	return {"ok": true, "id": str(item["id"]), "object": item.duplicate(true)}


func update_object(id: String, patch: Dictionary) -> Dictionary:
	for i in range(objects.size()):
		var cur: Dictionary = objects[i]
		if str(cur.get("id", "")) != id:
			continue
		var merged: Dictionary = cur.duplicate(true)
		for k in patch.keys():
			if k == "id":
				continue
			merged[str(k)] = patch[k]
		merged["id"] = id
		objects[i] = _sanitize(merged)
		save_data()
		return {"ok": true, "object": (objects[i] as Dictionary).duplicate(true)}
	return {"ok": false, "error": "找不到白盒对象：" + id}


func remove_object(id: String) -> bool:
	for i in range(objects.size()):
		if str((objects[i] as Dictionary).get("id", "")) == id:
			objects.remove_at(i)
			save_data()
			return true
	return false


func clear_objects() -> int:
	var n: int = objects.size()
	objects.clear()
	save_data()
	return n


func set_camera(d: Dictionary) -> void:
	camera = _sanitize_camera(d)
	save_data()


## 让「场景描述」读起来简洁：给界面复用的一句话概览。
func describe() -> String:
	if objects.is_empty():
		return "（白盒为空）"
	var lines: Array = []
	for o in objects:
		lines.append("#%s %s [%s] pos=%s rot=%s size=%s color=%s" % [str(o.get("id", "")), str(o.get("name", "")), str(o.get("kind", "box")), _vec_text(o.get("pos", [])), _vec_text(o.get("rot", [])), _vec_text(o.get("size", [])), str(o.get("color", DEFAULT_COLOR))])
	return "\n".join(lines)


func _vec_text(v) -> String:
	if typeof(v) != TYPE_ARRAY or v.size() < 3:
		return "(0,0,0)"
	return "(%s,%s,%s)" % [_num(v[0]), _num(v[1]), _num(v[2])]


func _num(v) -> String:
	var f := float(v)
	if absf(f - round(f)) < 0.001:
		return str(int(round(f)))
	return "%.2f" % f


func _reindex() -> void:
	_seq = 1
	for o in objects:
		var m := RegEx.new()
		m.compile("^o(\\d+)$")
		var mm := m.search(str(o.get("id", "")))
		if mm != null:
			_seq = maxi(_seq, int(mm.get_string(1)) + 1)


func _new_id() -> String:
	var id := "o%d" % _seq
	_seq += 1
	return id


func _sanitize(spec: Dictionary) -> Dictionary:
	var kind := str(spec.get("kind", "box")).to_lower()
	if not KINDS.has(kind):
		kind = "box"
	var default_size := [1.0, 1.0, 1.0]
	if kind == "plane":
		default_size = [4.0, 1.0, 4.0]
	var size: Array = _sanitize_vec(spec.get("size", null), default_size, 0.05, 200.0)
	if kind == "plane":
		size[1] = 1.0
	var color := _sanitize_color(str(spec.get("color", DEFAULT_COLOR)))
	var name := str(spec.get("name", "")).strip_edges()
	if name == "":
		name = "%s %d" % [str(KINDS.get(kind, "对象")), objects.size() + 1]
	if name.length() > 48:
		name = name.substr(0, 48)
	return {
		"id": str(spec.get("id", "")),
		"name": name,
		"kind": kind,
		"pos": _sanitize_vec(spec.get("pos", null), [0.0, 0.0, 0.0], -500.0, 500.0),
		"rot": _sanitize_vec(spec.get("rot", null), [0.0, 0.0, 0.0], -720.0, 720.0),
		"size": size,
		"color": color,
		"visible": bool(spec.get("visible", true))
	}


func _sanitize_vec(v, fallback: Array, lo: float, hi: float) -> Array:
	var out: Array = fallback.duplicate()
	if typeof(v) == TYPE_ARRAY and v.size() >= 3:
		for i in range(3):
			var n = v[i]
			if typeof(n) == TYPE_INT or typeof(n) == TYPE_FLOAT:
				out[i] = clampf(float(n), lo, hi)
	# 允许 [x,y,z] 或 {"x":..,"y":..,"z":..}
	elif typeof(v) == TYPE_DICTIONARY:
		for i in range(3):
			var key: String = ["x", "y", "z"][i]
			if v.has(key) and (typeof(v[key]) == TYPE_INT or typeof(v[key]) == TYPE_FLOAT):
				out[i] = clampf(float(v[key]), lo, hi)
	return out


func _sanitize_color(hex: String) -> String:
	var s := hex.strip_edges()
	if s == "":
		return DEFAULT_COLOR
	if not s.begins_with("#"):
		s = "#" + s
	if s.length() != 7:
		return DEFAULT_COLOR
	for ch in s.substr(1):
		if not ((ch >= "0" and ch <= "9") or (ch >= "a" and ch <= "f") or (ch >= "A" and ch <= "F")):
			return DEFAULT_COLOR
	return s.to_upper()


func _sanitize_camera(d: Dictionary) -> Dictionary:
	var out: Dictionary = DEFAULT_CAMERA.duplicate(true)
	out["yaw"] = fposmod(float(d.get("yaw", out["yaw"])), 360.0)
	out["pitch"] = clampf(float(d.get("pitch", out["pitch"])), -85.0, 5.0)
	out["distance"] = clampf(float(d.get("distance", out["distance"])), 2.0, 120.0)
	out["target"] = _sanitize_vec(d.get("target", null), out["target"], -200.0, 200.0)
	return out


# ---------------------------------------------------------------------------
# 导出为 Godot 场景（.tscn）
# ---------------------------------------------------------------------------

func export_scene(res_path: String) -> Dictionary:
	var target := res_path.strip_edges()
	if target == "":
		target = "res://scenes/blockout.tscn"
	if not target.begins_with("res://"):
		return {"ok": false, "error": "只能导出到项目内（res:// 开头）的 .tscn 路径"}
	if not target.ends_with(".tscn"):
		return {"ok": false, "error": "导出路径必须以 .tscn 结尾"}
	if target.begins_with("res://.tablet_forge") or target.begins_with("res://addons/tablet_forge"):
		return {"ok": false, "error": "不能导出到受保护目录"}
	if objects.is_empty():
		return {"ok": false, "error": "白盒是空的：先添加至少一个对象再导出"}
	var root := Node3D.new()
	root.name = _safe_node_name(str(ProjectSettings.get_setting("application/config/name", "Blockout3D")), "Blockout3D")
	# set_owner 要求节点与 owner 在场景树里；临时把根挂到主循环的 root 下，打包后立刻移除。
	var loop = Engine.get_main_loop()
	var host_ok := false
	if loop is SceneTree and (loop as SceneTree).root != null:
		(loop as SceneTree).root.add_child(root)
		host_ok = true
	if not host_ok:
		root.free()
		return {"ok": false, "error": "无法创建场景：当前没有可用的场景树"}
	var used := {}
	var exported_nodes := 0
	for o in objects:
		if not bool(o.get("visible", true)):
			continue
		var body := StaticBody3D.new()
		exported_nodes += 1
		body.name = _unique_name(_safe_node_name(str(o.get("name", "Obj")), "Obj"), used)
		var mi := MeshInstance3D.new()
		mi.name = "Mesh"
		var mesh := _make_mesh(str(o.get("kind", "box")))
		mi.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color.from_string(str(o.get("color", DEFAULT_COLOR)), Color(DEFAULT_COLOR))
		mat.roughness = 0.85
		mat.metallic = 0.0
		mi.material_override = mat
		var pos_arr: Array = o.get("pos", [0, 0, 0])
		var rot_arr: Array = o.get("rot", [0, 0, 0])
		var size_arr: Array = o.get("size", [1, 1, 1])
		body.position = Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2]))
		body.rotation_degrees = Vector3(float(rot_arr[0]), float(rot_arr[1]), float(rot_arr[2]))
		body.scale = Vector3(float(size_arr[0]), float(size_arr[1]), float(size_arr[2]))
		root.add_child(body)
		body.owner = root
		body.add_child(mi)
		mi.owner = root
		var cs := CollisionShape3D.new()
		cs.name = "Collision"
		var shape: Shape3D = mesh.create_convex_shape() if mesh != null and mesh.has_method("create_convex_shape") else null
		if shape == null:
			var bs := BoxShape3D.new()
			bs.size = Vector3(1.0, 0.1 if str(o.get("kind", "")) == "plane" else 1.0, 1.0)
			shape = bs
		cs.shape = shape
		body.add_child(cs)
		cs.owner = root
	var cam := Camera3D.new()
	cam.name = "BlockoutCamera"
	root.add_child(cam)
	cam.owner = root
	cam.look_at_from_position(Vector3(12, 10, 14), Vector3.ZERO, Vector3.UP)
	var light := DirectionalLight3D.new()
	light.name = "Sun"
	light.rotation_degrees = Vector3(-45, -35, 0)
	root.add_child(light)
	light.owner = root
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
	return {"ok": true, "path": target, "nodes": exported_nodes, "count": objects.size()}


func _make_mesh(kind: String) -> Mesh:
	match kind:
		"sphere":
			var sm := SphereMesh.new()
			sm.radius = 0.5
			sm.height = 1.0
			sm.radial_segments = 24
			sm.rings = 12
			return sm
		"cylinder":
			var cm := CylinderMesh.new()
			cm.top_radius = 0.5
			cm.bottom_radius = 0.5
			cm.height = 1.0
			cm.radial_segments = 20
			return cm
		"capsule":
			var cap := CapsuleMesh.new()
			cap.radius = 0.5
			cap.height = 1.0
			cap.radial_segments = 16
			cap.rings = 8
			return cap
		"plane":
			var pm := PlaneMesh.new()
			pm.size = Vector2(1.0, 1.0)
			return pm
		"prism":
			var pr := PrismMesh.new()
			pr.size = Vector3(1.0, 1.0, 1.0)
			return pr
		_:
			var bm := BoxMesh.new()
			bm.size = Vector3(1.0, 1.0, 1.0)
			return bm


func _safe_node_name(raw: String, fallback: String) -> String:
	var out := ""
	for ch in raw.strip_edges():
		var code := ch.unicode_at(0)
		var ok_char: bool = (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or ch == "_" or code >= 128
		out += ch if ok_char else "_"
	out = out.strip_edges()
	if out == "":
		out = fallback
	if out.length() > 40:
		out = out.substr(0, 40)
	return out


func _unique_name(base: String, used: Dictionary) -> String:
	var n := base
	var i := 2
	while used.has(n):
		n = "%s_%d" % [base, i]
		i += 1
	used[n] = true
	return n

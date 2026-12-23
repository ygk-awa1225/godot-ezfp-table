# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 像素场景渲染器（pixelcore 风格）：用声明式场景描述「层 → 表面（形状/形态/材质/图案）」
## 与「主光/填充光/点光源/雾/泛光」，由本机 CPU 逐像素算光并吸附到选定色板，
## 支持循环帧动画与无头自检（曝光/对比/色板/丰富度/运动）。数据在 res://.tablet_forge/pixel_scene.json。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

signal changed

const DEFAULT_SIZE := Vector2i(320, 180)
const MIN_W := 64
const MAX_W := 640
const MIN_H := 48
const MAX_H := 360
const MAX_LAYERS := 12
const MAX_SURFACES := 96
const MAX_LIGHTS := 24
const MAX_FRAMES := 24
const MAX_PALETTE := 32
const DATA_NAME := "pixel_scene.json"

const DEFAULT_PALETTE := ["#1a1c2c", "#5d275d", "#b13e53", "#ef7d57", "#ffcd75", "#a7f070", "#38b764", "#257179", "#29366f", "#3b5dc9", "#41a6f6", "#73eff7", "#f4f4f4", "#94b0c2", "#566c86", "#333c57"]
const PALETTE_PRESETS := [
	["Sweetie 16（默认）", DEFAULT_PALETTE],
	["PICO-8", ["#000000", "#1d2b53", "#7e2553", "#008751", "#ab5236", "#5f574f", "#c2c3c7", "#fff1e8", "#ff004d", "#ffa300", "#ffec27", "#00e436", "#29adff", "#83769c", "#ff77a8", "#ffccaa"]],
	["Game Boy 4 色", ["#0f380f", "#306230", "#8bac0f", "#9bbc0f"]],
	["Endesga 32 精简", ["#be4a2f", "#d77643", "#ead4aa", "#e4a672", "#b86f50", "#733e39", "#3e2731", "#a22633", "#e43b44", "#f77622", "#feae34", "#fee761", "#63c74d", "#3e8948", "#265c42", "#193c3e", "#124e89", "#0099db", "#2ce8f5", "#ffffff", "#c0cbdc", "#8b9bb4", "#5a6988", "#3a4466", "#262b44", "#181425", "#ff0044", "#68386c", "#b55088", "#f6757a", "#e8b796", "#c28569"]]
]

const MATERIALS := {
	"solid": {"receive": 0.85, "gloss": 0.15, "emissive": 0.0, "light_through": 0.0, "pattern": "none"},
	"matte": {"receive": 1.0, "gloss": 0.0, "emissive": 0.0, "light_through": 0.0, "pattern": "none"},
	"wood": {"receive": 0.9, "gloss": 0.05, "emissive": 0.0, "light_through": 0.0, "pattern": "planks", "pattern_scale": 5, "pattern_strength": 0.2},
	"foliage": {"receive": 0.95, "gloss": 0.05, "emissive": 0.0, "light_through": 0.22, "pattern": "noise", "pattern_scale": 4, "pattern_strength": 0.18},
	"metal": {"receive": 0.8, "gloss": 0.85, "emissive": 0.0, "light_through": 0.0, "pattern": "none"},
	"glass": {"receive": 0.6, "gloss": 0.9, "emissive": 0.0, "light_through": 0.6, "pattern": "none"},
	"water": {"receive": 0.8, "gloss": 0.75, "emissive": 0.0, "light_through": 0.16, "pattern": "stripes", "pattern_scale": 5, "pattern_strength": 0.14},
	"lamp": {"receive": 0.3, "gloss": 0.0, "emissive": 0.95, "light_through": 0.0, "pattern": "none"},
	"unlit": {"receive": 0.0, "gloss": 0.0, "emissive": 1.0, "light_through": 0.0, "pattern": "none"}
}

const SHAPES := ["rect", "ellipse", "polygon"]
const FORMS := ["flat", "round", "bevel"]
const PATTERNS := ["none", "bricks", "stripes", "planks", "checker", "noise"]
const BAYER := [-0.5, 0.5, -0.17, 0.83, 0.25, -0.25, 0.58, -0.08, -0.38, 0.63, -0.04, 0.96, 0.38, -0.38, 0.71, 0.04]
const MAX_IMAGE_PIXELS := 640 * 360

var project_root: String = ""
var path: String = ""
var scene: Dictionary = {}
var last_error: String = ""
var _lut_key: String = ""
var _lut: PackedByteArray = PackedByteArray()
var _lut_colors: PackedColorArray = PackedColorArray()


class Canvas:
	var w: int = 0
	var h: int = 0
	var sid: PackedInt32Array
	var nx: PackedFloat32Array
	var ny: PackedFloat32Array
	var albedo: PackedColorArray

	func _init(p_w: int, p_h: int) -> void:
		w = p_w
		h = p_h
		var n: int = p_w * p_h
		sid.resize(n)
		sid.fill(-1)
		nx.resize(n)
		nx.fill(0.0)
		ny.resize(n)
		ny.fill(0.0)
		albedo.resize(n)
		albedo.fill(Color(0, 0, 0, 1))


func _init(p_project_root: String = "") -> void:
	project_root = Util.norm_for_compare(p_project_root) if p_project_root != "" else ""
	if project_root != "":
		path = project_root.path_join(".tablet_forge").path_join(DATA_NAME)
	load_data()


# ===========================================================================
# 数据读写与场景规范
# ===========================================================================

func load_data() -> void:
	if path == "" or not FileAccess.file_exists(path):
		return
	var raw = Util.read_json(path, {})
	if typeof(raw) != TYPE_DICTIONARY:
		return
	var sc = (raw as Dictionary).get("scene", raw)
	if typeof(sc) == TYPE_DICTIONARY and not (sc as Dictionary).is_empty():
		scene = _sanitize_scene(sc)


func save_data() -> bool:
	if path == "":
		return false
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var ok: bool = Util.write_json(path, {"version": 1, "scene": scene.duplicate(true), "updated": Util.now_iso()})
	if ok:
		changed.emit()
	return ok


func ensure_default(save: bool = true) -> Dictionary:
	if scene.is_empty():
		scene = _sanitize_scene(_demo_scene())
		if save:
			save_data()
	return scene.duplicate(true)


func get_scene() -> Dictionary:
	ensure_default(false)
	return scene.duplicate(true)


func set_scene_data(src: Dictionary) -> Dictionary:
	last_error = ""
	if typeof(src) != TYPE_DICTIONARY or src.is_empty():
		return {"ok": false, "error": "场景数据不能为空"}
	scene = _sanitize_scene(src)
	if not save_data():
		return {"ok": false, "error": "保存像素场景失败"}
	return {"ok": true, "scene": scene.duplicate(true)}


## 顶层局部合并：name / size / seed / palette / environment（嵌套 key/fill/haze 合并）/ loop / layers / lights
func patch_scene(patch: Dictionary) -> Dictionary:
	var merged := get_scene()
	for k in patch.keys():
		var key := str(k)
		if key == "environment":
			merged["environment"] = _merge_env(merged.get("environment", {}), patch.get("environment", {}))
		elif key in ["name", "size", "seed", "palette", "loop", "layers", "lights"]:
			merged[key] = patch[k]
	merged["palette"] = merged.get("palette", DEFAULT_PALETTE)
	return set_scene_data(merged)


func set_environment(patch: Dictionary) -> Dictionary:
	var merged := get_scene()
	merged["environment"] = _merge_env(merged.get("environment", {}), patch)
	return set_scene_data(merged)


func _merge_env(cur: Dictionary, patch: Dictionary) -> Dictionary:
	var out: Dictionary = (cur as Dictionary).duplicate(true)
	for k in patch.keys():
		var key := str(k)
		if key in ["key", "fill", "haze"] and typeof(patch[k]) == TYPE_DICTIONARY:
			var sub: Dictionary = (out.get(key, {}) as Dictionary).duplicate(true)
			for sk in (patch[k] as Dictionary).keys():
				sub[str(sk)] = patch[k][sk]
			out[key] = sub
		else:
			out[key] = patch[k]
	return out


func set_loop(patch: Dictionary) -> Dictionary:
	var merged := get_scene()
	var lp: Dictionary = (merged.get("loop", {}) as Dictionary).duplicate(true)
	for k in patch.keys():
		if str(k) in ["frames", "fps"]:
			lp[str(k)] = patch[k]
	merged["loop"] = lp
	return set_scene_data(merged)


func set_size(w: int, h: int) -> Dictionary:
	var merged := get_scene()
	merged["size"] = [clampi(w, MIN_W, MAX_W), clampi(h, MIN_H, MAX_H)]
	return set_scene_data(merged)


func set_palette(colors: Array) -> Dictionary:
	var merged := get_scene()
	merged["palette"] = colors
	return set_scene_data(merged)


func add_layer(name: String = "新图层", depth: float = 0.7) -> Dictionary:
	var merged := get_scene()
	var layers: Array = merged.get("layers", [])
	if layers.size() >= MAX_LAYERS:
		return {"ok": false, "error": "图层数量已达上限 %d" % MAX_LAYERS}
	layers.append({"name": name, "depth": depth, "surfaces": []})
	merged["layers"] = layers
	var res := set_scene_data(merged)
	if bool(res.get("ok", false)):
		res["layer"] = layers.size() - 1
	return res


func remove_layer(layer_index: int) -> Dictionary:
	var merged := get_scene()
	var layers: Array = merged.get("layers", [])
	if layer_index < 0 or layer_index >= layers.size():
		return {"ok": false, "error": "图层索引不存在：%d" % layer_index}
	layers.remove_at(layer_index)
	merged["layers"] = layers
	return set_scene_data(merged)


func add_surface(layer_index: int, spec: Dictionary) -> Dictionary:
	var merged := get_scene()
	var layers: Array = merged.get("layers", [])
	if layer_index < 0 or layer_index >= layers.size():
		return {"ok": false, "error": "图层索引不存在：%d" % layer_index}
	var layer: Dictionary = layers[layer_index]
	var surfs: Array = layer.get("surfaces", [])
	if _count_surfaces(layers) >= MAX_SURFACES:
		return {"ok": false, "error": "表面数量已达上限 %d" % MAX_SURFACES}
	surfs.append(spec)
	layer["surfaces"] = surfs
	layers[layer_index] = layer
	merged["layers"] = layers
	var res := set_scene_data(merged)
	if bool(res.get("ok", false)):
		res["surface"] = surfs.size() - 1
	return res


func update_surface(layer_index: int, surf_index: int, patch: Dictionary) -> Dictionary:
	var merged := get_scene()
	var layers: Array = merged.get("layers", [])
	if layer_index < 0 or layer_index >= layers.size():
		return {"ok": false, "error": "图层索引不存在：%d" % layer_index}
	var layer: Dictionary = layers[layer_index]
	var surfs: Array = layer.get("surfaces", [])
	if surf_index < 0 or surf_index >= surfs.size():
		return {"ok": false, "error": "表面索引不存在：%d" % surf_index}
	var cur: Dictionary = (surfs[surf_index] as Dictionary).duplicate(true)
	for k in patch.keys():
		cur[str(k)] = patch[k]
	surfs[surf_index] = cur
	layer["surfaces"] = surfs
	layers[layer_index] = layer
	merged["layers"] = layers
	var res := set_scene_data(merged)
	if bool(res.get("ok", false)):
		res["surface"] = surf_index
	return res


func remove_surface(layer_index: int, surf_index: int) -> Dictionary:
	var merged := get_scene()
	var layers: Array = merged.get("layers", [])
	if layer_index < 0 or layer_index >= layers.size():
		return {"ok": false, "error": "图层索引不存在：%d" % layer_index}
	var layer: Dictionary = layers[layer_index]
	var surfs: Array = layer.get("surfaces", [])
	if surf_index < 0 or surf_index >= surfs.size():
		return {"ok": false, "error": "表面索引不存在：%d" % surf_index}
	surfs.remove_at(surf_index)
	layer["surfaces"] = surfs
	layers[layer_index] = layer
	merged["layers"] = layers
	return set_scene_data(merged)


func reset_demo() -> Dictionary:
	scene = _sanitize_scene(_demo_scene())
	if not save_data():
		return {"ok": false, "error": "保存示例场景失败"}
	return {"ok": true, "scene": scene.duplicate(true)}


func _count_surfaces(layers: Array) -> int:
	var n := 0
	for l in layers:
		if typeof(l) == TYPE_DICTIONARY:
			n += ((l as Dictionary).get("surfaces", []) as Array).size()
	return n


static func _sanitize_hex(raw, fallback: String = "#b13e53") -> String:
	var s: String = str(raw).strip_edges()
	if not s.begins_with("#"):
		s = "#" + s
	s = s.to_lower()
	if s.length() == 4:
		s = "#" + s[1] + s[1] + s[2] + s[2] + s[3] + s[3]
	if s.length() != 7:
		return fallback
	if not s.substr(1).is_valid_hex_number():
		return fallback
	return s


static func _vec2(raw, fallback: Vector2) -> Vector2:
	if typeof(raw) == TYPE_VECTOR2 or typeof(raw) == TYPE_VECTOR2I:
		return Vector2(raw)
	if typeof(raw) == TYPE_ARRAY and (raw as Array).size() >= 2:
		return Vector2(float(raw[0]), float(raw[1]))
	if typeof(raw) == TYPE_DICTIONARY:
		return Vector2(float((raw as Dictionary).get("x", fallback.x)), float((raw as Dictionary).get("y", fallback.y)))
	return fallback


static func _num(raw, fallback: float) -> float:
	if typeof(raw) == TYPE_INT or typeof(raw) == TYPE_FLOAT:
		return float(raw)
	if typeof(raw) == TYPE_STRING and str(raw).is_valid_float():
		return float(raw)
	return fallback


func _sanitize_env(src) -> Dictionary:
	var d: Dictionary = src if typeof(src) == TYPE_DICTIONARY else {}
	var key_d: Dictionary = d.get("key", {}) if typeof(d.get("key", {})) == TYPE_DICTIONARY else {}
	var fill_d: Dictionary = d.get("fill", {}) if typeof(d.get("fill", {})) == TYPE_DICTIONARY else {}
	var haze_d: Dictionary = d.get("haze", {}) if typeof(d.get("haze", {})) == TYPE_DICTIONARY else {}
	return {
		"sky_top": _sanitize_hex(d.get("sky_top", "#29366f"), "#29366f"),
		"sky_bottom": _sanitize_hex(d.get("sky_bottom", "#ef7d57"), "#ef7d57"),
		"ambient": _sanitize_hex(d.get("ambient", "#5d275d"), "#5d275d"),
		"ambient_strength": clampf(_num(d.get("ambient_strength", 0.35), 0.35), 0.0, 1.5),
		"key": {
			"azimuth": clampf(_num(key_d.get("azimuth", 135.0), 135.0), 0.0, 360.0),
			"elevation": clampf(_num(key_d.get("elevation", 28.0), 28.0), 5.0, 85.0),
			"color": _sanitize_hex(key_d.get("color", "#ffcd75"), "#ffcd75"),
			"intensity": clampf(_num(key_d.get("intensity", 0.9), 0.9), 0.0, 3.0)
		},
		"fill": {
			"color": _sanitize_hex(fill_d.get("color", "#41a6f6"), "#41a6f6"),
			"intensity": clampf(_num(fill_d.get("intensity", 0.22), 0.22), 0.0, 2.0)
		},
		"haze": {
			"color": _sanitize_hex(haze_d.get("color", "#ef7d57"), "#ef7d57"),
			"density": clampf(_num(haze_d.get("density", 0.16), 0.16), 0.0, 0.9)
		},
		"bloom": clampf(_num(d.get("bloom", 0.35), 0.35), 0.0, 1.5),
		"snap": bool(d.get("snap", true)),
		"dither": bool(d.get("dither", true))
	}


func _sanitize_palette(src) -> Array:
	var out: Array = []
	if typeof(src) == TYPE_ARRAY:
		for c in src:
			var hx := _sanitize_hex(c, "")
			if hx != "" and not out.has(hx):
				out.append(hx)
			if out.size() >= MAX_PALETTE:
				break
	if out.size() < 2:
		return DEFAULT_PALETTE.duplicate()
	return out


func _sanitize_surface(src) -> Dictionary:
	var s: Dictionary = src if typeof(src) == TYPE_DICTIONARY else {}
	var shape := str(s.get("shape", "rect")).to_lower()
	if not (shape in SHAPES):
		shape = "rect"
	var mat := str(s.get("material", "solid")).to_lower()
	if not MATERIALS.has(mat):
		mat = "solid"
	var form := str(s.get("form", "flat")).to_lower()
	if not (form in FORMS):
		form = "flat"
	var patt := str(s.get("pattern", "")).to_lower()
	if patt == "":
		patt = str(MATERIALS[mat].get("pattern", "none"))
	if not (patt in PATTERNS):
		patt = "none"
	var out: Dictionary = {
		"name": str(s.get("name", "表面")).substr(0, 24),
		"shape": shape,
		"material": mat,
		"form": form,
		"color": _sanitize_hex(s.get("color", "#b13e53"), "#b13e53"),
		"pattern": patt,
		"pattern_scale": clampi(int(_num(s.get("pattern_scale", MATERIALS[mat].get("pattern_scale", 4)), 4.0)), 2, 32),
		"pattern_strength": clampf(_num(s.get("pattern_strength", MATERIALS[mat].get("pattern_strength", 0.16)), 0.16), 0.0, 0.9),
		"unlit": bool(s.get("unlit", mat == "unlit")),
		"contact": bool(s.get("contact", false)),
		"cast_shadow": bool(s.get("cast_shadow", false)),
		"cast_len": clampf(_num(s.get("cast_len", 18.0), 18.0), 0.0, 120.0),
		"cast_strength": clampf(_num(s.get("cast_strength", 0.55), 0.55), 0.0, 1.0),
		"receive": clampf(_num(s.get("receive", MATERIALS[mat].get("receive", 0.85)), 0.85), 0.0, 1.5),
		"gloss": clampf(_num(s.get("gloss", MATERIALS[mat].get("gloss", 0.15)), 0.15), 0.0, 1.5),
		"emissive": clampf(_num(s.get("emissive", MATERIALS[mat].get("emissive", 0.0)), 0.0), 0.0, 2.5),
		"light_through": clampf(_num(s.get("light_through", MATERIALS[mat].get("light_through", 0.0)), 0.0), 0.0, 1.0)
	}
	if s.has("gradient") and typeof(s.get("gradient")) == TYPE_ARRAY and (s.get("gradient") as Array).size() >= 2:
		out["gradient"] = [_sanitize_hex(s["gradient"][0], str(out["color"])), _sanitize_hex(s["gradient"][1], str(out["color"]))]
	var at := _vec2(s.get("at", [0, 0]), Vector2.ZERO)
	if shape == "ellipse":
		out["at"] = [int(round(at.x)), int(round(at.y))]
		var rz := _vec2(s.get("size", [16, 16]), Vector2(16, 16))
		out["size"] = [maxf(1.0, rz.x), maxf(1.0, rz.y)]
	elif shape == "polygon":
		var pts: Array = []
		if typeof(s.get("points")) == TYPE_ARRAY:
			for p in s["points"]:
				if typeof(p) == TYPE_ARRAY and (p as Array).size() >= 2:
					pts.append([round(_num(p[0], 0.0)), round(_num(p[1], 0.0))])
		if pts.size() < 3:
			pts = [[at.x, at.y], [at.x + 24.0, at.y], [at.x + 12.0, at.y + 16.0]]
		out["points"] = pts
	else:
		out["at"] = [int(round(at.x)), int(round(at.y))]
		var sz := _vec2(s.get("size", [24, 24]), Vector2(24, 24))
		out["size"] = [maxf(1.0, sz.x), maxf(1.0, sz.y)]
	if typeof(s.get("anim")) == TYPE_DICTIONARY:
		var an: Dictionary = s["anim"]
		out["anim"] = {
			"bob": clampf(_num(an.get("bob", 0.0), 0.0), -40.0, 40.0),
			"sway": clampf(_num(an.get("sway", 0.0), 0.0), -40.0, 40.0),
			"cycles": clampf(_num(an.get("cycles", 1.0), 1.0), 0.0, 4.0),
			"phase": clampf(_num(an.get("phase", 0.0), 0.0), -1.0, 1.0)
		}
	return out


func _sanitize_scene(src) -> Dictionary:
	var d: Dictionary = src if typeof(src) == TYPE_DICTIONARY else {}
	var size_v := _vec2(d.get("size", [DEFAULT_SIZE.x, DEFAULT_SIZE.y]), Vector2(DEFAULT_SIZE.x, DEFAULT_SIZE.y))
	var w := clampi(int(round(size_v.x)), MIN_W, MAX_W)
	var h := clampi(int(round(size_v.y)), MIN_H, MAX_H)
	var loop_d: Dictionary = d.get("loop", {}) if typeof(d.get("loop", {})) == TYPE_DICTIONARY else {}
	var layers: Array = []
	if typeof(d.get("layers")) == TYPE_ARRAY:
		for l in d["layers"]:
			if typeof(l) != TYPE_DICTIONARY or layers.size() >= MAX_LAYERS:
				continue
			var ld: Dictionary = l
			var surfs: Array = []
			if typeof(ld.get("surfaces")) == TYPE_ARRAY:
				for s in ld["surfaces"]:
					if surfs.size() >= MAX_SURFACES:
						break
					surfs.append(_sanitize_surface(s))
			layers.append({
				"name": str(ld.get("name", "图层")).substr(0, 24),
				"depth": clampf(_num(ld.get("depth", 0.7), 0.7), 0.0, 1.0),
				"surfaces": surfs
			})
	var lights: Array = []
	if typeof(d.get("lights")) == TYPE_ARRAY:
		for li in d["lights"]:
			if typeof(li) != TYPE_DICTIONARY or lights.size() >= MAX_LIGHTS:
				continue
			var ld2: Dictionary = li
			var lat := _vec2(ld2.get("at", [0, 0]), Vector2.ZERO)
			lights.append({
				"at": [int(round(lat.x)), int(round(lat.y))],
				"color": _sanitize_hex(ld2.get("color", "#ffcd75"), "#ffcd75"),
				"radius": clampf(_num(ld2.get("radius", 48.0), 48.0), 4.0, 400.0),
				"intensity": clampf(_num(ld2.get("intensity", 0.7), 0.7), 0.0, 3.0),
				"flicker": clampf(_num(ld2.get("flicker", 0.0), 0.0), 0.0, 0.6)
			})
	return {
		"name": str(d.get("name", "像素场景")).strip_edges().substr(0, 32),
		"size": [w, h],
		"seed": absi(int(_num(d.get("seed", 7), 7.0))) % 99991,
		"palette": _sanitize_palette(d.get("palette", DEFAULT_PALETTE)),
		"environment": _sanitize_env(d.get("environment", {})),
		"loop": {
			"frames": clampi(int(_num(loop_d.get("frames", 1), 1.0)), 1, MAX_FRAMES),
			"fps": clampi(int(_num(loop_d.get("fps", 6), 6.0)), 2, 24)
		},
		"layers": layers,
		"lights": lights
	}


func _demo_scene() -> Dictionary:
	# 黄昏小屋：天空渐变 + 远山 + 草坡 + 木屋 + 树 + 路灯 + 点光源，4 帧轻微摆动 / 灯闪。
	return {
		"name": "黄昏小屋",
		"size": [320, 180],
		"seed": 7,
		"palette": DEFAULT_PALETTE,
		"environment": {
			"sky_top": "#29366f", "sky_bottom": "#ef7d57",
			"ambient": "#5d275d", "ambient_strength": 0.48,
			"key": {"azimuth": 135, "elevation": 26, "color": "#ffcd75", "intensity": 0.95},
			"fill": {"color": "#41a6f6", "intensity": 0.32},
			"haze": {"color": "#ef7d57", "density": 0.15},
			"bloom": 0.45, "snap": true, "dither": true
		},
		"loop": {"frames": 4, "fps": 6},
		"layers": [
			{
				"name": "天空", "depth": 1.0, "surfaces": [
					{"name": "天空渐变", "shape": "rect", "at": [0, 0], "size": [320, 180], "gradient": ["#29366f", "#ef7d57"], "color": "#29366f", "material": "unlit", "form": "flat"},
					{"name": "太阳", "shape": "ellipse", "at": [266, 70], "size": [12, 12], "color": "#ffcd75", "material": "lamp", "form": "flat", "emissive": 1.1}
				]
			},
			{
				"name": "远景", "depth": 0.82, "surfaces": [
					{"name": "远山", "shape": "polygon", "points": [[0, 132], [36, 96], [74, 118], [122, 78], [176, 116], [230, 88], [286, 112], [320, 94], [320, 180], [0, 180]], "color": "#29366f", "material": "matte", "form": "flat"},
					{"name": "中景丘陵", "shape": "ellipse", "at": [82, 146], "size": [104, 38], "color": "#257179", "material": "matte", "form": "round"},
					{"name": "中景丘陵2", "shape": "ellipse", "at": [262, 150], "size": [92, 34], "color": "#257179", "material": "matte", "form": "round"}
				]
			},
			{
				"name": "地面", "depth": 0.5, "surfaces": [
					{"name": "草地", "shape": "rect", "at": [0, 128], "size": [320, 52], "color": "#38b764", "material": "foliage", "form": "flat", "pattern": "noise", "pattern_scale": 4, "pattern_strength": 0.16},
					{"name": "小路", "shape": "polygon", "points": [[132, 180], [150, 138], [178, 138], [206, 180]], "color": "#ffcd75", "material": "matte", "form": "flat", "pattern": "stripes", "pattern_scale": 5, "pattern_strength": 0.12}
				]
			},
			{
				"name": "物件", "depth": 0.2, "surfaces": [
					{"name": "小屋墙体", "shape": "rect", "at": [56, 86], "size": [48, 46], "color": "#b13e53", "material": "wood", "form": "bevel", "pattern": "planks", "pattern_scale": 5, "cast_shadow": true, "cast_len": 26, "contact": true},
					{"name": "屋顶", "shape": "polygon", "points": [[48, 88], [80, 58], [112, 88]], "color": "#5d275d", "material": "wood", "form": "flat", "pattern": "stripes", "pattern_scale": 4, "pattern_strength": 0.2, "cast_shadow": true, "cast_len": 24},
					{"name": "烟囱", "shape": "rect", "at": [92, 58], "size": [8, 18], "color": "#566c86", "material": "solid", "form": "bevel"},
					{"name": "窗户", "shape": "rect", "at": [64, 98], "size": [12, 12], "color": "#ffcd75", "material": "lamp", "form": "flat", "emissive": 0.85},
					{"name": "门", "shape": "rect", "at": [90, 108], "size": [10, 24], "color": "#333c57", "material": "wood", "form": "bevel"},
					{"name": "树干", "shape": "rect", "at": [240, 102], "size": [6, 34], "color": "#5d275d", "material": "wood", "form": "bevel", "cast_shadow": true, "cast_len": 20},
					{"name": "树冠", "shape": "ellipse", "at": [243, 92], "size": [23, 27], "color": "#38b764", "material": "foliage", "form": "round", "pattern": "noise", "pattern_scale": 4, "pattern_strength": 0.2, "cast_shadow": true, "cast_len": 22, "contact": true, "anim": {"sway": 1.6, "cycles": 1.0, "phase": 0.0}},
					{"name": "路灯柱", "shape": "rect", "at": [151, 116], "size": [3, 30], "color": "#566c86", "material": "metal", "form": "bevel"},
					{"name": "路灯头", "shape": "ellipse", "at": [152, 114], "size": [6, 6], "color": "#ffcd75", "material": "lamp", "form": "flat", "emissive": 1.0}
				]
			}
		],
		"lights": [
			{"at": [152, 116], "color": "#ffcd75", "radius": 58, "intensity": 0.85, "flicker": 0.1},
			{"at": [266, 70], "color": "#ffcd75", "radius": 44, "intensity": 0.35, "flicker": 0.0}
		]
	}


# ===========================================================================
# 文本摘要（给 AI / UI）
# ===========================================================================

func summary_text() -> String:
	ensure_default(false)
	if scene.is_empty():
		return "（空场景）"
	var sz: Array = scene.get("size", [0, 0])
	var lp: Dictionary = scene.get("loop", {})
	return "%s · %d×%d · %d 层 · %d 帧 @ %d fps" % [str(scene.get("name", "")), int(sz[0]), int(sz[1]), (scene.get("layers", []) as Array).size(), int(lp.get("frames", 1)), int(lp.get("fps", 6))]


func structure_text() -> String:
	ensure_default(false)
	if scene.is_empty():
		return "（空场景）"
	var lines: Array = []
	var e: Dictionary = scene.get("environment", {})
	var k: Dictionary = e.get("key", {})
	var f: Dictionary = e.get("fill", {})
	var hz: Dictionary = e.get("haze", {})
	lines.append("场景：%s" % summary_text())
	var pal: Array = scene.get("palette", [])
	lines.append("环境：主光 方位%d° 高度%d° 颜色%s 强度%.2f；环境光 %s×%.2f；填充光 %s×%.2f；雾 %s×%.2f；泛光 %.2f；色板吸附 %s；抖动 %s%s" % [
		int(k.get("azimuth", 0)), int(k.get("elevation", 0)), str(k.get("color", "")), float(k.get("intensity", 0.0)),
		str(e.get("ambient", "")), float(e.get("ambient_strength", 0.0)), str(f.get("color", "")), float(f.get("intensity", 0.0)),
		str(hz.get("color", "")), float(hz.get("density", 0.0)), float(e.get("bloom", 0.0)), "开" if bool(e.get("snap", true)) else "关", "开" if bool(e.get("dither", true)) else "关",
		("；色板(%d)：%s" % [pal.size(), ", ".join(pal)]) if pal.size() <= 8 else ("；色板 %d 色" % pal.size())
	])
	var layers: Array = scene.get("layers", [])
	for li in range(layers.size()):
		var lv: Dictionary = layers[li]
		lines.append("层 L%d「%s」depth=%.2f：" % [li, str(lv.get("name", "")), float(lv.get("depth", 0.7))])
		var surfs: Array = lv.get("surfaces", [])
		if surfs.is_empty():
			lines.append("  （空）")
		for si in range(surfs.size()):
			var s: Dictionary = surfs[si]
			var geo := ""
			if str(s.get("shape", "rect")) == "polygon":
				geo = "points=%d 个顶点" % (s.get("points", []) as Array).size()
			else:
				geo = "at=[%d,%d] size=[%s,%s]" % [int(s.get("at", [0, 0])[0]), int(s.get("at", [0, 0])[1]), str(int(s.get("size", [0, 0])[0])), str(int(s.get("size", [0, 0])[1]))]
			var extra: Array = []
			if s.has("gradient"):
				extra.append("渐变 %s→%s" % [s["gradient"][0], s["gradient"][1]])
			if str(s.get("pattern", "none")) != "none":
				extra.append("图案 %s/%d" % [str(s.get("pattern", "")), int(s.get("pattern_scale", 4))])
			if bool(s.get("cast_shadow", false)):
				extra.append("投影 len=%d" % int(s.get("cast_len", 18)))
			if s.has("anim"):
				var an: Dictionary = s["anim"]
				extra.append("动画 sway=%.1f bob=%.1f cycles=%.1f" % [float(an.get("sway", 0.0)), float(an.get("bob", 0.0)), float(an.get("cycles", 1.0))])
			lines.append("  S%d「%s」%s %s %s/%s color=%s%s" % [si, str(s.get("name", "")), str(s.get("shape", "")), geo, str(s.get("material", "")), str(s.get("form", "")), str(s.get("color", "")), (" [" + "，".join(extra) + "]") if not extra.is_empty() else ""])
	var lights: Array = scene.get("lights", [])
	if not lights.is_empty():
		var ls: Array = []
		for i in range(lights.size()):
			var lt: Dictionary = lights[i]
			ls.append("L%d at=%s color=%s r=%d i=%.2f flicker=%.2f" % [i, str(lt.get("at", [0, 0])), str(lt.get("color", "")), int(lt.get("radius", 0)), float(lt.get("intensity", 0.0)), float(lt.get("flicker", 0.0))])
		lines.append("点光源 %d 个：%s" % [lights.size(), "；".join(ls)])
	else:
		lines.append("点光源：无")
	return "\n".join(lines)


# ===========================================================================
# 渲染入口
# ===========================================================================

## 渲染全部循环帧（frames<=0 时用场景 loop.frames）。返回 { ok, images:[Image], size, frames, ms, metrics, checks, verdict, summary }。
func render(frames: int = -1) -> Dictionary:
	ensure_default(false)
	if scene.is_empty():
		return {"ok": false, "error": "场景为空"}
	var t0 := Time.get_ticks_msec()
	var lp: Dictionary = scene.get("loop", {})
	var total: int = frames if frames > 0 else int(lp.get("frames", 1))
	total = clampi(total, 1, MAX_FRAMES)
	var images: Array = []
	for fi in range(total):
		images.append(_render_frame(fi, total))
	var ms := Time.get_ticks_msec() - t0
	var env: Dictionary = scene.get("environment", {})
	var analysis := _analyze(images, bool(env.get("snap", true)), scene.get("palette", []))
	analysis["ok"] = true
	analysis["images"] = images
	analysis["size"] = (scene.get("size", [0, 0]) as Array).duplicate()
	analysis["frames"] = total
	analysis["fps"] = int(lp.get("fps", 6))
	analysis["ms"] = ms
	analysis["summary"] = summary_text()
	return analysis


func check_report() -> Dictionary:
	var r := render()
	if not bool(r.get("ok", false)):
		return r
	r.erase("images")
	return r


func export_png(res_path: String = "", sheet: bool = false) -> Dictionary:
	ensure_default(false)
	if scene.is_empty():
		return {"ok": false, "error": "场景为空"}
	var target := res_path.strip_edges()
	if target == "":
		target = "res://pixel_scenes/%s.png" % _safe_name(str(scene.get("name", "scene")))
	if not target.begins_with("res://") or not target.ends_with(".png"):
		return {"ok": false, "error": "只能导出到项目内 res:// 且以 .png 结尾的路径"}
	if target.begins_with("res://.tablet_forge") or target.begins_with("res://addons/tablet_forge"):
		return {"ok": false, "error": "不能导出到受保护目录"}
	var r := render()
	if not bool(r.get("ok", false)):
		return {"ok": false, "error": str(r.get("error", "渲染失败"))}
	var images: Array = r.get("images", [])
	if images.is_empty():
		return {"ok": false, "error": "没有可导出的帧"}
	var out_img: Image
	var frame_count := images.size()
	if sheet and frame_count > 1:
		var w: int = int((scene.get("size", [320, 180]) as Array)[0])
		var h: int = int((scene.get("size", [320, 180]) as Array)[1])
		var cols: int = mini(frame_count, 8)
		var rows: int = int(ceil(float(frame_count) / float(cols)))
		out_img = Image.create(w * cols, h * rows, false, Image.FORMAT_RGB8)
		out_img.fill(Color(0, 0, 0))
		for i in range(frame_count):
			var im: Image = images[i]
			var ox := (i % cols) * w
			var oy := int(i / cols) * h
			out_img.blit_rect(im, Rect2i(0, 0, w, h), Vector2i(ox, oy))
	else:
		out_img = images[0]
		frame_count = 1
	var abs_path: String = ProjectSettings.globalize_path(target)
	var dir := abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var err := out_img.save_png(abs_path)
	if err != OK:
		return {"ok": false, "error": "写入 PNG 失败（错误码 %d）" % err}
	return {"ok": true, "path": target, "sheet": sheet and images.size() > 1, "frames": frame_count, "size": [out_img.get_width(), out_img.get_height()], "render_ms": int(r.get("ms", 0)), "checks": r.get("checks", []), "verdict": str(r.get("verdict", "")), "metrics": r.get("metrics", {})}


static func _safe_name(raw: String) -> String:
	var out := ""
	for ch in raw.strip_edges():
		var code := ch.unicode_at(0)
		var ok_char: bool = (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or ch == "_" or code >= 128
		out += ch if ok_char else "_"
	if out.strip_edges() == "":
		out = "scene"
	if out.length() > 32:
		out = out.substr(0, 32)
	return out


# ===========================================================================
# CPU 渲染：栅格化 → 投影 → 逐像素光照 → 泛光 → 抖动/色板吸附 → 指标检查
# ===========================================================================

func _render_frame(fi: int, total: int) -> Image:
	var sz: Array = scene.get("size", [DEFAULT_SIZE.x, DEFAULT_SIZE.y])
	var w: int = int(sz[0])
	var h: int = int(sz[1])
	var n: int = w * h
	var env: Dictionary = scene.get("environment", {})
	var seed_v: int = int(scene.get("seed", 7))
	var layers: Array = scene.get("layers", [])
	var cv := Canvas.new(w, h)

	# 收集表面并按层栅格化；同时建立每表面属性表
	var pids: Array = [] # [{"layer": li, "surf": si, "s": surface, "props": resolved}]
	for li in range(layers.size()):
		var lv: Dictionary = layers[li]
		var depth := float(lv.get("depth", 0.7))
		for si in range((lv.get("surfaces", []) as Array).size()):
			var s: Dictionary = (lv.get("surfaces", []) as Array)[si]
			var props := _resolve_props(s, depth)
			var pid := pids.size()
			var rec := {"layer": li, "surf": si, "s": s, "props": props}
			pids.append(rec)
			_raster_surface(cv, pid, s, props, fi, total, seed_v)

	var count := pids.size()
	var p_recv := PackedFloat32Array()
	var p_gloss := PackedFloat32Array()
	var p_em := PackedFloat32Array()
	var p_lt := PackedFloat32Array()
	var p_unlit := PackedFloat32Array()
	var p_depth := PackedFloat32Array()
	p_recv.resize(count); p_gloss.resize(count); p_em.resize(count); p_lt.resize(count); p_unlit.resize(count); p_depth.resize(count)
	for i in range(count):
		var pr: Dictionary = (pids[i] as Dictionary)["props"]
		p_recv[i] = float(pr.get("receive", 0.85))
		p_gloss[i] = float(pr.get("gloss", 0.15))
		p_em[i] = float(pr.get("emissive", 0.0))
		p_lt[i] = float(pr.get("light_through", 0.0))
		p_unlit[i] = 1.0 if bool(pr.get("unlit", false)) else 0.0
		p_depth[i] = float(pr.get("depth", 0.7))

	# 主光方向（2D 屏幕坐标，y 向下；azimuth 0=右 90=上）
	var key: Dictionary = env.get("key", {})
	var key_az := deg_to_rad(float(key.get("azimuth", 135.0)))
	var key_el := deg_to_rad(float(key.get("elevation", 28.0)))
	var kcx := cos(key_az) * cos(key_el)
	var kcy := -sin(key_az) * cos(key_el)
	var kcz := sin(key_el)
	var kc := Color.from_string(str(key.get("color", "#ffcd75")), Color("#ffcd75"))
	var key_i := float(key.get("intensity", 0.9))
	var fill: Dictionary = env.get("fill", {})
	var fill_az := key_az + PI
	var fill_el := deg_to_rad(32.0)
	var fcx := cos(fill_az) * cos(fill_el)
	var fcy := -sin(fill_az) * cos(fill_el)
	var fcz := sin(fill_el)
	var fc := Color.from_string(str(fill.get("color", "#41a6f6")), Color("#41a6f6"))
	var fill_i := float(fill.get("intensity", 0.22))
	var amb_c := Color.from_string(str(env.get("ambient", "#5d275d")), Color("#5d275d"))
	var amb_i := float(env.get("ambient_strength", 0.35))
	var haze: Dictionary = env.get("haze", {})
	var hz_c := Color.from_string(str(haze.get("color", "#ef7d57")), Color("#ef7d57"))
	var haze_d := float(haze.get("density", 0.16))
	var bloom := float(env.get("bloom", 0.35))
	var sky_top := Color.from_string(str(env.get("sky_top", "#29366f")), Color("#29366f"))
	var sky_bottom := Color.from_string(str(env.get("sky_bottom", "#ef7d57")), Color("#ef7d57"))

	# 投影网格：光沿 (cos(az), sin(az)) 的反方向落下
	var shadow := PackedFloat32Array()
	shadow.resize(n)
	shadow.fill(0.0)
	var sh_dir_x := -cos(key_az) # 水平归一化后的阴影方向
	var sh_dir_y := sin(key_az)
	for i in range(count):
		var rec: Dictionary = pids[i]
		var pr2: Dictionary = rec["props"]
		if not bool(pr2.get("cast_shadow", false)):
			continue
		var s2: Dictionary = rec["s"]
		var clen := float(pr2.get("cast_len", 18.0))
		var dx := int(round(sh_dir_x * clen))
		var dy := int(round(sh_dir_y * clen))
		if dx == 0 and dy == 0:
			continue
		var strength := float(pr2.get("cast_strength", 0.55))
		_stamp_shadow(cv, shadow, w, h, s2, pr2, fi, total, seed_v, dx, dy, strength, i)

	# 点光源参数（每帧计算闪烁）
	var lights: Array = scene.get("lights", [])
	var lcnt: int = lights.size()
	var l_x := PackedFloat32Array(); var l_y := PackedFloat32Array(); var l_r := PackedFloat32Array(); var l_r2 := PackedFloat32Array()
	var l_i := PackedFloat32Array(); var l_cr := PackedFloat32Array(); var l_cg := PackedFloat32Array(); var l_cb := PackedFloat32Array(); var l_f := PackedFloat32Array()
	l_x.resize(lcnt); l_y.resize(lcnt); l_r.resize(lcnt); l_r2.resize(lcnt); l_i.resize(lcnt); l_cr.resize(lcnt); l_cg.resize(lcnt); l_cb.resize(lcnt); l_f.resize(lcnt)
	for i in range(lcnt):
		var lt: Dictionary = lights[i]
		var atv: Array = lt.get("at", [0, 0])
		l_x[i] = float(atv[0])
		l_y[i] = float(atv[1])
		l_r[i] = float(lt.get("radius", 48.0))
		l_r2[i] = l_r[i] * l_r[i]
		l_i[i] = float(lt.get("intensity", 0.7))
		var lc := Color.from_string(str(lt.get("color", "#ffcd75")), Color("#ffcd75"))
		l_cr[i] = lc.r; l_cg[i] = lc.g; l_cb[i] = lc.b
		var fl := float(lt.get("flicker", 0.0))
		var ff := 1.0
		if fl > 0.001 and total > 1:
			ff = 1.0 + fl * (sin(TAU * float(fi) / float(total) * 2.0 + float(i) * 1.7) * 0.7 + sin(TAU * float(fi) / float(total) + float(i)) * 0.3) - fl * 0.35
		l_f[i] = ff

	# 逐像素着色（浮点缓冲）
	var fr := PackedFloat32Array(); var fg := PackedFloat32Array(); var fb := PackedFloat32Array()
	fr.resize(n); fg.resize(n); fb.resize(n)
	var amb_r := amb_c.r * amb_i; var amb_g := amb_c.g * amb_i; var amb_b := amb_c.b * amb_i
	var kr := kc.r * key_i; var kg := kc.g * key_i; var kb := kc.b * key_i
	var flr := fc.r * fill_i; var flg := fc.g * fill_i; var flb := fc.b * fill_i
	var hzr := hz_c.r; var hzg := hz_c.g; var hzb := hz_c.b
	var sky_r_top := sky_top.r; var sky_g_top := sky_top.g; var sky_b_top := sky_top.b
	var sky_r_bot := sky_bottom.r; var sky_g_bot := sky_bottom.g; var sky_b_bot := sky_bottom.b
	for y in range(h):
		var row := y * w
		var fy := float(y) / float(h - 1) if h > 1 else 0.0
		var sky_r := sky_r_top + (sky_r_bot - sky_r_top) * fy
		var sky_g := sky_g_top + (sky_g_bot - sky_g_top) * fy
		var sky_b := sky_b_top + (sky_b_bot - sky_b_top) * fy
		for x in range(w):
			var idx := row + x
			var pid := cv.sid[idx]
			var r: float
			var g: float
			var b: float
			if pid < 0:
				r = sky_r; g = sky_g; b = sky_b
				fr[idx] = r; fg[idx] = g; fb[idx] = b
				continue
			var col := cv.albedo[idx]
			r = col.r; g = col.g; b = col.b
			var gl := p_gloss[pid]
			if p_unlit[pid] < 0.5:
				var nx := cv.nx[idx]
				var ny := cv.ny[idx]
				var nz2 := 1.0 - nx * nx - ny * ny
				var nz: float = sqrt(nz2) if nz2 > 0.0 else 0.0
				var ndl := nx * kcx + ny * kcy + nz * kcz
				var kdiff: float = ndl if ndl > 0.0 else 0.0
				var ndf := nx * fcx + ny * fcy + nz * fcz
				var fdiff: float = ndf if ndf > 0.0 else 0.0
				var shad: float = shadow[idx] * p_recv[pid]
				var shk: float = 1.0 - shad * 0.82
				if shk < 0.0:
					shk = 0.0
				var kd := kdiff * shk
				var lr := amb_r + kr * kd + flr * fdiff
				var lg := amb_g + kg * kd + flg * fdiff
				var lb := amb_b + kb * kd + flb * fdiff
				r = r * lr
				g = g * lg
				b = b * lb
				if gl > 0.02 and kdiff > 0.0:
					var spec := pow(kdiff, 10.0) * gl * shk * 1.15
					r += kr * spec * 0.9
					g += kg * spec * 0.9
					b += kb * spec * 0.9
				var em := p_em[pid]
				if em > 0.0:
					r += col.r * em
					g += col.g * em
					b += col.b * em
				var lt_v := p_lt[pid]
				if lt_v > 0.0:
					var back: float = -ndl if ndl < 0.0 else 0.0
					var tr := (0.22 + 0.55 * back) * lt_v
					r += col.r * (kr * tr + flr * 0.25 * lt_v)
					g += col.g * (kg * tr + flg * 0.25 * lt_v)
					b += col.b * (kb * tr + flb * 0.25 * lt_v)
			for li2 in range(lcnt):
				var ddx := float(x) + 0.5 - l_x[li2]
				var ddy := float(y) + 0.5 - l_y[li2]
				var d2 := ddx * ddx + ddy * ddy
				if d2 >= l_r2[li2]:
					continue
				var att_f := 1.0 - sqrt(d2) / l_r[li2]
				var inten := att_f * att_f * l_i[li2] * l_f[li2]
				var lcr := l_cr[li2] * inten
				var lcg := l_cg[li2] * inten
				var lcb := l_cb[li2] * inten
				r += col.r * lcr
				g += col.g * lcg
				b += col.b * lcb
				if gl > 0.02:
					var spec2 := att_f * att_f * att_f * gl * 0.55 * l_i[li2] * l_f[li2]
					r += l_cr[li2] * spec2
					g += l_cg[li2] * spec2
					b += l_cb[li2] * spec2
			var dep := p_depth[pid]
			var hza := haze_d * (0.25 + (1.0 - dep) * 0.75)
			if hza > 0.002:
				if hza > 0.88:
					hza = 0.88
				r = r + (hzr - r) * hza
				g = g + (hzg - g) * hza
				b = b + (hzb - b) * hza
			fr[idx] = r; fg[idx] = g; fb[idx] = b

	# 泛光：亮部提取 + 两次盒式模糊后叠加
	if bloom > 0.01:
		var br := PackedFloat32Array(); var bg := PackedFloat32Array(); var bb := PackedFloat32Array()
		br.resize(n); bg.resize(n); bb.resize(n)
		for i in range(n):
			var lum := fr[i] * 0.2126 + fg[i] * 0.7152 + fb[i] * 0.0722
			if lum > 0.62:
				var k: float = (lum - 0.62) * 2.2
				br[i] = fr[i] * k * 0.55
				bg[i] = fg[i] * k * 0.55
				bb[i] = fb[i] * k * 0.55
		var tr := PackedFloat32Array(); var tg := PackedFloat32Array(); var tb := PackedFloat32Array()
		tr.resize(n); tg.resize(n); tb.resize(n)
		# 水平模糊（半径 2）
		for y in range(h):
			var row := y * w
			for x in range(w):
				var sr := 0.0; var sg := 0.0; var sb := 0.0
				for ox in range(-2, 3):
					var xx := x + ox
					if xx < 0 or xx >= w:
						continue
					var j := row + xx
					sr += br[j]; sg += bg[j]; sb += bb[j]
				tr[row + x] = sr * 0.2
				tg[row + x] = sg * 0.2
				tb[row + x] = sb * 0.2
		# 垂直模糊并叠加
		for y in range(h):
			for x in range(w):
				var sr2 := 0.0; var sg2 := 0.0; var sb2 := 0.0
				for oy in range(-2, 3):
					var yy := y + oy
					if yy < 0 or yy >= h:
						continue
					var j2 := yy * w + x
					sr2 += tr[j2]; sg2 += tg[j2]; sb2 += tb[j2]
				var idx2 := y * w + x
				fr[idx2] += sr2 * 0.2 * bloom
				fg[idx2] += sg2 * 0.2 * bloom
				fb[idx2] += sb2 * 0.2 * bloom

	# 最终 pass：抖动 + 色板吸附 / 量化
	var use_snap := bool(env.get("snap", true))
	var use_dither := bool(env.get("dither", true))
	var pal_arr: Array = scene.get("palette", DEFAULT_PALETTE)
	if use_snap:
		_ensure_palette_lut(pal_arr)
	var out := PackedByteArray()
	out.resize(n * 3)
	var dither_amt := 1.0 / 255.0 * 1.35
	for y in range(h):
		var row := y * w
		for x in range(w):
			var idx := row + x
			var r := fr[idx]; var g := fg[idx]; var b := fb[idx]
			if use_dither:
				var dv: float = BAYER[(y & 3) * 4 + (x & 3)] * dither_amt
				r += dv; g += dv; b += dv
			if r < 0.0: r = 0.0
			elif r > 1.0: r = 1.0
			if g < 0.0: g = 0.0
			elif g > 1.0: g = 1.0
			if b < 0.0: b = 0.0
			elif b > 1.0: b = 1.0
			if use_snap:
				var li3 := _lut[((int(r * 31.999)) << 10) | ((int(g * 31.999)) << 5) | int(b * 31.999)]
				var pc := _lut_colors[li3]
				out[idx * 3] = int(pc.r * 255.0 + 0.5)
				out[idx * 3 + 1] = int(pc.g * 255.0 + 0.5)
				out[idx * 3 + 2] = int(pc.b * 255.0 + 0.5)
			else:
				out[idx * 3] = int(r * 255.0 + 0.5)
				out[idx * 3 + 1] = int(g * 255.0 + 0.5)
				out[idx * 3 + 2] = int(b * 255.0 + 0.5)
	return Image.create_from_data(w, h, false, Image.FORMAT_RGB8, out)


func _resolve_props(s: Dictionary, depth: float) -> Dictionary:
	var mat := str(s.get("material", "solid"))
	var preset: Dictionary = MATERIALS.get(mat, MATERIALS["solid"])
	var out: Dictionary = s.duplicate(true)
	out["depth"] = depth
	if not out.has("receive"):
		out["receive"] = preset.get("receive", 0.85)
	if not out.has("gloss"):
		out["gloss"] = preset.get("gloss", 0.15)
	if not out.has("emissive"):
		out["emissive"] = preset.get("emissive", 0.0)
	if not out.has("light_through"):
		out["light_through"] = preset.get("light_through", 0.0)
	if mat == "unlit":
		out["unlit"] = true
	return out


func _anim_offset(s: Dictionary, fi: int, total: int) -> Vector2:
	if total <= 1 or not s.has("anim"):
		return Vector2.ZERO
	var an: Dictionary = s["anim"]
	var cyc := float(an.get("cycles", 1.0))
	var ph := float(an.get("phase", 0.0))
	var ang := TAU * (float(fi) / float(total) * cyc + ph)
	return Vector2(sin(ang) * float(an.get("sway", 0.0)), sin(ang) * float(an.get("bob", 0.0)))


func _pattern_tile(ptype: String, sc: int, seed_v: int) -> Dictionary:
	# 返回 { tile: PackedFloat32Array, side: int (2 的幂) }
	var need := sc * 4
	var side := 4
	while side < need:
		side *= 2
	if side > 128:
		side = 128
	var tile := PackedFloat32Array()
	tile.resize(side * side)
	for ty in range(side):
		for tx in range(side):
			var v := 1.0
			match ptype:
				"bricks":
					var row := ty / sc
					var off := (row % 2) * (sc / 2)
					var bx := (tx + off) / sc
					if ty % sc == 0 or (tx + off) % sc == 0:
						v = 0.45
					else:
						v = 0.82 + 0.18 * _hash01(bx, row, seed_v)
				"stripes":
					v = 0.68 if (ty / sc) % 2 == 0 else 1.0
				"planks":
					if tx % sc == 0:
						v = 0.5
					else:
						v = 0.8 + 0.2 * _hash01(tx / sc, 0, seed_v)
				"checker":
					v = 0.8 if ((tx / sc) + (ty / sc)) % 2 == 0 else 1.0
				"noise":
					var ns: int = maxi(1, sc / 2)
					v = 0.76 + 0.24 * _hash01(tx / ns, ty / ns, seed_v)
				_:
					v = 1.0
			tile[ty * side + tx] = v
	return {"tile": tile, "side": side}


static func _hash01(a: int, b: int, seed_v: int) -> float:
	var n: int = (a * 374761393 + b * 668265263 + seed_v * 1442695041) & 0x7fffffff
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff
	n = n ^ (n >> 16)
	return float(n & 0xffff) / 65535.0


func _raster_surface(cv: Canvas, pid: int, s: Dictionary, props: Dictionary, fi: int, total: int, seed_v: int) -> void:
	var w := cv.w
	var h := cv.h
	var shape := str(s.get("shape", "rect"))
	var base := Color.from_string(str(s.get("color", "#b13e53")), Color("#b13e53"))
	var grad_top := base
	var grad_bot := base
	var has_grad := s.has("gradient")
	if has_grad:
		var g: Array = s["gradient"]
		grad_top = Color.from_string(str(g[0]), base)
		grad_bot = Color.from_string(str(g[1]), base)
	var ptype := str(s.get("pattern", "none"))
	var pstrength := float(s.get("pattern_strength", 0.16))
	var ptile: PackedFloat32Array = PackedFloat32Array()
	var pside := 4
	var pmask := 3
	var has_pattern := ptype != "none" and pstrength > 0.001
	if has_pattern:
		var pd := _pattern_tile(ptype, int(s.get("pattern_scale", 4)), seed_v)
		ptile = pd["tile"]
		pside = int(pd["side"])
		pmask = pside - 1
	var form := str(s.get("form", "flat"))
	var contact := bool(props.get("contact", false))
	var off := _anim_offset(s, fi, total)

	if shape == "rect":
		var at: Array = s.get("at", [0, 0])
		var sz: Array = s.get("size", [16, 16])
		var rw := int(round(float(sz[0])))
		var rh := int(round(float(sz[1])))
		if rw <= 0 or rh <= 0:
			return
		var x0 := int(round(float(at[0]) + off.x))
		var y0 := int(round(float(at[1]) + off.y))
		var x1 := x0 + rw
		var y1 := y0 + rh
		var cx := float(x0) + float(rw) * 0.5
		var cy := float(y0) + float(rh) * 0.5
		var rx := maxf(1.0, float(rw) * 0.5)
		var ry := maxf(1.0, float(rh) * 0.5)
		var bw := 3.0
		var bw_cap: float = minf(3.0, minf(float(rw), float(rh)) / 5.0)
		if bw_cap < 1.0:
			bw_cap = 1.0
		bw = bw_cap
		var cys := maxi(0, y0)
		var cye := mini(h, y1)
		var cxs := maxi(0, x0)
		var cxe := mini(w, x1)
		if cys >= cye or cxs >= cxe:
			return
		for y in range(cys, cye):
			var t := float(y - y0) / float(maxi(1, rh - 1))
			var rowc: Color = grad_top.lerp(grad_bot, t) if has_grad else base
			var row := y * w
			var dt := float(y - y0)
			var db := float(y1 - 1 - y)
			var contact_y := 1.0
			if contact and db < 2.5:
				contact_y = 0.68 + 0.32 * (db / 2.5)
			for x in range(cxs, cxe):
				var colr := rowc
				if has_pattern:
					var f := 1.0 - pstrength * (1.0 - ptile[(y & pmask) * pside + (x & pmask)])
					colr = Color(colr.r * f, colr.g * f, colr.b * f)
				if contact_y < 1.0:
					colr = Color(colr.r * contact_y, colr.g * contact_y, colr.b * contact_y)
				var nxv := 0.0
				var nyv := 0.0
				if form == "round":
					nxv = ((float(x) + 0.5 - cx) / rx) * 0.85
					nyv = ((float(y) + 0.5 - cy) / ry) * 0.85
					var l2 := nxv * nxv + nyv * nyv
					if l2 > 0.8:
						var sc2: float = sqrt(0.8 / l2)
						nxv *= sc2
						nyv *= sc2
				elif form == "bevel":
					var dl := float(x - x0)
					var dr := float(x1 - 1 - x)
					var mind := minf(minf(dl, dr), minf(dt, db))
					if mind < bw:
						var mag: float = (1.0 - mind / bw) * 0.55
						if mind == dt:
							nyv = -mag
						elif mind == db:
							nyv = mag
						elif mind == dl:
							nxv = -mag
						else:
							nxv = mag
				var idx := row + x
				cv.sid[idx] = pid
				cv.nx[idx] = nxv
				cv.ny[idx] = nyv
				cv.albedo[idx] = colr

	elif shape == "ellipse":
		var at2: Array = s.get("at", [0, 0])
		var sz2: Array = s.get("size", [16, 16])
		var ecx := float(at2[0]) + off.x
		var ecy := float(at2[1]) + off.y
		var erx := maxf(1.0, float(sz2[0]))
		var ery := maxf(1.0, float(sz2[1]))
		var ex0: int = maxi(0, int(floor(ecx - erx)))
		var ex1: int = mini(w, int(ceil(ecx + erx)) + 1)
		var ey0: int = maxi(0, int(floor(ecy - ery)))
		var ey1: int = mini(h, int(ceil(ecy + ery)) + 1)
		if ex0 >= ex1 or ey0 >= ey1:
			return
		for y in range(ey0, ey1):
			var dy := (float(y) + 0.5 - ecy) / ery
			if dy < -1.0 or dy > 1.0:
				continue
			var halfw: float = erx * sqrt(maxf(0.0, 1.0 - dy * dy))
			var sx: int = maxi(ex0, int(ceil(ecx - halfw - 0.5)))
			var ex: int = mini(ex1, int(floor(ecx + halfw - 0.5)) + 1)
			if sx >= ex:
				continue
			var row2 := y * w
			var t2 := 0.5 + 0.5 * dy
			var rowc2: Color = grad_top.lerp(grad_bot, t2) if has_grad else base
			var contact_y2 := 1.0
			if contact and dy > 0.62:
				contact_y2 = 1.0 - 0.3 * clampf((dy - 0.62) / 0.38, 0.0, 1.0)
			for x in range(sx, ex):
				var dx := (float(x) + 0.5 - ecx) / erx
				if dx * dx + dy * dy > 1.0:
					continue
				var colr2 := rowc2
				if has_pattern:
					var f2 := 1.0 - pstrength * (1.0 - ptile[(y & pmask) * pside + (x & pmask)])
					colr2 = Color(colr2.r * f2, colr2.g * f2, colr2.b * f2)
				if contact_y2 < 1.0:
					colr2 = Color(colr2.r * contact_y2, colr2.g * contact_y2, colr2.b * contact_y2)
				var nxv2 := 0.0
				var nyv2 := 0.0
				if form == "round" or form == "bevel":
					nxv2 = dx * 0.95
					nyv2 = dy * 0.95
				var idx2 := row2 + x
				cv.sid[idx2] = pid
				cv.nx[idx2] = nxv2
				cv.ny[idx2] = nyv2
				cv.albedo[idx2] = colr2

	elif shape == "polygon":
		var pts_src: Array = s.get("points", [])
		if pts_src.size() < 3:
			return
		var pts: Array = []
		var miny := 1.0e9
		var maxy := -1.0e9
		for p in pts_src:
			var px := float(p[0]) + off.x
			var py := float(p[1]) + off.y
			pts.append(Vector2(px, py))
			if py < miny:
				miny = py
			if py > maxy:
				maxy = py
		var py0: int = maxi(0, int(floor(miny)))
		var py1: int = mini(h, int(ceil(maxy)) + 1)
		var npts := pts.size()
		for y in range(py0, py1):
			var yc := float(y) + 0.5
			var xs: Array = []
			for k in range(npts):
				var a: Vector2 = pts[k]
				var b: Vector2 = pts[(k + 1) % npts]
				if (a.y <= yc and b.y > yc) or (b.y <= yc and a.y > yc):
					var tt := (yc - a.y) / (b.y - a.y)
					xs.append(a.x + tt * (b.x - a.x))
			if xs.size() < 2:
				continue
			xs.sort()
			var t3 := clampf((float(y) - miny) / maxf(1.0, maxy - miny), 0.0, 1.0)
			var rowc3: Color = grad_top.lerp(grad_bot, t3) if has_grad else base
			var row3 := y * w
			var pair := 0
			while pair + 1 < xs.size():
				var xa: int = maxi(0, int(ceil(float(xs[pair]) - 0.5)))
				var xb: int = mini(w - 1, int(floor(float(xs[pair + 1]) - 0.5)))
				for x in range(xa, xb + 1):
					var colr3 := rowc3
					if has_pattern:
						var f3 := 1.0 - pstrength * (1.0 - ptile[(y & pmask) * pside + (x & pmask)])
						colr3 = Color(colr3.r * f3, colr3.g * f3, colr3.b * f3)
					var idx3 := row3 + x
					cv.sid[idx3] = pid
					cv.nx[idx3] = 0.0
					cv.ny[idx3] = 0.0
					cv.albedo[idx3] = colr3
				pair += 2


func _stamp_shadow(cv: Canvas, shadow: PackedFloat32Array, w: int, h: int, s: Dictionary, props: Dictionary, fi: int, total: int, seed_v: int, dx: int, dy: int, strength: float, caster_pid: int) -> void:
	var shape := str(s.get("shape", "rect"))
	var off := _anim_offset(s, fi, total)
	# 计算原形包围盒
	var x0 := 0
	var y0 := 0
	var x1 := 0
	var y1 := 0
	var pts: Array = []
	if shape == "rect":
		var at: Array = s.get("at", [0, 0])
		var sz: Array = s.get("size", [16, 16])
		x0 = int(round(float(at[0]) + off.x))
		y0 = int(round(float(at[1]) + off.y))
		x1 = x0 + int(round(float(sz[0])))
		y1 = y0 + int(round(float(sz[1])))
	elif shape == "ellipse":
		var at2: Array = s.get("at", [0, 0])
		var sz2: Array = s.get("size", [16, 16])
		var ecx := float(at2[0]) + off.x
		var ecy := float(at2[1]) + off.y
		x0 = int(floor(ecx - float(sz2[0])))
		y0 = int(floor(ecy - float(sz2[1])))
		x1 = int(ceil(ecx + float(sz2[0]))) + 1
		y1 = int(ceil(ecy + float(sz2[1]))) + 1
	else:
		var pts_src: Array = s.get("points", [])
		if pts_src.size() < 3:
			return
		var minx := 1.0e9
		var maxx := -1.0e9
		var miny := 1.0e9
		var maxy := -1.0e9
		for p in pts_src:
			var px := float(p[0]) + off.x
			var py := float(p[1]) + off.y
			pts.append(Vector2(px, py))
			minx = minf(minx, px); maxx = maxf(maxx, px)
			miny = minf(miny, py); maxy = maxf(maxy, py)
		x0 = int(floor(minx)); y0 = int(floor(miny))
		x1 = int(ceil(maxx)) + 1; y1 = int(ceil(maxy)) + 1
	# 遍历平移后的包围盒，反查原形状是否覆盖
	var sx0: int = maxi(0, x0 + dx)
	var sx1: int = mini(w, x1 + dx)
	var sy0: int = maxi(0, y0 + dy)
	var sy1: int = mini(h, y1 + dy)
	if sx0 >= sx1 or sy0 >= sy1:
		return
	for y in range(sy0, sy1):
		var row := y * w
		var qy := float(y) + 0.5 - float(dy)
		for x in range(sx0, sx1):
			var qx := float(x) + 0.5 - float(dx)
			var inside := false
			if shape == "rect":
				inside = qx >= float(x0) and qx < float(x1) and qy >= float(y0) and qy < float(y1)
			elif shape == "ellipse":
				var at3: Array = s.get("at", [0, 0])
				var sz3: Array = s.get("size", [16, 16])
				var ex := (qx - (float(at3[0]) + off.x)) / maxf(1.0, float(sz3[0]))
				var ey := (qy - (float(at3[1]) + off.y)) / maxf(1.0, float(sz3[1]))
				inside = ex * ex + ey * ey <= 1.0
			else:
				# 射线法
				var npts := pts.size()
				var k := 0
				while k < npts:
					var a: Vector2 = pts[k]
					var b: Vector2 = pts[(k + 1) % npts]
					if (a.y <= qy and b.y > qy) or (b.y <= qy and a.y > qy):
						var tt := (qy - a.y) / (b.y - a.y)
						if qx < a.x + tt * (b.x - a.x):
							inside = not inside
					k += 1
			if inside:
				var idx := row + x
				var recv_pid := cv.sid[idx]
				# 只投影到绘制顺序更靠后（在投影者下方）的表面上，避免自阴影/投到天空或前方物件
				if recv_pid >= 0 and recv_pid < caster_pid and strength > shadow[idx]:
					shadow[idx] = strength


func _ensure_palette_lut(pal_arr: Array) -> void:
	var key := ",".join(pal_arr)
	if key == _lut_key and _lut.size() == 32768:
		return
	_lut_key = key
	_lut_colors = PackedColorArray()
	_lut_colors.resize(pal_arr.size())
	for i in range(pal_arr.size()):
		_lut_colors[i] = Color.from_string(str(pal_arr[i]), Color("#b13e53"))
	_lut.resize(32768)
	for r in range(32):
		var cr := (float(r) + 0.5) / 32.0
		for g in range(32):
			var cg := (float(g) + 0.5) / 32.0
			for b in range(32):
				var cb := (float(b) + 0.5) / 32.0
				var best := 0
				var best_d := 1.0e9
				for pi in range(_lut_colors.size()):
					var pc := _lut_colors[pi]
					var dr := cr - pc.r
					var dg := cg - pc.g
					var db := cb - pc.b
					# 人眼加权距离
					var dist := dr * dr * 0.3 + dg * dg * 0.59 + db * db * 0.11
					if dist < best_d:
						best_d = dist
						best = pi
				_lut[(r << 10) | (g << 5) | b] = best


# ===========================================================================
# 自检：指标与检查项
# ===========================================================================

func _analyze(images: Array, snap_on: bool, pal_arr: Array) -> Dictionary:
	var first: Image = images[0]
	var w := first.get_width()
	var h := first.get_height()
	var n := w * h
	var bytes: PackedByteArray = first.get_data()
	var pal_set := {}
	for c in pal_arr:
		var hx := str(c).to_lower()
		if hx.begins_with("#") and hx.length() == 7:
			pal_set[hx] = true
	var colors := {}
	var outside := 0
	var sum_l := 0.0
	var sum_l2 := 0.0
	var dark := 0
	var bright := 0
	var step := 1
	if bytes.size() >= n * 3:
		step = 3
	else:
		step = bytes.size() / maxi(1, n)
	for i in range(n):
		var r := bytes[i * step]
		var g := bytes[i * step + 1]
		var b := bytes[i * step + 2]
		var lum := (r * 0.2126 + g * 0.7152 + b * 0.0722) / 255.0
		sum_l += lum
		sum_l2 += lum * lum
		if lum < 0.05:
			dark += 1
		if lum > 0.88:
			bright += 1
		var key := (r << 16) | (g << 8) | b
		if not colors.has(key):
			colors[key] = true
			var hx2 := "#%02x%02x%02x" % [r, g, b]
			if snap_on and not pal_set.has(hx2):
				outside += 1
	var mean_l := sum_l / float(maxi(1, n))
	var var_l := maxf(0.0, sum_l2 / float(maxi(1, n)) - mean_l * mean_l)
	var std_l := sqrt(var_l)
	var dark_ratio := float(dark) / float(maxi(1, n))
	var bright_ratio := float(bright) / float(maxi(1, n))
	var metrics: Dictionary = {
		"mean_luma": snappedf(mean_l, 0.001),
		"contrast": snappedf(std_l, 0.001),
		"unique_colors": colors.size(),
		"colors_outside_palette": outside,
		"dark_ratio": snappedf(dark_ratio, 0.001),
		"bright_ratio": snappedf(bright_ratio, 0.001),
		"size": [w, h]
	}
	var checks: Array = []
	checks.append({"id": "palette", "name": "色板吸附", "ok": (outside == 0 if snap_on else true), "detail": ("色板外颜色 0 个，全部吸附到 %d 色板" % pal_arr.size()) if snap_on else "未开启色板吸附（保留连续色）"})
	checks.append({"id": "richness", "name": "画面丰富度", "ok": colors.size() >= 4, "detail": "使用了 %d 种颜色" % colors.size()})
	checks.append({"id": "exposure", "name": "曝光合理", "ok": mean_l >= 0.10 and mean_l <= 0.78, "detail": "平均亮度 %.1f%%（建议 10%%–78%%）" % (mean_l * 100.0)})
	checks.append({"id": "contrast", "name": "明暗对比", "ok": std_l >= 0.055, "detail": "亮度标准差 %.3f（建议 ≥ 0.055）" % std_l})
	checks.append({"id": "highlights", "name": "高光不过曝", "ok": bright_ratio <= 0.28, "detail": "亮部占比 %.1f%%（建议 ≤ 28%%）" % (bright_ratio * 100.0)})
	checks.append({"id": "shadows", "name": "暗部不死黑", "ok": dark_ratio <= 0.42, "detail": "暗部占比 %.1f%%（建议 ≤ 42%%）" % (dark_ratio * 100.0)})
	if images.size() > 1:
		# 与其余每一帧比较，取最大差异（避免恰好半周期时与第 0 帧相同而误报无动态）
		var best_diff := 0
		var total_px := n
		for fi2 in range(1, images.size()):
			var other: Image = images[fi2]
			var ob: PackedByteArray = other.get_data()
			if ob.size() != bytes.size():
				continue
			var diff := 0
			for i in range(total_px):
				var o := i * step
				if bytes[o] != ob[o] or bytes[o + 1] != ob[o + 1] or bytes[o + 2] != ob[o + 2]:
					diff += 1
			if diff > best_diff:
				best_diff = diff
		var diff_ratio := float(best_diff) / float(maxi(1, total_px))
		metrics["motion_pixels"] = best_diff
		metrics["motion_ratio"] = snappedf(diff_ratio, 0.0001)
		checks.append({"id": "motion", "name": "循环有动态", "ok": best_diff > 0 and diff_ratio <= 0.9, "detail": "与其它帧最多有 %d 个像素变化（%.2f%%）" % [best_diff, diff_ratio * 100.0]})
	var all_ok := true
	var failed: Array = []
	for c in checks:
		if not bool(c.get("ok", false)):
			all_ok = false
			failed.append(str(c.get("name", "")))
	return {"metrics": metrics, "checks": checks, "verdict": ("pass" if all_ok else "fail"), "failed": failed}


static func checks_text(r: Dictionary) -> String:
	var lines: Array = []
	var m: Dictionary = r.get("metrics", {})
	lines.append("自检结果：%s%s" % ["通过" if str(r.get("verdict", "")) == "pass" else "未通过", ("（未过：" + "、".join(r.get("failed", [])) + "）") if not (r.get("failed", []) as Array).is_empty() else ""])
	for c in r.get("checks", []):
		lines.append("%s %s — %s" % ["[通过]" if bool(c.get("ok", false)) else "[未过]", str(c.get("name", "")), str(c.get("detail", ""))])
	lines.append("指标：平均亮度 %.1f%%，对比度 %.3f，颜色 %d 种，色板外 %d%s" % [
		float(m.get("mean_luma", 0.0)) * 100.0, float(m.get("contrast", 0.0)), int(m.get("unique_colors", 0)), int(m.get("colors_outside_palette", 0)),
		("，动态像素 %.2f%%" % (float(m.get("motion_ratio", 0.0)) * 100.0)) if m.has("motion_ratio") else ""])
	return "\n".join(lines)

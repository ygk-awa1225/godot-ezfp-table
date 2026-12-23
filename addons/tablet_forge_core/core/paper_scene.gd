# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或素材。
# =============================================================================
extends RefCounted
## 纸艺立体书场景渲染器（papercraft 风格）：印刷卡纸剪片从地面折痕立起，
## 带纸边厚度/受光边、同色系柔和分层投影、俯视微距暗角与纸纹颗粒；支持循环帧。
## 数据在 res://.tablet_forge/paper_scene.json。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

signal changed

const DEFAULT_SIZE := Vector2i(400, 225)
const MIN_W := 120
const MAX_W := 960
const MAX_H := 540
const MIN_H := 80
const MAX_PIECES := 96
const MAX_FRAMES := 16
const DATA_NAME := "paper_scene.json"
const KINDS := ["card", "house", "tree", "pine", "hill", "cloud", "fence", "tower", "bush", "sun"]
const PRINTS := ["none", "dots", "lines"]
const LOOP_MODES := ["sway", "rise"]
const MAX_IMAGE_PIXELS := 960 * 540

var project_root: String = ""
var path: String = ""
var scene: Dictionary = {}
var last_error: String = ""
var _last_shadow_ratio: float = 0.0
var _last_pieces_visible: int = 0


class Ctx:
	var w: int = 0
	var h: int = 0
	var px: PackedColorArray
	var shadow: PackedFloat32Array

	func _init(p_w: int, p_h: int) -> void:
		w = p_w
		h = p_h
		var n: int = p_w * p_h
		px.resize(n)
		px.fill(Color(0, 0, 0, 1))
		shadow.resize(n)
		shadow.fill(0.0)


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
		return {"ok": false, "error": "保存纸艺场景失败"}
	return {"ok": true, "scene": scene.duplicate(true)}


## 顶层局部合并：name / size / seed / horizon / sky / ground / light（嵌套合并）/ loop / pieces
func patch_scene(patch: Dictionary) -> Dictionary:
	var merged := get_scene()
	for k in patch.keys():
		var key := str(k)
		if key == "sky" or key == "ground" or key == "light" or key == "loop":
			var cur: Dictionary = merged.get(key, {})
			var nxt = patch.get(key, {})
			if typeof(nxt) == TYPE_DICTIONARY:
				for kk in (nxt as Dictionary).keys():
					cur[str(kk)] = nxt[kk]
				merged[key] = cur
		elif key in ["name", "size", "seed", "horizon", "pieces"]:
			merged[key] = patch[k]
	return set_scene_data(merged)


func set_light(patch: Dictionary) -> Dictionary:
	return patch_scene({"light": patch})


func set_loop(patch: Dictionary) -> Dictionary:
	return patch_scene({"loop": patch})


func set_size(w: int, h: int) -> Dictionary:
	return patch_scene({"size": [clampi(w, MIN_W, MAX_W), clampi(h, MIN_H, MAX_H)]})


func add_piece(spec: Dictionary) -> Dictionary:
	var merged := get_scene()
	var pieces: Array = merged.get("pieces", [])
	if pieces.size() >= MAX_PIECES:
		return {"ok": false, "error": "纸片数量已达上限 %d" % MAX_PIECES}
	var item: Dictionary = _sanitize_piece(spec, merged)
	pieces.append(item)
	merged["pieces"] = pieces
	var r: Dictionary = set_scene_data(merged)
	if not bool(r.get("ok", false)):
		return r
	return {"ok": true, "index": pieces.size() - 1, "piece": item}


func update_piece(index: int, patch: Dictionary) -> Dictionary:
	var merged := get_scene()
	var pieces: Array = merged.get("pieces", [])
	if index < 0 or index >= pieces.size():
		return {"ok": false, "error": "纸片下标越界：%d（共 %d 个）" % [index, pieces.size()]}
	var cur: Dictionary = pieces[index]
	for k in patch.keys():
		cur[str(k)] = patch[k]
	cur = _sanitize_piece(cur, merged)
	pieces[index] = cur
	merged["pieces"] = pieces
	var r: Dictionary = set_scene_data(merged)
	if not bool(r.get("ok", false)):
		return r
	return {"ok": true, "index": index, "piece": cur}


func remove_piece(index: int) -> Dictionary:
	var merged := get_scene()
	var pieces: Array = merged.get("pieces", [])
	if index < 0 or index >= pieces.size():
		return {"ok": false, "error": "纸片下标越界：%d（共 %d 个）" % [index, pieces.size()]}
	pieces.remove_at(index)
	merged["pieces"] = pieces
	return set_scene_data(merged)


func clear_pieces() -> Dictionary:
	var merged := get_scene()
	merged["pieces"] = []
	return set_scene_data(merged)


func reset_demo() -> Dictionary:
	scene = _sanitize_scene(_demo_scene())
	if not save_data():
		return {"ok": false, "error": "保存示例场景失败"}
	return {"ok": true, "scene": scene.duplicate(true)}


static func _sanitize_hex(raw, fallback: String = "#d8654f") -> String:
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


static func _num(raw, fallback: float) -> float:
	if typeof(raw) == TYPE_INT or typeof(raw) == TYPE_FLOAT:
		return float(raw)
	if typeof(raw) == TYPE_STRING and (raw as String).is_valid_float():
		return (raw as String).to_float()
	return fallback


static func _vec2(raw, fallback: Vector2) -> Vector2:
	if typeof(raw) == TYPE_ARRAY:
		var a: Array = raw
		if a.size() >= 2:
			return Vector2(_num(a[0], fallback.x), _num(a[1], fallback.y))
	return fallback


func _sanitize_piece(src, sc: Dictionary) -> Dictionary:
	var d: Dictionary = src if typeof(src) == TYPE_DICTIONARY else {}
	var size_w: int = int((sc.get("size", [DEFAULT_SIZE.x, DEFAULT_SIZE.y]) as Array)[0])
	var size_h: int = int((sc.get("size", [DEFAULT_SIZE.x, DEFAULT_SIZE.y]) as Array)[1])
	var kind := str(d.get("kind", "card")).to_lower()
	if not KINDS.has(kind):
		kind = "card"
	var w := clampf(_num(d.get("w", 64.0), 64.0), 6.0, float(size_w) * 0.9)
	var h := clampf(_num(d.get("h", 56.0), 56.0), 6.0, float(size_h) * 0.9)
	var out := {
		"name": str(d.get("name", "")).substr(0, 24),
		"kind": kind,
		"x": clampf(_num(d.get("x", float(size_w) * 0.5), float(size_w) * 0.5), -64.0, float(size_w) + 64.0),
		"y": clampf(_num(d.get("y", float(size_h) * 0.72), float(size_h) * 0.72), 0.0, float(size_h) + 48.0),
		"w": w,
		"h": h,
		"depth": clampf(_num(d.get("depth", 0.5), 0.5), 0.0, 1.0),
		"fold": clampf(_num(d.get("fold", 1.0), 1.0), 0.0, 1.0),
		"sway": clampf(_num(d.get("sway", 0.0), 0.0), 0.0, 1.0),
		"delay": clampf(_num(d.get("delay", 0.0), 0.0), 0.0, 1.0),
		"color": _sanitize_hex(d.get("color", "#d8654f"), "#d8654f"),
		"accent": _sanitize_hex(d.get("accent", "#8c3b2e"), "#8c3b2e"),
		"second": _sanitize_hex(d.get("second", "#f2e4c8"), "#f2e4c8"),
		"window": _sanitize_hex(d.get("window", "#ffd98a"), "#ffd98a"),
	}
	return out


func _sanitize_scene(src: Dictionary) -> Dictionary:
	var size_v := _vec2(src.get("size", [DEFAULT_SIZE.x, DEFAULT_SIZE.y]), Vector2(DEFAULT_SIZE.x, DEFAULT_SIZE.y))
	var w := clampi(int(round(size_v.x)), MIN_W, MAX_W)
	var h := clampi(int(round(size_v.y)), MIN_H, MAX_H)
	var base := _demo_scene()
	var sky_in: Dictionary = src.get("sky", {}) if typeof(src.get("sky")) == TYPE_DICTIONARY else {}
	var sky_def: Dictionary = base["sky"]
	var ground_in: Dictionary = src.get("ground", {}) if typeof(src.get("ground")) == TYPE_DICTIONARY else {}
	var ground_def: Dictionary = base["ground"]
	var light_in: Dictionary = src.get("light", {}) if typeof(src.get("light")) == TYPE_DICTIONARY else {}
	var light_def: Dictionary = base["light"]
	var loop_in: Dictionary = src.get("loop", {}) if typeof(src.get("loop")) == TYPE_DICTIONARY else {}
	var loop_def: Dictionary = base["loop"]
	var print_kind := str(ground_in.get("print", ground_def["print"])).to_lower()
	if not PRINTS.has(print_kind):
		print_kind = "dots"
	var mode := str(loop_in.get("mode", loop_def["mode"])).to_lower()
	if not LOOP_MODES.has(mode):
		mode = "sway"
	var out := {
		"name": str(src.get("name", base["name"])).substr(0, 32),
		"size": [w, h],
		"seed": clampi(int(_num(src.get("seed", base["seed"]), float(base["seed"]))), 0, 99999),
		"horizon": clampf(_num(src.get("horizon", base["horizon"]), float(base["horizon"])), 0.35, 0.85),
		"sky": {
			"top": _sanitize_hex(sky_in.get("top", sky_def["top"]), str(sky_def["top"])),
			"bottom": _sanitize_hex(sky_in.get("bottom", sky_def["bottom"]), str(sky_def["bottom"])),
			"haze": _sanitize_hex(sky_in.get("haze", sky_def["haze"]), str(sky_def["haze"])),
		},
		"ground": {
			"color": _sanitize_hex(ground_in.get("color", ground_def["color"]), str(ground_def["color"])),
			"print": print_kind,
			"ink": _sanitize_hex(ground_in.get("ink", ground_def["ink"]), str(ground_def["ink"])),
			"shadow": _sanitize_hex(ground_in.get("shadow", ground_def["shadow"]), str(ground_def["shadow"])),
		},
		"light": {
			"azimuth": fposmod(_num(light_in.get("azimuth", light_def["azimuth"]), float(light_def["azimuth"])), 360.0),
			"elevation": clampf(_num(light_in.get("elevation", light_def["elevation"]), float(light_def["elevation"])), 8.0, 88.0),
			"intensity": clampf(_num(light_in.get("intensity", light_def["intensity"]), float(light_def["intensity"])), 0.2, 1.8),
		},
		"loop": {
			"frames": clampi(int(_num(loop_in.get("frames", loop_def["frames"]), float(loop_def["frames"]))), 1, MAX_FRAMES),
			"fps": clampi(int(_num(loop_in.get("fps", loop_def["fps"]), float(loop_def["fps"]))), 1, 24),
			"mode": mode,
		},
	}
	var pieces: Array = []
	var raw_pieces = src.get("pieces", [])
	if typeof(raw_pieces) == TYPE_ARRAY:
		for p in raw_pieces:
			if pieces.size() >= MAX_PIECES:
				break
			if typeof(p) != TYPE_DICTIONARY:
				continue
			pieces.append(_sanitize_piece(p, out))
	out["pieces"] = pieces
	return out


func _demo_scene() -> Dictionary:
	var pieces := [
		# 远景：太阳、云、山
		{"name": "太阳", "kind": "sun", "x": 336, "y": 96, "w": 46, "h": 46, "depth": 0.08, "color": "#f6d58a", "accent": "#e8b96b", "second": "#f9e6b4", "window": "#fff3c9"},
		{"name": "云左", "kind": "cloud", "x": 96, "y": 82, "w": 72, "h": 30, "depth": 0.12, "color": "#fbf3e2", "accent": "#e7d9bd", "second": "#f3e6cd", "sway": 0.35, "delay": 0.1},
		{"name": "云右", "kind": "cloud", "x": 386, "y": 62, "w": 58, "h": 24, "depth": 0.1, "color": "#fbf3e2", "accent": "#e7d9bd", "second": "#f3e6cd", "sway": 0.4, "delay": 0.55},
		{"name": "远山1", "kind": "hill", "x": 110, "y": 150, "w": 250, "h": 64, "depth": 0.16, "color": "#9fb38d", "accent": "#839a74", "second": "#b3c49f"},
		{"name": "远山2", "kind": "hill", "x": 330, "y": 152, "w": 240, "h": 54, "depth": 0.18, "color": "#b0bf94", "accent": "#95a67c", "second": "#c2cda4"},
		{"name": "远山3", "kind": "hill", "x": 222, "y": 146, "w": 180, "h": 42, "depth": 0.2, "color": "#c2c9a2", "accent": "#aab389", "second": "#cfd4ae"},
		# 中景：松树、房子
		{"name": "左松1", "kind": "pine", "x": 92, "y": 190, "w": 34, "h": 58, "depth": 0.34, "color": "#6f8f63", "accent": "#7a5a3f", "second": "#8fae7d", "sway": 0.35, "delay": 0.2},
		{"name": "左松2", "kind": "pine", "x": 62, "y": 196, "w": 28, "h": 46, "depth": 0.38, "color": "#7ba06c", "accent": "#7a5a3f", "second": "#9bbb88", "sway": 0.3, "delay": 0.5},
		{"name": "主屋", "kind": "house", "x": 200, "y": 196, "w": 78, "h": 66, "depth": 0.46, "color": "#d06a52", "accent": "#8f3f31", "second": "#f4e6ca", "window": "#ffd98a"},
		{"name": "副屋", "kind": "house", "x": 286, "y": 190, "w": 58, "h": 50, "depth": 0.42, "color": "#c98a55", "accent": "#8a5632", "second": "#f1e2c4", "window": "#ffe0a0"},
		{"name": "钟塔", "kind": "tower", "x": 344, "y": 184, "w": 34, "h": 74, "depth": 0.4, "color": "#d8c7a4", "accent": "#9a6b4f", "second": "#efe2c4", "window": "#ffd98a"},
		{"name": "右松1", "kind": "pine", "x": 392, "y": 198, "w": 32, "h": 54, "depth": 0.36, "color": "#64845a", "accent": "#7a5a3f", "second": "#86a675", "sway": 0.32, "delay": 0.75},
		# 近景：树、灌木、栅栏
		{"name": "近树1", "kind": "tree", "x": 42, "y": 222, "w": 54, "h": 74, "depth": 0.82, "color": "#7f9c5f", "accent": "#6b4a35", "second": "#9cb879", "sway": 0.45, "delay": 0.05},
		{"name": "近树2", "kind": "tree", "x": 376, "y": 224, "w": 58, "h": 80, "depth": 0.86, "color": "#729359", "accent": "#664631", "second": "#90ad70", "sway": 0.5, "delay": 0.4},
		{"name": "灌木1", "kind": "bush", "x": 120, "y": 216, "w": 42, "h": 26, "depth": 0.72, "color": "#82a263", "accent": "#638250", "second": "#9dbb7c"},
		{"name": "灌木2", "kind": "bush", "x": 292, "y": 218, "w": 44, "h": 26, "depth": 0.76, "color": "#78995d", "accent": "#5c7a4a", "second": "#93b074"},
		{"name": "左栅栏", "kind": "fence", "x": 158, "y": 210, "w": 64, "h": 22, "depth": 0.9, "color": "#c9a271", "accent": "#a37c52", "second": "#e0c194"},
		{"name": "右栅栏", "kind": "fence", "x": 258, "y": 212, "w": 68, "h": 22, "depth": 0.92, "color": "#c39c6b", "accent": "#9b764e", "second": "#dcbb8d"},
	]
	return {
		"name": "纸艺黄昏村庄",
		"size": [400, 225],
		"seed": 11,
		"horizon": 0.66,
		"sky": {"top": "#f8ead0", "bottom": "#efd3aa", "haze": "#f4dfbd"},
		"ground": {"color": "#e7d3ad", "print": "dots", "ink": "#cfb78d", "shadow": "#b39a75"},
		"light": {"azimuth": 142.0, "elevation": 44.0, "intensity": 1.0},
		"loop": {"frames": 4, "fps": 8, "mode": "sway"},
		"pieces": pieces,
	}


func summary_text() -> String:
	ensure_default(false)
	if scene.is_empty():
		return "（空场景）"
	var sz: Array = scene.get("size", [0, 0])
	var lp: Dictionary = scene.get("loop", {})
	return "%s · %d×%d · %d 片纸艺 · %d 帧 @ %d fps（%s）" % [str(scene.get("name", "")), int(sz[0]), int(sz[1]), (scene.get("pieces", []) as Array).size(), int(lp.get("frames", 1)), int(lp.get("fps", 8)), str(lp.get("mode", "sway"))]


func structure_text() -> String:
	ensure_default(false)
	if scene.is_empty():
		return "（空场景）"
	var lines: Array = []
	var sky: Dictionary = scene.get("sky", {})
	var gd: Dictionary = scene.get("ground", {})
	var lt: Dictionary = scene.get("light", {})
	lines.append("场景：%s" % summary_text())
	lines.append("天空：上 %s → 下 %s，雾带 %s；地面：%s，印纹 %s（%s），投影色 %s；地平线 %.2f" % [str(sky.get("top", "")), str(sky.get("bottom", "")), str(sky.get("haze", "")), str(gd.get("color", "")), str(gd.get("print", "")), str(gd.get("ink", "")), str(gd.get("shadow", "")), float(scene.get("horizon", 0.66))])
	lines.append("光照：方位 %d°（0=右，90=上，180=左）、高度 %d°、强度 %.2f" % [int(lt.get("azimuth", 0)), int(lt.get("elevation", 0)), float(lt.get("intensity", 1.0))])
	var pieces: Array = scene.get("pieces", [])
	for i in range(pieces.size()):
		var p: Dictionary = pieces[i]
		lines.append("  P%d「%s」%s x=%d y=%d w=%d h=%d depth=%.2f fold=%.2f sway=%.2f delay=%.2f color=%s accent=%s second=%s window=%s" % [
			i, str(p.get("name", "")), str(p.get("kind", "")), int(round(float(p.get("x", 0.0)))), int(round(float(p.get("y", 0.0)))),
			int(round(float(p.get("w", 0.0)))), int(round(float(p.get("h", 0.0)))), float(p.get("depth", 0.5)), float(p.get("fold", 1.0)),
			float(p.get("sway", 0.0)), float(p.get("delay", 0.0)), str(p.get("color", "")), str(p.get("accent", "")), str(p.get("second", "")), str(p.get("window", ""))])
	return "\n".join(lines)


# ===========================================================================
# 渲染入口 / 自检 / 导出
# ===========================================================================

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
	var analysis := _analyze(images)
	analysis["ok"] = true
	analysis["images"] = images
	analysis["size"] = (scene.get("size", [0, 0]) as Array).duplicate()
	analysis["frames"] = total
	analysis["fps"] = int(lp.get("fps", 8))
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
		target = "res://paper_scenes/%s.png" % _safe_name(str(scene.get("name", "scene")))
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
		var w: int = int((scene.get("size", [400, 225]) as Array)[0])
		var h: int = int((scene.get("size", [400, 225]) as Array)[1])
		var cols: int = mini(frame_count, 8)
		var rows: int = int(ceil(float(frame_count) / float(cols)))
		out_img = Image.create(w * cols, h * rows, false, Image.FORMAT_RGBA8)
		out_img.fill(Color(0, 0, 0, 1))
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


func _render_frame(fi: int, total: int) -> Image:
	var sz: Array = scene.get("size", [DEFAULT_SIZE.x, DEFAULT_SIZE.y])
	var w: int = int(sz[0])
	var h: int = int(sz[1])
	var ctx := Ctx.new(w, h)
	_draw_background(ctx)
	var pieces: Array = scene.get("pieces", [])
	var order: Array = []
	for i in range(pieces.size()):
		order.append(i)
	# 远 → 近（depth 小先画）
	order.sort_custom(func(a, b): return float((pieces[a] as Dictionary).get("depth", 0.5)) < float((pieces[b] as Dictionary).get("depth", 0.5)))
	# 1) 先累计所有纸片的柔光投影（落在印刷地面/远处上）
	var shadow_count := 0
	for i in order:
		var p: Dictionary = pieces[i]
		var f: float = _piece_fold(p, fi, total)
		if _add_piece_shadow(ctx, p, f):
			shadow_count += 1
	_blur_shadow(ctx, 3)
	_apply_shadow(ctx)
	# 2) 逐片画立体卡纸
	_last_pieces_visible = 0
	for i in order:
		var p: Dictionary = pieces[i]
		_draw_piece(ctx, p, fi, total)
	_last_shadow_ratio = 0.0
	if shadow_count > 0:
		var ns := 0
		for v in ctx.shadow:
			if v > 0.05:
				ns += 1
		_last_shadow_ratio = float(ns) / float(maxi(1, w * h))
	_finish(ctx)
	var bytes := PackedByteArray()
	bytes.resize(w * h * 4)
	var k := 0
	for y in range(h):
		for x in range(w):
			var c: Color = ctx.px[y * w + x]
			bytes[k] = int(clampf(c.r, 0.0, 1.0) * 255.0 + 0.5)
			bytes[k + 1] = int(clampf(c.g, 0.0, 1.0) * 255.0 + 0.5)
			bytes[k + 2] = int(clampf(c.b, 0.0, 1.0) * 255.0 + 0.5)
			bytes[k + 3] = 255
			k += 4
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, bytes)


func _piece_fold(p: Dictionary, fi: int, total: int) -> float:
	var f: float = clampf(float(p.get("fold", 1.0)), 0.0, 1.0)
	var lp: Dictionary = scene.get("loop", {})
	var mode := str(lp.get("mode", "sway"))
	if total <= 1:
		return f
	var phase := float(p.get("delay", 0.0))
	var sway_amt := float(p.get("sway", 0.0))
	if mode == "rise":
		var t := float(fi) / float(maxi(1, total - 1))
		var tt := clampf(t * 1.45 + 0.1 - phase * 0.45, 0.0, 1.0)
		f = _ease_out_back(tt) * f
	else:
		if sway_amt > 0.001:
			f = clampf(f + sin(TAU * (float(fi) / float(total) + phase)) * 0.012 * sway_amt, 0.0, 1.0)
	return f


func _piece_shear(p: Dictionary, fi: int, total: int) -> float:
	var lp: Dictionary = scene.get("loop", {})
	if total <= 1 or str(lp.get("mode", "sway")) != "sway":
		return 0.0
	var sway_amt := float(p.get("sway", 0.0))
	if sway_amt <= 0.001:
		return 0.0
	var phase := float(p.get("delay", 0.0))
	return sin(TAU * (float(fi) / float(total) + phase)) * sway_amt * 0.16


static func _ease_out_back(t: float) -> float:
	var c1 := 1.70158
	var c3 := c1 + 1.0
	var x := clampf(t, 0.0, 1.0) - 1.0
	return 1.0 + c3 * x * x * x + c1 * x * x


# ===========================================================================
# 背景：天空渐变 + 雾带 + 印刷地面 + 底纹
# ===========================================================================

func _draw_background(ctx: Ctx) -> void:
	var w := ctx.w
	var h := ctx.h
	var sky: Dictionary = scene.get("sky", {})
	var gd: Dictionary = scene.get("ground", {})
	var sky_top := Color.html(str(sky.get("top", "#f8ead0")))
	var sky_bot := Color.html(str(sky.get("bottom", "#efd3aa")))
	var haze := Color.html(str(sky.get("haze", "#f4dfbd")))
	var ground_c := Color.html(str(gd.get("color", "#e7d3ad")))
	var horizon := clampf(float(scene.get("horizon", 0.66)), 0.35, 0.85)
	var hy := int(round(float(h) * horizon))
	var band := maxi(6, int(float(h) * 0.09))
	# 天空：三段渐变（顶 → 中 → 近地平线的暖光）
	for y in range(hy):
		var t := float(y) / float(maxi(1, hy - 1))
		var c: Color = sky_top.lerp(sky_bot, t)
		if y > hy - band:
			var hb := float(y - (hy - band)) / float(band)
			c = c.lerp(haze, hb * 0.75)
		var row := y * w
		for x in range(w):
			ctx.px[row + x] = c
	# 地面
	for y in range(hy, h):
		var row := y * w
		var g: Color = ground_c.lerp(haze, clampf(float(hy + band - y) / float(band), 0.0, 1.0) * 0.35)
		for x in range(w):
			ctx.px[row + x] = g
	# 地面印刷纹
	var print_kind := str(gd.get("print", "dots"))
	var ink := Color.html(str(gd.get("ink", "#cfb78d")))
	if print_kind == "dots":
		var step := maxi(7, int(round(float(w) / 46.0)))
		var gy := hy + step
		var row_i := 0
		while gy < h:
			var start_x := int(step * 0.5) if (row_i % 2) == 1 else 0
			var gx := start_x + step
			while gx < w:
				_ctx_blend(ctx, gx, gy, ink, 0.5)
				_ctx_blend(ctx, gx + 1, gy, ink, 0.35)
				_ctx_blend(ctx, gx, gy + 1, ink, 0.35)
				gx += step
			gy += step
			row_i += 1
	elif print_kind == "lines":
		var step2 := maxi(9, int(round(float(w) / 34.0)))
		var d := -h
		while d < w:
			var yy := hy + 2
			while yy < h:
				var xx := d + int(float(yy - hy) * 0.55)
				_ctx_blend(ctx, xx, yy, ink, 0.32)
				yy += 1
			d += step2
	# 地平线纸边：一条浅浅的折叠亮/暗线
	for x in range(w):
		_ctx_blend(ctx, x, hy - 1, Color.html("#ffffff"), 0.16)
		_ctx_blend(ctx, x, hy, ink, 0.4)


# ===========================================================================
# 投影：由光方位/高度 + 折起高度决定方向与长度，柔化后按投影色叠到画面
# ===========================================================================

func _add_piece_shadow(ctx: Ctx, p: Dictionary, f: float) -> bool:
	if f <= 0.02:
		return false
	var h_px := float(p.get("h", 40.0)) * f
	if h_px < 2.0:
		return false
	var lt: Dictionary = scene.get("light", {})
	var az := deg_to_rad(float(lt.get("azimuth", 140.0)))
	var elev := deg_to_rad(clampf(float(lt.get("elevation", 44.0)), 8.0, 88.0))
	var inten := clampf(float(lt.get("intensity", 1.0)), 0.2, 1.8)
	var len_scale := (0.55 + 0.45 * float(lt.get("intensity", 1.0)) / 1.8)
	var dx := -cos(az) * h_px * 1.0 * inten * (0.6 + 0.4 * (1.0 - sin(elev)))
	var dy := h_px * 0.38 * (0.5 + 0.5 * absf(sin(az))) * inten
	var x := float(p.get("x", 0.0))
	var y := float(p.get("y", 0.0))
	var half_w := float(p.get("w", 40.0)) * 0.5
	var strength := clampf(0.5 + 0.2 * f, 0.15, 0.8) * clampf(len_scale, 0.5, 1.4)
	var quad := PackedVector2Array([
		Vector2(x - half_w, y),
		Vector2(x + half_w, y),
		Vector2(x + half_w + dx, y + dy),
		Vector2(x - half_w + dx, y + dy),
	])
	_ctx_add_shadow_poly(ctx, quad, strength)
	# 接触阴影（铰链处的小椭圆）
	_ctx_add_shadow_poly(ctx, _ngon_xy(x, y + 1.0, half_w * 1.03, maxf(2.0, half_w * 0.16), 14), strength * 0.8)
	# 纸片背面投到自身附近的暗部（让立起的卡纸底部压地）
	_ctx_add_shadow_poly(ctx, _ngon_xy(x, y, half_w * 0.96, 2.4, 12), strength * 0.6)
	return true


func _ctx_add_shadow_poly(ctx: Ctx, pts: PackedVector2Array, strength: float) -> void:
	if pts.size() < 3 or strength <= 0.0:
		return
	var w := ctx.w
	var h := ctx.h
	var min_y := 1e9
	var max_y := -1e9
	for p in pts:
		min_y = minf(min_y, p.y)
		max_y = maxf(max_y, p.y)
	var y0 := maxi(0, int(floor(min_y)))
	var y1 := mini(h - 1, int(ceil(max_y)))
	var xs: Array = []
	var n := pts.size()
	for y in range(y0, y1 + 1):
		xs.clear()
		var sy := float(y) + 0.5
		for i in range(n):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[(i + 1) % n]
			if (a.y <= sy and b.y > sy) or (b.y <= sy and a.y > sy):
				var t := (sy - a.y) / (b.y - a.y)
				xs.append(a.x + t * (b.x - a.x))
		xs.sort()
		var j := 0
		while j + 1 < xs.size():
			var xa := maxi(0, int(ceil(xs[j] - 0.5)))
			var xb := mini(w - 1, int(floor(xs[j + 1] - 0.5)))
			var row := y * w
			for x in range(xa, xb + 1):
				var idx := row + x
				# 投影中心重、外缘轻：按横向到中心距离衰减
				var cur: float = ctx.shadow[idx]
				if strength > cur:
					ctx.shadow[idx] = strength
			j += 2


func _blur_shadow(ctx: Ctx, radius: int) -> void:
	var w := ctx.w
	var h := ctx.h
	var r := maxi(1, radius)
	var norm := 1.0 / float(r * 2 + 1)
	var tmp: PackedFloat32Array = ctx.shadow.duplicate()
	# 横向
	for y in range(h):
		var row := y * w
		for x in range(w):
			var s := 0.0
			for k in range(-r, r + 1):
				s += tmp[row + clampi(x + k, 0, w - 1)]
			ctx.shadow[row + x] = s * norm
	# 纵向
	tmp = ctx.shadow.duplicate()
	for y in range(h):
		var row := y * w
		for x in range(w):
			var s2 := 0.0
			for k in range(-r, r + 1):
				s2 += tmp[clampi(y + k, 0, h - 1) * w + x]
			ctx.shadow[row + x] = s2 * norm


func _apply_shadow(ctx: Ctx) -> void:
	var gd: Dictionary = scene.get("ground", {})
	var sc := Color.html(str(gd.get("shadow", "#b39a75")))
	# 用投影色构造乘性系数：阴影越强越偏投影色、越暗
	var tr := clampf(0.42 + sc.r * 0.42, 0.2, 0.9)
	var tg := clampf(0.38 + sc.g * 0.42, 0.2, 0.9)
	var tb := clampf(0.34 + sc.b * 0.42, 0.2, 0.9)
	var n := ctx.w * ctx.h
	for i in range(n):
		var a: float = ctx.shadow[i]
		if a <= 0.004:
			continue
		a = clampf(a * 1.45, 0.0, 0.8)
		var c: Color = ctx.px[i]
		ctx.px[i] = Color(c.r * lerpf(1.0, tr, a), c.g * lerpf(1.0, tg, a), c.b * lerpf(1.0, tb, a), 1.0)


# ===========================================================================
# 纸片：按种类生成归一化多边形（u∈[-0.5,0.5] 为宽，v∈[0,1] 为离铰链高度）
# ===========================================================================

func _piece_shapes(kind: String) -> Array:
	match kind:
		"house":
			return [
				{"pts": _rect_uv(-0.4, 0.02, 0.4, 0.6), "role": "base"},
				{"pts": _rect_uv(0.2, 0.72, 0.3, 0.93), "role": "second"},
				{"pts": _tri_uv(-0.52, 0.6, 0.0, 0.99, 0.52, 0.6), "role": "accent"},
				{"pts": _rect_uv(-0.1, 0.02, 0.08, 0.32), "role": "dark"},
				{"pts": _rect_uv(0.14, 0.34, 0.3, 0.5), "role": "window"},
			]
		"tree":
			return [
				{"pts": _rect_uv(-0.08, 0.02, 0.08, 0.46), "role": "accent"},
				{"pts": _ngon_uv(0.0, 0.66, 0.36, 0.34, 14), "role": "base"},
				{"pts": _ngon_uv(-0.1, 0.78, 0.22, 0.2, 12), "role": "second"},
			]
		"pine":
			return [
				{"pts": _rect_uv(-0.07, 0.02, 0.07, 0.3), "role": "accent"},
				{"pts": _tri_uv(-0.36, 0.26, 0.0, 0.5, 0.36, 0.26), "role": "base"},
				{"pts": _tri_uv(-0.3, 0.5, 0.0, 0.78, 0.3, 0.5), "role": "base"},
				{"pts": _tri_uv(-0.24, 0.72, 0.0, 0.99, 0.24, 0.72), "role": "base"},
				{"pts": _tri_uv(-0.08, 0.74, 0.0, 0.9, 0.08, 0.74), "role": "second"},
			]
		"hill":
			return [
				{"pts": _ngon_uv(0.0, 0.0, 0.72, 0.5, 20), "role": "base"},
				{"pts": _ngon_uv(0.22, 0.0, 0.4, 0.3, 16), "role": "second"},
			]
		"cloud":
			return [
				{"pts": _ngon_uv(0.0, 0.55, 0.3, 0.23, 14), "role": "base"},
				{"pts": _ngon_uv(-0.28, 0.44, 0.22, 0.19, 12), "role": "second"},
				{"pts": _ngon_uv(0.27, 0.46, 0.24, 0.17, 12), "role": "base"},
			]
		"fence":
			return [
				{"pts": _rect_uv(-0.48, 0.04, -0.38, 0.62), "role": "accent"},
				{"pts": _rect_uv(-0.16, 0.04, -0.06, 0.62), "role": "accent"},
				{"pts": _rect_uv(0.08, 0.04, 0.18, 0.62), "role": "accent"},
				{"pts": _rect_uv(0.34, 0.04, 0.44, 0.62), "role": "accent"},
				{"pts": _rect_uv(-0.5, 0.24, 0.5, 0.34), "role": "base"},
				{"pts": _rect_uv(-0.5, 0.46, 0.5, 0.56), "role": "base"},
			]
		"tower":
			return [
				{"pts": _rect_uv(-0.24, 0.02, 0.24, 0.72), "role": "base"},
				{"pts": _tri_uv(-0.36, 0.72, 0.0, 0.99, 0.36, 0.72), "role": "accent"},
				{"pts": _rect_uv(-0.07, 0.4, 0.07, 0.56), "role": "window"},
				{"pts": _rect_uv(-0.07, 0.14, 0.07, 0.3), "role": "window"},
			]
		"bush":
			return [
				{"pts": _ngon_uv(0.0, 0.32, 0.46, 0.36, 16), "role": "base"},
				{"pts": _ngon_uv(-0.16, 0.4, 0.26, 0.26, 12), "role": "second"},
			]
		"sun":
			return [
				{"pts": _ngon_uv(0.0, 0.52, 0.44, 0.44, 22), "role": "base"},
				{"pts": _ngon_uv(0.0, 0.52, 0.28, 0.28, 18), "role": "window"},
			]
		_:
			# card
			return [
				{"pts": _rect_uv(-0.42, 0.05, 0.42, 0.95), "role": "base"},
				{"pts": _rect_uv(-0.42, 0.84, 0.42, 0.95), "role": "accent"},
				{"pts": _ngon_uv(0.0, 0.48, 0.16, 0.14, 10), "role": "window"},
			]


static func _rect_uv(u0: float, v0: float, u1: float, v1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)])


static func _tri_uv(u0: float, v0: float, u1: float, v1: float, u2: float, v2: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(u0, v0), Vector2(u1, v1), Vector2(u2, v2)])


static func _ngon_uv(cx: float, cy: float, rx: float, ry: float, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var cnt: int = maxi(3, n)
	for i in range(cnt):
		var a := TAU * float(i) / float(cnt)
		pts.append(Vector2(cx + cos(a) * rx, cy + sin(a) * ry))
	return pts


static func _ngon_xy(cx: float, cy: float, rx: float, ry: float, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var cnt: int = maxi(3, n)
	for i in range(cnt):
		var a := TAU * float(i) / float(cnt)
		pts.append(Vector2(cx + cos(a) * rx, cy + sin(a) * ry))
	return pts


func _role_color(p: Dictionary, role: String, shade: float) -> Color:
	var c: Color
	match role:
		"accent":
			c = Color.html(str(p.get("accent", "#8c3b2e")))
		"second":
			c = Color.html(str(p.get("second", "#f2e4c8")))
		"window":
			c = Color.html(str(p.get("window", "#ffd98a")))
		"dark":
			c = Color.html(str(p.get("accent", "#8c3b2e"))).darkened(0.38)
		_:
			c = Color.html(str(p.get("color", "#d8654f")))
	var k := clampf(shade, 0.55, 1.25)
	return Color(clampf(c.r * k, 0.0, 1.0), clampf(c.g * k, 0.0, 1.0), clampf(c.b * k, 0.0, 1.0), 1.0)


func _draw_piece(ctx: Ctx, p: Dictionary, fi: int, total: int) -> void:
	var f: float = _piece_fold(p, fi, total)
	if f <= 0.015:
		return
	var pw: float = float(p.get("w", 40.0))
	var ph: float = float(p.get("h", 40.0)) * f
	var px0: float = float(p.get("x", 0.0))
	var py0: float = float(p.get("y", 0.0))
	if px0 + pw * 0.6 + 8.0 < 0.0 or px0 - pw * 0.6 - 8.0 > float(ctx.w):
		return
	if py0 - ph - 8.0 > float(ctx.h) or py0 + ph * 0.4 + 8.0 < 0.0:
		return
	_last_pieces_visible += 1
	var shear: float = _piece_shear(p, fi, total)
	var lt: Dictionary = scene.get("light", {})
	var az := deg_to_rad(float(lt.get("azimuth", 140.0)))
	var elev := clampf(float(lt.get("elevation", 44.0)), 8.0, 88.0)
	var inten := clampf(float(lt.get("intensity", 1.0)), 0.2, 1.8)
	var depth := float(p.get("depth", 0.5))
	# 受光程度：光越强、越高越亮；远层略偏雾色
	var shade := clampf(0.76 + 0.2 * inten * (0.55 + 0.45 * sin(deg_to_rad(elev))), 0.6, 1.18)
	shade *= lerpf(0.9, 1.02, depth)
	var azimuth_side := cos(az)  # >0 光从右侧来
	shade *= 1.0 + 0.045 * azimuth_side
	var shapes: Array = _piece_shapes(str(p.get("kind", "card")))
	# 角色绘制顺序：暗部底座先、窗最后
	var order: Array = []
	for i in range(shapes.size()):
		order.append(i)
	order.sort_custom(func(a, b):
		var ra := str((shapes[a] as Dictionary).get("role", "base"))
		var rb := str((shapes[b] as Dictionary).get("role", "base"))
		return _role_rank(ra) < _role_rank(rb))
	var base_col := _role_color(p, "base", shade)
	var edge_col: Color = base_col.darkened(0.55)
	edge_col = edge_col.lerp(Color(0.2, 0.14, 0.1), 0.3)
	var hi_col: Color = base_col.lightened(0.38)
	var edge_dy: float = clampf(ph * 0.035, 1.4, 3.0)
	# 先画纸边厚度（整体向下偏移）
	for i in order:
		var sh: Dictionary = shapes[i]
		var spts: PackedVector2Array = _transform_shape(sh["pts"], px0, py0, pw, ph, shear)
		_fill_poly(ctx, _offset_pts(spts, 0.6, edge_dy), edge_col, 1.0)
	# 再画受光浅边（向上偏移一点，露出顶边高光）
	for i in order:
		var sh2: Dictionary = shapes[i]
		var spts2: PackedVector2Array = _transform_shape(sh2["pts"], px0, py0, pw, ph, shear)
		_fill_poly(ctx, _offset_pts(spts2, -0.5, -1.0), hi_col, 0.55)
	# 主体填色
	for i in order:
		var sh3: Dictionary = shapes[i]
		var role := str(sh3.get("role", "base"))
		var col := _role_color(p, role, shade)
		if role == "window":
			# 发光窗：先一圈暖光
			var cpts: PackedVector2Array = _transform_shape(sh3["pts"], px0, py0, pw, ph, shear)
			var cen := _centroid(cpts)
			var rad := maxf(cpts[0].distance_to(cen), 2.0)
			_fill_poly(ctx, _ngon_xy(cen.x, cen.y, rad * 1.9, rad * 1.9, 14), col.lerp(Color.WHITE, 0.2), 0.13)
		var tpts: PackedVector2Array = _transform_shape(sh3["pts"], px0, py0, pw, ph, shear)
		_fill_poly(ctx, tpts, col, 1.0)
	# 远端薄雾：越靠后越融进环境色
	var sky: Dictionary = scene.get("sky", {})
	var haze_c := Color.html(str(sky.get("haze", "#f4dfbd")))
	var haze_a: float = clampf((1.0 - depth) * 0.16, 0.0, 0.16)
	if haze_a > 0.01:
		var shapes2: Array = _piece_shapes(str(p.get("kind", "card")))
		var sp0: PackedVector2Array = (shapes2[0] as Dictionary).get("pts", PackedVector2Array())
		var all_pts: PackedVector2Array = _transform_shape(sp0, px0, py0, pw, ph, shear)
		_fill_poly(ctx, all_pts, haze_c, haze_a * 0.6)


static func _role_rank(role: String) -> int:
	match role:
		"accent":
			return 1
		"second":
			return 2
		"base":
			return 3
		"window":
			return 5
		"dark":
			return 6
	return 4


func _transform_shape(pts: PackedVector2Array, px0: float, py0: float, pw: float, ph: float, shear: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(pts.size())
	for i in range(pts.size()):
		var p: Vector2 = pts[i]
		out[i] = Vector2(px0 + p.x * pw + shear * p.y * ph, py0 - p.y * ph)
	return out


static func _offset_pts(pts: PackedVector2Array, dx: float, dy: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(pts.size())
	for i in range(pts.size()):
		out[i] = Vector2(pts[i].x + dx, pts[i].y + dy)
	return out


static func _centroid(pts: PackedVector2Array) -> Vector2:
	if pts.is_empty():
		return Vector2.ZERO
	var s := Vector2.ZERO
	for p in pts:
		s += p
	return s / float(pts.size())


func _fill_poly(ctx: Ctx, pts: PackedVector2Array, c: Color, alpha: float) -> void:
	if pts.size() < 3 or alpha <= 0.0:
		return
	var w := ctx.w
	var h := ctx.h
	var min_y := 1e9
	var max_y := -1e9
	for p in pts:
		min_y = minf(min_y, p.y)
		max_y = maxf(max_y, p.y)
	var y0 := maxi(0, int(floor(min_y)))
	var y1 := mini(h - 1, int(ceil(max_y)))
	if y1 < y0:
		return
	var xs: Array = []
	var n := pts.size()
	var cr := clampf(c.r, 0.0, 1.0)
	var cg := clampf(c.g, 0.0, 1.0)
	var cb := clampf(c.b, 0.0, 1.0)
	var a := clampf(alpha, 0.0, 1.0)
	for y in range(y0, y1 + 1):
		xs.clear()
		var sy := float(y) + 0.5
		for i in range(n):
			var a2: Vector2 = pts[i]
			var b2: Vector2 = pts[(i + 1) % n]
			if (a2.y <= sy and b2.y > sy) or (b2.y <= sy and a2.y > sy):
				var t := (sy - a2.y) / (b2.y - a2.y)
				xs.append(a2.x + t * (b2.x - a2.x))
		xs.sort()
		var j := 0
		var row := y * w
		while j + 1 < xs.size():
			var xa := maxi(0, int(ceil(xs[j] - 0.5)))
			var xb := mini(w - 1, int(floor(xs[j + 1] - 0.5)))
			for x in range(xa, xb + 1):
				var idx := row + x
				var d: Color = ctx.px[idx]
				if a >= 0.999:
					ctx.px[idx] = Color(cr, cg, cb, 1.0)
				else:
					ctx.px[idx] = Color(lerpf(d.r, cr, a), lerpf(d.g, cg, a), lerpf(d.b, cb, a), 1.0)
			j += 2


func _ctx_blend(ctx: Ctx, x: int, y: int, c: Color, alpha: float) -> void:
	if x < 0 or y < 0 or x >= ctx.w or y >= ctx.h:
		return
	var idx := y * ctx.w + x
	var d: Color = ctx.px[idx]
	var a := clampf(alpha, 0.0, 1.0)
	ctx.px[idx] = Color(lerpf(d.r, c.r, a), lerpf(d.g, c.g, a), lerpf(d.b, c.b, a), 1.0)


# ===========================================================================
# 收尾：微距暗角 + 卡纸纤维颗粒
# ===========================================================================

func _finish(ctx: Ctx) -> void:
	var w := ctx.w
	var h := ctx.h
	var seed_v: int = int(scene.get("seed", 11))
	var inv_w := 1.0 / float(maxi(1, w))
	var inv_h := 1.0 / float(maxi(1, h))
	for y in range(h):
		var ny := (float(y) * inv_h - 0.5) * 2.0
		var row := y * w
		for x in range(w):
			var nx := (float(x) * inv_w - 0.5) * 2.0
			var vig := 1.0 - 0.15 * clampf((nx * nx + ny * ny) * 0.5, 0.0, 1.0)
			var g := (_hash01(x, y, seed_v) - 0.5) * 0.05
			var c: Color = ctx.px[row + x]
			ctx.px[row + x] = Color(
				clampf(c.r * vig + g, 0.0, 1.0),
				clampf(c.g * vig + g, 0.0, 1.0),
				clampf(c.b * vig + g, 0.0, 1.0),
				1.0)


static func _hash01(x: int, y: int, s: int) -> float:
	var n: int = (x * 374761393 + y * 668265263 + s * 1442695041) & 0x7fffffff
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff
	n = n ^ (n >> 16)
	return float(n & 0xffff) / 65535.0


# ===========================================================================
# 自检：丰富度 / 曝光 / 对比 / 高光 / 暗部 / 纸片与投影 / 循环动态
# ===========================================================================

func _analyze(images: Array) -> Dictionary:
	var checks: Array = []
	var failed: Array = []
	var lp: Dictionary = scene.get("loop", {})
	var base_idx := 0
	if str(lp.get("mode", "sway")) == "rise" and images.size() > 1:
		base_idx = images.size() - 1
	var img0: Image = images[base_idx]
	var w := img0.get_width()
	var h := img0.get_height()
	var bytes: PackedByteArray = img0.get_data()
	var total_px := w * h
	var step := bytes.size() / maxi(1, total_px)
	if step <= 0:
		step = 4
	var n := total_px
	var sum_l := 0.0
	var sum_l2 := 0.0
	var dark_n := 0
	var bright_n := 0
	var colors := {}
	for i in range(n):
		var o := i * step
		var r := float(bytes[o]) / 255.0
		var g := float(bytes[o + 1]) / 255.0
		var b := float(bytes[o + 2]) / 255.0
		var l := r * 0.2126 + g * 0.7152 + b * 0.0722
		sum_l += l
		sum_l2 += l * l
		if l < 0.12:
			dark_n += 1
		elif l > 0.93:
			bright_n += 1
		# 量化到 5 bit/通道计数，避免超多近色刷爆字典
		var key := (int(r * 31.0) << 10) | (int(g * 31.0) << 5) | int(b * 31.0)
		colors[key] = true
	var mean_l := sum_l / float(maxi(1, n))
	var var_l := maxf(0.0, sum_l2 / float(maxi(1, n)) - mean_l * mean_l)
	var contrast := sqrt(var_l)
	var unique_n := colors.size()
	var dark_ratio := float(dark_n) / float(maxi(1, n))
	var bright_ratio := float(bright_n) / float(maxi(1, n))
	var motion_px := 0
	var motion_ratio := 0.0
	if images.size() > 1:
		var best := 0
		for fi in range(images.size()):
			if fi == base_idx:
				continue
			var other: Image = images[fi]
			var ob: PackedByteArray = other.get_data()
			if ob.size() != bytes.size():
				continue
			var diff := 0
			for i in range(n):
				var o2 := i * step
				if bytes[o2] != ob[o2] or bytes[o2 + 1] != ob[o2 + 1] or bytes[o2 + 2] != ob[o2 + 2]:
					diff += 1
			if diff > best:
				best = diff
		motion_px = best
		motion_ratio = float(best) / float(maxi(1, n))
	var piece_n: int = (scene.get("pieces", []) as Array).size()
	var metrics := {
		"mean_luma": snappedf(mean_l, 0.0001),
		"contrast": snappedf(contrast, 0.0001),
		"unique_colors": unique_n,
		"dark_ratio": snappedf(dark_ratio, 0.0001),
		"bright_ratio": snappedf(bright_ratio, 0.0001),
		"pieces": piece_n,
		"pieces_visible": _last_pieces_visible,
		"shadow_ratio": snappedf(_last_shadow_ratio, 0.0001),
		"size": [w, h],
	}
	if images.size() > 1:
		metrics["motion_pixels"] = motion_px
		metrics["motion_ratio"] = snappedf(motion_ratio, 0.0001)
	var defs: Array = []
	defs.append(["rich", "画面丰富度", unique_n >= 24 and contrast >= 0.06, "量化色块 %d 种，需 ≥24 且对比 ≥0.06" % unique_n])
	defs.append(["exposure", "曝光合理", mean_l >= 0.28 and mean_l <= 0.9, "平均亮度 %.1f%%（目标 28%%–90%%）" % [mean_l * 100.0]])
	defs.append(["contrast", "明暗对比", contrast >= 0.09, "亮度标准差 %.3f（目标 ≥0.09）" % contrast])
	defs.append(["highlights", "高光不过曝", bright_ratio <= 0.3, "过亮像素 %.1f%%（上限 30%%）" % [bright_ratio * 100.0]])
	defs.append(["shadows", "暗部不死黑", dark_ratio <= 0.32, "过暗像素 %.1f%%（上限 32%%）" % [dark_ratio * 100.0]])
	defs.append(["pieces", "纸片主体", piece_n >= 1 and _last_pieces_visible >= 1, "纸片 %d 个，画面内可见 %d 个" % [piece_n, _last_pieces_visible]])
	defs.append(["shadow", "投影落纸", _last_shadow_ratio >= 0.002, "投影覆盖 %.2f%%（目标 ≥0.20%%）" % [_last_shadow_ratio * 100.0]])
	if images.size() > 1:
		defs.append(["motion", "循环有动态", motion_px > 0 and motion_ratio <= 0.9, "与其它帧最多有 %d 个像素变化（%.2f%%）" % [motion_px, motion_ratio * 100.0]])
	for d in defs:
		var ok: bool = bool(d[2])
		checks.append({"id": str(d[0]), "name": str(d[1]), "ok": ok, "detail": str(d[3])})
		if not ok:
			failed.append(str(d[1]))
	return {"metrics": metrics, "checks": checks, "verdict": ("pass" if failed.is_empty() else "fail"), "failed": failed}


static func checks_text(r: Dictionary) -> String:
	var lines: Array = []
	var m: Dictionary = r.get("metrics", {})
	lines.append("自检结果：%s%s" % ["通过" if str(r.get("verdict", "")) == "pass" else "未通过", ("（未过：" + "、".join(r.get("failed", [])) + "）") if not (r.get("failed", []) as Array).is_empty() else ""])
	for c in r.get("checks", []):
		lines.append("%s %s — %s" % ["[通过]" if bool(c.get("ok", false)) else "[未过]", str(c.get("name", "")), str(c.get("detail", ""))])
	lines.append("指标：平均亮度 %.1f%%，对比度 %.3f，色块 %d 种，纸片 %d 个，投影覆盖 %.2f%%%s" % [
		float(m.get("mean_luma", 0.0)) * 100.0, float(m.get("contrast", 0.0)), int(m.get("unique_colors", 0)),
		int(m.get("pieces", 0)), float(m.get("shadow_ratio", 0.0)) * 100.0,
		("，动态像素 %.2f%%" % (float(m.get("motion_ratio", 0.0)) * 100.0)) if m.has("motion_ratio") else ""])
	return "\n".join(lines)

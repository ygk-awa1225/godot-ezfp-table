# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或素材。
# =============================================================================
extends RefCounted
## 素材质检与后处理工具（atlas 风格）：图片质检（透明/包围盒/留白/色板/无缝/2 的幂）、
## 绿幕抠图（去背 + 去溢色）、均匀网格精灵表切片。只读写项目内 res:// 图片。

const MAX_PIXELS := 4096 * 4096


static func _abs(res_path: String) -> String:
	return ProjectSettings.globalize_path(res_path)


static func load_rgba(res_path: String) -> Dictionary:
	if not res_path.begins_with("res://"):
		return {"ok": false, "error": "只支持项目内 res:// 图片路径"}
	var abs_p := _abs(res_path)
	if not FileAccess.file_exists(abs_p):
		return {"ok": false, "error": "文件不存在：%s" % res_path}
	var img := Image.load_from_file(abs_p)
	if img == null or img.is_empty():
		return {"ok": false, "error": "无法解码图片（支持 png/jpg/webp 等）：%s" % res_path}
	if img.get_width() * img.get_height() > MAX_PIXELS:
		return {"ok": false, "error": "图片过大（超过 4096×4096）：%d×%d" % [img.get_width(), img.get_height()]}
	var had_alpha := img.detect_alpha() != Image.ALPHA_NONE
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	return {"ok": true, "image": img, "had_alpha": had_alpha}


static func _hex(c: Color) -> String:
	return "#" + c.to_html(false)


## 图片质检：尺寸、透明通道、非透明包围盒与四边留白、色板、亮度/对比、无缝平铺、2 的幂
static func inspect(res_path: String) -> Dictionary:
	var r: Dictionary = load_rgba(res_path)
	if not bool(r.get("ok", false)):
		return r
	var img: Image = r["image"]
	var w := img.get_width()
	var h := img.get_height()
	var n := w * h
	var bytes := img.get_data()
	var colors := {}
	var alpha_px := 0
	var transparent_px := 0
	var min_x := w
	var min_y := h
	var max_x := -1
	var max_y := -1
	var sum_l := 0.0
	var sum_l2 := 0.0
	var opaque_n := 0
	var i := 0
	for y in range(h):
		for x in range(w):
			var o := i * 4
			var a := bytes[o + 3]
			if a < 16:
				transparent_px += 1
			else:
				opaque_n += 1
				if x < min_x: min_x = x
				if x > max_x: max_x = x
				if y < min_y: min_y = y
				if y > max_y: max_y = y
				var rr := bytes[o]
				var gg := bytes[o + 1]
				var bb := bytes[o + 2]
				var l := (float(rr) * 0.2126 + float(gg) * 0.7152 + float(bb) * 0.0722) / 255.0
				sum_l += l
				sum_l2 += l * l
				var key := (int(rr) >> 4 << 8) | (int(gg) >> 4 << 4) | (int(bb) >> 4)
				if not colors.has(key):
					colors[key] = [0, rr, gg, bb]
				colors[key][0] = int(colors[key][0]) + 1
			i += 1
	# 主色板（按量化 12-bit 统计，取前 8）
	var color_list: Array = []
	for k in colors.keys():
		var v: Array = colors[k]
		color_list.append({"hex": _hex(Color8(int(v[1]), int(v[2]), int(v[3]), 255)), "count": int(v[0])})
	color_list.sort_custom(func(a, b): return int(a["count"]) > int(b["count"]))
	var top: Array = []
	for ci in range(mini(8, color_list.size())):
		var c: Dictionary = color_list[ci]
		top.append({"hex": str(c["hex"]), "share": snappedf(float(c["count"]) / float(maxi(1, opaque_n)), 0.0001)})
	var mean_l := sum_l / float(maxi(1, opaque_n))
	var contrast := sqrt(maxf(0.0, sum_l2 / float(maxi(1, opaque_n)) - mean_l * mean_l))
	var bbox := {"x": 0, "y": 0, "w": 0, "h": 0}
	var margin := {"left": w, "top": h, "right": w, "bottom": h}
	if max_x >= min_x and max_y >= min_y:
		bbox = {"x": min_x, "y": min_y, "w": max_x - min_x + 1, "h": max_y - min_y + 1}
		margin = {"left": min_x, "top": min_y, "right": w - 1 - max_x, "bottom": h - 1 - max_y}
	# 无缝平铺：左右边缘列、上下边缘行的平均差（0=完全一致，1=完全不同）
	var lr := _edge_diff(bytes, w, h, true)
	var tb := _edge_diff(bytes, w, h, false)
	var notes: Array = []
	if not bool(r.get("had_alpha", false)):
		notes.append("图片没有透明通道（若作为独立精灵/UI 部件使用，通常需要带 alpha 的 PNG）")
	elif transparent_px == 0:
		notes.append("带 alpha 通道但全图不透明（透明像素 0）")
	if max_x >= min_x:
		if margin["left"] == 0 or margin["right"] == 0 or margin["top"] == 0 or margin["bottom"] == 0:
			notes.append("主体贴边（留白为 0），切片/排版时可能互相粘连")
		if margin["left"] != margin["right"] or margin["top"] != margin["bottom"]:
			notes.append("四边留白不对称（左%d 右%d 上%d 下%d）" % [margin["left"], margin["right"], margin["top"], margin["bottom"]])
	if lr < 0.94 and tb < 0.94:
		notes.append("可无缝平铺（左右 %.2f / 上下 %.2f）" % [lr, tb])
	elif lr < 0.94:
		notes.append("左右可无缝平铺（%.2f），上下有接缝（%.2f）" % [lr, tb])
	elif tb < 0.94:
		notes.append("上下可无缝平铺（%.2f），左右有接缝（%.2f）" % [tb, lr])
	var pot := _is_pow2(w) and _is_pow2(h)
	if not pot and (w > 64 or h > 64):
		notes.append("尺寸不是 2 的幂（%d×%d）；背景/图块/3D 贴图常要求 2 的幂，独立精灵可忽略" % [w, h])
	return {
		"ok": true,
		"path": res_path,
		"width": w,
		"height": h,
		"has_alpha": bool(r.get("had_alpha", false)),
		"transparent_ratio": snappedf(float(transparent_px) / float(maxi(1, n)), 0.0001),
		"opaque_pixels": opaque_n,
		"opaque_bbox": bbox,
		"margin": margin,
		"unique_colors_quantized": colors.size(),
		"top_colors": top,
		"mean_luma": snappedf(mean_l, 0.0001),
		"contrast": snappedf(contrast, 0.0001),
		"seamless": {
			"left_right": snappedf(lr, 0.0001),
			"top_bottom": snappedf(tb, 0.0001),
			"score": snappedf((lr + tb) * 0.5, 0.0001),
		},
		"power_of_two": pot,
		"notes": notes,
	}


static func _is_pow2(v: int) -> bool:
	return v > 0 and (v & (v - 1)) == 0


static func _edge_diff(bytes: PackedByteArray, w: int, h: int, left_right: bool) -> float:
	var count := 0
	var total := 0.0
	if left_right:
		for y in range(h):
			var o1 := (y * w) * 4
			var o2 := (y * w + w - 1) * 4
			total += absf(float(bytes[o1]) - float(bytes[o2])) + absf(float(bytes[o1 + 1]) - float(bytes[o2 + 1])) + absf(float(bytes[o1 + 2]) - float(bytes[o2 + 2]))
			count += 3
	else:
		for x in range(w):
			var o3 := x * 4
			var o4 := ((h - 1) * w + x) * 4
			total += absf(float(bytes[o3]) - float(bytes[o4])) + absf(float(bytes[o3 + 1]) - float(bytes[o4 + 1])) + absf(float(bytes[o3 + 2]) - float(bytes[o4 + 2]))
			count += 3
	if count == 0:
		return 1.0
	return clampf(1.0 - (total / float(count)) / 255.0, 0.0, 1.0)


## 绿幕/纯色背景抠图 → 透明 PNG（带去溢色）。key 留空或 "auto" 时取四角平均色。
static func greenscreen(src_res: String, dst_res: String, key_hex: String = "auto", tolerance: float = 0.18, despill: bool = true) -> Dictionary:
	var r: Dictionary = load_rgba(src_res)
	if not bool(r.get("ok", false)):
		return r
	var img: Image = r["image"]
	var w := img.get_width()
	var h := img.get_height()
	var bytes := img.get_data()
	var key := Color(0.0, 1.0, 0.0)
	var key_src := "指定色"
	if key_hex.strip_edges() == "" or key_hex.strip_edges().to_lower() == "auto":
		# 四角平均
		var corners := [0, (w - 1) * 4, ((h - 1) * w) * 4, ((h - 1) * w + w - 1) * 4]
		var sr := 0.0
		var sg := 0.0
		var sb := 0.0
		for o in corners:
			sr += float(bytes[o]) / 255.0
			sg += float(bytes[o + 1]) / 255.0
			sb += float(bytes[o + 2]) / 255.0
		key = Color(sr / 4.0, sg / 4.0, sb / 4.0)
		key_src = "自动取四角平均"
	elif key_hex.strip_edges().is_valid_html_color():
		key = Color.html(key_hex.strip_edges())
	else:
		return {"ok": false, "error": "key 颜色无效：%s（用 #rrggbb 或 auto）" % key_hex}
	var tol := clampf(tolerance, 0.02, 0.6)
	var out := PackedByteArray()
	out.resize(n_size(w, h))
	var removed := 0
	var kept := 0
	var despilled := 0
	var key_maxif := maxf(key.r, maxf(key.g, key.b))
	var key_is_green := key.g >= key_maxif - 0.001 and key.g > key.r + 0.05 and key.g > key.b + 0.05
	var key_is_blue := key.b >= key_maxif - 0.001 and key.b > key.r + 0.05 and key.b > key.g + 0.05
	var key_is_red := key.r >= key_maxif - 0.001 and key.r > key.g + 0.05 and key.r > key.b + 0.05
	var n := w * h
	for i in range(n):
		var o := i * 4
		var cr := float(bytes[o]) / 255.0
		var cg := float(bytes[o + 1]) / 255.0
		var cb := float(bytes[o + 2]) / 255.0
		var delta := maxf(absf(cr - key.r), maxf(absf(cg - key.g), absf(cb - key.b)))
		var a := clampf((delta - tol * 0.45) / maxf(0.02, tol * 0.8), 0.0, 1.0)
		var orig_a := float(bytes[o + 3]) / 255.0
		a = clampf(a * orig_a, 0.0, 1.0)
		if a <= 0.03:
			a = 0.0
		elif a >= 0.97:
			a = 1.0
		var nr := cr
		var ng := cg
		var nb := cb
		if despill and a > 0.0:
			if key_is_green and ng > maxf(nr, nb):
				ng = maxf(nr, nb)
				despilled += 1
			elif key_is_blue and nb > maxf(nr, ng):
				nb = maxf(nr, ng)
				despilled += 1
			elif key_is_red and nr > maxf(ng, nb):
				nr = maxf(ng, nb)
				despilled += 1
		out[o] = clampi(int(nr * 255.0 + 0.5), 0, 255)
		out[o + 1] = clampi(int(ng * 255.0 + 0.5), 0, 255)
		out[o + 2] = clampi(int(nb * 255.0 + 0.5), 0, 255)
		out[o + 3] = clampi(int(a * 255.0 + 0.5), 0, 255)
		if a <= 0.0:
			removed += 1
		else:
			kept += 1
	var out_img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out)
	var abs_dst := _abs(dst_res)
	var dir := abs_dst.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var err := out_img.save_png(abs_dst)
	if err != OK:
		return {"ok": false, "error": "写入 PNG 失败（错误码 %d）" % err}
	return {
		"ok": true,
		"path": dst_res,
		"width": w,
		"height": h,
		"key": _hex(key),
		"key_source": key_src,
		"tolerance": tol,
		"removed_pixels": removed,
		"kept_pixels": kept,
		"removed_ratio": snappedf(float(removed) / float(maxi(1, n)), 0.0001),
		"despilled_pixels": despilled,
	}


static func n_size(w: int, h: int) -> int:
	return w * h * 4


## 均匀网格精灵表切片：按 cols×rows 切成独立帧 PNG。
static func slice_sheet(src_res: String, cols: int, rows: int, out_dir: String, prefix: String = "frame", overwrite: bool = false) -> Dictionary:
	var r: Dictionary = load_rgba(src_res)
	if not bool(r.get("ok", false)):
		return r
	if cols < 1 or rows < 1:
		return {"ok": false, "error": "cols 与 rows 都必须 ≥ 1"}
	var img: Image = r["image"]
	var w := img.get_width()
	var h := img.get_height()
	var cw := int(w / cols)
	var ch := int(h / rows)
	if cw < 1 or ch < 1:
		return {"ok": false, "error": "网格过大：%d×%d 切 %d×%d 后单元为 %d×%d" % [w, h, cols, rows, cw, ch]}
	var clean_prefix := prefix.strip_edges()
	if clean_prefix == "":
		clean_prefix = "frame"
	var out_clean := out_dir.strip_edges()
	if out_clean == "":
		out_clean = "res://assets/sliced"
	while out_clean.ends_with("/"):
		out_clean = out_clean.substr(0, out_clean.length() - 1)
	if not out_clean.begins_with("res://"):
		return {"ok": false, "error": "out_dir 必须是项目内 res:// 目录"}
	if out_clean.begins_with("res://.tablet_forge") or out_clean.begins_with("res://addons/tablet_forge"):
		return {"ok": false, "error": "不能写入受保护目录"}
	var files: Array = []
	var idx := 0
	for ry in range(rows):
		for cx in range(cols):
			files.append("%s/%s_%02d.png" % [out_clean, clean_prefix, idx])
			idx += 1
	if not overwrite:
		var exist: Array = []
		for f in files:
			if FileAccess.file_exists(_abs(str(f))):
				exist.append(str(f))
		if not exist.is_empty():
			return {"ok": false, "error": "目标已存在 %d 个文件（如 %s），确认覆盖请传 overwrite=true 或换 prefix" % [exist.size(), str(exist[0])]}
	var abs_dir := _abs(out_clean)
	if not DirAccess.dir_exists_absolute(abs_dir):
		DirAccess.make_dir_recursive_absolute(abs_dir)
	var saved: Array = []
	for ry in range(rows):
		for cx in range(cols):
			var region: Image = img.get_region(Rect2i(cx * cw, ry * ch, cw, ch))
			var p := "%s/%s_%02d.png" % [out_clean, clean_prefix, ry * cols + cx]
			var err := region.save_png(_abs(p))
			if err != OK:
				return {"ok": false, "path": p, "files": saved, "error": "写入失败（错误码 %d）：%s" % [err, p]}
			saved.append(p)
	return {"ok": true, "src": src_res, "out_dir": out_clean, "cols": cols, "rows": rows, "cell_w": cw, "cell_h": ch, "count": saved.size(), "files": saved, "overlap_x": w - cw * cols, "overlap_y": h - ch * rows}


## 把质检结果格式化成给 AI / 用户看的短报告
static func inspect_text(r: Dictionary) -> String:
	if not bool(r.get("ok", false)):
		return "质检失败：" + str(r.get("error", ""))
	var bb: Dictionary = r.get("opaque_bbox", {})
	var mg: Dictionary = r.get("margin", {})
	var sm: Dictionary = r.get("seamless", {})
	var lines: Array = []
	lines.append("图片 %s：%d×%d，%s，透明占比 %.1f%%，非透明像素 %d" % [
		str(r.get("path", "")), int(r.get("width", 0)), int(r.get("height", 0)),
		"带 alpha" if bool(r.get("has_alpha", false)) else "无 alpha", float(r.get("transparent_ratio", 0.0)) * 100.0, int(r.get("opaque_pixels", 0))])
	lines.append("主体包围盒：x=%d y=%d %d×%d；留白 左%d 右%d 上%d 下%d" % [int(bb.get("x", 0)), int(bb.get("y", 0)), int(bb.get("w", 0)), int(bb.get("h", 0)), int(mg.get("left", 0)), int(mg.get("right", 0)), int(mg.get("top", 0)), int(mg.get("bottom", 0))])
	lines.append("亮度均值 %.1f%%，对比度 %.3f，量化色块 %d 种；无缝评分 左右 %.2f / 上下 %.2f（1=完全无缝）；2 的幂：%s" % [
		float(r.get("mean_luma", 0.0)) * 100.0, float(r.get("contrast", 0.0)), int(r.get("unique_colors_quantized", 0)),
		float(sm.get("left_right", 0.0)), float(sm.get("top_bottom", 0.0)), "是" if bool(r.get("power_of_two", false)) else "否"])
	var top: Array = r.get("top_colors", [])
	if not top.is_empty():
		var parts: Array = []
		for c in top:
			parts.append("%s(%.0f%%)" % [str(c.get("hex", "")), float(c.get("share", 0.0)) * 100.0])
		lines.append("主色板：" + " ".join(parts))
	var notes: Array = r.get("notes", [])
	if not notes.is_empty():
		lines.append("提示：\n- " + "\n- ".join(notes))
	return "\n".join(lines)

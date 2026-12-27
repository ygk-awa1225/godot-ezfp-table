# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends Control
## Pixel Forge 像素画布引擎（独立原创实现）。
## 真像素 RGBA8 文档：多图层 × 多帧动画、选区与移动/复制/变换、撤销/重做、双轴镜像、渐变、调色板管理。
## 被完整像素画板、快速画板和对话区可编辑预览共用。

signal changed
signal stroke_ended
signal color_picked(c: Color)
signal cursor_info(text: String)
signal frames_changed
signal layers_changed
signal view_changed
signal selection_changed

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const PALETTE := [
	Color("#F4F4F5"), Color("#9BE8CF"), Color("#2BB39A"), Color("#9CC2FF"), Color("#3B82F6"),
	Color("#FFCF7A"), Color("#F59E0B"), Color("#FF8080"), Color("#D9465F"), Color("#D7B8FF"),
	Color("#A8B0BF"), Color("#6B7385"), Color("#3B4252"), Color("#1B1E27"), Color("#0B0C10")
]
const TOOLS := ["pen", "eraser", "fill", "line", "rect", "ellipse", "picker", "hand", "select", "move", "gradient"]
const BLENDS := ["normal", "multiply", "screen", "overlay", "add"]
const BLEND_LABELS := {"normal": "正常", "multiply": "正片叠底", "screen": "滤色", "overlay": "叠加", "add": "相加"}
const PALETTE_PRESETS := {
	"默认": [Color("#F4F4F5"), Color("#9BE8CF"), Color("#2BB39A"), Color("#9CC2FF"), Color("#3B82F6"), Color("#FFCF7A"), Color("#F59E0B"), Color("#FF8080"), Color("#D9465F"), Color("#D7B8FF"), Color("#A8B0BF"), Color("#6B7385"), Color("#3B4252"), Color("#1B1E27"), Color("#0B0C10")],
	"PICO-8": [Color("#000000"), Color("#1D2B53"), Color("#7E2553"), Color("#008751"), Color("#AB5236"), Color("#5F574F"), Color("#C2C3C7"), Color("#FFF1E8"), Color("#FF004D"), Color("#FFA300"), Color("#FFEC27"), Color("#00E436"), Color("#29ADFF"), Color("#83769C"), Color("#FF77A8"), Color("#FFCCAA")],
	"Game Boy": [Color("#0F380F"), Color("#306230"), Color("#8BAC0F"), Color("#9BBC0F")],
	"Sweetie 16": [Color("#1a1c2c"), Color("#5d275d"), Color("#b13e53"), Color("#ef7d57"), Color("#ffcd75"), Color("#a7f070"), Color("#38b764"), Color("#257179"), Color("#29366f"), Color("#3b5dc9"), Color("#41a6f6"), Color("#73eff7"), Color("#f4f4f4"), Color("#94b0c2"), Color("#566c86"), Color("#333c57")],
}
const PRESET_ORDER := ["默认", "PICO-8", "Game Boy", "Sweetie 16"]
const MAX_DIM := 512
const MAX_UNDO := 40
const MAX_LAYERS := 8
const MAX_FRAMES := 48
const BAYER4 := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

var pixel_width: int = 64
var pixel_height: int = 64
# layers[0] 是最底层；每个图层 {name, visible, opacity, frames:[Image...]}
var layers: Array = []
var current_layer: int = 0
var current_frame: int = 0
# 当前图层当前帧的可编辑像素缓冲（直接指向 layers[current_layer].frames[current_frame]）
var image: Image
# 当前帧的可见图层合成结果（显示 / 导出）
var texture: ImageTexture

var bg_color: Color = Color("#0B0C10")
var show_grid: bool = true
var tool: String = "pen"
var color: Color = Color("#F4F4F5")
var secondary_color: Color = Color("#1B1E27")
var brush_size: int = 1
var fill_shapes: bool = false
var gradient_dither: bool = true
var palette: Array = PALETTE.duplicate()
var allow_zoom_pan: bool = true
var symmetry_x: bool = false
var symmetry_y: bool = false
var onion_skin: bool = false
var onion_prev_tint: Color = Color("#F59E0B")
var onion_next_tint: Color = Color("#3B82F6")
var fps: float = 8.0
var view_zoom: float = 0.0   # 0 = 自动适应
var view_pan: Vector2 = Vector2.ZERO

var undo_stack: Array = []
var redo_stack: Array = []

# 选区
var sel_rect: Rect2i = Rect2i()
var has_sel: bool = false
var clipboard: Dictionary = {}

var _drawing: bool = false
var _panning: bool = false
var _pan_last: Vector2 = Vector2.ZERO
var _onion_texture: ImageTexture = null
var _onion_next_texture: ImageTexture = null
var _onion_dirty: bool = true
var _space_down: bool = false
var _checker_tex: ImageTexture = null
var _last_px: Vector2i = Vector2i(-1, -1)
var _shape_start: Vector2i = Vector2i(-1, -1)
var _shape_cur: Vector2i = Vector2i(-1, -1)
var _sel_start: Vector2i = Vector2i(-1, -1)
var _hover_px: Vector2i = Vector2i(-1, -1)
var _stroke_color: Color = Color.WHITE
var _stroke_color2: Color = Color.BLACK
var _preview_image: Image = null
var _preview_texture: ImageTexture = null
var _active_rec = null

# 移动浮层
var _moving: bool = false
var _move_buf: Image = null
var _move_buf_tex: ImageTexture = null
var _move_origin: Vector2i = Vector2i.ZERO
var _move_offset: Vector2i = Vector2i.ZERO
var _move_press_px: Vector2i = Vector2i.ZERO
var _drag_happened: bool = false
var _dirty_opacity_idx: int = -1
var _opacity_drag_before = null

# 移动端原生触控：单指绘制 / 长按取色（替代右键）/ 双指捏合缩放与平移
var _touch_points: Dictionary = {}
var _touch_start_pos: Vector2 = Vector2.ZERO
var _touch_start_ms: int = 0
var _touch_before_undo: int = 0
var _touch_hold_done: bool = false
## 单指平移模式：仅在长按取色后或双指手势期间开启；正常落笔绘制绝不进入
var _touch_pan_mode: bool = false
var _touch_pinch_dist: float = 0.0
var _touch_pinch_mid: Vector2 = Vector2.ZERO
var _last_touch_ms: int = -10000


func _init(p_w: int = 64, p_h: int = 64) -> void:
	pixel_width = clampi(p_w, 1, MAX_DIM)
	pixel_height = clampi(p_h, 1, MAX_DIM)
	_init_blank_doc()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_CLICK
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(180, 140)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
		# 自动适应模式下，画布尺寸变化后缩放倍数会变，通知界面刷新缩放标签
		if view_zoom <= 0.0:
			view_changed.emit()
	elif what == NOTIFICATION_FOCUS_EXIT:
		_space_down = false


# ---------------------------------------------------------------------------
# 文档初始化 / 序列化
# ---------------------------------------------------------------------------

func _src_blank() -> Image:
	var img := Image.create(pixel_width, pixel_height, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return img


func _init_blank_doc() -> void:
	layers = [{"name": "图层 1", "visible": true, "opacity": 1.0, "blend": "normal", "frames": [_src_blank()]}]
	current_layer = 0
	current_frame = 0
	has_sel = false
	sel_rect = Rect2i()
	_refresh_image_ref()
	_refresh_composite()
	_invalidate_onion()


func _reset_image(w: int, h: int) -> void:
	pixel_width = clampi(w, 1, MAX_DIM)
	pixel_height = clampi(h, 1, MAX_DIM)
	_init_blank_doc()


func set_size_px(w: int, h: int, preserve: bool = false) -> void:
	var nw := clampi(w, 1, MAX_DIM)
	var nh := clampi(h, 1, MAX_DIM)
	if preserve and not layers.is_empty():
		var old_layers: Array = layers
		var old_w := pixel_width
		var old_h := pixel_height
		pixel_width = nw
		pixel_height = nh
		var new_layers: Array = []
		for lay in old_layers:
			var fr: Array = []
			for f in lay["frames"]:
				var img := _src_blank()
				var cw: int = mini(old_w, nw)
				var ch: int = mini(old_h, nh)
				if cw > 0 and ch > 0:
					img.blit_rect(f, Rect2i(0, 0, cw, ch), Vector2i.ZERO)
				fr.append(img)
			new_layers.append({"name": lay["name"], "visible": lay["visible"], "opacity": lay["opacity"], "blend": str(lay.get("blend", "normal")), "frames": fr})
		layers = new_layers
		current_layer = clampi(current_layer, 0, layers.size() - 1)
		current_frame = clampi(current_frame, 0, frame_count() - 1)
		_refresh_image_ref()
		_refresh_composite()
	else:
		_reset_image(nw, nh)
	# 保留内容调整尺寸也允许撤销/重做；不清空历史栈，由调用方 _commit_doc_edit 记录。
	has_sel = false
	sel_rect = Rect2i()
	_move_clear()
	view_zoom = 0.0
	view_pan = Vector2.ZERO
	_clear_preview()
	queue_redraw()
	frames_changed.emit()
	layers_changed.emit()
	changed.emit()


func reset_blank(w: int = -1, h: int = -1) -> void:
	if w > 0 and h > 0:
		_reset_image(w, h)
	else:
		_init_blank_doc()
	undo_stack.clear()
	redo_stack.clear()
	_active_rec = null
	has_sel = false
	sel_rect = Rect2i()
	_move_clear()
	_clear_preview()
	queue_redraw()
	frames_changed.emit()
	layers_changed.emit()
	changed.emit()
	stroke_ended.emit()


func load_from_image(img: Image, fit_max: int = 0) -> void:
	if img == null or img.is_empty():
		return
	var src: Image = img.duplicate()
	src.convert(Image.FORMAT_RGBA8)
	var mw: int = maxi(src.get_width(), src.get_height())
	if fit_max > 0 and mw > fit_max:
		var sc: float = float(fit_max) / float(mw)
		src.resize(maxi(1, int(round(src.get_width() * sc))), maxi(1, int(round(src.get_height() * sc))), Image.INTERPOLATE_NEAREST)
	if src.get_width() > MAX_DIM or src.get_height() > MAX_DIM:
		var sc2: float = float(MAX_DIM) / float(maxi(src.get_width(), src.get_height()))
		src.resize(maxi(1, int(round(src.get_width() * sc2))), maxi(1, int(round(src.get_height() * sc2))), Image.INTERPOLATE_NEAREST)
	pixel_width = src.get_width()
	pixel_height = src.get_height()
	layers = [{"name": "图层 1", "visible": true, "opacity": 1.0, "blend": "normal", "frames": [src]}]
	current_layer = 0
	current_frame = 0
	undo_stack.clear()
	redo_stack.clear()
	_active_rec = null
	has_sel = false
	sel_rect = Rect2i()
	_move_clear()
	_clear_preview()
	_refresh_image_ref()
	texture = ImageTexture.create_from_image(src)
	_invalidate_onion()
	queue_redraw()
	frames_changed.emit()
	layers_changed.emit()
	changed.emit()


func to_image(scale: int = 1) -> Image:
	var out: Image = _composite_at(current_frame)
	out.convert(Image.FORMAT_RGBA8)
	var sc: int = clampi(scale, 1, 16)
	if sc > 1:
		out.resize(pixel_width * sc, pixel_height * sc, Image.INTERPOLATE_NEAREST)
	return out


func to_snapshot_image(scale: int = 1) -> Image:
	var fg: Image = to_image(scale)
	var out: Image = Image.create(fg.get_width(), fg.get_height(), false, Image.FORMAT_RGBA8)
	out.fill(bg_color)
	out.blend_rect(fg, Rect2i(Vector2i.ZERO, fg.get_size()), Vector2i.ZERO)
	out.convert(Image.FORMAT_RGB8)
	return out


func export_spritesheet(scale: int = 1, columns: int = 0) -> Image:
	var n: int = maxi(frame_count(), 1)
	var cols: int = n if columns <= 0 else clampi(columns, 1, n)
	var rows: int = int(ceil(float(n) / float(cols)))
	var sc: int = clampi(scale, 1, 16)
	var cw: int = pixel_width * sc
	var ch: int = pixel_height * sc
	var out: Image = Image.create(cw * cols, ch * rows, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	for i in range(n):
		var fimg: Image = _composite_at(i)
		if sc > 1:
			fimg.resize(cw, ch, Image.INTERPOLATE_NEAREST)
		var col: int = i % cols
		var row: int = int(i / cols)
		out.blit_rect(fimg, Rect2i(0, 0, cw, ch), Vector2i(col * cw, row * ch))
	return out


func has_content() -> bool:
	var comp: Image = _composite_at(current_frame)
	var data: PackedByteArray = comp.get_data()
	var i: int = 3
	while i < data.size():
		if data[i] != 0:
			return true
		i += 4
	return false


func serialize_state() -> Dictionary:
	var ldata: Array = []
	for lay in layers:
		var fdata: Array = []
		for f in lay["frames"]:
			fdata.append(Marshalls.raw_to_base64((f as Image).get_data()))
		ldata.append({
			"name": str(lay.get("name", "图层")),
			"visible": bool(lay.get("visible", true)),
			"opacity": float(lay.get("opacity", 1.0)),
			"blend": str(lay.get("blend", "normal")),
			"frames": fdata
		})
	var pal: Array = []
	for c in palette:
		pal.append((c as Color).to_html(false))
	return {
		"w": pixel_width, "h": pixel_height,
		"layers": ldata, "current_layer": current_layer,
		"current_frame": current_frame,
		"palette": pal,
		"fps": fps,
		# 兼容旧版读取：当前合成图
		"rgba": Marshalls.raw_to_base64(_composite_at(current_frame).get_data())
	}


func load_state(d) -> bool:
	if typeof(d) != TYPE_DICTIONARY:
		return false
	var w: int = int(d.get("w", 0))
	var h: int = int(d.get("h", 0))
	if w < 1 or h < 1 or w > MAX_DIM or h > MAX_DIM:
		return false
	var new_layers: Array = []
	var raw_layers = d.get("layers", null)
	if typeof(raw_layers) == TYPE_ARRAY and raw_layers.size() > 0:
		for lay in raw_layers:
			if typeof(lay) != TYPE_DICTIONARY:
				continue
			if new_layers.size() >= MAX_LAYERS:
				break
			var fr: Array = []
			var flist = lay.get("frames", [])
			if typeof(flist) == TYPE_ARRAY:
				for fsrc in flist:
					var raw: PackedByteArray = Marshalls.base64_to_raw(str(fsrc))
					if raw.size() == w * h * 4:
						fr.append(Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, raw))
			if fr.is_empty():
				continue
			var bm0: String = str(lay.get("blend", "normal"))
			if not (bm0 in BLENDS):
				bm0 = "normal"
			new_layers.append({
				"name": str(lay.get("name", "图层 %d" % (new_layers.size() + 1))),
				"visible": bool(lay.get("visible", true)),
				"opacity": clampf(float(lay.get("opacity", 1.0)), 0.0, 1.0),
				"blend": bm0,
				"frames": fr
			})
	if new_layers.is_empty():
		# 兼容旧版：单图层 + frames
		var legacy_frames: Array = []
		var fdata = d.get("frames", [])
		if typeof(fdata) == TYPE_ARRAY:
			for one in fdata:
				var fr2: PackedByteArray = Marshalls.base64_to_raw(str(one))
				if fr2.size() == w * h * 4:
					legacy_frames.append(Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, fr2))
		if legacy_frames.is_empty():
			var raw2: PackedByteArray = Marshalls.base64_to_raw(str(d.get("rgba", "")))
			if raw2.size() != w * h * 4:
				return false
			legacy_frames.append(Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, raw2))
		new_layers.append({"name": "图层 1", "visible": true, "opacity": 1.0, "blend": "normal", "frames": legacy_frames})
	# 对齐所有图层的帧数
	var max_frames: int = 1
	for lay in new_layers:
		max_frames = maxi(max_frames, (lay["frames"] as Array).size())
	for lay in new_layers:
		var fr3: Array = lay["frames"]
		while fr3.size() < max_frames:
			fr3.append(_src_blank())
		if fr3.size() > MAX_FRAMES:
			fr3.resize(MAX_FRAMES)
	pixel_width = w
	pixel_height = h
	layers = new_layers
	current_layer = clampi(int(d.get("current_layer", 0)), 0, layers.size() - 1)
	current_frame = clampi(int(d.get("current_frame", 0)), 0, frame_count() - 1)
	var pdata = d.get("palette", null)
	if typeof(pdata) == TYPE_ARRAY and pdata.size() > 0:
		var np: Array = []
		for pc in pdata:
			var c := Color(str(pc))
			np.append(c)
		if np.size() > 0:
			palette = np
	if palette.is_empty():
		palette = PALETTE.duplicate()
	fps = clampf(float(d.get("fps", 8.0)), 1.0, 24.0)
	undo_stack.clear()
	redo_stack.clear()
	_active_rec = null
	has_sel = false
	sel_rect = Rect2i()
	_move_clear()
	_clear_preview()
	view_zoom = 0.0
	view_pan = Vector2.ZERO
	_refresh_image_ref()
	_refresh_composite()
	_invalidate_onion()
	queue_redraw()
	frames_changed.emit()
	layers_changed.emit()
	return true


func _invalidate_onion() -> void:
	_onion_texture = null
	_onion_next_texture = null
	_onion_dirty = true


func _sync_frame() -> void:
	# 兼容旧调用：当前 image 就是图层里的帧图，无需再拷贝
	if layers.is_empty():
		_init_blank_doc()
	else:
		_refresh_image_ref()


func _clamp_indices() -> void:
	if layers.is_empty():
		return
	current_layer = clampi(current_layer, 0, layers.size() - 1)
	current_frame = clampi(current_frame, 0, frame_count() - 1)


func _refresh_image_ref() -> void:
	_clamp_indices()
	if layers.is_empty():
		image = null
		return
	image = layers[current_layer]["frames"][current_frame]
	if has_sel:
		sel_rect = _sel_clamped(sel_rect)


# ---------------------------------------------------------------------------
# 图层合成
# ---------------------------------------------------------------------------

func _scale_alpha(img: Image, k: float) -> void:
	var data: PackedByteArray = img.get_data()
	var i: int = 3
	while i < data.size():
		data[i] = int(clampf(round(float(data[i]) * k), 0.0, 255.0))
		i += 4
	img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, data)


func _apply_blend(out: Image, src: Image, op: float, mode: String) -> void:
	var full := Rect2i(0, 0, pixel_width, pixel_height)
	if mode == "normal" and op >= 0.999:
		out.blend_rect(src, full, Vector2i.ZERO)
		return
	if op <= 0.002:
		return
	var d: PackedByteArray = out.get_data()
	var sd: PackedByteArray = src.get_data()
	var total: int = pixel_width * pixel_height * 4
	if sd.size() < total or d.size() < total:
		return
	var i: int = 0
	while i < total:
		var sa: float = float(sd[i + 3]) / 255.0 * op
		if sa <= 0.0005:
			i += 4
			continue
		var da: float = float(d[i + 3]) / 255.0
		var sr: float = float(sd[i]) / 255.0
		var sg: float = float(sd[i + 1]) / 255.0
		var sb: float = float(sd[i + 2]) / 255.0
		var dr: float = float(d[i]) / 255.0
		var dg: float = float(d[i + 1]) / 255.0
		var db: float = float(d[i + 2]) / 255.0
		var br: float = sr
		var bgc: float = sg
		var bb: float = sb
		match mode:
			"multiply":
				br = dr * sr
				bgc = dg * sg
				bb = db * sb
			"screen":
				br = 1.0 - (1.0 - dr) * (1.0 - sr)
				bgc = 1.0 - (1.0 - dg) * (1.0 - sg)
				bb = 1.0 - (1.0 - db) * (1.0 - sb)
			"overlay":
				br = (2.0 * dr * sr) if dr < 0.5 else (1.0 - 2.0 * (1.0 - dr) * (1.0 - sr))
				bgc = (2.0 * dg * sg) if dg < 0.5 else (1.0 - 2.0 * (1.0 - dg) * (1.0 - sg))
				bb = (2.0 * db * sb) if db < 0.5 else (1.0 - 2.0 * (1.0 - db) * (1.0 - sb))
			"add":
				br = minf(1.0, dr + sr)
				bgc = minf(1.0, dg + sg)
				bb = minf(1.0, db + sb)
		var oa: float = sa + da * (1.0 - sa)
		if oa <= 0.0005:
			i += 4
			continue
		var inv_da: float = 1.0 - da
		var cr: float = (sa * (inv_da * sr + da * br) + da * dr * (1.0 - sa)) / oa
		var cg: float = (sa * (inv_da * sg + da * bgc) + da * dg * (1.0 - sa)) / oa
		var cb: float = (sa * (inv_da * sb + da * bb) + da * db * (1.0 - sa)) / oa
		d[i] = int(clampf(round(cr * 255.0), 0.0, 255.0))
		d[i + 1] = int(clampf(round(cg * 255.0), 0.0, 255.0))
		d[i + 2] = int(clampf(round(cb * 255.0), 0.0, 255.0))
		d[i + 3] = int(clampf(round(oa * 255.0), 0.0, 255.0))
		i += 4
	out.set_data(pixel_width, pixel_height, false, Image.FORMAT_RGBA8, d)


func _blend_layer_onto(out: Image, lay: Dictionary, fidx: int, override_img: Image = null) -> void:
	if not bool(lay.get("visible", true)):
		return
	var src: Image = override_img
	if src == null:
		var fr: Array = lay.get("frames", [])
		if fidx < 0 or fidx >= fr.size():
			return
		src = fr[fidx]
	var op: float = float(lay.get("opacity", 1.0))
	if op <= 0.002:
		return
	_apply_blend(out, src, op, str(lay.get("blend", "normal")))


func _composite_at(fidx: int) -> Image:
	var out := Image.create(pixel_width, pixel_height, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	for lay in layers:
		_blend_layer_onto(out, lay, fidx)
	return out


func _composite_with_override(override_img: Image) -> Image:
	var out := Image.create(pixel_width, pixel_height, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	for i in range(layers.size()):
		if i == current_layer:
			_blend_layer_onto(out, layers[i], current_frame, override_img)
		else:
			_blend_layer_onto(out, layers[i], current_frame)
	return out


func _refresh_composite() -> void:
	if layers.is_empty() or image == null:
		return
	var comp: Image = _composite_at(current_frame)
	if texture == null or texture.get_width() != pixel_width or texture.get_height() != pixel_height:
		texture = ImageTexture.create_from_image(comp)
	else:
		texture.update(comp)


func composite_at(fidx: int) -> Image:
	return _composite_at(clampi(fidx, 0, maxi(0, frame_count() - 1)))


func frame_thumbnail(fidx: int, px: int, bg: Color) -> Image:
	var comp: Image = _composite_at(fidx)
	var out := Image.create(px, px, false, Image.FORMAT_RGBA8)
	out.fill(bg)
	var cw: int = comp.get_width()
	var ch: int = comp.get_height()
	var sc: float = minf(float(px) / float(maxi(cw, 1)), float(px) / float(maxi(ch, 1)))
	var tw: int = maxi(1, int(round(cw * sc)))
	var th: int = maxi(1, int(round(ch * sc)))
	var small: Image = comp.duplicate()
	if tw != cw or th != ch:
		small.resize(tw, th, Image.INTERPOLATE_NEAREST)
	out.blend_rect(small, Rect2i(0, 0, tw, th), Vector2i((px - tw) / 2, (px - th) / 2))
	return out


func layer_thumbnail(idx: int, px: int, bg: Color) -> Image:
	idx = clampi(idx, 0, maxi(0, layers.size() - 1))
	var out := Image.create(px, px, false, Image.FORMAT_RGBA8)
	out.fill(bg)
	if layers.is_empty():
		return out
	var fr: Array = layers[idx].get("frames", [])
	if current_frame < 0 or current_frame >= fr.size():
		return out
	var src: Image = fr[current_frame]
	var cw: int = src.get_width()
	var ch: int = src.get_height()
	var sc: float = minf(float(px) / float(maxi(cw, 1)), float(px) / float(maxi(ch, 1)))
	var tw: int = maxi(1, int(round(cw * sc)))
	var th: int = maxi(1, int(round(ch * sc)))
	var small: Image = src.duplicate()
	if tw != cw or th != ch:
		small.resize(tw, th, Image.INTERPOLATE_NEAREST)
	out.blend_rect(small, Rect2i(0, 0, tw, th), Vector2i((px - tw) / 2, (px - th) / 2))
	return out


# ---------------------------------------------------------------------------
# 历史（撤销 / 重做）
# ---------------------------------------------------------------------------

func _doc_snapshot() -> Dictionary:
	var ls: Array = []
	for lay in layers:
		var fr: Array = []
		for f in lay["frames"]:
			fr.append((f as Image).duplicate())
		ls.append({"name": lay["name"], "visible": lay["visible"], "opacity": lay["opacity"], "blend": str(lay.get("blend", "normal")), "frames": fr})
	return {
		"layers": ls, "current_layer": current_layer, "current_frame": current_frame,
		"w": pixel_width, "h": pixel_height, "palette": palette.duplicate()
	}


func _apply_doc(doc: Dictionary) -> void:
	var ls: Array = []
	for lay in doc.get("layers", []):
		var fr: Array = []
		for f in lay.get("frames", []):
			if f is Image:
				fr.append((f as Image).duplicate())
		if fr.is_empty():
			continue
		var bm: String = str(lay.get("blend", "normal"))
		if not (bm in BLENDS):
			bm = "normal"
		ls.append({"name": str(lay.get("name", "图层")), "visible": bool(lay.get("visible", true)), "opacity": clampf(float(lay.get("opacity", 1.0)), 0.0, 1.0), "blend": bm, "frames": fr})
	if ls.is_empty():
		return
	layers = ls
	pixel_width = int(doc.get("w", pixel_width))
	pixel_height = int(doc.get("h", pixel_height))
	current_layer = clampi(int(doc.get("current_layer", 0)), 0, layers.size() - 1)
	current_frame = clampi(int(doc.get("current_frame", 0)), 0, frame_count() - 1)
	if typeof(doc.get("palette", null)) == TYPE_ARRAY and doc["palette"].size() > 0:
		palette = []
		for c in doc["palette"]:
			palette.append(c)


func _begin_doc_edit() -> Dictionary:
	_active_rec = null
	return _doc_snapshot()


func _commit_doc_edit(before: Dictionary, coalesce_key: String = "") -> void:
	var after: Dictionary = _doc_snapshot()
	if coalesce_key != "" and not undo_stack.is_empty():
		var last = undo_stack[undo_stack.size() - 1]
		if typeof(last) == TYPE_DICTIONARY and str(last.get("coalesce", "")) == coalesce_key:
			last["after"] = after
			redo_stack.clear()
			return
	var rec := {"kind": "doc", "before": before, "after": after, "coalesce": coalesce_key}
	undo_stack.append(rec)
	redo_stack.clear()
	if undo_stack.size() > MAX_UNDO:
		undo_stack.pop_front()
	_prune_pixel_undo()


func _prune_pixel_undo() -> void:
	var n_layers: int = maxi(layers.size(), 1)
	var n_frames: int = maxi(frame_count(), 1)
	var keep: Array = []
	for rec in undo_stack:
		if typeof(rec) != TYPE_DICTIONARY:
			continue
		if str(rec.get("kind", "")) != "pixel":
			keep.append(rec)
			continue
		if int(rec.get("layer", 0)) < n_layers and int(rec.get("frame", 0)) < n_frames:
			keep.append(rec)
	undo_stack = keep


func _begin_pixel_edit() -> void:
	var rec := {"kind": "pixel", "layer": current_layer, "frame": current_frame, "before": image.duplicate(), "after": null}
	undo_stack.append(rec)
	redo_stack.clear()
	if undo_stack.size() > MAX_UNDO:
		undo_stack.pop_front()
	_active_rec = rec


func _finish_pixel_edit() -> void:
	if _active_rec != null and typeof(_active_rec) == TYPE_DICTIONARY:
		_active_rec["after"] = image.duplicate()
	_active_rec = null


func can_undo() -> bool:
	return not undo_stack.is_empty()


func can_redo() -> bool:
	return not redo_stack.is_empty()


func _restore_rec(rec: Dictionary, side: String) -> void:
	var kind := str(rec.get("kind", ""))
	if kind == "doc":
		var doc = rec.get(side, null)
		if typeof(doc) == TYPE_DICTIONARY:
			_apply_doc(doc)
	elif kind == "pixel":
		var l: int = int(rec.get("layer", 0))
		var f: int = int(rec.get("frame", 0))
		var img = rec.get(side, null)
		if img is Image and l >= 0 and l < layers.size():
			var fr: Array = layers[l]["frames"]
			if f >= 0 and f < fr.size():
				fr[f] = (img as Image).duplicate()
				_onion_dirty = true


func _after_history_change(structural: bool = false) -> void:
	_refresh_image_ref()
	_refresh_composite()
	_clear_preview()
	queue_redraw()
	if structural:
		frames_changed.emit()
		layers_changed.emit()
	changed.emit()
	stroke_ended.emit()


func undo() -> bool:
	_active_rec = null
	if undo_stack.is_empty():
		return false
	var rec = undo_stack.pop_back()
	if typeof(rec) != TYPE_DICTIONARY:
		return false
	redo_stack.append(rec)
	_restore_rec(rec, "before")
	var structural: bool = str(rec.get("kind", "")) == "doc"
	_after_history_change(structural)
	return true


func redo() -> bool:
	_active_rec = null
	if redo_stack.is_empty():
		return false
	var rec = redo_stack.pop_back()
	if typeof(rec) != TYPE_DICTIONARY:
		return false
	undo_stack.append(rec)
	_restore_rec(rec, "after")
	var structural: bool = str(rec.get("kind", "")) == "doc"
	_after_history_change(structural)
	return true


func clear_content() -> void:
	if image == null:
		return
	_begin_pixel_edit()
	image.fill(Color(0, 0, 0, 0))
	_finish_pixel_edit()
	_refresh_composite()
	_clear_preview()
	queue_redraw()
	changed.emit()
	stroke_ended.emit()


func clear_frame_all_layers() -> void:
	if layers.is_empty():
		return
	var before := _begin_doc_edit()
	for lay in layers:
		(lay["frames"][current_frame] as Image).fill(Color(0, 0, 0, 0))
	_commit_doc_edit(before)
	_refresh_image_ref()
	_refresh_composite()
	_onion_dirty = true
	queue_redraw()
	changed.emit()
	stroke_ended.emit()


# ---------------------------------------------------------------------------
# 图层 API
# ---------------------------------------------------------------------------

func layer_count() -> int:
	return layers.size()


func current_layer_data() -> Dictionary:
	if layers.is_empty():
		return {}
	return layers[clampi(current_layer, 0, layers.size() - 1)]


func select_layer(idx: int) -> void:
	if idx < 0 or idx >= layers.size() or idx == current_layer:
		return
	_finish_active_if_needed()
	current_layer = idx
	_refresh_image_ref()
	_clear_preview()
	_move_clear()
	queue_redraw()
	layers_changed.emit()


func _finish_active_if_needed() -> void:
	if _active_rec != null:
		_finish_pixel_edit()


func add_layer(p_name: String = "") -> bool:
	if layers.size() >= MAX_LAYERS:
		return false
	var before := _begin_doc_edit()
	var fr: Array = []
	var n_frames: int = frame_count()
	for i in range(n_frames):
		fr.append(_src_blank())
	var nm := p_name if p_name != "" else "图层 %d" % (layers.size() + 1)
	layers.insert(clampi(current_layer + 1, 0, layers.size()), {"name": nm, "visible": true, "opacity": 1.0, "blend": "normal", "frames": fr})
	current_layer = clampi(current_layer + 1, 0, layers.size() - 1)
	_commit_doc_edit(before)
	_refresh_image_ref()
	_refresh_composite()
	_onion_dirty = true
	queue_redraw()
	layers_changed.emit()
	changed.emit()
	stroke_ended.emit()
	return true


func _layer_index_of(idx: int) -> int:
	return current_layer if idx < 0 else idx


func delete_layer(idx: int = -1) -> bool:
	if layers.size() <= 1:
		return false
	_finish_active_if_needed()
	var target: int = _layer_index_of(idx)
	if target < 0 or target >= layers.size():
		return false
	var before := _begin_doc_edit()
	layers.remove_at(target)
	current_layer = clampi(current_layer if current_layer <= target else current_layer - 1, 0, layers.size() - 1)
	_commit_doc_edit(before)
	_refresh_image_ref()
	_refresh_composite()
	_onion_dirty = true
	queue_redraw()
	layers_changed.emit()
	changed.emit()
	stroke_ended.emit()
	return true


func duplicate_layer(idx: int = -1) -> bool:
	if layers.size() >= MAX_LAYERS:
		return false
	_finish_active_if_needed()
	var target: int = _layer_index_of(idx)
	if target < 0 or target >= layers.size():
		return false
	var before := _begin_doc_edit()
	var src: Dictionary = layers[target]
	var fr: Array = []
	for f in src["frames"]:
		fr.append((f as Image).duplicate())
	layers.insert(target + 1, {"name": str(src.get("name", "图层")) + " 副本", "visible": bool(src.get("visible", true)), "opacity": float(src.get("opacity", 1.0)), "blend": str(src.get("blend", "normal")), "frames": fr})
	current_layer = clampi(target + 1, 0, layers.size() - 1)
	_commit_doc_edit(before)
	_refresh_image_ref()
	_refresh_composite()
	_onion_dirty = true
	queue_redraw()
	layers_changed.emit()
	changed.emit()
	stroke_ended.emit()
	return true


func move_layer(idx: int, delta: int) -> bool:
	_finish_active_if_needed()
	if idx < 0 or idx >= layers.size():
		return false
	var target: int = idx + delta
	if target < 0 or target >= layers.size():
		return false
	var before := _begin_doc_edit()
	var moving: Dictionary = layers[idx]
	layers.remove_at(idx)
	layers.insert(target, moving)
	if current_layer == idx:
		current_layer = target
	elif idx < current_layer and target >= current_layer:
		current_layer -= 1
	elif idx > current_layer and target <= current_layer:
		current_layer += 1
	_commit_doc_edit(before)
	_refresh_image_ref()
	_refresh_composite()
	_onion_dirty = true
	queue_redraw()
	layers_changed.emit()
	changed.emit()
	stroke_ended.emit()
	return true


func merge_down(idx: int = -1) -> bool:
	_finish_active_if_needed()
	var target: int = _layer_index_of(idx)
	if target <= 0 or target >= layers.size():
		return false
	var before := _begin_doc_edit()
	var upper: Dictionary = layers[target]
	var lower: Dictionary = layers[target - 1]
	var upper_frames: Array = upper["frames"]
	var lower_frames: Array = lower["frames"]
	var op: float = float(upper.get("opacity", 1.0))
	var bmode: String = str(upper.get("blend", "normal"))
	for f in range(lower_frames.size()):
		var di: Image = lower_frames[f]
		var si: Image = upper_frames[f]
		_apply_blend(di, si, op, bmode)
	layers.remove_at(target)
	current_layer = target - 1
	_commit_doc_edit(before)
	_refresh_image_ref()
	_refresh_composite()
	_onion_dirty = true
	queue_redraw()
	layers_changed.emit()
	changed.emit()
	stroke_ended.emit()
	return true


func set_layer_visible(idx: int, on: bool) -> void:
	if idx < 0 or idx >= layers.size():
		return
	if bool(layers[idx]["visible"]) == on:
		return
	var before := _begin_doc_edit()
	layers[idx]["visible"] = on
	_commit_doc_edit(before)
	_refresh_composite()
	_onion_dirty = true
	queue_redraw()
	layers_changed.emit()
	changed.emit()
	stroke_ended.emit()


func set_layer_opacity(idx: int, value: float, record: bool = true) -> void:
	if idx < 0 or idx >= layers.size():
		return
	var v: float = clampf(value, 0.0, 1.0)
	if absf(float(layers[idx]["opacity"]) - v) < 0.004:
		return
	var before = null
	if record:
		before = _begin_doc_edit()
	layers[idx]["opacity"] = v
	if record:
		_commit_doc_edit(before, "opacity:%d" % idx)
	else:
		# 拖动中只标记 dirty，松手时由界面调用 commit_layer_opacity
		_dirty_opacity_idx = idx
	_refresh_composite()
	_onion_dirty = true
	queue_redraw()
	layers_changed.emit()
	changed.emit()


func begin_layer_opacity_drag(idx: int) -> void:
	if idx < 0 or idx >= layers.size():
		return
	_opacity_drag_before = _doc_snapshot()
	_dirty_opacity_idx = idx


func end_layer_opacity_drag() -> void:
	if _opacity_drag_before == null:
		return
	var before: Dictionary = _opacity_drag_before
	_opacity_drag_before = null
	_commit_doc_edit(before, "opacity:%d" % maxi(_dirty_opacity_idx, 0))
	stroke_ended.emit()


func set_layer_blend(idx: int, mode: String) -> void:
	if idx < 0 or idx >= layers.size() or not (mode in BLENDS):
		return
	_finish_active_if_needed()
	if str(layers[idx].get("blend", "normal")) == mode:
		return
	var before := _begin_doc_edit()
	layers[idx]["blend"] = mode
	_commit_doc_edit(before)
	_refresh_composite()
	_onion_dirty = true
	queue_redraw()
	layers_changed.emit()
	changed.emit()
	stroke_ended.emit()


func rename_layer(idx: int, p_name: String) -> void:
	if idx < 0 or idx >= layers.size():
		return
	var nm := p_name.strip_edges()
	if nm == "":
		return
	var before := _begin_doc_edit()
	layers[idx]["name"] = nm.substr(0, 24)
	_commit_doc_edit(before)
	layers_changed.emit()
	changed.emit()
	stroke_ended.emit()


# ---------------------------------------------------------------------------
# 动画帧 API
# ---------------------------------------------------------------------------

func frame_count() -> int:
	if layers.is_empty():
		return 1
	return maxi((layers[0]["frames"] as Array).size(), 1)


func set_frame_index(idx: int) -> void:
	if idx < 0 or idx >= frame_count() or idx == current_frame:
		return
	_finish_active_if_needed()
	current_frame = idx
	_move_clear()
	_clear_preview()
	_refresh_image_ref()
	_refresh_composite()
	_invalidate_onion()
	queue_redraw()
	frames_changed.emit()
	changed.emit()
	stroke_ended.emit()


func add_frame(duplicate_current: bool = true) -> void:
	if frame_count() >= MAX_FRAMES:
		return
	_finish_active_if_needed()
	var before := _begin_doc_edit()
	for lay in layers:
		var fr: Array = lay["frames"]
		var img: Image
		if duplicate_current and current_frame >= 0 and current_frame < fr.size():
			img = (fr[current_frame] as Image).duplicate()
		else:
			img = _src_blank()
		fr.insert(clampi(current_frame + 1, 0, fr.size()), img)
	current_frame = clampi(current_frame + 1, 0, frame_count() - 1)
	_commit_doc_edit(before)
	_refresh_image_ref()
	_refresh_composite()
	_clear_preview()
	_invalidate_onion()
	queue_redraw()
	frames_changed.emit()
	changed.emit()
	stroke_ended.emit()


func move_frame(idx: int, delta: int) -> bool:
	_finish_active_if_needed()
	var n: int = frame_count()
	if idx < 0 or idx >= n:
		return false
	var target: int = idx + delta
	if target < 0 or target >= n or target == idx:
		return false
	var before := _begin_doc_edit()
	for lay in layers:
		var fr: Array = lay["frames"]
		var tmp = fr[idx]
		fr[idx] = fr[target]
		fr[target] = tmp
	current_frame = target
	_commit_doc_edit(before)
	_refresh_image_ref()
	_refresh_composite()
	_clear_preview()
	_invalidate_onion()
	queue_redraw()
	frames_changed.emit()
	changed.emit()
	stroke_ended.emit()
	return true


func delete_frame(idx: int = -1) -> bool:
	if frame_count() <= 1:
		return false
	_finish_active_if_needed()
	var target: int = current_frame if idx < 0 else idx
	if target < 0 or target >= frame_count():
		return false
	var before := _begin_doc_edit()
	for lay in layers:
		(lay["frames"] as Array).remove_at(target)
	current_frame = clampi(current_frame if current_frame <= target else current_frame - 1, 0, frame_count() - 1)
	_commit_doc_edit(before)
	_refresh_image_ref()
	_refresh_composite()
	_clear_preview()
	_invalidate_onion()
	queue_redraw()
	frames_changed.emit()
	changed.emit()
	stroke_ended.emit()
	return true


# ---------------------------------------------------------------------------
# 调色板 / 对称 / 洋葱皮 / 缩放
# ---------------------------------------------------------------------------

func add_palette_color(c: Color) -> void:
	for old in palette:
		if (old as Color).to_rgba32() == c.to_rgba32():
			return
	palette.append(c)
	stroke_ended.emit()


func remove_palette_color(c: Color) -> void:
	if palette.size() <= 1:
		return
	for i in range(palette.size()):
		if (palette[i] as Color).to_rgba32() == c.to_rgba32():
			palette.remove_at(i)
			stroke_ended.emit()
			return


func reset_palette() -> void:
	palette = PALETTE.duplicate()
	stroke_ended.emit()


func set_palette_preset(preset: String) -> bool:
	if not PALETTE_PRESETS.has(preset):
		return false
	var src: Array = PALETTE_PRESETS[preset]
	palette = []
	for c in src:
		palette.append(c)
	stroke_ended.emit()
	return true


func set_fps(v: float) -> void:
	fps = clampf(v, 1.0, 24.0)
	stroke_ended.emit()


func set_symmetry_x(on: bool) -> void:
	symmetry_x = on


func set_symmetry_y(on: bool) -> void:
	symmetry_y = on


func set_onion_skin(on: bool) -> void:
	onion_skin = on
	_onion_dirty = true
	queue_redraw()


func _ensure_onion() -> void:
	_onion_dirty = false
	_onion_texture = null
	_onion_next_texture = null
	if not onion_skin:
		return
	var n: int = frame_count()
	if current_frame > 0:
		var prev: Image = _tint_onion(_composite_at(current_frame - 1), onion_prev_tint)
		_onion_texture = ImageTexture.create_from_image(prev)
	if current_frame < n - 1:
		var nxt: Image = _tint_onion(_composite_at(current_frame + 1), onion_next_tint)
		_onion_next_texture = ImageTexture.create_from_image(nxt)


func _tint_onion(img: Image, tint: Color) -> Image:
	var data: PackedByteArray = img.get_data()
	var i: int = 0
	var total: int = data.size()
	while i < total:
		if data[i + 3] != 0:
			data[i] = int(clampf(round(float(data[i]) * 0.3 + tint.r * 255.0 * 0.7), 0.0, 255.0))
			data[i + 1] = int(clampf(round(float(data[i + 1]) * 0.3 + tint.g * 255.0 * 0.7), 0.0, 255.0))
			data[i + 2] = int(clampf(round(float(data[i + 2]) * 0.3 + tint.b * 255.0 * 0.7), 0.0, 255.0))
			data[i + 3] = int(clampf(round(float(data[i + 3]) * 0.45), 0.0, 255.0))
		i += 4
	img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, data)
	return img


func zoom_level() -> float:
	return float(_layout()["scale"])


func zoom_to_fit() -> void:
	view_zoom = 0.0
	view_pan = Vector2.ZERO
	queue_redraw()
	view_changed.emit()


func zoom_in() -> void:
	_zoom_at(1.25, size * 0.5)


func zoom_out() -> void:
	_zoom_at(0.8, size * 0.5)


func _clamp_pan() -> void:
	if view_zoom <= 0.0:
		view_pan = Vector2.ZERO
		return
	var cs: Vector2 = Vector2(float(pixel_width), float(pixel_height)) * view_zoom
	var base_origin: Vector2 = ((size - cs) * 0.5).floor()
	var min_origin: Vector2 = cs * -1.0 + Vector2(40.0, 40.0)
	var max_origin: Vector2 = size - Vector2(40.0, 40.0)
	view_pan.x = clampf(view_pan.x, min_origin.x - base_origin.x, max_origin.x - base_origin.x)
	view_pan.y = clampf(view_pan.y, min_origin.y - base_origin.y, max_origin.y - base_origin.y)


func _zoom_at(factor: float, anchor: Vector2) -> void:
	if not allow_zoom_pan:
		return
	var lay: Dictionary = _layout()
	var cur: float = float(lay["scale"])
	var origin: Vector2 = lay["origin"]
	var target: float = clampf(cur * factor, 0.5, 64.0)
	if absf(target - cur) < 0.0001:
		return
	var rel: Vector2 = (anchor - origin) / maxf(cur, 0.0001)
	var new_base_origin: Vector2 = ((size - Vector2(float(pixel_width), float(pixel_height)) * target) * 0.5).floor()
	view_zoom = target
	view_pan = anchor - rel * target - new_base_origin
	_clamp_pan()
	queue_redraw()
	view_changed.emit()


func set_tool(t: String) -> void:
	if not (t in TOOLS):
		return
	_finish_active_if_needed()
	if _moving:
		_commit_move()
	if tool == "select" and t != "select" and has_sel:
		pass
	tool = t
	_clear_preview()
	queue_redraw()


func set_color(c: Color) -> void:
	color = c


func set_secondary_color(c: Color) -> void:
	secondary_color = c


func set_brush_size(n: int) -> void:
	brush_size = clampi(n, 1, 16)


func set_grid_visible(on: bool) -> void:
	show_grid = on
	queue_redraw()


# ---------------------------------------------------------------------------
# 选区与变换
# ---------------------------------------------------------------------------

func _sel_clamped(r: Rect2i) -> Rect2i:
	var x0: int = clampi(r.position.x, 0, pixel_width - 1)
	var y0: int = clampi(r.position.y, 0, pixel_height - 1)
	var x1: int = clampi(r.end.x, x0 + 1, pixel_width)
	var y1: int = clampi(r.end.y, y0 + 1, pixel_height)
	return Rect2i(x0, y0, x1 - x0, y1 - y0)


func has_selection() -> bool:
	return has_sel and sel_rect.size.x > 0 and sel_rect.size.y > 0


func selection_rect() -> Rect2i:
	return sel_rect if has_selection() else Rect2i()


func set_selection(r: Rect2i, emit: bool = true) -> void:
	_finish_active_if_needed()
	if r.size.x <= 0 or r.size.y <= 0:
		clear_selection(emit)
		return
	sel_rect = _sel_clamped(r)
	has_sel = true
	queue_redraw()
	if emit:
		selection_changed.emit()


func select_all() -> void:
	set_selection(Rect2i(0, 0, pixel_width, pixel_height))


func clear_selection(emit: bool = true) -> void:
	if not has_sel:
		return
	has_sel = false
	sel_rect = Rect2i()
	queue_redraw()
	if emit:
		selection_changed.emit()


func _region_for_transform() -> Rect2i:
	if has_selection():
		return sel_rect
	return Rect2i(0, 0, pixel_width, pixel_height)


func copy_selection() -> bool:
	if image == null:
		return false
	var r: Rect2i = _region_for_transform()
	if r.size.x <= 0 or r.size.y <= 0:
		return false
	var part: Image = image.get_region(r)
	clipboard = {"img": part}
	return true


func cut_selection() -> bool:
	if not copy_selection():
		return false
	if has_selection():
		delete_selection()
	return true


func delete_selection() -> bool:
	if not has_selection() or image == null:
		return false
	_begin_pixel_edit()
	image.fill_rect(sel_rect, Color(0, 0, 0, 0))
	_finish_pixel_edit()
	_refresh_composite()
	queue_redraw()
	changed.emit()
	stroke_ended.emit()
	return true


func _blit_clipped(dst: Image, src: Image, dest_pos: Vector2i) -> void:
	var sw: int = src.get_width()
	var sh: int = src.get_height()
	var dw: int = dst.get_width()
	var dh: int = dst.get_height()
	var sx0: int = maxi(0, -dest_pos.x)
	var sy0: int = maxi(0, -dest_pos.y)
	var sx1: int = mini(sw, dw - dest_pos.x)
	var sy1: int = mini(sh, dh - dest_pos.y)
	if sx1 <= sx0 or sy1 <= sy0:
		return
	var part: Image = src.get_region(Rect2i(sx0, sy0, sx1 - sx0, sy1 - sy0))
	dst.blit_rect(part, Rect2i(0, 0, part.get_width(), part.get_height()), dest_pos + Vector2i(sx0, sy0))


func paste() -> bool:
	if image == null or clipboard.is_empty():
		return false
	var cimg = clipboard.get("img", null)
	if not (cimg is Image) or (cimg as Image).is_empty():
		return false
	var src: Image = cimg
	var pos := Vector2i(0, 0)
	if has_selection():
		pos = sel_rect.position
	else:
		pos = Vector2i(maxi(0, (pixel_width - src.get_width()) / 2), maxi(0, (pixel_height - src.get_height()) / 2))
	pos = Vector2i(clampi(pos.x, 0, maxi(0, pixel_width - 1)), clampi(pos.y, 0, maxi(0, pixel_height - 1)))
	_begin_pixel_edit()
	_blit_clipped(image, src, pos)
	_finish_pixel_edit()
	sel_rect = _sel_clamped(Rect2i(pos, src.get_size()))
	has_sel = true
	_refresh_composite()
	queue_redraw()
	selection_changed.emit()
	changed.emit()
	stroke_ended.emit()
	return true


func clear_clipboard() -> void:
	clipboard = {}


func _transform_region(flip_h_flag: bool, flip_v_flag: bool) -> bool:
	if image == null:
		return false
	var r: Rect2i = _region_for_transform()
	_begin_pixel_edit()
	var part: Image = image.get_region(r)
	if flip_h_flag:
		part.flip_x()
	if flip_v_flag:
		part.flip_y()
	_blit_clipped(image, part, r.position)
	_finish_pixel_edit()
	_refresh_composite()
	queue_redraw()
	changed.emit()
	stroke_ended.emit()
	return true


func flip_h() -> bool:
	return _transform_region(true, false)


func flip_v() -> bool:
	return _transform_region(false, true)


func rotate90_cw() -> bool:
	if image == null:
		return false
	if not has_selection():
		return _rotate_canvas_cw()
	var r: Rect2i = sel_rect
	_begin_pixel_edit()
	var src: Image = image.get_region(r)
	var rotated := _rotate_image_cw(src)
	image.fill_rect(r, Color(0, 0, 0, 0))
	_blit_clipped(image, rotated, r.position)
	_finish_pixel_edit()
	_refresh_composite()
	queue_redraw()
	changed.emit()
	stroke_ended.emit()
	return true


func _rotate_image_cw(src: Image) -> Image:
	var sw: int = src.get_width()
	var sh: int = src.get_height()
	var out := Image.create(sh, sw, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	for y in range(sh):
		for x in range(sw):
			out.set_pixel(sh - 1 - y, x, src.get_pixel(x, y))
	return out


func _rotate_canvas_cw() -> bool:
	_finish_active_if_needed()
	var before := _begin_doc_edit()
	var rotated_layers: Array = []
	for lay in layers:
		var fr: Array = []
		for f in lay["frames"]:
			fr.append(_rotate_image_cw(f))
		rotated_layers.append({"name": lay["name"], "visible": lay["visible"], "opacity": lay["opacity"], "frames": fr})
	var ow: int = pixel_width
	pixel_width = pixel_height
	pixel_height = ow
	layers = rotated_layers
	has_sel = false
	sel_rect = Rect2i()
	_commit_doc_edit(before)
	_refresh_image_ref()
	_refresh_composite()
	_onion_dirty = true
	_clear_preview()
	queue_redraw()
	frames_changed.emit()
	layers_changed.emit()
	changed.emit()
	stroke_ended.emit()
	return true


# ---------------------------------------------------------------------------
# 坐标 / 布局
# ---------------------------------------------------------------------------

func _layout() -> Dictionary:
	var avail: Vector2 = size
	if avail.x <= 2.0 or avail.y <= 2.0:
		return {"scale": 1.0, "origin": Vector2.ZERO, "rect": Rect2(0, 0, pixel_width, pixel_height)}
	if view_zoom > 0.0:
		var zs: float = view_zoom
		var zsize: Vector2 = Vector2(float(pixel_width), float(pixel_height)) * zs
		var zorigin: Vector2 = ((avail - zsize) * 0.5).floor() + view_pan
		return {"scale": zs, "origin": zorigin, "rect": Rect2(zorigin, zsize)}
	var pad: float = 6.0
	var raw_scale: float = minf((avail.x - pad * 2.0) / float(pixel_width), (avail.y - pad * 2.0) / float(pixel_height))
	var sc: float = maxf(1.0, floorf(raw_scale))
	if raw_scale < 1.0:
		sc = raw_scale
	var dest_size: Vector2 = Vector2(float(pixel_width), float(pixel_height)) * sc
	var origin: Vector2 = ((avail - dest_size) * 0.5).floor()
	return {"scale": sc, "origin": origin, "rect": Rect2(origin, dest_size)}


func _pos_to_px(pos: Vector2) -> Vector2i:
	var lay: Dictionary = _layout()
	var sc: float = float(lay["scale"])
	if sc <= 0.0001:
		return Vector2i(-1, -1)
	var origin: Vector2 = lay["origin"]
	return Vector2i(int(floor((pos.x - origin.x) / sc)), int(floor((pos.y - origin.y) / sc)))


func _in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < pixel_width and p.y < pixel_height


func _clamp_px(p: Vector2i) -> Vector2i:
	return Vector2i(clampi(p.x, 0, pixel_width - 1), clampi(p.y, 0, pixel_height - 1))


func _px_rect_to_screen(r: Rect2i) -> Rect2:
	var lay: Dictionary = _layout()
	var sc: float = float(lay["scale"])
	var origin: Vector2 = lay["origin"]
	return Rect2(origin + Vector2(r.position) * sc, Vector2(r.size) * sc)


# ---------------------------------------------------------------------------
# 绘制
# ---------------------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), bg_color, true)
	var lay: Dictionary = _layout()
	var sc: float = float(lay["scale"])
	var origin: Vector2 = lay["origin"]
	var dest := Rect2(origin, Vector2(float(pixel_width), float(pixel_height)) * sc)
	# 透明底棋盘格：缓存成 16×16 可平铺纹理，一次绘制（原先每帧要画上千个 draw_rect）
	if _checker_tex == null:
		var cimg := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		cimg.fill(Color("#121419"))
		for cy in range(2):
			for cx in range(2):
				if (cx + cy) % 2 == 1:
					cimg.fill_rect(Rect2i(cx * 8, cy * 8, 8, 8), Color("#1A1D24"))
		_checker_tex = ImageTexture.create_from_image(cimg)
	draw_texture_rect(_checker_tex, dest, true)
	if onion_skin and frame_count() > 1:
		if _onion_dirty:
			_ensure_onion()
		if _onion_texture != null:
			draw_texture_rect(_onion_texture, dest, false)
		if _onion_next_texture != null:
			draw_texture_rect(_onion_next_texture, dest, false)
	if texture != null:
		draw_texture_rect(texture, dest, false)
	if _drawing and _preview_texture != null and _preview_image != null:
		# 形状/渐变预览需要叠在其他图层之上，直接画预览合成图
		draw_texture_rect(_preview_texture, dest, false)
	if _moving and _move_buf_tex != null:
		var mpos := origin + Vector2(_move_origin + _move_offset) * sc
		var msize := Vector2(_move_buf.get_width(), _move_buf.get_height()) * sc
		draw_texture_rect(_move_buf_tex, Rect2(mpos, msize), false)
		draw_rect(Rect2(mpos, msize), Color(1, 1, 1, 0.55), false, 1.0)
	if show_grid and sc >= 4.0:
		# 网格改成「一格 / 八格」两张平铺纹理，共 2 次绘制调用：
		# 原来是每个像素一条线（96×96 就是 190 条 / 帧），无显卡软渲染时这是最大的帧率杀手。
		var fine: Texture2D = _grid_tile(sc, 1, 0.05)
		if fine != null:
			draw_texture_rect(fine, dest, true)
		if not UIKit.perf_low:
			var bold: Texture2D = _grid_tile(sc, 8, 0.11)
			if bold != null:
				draw_texture_rect(bold, dest, true)
	draw_rect(dest, Color(1, 1, 1, 0.16), false, 1.0)
	if symmetry_x:
		var sx: float = dest.position.x + dest.size.x * 0.5
		_dashed_line(Vector2(sx, dest.position.y), Vector2(sx, dest.end.y), Color(0.96, 0.62, 0.05, 0.85), 6.0)
	if symmetry_y:
		var sy: float = dest.position.y + dest.size.y * 0.5
		_dashed_line(Vector2(dest.position.x, sy), Vector2(dest.end.x, sy), Color(0.96, 0.62, 0.05, 0.85), 6.0)
	if has_sel:
		var sr: Rect2 = _px_rect_to_screen(sel_rect)
		_dashed_rect(sr, Color(0, 0, 0, 0.85), 4.0)
		_dashed_rect(sr.grow(-1.0), Color(1, 1, 1, 0.95), 4.0)
	if not _drawing and not _moving and not _panning and _in_bounds(_hover_px) and tool in ["pen", "eraser", "line", "rect", "ellipse", "picker"]:
		var bn: int = 1 if tool == "picker" else maxi(1, brush_size)
		var boff: int = -int(bn / 2)
		var hr := Rect2(origin + Vector2(_hover_px.x + boff, _hover_px.y + boff) * sc, Vector2(bn, bn) * sc)
		draw_rect(hr.grow(1.0), Color(0, 0, 0, 0.65), false, 2.0)
		draw_rect(hr, Color(1, 1, 1, 0.9), false, 1.0)


var _grid_tex: Dictionary = {}


## 生成（并缓存）一个 tile×tile 的网格单元：右 / 下各一条 1px 线，靠平铺拼出整张网格
func _grid_tile(zoom: float, every: int, alpha: float) -> Texture2D:
	var key: String = "%.3f|%d|%.2f" % [zoom, every, alpha]
	if _grid_tex.has(key):
		return _grid_tex[key]
	var side: int = maxi(2, int(round(zoom * float(every))))
	var img := Image.create(side, side, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var col := Color(1, 1, 1, alpha)
	img.fill_rect(Rect2i(side - 1, 0, 1, side), col)
	img.fill_rect(Rect2i(0, side - 1, side, 1), col)
	var tex := ImageTexture.create_from_image(img)
	if _grid_tex.size() > 24:
		_grid_tex = {}
	_grid_tex[key] = tex
	return tex


func _dashed_line(a: Vector2, b: Vector2, col: Color, dash: float) -> void:
	var length: float = a.distance_to(b)
	if length <= 0.01:
		return
	var dir: Vector2 = (b - a) / length
	var t: float = 0.0
	var on: bool = true
	while t < length:
		var seg: float = minf(dash, length - t)
		if on:
			draw_line(a + dir * t, a + dir * (t + seg), col, 1.5)
		t += seg
		on = not on


func _dashed_rect(r: Rect2, col: Color, dash: float) -> void:
	var corners := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position]
	for i in range(4):
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[i + 1]
		var length: float = a.distance_to(b)
		if length <= 0.01:
			continue
		var dir: Vector2 = (b - a) / length
		var t: float = 0.0
		var on: bool = true
		while t < length:
			var seg: float = minf(dash, length - t)
			if on:
				draw_line(a + dir * t, a + dir * (t + seg), col, 1.5)
			t += seg
			on = not on


func _same_color(a: Color, b: Color) -> bool:
	return a.to_rgba32() == b.to_rgba32()


func _mirror_points(px: int, py: int) -> Array:
	var out: Array = [Vector2i(px, py)]
	if symmetry_x:
		out.append(Vector2i(pixel_width - 1 - px, py))
	if symmetry_y:
		out.append(Vector2i(px, pixel_height - 1 - py))
	if symmetry_x and symmetry_y:
		out.append(Vector2i(pixel_width - 1 - px, pixel_height - 1 - py))
	return out


func _stamp(img: Image, x: int, y: int, c: Color) -> void:
	var n: int = maxi(1, brush_size)
	var off0: int = -int(n / 2)
	var off1: int = off0 + n - 1
	var iw: int = img.get_width()
	var ih: int = img.get_height()
	for dy in range(off0, off1 + 1):
		for dx in range(off0, off1 + 1):
			var bx: int = x + dx
			var by: int = y + dy
			if bx < 0 or by < 0 or bx >= iw or by >= ih:
				continue
			for p in _mirror_points(bx, by):
				if p.x < 0 or p.y < 0 or p.x >= iw or p.y >= ih:
					continue
				if c.a <= 0.001:
					img.set_pixel(p.x, p.y, Color(0, 0, 0, 0))
				else:
					img.set_pixel(p.x, p.y, c)


func _line_px(img: Image, a: Vector2i, b: Vector2i, c: Color) -> void:
	var x: int = a.x
	var y: int = a.y
	var dx: int = absi(b.x - a.x)
	var dy: int = -absi(b.y - a.y)
	var sx: int = 1 if a.x < b.x else -1
	var sy: int = 1 if a.y < b.y else -1
	var err: int = dx + dy
	var guard: int = 0
	while guard < 4096:
		guard += 1
		_stamp(img, x, y, c)
		if x == b.x and y == b.y:
			break
		var e2: int = 2 * err
		if e2 >= dy:
			err += dy
			x += sx
		if e2 <= dx:
			err += dx
			y += sy


func _rect_px(img: Image, a: Vector2i, b: Vector2i, c: Color, filled: bool) -> void:
	var x0: int = mini(a.x, b.x)
	var x1: int = maxi(a.x, b.x)
	var y0: int = mini(a.y, b.y)
	var y1: int = maxi(a.y, b.y)
	if filled:
		for py in range(y0, y1 + 1):
			for px in range(x0, x1 + 1):
				_stamp(img, px, py, c)
		return
	for px in range(x0, x1 + 1):
		_stamp(img, px, y0, c)
		_stamp(img, px, y1, c)
	for py in range(y0, y1 + 1):
		_stamp(img, x0, py, c)
		_stamp(img, x1, py, c)


func _ellipse_px(img: Image, a: Vector2i, b: Vector2i, c: Color, filled: bool) -> void:
	var x0: int = mini(a.x, b.x)
	var x1: int = maxi(a.x, b.x)
	var y0: int = mini(a.y, b.y)
	var y1: int = maxi(a.y, b.y)
	var cx: float = (float(x0) + float(x1) + 1.0) * 0.5
	var cy: float = (float(y0) + float(y1) + 1.0) * 0.5
	var rx: float = maxf((float(x1 - x0) + 1.0) * 0.5, 1.0)
	var ry: float = maxf((float(y1 - y0) + 1.0) * 0.5, 1.0)
	for py in range(y0, y1 + 1):
		for px in range(x0, x1 + 1):
			var nx: float = (float(px) + 0.5 - cx) / rx
			var ny: float = (float(py) + 0.5 - cy) / ry
			if nx * nx + ny * ny > 1.0:
				continue
			if filled:
				_stamp(img, px, py, c)
				continue
			var border: bool = false
			var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
			for off: Vector2i in dirs:
				var qx: int = px + off.x
				var qy: int = py + off.y
				var qnx: float = (float(qx) + 0.5 - cx) / rx
				var qny: float = (float(qy) + 0.5 - cy) / ry
				if qnx * qnx + qny * qny > 1.0:
					border = true
					break
			if border:
				_stamp(img, px, py, c)


func _flood_fill(start: Vector2i, c: Color) -> void:
	var target: Color = image.get_pixel(start.x, start.y)
	if _same_color(target, c):
		return
	var fill_col: Color = c if c.a > 0.001 else Color(0, 0, 0, 0)
	var region := Rect2i(0, 0, pixel_width, pixel_height)
	if has_sel:
		region = sel_rect
	if not region.has_point(start):
		return
	var w: int = pixel_width
	var h: int = pixel_height
	var stack: Array = [start]
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(w * h)
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		if p.x < region.position.x or p.y < region.position.y or p.x >= region.end.x or p.y >= region.end.y:
			continue
		var idx: int = p.y * w + p.x
		if seen[idx] != 0:
			continue
		seen[idx] = 1
		if not _same_color(image.get_pixel(p.x, p.y), target):
			continue
		for mp in _mirror_points(p.x, p.y):
			if mp.x >= region.position.x and mp.y >= region.position.y and mp.x < region.end.x and mp.y < region.end.y:
				image.set_pixel(mp.x, mp.y, fill_col)
		stack.append(Vector2i(p.x + 1, p.y))
		stack.append(Vector2i(p.x - 1, p.y))
		stack.append(Vector2i(p.x, p.y + 1))
		stack.append(Vector2i(p.x, p.y - 1))


func _gradient_px(img: Image, a: Vector2i, b: Vector2i, c1: Color, c2: Color) -> void:
	var region: Rect2i = sel_rect if has_sel else Rect2i(0, 0, pixel_width, pixel_height)
	var vx: float = float(b.x - a.x)
	var vy: float = float(b.y - a.y)
	var len2: float = vx * vx + vy * vy
	if len2 < 0.00001:
		for py in range(region.position.y, region.end.y):
			for px in range(region.position.x, region.end.x):
				img.set_pixel(px, py, c1)
		return
	var ax: float = float(a.x) + 0.5
	var ay: float = float(a.y) + 0.5
	for py in range(region.position.y, region.end.y):
		if py < 0 or py >= img.get_height():
			continue
		for px in range(region.position.x, region.end.x):
			if px < 0 or px >= img.get_width():
				continue
			var t: float = clampf(((float(px) + 0.5 - ax) * vx + (float(py) + 0.5 - ay) * vy) / len2, 0.0, 1.0)
			if gradient_dither:
				var th: float = (float(BAYER4[(py % 4) * 4 + (px % 4)]) + 0.5) / 16.0
				img.set_pixel(px, py, c2 if t > th else c1)
			else:
				img.set_pixel(px, py, c1.lerp(c2, t))


func _apply_shape(img: Image, a: Vector2i, b: Vector2i, c: Color) -> void:
	if tool == "line":
		_line_px(img, a, b, c)
	elif tool == "rect":
		_rect_px(img, a, b, c, fill_shapes)
	elif tool == "ellipse":
		_ellipse_px(img, a, b, c, fill_shapes)
	elif tool == "gradient":
		_gradient_px(img, a, b, _stroke_color, _stroke_color2)


func _clear_preview() -> void:
	_preview_image = null
	_preview_texture = null


func _refresh_preview() -> void:
	if _shape_start.x < 0 or _shape_cur.x < 0:
		return
	_preview_image = image.duplicate()
	_apply_shape(_preview_image, _shape_start, _shape_cur, _stroke_color)
	_preview_texture = ImageTexture.create_from_image(_composite_with_override(_preview_image))
	queue_redraw()


func _refresh_canvas() -> void:
	_refresh_composite()
	_clear_preview()
	queue_redraw()


func _move_clear() -> void:
	_moving = false
	_move_buf = null
	_move_buf_tex = null
	_move_offset = Vector2i.ZERO


func _commit_move() -> void:
	if not _moving or _move_buf == null:
		_move_clear()
		return
	var target: Vector2i = _move_origin + _move_offset
	_blit_clipped(image, _move_buf, target)
	_move_clear()
	_finish_pixel_edit()
	_refresh_composite()
	queue_redraw()
	changed.emit()
	stroke_ended.emit()


# ---------------------------------------------------------------------------
# 输入
# ---------------------------------------------------------------------------

func _process(_delta: float) -> void:
	# 静止长按也能触发取色（不依赖 drag 事件）；只在有这种待判定手势时才跑
	if _touch_points.size() != 1 or _touch_hold_done or _panning or _touch_start_ms <= 0:
		set_process(false)
		return
	if Time.get_ticks_msec() - _touch_start_ms >= 450:
		var pos: Vector2 = _touch_points.values()[0]
		if pos.distance_to(_touch_start_pos) <= 12.0:
			_touch_hold_done = true
			_touch_pick_at(pos)


func _touch_pair_dist() -> float:
	var pts: Array = _touch_points.values()
	if pts.size() < 2:
		return 0.0
	return maxf(float((pts[0] as Vector2).distance_to(pts[1] as Vector2)), 0.001)


func _touch_pair_mid() -> Vector2:
	var pts: Array = _touch_points.values()
	if pts.size() < 2:
		return Vector2.ZERO
	return ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5


func _end_touch_stroke() -> void:
	if _drawing:
		var pos: Vector2 = _touch_start_pos
		if not _touch_points.is_empty():
			pos = _touch_points.values()[0]
		_on_release(pos)


func _touch_pick_at(pos: Vector2) -> void:
	_end_touch_stroke()
	# 长按取色结束后，允许这根手指继续拖动平移视图（不影响正常单指绘制）
	if not _touch_points.is_empty():
		_touch_pan_mode = true
	if undo_stack.size() > _touch_before_undo:
		undo()
	var p: Vector2i = _pos_to_px(pos)
	if _in_bounds(p):
		var comp: Image = _composite_at(current_frame)
		var pc: Color = comp.get_pixel(p.x, p.y)
		if pc.a > 0.001:
			color = pc
			color_picked.emit(pc)
	queue_redraw()


func _handle_touch(st: InputEventScreenTouch) -> void:
	if st.pressed:
		_touch_points[st.index] = st.position
		if _touch_points.size() == 1:
			_touch_start_pos = st.position
			_touch_start_ms = Time.get_ticks_msec()
			set_process(true)
			_touch_hold_done = false
			_touch_before_undo = undo_stack.size()
			_pan_last = st.position
			if tool == "hand":
				_panning = true
				if allow_zoom_pan and view_zoom <= 0.0:
					view_zoom = zoom_level()
			else:
				_on_press(st.position, false, false)
		else:
			_end_touch_stroke()
			# 双指手势第一指落下造成的单点误画要撤销，缩放/平移不污染画布
			if undo_stack.size() > _touch_before_undo:
				undo()
			_touch_before_undo = undo_stack.size()
			_panning = false
			_touch_hold_done = true
			_touch_pan_mode = true
			_touch_pinch_dist = _touch_pair_dist()
			_touch_pinch_mid = _touch_pair_mid()
	else:
		_touch_points.erase(st.index)
		if _touch_points.is_empty():
			_end_touch_stroke()
			set_process(false)
			_panning = false
			_touch_hold_done = false
			_touch_pan_mode = false
			_touch_start_ms = 0
		else:
			_touch_pinch_dist = _touch_pair_dist()
			_touch_pinch_mid = _touch_pair_mid()
			# 双指松一指后恢复单指平移时，同步锚点避免画布瞬间跳变
			var rem: Array = _touch_points.values()
			if not rem.is_empty():
				_pan_last = rem[0] as Vector2


func _handle_touch_drag(sd: InputEventScreenDrag) -> void:
	if not _touch_points.has(sd.index):
		_touch_points[sd.index] = sd.position
	else:
		_touch_points[sd.index] = sd.position
	# 单指拖过阈值只是「开始画一笔」，用于取消长按取色候选，不能切换成平移模式
	if _touch_points.size() == 1 and not _touch_hold_done:
		if sd.position.distance_to(_touch_start_pos) > 12.0:
			_touch_hold_done = true
	if _touch_points.size() >= 2:
		_end_touch_stroke()
		_panning = false
		_touch_pan_mode = true
		var d: float = _touch_pair_dist()
		var m: Vector2 = _touch_pair_mid()
		if allow_zoom_pan:
			if _touch_pinch_dist > 1.0 and d > 1.0:
				_zoom_at(d / _touch_pinch_dist, m)
			if _touch_pinch_mid != Vector2.ZERO:
				view_pan += m - _touch_pinch_mid
				_clamp_pan()
				queue_redraw()
				view_changed.emit()
		_touch_pinch_dist = d
		_touch_pinch_mid = m
		return
	if _panning or _touch_pan_mode:
		if _drawing:
			_end_touch_stroke()
		if allow_zoom_pan:
			if view_zoom <= 0.0:
				view_zoom = zoom_level()
			view_pan += sd.position - _pan_last
			_pan_last = sd.position
			_clamp_pan()
			queue_redraw()
			view_changed.emit()
		return
	_on_drag(sd.position)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_last_touch_ms = Time.get_ticks_msec()
		_handle_touch(event as InputEventScreenTouch)
		accept_event()
		return
	if event is InputEventScreenDrag:
		_last_touch_ms = Time.get_ticks_msec()
		_handle_touch_drag(event as InputEventScreenDrag)
		accept_event()
		return
	# 忽略由触屏模拟出的重复鼠标事件，避免双份落笔
	if Time.get_ticks_msec() - _last_touch_ms < 350:
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.keycode == KEY_SPACE:
			_space_down = key.pressed
			accept_event()
			return
		if key.pressed and not key.echo and _handle_key(key):
			accept_event()
		return
	if event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		if allow_zoom_pan:
			_zoom_at(mg.factor, mg.position)
			accept_event()
		return
	if event is InputEventPanGesture:
		var pg := event as InputEventPanGesture
		if allow_zoom_pan and (view_zoom > 0.0 or _panning):
			if view_zoom <= 0.0:
				view_zoom = zoom_level()
			view_pan -= pg.delta * 12.0
			_clamp_pan()
			queue_redraw()
			view_changed.emit()
			accept_event()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			if allow_zoom_pan:
				_zoom_at(1.25, mb.position)
				accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			if allow_zoom_pan:
				_zoom_at(0.8, mb.position)
				accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			if allow_zoom_pan:
				_panning = mb.pressed
				_pan_last = mb.position
				if mb.pressed and view_zoom <= 0.0:
					view_zoom = zoom_level()
				accept_event()
			return
		if (mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT) and _space_down:
			if allow_zoom_pan:
				_panning = mb.pressed
				_pan_last = mb.position
				if mb.pressed and view_zoom <= 0.0:
					view_zoom = zoom_level()
				accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			var secondary: bool = mb.button_index == MOUSE_BUTTON_RIGHT
			if tool == "hand" or (secondary and tool == "hand"):
				if allow_zoom_pan:
					_panning = mb.pressed
					_pan_last = mb.position
					if mb.pressed and view_zoom <= 0.0:
						view_zoom = zoom_level()
					accept_event()
				return
			if secondary and tool in ["picker", "select", "move"]:
				return
			if mb.pressed:
				grab_focus()
				_on_press(mb.position, secondary, mb.alt_pressed)
			else:
				_on_release(mb.position)
			accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _panning:
			if view_zoom <= 0.0:
				view_zoom = zoom_level()
			view_pan += mm.relative
			_clamp_pan()
			queue_redraw()
			view_changed.emit()
			accept_event()
			return
		_emit_hover(mm.position)
		var held: bool = (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 or (mm.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0
		if _moving:
			_on_drag(mm.position)
			accept_event()
			return
		if _drawing and held and tool in ["pen", "eraser", "line", "rect", "ellipse", "gradient", "select"]:
			_on_drag(mm.position)
			accept_event()


func _handle_key(key: InputEventKey) -> bool:
	var ctrl: bool = key.ctrl_pressed or key.meta_pressed
	var kc: int = key.keycode
	if ctrl:
		match kc:
			KEY_Z:
				if key.shift_pressed:
					redo()
				else:
					undo()
				return true
			KEY_Y:
				redo()
				return true
			KEY_C:
				copy_selection()
				return true
			KEY_X:
				cut_selection()
				return true
			KEY_V:
				paste()
				return true
			KEY_A:
				select_all()
				return true
			KEY_S:
				return false
		return false
	match kc:
		KEY_DELETE, KEY_BACKSPACE:
			if has_selection():
				delete_selection()
				return true
		KEY_ESCAPE:
			if has_selection():
				clear_selection()
				return true
		KEY_X:
			# 交换主色 / 副色
			var tmp: Color = color
			color = secondary_color
			secondary_color = tmp
			color_picked.emit(color)
			queue_redraw()
			return true
		KEY_B:
			set_tool("pen")
			return true
		KEY_E:
			set_tool("eraser")
			return true
		KEY_G:
			set_tool("fill")
			return true
		KEY_L:
			set_tool("line")
			return true
		KEY_R:
			set_tool("rect")
			return true
		KEY_O:
			set_tool("ellipse")
			return true
		KEY_I:
			set_tool("picker")
			return true
		KEY_H:
			set_tool("hand")
			return true
		KEY_S:
			set_tool("select")
			return true
		KEY_V:
			set_tool("move")
			return true
		KEY_T:
			set_tool("gradient")
			return true
		KEY_BRACKETLEFT:
			set_brush_size(brush_size - 1)
			return true
		KEY_BRACKETRIGHT:
			set_brush_size(brush_size + 1)
			return true
		KEY_0:
			zoom_to_fit()
			return true
		KEY_EQUAL, KEY_KP_ADD:
			zoom_in()
			return true
		KEY_MINUS, KEY_KP_SUBTRACT:
			zoom_out()
			return true
	return false


func _emit_hover(pos: Vector2) -> void:
	var p: Vector2i = _pos_to_px(pos)
	if p == _hover_px:
		return
	_hover_px = p
	queue_redraw()
	if _in_bounds(p):
		var c: Color = image.get_pixel(p.x, p.y)
		var alpha: int = int(round(c.a * 255.0))
		var txt: String = "%d, %d" % [p.x, p.y]
		if alpha > 0:
			txt += " · " + c.to_html(false)
		if has_sel:
			txt += " · 选区 %d×%d" % [sel_rect.size.x, sel_rect.size.y]
		cursor_info.emit(txt)
	else:
		cursor_info.emit("")


func _on_press(pos: Vector2, secondary: bool = false, alt: bool = false) -> void:
	if _drawing:
		return
	var p: Vector2i = _pos_to_px(pos)
	if not _in_bounds(p):
		return
	if alt and tool != "picker":
		# 按住 Alt 临时取色，不切换当前工具
		var comp_a: Image = _composite_at(current_frame)
		var pc_a: Color = comp_a.get_pixel(p.x, p.y)
		if pc_a.a > 0.001:
			color = pc_a
			color_picked.emit(pc_a)
		return
	_stroke_color = secondary_color if secondary else color
	_stroke_color2 = color if secondary else secondary_color
	if tool == "picker":
		var comp: Image = _composite_at(current_frame)
		var pc: Color = comp.get_pixel(p.x, p.y)
		if pc.a > 0.001:
			color = pc
			color_picked.emit(pc)
		return
	if tool == "select":
		_sel_start = p
		_drag_happened = false
		sel_rect = Rect2i(p, Vector2i(1, 1))
		has_sel = true
		_drawing = true
		queue_redraw()
		return
	if tool == "move":
		var inside: bool = has_selection() and sel_rect.has_point(p)
		if has_selection() and not inside:
			# 在选区外按下：重新框选
			tool = "select"
			_sel_start = p
			_drag_happened = false
			sel_rect = Rect2i(p, Vector2i(1, 1))
			has_sel = true
			_drawing = true
			selection_changed.emit()
			queue_redraw()
			return
		var region: Rect2i = sel_rect if has_selection() else Rect2i(0, 0, pixel_width, pixel_height)
		_begin_pixel_edit()
		_move_buf = image.get_region(region)
		_move_buf_tex = ImageTexture.create_from_image(_move_buf)
		_move_origin = region.position
		_move_offset = Vector2i.ZERO
		_move_press_px = p
		_moving = true
		_drawing = true
		image.fill_rect(region, Color(0, 0, 0, 0))
		_refresh_canvas()
		return
	if tool == "fill":
		_begin_pixel_edit()
		_flood_fill(p, _stroke_color)
		_finish_pixel_edit()
		_refresh_canvas()
		changed.emit()
		stroke_ended.emit()
		return
	if tool == "pen" or tool == "eraser":
		_drawing = true
		_begin_pixel_edit()
		_last_px = p
		var c: Color = _stroke_color if tool == "pen" else Color(0, 0, 0, 0)
		_stamp(image, p.x, p.y, c)
		_refresh_canvas()
		return
	# 形状与渐变
	_drawing = true
	_shape_start = p
	_shape_cur = p
	_refresh_preview()


func _on_drag(pos: Vector2) -> void:
	if _moving:
		var p2: Vector2i = _pos_to_px(pos)
		_move_offset = p2 - _move_press_px
		queue_redraw()
		return
	if not _drawing:
		return
	var p: Vector2i = _clamp_px(_pos_to_px(pos))
	if tool == "select":
		var x0: int = mini(_sel_start.x, p.x)
		var y0: int = mini(_sel_start.y, p.y)
		var x1: int = maxi(_sel_start.x, p.x) + 1
		var y1: int = maxi(_sel_start.y, p.y) + 1
		sel_rect = _sel_clamped(Rect2i(x0, y0, x1 - x0, y1 - y0))
		has_sel = true
		_drag_happened = true
		queue_redraw()
		return
	if tool == "pen" or tool == "eraser":
		if p == _last_px:
			return
		var c: Color = _stroke_color if tool == "pen" else Color(0, 0, 0, 0)
		_line_px(image, _last_px, p, c)
		_last_px = p
		_refresh_canvas()
		return
	if p != _shape_cur:
		_shape_cur = p
		_refresh_preview()


func _on_release(pos: Vector2) -> void:
	if _moving:
		var p2: Vector2i = _pos_to_px(pos)
		_move_offset = p2 - _move_press_px
		var new_sel_pos: Vector2i = _move_origin + _move_offset
		var new_sel_size: Vector2i = Vector2i(_move_buf.get_size()) if _move_buf != null else sel_rect.size
		_commit_move()
		if has_sel:
			sel_rect = _sel_clamped(Rect2i(new_sel_pos, new_sel_size))
		_drawing = false
		selection_changed.emit()
		queue_redraw()
		return
	if not _drawing:
		return
	_drawing = false
	if tool == "select":
		var p3: Vector2i = _clamp_px(_pos_to_px(pos))
		if not _drag_happened:
			if has_sel and sel_rect == Rect2i(p3, Vector2i(1, 1)):
				has_sel = false
				sel_rect = Rect2i()
			else:
				sel_rect = Rect2i(p3, Vector2i(1, 1))
				has_sel = true
		_drag_happened = false
		selection_changed.emit()
		queue_redraw()
		return
	if tool == "pen" or tool == "eraser":
		_last_px = Vector2i(-1, -1)
		_finish_pixel_edit()
		changed.emit()
		stroke_ended.emit()
		return
	if tool in ["line", "rect", "ellipse", "gradient"] and _shape_start.x >= 0:
		_shape_cur = _clamp_px(_pos_to_px(pos))
		_begin_pixel_edit()
		_apply_shape(image, _shape_start, _shape_cur, _stroke_color)
		_finish_pixel_edit()
		_clear_preview()
		_refresh_canvas()
		changed.emit()
		stroke_ended.emit()
	_shape_start = Vector2i(-1, -1)
	_shape_cur = Vector2i(-1, -1)
	_clear_preview()
	queue_redraw()


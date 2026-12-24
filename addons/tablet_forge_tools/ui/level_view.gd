# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 工具 → 关卡：快速关卡编辑器（瓦片调色板 + 实体标记 + 自适应网格画布 + 导出 .tscn / .json）。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const LevelStore = preload("res://addons/tablet_forge_core/core/level_store.gd")
const LevelCanvas = preload("res://addons/tablet_forge_tools/ui/level_canvas.gd")

var app
var canvas
var level_opt: OptionButton
var name_edit: LineEdit
var w_spin: SpinBox
var h_spin: SpinBox
var ts_spin: SpinBox
var info_lbl: Label
var status_lbl: Label
var tiles_flow: HFlowContainer
var objs_flow: HFlowContainer
var erase_btn: Button
var tile_btns: Dictionary = {}
var obj_btns: Dictionary = {}
var export_dialog: FileDialog
var overwrite_dialog: ConfirmationDialog
var _level_confirm: ConfirmationDialog
var _pending_level_action: Callable
var _pending_export: String = ""
var _export_ext: String = "tscn"
var _level_ids: Array = []
var _syncing: bool = false
var _tool: String = "paint"
var _tile: int = 1
var _kind: String = "spawn"
var _build_ok: bool = false


func build(p_app) -> void:
	app = p_app
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	add_child(UIKit.label("快速关卡：选一种瓦片在画布上点 / 拖绘制，右侧（或下方）选实体点一下放置；右键或橡皮擦除。关卡数据存 .tablet_forge/levels.json，可导出 .tscn 原型场景。", 12, UIKit.MUTED, true))

	# ---- 关卡与参数 ----
	var top_card := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(12, 10, 12, 10))
	var tv := UIKit.vbox(8)
	top_card.add_child(tv)
	var row1 := UIKit.flow(6, 5)
	row1.add_child(UIKit.label("关卡", 12, UIKit.TEXT2))
	level_opt = UIKit.option_button()
	level_opt.custom_minimum_size = Vector2(170, 42)
	level_opt.item_selected.connect(_on_level_selected)
	row1.add_child(level_opt)
	var new_btn := UIKit.button("＋ 新建", "primary", true)
	new_btn.tooltip_text = "新建一张 40×22 的空白关卡并切过去"
	new_btn.pressed.connect(_on_new_level)
	row1.add_child(new_btn)
	var del_btn := UIKit.button("删除关卡", "danger", true)
	del_btn.pressed.connect(_on_delete_level)
	row1.add_child(del_btn)
	var clear_btn := UIKit.button("清空内容", "ghost", true)
	clear_btn.tooltip_text = "清空当前关卡全部瓦片与实体（尺寸不变）"
	clear_btn.pressed.connect(_on_clear_level)
	row1.add_child(clear_btn)
	var exp_scene_btn := UIKit.button("导出 .tscn…", "secondary", true)
	exp_scene_btn.tooltip_text = "导出为 Godot 场景（瓦片按行合并为 Polygon2D，实体为 Marker2D）"
	exp_scene_btn.pressed.connect(_open_export.bind("tscn"))
	row1.add_child(exp_scene_btn)
	var exp_json_btn := UIKit.button("导出 .json…", "secondary", true)
	exp_json_btn.tooltip_text = "导出关卡 JSON（网格数据 + 实体）供自定义运行时读取"
	exp_json_btn.pressed.connect(_open_export.bind("json"))
	row1.add_child(exp_json_btn)
	tv.add_child(row1)

	var row2 := UIKit.flow(6, 5)
	row2.add_child(UIKit.label("名称", 12, UIKit.TEXT2))
	name_edit = UIKit.line_edit("关卡名称")
	name_edit.max_length = 48
	name_edit.custom_minimum_size = Vector2(140, 42)
	row2.add_child(name_edit)
	row2.add_child(UIKit.label("宽", 11, UIKit.MUTED))
	w_spin = UIKit.spin_box(8, LevelStore.MAX_W, 1, LevelStore.DEFAULT_W)
	w_spin.custom_minimum_size = Vector2(78, 42)
	row2.add_child(w_spin)
	row2.add_child(UIKit.label("高", 11, UIKit.MUTED))
	h_spin = UIKit.spin_box(6, LevelStore.MAX_H, 1, LevelStore.DEFAULT_H)
	h_spin.custom_minimum_size = Vector2(78, 42)
	row2.add_child(h_spin)
	row2.add_child(UIKit.label("Tile 像素", 11, UIKit.MUTED))
	ts_spin = UIKit.spin_box(8, 128, 1, LevelStore.DEFAULT_TILE)
	ts_spin.custom_minimum_size = Vector2(78, 42)
	row2.add_child(ts_spin)
	var apply_btn := UIKit.button("应用名称与尺寸", "secondary", true)
	apply_btn.tooltip_text = "保存名称 / 宽高 / Tile 像素；改宽高会保留重叠区域的内容"
	apply_btn.pressed.connect(_apply_meta)
	row2.add_child(apply_btn)
	tv.add_child(row2)

	info_lbl = UIKit.label("", 11, UIKit.FAINT)
	UIKit.clip_label(info_lbl)
	tv.add_child(info_lbl)
	add_child(top_card)

	# ---- 调色板 ----
	var pal_card := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER_SOFT, 1, Vector4(12, 8, 12, 8))
	var pv := UIKit.vbox(6)
	pal_card.add_child(pv)
	var pal_row := UIKit.hbox(8)
	pal_row.add_child(UIKit.label("瓦片", 12, UIKit.TEXT2))
	tiles_flow = UIKit.flow(4, 4)
	tiles_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pal_row.add_child(tiles_flow)
	pv.add_child(pal_row)
	erase_btn = UIKit.button("橡皮（清空瓦片/实体）", "tab")
	erase_btn.custom_minimum_size = Vector2(0, 42)
	erase_btn.tooltip_text = "选中后点格子：先移除实体，再清空瓦片；也可以随时用右键擦除"
	erase_btn.pressed.connect(func(): _select_tool("erase", -1, ""))
	tiles_flow.add_child(erase_btn)
	for i in range(1, LevelStore.TILES.size()):
		var t: Dictionary = LevelStore.TILES[i]
		var tb := UIKit.button(str(t.get("name", "")), "tab")
		tb.custom_minimum_size = Vector2(0, 42)
		var col := Color.from_string(str(t.get("color", "#64748B")), Color("#64748B"))
		var sb_n := UIKit.style(col.darkened(0.25), 7, col.lightened(0.25), 1, Vector4(10, 5, 10, 5))
		var sb_h := UIKit.style(col.darkened(0.1), 7, col.lightened(0.4), 1, Vector4(10, 5, 10, 5))
		tb.add_theme_stylebox_override("normal", sb_n)
		tb.add_theme_stylebox_override("hover", sb_h)
		tb.add_theme_stylebox_override("pressed", sb_h)
		var lum := col.get_luminance()
		tb.add_theme_color_override("font_color", Color("#050506") if lum > 0.55 else Color("#FFFFFF"))
		tb.add_theme_color_override("font_hover_color", Color("#050506") if lum > 0.55 else Color("#FFFFFF"))
		tb.add_theme_color_override("font_pressed_color", Color("#050506") if lum > 0.55 else Color("#FFFFFF"))
		tb.pressed.connect(func(): _select_tool("paint", i, ""))
		tiles_flow.add_child(tb)
		tile_btns[i] = tb

	var obj_row := UIKit.flow(6, 4)
	obj_row.add_child(UIKit.label("实体", 12, UIKit.TEXT2))
	objs_flow = UIKit.flow(4, 4)
	objs_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	obj_row.add_child(objs_flow)
	pv.add_child(obj_row)
	for kd in LevelStore.OBJ_KINDS:
		var kind := str(kd.get("kind", ""))
		var ob := UIKit.button("%s %s" % [str(kd.get("mark", "?")), str(kd.get("name", kind))], "tab")
		ob.custom_minimum_size = Vector2(0, 42)
		ob.tooltip_text = "在画布点一下放置「%s」；同格只会保留一个实体" % str(kd.get("name", kind))
		var oc := Color.from_string(str(kd.get("color", "#94A3B8")), Color("#94A3B8"))
		ob.add_theme_color_override("font_color", oc)
		ob.add_theme_color_override("font_hover_color", oc.lightened(0.25))
		ob.add_theme_color_override("font_pressed_color", oc.lightened(0.25))
		ob.pressed.connect(func(): _select_tool("object", -1, kind))
		objs_flow.add_child(ob)
		obj_btns[kind] = ob
	add_child(pal_card)

	# ---- 画布 ----
	var board_panel := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(0, 0, 0, 0))
	board_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board_panel.custom_minimum_size = Vector2(0, 260)
	canvas = LevelCanvas.new()
	canvas.setup(app, "")
	board_panel.add_child(canvas)
	add_child(board_panel)

	status_lbl = UIKit.label("就绪：拖动绘制，右键擦除", 11, UIKit.FAINT)
	UIKit.clip_label(status_lbl)
	add_child(status_lbl)

	export_dialog = FileDialog.new()
	export_dialog.title = "导出关卡"
	export_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	export_dialog.access = FileDialog.ACCESS_FILESYSTEM
	export_dialog.use_native_dialog = false
	export_dialog.current_dir = ProjectSettings.globalize_path("res://")
	export_dialog.file_selected.connect(_on_export_selected)
	add_child(export_dialog)

	overwrite_dialog = ConfirmationDialog.new()
	overwrite_dialog.title = "覆盖已有文件"
	overwrite_dialog.ok_button_text = "覆盖并导出"
	overwrite_dialog.cancel_button_text = "取消"
	overwrite_dialog.confirmed.connect(_do_pending_export)
	add_child(overwrite_dialog)
	_level_confirm = ConfirmationDialog.new()
	_level_confirm.title = "确认关卡操作"
	_level_confirm.ok_button_text = "确认"
	_level_confirm.cancel_button_text = "取消"
	_level_confirm.confirmed.connect(func():
		var cb := _pending_level_action
		_pending_level_action = Callable()
		if cb.is_valid():
			cb.call()
	)
	add_child(_level_confirm)

	if app != null and app.levels != null:
		if not app.levels.changed.is_connected(_on_data_changed):
			app.levels.changed.connect(_on_data_changed)
	_build_ok = true
	if app != null and app.levels != null:
		app.levels.ensure_default()
	_refresh_levels(true)


func _exit_tree() -> void:
	if app != null and app.levels != null and is_instance_valid(app.levels):
		if app.levels.changed.is_connected(_on_data_changed):
			app.levels.changed.disconnect(_on_data_changed)


func on_shown() -> void:
	if not _build_ok:
		return
	if app.levels.levels.is_empty():
		app.levels.ensure_default()
	_refresh_levels(true)


func _set_status(text: String) -> void:
	if status_lbl != null and is_instance_valid(status_lbl):
		status_lbl.text = text


func _on_data_changed() -> void:
	if not _build_ok:
		return
	# 绘制 / 外部改动：只刷新画布与信息行，不重建关卡下拉与输入框
	_update_info()
	if canvas != null and is_instance_valid(canvas):
		canvas.queue_redraw()


func _active_id() -> String:
	return app.levels.active_id


func _refresh_levels(sync_meta: bool = true) -> void:
	if app == null or app.levels == null:
		return
	_syncing = true
	var list: Array = app.levels.list_levels()
	_level_ids = []
	level_opt.clear()
	var sel := 0
	for i in range(list.size()):
		var d: Dictionary = list[i]
		var lid := str(d.get("id", ""))
		_level_ids.append(lid)
		level_opt.add_item("%s（%s）" % [str(d.get("name", lid)), lid])
		if lid == app.levels.active_id:
			sel = i
	if not _level_ids.is_empty():
		level_opt.select(sel)
	level_opt.disabled = _level_ids.is_empty()
	if sync_meta:
		var cur: Dictionary = app.levels.get_level("")
		if cur.is_empty():
			name_edit.text = ""
			if canvas != null:
				canvas.set_level("")
		else:
			name_edit.text = str(cur.get("name", ""))
			w_spin.set_value_no_signal(float(int(cur.get("width", LevelStore.DEFAULT_W))))
			h_spin.set_value_no_signal(float(int(cur.get("height", LevelStore.DEFAULT_H))))
			ts_spin.set_value_no_signal(float(int(cur.get("tile_size", LevelStore.DEFAULT_TILE))))
			if canvas != null:
				canvas.set_level(str(cur.get("id", "")))
	_syncing = false
	_update_info()
	if canvas != null:
		canvas.queue_redraw()


func _update_info() -> void:
	if app == null or app.levels == null or info_lbl == null:
		return
	var cur: Dictionary = app.levels.get_level("")
	if cur.is_empty():
		info_lbl.text = "还没有关卡：点「＋ 新建」创建一张空白关卡。"
		return
	var w := int(cur.get("width", 0))
	var h := int(cur.get("height", 0))
	var tiles: Array = cur.get("tiles", [])
	var filled := 0
	for t in tiles:
		if int(t) != 0:
			filled += 1
	var objs: Array = cur.get("objects", [])
	info_lbl.text = "%s · %d×%d · tile %d · 已填 %d 格 · 实体 %d 个" % [str(cur.get("id", "")), w, h, int(cur.get("tile_size", 32)), filled, objs.size()]


func _on_level_selected(idx: int) -> void:
	if _syncing or idx < 0 or idx >= _level_ids.size():
		return
	app.levels.select_level(str(_level_ids[idx]))
	_refresh_levels(true)
	_set_status("已切换到关卡 " + str(_level_ids[idx]))


func _on_new_level() -> void:
	var n: int = app.levels.levels.size() + 1
	var nm := "level%d" % n
	var res: Dictionary = app.levels.create_level(nm, LevelStore.DEFAULT_W, LevelStore.DEFAULT_H, LevelStore.DEFAULT_TILE, true)
	if not bool(res.get("ok", false)):
		_set_status("新建失败：" + str(res.get("error", "")))
		return
	_refresh_levels(true)
	_set_status("已新建关卡 %s（%d×%d）" % [str(res.get("id", "")), LevelStore.DEFAULT_W, LevelStore.DEFAULT_H])


func _on_delete_level() -> void:
	var cur := _active_id()
	if cur == "":
		return
	_pending_level_action = func():
		if app.levels.remove_level(cur):
			_refresh_levels(true)
			_set_status("已删除关卡 " + cur)
	_level_confirm.title = "删除关卡"
	_level_confirm.dialog_text = "将删除关卡「%s」及其全部内容，确定吗？" % cur
	_level_confirm.popup_centered()


func _on_clear_level() -> void:
	var cur := _active_id()
	if cur == "":
		return
	_pending_level_action = func():
		app.levels.clear_level(cur, true)
		_set_status("已清空关卡 " + cur)
	_level_confirm.title = "清空关卡"
	_level_confirm.dialog_text = "将清空关卡「%s」的全部瓦片与实体，确定吗？" % cur
	_level_confirm.popup_centered()


func _apply_meta() -> void:
	var cur := _active_id()
	if cur == "":
		return
	var patch := {
		"name": name_edit.text.strip_edges(),
		"width": int(round(w_spin.value)),
		"height": int(round(h_spin.value)),
		"tile_size": int(round(ts_spin.value))
	}
	var res: Dictionary = app.levels.update_level_meta(cur, patch)
	if not bool(res.get("ok", false)):
		_set_status("保存失败：" + str(res.get("error", "")))
		return
	_refresh_levels(true)
	_set_status("已保存关卡设置：%s · %d×%d · tile %d" % [str(patch["name"]), int(patch["width"]), int(patch["height"]), int(patch["tile_size"])])


func _select_tool(tool: String, tile: int, kind: String) -> void:
	_tool = tool
	if tile >= 0:
		_tile = tile
	if kind != "":
		_kind = kind
	# 高亮
	for k in tile_btns.keys():
		var b: Button = tile_btns[k]
		if tool == "paint" and int(k) == _tile:
			UIKit.set_tab_active(b)
		else:
			UIKit.set_tab_inactive(b)
	for k2 in obj_btns.keys():
		var ob: Button = obj_btns[k2]
		if tool == "object" and str(k2) == _kind:
			UIKit.set_tab_active(ob)
		else:
			UIKit.set_tab_inactive(ob)
	if erase_btn != null and is_instance_valid(erase_btn):
		if tool == "erase":
			UIKit.set_tab_active(erase_btn)
		else:
			UIKit.set_tab_inactive(erase_btn)
	canvas.set_tool(tool, _tile, _kind)
	if tool == "erase":
		_set_status("橡皮：点 / 拖擦除瓦片与实体（右键也可擦除）")
	elif tool == "object":
		_set_status("放置实体：%s（点一下格子）" % str(LevelStore.obj_info(_kind).get("name", _kind)))
	else:
		_set_status("画笔：%s（点 / 拖绘制）" % LevelStore.tile_name(_tile))


# ---------------------------------------------------------------------------
# 导出
# ---------------------------------------------------------------------------

func _open_export(ext: String) -> void:
	var cur := _active_id()
	if cur == "":
		_set_status("还没有关卡可以导出")
		return
	if app.levels.get_level(cur).is_empty():
		return
	_export_ext = ext
	export_dialog.filters = PackedStringArray(["*.tscn ; Godot 场景"] if ext == "tscn" else ["*.json ; 关卡 JSON"])
	export_dialog.current_file = "%s.%s" % [cur, ext]
	export_dialog.popup_centered(Vector2(760, 520))


func _on_export_selected(abs_path: String) -> void:
	var root_abs := ProjectSettings.globalize_path("res://")
	var res_path := abs_path
	if abs_path.begins_with(root_abs):
		res_path = "res://" + abs_path.substr(root_abs.length())
	if not res_path.begins_with("res://"):
		_set_status("只能导出到项目目录内（res://）")
		return
	if not res_path.ends_with("." + _export_ext):
		res_path += "." + _export_ext
	if FileAccess.file_exists(ProjectSettings.globalize_path(res_path)):
		_pending_export = res_path
		overwrite_dialog.dialog_text = "文件已存在：\n%s\n\n覆盖后原文件会被替换。" % res_path
		overwrite_dialog.popup_centered()
		return
	_export_to(res_path)


func _do_pending_export() -> void:
	if _pending_export == "":
		return
	var p := _pending_export
	_pending_export = ""
	_export_to(p)


func _export_to(res_path: String) -> void:
	var cur := _active_id()
	if cur == "":
		return
	var res: Dictionary
	if _export_ext == "json":
		res = app.levels.export_json(cur, res_path)
	else:
		res = app.levels.export_scene(cur, res_path)
	if not bool(res.get("ok", false)):
		_set_status("导出失败：" + str(res.get("error", "")))
		return
	app.notify_files_changed()
	if _export_ext == "json":
		_set_status("已导出关卡 JSON 到 " + res_path)
	else:
		_set_status("已导出场景到 %s（瓦片节点 %d 个、实体 %d 个）" % [res_path, int(res.get("tile_nodes", 0)), int(res.get("object_nodes", 0))])

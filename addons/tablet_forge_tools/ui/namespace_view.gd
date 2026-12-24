# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 工具 → 命名空间：统一 id（sfx.* / level.* / 自定义）一览与自定义键；
## 自动生成 res://scripts/pf_namespace.gd 与 pf_audio.gd 供游戏代码按 id 引用。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")

var app
var scroll: ScrollContainer
var list_box: VBoxContainer
var status_lbl: Label
var key_edit: LineEdit
var value_edit: LineEdit
var note_edit: LineEdit
var _build_ok: bool = false


func build(p_app) -> void:
	app = p_app
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	add_child(UIKit.label("命名空间：把音效（sfx.hit）、关卡（level.level1）和自定义常量（ui.title、gfx.player）统一成点分 id，并生成可直接在游戏里用的脚本。改完音效 / 关卡后点「生成代码」即可刷新。", 12, UIKit.MUTED, true))

	var bar := UIKit.flow(6, 5)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var export_btn := UIKit.button("生成代码 (pf_namespace.gd / pf_audio.gd)", "primary", true)
	export_btn.tooltip_text = "生成 res://scripts/pf_namespace.gd（PFNamespace.resolve）与 res://scripts/pf_audio.gd（PFAudio.play）"
	export_btn.pressed.connect(_do_export)
	bar.add_child(export_btn)
	var refresh_btn := UIKit.button("刷新列表", "secondary", true)
	refresh_btn.pressed.connect(_rebuild)
	bar.add_child(refresh_btn)
	add_child(bar)

	status_lbl = UIKit.label("", 11, UIKit.FAINT)
	UIKit.clip_label(status_lbl)
	add_child(status_lbl)

	var add_card := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER_SOFT, 1, Vector4(12, 10, 12, 10))
	var av := UIKit.vbox(6)
	add_card.add_child(av)
	av.add_child(UIKit.label("添加 / 更新自定义键（不能用保留前缀 sfx. / level.）", 12, UIKit.TEXT2))
	var row := UIKit.flow(6, 5)
	key_edit = UIKit.line_edit("键，如 ui.title")
	key_edit.custom_minimum_size = Vector2(130, 42)
	row.add_child(key_edit)
	value_edit = UIKit.line_edit("值或 res:// 路径")
	value_edit.custom_minimum_size = Vector2(180, 42)
	value_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(value_edit)
	note_edit = UIKit.line_edit("备注（可选）")
	note_edit.custom_minimum_size = Vector2(120, 42)
	row.add_child(note_edit)
	var add_btn := UIKit.button("保存并生成", "secondary", true)
	add_btn.pressed.connect(_on_add)
	row.add_child(add_btn)
	av.add_child(row)
	add_child(add_card)

	scroll = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	list_box = UIKit.vbox(6)
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list_box)

	if app != null and app.namespaces != null:
		if not app.namespaces.changed.is_connected(_on_ns_changed):
			app.namespaces.changed.connect(_on_ns_changed)
	_build_ok = true
	_rebuild()


func _exit_tree() -> void:
	if app != null and app.namespaces != null and is_instance_valid(app.namespaces):
		if app.namespaces.changed.is_connected(_on_ns_changed):
			app.namespaces.changed.disconnect(_on_ns_changed)


func on_shown() -> void:
	if _build_ok:
		_rebuild()


func _on_ns_changed() -> void:
	if _build_ok:
		_rebuild()


func _set_status(text: String) -> void:
	if status_lbl != null and is_instance_valid(status_lbl):
		status_lbl.text = text


func _merged() -> Array:
	if app == null or app.namespaces == null:
		return []
	return app.namespaces.list_merged(app.sfx.list_items(), app.levels.list_levels())


func _rebuild() -> void:
	if list_box == null or not is_instance_valid(list_box):
		return
	UIKit.clear_children(list_box)
	var entries: Array = _merged()
	var sfx_n := 0
	var level_n := 0
	var custom_n := 0
	for e in entries:
		match str(e.get("source", "")):
			"sfx": sfx_n += 1
			"level": level_n += 1
			"custom": custom_n += 1
	_set_status("共 %d 条：音效 %d · 关卡 %d · 自定义 %d" % [entries.size(), sfx_n, level_n, custom_n])
	if entries.is_empty():
		var empty := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER_SOFT, 1, Vector4(14, 14, 14, 14))
		empty.add_child(UIKit.label("还没有命名空间条目。先在「音效」登记音效或「关卡」创建关卡，或在上面添加一个自定义键（如 ui.title）。", 12, UIKit.MUTED, true))
		list_box.add_child(empty)
		return
	for e in entries:
		list_box.add_child(_build_row(e))


func _build_row(e: Dictionary) -> PanelContainer:
	var id := str(e.get("id", ""))
	var src := str(e.get("source", "custom"))
	var p := UIKit.panel(UIKit.CARD, 10, UIKit.BORDER_SOFT, 1, Vector4(12, 8, 12, 8))
	var row := UIKit.hbox(8)
	p.add_child(row)
	var id_lbl := UIKit.label(id, 13, UIKit.ACCENT)
	id_lbl.custom_minimum_size = Vector2(104, 0)
	id_lbl.clip_text = true
	id_lbl.tooltip_text = id
	row.add_child(id_lbl)
	var col := UIKit.vbox(2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var val_lbl := UIKit.clip_label(UIKit.label(str(e.get("value", "")), 12, UIKit.TEXT2))
	val_lbl.tooltip_text = str(e.get("value", ""))
	col.add_child(val_lbl)
	var note := str(e.get("note", ""))
	var tag_text := {"sfx": "自动 · 音效", "level": "自动 · 关卡", "custom": "自定义"}.get(src, src)
	col.add_child(UIKit.label(tag_text + (" · " + note if note != "" else ""), 11, UIKit.FAINT, true))
	row.add_child(col)
	if src == "custom":
		var del := UIKit.button("删除", "ghost", true)
		del.pressed.connect(func():
			if app.namespaces.remove_entry(id):
				_auto_export()
				_rebuild()
				_set_status("已删除自定义键 " + id)
		)
		row.add_child(del)
	return p


func _on_add() -> void:
	var key := key_edit.text.strip_edges()
	var val := value_edit.text.strip_edges()
	if key == "":
		_set_status("请填写键，例如 ui.title 或 gfx.player")
		return
	if val == "":
		_set_status("请填写值或 res:// 路径")
		return
	var res: Dictionary = app.namespaces.set_entry(key, val, note_edit.text)
	if not bool(res.get("ok", false)):
		_set_status("保存失败：" + str(res.get("error", "")))
		return
	var saved_id := str(res.get("id", ""))
	key_edit.text = ""
	value_edit.text = ""
	note_edit.text = ""
	var ok := _auto_export()
	_rebuild()
	_set_status("已保存 %s%s" % [saved_id, "，并已生成脚本" if ok else "；生成脚本失败"])


func _do_export() -> void:
	var exp: Dictionary = app.namespaces.export_code(app.sfx.list_items(), app.levels.list_levels())
	if not bool(exp.get("ok", false)):
		_set_status("生成失败：" + str(exp.get("error", "")))
		return
	app.notify_files_changed()
	_set_status("已生成 res://scripts/pf_namespace.gd 与 pf_audio.gd：共 %d 条（音效 %d 条）。用法：PFNamespace.resolve(\"level.level1\") / PFAudio.play(self, \"sfx.hit\")" % [int(exp.get("count", 0)), int(exp.get("sfx_count", 0))])


func _auto_export() -> bool:
	var exp: Dictionary = app.namespaces.export_code(app.sfx.list_items(), app.levels.list_levels(), false)
	if bool(exp.get("ok", false)):
		app.notify_files_changed()
		return true
	return false

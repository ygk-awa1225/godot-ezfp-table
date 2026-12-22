# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## AI 面板的「提醒」页（原「设计」页的精简版）：只保留给 AI 的文字提醒。
## 项目规格 / 参考图标注 / 开发流程 / 七宗罪守则已搬到顶栏「开发」独立主屏幕，
## 这里不再堆满输入框，只留一条入口和一列真正会被注入系统提示的文字提醒。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")

signal notify(text: String)

var app
var notes_box: VBoxContainer
var notes_scroll: ScrollContainer
var note_input: LineEdit
var open_lab_btn: Button
var empty_lbl: Label


func build(p_app) -> void:
	app = p_app
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var content := UIKit.vbox(10)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)

	# 入口卡片：规格 / 标注 / 流程 / 守则都在顶栏「开发」页
	var guide := UIKit.panel(UIKit.CARD, 11, UIKit.BORDER, 1, Vector4(12, 10, 12, 10))
	var gv := UIKit.vbox(6)
	guide.add_child(gv)
	gv.add_child(UIKit.label("项目规格 · 参考图标注 · 开发流程 · 七宗罪守则", 12, UIKit.TEXT2, true))
	gv.add_child(UIKit.label("这些已搬到顶栏「开发」页：拍照或选图 → 图上标点 / AI 标注 → AI 整理流程。这里只留最常用的一句话提醒。", 11, UIKit.MUTED, true))
	var grow := UIKit.hbox(6)
	open_lab_btn = UIKit.button("打开顶栏「开发」页", "secondary", true)
	open_lab_btn.tooltip_text = "切换到编辑器顶栏的「开发」主屏幕"
	open_lab_btn.pressed.connect(_open_lab)
	grow.add_child(open_lab_btn)
	gv.add_child(grow)
	content.add_child(guide)

	# 给 AI 的文字提醒
	content.add_child(UIKit.label("给 AI 的文字提醒", 14, UIKit.TEXT))
	content.add_child(UIKit.label("最多 20 条 · 每轮对话自动注入系统提示；适合写「本周只做核心循环」这类硬约束", 11, UIKit.FAINT, true))
	notes_scroll = ScrollContainer.new()
	notes_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	notes_scroll.custom_minimum_size = Vector2(0, 120)
	notes_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(notes_scroll)
	notes_box = UIKit.vbox(6)
	notes_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	notes_scroll.add_child(notes_box)

	var add_row := UIKit.hbox(6)
	note_input = UIKit.line_edit("添加提醒，如：本周只做核心循环")
	note_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note_input.max_length = 200
	note_input.text_submitted.connect(func(_t): _add_note())
	add_row.add_child(note_input)
	var add_btn := UIKit.button("添加", "primary", true)
	add_btn.pressed.connect(_add_note)
	add_row.add_child(add_btn)
	content.add_child(add_row)

	_restore()


func _open_lab() -> void:
	if app != null and app.has_signal("open_tool"):
		app.open_tool.emit("lab", {})
		notify.emit("已切换到顶栏「开发」页")
	else:
		notify.emit("请点击编辑器顶栏的「开发」标签")


func _board() -> Dictionary:
	if app == null:
		return {}
	var b = app.config_store.config.get("board", {})
	if typeof(b) != TYPE_DICTIONARY:
		b = {}
		app.config_store.config["board"] = b
	if typeof(b.get("notes", null)) != TYPE_ARRAY:
		b["notes"] = []
	return b


func _restore() -> void:
	_rebuild_notes()


func _rebuild_notes() -> void:
	if notes_box == null:
		return
	UIKit.clear_children(notes_box)
	var notes: Array = _board().get("notes", [])
	if notes.is_empty():
		empty_lbl = UIKit.label("暂无文字提醒：在下面输入一句话，回车或点「添加」。", 12, UIKit.FAINT, true)
		notes_box.add_child(empty_lbl)
		return
	for i in range(notes.size()):
		var row_panel := UIKit.panel(UIKit.CARD, 9, UIKit.BORDER_SOFT, 1, Vector4(10, 6, 8, 6))
		var row := UIKit.hbox(6)
		row.add_child(UIKit.label("%02d" % (i + 1), 11, UIKit.ACCENT))
		var l := UIKit.label(str(notes[i]), 12, UIKit.TEXT2, true)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(l)
		var rm := UIKit.button("移除", "ghost", true)
		rm.pressed.connect(_remove_note.bind(i))
		row.add_child(rm)
		row_panel.add_child(row)
		notes_box.add_child(row_panel)


func _add_note() -> void:
	var text := note_input.text.strip_edges()
	if text == "":
		return
	var board := _board()
	var notes: Array = board.get("notes", [])
	if notes.size() >= 20:
		notify.emit("文字提醒最多 20 条")
		return
	if text.length() > 200:
		text = text.substr(0, 200)
	notes.append(text)
	board["notes"] = notes
	app.save_config()
	note_input.text = ""
	_rebuild_notes()
	notify.emit("提醒已加入，每轮对话自动注入 AI")


func _remove_note(index: int) -> void:
	var board := _board()
	var notes: Array = board.get("notes", [])
	if index < 0 or index >= notes.size():
		return
	notes.remove_at(index)
	board["notes"] = notes
	app.save_config()
	_rebuild_notes()


func on_shown() -> void:
	_rebuild_notes()

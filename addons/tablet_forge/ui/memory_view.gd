# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 记忆页：固定内容每轮进入系统提示；删除后立即从上下文与磁盘移除。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")

signal notify(text: String)

var app
var list_box: VBoxContainer
var input: LineEdit
var count_lbl: Label


func build(p_app) -> void:
	app = p_app
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	add_child(UIKit.label("固定记忆每轮注入 AI 上下文；遗忘后立即移除。", 12, UIKit.MUTED, true))

	var add_panel := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(10, 10, 10, 10))
	var row := UIKit.hbox(8)
	input = UIKit.line_edit("固定一条事实或偏好，例如：主角是青色史莱姆")
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.max_length = 1600
	input.text_submitted.connect(func(_t): _add_from_input())
	row.add_child(input)
	var add_btn := UIKit.button("固定", "primary", true)
	add_btn.pressed.connect(_add_from_input)
	row.add_child(add_btn)
	add_panel.add_child(row)
	add_child(add_panel)

	var head := UIKit.hbox(8)
	count_lbl = UIKit.label("已固定 0 条", 12, UIKit.TEXT2)
	count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(count_lbl)
	head.add_child(UIKit.label("AI 可调用 remember / forget", 11, UIKit.FAINT))
	add_child(head)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	list_box = UIKit.vbox(8)
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list_box)

	app.memory.changed.connect(_rebuild)
	_rebuild()


func _add_from_input() -> void:
	var text := input.text.strip_edges()
	if text == "":
		return
	var res: Dictionary = app.memory.add(text, "手动固定", "user")
	if not bool(res.get("ok", false)):
		notify.emit(str(res.get("error", "固定失败")))
		return
	input.text = ""
	notify.emit("已固定，下一轮对话起生效" if not bool(res.get("duplicate", false)) else "这条内容已经固定过了")


func _forget(id: String) -> void:
	var res: Dictionary = app.memory.forget(id, "")
	if bool(res.get("ok", false)):
		notify.emit("已遗忘，AI 不再读取这条内容")
	else:
		notify.emit(str(res.get("error", "遗忘失败")))


func _rebuild() -> void:
	UIKit.clear_children(list_box)
	var items: Array = app.memory.list_items()
	count_lbl.text = "已固定 %d 条" % items.size()
	if items.is_empty():
		var empty := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER_SOFT, 1, Vector4(16, 16, 16, 16))
		var v := UIKit.vbox(6)
		v.add_child(UIKit.label("还没有固定记忆", 14, UIKit.TEXT2))
		v.add_child(UIKit.label("在对话里点消息右上角的「固定」，或直接在上方输入框添加。AI 认为重要的事实也会用 remember 工具记下来，你随时可以在这里删掉。", 12, UIKit.MUTED, true))
		empty.add_child(v)
		list_box.add_child(empty)
		return
	for it in items:
		var p := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER_SOFT, 1, Vector4(14, 10, 10, 10))
		var v2 := UIKit.vbox(6)
		v2.add_child(UIKit.label(str(it.get("content", "")), 14, UIKit.TEXT, true))
		var meta_row := UIKit.hbox(8)
		var src := str(it.get("source", "user"))
		var src_text := "AI 记住" if src == "ai" else "手动 / 对话固定"
		var tag := str(it.get("tag", ""))
		var meta := "#%s · %s · %s%s" % [str(it.get("id", "")), src_text, Util.human_time(str(it.get("created_at", ""))), (" · " + tag) if tag != "" else ""]
		var ml := UIKit.label(meta, 11, UIKit.FAINT)
		ml.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ml.clip_text = true
		meta_row.add_child(ml)
		var forget_btn := UIKit.button("遗忘", "danger", true)
		forget_btn.pressed.connect(_forget.bind(str(it.get("id", ""))))
		meta_row.add_child(forget_btn)
		v2.add_child(meta_row)
		p.add_child(v2)
		list_box.add_child(p)


func on_shown() -> void:
	_rebuild()

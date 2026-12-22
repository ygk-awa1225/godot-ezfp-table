# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 沙箱页：手动/自动快照、一键恢复（先自动备份当前状态）、权限审计记录。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")

signal notify(text: String)

var app
var list_box: VBoxContainer
var audit_box: VBoxContainer
var summary_lbl: Label
var confirm_dialog: ConfirmationDialog
var _pending_restore: String = ""


func build(p_app) -> void:
	app = p_app
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	add_child(UIKit.label("AI 每次可能改动项目的回合会先自动快照，写入、场景、项目设置、下载、导出都包括在内。恢复前会再自动备份当前状态，随时可以反悔。", 12, UIKit.MUTED, true))

	var actions := UIKit.flow(8, 6)
	var snap_btn := UIKit.button("创建快照", "primary", true)
	snap_btn.pressed.connect(_on_create)
	actions.add_child(snap_btn)
	var refresh_btn := UIKit.button("刷新", "secondary", true)
	refresh_btn.pressed.connect(_rebuild)
	actions.add_child(refresh_btn)
	var folder_btn := UIKit.button("打开数据目录", "ghost", true)
	folder_btn.pressed.connect(func(): OS.shell_open(app.data_dir))
	actions.add_child(folder_btn)
	summary_lbl = UIKit.label("", 12, UIKit.MUTED)
	actions.add_child(summary_lbl)
	add_child(actions)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	list_box = UIKit.vbox(8)
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list_box)

	add_child(UIKit.hline())
	var audit_head := UIKit.hbox(8)
	var al := UIKit.label("最近权限记录", 12, UIKit.TEXT2)
	al.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	audit_head.add_child(al)
	audit_head.add_child(UIKit.label("所有允许与拒绝都会留痕", 11, UIKit.FAINT))
	add_child(audit_head)
	var audit_scroll := ScrollContainer.new()
	audit_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	audit_scroll.custom_minimum_size = Vector2(0, 112)
	audit_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(audit_scroll)
	audit_box = UIKit.vbox(4)
	audit_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	audit_scroll.add_child(audit_box)

	confirm_dialog = ConfirmationDialog.new()
	confirm_dialog.title = "恢复快照"
	confirm_dialog.ok_button_text = "恢复"
	confirm_dialog.cancel_button_text = "取消"
	confirm_dialog.confirmed.connect(_do_restore)
	add_child(confirm_dialog)

	app.sandbox.changed.connect(_rebuild)
	app.security.audit_changed.connect(_refresh_audit)
	_rebuild()


func _on_create() -> void:
	var res: Dictionary = app.sandbox.create_snapshot("手动快照", false)
	if bool(res.get("ok", false)):
		notify.emit("快照已创建")
	else:
		notify.emit("创建快照失败：" + str(res.get("error", "")))
	_rebuild()


func _rebuild() -> void:
	if list_box == null:
		return
	UIKit.clear_children(list_box)
	var snaps: Array = app.sandbox.list_snapshots()
	var total_bytes := 0
	for s in snaps:
		total_bytes += int(s.get("total_bytes", 0))
	summary_lbl.text = "%d 份快照 · %s" % [snaps.size(), Util.format_bytes(total_bytes)]
	if snaps.is_empty():
		var empty := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER_SOFT, 1, Vector4(16, 16, 16, 16))
		empty.add_child(UIKit.label("还没有快照。AI 第一次尝试修改项目时会自动创建；也可以现在手动创建一份基线。", 12, UIKit.MUTED, true))
		list_box.add_child(empty)
	else:
		for s in snaps:
			list_box.add_child(_snapshot_card(s))
	_refresh_audit()


func _snapshot_card(s: Dictionary) -> PanelContainer:
	var p := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER_SOFT, 1, Vector4(14, 10, 10, 10))
	var v := UIKit.vbox(6)
	var head := UIKit.hbox(8)
	var title := str(s.get("label", "快照"))
	head.add_child(UIKit.label(title, 14, UIKit.TEXT))
	var auto := bool(s.get("auto", false))
	head.add_child(UIKit.chip("自动" if auto else "手动", UIKit.MUTED if auto else UIKit.ACCENT, UIKit.CARD2, UIKit.BORDER_SOFT))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var restore_btn := UIKit.button("恢复此快照", "danger", true)
	restore_btn.pressed.connect(_ask_restore.bind(s))
	head.add_child(restore_btn)
	var del_btn := UIKit.button("删除", "ghost", true)
	del_btn.pressed.connect(_delete_snapshot.bind(str(s.get("id", ""))))
	head.add_child(del_btn)
	v.add_child(head)
	var meta := "%s · %d 个文件 · %s · %s" % [Util.human_time(str(s.get("created_at", ""))), int(s.get("file_count", 0)), Util.format_bytes(int(s.get("total_bytes", 0))), str(s.get("id", ""))]
	v.add_child(UIKit.label(meta, 12, UIKit.MUTED))
	p.add_child(v)
	return p


func _ask_restore(s: Dictionary) -> void:
	_pending_restore = str(s.get("id", ""))
	confirm_dialog.dialog_text = "将项目恢复到「%s」（%s，%d 个文件）？\n\n当前状态会先自动备份为一份救援快照；.godot、.tablet_forge、.git 不会被改动。\n已打开的编辑器场景若未保存，恢复后会被重新载入，请先保存手动改动。" % [str(s.get("label", "快照")), Util.human_time(str(s.get("created_at", ""))), int(s.get("file_count", 0))]
	confirm_dialog.popup_centered()


func _do_restore() -> void:
	if _pending_restore == "":
		return
	var res: Dictionary = app.sandbox.restore_snapshot(_pending_restore)
	_pending_restore = ""
	if not bool(res.get("ok", false)):
		notify.emit("恢复失败：" + str(res.get("error", "")))
	else:
		app.notify_files_changed()
		app.notify_scene_changed("")
		app.notify_project_settings_changed()
		notify.emit("已恢复快照；恢复前的状态已保存为救援快照 %s" % str(res.get("rescue_id", "")))
	_rebuild()


func _delete_snapshot(id: String) -> void:
	if app.sandbox.remove_snapshot(id):
		notify.emit("快照已删除")
	_rebuild()


func _refresh_audit() -> void:
	if audit_box == null:
		return
	UIKit.clear_children(audit_box)
	var rows: Array = app.security.recent_audit(14)
	if rows.is_empty():
		audit_box.add_child(UIKit.label("暂无记录。", 12, UIKit.FAINT))
		return
	for e in rows:
		var decision := str(e.get("decision", e.get("event", "")))
		var col := UIKit.MUTED
		var label_cn := decision
		match decision:
			"allow", "allow_once":
				col = UIKit.SUCCESS
				label_cn = "允许一次"
			"allow_remember":
				col = UIKit.ACCENT
				label_cn = "记住并允许"
			"granted", "policy:allow":
				col = UIKit.SUCCESS
				label_cn = "策略允许"
			"deny", "user_denied", "policy:deny", "helper_readonly":
				col = UIKit.DANGER
				label_cn = "拒绝"
			"pending":
				col = UIKit.WARN
				label_cn = "发起申请"
		var line := UIKit.label("%s  %s  %s · %s · %s" % [Util.human_time(str(e.get("time", ""))), label_cn, str(e.get("tool", "")), str(e.get("op", "")), str(e.get("summary", ""))], 12, UIKit.MUTED if col == UIKit.MUTED else col)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		audit_box.add_child(line)


func on_shown() -> void:
	_rebuild()

# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 工具 → 命名空间 → 音效库：导入 / 登记音效，生成 sfx.<id> 命名空间 id，试听并调音量、音高、循环。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")

var app
var list_box: VBoxContainer
var scroll: ScrollContainer
var import_dialog: FileDialog
var path_edit: LineEdit
var status_lbl: Label
var player: AudioStreamPlayer
var playing_id: String = ""
var _playing_loop: bool = false
var _suppress_changed: bool = false
var _build_ok: bool = false


func build(p_app) -> void:
	app = p_app
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	add_child(UIKit.label("音效库：把 wav / ogg / mp3 登记成短 id（如 sfx.hit），代码里用 PFAudio.play(self, \"sfx.hit\") 按 id 播放。导入的文件复制到 res://audio/sfx/ 并自动进入「命名空间」。", 12, UIKit.MUTED, true))

	var bar := UIKit.flow(6, 5)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var import_btn := UIKit.button("导入音效…", "primary", true)
	import_btn.tooltip_text = "从磁盘或项目选择 wav / ogg / mp3，复制到 res://audio/sfx/ 并登记"
	import_btn.pressed.connect(func(): import_dialog.popup_centered(Vector2(760, 520)))
	bar.add_child(import_btn)
	path_edit = UIKit.line_edit("或粘贴项目内路径：res://audio/hit.wav")
	path_edit.custom_minimum_size = Vector2(190, 42)
	path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_edit.text_submitted.connect(func(_t): _register_project_path())
	bar.add_child(path_edit)
	var reg_btn := UIKit.button("按路径登记", "secondary", true)
	reg_btn.tooltip_text = "登记项目里已有的音频文件（不复制，直接引用）"
	reg_btn.pressed.connect(_register_project_path)
	bar.add_child(reg_btn)
	var stop_btn := UIKit.button("停止试听", "ghost", true)
	stop_btn.pressed.connect(_stop_preview)
	bar.add_child(stop_btn)
	add_child(bar)

	status_lbl = UIKit.label("共 0 个音效", 11, UIKit.FAINT)
	UIKit.clip_label(status_lbl)
	add_child(status_lbl)

	scroll = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	list_box = UIKit.vbox(8)
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list_box)

	player = AudioStreamPlayer.new()
	player.finished.connect(_on_preview_finished)
	add_child(player)

	import_dialog = FileDialog.new()
	import_dialog.title = "导入音效文件（wav / ogg / mp3）"
	import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	import_dialog.access = FileDialog.ACCESS_FILESYSTEM
	import_dialog.use_native_dialog = false
	import_dialog.filters = PackedStringArray(["*.wav, *.ogg, *.mp3 ; 音频（wav / ogg / mp3）"])
	import_dialog.file_selected.connect(_on_import_selected)
	add_child(import_dialog)

	if app != null and app.sfx != null:
		if not app.sfx.changed.is_connected(_on_data_changed):
			app.sfx.changed.connect(_on_data_changed)
	_build_ok = true
	_rebuild_list()


func _exit_tree() -> void:
	if app != null and app.sfx != null and is_instance_valid(app.sfx):
		if app.sfx.changed.is_connected(_on_data_changed):
			app.sfx.changed.disconnect(_on_data_changed)


func on_shown() -> void:
	if _build_ok:
		_rebuild_list()


func _on_data_changed() -> void:
	if _build_ok and not _suppress_changed:
		_rebuild_list()


func _set_status(text: String) -> void:
	if status_lbl != null and is_instance_valid(status_lbl):
		status_lbl.text = text


func _on_import_selected(abs_path: String) -> void:
	var res: Dictionary = app.sfx.import_file(abs_path, {"copy": true})
	if not bool(res.get("ok", false)):
		_set_status("导入失败：" + str(res.get("error", "")))
		return
	app.notify_files_changed()
	_rebuild_list()
	_set_status("已导入为 sfx.%s → %s%s" % [str(res.get("id", "")), str(res.get("path", "")), "（已在库中登记）" if bool(res.get("copied", false)) else ""])


func _register_project_path() -> void:
	if path_edit == null or not is_instance_valid(path_edit):
		return
	var p := path_edit.text.strip_edges()
	if p == "":
		return
	if not p.begins_with("res://"):
		_set_status("这里只登记项目内路径（res://…）；项目外文件请用「导入音效…」复制进来")
		return
	var res: Dictionary = app.sfx.import_file(p, {"copy": false})
	if not bool(res.get("ok", false)):
		_set_status("登记失败：" + str(res.get("error", "")))
		return
	path_edit.text = ""
	_rebuild_list()
	_set_status("已登记 sfx.%s → %s" % [str(res.get("id", "")), str(res.get("path", ""))])


func _preview(id: String) -> void:
	if playing_id == id and player.playing:
		_stop_preview()
		return
	var it: Dictionary = app.sfx.get_item(id)
	if it.is_empty():
		return
	var stream: AudioStream = app.sfx.load_stream(str(it.get("path", "")))
	if stream == null:
		_set_status("无法读取音频：" + str(it.get("path", "")) + "（确认文件存在且为 wav / ogg / mp3）")
		return
	playing_id = id
	_playing_loop = bool(it.get("loop", false))
	player.stream = stream
	player.volume_db = linear_to_db(maxf(0.0001, float(it.get("volume", 1.0))))
	player.pitch_scale = clampf(float(it.get("pitch", 1.0)), 0.25, 4.0)
	player.play()
	_set_status("试听 sfx.%s · %s" % [id, str(it.get("title", ""))])
	_rebuild_list()


func _stop_preview() -> void:
	if player != null and player.playing:
		player.stop()
	var had := playing_id != ""
	playing_id = ""
	_playing_loop = false
	if had:
		_rebuild_list()


func _on_preview_finished() -> void:
	if playing_id != "" and _playing_loop:
		player.play()
		return
	if playing_id != "":
		playing_id = ""
		_rebuild_list()


func _rebuild_list() -> void:
	if list_box == null or not is_instance_valid(list_box):
		return
	UIKit.clear_children(list_box)
	var items: Array = app.sfx.list_items()
	if items.is_empty():
		var empty := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER_SOFT, 1, Vector4(14, 14, 14, 14))
		empty.add_child(UIKit.label("音效库为空。点「导入音效…」选一个 wav / ogg / mp3；也可以把项目里已有的音频路径贴在输入框里按路径登记。", 12, UIKit.MUTED, true))
		list_box.add_child(empty)
		_set_status("共 0 个音效")
		return
	_set_status("共 %d 个音效%s" % [items.size(), " · 正在试听 sfx." + playing_id if playing_id != "" else ""])
	for it in items:
		list_box.add_child(_build_card(it))


func _build_card(it: Dictionary) -> PanelContainer:
	var id := str(it.get("id", ""))
	var p := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER_SOFT, 1, Vector4(14, 10, 14, 10))
	var v := UIKit.vbox(6)
	p.add_child(v)

	var head := UIKit.flow(6, 4)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := UIKit.clip_label(UIKit.label(str(it.get("title", id)), 14, UIKit.TEXT))
	title.custom_minimum_size = Vector2(72, 0)
	head.add_child(title)
	head.add_child(UIKit.chip("sfx." + id, UIKit.ACCENT, UIKit.ACCENT_BG, UIKit.ACCENT_BORDER))
	var play_txt := "■ 停止" if (playing_id == id and player != null and player.playing) else "▶ 试听"
	var play_btn := UIKit.button(play_txt, "primary" if play_txt.begins_with("▶") else "danger", true)
	play_btn.pressed.connect(_preview.bind(id))
	head.add_child(play_btn)
	var del_btn := UIKit.button("移出", "ghost", true)
	del_btn.tooltip_text = "从音效库移除（不删除磁盘上的音频文件）"
	del_btn.pressed.connect(func():
		if app.sfx.remove_item(id):
			_stop_preview()
			_set_status("已移出 sfx." + id)
	)
	head.add_child(del_btn)
	v.add_child(head)

	var path_row := UIKit.flow(6, 3)
	var pl := UIKit.clip_label(UIKit.label(str(it.get("path", "")), 11, UIKit.FAINT))
	pl.custom_minimum_size = Vector2(120, 0)
	path_row.add_child(pl)
	path_row.add_child(UIKit.label("%s · 创建 %s" % [Util.format_bytes(int(it.get("size_bytes", 0))), Util.human_time(str(it.get("created_at", "")))], 11, UIKit.FAINT))
	v.add_child(path_row)

	var controls := UIKit.flow(8, 5)
	controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 标题
	var title_edit := UIKit.line_edit("显示名称")
	title_edit.text = str(it.get("title", ""))
	title_edit.max_length = 48
	title_edit.custom_minimum_size = Vector2(130, 42)
	title_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_edit.text_submitted.connect(func(t: String):
		_suppress_changed = true
		app.sfx.update_item(id, {"title": t.strip_edges()})
		_suppress_changed = false
		title.text = t.strip_edges()
	)
	controls.add_child(title_edit)
	# 音量
	var vol_lbl := UIKit.label("音量", 11, UIKit.MUTED)
	controls.add_child(vol_lbl)
	var vol := UIKit.spin_box(0.0, 2.0, 0.05, float(it.get("volume", 1.0)))
	vol.custom_minimum_size = Vector2(86, 42)
	vol.tooltip_text = "音量倍率（0–2）"
	vol.value_changed.connect(func(val: float):
		_suppress_changed = true
		app.sfx.update_item(id, {"volume": val})
		_suppress_changed = false
		if playing_id == id:
			player.volume_db = linear_to_db(maxf(0.0001, val))
	)
	controls.add_child(vol)
	# 音高
	controls.add_child(UIKit.label("音高", 11, UIKit.MUTED))
	var pitch := UIKit.spin_box(0.25, 4.0, 0.05, float(it.get("pitch", 1.0)))
	pitch.custom_minimum_size = Vector2(86, 42)
	pitch.tooltip_text = "音高倍率（0.25–4）"
	pitch.value_changed.connect(func(val: float):
		_suppress_changed = true
		app.sfx.update_item(id, {"pitch": val})
		_suppress_changed = false
		if playing_id == id:
			player.pitch_scale = clampf(val, 0.25, 4.0)
	)
	controls.add_child(pitch)
	# 循环
	var loop_chk := UIKit.check_box("循环", bool(it.get("loop", false)))
	loop_chk.tooltip_text = "循环播放（试听与生成的 pf_audio.gd 都生效）"
	loop_chk.toggled.connect(func(on: bool):
		_suppress_changed = true
		app.sfx.update_item(id, {"loop": on})
		_suppress_changed = false
		if playing_id == id:
			_playing_loop = on
	)
	controls.add_child(loop_chk)
	v.add_child(controls)
	return p

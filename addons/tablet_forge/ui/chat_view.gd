# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 对话页：消息流、会话切换、权限审批条、AI 调用的精简成果预览卡。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const PianoRoll = preload("res://addons/tablet_forge_music/ui/piano_roll.gd")
const MusicStudio = preload("res://addons/tablet_forge_core/core/music_studio.gd")
const PixelCanvas = preload("res://addons/tablet_forge_art/ui/pixel_canvas.gd")

signal notify(text: String)
signal open_full_tool(kind: String, payload: Dictionary)

const SUGGESTIONS := [
	"先读懂项目，按设计页的像素规格告诉我下一步最值得做什么。",
	"读取当前主场景，找出最影响手感的一个问题并直接修复。",
	"用快速画板和我确认 16×16 主角的造型方向，再开始做。"
]

var app
var scroll: ScrollContainer
var msg_box: VBoxContainer
var input: TextEdit
var send_btn: Button
var stop_btn: Button
var status_lbl: Label
var session_opt: OptionButton
var new_btn: Button
var approval_panel: PanelContainer
var approval_kicker: Label
var approval_title: Label
var approval_summary: Label
var approval_details: Label
var approval_allow_btn: Button
var approval_remember_btn: Button
var approval_deny_btn: Button
var artifact_panel: PanelContainer
var artifact_body: VBoxContainer
var artifact_kind: String = ""
var artifact_path: String = ""
var artifact_payload: Dictionary = {}
var artifact_inline_canvas = null
var artifact_music_preview = null
var artifact_play_btn: Button = null
var artifact_player: AudioStreamPlayer = null
var artifact_playing: bool = false
var music_preview_scroll: ScrollContainer = null
var music_track_row: HBoxContainer = null
var _music_track: int = 0
var _music_sel_step: int = -1
var _music_audition_player: AudioStreamPlayer = null
const MUSIC_PREVIEW_COLORS := [Color("#9BE8CF"), Color("#9CC2FF"), Color("#D7B8FF"), Color("#FFCF7A"), Color("#FF9B9B"), Color("#7FE0D0"), Color("#B8D0FF"), Color("#E8C27A")]
var inline_abs: String = ""
var inline_palette_row: HBoxContainer = null
var inline_erase_btn: Button = null
var inline_status: Label = null
var inline_color: Color = Color("#9BE8CF")
var inline_eraser: bool = false
var _tool_rows: Dictionary = {}
var _updating_sessions: bool = false
var _welcome: Control = null
var _running: bool = false


func build(p_app) -> void:
	app = p_app
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	_build_top()
	_build_messages()
	_build_artifact_panel()
	_build_approval_panel()
	_build_composer()
	_connect_signals()
	_render_history()
	refresh_sessions()
	refresh_approval()


func _build_top() -> void:
	var row := UIKit.hbox(8)
	session_opt = UIKit.option_button()
	session_opt.custom_minimum_size = Vector2(220, 38)
	session_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	session_opt.clip_text = true
	session_opt.tooltip_text = "切换历史对话"
	row.add_child(session_opt)
	new_btn = UIKit.button("新对话", "secondary", true)
	new_btn.tooltip_text = "保留当前对话历史，开始一段新对话；固定记忆不会丢"
	row.add_child(new_btn)
	status_lbl = UIKit.label("", 12, UIKit.MUTED)
	status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_lbl.clip_text = true
	row.add_child(status_lbl)
	add_child(row)


func _build_messages() -> void:
	scroll = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	add_child(scroll)
	msg_box = UIKit.vbox(10)
	msg_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	msg_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(msg_box)


func _build_approval_panel() -> void:
	approval_panel = UIKit.panel(UIKit.WARN_BG, 12, UIKit.WARN_BORDER, 1, Vector4(14, 12, 14, 12))
	approval_panel.visible = false
	var v := UIKit.vbox(6)
	var head := UIKit.hbox(8)
	approval_kicker = UIKit.label("权限申请", 11, UIKit.WARN)
	head.add_child(approval_kicker)
	approval_title = UIKit.label("", 15, UIKit.TEXT)
	approval_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	approval_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	approval_title.clip_text = true
	head.add_child(approval_title)
	v.add_child(head)
	approval_summary = UIKit.label("", 13, UIKit.TEXT2, true)
	v.add_child(approval_summary)
	approval_details = UIKit.label("", 12, UIKit.MUTED, true)
	v.add_child(approval_details)
	var btns := UIKit.flow(8, 6)
	approval_allow_btn = UIKit.button("允许一次", "primary", true)
	approval_remember_btn = UIKit.button("本次运行记住", "secondary", true)
	approval_deny_btn = UIKit.button("拒绝", "danger", true)
	btns.add_child(approval_allow_btn)
	btns.add_child(approval_remember_btn)
	btns.add_child(approval_deny_btn)
	v.add_child(btns)
	approval_panel.add_child(v)
	approval_allow_btn.pressed.connect(_on_allow_once)
	approval_remember_btn.pressed.connect(_on_allow_remember)
	approval_deny_btn.pressed.connect(_on_deny)
	add_child(approval_panel)


func _build_artifact_panel() -> void:
	artifact_panel = UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(12, 10, 12, 10))
	artifact_panel.visible = false
	artifact_body = UIKit.vbox(6)
	artifact_panel.add_child(artifact_body)
	add_child(artifact_panel)


func _build_composer() -> void:
	var panel := UIKit.panel(UIKit.BG, 14, UIKit.BORDER, 1, Vector4(10, 10, 10, 10))
	var v := UIKit.vbox(6)
	var row := UIKit.hbox(8)
	input = UIKit.text_edit("描述你想做的游戏功能，或让 AI 读取项目后直接动手…")
	input.custom_minimum_size = Vector2(0, 76)
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(input)
	var btn_col := UIKit.vbox(6)
	send_btn = UIKit.button("发送", "primary")
	send_btn.custom_minimum_size = Vector2(88, 44)
	stop_btn = UIKit.button("停止", "danger")
	stop_btn.custom_minimum_size = Vector2(88, 40)
	stop_btn.visible = false
	btn_col.add_child(send_btn)
	btn_col.add_child(stop_btn)
	row.add_child(btn_col)
	v.add_child(row)
	var hint_row := UIKit.hbox(8)
	var hint := UIKit.label("Enter 发送 · Shift+Enter 换行 · 权限外操作会先问你", 11, UIKit.FAINT)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.clip_text = true
	hint_row.add_child(hint)
	v.add_child(hint_row)
	panel.add_child(v)
	add_child(panel)


func _connect_signals() -> void:
	session_opt.item_selected.connect(_on_session_selected)
	new_btn.pressed.connect(_on_new_session)
	send_btn.pressed.connect(_on_send)
	stop_btn.pressed.connect(_on_stop)
	input.gui_input.connect(_on_input_gui)
	app.agent.state_changed.connect(_on_state_changed)
	app.agent.message_added.connect(_on_message_added)
	app.agent.assistant_message.connect(_on_assistant_message)
	app.agent.tool_started.connect(_on_tool_started)
	app.agent.tool_finished.connect(_on_tool_finished)
	app.agent.error_occurred.connect(_on_error)
	app.agent.turn_finished.connect(_on_turn_finished)
	app.agent.session_loaded.connect(_on_session_loaded)
	app.agent.session_updated.connect(_on_session_updated)
	app.security.approval_changed.connect(refresh_approval)
	app.memory.changed.connect(_on_memory_changed)


# ---------------------------------------------------------------------------
# 消息渲染
# ---------------------------------------------------------------------------

func _remove_welcome() -> void:
	if is_instance_valid(_welcome):
		_welcome.queue_free()
		_welcome = null


func _show_welcome() -> void:
	if is_instance_valid(_welcome):
		_welcome.queue_free()
	var p := UIKit.panel(UIKit.CARD, 14, UIKit.BORDER_SOFT, 1, Vector4(16, 14, 16, 14))
	var v := UIKit.vbox(8)
	v.add_child(UIKit.label("从一个小目标开始", 17, UIKit.TEXT))
	v.add_child(UIKit.label("让 AI 先读懂项目，再一起把核心玩法做出来。改动都有快照，可随时回滚。", 13, UIKit.MUTED, true))
	for s in SUGGESTIONS:
		var b := UIKit.button(s, "secondary", true)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(0, 40)
		b.pressed.connect(_use_suggestion.bind(s))
		v.add_child(b)
	p.add_child(v)
	msg_box.add_child(p)
	_welcome = p


func _use_suggestion(text: String) -> void:
	if _running:
		return
	input.text = text
	_on_send()


func _render_history() -> void:
	_tool_rows.clear()
	UIKit.clear_children(msg_box)
	_welcome = null
	var msgs: Array = app.agent.messages
	if msgs.is_empty():
		_show_welcome()
		return
	for m in msgs:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		var role := str(m.get("role", ""))
		var content := str(m.get("content", ""))
		if role == "user":
			_append_card("user", content)
		elif role == "assistant":
			if content.strip_edges() != "":
				_append_card("assistant", content)
		elif role == "tool":
			_append_tool_history(content)
	_scroll_bottom()


func _append_tool_history(content: String) -> void:
	var first := content.strip_edges().replace("\n", " ")
	if first == "":
		first = "（无输出）"
	var l := UIKit.label("工具结果 · " + Util.truncate(first, 150), 12, UIKit.FAINT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(0, 0)
	msg_box.add_child(l)


func _append_card(role: String, content: String) -> PanelContainer:
	var is_user := role == "user"
	var p := UIKit.panel(UIKit.CARD2 if is_user else UIKit.CARD, 12, UIKit.BORDER if is_user else UIKit.BORDER_SOFT, 1, Vector4(14, 10, 14, 10))
	var v := UIKit.vbox(6)
	var head := UIKit.hbox(8)
	head.add_child(UIKit.label("你" if is_user else "AI 工坊", 12, UIKit.TEXT if is_user else UIKit.ACCENT))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	if content.strip_edges() != "":
		var pin := UIKit.button("固定", "ghost", true)
		pin.tooltip_text = "固定到长期记忆，换新对话也记得"
		pin.pressed.connect(_pin_content.bind(role, content))
		head.add_child(pin)
	v.add_child(head)
	var rt := UIKit.rich_text(content, 14, UIKit.TEXT)
	v.add_child(rt)
	p.add_child(v)
	msg_box.add_child(p)
	return p


func _pin_content(role: String, content: String) -> void:
	var tag := "用户消息" if role == "user" else "AI 结论"
	var res: Dictionary = app.memory.add(content, tag, "user")
	if bool(res.get("ok", false)):
		notify.emit("已固定为长期记忆，可在「记忆」页查看或遗忘")
	else:
		notify.emit(str(res.get("error", "固定失败")))


func _on_memory_changed() -> void:
	# 记忆页已刷新；这里只给轻提示，不重复渲染消息
	pass


func _on_message_added(message: Dictionary) -> void:
	if str(message.get("role", "")) != "user":
		return
	_remove_welcome()
	_append_card("user", str(message.get("content", "")))
	_scroll_bottom()


func _on_assistant_message(message: Dictionary) -> void:
	var text := str(message.get("content", ""))
	if text.strip_edges() == "":
		return
	_append_card("assistant", text)
	_scroll_bottom()


func _on_tool_started(info: Dictionary) -> void:
	_remove_welcome()
	var l := UIKit.label("调用工具 %s · %s" % [str(info.get("name", "")), str(info.get("args_summary", ""))], 12, UIKit.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg_box.add_child(l)
	_tool_rows[str(info.get("id", ""))] = l
	if _running:
		status_lbl.text = "正在执行：%s" % str(info.get("name", ""))
	_scroll_bottom()


func _on_tool_finished(info: Dictionary) -> void:
	var id := str(info.get("id", ""))
	var ok := bool(info.get("ok", false))
	var secs := float(info.get("ms", 0)) / 1000.0
	var text := "工具 %s · %s · %.1fs · %s" % [str(info.get("name", "")), "完成" if ok else "未完成", secs, str(info.get("summary", ""))]
	var l: Label = _tool_rows.get(id, null)
	if is_instance_valid(l):
		l.text = text
		l.add_theme_color_override("font_color", UIKit.FAINT if ok else UIKit.DANGER)
	else:
		var nl := UIKit.label(text, 12, UIKit.FAINT if ok else UIKit.DANGER)
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		msg_box.add_child(nl)
	if _running:
		status_lbl.text = "AI 正在思考…"
	_scroll_bottom()


# ---------------------------------------------------------------------------
# 会话
# ---------------------------------------------------------------------------

func refresh_sessions() -> void:
	if session_opt == null:
		return
	_updating_sessions = true
	session_opt.clear()
	var list: Array = app.session_store.list_sessions()
	var cur_id := str(app.agent.session.get("id", ""))
	var selected := -1
	for i in range(list.size()):
		var s: Dictionary = list[i]
		var title := Util.truncate(str(s.get("title", "新对话")), 20)
		session_opt.add_item("%s · %s" % [title, Util.human_time(str(s.get("updated_at", "")))])
		session_opt.set_item_metadata(i, str(s.get("id", "")))
		if str(s.get("id", "")) == cur_id:
			selected = i
	if selected >= 0:
		session_opt.select(selected)
	_updating_sessions = false


func _on_session_selected(idx: int) -> void:
	if _updating_sessions:
		return
	if app.agent.running:
		notify.emit("AI 正在执行任务，先停止或等它完成再切换对话")
		refresh_sessions()
		return
	var id := str(session_opt.get_item_metadata(idx))
	if id != str(app.agent.session.get("id", "")):
		app.agent.load_session(id)


func _on_new_session() -> void:
	if app.agent.running:
		notify.emit("AI 正在执行任务，先停止或等它完成再新建对话")
		return
	app.agent.new_session()
	notify.emit("已开始新对话；固定记忆仍然有效")


func _on_session_loaded() -> void:
	_stop_artifact_player()
	artifact_inline_canvas = null
	artifact_music_preview = null
	artifact_panel.visible = false
	_render_history()
	refresh_sessions()


func _on_session_updated() -> void:
	refresh_sessions()


# ---------------------------------------------------------------------------
# 发送 / 停止
# ---------------------------------------------------------------------------

func _on_input_gui(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and (k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER) and not k.shift_pressed:
			if DisplayServer.is_touchscreen_available():
				return
			accept_event()
			_on_send()


func _on_send() -> void:
	if _running or app.agent.running:
		return
	var text := input.text.strip_edges()
	if text == "":
		return
	input.text = ""
	await app.agent.run_turn(text)


func _on_stop() -> void:
	if not app.agent.running:
		return
	stop_btn.disabled = true
	status_lbl.text = "正在停止：等待当前模型请求返回…"
	app.agent.cancel()


func _on_state_changed(running: bool) -> void:
	_running = running
	send_btn.disabled = running
	stop_btn.visible = running
	stop_btn.disabled = false
	stop_btn.text = "停止"
	input.editable = not running
	if running:
		status_lbl.text = "AI 正在思考…"
	else:
		status_lbl.text = ""


func _on_error(text: String) -> void:
	if app.agent.running and text.begins_with("正在停止"):
		status_lbl.text = text
		return
	_remove_welcome()
	var p := UIKit.panel(UIKit.DANGER_BG, 12, UIKit.DANGER_BORDER, 1, Vector4(14, 10, 14, 10))
	var v := UIKit.vbox(4)
	v.add_child(UIKit.label("出错了", 12, UIKit.DANGER))
	v.add_child(UIKit.rich_text(text, 13, Color("#FFD6D6")))
	p.add_child(v)
	msg_box.add_child(p)
	_scroll_bottom()


func _on_turn_finished(info: Dictionary) -> void:
	refresh_sessions()
	refresh_approval()
	_scroll_bottom()


func _scroll_bottom() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if is_instance_valid(scroll):
		scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)


# ---------------------------------------------------------------------------
# 权限审批条
# ---------------------------------------------------------------------------

func refresh_approval() -> void:
	var req = app.security.get_pending_request()
	if req == null or typeof(req) != TYPE_DICTIONARY:
		approval_panel.visible = false
		return
	var risk := str(req.get("risk", "medium"))
	approval_kicker.text = "高危操作确认" if risk == "high" else ("权限申请" if str(req.get("kind", "")).begins_with("outside") else "操作确认")
	approval_kicker.add_theme_color_override("font_color", UIKit.DANGER if risk == "high" else UIKit.WARN)
	approval_title.text = str(req.get("title", "需要你的确认"))
	approval_summary.text = str(req.get("summary", ""))
	approval_details.text = str(req.get("details", ""))
	var scope: Dictionary = req.get("scope", {})
	var can_remember := bool(req.get("grantable", false))
	approval_remember_btn.visible = can_remember
	if can_remember:
		match str(scope.get("type", "")):
			"outside_path":
				approval_remember_btn.text = "本次运行记住此路径"
			"mcp":
				approval_remember_btn.text = "本次运行记住此工具"
			_:
				approval_remember_btn.text = "本次运行记住此类操作"
	approval_panel.visible = true


func _resolve_current(allow: bool, remember: bool) -> void:
	var req = app.security.get_pending_request()
	if req == null or typeof(req) != TYPE_DICTIONARY:
		return
	app.security.resolve(str(req.get("id", "")), allow, remember)


func _on_allow_once() -> void:
	_resolve_current(true, false)


func _on_allow_remember() -> void:
	_resolve_current(true, true)


func _on_deny() -> void:
	_resolve_current(false, false)


# ---------------------------------------------------------------------------
# AI 可编辑精简预览（直接改；完整工具在顶栏「画板」「配乐」）
# ---------------------------------------------------------------------------

func show_artifact(kind: String, data: Dictionary) -> void:
	_stop_artifact_player()
	artifact_kind = kind
	artifact_payload = data.duplicate(true)
	artifact_path = str(data.get("path", ""))
	artifact_inline_canvas = null
	artifact_music_preview = null
	artifact_play_btn = null
	inline_palette_row = null
	inline_erase_btn = null
	inline_status = null
	inline_abs = ""
	UIKit.clear_children(artifact_body)
	var head := UIKit.hbox(8)
	head.add_child(UIKit.label("可编辑预览", 11, UIKit.ACCENT))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(UIKit.label("改完自动写回", 11, UIKit.FAINT) if kind == "image" else UIKit.label("点格子切换音符", 11, UIKit.FAINT))
	artifact_body.add_child(head)
	if kind == "image":
		_build_inline_image(data)
	elif kind == "music":
		_build_inline_music(data)
	artifact_panel.visible = true
	_scroll_bottom()


func _artifact_abs(raw_path: String) -> String:
	var p := raw_path.strip_edges()
	if p == "":
		return ""
	if p.begins_with("res://") or p.begins_with("user://"):
		return ProjectSettings.globalize_path(p)
	return Util.canonical_path(p, app.project_root)


func _build_inline_image(data: Dictionary) -> void:
	artifact_body.add_child(UIKit.label(str(data.get("summary", "AI 更新了图片")), 12, UIKit.TEXT2, true))
	var abs_path := _artifact_abs(artifact_path)
	var img := Image.new()
	var ok: bool = abs_path != "" and FileAccess.file_exists(abs_path) and img.load(abs_path) == OK
	if not ok:
		artifact_body.add_child(UIKit.label("无法读取图片：" + artifact_path, 12, UIKit.DANGER))
		_build_image_buttons(false)
		return
	if maxi(img.get_width(), img.get_height()) <= 256:
		inline_abs = abs_path
		inline_color = PixelCanvas.PALETTE[1]
		inline_eraser = false
		artifact_inline_canvas = PixelCanvas.new(img.get_width(), img.get_height())
		artifact_inline_canvas.bg_color = Color("#0B0C10")
		artifact_inline_canvas.custom_minimum_size = Vector2(0, 168)
		artifact_inline_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		artifact_inline_canvas.load_from_image(img)
		artifact_inline_canvas.set_color(inline_color)
		artifact_body.add_child(artifact_inline_canvas)
		artifact_inline_canvas.stroke_ended.connect(_on_inline_edited)

		var tools := UIKit.flow(5, 5)
		inline_palette_row = UIKit.hbox(4)
		tools.add_child(inline_palette_row)
		_rebuild_inline_palette()
		inline_erase_btn = UIKit.button("橡皮", "secondary", true)
		inline_erase_btn.pressed.connect(_toggle_inline_eraser)
		tools.add_child(inline_erase_btn)
		var undo_b := UIKit.button("撤销", "secondary", true)
		undo_b.pressed.connect(func(): artifact_inline_canvas.undo())
		tools.add_child(undo_b)
		var save_b := UIKit.button("写回图片", "primary", true)
		save_b.pressed.connect(_save_inline_image)
		tools.add_child(save_b)
		artifact_body.add_child(tools)

		var st := UIKit.hbox(6)
		inline_status = UIKit.label("%d×%d · %s" % [img.get_width(), img.get_height(), artifact_path], 11, UIKit.MUTED, true)
		inline_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inline_status.clip_text = true
		st.add_child(inline_status)
		artifact_body.add_child(st)
		_build_image_buttons(true)
	else:
		var tex := ImageTexture.create_from_image(img)
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(0, 128)
		tr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		artifact_body.add_child(tr)
		_build_image_buttons(false)


func _build_image_buttons(with_inline: bool) -> void:
	var row := UIKit.flow(8, 6)
	var open_btn := UIKit.button("打开完整画板", "secondary" if with_inline else "primary", true)
	open_btn.pressed.connect(func(): open_full_tool.emit("image", {"path": artifact_path}))
	row.add_child(open_btn)
	var hide_btn := UIKit.button("收起", "ghost", true)
	hide_btn.pressed.connect(func(): artifact_panel.visible = false)
	row.add_child(hide_btn)
	artifact_body.add_child(row)


func _inline_dot(c: Color, selected: bool) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(22, 22)
	var border: Color = UIKit.TEXT if selected else Color(1, 1, 1, 0.14)
	b.add_theme_stylebox_override("normal", UIKit.style(c, 11, border, 2 if selected else 1, Vector4(0, 0, 0, 0)))
	b.add_theme_stylebox_override("hover", UIKit.style(c.lightened(0.12), 11, UIKit.TEXT, 2, Vector4(0, 0, 0, 0)))
	b.add_theme_stylebox_override("pressed", UIKit.style(c.darkened(0.1), 11, UIKit.TEXT, 2, Vector4(0, 0, 0, 0)))
	return b


func _rebuild_inline_palette() -> void:
	if inline_palette_row == null or not is_instance_valid(inline_palette_row):
		return
	UIKit.clear_children(inline_palette_row)
	var n: int = PixelCanvas.PALETTE.size()
	for i in range(n):
		var c: Color = PixelCanvas.PALETTE[i]
		var b := _inline_dot(c, c.to_rgba32() == inline_color.to_rgba32())
		b.pressed.connect(_pick_inline_color.bind(c))
		inline_palette_row.add_child(b)


func _pick_inline_color(c: Color) -> void:
	inline_color = c
	inline_eraser = false
	if inline_erase_btn != null and is_instance_valid(inline_erase_btn):
		inline_erase_btn.text = "橡皮"
		inline_erase_btn.add_theme_color_override("font_color", UIKit.TEXT2)
	if artifact_inline_canvas != null:
		artifact_inline_canvas.set_tool("pen")
		artifact_inline_canvas.set_color(c)
	_rebuild_inline_palette()


func _toggle_inline_eraser() -> void:
	inline_eraser = not inline_eraser
	if artifact_inline_canvas == null or inline_erase_btn == null:
		return
	artifact_inline_canvas.set_tool("eraser" if inline_eraser else "pen")
	artifact_inline_canvas.set_color(inline_color)
	inline_erase_btn.text = "橡皮：开" if inline_eraser else "橡皮"
	inline_erase_btn.add_theme_color_override("font_color", UIKit.ACCENT if inline_eraser else UIKit.TEXT2)


func _on_inline_edited() -> void:
	if inline_status != null and is_instance_valid(inline_status):
		inline_status.text = "有未写回的修改 · 点「写回图片」保存到 " + artifact_path


func _save_inline_image() -> void:
	if artifact_inline_canvas == null or inline_abs == "":
		return
	var img: Image = artifact_inline_canvas.to_image(1)
	var ext := inline_abs.get_extension().to_lower()
	var err := OK
	if ext == "jpg" or ext == "jpeg":
		img.convert(Image.FORMAT_RGB8)
		err = img.save_jpg(inline_abs, 0.92)
	elif ext == "webp":
		err = img.save_webp(inline_abs, false, 0.92)
	else:
		err = img.save_png(inline_abs)
	if err != OK:
		if inline_status != null:
			inline_status.text = "写回失败（%d）" % err
		notify.emit("图片写回失败")
		return
	if inline_status != null:
		inline_status.text = "已写回 %s · %d×%d" % [artifact_path, img.get_width(), img.get_height()]
	app.notify_files_changed()
	notify.emit("图片修改已写回：" + artifact_path)


# ---- 配乐预览（内嵌钢琴卷帘：点格子写音符、拖音符移调/改时值、右键删除） ----

func _build_inline_music(data: Dictionary) -> void:
	artifact_body.add_child(UIKit.label(str(data.get("summary", "AI 更新了配乐")), 12, UIKit.TEXT2, true))
	_music_track = 0
	_music_sel_step = -1
	music_track_row = UIKit.hbox(4)
	artifact_body.add_child(music_track_row)
	music_preview_scroll = ScrollContainer.new()
	music_preview_scroll.custom_minimum_size = Vector2(0, 228)
	music_preview_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	music_preview_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	music_preview_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	artifact_music_preview = PianoRoll.new()
	artifact_music_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	artifact_music_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	artifact_music_preview.cell_clicked.connect(_on_music_roll_cell)
	artifact_music_preview.note_clicked.connect(_on_music_note_clicked)
	artifact_music_preview.note_right_clicked.connect(_on_music_note_right_clicked)
	artifact_music_preview.note_drag_committed.connect(_on_music_note_drag_committed)
	music_preview_scroll.add_child(artifact_music_preview)
	artifact_body.add_child(music_preview_scroll)
	_refresh_music_preview()
	_center_music_preview()
	var row2 := UIKit.flow(8, 6)
	artifact_play_btn = UIKit.button("试听", "secondary", true)
	artifact_play_btn.pressed.connect(_toggle_artifact_play)
	row2.add_child(artifact_play_btn)
	var open_btn2 := UIKit.button("打开完整配乐", "primary", true)
	open_btn2.pressed.connect(func(): open_full_tool.emit("music", {}))
	row2.add_child(open_btn2)
	var hide_btn2 := UIKit.button("收起", "ghost", true)
	hide_btn2.pressed.connect(func(): artifact_panel.visible = false)
	row2.add_child(hide_btn2)
	artifact_body.add_child(row2)


func _music_track_color(i: int) -> Color:
	return MUSIC_PREVIEW_COLORS[i % MUSIC_PREVIEW_COLORS.size()]


func _refresh_music_preview() -> void:
	if artifact_music_preview == null or not is_instance_valid(artifact_music_preview):
		return
	var p: Dictionary = app.music.pattern
	var tracks: Array = p.get("tracks", [])
	_music_track = clampi(_music_track, 0, maxi(0, tracks.size() - 1))
	artifact_music_preview.set_model(p, _music_track, _music_sel_step, _music_track_color(_music_track))
	call_deferred("_rebuild_music_track_chips")


func _center_music_preview() -> void:
	call_deferred("_do_center_music_preview")


func _do_center_music_preview() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if music_preview_scroll != null and is_instance_valid(music_preview_scroll):
		music_preview_scroll.scroll_vertical = 11 * 21


func _rebuild_music_track_chips() -> void:
	if music_track_row == null or not is_instance_valid(music_track_row):
		return
	UIKit.clear_children(music_track_row)
	var tracks: Array = app.music.pattern.get("tracks", [])
	for i in range(tracks.size()):
		var tr: Dictionary = tracks[i]
		var b := UIKit.button(str(i + 1) + " " + str(tr.get("name", "轨道")), "tab")
		b.custom_minimum_size = Vector2(0, 28)
		b.add_theme_font_size_override("font_size", 11)
		b.tooltip_text = "%s · %s" % [str(tr.get("name", "")), str(tr.get("instrument", ""))]
		if i == _music_track:
			UIKit.set_tab_active(b)
		else:
			UIKit.set_tab_inactive(b)
			b.add_theme_color_override("font_color", _music_track_color(i))
		b.pressed.connect(_on_music_track_chip.bind(i))
		music_track_row.add_child(b)


func _on_music_track_chip(idx: int) -> void:
	_music_track = idx
	_music_sel_step = -1
	_refresh_music_preview()
	_center_music_preview()


func _ensure_music_track(tr: Dictionary, steps: int) -> void:
	var notes: Array = tr.get("notes", [])
	if not (notes is Array):
		notes = []
		tr["notes"] = notes
	var lens: Array = tr.get("lens", [])
	if not (lens is Array):
		lens = []
		tr["lens"] = lens
	var vels: Array = tr.get("vels", [])
	if not (vels is Array):
		vels = []
		tr["vels"] = vels
	var dl: int = 2 if str(tr.get("instrument", "pluck")) == "pad" else 1
	while notes.size() < steps:
		notes.append(null)
	while lens.size() < steps:
		lens.append(dl)
	while vels.size() < steps:
		vels.append(100)
	while notes.size() > steps:
		notes.pop_back()
	while lens.size() > steps:
		lens.pop_back()
	while vels.size() > steps:
		vels.pop_back()


func _music_edit(track_idx: int, mutator: Callable) -> bool:
	var p: Dictionary = app.music.pattern.duplicate(true)
	var tracks: Array = p.get("tracks", [])
	if track_idx < 0 or track_idx >= tracks.size():
		return false
	var steps: int = clampi(int(p.get("steps", 16)), 16, 128)
	var tr: Dictionary = tracks[track_idx]
	_ensure_music_track(tr, steps)
	var changed: bool = mutator.call(tr, steps)
	if not changed:
		return false
	tracks[track_idx] = tr
	p["tracks"] = tracks
	app.music.set_pattern(p)
	_stop_artifact_player()
	_refresh_music_preview()
	app.ui_request.emit("music_changed", {})
	return true


func _music_audition(inst: String, notes) -> void:
	if inst == "":
		return
	var keys: Array = MusicStudio._note_list(notes) if app != null else []
	if keys.is_empty():
		return
	if inst != "drumkit" and inst != "sampler":
		var valid: Array = []
		for k in keys:
			if app.music.note_to_midi(str(k)) >= 0:
				valid.append(str(k))
		keys = valid if not valid.is_empty() else ["C4"]
	if _music_audition_player == null or not is_instance_valid(_music_audition_player):
		_music_audition_player = AudioStreamPlayer.new()
		_music_audition_player.bus = "Master"
		add_child(_music_audition_player)
	var stream: AudioStreamWAV
	if inst == "sampler":
		stream = app.music.render_track_note_stream(_music_track, keys, 0.5)
	else:
		stream = app.music.render_note_stream(inst, keys, 0.16)
	if stream != null:
		_music_audition_player.stream = stream
		_music_audition_player.play()


func _on_music_roll_cell(row_idx: int, step: int) -> void:
	var tr_idx: int = _music_track
	var ok: bool = _music_edit(tr_idx, func(tr: Dictionary, steps: int) -> bool:
		if step < 0 or step >= steps:
			return false
		var rows: Array = tr.get("rows", [])
		if row_idx < 0 or row_idx >= rows.size():
			return false
		var pitch := str(rows[row_idx])
		var notes: Array = tr["notes"]
		var cell: Array = MusicStudio._note_list(notes[step])
		if cell.has(pitch):
			cell.erase(pitch)
		else:
			cell.append(pitch)
		notes[step] = cell
		if cell.is_empty():
			tr["lens"][step] = 1
			tr["vels"][step] = 100
			_music_sel_step = -1
		else:
			tr["lens"][step] = 1 if str(tr.get("instrument", "pluck")) == "drumkit" else (2 if str(tr.get("instrument", "pluck")) == "pad" else 1)
			tr["vels"][step] = 100
			_music_sel_step = step
		return true)
	if ok:
		var tracks: Array = app.music.pattern.get("tracks", [])
		if tr_idx < tracks.size():
			var tr2: Dictionary = tracks[tr_idx]
			var notes2: Array = tr2.get("notes", [])
			if step >= 0 and step < notes2.size():
				var cell2: Array = MusicStudio._note_list(notes2[step])
				if not cell2.is_empty():
					_music_audition(str(tr2.get("instrument", "pluck")), cell2)


func _on_music_note_clicked(step: int, pitch: String = "") -> void:
	_music_sel_step = step
	if artifact_music_preview != null and is_instance_valid(artifact_music_preview):
		artifact_music_preview.set_selected(step)
		var tracks: Array = app.music.pattern.get("tracks", [])
		if _music_track >= 0 and _music_track < tracks.size():
			var tr: Dictionary = tracks[_music_track]
			var notes: Array = tr.get("notes", [])
			if step >= 0 and step < notes.size():
				var cell: Array = MusicStudio._note_list(notes[step])
				if not cell.is_empty():
					_music_audition(str(tr.get("instrument", "pluck")), cell)


func _on_music_note_right_clicked(step: int, pitch: String = "") -> void:
	var ok: bool = _music_edit(_music_track, func(tr: Dictionary, steps: int) -> bool:
		if step < 0 or step >= steps:
			return false
		var cell: Array = MusicStudio._note_list(tr["notes"][step])
		if pitch != "" and cell.has(pitch):
			cell.erase(pitch)
		else:
			cell.clear()
		tr["notes"][step] = cell
		if cell.is_empty():
			tr["lens"][step] = 1
			tr["vels"][step] = 100
			if _music_sel_step == step:
				_music_sel_step = -1
		return true)
	if ok:
		notify.emit("已删除第 %d 步音符" % (step + 1))


func _on_music_note_drag_committed(step: int, new_step: int, new_len: int, pitch: String = "") -> void:
	var new_sel: int = new_step
	var ok: bool = _music_edit(_music_track, func(tr: Dictionary, steps: int) -> bool:
		if step < 0 or step >= steps:
			return false
		var notes: Array = tr["notes"]
		var src_cell: Array = MusicStudio._note_list(notes[step])
		if src_cell.is_empty():
			return false
		var move_pitch: String = pitch if pitch != "" and src_cell.has(pitch) else str(src_cell[0])
		var ln: int = clampi(new_len, 1, 8)
		if new_step != step:
			if new_step < 0 or new_step >= steps:
				return false
			ln = mini(ln, steps - new_step)
			var dst_cell: Array = MusicStudio._note_list(notes[new_step])
			if not dst_cell.has(move_pitch):
				dst_cell.append(move_pitch)
			notes[new_step] = dst_cell
			tr["lens"][new_step] = ln
			tr["vels"][new_step] = tr["vels"][step]
			src_cell.erase(move_pitch)
			notes[step] = src_cell
			if src_cell.is_empty():
				tr["lens"][step] = 1
				tr["vels"][step] = 100
		else:
			if str(tr.get("instrument", "pluck")) == "drumkit":
				return false
			tr["lens"][step] = mini(ln, steps - step)
		return true)
	if ok:
		_music_sel_step = new_sel
		_refresh_music_preview()


func _on_music_cell_clicked(track_idx: int, step: int) -> void:
	if track_idx < 0 or track_idx >= app.music.pattern.get("tracks", []).size():
		return
	_music_track = track_idx
	_legacy_music_toggle(track_idx, step)


func _legacy_music_toggle(track_idx: int, step: int) -> void:
	var ok: bool = _music_edit(track_idx, func(tr: Dictionary, steps: int) -> bool:
		if step < 0 or step >= steps:
			return false
		var notes: Array = tr["notes"]
		var cell: Array = MusicStudio._note_list(notes[step])
		if not cell.is_empty():
			notes[step] = []
			tr["lens"][step] = 1
			tr["vels"][step] = 100
		else:
			var rows: Array = tr.get("rows", [])
			if rows.is_empty():
				return false
			var is_drum: bool = str(tr.get("instrument", "")) == "drumkit"
			cell = [str(rows[0]) if is_drum else str(rows[int(rows.size() / 2)])]
			notes[step] = cell
			tr["lens"][step] = 1 if is_drum else (2 if str(tr.get("instrument", "pluck")) == "pad" else 1)
			tr["vels"][step] = 100
		return true)
	if ok:
		var tracks: Array = app.music.pattern.get("tracks", [])
		if track_idx < tracks.size():
			notify.emit("配乐已改：轨道「%s」第 %d 步" % [str(tracks[track_idx].get("name", "")), step + 1])


func _ensure_artifact_player() -> void:
	if artifact_player == null or not is_instance_valid(artifact_player):
		artifact_player = AudioStreamPlayer.new()
		artifact_player.bus = "Master"
		add_child(artifact_player)
		artifact_player.finished.connect(_on_artifact_player_finished)


func _on_artifact_player_finished() -> void:
	artifact_playing = false
	if artifact_play_btn != null and is_instance_valid(artifact_play_btn):
		artifact_play_btn.text = "试听"


func _stop_artifact_player() -> void:
	if artifact_player != null and is_instance_valid(artifact_player):
		artifact_player.stop()
	artifact_playing = false
	if artifact_play_btn != null and is_instance_valid(artifact_play_btn):
		artifact_play_btn.text = "试听"


func _toggle_artifact_play() -> void:
	if artifact_playing:
		_stop_artifact_player()
		return
	_ensure_artifact_player()
	artifact_player.stream = app.music.render_stream()
	artifact_player.play()
	artifact_playing = true
	if artifact_play_btn != null:
		artifact_play_btn.text = "停止"


# ---- 从画板发送到 AI ----

func send_art_to_ai(path: String, note: String, kind: String) -> void:
	if path.strip_edges() == "":
		return
	var label_cn := "像素画" if kind == "pixel" else "图片"
	var msg := "我把画板里的%s发给你：%s" % [label_cn, path]
	if note.strip_edges() != "":
		msg += "\n说明：" + note.strip_edges()
	msg += "\n请先用 image_info 看一下，再按说明处理。"
	if app.agent.running or _running:
		input.text = msg
		notify.emit("AI 正在执行，消息已填入输入框")
		return
	input.text = msg
	_on_send()


func on_shown() -> void:
	refresh_sessions()
	refresh_approval()
	if artifact_panel.visible and artifact_kind == "music" and artifact_music_preview != null and is_instance_valid(artifact_music_preview):
		_refresh_music_preview()
	_scroll_bottom()

# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 主对话循环：主模型 ↔ 工具 ↔ 权限网关 ↔ 省钱代理 ↔ 快速画板，全部围绕同一个项目上下文。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const ConfigStore = preload("res://addons/tablet_forge_core/core/config.gd")

signal state_changed(running: bool)
signal message_added(message: Dictionary)
signal assistant_message(message: Dictionary)
signal tool_started(info: Dictionary)
signal tool_finished(info: Dictionary)
signal turn_finished(info: Dictionary)
signal error_occurred(text: String)
signal session_loaded
signal session_updated

var app
var session: Dictionary = {}
var messages: Array = []
var running: bool = false
var cancelled: bool = false
var turn_snapshot_id: String = ""
var turn_extra_messages: Array = []


func _init(p_app) -> void:
	app = p_app


func _session_cost() -> float:
	return float(session.get("cost", 0.0))


func session_tokens() -> Dictionary:
	return session.get("tokens", {"input": 0, "output": 0})


func load_or_create() -> void:
	var s: Dictionary = app.session_store.load_or_create_current()
	_activate_session(s)


func load_session(id: String) -> void:
	if running:
		return
	var s: Dictionary = app.session_store.load_session(id)
	if s.is_empty():
		return
	app.session_store.set_current_id(id)
	_activate_session(s)


func new_session() -> void:
	if running:
		return
	var s: Dictionary = app.session_store.create_session()
	_activate_session(s)


func _activate_session(s: Dictionary) -> void:
	session = s
	messages = session.get("messages", [])
	if typeof(session.get("tokens", null)) != TYPE_DICTIONARY:
		session["tokens"] = {"input": 0, "output": 0}
	if not session.has("cost"):
		session["cost"] = 0.0
	if not session.has("helper_calls"):
		session["helper_calls"] = 0
	app.session_store.set_current_id(str(session.get("id", "")))
	session_loaded.emit()
	session_updated.emit()


func _save() -> void:
	if session.is_empty():
		return
	session["messages"] = messages
	app.session_store.save_session(session)


func save_now() -> void:
	# 切后台/收起面板时立即落盘，不等待本轮结束。
	_save()


func _add_usage(usage: Dictionary, cost: float, is_helper: bool = false) -> void:
	var tokens: Dictionary = session.get("tokens", {"input": 0, "output": 0})
	tokens["input"] = int(tokens.get("input", 0)) + int(usage.get("input", 0))
	tokens["output"] = int(tokens.get("output", 0)) + int(usage.get("output", 0))
	session["tokens"] = tokens
	session["cost"] = float(session.get("cost", 0.0)) + cost
	if is_helper:
		session["helper_calls"] = int(session.get("helper_calls", 0)) + 1
	session_updated.emit()


# ===========================================================================
# 系统提示
# ===========================================================================

func _enabled_plugin_names() -> Array:
	var out: Array = []
	for p in ConfigStore.plugin_catalog():
		if app.config_store.get_plugin_enabled(str(p["key"])):
			out.append(str(p["name"]))
	return out


func _policy_text() -> String:
	var sec: Dictionary = app.config_store.config.get("security", {})
	var outside := "需逐次申请" if str(sec.get("outside_project", "ask")) == "ask" else "一律禁止"
	var hr: Dictionary = sec.get("high_risk", {})
	var names := {"overwrite_existing": "覆盖文件", "delete": "删除/移动", "scene_edit": "改场景", "project_settings": "改项目设置", "network_download": "联网下载", "mcp_call": "MCP 调用", "shell": "终端命令"}
	var parts: Array = ["项目外访问=" + outside]
	for k in names.keys():
		var v := str(hr.get(k, "ask"))
		if v == "allow":
			parts.append("%s=自动允许" % names[k])
		elif v == "deny":
			parts.append("%s=禁止" % names[k])
		else:
			parts.append("%s=需确认" % names[k])
	return "；".join(parts)


func _build_system_prompt() -> String:
	var cfg: Dictionary = app.config_store.config
	var helper_on: bool = app.config_store.get_plugin_enabled("helper") and bool(cfg.get("helper", {}).get("enabled", true))
	var helper_profile: Dictionary = app.config_store.profile(app.config_store.helper_profile_id())
	var helper_line := ""
	if helper_on and not helper_profile.is_empty():
		helper_line = "省钱代理已开启（当前指向 %s / %s）。遇到只读检索、长文件摘要、信息整理、写初稿等子任务，优先调用 ask_helper 交给它做，主模型只做决策、编辑与最终核对。files 参数里列出需要它读的项目内文件路径，它就能直接看到内容。\n" % [str(helper_profile.get("label", app.config_store.helper_profile_id())), str(helper_profile.get("model", ""))]
	else:
		helper_line = "省钱代理当前未开启或已被禁用，不要调用 ask_helper。\n"
	var board: Dictionary = cfg.get("board", {})
	var notes: Array = board.get("notes", [])
	var board_text := "标题：" + str(board.get("title", "项目范围提醒")) + "\n"
	if notes.is_empty():
		board_text += "（暂无文字便签）\n"
	else:
		for n in notes:
			board_text += "- " + str(n) + "\n"
	var guard_on := bool(board.get("guard_mode", true))
	var guard_text := ""
	if guard_on:
		guard_text = "范围守门已开启：当用户的新想法明显偏离上面的范围、或可能让项目失焦时，先用一句话指出范围风险，再问是否仍要做；用户坚持时照做，但不要擅自扩张。\n"
	else:
		guard_text = "范围守门已关闭，但仍可在明显跑题时善意提醒。\n"
	var design: Dictionary = cfg.get("design", {})
	var design_text := "分辨率：%s\nTile 尺寸：%s\n核心循环：%s\n像素规格：%s\n" % [str(design.get("resolution", "未定")), str(design.get("tile_size", "16")), str(design.get("core_loop", "未定")), str(design.get("style", "像素风"))]
	var p := ""
	p += "你是「像素工坊」里专攻像素游戏的 Godot 开发搭档，运行在用户的平板 Godot 编辑器内。你的目标是帮用户把游戏真正做出来：直接动手、小步快跑、完成优于完美。AI 面板只负责对话、项目设计、记忆、沙箱与设置；完整像素画板与配乐是 Godot 顶栏的主屏幕工具。\n\n"
	p += "## 环境\n- Godot 版本：%s\n- 项目：%s（项目根为 res://）\n- 平台：%s\n- 已开启能力：%s\n- 权限策略：%s\n\n" % [str(Engine.get_version_info().get("string", "")), str(ProjectSettings.get_setting("application/config/name", "未命名项目")), OS.get_name(), "、".join(_enabled_plugin_names()), _policy_text()]
	p += "## 硬性规则\n"
	p += "1. 只能通过工具读写项目文件和外部资源。项目外路径必须由用户逐次审批或授权；被拒绝后立即停止该路径操作并改方案，绝不重复请求或绕过。\n"
	p += "2. 以下位置受保护，不要尝试读写：.tablet_forge/、.godot/，以及插件自身目录 addons/tablet_forge* 的写入；project.godot 只能通过 project_setting_set 修改。\n"
	p += "3. 修改场景只能用 read_scene 先读，再用 edit_scene/create_scene；不要直接写 .tscn。改项目设置用 project_setting_set。\n"
	p += "4. 写文件前先读；保持改动小而聚焦。每轮开始会自动生成项目快照，用户可在「沙箱」页回滚。\n"
	p += "5. 不要声称执行过未执行的操作或测试；工具报错或被拒绝时如实说明。\n"
	p += "6. 严禁编造 Godot API；不确定时先搜索项目或说明不确定。\n\n"
	p += "## 成本与分工\n" + helper_line
	p += "\n## 像素项目设计规格（用户在顶栏「开发」页或设置里维护）\n" + design_text + "做美术、场景、配乐与代码时优先遵守这些像素规格；需要变更时先明确说明。\n\n"
	p += "## 创作工具（与用户协作）\n"
	p += "- 需要确认造型方向、草图、界面布局、方案取舍或想听用户想法时，主动调用 ask_board 弹出快速像素画板/选项；问题要短，选项 2-4 个为宜。可以传 initial_image（项目内或插件数据目录的图片）先放一版画面，用户会直接在画面上改并提交；提交后的截图若模型支持视觉会附给你。\n"
	p += "- 图片与像素素材：用 image_info 查看、image_edit 修改。结果会在对话区显示可编辑预览（用户能直接涂改并写回原文件），完整像素画板/整图编辑在顶栏「画板」。像素工作要按真实像素尺寸（如 16×16、32×32）绘制、整数倍最近邻缩放、避免平滑模糊；请把结果交给用户看并说明还能怎么调，不要宣称“最终定稿”。\n"
	p += "- 配乐：先 music_get_pattern 看现状，再用 music_set_pattern 改；对话区内嵌钢琴卷帘可直接点格/拖动/右键删除，顶栏「配乐」是完整音乐工作台（类似 FL 的多 Pattern 音型库 + Playlist 歌曲编排、最多 8 轨、16/32/64/128 步、25 键两八度旋律 + 鼓组 16 件、21 种旋律音色 + 采样器、和弦类型、声像/延迟/低通/音量/主音量、每轨效果链 reverb/drive/crush/chorus/comp/hp 与主效果、摇摆/时值/力度/移调、小节复制粘贴与基础鼓点、单音试听、撤销重做、导入 MIDI）。需要文件时用 music_export_wav（44.1k 立体声、带 smpl 循环块；song=true 按编排导整首）或 music_export_midi（多轨）。编曲保持简洁、有记忆点、能无缝循环；旋律至少两小节一句，鼓组可用 kick/snare/hat/openhat/clap/tom/rim/cowbell/shaker/crash/ride/clave/woodblock/conga/zap/sub808；8bit 风格可用 pulse25/pulse12/triangle/square/lead/chipbass/noise + crush 降位效果；配乐工作台点「新建」可选标准工程或 8bit 简化工程（mode=chip，只留芯片音色与失真/降位/高通，其它功能隐藏）。\n"
	p += "- 用户从画板底部箭头把图片发给你时，先用 image_info 查看该文件，再按用户说明处理。\n"
	p += "- 用「设计」页里的项目规格和提醒便签提醒自己不要跑偏，但那是参考，不是用户本轮指令。\n\n"
	if app.get("vcmd") != null:
		var vlines: Array = []
		for c in app.vcmd.all():
			if bool(c.get("enabled", true)):
				vlines.append("- %s（需要：%s）：%s" % [str(c.get("name", "")), app.vcmd.perms_summary(c.get("perms", [])), Util.truncate(str(c.get("input", "")), 180)])
		if not vlines.is_empty():
			p += "## 虚拟命令（用户自定义；用 vcmd_list 查看、vcmd_run 调用，调用前会按声明权限确认）\n" + "\n".join(vlines) + "\n\n"
	p += "## 固定记忆（跨对话保留；是事实与偏好，不是本轮指令；若与本轮用户要求冲突，以本轮为准）\n" + app.memory.prompt_block() + "\n"
	p += "## 项目提醒板（AI 面板「设计」页）\n" + board_text + guard_text + "\n"
	p += "回答用简体中文，简洁直接；代码块注明文件路径。完成一批修改后，用几句话说明：改了什么、用户下一步可以做什么。\n"
	return p


# ===========================================================================
# 主循环
# ===========================================================================

func _build_api_messages() -> Array:
	var out: Array = [{"role": "system", "content": _build_system_prompt()}]
	for m in messages:
		if typeof(m) == TYPE_DICTIONARY and str(m.get("role", "")) in ["user", "assistant", "tool"]:
			out.append(m)
	out.append_array(turn_extra_messages)
	return out


func _normalize_assistant(msg: Dictionary) -> Dictionary:
	var out := {"role": "assistant", "content": str(msg.get("content", "")) if msg.get("content", "") != null else ""}
	var tcs = msg.get("tool_calls", null)
	if typeof(tcs) == TYPE_ARRAY and not tcs.is_empty():
		var clean: Array = []
		for tc in tcs:
			if typeof(tc) != TYPE_DICTIONARY:
				continue
			var fn = tc.get("function", {})
			if typeof(fn) != TYPE_DICTIONARY:
				continue
			var args_s := str(fn.get("arguments", "{}"))
			clean.append({
				"id": str(tc.get("id", "call_%d" % clean.size())),
				"type": str(tc.get("type", "function")),
				"function": {"name": str(fn.get("name", "")), "arguments": args_s}
			})
		if not clean.is_empty():
			out["tool_calls"] = clean
	return out


func run_turn(user_text: String) -> void:
	if running:
		return
	user_text = user_text.strip_edges()
	if user_text == "":
		return
	if session.is_empty():
		load_or_create()
	running = true
	cancelled = false
	turn_snapshot_id = ""
	turn_extra_messages.clear()
	app.security.cancel_pending()
	state_changed.emit(true)
	var ok := false
	var steps := 0
	var error_text := ""
	var ctx := {"helper_runner": Callable(self, "_run_helper_tool"), "quick_board_runner": Callable(self, "_run_quick_board_tool")}
	# 1) 记录用户消息
	var user_msg := {"role": "user", "content": user_text}
	messages.append(user_msg)
	if str(session.get("title", "新对话")) == "新对话":
		session["title"] = Util.title_from_text(user_text)
	_save()
	message_added.emit(user_msg.duplicate(true))
	session_updated.emit()

	while true:
		if cancelled:
			break
		var tools: Array = app.tools.get_openai_tools()
		var max_tokens := int(app.config_store.config.get("limits", {}).get("max_tokens", 4096))
		var res: Dictionary = await app.providers.chat(app.config_store.primary_profile_id(), _build_api_messages(), tools, max_tokens)
		if not bool(res.get("ok", false)):
			error_text = str(res.get("error", "模型调用失败"))
			break
		_add_usage(res.get("usage", {}), float(res.get("cost", 0.0)), false)
		var msg := _normalize_assistant(res.get("message", {}))
		messages.append(msg)
		if not msg.has("tool_calls"):
			if str(msg.get("content", "")).strip_edges() == "":
				msg["content"] = "（模型返回了空回复）"
				messages[messages.size() - 1] = msg
			_save()
			assistant_message.emit(msg.duplicate(true))
			ok = true
			break
		_save()
		var limit_hit := false
		var max_steps := maxi(1, int(app.config_store.config.get("limits", {}).get("max_tool_steps", 16)))
		for tc in msg["tool_calls"]:
			var call_id := str(tc.get("id", "call"))
			var fname := str(tc.get("function", {}).get("name", ""))
			var args_raw := str(tc.get("function", {}).get("arguments", "{}"))
			var args: Dictionary = {}
			var parse_err := ""
			var parsed_args = JSON.parse_string(args_raw) if args_raw.strip_edges() != "" else {}
			if typeof(parsed_args) == TYPE_DICTIONARY:
				args = parsed_args
			else:
				parse_err = "工具参数不是合法 JSON 对象：" + Util.truncate(args_raw, 160)
			if cancelled:
				messages.append({"role": "tool", "tool_call_id": call_id, "content": "已取消：用户停止了本轮任务。"})
				continue
			if steps >= max_steps:
				limit_hit = true
				messages.append({"role": "tool", "tool_call_id": call_id, "content": "未执行：本轮工具调用已达到上限 %d 次。请先用文字总结已完成的内容与下一步，等待用户说继续。" % max_steps})
				tool_finished.emit({"name": fname, "ok": false, "summary": "达到工具步数上限", "ms": 0})
				continue
			steps += 1
			var info := {"id": call_id, "name": fname, "args": args, "args_summary": _args_summary(fname, args)}
			tool_started.emit(info)
			var t0 := Time.get_ticks_msec()
			var result: Dictionary = {}
			var skip_execute := false
			if parse_err != "":
				result = {"ok": false, "content": parse_err, "summary": parse_err, "meta": {}}
				skip_execute = true
			else:
				# 任何可能改动本地文件/项目的工具，先保证本轮有一份自动快照
				if app.tools.is_mutating(fname) and turn_snapshot_id == "":
					var snap: Dictionary = app.sandbox.ensure_auto_snapshot("回合开始自动快照")
					if not bool(snap.get("ok", false)):
						result = {"ok": false, "content": "无法创建回合快照，已拒绝执行修改：" + str(snap.get("error", "未知错误")), "summary": "快照失败，修改被拒绝", "meta": {}}
						skip_execute = true
					else:
						turn_snapshot_id = str(snap.get("snapshot", {}).get("id", ""))
			if not skip_execute:
				result = await app.tools.execute(fname, args, ctx)
			_save()
			var ms := Time.get_ticks_msec() - t0
			var content := str(result.get("content", ""))
			var max_chars := int(app.config_store.config.get("limits", {}).get("max_tool_result_chars", 18000))
			messages.append({"role": "tool", "tool_call_id": call_id, "content": Util.truncate(content, max_chars)})
			_save()
			var fin := {"id": call_id, "name": fname, "ok": bool(result.get("ok", false)), "summary": str(result.get("summary", Util.truncate(content.replace("\n", " "), 80))), "ms": ms, "content": Util.truncate(content, 6000)}
			tool_finished.emit(fin)
		if limit_hit:
			if not cancelled:
				var fr: Dictionary = await app.providers.chat(app.config_store.primary_profile_id(), _build_api_messages(), [], max_tokens)
				if bool(fr.get("ok", false)):
					_add_usage(fr.get("usage", {}), float(fr.get("cost", 0.0)), false)
					var fmsg := _normalize_assistant(fr.get("message", {}))
					messages.append(fmsg)
					_save()
					assistant_message.emit(fmsg.duplicate(true))
					ok = true
				else:
					error_text = str(fr.get("error", "模型调用失败"))
			break

	if not ok and error_text != "":
		error_occurred.emit(error_text)
	if cancelled and not ok:
		error_text = ""
	_save()
	running = false
	turn_extra_messages.clear()
	state_changed.emit(false)
	turn_finished.emit({
		"ok": ok,
		"cancelled": cancelled,
		"error": error_text,
		"steps": steps,
		"cost": _session_cost(),
		"snapshot_id": turn_snapshot_id,
		"tokens": session.get("tokens", {})
	})
	session_updated.emit()


func cancel() -> void:
	if not running:
		return
	cancelled = true
	app.security.cancel_pending()
	error_occurred.emit("正在停止：等待当前模型请求返回…")


func _args_summary(name: String, args: Dictionary) -> String:
	match name:
		"read_file", "write_file", "read_scene", "create_scene", "image_info":
			return Util.truncate(str(args.get("path", "")), 90)
		"edit_scene":
			return "%s（%d 步）" % [Util.truncate(str(args.get("path", "")), 60), args.get("operations", []).size() if typeof(args.get("operations", null)) == TYPE_ARRAY else 0]
		"delete_path":
			return Util.truncate(str(args.get("path", "")), 90)
		"move_path":
			return Util.truncate(str(args.get("from", "")) + " → " + str(args.get("to", "")), 100)
		"search_files":
			return "“%s” @ %s" % [Util.truncate(str(args.get("query", "")), 30), str(args.get("path", "res://"))]
		"fetch_url":
			return Util.truncate(str(args.get("url", "")), 100)
		"project_setting_get", "project_setting_set":
			return str(args.get("key", ""))
		"run_command":
			return Util.truncate(str(args.get("command", "")), 100)
		"remember":
			return Util.truncate(str(args.get("content", "")), 70)
		"forget":
			return str(args.get("id", "")) + str(args.get("query", ""))
		"ask_helper":
			return Util.truncate(str(args.get("task", "")), 80)
		"ask_board":
			return Util.truncate(str(args.get("question", "")), 80)
		"image_edit":
			return "%s → %s（%d 步）" % [Util.truncate(str(args.get("path", "")), 40), Util.truncate(str(args.get("output", "")), 40), args.get("operations", []).size() if typeof(args.get("operations", null)) == TYPE_ARRAY else 0]
		"music_get_pattern":
			return "读取配乐"
		"music_set_pattern":
			return "修改配乐（%s）" % str(args.get("mode", "replace"))
		"music_export_wav":
			return str(args.get("path", "res://audio/theme.wav"))
		"music_export_midi":
			return str(args.get("path", "res://audio/theme.mid"))
		"music_import_midi":
			return str(args.get("path", "res://audio/theme.mid"))
		"list_dir", "make_dir":
			return str(args.get("path", "res://"))
	return Util.truncate(JSON.stringify(args), 90)


# ===========================================================================
# 本地省钱代理
# ===========================================================================

func _run_helper_tool(args: Dictionary) -> Dictionary:
	var cfg: Dictionary = app.config_store.config
	if not app.config_store.get_plugin_enabled("helper") or not bool(cfg.get("helper", {}).get("enabled", true)):
		return {"ok": false, "content": "省钱代理已被禁用。", "summary": "省钱代理未开启", "meta": {}}
	var helper_id: String = str(app.config_store.helper_profile_id())
	var profile: Dictionary = app.config_store.profile(helper_id)
	if profile.is_empty():
		return {"ok": false, "content": "找不到省钱代理的模型配置（helper.profile=%s）。" % helper_id, "summary": "省钱代理配置缺失", "meta": {}}
	if helper_id == app.config_store.primary_profile_id():
		return {"ok": false, "content": "省钱代理当前与主模型是同一份配置，无法节省费用。请把 helper.profile 指向本地 Ollama 等其他模型。", "summary": "省钱代理配置无效", "meta": {}}
	var task := str(args.get("task", "")).strip_edges()
	var question := str(args.get("question", "")).strip_edges()
	if task == "" and question == "":
		return {"ok": false, "content": "task 不能为空。", "summary": "缺少任务", "meta": {}}
	# 预载入项目内文件内容，兼容不支持工具调用的本地小模型
	var preload_text := ""
	var files = args.get("files", [])
	if typeof(files) == TYPE_ARRAY and not files.is_empty():
		var budget := int(cfg.get("helper", {}).get("max_preload_kb", 64)) * 1024
		for f in files:
			if budget <= 0:
				preload_text += "\n…（预载入达到体积上限，其余文件请用 read_file 查看）"
				break
			var raw := str(f)
			var auth: Dictionary = await app.security.authorize_path(raw, "read", "ask_helper", {"helper": true})
			if not bool(auth.get("ok", false)):
				preload_text += "\n[跳过 %s：%s]" % [raw, str(auth.get("error", "不可读"))]
				continue
			var abs_path := str(auth["abs"])
			if not FileAccess.file_exists(abs_path):
				preload_text += "\n[跳过 %s：文件不存在]" % raw
				continue
			if _is_binary_file(abs_path):
				preload_text += "\n[跳过 %s：二进制文件]" % raw
				continue
			var fa := FileAccess.open(abs_path, FileAccess.READ)
			if fa == null:
				continue
			var data := fa.get_buffer(mini(budget, fa.get_length()))
			fa.close()
			budget -= data.size()
			preload_text += "\n--- %s ---\n%s\n" % [raw, data.get_string_from_utf8()]
	var sys := "你是设备本地的省钱代理模型，负责帮主模型做只读子任务。你只能读取项目内文件（工具：list_dir、read_file、search_files），不能修改任何东西、不能访问项目外或 MCP。给出准确、紧凑的结果：先结论，再依据（文件路径与行号/关键片段）。不要编造没读到的内容。控制在 600 字内，除非任务明确要求更长。"
	var user_content := "任务：" + task
	if question != "":
		user_content += "\n具体问题：" + question
	if preload_text != "":
		user_content += "\n\n以下是预载入的项目文件内容（可能被截断）：\n" + preload_text
	var helper_msgs: Array = [{"role": "system", "content": sys}, {"role": "user", "content": user_content}]
	var helper_tools: Array = app.tools.helper_tool_defs()
	var max_steps := clampi(int(cfg.get("helper", {}).get("max_steps", 4)), 1, 8)
	var max_tokens := clampi(int(cfg.get("helper", {}).get("max_tokens", 1536)), 256, 8192)
	var last_text := ""
	for step in range(max_steps + 1):
		if cancelled:
			return {"ok": false, "content": "任务已取消，省钱代理停止。", "summary": "已取消", "meta": {}}
		var res: Dictionary = await app.providers.chat(helper_id, helper_msgs, helper_tools if step < max_steps else [], max_tokens, "helper")
		if not bool(res.get("ok", false)):
			return {"ok": false, "content": "省钱代理调用失败：%s\n提示：确认本地 Ollama 已启动并已 pull 对应模型，或在「设置 → 模型」检查省钱代理配置/暂时关闭它。" % str(res.get("error", "未知错误")), "summary": "省钱代理失败", "meta": {"helper": true, "error": true}}
		_add_usage(res.get("usage", {}), float(res.get("cost", 0.0)), true)
		var msg := _normalize_assistant(res.get("message", {}))
		helper_msgs.append(msg)
		last_text = str(msg.get("content", "")).strip_edges()
		if not msg.has("tool_calls") or step >= max_steps:
			break
		for tc in msg["tool_calls"]:
			var fname := str(tc.get("function", {}).get("name", ""))
			var raw_args := str(tc.get("function", {}).get("arguments", "{}"))
			var hargs = JSON.parse_string(raw_args) if raw_args.strip_edges() != "" else {}
			if typeof(hargs) != TYPE_DICTIONARY:
				hargs = {}
			if not (fname in ["list_dir", "read_file", "search_files"]):
				var denied := {"ok": false, "content": "省钱代理只有只读权限，不能调用：" + fname}
				helper_msgs.append({"role": "tool", "tool_call_id": str(tc.get("id", "h")), "content": str(denied["content"])})
				continue
			var hres: Dictionary = await app.tools.execute(fname, hargs, {"helper": true, "tool": fname})
			helper_msgs.append({"role": "tool", "tool_call_id": str(tc.get("id", "h")), "content": Util.truncate(str(hres.get("content", "")), 12000)})
	_save()
	if last_text == "":
		return {"ok": false, "content": "省钱代理没有返回有效内容，请重试或换一个本地模型。", "summary": "省钱代理无输出", "meta": {"helper": true}}
	return {"ok": true, "content": "【省钱代理 · %s】\n%s\n（以上由省钱代理生成，主模型请核对后再采用。）" % [str(profile.get("model", helper_id)), last_text], "summary": "省钱代理完成", "meta": {"helper": true}}


func _is_binary_file(abs_path: String) -> bool:
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return true
	var chunk := f.get_buffer(mini(4096, f.get_length()))
	f.close()
	return chunk.find(0) >= 0


# ===========================================================================
# 快速画板 / 轻量提问
# ===========================================================================

func _run_quick_board_tool(args: Dictionary) -> Dictionary:
	if not app.ui_handler.is_valid():
		return {"ok": false, "content": "快速画板需要 AI 工坊面板处于打开状态。", "summary": "快速画板不可用", "meta": {}}
	var req_args := args.duplicate(true)
	req_args["_source"] = "ai"
	var res = await app.ui_handler.call("quick_board", req_args)
	if typeof(res) != TYPE_DICTIONARY:
		return {"ok": false, "content": "快速画板没有返回结果。", "summary": "快速画板无结果", "meta": {}}
	if bool(res.get("cancelled", false)) or not bool(res.get("ok", false)):
		return {"ok": false, "content": "用户取消了快速画板提问，没有提交答复。请不要重复弹出，改用文字继续或先做其他事。", "summary": "用户取消画板提问", "meta": {"cancelled": true}}
	var text := str(res.get("text", "")).strip_edges()
	var image_path := str(res.get("image_path", ""))
	var content := "【快速画板答复】\n用户文字回复：" + (text if text != "" else "（未填写文字）")
	if image_path != "" and FileAccess.file_exists(image_path):
		content += "\n用户还提交了手绘/画板截图（包含草图或示意）。"
		var profile: Dictionary = app.config_store.profile(app.config_store.primary_profile_id())
		if bool(profile.get("supports_vision", false)):
			var bytes := FileAccess.get_file_as_bytes(image_path)
			if not bytes.is_empty():
				var b64 := Marshalls.raw_to_base64(bytes)
				turn_extra_messages.append({"role": "user", "content": [
					{"type": "text", "text": "[快速画板截图：以下是用户刚刚提交的手绘/画板内容]"},
					{"type": "image_url", "image_url": {"url": "data:image/png;base64," + b64}}
				]})
				content += "（画板截图已附在下一条消息中，请结合图像理解用户意图。）"
		else:
			content += "当前主模型未开启视觉能力；如画面重要，请让用户用文字补充说明，或请用户在配乐/画板面板里继续调整。"
	return {"ok": true, "content": content, "summary": "收到快速画板答复", "meta": {"image_path": image_path}}

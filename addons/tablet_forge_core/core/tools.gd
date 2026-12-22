# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 内置工具注册表：文件 / 场景 / 项目设置 / 下载 / 图像 / 音乐 / 记忆 / 快速画板 / 省钱代理 / MCP。
## 所有工具共用 App 的一份上下文与权限网关；helper（省钱代理）只允许三个只读项目内工具。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

const IGNORED_DIRS := [".godot", ".tablet_forge", ".git", ".svn", ".hg"]
const MUTATING := ["write_file", "delete_path", "move_path", "make_dir", "fetch_url", "edit_scene", "create_scene", "project_setting_set", "run_command", "image_edit", "music_export_wav", "music_export_midi", "music_import_midi"]
const HELPER_TOOLS := ["list_dir", "read_file", "search_files"]

var app


func _init(p_app) -> void:
	app = p_app


# ===========================================================================
# 工具定义（OpenAI function calling）
# ===========================================================================

func _fn(name: String, desc: String, props: Dictionary = {}, required: Array = []) -> Dictionary:
	return {"type": "function", "function": {"name": name, "description": desc, "parameters": {"type": "object", "properties": props, "required": required}}}


func _p_string(desc: String, extra: Dictionary = {}) -> Dictionary:
	var d := {"type": "string", "description": desc}
	d.merge(extra, true)
	return d


func _p_int(desc: String, extra: Dictionary = {}) -> Dictionary:
	var d := {"type": "integer", "description": desc}
	d.merge(extra, true)
	return d


func _p_bool(desc: String) -> Dictionary:
	return {"type": "boolean", "description": desc}


func _p_obj(desc: String) -> Dictionary:
	return {"type": "object", "description": desc}


func _p_arr(desc: String, items: Dictionary = {}) -> Dictionary:
	return {"type": "array", "description": desc, "items": items}


func _on(key: String) -> bool:
	return app.config_store.get_plugin_enabled(key)


func get_openai_tools() -> Array:
	var t: Array = []
	if _on("files"):
		t.append(_fn("list_dir", "列出目录内容。默认 res://；depth 1-3。项目外目录会触发用户审批。", {"path": _p_string("目录路径，默认 res://"), "depth": _p_int("递归深度 1-3，默认 1", {"minimum": 1, "maximum": 3})}))
		t.append(_fn("read_file", "读取文本文件。大文件请指定 start_line/end_line（1 起始，end_line=0 表示到结尾）。二进制文件不可读。", {"path": _p_string("文件路径，如 res://scripts/player.gd"), "start_line": _p_int("起始行，默认 1"), "end_line": _p_int("结束行（含），0 表示到结尾")}, ["path"]))
		t.append(_fn("write_file", "创建或整体覆盖文本文件（自动建父目录）。写 .tscn/.scn 或 project.godot 会被拒绝，请改用场景/项目设置工具。覆盖已有文件按高危策略确认。", {"path": _p_string("文件路径"), "content": _p_string("完整 UTF-8 文本内容")}, ["path", "content"]))
		t.append(_fn("delete_path", "删除文件或目录（目录需 recursive=true）。默认需用户确认；项目根与受保护目录禁止删除。", {"path": _p_string("路径"), "recursive": _p_bool("删除目录时设为 true")}, ["path"]))
		t.append(_fn("move_path", "移动或重命名文件/目录（源路径会消失，按删除级高危确认；目标已存在则另需覆盖确认）。", {"from": _p_string("源路径"), "to": _p_string("目标路径（完整路径，不是目录）")}, ["from", "to"]))
		t.append(_fn("make_dir", "创建目录（递归）。", {"path": _p_string("目录路径")}, ["path"]))
		t.append(_fn("search_files", "在文本文件中搜索字面量子串（不区分大小写），返回 路径:行号:内容。自动跳过二进制与超大文件。", {"query": _p_string("要搜索的文本"), "path": _p_string("搜索根目录，默认 res://"), "glob": _p_string("文件名通配符，默认 *"), "max_results": _p_int("最多返回条数")}, ["query"]))
	if _on("web"):
		t.append(_fn("fetch_url", "从公网下载资源到指定位置（AI 的“下载”）。dest 以 / 结尾或为无扩展名目录时按目录处理并自动取名；支持解压 zip 到同名子目录（防目录穿越）。默认拦截 localhost 与内网地址。", {"url": _p_string("http/https 公网地址"), "dest": _p_string("保存文件或目录，默认 res://assets/imported/"), "extract": _p_bool("若为 zip 则解压到同名子目录"), "overwrite": _p_bool("已存在时是否允许覆盖"), "keep_zip": _p_bool("解压后保留 zip，默认 false")}, ["url"]))
	if _on("scenes"):
		t.append(_fn("read_scene", "读取 .tscn/.scn 的节点树（类型、路径、脚本与关键属性）。编辑前先读。", {"path": _p_string("场景路径，如 res://scenes/main.tscn")}, ["path"]))
		t.append(_fn("edit_scene", "对已有场景做结构化批量修改并保存。operations 按顺序执行，任一失败则整个场景不保存。支持 op：add_node（parent,name,type,properties）、remove_node（path）、rename_node（path,new_name）、set_property（path,property,value）、instantiate_scene（parent,scene,name）、attach_script（path,script）。属性值里的 Godot 类型用 {\"$type\":\"Vector2\",\"x\":1,\"y\":2}、{\"$type\":\"Color\",\"hex\":\"#ff8800\"}、{\"$resource\":\"res://...\"} 表示。会按“修改场景”高危策略确认。", {"path": _p_string("已有场景路径"), "operations": _p_arr("操作数组", {"type": "object"})}, ["path", "operations"]))
		t.append(_fn("create_scene", "创建新的 .tscn 文本场景（文件必须不存在）。root_type 如 Node2D/Control/CharacterBody2D；operations 同 edit_scene。会按“修改场景”确认。", {"path": _p_string("新场景路径，须以 .tscn 结尾"), "root_type": _p_string("根节点类型，默认 Node2D"), "root_name": _p_string("根节点名，默认 Main"), "operations": _p_arr("操作数组", {"type": "object"})}, ["path"]))
	if _on("project_settings"):
		t.append(_fn("project_setting_get", "读取 project.godot 中的一个项目设置，如 application/config/name 或 display/window/size/viewport_width。", {"key": _p_string("设置键名")}, ["key"]))
		t.append(_fn("project_setting_set", "修改一个项目设置并保存 project.godot。值支持 JSON 标量/数组/对象；Godot 类型用 {\"$type\":\"Vector2\",\"x\":640,\"y\":360} 或 {\"$type\":\"Color\",\"hex\":\"#101010\"}。会按“修改项目设置”确认。部分设置需重启编辑器生效。", {"key": _p_string("设置键名"), "value": {"description": "新值（任意 JSON 值或 $type 对象）"}}, ["key", "value"]))
	if _on("shell"):
		t.append(_fn("run_command", "在项目目录执行一条 shell 命令并返回退出码与输出。默认关闭；每次执行都会弹出高危确认，且命令可绕过路径限制。会阻塞到命令结束。", {"command": _p_string("完整命令"), "cwd": _p_string("工作目录，限项目内，默认 res://")}, ["command"]))
	if _on("memory"):
		t.append(_fn("remember", "把值得跨对话长期记住的事实写入固定记忆（每轮自动进入系统提示）。用户明确说“记住”或你发现重要项目约定时使用；不要存密钥或隐私。", {"content": _p_string("要记住的事实，1600 字以内"), "tag": _p_string("可选标签，如 约定/偏好/世界观")}, ["content"]))
		t.append(_fn("forget", "删除固定记忆：给 id 精确删除，或给 query 删除所有包含该关键词的记忆。用户说“忘掉/删除记忆”时使用。", {"id": _p_string("记忆 id（#m_... 里的 m_... 部分）"), "query": _p_string("按关键词遗忘")}))
	if _on("helper") and bool(app.config_store.config.get("helper", {}).get("enabled", true)):
		t.append(_fn("ask_helper", "把只读子任务交给本地省钱代理（Ollama 等第二个模型）：代码检索、长文件摘要、整理信息、写草稿等，节省主模型费用。代理只能读取项目内文件，不能写文件、访问项目外或调用 MCP。", {"task": _p_string("清晰、自包含的任务说明"), "files": _p_arr("需要它重点阅读的项目内文件路径（会预先载入内容）", {"type": "string"}), "question": _p_string("希望它回答的具体问题")}, ["task"]))
	if _on("image"):
		t.append(_fn("image_info", "读取图片基本信息：宽高、透明通道、文件大小。", {"path": _p_string("图片路径，如 res://art/player.png")}, ["path"]))
		t.append(_fn("image_edit", "用图像编辑器引擎编辑图片并保存为 png/jpg/webp。operations 按顺序执行：resize{width,height}、crop{x,y,width,height}、rotate{degrees:90/180/270}、flip_h、flip_v、grayscale、brightness{factor}、contrast{factor}、saturation{factor}、blur{radius}、fill{color, x?,y?,width?,height?}、rect{x,y,width,height,color,filled,line_width}、ellipse{x,y,width,height,color,filled,line_width}、line{from:[x,y],to:[x,y],color,width}、pixel{x,y,color}。颜色可写 \"#rrggbb\" 或 [r,g,b,a]（0-1）。保存后会在对话区显示可编辑预览（或打开完整画板继续手改）。覆盖已有文件需确认。", {"path": _p_string("源图片路径"), "output": _p_string("输出路径（png/jpg/jpeg/webp）；可与源相同"), "operations": _p_arr("操作数组", {"type": "object"})}, ["path", "output", "operations"]))
	if _on("music"):
		t.append(_fn("music_get_pattern", "读取当前配乐工程：mode（standard 标准 / chip 8bit 简化）、bpm、swing、steps（16/32/64/128，每小节 16 步，最长 8 小节）、master、主效果 master_fx、多 Pattern 音型库 patterns/active_pattern、歌曲编排 playlist/play_mode 与最多 8 条轨道的完整混音/效果/音符/时值/力度。每步音符为 null 或音名（如 C4；鼓组用 kick/snare/hat/openhat/clap/tom/rim/cowbell/shaker/crash/ride/clave/woodblock/conga/zap/sub808）。", {}))
		t.append(_fn("music_set_pattern", "修改配乐工程并在对话区显示内嵌钢琴卷帘预览（用户可直接点格、拖动、右键删除）；完整工作台在顶栏「配乐」。mode=replace 全量替换；merge 按轨道 id 合并并更新 mode/bpm/swing/steps/master/master_fx/play_mode/playlist；clear_track 清空 track_id 轨道。pattern 结构：{mode:standard|chip, bpm:40-240, swing:0-60, steps:16|32|64|128, master:0.2-1.5, master_fx:{reverb,drive,crush,comp:0-100}, play_mode:pattern|song, playlist:[pattern 索引...], active_pattern:索引, patterns:[{name,data:{轨道id:{notes,lens,vels}}}], tracks:[{id,name,instrument,chord_type,volume:0-1.5,pan:-1..1,echo:0-100,tone:0-100,mute,solo,fx:{reverb,drive,crush,chorus,comp,hp:0-100},sample_path,sample_root,sample_gain,sample_loop,rows:[音名或鼓名...],notes:[每步 null/音名...],lens:[每步时值 1-8 步],vels:[每步力度 1-127]}]}。instrument 可选 pluck/bass/pad/sine/triangle/square/saw/pulse25/pulse12/bell/organ/lead/chipbass/sub/fm/brass/strings/flute/marimba/koto/noise/drumkit/sampler（sampler 用 sample_path 指向 WAV 并按 sample_root 变调）；mode=chip 的 8bit 简化工程建议只用 square/pulse25/pulse12/triangle/saw/drumkit，界面会隐藏混响/合唱/压缩/延迟/采样器；标准工程本身已包含这些 8bit 音色与降位效果；chord_type 可选 off/major/minor/maj7/min7/sus4/power/octave；pan 声像、echo 附点八分延迟、tone 低通亮度；fx 每轨效果链（混响/失真/降位/合唱/压缩/高通）；旋律轨 rows 默认 25 键（C4–C6 / 贝斯 C1–C3 / pad C3–C5），鼓组默认 16 件。", {"pattern": _p_obj("pattern 对象；clear_track 时可省略"), "mode": _p_string("replace / merge / clear_track，默认 replace"), "track_id": _p_string("clear_track 时的轨道 id")}, []))
		t.append(_fn("music_export_wav", "把当前配乐渲染导出为 WAV（16-bit 立体声 44100Hz 无缝循环，含混音、效果链、主效果；附带 smpl 循环块，Godot 导入选 Detect From WAV 即自动循环）。song=true 时按 Playlist 编排导出整首歌曲，否则导出当前 Pattern。默认存到 res://audio/theme.wav；覆盖已有文件需确认。", {"path": _p_string("输出 .wav 路径"), "song": _p_bool("是否按歌曲编排导出整首（默认 false 只导当前 Pattern）")}, []))
		t.append(_fn("music_export_midi", "把当前配乐导出为标准 MIDI 文件（format 1，多轨，含速度与鼓通道），可导入 DAW 或继续编辑。song=true 时导出整首歌曲编排。默认存到 res://audio/theme.mid；覆盖已有文件需确认。", {"path": _p_string("输出 .mid 路径"), "song": _p_bool("是否按歌曲编排导出整首（默认 false）")}, []))
		t.append(_fn("music_import_midi", "从项目内或已授权路径的 .mid 文件导入 MIDI，替换当前配乐工程（按通道拆分为最多 8 轨，鼓通道 10 映射到鼓组，按音域自动生成钢琴卷帘行，量化到 16 分音符）。", {"path": _p_string("要导入的 .mid / .midi 路径")}, ["path"]))
	if _on("quick_board"):
		t.append(_fn("ask_board", "弹出快速像素画板向用户提问：可带选项、可编辑像素画布、可写文字答复。适合确认造型方向、画草图/示意、在方案里选一个或听想法。可传 initial_image（项目内或插件数据目录的图片路径）先放一版画面，用户能直接在画面上改。问题应简短明确；用户提交后你会收到文字答复与编辑后的截图路径（若模型支持视觉还会附截图）。", {"question": _p_string("要问用户的问题"), "options": _p_arr("可选选项（最多 5 个），用户可点选并在文字框补充", {"type": "string"}), "initial_image": _p_string("可选：先放一版用户可直接修改的画面（项目内或插件数据目录的图片路径）"), "allow_draw": _p_bool("是否显示像素画布，默认 true"), "allow_text": _p_bool("是否显示文字输入框，默认 true")}, ["question"]))
	if _on("vcmds"):
		t.append(_fn("vcmd_list", "列出用户定义的虚拟命令：名称、需要的权限、输入文本。调用 vcmd_run 前先用它确认命令名、权限与要执行的文本。", {}))
		t.append(_fn("vcmd_run", "调用用户定义的虚拟命令。返回该命令的输入文本（支持 {{input}} 占位符代入补充输入）。调用前会按命令声明的权限逐项走权限网关（写文件/场景/项目设置/联网/终端/每次确认）；拿到输入文本后严格按它执行，之后每个工具调用仍各自受权限策略约束。", {"name": _p_string("命令名称（或 id）"), "input": _p_string("可选：补充输入，代入命令输入文本里的 {{input}}；没有占位符则附在末尾")}, ["name"]))
	if _on("mcp"):
		t.append_array(app.mcp.get_exposed_tools())
	return t


func helper_tool_defs() -> Array:
	var out: Array = []
	if not _on("files"):
		return out
	for td in get_openai_tools():
		if str(td.get("function", {}).get("name", "")) in HELPER_TOOLS:
			out.append(td)
	return out


func is_mutating(name: String) -> bool:
	return name in MUTATING


func _ok(content: String, summary: String = "", meta: Dictionary = {}) -> Dictionary:
	return {"ok": true, "content": content, "summary": summary if summary != "" else Util.truncate(content.replace("\n", " "), 80), "meta": meta}


func _err(message: String, meta: Dictionary = {}) -> Dictionary:
	return {"ok": false, "content": message, "summary": Util.truncate(message.replace("\n", " "), 80), "meta": meta}


func _off(key: String) -> Dictionary:
	for p in ConfigCatalog.catalog():
		if str(p.get("key", "")) == key:
			return _err("功能「%s」已被用户在插件开关中禁用，无法调用。" % str(p.get("name", key)))
	return _err("功能 %s 已被禁用" % key)


class ConfigCatalog:
	static func catalog() -> Array:
		return [
			{"key": "files", "name": "文件读写"}, {"key": "scenes", "name": "场景编辑"},
			{"key": "project_settings", "name": "项目设置"}, {"key": "web", "name": "联网下载"},
			{"key": "helper", "name": "本地省钱代理"}, {"key": "mcp", "name": "MCP 工具"},
			{"key": "memory", "name": "固定记忆"}, {"key": "image", "name": "AI 像素与图像编辑"},
			{"key": "music", "name": "AI 像素配乐"}, {"key": "quick_board", "name": "AI 快速像素画板提问"},
			{"key": "vcmds", "name": "虚拟命令"},
			{"key": "shell", "name": "终端命令"}
		]


# ===========================================================================
# 分发
# ===========================================================================

func execute(name: String, args: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	var local := ctx.duplicate()
	local["tool"] = name
	if name.begins_with("mcp__"):
		return await _exec_mcp(name, args, local)
	if local.get("helper", false):
		if not (name in HELPER_TOOLS):
			return _err("省钱代理只有只读权限，不能调用工具：" + name)
		if not _on("files"):
			return _off("files")
		if name == "list_dir":
			return await _exec_list_dir(args, local)
		if name == "read_file":
			return await _exec_read_file(args, local)
		return await _exec_search_files(args, local)
	match name:
		"list_dir":
			if not _on("files"): return _off("files")
			return await _exec_list_dir(args, local)
		"read_file":
			if not _on("files"): return _off("files")
			return await _exec_read_file(args, local)
		"write_file":
			if not _on("files"): return _off("files")
			return await _exec_write_file(args, local)
		"delete_path":
			if not _on("files"): return _off("files")
			return await _exec_delete_path(args, local)
		"move_path":
			if not _on("files"): return _off("files")
			return await _exec_move_path(args, local)
		"make_dir":
			if not _on("files"): return _off("files")
			return await _exec_make_dir(args, local)
		"search_files":
			if not _on("files"): return _off("files")
			return await _exec_search_files(args, local)
		"fetch_url":
			if not _on("web"): return _off("web")
			return await _exec_fetch_url(args, local)
		"read_scene":
			if not _on("scenes"): return _off("scenes")
			return await _exec_read_scene(args, local)
		"edit_scene":
			if not _on("scenes"): return _off("scenes")
			return await _exec_edit_scene(args, local)
		"create_scene":
			if not _on("scenes"): return _off("scenes")
			return await _exec_create_scene(args, local)
		"project_setting_get":
			if not _on("project_settings"): return _off("project_settings")
			return await _exec_project_setting_get(args, local)
		"project_setting_set":
			if not _on("project_settings"): return _off("project_settings")
			return await _exec_project_setting_set(args, local)
		"run_command":
			if not _on("shell"): return _off("shell")
			return await _exec_run_command(args, local)
		"remember":
			if not _on("memory"): return _off("memory")
			return await _exec_remember(args, local)
		"forget":
			if not _on("memory"): return _off("memory")
			return await _exec_forget(args, local)
		"ask_helper":
			if not _on("helper"): return _off("helper")
			var runner: Callable = local.get("helper_runner", Callable())
			if not runner.is_valid():
				return _err("省钱代理只能在主对话中调用")
			return await runner.call(args)
		"image_info":
			if not _on("image"): return _off("image")
			return await _exec_image_info(args, local)
		"image_edit":
			if not _on("image"): return _off("image")
			return await _exec_image_edit(args, local)
		"music_get_pattern":
			if not _on("music"): return _off("music")
			return _exec_music_get(args)
		"music_set_pattern":
			if not _on("music"): return _off("music")
			return _exec_music_set(args)
		"music_export_wav":
			if not _on("music"): return _off("music")
			return await _exec_music_export(args, local)
		"music_export_midi":
			if not _on("music"): return _off("music")
			return await _exec_music_export_midi(args, local)
		"music_import_midi":
			if not _on("music"): return _off("music")
			return await _exec_music_import_midi(args, local)
		"ask_board":
			if not _on("quick_board"): return _off("quick_board")
			var board_runner: Callable = local.get("quick_board_runner", Callable())
			if not board_runner.is_valid():
				return _err("快速画板需要在 AI 工坊面板打开时才能弹出")
			return await board_runner.call(args)
		"vcmd_list":
			if not _on("vcmds"): return _off("vcmds")
			return _exec_vcmd_list(args, local)
		"vcmd_run":
			if not _on("vcmds"): return _off("vcmds")
			return await _exec_vcmd_run(args, local)
	return _err("未知工具：" + name)


# ===========================================================================
# 文件工具
# ===========================================================================

func _exec_list_dir(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var raw := str(a.get("path", "res://"))
	var depth := clampi(int(a.get("depth", 1)), 1, 3)
	var auth: Dictionary = await app.security.authorize_path(raw, "read", "list_dir", ctx)
	if not bool(auth.get("ok", false)):
		return _err(str(auth.get("error", "没有读取权限")))
	var abs_path := str(auth["abs"])
	if not DirAccess.dir_exists_absolute(abs_path):
		return _err("目录不存在：" + Util.display_path(abs_path, app.project_root))
	var lines: Array = []
	_list_walk(abs_path, depth, "", lines, [0])
	var body := "\n".join(lines) if not lines.is_empty() else "（空目录）"
	return _ok(("目录 %s：\n" % Util.display_path(abs_path, app.project_root)) + body, "列出目录")


func _list_walk(dir_abs: String, depth: int, prefix: String, lines: Array, counter: Array) -> void:
	if int(counter[0]) >= 300:
		return
	var d := DirAccess.open(dir_abs)
	if d == null:
		return
	d.include_hidden = true
	d.include_navigational = false
	var dirs: Array = []
	var files: Array = []
	for name in d.get_directories():
		if not (name in IGNORED_DIRS):
			dirs.append(name)
	for name in d.get_files():
		files.append(name)
	dirs.sort()
	files.sort()
	var indent := "  ".repeat(prefix.count("/"))
	for sub in dirs:
		if int(counter[0]) >= 300:
			lines.append(indent + "…（超过 300 项，已截断）")
			return
		counter[0] = int(counter[0]) + 1
		lines.append(indent + "[D] " + sub + "/")
		if depth > 1 and not d.is_link(sub):
			_list_walk(dir_abs.path_join(sub), depth - 1, prefix + sub + "/", lines, counter)
	for f in files:
		if int(counter[0]) >= 300:
			lines.append(indent + "…（超过 300 项，已截断）")
			return
		counter[0] = int(counter[0]) + 1
		var size := 0
		var fa := FileAccess.open(dir_abs.path_join(f), FileAccess.READ)
		if fa != null:
			size = fa.get_length()
			fa.close()
		lines.append(indent + "[F] " + f + " (" + Util.format_bytes(size) + ")")


func _is_binary(abs_path: String) -> bool:
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return false
	var chunk := f.get_buffer(mini(4096, f.get_length()))
	f.close()
	return chunk.find(0) >= 0


func _exec_read_file(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var raw := str(a.get("path", ""))
	var auth: Dictionary = await app.security.authorize_path(raw, "read", "read_file", ctx)
	if not bool(auth.get("ok", false)):
		return _err(str(auth.get("error", "没有读取权限")))
	var abs_path := str(auth["abs"])
	if not FileAccess.file_exists(abs_path):
		return _err("文件不存在：" + Util.display_path(abs_path, app.project_root))
	if DirAccess.dir_exists_absolute(abs_path):
		return _err("这是目录，请使用 list_dir")
	if _is_binary(abs_path):
		return _err("这是二进制文件，无法按文本读取：" + Util.display_path(abs_path, app.project_root))
	var max_kb := int(app.config_store.config.get("limits", {}).get("max_read_kb", 192))
	var max_bytes := max_kb * 1024
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return _err("无法打开文件")
	var total_size := f.get_length()
	var start_line := maxi(1, int(a.get("start_line", 1)))
	var end_line := int(a.get("end_line", 0))
	if total_size > max_bytes and end_line == 0 and start_line == 1:
		f.close()
		return _err("文件较大（%s，上限 %d KB）。请指定 start_line/end_line 分段读取，或先用 search_files 定位。" % [Util.format_bytes(total_size), max_kb])
	var collected := ""
	var line_no := 0
	var last_line := 0
	var truncated := false
	while not f.eof_reached():
		var line := f.get_line()
		line_no += 1
		if line_no < start_line:
			continue
		if end_line > 0 and line_no > end_line:
			break
		var addition := line + "\n"
		if collected.length() + addition.length() > max_bytes:
			truncated = true
			break
		collected += addition
		last_line = line_no
	f.close()
	var head := "%s · 第 %d-%d 行" % [Util.display_path(abs_path, app.project_root), start_line, maxi(last_line, start_line - 1)]
	if truncated:
		head += "（内容达到 %d KB 上限，已截断；用 start_line=%d 继续）" % [max_kb, last_line + 1]
	return _ok(head + "\n" + collected, "读取 %s" % Util.display_path(abs_path, app.project_root))


func _exec_write_file(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var raw := str(a.get("path", ""))
	var content := str(a.get("content", ""))
	if content.to_utf8_buffer().size() > 2 * 1024 * 1024:
		return _err("单次写入超过 2 MB 上限，请拆分或用下载/图像/音乐工具生成")
	if raw.to_lower().ends_with("/"):
		return _err("path 必须指向文件，不是目录")
	var ext := raw.get_extension().to_lower()
	if ext in ["tscn", "scn", "res"]:
		return _err("不能直接用 write_file 写场景或二进制资源（.%s）。读取用 read_scene，修改用 edit_scene/create_scene。" % ext)
	if raw.get_file().to_lower() == "project.godot":
		return _err("不能直接用 write_file 修改 project.godot，请使用 project_setting_set。")
	var auth: Dictionary = await app.security.authorize_path(raw, "write", "write_file", ctx)
	if not bool(auth.get("ok", false)):
		return _err(str(auth.get("error", "没有写入权限")))
	var abs_path := str(auth["abs"])
	if DirAccess.dir_exists_absolute(abs_path):
		return _err("目标是一个目录，不能当文件写入")
	var existed := FileAccess.file_exists(abs_path)
	var disp := Util.display_path(abs_path, app.project_root)
	if existed:
		var ok: bool = await app.security.require_operation("overwrite_existing", "覆盖已有文件 " + disp, "工具：write_file\n目标：%s\n新内容：%d 字符\n原文件将被整体替换（回合开始时的自动快照可回滚）。" % [abs_path, content.length()], ctx)
		if not ok:
			return _err("用户拒绝覆盖：" + disp)
	var dir := abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		var mk := DirAccess.make_dir_recursive_absolute(dir)
		if mk != OK:
			return _err("无法创建父目录：" + dir)
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if f == null:
		return _err("写入失败（错误码 %d）" % FileAccess.get_open_error())
	f.store_string(content)
	f.close()
	app.notify_files_changed()
	return _ok("%s %s（%d 字节）" % ["已覆盖" if existed else "已创建", disp, content.to_utf8_buffer().size()], ("覆盖" if existed else "写入") + " " + disp)


func _path_exists_abs(abs_path: String) -> bool:
	return FileAccess.file_exists(abs_path) or DirAccess.dir_exists_absolute(abs_path)


func _exec_delete_path(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var raw := str(a.get("path", ""))
	var auth: Dictionary = await app.security.authorize_path(raw, "write", "delete_path", ctx)
	if not bool(auth.get("ok", false)):
		return _err(str(auth.get("error", "没有删除权限")))
	var abs_path := Util.norm_for_compare(str(auth["abs"]))
	if abs_path == Util.norm_for_compare(app.project_root):
		return _err("不能删除项目根目录")
	if raw.get_file().to_lower() == "project.godot":
		return _err("不能删除 project.godot")
	if not _path_exists_abs(abs_path):
		return _err("路径不存在：" + Util.display_path(abs_path, app.project_root))
	var disp := Util.display_path(abs_path, app.project_root)
	var is_dir := DirAccess.dir_exists_absolute(abs_path)
	var recursive := bool(a.get("recursive", false))
	if is_dir and not recursive:
		return _err("这是目录；确认要连同内容一起删除时请传 recursive=true")
	var extra := ""
	if is_dir:
		var st := _dir_stats(abs_path)
		extra = "\n目录内含 %d 个文件，共 %s。" % [int(st["files"]), Util.format_bytes(int(st["bytes"]))]
	var ok: bool = await app.security.require_operation("delete", "删除 " + disp, "工具：delete_path\n目标：%s%s\n删除后可在「沙箱」页用回合快照恢复。" % [abs_path, extra], ctx)
	if not ok:
		return _err("用户拒绝删除：" + disp)
	var err_msg := ""
	if is_dir:
		err_msg = _remove_dir_recursive(abs_path)
	else:
		var e := DirAccess.remove_absolute(abs_path)
		if e != OK:
			err_msg = "删除失败（错误码 %d）" % e
	if err_msg != "":
		return _err(err_msg)
	app.notify_files_changed()
	return _ok("已删除：" + disp, "删除 " + disp)


func _dir_stats(dir_abs: String) -> Dictionary:
	var files := 0
	var bytes := 0
	var d := DirAccess.open(dir_abs)
	if d == null:
		return {"files": 0, "bytes": 0}
	d.include_hidden = true
	d.include_navigational = false
	for f in d.get_files():
		files += 1
		var fa := FileAccess.open(dir_abs.path_join(f), FileAccess.READ)
		if fa != null:
			bytes += fa.get_length()
			fa.close()
	for sub in d.get_directories():
		var st := _dir_stats(dir_abs.path_join(sub))
		files += int(st["files"])
		bytes += int(st["bytes"])
	return {"files": files, "bytes": bytes}


func _remove_dir_recursive(dir_abs: String) -> String:
	var d := DirAccess.open(dir_abs)
	if d == null:
		return "无法打开目录：" + dir_abs
	d.include_hidden = true
	d.include_navigational = false
	for f in d.get_files():
		var e := DirAccess.remove_absolute(dir_abs.path_join(f))
		if e != OK and e != ERR_FILE_NOT_FOUND:
			return "无法删除：" + dir_abs.path_join(f)
	for sub in d.get_directories():
		if d.is_link(sub):
			d.remove(sub)
			continue
		var e2 := _remove_dir_recursive(dir_abs.path_join(sub))
		if e2 != "":
			return e2
	var e3 := DirAccess.remove_absolute(dir_abs)
	return "" if (e3 == OK or e3 == ERR_FILE_NOT_FOUND) else "无法删除目录：" + dir_abs


func _exec_make_dir(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var raw := str(a.get("path", ""))
	var auth: Dictionary = await app.security.authorize_path(raw, "write", "make_dir", ctx)
	if not bool(auth.get("ok", false)):
		return _err(str(auth.get("error", "没有写入权限")))
	var abs_path := str(auth["abs"])
	if FileAccess.file_exists(abs_path):
		return _err("同名文件已存在：" + Util.display_path(abs_path, app.project_root))
	var e := DirAccess.make_dir_recursive_absolute(abs_path)
	if e != OK and not DirAccess.dir_exists_absolute(abs_path):
		return _err("创建目录失败（错误码 %d）" % e)
	app.notify_files_changed()
	return _ok("目录已就绪：" + Util.display_path(abs_path, app.project_root), "创建目录")


func _exec_move_path(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var raw_from := str(a.get("from", ""))
	var raw_to := str(a.get("to", ""))
	if raw_from.get_file().to_lower() == "project.godot":
		return _err("不能移动 project.godot")
	var auth_from: Dictionary = await app.security.authorize_path(raw_from, "write", "move_path", ctx)
	if not bool(auth_from.get("ok", false)):
		return _err(str(auth_from.get("error", "没有源路径权限")))
	var auth_to: Dictionary = await app.security.authorize_path(raw_to, "write", "move_path", ctx)
	if not bool(auth_to.get("ok", false)):
		return _err(str(auth_to.get("error", "没有目标路径权限")))
	var src := str(auth_from["abs"])
	var dst := str(auth_to["abs"])
	if Util.norm_for_compare(src) == Util.norm_for_compare(app.project_root):
		return _err("不能移动项目根目录")
	if not _path_exists_abs(src):
		return _err("源路径不存在：" + Util.display_path(src, app.project_root))
	if DirAccess.dir_exists_absolute(dst):
		return _err("目标路径已存在且是目录，请给出完整的新文件名：" + Util.display_path(dst, app.project_root))
	if Util.is_inside(dst, src) and DirAccess.dir_exists_absolute(src):
		return _err("不能把目录移动到它自己的子目录里")
	var disp_from := Util.display_path(src, app.project_root)
	var disp_to := Util.display_path(dst, app.project_root)
	var ok: bool = await app.security.require_operation("delete", "移动/重命名 " + disp_from + " → " + disp_to, "工具：move_path\n源路径会从原位置消失，再写入目标位置。\n%s → %s" % [src, dst], ctx)
	if not ok:
		return _err("用户拒绝移动/重命名")
	var existed := FileAccess.file_exists(dst)
	if existed:
		var ok2: bool = await app.security.require_operation("overwrite_existing", "覆盖已有文件 " + disp_to, "工具：move_path\n目标文件已存在，将被移入的内容覆盖。", ctx)
		if not ok2:
			return _err("用户拒绝覆盖目标文件")
		DirAccess.remove_absolute(dst)
	var parent := dst.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var e := DirAccess.rename_absolute(src, dst)
	if e != OK:
		return _err("移动失败（错误码 %d）" % e)
	app.notify_files_changed()
	return _ok("已移动：%s → %s" % [disp_from, disp_to], "移动 %s" % disp_from)


func _exec_search_files(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var query := str(a.get("query", ""))
	if query == "":
		return _err("query 不能为空")
	var raw := str(a.get("path", "res://"))
	var pattern := str(a.get("glob", "*"))
	if pattern == "":
		pattern = "*"
	var limit := clampi(int(a.get("max_results", app.config_store.config.get("limits", {}).get("max_search_results", 60))), 1, 200)
	var auth: Dictionary = await app.security.authorize_path(raw, "read", "search_files", ctx)
	if not bool(auth.get("ok", false)):
		return _err(str(auth.get("error", "没有读取权限")))
	var abs_root := str(auth["abs"])
	if not _path_exists_abs(abs_root):
		return _err("搜索路径不存在：" + Util.display_path(abs_root, app.project_root))
	var hits: Array = []
	var state := {"files": 0, "limit_hit": false}
	var needle := query.to_lower()
	if FileAccess.file_exists(abs_root):
		_search_file(abs_root, needle, hits, state, limit)
	else:
		_search_walk(abs_root, abs_root, pattern, needle, hits, state, limit)
	var head := "搜索 \"%s\"（%s，共检查 %d 个文件）：" % [query, Util.display_path(abs_root, app.project_root), int(state["files"])]
	if hits.is_empty():
		return _ok(head + "\n没有匹配。", "搜索完成，无匹配")
	var body := "\n".join(hits)
	if bool(state["limit_hit"]):
		body += "\n…（达到 %d 条上限，已截断）" % limit
	return _ok(head + "\n" + body, "搜索到 %d 条匹配" % hits.size())


func _search_walk(dir_abs: String, root_abs: String, pattern: String, needle: String, hits: Array, state: Dictionary, limit: int) -> void:
	if bool(state["limit_hit"]):
		return
	var d := DirAccess.open(dir_abs)
	if d == null:
		return
	d.include_hidden = true
	d.include_navigational = false
	for f in d.get_files():
		if bool(state["limit_hit"]):
			return
		if not f.match(pattern):
			continue
		_search_file(dir_abs.path_join(f), needle, hits, state, limit)
	for sub in d.get_directories():
		if bool(state["limit_hit"]) or sub in IGNORED_DIRS or d.is_link(sub):
			continue
		_search_walk(dir_abs.path_join(sub), root_abs, pattern, needle, hits, state, limit)


func _search_file(abs_path: String, needle_lower: String, hits: Array, state: Dictionary, limit: int) -> void:
	if bool(state["limit_hit"]):
		return
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return
	if f.get_length() > 512 * 1024:
		f.close()
		return
	var chunk := f.get_buffer(mini(4096, f.get_length()))
	if chunk.find(0) >= 0:
		f.close()
		return
	f.seek(0)
	state["files"] = int(state["files"]) + 1
	var disp := Util.display_path(abs_path, app.project_root)
	var line_no := 0
	while not f.eof_reached():
		var line := f.get_line()
		line_no += 1
		if line.to_lower().contains(needle_lower):
			hits.append("%s:%d: %s" % [disp, line_no, Util.truncate(line.strip_edges(), 180)])
			if hits.size() >= limit:
				state["limit_hit"] = true
				break
	f.close()


# ===========================================================================
# 联网下载（AI 的“下载” / 人类的“导入”共用同一实现）
# ===========================================================================

func _exec_fetch_url(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var res: Dictionary = await fetch_url_impl(str(a.get("url", "")), str(a.get("dest", "res://assets/imported/")), bool(a.get("extract", false)), bool(a.get("overwrite", false)), bool(a.get("keep_zip", false)), ctx, true)
	if not bool(res.get("ok", false)):
		return _err(str(res.get("error", "下载失败")))
	return _ok(str(res.get("message", "下载完成")), str(res.get("summary", "下载资源")), res.get("meta", {}))


func _validate_public_url(url: String) -> String:
	var u := url.strip_edges()
	if not (u.begins_with("http://") or u.begins_with("https://")):
		return "只支持 http:// 或 https:// 地址"
	var rest := u.substr(u.find("://") + 3)
	var hostport := rest.split("/")[0]
	if hostport.contains("@"):
		return "URL 不允许包含用户名或密码"
	var host := hostport
	if hostport.begins_with("["):
		host = hostport.substr(1, hostport.find("]") - 1).to_lower()
	elif hostport.contains(":"):
		host = hostport.split(":")[0].to_lower()
	host = host.to_lower()
	if host == "":
		return "URL 缺少主机名"
	if not bool(app.config_store.config.get("security", {}).get("deny_private_network_downloads", true)):
		return ""
	if host == "localhost" or host.ends_with(".local") or host.ends_with(".internal") or host == "::1" or host == "0.0.0.0":
		return "出于安全考虑，禁止从本机/内网地址下载：" + host
	if host.begins_with("127.") or host.begins_with("10.") or host.begins_with("192.168.") or host.begins_with("169.254.") or host.begins_with("0."):
		return "出于安全考虑，禁止从内网地址下载：" + host
	if host.begins_with("172."):
		var parts := host.split(".")
		if parts.size() >= 2 and int(parts[1]) >= 16 and int(parts[1]) <= 31:
			return "出于安全考虑，禁止从内网地址下载：" + host
	if host.begins_with("fc") or host.begins_with("fd") or host.begins_with("fe80:"):
		return "出于安全考虑，禁止从内网 IPv6 地址下载：" + host
	if not host.contains(".") and not host.begins_with("["):
		return "主机名不是公网域名：" + host
	return ""


func _filename_from_response(url: String, headers: PackedStringArray) -> String:
	for h in headers:
		if h.to_lower().begins_with("content-disposition:"):
			var val := h.substr(h.find(":") + 1)
			var idx := val.to_lower().find("filename=")
			if idx >= 0:
				var fn := val.substr(idx + 9).strip_edges().split(";")[0].strip_edges().trim_prefix("\"").trim_suffix("\"")
				fn = fn.uri_decode().get_file()
				if fn != "":
					return Util.sanitize_filename(fn)
	var u := url.split("?")[0].split("#")[0]
	var name := u.get_file().uri_decode()
	return Util.sanitize_filename(name)


func fetch_url_impl(url: String, dest_raw: String, extract: bool, overwrite: bool, keep_zip: bool, ctx: Dictionary, enforce_policy: bool) -> Dictionary:
	var url_err := _validate_public_url(url)
	if url_err != "":
		return {"ok": false, "error": url_err}
	var dest_s := dest_raw.strip_edges()
	if dest_s == "":
		dest_s = "res://assets/imported/"
	var dest_abs: String = str(app.security.resolve_path(dest_s))
	var is_dir_dest: bool = dest_s.ends_with("/") or DirAccess.dir_exists_absolute(dest_abs) or dest_abs.get_extension() == ""
	if is_dir_dest and not dest_s.ends_with("/"):
		dest_s += "/"
	var auth: Dictionary = await app.security.authorize_path(dest_s, "write", "fetch_url", ctx) if enforce_policy else _human_path_auth("write", "fetch_url")
	if not bool(auth.get("ok", false)):
		return {"ok": false, "error": str(auth.get("error", "没有写入权限"))}
	if enforce_policy:
		dest_abs = str(auth["abs"])
	if enforce_policy:
		var ok_net: bool = await app.security.require_operation("network_download", "下载 " + url, "工具：fetch_url\n地址：%s\n保存到：%s%s" % [Util.truncate(url, 300), Util.display_path(dest_abs, app.project_root), "\n将解压 zip 到同名子目录。" if extract else ""], ctx, {"type": "tool", "key": "network_download"})
		if not ok_net:
			return {"ok": false, "error": "用户取消或策略禁止联网下载"}
	if is_dir_dest and _path_exists_abs(dest_abs) and not DirAccess.dir_exists_absolute(dest_abs):
		return {"ok": false, "error": "目标路径是已存在的文件，不能作为目录：" + Util.display_path(dest_abs, app.project_root)}
	# 开始下载
	var max_mb := int(app.config_store.config.get("limits", {}).get("max_download_mb", 25))
	var req := HTTPRequest.new()
	req.timeout = 60.0
	req.max_redirects = 5
	req.accept_gzip = true
	app.host.add_child(req)
	var err := req.request(url, PackedStringArray(["User-Agent: TabletForge/1.0"]), HTTPClient.METHOD_GET)
	if err != OK:
		req.queue_free()
		return {"ok": false, "error": "无法发起下载（错误码 %d）" % err}
	var res: Array = await req.request_completed
	req.queue_free()
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "error": "下载失败：%s" % app.providers._result_message(int(res[0]))}
	var code := int(res[1])
	if code < 200 or code >= 300:
		return {"ok": false, "error": "下载失败：HTTP %d" % code}
	var body: PackedByteArray = res[3]
	if body.is_empty():
		return {"ok": false, "error": "下载内容为空"}
	if body.size() > max_mb * 1024 * 1024:
		return {"ok": false, "error": "文件超过下载上限 %d MB（可在配置 limits.max_download_mb 调大）" % max_mb}
	var filename := _filename_from_response(url, res[2])
	var final_abs: String = dest_abs.path_join(filename) if is_dir_dest else dest_abs
	var disp := Util.display_path(final_abs, app.project_root)
	if FileAccess.file_exists(final_abs):
		if not overwrite:
			return {"ok": false, "error": "文件已存在：%s。确认覆盖请把 overwrite 设为 true 后重试。" % disp}
		if enforce_policy:
			var ok_ow: bool = await app.security.require_operation("overwrite_existing", "覆盖已有文件 " + disp, "工具：fetch_url\n目标：%s\n下载内容将覆盖现有文件。" % final_abs, ctx)
			if not ok_ow:
				return {"ok": false, "error": "用户拒绝覆盖：" + disp}
	elif DirAccess.dir_exists_absolute(final_abs):
		return {"ok": false, "error": "目标路径是目录：" + disp}
	var parent: String = final_abs.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var f := FileAccess.open(final_abs, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "无法写入：" + disp}
	f.store_buffer(body)
	f.close()
	var notes: Array = ["已保存 %s（%s）" % [disp, Util.format_bytes(body.size())]]
	if extract and final_abs.to_lower().ends_with(".zip"):
		var ex: Dictionary = _extract_zip(final_abs, overwrite)
		if not bool(ex.get("ok", false)):
			return {"ok": false, "error": "zip 保存成功但解压失败：" + str(ex.get("error", "")) + "；压缩包保留在 " + disp}
		notes.append("已解压 %d 个文件到 %s" % [int(ex.get("count", 0)), str(ex.get("dir", ""))])
		if not keep_zip:
			DirAccess.remove_absolute(final_abs)
			notes.append("已删除压缩包")
	app.notify_files_changed()
	return {"ok": true, "message": "\n".join(notes), "summary": "下载 " + disp, "meta": {"path": disp, "bytes": body.size(), "abs": final_abs}}


func _human_path_auth(access: String, tool: String) -> Dictionary:
	# 人类主动导入只允许写入项目内、且不能碰受保护目录；不需要向自己申请 AI 权限。
	return {"ok": true, "abs": ""}


func _extract_zip(zip_abs: String, overwrite: bool) -> Dictionary:
	var zip := ZIPReader.new()
	var zerr := zip.open(zip_abs)
	if zerr != OK:
		return {"ok": false, "error": "无法打开 zip（错误码 %d）" % zerr}
	var extract_dir := zip_abs.get_base_dir().path_join(zip_abs.get_file().get_basename())
	var max_mb := int(app.config_store.config.get("limits", {}).get("max_extract_mb", 120))
	var max_bytes := max_mb * 1024 * 1024
	var files: Array = []
	for entry in zip.get_files():
		var e := str(entry).replace("\\", "/")
		if e.ends_with("/") or e.begins_with("__MACOSX/") or e.get_file() == ".DS_Store":
			continue
		if e.begins_with("/") or e.contains(":") or e.split("/").has(".."):
			zip.close()
			return {"ok": false, "error": "zip 含非法路径：" + Util.truncate(e, 80)}
		var target := extract_dir.path_join(e).simplify_path()
		if not Util.is_inside(target, extract_dir):
			zip.close()
			return {"ok": false, "error": "zip 条目越界：" + Util.truncate(e, 80)}
		if not overwrite and FileAccess.file_exists(target):
			zip.close()
			return {"ok": false, "error": "解压目标已存在：" + Util.display_path(target, app.project_root) + "（覆盖请设 overwrite=true）"}
		files.append({"entry": str(entry), "target": target})
	var total := 0
	var count := 0
	for fi in files:
		var data: PackedByteArray = zip.read_file(str(fi["entry"]))
		total += data.size()
		if total > max_bytes:
			zip.close()
			return {"ok": false, "error": "解压后超过上限 %d MB" % max_mb}
		var target_abs := str(fi["target"])
		var d := target_abs.get_base_dir()
		if not DirAccess.dir_exists_absolute(d):
			DirAccess.make_dir_recursive_absolute(d)
		var f := FileAccess.open(target_abs, FileAccess.WRITE)
		if f == null:
			zip.close()
			return {"ok": false, "error": "无法写入解压文件：" + target_abs}
		f.store_buffer(data)
		f.close()
		count += 1
	zip.close()
	return {"ok": true, "count": count, "dir": Util.display_path(extract_dir, app.project_root), "abs_dir": extract_dir}


# 人类操作：下载导入与本地文件导入（不经过 AI 审批，但仍受项目内边界与受保护路径约束）
func human_download(url: String, dest: String, extract: bool, overwrite: bool) -> Dictionary:
	if not _on("web"):
		# 人类导入不依赖 AI 开关；直接放行网络实现
		pass
	var dest_abs: String = str(app.security.resolve_path(dest if dest.strip_edges() != "" else "res://assets/imported/"))
	if not Util.is_inside(dest_abs, app.project_root) or app.security.is_protected_for_write(dest_abs):
		return {"ok": false, "error": "人类导入只允许保存到项目内（且不能是 .godot / .tablet_forge / 插件自身目录）"}
	var res: Dictionary = await fetch_url_impl(url, dest, extract, overwrite, false, {"tool": "human_import", "helper": false}, false)
	if bool(res.get("ok", false)):
		return {"ok": true, "message": str(res.get("message", "下载完成"))}
	return res


func human_import_file(src_abs: String, dest_dir_raw: String) -> Dictionary:
	if not FileAccess.file_exists(src_abs):
		return {"ok": false, "error": "本地文件不存在：" + src_abs}
	var dest_dir: String = str(app.security.resolve_path(dest_dir_raw if dest_dir_raw.strip_edges() != "" else "res://assets/imported/"))
	if not Util.is_inside(dest_dir, app.project_root) or app.security.is_protected_for_write(dest_dir):
		return {"ok": false, "error": "人类导入只允许保存到项目内（且不能是 .godot / .tablet_forge / 插件自身目录）"}
	var fa := FileAccess.open(src_abs, FileAccess.READ)
	if fa == null:
		return {"ok": false, "error": "无法读取本地文件"}
	var size := fa.get_length()
	fa.close()
	if size > 200 * 1024 * 1024:
		return {"ok": false, "error": "本地文件超过 200 MB 上限"}
	if not DirAccess.dir_exists_absolute(dest_dir):
		DirAccess.make_dir_recursive_absolute(dest_dir)
	var target: String = dest_dir.path_join(Util.sanitize_filename(src_abs.get_file()))
	var e := DirAccess.copy_absolute(src_abs, target)
	if e != OK:
		return {"ok": false, "error": "复制失败（错误码 %d）" % e}
	app.notify_files_changed()
	return {"ok": true, "message": "已导入 %s（%s）" % [Util.display_path(target, app.project_root), Util.format_bytes(size)]}


# ===========================================================================
# 场景工具
# ===========================================================================

func _scene_res_path(abs_path: String) -> String:
	return Util.abs_to_res(abs_path, app.project_root) if Util.is_inside(abs_path, app.project_root) else abs_path


func _load_scene_root(abs_path: String) -> Dictionary:
	if not FileAccess.file_exists(abs_path):
		return {"ok": false, "error": "场景文件不存在：" + Util.display_path(abs_path, app.project_root)}
	var res_path := _scene_res_path(abs_path)
	var res = ResourceLoader.load(res_path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if res == null or not (res is PackedScene):
		return {"ok": false, "error": "无法加载为 PackedScene：" + Util.display_path(abs_path, app.project_root)}
	var root: Node = (res as PackedScene).instantiate()
	if root == null:
		return {"ok": false, "error": "场景实例化失败"}
	return {"ok": true, "root": root, "res_path": res_path}


func _has_prop(node: Node, prop: String) -> bool:
	for p in node.get_property_list():
		if str(p.get("name", "")) == prop:
			return true
	return false


func _fmt_prop(v) -> String:
	if v is Resource:
		var rp := (v as Resource).resource_path
		return rp if rp != "" else v.get_class()
	if typeof(v) == TYPE_STRING:
		return "\"" + Util.truncate(str(v).replace("\n", "\\n"), 80) + "\""
	if typeof(v) == TYPE_VECTOR2 or typeof(v) == TYPE_VECTOR2I or typeof(v) == TYPE_VECTOR3 or typeof(v) == TYPE_COLOR:
		return var_to_str(v)
	return Util.truncate(str(v), 60)


func _scene_tree_lines(root: Node, max_nodes: int = 180) -> Array:
	var lines: Array = []
	var stack: Array = [{"node": root, "depth": 0, "path": str(root.name)}]
	var count := 0
	while not stack.is_empty():
		var item: Dictionary = stack.pop_back()
		var n: Node = item["node"]
		if count >= max_nodes:
			lines.append("…（节点超过 %d 个，已截断）" % max_nodes)
			break
		count += 1
		var bits: Array = ["%s[%s]" % ["  ".repeat(int(item["depth"])) + "- " + str(item["path"]), n.get_class()]]
		for key in ["position", "size", "rotation", "scale", "text", "visible"]:
			if not _has_prop(n, key):
				continue
			var val = n.get(key)
			if key == "position":
				if (typeof(val) == TYPE_VECTOR2 and val == Vector2.ZERO) or (typeof(val) == TYPE_VECTOR3 and val == Vector3.ZERO):
					continue
			if key == "rotation" and is_zero_approx(float(val)):
				continue
			if key == "scale":
				if (typeof(val) == TYPE_VECTOR2 and val == Vector2.ONE) or (typeof(val) == TYPE_VECTOR3 and val == Vector3.ONE):
					continue
			if key == "visible" and bool(val):
				continue
			bits.append("%s=%s" % [key, _fmt_prop(val)])
		for rkey in ["texture", "script"]:
			if _has_prop(n, rkey) and n.get(rkey) != null:
				bits.append("%s=%s" % [rkey, _fmt_prop(n.get(rkey))])
		lines.append(" ".join(bits))
		for i in range(n.get_child_count() - 1, -1, -1):
			var c := n.get_child(i)
			stack.append({"node": c, "depth": int(item["depth"]) + 1, "path": str(item["path"]) + "/" + str(c.name)})
	return lines


func _exec_read_scene(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var auth: Dictionary = await app.security.authorize_path(str(a.get("path", "")), "read", "read_scene", ctx)
	if not bool(auth.get("ok", false)):
		return _err(str(auth.get("error", "没有读取权限")))
	var abs_path := str(auth["abs"])
	var ext := abs_path.get_extension().to_lower()
	if not (ext in ["tscn", "scn"]):
		return _err("read_scene 只支持 .tscn / .scn")
	var loaded: Dictionary = _load_scene_root(abs_path)
	if not bool(loaded.get("ok", false)):
		return _err(str(loaded.get("error", "加载失败")))
	var root: Node = loaded["root"]
	var lines := _scene_tree_lines(root)
	var count := root.get_child_count()
	root.free()
	return _ok("场景 %s（顶层子节点 %d 个）：\n%s" % [Util.display_path(abs_path, app.project_root), count, "\n".join(lines)], "读取场景")


func _decode_color(v) -> Color:
	if typeof(v) == TYPE_STRING:
		return Color.from_string(str(v), Color.WHITE)
	if typeof(v) == TYPE_ARRAY and v.size() >= 3:
		return Color(float(v[0]), float(v[1]), float(v[2]), float(v[3]) if v.size() > 3 else 1.0)
	if typeof(v) == TYPE_DICTIONARY:
		if v.has("hex"):
			return Color.from_string(str(v["hex"]), Color.WHITE)
		return Color(float(v.get("r", 1.0)), float(v.get("g", 1.0)), float(v.get("b", 1.0)), float(v.get("a", 1.0)))
	return Color.WHITE


func decode_value(v) -> Dictionary:
	if typeof(v) == TYPE_DICTIONARY:
		if v.has("$resource"):
			var rp := str(v["$resource"])
			if not (rp.begins_with("res://") or rp.begins_with("user://")):
				return {"ok": false, "error": "$resource 只接受 res:// 或 user:// 资源路径"}
			if not ResourceLoader.exists(rp):
				return {"ok": false, "error": "资源不存在：" + rp}
			var res = ResourceLoader.load(rp)
			if res == null or not (res is Resource):
				return {"ok": false, "error": "无法加载资源：" + rp}
			return {"ok": true, "value": res}
		if v.has("$type"):
			var t := str(v["$type"])
			match t:
				"Vector2": return {"ok": true, "value": Vector2(float(v.get("x", 0)), float(v.get("y", 0)))}
				"Vector2i": return {"ok": true, "value": Vector2i(int(v.get("x", 0)), int(v.get("y", 0)))}
				"Vector3": return {"ok": true, "value": Vector3(float(v.get("x", 0)), float(v.get("y", 0)), float(v.get("z", 0)))}
				"Vector3i": return {"ok": true, "value": Vector3i(int(v.get("x", 0)), int(v.get("y", 0)), int(v.get("z", 0)))}
				"Color": return {"ok": true, "value": _decode_color(v)}
				"NodePath": return {"ok": true, "value": NodePath(str(v.get("path", v.get("value", ""))))}
				"StringName": return {"ok": true, "value": StringName(str(v.get("value", "")))}
				"Rect2": return {"ok": true, "value": Rect2(float(v.get("x", 0)), float(v.get("y", 0)), float(v.get("width", 0)), float(v.get("height", 0)))}
				"Quaternion": return {"ok": true, "value": Quaternion(float(v.get("x", 0)), float(v.get("y", 0)), float(v.get("z", 0)), float(v.get("w", 1)))}
			return {"ok": false, "error": "不支持的 $type：" + t}
		return {"ok": true, "value": v}
	return {"ok": true, "value": v}


func _find_node(root: Node, rel: String) -> Node:
	var r := rel.strip_edges()
	if r == "" or r == "." or r == "root" or r == str(root.name):
		return root
	if r.begins_with(str(root.name) + "/"):
		r = r.substr(str(root.name).length() + 1)
	r = r.lstrip("/")
	if r == "":
		return root
	return root.get_node_or_null(NodePath(r))


func _valid_node_name(name: String) -> bool:
	var n := name.strip_edges()
	if n == "" or n != name:
		return false
	for ch in [".", ":", "@", "/", "\"", "%", "\n", "\t"]:
		if n.contains(ch):
			return false
	return true


func _name_taken(parent: Node, node_name: String, ignore: Node = null) -> bool:
	for c in parent.get_children():
		if c != ignore and str(c.name) == node_name:
			return true
	return false


func _op_brief(ops: Array) -> String:
	var parts: Array = []
	for o in ops:
		if typeof(o) == TYPE_DICTIONARY:
			parts.append(str(o.get("op", "?")))
		if parts.size() >= 12:
			parts.append("…")
			break
	return ", ".join(parts)


func _apply_ops(root: Node, ops: Array) -> Dictionary:
	var applied := 0
	for idx in range(ops.size()):
		var o = ops[idx]
		if typeof(o) != TYPE_DICTIONARY:
			return {"ok": false, "error": "operations[%d] 不是对象" % idx, "applied": applied}
		var op := str(o.get("op", ""))
		match op:
			"add_node":
				var parent := _find_node(root, str(o.get("parent", "root")))
				if parent == null:
					return {"ok": false, "error": "operations[%d] add_node 找不到父节点：%s" % [idx, str(o.get("parent", ""))], "applied": applied}
				var type_name := str(o.get("type", ""))
				if not ClassDB.class_exists(type_name) or not ClassDB.is_parent_class(type_name, "Node") or ClassDB.can_instantiate(type_name) == false:
					return {"ok": false, "error": "operations[%d] 无效的节点类型：%s" % [idx, type_name], "applied": applied}
				var nm := str(o.get("name", type_name))
				if not _valid_node_name(nm):
					return {"ok": false, "error": "operations[%d] 非法节点名：%s" % [idx, nm], "applied": applied}
				if _name_taken(parent, nm):
					return {"ok": false, "error": "operations[%d] 同级已存在节点名：%s" % [idx, nm], "applied": applied}
				var node = ClassDB.instantiate(type_name)
				if node == null or not (node is Node):
					return {"ok": false, "error": "operations[%d] 无法实例化类型：%s" % [idx, type_name], "applied": applied}
				node.name = nm
				parent.add_child(node)
				node.owner = root
				var props = o.get("properties", {})
				if typeof(props) == TYPE_DICTIONARY:
					for pk in props.keys():
						var err_p := _set_node_property(node, str(pk), props[pk])
						if err_p != "":
							return {"ok": false, "error": "operations[%d] add_node.%s: %s" % [idx, str(pk), err_p], "applied": applied}
			"remove_node":
				var n := _find_node(root, str(o.get("path", "")))
				if n == null:
					return {"ok": false, "error": "operations[%d] remove_node 找不到节点：%s" % [idx, str(o.get("path", ""))], "applied": applied}
				if n == root:
					return {"ok": false, "error": "operations[%d] 不能删除根节点" % idx, "applied": applied}
				var p := n.get_parent()
				p.remove_child(n)
				n.free()
			"rename_node":
				var n2 := _find_node(root, str(o.get("path", "")))
				if n2 == null:
					return {"ok": false, "error": "operations[%d] rename_node 找不到节点：%s" % [idx, str(o.get("path", ""))], "applied": applied}
				var nn := str(o.get("new_name", ""))
				if not _valid_node_name(nn):
					return {"ok": false, "error": "operations[%d] 非法新节点名：%s" % [idx, nn], "applied": applied}
				if n2 == root:
					root.name = nn
				else:
					var par := n2.get_parent()
					if _name_taken(par, nn, n2):
						return {"ok": false, "error": "operations[%d] 同级已存在节点名：%s" % [idx, nn], "applied": applied}
					n2.name = nn
			"set_property":
				var n3 := _find_node(root, str(o.get("path", "")))
				if n3 == null:
					return {"ok": false, "error": "operations[%d] set_property 找不到节点：%s" % [idx, str(o.get("path", ""))], "applied": applied}
				var e := _set_node_property(n3, str(o.get("property", "")), o.get("value", null))
				if e != "":
					return {"ok": false, "error": "operations[%d] set_property: %s" % [idx, e], "applied": applied}
			"instantiate_scene":
				var parent2 := _find_node(root, str(o.get("parent", "root")))
				if parent2 == null:
					return {"ok": false, "error": "operations[%d] instantiate_scene 找不到父节点" % idx, "applied": applied}
				var scene_raw := str(o.get("scene", ""))
				var scene_auth: Dictionary = await app.security.authorize_path(scene_raw, "read", "edit_scene", {})
				if not bool(scene_auth.get("ok", false)):
					return {"ok": false, "error": "operations[%d] 无法读取要实例化的场景：%s" % [idx, str(scene_auth.get("error", ""))], "applied": applied}
				var loaded: Dictionary = _load_scene_root(str(scene_auth["abs"]))
				if not bool(loaded.get("ok", false)):
					return {"ok": false, "error": "operations[%d] %s" % [idx, str(loaded.get("error", ""))], "applied": applied}
				var inst: Node = loaded["root"]
				if o.has("name"):
					var inm := str(o["name"])
					if not _valid_node_name(inm):
						inst.free()
						return {"ok": false, "error": "operations[%d] 非法实例名：%s" % [idx, inm], "applied": applied}
					inst.name = inm
				if _name_taken(parent2, str(inst.name)):
					inst.free()
					return {"ok": false, "error": "operations[%d] 同级已存在节点名：%s" % [idx, str(inst.name)], "applied": applied}
				parent2.add_child(inst)
				inst.owner = root
			"attach_script":
				var n4 := _find_node(root, str(o.get("path", "")))
				if n4 == null:
					return {"ok": false, "error": "operations[%d] attach_script 找不到节点：%s" % [idx, str(o.get("path", ""))], "applied": applied}
				var sp := str(o.get("script", ""))
				var sp_auth: Dictionary = await app.security.authorize_path(sp, "read", "edit_scene", {})
				if not bool(sp_auth.get("ok", false)):
					return {"ok": false, "error": "operations[%d] 脚本不可读：%s" % [idx, str(sp_auth.get("error", ""))], "applied": applied}
				var res_path := _scene_res_path(str(sp_auth["abs"]))
				if not ResourceLoader.exists(res_path):
					return {"ok": false, "error": "operations[%d] 脚本不存在：%s" % [idx, sp], "applied": applied}
				var sres = ResourceLoader.load(res_path)
				if sres == null or not (sres is Script):
					return {"ok": false, "error": "operations[%d] 不是脚本资源：%s" % [idx, sp], "applied": applied}
				n4.set_script(sres)
			_:
				return {"ok": false, "error": "operations[%d] 未知操作：%s" % [idx, op], "applied": applied}
		applied += 1
	return {"ok": true, "applied": applied}


func _set_node_property(node: Node, prop: String, raw_value) -> String:
	if prop == "":
		return "属性名不能为空"
	if prop in ["script", "owner", "name", "scene_file_path"]:
		return "该属性不能通过 set_property 修改" + ("（挂脚本请用 attach_script）" if prop == "script" else "")
	if not _has_prop(node, prop):
		return "节点 %s（%s）没有属性 %s" % [str(node.name), node.get_class(), prop]
	var dec: Dictionary = decode_value(raw_value)
	if not bool(dec.get("ok", false)):
		return str(dec.get("error", "值解析失败"))
	node.set(prop, dec["value"])
	if node.get(prop) == null and dec["value"] != null:
		return "设置属性 %s 失败（值类型可能不匹配）" % prop
	return ""


func _save_scene(root: Node, abs_path: String) -> int:
	var packed := PackedScene.new()
	var pe := packed.pack(root)
	if pe != OK:
		return pe
	return ResourceSaver.save(packed, abs_path)


func _exec_edit_scene(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var raw := str(a.get("path", ""))
	var auth: Dictionary = await app.security.authorize_path(raw, "write", "edit_scene", ctx)
	if not bool(auth.get("ok", false)):
		return _err(str(auth.get("error", "没有写入权限")))
	var abs_path := str(auth["abs"])
	if not abs_path.get_extension().to_lower() in ["tscn", "scn"]:
		return _err("edit_scene 只支持 .tscn / .scn")
	if not FileAccess.file_exists(abs_path):
		return _err("场景不存在；新建请用 create_scene：" + Util.display_path(abs_path, app.project_root))
	var ops = a.get("operations", [])
	if typeof(ops) != TYPE_ARRAY or ops.is_empty():
		return _err("operations 必须是非空数组")
	var disp := Util.display_path(abs_path, app.project_root)
	var brief := _op_brief(ops)
	var ok: bool = await app.security.require_operation("scene_edit", "修改场景 " + disp + "（%d 步：%s）" % [ops.size(), brief], "工具：edit_scene\n场景：%s\n操作：%s\n全部成功才会保存；任一失败不改文件。保存后若该场景在编辑器中打开会自动重新载入（未保存的手动改动会被覆盖）。" % [abs_path, brief], ctx)
	if not ok:
		return _err("用户拒绝修改场景：" + disp)
	var loaded: Dictionary = _load_scene_root(abs_path)
	if not bool(loaded.get("ok", false)):
		return _err(str(loaded.get("error", "加载失败")))
	var root: Node = loaded["root"]
	var applied: Dictionary = await _apply_ops(root, ops)
	if not bool(applied.get("ok", false)):
		root.free()
		return _err("场景未保存：" + str(applied.get("error", "操作失败")))
	var se := _save_scene(root, abs_path)
	root.free()
	if se != OK:
		return _err("保存场景失败（错误码 %d）" % se)
	app.notify_scene_changed(str(loaded["res_path"]))
	app.notify_files_changed()
	return _ok("已保存场景 %s（%d 步操作）。" % [disp, int(applied["applied"])], "修改场景 " + disp)


func _exec_create_scene(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var raw := str(a.get("path", ""))
	if not raw.to_lower().ends_with(".tscn"):
		return _err("create_scene 只创建 .tscn 文本场景")
	var auth: Dictionary = await app.security.authorize_path(raw, "write", "create_scene", ctx)
	if not bool(auth.get("ok", false)):
		return _err(str(auth.get("error", "没有写入权限")))
	var abs_path := str(auth["abs"])
	if _path_exists_abs(abs_path):
		return _err("场景已存在；修改请用 edit_scene：" + Util.display_path(abs_path, app.project_root))
	var type_name := str(a.get("root_type", "Node2D"))
	if not ClassDB.class_exists(type_name) or not ClassDB.is_parent_class(type_name, "Node") or ClassDB.can_instantiate(type_name) == false:
		return _err("无效的根节点类型：" + type_name)
	var root_name := str(a.get("root_name", "Main"))
	if not _valid_node_name(root_name):
		return _err("非法根节点名：" + root_name)
	var ops = a.get("operations", [])
	if typeof(ops) != TYPE_ARRAY:
		ops = []
	var disp := Util.display_path(abs_path, app.project_root)
	var ok: bool = await app.security.require_operation("scene_edit", "创建场景 " + disp, "工具：create_scene\n新场景：%s\n根节点：%s [%s]\n初始操作：%s" % [abs_path, root_name, type_name, _op_brief(ops) if not ops.is_empty() else "无"], ctx)
	if not ok:
		return _err("用户拒绝创建场景：" + disp)
	var root: Node = ClassDB.instantiate(type_name)
	root.name = root_name
	var applied: Dictionary = await _apply_ops(root, ops)
	if not bool(applied.get("ok", false)):
		root.free()
		return _err("场景未保存：" + str(applied.get("error", "操作失败")))
	var parent := abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var se := _save_scene(root, abs_path)
	root.free()
	if se != OK:
		return _err("保存场景失败（错误码 %d）" % se)
	var res_path := _scene_res_path(abs_path)
	app.notify_scene_changed(res_path)
	app.notify_files_changed()
	return _ok("已创建场景 %s（根 %s [%s]，%d 步操作）。" % [disp, root_name, type_name, int(applied["applied"])], "创建场景 " + disp)


# ===========================================================================
# 项目设置与终端
# ===========================================================================

func _exec_project_setting_get(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var key := str(a.get("key", "")).strip_edges()
	if key == "":
		return _err("key 不能为空")
	if not ProjectSettings.has_setting(key):
		return _ok("%s 未显式设置（当前值：%s）" % [key, str(ProjectSettings.get_setting(key))], "读取项目设置")
	var val = ProjectSettings.get_setting(key)
	var encoded := ""
	if typeof(val) == TYPE_DICTIONARY or typeof(val) == TYPE_ARRAY:
		encoded = JSON.stringify(val)
	else:
		encoded = str(val)
	return _ok("%s = %s\n（类型：%s）" % [key, Util.truncate(encoded, 1200), type_string(typeof(val))], "读取项目设置")


func _exec_project_setting_set(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var key := str(a.get("key", "")).strip_edges()
	if key == "":
		return _err("key 不能为空")
	var old_val = ProjectSettings.get_setting(key) if ProjectSettings.has_setting(key) else null
	var dec: Dictionary = decode_value(a.get("value", null))
	if not bool(dec.get("ok", false)):
		return _err(str(dec.get("error", "值解析失败")))
	var new_val = dec["value"]
	var ok: bool = await app.security.require_operation("project_settings", "修改项目设置 " + key, "工具：project_setting_set\n设置：%s\n原值：%s\n新值：%s\n将写入 project.godot；部分设置需重启编辑器生效。" % [key, Util.truncate(str(old_val), 300), Util.truncate(str(new_val), 300)], ctx)
	if not ok:
		return _err("用户拒绝修改项目设置：" + key)
	ProjectSettings.set_setting(key, new_val)
	var err := ProjectSettings.save()
	if err != OK:
		return _err("写入 project.godot 失败（错误码 %d）" % err)
	app.notify_files_changed()
	app.notify_project_settings_changed()
	return _ok("已设置 %s = %s 并保存 project.godot（类型：%s）。部分设置可能需要重启编辑器生效。" % [key, Util.truncate(str(new_val), 300), type_string(typeof(new_val))], "修改项目设置 " + key)


func _exec_run_command(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var cmd := str(a.get("command", "")).strip_edges()
	if cmd == "":
		return _err("command 不能为空")
	var cwd_raw := str(a.get("cwd", "res://"))
	var cwd_abs: String = app.security.resolve_path(cwd_raw)
	if not Util.is_inside(cwd_abs, app.project_root) or not DirAccess.dir_exists_absolute(cwd_abs):
		return _err("cwd 必须是项目内已存在的目录")
	var ok: bool = await app.security.require_operation("shell", "$ " + Util.truncate(cmd, 300), "工具：run_command\n目录：%s\n命令（在项目目录执行，拥有当前编辑器进程的全部权限，可绕过路径与沙箱限制）：\n%s\n\n只有完全信任该命令时才允许。" % [Util.display_path(cwd_abs, app.project_root), Util.truncate(cmd, 1600)], ctx, {})
	if not ok:
		return _err("用户拒绝执行命令")
	var output: Array = []
	var code := -1
	# OS.execute 没有 cwd 参数：显式在子 shell 里先进入项目目录，再执行原命令。
	if OS.get_name() == "Windows":
		var full_cmd := "cd /d \"%s\" && (%s)" % [cwd_abs.replace("/", "\\"), cmd]
		code = OS.execute("cmd.exe", ["/c", full_cmd], output, true)
	else:
		var full_cmd2 := "cd '%s' && (%s)" % [cwd_abs.replace("'", "'\\''"), cmd]
		code = OS.execute("/bin/sh", ["-c", full_cmd2], output, true)
	var text := ""
	for part in output:
		var s := str(part)
		if text.length() + s.length() > 16000:
			text += Util.truncate(s, maxi(0, 16000 - text.length()))
			break
		text += s
	text = text.strip_edges()
	return _ok("退出码：%d\n%s" % [code, text if text != "" else "（无输出）"], "执行命令，退出码 %d" % code)


# ===========================================================================
# 记忆 / 助手返回
# ===========================================================================

func _exec_remember(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var res: Dictionary = app.memory.add(str(a.get("content", "")), str(a.get("tag", "")), "ai")
	if not bool(res.get("ok", false)):
		return _err(str(res.get("error", "记忆失败")))
	var it: Dictionary = res.get("item", {})
	return _ok("已固定为长期记忆 [#%s]%s。用户可在「记忆」页删除它。" % [str(it.get("id", "")), "（内容已存在，未重复添加）" if bool(res.get("duplicate", false)) else ""], "记住一件事")


func _exec_forget(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var res: Dictionary = app.memory.forget(str(a.get("id", "")), str(a.get("query", "")))
	if not bool(res.get("ok", false)):
		return _err(str(res.get("error", "遗忘失败")))
	var removed: Array = res.get("removed", [])
	var lines: Array = []
	for it in removed:
		lines.append("- [#%s] %s" % [str(it.get("id", "")), Util.truncate(str(it.get("content", "")).replace("\n", " "), 80)])
	return _ok("已遗忘 %d 条记忆，后续对话不会再读取：\n%s" % [removed.size(), "\n".join(lines)], "遗忘 %d 条记忆" % removed.size())


# ===========================================================================
# 图像编辑器（AI 工具）
# ===========================================================================

func _exec_mcp(exposed: String, a: Dictionary, ctx: Dictionary) -> Dictionary:
	if not _on("mcp"):
		return _off("mcp")
	var info: Dictionary = app.mcp.lookup_exposed(exposed)
	if info.is_empty():
		return _err("MCP 工具不可用（服务器未连接或工具已变化）：" + exposed)
	var server_id := str(info["server"])
	var tool_name := str(info["tool"])
	var server_name := str(info.get("server_name", server_id))
	if not bool(ctx.get("helper", false)):
		var ok: bool = await app.security.require_operation("mcp_call", "%s · %s" % [server_name, tool_name], "工具：%s\nMCP 服务器：%s\n远端工具：%s\n参数：%s" % [exposed, server_name, tool_name, Util.truncate(JSON.stringify(a), 1400)], ctx, {"type": "mcp", "key": server_id + "/" + tool_name})
		if not ok:
			return _err("用户拒绝调用 MCP 工具：" + server_name + " / " + tool_name)
	var res: Dictionary = await app.mcp.call_tool(server_id, tool_name, a)
	if not bool(res.get("ok", false)):
		return _err(str(res.get("content", "MCP 调用失败")))
	return _ok(str(res.get("content", "")), "MCP " + tool_name)


func _load_img(abs_path: String) -> Dictionary:
	if not FileAccess.file_exists(abs_path):
		return {"ok": false, "error": "图片不存在：" + Util.display_path(abs_path, app.project_root)}
	var img := Image.new()
	var err := img.load(abs_path)
	if err != OK:
		return {"ok": false, "error": "无法解码图片（错误码 %d），支持 png/jpg/webp/bmp/svg 等 Godot 可读格式" % err}
	if img.get_width() <= 0 or img.get_height() <= 0:
		return {"ok": false, "error": "图片尺寸无效"}
	if img.get_width() * img.get_height() > 4096 * 4096:
		return {"ok": false, "error": "图片像素超过 4096×4096 上限"}
	return {"ok": true, "img": img}


func _exec_image_info(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var auth: Dictionary = await app.security.authorize_path(str(a.get("path", "")), "read", "image_info", ctx)
	if not bool(auth.get("ok", false)):
		return _err(str(auth.get("error", "没有读取权限")))
	var abs_path := str(auth["abs"])
	var loaded: Dictionary = _load_img(abs_path)
	if not bool(loaded.get("ok", false)):
		return _err(str(loaded.get("error", "加载失败")))
	var img: Image = loaded["img"]
	var f := FileAccess.open(abs_path, FileAccess.READ)
	var size := f.get_length() if f != null else 0
	if f != null:
		f.close()
	var text := "图片 %s\n尺寸：%d × %d\n透明通道：%s\n文件大小：%s\n提示：用 image_edit 修改，输出会保存在项目里并在创作区打开。" % [Util.display_path(abs_path, app.project_root), img.get_width(), img.get_height(), "有" if img.detect_alpha() != Image.ALPHA_NONE else "无", Util.format_bytes(size)]
	return _ok(text, "读取图片信息")


func _draw_disc(img: Image, cx: float, cy: float, radius: float, col: Color) -> void:
	var r := maxf(radius, 0.5)
	var x0 := int(floor(cx - r))
	var x1 := int(ceil(cx + r))
	var y0 := int(floor(cy - r))
	var y1 := int(ceil(cy + r))
	for py in range(y0, y1 + 1):
		if py < 0 or py >= img.get_height():
			continue
		for px in range(x0, x1 + 1):
			if px < 0 or px >= img.get_width():
				continue
			if Vector2(px + 0.5 - cx, py + 0.5 - cy).length_squared() <= r * r:
				img.set_pixel(px, py, col)


func _draw_line(img: Image, p0: Vector2, p1: Vector2, width: float, col: Color) -> void:
	var dist := p0.distance_to(p1)
	var steps := int(ceil(dist))
	var r := maxf(width, 1.0) * 0.5
	if steps == 0:
		_draw_disc(img, p0.x, p0.y, r, col)
		return
	for i in range(steps + 1):
		var p := p0.lerp(p1, float(i) / steps)
		_draw_disc(img, p.x, p.y, r, col)


func _draw_rect_op(img: Image, x: int, y: int, w: int, h: int, col: Color, filled: bool, line_width: int) -> void:
	if w <= 0 or h <= 0:
		return
	if filled:
		var rx0 := clampi(x, 0, img.get_width())
		var ry0 := clampi(y, 0, img.get_height())
		var rx1 := clampi(x + w, 0, img.get_width())
		var ry1 := clampi(y + h, 0, img.get_height())
		if rx1 > rx0 and ry1 > ry0:
			img.fill_rect(Rect2i(rx0, ry0, rx1 - rx0, ry1 - ry0), col)
		return
	var lw := float(maxi(1, line_width))
	var a := Vector2(x, y)
	var b := Vector2(x + w - 1, y)
	var c := Vector2(x + w - 1, y + h - 1)
	var d := Vector2(x, y + h - 1)
	_draw_line(img, a, b, lw, col)
	_draw_line(img, b, c, lw, col)
	_draw_line(img, c, d, lw, col)
	_draw_line(img, d, a, lw, col)


func _draw_ellipse_op(img: Image, x: int, y: int, w: int, h: int, col: Color, filled: bool, line_width: int) -> void:
	if w <= 0 or h <= 0:
		return
	var cx := x + w * 0.5
	var cy := y + h * 0.5
	var rx := w * 0.5
	var ry := h * 0.5
	if filled:
		for py in range(maxi(0, y), mini(img.get_height(), y + h)):
			for px in range(maxi(0, x), mini(img.get_width(), x + w)):
				var nx := (px + 0.5 - cx) / rx
				var ny := (py + 0.5 - cy) / ry
				if nx * nx + ny * ny <= 1.0:
					img.set_pixel(px, py, col)
		return
	var perim := PI * (3.0 * (rx + ry) - sqrt((3.0 * rx + ry) * (rx + 3.0 * ry)))
	var steps := maxi(24, int(perim / 2.0))
	var lw := maxf(float(maxi(1, line_width)), 1.0)
	var prev := Vector2(cx + rx, cy)
	for i in range(1, steps + 1):
		var ang := TAU * float(i) / steps
		var pt := Vector2(cx + rx * cos(ang), cy + ry * sin(ang))
		_draw_line(img, prev, pt, lw, col)
		prev = pt


func _box_blur(img: Image, radius: int) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var data := img.get_data()
	var out := PackedByteArray()
	out.resize(data.size())
	for y in range(h):
		for x in range(w):
			var s0 := 0
			var s1 := 0
			var s2 := 0
			var s3 := 0
			var n := 0
			for ky in range(maxi(0, y - radius), mini(h, y + radius + 1)):
				for kx in range(maxi(0, x - radius), mini(w, x + radius + 1)):
					var idx := (ky * w + kx) * 4
					s0 += data[idx]
					s1 += data[idx + 1]
					s2 += data[idx + 2]
					s3 += data[idx + 3]
					n += 1
			var o := (y * w + x) * 4
			out[o] = int(s0 / n)
			out[o + 1] = int(s1 / n)
			out[o + 2] = int(s2 / n)
			out[o + 3] = int(s3 / n)
	img.set_data(w, h, false, Image.FORMAT_RGBA8, out)


func _apply_image_ops(img: Image, ops: Array) -> Dictionary:
	img.convert(Image.FORMAT_RGBA8)
	for idx in range(ops.size()):
		var o = ops[idx]
		if typeof(o) != TYPE_DICTIONARY:
			return {"ok": false, "error": "operations[%d] 不是对象" % idx}
		var op := str(o.get("op", ""))
		match op:
			"resize":
				var nw := int(o.get("width", 0))
				var nh := int(o.get("height", 0))
				if nw <= 0 and nh <= 0:
					return {"ok": false, "error": "operations[%d] resize 需要 width 或 height" % idx}
				if nw <= 0:
					nw = maxi(1, int(round(float(img.get_width()) * float(nh) / float(img.get_height()))))
				if nh <= 0:
					nh = maxi(1, int(round(float(img.get_height()) * float(nw) / float(img.get_width()))))
				if nw > 4096 or nh > 4096:
					return {"ok": false, "error": "operations[%d] resize 超过 4096 上限" % idx}
				img.resize(nw, nh, Image.INTERPOLATE_BILINEAR)
			"crop":
				var cx := int(o.get("x", 0))
				var cy := int(o.get("y", 0))
				var cw := int(o.get("width", 0))
				var ch := int(o.get("height", 0))
				if cw <= 0 or ch <= 0 or cx < 0 or cy < 0 or cx + cw > img.get_width() or cy + ch > img.get_height():
					return {"ok": false, "error": "operations[%d] crop 区域超出图片范围（%d×%d）" % [idx, img.get_width(), img.get_height()]}
				img = img.get_region(Rect2i(cx, cy, cw, ch))
			"rotate":
				var deg := int(round(float(o.get("degrees", 0)) / 90.0)) * 90
				deg = ((deg % 360) + 360) % 360
				for _i in range(deg / 90):
					img.rotate_90(CLOCKWISE)
			"flip_h":
				img.flip_x()
			"flip_v":
				img.flip_y()
			"grayscale":
				img.convert(Image.FORMAT_L8)
				img.convert(Image.FORMAT_RGBA8)
			"brightness":
				img.adjust_bcs(float(o.get("factor", 1.0)), 1.0, 1.0)
			"contrast":
				img.adjust_bcs(1.0, float(o.get("factor", 1.0)), 1.0)
			"saturation":
				img.adjust_bcs(1.0, 1.0, float(o.get("factor", 1.0)))
			"blur":
				var radius := clampi(int(o.get("radius", 1)), 1, 4)
				if img.get_width() * img.get_height() > 250000:
					return {"ok": false, "error": "operations[%d] blur 仅支持不超过 25 万像素的图片（当前 %d×%d），请先 resize" % [idx, img.get_width(), img.get_height()]}
				_box_blur(img, radius)
			"fill":
				var col := _decode_color(o.get("color", "#000000"))
				if o.has("x") and o.has("y") and o.has("width") and o.has("height"):
					_draw_rect_op(img, int(o["x"]), int(o["y"]), int(o["width"]), int(o["height"]), col, true, 1)
				else:
					img.fill(col)
			"rect":
				_draw_rect_op(img, int(o.get("x", 0)), int(o.get("y", 0)), int(o.get("width", 0)), int(o.get("height", 0)), _decode_color(o.get("color", "#ffffff")), bool(o.get("filled", true)), int(o.get("line_width", 1)))
			"ellipse":
				_draw_ellipse_op(img, int(o.get("x", 0)), int(o.get("y", 0)), int(o.get("width", 0)), int(o.get("height", 0)), _decode_color(o.get("color", "#ffffff")), bool(o.get("filled", true)), int(o.get("line_width", 1)))
			"line":
				var fr = o.get("from", [0, 0])
				var to = o.get("to", [0, 0])
				if typeof(fr) != TYPE_ARRAY or typeof(to) != TYPE_ARRAY or fr.size() < 2 or to.size() < 2:
					return {"ok": false, "error": "operations[%d] line 需要 from/to 坐标数组" % idx}
				_draw_line(img, Vector2(float(fr[0]), float(fr[1])), Vector2(float(to[0]), float(to[1])), float(o.get("width", 2)), _decode_color(o.get("color", "#ffffff")))
			"pixel":
				var px := int(o.get("x", -1))
				var py := int(o.get("y", -1))
				if px < 0 or py < 0 or px >= img.get_width() or py >= img.get_height():
					return {"ok": false, "error": "operations[%d] pixel 坐标越界" % idx}
				img.set_pixel(px, py, _decode_color(o.get("color", "#ffffff")))
			_:
				return {"ok": false, "error": "operations[%d] 未知图像操作：%s" % [idx, op]}
	return {"ok": true, "img": img}


func _exec_image_edit(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var src_auth: Dictionary = await app.security.authorize_path(str(a.get("path", "")), "read", "image_edit", ctx)
	if not bool(src_auth.get("ok", false)):
		return _err(str(src_auth.get("error", "没有读取权限")))
	var out_auth: Dictionary = await app.security.authorize_path(str(a.get("output", "")), "write", "image_edit", ctx)
	if not bool(out_auth.get("ok", false)):
		return _err(str(out_auth.get("error", "没有输出路径写入权限")))
	var src_abs := str(src_auth["abs"])
	var out_abs := str(out_auth["abs"])
	var ext := out_abs.get_extension().to_lower()
	if not (ext in ["png", "jpg", "jpeg", "webp"]):
		return _err("输出格式只支持 png / jpg / webp")
	if DirAccess.dir_exists_absolute(out_abs):
		return _err("输出路径是目录")
	var ops = a.get("operations", [])
	if typeof(ops) != TYPE_ARRAY or ops.is_empty():
		return _err("operations 必须是非空数组")
	var loaded: Dictionary = _load_img(src_abs)
	if not bool(loaded.get("ok", false)):
		return _err(str(loaded.get("error", "加载失败")))
	var out_disp := Util.display_path(out_abs, app.project_root)
	if FileAccess.file_exists(out_abs):
		var ok_ow: bool = await app.security.require_operation("overwrite_existing", "覆盖图片 " + out_disp, "工具：image_edit\n输出：%s\n张图片将被编辑后的新版本覆盖（回合快照可回滚）。" % out_abs, ctx)
		if not ok_ow:
			return _err("用户拒绝覆盖：" + out_disp)
	var applied: Dictionary = _apply_image_ops(loaded["img"], ops)
	if not bool(applied.get("ok", false)):
		return _err(str(applied.get("error", "图像处理失败")))
	var img: Image = applied["img"]
	var parent := out_abs.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var save_err := OK
	if ext == "jpg" or ext == "jpeg":
		img.convert(Image.FORMAT_RGB8)
		save_err = img.save_jpg(out_abs, 0.92)
	elif ext == "webp":
		save_err = img.save_webp(out_abs, false, 0.92)
	else:
		save_err = img.save_png(out_abs)
	if save_err != OK:
		return _err("保存图片失败（错误码 %d）" % save_err)
	app.notify_files_changed()
	var show_path := Util.abs_to_res(out_abs, app.project_root) if Util.is_inside(out_abs, app.project_root) else out_abs
	# 工具本身是完整编辑器；AI 调用后只弹“精简预览卡”，由用户点开完整工具继续改。
	app.ui_request.emit("ai_artifact", {"kind": "image", "data": {"path": show_path, "summary": "AI 已更新图片 · %d×%d" % [img.get_width(), img.get_height()]}})
	return _ok("已用图像编辑器处理并保存：%s（%d × %d，%d 步操作）。对话区已显示可编辑预览卡（用户可直接在预览里改，也可打开顶栏「画板」完整工具）；请用一两句话说明改动并邀请用户查看或继续调整。" % [out_disp, img.get_width(), img.get_height(), ops.size()], "编辑图片 " + out_disp, {"path": out_disp, "show": show_path})


# ===========================================================================
# 音乐工具
# ===========================================================================

func _exec_music_get(a: Dictionary) -> Dictionary:
	var p: Dictionary = app.music.pattern
	var lines: Array = ["bpm=%d，swing=%d%%，master=%.2f，%d 步（%d 小节，每步一个 16 分音符）；每条轨道 lens 是时值（1-8 步）、vels 是力度（1-127）；chord_type 是和弦类型，pan/echo/tone 是混音。音符为 null 或音名；鼓组轨道使用 kick/snare/hat/openhat/clap/tom/rim/cowbell。" % [int(p.get("bpm", 108)), int(p.get("swing", 0)), float(p.get("master", 1.0)), int(p.get("steps", 16)), int(int(p.get("steps", 16)) / 16)]]
	var pats: Array = p.get("patterns", [])
	lines.append("Pattern 库：%d 个，当前 #%d；编排 playlist=%s，模式 %s。" % [pats.size(), int(p.get("active_pattern", 0)), str(p.get("playlist", [0])), str(p.get("play_mode", "pattern"))])
	for tr in p.get("tracks", []):
		var notes: Array = tr.get("notes", [])
		var compact: Array = []
		for n in notes:
			compact.append("-" if n == null else str(n))
		var extra := ""
		if str(tr.get("instrument", "")) == "sampler":
			extra = " sample=%s root=%s" % [str(tr.get("sample_path", "")), str(tr.get("sample_root", "C4"))]
		lines.append("- %s [%s] instrument=%s chord=%s fx=%s%s rows=%s\n  notes: %s" % [str(tr.get("id", "")), str(tr.get("name", "")), str(tr.get("instrument", "")), str(tr.get("chord_type", "off")), JSON.stringify(tr.get("fx", {})), extra, ", ".join(tr.get("rows", [])), " ".join(compact)])
	lines.append("\n完整 JSON（供 music_set_pattern 使用）：\n" + JSON.stringify(p))
	return _ok("\n".join(lines), "读取配乐工程")


func _exec_music_set(a: Dictionary) -> Dictionary:
	var mode := str(a.get("mode", "replace")).strip_edges()
	if not (mode in ["replace", "merge", "clear_track"]):
		return _err("mode 只能是 replace / merge / clear_track")
	var p = a.get("pattern", {})
	if typeof(p) == TYPE_STRING:
		var parsed = JSON.parse_string(p)
		p = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	if mode != "clear_track" and typeof(p) != TYPE_DICTIONARY:
		return _err("pattern 必须是对象")
	if typeof(p) != TYPE_DICTIONARY:
		p = {}
	var res: Dictionary = app.music.replace_from_ai(p, mode, str(a.get("track_id", "")))
	if not bool(res.get("ok", false)):
		return _err(str(res.get("error", "更新配乐失败")))
	# 只在对话区显示精简预览卡，不强行切走用户当前页面；用户可点开完整配乐工作台手改。
	app.ui_request.emit("ai_artifact", {"kind": "music", "data": {"summary": "AI 已更新配乐 · BPM %d" % int(p.get("bpm", 108))}})
	app.ui_request.emit("music_changed", {})
	var np: Dictionary = res["pattern"]
	var bits: Array = ["bpm=%d" % int(np.get("bpm", 108))]
	for tr in np.get("tracks", []):
		var c := 0
		for n in tr.get("notes", []):
			if n != null:
				c += 1
		bits.append("%s %d 音" % [str(tr.get("id", "")), c])
	return _ok("配乐工程已更新，对话区钢琴卷帘预览可直接改音符/拖动/右键删除：%s。若想再改可先调用 music_get_pattern 查看当前状态；导出用 music_export_wav 或 music_export_midi。" % "，".join(bits), "更新配乐 %s" % mode)


func _exec_music_export(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var raw := str(a.get("path", "res://audio/theme.wav"))
	if not raw.to_lower().ends_with(".wav"):
		return _err("导出路径必须以 .wav 结尾")
	var auth: Dictionary = await app.security.authorize_path(raw, "write", "music_export_wav", ctx)
	if not bool(auth.get("ok", false)):
		return _err(str(auth.get("error", "没有导出路径写入权限")))
	var abs_path := str(auth["abs"])
	if DirAccess.dir_exists_absolute(abs_path):
		return _err("导出路径是目录")
	var disp := Util.display_path(abs_path, app.project_root)
	if FileAccess.file_exists(abs_path):
		var ok_ow: bool = await app.security.require_operation("overwrite_existing", "覆盖音频 " + disp, "工具：music_export_wav\n目标：%s\n现有 WAV 将被重新渲染的配乐覆盖（回合快照可回滚）。" % abs_path, ctx)
		if not ok_ow:
			return _err("用户拒绝覆盖：" + disp)
	var as_song: bool = bool(a.get("song", false))
	var res: Dictionary = app.music.export_wav(abs_path, as_song)
	if not bool(res.get("ok", false)):
		return _err(str(res.get("error", "导出失败")))
	app.notify_files_changed()
	return _ok("已导出 WAV：%s（%s，BPM %d，约 %.2f 秒，%d 步%s）。" % [disp, Util.format_bytes(int(res.get("size", 0))), int(res.get("bpm", 108)), float(res.get("duration_sec", 0.0)), int(res.get("steps", 16)), "，整首歌曲" if as_song else "循环"], "导出 " + disp, {"path": disp})


func _exec_music_export_midi(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var raw := str(a.get("path", "res://audio/theme.mid"))
	if not (raw.to_lower().ends_with(".mid") or raw.to_lower().ends_with(".midi")):
		return _err("导出路径必须以 .mid 结尾")
	var auth: Dictionary = await app.security.authorize_path(raw, "write", "music_export_midi", ctx)
	if not bool(auth.get("ok", false)):
		return _err(str(auth.get("error", "没有导出路径写入权限")))
	var abs_path := str(auth["abs"])
	if DirAccess.dir_exists_absolute(abs_path):
		return _err("导出路径是目录")
	var disp := Util.display_path(abs_path, app.project_root)
	if FileAccess.file_exists(abs_path):
		var ok_ow: bool = await app.security.require_operation("overwrite_existing", "覆盖音频 " + disp, "工具：music_export_midi\n目标：%s\n现有 MIDI 将被当前配乐覆盖（回合快照可回滚）。" % abs_path, ctx)
		if not ok_ow:
			return _err("用户拒绝覆盖：" + disp)
	var as_song: bool = bool(a.get("song", false))
	var res: Dictionary = app.music.export_midi(abs_path, as_song)
	if not bool(res.get("ok", false)):
		return _err(str(res.get("error", "导出失败")))
	app.notify_files_changed()
	return _ok("已导出 MIDI：%s（%s，BPM %d，约 %.2f 秒，多轨含速度与鼓通道%s）。" % [disp, Util.format_bytes(int(res.get("size", 0))), int(res.get("bpm", 108)), float(res.get("duration_sec", 0.0)), "，整首歌曲" if as_song else ""], "导出 " + disp, {"path": disp})


func _exec_music_import_midi(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var raw := str(a.get("path", "res://audio/theme.mid"))
	var auth: Dictionary = await app.security.authorize_path(raw, "read", "music_import_midi", ctx)
	if not bool(auth.get("ok", false)):
		return _err(str(auth.get("error", "没有读取该 MIDI 的权限")))
	var abs_path := str(auth["abs"])
	var disp := Util.display_path(abs_path, app.project_root)
	var res: Dictionary = app.music.import_midi(abs_path)
	if not bool(res.get("ok", false)):
		return _err(str(res.get("error", "导入失败")))
	app.ui_request.emit("ai_artifact", {"kind": "music", "data": {"summary": "AI 导入了 MIDI · %d 轨" % int(res.get("tracks", 0))}})
	app.ui_request.emit("music_changed", {})
	return _ok("已导入 MIDI：%s（%d 轨，%d 步，BPM %d）。对话区钢琴卷帘可继续编辑；如需修改可先 music_get_pattern。若想撤销，请用户点撤销或沙箱回滚。" % [disp, int(res.get("tracks", 0)), int(res.get("steps", 0)), int(res.get("bpm", 108))], "导入 " + disp, {"path": disp})


# ===========================================================================
# 虚拟命令（用户自定义：名称 / 输入文本 / 需要的权限）
# ===========================================================================

func _exec_vcmd_list(_a: Dictionary, _ctx: Dictionary) -> Dictionary:
	var lines: Array = []
	var count := 0
	for c in app.vcmd.all():
		if not bool(c.get("enabled", true)):
			continue
		count += 1
		lines.append("- %s [权限：%s]\n  输入文本：%s" % [str(c.get("name", "")), app.vcmd.perms_summary(c.get("perms", [])), Util.truncate(str(c.get("input", "")), 800)])
	if count == 0:
		return _ok("用户还没有可用（启用中）的虚拟命令。用户可在设置页「虚拟命令」里新建：名称 + 输入文本 + 需要的权限。", "读取虚拟命令（0 条）")
	return _ok("可用虚拟命令（%d 条）：\n%s" % [count, "\n".join(lines)], "读取虚拟命令（%d 条）" % count)


func _exec_vcmd_run(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var key := str(a.get("name", "")).strip_edges()
	var extra := str(a.get("input", ""))
	var cmd: Dictionary = app.vcmd.find(key)
	if cmd.is_empty():
		return _err("没有这个虚拟命令：%s（可先用 vcmd_list 查看可用命令）" % key)
	if not bool(cmd.get("enabled", true)):
		return _err("虚拟命令「%s」已被用户停用" % str(cmd.get("name", "")))
	var perms: Array = cmd.get("perms", [])
	var op_titles := {
		"overwrite_existing": "覆盖已有文件", "scene_edit": "修改场景", "project_settings": "修改项目设置",
		"network_download": "联网下载", "shell": "执行终端命令"
	}
	for op in app.vcmd.required_ops(perms):
		var ok: bool = await app.security.require_operation(str(op), "虚拟命令「%s」声明需要此权限" % str(cmd.get("name", "")), "命令：%s\n声明的权限：%s\nAI 只会按该命令的输入文本执行；之后每个工具调用仍各自受权限策略约束。" % [str(cmd.get("name", "")), app.vcmd.perms_summary(perms)], ctx)
		if not ok:
			return _err("虚拟命令「%s」所需的「%s」权限被拒绝或策略禁止" % [str(cmd.get("name", "")), str(op_titles.get(str(op), str(op)))])
	if "confirm" in perms:
		var res = await app.security._ask({"kind": "vcmd", "op": "vcmd", "risk": "medium", "tool": str(ctx.get("tool", "vcmd_run")), "title": "运行虚拟命令", "summary": "运行虚拟命令「%s」" % str(cmd.get("name", "")), "details": Util.truncate(app.vcmd.command_text(cmd, extra), 800), "grantable": false}, ctx)
		if not bool(res.get("allow", false)):
			return _err("用户取消了虚拟命令「%s」" % str(cmd.get("name", "")))
	var txt: String = app.vcmd.command_text(cmd, extra)
	if txt.strip_edges() == "":
		return _err("虚拟命令「%s」的输入文本为空" % str(cmd.get("name", "")))
	return _ok("虚拟命令「%s」已放行。输入文本（请按它执行；随后每个工具调用仍各自走权限审批）：\n%s" % [str(cmd.get("name", "")), txt], "运行虚拟命令 " + str(cmd.get("name", "")), {"vcmd": str(cmd.get("name", "")), "perms": perms})

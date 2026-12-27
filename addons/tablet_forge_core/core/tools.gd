# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 内置工具注册表：文件 / 场景 / 项目设置 / 下载 / 图像 / 音乐 / 记忆 / 快速画板 / 省钱代理 / MCP。
## 所有工具共用 App 的一份上下文与权限网关；helper（省钱代理）只允许三个只读项目内工具。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const PixelScene = preload("res://addons/tablet_forge_core/core/pixel_scene.gd")
const PaperScene = preload("res://addons/tablet_forge_core/core/paper_scene.gd")
const AssetToolkit = preload("res://addons/tablet_forge_core/core/asset_toolkit.gd")
const MusicStudio = preload("res://addons/tablet_forge_core/core/music_studio.gd")

const IGNORED_DIRS := [".godot", ".tablet_forge", ".git", ".svn", ".hg"]
const MUTATING := ["write_file", "delete_path", "move_path", "make_dir", "fetch_url", "edit_scene", "create_scene", "project_setting_set", "run_command", "image_edit", "music_export_wav", "music_export_midi", "music_import_midi", "blockout3d_edit", "blockout3d_export", "sfx_import", "sfx_update", "sfx_remove", "level_edit", "level_export", "namespace_set", "pixel_scene_edit", "pixel_scene_render", "paper_scene_edit", "paper_scene_render", "asset_greenscreen", "asset_slice_sheet"]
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
	t.append(_fn("dev_page_get", "读取整个「开发」页的实时数据：项目主要内容/范围/发布标准、画布节点与连线、想法/补充描述、参考图路径与标注、步骤清单与完成状态、七宗罪守则与守门开关、过程统计。每轮系统提示已自动注入摘要；本工具用于按需取完整结构化数据。", {}))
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
		t.append(_fn("music_get_pattern", "读取当前配乐工程：mode（standard 标准 / chip 8bit 简化）、bpm、swing、steps（16–2048，按 4 步一拍向上取整，自由长度无小节机制）、master、主效果 master_fx、多 Pattern 音型库 patterns/active_pattern、歌曲编排 playlist/play_mode 与最多 8 条轨道的完整混音/效果/音符/时值/力度。每步音符为 null 或音名（如 C4；鼓组用 kick/snare/hat/openhat/clap/tom/rim/cowbell/shaker/crash/ride/clave/woodblock/conga/zap/sub808）。另含调式锁定 key(主音 0-11，C=0)/scale(chromatic|major|minor|penta|dorian|mixolydian|blues)/scale_lock（true 时界面绘制/拖动自动吸附调内音）、循环区间 loop{enabled,start,end（自由步号，不按小节对齐）}、每轨包络宏 env{atk,rel 0-800ms, vib_depth 0-200 音分, vib_rate 0-12Hz, vib_delay 0-800ms，0 表示跟随音色预设}。", {}))
		t.append(_fn("music_set_pattern", "修改配乐工程并在对话区显示内嵌钢琴卷帘预览（用户可直接点格、拖动、长按删除）；完整工作台在顶栏「配乐」。mode=replace 全量替换；merge 按轨道 id 合并并更新 mode/bpm/swing/steps/key/scale/scale_lock/loop/master/master_fx/play_mode/playlist；clear_track 清空 track_id 轨道。pattern 结构：{mode:standard|chip, bpm:40-240, swing:0-60, steps:16–2048（4 的倍数）, key:0-11(主音，C=0), scale:chromatic|major|minor|penta|dorian|mixolydian|blues, scale_lock:bool(绘制吸附调内音), loop:{enabled,start,end}(循环区间，自由步号无小节对齐), master:0.2-1.5, master_fx:{reverb,drive,crush,comp:0-100}, play_mode:pattern|song, playlist:[pattern 索引...], active_pattern:索引, patterns:[{name,data:{轨道id:{notes,lens,vels}}}], tracks:[{id,name,instrument,chord_type,volume:0-1.5,pan:-1..1,echo:0-100,tone:0-100,mute,solo,fx:{reverb,drive,crush,chorus,comp,hp:0-100},env:{atk:0-800,rel:0-800,vib_depth:0-200(音分),vib_rate:0-12(Hz),vib_delay:0-800(ms)}(0=跟随预设),sample_path,sample_root,sample_gain,sample_loop,rows:[音名或鼓名...],notes:[每步 null/音名...],lens:[每步时值 1-8 步],vels:[每步力度 1-127]}]}。instrument 可选 pluck/bass/pad/sine/triangle/square/saw/pulse25/pulse12/bell/organ/lead/chipbass/sub/fm/brass/strings/flute/marimba/koto/noise/drumkit/sampler（sampler 用 sample_path 指向 WAV 并按 sample_root 变调）；mode=chip 的 8bit 简化工程建议只用 square/pulse25/pulse12/triangle/saw/drumkit，界面会隐藏混响/合唱/压缩/延迟/采样器；标准工程本身已包含这些 8bit 音色与降位效果；chord_type 可选 off/major/minor/maj7/min7/sus4/power/octave；pan 声像、echo 附点八分延迟、tone 低通亮度；fx 每轨效果链（混响/失真/降位/合唱/压缩/高通）；旋律轨 rows 覆盖完整 MIDI 0–127（C-1 到 G9，卷帘用 25 半音可视窗 + 音域拖动条），鼓组默认 16 件。", {"pattern": _p_obj("pattern 对象；clear_track 时可省略"), "mode": _p_string("replace / merge / clear_track，默认 replace"), "track_id": _p_string("clear_track 时的轨道 id")}, []))
		t.append(_fn("music_export_wav", "把当前配乐渲染导出为 WAV（16-bit 立体声 44100Hz 无缝循环，含混音、效果链、主效果；附带 smpl 循环块，Godot 导入选 Detect From WAV 即自动循环）。song=true 时按 Playlist 编排导出整首歌曲，否则导出当前 Pattern。默认存到 res://audio/theme.wav；覆盖已有文件需确认。", {"path": _p_string("输出 .wav 路径"), "song": _p_bool("是否按歌曲编排导出整首（默认 false 只导当前 Pattern）")}, []))
		t.append(_fn("music_export_midi", "把当前配乐导出为标准 MIDI 文件（format 1，多轨，含速度与鼓通道），可导入 DAW 或继续编辑。song=true 时导出整首歌曲编排。默认存到 res://audio/theme.mid；覆盖已有文件需确认。", {"path": _p_string("输出 .mid 路径"), "song": _p_bool("是否按歌曲编排导出整首（默认 false）")}, []))
		t.append(_fn("music_import_midi", "从项目内或已授权路径的 .mid 文件导入 MIDI，替换当前配乐工程（按通道拆分为最多 8 轨，鼓通道 10 映射到鼓组，按音域自动生成钢琴卷帘行，量化到 16 分音符）。", {"path": _p_string("要导入的 .mid / .midi 路径")}, ["path"]))
	if _on("sfx"):
		t.append(_fn("sfx_list", "列出音效库：每条的 id（代码里引用为 sfx.<id>）、标题、项目内路径、音量、音高、是否循环。", {}))
		t.append(_fn("sfx_import", "把一个音频文件登记到音效库（wav / ogg / mp3，≤30MB）。src 可为项目内 res:// 路径或经授权的项目外路径；copy=true 时复制到 res://audio/sfx/<id>.<ext>；id 留空则从文件名生成（小写字母/数字/下划线），重名自动加后缀；overwrite=true 且 id 已存在时替换该条目并另存文件名。返回最终 id 与路径。", {"src": _p_string("音频文件路径（res:// 或已授权的外部路径）"), "id": _p_string("可选音效 id，如 hit / jump / coin"), "title": _p_string("可选显示名"), "copy": _p_bool("是否复制到项目 res://audio/sfx/（默认 true）"), "overwrite": _p_bool("id 已存在时是否替换条目（默认 false）"), "tags": _p_string("可选标签"), "loop": _p_bool("是否循环")}, ["src"]))
		t.append(_fn("sfx_update", "修改音效条目的标题 / 音量（0-2）/ 音高（0.25-4）/ 是否循环 / 标签。", {"id": _p_string("音效 id（如 hit）"), "title": _p_string("标题"), "volume": {"type": "number", "description": "音量倍率 0-2"}, "pitch": {"type": "number", "description": "音高倍率 0.25-4"}, "loop": _p_bool("是否循环"), "tags": _p_string("标签")}, ["id"]))
		t.append(_fn("sfx_remove", "把音效条目从音效库移出（不删除音频文件本身）。", {"id": _p_string("音效 id")}, ["id"]))
	if _on("levels"):
		t.append(_fn("level_get", "读取快速关卡数据：不传 id 时返回关卡列表与当前关卡；传 id 返回该关卡。返回含宽度/高度/tile_size、tiles 网格及字符图、objects 实体（kind：spawn/enemy/coin/item/door/npc/checkpoint/trigger）。", {"id": _p_string("可选关卡 id")}, []))
		t.append(_fn("level_edit", "编辑快速关卡并保存到 res://.tablet_forge/levels.json（不直接改项目代码）。operations 按顺序执行，任一失败则全部回滚。支持 op：create（name,width 40,height 22,tile_size 32）、select（id）、update（id?, name?, width?, height?, tile_size?，改尺寸保留内容）、set_tile（id?, x, y, tile 0-8）、paint_rect（id?, x,y,w,h,tile）、place_object（id?, kind, x, y, name?，同格替换）、remove_object（id?, x,y 或 obj_id）、clear（id?）、remove_level（id）。tile 0 空 / 1 草 / 2 土 / 3 石 / 4 水 / 5 木 / 6 墙 / 7 路 / 8 危险。", {"operations": _p_arr("操作数组，如 [{\"op\":\"paint_rect\",\"x\":0,\"y\":18,\"w\":40,\"h\":4,\"tile\":2}]", {"type": "object"})}, ["operations"]))
		t.append(_fn("level_export", "把关卡导出为可运行原型：path 以 .tscn 结尾导出 Node2D 场景（瓦片按行合并为 Polygon2D，实体为带 kind meta 的 Marker2D）；以 .json 结尾导出关卡 JSON。默认 res://levels/<id>.tscn。覆盖已有文件需确认并会先记入回合快照。", {"id": _p_string("关卡 id，留空为当前关卡"), "path": _p_string("输出路径 .tscn 或 .json，默认 res://levels/<id>.tscn")}, []))
	if _on("nameids"):
		t.append(_fn("namespace_list", "列出统一命名空间 id：sfx.<id>（音效路径、音量、音高、循环）、level.<id>（关卡数据）、以及用户自定义 app.* / ui.* 等；可传 namespace 过滤（如 sfx / level / ui）。", {"namespace": _p_string("可选命名空间过滤")}, []))
		t.append(_fn("namespace_set", "维护自定义命名空间并生成代码脚本（res://scripts/pf_namespace.gd 与 res://scripts/pf_audio.gd）。op=set 新增/更新 id（如 ui.title → “像素勇者” 或 res:// 路径；不能使用保留的 sfx./level. 前缀）；op=remove 删除自定义 id；op=export 只重新生成脚本。默认每次都会重新生成脚本（刷新 sfx./level. 条目）。", {"op": _p_string("set / remove / export，默认 set"), "id": _p_string("命名空间 id，如 ui.title"), "value": _p_string("值或 res:// 路径"), "note": _p_string("可选备注")}, []))
	if _on("blockout3d"):
		t.append(_fn("blockout3d_get", "读取当前 3D 白盒设计（顶栏「3D」页）：返回对象列表与摘要。每个对象有 id、name、kind（box 方块 / sphere 球体 / cylinder 圆柱 / capsule 胶囊 / plane 平面 / prism 棱柱）、pos [x,y,z]、rot [x,y,z]（角度）、size [x,y,z]、color（#RRGGBB）。用于 3D 关卡 / 场景布局规划、以及导出场景前检查。", {}))
		t.append(_fn("blockout3d_edit", "编辑 3D 白盒对象并保存到 res://.tablet_forge/blockout3d.json（不直接改项目代码；用户可在顶栏「3D」页看到并继续拖动 / 改参数）。operations 按顺序执行，任一失败则全部不保存。支持 op：add（name, kind, pos, rot, size, color，可带 id）、update（id + 要改的字段）、remove（id）、clear（清空全部）、set_camera（yaw, pitch, distance, target）。坐标单位约等于米；平面 plane 只用 x/z 缩放。最多 160 个对象；导出 .tscn 用 blockout3d_export。", {"operations": _p_arr("操作数组，如 [{\"op\":\"add\",\"name\":\"地面\",\"kind\":\"box\",\"size\":[12,0.2,12]}]", {"type": "object"})}, ["operations"]))
		t.append(_fn("blockout3d_export", "把当前 3D 白盒导出为可继续在 Godot 里细化的 .tscn 场景（每个对象一个带基础材质与变换的 MeshInstance3D，根节点 Node3D）。只能写到项目内 res:// 且以 .tscn 结尾；已存在文件按“修改场景”权限策略确认。导出前会记入回合快照。", {"path": _p_string("输出 .tscn 路径，默认 res://scenes/blockout.tscn")}, []))
	if _on("paper"):
		t.append(_fn("paper_scene_get", "读取纸艺立体书场景（papercraft 风格声明式渲染）当前结构：画布/地平线、天空三段色、印刷地面与印纹、光照（方位/高度/强度）、循环帧与模式、全部纸片 P0..Pn（种类 kind、位置 x/y、宽高 w/h、深度 depth、折起 fold、摆动 sway、延迟 delay、颜色 color/accent/second/window）。只查看不渲染图像。", {}))
		t.append(_fn("paper_scene_edit", "编辑纸艺场景并保存到 res://.tablet_forge/paper_scene.json。operations 按顺序执行，任一失败全部回滚。支持 op：reset_demo；patch（顶层局部合并：name/size[宽,高]/horizon 0.4-0.8/sky{top,bottom,haze}/ground{color,print:none|dots|lines,ink,shadow}/light{azimuth 0-360, elevation 8-88, intensity 0.2-1.8}/loop{frames 1-16, fps 1-24, mode:sway|rise}）；add_piece（name, kind=card/house/tree/pine/hill/cloud/fence/tower/bush/sun, x, y(地面折痕线), w, h, depth 0-1 远到近, fold 0-1 折起程度, sway 0-1 摆动幅度, delay 0-1 相位, color, accent, second, window）；update_piece（piece 下标 + 要改字段）；remove_piece（piece）；clear_pieces；set_light（azimuth/elevation/intensity）；set_loop（frames/fps/mode）。光照方位 az=0 光从右、90 从上、180 从左，决定纸片投影方向与长度；把纸片按 depth 从小到大分层布景（远山/云 0.1-0.2，房屋树 0.3-0.5，近景 0.7-0.95）。", {"operations": _p_arr("操作数组，如 [{\"op\":\"add_piece\",\"kind\":\"house\",\"x\":210,\"y\":200,\"w\":70,\"h\":56,\"depth\":0.5,\"color\":\"#d06a52\",\"accent\":\"#8f3f31\"}]", {"type": "object"})}, ["operations"]))
		t.append(_fn("paper_scene_check", "对当前纸艺场景做无头自检（不写文件）：渲染全部循环帧并返回检查项（画面丰富度、曝光合理、明暗对比、高光不过曝、暗部不死黑、纸片主体、投影落纸、循环有动态）与指标（平均亮度/对比度/色块数/纸片数/投影覆盖率/动态像素占比）及通过结论。反复编辑后先 check 再导图。", {}))
		t.append(_fn("paper_scene_render", "渲染当前纸艺场景并可选导出 PNG 到项目内 res:// 路径：sheet=false 导出首帧单图，sheet=true 把全部循环帧拼成网格精灵表（每帧按原尺寸，最多 8 列）。不传 path 时只渲染并返回自检结果。覆盖已有文件会确认并先记入回合快照。", {"path": _p_string("输出 .png 路径（res:// 开头），留空则只渲染自检不写文件"), "sheet": _p_bool("true=导出精灵表（全部循环帧），false=只导出首帧")}, []))
	if _on("atlas"):
		t.append(_fn("asset_inspect", "素材质检（atlas 规范）：读取项目内 res:// 图片（png/jpg/webp），返回尺寸、是否带 alpha、透明占比、非透明主体包围盒与四边留白、亮度对比、量化色板与主色、左右/上下无缝平铺评分（1=完全无缝，适合图块/背景/贴图）、是否 2 的幂，以及贴边/留白不对称/非 2 的幂等提示。", {"path": _p_string("图片路径（res:// 开头），如 res://art/player.png")}, ["path"]))
		t.append(_fn("asset_greenscreen", "绿幕/纯色背景抠图（atlas greenscreen）：把纯色背景上的图抠成透明 PNG，并去掉边缘溢色（绿幕去绿边）。key 留空或 auto 时自动取四角平均色；tolerance 0.02-0.6（默认 0.18，越大抠得越狠）；输出为项目内 res:// .png，覆盖已有文件会确认并先记入回合快照。", {"src": _p_string("源图路径（res:// 开头）"), "output": _p_string("输出 PNG 路径（res:// 开头）"), "key": _p_string("背景键色 #rrggbb 或 auto（默认 auto）"), "tolerance": {"type": "number", "description": "容差 0.02-0.6，默认 0.18"}, "despill": _p_bool("是否去溢色，默认 true")}, ["src", "output"]))
		t.append(_fn("asset_slice_sheet", "把均匀网格精灵表/动画表按 cols×rows 切片导出为独立帧 PNG 到 out_dir；返回切片尺寸、文件名列表与剩余像素。默认不覆盖已有帧（overwrite=true 才覆盖并先记入回合快照）。适合 atlas 的 sprite-gen / animation2d-gen 产出的整齐网格表。", {"src": _p_string("精灵表路径（res:// 开头）"), "cols": _p_int("横向格数（≥1）"), "rows": _p_int("纵向格数（≥1）"), "out_dir": _p_string("输出目录（res://，默认 res://assets/sliced）"), "prefix": _p_string("文件名前缀，默认 frame"), "overwrite": _p_bool("已存在时覆盖，默认 false")}, ["src", "cols", "rows"]))
	if _on("skills"):
		t.append(_fn("skill_list", "列出内置 AI Skills（pixelcore 像素画、papercraft 纸艺立体书、atlas 游戏素材规范）与自定义技能（res://.tablet_forge/skills）。返回 id、简介、字数与文件数；做对应任务前先选 skill 再用 skill_read 读全文。", {"group": _p_string("可选：只列某个分组 pixelcore / papercraft / atlas / builtin / custom")}))
		t.append(_fn("skill_read", "读取指定 skill 的正文或参考文件（分页，默认每次 6000 字）。part 默认 \"skill\"（SKILL.md），读参考文件用如 part=\"references/light.md\" 或只写 \"light\"；返回 next_offset，done=false 时用同样的 id/part 与 offset=next_offset 继续读直到 done=true。", {"id": _p_string("技能 id，如 pixelcore / papercraft / sprite-gen"), "part": _p_string("文件：skill（默认）或 references/xxx.md"), "offset": _p_int("起始字符偏移，默认 0", {"minimum": 0}), "limit": _p_int("本次最多返回字符数 400-12000，默认 6000", {"minimum": 400, "maximum": 12000})}, ["id"]))
		t.append(_fn("skill_search", "在所有技能文档中按关键词搜索（不区分大小写），返回 skill id / 文件 / 行号 / 匹配行（最多 30 条）。适合只知道概念（如 cast_shadow、hinge、9-slice）想找对应规则时。", {"query": _p_string("关键词"), "id": _p_string("可选：只在某个技能里搜")}, ["query"]))
	if _on("pixel"):
		t.append(_fn("pixel_scene_get", "读取像素场景（pixelcore 风格声明式渲染）当前结构：画布尺寸、色板、环境光照（主光方位/高度/强度/颜色、环境光、填充光、雾、泛光、色板吸附、抖动）、循环帧/帧率、各层 L0/L1… 的表面 S0/S1…（形状 rect/ellipse/polygon、位置/尺寸/点集、颜色/渐变、material、form、pattern、投影、动画）及点光源。只查看结构，不渲染图像。", {}))
		t.append(_fn("pixel_scene_edit", "编辑像素场景并保存到 res://.tablet_forge/pixel_scene.json（不直接改项目代码）。operations 按顺序执行，任一失败全部回滚。支持 op：reset_demo（重置为内置示例）；set_env（environment 局部合并：sky_top/sky_bottom/ambient/ambient_strength/key{azimuth 0-360 水平方位, elevation 5-85 仰角, color, intensity}/fill{color,intensity}/haze{color,density}/bloom/snap/dither）；set_loop（frames 1-24, fps 2-24）；set_size（width 64-640, height 48-360）；set_palette（palette:[#hex...] 或 preset: sweetie/pico/gb/endesga）；set_lights（lights:[{at:[x,y],color,radius,intensity,flicker}]）；add_layer（name, depth 0-1）；remove_layer（layer）；add_surface（layer, surface:{...}）；update_surface（layer, surface, patch:{...}）；remove_surface（layer, surface）。surface 字段：shape=rect（at[x,y], size[w,h]）/ ellipse（at[cx,cy], size[rx,ry]）/ polygon（points[[x,y]...]）；color=#RRGGBB；gradient=[上,下] 可选；material=solid/matte/wood/foliage/metal/glass/water/lamp/unlit；form=flat/round/bevel；pattern=none/bricks/stripes/planks/checker/noise 及 pattern_scale/pattern_strength；cast_shadow/cast_len/cast_strength、contact、receive/gloss/emissive/light_through、anim{bob,sway,cycles,phase}。坐标单位为像素（原点左上）。", {"operations": _p_arr("操作数组，如 [{\"op\":\"add_surface\",\"layer\":3,\"surface\":{\"name\":\"箱子\",\"shape\":\"rect\",\"at\":[20,110],\"size\":[18,18],\"color\":\"#ef7d57\",\"material\":\"wood\",\"form\":\"bevel\",\"cast_shadow\":true}},{\"op\":\"set_env\",\"key\":{\"azimuth\":120,\"intensity\":1.1}}]", {"type": "object"})}, ["operations"]))
		t.append(_fn("pixel_scene_check", "对当前像素场景做无头自检（不写文件）：渲染全部循环帧并返回检查项（色板吸附、画面丰富度、曝光合理、明暗对比、高光不过曝、暗部不死黑、循环有动态）与指标（平均亮度/对比度/颜色数/动态像素占比）及通过/未通过结论。迭代画面后先用它确认是否达标。", {}))
		t.append(_fn("pixel_scene_render", "渲染当前像素场景并可选导出 PNG 到项目内 res:// 路径：sheet=false 导出首帧静态图，sheet=true 把所有循环帧拼成网格精灵表（每帧按原尺寸，最多 8 列）。不传 path 时只渲染并返回自检结果。覆盖已有文件会确认并先记入回合快照。", {"path": _p_string("输出 .png 路径（res:// 开头），留空则只渲染自检不写文件"), "sheet": _p_bool("true=导出精灵表（全部循环帧），false=只导出首帧")}, []))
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


## 改动前把目标路径记入回合增量快照；失败则拒绝改动（返回 ok=false）。
func _snapshot_before(ctx: Dictionary, abs_paths: Array) -> Dictionary:
	var sid := str(ctx.get("snapshot_id", ""))
	if sid == "":
		return {"ok": true}
	for p in abs_paths:
		var pr := str(p)
		if pr == "":
			continue
		var res: Dictionary = app.sandbox.backup_for_turn(sid, pr)
		if not bool(res.get("ok", false)):
			return {"ok": false, "error": str(res.get("error", "快照失败"))}
	return {"ok": true}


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
			{"key": "blockout3d", "name": "AI 3D 白盒编辑"},
			{"key": "sfx", "name": "AI 音效库"},
			{"key": "levels", "name": "AI 快速关卡"},
			{"key": "nameids", "name": "AI 命名空间"},
			{"key": "pixel", "name": "AI 像素场景渲染"},
			{"key": "paper", "name": "AI 纸艺场景渲染"},
			{"key": "atlas", "name": "AI 素材质检工具"},
			{"key": "skills", "name": "内置 AI Skills"},
			{"key": "shell", "name": "终端命令"}
		]


# ===========================================================================
# 分发
# ===========================================================================

func execute(name: String, args: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	var local := ctx.duplicate()
	local["tool"] = name
	if not bool(local.get("helper", false)) and app != null and app.security != null and app.security.ai_permission() == "none":
		return _err("当前 AI 权限为「无」：禁止读写任何文件与调用任何工具，仅可纯对话（可在 设置 → 权限与高危 → AI 权限 调整）")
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
	if name == "dev_page_get":
		var v = app.dev_page_view
		if v != null and v.has_method("api_dev_page_data"):
			var data: Dictionary = v.call("api_dev_page_data")
			return _ok(v.call("api_dev_page_digest"), "开发页全量数据", data)
		var d: Dictionary = app.config_store.config.get("design", {})
		return _ok("开发页未打开；当前项目内容：" + str(d), "项目内容", d)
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
		"blockout3d_get":
			if not _on("blockout3d"): return _off("blockout3d")
			return _exec_blockout3d_get()
		"blockout3d_edit":
			if not _on("blockout3d"): return _off("blockout3d")
			return _exec_blockout3d_edit(args)
		"blockout3d_export":
			if not _on("blockout3d"): return _off("blockout3d")
			return await _exec_blockout3d_export(args, local)
		"sfx_list":
			if not _on("sfx"): return _off("sfx")
			return _exec_sfx_list()
		"sfx_import":
			if not _on("sfx"): return _off("sfx")
			return await _exec_sfx_import(args, local)
		"sfx_update":
			if not _on("sfx"): return _off("sfx")
			return _exec_sfx_update(args)
		"sfx_remove":
			if not _on("sfx"): return _off("sfx")
			return _exec_sfx_remove(args)
		"level_get":
			if not _on("levels"): return _off("levels")
			return _exec_level_get(args)
		"level_edit":
			if not _on("levels"): return _off("levels")
			return _exec_level_edit(args)
		"level_export":
			if not _on("levels"): return _off("levels")
			return await _exec_level_export(args, local)
		"namespace_list":
			if not _on("nameids"): return _off("nameids")
			return _exec_namespace_list(args)
		"namespace_set":
			if not _on("nameids"): return _off("nameids")
			return _exec_namespace_set(args)
		"skill_list":
			if not _on("skills"): return _off("skills")
			return _exec_skill_list(args)
		"skill_read":
			if not _on("skills"): return _off("skills")
			return _exec_skill_read(args)
		"skill_search":
			if not _on("skills"): return _off("skills")
			return _exec_skill_search(args)
		"asset_inspect":
			if not _on("atlas"): return _off("atlas")
			return _exec_asset_inspect(args)
		"asset_greenscreen":
			if not _on("atlas"): return _off("atlas")
			return await _exec_asset_greenscreen(args, ctx)
		"asset_slice_sheet":
			if not _on("atlas"): return _off("atlas")
			return await _exec_asset_slice_sheet(args, ctx)
		"paper_scene_get":
			if not _on("paper"): return _off("paper")
			return _exec_paper_scene_get()
		"paper_scene_edit":
			if not _on("paper"): return _off("paper")
			return _exec_paper_scene_edit(args)
		"paper_scene_check":
			if not _on("paper"): return _off("paper")
			return _exec_paper_scene_check()
		"paper_scene_render":
			if not _on("paper"): return _off("paper")
			return await _exec_paper_scene_render(args, ctx)
		"pixel_scene_get":
			if not _on("pixel"): return _off("pixel")
			return _exec_pixel_scene_get()
		"pixel_scene_edit":
			if not _on("pixel"): return _off("pixel")
			return _exec_pixel_scene_edit(args)
		"pixel_scene_check":
			if not _on("pixel"): return _off("pixel")
			return _exec_pixel_scene_check()
		"pixel_scene_render":
			if not _on("pixel"): return _off("pixel")
			return await _exec_pixel_scene_render(args, ctx)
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
	var snap := _snapshot_before(ctx, [abs_path])
	if not bool(snap.get("ok", false)):
		return _err("无法记录写入前快照，已拒绝写入：" + str(snap.get("error", "")))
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
	var snap := _snapshot_before(ctx, [abs_path])
	if not bool(snap.get("ok", false)):
		return _err("无法记录删除前快照，已拒绝删除：" + str(snap.get("error", "")))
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
	var snap := _snapshot_before(ctx, [abs_path])
	if not bool(snap.get("ok", false)):
		return _err("无法记录目录快照，已拒绝创建：" + str(snap.get("error", "")))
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
	var snap := _snapshot_before(ctx, [src, dst])
	if not bool(snap.get("ok", false)):
		return _err("无法记录移动前快照，已拒绝移动：" + str(snap.get("error", "")))
	if existed:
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


func _url_host(url: String) -> String:
	var idx := url.find("://")
	if idx < 0:
		return ""
	var rest := url.substr(idx + 3)
	var hostport := rest.split("/")[0].split("?")[0].split("#")[0]
	if hostport.contains("@"):
		return ""
	var host := hostport
	if hostport.begins_with("["):
		var close_i := hostport.find("]")
		if close_i > 0:
			host = hostport.substr(1, close_i - 1)
		else:
			host = hostport
	elif hostport.contains(":"):
		host = hostport.split(":")[0]
	return host.to_lower().trim_suffix(".")


func _ipv4_private(ip: String) -> bool:
	var parts := ip.strip_edges().split(".")
	if parts.size() != 4:
		return false
	var o: Array = []
	for p in parts:
		if not p.is_valid_int():
			return false
		var n := int(p)
		if n < 0 or n > 255:
			return false
		o.append(n)
	if o[0] == 0 or o[0] == 10 or o[0] == 127:
		return true
	if o[0] == 100 and o[1] >= 64 and o[1] <= 127:
		return true
	if o[0] == 169 and o[1] == 254:
		return true
	if o[0] == 172 and o[1] >= 16 and o[1] <= 31:
		return true
	if o[0] == 192 and o[1] == 168:
		return true
	if o[0] == 198 and (o[1] == 18 or o[1] == 19):
		return true
	if o[0] >= 224:
		return true
	return false


func _ipv6_private(host: String) -> bool:
	var h := host.to_lower().strip_edges()
	var pct := h.find("%")
	if pct >= 0:
		h = h.substr(0, pct)
	if h == "::" or h == "::1" or h == "0:0:0:0:0:0:0:0" or h == "0:0:0:0:0:0:0:1":
		return true
	if h.begins_with("fe80") or h.begins_with("fc") or h.begins_with("fd") or h.begins_with("ff"):
		return true
	# IPv4-mapped / IPv4-compatible：::ffff:127.0.0.1 与 ::ffff:7f00:1 两种写法
	var fpos := h.find("ffff:")
	if fpos >= 0:
		var tail := h.substr(fpos + 5)
		if tail.contains("."):
			return _ipv4_private(tail)
		var groups := tail.split(":")
		if groups.size() >= 1 and groups[0] != "":
			var hi := groups[0].hex_to_int()
			var lo := groups[1].hex_to_int() if groups.size() > 1 and groups[1] != "" else 0
			var ip := "%d.%d.%d.%d" % [(hi >> 8) & 255, hi & 255, (lo >> 8) & 255, lo & 255]
			return _ipv4_private(ip)
	# 尾部内嵌 IPv4（如 ::127.0.0.1）
	var last_colon := h.rfind(":")
	if last_colon >= 0:
		var tail2 := h.substr(last_colon + 1)
		if tail2.contains("."):
			return _ipv4_private(tail2)
	return false


func _host_private_reason(host: String) -> String:
	var h := host.to_lower().trim_suffix(".")
	if h == "":
		return "URL 缺少主机名"
	if h == "localhost" or h.ends_with(".localhost") or h.ends_with(".local") or h.ends_with(".internal"):
		return "出于安全考虑，禁止从本机/内网地址下载：" + h
	if h.contains(":"):
		if _ipv6_private(h):
			return "出于安全考虑，禁止从内网 IPv6 地址下载：" + h
		return ""
	if h.is_valid_ip_address() or h.split(".").size() == 4:
		if _ipv4_private(h):
			return "出于安全考虑，禁止从内网地址下载：" + h
		if not h.is_valid_ip_address():
			return "主机名不是公网域名：" + h
		return ""
	if not h.contains("."):
		return "主机名不是公网域名：" + h
	# 域名解析后再查一次，拦住“公网域名指向 127.0.0.1 / 内网”的情况
	var resolved := IP.resolve_hostname(h, IP.TYPE_ANY)
	if resolved != "":
		if resolved.contains(":"):
			if _ipv6_private(resolved):
				return "域名 %s 解析到内网 IPv6 地址 %s，已禁止下载" % [h, resolved]
		elif _ipv4_private(resolved):
			return "域名 %s 解析到内网地址 %s，已禁止下载" % [h, resolved]
	return ""


func _validate_public_url(url: String) -> String:
	var u := url.strip_edges()
	if not (u.begins_with("http://") or u.begins_with("https://")):
		return "只支持 http:// 或 https:// 地址"
	var after_scheme := u.substr(u.find("://") + 3)
	if after_scheme.begins_with("/"):
		return "URL 缺少主机名"
	var hostport := after_scheme.split("/")[0].split("?")[0].split("#")[0]
	if hostport.contains("@"):
		return "URL 不允许包含用户名或密码"
	var host := _url_host(u)
	if host == "":
		return "URL 缺少主机名"
	if not bool(app.config_store.config.get("security", {}).get("deny_private_network_downloads", true)):
		return ""
	return _host_private_reason(host)


func _header_value(headers: PackedStringArray, key: String) -> String:
	var prefix := key.to_lower() + ":"
	for h in headers:
		if h.to_lower().begins_with(prefix):
			return h.substr(h.find(":") + 1).strip_edges()
	return ""


func _resolve_redirect(base_url: String, location: String) -> String:
	var loc := location.strip_edges()
	if loc == "":
		return ""
	if loc.begins_with("http://") or loc.begins_with("https://"):
		return loc
	var sc := base_url.substr(0, base_url.find("://"))
	var rest := base_url.substr(base_url.find("://") + 3)
	if loc.begins_with("//"):
		return sc + ":" + loc
	var slash := rest.find("/")
	var origin := sc + "://" + (rest if slash < 0 else rest.substr(0, slash))
	if loc.begins_with("/"):
		return origin + loc
	var no_frag := base_url.split("#")[0].split("?")[0]
	var dir := no_frag.substr(0, no_frag.rfind("/") + 1)
	if dir.length() <= sc.length() + 3:
		dir = origin + "/"
	return dir + loc


## 手动跟随重定向，每一跳都重新做公网校验（HTTPRequest 自带的自动重定向不会复检最终主机）。
func _http_fetch_checked(url: String, max_redirects: int = 5) -> Dictionary:
	var current := url.strip_edges()
	for hop in range(max_redirects + 1):
		var verr := _validate_public_url(current)
		if verr != "":
			return {"ok": false, "error": verr}
		var req := HTTPRequest.new()
		req.timeout = 60.0
		req.max_redirects = 0
		req.accept_gzip = true
		app.host.add_child(req)
		var err := req.request(current, PackedStringArray(["User-Agent: TabletForge/1.1"]), HTTPClient.METHOD_GET)
		if err != OK:
			req.queue_free()
			return {"ok": false, "error": "无法发起下载（错误码 %d）" % err}
		var res: Array = await req.request_completed
		req.queue_free()
		var result := int(res[0])
		var code := int(res[1])
		var headers: PackedStringArray = res[2]
		var body: PackedByteArray = res[3]
		var is_redirect := code in [301, 302, 303, 307, 308]
		if result == HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED or (result == HTTPRequest.RESULT_SUCCESS and is_redirect):
			var loc := _header_value(headers, "location")
			if loc == "":
				return {"ok": false, "error": "下载失败：HTTP %d 重定向缺少 Location" % code}
			if hop >= max_redirects:
				return {"ok": false, "error": "下载失败：重定向次数过多（超过 %d 次）" % max_redirects}
			var next_url := _resolve_redirect(current, loc)
			if next_url == "":
				return {"ok": false, "error": "下载失败：无法解析重定向地址"}
			var next_err := _validate_public_url(next_url)
			if next_err != "":
				return {"ok": false, "error": "重定向目标被拒绝：" + next_err}
			current = next_url
			continue
		if result != HTTPRequest.RESULT_SUCCESS:
			return {"ok": false, "error": "下载失败：%s" % app.providers._result_message(result)}
		return {"ok": true, "code": code, "headers": headers, "body": body, "url": current}
	return {"ok": false, "error": "下载失败：重定向次数过多"}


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
	# 开始下载（手动跟随重定向，逐跳复检公网地址）
	var max_mb := int(app.config_store.config.get("limits", {}).get("max_download_mb", 25))
	var dl: Dictionary = await _http_fetch_checked(url, 5)
	if not bool(dl.get("ok", false)):
		return {"ok": false, "error": str(dl.get("error", "下载失败"))}
	var code := int(dl.get("code", 0))
	if code < 200 or code >= 300:
		return {"ok": false, "error": "下载失败：HTTP %d" % code}
	var body: PackedByteArray = dl.get("body", PackedByteArray())
	if body.is_empty():
		return {"ok": false, "error": "下载内容为空"}
	if body.size() > max_mb * 1024 * 1024:
		return {"ok": false, "error": "文件超过下载上限 %d MB（可在配置 limits.max_download_mb 调大）" % max_mb}
	var final_url := str(dl.get("url", url))
	var filename := _filename_from_response(final_url, dl.get("headers", PackedStringArray()))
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
	var snap_paths: Array = [final_abs]
	if extract and final_abs.to_lower().ends_with(".zip"):
		snap_paths.append(final_abs.get_basename())
	var snap := _snapshot_before(ctx, snap_paths)
	if not bool(snap.get("ok", false)):
		return {"ok": false, "error": "无法记录下载前快照，已取消：" + str(snap.get("error", ""))}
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
	# 人类导入不依赖 AI 功能开关；直接复用下载实现，但只允许保存到项目内。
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
	var snap := _snapshot_before(ctx, [abs_path])
	if not bool(snap.get("ok", false)):
		root.free()
		return _err("无法记录场景快照，已拒绝保存：" + str(snap.get("error", "")))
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
	var snap := _snapshot_before(ctx, [abs_path])
	if not bool(snap.get("ok", false)):
		root.free()
		return _err("无法记录场景快照，已拒绝创建：" + str(snap.get("error", "")))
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
	var proj_file: String = str(app.project_root).path_join("project.godot")
	var snap := _snapshot_before(ctx, [proj_file])
	if not bool(snap.get("ok", false)):
		return _err("无法记录 project.godot 快照，已拒绝修改：" + str(snap.get("error", "")))
	ProjectSettings.set_setting(key, new_val)
	var err := ProjectSettings.save()
	if err != OK:
		return _err("写入 project.godot 失败（错误码 %d）" % err)
	app.notify_files_changed()
	app.notify_project_settings_changed()
	return _ok("已设置 %s = %s 并保存 project.godot（类型：%s）。部分设置可能需要重启编辑器生效。" % [key, Util.truncate(str(new_val), 300), type_string(typeof(new_val))], "修改项目设置 " + key)


func _exec_run_command(a: Dictionary, ctx: Dictionary) -> Dictionary:
	if OS.get_name() in ["Android", "iOS", "Web"]:
		return _err("终端命令只支持桌面编辑器（Windows / macOS / Linux）。Android / iOS 上没有 /bin/sh 或 cmd.exe，无法执行；请让用户用文件工具手动修改，或在桌面端运行。")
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
	# 终端命令可能修改任意文件：执行前把整个项目纳入本轮增量快照（受体积上限约束）。
	var sid := str(ctx.get("snapshot_id", ""))
	if sid != "":
		var full_b: Dictionary = app.sandbox.backup_project_full(sid)
		if not bool(full_b.get("ok", false)):
			return _err("无法为终端命令建立完整快照，已拒绝执行：" + str(full_b.get("error", "")))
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
	var snap := _snapshot_before(ctx, [out_abs])
	if not bool(snap.get("ok", false)):
		return _err("无法记录图片快照，已拒绝保存：" + str(snap.get("error", "")))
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
	app.data_changed.emit("image")
	var show_path := Util.abs_to_res(out_abs, app.project_root) if Util.is_inside(out_abs, app.project_root) else out_abs
	# 工具本身是完整编辑器；AI 调用后只弹“精简预览卡”，由用户点开完整工具继续改。
	app.ui_request.emit("ai_artifact", {"kind": "image", "data": {"path": show_path, "summary": "AI 已更新图片 · %d×%d" % [img.get_width(), img.get_height()]}})
	return _ok("已用图像编辑器处理并保存：%s（%d × %d，%d 步操作）。对话区已显示可编辑预览卡（用户可直接在预览里改，也可打开顶栏「画板」完整工具）；请用一两句话说明改动并邀请用户查看或继续调整。" % [out_disp, img.get_width(), img.get_height(), ops.size()], "编辑图片 " + out_disp, {"path": out_disp, "show": show_path})


# ===========================================================================
# 音乐工具
# ===========================================================================

# ---------------------------------------------------------------------------
# 3D 白盒（blockout3d_*）：设计数据在 res://.tablet_forge/blockout3d.json
# ---------------------------------------------------------------------------

func _blockout_snapshot() -> Dictionary:
	var mgr = app.blockout3d
	return {"ok": true, "objects": mgr.list_objects(), "camera": mgr.camera.duplicate(true), "count": mgr.objects.size()}


func _exec_blockout3d_get() -> Dictionary:
	if app.blockout3d == null:
		return _err("3D 白盒数据模块不可用")
	var data := _blockout_snapshot()
	data["summary"] = app.blockout3d.describe()
	var text := "白盒对象 %d 个：\n%s" % [int(data["count"]), str(data["summary"])]
	return _ok(text, "3D 白盒 %d 个对象" % int(data["count"]), {"count": data["count"], "ids": _blockout_ids()})


func _blockout_ids() -> Array:
	var ids: Array = []
	for o in app.blockout3d.list_objects():
		ids.append(str(o.get("id", "")))
	return ids


func _exec_blockout3d_edit(a: Dictionary) -> Dictionary:
	if app.blockout3d == null:
		return _err("3D 白盒数据模块不可用")
	var ops = a.get("operations", [])
	if typeof(ops) != TYPE_ARRAY:
		return _err("operations 必须是数组")
	var mgr = app.blockout3d
	var backup: Array = mgr.objects.duplicate(true)
	var backup_cam: Dictionary = mgr.camera.duplicate(true)
	var applied: Array = []
	for i in range((ops as Array).size()):
		var raw = ops[i]
		if typeof(raw) != TYPE_DICTIONARY:
			_restore_blockout(backup, backup_cam)
			return _err("operations[%d] 不是对象" % i, {"applied": applied})
		var o: Dictionary = raw
		var op := str(o.get("op", "")).to_lower()
		match op:
			"add":
				var res: Dictionary = mgr.add_object(o)
				if not bool(res.get("ok", false)):
					_restore_blockout(backup, backup_cam)
					return _err("operations[%d] add 失败：%s" % [i, str(res.get("error", ""))], {"applied": applied})
				applied.append("add " + str(res.get("id", "")))
			"update":
				var id := str(o.get("id", ""))
				if id == "":
					_restore_blockout(backup, backup_cam)
					return _err("operations[%d] update 缺少 id" % i, {"applied": applied})
				var res2: Dictionary = mgr.update_object(id, o)
				if not bool(res2.get("ok", false)):
					_restore_blockout(backup, backup_cam)
					return _err("operations[%d] update 失败：%s" % [i, str(res2.get("error", ""))], {"applied": applied})
				applied.append("update " + id)
			"remove":
				var id2 := str(o.get("id", ""))
				if not mgr.remove_object(id2):
					_restore_blockout(backup, backup_cam)
					return _err("operations[%d] remove 找不到 id：%s" % [i, id2], {"applied": applied})
				applied.append("remove " + id2)
			"clear":
				var n: int = mgr.clear_objects()
				applied.append("clear %d" % n)
			"set_camera":
				mgr.set_camera(o)
				applied.append("set_camera")
			_:
				_restore_blockout(backup, backup_cam)
				return _err("operations[%d] 不支持的 op：%s（可用 add / update / remove / clear / set_camera）" % [i, op], {"applied": applied})
	mgr.save_data()
	app.data_changed.emit("blockout3d")
	var text := "已执行 %d 个操作：%s\n当前白盒对象 %d 个（ids: %s）：\n%s" % [applied.size(), "、".join(applied), mgr.objects.size(), ", ".join(_blockout_ids()), mgr.describe()]
	return _ok(text, "3D 白盒已更新（%d 个对象）" % mgr.objects.size(), {"count": mgr.objects.size(), "ids": _blockout_ids(), "applied": applied})


func _restore_blockout(objects: Array, cam: Dictionary) -> void:
	# 原子回滚：整批操作里任何一步失败都恢复到操作前状态（含磁盘文件）。
	var mgr = app.blockout3d
	mgr.objects = objects
	mgr.camera = cam
	mgr.save_data()


func _exec_blockout3d_export(a: Dictionary, ctx: Dictionary) -> Dictionary:
	if app.blockout3d == null:
		return _err("3D 白盒数据模块不可用")
	var mgr = app.blockout3d
	if mgr.objects.is_empty():
		return _err("3D 白盒是空的：先用 blockout3d_edit 添加对象再导出")
	var res_path := str(a.get("path", "")).strip_edges()
	if res_path == "":
		return _err("请显式指定导出路径（插件不再替你决定默认位置），例如 res://scenes/level01_blockout.tscn")
	if res_path == "":
		res_path = "res://scenes/blockout.tscn"
	if not res_path.begins_with("res://") or not res_path.ends_with(".tscn"):
		return _err("导出路径必须是项目内 res:// 开头、.tscn 结尾的路径")
	if res_path.begins_with("res://.tablet_forge") or res_path.begins_with("res://addons/tablet_forge"):
		return _err("不能导出到受保护目录")
	var abs_path: String = ProjectSettings.globalize_path(res_path)
	var exists := FileAccess.file_exists(abs_path)
	var ok: bool = await app.security.require_operation("scene_edit", "3D 白盒导出场景", "导出：%s\n对象数：%d%s" % [res_path, mgr.objects.size(), "\n（文件已存在，将被覆盖）" if exists else ""], ctx, {"type": "path", "key": res_path})
	if not ok:
		return _err("用户拒绝导出 3D 白盒场景：" + res_path)
	var snap: Dictionary = _snapshot_before(ctx, [abs_path] if exists else [])
	if not bool(snap.get("ok", false)):
		return _err("导出前快照失败：" + str(snap.get("error", "")))
	var res: Dictionary = mgr.export_scene(res_path)
	if not bool(res.get("ok", false)):
		return _err("导出失败：" + str(res.get("error", "")))
	return _ok("已导出 %d 个对象到 %s，可在 Godot 文件系统里双击打开并继续细化。" % [int(res.get("nodes", 0)), res_path], "3D 白盒已导出到 " + res_path, {"path": res_path, "nodes": int(res.get("nodes", 0))})


# ---------------------------------------------------------------------------
# 音效库 / 快速关卡 / 命名空间 / 像素与纸艺场景（供 AI 工具调用）
# ---------------------------------------------------------------------------

func _exec_sfx_list() -> Dictionary:
	if app.sfx == null:
		return _err("音效库不可用")
	var items: Array = app.sfx.list_items()
	if items.is_empty():
		return _ok("音效库为空。可用 sfx_import 登记或导入音频文件。", "音效库为空", {"count": 0, "items": []})
	var lines: Array = ["共 %d 个音效（代码引用写 sfx.<id>，例如 PFAudio.play(self, \"sfx.hit\")）：" % items.size()]
	for it in items:
		lines.append("- sfx.%s ｜ %s ｜ %s ｜ vol %.2f pitch %.2f%s%s" % [str(it.get("id", "")), str(it.get("title", "")), str(it.get("path", "")), float(it.get("volume", 1.0)), float(it.get("pitch", 1.0)), " ｜ loop" if bool(it.get("loop", false)) else "", (" ｜ " + str(it.get("tags", ""))) if str(it.get("tags", "")) != "" else ""])
	return _ok("\n".join(lines), "音效库 %d 条" % items.size(), {"count": items.size(), "items": items})


func _exec_sfx_import(a: Dictionary, ctx: Dictionary) -> Dictionary:
	if app.sfx == null:
		return _err("音效库不可用")
	var raw := str(a.get("src", "")).strip_edges()
	if raw == "":
		return _err("缺少 src 音频路径")
	var auth: Dictionary = await app.security.authorize_path(raw, "read", "sfx_import", ctx)
	if not bool(auth.get("ok", false)):
		return _err("没有读取权限：" + str(auth.get("error", "")))
	var abs_src := str(auth.get("abs", ""))
	var copy := bool(a.get("copy", true))
	var opts := {"id": str(a.get("id", "")), "title": str(a.get("title", "")), "copy": copy, "overwrite": bool(a.get("overwrite", false)), "tags": str(a.get("tags", "")), "loop": bool(a.get("loop", false))}
	var res: Dictionary = app.sfx.import_file(abs_src, opts)
	if not bool(res.get("ok", false)):
		return _err("登记音效失败：" + str(res.get("error", "")))
	if bool(res.get("copied", false)):
		# 复制到项目里的新文件：记入回合快照，用户可回滚
		var dest_abs: String = ProjectSettings.globalize_path(str(res.get("path", "")))
		var snap: Dictionary = _snapshot_before(ctx, [dest_abs])
		if not bool(snap.get("ok", false)):
			app.sfx.remove_item(str(res.get("id", "")))
			DirAccess.remove_absolute(dest_abs)
			return _err("无法记录音效文件快照，已取消导入：" + str(snap.get("error", "")))
		app.notify_files_changed()
	var item: Dictionary = res.get("item", {})
	app.data_changed.emit("sfx")
	return _ok("已登记音效 sfx.%s（%s）→ %s%s。代码里用 PFAudio.play(self, \"sfx.%s\") 播放。" % [str(item.get("id", "")), str(item.get("title", "")), str(item.get("path", "")), "（已复制到项目）" if bool(res.get("copied", false)) else "", str(item.get("id", ""))], "音效 sfx.%s 已登记" % str(item.get("id", "")), {"id": str(item.get("id", "")), "path": str(item.get("path", "")), "item": item})


func _exec_sfx_update(a: Dictionary) -> Dictionary:
	if app.sfx == null:
		return _err("音效库不可用")
	var id := str(a.get("id", ""))
	if id == "":
		return _err("缺少 id")
	var patch: Dictionary = {}
	for k in ["title", "volume", "pitch", "loop", "tags"]:
		if a.has(k):
			patch[k] = a[k]
	if patch.is_empty():
		return _err("没有要修改的字段（title / volume / pitch / loop / tags）")
	var res: Dictionary = app.sfx.update_item(id, patch)
	if not bool(res.get("ok", false)):
		return _err(str(res.get("error", "更新失败")))
	var it: Dictionary = res.get("item", {})
	app.data_changed.emit("sfx")
	return _ok("已更新 sfx.%s：%s" % [str(it.get("id", "")), JSON.stringify(it)], "音效 sfx.%s 已更新" % str(it.get("id", "")), {"item": it})


func _exec_sfx_remove(a: Dictionary) -> Dictionary:
	if app.sfx == null:
		return _err("音效库不可用")
	var id := str(a.get("id", ""))
	if app.sfx.remove_item(id):
		app.data_changed.emit("sfx")
		return _ok("已从音效库移出 sfx.%s（磁盘上的音频文件保留）。" % id, "音效 sfx.%s 已移出" % id)
	return _err("音效 id 不存在：" + id)


func _level_grid_text(lv: Dictionary) -> String:
	var w := int(lv.get("width", 0))
	var h := int(lv.get("height", 0))
	var tiles: Array = lv.get("tiles", [])
	var marks := ["·", "草", "土", "石", "水", "木", "墙", "路", "危"]
	var lines: Array = []
	for y in range(h):
		var row := ""
		for x in range(w):
			row += str(marks[clampi(int(tiles[y * w + x]), 0, 8)])
		lines.append(row)
	return "\n".join(lines)


func _level_meta(lv: Dictionary) -> Dictionary:
	var out := lv.duplicate(true)
	out.erase("tiles")
	out["tiles_size"] = (lv.get("tiles", []) as Array).size()
	return out


func _exec_level_get(a: Dictionary) -> Dictionary:
	if app.levels == null:
		return _err("关卡数据不可用")
	var want := str(a.get("id", ""))
	var list: Array = app.levels.list_levels()
	if want != "":
		var lv: Dictionary = app.levels.get_level(want)
		if lv.is_empty():
			return _err("关卡不存在：" + want)
		var text := "关卡 %s（%s）：%d×%d，tile_size=%d，实体 %d 个\n图例：%s\n%s\n实体：%s" % [str(lv.get("id", "")), str(lv.get("name", "")), int(lv.get("width", 0)), int(lv.get("height", 0)), int(lv.get("tile_size", 32)), (lv.get("objects", []) as Array).size(), "· 空 / 草 土 石 水 木 墙 路 危", _level_grid_text(lv), JSON.stringify(lv.get("objects", []))]
		return _ok(text, "关卡 %s（%d×%d）" % [str(lv.get("id", "")), int(lv.get("width", 0)), int(lv.get("height", 0))], {"level": _level_meta(lv), "objects": lv.get("objects", []), "tiles": lv.get("tiles", [])})
	var cur: Dictionary = app.levels.get_level("")
	var text2 := "关卡 %d 个（当前：%s）：\n%s" % [list.size(), str(cur.get("id", "无")), JSON.stringify(list)]
	if not cur.is_empty():
		text2 += "\n当前关卡图例：· 空 / 草 土 石 水 木 墙 路 危\n" + _level_grid_text(cur) + "\n实体：" + JSON.stringify(cur.get("objects", []))
	return _ok(text2, "关卡 %d 个" % list.size(), {"levels": list, "active": _level_meta(cur) if not cur.is_empty() else {}, "tiles": cur.get("tiles", []) if not cur.is_empty() else []})


func _restore_levels(backup_levels: Array, backup_active: String) -> void:
	app.levels.levels = backup_levels
	app.levels.active_id = backup_active
	app.levels.save_data()


func _exec_level_edit(a: Dictionary) -> Dictionary:
	if app.levels == null:
		return _err("关卡数据不可用")
	var ops = a.get("operations", [])
	if typeof(ops) != TYPE_ARRAY:
		return _err("operations 必须是数组")
	var backup_levels: Array = app.levels.levels.duplicate(true)
	var backup_active: String = app.levels.active_id
	var applied: Array = []
	for i in range((ops as Array).size()):
		var raw = ops[i]
		if typeof(raw) != TYPE_DICTIONARY:
			_restore_levels(backup_levels, backup_active)
			return _err("operations[%d] 不是对象" % i, {"applied": applied})
		var o: Dictionary = raw
		var op := str(o.get("op", "")).to_lower()
		var lid := str(o.get("id", ""))
		match op:
			"create":
				var res: Dictionary = app.levels.create_level(str(o.get("name", "")), int(o.get("width", 40)), int(o.get("height", 22)), int(o.get("tile_size", 32)), true)
				if not bool(res.get("ok", false)):
					_restore_levels(backup_levels, backup_active)
					return _err("operations[%d] create 失败：%s" % [i, str(res.get("error", ""))], {"applied": applied})
				applied.append("create " + str(res.get("id", "")))
			"select":
				if not app.levels.select_level(lid):
					_restore_levels(backup_levels, backup_active)
					return _err("operations[%d] select 找不到关卡：%s" % [i, lid], {"applied": applied})
				applied.append("select " + lid)
			"update":
				var res2: Dictionary = app.levels.update_level_meta(lid, o)
				if not bool(res2.get("ok", false)):
					_restore_levels(backup_levels, backup_active)
					return _err("operations[%d] update 失败：%s" % [i, str(res2.get("error", ""))], {"applied": applied})
				applied.append("update " + (lid if lid != "" else app.levels.active_id))
			"set_tile":
				if not app.levels.set_tile(lid, int(o.get("x", -1)), int(o.get("y", -1)), int(o.get("tile", 0)), true):
					_restore_levels(backup_levels, backup_active)
					return _err("operations[%d] set_tile 失败（坐标越界或关卡不存在）" % i, {"applied": applied})
				applied.append("set_tile (%d,%d)=%d" % [int(o.get("x", -1)), int(o.get("y", -1)), int(o.get("tile", 0))])
			"paint_rect":
				if app.levels._level_ref(lid).is_empty():
					_restore_levels(backup_levels, backup_active)
					return _err("operations[%d] paint_rect 关卡不存在：%s" % [i, lid], {"applied": applied})
				var n: int = app.levels.paint_rect(lid, int(o.get("x", 0)), int(o.get("y", 0)), int(o.get("w", 1)), int(o.get("h", 1)), int(o.get("tile", 0)), true)
				applied.append("paint_rect %d 格" % n)
			"place_object":
				var res3: Dictionary = app.levels.place_object(lid, str(o.get("kind", "")), int(o.get("x", 0)), int(o.get("y", 0)), str(o.get("name", "")), true)
				if not bool(res3.get("ok", false)):
					_restore_levels(backup_levels, backup_active)
					return _err("operations[%d] place_object 失败：%s" % [i, str(res3.get("error", ""))], {"applied": applied})
				applied.append("place_object " + str(o.get("kind", "")))
			"remove_object":
				var removed := false
				if str(o.get("obj_id", "")) != "":
					removed = app.levels.remove_object_by_id(lid, str(o.get("obj_id", "")), true)
				else:
					removed = app.levels.remove_object_at(lid, int(o.get("x", -1)), int(o.get("y", -1)), true)
				if not removed:
					_restore_levels(backup_levels, backup_active)
					return _err("operations[%d] remove_object 找不到目标" % i, {"applied": applied})
				applied.append("remove_object")
			"clear":
				if not app.levels.clear_level(lid, true):
					_restore_levels(backup_levels, backup_active)
					return _err("operations[%d] clear 关卡不存在：%s" % [i, lid], {"applied": applied})
				applied.append("clear")
			"remove_level":
				if not app.levels.remove_level(lid):
					_restore_levels(backup_levels, backup_active)
					return _err("operations[%d] remove_level 找不到关卡：%s" % [i, lid], {"applied": applied})
				applied.append("remove_level " + lid)
			_:
				_restore_levels(backup_levels, backup_active)
				return _err("operations[%d] 不支持的 op：%s（可用 create/select/update/set_tile/paint_rect/place_object/remove_object/clear/remove_level）" % [i, op], {"applied": applied})
	var cur: Dictionary = app.levels.get_level("")
	app.data_changed.emit("level")
	return _ok("已执行 %d 个操作：%s\n当前关卡 %s（%d×%d），实体 %d 个。\n%s" % [applied.size(), "、".join(applied), str(cur.get("id", "")), int(cur.get("width", 0)), int(cur.get("height", 0)), (cur.get("objects", []) as Array).size(), _level_grid_text(cur)], "关卡已更新（%d 个操作）" % applied.size(), {"applied": applied, "active": _level_meta(cur) if not cur.is_empty() else {}})


func _exec_level_export(a: Dictionary, ctx: Dictionary) -> Dictionary:
	if app.levels == null:
		return _err("关卡数据不可用")
	var lid := str(a.get("id", ""))
	var lv: Dictionary = app.levels.get_level(lid)
	if lv.is_empty():
		return _err("关卡不存在：请先创建关卡或用 level_edit create")
	var actual_id := str(lv.get("id", ""))
	var path := str(a.get("path", "")).strip_edges()
	if path == "":
		path = "res://levels/%s.tscn" % actual_id
	if not path.begins_with("res://"):
		return _err("只能导出到项目内 res:// 路径")
	if path.begins_with("res://.tablet_forge") or path.begins_with("res://addons/tablet_forge"):
		return _err("不能导出到受保护目录")
	if not (path.ends_with(".tscn") or path.ends_with(".json")):
		return _err("导出路径必须是 .tscn 或 .json")
	var abs_path: String = ProjectSettings.globalize_path(path)
	var exists := FileAccess.file_exists(abs_path)
	if path.ends_with(".tscn"):
		var ok: bool = await app.security.require_operation("scene_edit", "导出快速关卡场景", "关卡：%s（%s）\n导出：%s%s" % [actual_id, str(lv.get("name", "")), path, "\n（文件已存在，将被覆盖）" if exists else ""], ctx, {"type": "path", "key": path})
		if not ok:
			return _err("用户拒绝导出关卡场景：" + path)
		var snap: Dictionary = _snapshot_before(ctx, [abs_path] if exists else [])
		if not bool(snap.get("ok", false)):
			return _err("导出前快照失败：" + str(snap.get("error", "")))
		var res: Dictionary = app.levels.export_scene(actual_id, path)
		if not bool(res.get("ok", false)):
			return _err("导出失败：" + str(res.get("error", "")))
		return _ok("已导出关卡 %s 到 %s（瓦片节点 %d 个、实体 %d 个）。可在 Godot 里打开 .tscn 继续加碰撞、脚本与玩法。" % [actual_id, path, int(res.get("tile_nodes", 0)), int(res.get("object_nodes", 0))], "关卡已导出到 " + path, {"path": path, "tile_nodes": int(res.get("tile_nodes", 0)), "object_nodes": int(res.get("object_nodes", 0))})
	var auth: Dictionary = await app.security.authorize_path(path, "write", "level_export", ctx)
	if not bool(auth.get("ok", false)):
		return _err("没有写入权限：" + str(auth.get("error", "")))
	var snap2: Dictionary = _snapshot_before(ctx, [abs_path] if exists else [])
	if not bool(snap2.get("ok", false)):
		return _err("导出前快照失败：" + str(snap2.get("error", "")))
	var res2: Dictionary = app.levels.export_json(actual_id, path)
	if not bool(res2.get("ok", false)):
		return _err("导出失败：" + str(res2.get("error", "")))
	return _ok("已导出关卡 JSON 到 %s。" % path, "关卡 JSON 已导出到 " + path, {"path": path})


func _exec_namespace_list(a: Dictionary) -> Dictionary:
	if app.namespaces == null:
		return _err("命名空间不可用")
	var filt := str(a.get("namespace", "")).strip_edges()
	var merged: Array = app.namespaces.list_merged(app.sfx.list_items(), app.levels.list_levels())
	var lines: Array = []
	for e in merged:
		var d: Dictionary = e
		if filt != "" and str(d.get("namespace", "")) != filt:
			continue
		lines.append("- %s ｜ %s ｜ %s%s" % [str(d.get("id", "")), str(d.get("value", "")), str(d.get("note", "")), " ｜ 自定义" if str(d.get("source", "")) == "custom" else ""])
	if lines.is_empty():
		return _ok("（没有匹配的命名空间条目）", "命名空间为空", {"count": 0, "entries": []})
	return _ok("命名空间条目 %d 条（可用 namespace_set export=true 重新生成 res://scripts/pf_namespace.gd 与 pf_audio.gd）：\n%s" % [lines.size(), "\n".join(lines)], "命名空间 %d 条" % lines.size(), {"count": lines.size(), "entries": merged})


func _exec_namespace_set(a: Dictionary) -> Dictionary:
	if app.namespaces == null:
		return _err("命名空间不可用")
	var op := str(a.get("op", "set")).to_lower()
	var msg := ""
	if op == "remove":
		var rid := str(a.get("id", ""))
		if not app.namespaces.remove_entry(rid):
			return _err("自定义命名空间条目不存在：" + rid)
		msg = "已删除自定义条目 " + rid
	elif op == "set":
		var res: Dictionary = app.namespaces.set_entry(str(a.get("id", "")), str(a.get("value", "")), str(a.get("note", "")))
		if not bool(res.get("ok", false)):
			return _err(str(res.get("error", "保存失败")))
		msg = "已保存 %s → %s" % [str(res.get("id", "")), str(res.get("entry", {}).get("value", ""))]
	elif op == "export":
		msg = "按要求重新生成脚本"
	else:
		return _err("不支持的 op：" + op + "（可用 set / remove / export）")
	var exp: Dictionary = app.namespaces.export_code(app.sfx.list_items(), app.levels.list_levels())
	if not bool(exp.get("ok", false)):
		return _err("保存成功，但生成脚本失败：" + str(exp.get("error", "")), {"export": exp})
	app.notify_files_changed()
	app.data_changed.emit("namespace")
	return _ok("%s；已生成 %s（共 %d 条，其中音效 %d 条）。代码里可用 PFNamespace.resolve(id) 与 PFAudio.play(self, \"sfx.xxx\")。" % [msg, "、".join(PackedStringArray(exp.get("files", []))), int(exp.get("count", 0)), int(exp.get("sfx_count", 0))], msg + "；已生成命名空间脚本", {"export": exp})


func _exec_music_get(a: Dictionary) -> Dictionary:
	var p: Dictionary = app.music.pattern
	var lines: Array = ["bpm=%d，swing=%d%%，master=%.2f，%d 步（自由长度无小节机制，每步一个 16 分音符）；每条轨道 lens 是时值（1-8 步）、vels 是力度（1-127）；chord_type 是和弦类型，pan/echo/tone 是混音。音符为 null 或音名；鼓组轨道使用 kick/snare/hat/openhat/clap/tom/rim/cowbell。" % [int(p.get("bpm", 108)), int(p.get("swing", 0)), float(p.get("master", 1.0)), int(p.get("steps", 16))]]
	var pats: Array = p.get("patterns", [])
	lines.append("Pattern 库：%d 个，当前 #%d；编排 playlist=%s，模式 %s。" % [pats.size(), int(p.get("active_pattern", 0)), str(p.get("playlist", [0])), str(p.get("play_mode", "pattern"))])
	var lp: Dictionary = p.get("loop", {})
	lines.append("调式：%s %s%s；循环区间：%s（start=%d, end=%d 步）。" % [MusicStudio.key_label(int(p.get("key", 0))), MusicStudio.scale_label(str(p.get("scale", "chromatic"))), " 锁定" if bool(p.get("scale_lock", false)) else "", "开" if bool(lp.get("enabled", false)) else "关", int(lp.get("start", 0)), int(lp.get("end", int(p.get("steps", 16))))])
	for tr in p.get("tracks", []):
		var notes: Array = tr.get("notes", [])
		var compact: Array = []
		for n in notes:
			compact.append("-" if n == null else str(n))
		var extra := ""
		if str(tr.get("instrument", "")) == "sampler":
			extra = " sample=%s root=%s" % [str(tr.get("sample_path", "")), str(tr.get("sample_root", "C4"))]
		var envx: Dictionary = tr.get("env", {})
		lines.append("- %s [%s] instrument=%s chord=%s fx=%s env=%s%s rows=%s\n  notes: %s" % [str(tr.get("id", "")), str(tr.get("name", "")), str(tr.get("instrument", "")), str(tr.get("chord_type", "off")), JSON.stringify(tr.get("fx", {})), JSON.stringify(envx), extra, ", ".join(tr.get("rows", [])), " ".join(compact)])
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
	var raw := str(a.get("path", "")).strip_edges()
	if raw == "":
		return _err("请显式指定 WAV 导出路径（不再有默认文件名），例如 res://audio/boss_theme.wav")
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
	var snap := _snapshot_before(ctx, [abs_path])
	if not bool(snap.get("ok", false)):
		return _err("无法记录音频快照，已拒绝导出：" + str(snap.get("error", "")))
	var res: Dictionary = app.music.export_wav(abs_path, as_song)
	if not bool(res.get("ok", false)):
		return _err(str(res.get("error", "导出失败")))
	app.notify_files_changed()
	return _ok("已导出 WAV：%s（%s，BPM %d，约 %.2f 秒，%d 步%s）。" % [disp, Util.format_bytes(int(res.get("size", 0))), int(res.get("bpm", 108)), float(res.get("duration_sec", 0.0)), int(res.get("steps", 16)), "，整首歌曲" if as_song else "循环"], "导出 " + disp, {"path": disp})


func _exec_music_export_midi(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var raw := str(a.get("path", "")).strip_edges()
	if raw == "":
		return _err("请显式指定 MIDI 导出路径（不再有默认文件名），例如 res://audio/boss.mid")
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
	var snap := _snapshot_before(ctx, [abs_path])
	if not bool(snap.get("ok", false)):
		return _err("无法记录 MIDI 快照，已拒绝导出：" + str(snap.get("error", "")))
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

# ===========================================================================
# 像素场景（pixel_*）：声明式层/表面/光照/循环动画 → CPU 算光 + 色板吸附 + 自检
# ===========================================================================

func _exec_pixel_scene_get() -> Dictionary:
	if app.pixel_scene == null:
		return _err("像素场景模块不可用")
	app.pixel_scene.ensure_default(false)
	return _ok("像素场景：\n%s\n\n工作流建议：先定构图与色板 → 调主光/环境光/填充光/雾/泛光 → 给突出物件加 cast_shadow 与点光源 → pixel_scene_check 自检（色板吸附/曝光/对比/动态）→ 必要时 pixel_scene_render 导出 PNG 或精灵表。" % app.pixel_scene.structure_text(), "像素场景：" + app.pixel_scene.summary_text(), {"summary": app.pixel_scene.summary_text()})


func _exec_pixel_scene_edit(a: Dictionary) -> Dictionary:
	if app.pixel_scene == null:
		return _err("像素场景模块不可用")
	var mgr = app.pixel_scene
	var ops = a.get("operations", [])
	if typeof(ops) != TYPE_ARRAY:
		return _err("operations 必须是数组")
	var backup: Dictionary = mgr.get_scene()
	var applied: Array = []
	for i in range((ops as Array).size()):
		var raw = ops[i]
		if typeof(raw) != TYPE_DICTIONARY:
			mgr.scene = backup.duplicate(true)
			mgr.save_data()
			return _err("operations[%d] 不是对象" % i, {"applied": applied})
		var o: Dictionary = raw
		var op := str(o.get("op", "")).to_lower()
		var res: Dictionary = {"ok": true}
		match op:
			"reset_demo":
				res = mgr.reset_demo()
			"set_env":
				var env_patch: Dictionary = o.duplicate(true)
				env_patch.erase("op")
				res = mgr.set_environment(env_patch)
			"set_loop":
				res = mgr.set_loop(o)
			"set_size":
				res = mgr.set_size(int(o.get("width", o.get("w", 320))), int(o.get("height", o.get("h", 180))))
			"set_palette":
				if typeof(o.get("palette")) == TYPE_ARRAY:
					res = mgr.set_palette(o["palette"])
				else:
					var pn := str(o.get("preset", "sweetie")).to_lower()
					var pidx := 0
					if pn == "pico" or pn == "pico8" or pn == "pico-8":
						pidx = 1
					elif pn == "gb" or pn == "gameboy" or pn == "game_boy":
						pidx = 2
					elif pn == "endesga" or pn == "endesga32":
						pidx = 3
					res = mgr.set_palette((PixelScene.PALETTE_PRESETS[pidx][1] as Array).duplicate())
			"set_lights":
				var sc: Dictionary = mgr.get_scene()
				sc["lights"] = o.get("lights", [])
				res = mgr.set_scene_data(sc)
			"add_layer":
				res = mgr.add_layer(str(o.get("name", "新图层")), float(o.get("depth", 0.7)))
			"remove_layer":
				res = mgr.remove_layer(int(o.get("layer", -1)))
			"add_surface":
				if typeof(o.get("surface")) != TYPE_DICTIONARY:
					res = {"ok": false, "error": "add_surface 需要 surface 对象"}
				else:
					res = mgr.add_surface(int(o.get("layer", 0)), o["surface"])
			"update_surface":
				if typeof(o.get("patch")) != TYPE_DICTIONARY:
					res = {"ok": false, "error": "update_surface 需要 patch 对象"}
				else:
					res = mgr.update_surface(int(o.get("layer", 0)), int(o.get("surface", 0)), o["patch"])
			"remove_surface":
				res = mgr.remove_surface(int(o.get("layer", 0)), int(o.get("surface", 0)))
			_:
				res = {"ok": false, "error": "不支持的 op：%s（可用 reset_demo / set_env / set_loop / set_size / set_palette / set_lights / add_layer / remove_layer / add_surface / update_surface / remove_surface）" % op}
		if not bool(res.get("ok", false)):
			mgr.scene = backup.duplicate(true)
			mgr.save_data()
			return _err("operations[%d] %s 失败：%s" % [i, op, str(res.get("error", ""))], {"applied": applied})
		applied.append(op)
	var text := "已执行 %d 个操作：%s\n当前场景：%s\n%s" % [applied.size(), "、".join(applied), mgr.summary_text(), mgr.structure_text()]
	app.data_changed.emit("pixel_scene")
	return _ok(text, "像素场景已更新：" + mgr.summary_text(), {"applied": applied, "summary": mgr.summary_text()})


func _exec_pixel_scene_check() -> Dictionary:
	if app.pixel_scene == null:
		return _err("像素场景模块不可用")
	app.pixel_scene.ensure_default(false)
	var r: Dictionary = app.pixel_scene.check_report()
	if not bool(r.get("ok", false)):
		return _err("像素场景自检失败：" + str(r.get("error", "")))
	var text := PixelScene.checks_text(r) + "\n渲染耗时 %d ms（%d×%d，%d 帧）" % [int(r.get("ms", 0)), int((r.get("size", [0, 0]) as Array)[0]), int((r.get("size", [0, 0]) as Array)[1]), int(r.get("frames", 1))]
	var ok := str(r.get("verdict", "")) == "pass"
	return _ok(text, "像素场景自检：" + ("通过" if ok else "未通过"), {"verdict": str(r.get("verdict", "")), "metrics": r.get("metrics", {}), "checks": r.get("checks", []), "failed": r.get("failed", []), "ms": int(r.get("ms", 0))})


func _exec_pixel_scene_render(a: Dictionary, ctx: Dictionary) -> Dictionary:
	if app.pixel_scene == null:
		return _err("像素场景模块不可用")
	app.pixel_scene.ensure_default(false)
	var path := str(a.get("path", "")).strip_edges()
	var sheet := bool(a.get("sheet", false))
	if path == "":
		var r: Dictionary = app.pixel_scene.check_report()
		if not bool(r.get("ok", false)):
			return _err("像素场景渲染失败：" + str(r.get("error", "")))
		var rtext := PixelScene.checks_text(r) + "\n渲染耗时 %d ms（未写文件；传 path 可导出 res:// 内 PNG）" % int(r.get("ms", 0))
		return _ok(rtext, "像素场景渲染完成（未导出文件）", {"verdict": str(r.get("verdict", "")), "metrics": r.get("metrics", {}), "checks": r.get("checks", []), "failed": r.get("failed", []), "ms": int(r.get("ms", 0))})
	if not path.begins_with("res://") or not path.to_lower().ends_with(".png"):
		return _err("导出路径必须是项目内 res:// 开头、.png 结尾的路径")
	if path.begins_with("res://.tablet_forge") or path.begins_with("res://addons/tablet_forge"):
		return _err("不能导出到受保护目录")
	var abs_path: String = ProjectSettings.globalize_path(path)
	var exists := FileAccess.file_exists(abs_path)
	var auth: Dictionary = await app.security.authorize_path(path, "write", "pixel_scene_render", ctx)
	if not bool(auth.get("ok", false)):
		return _err("没有写入权限：" + str(auth.get("error", "")))
	var snap: Dictionary = _snapshot_before(ctx, [abs_path] if exists else [])
	if not bool(snap.get("ok", false)):
		return _err("导出前快照失败：" + str(snap.get("error", "")))
	var res: Dictionary = app.pixel_scene.export_png(path, sheet)
	if not bool(res.get("ok", false)):
		return _err("导出失败：" + str(res.get("error", "")))
	var failed: Array = []
	for c in res.get("checks", []):
		if not bool(c.get("ok", false)):
			failed.append(str(c.get("name", "")))
	var chk := {"verdict": str(res.get("verdict", "")), "metrics": res.get("metrics", {}), "checks": res.get("checks", []), "failed": failed}
	var text := "已渲染并导出像素场景到 %s（%d×%d%s，%d 帧，渲染 %d ms）。\n%s" % [path, int((res.get("size", [0, 0]) as Array)[0]), int((res.get("size", [0, 0]) as Array)[1]), "，精灵表" if bool(res.get("sheet", false)) else "", int(res.get("frames", 1)), int(res.get("render_ms", 0)), PixelScene.checks_text(chk)]
	app.data_changed.emit("pixel_scene")
	return _ok(text, "像素场景已导出到 " + path, {"path": path, "sheet": bool(res.get("sheet", false)), "frames": int(res.get("frames", 1)), "verdict": str(res.get("verdict", "")), "metrics": res.get("metrics", {}), "checks": res.get("checks", [])})

# ===========================================================================
# 内置 AI Skills（skill_*）：目录 / 分段读取 / 检索
# ===========================================================================

func _exec_skill_list(a: Dictionary) -> Dictionary:
	if app.skills == null:
		return _err("技能库不可用")
	var only := str(a.get("group", "")).strip_edges().to_lower()
	var items: Array = []
	for it in app.skills.list_skills():
		if only != "" and str(it.get("group", "")) != only:
			continue
		items.append(it)
	if items.is_empty():
		return _ok("没有匹配的技能（分组：%s）。" % (only if only != "" else "全部"), "没有匹配的技能", {"skills": []})
	var lines: Array = []
	for it in items:
		var desc := str(it.get("description", "")).replace("\n", " ")
		if desc.length() > 200:
			desc = desc.substr(0, 200) + "…"
		lines.append("- %s「%s」：%s（%d 字 / %d 文件 / 分组 %s）" % [str(it["id"]), str(it["name"]), desc, int(it["chars"]), int(it["files"]), str(it["group"])])
	var text := "共 %d 个技能。做任务前先 skill_read(id=\"…\") 读全文（长文按 next_offset 翻页）。\n%s" % [items.size(), "\n".join(lines)]
	return _ok(text, "共 %d 个技能" % items.size(), {"skills": items})


func _exec_skill_read(a: Dictionary) -> Dictionary:
	if app.skills == null:
		return _err("技能库不可用")
	var sid := str(a.get("id", "")).strip_edges().to_lower()
	if sid == "":
		return _err("需要 id（先用 skill_list 查看可用技能）")
	if app.skills.get_skill(sid).is_empty():
		var ids: Array = []
		for it in app.skills.list_skills():
			ids.append(str(it["id"]))
		return _err("未知技能：%s。可用：%s" % [sid, "、".join(ids)])
	var part := str(a.get("part", "skill"))
	var off := maxi(0, int(a.get("offset", 0)))
	var lim := clampi(int(a.get("limit", 6000)), 400, 12000)
	var r: Dictionary = app.skills.read(sid, part, off, lim)
	if not bool(r.get("ok", false)):
		return _err(str(r.get("error", "读取失败")))
	var done := bool(r.get("done", false))
	var head := "[技能 %s · %s · 字符 %d-%d / 共 %d]%s\n" % [sid, str(r["part"]), int(r["offset"]), int(r["next_offset"]), int(r["total"]), "（已读完）" if done else ""]
	var tail := ""
	if not done:
		tail = "\n\n[未完：继续调用 skill_read，id=\"%s\"，part=\"%s\"，offset=%d]" % [sid, str(r["part"]), int(r["next_offset"])]
	return _ok(head + str(r["text"]) + tail, "技能 %s / %s（%d/%d 字）" % [sid, str(r["part"]), int(r["next_offset"]), int(r["total"])], {"id": sid, "part": str(r["part"]), "offset": int(r["offset"]), "next_offset": int(r["next_offset"]), "total": int(r["total"]), "done": done})


func _exec_skill_search(a: Dictionary) -> Dictionary:
	if app.skills == null:
		return _err("技能库不可用")
	var q := str(a.get("query", "")).strip_edges()
	if q == "":
		return _err("query 不能为空")
	var sid := str(a.get("id", "")).strip_edges().to_lower()
	var r: Dictionary = app.skills.search(q, sid, 30)
	if not bool(r.get("ok", false)):
		return _err(str(r.get("error", "搜索失败")))
	var matches: Array = r.get("matches", [])
	if matches.is_empty():
		return _ok("没有找到包含「%s」的内容。" % q, "无匹配", {"matches": []})
	var lines: Array = []
	for m in matches:
		lines.append("- [%s · %s:%d] %s" % [str(m["id"]), str(m["part"]), int(m["line"]), str(m["text"])])
	var text := "「%s」命中 %d 条%s：\n%s" % [q, matches.size(), "（已截断）" if bool(r.get("truncated", false)) else "", "\n".join(lines)]
	return _ok(text, "「%s」命中 %d 条" % [q, matches.size()], {"matches": matches})

# ===========================================================================
# 纸艺场景（paper_*）：声明式纸片/折痕立起/投影/循环 → CPU 渲染 + 自检
# ===========================================================================

func _exec_paper_scene_get() -> Dictionary:
	if app.paper_scene == null:
		return _err("纸艺场景模块不可用")
	app.paper_scene.ensure_default(false)
	return _ok("纸艺场景：\n%s\n\n工作流建议：先定画布/地平线与天空、地面三色 → 按 depth 从远到近铺纸片（山/云 → 房/树 → 近景）→ 调光照 azimuth/elevation/intensity 让投影方向与长度合理 → paper_scene_check 自检（丰富度/曝光/对比/投影/动态）→ paper_scene_render 导出 PNG 或精灵表。" % app.paper_scene.structure_text(), "纸艺场景：" + app.paper_scene.summary_text(), {"summary": app.paper_scene.summary_text()})


func _exec_paper_scene_edit(a: Dictionary) -> Dictionary:
	if app.paper_scene == null:
		return _err("纸艺场景模块不可用")
	var mgr = app.paper_scene
	var ops = a.get("operations", [])
	if typeof(ops) != TYPE_ARRAY:
		return _err("operations 必须是数组")
	var backup: Dictionary = mgr.get_scene()
	var applied: Array = []
	for i in range((ops as Array).size()):
		var raw = ops[i]
		if typeof(raw) != TYPE_DICTIONARY:
			mgr.scene = backup.duplicate(true)
			mgr.save_data()
			return _err("operations[%d] 不是对象" % i, {"applied": applied})
		var o: Dictionary = raw
		var op := str(o.get("op", "")).to_lower()
		var res: Dictionary = {"ok": true}
		var patch: Dictionary = o.duplicate(true)
		patch.erase("op")
		match op:
			"reset_demo":
				res = mgr.reset_demo()
			"set_light":
				res = mgr.set_light(patch)
			"set_loop":
				res = mgr.set_loop(patch)
			"patch":
				res = mgr.patch_scene(patch)
			"add_piece":
				res = mgr.add_piece(patch)
			"update_piece":
				res = mgr.update_piece(int(o.get("piece", -1)), patch)
			"remove_piece":
				res = mgr.remove_piece(int(o.get("piece", -1)))
			"clear_pieces":
				res = mgr.clear_pieces()
			_:
				res = {"ok": false, "error": "不支持的 op：%s（可用 reset_demo / patch / set_light / set_loop / add_piece / update_piece / remove_piece / clear_pieces）" % op}
		if not bool(res.get("ok", false)):
			mgr.scene = backup.duplicate(true)
			mgr.save_data()
			return _err("operations[%d] %s 失败：%s" % [i, op, str(res.get("error", ""))], {"applied": applied})
		applied.append(op)
	var text := "已执行 %d 个操作：%s\n当前场景：%s\n%s" % [applied.size(), "、".join(applied), mgr.summary_text(), mgr.structure_text()]
	app.data_changed.emit("paper_scene")
	return _ok(text, "纸艺场景已更新：" + mgr.summary_text(), {"applied": applied, "summary": mgr.summary_text()})


func _exec_paper_scene_check() -> Dictionary:
	if app.paper_scene == null:
		return _err("纸艺场景模块不可用")
	app.paper_scene.ensure_default(false)
	var r: Dictionary = app.paper_scene.check_report()
	if not bool(r.get("ok", false)):
		return _err("纸艺场景自检失败：" + str(r.get("error", "")))
	var text := PaperScene.checks_text(r) + "\n渲染耗时 %d ms（%d×%d，%d 帧）" % [int(r.get("ms", 0)), int((r.get("size", [0, 0]) as Array)[0]), int((r.get("size", [0, 0]) as Array)[1]), int(r.get("frames", 1))]
	var ok := str(r.get("verdict", "")) == "pass"
	return _ok(text, "纸艺场景自检：" + ("通过" if ok else "未通过"), {"verdict": str(r.get("verdict", "")), "metrics": r.get("metrics", {}), "checks": r.get("checks", []), "failed": r.get("failed", []), "ms": int(r.get("ms", 0))})


func _exec_paper_scene_render(a: Dictionary, ctx: Dictionary) -> Dictionary:
	if app.paper_scene == null:
		return _err("纸艺场景模块不可用")
	app.paper_scene.ensure_default(false)
	var path := str(a.get("path", "")).strip_edges()
	var sheet := bool(a.get("sheet", false))
	if path == "":
		var r: Dictionary = app.paper_scene.check_report()
		if not bool(r.get("ok", false)):
			return _err("纸艺场景渲染失败：" + str(r.get("error", "")))
		var rtext := PaperScene.checks_text(r) + "\n渲染耗时 %d ms（未写文件；传 path 可导出 res:// 内 PNG）" % int(r.get("ms", 0))
		return _ok(rtext, "纸艺场景渲染完成（未导出文件）", {"verdict": str(r.get("verdict", "")), "metrics": r.get("metrics", {}), "checks": r.get("checks", []), "failed": r.get("failed", []), "ms": int(r.get("ms", 0))})
	if not path.begins_with("res://") or not path.to_lower().ends_with(".png"):
		return _err("导出路径必须是项目内 res:// 开头、.png 结尾的路径")
	if path.begins_with("res://.tablet_forge") or path.begins_with("res://addons/tablet_forge"):
		return _err("不能导出到受保护目录")
	var abs_path: String = ProjectSettings.globalize_path(path)
	var exists := FileAccess.file_exists(abs_path)
	var auth: Dictionary = await app.security.authorize_path(path, "write", "paper_scene_render", ctx)
	if not bool(auth.get("ok", false)):
		return _err("没有写入权限：" + str(auth.get("error", "")))
	var snap: Dictionary = _snapshot_before(ctx, [abs_path] if exists else [])
	if not bool(snap.get("ok", false)):
		return _err("导出前快照失败：" + str(snap.get("error", "")))
	var res: Dictionary = app.paper_scene.export_png(path, sheet)
	if not bool(res.get("ok", false)):
		return _err("导出失败：" + str(res.get("error", "")))
	var failed: Array = []
	for c in res.get("checks", []):
		if not bool(c.get("ok", false)):
			failed.append(str(c.get("name", "")))
	var chk := {"verdict": str(res.get("verdict", "")), "metrics": res.get("metrics", {}), "checks": res.get("checks", []), "failed": failed}
	var text := "已渲染并导出纸艺场景到 %s（%d×%d%s，%d 帧，渲染 %d ms）。\n%s" % [path, int((res.get("size", [0, 0]) as Array)[0]), int((res.get("size", [0, 0]) as Array)[1]), "，精灵表" if bool(res.get("sheet", false)) else "", int(res.get("frames", 1)), int(res.get("render_ms", 0)), PaperScene.checks_text(chk)]
	app.data_changed.emit("paper_scene")
	return _ok(text, "纸艺场景已导出到 " + path, {"path": path, "sheet": bool(res.get("sheet", false)), "frames": int(res.get("frames", 1)), "verdict": str(res.get("verdict", "")), "metrics": res.get("metrics", {}), "checks": res.get("checks", [])})

# ===========================================================================
# 素材质检与后处理（asset_*）：atlas 规范落地工具
# ===========================================================================

func _exec_asset_inspect(a: Dictionary) -> Dictionary:
	var p := str(a.get("path", "")).strip_edges()
	if p == "":
		return _err("需要 path")
	if not p.begins_with("res://"):
		return _err("只支持项目内 res:// 图片路径")
	var r: Dictionary = AssetToolkit.inspect(p)
	if not bool(r.get("ok", false)):
		return _err("素材质检失败：" + str(r.get("error", "")))
	var text := AssetToolkit.inspect_text(r)
	var summary := "%s：%d×%d，透明 %.1f%%，无缝 左右%.2f/上下%.2f" % [p, int(r.get("width", 0)), int(r.get("height", 0)), float(r.get("transparent_ratio", 0.0)) * 100.0, float((r.get("seamless", {}) as Dictionary).get("left_right", 0.0)), float((r.get("seamless", {}) as Dictionary).get("top_bottom", 0.0))]
	return _ok(text, summary, {"report": r, "notes": r.get("notes", [])})


func _exec_asset_greenscreen(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var src := str(a.get("src", "")).strip_edges()
	var out_path := str(a.get("output", "")).strip_edges()
	if src == "" or out_path == "":
		return _err("需要 src 与 output")
	if not src.begins_with("res://"):
		return _err("src 必须是项目内 res:// 图片")
	if not out_path.begins_with("res://") or not out_path.to_lower().ends_with(".png"):
		return _err("output 必须是项目内 res:// 开头、.png 结尾的路径")
	if out_path.begins_with("res://.tablet_forge") or out_path.begins_with("res://addons/tablet_forge"):
		return _err("不能写入受保护目录")
	if not FileAccess.file_exists(ProjectSettings.globalize_path(src)):
		return _err("源图不存在：" + src)
	var key := str(a.get("key", "auto")).strip_edges()
	var tol := clampf(float(a.get("tolerance", 0.18)), 0.02, 0.6)
	var despill := bool(a.get("despill", true))
	var abs_out: String = ProjectSettings.globalize_path(out_path)
	var exists := FileAccess.file_exists(abs_out)
	var auth: Dictionary = await app.security.authorize_path(out_path, "write", "asset_greenscreen", ctx)
	if not bool(auth.get("ok", false)):
		return _err("没有写入权限：" + str(auth.get("error", "")))
	var snap: Dictionary = _snapshot_before(ctx, [abs_out] if exists else [])
	if not bool(snap.get("ok", false)):
		return _err("写入前快照失败：" + str(snap.get("error", "")))
	var r: Dictionary = AssetToolkit.greenscreen(src, out_path, key, tol, despill)
	if not bool(r.get("ok", false)):
		return _err("抠图失败：" + str(r.get("error", "")))
	app.notify_files_changed()
	var text := "已抠图并保存到 %s：键色 %s（%s），容差 %.2f；去掉 %d 像素（%.1f%%），保留 %d 像素，去溢色 %d 像素" % [
		out_path, str(r.get("key", "")), str(r.get("key_source", "")), tol, int(r.get("removed_pixels", 0)), float(r.get("removed_ratio", 0.0)) * 100.0, int(r.get("kept_pixels", 0)), int(r.get("despilled_pixels", 0))]
	return _ok(text, "已抠图到 " + out_path, {"path": out_path, "report": r})


func _exec_asset_slice_sheet(a: Dictionary, ctx: Dictionary) -> Dictionary:
	var src := str(a.get("src", "")).strip_edges()
	var cols := int(a.get("cols", 0))
	var rows := int(a.get("rows", 0))
	var out_dir := str(a.get("out_dir", "")).strip_edges()
	if out_dir == "":
		return _err("请显式指定切片输出目录，例如 res://assets/sliced/player/")
	var prefix := str(a.get("prefix", "frame")).strip_edges()
	var overwrite := bool(a.get("overwrite", false))
	if src == "" or cols < 1 or rows < 1:
		return _err("需要 src、cols≥1、rows≥1")
	if not src.begins_with("res://"):
		return _err("src 必须是项目内 res:// 图片")
	if not out_dir.begins_with("res://"):
		return _err("out_dir 必须是项目内 res:// 目录")
	if out_dir.begins_with("res://.tablet_forge") or out_dir.begins_with("res://addons/tablet_forge"):
		return _err("不能写入受保护目录")
	if not FileAccess.file_exists(ProjectSettings.globalize_path(src)):
		return _err("源图不存在：" + src)
	if prefix == "":
		prefix = "frame"
	var clean_out := out_dir
	while clean_out.ends_with("/"):
		clean_out = clean_out.substr(0, clean_out.length() - 1)
	var auth: Dictionary = await app.security.authorize_path(clean_out, "write", "asset_slice_sheet", ctx)
	if not bool(auth.get("ok", false)):
		return _err("没有写入权限：" + str(auth.get("error", "")))
	var abs_exist: Array = []
	var total := cols * rows
	for i in range(total):
		var fp := "%s/%s_%02d.png" % [clean_out, prefix, i]
		var ap: String = ProjectSettings.globalize_path(fp)
		if FileAccess.file_exists(ap):
			abs_exist.append(ap)
	if not abs_exist.is_empty() and not overwrite:
		return _err("目标已存在 %d 个文件（如 %s）；确认覆盖请传 overwrite=true，或换 prefix/out_dir" % [abs_exist.size(), str(abs_exist[0])], {"existing": abs_exist.size()})
	if not abs_exist.is_empty():
		var snap: Dictionary = _snapshot_before(ctx, abs_exist)
		if not bool(snap.get("ok", false)):
			return _err("写入前快照失败：" + str(snap.get("error", "")))
	var r: Dictionary = AssetToolkit.slice_sheet(src, cols, rows, clean_out, prefix, overwrite)
	if not bool(r.get("ok", false)):
		return _err("切片失败：" + str(r.get("error", "")), {"partial": r.get("files", [])})
	app.notify_files_changed()
	var files: Array = r.get("files", [])
	var text := "已把 %s 切成 %d 帧（%d×%d 网格，每帧 %d×%d）到 %s：%s%s" % [src, int(r.get("count", 0)), cols, rows, int(r.get("cell_w", 0)), int(r.get("cell_h", 0)), clean_out, "、".join(files.slice(0, 4)), "…" if files.size() > 4 else ""]
	return _ok(text, "已切片 %d 帧到 %s" % [int(r.get("count", 0)), clean_out], {"files": files, "cell_w": int(r.get("cell_w", 0)), "cell_h": int(r.get("cell_h", 0)), "out_dir": clean_out})

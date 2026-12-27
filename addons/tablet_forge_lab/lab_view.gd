# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 顶栏主屏幕「开发」v3：所有页面默认空白，不预置示例节点。
##   编辑 = 一张空白画布 + 弹出工具栏（箭头 / 创建条目 / 想法 / 更多），不要满屏表单框：
##     箭头：点一下目标选中，按住拖动；点第一个目标再点第二个目标即连成箭头。
##     创建条目：点一下画布建框，再点一下框弹出输入框打字。
##     想法：一个记事本（TextEdit），随手记，内容进补充描述供 AI 参考。
##   参考图 / 标注 / 项目规格收在「更多」抽屉；AI 对话、统计保留为独立栏。
## 数据仍保存在项目 .tablet_forge/lab.json（annotations / steps / rules_done / nodes / edges / stats / ai_msgs / desc）。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const LabCanvas = preload("res://addons/tablet_forge_lab/lab_canvas.gd")
const LabFlow = preload("res://addons/tablet_forge_lab/lab_flow.gd")

signal notify(text: String)
signal fullscreen_requested(on: bool)

## 固定主页「项目」就是节点画布（原「画布」改名），保存/重载统一放在页面最下端。
const DEV_TABS := [["default", "项目"], ["ai", "AI"], ["stats", "统计"]]
# v3：所有页面默认空白，不再预置示例节点。
const SAMPLE_NODES := []
const SAMPLE_EDGES := []
const STAT_DEFAULTS := {"req_add": 0, "edits": 0, "auditions": 0, "feedback": 0, "exports": 0}
const CHAT_GREETING := "这里是开发助手。我可以把草图拆成节点、帮你排开发顺序，或者按「七宗罪」提醒范围风险。"
const AI_CHAT_SYSTEM := """你是像素游戏的开发顾问，熟悉《游戏开发的七宗罪》的范围守门原则：先做丑陋但可玩的原型；一次只做一个引擎/技术栈；先定可发布标准再决定打磨什么；新点子先写进「以后再说」；每加一个功能前先问它是否直接服务核心循环。
用简洁的中文回答，先给能直接动手的步骤；不要输出 JSON，不要用 Markdown 代码块。
回答要结合用户当前方案（节点图、参考图标注、项目规格）。如果用户想加的功能不直接服务核心循环，先按七宗罪提醒范围风险，并建议写进「以后再说」。"""

const SPEC_FIELDS := [
	["resolution", "分辨率", "如 320×180 / 480×270"],
	["tile_size", "Tile 尺寸", "16 / 32 px"],
	["core_loop", "核心循环", "如：探索→战斗→拾取→升级"],
	["style", "像素规格", "色板、缩放、对齐约定"]
]

## 「项目」主标签：定义项目主要内容 / 范围 / 发布标准（保存到 config.design，AI 每轮读取）。
const SCOPE_FIELDS := [
	["project_name", "项目名称", "留空则使用 project.godot 里的项目名", false],
	["genre", "类型 / 题材", "如：像素动作冒险 / 平台跳跃 / 肉鸽 / 解谜 / 经营", false],
	["perspective", "视角 / 维度", "2D 俯视角 / 2D 横版 / 3D 越肩 / 3D 俯视 …", false],
	["platform", "目标平台", "PC + Android 平板 / 手机（触屏） / 手柄 …", false],
	["players", "人数", "单人 / 本地双人 / 联机（联机请写进必须包含与里程碑）", false],
	["core_loop", "核心循环（一句话）", "如：探索 → 战斗 → 拾取 → 成长 → 结算", false],
	["main_content", "主要内容（这一版做什么）", "这一版要做进去的内容", true],
	["must_have", "必须包含（发布底线）", "缺了就不算做完的关键手感、系统、界面、音效与内容。", true],
	["non_goals", "以后再说（明确不做）", "明确不做的（联机 / 成就 …）", true],
	["release_standard", "发布标准（怎么算做完）", "怎么算做完", true],
	["milestones", "里程碑顺序", "如：1) 原型 2) 核心循环 3) 美术配乐 4) 发布检查", true],
	["resolution", "像素分辨率", "如 320×180 / 480×270", false],
	["tile_size", "Tile 尺寸", "16 / 32 px", false],
	["style", "像素规格 / 美术约定", "色板数量、整数倍最近邻缩放、对齐像素网格、字体约定", false]
]

const AI_SYSTEM := """你是像素游戏的开发顾问，熟悉《游戏开发的七宗罪》的范围守门原则：先做丑陋但可玩的原型；一次只做一个引擎/技术栈；先定可发布标准再决定打磨什么；新点子先写进「以后再说」；每加一个功能前先问它是否直接服务核心循环。
你会看到一张参考图（可能是手绘草图、竞品截图、纸面笔记照片）和用户的文字描述。
只输出一个 JSON 对象，不要 Markdown 代码块，不要多余解释。
JSON 结构：
{"summary":"一句话概括：先做什么可玩原型","annotations":[{"x":0.12,"y":0.34,"label":"短标签（≤8字）","note":"这里是什么 / 开发上要注意什么（≤40字）"}],"steps":[{"title":"步骤标题（≤14字）","detail":"怎么落地 + 验收标准（≤40字）"}]}
要求：x、y 是标注点在图片上的归一化坐标（左上 0,0，右下 1,1）；annotations 给 2–6 个关键位置；steps 给 3–7 步，按开发顺序排列，能直接动手做。
如果用户要求是「整理流程」，只返回 {"summary":"...","steps":[...]}：结合已有标注与步骤，合并重复、按依赖排序，不要凭空加无关功能。"""

var app
var canvas
var fs_btn: Button
var is_fullscreen: bool = false
var status_lbl: Label
var img_hint: Label
var path_edit: LineEdit
var add_pin_btn: Button
var ai_btn: Button
var flow_btn: Button
var desc_edit: TextEdit
var ann_editor: VBoxContainer
var ann_label_edit: LineEdit
var ann_note_edit: LineEdit
var ann_list: VBoxContainer
var ann_empty_lbl: Label
var steps_box: VBoxContainer
var steps_progress: Label
var steps_hint: Label
var spec_box: VBoxContainer
var spec_toggle_btn: Button
var spec_edits: Dictionary = {}
var scope_edits: Dictionary = {}
var scope_status: Label
var rules_box: HFlowContainer
var rule_chips: Dictionary = {}
var guard_check: CheckBox

# ---------------- 数据 ----------------
var image_path: String = ""
var image_abs: String = ""
var texture: Texture2D = null
var annotations: Array = []
var steps: Array = []
var summary: String = ""
var rules_done: Dictionary = {}
var desc_text: String = ""
var nodes: Array = []
var edges: Array = []
var stats: Dictionary = {}
var ai_msgs: Array = []

# ---------------- 状态 ----------------
var _sel_ann: int = -1
var _add_mode: bool = false
var _busy: bool = false
var _chat_busy: bool = false
var _building: bool = false
var _pending_ai: String = ""
var _spec_open: bool = false
var _step_edits: Array = []
var _ann_row_labels: Array = []
var _ann_row_btns: Array = []
var _folder_pending: bool = false
# v2
var _dev_tab: String = "default"
var _with_form: bool = true
var _blank: bool = false
var _sel_node: String = ""
var _link_from: String = ""
var _edit_tool: String = "arrow"
var _next_node: int = 4
var _exported: bool = false
var _nodes_auto: bool = true
var _more_open: bool = false

# v2 UI
var _tab_btns: Dictionary = {}
var _tab_panels: Dictionary = {}
var _form_on_btn: Button
var _form_off_btn: Button
var _flow_default
var _flow_edit
var _empty_default: Control
var _quick_panel: Control
var _blank_hint: Label
var _edit_toolbar: PanelContainer	# 现在指向右侧边栏容器（上边栏那条已搬走）
var _rail_panel: PanelContainer
var _rail_col: VBoxContainer
var _rail_scroll: ScrollContainer
const RAIL_W_DESIGN := 132.0	# 右侧边栏宽度（设计值，交给 UIKit 缩放）
var _tool_btns: Dictionary = {}
var _node_editor: PanelContainer
var _node_title_edit: LineEdit
var _node_sub_edit: LineEdit
var _node_del_btn: Button
var _node_ok_btn: Button
var _node_close_btn: Button
var _node_link_btn: Button
var _node_child_btn: Button
var _node_move_btn: Button
var _canvas_wrap: Control
var _confirm_panel: PanelContainer
var _confirm_label: Label
var _confirm_id: String = ""
# v3：弹出工具栏 + 想法记事本 + 节点输入浮条
var _idea_notepad: TextEdit
var _idea_panel: PanelContainer
var _node_input: LineEdit
var _node_input_panel: PanelContainer
var _node_input_id: String = ""
var _rail_stats_btn: Button

var _rail_edit_btn: Button
var _img_count_lbl: Label
var _thumb_tex: TextureRect
var _thumb_lbl: Label
var _more_overlay: PanelContainer
var _more_toggle_btn: Button
var _chat_scroll: ScrollContainer
var _chat_box: VBoxContainer
var _chat_empty: Label
var _chat_input: TextEdit
var _chat_send: Button
var _chat_hint: Label
var _stats_form: VBoxContainer
var _stats_none: Control
var _stat_vals: Dictionary = {}
var _stat_bars: Dictionary = {}
var _stat_marks: Dictionary = {}
var _cnt_vals: Dictionary = {}
var _stats_steps_panel: PanelContainer
var _stats_rules_panel: PanelContainer
var _scope_sheet: PanelContainer

var img_dialog: FileDialog
var plan_dialog: FileDialog
var ai_confirm: ConfirmationDialog


func build(p_app) -> void:
	app = p_app
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)

	# ---------------- 顶栏：标题 + 四栏 tabs + 有表单/无表单 + 全屏 ----------------
	var top := UIKit.flow(6, 4)
	top.add_child(UIKit.label("开发", 16, UIKit.TEXT))
	var tabs_box := HBoxContainer.new()
	tabs_box.add_theme_constant_override("separation", 2)
	for tb in DEV_TABS:
		var key := str(tb[0])
		var b := UIKit.button(str(tb[1]), "tab")
		b.custom_minimum_size = Vector2(64, 42)
		b.pressed.connect(_on_tab_pressed.bind(key))
		tabs_box.add_child(b)
		_tab_btns[key] = b
	top.add_child(tabs_box)
	# 旧的「有表单 / 无表单」分段已移除，画布即编辑画布。
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	status_lbl = UIKit.label("", 11, UIKit.FAINT, true)
	status_lbl.custom_minimum_size = Vector2(120, 0)
	status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_lbl.clip_text = true
	top.add_child(status_lbl)
	fs_btn = UIKit.button("全屏", "secondary", true)
	fs_btn.custom_minimum_size = Vector2(52, 42)
	fs_btn.tooltip_text = "全屏（Esc 退出）"
	fs_btn.pressed.connect(func(): fullscreen_requested.emit(not is_fullscreen))
	top.add_child(fs_btn)
	add_child(top)
	add_child(UIKit.hline())

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	add_child(body)

	_build_tab_default(body)
	_build_tab_edit(_tab_panels["default"])
	_build_scope_sheet(_tab_panels["default"])
	_build_tab_ai(body)
	_build_tab_stats(body)

	# ---------------- 对话框 ----------------
	img_dialog = FileDialog.new()
	img_dialog.title = "选择参考图 / 拍照"
	img_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	img_dialog.access = FileDialog.ACCESS_FILESYSTEM
	img_dialog.use_native_dialog = true
	img_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.bmp ; 图片"])
	img_dialog.file_selected.connect(_on_image_file_selected)
	add_child(img_dialog)

	plan_dialog = FileDialog.new()
	plan_dialog.title = "打开一个开发计划（lab.json）"
	plan_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	plan_dialog.access = FileDialog.ACCESS_FILESYSTEM
	plan_dialog.use_native_dialog = true
	plan_dialog.filters = PackedStringArray(["*.json ; 开发计划 lab.json"])
	plan_dialog.file_selected.connect(_on_plan_file_selected)
	add_child(plan_dialog)

	ai_confirm = ConfirmationDialog.new()
	ai_confirm.title = "AI 覆盖确认"
	ai_confirm.ok_button_text = "覆盖并继续"
	ai_confirm.cancel_button_text = "取消"
	ai_confirm.confirmed.connect(_on_ai_confirmed)
	ai_confirm.canceled.connect(func(): _pending_ai = "")
	add_child(ai_confirm)

	_load_data()
	_load_spec()
	_build_rules()
	_refresh_image_ui()
	_build_ann_list()
	_build_steps()
	_refresh_all()
	UIKit.auto_scale(self)
	UIKit.apply_tree(self)
	UIKit.refresh_font(self)
	if app != null:
		if not app.ui_scale_changed.is_connected(_on_ui_scale_changed):
			app.ui_scale_changed.connect(_on_ui_scale_changed)
		if not app.ui_font_changed.is_connected(_on_ui_font_changed):
			app.ui_font_changed.connect(_on_ui_font_changed)


# ===========================================================================
# 项目内容抽屉：挂在主页「项目」之上，保存 / 重新载入统一放在表单最下端
# ===========================================================================

func _build_scope_sheet(wrap: Control) -> void:
	_scope_sheet = PanelContainer.new()
	_scope_sheet.add_theme_stylebox_override("panel", UIKit.style(Color("#0D0F13"), 12, UIKit.BORDER, 1, Vector4(12, 10, 12, 10)))
	_scope_sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scope_sheet.offset_left = 10.0
	_scope_sheet.offset_right = -10.0
	_scope_sheet.offset_top = 10.0
	_scope_sheet.offset_bottom = -10.0
	_scope_sheet.visible = false
	wrap.add_child(_scope_sheet)
	var sv := UIKit.vbox(8)
	_scope_sheet.add_child(sv)
	var shead := UIKit.hbox(8)
	shead.add_child(UIKit.label("项目内容（AI 每轮读取整个开发页）", 16, UIKit.TEXT))
	var sp_s := Control.new()
	sp_s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shead.add_child(sp_s)
	var close_btn := UIKit.button("返回画布", "secondary", true)
	close_btn.custom_minimum_size = Vector2(0, 40)
	close_btn.pressed.connect(func(): _toggle_scope_sheet(false))
	shead.add_child(close_btn)
	sv.add_child(shead)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sv.add_child(scroll)
	var content_v := UIKit.vbox(10)
	content_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content_v)

	var form_card := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER_SOFT, 1, Vector4(14, 12, 14, 12))
	var fv := UIKit.vbox(10)
	form_card.add_child(fv)
	content_v.add_child(form_card)
	for f in SCOPE_FIELDS:
		var key := str(f[0])
		var multi := bool(f[3])
		var col := UIKit.vbox(3)
		var lbl := UIKit.label(str(f[1]), 12, UIKit.TEXT2)
		col.add_child(lbl)
		if multi:
			var te := TextEdit.new()
			te.placeholder_text = str(f[2])
			te.custom_minimum_size = Vector2(0, 64)
			te.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			te.add_theme_font_size_override("font_size", 13)
			UIKit.hook_virtual_keyboard(te)
			col.add_child(te)
			scope_edits[key] = te
		else:
			var le := UIKit.line_edit(str(f[2]))
			le.max_length = 220
			le.custom_minimum_size = Vector2(0, 40)
			le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			col.add_child(le)
			scope_edits[key] = le
		fv.add_child(col)

	# 保存与重载留在表单最下端，不在页面顶部贴大按钮
	var foot_card := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(14, 12, 14, 12))
	var foot_v := UIKit.vbox(8)
	foot_card.add_child(foot_v)
	var hbtns := UIKit.flow(8, 6)
	var save_btn := UIKit.button("保存项目内容", "primary", true)
	save_btn.custom_minimum_size = Vector2(0, 44)
	save_btn.pressed.connect(_save_spec)
	hbtns.add_child(save_btn)
	var reload_btn := UIKit.button("重新载入", "secondary", true)
	reload_btn.custom_minimum_size = Vector2(0, 44)
	reload_btn.pressed.connect(func():
		_load_spec()
		if scope_status != null and is_instance_valid(scope_status):
			scope_status.text = "已从配置重新载入。"
	)
	hbtns.add_child(reload_btn)
	foot_v.add_child(hbtns)
	scope_status = UIKit.label("", 11, UIKit.FAINT, true)
	foot_v.add_child(scope_status)
	content_v.add_child(foot_card)


func _toggle_scope_sheet(on: bool = true) -> void:
	if _scope_sheet == null or not is_instance_valid(_scope_sheet):
		return
	_scope_sheet.visible = on
	if on:
		_load_spec()
		if _idea_panel != null and is_instance_valid(_idea_panel):
			_idea_panel.visible = false
		_set_more_open(false)


func _scope_context() -> String:
	var d: Dictionary = app.config_store.config.get("design", {}) if app != null else {}
	return "项目：%s；类型 %s；视角 %s；平台 %s；人数 %s；核心循环 %s；主要内容 %s；必须包含 %s；以后再说 %s；发布标准 %s；里程碑 %s；分辨率 %s；Tile %s；像素规格 %s" % [
		str(d.get("project_name", "")) if str(d.get("project_name", "")) != "" else str(ProjectSettings.get_setting("application/config/name", "")),
		str(d.get("genre", "")), str(d.get("perspective", "")), str(d.get("platform", "")), str(d.get("players", "")),
		str(d.get("core_loop", "")), str(d.get("main_content", "")), str(d.get("must_have", "")), str(d.get("non_goals", "")),
		str(d.get("release_standard", "")), str(d.get("milestones", "")), str(d.get("resolution", "")), str(d.get("tile_size", "")), str(d.get("style", ""))
	]


# ===========================================================================
# 栏 1：默认（有表单 = 节点图 + 侧栏 + 参考图；无表单 = 无计划空态）
# ===========================================================================

func _build_tab_default(body: VBoxContainer) -> void:
	var wrap := Control.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrap.custom_minimum_size = Vector2(0, 360)
	body.add_child(wrap)
	_tab_panels["default"] = wrap
	_canvas_wrap = wrap

	_flow_default = LabFlow.new()
	wrap.add_child(_flow_default)
	_flow_default.anchor_left = 0.0
	_flow_default.anchor_top = 0.0
	_flow_default.anchor_right = 1.0
	_flow_default.anchor_bottom = 1.0
	_flow_default.offset_left = 0.0
	_flow_default.offset_top = 0.0
	_flow_default.offset_right = -RAIL_W_DESIGN
	_flow_default.offset_bottom = 0.0
	_flow_default.node_clicked.connect(_on_flow_node_clicked)
	_flow_default.node_moved.connect(_on_flow_node_moved)
	_flow_default.blank_clicked.connect(_on_flow_blank_clicked)
	_flow_default.node_linked.connect(_on_flow_node_linked)
	_flow_default.node_created.connect(_on_flow_node_created)
	_flow_default.node_dblclick.connect(_on_flow_node_dblclick)
	_flow_default.link_from_changed.connect(func(fid: String): _link_from = fid)
	_flow_default.node_long_pressed.connect(_on_flow_node_long_pressed)
	_flow_default.blank_long_pressed.connect(_on_flow_blank_long_pressed)

	# 右侧边栏 LabRail：原本挤在上边栏下面那条工具条搬进来了，和 统计 / 修改 / 图N次 合成一条
	_rail_panel = PanelContainer.new()
	_rail_panel.name = "LabRail"
	_rail_panel.add_theme_stylebox_override("panel", UIKit.style(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(10, 10, 10, 10)))
	_rail_panel.anchor_left = 1.0
	_rail_panel.anchor_right = 1.0
	_rail_panel.anchor_top = 0.0
	_rail_panel.anchor_bottom = 1.0
	_rail_panel.offset_left = -RAIL_W_DESIGN
	_rail_panel.offset_right = -10.0
	_rail_panel.offset_top = 10.0
	_rail_panel.offset_bottom = -10.0
	wrap.add_child(_rail_panel)
	_rail_scroll = ScrollContainer.new()
	_rail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rail_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_rail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rail_panel.add_child(_rail_scroll)
	var rail := VBoxContainer.new()
	_rail_col = rail
	rail.add_theme_constant_override("separation", 6)
	rail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rail_scroll.add_child(rail)
	rail.add_child(UIKit.label("编辑工具", 12, UIKit.TEXT2))
	_build_rail_tools(rail)
	rail.add_child(UIKit.hline())
	# 上边栏工具栏容器改指右栏：可见性、工具高亮等原有逻辑不用动
	_edit_toolbar = _rail_panel
	_rail_stats_btn = UIKit.button("▤ 统计", "secondary", true)
	_rail_stats_btn.custom_minimum_size = Vector2(0, 44)
	_rail_stats_btn.tooltip_text = "进度统计"
	_rail_stats_btn.pressed.connect(_on_rail_pressed.bind("stats"))
	rail.add_child(_rail_stats_btn)
	_rail_edit_btn = UIKit.button("✎ 修改", "secondary", true)
	_rail_edit_btn.custom_minimum_size = Vector2(0, 44)
	_rail_edit_btn.tooltip_text = "编辑"
	_rail_edit_btn.pressed.connect(_on_rail_pressed.bind("edit"))
	rail.add_child(_rail_edit_btn)
	_img_count_lbl = UIKit.label("图 0 次", 10, UIKit.MUTED)
	_img_count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rail.add_child(_img_count_lbl)

	# 左下参考图缩略（有图显示图，无图显示斜纹占位）
	var thumb := PanelContainer.new()
	thumb.add_theme_stylebox_override("panel", UIKit.style(UIKit.CARD2, 8, UIKit.BORDER, 1, Vector4(0, 0, 0, 0)))
	thumb.anchor_left = 0.0
	thumb.anchor_right = 0.0
	thumb.anchor_top = 1.0
	thumb.anchor_bottom = 1.0
	thumb.offset_left = 14.0
	thumb.offset_right = 118.0
	thumb.offset_top = -82.0
	thumb.offset_bottom = -14.0
	thumb.clip_contents = true
	wrap.add_child(thumb)
	_thumb_tex = TextureRect.new()
	_thumb_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_thumb_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_thumb_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb.add_child(_thumb_tex)
	_thumb_lbl = UIKit.label("参考图", 9, UIKit.MUTED)
	_thumb_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_thumb_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_thumb_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb.add_child(_thumb_lbl)

	# 无表单 · 默认：无计划 / 打开一个 / 新建一个
	_empty_default = Control.new()
	wrap.add_child(_empty_default)
	_empty_default.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(16.0 / 255.0, 17.0 / 255.0, 20.0 / 255.0, 0.86)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_default.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_empty_default.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var ev := VBoxContainer.new()
	ev.add_theme_constant_override("separation", 14)
	ev.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(ev)
	var big := UIKit.label("无计划", 20, UIKit.TEXT2)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ev.add_child(big)
	var erow := HBoxContainer.new()
	erow.alignment = BoxContainer.ALIGNMENT_CENTER
	erow.add_theme_constant_override("separation", 10)
	ev.add_child(erow)
	var open_btn := UIKit.button("打开一个", "secondary", true)
	open_btn.custom_minimum_size = Vector2(120, 44)
	open_btn.pressed.connect(_action_open_plan)
	erow.add_child(open_btn)
	var new_btn := UIKit.button("新建一个", "primary", true)
	new_btn.custom_minimum_size = Vector2(120, 44)
	new_btn.pressed.connect(_action_new_plan)
	erow.add_child(new_btn)


# ===========================================================================
# 栏 2：编辑（空白画布 + 上边栏工具条 + 浮层：记事本 / 输入条）
# ===========================================================================

## 右侧边栏里的编辑工具（竖排，按钮宽度随栏自适应）：箭头 / ＋条目 / 想法 / 项目内容 / 参考图 / AI
func _build_rail_tools(box: VBoxContainer) -> void:
	var defs := [["arrow", "箭头"], ["create", "＋ 条目"], ["idea", "想法"], ["scope", "项目内容"], ["more", "参考图"], ["ai", "AI"]]
	for d in defs:
		var k := str(d[0])
		var b := UIKit.button(str(d[1]), "secondary", true)
		b.custom_minimum_size = Vector2(0, 44)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if k == "arrow":
			# 箭头即一切：点选 / 连两点成线 / 按住拖动节点 / 长按
			b.tooltip_text = "点选、连线、拖动节点都用它"
			b.pressed.connect(_on_tool_pressed.bind("arrow"))
		elif k == "create":
			b.tooltip_text = "点画布空白处就地新建条目"
			b.pressed.connect(_on_tool_pressed.bind("create"))
		elif k == "idea":
			b.tooltip_text = "随手记想法，内容会进补充描述给 AI 参考"
			b.pressed.connect(_toggle_idea)
		elif k == "scope":
			b.tooltip_text = "项目主要内容与七宗罪守则"
			b.pressed.connect(func(): _toggle_scope_sheet(true))
		elif k == "more":
			b.tooltip_text = "参考图与图上标注"
			b.pressed.connect(_toggle_more)
		else:
			b.tooltip_text = "把这一页交给 AI 处理"
			b.pressed.connect(_on_tool_pressed.bind("ai"))
		box.add_child(b)
		_tool_btns[k] = b
	_more_toggle_btn = _tool_btns["more"]


func _build_tab_edit(wrap: Control) -> void:
	# v5：编辑画布即默认画布——不再另建一张、也不再切 tab。
	# 所有编辑浮层（记事本 / 输入条）直接挂到默认画布上，点画布即可编辑。
	_flow_edit = _flow_default

	# 节点输入浮条：点空白建框 / 点已有框时弹出，输入标题回车即写入
	# 节点操作条：不再钉在页面顶部，而是**贴着被编辑的节点**弹出（点 / 长按节点都能就地找到）
	_node_input_panel = UIKit.panel(Color("#16181B"), 10, UIKit.BORDER, 1, Vector4(10, 8, 10, 8))
	_node_input_panel.anchor_left = 0.0
	_node_input_panel.anchor_right = 0.0
	_node_input_panel.anchor_top = 0.0
	_node_input_panel.anchor_bottom = 0.0
	_node_input_panel.visible = false
	wrap.add_child(_node_input_panel)
	_node_input_panel.add_child(UIKit.vbox(6))
	var nbox: VBoxContainer = _node_input_panel.get_child(0)
	var nir := HBoxContainer.new()
	nir.add_theme_constant_override("separation", 6)
	nbox.add_child(nir)
	_node_input = UIKit.line_edit("输入条目文字，回车确定")
	_node_input.max_length = 40
	_node_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_node_input.text_submitted.connect(_on_node_input_submitted)
	nir.add_child(_node_input)
	_node_ok_btn = UIKit.button("", "secondary", true)
	_node_ok_btn.set_meta("_pf_text", "完成")
	UIKit.set_button_icon(_node_ok_btn, "check", Color.TRANSPARENT, 16, "完成")
	_node_ok_btn.custom_minimum_size = Vector2(40, 40)
	_node_ok_btn.tooltip_text = "完成（回车同样生效）"
	_node_ok_btn.pressed.connect(func(): _on_node_input_submitted(_node_input.text))
	nir.add_child(_node_ok_btn)
	_node_close_btn = UIKit.button("", "ghost", true)
	_node_close_btn.set_meta("_pf_text", "收起")
	UIKit.set_button_icon(_node_close_btn, "close", Color.TRANSPARENT, 16, "收起")
	_node_close_btn.custom_minimum_size = Vector2(40, 40)
	_node_close_btn.tooltip_text = "收起"
	_node_close_btn.pressed.connect(_hide_node_input)
	nir.add_child(_node_close_btn)
	# 就地操作行：箭头连线 / 从这里新建 / 删除 —— 全部贴着节点，不用回上边栏找
	var nrow := HFlowContainer.new()
	nrow.add_theme_constant_override("h_separation", 6)
	nrow.add_theme_constant_override("v_separation", 4)
	nbox.add_child(nrow)
	_node_link_btn = UIKit.button("连线", "secondary", true)
	_node_link_btn.custom_minimum_size = Vector2(0, 40)
	_node_link_btn.tooltip_text = "以该条目为起点，再点一个条目就连上箭头"
	_node_link_btn.pressed.connect(_start_link_from_node)
	nrow.add_child(_node_link_btn)
	_node_child_btn = UIKit.button("新建下游", "secondary", true)
	_node_child_btn.custom_minimum_size = Vector2(0, 40)
	_node_child_btn.tooltip_text = "在该条目右下方新建一个条目并自动连上箭头"
	_node_child_btn.pressed.connect(_add_child_of_node)
	nrow.add_child(_node_child_btn)
	_node_move_btn = UIKit.button("拖动", "secondary", true)
	_node_move_btn.custom_minimum_size = Vector2(0, 40)
	_node_move_btn.tooltip_text = "单指按住条目即可移动（这里切回箭头工具）"
	_node_move_btn.pressed.connect(func(): _on_tool_pressed("arrow"))
	nrow.add_child(_node_move_btn)
	_node_del_btn = UIKit.button("删除", "danger", true)
	_node_del_btn.custom_minimum_size = Vector2(0, 40)
	_node_del_btn.tooltip_text = "删除该条目（也可长按条目）"
	_node_del_btn.pressed.connect(_on_delete_node_pressed)
	nrow.add_child(_node_del_btn)

	# 想法记事本（弹出）：随手记，内容进补充描述供 AI 参考
	_idea_panel = UIKit.panel(Color("#101216"), 12, UIKit.BORDER, 1, Vector4(12, 10, 12, 10))
	_idea_panel.anchor_left = 0.0
	_idea_panel.anchor_right = 1.0
	_idea_panel.anchor_top = 0.0
	_idea_panel.anchor_bottom = 1.0
	_idea_panel.offset_left = 14.0
	_idea_panel.offset_right = -14.0
	_idea_panel.offset_top = 14.0
	_idea_panel.offset_bottom = -66.0
	_idea_panel.visible = false
	wrap.add_child(_idea_panel)
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 8)
	_idea_panel.add_child(iv)
	var ihead := HBoxContainer.new()
	ihead.add_child(UIKit.label("想法 · 记事本", 14, UIKit.TEXT))
	var isp := Control.new()
	isp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ihead.add_child(isp)
	var iclose := UIKit.button("收起", "ghost", true)
	iclose.pressed.connect(_toggle_idea)
	ihead.add_child(iclose)
	iv.add_child(ihead)
	_idea_notepad = TextEdit.new()
	_idea_notepad.placeholder_text = "记点东西…"
	_idea_notepad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_idea_notepad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_idea_notepad.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_idea_notepad.text_changed.connect(_on_idea_changed)
	UIKit.hook_virtual_keyboard(_idea_notepad)
	iv.add_child(_idea_notepad)

	_blank_hint = UIKit.label("", 13, UIKit.MUTED, true)
	_blank_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_blank_hint.anchor_left = 0.15
	_blank_hint.anchor_right = 0.85
	_blank_hint.anchor_top = 0.44
	_blank_hint.anchor_bottom = 0.44
	_blank_hint.offset_left = 0.0
	_blank_hint.offset_right = -RAIL_W_DESIGN
	_blank_hint.offset_top = -30.0
	_blank_hint.offset_bottom = 50.0
	_blank_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blank_hint.visible = false
	wrap.add_child(_blank_hint)

	# 参考图 / 标注 / 补充描述 / 项目规格抽屉（有表单时从左下工具条「参考图 / 标注」打开）
	_more_overlay = PanelContainer.new()
	_more_overlay.add_theme_stylebox_override("panel", UIKit.style(Color("#0D0E11"), 10, UIKit.BORDER, 1, Vector4(10, 8, 10, 8)))
	_more_overlay.anchor_left = 0.0
	_more_overlay.anchor_right = 1.0
	_more_overlay.anchor_top = 0.0
	_more_overlay.anchor_bottom = 1.0
	_more_overlay.offset_left = 10.0
	_more_overlay.offset_right = -10.0
	_more_overlay.offset_top = 10.0
	_more_overlay.offset_bottom = -74.0
	_more_overlay.visible = false
	wrap.add_child(_more_overlay)
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 6)
	_more_overlay.add_child(mv)
	var mhead := HFlowContainer.new()
	mhead.add_theme_constant_override("h_separation", 8)
	mv.add_child(mhead)
	mhead.add_child(UIKit.label("参考图 / 标注 / 补充描述 / 项目规格", 13, UIKit.TEXT))
	var spm := Control.new()
	spm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mhead.add_child(spm)
	var mclose := UIKit.button("收起", "ghost", true)
	mclose.pressed.connect(_toggle_more)
	mhead.add_child(mclose)
	var mscroll := ScrollContainer.new()
	mscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	mv.add_child(mscroll)
	var mcontent := UIKit.vbox(10)
	mcontent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mscroll.add_child(mcontent)

	# ---- 项目规格（可收起，保存到 config.design，AI 每轮读取）----
	var spec_panel := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(12, 8, 12, 8))
	var spec_v := UIKit.vbox(6)
	spec_panel.add_child(spec_v)
	var spec_head := UIKit.flow(6, 4)
	spec_toggle_btn = UIKit.button("▸ 项目规格（分辨率 / 核心循环 / 像素规格）", "tab")
	spec_toggle_btn.tooltip_text = "展开 / 收起项目规格；保存后 AI 每轮按它工作"
	spec_toggle_btn.pressed.connect(_toggle_spec)
	spec_head.add_child(spec_toggle_btn)
	spec_v.add_child(spec_head)
	spec_box = UIKit.vbox(6)
	spec_box.visible = false
	var spec_grid := UIKit.flow(8, 6)
	for f in SPEC_FIELDS:
		var key := str(f[0])
		var col := UIKit.vbox(2)
		col.add_child(UIKit.label(str(f[1]), 11, UIKit.MUTED))
		var le := UIKit.line_edit(str(f[2]))
		le.max_length = 220
		le.custom_minimum_size = Vector2(200, 42)
		le.text_submitted.connect(func(_t): _save_spec())
		col.add_child(le)
		spec_edits[key] = le
		spec_grid.add_child(col)
	spec_box.add_child(spec_grid)
	var spec_actions := UIKit.flow(6, 4)
	var spec_save := UIKit.button("保存项目规格（AI 每轮按它工作）", "secondary", true)
	spec_save.pressed.connect(_save_spec)
	spec_actions.add_child(spec_save)
	var spec_clear := UIKit.button("清空示例规格", "ghost", true)
	spec_clear.tooltip_text = "清空 config.design 里的示例游戏规格，从空白项目开始"
	spec_clear.pressed.connect(_clear_spec)
	spec_actions.add_child(spec_clear)
	spec_box.add_child(spec_actions)
	spec_v.add_child(spec_box)
	mcontent.add_child(spec_panel)

	# ---- 参考图 / 灵感 ----
	var img_panel := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(12, 10, 12, 10))
	var img_v := UIKit.vbox(6)
	img_panel.add_child(img_v)
	var img_head := UIKit.flow(6, 4)
	img_head.add_child(UIKit.label("参考图 / 灵感", 13, UIKit.TEXT))
	img_v.add_child(img_head)
	var img_row := UIKit.flow(6, 4)
	var pick_btn := UIKit.button("选择图片 / 拍照", "primary", true)
	pick_btn.custom_minimum_size = Vector2(128, 42)
	pick_btn.pressed.connect(_open_image_dialog)
	img_row.add_child(pick_btn)
	path_edit = UIKit.line_edit("图片路径")
	path_edit.custom_minimum_size = Vector2(240, 42)
	path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_edit.text_submitted.connect(func(_t): _load_from_path_edit())
	img_row.add_child(path_edit)
	var load_btn := UIKit.button("载入", "secondary", true)
	load_btn.pressed.connect(_load_from_path_edit)
	img_row.add_child(load_btn)
	var clear_btn := UIKit.button("清除图片", "ghost", true)
	clear_btn.pressed.connect(_clear_image)
	img_row.add_child(clear_btn)
	img_v.add_child(img_row)
	img_hint = UIKit.label("", 11, UIKit.FAINT, true)
	img_v.add_child(img_hint)
	canvas = LabCanvas.new()
	canvas.custom_minimum_size = Vector2(0, 300)
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.marker_selected.connect(_on_marker_selected)
	canvas.canvas_clicked.connect(_on_canvas_clicked)
	img_v.add_child(canvas)
	var tool_row := UIKit.flow(6, 4)
	add_pin_btn = UIKit.button("＋ 加标注点", "tab")
	add_pin_btn.toggle_mode = true
	add_pin_btn.custom_minimum_size = Vector2(110, 42)
	add_pin_btn.toggled.connect(_on_add_pin_toggled)
	tool_row.add_child(add_pin_btn)
	ai_btn = UIKit.button("AI 标注此图", "primary", true)
	ai_btn.custom_minimum_size = Vector2(112, 42)
	ai_btn.tooltip_text = "AI 自动标注"
	ai_btn.pressed.connect(_on_ai_annotate_pressed)
	tool_row.add_child(ai_btn)
	img_v.add_child(tool_row)
	ann_editor = UIKit.vbox(4)
	ann_editor.visible = false
	var ae_row := UIKit.flow(6, 4)
	ae_row.add_child(UIKit.label("所选标注", 11, UIKit.MUTED))
	ann_label_edit = UIKit.line_edit("标签（≤12 字）")
	ann_label_edit.custom_minimum_size = Vector2(130, 42)
	ann_label_edit.max_length = 24
	ann_label_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ann_label_edit.text_changed.connect(_on_ann_label_changed)
	ae_row.add_child(ann_label_edit)
	ann_note_edit = UIKit.line_edit("说明：这里是什么 / 开发上要注意什么")
	ann_note_edit.custom_minimum_size = Vector2(220, 42)
	ann_note_edit.max_length = 120
	ann_note_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ann_note_edit.text_changed.connect(_on_ann_note_changed)
	ae_row.add_child(ann_note_edit)
	var ann_del_btn := UIKit.button("删除此标注", "ghost", true)
	ann_del_btn.pressed.connect(func(): _delete_ann(_sel_ann))
	ae_row.add_child(ann_del_btn)
	ann_editor.add_child(ae_row)
	img_v.add_child(ann_editor)
	ann_empty_lbl = UIKit.label("还没有标注", 11, UIKit.FAINT, true)
	img_v.add_child(ann_empty_lbl)
	ann_list = UIKit.vbox(4)
	img_v.add_child(ann_list)
	mcontent.add_child(img_panel)

	# ---- 补充描述（AI 标注与整理流程都会参考）----
	var desc_panel := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(12, 10, 12, 10))
	var dv := UIKit.vbox(6)
	desc_panel.add_child(dv)
	dv.add_child(UIKit.label("补充描述", 13, UIKit.TEXT))
	desc_edit = TextEdit.new()
	desc_edit.placeholder_text = "补充目标 / 玩法 / 卡点（可选）"
	desc_edit.custom_minimum_size = Vector2(0, 58)
	desc_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	desc_edit.text_changed.connect(_on_desc_changed)
	UIKit.hook_virtual_keyboard(desc_edit)
	dv.add_child(desc_edit)
	mcontent.add_child(desc_panel)


# ===========================================================================
# 栏 3：AI（对话记录 + 输入框；有表单带问候与上下文，无表单空对话）
# ===========================================================================

func _build_tab_ai(body: VBoxContainer) -> void:
	var panel := UIKit.panel(UIKit.CARD, 10, UIKit.BORDER, 1, Vector4(0, 0, 0, 0))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(0, 360)
	body.add_child(panel)
	_tab_panels["ai"] = panel
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	panel.add_child(v)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_chat_scroll = scroll
	_chat_box = VBoxContainer.new()
	_chat_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_chat_box)
	_chat_empty = UIKit.label("还没有对话", 12, UIKit.MUTED)
	_chat_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chat_empty.visible = false
	v.add_child(_chat_empty)

	var compose := PanelContainer.new()
	compose.add_theme_stylebox_override("panel", UIKit.style(Color("#16181B"), 0, Color(0, 0, 0, 0), 0, Vector4(10, 8, 10, 10)))
	v.add_child(compose)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 4)
	compose.add_child(cv)
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 8)
	cv.add_child(crow)
	_chat_input = TextEdit.new()
	_chat_input.placeholder_text = "问 AI…"
	_chat_input.custom_minimum_size = Vector2(0, 46)
	_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_chat_input.add_theme_font_size_override("font_size", 13)
	_chat_input.gui_input.connect(_on_chat_input_gui)
	UIKit.hook_virtual_keyboard(_chat_input)
	crow.add_child(_chat_input)
	_chat_send = UIKit.button("A", "primary", true)
	_chat_send.custom_minimum_size = Vector2(46, 46)
	_chat_send.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_chat_send.tooltip_text = "发送（Enter）"
	_chat_send.pressed.connect(_on_chat_send)
	crow.add_child(_chat_send)
	_chat_hint = UIKit.label("", 10, UIKit.FAINT)
	cv.add_child(_chat_hint)


# ===========================================================================
# 栏 4：统计（有表单 = 进度清单 + 过程计数 + 步骤与守则；无表单 = 空白占位）
# ===========================================================================

func _build_tab_stats(body: VBoxContainer) -> void:
	var wrap := Control.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrap.custom_minimum_size = Vector2(0, 360)
	body.add_child(wrap)
	_tab_panels["stats"] = wrap

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	wrap.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_stats_form = UIKit.vbox(12)
	_stats_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_stats_form)

	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 14)
	_stats_form.add_child(cards)

	# ---- 左：进度清单 ----
	var left := UIKit.panel(UIKit.CARD2, 10, UIKit.BORDER, 1, Vector4(14, 12, 14, 12))
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.add_child(left)
	var lv := UIKit.vbox(4)
	left.add_child(lv)
	lv.add_child(UIKit.label("进度清单", 11, UIKit.MUTED))
	for d in [["steps", "步骤完成"], ["anns", "标注完成"], ["rules", "守则点亮"], ["export", "导出 dev_plan.md"]]:
		var key := str(d[0])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		lv.add_child(row)
		var mark := UIKit.label("○", 12, UIKit.FAINT)
		mark.custom_minimum_size = Vector2(16, 0)
		row.add_child(mark)
		var lb := UIKit.label(str(d[1]), 12, UIKit.TEXT2)
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lb)
		if key != "export":
			var bar := ProgressBar.new()
			bar.show_percentage = false
			bar.max_value = 100.0
			bar.value = 0.0
			bar.custom_minimum_size = Vector2(86, 6)
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			bar.add_theme_stylebox_override("background", UIKit.style(UIKit.CARD, 4, Color(0, 0, 0, 0), 0, Vector4(0, 0, 0, 0)))
			bar.add_theme_stylebox_override("fill", UIKit.style(UIKit.ACCENT, 4, Color(0, 0, 0, 0), 0, Vector4(0, 0, 0, 0)))
			row.add_child(bar)
			_stat_bars[key] = bar
		var val := UIKit.label("0 / 0", 12, UIKit.TEXT)
		val.custom_minimum_size = Vector2(46, 0)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(val)
		_stat_vals[key] = val
		_stat_marks[key] = mark

	# ---- 右：过程计数 ----
	var right := UIKit.panel(UIKit.CARD2, 10, UIKit.BORDER, 1, Vector4(14, 12, 14, 12))
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.add_child(right)
	var rv := UIKit.vbox(4)
	right.add_child(rv)
	rv.add_child(UIKit.label("过程计数", 11, UIKit.MUTED))
	for d in [["req_add", "进度中加入需求"], ["edits", "设计改动"], ["auditions", "音色试听"], ["feedback", "反馈轮数"]]:
		var key := str(d[0])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		rv.add_child(row)
		var lb := UIKit.label(str(d[1]), 12, UIKit.TEXT2)
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lb)
		var v2 := UIKit.label("0 次", 12, UIKit.TEXT)
		v2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(v2)
		_cnt_vals[key] = v2

	# ---- 步骤（可编辑，可勾选完成 / 排序 / AI 整理流程）----
	var flow_panel := UIKit.panel(UIKit.CARD, 10, UIKit.BORDER, 1, Vector4(12, 10, 12, 10))
	flow_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats_form.add_child(flow_panel)
	_stats_steps_panel = flow_panel
	var flow_v := UIKit.vbox(6)
	flow_panel.add_child(flow_v)
	var flow_head := UIKit.flow(8, 4)
	flow_head.add_child(UIKit.label("步骤清单（勾选即完成）", 13, UIKit.TEXT))
	steps_progress = UIKit.label("", 11, UIKit.ACCENT)
	flow_head.add_child(steps_progress)
	var sp2 := Control.new()
	sp2.custom_minimum_size = Vector2(12, 0)
	flow_head.add_child(sp2)
	flow_btn = UIKit.button("AI 整理流程", "secondary", true)
	flow_btn.pressed.connect(_on_ai_flow_pressed)
	flow_head.add_child(flow_btn)
	var add_step_btn := UIKit.button("＋ 添加步骤", "secondary", true)
	add_step_btn.pressed.connect(_add_step)
	flow_head.add_child(add_step_btn)
	var export_btn := UIKit.button("导出 Markdown", "secondary", true)
	export_btn.pressed.connect(_export_md)
	flow_head.add_child(export_btn)
	flow_v.add_child(flow_head)
	steps_hint = UIKit.label("还没有步骤", 11, UIKit.FAINT, true)
	flow_v.add_child(steps_hint)
	steps_box = UIKit.vbox(6)
	flow_v.add_child(steps_box)

	# ---- 守则（七宗罪 · 范围守门）----
	var rule_panel := UIKit.panel(UIKit.CARD, 10, UIKit.BORDER, 1, Vector4(12, 10, 12, 10))
	rule_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats_form.add_child(rule_panel)
	_stats_rules_panel = rule_panel
	var rule_v := UIKit.vbox(6)
	rule_panel.add_child(rule_v)
	var rule_head := UIKit.flow(8, 4)
	rule_head.add_child(UIKit.label("七宗罪守则 · 范围守门", 13, UIKit.TEXT))
	guard_check = UIKit.check_box("范围守门（AI 偏离时先提醒）", true)
	guard_check.toggled.connect(_on_guard_toggled)
	rule_head.add_child(guard_check)
	rule_v.add_child(rule_head)
	rules_box = UIKit.flow(6, 6)
	rule_v.add_child(rules_box)

	# ---- 无表单 · 统计：空白占位 ----
	_stats_none = Control.new()
	wrap.add_child(_stats_none)
	_stats_none.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var none_bg := ColorRect.new()
	none_bg.color = Color(16.0 / 255.0, 17.0 / 255.0, 20.0 / 255.0, 0.86)
	none_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stats_none.add_child(none_bg)
	none_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var ncenter := CenterContainer.new()
	_stats_none.add_child(ncenter)
	ncenter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var nv := VBoxContainer.new()
	nv.add_theme_constant_override("separation", 6)
	ncenter.add_child(nv)
	var nbig := UIKit.label("无表单 · 暂无统计", 15, UIKit.MUTED)
	nbig.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nv.add_child(nbig)


# ===========================================================================
# 交互：栏 / 有表单 / 节点 / 工具条 / 侧栏 / 空态
# ===========================================================================

func _on_tab_pressed(tab: String) -> void:
	_set_dev_tab(tab)


func _set_dev_tab(tab: String) -> void:
	if not _tab_panels.has(tab):
		tab = "default"
	_dev_tab = tab
	for k in _tab_panels.keys():
		var p = _tab_panels[k]
		if p != null and is_instance_valid(p):
			p.visible = k == tab
	for k in _tab_btns.keys():
		var b: Button = _tab_btns[k]
		if b != null and is_instance_valid(b):
			if k == tab:
				UIKit.set_tab_active(b)
			else:
				UIKit.set_tab_inactive(b)
	if tab != "default":
		_set_more_open(false)
		if _scope_sheet != null and is_instance_valid(_scope_sheet):
			_scope_sheet.visible = false
	_refresh_all()


func _on_form_seg_pressed(on: bool) -> void:
	_set_with_form(on)


func _set_with_form(on: bool) -> void:
	# v3：形态切换已移除，恒为有表单（空白画布即默认）
	_with_form = true
	_refresh_all()


func _on_rail_pressed(k: String) -> void:
	if k == "stats":
		_set_dev_tab("stats")
	elif k == "edit":
		# 编辑工具条常驻上边栏：切回「画布」页即可，不再展开浮层
		_set_dev_tab("default")
	else:
		# 想法：打开记事本（就地弹出，不切 tab）
		_set_dev_tab("default")
		_toggle_idea()


func _on_quick_upload_pressed() -> void:
	if texture == null:
		_open_image_dialog()
	else:
		_set_with_form(true)
		_set_dev_tab("default")
		_set_more_open(true)


# 切回画布页并关掉其它浮层（上边栏工具条自带，无需再展开）
func _open_edit_toolbar() -> void:
	if _edit_toolbar == null or not is_instance_valid(_edit_toolbar):
		return
	if _idea_panel != null and is_instance_valid(_idea_panel):
		_idea_panel.visible = false
	_set_more_open(false)
	if _dev_tab != "default":
		_set_dev_tab("default")
	_refresh_edit_chrome()


func _on_quick_ai_pressed() -> void:
	_set_dev_tab("ai")


func _on_quick_blank_pressed() -> void:
	_blank = true
	_edit_tool = "arrow"
	_link_from = ""
	_sel_node = ""
	nodes = []
	edges = []
	_nodes_auto = false
	_refresh_all()
	_save_data()


func _on_tool_pressed(k: String) -> void:
	if k == "ai":
		_set_dev_tab("ai")
		return
	if k == "more":
		_toggle_more()
		return
	_edit_tool = k
	_link_from = ""
	_refresh_all()


func _toggle_idea() -> void:
	if _idea_panel == null or not is_instance_valid(_idea_panel):
		return
	var to_open := not _idea_panel.visible
	if to_open:
		_set_more_open(false)
		_building = true
		_idea_notepad.text = desc_text
		_building = false
	_idea_panel.visible = to_open


func _on_idea_changed() -> void:
	if _building:
		return
	desc_text = _idea_notepad.text.strip_edges().substr(0, 2000)
	if desc_edit != null and is_instance_valid(desc_edit) and desc_edit.text != desc_text:
		_building = true
		desc_edit.text = desc_text
		_building = false
	_save_data()


func _show_node_input(id: String) -> void:
	_node_input_id = id
	var n: Dictionary = _find_node(id)
	if _node_input_panel == null or not is_instance_valid(_node_input_panel):
		return
	_node_input_panel.visible = true
	_building = true
	_node_input.text = str(n.get("title", ""))
	_building = false
	_place_panel_at_node(_node_input_panel, n, 296.0, 96.0)
	_node_input.grab_focus()
	_node_input.select_all()


func _hide_node_input() -> void:
	if _node_input_panel != null and is_instance_valid(_node_input_panel):
		_node_input_panel.visible = false
	_node_input_id = ""


## 把浮层放到被编辑节点的旁边（默认放在节点下边，放不下就放上边 / 左右两侧）。
## offset 与 _ofs_base 都写「设计值」，实际位置由 UIKit.apply_tree 乘界面缩放，避免叠乘。
func _place_panel_at_node(panel: Control, n: Dictionary, w_design: float, h_design: float) -> void:
	if panel == null or not is_instance_valid(panel) or _flow_default == null:
		return
	var mul: float = UIKit.ui_scale
	var host: Control = _canvas_wrap if (_canvas_wrap != null and is_instance_valid(_canvas_wrap)) else (panel.get_parent() as Control)
	if host == null:
		return
	var hs: Vector2 = host.size
	var rail_w: float = RAIL_W_DESIGN * UIKit.ui_scale
	if hs.x <= 20.0:
		hs = Vector2(820.0 + rail_w, 560.0)
	hs.x = maxf(140.0, hs.x - rail_w)	# 右侧边栏占掉的宽度不给浮层用
	var nr: Rect2 = _flow_default._node_rect(n)
	var w: float = min(w_design * mul, maxf(120.0, hs.x - 16.0))
	var h: float = h_design * mul
	var left: float = clampf(nr.position.x, 8.0, maxf(8.0, hs.x - w - 8.0))
	var top: float = nr.end.y + 8.0
	if top + h > hs.y - 8.0:
		top = maxf(8.0, nr.position.y - h - 8.0)
	if top < 4.0:
		top = clampf(nr.position.y, 8.0, maxf(8.0, hs.y - h - 8.0))
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	var dl: float = round(left / mul)
	var dt: float = round(top / mul)
	var dr: float = round((left + w) / mul)
	var db: float = round((top + h) / mul)
	panel.set_meta("_ofs_base", Vector4(dl, dt, dr, db))
	panel.set_meta("_ui_scale_group", mul)
	panel.offset_left = left
	panel.offset_top = top
	panel.offset_right = dr * mul
	panel.offset_bottom = db * mul
	panel.move_to_front()


## 以该条目为连线起点（箭头工具的第二下由 lab_flow 完成连线）
func _start_link_from_node() -> void:
	if _node_input_id == "":
		return
	_edit_tool = "arrow"
	_link_from = _node_input_id
	if _flow_default != null:
		_flow_default.begin_link(_node_input_id)
	_refresh_all()
	notify_safe("已选为连线起点：再点一个条目即可连上箭头")


## 在该条目右下方新建条目并自动连线
func _add_child_of_node() -> void:
	var src: Dictionary = _find_node(_node_input_id)
	if src.is_empty():
		return
	var nx: float = clampf(float(src.get("x", 20.0)) + 6.0, 2.0, 74.0)
	var ny: float = clampf(float(src.get("y", 20.0)) + 12.0, 2.0, 68.0)
	var nid: String = _add_node_at("", "", nx, ny)
	_add_edge(_node_input_id, nid)
	_show_node_input(nid)


func _add_node_at(title: String, sub: String, nx: float, ny: float) -> String:
	_blank = false
	_nodes_auto = false
	var id := "n%d" % _next_node
	_next_node += 1
	var t := title.strip_edges()
	if t == "":
		t = "新步骤 %d" % (nodes.size() + 1)
	nodes.append({"id": id, "x": nx, "y": ny, "w": 170.0, "title": t.substr(0, 40), "sub": sub.substr(0, 80), "sample": false})
	_sel_node = id
	_link_from = ""
	_bump("req_add")
	_bump("edits")
	_refresh_all()
	_save_data()
	return id


## 长按条目 = 就地确认删除（不在菜单位置以外的地方，反馈就在手指下面）
func _on_flow_node_long_pressed(id: String) -> void:
	var n: Dictionary = _find_node(id)
	if n.is_empty():
		return
	_sel_node = id
	_refresh_flows()
	_ensure_confirm_panel()
	if _confirm_panel == null:
		_delete_node(id)
		return
	_confirm_id = id
	_confirm_label.text = "删除「%s」？" % str(n.get("title", "条目"))
	_place_panel_at_node(_confirm_panel, n, 236.0, 62.0)
	_confirm_panel.visible = true
	notify_safe("长按已选中该条目：确认即删除")


func _ensure_confirm_panel() -> void:
	if _confirm_panel != null and is_instance_valid(_confirm_panel):
		return
	var host: Control = _canvas_wrap if (_canvas_wrap != null and is_instance_valid(_canvas_wrap)) else null
	if host == null:
		return
	_confirm_panel = UIKit.panel(Color("#1A1214"), 10, UIKit.DANGER_BORDER, 1, Vector4(10, 8, 10, 8))
	_confirm_panel.anchor_left = 0.0
	_confirm_panel.anchor_right = 0.0
	_confirm_panel.anchor_top = 0.0
	_confirm_panel.anchor_bottom = 0.0
	_confirm_panel.visible = false
	host.add_child(_confirm_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_confirm_panel.add_child(row)
	_confirm_label = UIKit.label("删除该条目？", 12, UIKit.TEXT)
	row.add_child(_confirm_label)
	var yes := UIKit.button("删除", "danger", true)
	# 确认条里的删除按钮必须保留文字（图标 +「删除」），避免只剩一个图标看不清含义
	yes.set_meta("_pf_keep_text", true)
	yes.text = "删除"
	yes.custom_minimum_size = Vector2(0, 40)
	yes.pressed.connect(func():
		var did: String = _confirm_id
		_confirm_panel.visible = false
		_confirm_id = ""
		if did != "" and _delete_node(did):
			notify_safe("已删除条目：" + did))
	row.add_child(yes)
	var no := UIKit.button("取消", "ghost", true)
	no.custom_minimum_size = Vector2(0, 40)
	no.pressed.connect(func():
		_confirm_panel.visible = false
		_confirm_id = "")
	row.add_child(no)


## 长按空白 = 就地新建一个条目并马上可以打字
func _on_flow_blank_long_pressed(nx: float, ny: float) -> void:
	var id: String = _add_node_at("", "", clampf(nx, 2.0, 84.0), clampf(ny, 2.0, 76.0))
	_show_node_input(id)
	notify_safe("已在手指位置新建条目，直接打字即可")


func notify_safe(msg: String) -> void:
	notify.emit(msg)


func _on_node_input_submitted(text: String) -> void:
	if _node_input_id == "":
		_node_input_panel.visible = false
		return
	if _rename_node(_node_input_id, text, str(_find_node(_node_input_id).get("sub", ""))):
		_bump("edits")
		_refresh_flows()
		_save_data()
	_node_input_id = ""
	_node_input_panel.visible = false


func _toggle_more() -> void:
	_set_more_open(not _more_open)


func _set_more_open(on: bool) -> void:
	_more_open = on
	if _more_overlay != null and is_instance_valid(_more_overlay):
		_more_overlay.visible = on
	if _more_toggle_btn != null and is_instance_valid(_more_toggle_btn):
		if on:
			UIKit.set_tab_active(_more_toggle_btn)
		else:
			UIKit.set_tab_inactive(_more_toggle_btn)
	if on and canvas != null and is_instance_valid(canvas):
		canvas.set_state(texture, annotations, _sel_ann, _add_mode)


# ---------------------------------------------------------------------------
# 节点图操作
# ---------------------------------------------------------------------------

func _reset_sample_nodes() -> void:
	nodes = SAMPLE_NODES.duplicate(true)
	edges = SAMPLE_EDGES.duplicate(true)
	_next_node = 4
	_nodes_auto = true
	_sel_node = ""
	_link_from = ""


func _all_nodes_sample() -> bool:
	if nodes.is_empty():
		return true
	for n in nodes:
		if typeof(n) == TYPE_DICTIONARY and not bool(n.get("sample", false)):
			return false
	return true


func _find_node(id: String) -> Dictionary:
	for n in nodes:
		if typeof(n) == TYPE_DICTIONARY and str(n.get("id", "")) == id:
			return n
	return {}


func _sync_nodes_from_steps() -> void:
	if not _nodes_auto:
		return
	if steps.is_empty():
		if nodes.is_empty() or _all_nodes_sample():
			nodes = SAMPLE_NODES.duplicate(true)
			edges = SAMPLE_EDGES.duplicate(true)
			_next_node = 4
		return
	var n: int = mini(steps.size(), 12)
	var arr: Array = []
	var ed: Array = []
	var dy: float = clampf(72.0 / float(maxi(n - 1, 1)), 10.0, 16.0)
	for i in range(n):
		var s: Dictionary = steps[i]
		var id := "n%d" % (i + 1)
		arr.append({
			"id": id,
			"x": 14.0 if n <= 3 or i % 2 == 0 else 40.0,
			"y": clampf(6.0 + dy * float(i), 0.0, 80.0),
			"w": 190.0,
			"title": str(s.get("title", "步骤 %d" % (i + 1))),
			"sub": str(s.get("detail", "")),
			"sample": false
		})
		if i > 0:
			ed.append(["n%d" % i, id])
	nodes = arr
	edges = ed
	_next_node = n + 1


func _add_node(title: String = "", sub: String = "") -> String:
	_blank = false
	_nodes_auto = false
	var id := "n%d" % _next_node
	_next_node += 1
	var t := title.strip_edges()
	if t == "":
		t = "新步骤 %d" % (nodes.size() + 1)
	var n := {
		"id": id,
		"x": clampf(10.0 + float((_next_node * 13) % 62), 0.0, 86.0),
		"y": clampf(12.0 + float((_next_node * 17) % 56), 0.0, 80.0),
		"w": 170.0,
		"title": t.substr(0, 40),
		"sub": sub.substr(0, 80),
		"sample": false
	}
	nodes.append(n)
	_sel_node = id
	_link_from = ""
	_bump("req_add")
	_bump("edits")
	_refresh_all()
	_save_data()
	return id


func api_add_node(title: String = "", sub: String = "") -> String:
	return _add_node(title, sub)


func _on_new_node_pressed() -> void:
	_add_node()
	_edit_tool = "arrow"
	_refresh_all()


func _rename_node(id: String, title: String, sub: String) -> bool:
	var n: Dictionary = _find_node(id)
	if n.is_empty():
		return false
	var nt := title.strip_edges().substr(0, 40)
	var ns := sub.strip_edges().substr(0, 80)
	if nt == "":
		nt = "未命名"
	if str(n.get("title", "")) == nt and str(n.get("sub", "")) == ns:
		return false
	n["title"] = nt
	n["sub"] = ns
	if bool(n.get("sample", false)):
		# 示例节点一旦被改过就不再是示范，角标消失
		n["sample"] = false
	_nodes_auto = false
	_bump("edits")
	return true


func _on_node_title_changed(t: String) -> void:
	if _building or _sel_node == "":
		return
	if _rename_node(_sel_node, t, str(_node_sub_edit.text) if _node_sub_edit != null else ""):
		_refresh_flows()
		_save_data()


func _on_node_sub_changed(t: String) -> void:
	if _building or _sel_node == "":
		return
	if _rename_node(_sel_node, str(_node_title_edit.text) if _node_title_edit != null else "", t):
		_refresh_flows()
		_save_data()


func _on_delete_node_pressed() -> void:
	_delete_node(_sel_node)
	_node_input_id = ""
	if _node_input_panel != null and is_instance_valid(_node_input_panel):
		_node_input_panel.visible = false


func _delete_node(id: String) -> bool:
	var idx: int = -1
	for i in range(nodes.size()):
		if typeof(nodes[i]) == TYPE_DICTIONARY and str(nodes[i].get("id", "")) == id:
			idx = i
			break
	if idx < 0:
		return false
	nodes.remove_at(idx)
	var kept: Array = []
	for e in edges:
		if typeof(e) == TYPE_ARRAY and (e as Array).size() >= 2 and str(e[0]) != id and str(e[1]) != id:
			kept.append(e)
	edges = kept
	if _sel_node == id:
		_sel_node = ""
	if _link_from == id:
		_link_from = ""
	_nodes_auto = false
	_bump("edits")
	_refresh_all()
	_save_data()
	return true


func _add_edge(a: String, b: String) -> bool:
	if a == "" or b == "" or a == b:
		return false
	if _find_node(a).is_empty() or _find_node(b).is_empty():
		return false
	for e in edges:
		if typeof(e) == TYPE_ARRAY and (e as Array).size() >= 2 and str(e[0]) == a and str(e[1]) == b:
			return false
	edges.append([a, b])
	_nodes_auto = false
	_bump("edits")
	_save_data()
	return true


func api_add_edge(a: String, b: String) -> bool:
	var ok := _add_edge(a, b)
	if ok:
		_refresh_flows()
	return ok


func _on_flow_node_clicked(id: String) -> void:
	# 箭头工具：lab_flow 内部处理选中 / 连线 / 拖动；这里同步选中态并把操作条贴到该节点旁
	_sel_node = id
	_refresh_all()
	_show_node_input(id)


func _on_flow_node_linked(a: String, b: String) -> void:
	if _add_edge(a, b):
		_sel_node = b
		_nodes_auto = false
		_bump("edits")
		_refresh_flows()
		_save_data()


func _on_flow_node_created(id: String) -> void:
	# 创建条目：点一下画布建框，紧接着弹出输入框打字
	_nodes_auto = false
	_bump("req_add")
	_bump("edits")
	_sel_node = id
	_show_node_input(id)
	_refresh_flows()
	_save_data()


func _on_flow_node_dblclick(id: String) -> void:
	_sel_node = id
	_show_node_input(id)
	_refresh_flows()


func _on_flow_blank_clicked() -> void:
	if _sel_node != "" or _link_from != "":
		_sel_node = ""
		_link_from = ""
	if _node_input_panel != null and is_instance_valid(_node_input_panel):
		_node_input_panel.visible = false
	# v5：点画布空白处即弹出底部工具栏（就地编辑，不再切 tab）
	if _edit_tool == "arrow" and (_edit_toolbar == null or not _edit_toolbar.visible):
		_open_edit_toolbar()
	_refresh_all()


func _on_flow_node_moved(id: String, _nx: float, _ny: float) -> void:
	_nodes_auto = false
	_bump("edits")
	_refresh_all()
	_save_data()


func _refresh_node_editor() -> void:
	# v3：不再常驻编辑大框；仅在选中态保留数据结构，输入浮条按需弹出
	pass


# ---------------------------------------------------------------------------
# 无表单：打开一个 / 新建一个 / 从文件读计划
# ---------------------------------------------------------------------------

func _action_open_plan() -> void:
	if plan_dialog != null and is_instance_valid(plan_dialog):
		plan_dialog.popup_centered_ratio(0.6)


func _on_plan_file_selected(path: String) -> void:
	if not FileAccess.file_exists(path):
		pass
		return
	var d = Util.read_json(path, {})
	if typeof(d) != TYPE_DICTIONARY:
		pass
		return
	var ok := api_import_plan(d)
	if ok:
		if _data_path() != "" and path != _data_path():
			_save_data()


## 从一份 lab.json 字典导入（「打开一个」与测试共用）；返回是否成功。
func api_import_plan(d: Dictionary) -> bool:
	if typeof(d) != TYPE_DICTIONARY or not (d.has("nodes") or d.has("steps") or d.has("annotations")):
		return false
	_apply_loaded(d)
	_with_form = true
	_blank = false
	_dev_tab = "default"
	_sel_node = ""
	_link_from = ""
	_load_spec()
	_reset_state()
	_apply_loaded(d)
	if desc_edit != null:
		_building = true
		desc_edit.text = desc_text
		_building = false
	if image_path != "":
		_load_image_abs(_resolve_image_path(image_path), false)
	_load_spec()
	_build_rules()
	_refresh_image_ui()
	_build_ann_list()
	_build_steps()
	_refresh_all()
	return true


func _action_new_plan() -> void:
	_with_form = true
	_blank = false
	_edit_tool = "arrow"
	_link_from = ""
	_reset_sample_nodes()
	_dev_tab = "default"
	_refresh_all()
	_save_data()


# ---------------------------------------------------------------------------
# 总刷新
# ---------------------------------------------------------------------------

func _refresh_flows() -> void:
	# v5：默认画布即编辑画布，始终可编辑；不再随 tab 切换显隐。
	if _flow_default != null and is_instance_valid(_flow_default):
		_flow_default.set_state(nodes, edges, _sel_node, _link_from, _edit_tool, true)


func _refresh_thumb() -> void:
	if _thumb_tex != null and is_instance_valid(_thumb_tex):
		_thumb_tex.texture = texture
	if _thumb_lbl != null and is_instance_valid(_thumb_lbl):
		_thumb_lbl.visible = texture == null
	if _img_count_lbl != null and is_instance_valid(_img_count_lbl):
		_img_count_lbl.text = "图 %d 次" % int(stats.get("exports", 0))


func _refresh_edit_chrome() -> void:
	# 画布即编辑画布：上边栏工具栏常驻（仅「画布」页显示），空画布时给一句简短提示。
	if _blank_hint != null and is_instance_valid(_blank_hint):
		_blank_hint.visible = nodes.is_empty()
		_blank_hint.text = "画布还是空的"
	if _edit_toolbar != null and is_instance_valid(_edit_toolbar):
		_edit_toolbar.visible = _dev_tab == "default"
	if _dev_tab != "default":
		if _idea_panel != null and is_instance_valid(_idea_panel):
			_idea_panel.visible = false
		if _node_input_panel != null and is_instance_valid(_node_input_panel):
			_node_input_panel.visible = false
	# 工具高亮：箭头 / 创建条目
	for k in ["arrow", "create"]:
		var b: Button = _tool_btns.get(k)
		if b != null and is_instance_valid(b):
			if _edit_tool == k:
				UIKit.set_tab_active(b)
			else:
				UIKit.set_tab_inactive(b)


func _refresh_stats() -> void:
	num_refresh_stats()


func num_refresh_stats() -> void:
	if _stat_vals.is_empty():
		return
	var done_steps := 0
	for s in steps:
		if typeof(s) == TYPE_DICTIONARY and bool(s.get("done", false)):
			done_steps += 1
	var total_steps: int = steps.size()
	_set_stat_row("steps", done_steps, total_steps, "%d / %d" % [done_steps, total_steps], total_steps > 0 and done_steps == total_steps)
	var ann_done := 0
	for a in annotations:
		if typeof(a) == TYPE_DICTIONARY and str(a.get("note", "")).strip_edges() != "":
			ann_done += 1
	var total_ann: int = annotations.size()
	_set_stat_row("anns", ann_done, total_ann, "%d / %d" % [ann_done, total_ann], total_ann > 0 and ann_done == total_ann)
	var total_rules: int = _rules_list().size()
	var done_rules: int = mini(rules_done.size(), total_rules)
	_set_stat_row("rules", done_rules, total_rules, "%d / %d" % [done_rules, total_rules], total_rules > 0 and done_rules == total_rules)
	var exported: bool = _exported or int(stats.get("exports", 0)) > 0
	if _stat_vals.has("export"):
		(_stat_vals["export"] as Label).text = "✓" if exported else "—"
		(_stat_vals["export"] as Label).add_theme_color_override("font_color", UIKit.ACCENT if exported else UIKit.FAINT)
		(_stat_marks["export"] as Label).text = "✓" if exported else "○"
		(_stat_marks["export"] as Label).add_theme_color_override("font_color", UIKit.ACCENT if exported else UIKit.FAINT)
	for k in _cnt_vals.keys():
		(_cnt_vals[k] as Label).text = "%d 次" % int(stats.get(k, 0))
	if _img_count_lbl != null and is_instance_valid(_img_count_lbl):
		_img_count_lbl.text = "图 %d 次" % int(stats.get("exports", 0))


func _set_stat_row(key: String, done: int, total: int, text: String, all_done: bool) -> void:
	if not _stat_vals.has(key):
		return
	(_stat_vals[key] as Label).text = text if total > 0 or key != "export" else text
	if _stat_bars.has(key):
		var bar: ProgressBar = _stat_bars[key]
		bar.value = 0.0 if total <= 0 else 100.0 * float(done) / float(total)
	if _stat_marks.has(key):
		var m: Label = _stat_marks[key]
		m.text = "✓" if all_done else "○"
		m.add_theme_color_override("font_color", UIKit.ACCENT if all_done else UIKit.FAINT)


func _bump(key: String, n: int = 1) -> void:
	stats[key] = int(stats.get(key, 0)) + n
	_refresh_stats()


func api_bump_stat(key: String, n: int = 1) -> void:
	_bump(key, n)
	_save_data()


func _refresh_all() -> void:
	# 顶栏 tabs / 分段
	for k in _tab_btns.keys():
		var b: Button = _tab_btns[k]
		if b != null and is_instance_valid(b):
			if k == _dev_tab:
				UIKit.set_tab_active(b)
			else:
				UIKit.set_tab_inactive(b)
	# 面板显隐
	for k in _tab_panels.keys():
		var p = _tab_panels[k]
		if p != null and is_instance_valid(p):
			p.visible = k == _dev_tab
	# 默认栏：有表单 = 节点图；无表单 = 无计划空态
	if _flow_default != null and is_instance_valid(_flow_default):
		_flow_default.visible = _with_form
	if _empty_default != null and is_instance_valid(_empty_default):
		_empty_default.visible = not _with_form and _dev_tab == "default"
	# 编辑栏
	_refresh_edit_chrome()
	_refresh_node_editor()
	_refresh_flows()
	# AI 栏
	_rebuild_chat()
	# 统计栏
	if _stats_form != null and is_instance_valid(_stats_form):
		_stats_form.visible = _with_form
	if _stats_none != null and is_instance_valid(_stats_none):
		_stats_none.visible = not _with_form and _dev_tab == "stats"
	_refresh_stats()
	_refresh_thumb()


# ===========================================================================
# AI 对话
# ===========================================================================

func _on_chat_input_gui(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and (ke.keycode == KEY_ENTER or ke.keycode == KEY_KP_ENTER) and not ke.shift_pressed:
			get_viewport().set_input_as_handled()
			_on_chat_send()


func _on_chat_send() -> void:
	if _chat_busy or _chat_input == null:
		return
	var text := _chat_input.text.strip_edges()
	if text == "":
		return
	_chat_input.text = ""
	_send_chat_text(text)


func _send_chat_text(text: String) -> void:
	if text.strip_edges() == "":
		return
	ai_msgs.append({"role": "u", "text": text.strip_edges().substr(0, 1200)})
	_bump("feedback")
	_save_data()
	_rebuild_chat()
	var reply := await _run_chat_reply()
	if reply != "":
		_rebuild_chat()


func _run_chat_reply() -> String:
	if app == null:
		return ""
	if app.config_store.primary_profile_id() == "":
		pass
		status_lbl.text = "还没有配置模型（设置 → 模型）"
		_rebuild_chat()
		return ""
	_chat_busy = true
	_set_chat_busy(true)
	var messages := _build_chat_messages()
	var res: Dictionary = await app.providers.chat(app.config_store.primary_profile_id(), messages, [], 1200, "primary")
	_set_chat_busy(false)
	_chat_busy = false
	if not bool(res.get("ok", false)):
		var err := str(res.get("error", "未知错误"))
		status_lbl.text = "AI 调用失败：" + Util.truncate(err, 48)
		_rebuild_chat()
		return ""
	var msg: Dictionary = res.get("message", {})
	var content := str(msg.get("content", "")).strip_edges()
	if content == "":
		content = "（AI 返回为空，换个说法再试一次）"
	ai_msgs.append({"role": "a", "text": content.substr(0, 4000)})
	status_lbl.text = "AI 已回复 · 共 %d 轮" % int(stats.get("feedback", 0))
	_save_data()
	return content


func _set_chat_busy(on: bool) -> void:
	if _chat_send != null and is_instance_valid(_chat_send):
		_chat_send.disabled = on
		_chat_send.text = "…" if on else "A"
	if _chat_hint != null and is_instance_valid(_chat_hint):
		_chat_hint.text = "AI 正在想…" if on else ""
	if status_lbl != null and on:
		status_lbl.text = "AI 正在回复…"


## 整个开发页的实时数据（项目内容 / 画布节点连线 / 想法 / 标注 / 步骤 / 守则 / 统计）。
## AI 每轮通过系统提示与 dev_page_get 工具读取这一份数据，不受当前停在哪个页签影响。
func api_dev_page_data() -> Dictionary:
	return {
		"design": (app.config_store.config.get("design", {}) if app != null else {}).duplicate(true),
		"nodes": nodes.duplicate(true),
		"edges": edges.duplicate(true),
		"desc": desc_text,
		"summary": summary,
		"image_path": image_path,
		"annotations": annotations.duplicate(true),
		"steps": steps.duplicate(true),
		"rules": _rules_list().duplicate(true),
		"guard_mode": bool(app.config_store.config.get("board", {}).get("guard_mode", true)) if app != null else true,
		"stats": stats.duplicate(true),
		"active_tab": _dev_tab
	}


func api_dev_page_digest() -> String:
	var lines: PackedStringArray = []
	var d: Dictionary = api_dev_page_data().get("design", {})
	lines.append("【开发页 · 项目内容】")
	for f in SCOPE_FIELDS:
		var k := str(f[0])
		var v := str(d.get(k, "")).strip_edges()
		if v != "":
			lines.append("%s：%s" % [str(f[1]), v])
	var ns: Array = nodes
	if ns.is_empty():
		lines.append("画布节点：（空）")
	else:
		var parts: PackedStringArray = []
		for n in ns:
			if typeof(n) != TYPE_DICTIONARY:
				continue
			parts.append("%s%s" % [str(n.get("title", "")), ("（" + str(n.get("sub", "")) + "）") if str(n.get("sub", "")) != "" else ""])
		lines.append("画布节点（%d 个）：%s" % [ns.size(), "、".join(parts)])
	if not edges.is_empty():
		var ep: PackedStringArray = []
		for e in edges:
			if typeof(e) == TYPE_ARRAY and (e as Array).size() >= 2:
				var a: Dictionary = _find_node(str(e[0]))
				var b: Dictionary = _find_node(str(e[1]))
				ep.append("%s→%s" % [str(a.get("title", str(e[0]))), str(b.get("title", str(e[1])))])
		lines.append("画布连线：" + " · ".join(ep))
	if desc_text != "":
		lines.append("想法 / 补充描述：" + desc_text)
	if summary != "":
		lines.append("目标：" + summary)
	if not annotations.is_empty():
		var ap: PackedStringArray = []
		for i in range(annotations.size()):
			var a2: Dictionary = annotations[i]
			ap.append("%d. %s%s" % [i + 1, str(a2.get("label", "")), (" — " + str(a2.get("note", ""))) if str(a2.get("note", "")) != "" else ""])
		lines.append("参考图（%s）标注：" % (image_path.get_file() if image_path != "" else "未载入") + "；".join(ap))
	if not steps.is_empty():
		var sp: PackedStringArray = []
		for i in range(steps.size()):
			var s: Dictionary = steps[i]
			sp.append("%d.%s%s%s" % [i + 1, "✓" if bool(s.get("done", false)) else "○", str(s.get("title", "")), ("：" + str(s.get("detail", ""))) if str(s.get("detail", "")) != "" else ""])
		lines.append("步骤清单：" + "；".join(sp))
	var rules: Array = _rules_list()
	if not rules.is_empty():
		lines.append("范围守则（七宗罪）：" + "；".join(rules.map(func(x): return str(x))))
	lines.append("过程统计：%s" % str(stats))
	return "\n".join(lines)


func _build_chat_messages() -> Array:
	var ctx: PackedStringArray = [api_dev_page_digest()]
	var messages: Array = [{"role": "system", "content": AI_CHAT_SYSTEM + "\n\n【整个开发页数据】\n" + "\n".join(ctx)}]
	var start: int = maxi(0, ai_msgs.size() - 14)
	for i in range(start, ai_msgs.size()):
		var m: Dictionary = ai_msgs[i]
		var role := "assistant" if str(m.get("role", "a")) == "a" else "user"
		messages.append({"role": role, "content": str(m.get("text", ""))})
	return messages


func _rebuild_chat() -> void:
	if _chat_box == null or not is_instance_valid(_chat_box):
		return
	UIKit.clear_children(_chat_box)
	if _chat_empty != null and is_instance_valid(_chat_empty):
		_chat_empty.visible = not _with_form
	# 有表单：先给一条助手问候（不落盘），再按记录画气泡
	if _with_form:
		_add_chat_bubble("a", CHAT_GREETING, false)
		for m in ai_msgs:
			if typeof(m) == TYPE_DICTIONARY:
				_add_chat_bubble(str(m.get("role", "a")), str(m.get("text", "")), false)
	# 无表单 = 空对话（不显示历史，只留空提示 + 输入框一条）；有表单才显示记录
	if _chat_empty != null and is_instance_valid(_chat_empty):
		_chat_empty.visible = not _with_form
	# 滚到底（延迟一帧等布局）
	if _chat_scroll != null and is_instance_valid(_chat_scroll) and is_inside_tree():
		call_deferred("_chat_scroll_bottom")


func _chat_scroll_bottom() -> void:
	if _chat_scroll != null and is_instance_valid(_chat_scroll):
		_chat_scroll.scroll_vertical = int(_chat_scroll.get_v_scroll_bar().max_value)


func _add_chat_bubble(role: String, text: String, small: bool) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	_chat_box.add_child(row)
	var is_user: bool = role == "u"
	if is_user:
		var sp := Control.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(sp)
	var bub := PanelContainer.new()
	if is_user:
		bub.add_theme_stylebox_override("panel", UIKit.style(UIKit.ACCENT_BG, 12, UIKit.ACCENT_BORDER, 1, Vector4(12, 8, 12, 8)))
	else:
		bub.add_theme_stylebox_override("panel", UIKit.style(UIKit.CARD2, 12, UIKit.BORDER, 1, Vector4(12, 8, 12, 8)))
	bub.size_flags_horizontal = Control.SIZE_SHRINK_END if is_user else Control.SIZE_SHRINK_BEGIN
	row.add_child(bub)
	var lbl := UIKit.label(text, 12 if not small else 11, UIKit.TEXT if is_user else UIKit.TEXT2, true)
	var ff: Font = UIKit.draw_font(self)
	var fsz: int = UIKit.fs(12 if not small else 11)
	var maxw: float = 0.0
	for line in text.split("\n"):
		maxw = maxf(maxw, ff.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x)
	# maxw 是用「已缩放字号」量出来的实际像素，这里要还原成设计值再交给 apply_tree 放大，避免叠乘
	lbl.custom_minimum_size = Vector2(clampf(maxw / maxf(0.001, UIKit.ui_scale) + 6.0, 56.0, 480.0), 0)
	bub.add_child(lbl)
	if not is_user:
		var sp2 := Control.new()
		sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(sp2)


# ===========================================================================
# 通用回调
# ===========================================================================

func _on_ui_scale_changed() -> void:
	UIKit.apply_tree(self)
	if canvas != null and is_instance_valid(canvas):
		canvas.on_ui_scale_changed()
	if _flow_default != null and is_instance_valid(_flow_default):
		_flow_default.on_ui_scale_changed()
	if _flow_edit != null and is_instance_valid(_flow_edit):
		_flow_edit.on_ui_scale_changed()


func _on_ui_font_changed() -> void:
	UIKit.refresh_font(self)
	if canvas != null and is_instance_valid(canvas):
		canvas.refresh()
	if _flow_default != null and is_instance_valid(_flow_default):
		_flow_default.refresh()
	if _flow_edit != null and is_instance_valid(_flow_edit):
		_flow_edit.refresh()


func set_fullscreen_state(on: bool) -> void:
	is_fullscreen = on
	if fs_btn != null and is_instance_valid(fs_btn):
		fs_btn.text = "退出全屏" if on else "全屏"


func _shortcut_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo or ke.keycode != KEY_ESCAPE:
		return
	if _add_mode:
		add_pin_btn.set_pressed_no_signal(false)
		_on_add_pin_toggled(false)
		get_viewport().set_input_as_handled()
		return
	if _more_open:
		_set_more_open(false)
		get_viewport().set_input_as_handled()
		return
	if _scope_sheet != null and is_instance_valid(_scope_sheet) and _scope_sheet.visible:
		_scope_sheet.visible = false
		get_viewport().set_input_as_handled()
		return
	if _dev_tab == "default":
		if _idea_panel != null and is_instance_valid(_idea_panel) and _idea_panel.visible:
			_idea_panel.visible = false
			get_viewport().set_input_as_handled()
			return
		if _node_input_panel != null and is_instance_valid(_node_input_panel) and _node_input_panel.visible:
			_node_input_panel.visible = false
			get_viewport().set_input_as_handled()
			return
	if is_fullscreen:
		fullscreen_requested.emit(false)
		get_viewport().set_input_as_handled()


func on_shown() -> void:
	# 回到本页时同步外部可能改过的配置（规格 / 守则 / 守门开关 / 统计里的音色试听）
	_load_spec()
	_build_rules()
	_refresh_image_ui()
	canvas.refresh()
	_load_stats_only()
	_refresh_all()


## 只把 lab.json 里的 stats 计数读回来（音乐页试听等别的插件也会累加它）。
func _load_stats_only() -> void:
	var path := _data_path()
	if path == "" or not FileAccess.file_exists(path):
		return
	var d = Util.read_json(path, {})
	if typeof(d) == TYPE_DICTIONARY and typeof(d.get("stats", null)) == TYPE_DICTIONARY:
		var st: Dictionary = d["stats"]
		for k in STAT_DEFAULTS.keys():
			stats[k] = maxi(int(stats.get(k, 0)), int(st.get(k, 0)))


func notify_user(text: String) -> void:
	pass


# ---------------------------------------------------------------------------
# 数据读写（项目 .tablet_forge/lab.json）
# ---------------------------------------------------------------------------

func _data_path() -> String:
	if app == null:
		return ""
	return app.project_root.path_join(".tablet_forge").path_join("lab.json")


func _reset_state() -> void:
	image_path = ""
	image_abs = ""
	texture = null
	annotations = []
	steps = []
	summary = ""
	rules_done = {}
	desc_text = ""
	nodes = []
	edges = []
	stats = STAT_DEFAULTS.duplicate(true)
	ai_msgs = []
	_sel_ann = -1
	_sel_node = ""
	_link_from = ""
	_blank = false
	_nodes_auto = true
	_next_node = 4
	_exported = false
	_add_mode = false


func _norm_node(it) -> Dictionary:
	if typeof(it) != TYPE_DICTIONARY:
		return {}
	var id := str(it.get("id", "")).strip_edges()
	if id == "":
		return {}
	return {
		"id": id,
		"x": clampf(float(it.get("x", 20.0)), 0.0, 86.0),
		"y": clampf(float(it.get("y", 20.0)), 0.0, 80.0),
		"w": clampf(float(it.get("w", 170.0)), 56.0, 340.0),
		"title": str(it.get("title", "节点")).substr(0, 40),
		"sub": str(it.get("sub", "")).substr(0, 80),
		"sample": bool(it.get("sample", false)),
		"small": bool(it.get("small", false))
	}


func _apply_loaded(d: Dictionary) -> void:
	image_path = str(d.get("image_path", ""))
	summary = str(d.get("summary", ""))
	desc_text = str(d.get("desc", ""))
	var ap = d.get("annotations", [])
	if typeof(ap) == TYPE_ARRAY:
		for it in ap:
			annotations.append(_norm_ann(it))
	var sp2 = d.get("steps", [])
	if typeof(sp2) == TYPE_ARRAY:
		for s in sp2:
			if typeof(s) == TYPE_DICTIONARY:
				steps.append({"title": str(s.get("title", "步骤")), "detail": str(s.get("detail", "")), "done": bool(s.get("done", false))})
	var rd = d.get("rules_done", {})
	if typeof(rd) == TYPE_DICTIONARY:
		for k in rd.keys():
			if bool(rd[k]):
				rules_done[str(k)] = true
	# v2：节点图 / 连线 / 计数 / 对话记录；旧 lab.json 没有 nodes 时给示例节点
	if d.has("nodes") and typeof(d["nodes"]) == TYPE_ARRAY:
		for it in d["nodes"]:
			var nn := _norm_node(it)
			if not nn.is_empty():
				nodes.append(nn)
	else:
		nodes = SAMPLE_NODES.duplicate(true)
	if d.has("edges") and typeof(d["edges"]) == TYPE_ARRAY:
		for e in d["edges"]:
			if typeof(e) == TYPE_ARRAY and (e as Array).size() >= 2:
				var a := str(e[0])
				var b := str(e[1])
				if a != b and not _find_node(a).is_empty() and not _find_node(b).is_empty():
					edges.append([a, b])
	elif not d.has("nodes"):
		edges = SAMPLE_EDGES.duplicate(true)
	var st = d.get("stats", {})
	if typeof(st) == TYPE_DICTIONARY:
		for k in STAT_DEFAULTS.keys():
			stats[k] = maxi(0, int(st.get(k, 0)))
	var am = d.get("ai_msgs", [])
	if typeof(am) == TYPE_ARRAY:
		for it in am:
			if typeof(it) == TYPE_DICTIONARY:
				var role := "u" if str(it.get("role", "a")) == "u" else "a"
				ai_msgs.append({"role": role, "text": str(it.get("text", "")).substr(0, 4000)})
				if ai_msgs.size() >= 60:
					break
	_blank = bool(d.get("blank", false))
	# 下一个节点编号：取已有 n<数字> 的最大值 +1
	var mx := 0
	for n in nodes:
		var id := str(n.get("id", ""))
		if id.begins_with("n") and id.substr(1).is_valid_int():
			mx = maxi(mx, int(id.substr(1)))
	_next_node = mx + 1
	_nodes_auto = _all_nodes_sample()
	if _blank:
		_nodes_auto = false
	_exported = int(stats.get("exports", 0)) > 0


func _load_data() -> void:
	_reset_state()
	var path := _data_path()
	if path != "" and FileAccess.file_exists(path):
		var d = Util.read_json(path, {})
		if typeof(d) == TYPE_DICTIONARY:
			_apply_loaded(d)
	else:
		nodes = SAMPLE_NODES.duplicate(true)
		edges = SAMPLE_EDGES.duplicate(true)
		_nodes_auto = true
	if desc_edit != null:
		_building = true
		desc_edit.text = desc_text
		_building = false
	if image_path != "":
		_load_image_abs(_resolve_image_path(image_path), false)


func _save_data() -> void:
	var path := _data_path()
	if path == "":
		return
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var d := {
		"version": 1,
		"image_path": image_path,
		"summary": summary,
		"desc": desc_text,
		"annotations": annotations.duplicate(true),
		"steps": steps.duplicate(true),
		"rules_done": rules_done.duplicate(true),
		"nodes": nodes.duplicate(true),
		"edges": edges.duplicate(true),
		"stats": stats.duplicate(true),
		"ai_msgs": ai_msgs.duplicate(true),
		"blank": _blank,
		"updated": Util.now_iso()
	}
	Util.write_json(path, d)
	if status_lbl != null:
		status_lbl.text = "已保存 " + Time.get_time_string_from_system().substr(0, 5)


func _norm_ann(it) -> Dictionary:
	if typeof(it) != TYPE_DICTIONARY:
		return {"x": 0.5, "y": 0.5, "label": "标注", "note": ""}
	return {
		"x": clampf(float(it.get("x", 0.5)), 0.0, 1.0),
		"y": clampf(float(it.get("y", 0.5)), 0.0, 1.0),
		"label": str(it.get("label", "标注")).substr(0, 24),
		"note": str(it.get("note", "")).substr(0, 160)
	}


func _resolve_image_path(stored: String) -> String:
	if stored.begins_with("res://"):
		return ProjectSettings.globalize_path(stored)
	return Util.expand_user_path(stored)


func _display_image_path(abs_path: String) -> String:
	var res := Util.abs_to_res(abs_path, app.project_root if app != null else "")
	if res != "":
		return res
	return abs_path


# ---------------------------------------------------------------------------
# 图片加载 / 拍照入口
# ---------------------------------------------------------------------------

func _open_image_dialog() -> void:
	if img_dialog == null:
		return
	img_dialog.popup_centered_ratio(0.7)


func _on_image_file_selected(path: String) -> void:
	_set_image(path)


func _load_from_path_edit() -> void:
	var raw := path_edit.text.strip_edges()
	if raw == "":
		pass
		return
	_set_image(raw)


func _set_image(raw_path: String) -> void:
	var abs_path := Util.expand_user_path(raw_path)
	if not FileAccess.file_exists(abs_path):
		img_hint.text = "找不到图片：" + raw_path
		return
	_load_image_abs(abs_path, true)


func _load_image_abs(abs_path: String, save: bool) -> void:
	# 项目外的图片（相机临时文件、下载目录）复制进项目 .tablet_forge/refs，避免重启后丢图
	if save:
		abs_path = _import_ref_image(abs_path)
	var img := Image.new()
	var err := img.load(abs_path)
	if err != OK or img.is_empty():
		if img_hint != null:
			img_hint.text = "无法读取为图片（支持 png / jpg / webp / bmp）：" + abs_path.get_file()
		return
	texture = ImageTexture.create_from_image(img)
	image_abs = abs_path
	image_path = _display_image_path(abs_path)
	if path_edit != null:
		path_edit.text = ""
	_refresh_image_ui()
	canvas.set_state(texture, annotations, _sel_ann, _add_mode)
	if save:
		_save_data()
		status_lbl.text = "已载入参考图 %d×%d" % [img.get_width(), img.get_height()]


## 把项目外的参考图复制到项目 .tablet_forge/refs/（隐藏目录不会被编辑器导入），返回副本的绝对路径。
func _import_ref_image(src_abs: String) -> String:
	if app == null:
		return src_abs
	var root: String = str(app.project_root)
	if root == "" or Util.is_inside(src_abs, root):
		return src_abs
	var dir: String = root.path_join(".tablet_forge").path_join("refs")
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var ext := src_abs.get_extension().to_lower()
	if ext == "":
		ext = "png"
	var stamp := str(int(Time.get_unix_time_from_system()))
	var dst: String = dir.path_join("ref_%s.%s" % [stamp, ext])
	var n := 1
	while FileAccess.file_exists(dst):
		dst = dir.path_join("ref_%s_%d.%s" % [stamp, n, ext])
		n += 1
	var err := DirAccess.copy_absolute(src_abs, dst)
	if err == OK and FileAccess.file_exists(dst):
		return dst
	return src_abs


func _clear_image() -> void:
	texture = null
	image_abs = ""
	image_path = ""
	if _add_mode:
		add_pin_btn.set_pressed_no_signal(false)
		_on_add_pin_toggled(false)
	_refresh_image_ui()
	canvas.set_state(texture, annotations, _sel_ann, _add_mode)
	_save_data()


func _refresh_image_ui() -> void:
	if img_hint == null:
		return
	if texture != null:
		var dims: String = "%d×%d" % [texture.get_width(), texture.get_height()]
		img_hint.text = "当前参考图：%s · %s" % [image_path.get_file() if image_path != "" else "图片", dims]
	elif image_path != "":
		img_hint.text = "参考图不见了：%s" % image_path
	else:
		img_hint.text = "支持 png / jpg / webp / bmp"
	if canvas != null and is_instance_valid(canvas):
		canvas.set_state(texture, annotations, _sel_ann, _add_mode)
	_refresh_thumb()


# ---------------------------------------------------------------------------
# 标注
# ---------------------------------------------------------------------------

func _on_add_pin_toggled(on: bool) -> void:
	if on and texture == null:
		# 没有参考图时不进入加标注模式，按钮自动弹回
		if add_pin_btn != null and is_instance_valid(add_pin_btn):
			add_pin_btn.set_pressed_no_signal(false)
			UIKit.set_tab_inactive(add_pin_btn)
		_add_mode = false
		canvas.set_state(texture, annotations, _sel_ann, false)
		return
	_add_mode = on
	if add_pin_btn != null and is_instance_valid(add_pin_btn):
		if on:
			UIKit.set_tab_active(add_pin_btn)
		else:
			UIKit.set_tab_inactive(add_pin_btn)
	canvas.set_state(texture, annotations, _sel_ann, _add_mode)


## 下一个默认标注名：取已有「标注 N」的最大编号 +1，删除中间某条后再加也不会重号。
func _next_ann_label() -> String:
	var mx := 0
	for a in annotations:
		var lb := str(a.get("label", ""))
		if lb.begins_with("标注 "):
			var n := int(lb.substr(3))
			if n > mx:
				mx = n
	return "标注 %d" % (mx + 1)


func _on_canvas_clicked(nx: float, ny: float) -> void:
	annotations.append({"x": clampf(nx, 0.0, 1.0), "y": clampf(ny, 0.0, 1.0), "label": _next_ann_label(), "note": ""})
	_sel_ann = annotations.size() - 1
	_bump("edits")
	if add_pin_btn != null:
		add_pin_btn.set_pressed_no_signal(false)
	_on_add_pin_toggled(false)
	_build_ann_list()
	_refresh_ann_editor()
	canvas.set_state(texture, annotations, _sel_ann, _add_mode)
	_save_data()
	if ann_label_edit != null and is_instance_valid(ann_label_edit):
		ann_label_edit.grab_focus()
		ann_label_edit.select_all()


func _on_marker_selected(idx: int) -> void:
	if idx < -1 or idx >= annotations.size():
		idx = -1
	_sel_ann = idx
	_refresh_ann_editor()
	_restyle_ann_rows()
	canvas.set_state(texture, annotations, _sel_ann, _add_mode)


func _refresh_ann_editor() -> void:
	var ok: bool = _sel_ann >= 0 and _sel_ann < annotations.size()
	ann_editor.visible = ok
	if ok:
		_building = true
		var a: Dictionary = annotations[_sel_ann]
		ann_label_edit.text = str(a.get("label", ""))
		ann_note_edit.text = str(a.get("note", ""))
		_building = false


func _on_ann_label_changed(t: String) -> void:
	if _building or _sel_ann < 0 or _sel_ann >= annotations.size():
		return
	annotations[_sel_ann]["label"] = t.substr(0, 24)
	_sync_ann_row_label(_sel_ann)
	canvas.refresh()
	_bump("edits")
	_save_data()


func _on_ann_note_changed(t: String) -> void:
	if _building or _sel_ann < 0 or _sel_ann >= annotations.size():
		return
	annotations[_sel_ann]["note"] = t.substr(0, 120)
	_bump("edits")
	_refresh_stats()
	_save_data()


func _delete_ann(idx: int) -> void:
	if idx < 0 or idx >= annotations.size():
		return
	annotations.remove_at(idx)
	_sel_ann = clampi(idx, -1, annotations.size() - 1)
	_bump("edits")
	_build_ann_list()
	_refresh_ann_editor()
	canvas.set_state(texture, annotations, _sel_ann, _add_mode)
	_save_data()


func _build_ann_list() -> void:
	if ann_list == null:
		return
	UIKit.clear_children(ann_list)
	_ann_row_labels.clear()
	_ann_row_btns.clear()
	ann_empty_lbl.visible = annotations.is_empty()
	for i in range(annotations.size()):
		var a: Dictionary = annotations[i]
		var row := UIKit.hbox(4)
		var b := UIKit.button("%d · %s" % [i + 1, str(a.get("label", "标注"))], "tab")
		b.custom_minimum_size = Vector2(0, 42)
		b.add_theme_font_size_override("font_size", 11)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.tooltip_text = str(a.get("note", ""))
		b.pressed.connect(_on_marker_selected.bind(i))
		row.add_child(b)
		_ann_row_btns.append(b)
		var del := UIKit.button("✕", "ghost", true)
		del.custom_minimum_size = Vector2(34, 42)
		del.tooltip_text = "删除第 %d 个标注" % (i + 1)
		del.pressed.connect(_delete_ann.bind(i))
		row.add_child(del)
		ann_list.add_child(row)
		_ann_row_labels.append(a.get("note", ""))
	_restyle_ann_rows()
	_refresh_stats()


func _sync_ann_row_label(i: int) -> void:
	if i < 0 or i >= _ann_row_btns.size():
		return
	var b = _ann_row_btns[i]
	if b != null and is_instance_valid(b):
		b.text = "%d · %s" % [i + 1, str(annotations[i].get("label", "标注"))]
		b.tooltip_text = str(annotations[i].get("note", ""))


func _restyle_ann_rows() -> void:
	for i in range(_ann_row_btns.size()):
		var b = _ann_row_btns[i]
		if b == null or not is_instance_valid(b):
			continue
		if i == _sel_ann:
			UIKit.set_tab_active(b)
		else:
			UIKit.set_tab_inactive(b)


# ---------------------------------------------------------------------------
# 开发流程
# ---------------------------------------------------------------------------

func _add_step() -> void:
	steps.append({"title": "新步骤 %d" % (steps.size() + 1), "detail": "", "done": false})
	_bump("req_add")
	_sync_nodes_from_steps()
	_build_steps()
	_refresh_flows()
	_save_data()


func _build_steps() -> void:
	if steps_box == null:
		return
	UIKit.clear_children(steps_box)
	_step_edits.clear()
	steps_hint.visible = steps.is_empty()
	for i in range(steps.size()):
		var s: Dictionary = steps[i]
		var sp := UIKit.panel(UIKit.CARD, 10, UIKit.BORDER_SOFT, 1, Vector4(10, 8, 10, 8))
		var sv := UIKit.vbox(4)
		sp.add_child(sv)
		var head := UIKit.flow(6, 4)
		var cb := UIKit.check_box("完成", bool(s.get("done", false)))
		cb.tooltip_text = "勾选表示这一步已做完"
		cb.toggled.connect(_on_step_done.bind(i))
		head.add_child(cb)
		head.add_child(UIKit.label("#%d" % (i + 1), 12, UIKit.ACCENT))
		var spc := Control.new()
		spc.custom_minimum_size = Vector2(12, 0)
		spc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(spc)
		var up := UIKit.button("↑", "secondary", true)
		up.custom_minimum_size = Vector2(36, 42)
		up.disabled = i == 0
		up.tooltip_text = "上移（更早做）"
		up.pressed.connect(_move_step.bind(i, -1))
		head.add_child(up)
		var down := UIKit.button("↓", "secondary", true)
		down.custom_minimum_size = Vector2(36, 42)
		down.disabled = i == steps.size() - 1
		down.tooltip_text = "下移（更晚做）"
		down.pressed.connect(_move_step.bind(i, 1))
		head.add_child(down)
		var rm := UIKit.button("删除", "ghost", true)
		rm.tooltip_text = "删除这一步"
		rm.pressed.connect(_delete_step.bind(i))
		head.add_child(rm)
		sv.add_child(head)
		var title_edit := UIKit.line_edit("步骤标题")
		title_edit.text = str(s.get("title", ""))
		title_edit.max_length = 80
		title_edit.text_changed.connect(_on_step_title_changed.bind(i))
		sv.add_child(title_edit)
		var detail_edit := UIKit.line_edit("怎么落地 / 验收标准（可选）")
		detail_edit.text = str(s.get("detail", ""))
		detail_edit.max_length = 240
		detail_edit.text_changed.connect(_on_step_detail_changed.bind(i))
		sv.add_child(detail_edit)
		if bool(s.get("done", false)):
			title_edit.add_theme_color_override("font_color", UIKit.MUTED)
		steps_box.add_child(sp)
		_step_edits.append({"title": title_edit, "detail": detail_edit})
	_update_progress()


func _on_step_done(on: bool, i: int) -> void:
	if i < 0 or i >= steps.size():
		return
	steps[i]["done"] = on
	_update_progress()
	_save_data()
	_build_steps()


func _on_step_title_changed(t: String, i: int) -> void:
	if i < 0 or i >= steps.size():
		return
	steps[i]["title"] = t.substr(0, 80)
	_save_data()


func _on_step_detail_changed(t: String, i: int) -> void:
	if i < 0 or i >= steps.size():
		return
	steps[i]["detail"] = t.substr(0, 240)
	_save_data()


func _move_step(i: int, dir: int) -> void:
	var j: int = i + dir
	if i < 0 or i >= steps.size() or j < 0 or j >= steps.size():
		return
	var tmp = steps[i]
	steps[i] = steps[j]
	steps[j] = tmp
	_sync_nodes_from_steps()
	_build_steps()
	_refresh_flows()
	_save_data()


func _delete_step(i: int) -> void:
	if i < 0 or i >= steps.size():
		return
	steps.remove_at(i)
	_sync_nodes_from_steps()
	_build_steps()
	_refresh_flows()
	_save_data()


func _update_progress() -> void:
	var done := 0
	for s in steps:
		if bool(s.get("done", false)):
			done += 1
	if steps_progress != null:
		steps_progress.text = "已完成 %d / %d" % [done, steps.size()] if not steps.is_empty() else ""
	_refresh_stats()


# ---------------------------------------------------------------------------
# 项目规格 / 七宗罪守则
# ---------------------------------------------------------------------------

func _toggle_spec() -> void:
	_spec_open = not _spec_open
	spec_box.visible = _spec_open
	spec_toggle_btn.text = ("▾ " if _spec_open else "▸ ") + "项目规格（分辨率 / 核心循环 / 像素规格）"


func _load_spec() -> void:
	if app == null or (spec_edits.is_empty() and scope_edits.is_empty()):
		return
	var design: Dictionary = app.config_store.config.get("design", {})
	_building = true
	for f in SPEC_FIELDS:
		var key := str(f[0])
		if spec_edits.has(key) and spec_edits[key] != null and is_instance_valid(spec_edits[key]):
			(spec_edits[key] as LineEdit).text = str(design.get(key, ""))
	for f2 in SCOPE_FIELDS:
		var k2 := str(f2[0])
		if not scope_edits.has(k2) or scope_edits[k2] == null or not is_instance_valid(scope_edits[k2]):
			continue
		var ctrl = scope_edits[k2]
		if ctrl is TextEdit:
			(ctrl as TextEdit).text = str(design.get(k2, ""))
		elif ctrl is LineEdit:
			(ctrl as LineEdit).text = str(design.get(k2, ""))
	if guard_check != null and is_instance_valid(guard_check):
		guard_check.set_pressed_no_signal(bool(app.config_store.config.get("board", {}).get("guard_mode", true)))
	_building = false


func _clear_spec() -> void:
	var d: Dictionary = app.config_store.config.get("design", {})
	if typeof(d) != TYPE_DICTIONARY:
		return
	for k in d.keys():
		d[k] = ""
	app.save_config()
	_load_spec()
	notify.emit("已清空示例规格，可从空白项目填写")


func _save_spec() -> void:
	if app == null:
		return
	if not app.config_store.config.has("design"):
		app.config_store.config["design"] = {}
	for f in SPEC_FIELDS:
		var key := str(f[0])
		if spec_edits.has(key) and spec_edits[key] != null and is_instance_valid(spec_edits[key]):
			app.config_store.config["design"][key] = (spec_edits[key] as LineEdit).text.strip_edges()
	for f2 in SCOPE_FIELDS:
		var k2 := str(f2[0])
		if not scope_edits.has(k2) or scope_edits[k2] == null or not is_instance_valid(scope_edits[k2]):
			continue
		var ctrl = scope_edits[k2]
		var txt := ""
		if ctrl is TextEdit:
			txt = (ctrl as TextEdit).text.strip_edges().substr(0, 2000)
		elif ctrl is LineEdit:
			txt = (ctrl as LineEdit).text.strip_edges().substr(0, 220)
		app.config_store.config["design"][k2] = txt
	app.save_config()
	if status_lbl != null and is_instance_valid(status_lbl):
		status_lbl.text = "项目内容已保存"
	if scope_status != null and is_instance_valid(scope_status):
		scope_status.text = "已保存到项目配置 · AI 下一轮对话起按新的项目内容工作。"


func _on_guard_toggled(on: bool) -> void:
	if _building or app == null:
		return
	if typeof(app.config_store.config.get("board", null)) != TYPE_DICTIONARY:
		app.config_store.config["board"] = {}
	app.config_store.config["board"]["guard_mode"] = on
	app.save_config()
	status_lbl.text = "范围守门：" + ("开" if on else "关")


func _rules_list() -> Array:
	var notes: Array = app.config_store.config.get("board", {}).get("notes", []) if app != null else []
	return notes


func _build_rules() -> void:
	if rules_box == null:
		return
	UIKit.clear_children(rules_box)
	rule_chips.clear()
	var notes: Array = _rules_list()
	if notes.is_empty():
		rules_box.add_child(UIKit.label("还没有守则", 11, UIKit.FAINT, true))
		return
	for i in range(notes.size()):
		var text := str(notes[i])
		var b := UIKit.button("", "tab")
		b.custom_minimum_size = Vector2(0, 42)
		b.add_theme_font_size_override("font_size", 11)
		b.toggle_mode = true
		b.button_pressed = rules_done.has(text)
		b.tooltip_text = "已做到"
		var done: bool = rules_done.has(text)
		b.text = ("✓ " if done else "○ ") + Util.truncate(text, 28)
		b.pressed.connect(_on_rule_pressed.bind(text, b))
		rules_box.add_child(b)
		rule_chips[text] = b
		if done:
			UIKit.set_tab_active(b)
		else:
			UIKit.set_tab_inactive(b)


func _on_rule_pressed(text: String, b: Button) -> void:
	if rules_done.has(text):
		rules_done.erase(text)
	else:
		rules_done[text] = true
	var done: bool = rules_done.has(text)
	b.text = ("✓ " if done else "○ ") + Util.truncate(text, 28)
	if done:
		UIKit.set_tab_active(b)
	else:
		UIKit.set_tab_inactive(b)
	_refresh_stats()
	_save_data()


# ---------------------------------------------------------------------------
# AI 标注 / 整理流程
# ---------------------------------------------------------------------------

func _on_ai_annotate_pressed() -> void:
	if _busy:
		return
	if texture == null and desc_edit.text.strip_edges() == "":
		pass
		status_lbl.text = "先选择参考图或填写描述"
		return
	if not annotations.is_empty() or not steps.is_empty():
		_pending_ai = "annotate"
		ai_confirm.dialog_text = "AI 标注会用新的结果覆盖当前的 %d 条标注和 %d 个步骤（可先手动备份）。继续吗？" % [annotations.size(), steps.size()]
		ai_confirm.popup_centered()
		return
	_run_ai("annotate")


func _on_ai_flow_pressed() -> void:
	if _busy:
		return
	if annotations.is_empty() and desc_edit.text.strip_edges() == "":
		pass
		return
	if not steps.is_empty():
		_pending_ai = "flow"
		ai_confirm.dialog_text = "AI 整理流程会按依赖重新排序并覆盖当前的 %d 个步骤（已完成的步骤会按标题保留勾选）。继续吗？" % steps.size()
		ai_confirm.popup_centered()
		return
	_run_ai("flow")


func _on_ai_confirmed() -> void:
	if ai_confirm != null and is_instance_valid(ai_confirm):
		ai_confirm.hide()
	var kind := _pending_ai
	_pending_ai = ""
	if kind != "":
		_run_ai(kind)


func _build_ai_messages(kind: String) -> Array:
	var design: Dictionary = app.config_store.config.get("design", {})
	var lines: PackedStringArray = []
	lines.append("任务：" + ("看参考图并标注关键位置，整理出开发步骤。" if kind == "annotate" else "整理流程：结合已有标注、描述与现有步骤，合并重复并给出按依赖排序的开发步骤。"))
	lines.append("项目内容：" + _scope_context())
	var desc := desc_edit.text.strip_edges()
	if desc != "":
		lines.append("用户描述：" + desc)
	if not annotations.is_empty():
		lines.append("已有标注（编号 / 归一化坐标 / 标签 / 说明）：")
		for i in range(annotations.size()):
			var a: Dictionary = annotations[i]
			lines.append("%d. (%.2f, %.2f) %s — %s" % [i + 1, float(a.get("x", 0.5)), float(a.get("y", 0.5)), str(a.get("label", "")), str(a.get("note", ""))])
	if not steps.is_empty():
		lines.append("现有步骤：")
		for i in range(steps.size()):
			var s: Dictionary = steps[i]
			lines.append("%d. [%s] %s — %s" % [i + 1, "已完成" if bool(s.get("done", false)) else "未完成", str(s.get("title", "")), str(s.get("detail", ""))])
	var notes: Array = _rules_list()
	if not notes.is_empty():
		lines.append("范围守则（记住并遵守）：" + "；".join(notes.map(func(x): return str(x))))
	var messages: Array = [{"role": "system", "content": AI_SYSTEM}]
	if kind == "annotate":
		if texture == null:
			lines.append("（当前没有参考图，请根据文字描述与已有标注推断，坐标填 0.5,0.5 附近的合理位置。）")
		else:
			var data_url := _image_data_url()
			if data_url != "":
				messages.append({"role": "user", "content": [{"type": "text", "text": "\n".join(lines)}, {"type": "image_url", "image_url": {"url": data_url}}]})
				return messages
			lines.append("（参考图无法编码为图片输入，请根据文字描述与已有标注推断。）")
	var user_text := "\n".join(lines)
	messages.append({"role": "user", "content": user_text})
	return messages


## 参考图转 data URL（过大时缩到 1024 内再压成 JPEG，避免请求体过大）。
func _image_data_url() -> String:
	if image_abs == "":
		return ""
	if not FileAccess.file_exists(image_abs):
		return ""
	var ext := image_abs.get_extension().to_lower()
	if ext == "png" or ext == "jpg" or ext == "jpeg" or ext == "webp":
		var f := FileAccess.open(image_abs, FileAccess.READ)
		if f == null:
			return ""
		var bytes := f.get_buffer(f.get_length())
		f.close()
		if bytes.size() > 0 and bytes.size() <= 1500000:
			var mime := "image/png"
			if ext == "jpg" or ext == "jpeg":
				mime = "image/jpeg"
			elif ext == "webp":
				mime = "image/webp"
			return "data:%s;base64,%s" % [mime, Marshalls.raw_to_base64(bytes)]
	# 太大或 bmp：重新读入、缩到 1024 内、JPEG 压缩
	var img := Image.new()
	if img.load(image_abs) != OK or img.is_empty():
		return ""
	var max_side: int = maxi(img.get_width(), img.get_height())
	if max_side > 1024:
		var k: float = 1024.0 / float(max_side)
		img.resize(maxi(int(img.get_width() * k), 1), maxi(int(img.get_height() * k), 1), Image.INTERPOLATE_BILINEAR)
	if img.get_format() != Image.FORMAT_RGB8:
		img.convert(Image.FORMAT_RGB8)
	var jpg := img.save_jpg_to_buffer(0.82)
	if jpg.size() <= 0:
		return ""
	return "data:image/jpeg;base64," + Marshalls.raw_to_base64(jpg)


func _set_busy(on: bool, msg: String, kind: String = "") -> void:
	_busy = on
	if ai_btn != null and is_instance_valid(ai_btn):
		ai_btn.disabled = on
		ai_btn.text = ("AI 标注中…" if kind == "annotate" else "请稍候…") if on else "AI 标注此图"
	if flow_btn != null and is_instance_valid(flow_btn):
		flow_btn.disabled = on
		flow_btn.text = ("AI 整理中…" if kind == "flow" else "请稍候…") if on else "AI 整理流程"
	if status_lbl != null and msg != "":
		status_lbl.text = msg


func _run_ai(kind: String) -> void:
	if app == null or _busy:
		return
	if app.config_store.primary_profile_id() == "":
		pass
		return
	_set_busy(true, "AI 正在看参考图并标注…" if kind == "annotate" else "AI 正在整理开发流程…", kind)
	_bump("feedback")
	var messages := _build_ai_messages(kind)
	var res: Dictionary = await app.providers.chat(app.config_store.primary_profile_id(), messages, [], 1500, "primary")
	_set_busy(false, "", kind)
	if not bool(res.get("ok", false)):
		var err := str(res.get("error", "未知错误"))
		status_lbl.text = "AI 调用失败：" + Util.truncate(err, 48)
		return
	var msg: Dictionary = res.get("message", {})
	var content := str(msg.get("content", ""))
	var parsed = _parse_ai_json(content)
	if typeof(parsed) != TYPE_DICTIONARY:
		status_lbl.text = "AI 返回内容无法解析为 JSON"
		return
	_apply_ai_result(parsed, kind)
	_refresh_all()
	status_lbl.text = "AI 标注完成 · %d 个标注 / %d 步" % [annotations.size(), steps.size()]


## 解析 AI 返回的 JSON（容忍 ```json 代码块与前后废话）。
func _parse_ai_json(text: String) -> Variant:
	var t := text.strip_edges()
	if t.begins_with("```"):
		var first_nl := t.find("\n")
		if first_nl >= 0:
			t = t.substr(first_nl + 1)
		if t.ends_with("```"):
			t = t.substr(0, t.length() - 3)
	var i := t.find("{")
	var j := t.rfind("}")
	if i < 0 or j <= i:
		return null
	var parsed = JSON.parse_string(t.substr(i, j - i + 1))
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	return parsed


## 把 AI 结果写入数据（测试也直接调用这里）。
func _apply_ai_result(parsed: Dictionary, kind: String) -> void:
	var sum := str(parsed.get("summary", "")).strip_edges()
	if sum != "":
		summary = sum
	if parsed.has("annotations") and typeof(parsed["annotations"]) == TYPE_ARRAY:
		var arr: Array = []
		for it in parsed["annotations"]:
			if typeof(it) == TYPE_DICTIONARY:
				arr.append(_norm_ann(it))
			if arr.size() >= 24:
				break
		if not arr.is_empty():
			annotations = arr
	_sel_ann = -1
	var old_done: Dictionary = {}
	for s in steps:
		if bool(s.get("done", false)):
			old_done[str(s.get("title", ""))] = true
	if parsed.has("steps") and typeof(parsed["steps"]) == TYPE_ARRAY:
		var new_steps: Array = []
		for it in parsed["steps"]:
			if typeof(it) != TYPE_DICTIONARY:
				continue
			var t := str(it.get("title", "")).strip_edges()
			if t == "":
				continue
			new_steps.append({"title": t.substr(0, 80), "detail": str(it.get("detail", "")).substr(0, 240), "done": old_done.has(t)})
			if new_steps.size() >= 12:
				break
		if not new_steps.is_empty():
			steps = new_steps
	# 节点图还是示例 / 空白时，步骤变化后自动排成节点图（用户自己改过节点就不覆盖）
	if _nodes_auto:
		_sync_nodes_from_steps()
	_refresh_image_ui()
	_build_ann_list()
	_refresh_ann_editor()
	_build_steps()
	_refresh_flows()
	_save_data()


# ---------------------------------------------------------------------------
# 描述 / 导出
# ---------------------------------------------------------------------------

func _on_desc_changed() -> void:
	if _building:
		return
	desc_text = desc_edit.text.strip_edges().substr(0, 600)
	_save_data()


func _export_md() -> void:
	if app == null:
		return
	var lines: PackedStringArray = []
	lines.append("# 开发计划")
	lines.append("")
	lines.append("> 由像素工坊「开发」页生成 · %s" % Time.get_date_string_from_system())
	lines.append("")
	var proj := str(ProjectSettings.get_setting("application/config/name", "未命名项目"))
	lines.append("**项目**：%s" % proj)
	if summary != "":
		lines.append("**目标**：%s" % summary)
	if image_path != "":
		lines.append("**参考图**：`%s`" % image_path)
	if desc_text != "":
		lines.append("**补充描述**：%s" % desc_text)
	lines.append("")
	lines.append("## 参考图标注（%d）" % annotations.size())
	lines.append("")
	if annotations.is_empty():
		lines.append("（暂无标注）")
	else:
		for i in range(annotations.size()):
			var a: Dictionary = annotations[i]
			var note := str(a.get("note", ""))
			lines.append("%d. **%s** — %s`（图上位置 %.0f%%, %.0f%%）`" % [i + 1, str(a.get("label", "")), (note + " ") if note != "" else "", float(a.get("x", 0.5)) * 100.0, float(a.get("y", 0.5)) * 100.0])
	lines.append("")
	var done := 0
	for s in steps:
		if bool(s.get("done", false)):
			done += 1
	lines.append("## 开发流程（%d / %d 已完成）" % [done, steps.size()])
	lines.append("")
	if steps.is_empty():
		lines.append("（暂无步骤）")
	else:
		for i in range(steps.size()):
			var s: Dictionary = steps[i]
			lines.append("%d. [%s] **%s**%s" % [i + 1, "x" if bool(s.get("done", false)) else " ", str(s.get("title", "")), (" — " + str(s.get("detail", ""))) if str(s.get("detail", "")) != "" else ""])
	lines.append("")
	lines.append("## 节点图（%d 个节点 / %d 条连线）" % [nodes.size(), edges.size()])
	lines.append("")
	if nodes.is_empty():
		lines.append("（暂无节点）")
	else:
		for n in nodes:
			if typeof(n) != TYPE_DICTIONARY:
				continue
			var sub := str(n.get("sub", ""))
			lines.append("- **%s**%s%s" % [str(n.get("title", "")), (" — " + sub) if sub != "" else "", " `示例`" if bool(n.get("sample", false)) else ""])
		if not edges.is_empty():
			var ep: PackedStringArray = []
			for e in edges:
				if typeof(e) == TYPE_ARRAY and (e as Array).size() >= 2:
					var na: Dictionary = _find_node(str(e[0]))
					var nb: Dictionary = _find_node(str(e[1]))
					ep.append("%s → %s" % [str(na.get("title", str(e[0]))), str(nb.get("title", str(e[1])))])
			lines.append("")
			lines.append("连线：" + " · ".join(ep))
	lines.append("")
	lines.append("## 七宗罪守则")
	lines.append("")
	for rule in _rules_list():
		lines.append("- [%s] %s" % ["x" if rules_done.has(str(rule)) else " ", str(rule)])
	lines.append("")
	var out_path: String = app.project_root.path_join("dev_plan.md")
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		pass
		return
	f.store_string("\n".join(lines))
	f.close()
	_exported = true
	stats["exports"] = int(stats.get("exports", 0)) + 1
	_refresh_stats()
	_refresh_thumb()
	_save_data()
	status_lbl.text = "已导出 dev_plan.md"


# ---------------------------------------------------------------------------
# 测试 / 外部调用辅助
# ---------------------------------------------------------------------------

func api_add_annotation(nx: float, ny: float, label: String = "", note: String = "") -> int:
	annotations.append({"x": clampf(nx, 0.0, 1.0), "y": clampf(ny, 0.0, 1.0), "label": label if label != "" else _next_ann_label(), "note": note})
	_sel_ann = annotations.size() - 1
	_build_ann_list()
	_refresh_ann_editor()
	canvas.set_state(texture, annotations, _sel_ann, _add_mode)
	_save_data()
	return annotations.size() - 1


func api_set_image(abs_path: String) -> bool:
	_set_image(abs_path)
	return texture != null


func data_snapshot() -> Dictionary:
	return {"image_path": image_path, "annotations": annotations.duplicate(true), "steps": steps.duplicate(true), "summary": summary, "rules_done": rules_done.duplicate(true), "desc": desc_text, "nodes": nodes.duplicate(true), "edges": edges.duplicate(true), "stats": stats.duplicate(true), "ai_msgs": ai_msgs.duplicate(true), "tab": _dev_tab, "with_form": _with_form, "blank": _blank}

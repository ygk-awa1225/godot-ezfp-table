# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 顶栏主屏幕「开发」v2：四栏（默认 / 编辑 / AI / 统计）+ 有表单 / 无表单。
##   有表单 · 默认：节点流程图 + 右侧竖排（统计 / 想法 / 修改）+ 左下参考图 + 「图 N 次」；
##              示例节点「开始做 → ? → 通过」带「示例」标，只是示范，可改名 / 新建 / 删除。
##   有表单 · 编辑：节点图画布 + 底部工具条（＋ 新建节点 / 连接 / 选择（可拖动）/ AI）；
##              参考图、标注、补充描述与项目规格收在「参考图 / 标注」抽屉里。
##   有表单 · AI：对话记录 + 输入框（A 发送），复用 providers.chat 与七宗罪系统提示，带当前节点 / 标注 / 规格。
##   有表单 · 统计：左栏进度清单（步骤完成 / 标注完成 / 守则点亮 / 导出 dev_plan.md）+ 右栏过程计数 + 步骤与守则编辑。
##   无表单：默认 = 无计划（打开一个 / 新建一个）；编辑 = 插图上传 / AI 生成 / 空白画布；AI = 空对话 + 输入框；统计 = 空白。
## 数据仍保存在项目 .tablet_forge/lab.json（旧 annotations / steps / rules_done 保留兼容，新增 nodes / edges / stats / ai_msgs）。

const UIKit = preload("res://addons/tablet_forge/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge/core/util.gd")
const LabCanvas = preload("res://addons/tablet_forge_lab/lab_canvas.gd")
const LabFlow = preload("res://addons/tablet_forge_lab/lab_flow.gd")

signal notify(text: String)
signal fullscreen_requested(on: bool)

const DEV_TABS := [["default", "默认"], ["edit", "编辑"], ["ai", "AI"], ["stats", "统计"]]
const SAMPLE_NODES := [
	{"id": "n1", "x": 12.0, "y": 12.0, "w": 190.0, "title": "开始做", "sub": "先做丑陋但可玩的原型", "sample": true},
	{"id": "n2", "x": 46.0, "y": 42.0, "w": 76.0, "title": "?", "sub": "", "small": true, "sample": true},
	{"id": "n3", "x": 30.0, "y": 68.0, "w": 190.0, "title": "通过", "sub": "核心循环 30 秒内能玩通", "sample": true}
]
const SAMPLE_EDGES := [["n1", "n2"], ["n2", "n3"]]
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
var _edit_tool: String = "select"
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
var _edit_toolbar: PanelContainer
var _tool_btns: Dictionary = {}
var _node_editor: PanelContainer
var _node_title_edit: LineEdit
var _node_sub_edit: LineEdit
var _node_del_btn: Button
var _rail_stats_btn: Button
var _rail_idea_btn: Button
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
		b.custom_minimum_size = Vector2(64, 36)
		b.pressed.connect(_on_tab_pressed.bind(key))
		tabs_box.add_child(b)
		_tab_btns[key] = b
	top.add_child(tabs_box)
	var seg_box := HBoxContainer.new()
	seg_box.add_theme_constant_override("separation", 2)
	_form_on_btn = UIKit.button("有表单", "tab")
	_form_on_btn.custom_minimum_size = Vector2(66, 34)
	_form_on_btn.tooltip_text = "有表单：正常开发界面（节点图 + 侧边按钮 / 工具条 / 输入框 / 统计）"
	_form_on_btn.pressed.connect(_on_form_seg_pressed.bind(true))
	seg_box.add_child(_form_on_btn)
	_form_off_btn = UIKit.button("无表单", "tab")
	_form_off_btn.custom_minimum_size = Vector2(66, 34)
	_form_off_btn.tooltip_text = "无表单：空态（默认：无计划 / 打开一个 / 新建一个；编辑：插图上传 / AI 生成 / 空白画布）"
	_form_off_btn.pressed.connect(_on_form_seg_pressed.bind(false))
	seg_box.add_child(_form_off_btn)
	top.add_child(seg_box)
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
	fs_btn.custom_minimum_size = Vector2(52, 34)
	fs_btn.tooltip_text = "全屏开发页（盖住编辑器两侧面板）；再点或按 Esc 退出"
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
	_build_tab_edit(body)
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
# 栏 1：默认（有表单 = 节点图 + 侧栏 + 参考图；无表单 = 无计划空态）
# ===========================================================================

func _build_tab_default(body: VBoxContainer) -> void:
	var wrap := Control.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrap.custom_minimum_size = Vector2(0, 360)
	body.add_child(wrap)
	_tab_panels["default"] = wrap

	_flow_default = LabFlow.new()
	wrap.add_child(_flow_default)
	_flow_default.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flow_default.node_clicked.connect(_on_flow_node_clicked)
	_flow_default.node_moved.connect(_on_flow_node_moved)
	_flow_default.blank_clicked.connect(_on_flow_blank_clicked)

	# 右侧竖排：统计 / 想法 / 修改 + 「图 N 次」
	var rail := VBoxContainer.new()
	rail.add_theme_constant_override("separation", 8)
	rail.anchor_left = 1.0
	rail.anchor_right = 1.0
	rail.anchor_top = 0.0
	rail.anchor_bottom = 0.0
	rail.offset_left = -100.0
	rail.offset_right = -14.0
	rail.offset_top = 16.0
	rail.offset_bottom = 240.0
	wrap.add_child(rail)
	_rail_stats_btn = UIKit.button("▤ 统计", "secondary", true)
	_rail_stats_btn.custom_minimum_size = Vector2(84, 44)
	_rail_stats_btn.tooltip_text = "看进度清单与过程计数"
	_rail_stats_btn.pressed.connect(_on_rail_pressed.bind("stats"))
	rail.add_child(_rail_stats_btn)
	_rail_idea_btn = UIKit.button("✦ 想法", "secondary", true)
	_rail_idea_btn.custom_minimum_size = Vector2(84, 44)
	_rail_idea_btn.tooltip_text = "新点子先放这里，不立刻加进范围（写进补充描述）"
	_rail_idea_btn.pressed.connect(_on_rail_pressed.bind("idea"))
	rail.add_child(_rail_idea_btn)
	_rail_edit_btn = UIKit.button("✎ 修改", "secondary", true)
	_rail_edit_btn.custom_minimum_size = Vector2(84, 44)
	_rail_edit_btn.tooltip_text = "切到「编辑」栏改节点 / 连接"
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
	open_btn.tooltip_text = "选一个已有的开发计划（lab.json）读进来"
	open_btn.pressed.connect(_action_open_plan)
	erow.add_child(open_btn)
	var new_btn := UIKit.button("新建一个", "primary", true)
	new_btn.custom_minimum_size = Vector2(120, 44)
	new_btn.tooltip_text = "从示例节点开始（有表单）"
	new_btn.pressed.connect(_action_new_plan)
	erow.add_child(new_btn)
	var esmall := UIKit.label("还没有方案：打开已有开发计划，或从空白新建", 11, UIKit.FAINT)
	esmall.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ev.add_child(esmall)


# ===========================================================================
# 栏 2：编辑（有表单 = 节点图 + 底部工具条 + 参考图/标注抽屉；无表单 = 三个入口）
# ===========================================================================

func _build_tab_edit(body: VBoxContainer) -> void:
	var wrap := Control.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrap.custom_minimum_size = Vector2(0, 360)
	body.add_child(wrap)
	_tab_panels["edit"] = wrap

	_flow_edit = LabFlow.new()
	wrap.add_child(_flow_edit)
	_flow_edit.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flow_edit.node_clicked.connect(_on_flow_node_clicked)
	_flow_edit.node_moved.connect(_on_flow_node_moved)
	_flow_edit.blank_clicked.connect(_on_flow_blank_clicked)

	# 选中节点的小编辑条（改名 / 副标题 / 删除）
	_node_editor = UIKit.panel(UIKit.CARD2, 10, UIKit.BORDER, 1, Vector4(10, 8, 10, 8))
	_node_editor.anchor_left = 1.0
	_node_editor.anchor_right = 1.0
	_node_editor.anchor_top = 0.0
	_node_editor.anchor_bottom = 0.0
	_node_editor.offset_left = -480.0
	_node_editor.offset_top = 14.0
	_node_editor.offset_right = -14.0
	_node_editor.offset_bottom = 100.0
	wrap.add_child(_node_editor)
	var nev := VBoxContainer.new()
	nev.add_theme_constant_override("separation", 6)
	_node_editor.add_child(nev)
	var nerow1 := HBoxContainer.new()
	nerow1.add_theme_constant_override("separation", 6)
	nev.add_child(nerow1)
	_node_title_edit = UIKit.line_edit("节点标题（≤14 字）")
	_node_title_edit.max_length = 40
	_node_title_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_node_title_edit.text_changed.connect(_on_node_title_changed)
	nerow1.add_child(_node_title_edit)
	_node_del_btn = UIKit.button("删除节点", "ghost", true)
	_node_del_btn.tooltip_text = "删除当前选中的节点（与它相连的线一起删掉）"
	_node_del_btn.pressed.connect(_on_delete_node_pressed)
	nerow1.add_child(_node_del_btn)
	_node_sub_edit = UIKit.line_edit("副标题：一句话验收标准（可选）")
	_node_sub_edit.max_length = 80
	_node_sub_edit.text_changed.connect(_on_node_sub_changed)
	nev.add_child(_node_sub_edit)

	# 底部工具条：＋ 新建节点 / 连接 / 选择（可拖动）/ 参考图·标注 / AI
	_edit_toolbar = PanelContainer.new()
	_edit_toolbar.add_theme_stylebox_override("panel", UIKit.style(Color("#16181B"), 10, UIKit.BORDER, 1, Vector4(10, 8, 10, 8)))
	_edit_toolbar.anchor_left = 0.0
	_edit_toolbar.anchor_right = 1.0
	_edit_toolbar.anchor_top = 1.0
	_edit_toolbar.anchor_bottom = 1.0
	_edit_toolbar.offset_left = 10.0
	_edit_toolbar.offset_right = -10.0
	_edit_toolbar.offset_top = -64.0
	_edit_toolbar.offset_bottom = -10.0
	wrap.add_child(_edit_toolbar)
	var tools := HFlowContainer.new()
	tools.add_theme_constant_override("h_separation", 6)
	tools.add_theme_constant_override("v_separation", 4)
	_edit_toolbar.add_child(tools)
	var defs := [["new", "＋ 新建节点"], ["link", "连接"], ["select", "选择（可拖动）"], ["more", "参考图 / 标注"], ["ai", "AI"]]
	for d in defs:
		var k := str(d[0])
		var b := UIKit.button(str(d[1]), "secondary", true)
		b.custom_minimum_size = Vector2(0, 40)
		if k == "new":
			b.tooltip_text = "新建一个节点（自动选中，可在左上角改名）"
			b.pressed.connect(_on_new_node_pressed)
		elif k == "link":
			b.tooltip_text = "连接模式：依次点两个节点（先起点，再终点）画箭头"
			b.pressed.connect(_on_tool_pressed.bind("link"))
		elif k == "select":
			b.tooltip_text = "选择模式：按住节点拖动位置，点节点选中"
			b.pressed.connect(_on_tool_pressed.bind("select"))
		elif k == "more":
			b.tooltip_text = "展开 / 收起：参考图、标注、补充描述与项目规格"
			b.pressed.connect(_toggle_more)
		else:
			b.tooltip_text = "切到 AI 栏：对话拆步骤 / 查范围 / 改顺序"
			b.pressed.connect(_on_tool_pressed.bind("ai"))
		tools.add_child(b)
		_tool_btns[k] = b
	_more_toggle_btn = _tool_btns["more"]

	# 无表单 · 编辑：三个大入口（插图上传 / AI 生成 / 空白画布）
	_quick_panel = Control.new()
	wrap.add_child(_quick_panel)
	_quick_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var qbg := ColorRect.new()
	qbg.color = Color(10.0 / 255.0, 11.0 / 255.0, 13.0 / 255.0, 0.94)
	qbg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_quick_panel.add_child(qbg)
	qbg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var qcenter := CenterContainer.new()
	_quick_panel.add_child(qcenter)
	qcenter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var qv := VBoxContainer.new()
	qv.add_theme_constant_override("separation", 10)
	qv.alignment = BoxContainer.ALIGNMENT_CENTER
	qcenter.add_child(qv)
	var qt := UIKit.label("编辑", 12, UIKit.MUTED)
	qt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	qv.add_child(qt)
	var q_upload := UIKit.button("插图上传", "secondary", true)
	q_upload.custom_minimum_size = Vector2(220, 46)
	q_upload.tooltip_text = "选一张参考图 / 拍照，切回「有表单」后可让 AI 标注成节点"
	q_upload.pressed.connect(_on_quick_upload_pressed)
	qv.add_child(q_upload)
	var q_ai := UIKit.button("AI 生成", "secondary", true)
	q_ai.custom_minimum_size = Vector2(220, 46)
	q_ai.tooltip_text = "切到 AI 栏，用一句话让 AI 拆成流程节点"
	q_ai.pressed.connect(_on_quick_ai_pressed)
	qv.add_child(q_ai)
	var q_blank := UIKit.button("空白画布", "secondary", true)
	q_blank.custom_minimum_size = Vector2(220, 46)
	q_blank.tooltip_text = "只留一张空白画布（没有工具栏、没有表单）"
	q_blank.pressed.connect(_on_quick_blank_pressed)
	qv.add_child(q_blank)
	var qsmall := UIKit.label("无表单：没有工具栏、没有节点表单，只有三个入口", 11, UIKit.FAINT)
	qsmall.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	qv.add_child(qsmall)
	_blank_hint = UIKit.label("空白画布 · 没有工具栏（切回「有表单」再编辑）", 11, UIKit.FAINT)
	_blank_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_blank_hint.anchor_left = 0.0
	_blank_hint.anchor_right = 1.0
	_blank_hint.anchor_top = 1.0
	_blank_hint.anchor_bottom = 1.0
	_blank_hint.offset_top = -34.0
	_blank_hint.offset_bottom = -12.0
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
		le.custom_minimum_size = Vector2(200, 34)
		le.text_submitted.connect(func(_t): _save_spec())
		col.add_child(le)
		spec_edits[key] = le
		spec_grid.add_child(col)
	spec_box.add_child(spec_grid)
	var spec_save := UIKit.button("保存项目规格（AI 每轮按它工作）", "secondary", true)
	spec_save.pressed.connect(_save_spec)
	spec_box.add_child(spec_save)
	spec_v.add_child(spec_box)
	mcontent.add_child(spec_panel)

	# ---- 参考图 / 灵感 ----
	var img_panel := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(12, 10, 12, 10))
	var img_v := UIKit.vbox(6)
	img_panel.add_child(img_v)
	var img_head := UIKit.flow(6, 4)
	img_head.add_child(UIKit.label("参考图 / 灵感", 13, UIKit.TEXT))
	img_head.add_child(UIKit.label("拍照或选一张草图 / 截图 / 笔记，在图上标点或让 AI 标注", 11, UIKit.FAINT))
	img_v.add_child(img_head)
	var img_row := UIKit.flow(6, 4)
	var pick_btn := UIKit.button("选择图片 / 拍照", "primary", true)
	pick_btn.custom_minimum_size = Vector2(128, 36)
	pick_btn.tooltip_text = "从相册 / 相机 / 磁盘选择 png、jpg、webp、bmp 图片（Android 会打开系统选择器，可选拍照）"
	pick_btn.pressed.connect(_open_image_dialog)
	img_row.add_child(pick_btn)
	path_edit = UIKit.line_edit("或粘贴图片路径（res:// 或磁盘绝对路径），回车加载")
	path_edit.custom_minimum_size = Vector2(240, 34)
	path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_edit.text_submitted.connect(func(_t): _load_from_path_edit())
	img_row.add_child(path_edit)
	var load_btn := UIKit.button("载入", "secondary", true)
	load_btn.pressed.connect(_load_from_path_edit)
	img_row.add_child(load_btn)
	var clear_btn := UIKit.button("清除图片", "ghost", true)
	clear_btn.tooltip_text = "只清除参考图；标注与流程保留"
	clear_btn.pressed.connect(_clear_image)
	img_row.add_child(clear_btn)
	img_v.add_child(img_row)
	img_hint = UIKit.label("", 11, UIKit.FAINT, true)
	img_v.add_child(img_hint)
	canvas = LabCanvas.new()
	canvas.custom_minimum_size = Vector2(0, 300)
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.tooltip_text = "点图上的编号可选中标注；点「＋ 加标注点」后点图新增标注"
	canvas.marker_selected.connect(_on_marker_selected)
	canvas.canvas_clicked.connect(_on_canvas_clicked)
	img_v.add_child(canvas)
	var tool_row := UIKit.flow(6, 4)
	add_pin_btn = UIKit.button("＋ 加标注点", "tab")
	add_pin_btn.toggle_mode = true
	add_pin_btn.custom_minimum_size = Vector2(110, 34)
	add_pin_btn.tooltip_text = "打开后点一下参考图即可新增一个带编号的标注点"
	add_pin_btn.toggled.connect(_on_add_pin_toggled)
	tool_row.add_child(add_pin_btn)
	ai_btn = UIKit.button("AI 标注此图", "primary", true)
	ai_btn.custom_minimum_size = Vector2(112, 36)
	ai_btn.tooltip_text = "把参考图 + 描述发给 AI，自动标出关键位置并给出开发步骤（需要已配置支持看图的模型）"
	ai_btn.pressed.connect(_on_ai_annotate_pressed)
	tool_row.add_child(ai_btn)
	var hint2 := UIKit.label("标注可点选后在下方改标签 / 说明；AI 标注需要模型支持图片输入", 11, UIKit.FAINT, true)
	tool_row.add_child(hint2)
	img_v.add_child(tool_row)
	ann_editor = UIKit.vbox(4)
	ann_editor.visible = false
	var ae_row := UIKit.flow(6, 4)
	ae_row.add_child(UIKit.label("所选标注", 11, UIKit.MUTED))
	ann_label_edit = UIKit.line_edit("标签（≤12 字）")
	ann_label_edit.custom_minimum_size = Vector2(130, 32)
	ann_label_edit.max_length = 24
	ann_label_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ann_label_edit.text_changed.connect(_on_ann_label_changed)
	ae_row.add_child(ann_label_edit)
	ann_note_edit = UIKit.line_edit("说明：这里是什么 / 开发上要注意什么")
	ann_note_edit.custom_minimum_size = Vector2(220, 32)
	ann_note_edit.max_length = 120
	ann_note_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ann_note_edit.text_changed.connect(_on_ann_note_changed)
	ae_row.add_child(ann_note_edit)
	var ann_del_btn := UIKit.button("删除此标注", "ghost", true)
	ann_del_btn.pressed.connect(func(): _delete_ann(_sel_ann))
	ae_row.add_child(ann_del_btn)
	ann_editor.add_child(ae_row)
	img_v.add_child(ann_editor)
	ann_empty_lbl = UIKit.label("还没有标注：点「＋ 加标注点」后点参考图，或点「AI 标注此图」。", 11, UIKit.FAINT, true)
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
	desc_edit.placeholder_text = "用一两句话补充目标 / 玩法 / 卡点（可选，AI 标注与整理流程都会参考）"
	desc_edit.custom_minimum_size = Vector2(0, 58)
	desc_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	desc_edit.text_changed.connect(_on_desc_changed)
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
	_chat_empty = UIKit.label("无表单 · 还没有对话\n直接在下面输入想法，AI 会帮你拆成流程节点", 12, UIKit.MUTED)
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
	_chat_input.placeholder_text = "问当前方案：拆步骤 / 查范围 / 改顺序…（Enter 发送，Shift+Enter 换行）"
	_chat_input.custom_minimum_size = Vector2(0, 46)
	_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_chat_input.add_theme_font_size_override("font_size", 13)
	_chat_input.gui_input.connect(_on_chat_input_gui)
	crow.add_child(_chat_input)
	_chat_send = UIKit.button("A", "primary", true)
	_chat_send.custom_minimum_size = Vector2(46, 46)
	_chat_send.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_chat_send.tooltip_text = "发送（Enter）"
	_chat_send.pressed.connect(_on_chat_send)
	crow.add_child(_chat_send)
	_chat_hint = UIKit.label("回答会带上当前节点图、标注与项目规格；模型在 设置 → 模型 里配置", 10, UIKit.FAINT)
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
	flow_btn.tooltip_text = "让 AI 根据标注和描述整理出按依赖排序的开发步骤（覆盖当前步骤，可撤销）"
	flow_btn.pressed.connect(_on_ai_flow_pressed)
	flow_head.add_child(flow_btn)
	var add_step_btn := UIKit.button("＋ 添加步骤", "secondary", true)
	add_step_btn.tooltip_text = "手动加一步；节点图还是示例时会跟着步骤同步"
	add_step_btn.pressed.connect(_add_step)
	flow_head.add_child(add_step_btn)
	var export_btn := UIKit.button("导出 Markdown", "secondary", true)
	export_btn.tooltip_text = "把参考图路径、标注、节点图与流程导出到项目根目录 dev_plan.md"
	export_btn.pressed.connect(_export_md)
	flow_head.add_child(export_btn)
	flow_v.add_child(flow_head)
	steps_hint = UIKit.label("还没有流程步骤：点「AI 整理流程」，或「＋ 添加步骤」自己写。", 11, UIKit.FAINT, true)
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
	guard_check.tooltip_text = "开启后，AI 想加超出范围的功能时先提醒风险；配置来自「设置」与下方守则"
	guard_check.toggled.connect(_on_guard_toggled)
	rule_head.add_child(guard_check)
	var rule_hint := UIKit.label("点亮一条代表本轮已做到；守则随系统提示每轮注入 AI", 11, UIKit.FAINT, true)
	rule_head.add_child(rule_hint)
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
	var nsmall := UIKit.label("切回「有表单」（有方案）后，这里记录步骤 / 标注 / 守则进度与过程计数", 11, UIKit.FAINT, true)
	nsmall.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nv.add_child(nsmall)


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
	if tab != "edit":
		_set_more_open(false)
	_refresh_all()


func _on_form_seg_pressed(on: bool) -> void:
	_set_with_form(on)


func _set_with_form(on: bool) -> void:
	if _with_form == on:
		_refresh_all()
		return
	_with_form = on
	if not on:
		_blank = false
		_edit_tool = "select"
		_link_from = ""
		_set_more_open(false)
	else:
		_blank = false
	_refresh_all()
	_save_data()
	notify.emit("有表单：正常开发界面（节点图 + 侧边按钮 / 工具条 / 输入框 / 统计）" if on else "无表单：空态（默认：无计划 / 打开一个 / 新建一个；编辑：插图上传 / AI 生成 / 空白画布）")


func _on_rail_pressed(k: String) -> void:
	if k == "stats":
		_set_dev_tab("stats")
	elif k == "edit":
		_set_dev_tab("edit")
	else:
		# 想法暂存区：不立刻加进范围，先记到补充描述里
		notify.emit("「想法」暂存区：把新点子先写进补充描述（编辑 → 参考图 / 标注），不立刻加进范围")


func _on_quick_upload_pressed() -> void:
	if texture == null:
		_open_image_dialog()
		notify.emit("插图上传：选一张参考图；选好后切回「有表单」让 AI 标注成节点")
	else:
		_set_with_form(true)
		_set_dev_tab("edit")
		_set_more_open(true)
		notify.emit("插图上传：参考图已就绪，可点「AI 标注此图」识别成标注与节点")


func _on_quick_ai_pressed() -> void:
	_set_dev_tab("ai")


func _on_quick_blank_pressed() -> void:
	_blank = true
	_edit_tool = "select"
	_link_from = ""
	_sel_node = ""
	nodes = []
	edges = []
	_nodes_auto = false
	_refresh_all()
	_save_data()
	notify.emit("空白画布：现在只有一张画布（切回「有表单」再编辑）")


func _on_tool_pressed(k: String) -> void:
	if k == "ai":
		_set_dev_tab("ai")
		return
	if k == "more":
		_toggle_more()
		return
	_edit_tool = k
	_link_from = ""
	_sel_node = "" if k == "link" else _sel_node
	_refresh_all()
	if k == "link":
		notify.emit("连接模式：依次点两个节点（先起点，再终点）")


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
	_edit_tool = "select"
	_refresh_all()
	notify.emit("已新建节点：可拖动位置；在左上角改名 / 写验收标准；选「连接」再依次点两个节点画箭头")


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
	notify.emit("已删除节点（相连的线一起删掉）")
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
	if _dev_tab == "edit" and _with_form and _edit_tool == "link":
		if _link_from == "":
			_link_from = id
			_refresh_flows()
			notify.emit("已选起点，再点另一个节点完成连线")
		elif _link_from == id:
			_link_from = ""
			_refresh_flows()
		else:
			var a := _link_from
			_link_from = ""
			var ok := _add_edge(a, id)
			_sel_node = id
			_refresh_all()
			_save_data()
			notify.emit("已连线" if ok else "这两个节点已经连过了")
		return
	_sel_node = id
	_link_from = ""
	_refresh_all()


func _on_flow_blank_clicked() -> void:
	if _dev_tab == "edit" and _with_form and _edit_tool == "link":
		_link_from = ""
	elif _sel_node != "" or _link_from != "":
		_sel_node = ""
		_link_from = ""
	_refresh_all()


func _on_flow_node_moved(id: String, _nx: float, _ny: float) -> void:
	_nodes_auto = false
	_bump("edits")
	_refresh_all()
	_save_data()


func _refresh_node_editor() -> void:
	if _node_editor == null or not is_instance_valid(_node_editor):
		return
	var n: Dictionary = _find_node(_sel_node) if _sel_node != "" else {}
	var show: bool = _dev_tab == "edit" and _with_form and not n.is_empty()
	_node_editor.visible = show
	if show:
		_building = true
		_node_title_edit.text = str(n.get("title", ""))
		_node_sub_edit.text = str(n.get("sub", ""))
		_building = false


# ---------------------------------------------------------------------------
# 无表单：打开一个 / 新建一个 / 从文件读计划
# ---------------------------------------------------------------------------

func _action_open_plan() -> void:
	if plan_dialog != null and is_instance_valid(plan_dialog):
		plan_dialog.popup_centered_ratio(0.6)


func _on_plan_file_selected(path: String) -> void:
	if not FileAccess.file_exists(path):
		notify.emit("找不到计划文件：" + path)
		return
	var d = Util.read_json(path, {})
	if typeof(d) != TYPE_DICTIONARY:
		notify.emit("这个文件不是开发计划（lab.json）")
		return
	var ok := api_import_plan(d)
	if ok:
		if _data_path() != "" and path != _data_path():
			_save_data()
		notify.emit("已打开计划：" + path.get_file())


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
	_edit_tool = "select"
	_link_from = ""
	_reset_sample_nodes()
	_dev_tab = "default"
	_refresh_all()
	_save_data()
	notify.emit("已新建方案（切到有表单）：开始做 → ? → 通过只是示范，可改名 / 新建 / 删除")


# ---------------------------------------------------------------------------
# 总刷新
# ---------------------------------------------------------------------------

func _refresh_flows() -> void:
	if _flow_default != null and is_instance_valid(_flow_default):
		_flow_default.set_state(nodes, edges, _sel_node, _link_from, "select", false)
	if _flow_edit != null and is_instance_valid(_flow_edit):
		_flow_edit.set_state(nodes, edges, _sel_node, _link_from, _edit_tool, _dev_tab == "edit" and _with_form)


func _refresh_thumb() -> void:
	if _thumb_tex != null and is_instance_valid(_thumb_tex):
		_thumb_tex.texture = texture
	if _thumb_lbl != null and is_instance_valid(_thumb_lbl):
		_thumb_lbl.visible = texture == null
	if _img_count_lbl != null and is_instance_valid(_img_count_lbl):
		_img_count_lbl.text = "图 %d 次" % int(stats.get("exports", 0))


func _refresh_edit_chrome() -> void:
	var show_tb: bool = _dev_tab == "edit" and _with_form and not _blank
	if _edit_toolbar != null and is_instance_valid(_edit_toolbar):
		_edit_toolbar.visible = show_tb
	if _quick_panel != null and is_instance_valid(_quick_panel):
		_quick_panel.visible = _dev_tab == "edit" and not _with_form and not _blank
	if _blank_hint != null and is_instance_valid(_blank_hint):
		_blank_hint.visible = _dev_tab == "edit" and not _with_form and _blank
	# 编辑栏的节点图画布：有表单 或 空白画布时显示
	if _flow_edit != null and is_instance_valid(_flow_edit):
		_flow_edit.visible = _dev_tab == "edit" and (_with_form or _blank)
		var mb: int = 82 if show_tb else 0
		_flow_edit.offset_bottom = -float(mb)
	for k in _tool_btns.keys():
		var b: Button = _tool_btns[k]
		if b == null or not is_instance_valid(b):
			continue
		if k == "select" or k == "link":
			if _edit_tool == k:
				UIKit.set_tab_active(b)
			else:
				UIKit.set_tab_inactive(b)
		if k == "new":
			b.disabled = false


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
	if _form_on_btn != null and is_instance_valid(_form_on_btn):
		if _with_form:
			UIKit.set_tab_active(_form_on_btn)
		else:
			UIKit.set_tab_inactive(_form_on_btn)
	if _form_off_btn != null and is_instance_valid(_form_off_btn):
		if _with_form:
			UIKit.set_tab_inactive(_form_off_btn)
		else:
			UIKit.set_tab_active(_form_off_btn)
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
	if _blank_hint != null:
		_blank_hint.text = "空白画布 · 没有工具栏（切回「有表单」再编辑）" if nodes.is_empty() else "空白画布（切回「有表单」再编辑）"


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
		notify.emit("还没有配置模型：请打开 设置 → 模型")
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
		notify.emit("AI 调用失败：" + Util.truncate(err, 60))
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
		_chat_hint.text = "AI 正在想…" if on else "回答会带上当前节点图、标注与项目规格；模型在 设置 → 模型 里配置"
	if status_lbl != null and on:
		status_lbl.text = "AI 正在回复…"


func _build_chat_messages() -> Array:
	var ctx: PackedStringArray = []
	var design: Dictionary = app.config_store.config.get("design", {}) if app != null else {}
	ctx.append("当前项目规格：分辨率 %s；Tile %s；核心循环 %s；像素规格 %s" % [str(design.get("resolution", "")), str(design.get("tile_size", "")), str(design.get("core_loop", "")), str(design.get("style", ""))])
	if summary != "":
		ctx.append("目标：" + summary)
	if desc_text != "":
		ctx.append("用户补充描述：" + desc_text)
	if nodes.is_empty():
		ctx.append("节点图：（空）")
	else:
		var parts: PackedStringArray = []
		for n in nodes:
			if typeof(n) != TYPE_DICTIONARY:
				continue
			parts.append("%s%s%s" % [str(n.get("title", "")), ("（" + str(n.get("sub", "")) + "）") if str(n.get("sub", "")) != "" else "", "［示例］" if bool(n.get("sample", false)) else ""])
		ctx.append("节点图（%d 个节点）：%s" % [nodes.size(), "、".join(parts)])
		if not edges.is_empty():
			var ep: PackedStringArray = []
			for e in edges:
				if typeof(e) == TYPE_ARRAY and (e as Array).size() >= 2:
					var a: Dictionary = _find_node(str(e[0]))
					var b: Dictionary = _find_node(str(e[1]))
					ep.append("%s→%s" % [str(a.get("title", str(e[0]))), str(b.get("title", str(e[1])))])
			ctx.append("连线：" + " · ".join(ep))
	if not annotations.is_empty():
		var ap: PackedStringArray = []
		for i in range(annotations.size()):
			var a2: Dictionary = annotations[i]
			ap.append("%d. %s%s" % [i + 1, str(a2.get("label", "")), (" — " + str(a2.get("note", ""))) if str(a2.get("note", "")) != "" else ""])
		ctx.append("参考图标注：" + "；".join(ap))
	var notes: Array = _rules_list()
	if not notes.is_empty():
		ctx.append("范围守则（七宗罪）：" + "；".join(notes.map(func(x): return str(x))))
	var messages: Array = [{"role": "system", "content": AI_CHAT_SYSTEM + "\n\n【当前方案】\n" + "\n".join(ctx)}]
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
	lbl.custom_minimum_size = Vector2(clampf(maxw + 6.0, 56.0, UIKit.sc(480.0)), 0)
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
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_ESCAPE:
			if _add_mode:
				add_pin_btn.set_pressed_no_signal(false)
				_on_add_pin_toggled(false)
				get_viewport().set_input_as_handled()
				return
			if _more_open:
				_set_more_open(false)
				get_viewport().set_input_as_handled()
				return
			if _dev_tab == "edit" and _with_form and _edit_tool == "link":
				_edit_tool = "select"
				_link_from = ""
				_refresh_all()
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
	notify.emit(text)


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
		notify.emit("先填写图片路径，或点「选择图片 / 拍照」")
		return
	_set_image(raw)


func _set_image(raw_path: String) -> void:
	var abs_path := Util.expand_user_path(raw_path)
	if not FileAccess.file_exists(abs_path):
		img_hint.text = "找不到图片：" + raw_path
		notify.emit("找不到图片：" + raw_path)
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
		notify.emit("无法读取图片：" + abs_path.get_file())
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
		notify.emit("参考图已载入：%d×%d" % [img.get_width(), img.get_height()])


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
	notify.emit("已清除参考图")


func _refresh_image_ui() -> void:
	if img_hint == null:
		return
	if texture != null:
		var dims: String = "%d×%d" % [texture.get_width(), texture.get_height()]
		img_hint.text = "当前参考图：%s · %s（图上的编号可点选；用「＋ 加标注点」补充标注）" % [image_path.get_file() if image_path != "" else "图片", dims]
	elif image_path != "":
		img_hint.text = "上次的参考图找不到了：%s（请重新选择）" % image_path
	else:
		img_hint.text = "支持 png / jpg / webp / bmp；也可在项目 res:// 里放好图片后直接填路径。"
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
		notify.emit("先选择一张参考图，再加标注点")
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
		b.custom_minimum_size = Vector2(0, 32)
		b.add_theme_font_size_override("font_size", 11)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.tooltip_text = str(a.get("note", ""))
		b.pressed.connect(_on_marker_selected.bind(i))
		row.add_child(b)
		_ann_row_btns.append(b)
		var del := UIKit.button("✕", "ghost", true)
		del.custom_minimum_size = Vector2(34, 30)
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
		up.custom_minimum_size = Vector2(36, 30)
		up.disabled = i == 0
		up.tooltip_text = "上移（更早做）"
		up.pressed.connect(_move_step.bind(i, -1))
		head.add_child(up)
		var down := UIKit.button("↓", "secondary", true)
		down.custom_minimum_size = Vector2(36, 30)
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
	notify.emit("已删除步骤 #%d" % (i + 1))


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
	if app == null or spec_edits.is_empty():
		return
	var design: Dictionary = app.config_store.config.get("design", {})
	_building = true
	for f in SPEC_FIELDS:
		var key := str(f[0])
		if spec_edits.has(key) and spec_edits[key] != null and is_instance_valid(spec_edits[key]):
			(spec_edits[key] as LineEdit).text = str(design.get(key, ""))
	if guard_check != null and is_instance_valid(guard_check):
		guard_check.set_pressed_no_signal(bool(app.config_store.config.get("board", {}).get("guard_mode", true)))
	_building = false


func _save_spec() -> void:
	if app == null:
		return
	if not app.config_store.config.has("design"):
		app.config_store.config["design"] = {}
	for f in SPEC_FIELDS:
		var key := str(f[0])
		if spec_edits.has(key) and spec_edits[key] != null and is_instance_valid(spec_edits[key]):
			app.config_store.config["design"][key] = (spec_edits[key] as LineEdit).text.strip_edges()
	app.save_config()
	status_lbl.text = "项目规格已保存"
	notify.emit("项目规格已保存，AI 下一轮按它工作")


func _on_guard_toggled(on: bool) -> void:
	if _building or app == null:
		return
	if typeof(app.config_store.config.get("board", null)) != TYPE_DICTIONARY:
		app.config_store.config["board"] = {}
	app.config_store.config["board"]["guard_mode"] = on
	app.save_config()
	status_lbl.text = "范围守门：" + ("开" if on else "关")
	notify.emit("范围守门已开启" if on else "范围守门已关闭")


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
		rules_box.add_child(UIKit.label("还没有守则：可在 设置 或 设计 里添加文字提醒。", 11, UIKit.FAINT, true))
		return
	for i in range(notes.size()):
		var text := str(notes[i])
		var b := UIKit.button("", "tab")
		b.custom_minimum_size = Vector2(0, 34)
		b.add_theme_font_size_override("font_size", 11)
		b.toggle_mode = true
		b.button_pressed = rules_done.has(text)
		b.tooltip_text = "点一下切换「已做到」；守则随系统提示注入 AI"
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
		notify.emit("先选择一张参考图，或在描述框写下你的想法")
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
		notify.emit("先加几个标注或写下描述，再让 AI 整理流程")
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
	lines.append("项目规格：分辨率 %s；Tile %s；核心循环 %s；像素规格 %s" % [str(design.get("resolution", "")), str(design.get("tile_size", "")), str(design.get("core_loop", "")), str(design.get("style", ""))])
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
		notify.emit("还没有配置模型：请打开 设置 → 模型")
		return
	_set_busy(true, "AI 正在看参考图并标注…" if kind == "annotate" else "AI 正在整理开发流程…", kind)
	_bump("feedback")
	var messages := _build_ai_messages(kind)
	var res: Dictionary = await app.providers.chat(app.config_store.primary_profile_id(), messages, [], 1500, "primary")
	_set_busy(false, "", kind)
	if not bool(res.get("ok", false)):
		var err := str(res.get("error", "未知错误"))
		notify.emit("AI 调用失败：" + Util.truncate(err, 60))
		status_lbl.text = "AI 调用失败：" + Util.truncate(err, 48)
		return
	var msg: Dictionary = res.get("message", {})
	var content := str(msg.get("content", ""))
	var parsed = _parse_ai_json(content)
	if typeof(parsed) != TYPE_DICTIONARY:
		status_lbl.text = "AI 返回内容无法解析为 JSON"
		notify.emit("AI 返回格式无法解析，请重试或换一个支持看图的模型")
		return
	_apply_ai_result(parsed, kind)
	_refresh_all()
	status_lbl.text = "AI 标注完成 · %d 个标注 / %d 步" % [annotations.size(), steps.size()]
	notify.emit("AI 已标注 %d 处，整理 %d 个步骤" % [annotations.size(), steps.size()])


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
		notify.emit("无法写入：" + out_path)
		return
	f.store_string("\n".join(lines))
	f.close()
	_exported = true
	stats["exports"] = int(stats.get("exports", 0)) + 1
	_refresh_stats()
	_refresh_thumb()
	_save_data()
	status_lbl.text = "已导出 dev_plan.md"
	notify.emit("已导出开发计划：dev_plan.md（项目根目录）")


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

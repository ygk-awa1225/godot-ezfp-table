# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 设置页：模型与计费、全部插件（模块开关 + 界面 / 字体 / 后台）、权限与高危（AI 权限档位 + 插件修改开放）、AI 功能开关、MCP、资源导入。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const ConfigStore = preload("res://addons/tablet_forge_core/core/config.gd")
const McpDocs = preload("res://addons/tablet_forge_core/core/mcp_docs.gd")
const Version = preload("res://addons/tablet_forge_core/version.gd")
const Security = preload("res://addons/tablet_forge_core/core/security.gd")

signal notify(text: String)
signal config_changed

const SECTIONS := [
	["models", "模型与计费"],
	["prompt", "系统注入"],
	["limits", "预算/上下文"],
	["background", "全部插件"],
	["security", "权限与高危"],
	["plugins", "AI 功能开关"],
	["vcmds", "虚拟命令"],
	["mcp", "MCP"],
	["import", "资源导入"],
	["art", "画板"],
	["update", "安装更新"],
	["about", "关于"]
]

var app
var section: String = "models"
var section_btns: Dictionary = {}
var scroll: ScrollContainer
var content: VBoxContainer

# 模型
var m_profile_opt: OptionButton
var m_profile_ids: Array = []
var m_label: LineEdit
var m_base: LineEdit
var m_proto_opt: OptionButton
var m_proto_ids: Array = []
var m_tpl_opt: OptionButton
var m_model: LineEdit
var m_key: LineEdit
var m_timeout: SpinBox
var m_price_in: SpinBox
var m_price_cached: SpinBox
var m_price_out: SpinBox
var m_peak_opt: OptionButton
var m_peak_mult: SpinBox
var m_helper_check: CheckBox
var m_helper_opt: OptionButton
var m_helper_ids: Array = []
var m_helper_steps: SpinBox
var m_currency: LineEdit
var m_status: Label
var prompt_edit: TextEdit
var prompt_status: Label
var _mcp_docs_open: bool = false
var m_key_hint: Label
var model_form_box: VBoxContainer

# 权限
var sec_outside_opt: OptionButton
var sec_ai_perm_opt: OptionButton
var sec_ai_perm_desc: Label
var sec_plugin_edit_check: CheckBox
var sec_plugin_checks: Dictionary = {}
var sec_hr: Dictionary = {}
var sec_ttl: SpinBox

# MCP
var mcp_list_box: VBoxContainer
var mcp_edit_id: String = ""
var mcp_id_edit: LineEdit
var mcp_name_edit: LineEdit
var mcp_url_edit: LineEdit
var mcp_token_edit: LineEdit
var mcp_enabled_check: CheckBox
var mcp_form_title: Label
var mcp_status: Label

# 虚拟命令
var vcmd_edit_id: String = ""
var vcmd_name_edit: LineEdit
var vcmd_input_edit: TextEdit
var vcmd_perm_checks: Dictionary = {}
var vcmd_list_box: VBoxContainer
var vcmd_form_title: Label

# 安装更新
var up_repo_edit: LineEdit
var up_branch_edit: LineEdit
var up_status_lbl: Label
var up_detail_lbl: Label
var up_check_btn: Button
var up_install_btn: Button
var up_cancel_btn: Button
var up_install_confirm: ConfirmationDialog

# 导入
var imp_url: LineEdit
var imp_dest: LineEdit
var imp_extract: CheckBox
var imp_overwrite: CheckBox
var imp_status: Label
var imp_btn: Button
var local_dest: LineEdit
var local_status: Label
var import_dialog: FileDialog
var _import_busy: bool = false


func build(p_app) -> void:
	app = p_app
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	# 标签栏：自动换行的流式布局，窄停靠栏里每个设置分区都完整可见，不会被右缘裁掉。
	var nav := UIKit.flow(5, 4)
	nav.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for item in SECTIONS:
		var b := UIKit.button(str(item[1]), "tab")
		b.pressed.connect(_set_section.bind(str(item[0])))
		nav.add_child(b)
		section_btns[item[0]] = b
	add_child(nav)
	scroll = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	content = UIKit.vbox(10)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	app.mcp.changed.connect(_on_mcp_changed)
	if not app.update_state_changed.is_connected(_on_update_state):
		app.update_state_changed.connect(_on_update_state)
	if app.updater != null and not app.updater.progress.is_connected(_on_update_progress):
		app.updater.progress.connect(_on_update_progress)
	_set_section("models")


func _set_section(name: String) -> void:
	section = name
	for k in section_btns.keys():
		if k == name:
			UIKit.set_tab_active(section_btns[k])
		else:
			UIKit.set_tab_inactive(section_btns[k])
	_rebuild()


func _rebuild() -> void:
	UIKit.clear_children(content)
	mcp_list_box = null
	scroll.scroll_vertical = 0
	match section:
		"models": _build_models()
		"update": _build_update()
		"prompt": _build_prompt()
		"limits": _build_limits()
		"security": _build_security()
		"plugins": _build_plugins()
		"vcmds": _build_vcmds()
		"mcp": _build_mcp()
		"import": _build_import()
		"art": _build_art()
		"background": _build_background()
		"about": _build_about()


func _section_intro(title: String, desc: String) -> void:
	content.add_child(UIKit.label(title, 17, UIKit.TEXT))
	content.add_child(UIKit.label(desc, 12, UIKit.MUTED, true))


func _field_row(label_text: String, field: Control, hint: String = "") -> void:
	var v := UIKit.vbox(4)
	v.add_child(UIKit.label(label_text, 12, UIKit.TEXT2))
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(field)
	if hint != "":
		v.add_child(UIKit.label(hint, 11, UIKit.FAINT, true))
	content.add_child(v)


# ===========================================================================
# 系统注入（每轮系统提示固定追加的句子）
# ===========================================================================

func _build_prompt() -> void:
	_section_intro("系统注入", "每行一条，最多 40 条、每条 500 字。")
	var cur: Array = app.config_store.config.get("prompt", {}).get("injected_sentences", [])
	if typeof(cur) != TYPE_ARRAY:
		cur = []
	prompt_edit = TextEdit.new()
	prompt_edit.placeholder_text = "每行一条系统注入句子，例如：\n每次回复先给结论，再给必要的步骤。\n改动前先读相关文件，不要凭记忆猜代码。"
	prompt_edit.custom_minimum_size = Vector2(0, 180)
	prompt_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prompt_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	prompt_edit.text = _prompt_join(cur)
	UIKit.hook_virtual_keyboard(prompt_edit)
	content.add_child(prompt_edit)
	var btns := UIKit.flow(8, 6)
	var save_btn := UIKit.button("保存系统注入", "primary", true)
	save_btn.pressed.connect(_save_prompt)
	btns.add_child(save_btn)
	var reset_btn := UIKit.button("恢复内置示例", "ghost", true)
	reset_btn.pressed.connect(func():
		var def: Array = ConfigStore.default_config().get("prompt", {}).get("injected_sentences", [])
		if prompt_edit != null and is_instance_valid(prompt_edit):
			prompt_edit.text = _prompt_join(def)
		notify.emit("已填入内置示例，点「保存系统注入」后生效")
	)
	btns.add_child(reset_btn)
	var clear_btn := UIKit.button("清空", "ghost", true)
	clear_btn.pressed.connect(func():
		if prompt_edit != null and is_instance_valid(prompt_edit):
			prompt_edit.text = ""
	)
	btns.add_child(clear_btn)
	content.add_child(btns)
	prompt_status = UIKit.label("当前生效 %d 条。" % cur.size(), 11, UIKit.FAINT, true)
	content.add_child(prompt_status)
	content.add_child(UIKit.label("随每轮系统提示注入；与硬性规则冲突时以硬性规则为准。", 11, UIKit.ACCENT, true))


func _prompt_join(arr: Array) -> String:
	var out := ""
	for i in range(arr.size()):
		if i > 0:
			out += "\n"
		out += str(arr[i])
	return out


func _save_prompt() -> void:
	if prompt_edit == null or not is_instance_valid(prompt_edit):
		return
	var lines: Array = []
	for raw in prompt_edit.text.split("\n"):
		var line := str(raw).strip_edges()
		if line == "":
			continue
		if line.length() > 500:
			line = line.substr(0, 500)
		lines.append(line)
		if lines.size() >= 40:
			break
	if not app.config_store.config.has("prompt") or typeof(app.config_store.config.get("prompt")) != TYPE_DICTIONARY:
		app.config_store.config["prompt"] = {}
	app.config_store.config["prompt"]["injected_sentences"] = lines
	app.save_config()
	if prompt_status != null and is_instance_valid(prompt_status):
		prompt_status.text = "当前生效 %d 条。" % lines.size()
	if prompt_edit != null and is_instance_valid(prompt_edit):
		prompt_edit.text = _prompt_join(lines)
	notify.emit("系统注入已保存（%d 条），下一轮对话起生效" % lines.size())
	config_changed.emit()


# ===========================================================================
# 模型与计费
# ===========================================================================

func _build_models() -> void:
	_section_intro("模型与计费", "OpenAI 兼容接口；单价仅用于本地估算。")
	var profiles: Dictionary = app.config_store.config.get("providers", {}).get("profiles", {})
	m_profile_ids = profiles.keys()
	var pick := UIKit.flow(8, 6)
	pick.add_child(UIKit.label("编辑配置", 12, UIKit.MUTED))
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_profile_opt = UIKit.option_button()
	m_profile_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_profile_opt.custom_minimum_size = Vector2(150, 40)
	for pid in m_profile_ids:
		var prof: Dictionary = profiles[pid]
		m_profile_opt.add_item("%s（%s）%s" % [str(prof.get("label", pid)), pid, " · 当前主模型" if pid == app.config_store.primary_profile_id() else ""])
	m_profile_opt.select(maxi(0, m_profile_ids.find(app.config_store.primary_profile_id())))
	m_profile_opt.item_selected.connect(_on_model_profile_selected)
	pick.add_child(m_profile_opt)
	content.add_child(pick)
	model_form_box = UIKit.vbox(10)
	content.add_child(model_form_box)
	_populate_model_form(app.config_store.primary_profile_id())

	var save_btn := UIKit.button("保存模型与计费设置", "primary")
	save_btn.pressed.connect(_save_models)
	content.add_child(save_btn)
	m_status = UIKit.label("", 12, UIKit.MUTED, true)
	content.add_child(m_status)
	content.add_child(UIKit.hline())
	content.add_child(UIKit.label("省钱代理（只读子任务）", 14, UIKit.TEXT))
	content.add_child(UIKit.label("只读子任务交给第二个模型。", 12, UIKit.MUTED, true))
	m_helper_check = UIKit.check_box("启用省钱代理（ask_helper 工具）", bool(app.config_store.config.get("helper", {}).get("enabled", true)))
	content.add_child(m_helper_check)
	var hp := UIKit.flow(8, 6)
	hp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hp.add_child(UIKit.label("代理模型", 12, UIKit.MUTED))
	m_helper_opt = UIKit.option_button()
	m_helper_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_helper_opt.custom_minimum_size = Vector2(150, 40)
	m_helper_ids = profiles.keys()
	for pid in m_helper_ids:
		m_helper_opt.add_item("%s（%s）" % [str(profiles[pid].get("label", pid)), pid])
	m_helper_opt.select(maxi(0, m_helper_ids.find(app.config_store.helper_profile_id())))
	hp.add_child(m_helper_opt)
	hp.add_child(UIKit.label("最大步数", 12, UIKit.MUTED))
	m_helper_steps = UIKit.spin_box(1, 8, 1, int(app.config_store.config.get("helper", {}).get("max_steps", 4)))
	hp.add_child(m_helper_steps)
	content.add_child(hp)

	m_currency = UIKit.line_edit("$")
	m_currency.text = app.config_store.currency()
	m_currency.max_length = 4
	_field_row("计费显示符号", m_currency, "例如 $ 或 ¥。")


func _on_model_profile_selected(idx: int) -> void:
	if idx >= 0 and idx < m_profile_ids.size():
		_populate_model_form(str(m_profile_ids[idx]))


func _populate_model_form(pid: String) -> void:
	if model_form_box == null or not is_instance_valid(model_form_box):
		return
	UIKit.clear_children(model_form_box)
	var profile: Dictionary = app.config_store.profile(pid)
	# 用独立容器承载表单，切换编辑配置时只重填表单，不动整页
	var form: VBoxContainer = model_form_box
	var pricing: Dictionary = profile.get("pricing", {})
	var base_rates: Dictionary = pricing.get("off_peak", pricing.get("flat", {}))
	if typeof(base_rates) != TYPE_DICTIONARY:
		base_rates = {}
	# 服务商模板：只是把地址 / 协议 / 示例模型填进表单，仍需用户自己填 Key
	m_tpl_opt = UIKit.option_button()
	m_tpl_opt.custom_minimum_size = Vector2(0, 44)
	m_tpl_opt.add_item("从模板填充（可选）")
	for i in range(ConfigStore.VENDOR_TEMPLATES.size()):
		m_tpl_opt.add_item(str(ConfigStore.VENDOR_TEMPLATES[i][0]))
	m_tpl_opt.item_selected.connect(func(i: int):
		if i <= 0:
			return
		var tpl: Array = ConfigStore.VENDOR_TEMPLATES[i - 1]
		if m_base != null:
			m_base.text = str(tpl[1])
		if m_model != null and str(tpl[3]) != "":
			m_model.text = str(tpl[3])
		if m_label != null:
			m_label.text = str(tpl[0])
		_select_proto(str(tpl[2]))
		m_status.text = "已填入模板「%s」，请补上 API Key 后保存" % str(tpl[0])
	)
	_add_form_v(form, "服务商模板", m_tpl_opt)
	m_label = UIKit.line_edit("显示名称")
	m_label.text = str(profile.get("label", pid))
	_add_form_v(form, "显示名称", m_label)
	m_base = UIKit.line_edit("https://api.example.com/v1")
	m_base.text = str(profile.get("base_url", ""))
	_add_form_v(form, "Base URL（Anthropic 填到域名即可，本地服务留 127.0.0.1）", m_base)
	# 协议：决定用哪种请求 / 响应格式，同一套工具循环都能跑
	m_proto_opt = UIKit.option_button()
	m_proto_opt.custom_minimum_size = Vector2(0, 44)
	m_proto_ids = []
	var want_proto := str(profile.get("protocol", ""))
	if want_proto == "":
		want_proto = str(app.providers.protocol(profile))
	for i in range(ConfigStore.PROTOCOLS.size()):
		var it: Array = ConfigStore.PROTOCOLS[i]
		m_proto_opt.add_item(str(it[1]))
		m_proto_ids.append(str(it[0]))
		if str(it[0]) == want_proto:
			m_proto_opt.select(i)
	if m_proto_opt.selected < 0:
		m_proto_opt.select(0)
	_add_form_v(form, "接口协议", m_proto_opt)
	m_model = UIKit.line_edit("模型 ID，例如 deepseek-flash")
	m_model.text = str(profile.get("model", ""))
	_add_form_v(form, "模型 ID", m_model)
	m_key = UIKit.line_edit("粘贴 API Key（如 sk-…），留空保持现有 Key 不变", false)
	_add_form_v(form, "API Key", m_key)
	var ref := str(profile.get("api_key_ref", ""))
	var saved_secret: String = str(app.config_store.get_secret(ref)) if ref != "" else ""
	var has_key: bool = ref != "" and saved_secret != ""
	var default_hint: String = ("已保存 Key：%s（%d 位，已生效）；留空保持不变" % [_mask_secret(saved_secret), saved_secret.length()]) if has_key else ("此配置不需要 Key（本地服务）" if not bool(profile.get("require_key", false)) else "尚未保存 Key：粘贴后点下方「保存模型与计费」立即生效")
	m_key_hint = UIKit.label(default_hint, 11, UIKit.FAINT, true)
	form.add_child(m_key_hint)
	m_key.text_changed.connect(func(t: String):
		if m_key_hint == null or not is_instance_valid(m_key_hint):
			return
		var s := t.strip_edges()
		if s == "":
			m_key_hint.text = default_hint
		else:
			m_key_hint.text = "已填写 %d 位（%s）；点「保存模型与计费」后立即生效" % [s.length(), _mask_secret(s)]
	)
	if has_key:
		var clr := UIKit.button("清除已存 Key", "ghost", true)
		clr.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		clr.pressed.connect(_clear_profile_key.bind(pid, ref))
		form.add_child(clr)
	m_timeout = UIKit.spin_box(10, 600, 5, float(profile.get("timeout", 120)))
	_add_form_v(form, "请求超时（秒）", m_timeout)
	# 价格
	var price_row := UIKit.flow(8, 6)
	price_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_price_in = UIKit.spin_box(0, 10000, 0.001, float(base_rates.get("input", 0.0)))
	m_price_in.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_price_in.custom_minimum_size = Vector2(100, 40)
	price_row.add_child(_labeled_control("输入 · 未命中缓存 / 1M", m_price_in))
	m_price_cached = UIKit.spin_box(0, 10000, 0.001, float(base_rates.get("cached_input", 0.0)))
	m_price_cached.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_price_cached.custom_minimum_size = Vector2(100, 40)
	price_row.add_child(_labeled_control("输入 · 缓存命中 / 1M", m_price_cached))
	m_price_out = UIKit.spin_box(0, 10000, 0.001, float(base_rates.get("output", 0.0)))
	m_price_out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_price_out.custom_minimum_size = Vector2(100, 40)
	price_row.add_child(_labeled_control("输出 / 1M", m_price_out))
	form.add_child(price_row)
	var peak_row := UIKit.flow(8, 6)
	peak_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_peak_opt = UIKit.option_button()
	m_peak_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_peak_opt.custom_minimum_size = Vector2(132, 40)
	m_peak_opt.add_item("固定单价")
	m_peak_opt.add_item("峰谷计价（DeepSeek：工作日 UTC 01-04、06-10 为峰时）")
	m_peak_opt.select(1 if str(pricing.get("mode", "flat")) == "peak" else 0)
	peak_row.add_child(_labeled_control("计价模式", m_peak_opt))
	m_peak_mult = UIKit.spin_box(1.0, 10.0, 0.1, float(pricing.get("peak_multiplier", 2.0)))
	m_peak_mult.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_peak_mult.custom_minimum_size = Vector2(90, 40)
	peak_row.add_child(_labeled_control("峰时倍率", m_peak_mult))
	form.add_child(peak_row)
	form.add_child(UIKit.label("单价按非峰时填写；峰时 = 单价 × 倍率。", 11, UIKit.ACCENT, true))
	# 测试连接按钮
	var test_row := UIKit.flow(8, 6)
	var test_btn := UIKit.button("测试此配置连接（不消耗 token）", "secondary", true)
	test_btn.pressed.connect(_test_profile.bind(pid))
	test_row.add_child(test_btn)
	var test_helper_btn := UIKit.button("测试省钱代理（已保存配置）", "secondary", true)
	test_helper_btn.pressed.connect(_test_profile.bind(str(app.config_store.helper_profile_id())))
	test_row.add_child(test_helper_btn)
	form.add_child(test_row)


func _add_form_v(parent: VBoxContainer, label_text: String, field: Control) -> void:
	var v := UIKit.vbox(4)
	v.add_child(UIKit.label(label_text, 12, UIKit.TEXT2))
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(field)
	parent.add_child(v)


func _labeled_control(text: String, ctrl: Control) -> VBoxContainer:
	var v := UIKit.vbox(4)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(UIKit.label(text, 11, UIKit.MUTED))
	v.add_child(ctrl)
	return v


func _mask_secret(s: String) -> String:
	var n := s.length()
	if n == 0:
		return ""
	if n <= 8:
		return "*".repeat(n)
	return s.substr(0, 4) + "…" + s.substr(n - 4)


func _clear_profile_key(pid: String, ref: String) -> void:
	app.config_store.set_secret(ref, "")
	notify.emit("已清除 %s 的 API Key" % pid)
	_rebuild()


func _test_profile(pid: String) -> void:
	m_status.text = "正在测试 %s 的连接…" % pid
	var res: Dictionary = await app.providers.list_models(pid)
	if not is_instance_valid(m_status):
		return
	if bool(res.get("ok", false)):
		var models: Array = res.get("models", [])
		var sample := ", ".join(models.slice(0, 5)) if not models.is_empty() else "服务器未返回模型列表（但连接成功）"
		m_status.text = "连接成功：%s · 可用模型 %d 个%s" % [pid, models.size(), ("：" + sample) if not models.is_empty() else ""]
	else:
		m_status.text = "连接失败：%s" % str(res.get("error", ""))


func _select_proto(pid_proto: String) -> void:
	if m_proto_opt == null or not is_instance_valid(m_proto_opt):
		return
	for i in range(m_proto_ids.size()):
		if str(m_proto_ids[i]) == pid_proto:
			m_proto_opt.select(i)
			return


func _save_models() -> void:
	if m_profile_ids.is_empty():
		return
	var pid := str(m_profile_ids[maxi(0, m_profile_opt.selected)])
	var profiles: Dictionary = app.config_store.config.get("providers", {}).get("profiles", {})
	var profile: Dictionary = profiles.get(pid, {})
	var input_v := float(m_price_in.value)
	var cached_v := float(m_price_cached.value)
	var output_v := float(m_price_out.value)
	var mult := float(m_peak_mult.value)
	var mode := "peak" if m_peak_opt.selected == 1 else "flat"
	profile["label"] = m_label.text.strip_edges() if m_label.text.strip_edges() != "" else pid
	profile["base_url"] = m_base.text.strip_edges()
	if m_proto_opt != null and m_proto_opt.selected >= 0 and m_proto_opt.selected < m_proto_ids.size():
		profile["protocol"] = str(m_proto_ids[m_proto_opt.selected])
	profile["model"] = m_model.text.strip_edges()
	profile["timeout"] = int(m_timeout.value)
	profile["pricing"] = {
		"mode": mode,
		"off_peak": {"input": input_v, "cached_input": cached_v, "output": output_v},
		"peak": {"input": input_v * mult, "cached_input": cached_v * mult, "output": output_v * mult},
		"flat": {"input": input_v, "cached_input": cached_v, "output": output_v},
		"peak_multiplier": mult,
		"peak_windows_utc": [[1, 4], [6, 10]]
	}
	var key_text := m_key.text.strip_edges()
	if key_text != "":
		var ref := str(profile.get("api_key_ref", ""))
		if ref == "":
			ref = pid
		profile["api_key_ref"] = ref
		if not app.config_store.set_secret(ref, key_text):
			m_status.text = "保存凭据失败：" + app.config_store.last_error
			return
	profiles[pid] = profile
	app.config_store.config["providers"]["profiles"] = profiles
	# 省钱代理与币种
	app.config_store.config["helper"]["enabled"] = m_helper_check.button_pressed
	if m_helper_opt.selected >= 0 and m_helper_opt.selected < m_helper_ids.size():
		app.config_store.config["helper"]["profile"] = str(m_helper_ids[m_helper_opt.selected])
	app.config_store.config["helper"]["max_steps"] = int(m_helper_steps.value)
	var cur := m_currency.text.strip_edges()
	app.config_store.config["billing"]["currency"] = cur if cur != "" else "$"
	if m_base.text.strip_edges() == "" or m_model.text.strip_edges() == "":
		m_status.text = "Base URL 与模型 ID 不能为空。"
		return
	if not app.save_config():
		m_status.text = "保存配置失败：" + app.config_store.last_error
		return
	notify.emit("模型与计费设置已保存")
	config_changed.emit()
	_rebuild()
	m_status.text = "已保存。新对话与下一轮请求立即生效。"


# ===========================================================================
# 预算与上下文
# ===========================================================================

func _build_limits() -> void:
	_section_intro("预算与上下文", "上下文与会话上限；费用上限 0 = 不限。")
	var lim: Dictionary = app.config_store.config.get("limits", {})
	var fields := [
		["max_context_chars", "单轮上下文上限（字符）", 16000, 1000000, 8000, "默认 120000。"],
		["keep_recent_messages", "至少保留最近消息数", 4, 120, 1, "最近 N 条必留。"],
		["max_messages", "单会话最多保存消息数", 20, 4000, 10, "默认 200。"],
		["max_tool_steps", "单轮最多工具调用次数", 1, 40, 1, "默认 16。"],
		["max_tool_result_chars", "单条工具结果上限（字符）", 2000, 60000, 1000, "默认 18000。"],
		["max_snapshots", "保留快照份数", 1, 60, 1, "超出后删最旧。"],
		["max_snapshot_mb", "单次快照可备份体积（MB）", 16, 4096, 16, "单个回合改动超过上限则拒绝。"],
		["max_session_cost", "本会话费用上限（0=不限）", 0, 500, 0.5, ""],
		["max_total_cost", "累计费用上限（0=不限）", 0, 5000, 1.0, ""]
	]
	var spins: Dictionary = {}
	for f in fields:
		var key := str(f[0])
		var sp := UIKit.spin_box(float(f[2]), float(f[3]), float(f[4]), float(lim.get(key, 0)))
		sp.custom_minimum_size = Vector2(160, 42)
		sp.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		if key.ends_with("cost"):
			sp.step = 0.1
		spins[key] = sp
		_field_row(str(f[1]), sp, str(f[5]))
	var save_btn := UIKit.button("保存预算与上下文设置", "primary")
	save_btn.pressed.connect(func():
		var cfg_lim: Dictionary = app.config_store.config.get("limits", {})
		for k in spins.keys():
			var sp2: SpinBox = spins[k]
			if str(k).ends_with("cost"):
				cfg_lim[k] = snappedf(float(sp2.value), 0.01)
			else:
				cfg_lim[k] = int(round(sp2.value))
		app.config_store.config["limits"] = cfg_lim
		var ok: bool = app.save_config()
		notify.emit("预算与上下文设置已保存" if ok else "保存失败：" + str(app.config_store.last_error))
	)
	content.add_child(save_btn)
	content.add_child(UIKit.label("当前生效上下文上限：%d 字符 · 至少保留最近 %d 条 · 会话上限最多 %d 条消息" % [int(lim.get("max_context_chars", 120000)), int(lim.get("keep_recent_messages", 24)), int(lim.get("max_messages", 200))], 11, UIKit.FAINT, true))


# ===========================================================================
# 权限与高危
# ===========================================================================

func _build_security() -> void:
	_section_intro("权限与高危操作", "保存后立即生效。")
	content.add_child(UIKit.hline(UIKit.BORDER))

	# ---- AI 权限档位：完全 / 默认 / 无 ----
	var ai_h := UIKit.vbox(2)
	ai_h.add_child(UIKit.label("AI 权限", 14, UIKit.TEXT))
	content.add_child(ai_h)
	sec_ai_perm_opt = UIKit.option_button()
	sec_ai_perm_opt.custom_minimum_size = Vector2(0, 42)
	sec_ai_perm_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sec_ai_perm_opt.add_item("完全（自动放行）")
	sec_ai_perm_opt.set_item_metadata(0, "full")
	sec_ai_perm_opt.add_item("默认（项目内放行，高危按策略）")
	sec_ai_perm_opt.set_item_metadata(1, "default")
	sec_ai_perm_opt.add_item("无（禁止一切工具与文件访问）")
	sec_ai_perm_opt.set_item_metadata(2, "none")
	var cur_perm := "default"
	if app.security != null:
		cur_perm = app.security.ai_permission()
	else:
		cur_perm = str(app.config_store.config.get("security", {}).get("ai_permission", "default"))
	var perm_idx := 1
	if cur_perm == "full":
		perm_idx = 0
	elif cur_perm == "none":
		perm_idx = 2
	sec_ai_perm_opt.select(perm_idx)
	sec_ai_perm_opt.item_selected.connect(func(_i: int): _update_ai_perm_desc())
	content.add_child(sec_ai_perm_opt)
	sec_ai_perm_desc = UIKit.label("", 11, UIKit.MUTED, true)
	content.add_child(sec_ai_perm_desc)
	_update_ai_perm_desc()

	# ---- AI 修改插件（按插件单独开放写入）----
	content.add_child(UIKit.hline(UIKit.BORDER))
	var pe_h := UIKit.vbox(2)
	pe_h.add_child(UIKit.label("AI 修改插件", 14, UIKit.TEXT))
	pe_h.add_child(UIKit.label("默认禁止；仅勾选并开启总开关后可写。", 11, UIKit.MUTED, true))
	content.add_child(pe_h)
	var pe_cfg: Dictionary = {}
	var pe_raw = app.config_store.config.get("security", {}).get("plugin_edit", null)
	if typeof(pe_raw) == TYPE_DICTIONARY:
		pe_cfg = pe_raw
	sec_plugin_edit_check = UIKit.check_box("允许 AI 修改已勾选的插件（总开关）", bool(pe_cfg.get("enabled", false)))
	sec_plugin_edit_check.tooltip_text = "关闭时无论下面是否勾选，AI 都不能修改任何插件代码"
	content.add_child(sec_plugin_edit_check)
	sec_plugin_checks.clear()
	var pe_box := UIKit.vbox(0)
	pe_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var allowed_raw = pe_cfg.get("plugins", {})
	for item in Security.plugin_edit_catalog():
		var pid := str(item.get("id", ""))
		var pname := str(item.get("name", pid))
		var p_on := false
		if typeof(allowed_raw) == TYPE_DICTIONARY:
			p_on = bool(allowed_raw.get(pid, false))
		elif typeof(allowed_raw) == TYPE_ARRAY:
			p_on = pid in allowed_raw
		var pcb := UIKit.check_box(pname, p_on)
		pcb.tooltip_text = "路径：addons/%s/ · %s" % [pid, str(item.get("desc", ""))]
		pe_box.add_child(pcb)
		sec_plugin_checks[pid] = pcb
	content.add_child(pe_box)
	var pe_actions := UIKit.flow(6, 6)
	var pe_all := UIKit.button("全选插件", "ghost", true)
	pe_all.pressed.connect(func():
		for pid in sec_plugin_checks.keys():
			var cb = sec_plugin_checks[pid]
			if cb != null and is_instance_valid(cb):
				cb.button_pressed = true
		if sec_plugin_edit_check != null and is_instance_valid(sec_plugin_edit_check):
			sec_plugin_edit_check.button_pressed = true
	)
	pe_actions.add_child(pe_all)
	var pe_none := UIKit.button("全不选", "ghost", true)
	pe_none.pressed.connect(func():
		for pid in sec_plugin_checks.keys():
			var cb = sec_plugin_checks[pid]
			if cb != null and is_instance_valid(cb):
				cb.button_pressed = false
		if sec_plugin_edit_check != null and is_instance_valid(sec_plugin_edit_check):
			sec_plugin_edit_check.button_pressed = false
	)
	pe_actions.add_child(pe_none)
	content.add_child(pe_actions)

	content.add_child(UIKit.hline(UIKit.BORDER))

	# 项目外路径
	var oh := UIKit.vbox(2)
	oh.add_child(UIKit.label("项目外路径", 14, UIKit.TEXT))
	oh.add_child(UIKit.label("写入标记为高危。", 11, UIKit.MUTED, true))
	content.add_child(oh)
	sec_outside_opt = UIKit.option_button()
	sec_outside_opt.add_item("逐次申请（推荐）")
	sec_outside_opt.add_item("一律拒绝")
	sec_outside_opt.select(0 if str(app.config_store.config.get("security", {}).get("outside_project", "ask")) == "ask" else 1)
	sec_outside_opt.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	sec_outside_opt.custom_minimum_size = Vector2(150, 40)
	content.add_child(sec_outside_opt)

	# 高危操作策略：平铺列表，每行之间只用一条细线分隔（不套卡片框）
	content.add_child(UIKit.hline(UIKit.BORDER))
	content.add_child(UIKit.label("高危操作策略", 14, UIKit.TEXT))
	var hr: Dictionary = app.config_store.config.get("security", {}).get("high_risk", {})
	var ops := [
		["overwrite_existing", "覆盖已有文件", "write_file / 下载 / 导出 / 图片保存时目标已存在"],
		["delete", "删除 / 移动文件", "delete_path 与 move_path；项目根与受保护目录永远禁止"],
		["scene_edit", "修改场景", "edit_scene / create_scene 保存 .tscn"],
		["project_settings", "修改项目设置", "project_setting_set 写入 project.godot"],
		["network_download", "联网下载", "fetch_url 下载公网资源与解压 zip；内网地址默认拦截"],
		["mcp_call", "调用 MCP 工具", "调用任意 MCP 服务器上的远端工具"],
		["shell", "执行终端命令", "run_command 拥有当前进程权限，可绕过路径限制，因此只能“需确认”或“禁止”"]
	]
	sec_hr.clear()
	for i in range(ops.size()):
		var op: Array = ops[i]
		var row := UIKit.hbox(10)
		var left := UIKit.vbox(2)
		left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		left.add_child(UIKit.label(str(op[1]), 14, UIKit.DANGER if str(op[0]) == "shell" else UIKit.TEXT))
		left.add_child(UIKit.label(str(op[2]), 11, UIKit.MUTED, true))
		row.add_child(left)
		var o := UIKit.option_button()
		o.custom_minimum_size = Vector2(132, 40)
		var vals: Array = []
		if str(op[0]) == "shell":
			o.add_item("需确认")
			o.add_item("禁止")
			vals = ["ask", "deny"]
		else:
			o.add_item("允许")
			o.add_item("需确认")
			o.add_item("禁止")
			vals = ["allow", "ask", "deny"]
		var cur := str(hr.get(str(op[0]), "ask"))
		if str(op[0]) == "shell" and cur == "allow":
			cur = "ask"
		o.select(maxi(0, vals.find(cur)))
		row.add_child(o)
		sec_hr[str(op[0])] = {"opt": o, "vals": vals}
		content.add_child(row)
		if i < ops.size() - 1:
			content.add_child(UIKit.hline())

	content.add_child(UIKit.hline(UIKit.BORDER))
	var tv := UIKit.vbox(2)
	tv.add_child(UIKit.label("运行期授权有效期", 14, UIKit.TEXT))
	tv.add_child(UIKit.label("仅存内存，到期或重启失效；0 = 直到关闭编辑器。", 11, UIKit.MUTED, true))
	content.add_child(tv)
	sec_ttl = UIKit.spin_box(0, 1440, 5, float(app.config_store.config.get("security", {}).get("grant_ttl_minutes", 30)))
	sec_ttl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	content.add_child(sec_ttl)

	content.add_child(UIKit.hline(UIKit.BORDER))
	var save_btn := UIKit.button("保存权限设置", "primary")
	save_btn.pressed.connect(_save_security)
	content.add_child(save_btn)
	content.add_child(UIKit.label("受保护：.tablet_forge、.godot、user://tablet_ai_forge；插件代码默认禁止写入；终端命令每次确认。", 11, UIKit.ACCENT, true))


func _update_ai_perm_desc() -> void:
	if sec_ai_perm_desc == null or not is_instance_valid(sec_ai_perm_desc) or sec_ai_perm_opt == null:
		return
	var v := str(sec_ai_perm_opt.get_item_metadata(maxi(0, sec_ai_perm_opt.selected)))
	match v:
		"full":
			sec_ai_perm_desc.text = "完全：项目内外可读写，高危自动允许（终端命令仍确认）。"
		"none":
			sec_ai_perm_desc.text = "无：只能纯对话，不调用工具。"
		_:
			sec_ai_perm_desc.text = "默认：项目内放行；项目外逐次申请；高危按下方策略确认。"


func _save_security() -> void:
	var sec: Dictionary = app.config_store.config["security"]
	if sec_ai_perm_opt != null and is_instance_valid(sec_ai_perm_opt):
		sec["ai_permission"] = str(sec_ai_perm_opt.get_item_metadata(maxi(0, sec_ai_perm_opt.selected)))
	else:
		sec["ai_permission"] = "default"
	var pe_plugins: Dictionary = {}
	for pid in sec_plugin_checks.keys():
		var pcb = sec_plugin_checks[pid]
		pe_plugins[str(pid)] = bool(pcb != null and is_instance_valid(pcb) and pcb.button_pressed)
	sec["plugin_edit"] = {
		"enabled": bool(sec_plugin_edit_check != null and is_instance_valid(sec_plugin_edit_check) and sec_plugin_edit_check.button_pressed),
		"plugins": pe_plugins
	}
	sec["outside_project"] = "ask" if sec_outside_opt.selected == 0 else "deny"
	var hr: Dictionary = sec.get("high_risk", {})
	for op in sec_hr.keys():
		var item: Dictionary = sec_hr[op]
		var idx: int = int(item["opt"].selected)
		hr[op] = item["vals"][maxi(0, idx)]
	sec["high_risk"] = hr
	sec["grant_ttl_minutes"] = int(sec_ttl.value)
	app.save_config()
	if app.security != null:
		app.security.clear_grants()
	notify.emit("权限设置已保存，立即生效（AI 权限：%s）" % {"full": "完全", "default": "默认", "none": "无"}.get(str(sec["ai_permission"]), str(sec["ai_permission"])))
	config_changed.emit()


# ===========================================================================
# AI 功能开关（DSH 风格）
# ===========================================================================

func _build_plugins() -> void:
	_section_intro("AI 功能开关", "只限制 AI；手动使用不受影响。")
	content.add_child(UIKit.hline(UIKit.BORDER))
	var plugs: Array = ConfigStore.plugin_catalog()
	for pi in range(plugs.size()):
		var p: Dictionary = plugs[pi]
		var key := str(p["key"])
		var enabled: bool = app.config_store.get_plugin_enabled(key)
		var row := UIKit.hbox(10)
		var left := UIKit.vbox(2)
		left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		left.add_child(UIKit.label(str(p["name"]), 14, UIKit.TEXT))
		left.add_child(UIKit.label(str(p["desc"]), 11, UIKit.MUTED, true))
		row.add_child(left)
		var sw := CheckButton.new()
		sw.button_pressed = enabled
		sw.focus_mode = Control.FOCUS_NONE
		sw.tooltip_text = "允许 AI 使用此能力"
		sw.toggled.connect(_on_plugin_toggled.bind(key, str(p["name"])))
		row.add_child(sw)
		content.add_child(row)
		if pi < plugs.size() - 1:
			content.add_child(UIKit.hline())
	content.add_child(UIKit.hline(UIKit.BORDER))


func _on_plugin_toggled(pressed: bool, key: String, name_cn: String) -> void:
	app.config_store.set_plugin_enabled(key, pressed)
	app.save_config()
	notify.emit(("已开启 AI 能力：" if pressed else "已禁用 AI 能力：") + name_cn)
	config_changed.emit()


# ===========================================================================
# MCP
# ===========================================================================

func _build_mcp() -> void:
	_section_intro("MCP 服务器", "Streamable HTTP MCP 服务器。")
	var top := UIKit.flow(8, 6)
	var refresh_all_btn := UIKit.button("刷新全部连接", "secondary", true)
	refresh_all_btn.pressed.connect(func(): app.mcp.refresh_all())
	top.add_child(refresh_all_btn)
	var add_btn := UIKit.button("新增服务器", "primary", true)
	add_btn.pressed.connect(_mcp_new_form)
	top.add_child(add_btn)
	content.add_child(top)
	# 使用文档：可展开，默认收起；也可一键复制。
	var docs_panel := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER_SOFT, 1, Vector4(12, 10, 12, 10))
	var dv := UIKit.vbox(8)
	docs_panel.add_child(dv)
	var dhead := UIKit.flow(6, 4)
	var docs_toggle := UIKit.button(("▾ " if _mcp_docs_open else "▸ ") + "MCP 工具使用文档（接入步骤 / 工具命名 / 权限 / 常见问题）", "tab")
	docs_toggle.pressed.connect(func():
		_mcp_docs_open = not _mcp_docs_open
		_rebuild()
	)
	dhead.add_child(docs_toggle)
	var copy_docs := UIKit.button("复制文档", "ghost", true)
	copy_docs.pressed.connect(func():
		DisplayServer.clipboard_set(McpDocs.text())
		notify.emit("MCP 使用文档已复制到剪贴板")
	)
	dhead.add_child(copy_docs)
	dv.add_child(dhead)
	if _mcp_docs_open:
		dv.add_child(UIKit.label(McpDocs.text(), 12, UIKit.TEXT2, true))
	content.add_child(docs_panel)
	mcp_list_box = UIKit.vbox(8)
	content.add_child(mcp_list_box)
	_rebuild_mcp_list()

	content.add_child(UIKit.hline())
	mcp_form_title = UIKit.label("新增 MCP 服务器", 14, UIKit.TEXT)
	content.add_child(mcp_form_title)
	mcp_id_edit = UIKit.line_edit("小写字母/数字/下划线，例如 filesystem")
	mcp_id_edit.max_length = 24
	_field_row("服务器 ID（创建后不可改）", mcp_id_edit)
	mcp_name_edit = UIKit.line_edit("显示名称，例如 文件工具")
	_field_row("显示名称", mcp_name_edit)
	mcp_url_edit = UIKit.line_edit("https://example.com/mcp")
	_field_row("URL（Streamable HTTP 端点）", mcp_url_edit)
	mcp_token_edit = UIKit.line_edit("可选：Bearer Token；留空保持不变", true)
	_field_row("访问令牌", mcp_token_edit)
	mcp_enabled_check = UIKit.check_box("启用并连接", true)
	content.add_child(mcp_enabled_check)
	var form_btns := UIKit.flow(8, 6)
	var save_btn := UIKit.button("保存并连接", "primary", true)
	save_btn.pressed.connect(_mcp_save)
	form_btns.add_child(save_btn)
	var cancel_btn := UIKit.button("清空表单", "ghost", true)
	cancel_btn.pressed.connect(_mcp_new_form)
	form_btns.add_child(cancel_btn)
	content.add_child(form_btns)
	mcp_status = UIKit.label("", 12, UIKit.MUTED, true)
	content.add_child(mcp_status)
	content.add_child(UIKit.label("Token 单独保存在 user://tablet_ai_forge/secrets.json，不会写进项目配置。", 11, UIKit.FAINT, true))
	_mcp_new_form()


func _rebuild_mcp_list() -> void:
	if mcp_list_box == null or not is_instance_valid(mcp_list_box):
		return
	UIKit.clear_children(mcp_list_box)
	var ids: Array = app.mcp.state_ids()
	if ids.is_empty():
		var empty := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER_SOFT, 1, Vector4(14, 14, 14, 14))
		empty.add_child(UIKit.label("还没有 MCP 服务器", 12, UIKit.MUTED, true))
		mcp_list_box.add_child(empty)
		return
	for id in ids:
		var st: Dictionary = app.mcp.get_state(id)
		var cfg: Dictionary = st.get("config", {})
		var status := str(st.get("status", "idle"))
		var p := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER_SOFT, 1, Vector4(14, 10, 12, 10))
		var v := UIKit.vbox(6)
		var head := UIKit.flow(6, 5)
		head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var name_lbl := UIKit.clip_label(UIKit.label(str(cfg.get("name", id)), 14, UIKit.TEXT))
		name_lbl.custom_minimum_size = Vector2(64, 0)
		head.add_child(name_lbl)
		var status_text := {"ready": "已连接", "connecting": "连接中…", "error": "连接失败", "disabled": "已停用", "idle": "待连接"}
		var status_col := {"ready": UIKit.SUCCESS, "connecting": UIKit.WARN, "error": UIKit.DANGER, "disabled": UIKit.MUTED, "idle": UIKit.MUTED}
		head.add_child(UIKit.chip(str(status_text.get(status, status)), status_col.get(status, UIKit.MUTED), UIKit.CARD2, UIKit.BORDER_SOFT))
		if status == "ready":
			head.add_child(UIKit.chip("%d 个工具" % st.get("tools", []).size(), UIKit.TEXT2, UIKit.CARD2, UIKit.BORDER_SOFT))
		var ref_btn := UIKit.button("刷新", "ghost", true)
		ref_btn.disabled = status == "disabled"
		ref_btn.pressed.connect(func(): app.mcp.refresh_server(str(id)))
		head.add_child(ref_btn)
		var edit_btn := UIKit.button("编辑", "secondary", true)
		edit_btn.pressed.connect(_mcp_edit.bind(str(id)))
		head.add_child(edit_btn)
		var del_btn := UIKit.button("删除", "ghost", true)
		del_btn.pressed.connect(_mcp_delete.bind(str(id)))
		head.add_child(del_btn)
		v.add_child(head)
		var url := str(cfg.get("url", ""))
		v.add_child(UIKit.label("%s · %s" % [str(id), Util.truncate(url, 80)], 11, UIKit.FAINT))
		if status == "error" and str(st.get("error", "")) != "":
			v.add_child(UIKit.label(str(st.get("error", "")), 12, UIKit.DANGER, true))
		p.add_child(v)
		mcp_list_box.add_child(p)


func _on_mcp_changed() -> void:
	if section == "mcp":
		_rebuild_mcp_list()


func _mcp_new_form() -> void:
	mcp_edit_id = ""
	if mcp_form_title != null and is_instance_valid(mcp_form_title):
		mcp_form_title.text = "新增 MCP 服务器"
		mcp_id_edit.text = ""
		mcp_id_edit.editable = true
		mcp_id_edit.placeholder_text = "小写字母/数字/下划线，例如 filesystem"
		mcp_name_edit.text = ""
		mcp_url_edit.text = ""
		mcp_token_edit.text = ""
		mcp_token_edit.placeholder_text = "可选：Bearer Token；留空保持不变"
		mcp_enabled_check.button_pressed = true
		mcp_status.text = ""


func _mcp_edit(id: String) -> void:
	var st: Dictionary = app.mcp.get_state(id)
	if st.is_empty():
		return
	var cfg: Dictionary = st.get("config", {})
	mcp_edit_id = id
	mcp_form_title.text = "编辑 MCP 服务器：%s" % id
	mcp_id_edit.text = id
	mcp_id_edit.editable = false
	mcp_name_edit.text = str(cfg.get("name", id))
	mcp_url_edit.text = str(cfg.get("url", ""))
	mcp_token_edit.text = ""
	var ref_val := str(cfg.get("token_ref", "mcp_" + id))
	mcp_token_edit.placeholder_text = "已保存 Token，留空保持不变" if app.config_store.get_secret(ref_val) != "" else "未设置 Token（可选）"
	mcp_enabled_check.button_pressed = bool(cfg.get("enabled", true))
	mcp_status.text = "正在编辑 %s；修改后点「保存并连接」。" % id
	scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)


func _mcp_save() -> void:
	var raw_id := mcp_id_edit.text.strip_edges().to_lower()
	if mcp_edit_id == "":
		var ok_id := raw_id.length() >= 1 and raw_id.length() <= 24
		if ok_id:
			for ch in raw_id:
				if not ((ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_"):
					ok_id = false
					break
		if not ok_id:
			mcp_status.text = "服务器 ID 只能包含小写字母、数字、下划线，长度 1-24。"
			return
		if not app.mcp.get_state(raw_id).is_empty():
			mcp_status.text = "这个 ID 已存在，请点列表里的「编辑」。"
			return
	else:
		raw_id = mcp_edit_id
	var url := mcp_url_edit.text.strip_edges()
	if not (url.begins_with("http://") or url.begins_with("https://")):
		mcp_status.text = "URL 必须以 http:// 或 https:// 开头。"
		return
	var name := mcp_name_edit.text.strip_edges()
	if name == "":
		name = raw_id
	var token_ref := "mcp_" + raw_id
	var servers: Array = app.config_store.config.get("mcp", {}).get("servers", [])
	var found := false
	for i in range(servers.size()):
		if typeof(servers[i]) == TYPE_DICTIONARY and str(servers[i].get("id", "")) == raw_id:
			servers[i]["name"] = name
			servers[i]["url"] = url
			servers[i]["enabled"] = mcp_enabled_check.button_pressed
			servers[i]["token_ref"] = token_ref
			if not servers[i].has("headers"):
				servers[i]["headers"] = {}
			found = true
			break
	if not found:
		servers.append({"id": raw_id, "name": name, "url": url, "enabled": mcp_enabled_check.button_pressed, "token_ref": token_ref, "headers": {}, "timeout": 30})
	app.config_store.config["mcp"]["servers"] = servers
	if mcp_token_edit.text.strip_edges() != "":
		app.config_store.set_secret(token_ref, mcp_token_edit.text.strip_edges())
	app.save_config()
	app.mcp.reload_from_config()
	notify.emit("MCP 服务器 %s 已保存，开始连接…" % name)
	mcp_status.text = "已保存，正在连接 %s；下方列表会显示握手与工具拉取结果。" % name
	_mcp_new_form()
	mcp_status.text = "正在连接，结果见上方列表。"
	app.mcp.refresh_all()


func _mcp_delete(id: String) -> void:
	var servers: Array = app.config_store.config.get("mcp", {}).get("servers", [])
	var kept: Array = []
	for s in servers:
		if typeof(s) == TYPE_DICTIONARY and str(s.get("id", "")) == id:
			continue
		kept.append(s)
	app.config_store.config["mcp"]["servers"] = kept
	app.config_store.set_secret("mcp_" + id, "")
	app.save_config()
	app.mcp.reload_from_config()
	app.mcp.refresh_all()
	if mcp_edit_id == id:
		_mcp_new_form()
	notify.emit("已删除 MCP 服务器：" + id)


# ===========================================================================
# 资源导入（给人类的便利入口）
# ===========================================================================

func _build_import() -> void:
	_section_intro("资源导入", "仅允许导入到项目内。")
	content.add_child(UIKit.label("从网址下载并导入", 14, UIKit.TEXT))
	imp_url = UIKit.line_edit("https://example.com/assets/pack.zip")
	_field_row("资源网址（公网 http/https，内网地址会被拦截）", imp_url)
	imp_dest = UIKit.line_edit("res://assets/imported/")
	imp_dest.text = "res://assets/imported/"
	_field_row("保存到项目目录（以 / 结尾，或具体文件路径）", imp_dest)
	var opts := UIKit.flow(8, 6)
	imp_extract = UIKit.check_box("zip 自动解压到同名子目录", true)
	opts.add_child(imp_extract)
	imp_overwrite = UIKit.check_box("允许覆盖已有文件", false)
	opts.add_child(imp_overwrite)
	content.add_child(opts)
	imp_btn = UIKit.button("下载并导入", "primary")
	imp_btn.pressed.connect(_on_human_download)
	content.add_child(imp_btn)
	imp_status = UIKit.label("", 12, UIKit.MUTED, true)
	content.add_child(imp_status)

	content.add_child(UIKit.hline())
	content.add_child(UIKit.label("从设备选择文件导入", 14, UIKit.TEXT))
	local_dest = UIKit.line_edit("res://assets/imported/")
	local_dest.text = "res://assets/imported/"
	_field_row("导入到项目目录", local_dest)
	var local_btn := UIKit.button("选择本地文件并导入…", "secondary")
	local_btn.pressed.connect(func(): import_dialog.popup_centered_ratio(0.8))
	content.add_child(local_btn)
	local_status = UIKit.label("单个上限 200 MB，同名覆盖。", 12, UIKit.MUTED, true)
	content.add_child(local_status)

	if import_dialog == null:
		import_dialog = FileDialog.new()
		import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		import_dialog.access = FileDialog.ACCESS_FILESYSTEM
		import_dialog.use_native_dialog = true
		import_dialog.title = "选择要导入项目的文件"
		import_dialog.file_selected.connect(_on_local_file_selected)
		add_child(import_dialog)


func _on_human_download() -> void:
	if _import_busy:
		return
	var url := imp_url.text.strip_edges()
	if url == "":
		imp_status.text = "请先填写资源网址。"
		return
	_import_busy = true
	imp_btn.disabled = true
	imp_status.text = "正在下载并导入…（大文件请稍候）"
	var dest := imp_dest.text.strip_edges()
	var res: Dictionary = await app.tools.human_download(url, dest, imp_extract.button_pressed, imp_overwrite.button_pressed)
	_import_busy = false
	if not is_instance_valid(imp_status):
		return
	imp_btn.disabled = false
	if bool(res.get("ok", false)):
		imp_status.text = str(res.get("message", "导入完成"))
		notify.emit("资源已导入项目")
	else:
		imp_status.text = "导入失败：" + str(res.get("error", "未知错误"))


func _on_local_file_selected(path: String) -> void:
	var res: Dictionary = app.tools.human_import_file(path, local_dest.text.strip_edges())
	if bool(res.get("ok", false)):
		local_status.text = str(res.get("message", "导入完成"))
		notify.emit("本地文件已导入项目")
	else:
		local_status.text = "导入失败：" + str(res.get("error", "未知错误"))


# ===========================================================================
# 后台与界面
# ===========================================================================

func _ensure_startup_cfg() -> Dictionary:
	var cfg: Dictionary = app.config_store.config
	if typeof(cfg.get("startup", null)) != TYPE_DICTIONARY:
		cfg["startup"] = {}
	return cfg["startup"]


const MODULE_PLUGINS := [
	["共享内核 tablet_forge_core", "公共运行时 / 权限 / 配置 / UIKit（必需，常开）", "res://addons/tablet_forge_core/plugin.cfg", false],
	["AI 助手 tablet_forge", "右侧停靠 AI 面板 / 设置 / 记忆与沙箱", "res://addons/tablet_forge/plugin.cfg", true],
	["开发 tablet_forge_lab", "顶栏「开发」主屏幕", "res://addons/tablet_forge_lab/plugin.cfg", true],
	["画板 tablet_forge_art", "顶栏「画板」主屏幕", "res://addons/tablet_forge_art/plugin.cfg", true],
	["配乐 tablet_forge_music", "顶栏「配乐」主屏幕", "res://addons/tablet_forge_music/plugin.cfg", true],
	["3D 白盒 tablet_forge_3d", "顶栏「3D」主屏幕", "res://addons/tablet_forge_3d/plugin.cfg", true],
]


func _module_plugin_enabled(cfg: String) -> bool:
	if not FileAccess.file_exists(ProjectSettings.globalize_path(cfg)):
		return false
	if Engine.is_editor_hint() and EditorInterface.has_method("is_plugin_enabled"):
		return bool(EditorInterface.is_plugin_enabled(cfg))
	var list: PackedStringArray = ProjectSettings.get_setting("editor_plugins/enabled", PackedStringArray())
	return list.has(cfg)


func _set_module_plugin_enabled(cfg: String, on: bool) -> bool:
	if not FileAccess.file_exists(ProjectSettings.globalize_path(cfg)):
		return false
	if Engine.is_editor_hint() and EditorInterface.has_method("set_plugin_enabled"):
		EditorInterface.set_plugin_enabled(cfg, on)
	else:
		var list: PackedStringArray = ProjectSettings.get_setting("editor_plugins/enabled", PackedStringArray())
		var arr: Array = []
		for p in list:
			if str(p) != cfg:
				arr.append(str(p))
		if on:
			arr.append(cfg)
		ProjectSettings.set_setting("editor_plugins/enabled", PackedStringArray(arr))
	return _module_plugin_enabled(cfg)


var _font_dialog: FileDialog


func _open_font_file_dialog(on_pick: Callable) -> void:
	if _font_dialog != null and is_instance_valid(_font_dialog):
		_font_dialog.queue_free()
	_font_dialog = FileDialog.new()
	_font_dialog.title = "选择字体文件（ttf / otf / ttc / woff）"
	_font_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_font_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_font_dialog.use_native_dialog = false
	_font_dialog.filters = PackedStringArray(["*.ttf, *.otf, *.ttc, *.woff, *.woff2 ; 字体文件"])
	_font_dialog.file_selected.connect(on_pick)
	add_child(_font_dialog)
	var cur_file: String = str(app.config_store.config.get("ui", {}).get("font_file", ""))
	var abs_f: String = UIKit.font_file_abs(cur_file)
	if abs_f != "":
		_font_dialog.current_dir = abs_f.get_base_dir()
	_font_dialog.popup_centered_ratio(0.6)


func _build_module_switches() -> void:
	content.add_child(UIKit.label("模块开关", 14, UIKit.TEXT))
	content.add_child(UIKit.label("独立插件实时启停 · 立即生效并写回 project.godot", 11, UIKit.MUTED, true))
	var card := UIKit.panel(UIKit.CARD, 10, UIKit.BORDER, 1, Vector4(10, 6, 10, 6))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := UIKit.vbox(0)
	card.add_child(v)
	content.add_child(card)
	var first := true
	for item in MODULE_PLUGINS:
		var cfg := str(item[2])
		if not FileAccess.file_exists(ProjectSettings.globalize_path(cfg)):
			continue
		if not first:
			v.add_child(UIKit.hline())
		first = false
		var on: bool = _module_plugin_enabled(cfg)
		v.add_child(_plugin_switch_row(str(item[0]), str(item[1]), on, bool(item[3]), cfg))


func _plugin_switch_row(title: String, desc: String, on: bool, can_toggle: bool, cfg: String) -> Control:
	var row := UIKit.vbox(2)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var top := UIKit.hbox(8)
	top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tv := UIKit.vbox(2)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_child(UIKit.label(title, 13, UIKit.TEXT))
	top.add_child(tv)
	if can_toggle:
		var btn := UIKit.button("停用" if on else "启用", "secondary" if on else "primary", true)
		btn.custom_minimum_size = Vector2(62, 42)
		btn.size_flags_horizontal = Control.SIZE_SHRINK_END
		btn.tooltip_text = ("停用「%s」" if on else "启用「%s」") % title
		btn.pressed.connect(func():
			# 停用 AI 助手自身会立即释放本面板；延后到当前调用栈结束后执行，且不再触碰 UI。
			if cfg == "res://addons/tablet_forge/plugin.cfg" and on:
				call_deferred("_toggle_ai_plugin_off", cfg)
				return
			var now: bool = _set_module_plugin_enabled(cfg, not on)
			notify.emit("「%s」已%s" % [title, "启用" if now else "停用"])
			call_deferred("_refresh_after_plugin_toggle")
		)
		top.add_child(btn)
	else:
		var chip := UIKit.chip("常开", UIKit.MUTED, UIKit.BG, UIKit.BORDER_SOFT)
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.size_flags_horizontal = Control.SIZE_SHRINK_END
		top.add_child(chip)
	row.add_child(top)
	var dl := UIKit.label(desc, 10, UIKit.MUTED, true)
	dl.clip_text = true
	dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(dl)
	return row


func _toggle_ai_plugin_off(cfg: String) -> void:
	_set_module_plugin_enabled(cfg, false)


func _refresh_after_plugin_toggle() -> void:
	if not is_inside_tree():
		return
	_rebuild()


func _build_background() -> void:
	_section_intro("全部插件", "模块开关与通用界面设置。")
	_build_module_switches()
	content.add_child(UIKit.hline(UIKit.BORDER))
	content.add_child(UIKit.label("共用界面与后台", 14, UIKit.TEXT))
	var cfg_ui: Dictionary = app.config_store.config.get("ui", {}) if typeof(app.config_store.config.get("ui", {})) == TYPE_DICTIONARY else {}
	var cfg_bg: Dictionary = app.config_store.config.get("background", {}) if typeof(app.config_store.config.get("background", {})) == TYPE_DICTIONARY else {}
	var cfg_start: Dictionary = app.config_store.config.get("startup", {}) if typeof(app.config_store.config.get("startup", {})) == TYPE_DICTIONARY else {}

	# 界面大小
	var scale_row := UIKit.flow(10, 6)
	scale_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sc_lbl := UIKit.label("界面大小", 13, UIKit.TEXT2)
	sc_lbl.custom_minimum_size = Vector2(84, 0)
	sc_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	scale_row.add_child(sc_lbl)
	var scale_vals := [0.0, 0.8, 0.9, 1.0, 1.1, 1.2, 1.3, 1.4, 1.5, 1.7, 2.0]
	# 档位填的是「界面大小倍数」，实际生效倍数 = 倍数 × UIKit.SCALE_BASE（默认 2 倍基准），
	# 所以这里显示的是最终生效的百分比，避免和界面真实大小对不上。
	var scale_names: Array[String] = []
	for sv in scale_vals:
		var factor: float = 1.0 if float(sv) <= 0.01 else float(sv)
		var pct: int = int(round(factor * 100.0 * UIKit.SCALE_BASE))
		if float(sv) <= 0.01:
			scale_names.append("自动（桌面 %d%% / 触屏 %d%%）" % [int(round(1.0 * 100.0 * UIKit.SCALE_BASE)), int(round(1.3 * 100.0 * UIKit.SCALE_BASE))])
		elif absf(float(sv) - 1.0) < 0.01:
			scale_names.append("%d%%（默认）" % pct)
		else:
			scale_names.append("%d%%" % pct)
	var scale_opt := UIKit.option_button()
	scale_opt.custom_minimum_size = Vector2(220, 40)
	for i in range(scale_vals.size()):
		scale_opt.add_item(scale_names[i])
		scale_opt.set_item_metadata(i, scale_vals[i])
	var cur_scale: float = float(cfg_ui.get("scale", 0.0))
	for i in range(scale_vals.size()):
		if absf(float(scale_vals[i]) - cur_scale) < 0.01:
			scale_opt.select(i)
			break
	scale_opt.item_selected.connect(func(idx: int):
		var v: float = float(scale_opt.get_item_metadata(idx))
		app.set_ui_scale(v)
		notify.emit("界面大小已保存，全部模块立即应用")
	)
	scale_row.add_child(scale_opt)
	content.add_child(scale_row)

	# 字体包
	var font_row := UIKit.flow(10, 6)
	font_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var f_lbl := UIKit.label("字体包", 13, UIKit.TEXT2)
	f_lbl.custom_minimum_size = Vector2(84, 0)
	f_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	font_row.add_child(f_lbl)
	var font_opt := UIKit.option_button()
	font_opt.custom_minimum_size = Vector2(220, 40)
	for i in range(UIKit.FONT_PACKS.size()):
		font_opt.add_item(str(UIKit.FONT_PACKS[i][1]))
		font_opt.set_item_metadata(i, str(UIKit.FONT_PACKS[i][0]))
	for i in range(UIKit.FONT_PACKS.size()):
		if str(UIKit.FONT_PACKS[i][0]) == str(cfg_ui.get("font", "default")):
			font_opt.select(i)
			break
	font_opt.item_selected.connect(func(idx: int):
		var pack: String = str(font_opt.get_item_metadata(idx))
		var file_path: String = str(cfg_ui.get("font_file", ""))
		if pack == "custom" and not UIKit.font_file_exists(file_path):
			notify.emit("自定义字体：请先点右侧「选择字体文件…」")
			return
		if bool(app.set_ui_font(pack, file_path)):
			notify.emit("字体已切换：" + UIKit.font_pack_label(pack))
		else:
			notify.emit("字体切换失败：" + UIKit.last_font_error)
	)
	font_row.add_child(font_opt)
	var font_pick_btn := UIKit.button("选择字体文件…", "secondary", true)
	font_pick_btn.custom_minimum_size = Vector2(0, 40)
	font_pick_btn.tooltip_text = "选择自定义字体文件（ttf / otf / ttc / woff），切换为「自定义字体」"
	font_pick_btn.pressed.connect(func():
		_open_font_file_dialog(func(path: String):
			var p: String = path
			var loc: String = ProjectSettings.localize_path(path)
			if loc.begins_with("res://"):
				p = loc
			if bool(app.set_ui_font("custom", p)):
				notify.emit("自定义字体已应用：" + p)
				on_shown()
			else:
				notify.emit("字体切换失败：" + UIKit.last_font_error)
		)
	)
	font_row.add_child(font_pick_btn)
	content.add_child(font_row)

	# 后台与启动（纵向整行排列，窄停靠栏里文字完整可见）
	var checks := UIKit.vbox(0)
	checks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var perf_check := UIKit.check_box("性能模式（无显卡 / 无声卡设备）", bool(cfg_bg.get("perf_low", false)))
	perf_check.tooltip_text = "强制开启：跳过点阵纸面、逐像素网格、呼吸提醒、实时音频预览等装饰与后台渲染，优先保证 60 帧；掉帧时也会自动生效"
	perf_check.toggled.connect(func(on: bool):
		var bg2: Dictionary = app.config_store.config.get("background", {})
		bg2["perf_low"] = on
		app.config_store.config["background"] = bg2
		app.save_config()
		app.set_perf_low(on)
		notify.emit("性能模式已%s" % ("开启" if on else "关闭（回到自动判定）"))
	)
	checks.add_child(perf_check)
	var keep_check := UIKit.check_box("保持屏幕常亮（不熄屏停跑）", bool(cfg_bg.get("keep_screen_on", true)))
	keep_check.toggled.connect(func(on: bool):
		app.config_store.config["background"]["keep_screen_on"] = on
		app.save_config()
		DisplayServer.screen_set_keep_on(on)
		notify.emit("屏幕常亮已%s" % ("开启" if on else "关闭"))
	)
	checks.add_child(keep_check)
	var autosave_check := UIKit.check_box("切后台自动保存会话/工程", bool(cfg_bg.get("autosave_on_focus_out", true)))
	autosave_check.toggled.connect(func(on: bool):
		app.config_store.config["background"]["autosave_on_focus_out"] = on
		app.save_config()
		notify.emit("切后台自动保存已%s" % ("开启" if on else "关闭"))
	)
	checks.add_child(autosave_check)
	var start_lab_check := UIKit.check_box("默认切回「开发」页（保留上次主屏）", bool(cfg_start.get("start_in_lab", false)))
	start_lab_check.toggled.connect(func(on: bool):
		_ensure_startup_cfg()["start_in_lab"] = on
		app.save_config()
		notify.emit("默认主页设置已保存，下次打开编辑器生效")
	)
	checks.add_child(start_lab_check)
	var auto_fs_check := UIKit.check_box("触屏设备首次进主屏自动全屏", bool(cfg_start.get("auto_fullscreen_touch", true)))
	auto_fs_check.toggled.connect(func(on: bool):
		_ensure_startup_cfg()["auto_fullscreen_touch"] = on
		app.save_config()
		notify.emit("触屏自动全屏设置已保存")
	)
	checks.add_child(auto_fs_check)
	content.add_child(checks)

	# AI 面板默认窗口模式（仅 AI 面板自身）
	var mode_row := UIKit.flow(8, 6)
	mode_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode_row.add_child(UIKit.label("AI 面板下次打开默认窗口", 12, UIKit.TEXT2))
	var mode_opt := UIKit.option_button()
	mode_opt.custom_minimum_size = Vector2(150, 42)
	mode_opt.add_item("半屏（右侧停靠）")
	mode_opt.add_item("全屏")
	mode_opt.select(0 if str(app.config_store.config.get("ui", {}).get("mode", "half")) == "half" else 1)
	mode_opt.item_selected.connect(func(idx):
		app.config_store.config["ui"]["mode"] = "half" if idx == 0 else "full"
		app.save_config()
		notify.emit("AI 面板默认窗口已保存；下次打开生效")
	)
	mode_row.add_child(mode_opt)
	content.add_child(mode_row)

	content.add_child(UIKit.hline())
	content.add_child(UIKit.label("数据位置", 14, UIKit.TEXT))
	var cfg_l := UIKit.label("项目配置（不含密钥）：res://.tablet_forge/config.json\n凭据：user://tablet_ai_forge/secrets.json（不随项目提交）\n开发页 / 会话 / 快照 / 记忆 / 画板 / 配乐 / 场景：\n" + app.data_dir, 12, UIKit.MUTED, true)
	content.add_child(cfg_l)
	var btn_row := UIKit.flow(8, 6)
	var open_cfg := UIKit.button("打开项目配置目录", "secondary", true)
	open_cfg.pressed.connect(func(): OS.shell_open(app.project_root.path_join(".tablet_forge")))
	btn_row.add_child(open_cfg)
	var open_data := UIKit.button("打开项目数据目录", "secondary", true)
	open_data.pressed.connect(func(): OS.shell_open(app.data_dir))
	btn_row.add_child(open_data)
	content.add_child(btn_row)

	content.add_child(UIKit.hline())
	content.add_child(UIKit.label("插件信息与协议见「关于」页。", 12, UIKit.FAINT, true))


func on_shown() -> void:
	_rebuild()


# ===========================================================================
# 画板（导出参数与绘制开关；路径默认为空，不替用户决定写到哪里）
# ===========================================================================

func _art_cfg_get(key: String, fallback):
	var seg = app.config_store.config.get("art", {})
	if typeof(seg) != TYPE_DICTIONARY:
		return fallback
	return seg.get(key, fallback)


func _art_cfg_set(key: String, value) -> void:
	var seg = app.config_store.config.get("art", {})
	if typeof(seg) != TYPE_DICTIONARY:
		seg = {}
	seg[key] = value
	app.config_store.config["art"] = seg
	app.save_config()
	app.data_changed.emit("art")


func _build_art() -> void:
	_section_intro("画板", "顶栏「画板」的导出参数与绘制开关。这里留空 / 不动就是不覆盖画板里的当前状态。")
	var path_edit := UIKit.line_edit("导出路径，例如 res://art/player.png（留空 = 每次导出时选择保存位置）")
	path_edit.text = str(_art_cfg_get("path", ""))
	path_edit.custom_minimum_size = Vector2(0, 44)
	path_edit.text_changed.connect(func(t: String): _art_cfg_set("path", t.strip_edges()))
	_field_row("导出路径", path_edit, "画板里的「路径」框与此处同步；空着时点顶栏「导出」只要求指定路径，不会自动编一个文件名。")

	var scale_opt := UIKit.option_button()
	scale_opt.custom_minimum_size = Vector2(200, 44)
	for i in range(3):
		scale_opt.add_item(["×1（原始像素）", "×4", "×8"][i])
		scale_opt.set_item_metadata(i, i)
	scale_opt.select(clampi(int(_art_cfg_get("export_idx", 0)), 0, 2))
	scale_opt.item_selected.connect(func(i: int): _art_cfg_set("export_idx", i))
	_field_row("导出倍率", scale_opt, "整数倍最近邻放大，避免像素被平滑糊掉。")

	var sheet_opt := UIKit.option_button()
	sheet_opt.custom_minimum_size = Vector2(200, 44)
	sheet_opt.add_item("图集排版：横排")
	sheet_opt.add_item("图集排版：方阵")
	sheet_opt.select(clampi(int(_art_cfg_get("sheet_mode", 0)), 0, 1))
	sheet_opt.item_selected.connect(func(i: int): _art_cfg_set("sheet_mode", i))
	_field_row("图集排版", sheet_opt, "多个图块导出成一张 PNG 时的排法（方阵按 √n 分列）。")

	var sw_flow := UIKit.flow(10, 4)
	var sws: Array = [
		["grid", "显示像素网格"],
		["fill", "矩形 / 椭圆填充实心"],
		["mirror_x", "左右镜像绘制"],
		["mirror_y", "上下镜像绘制"],
	]
	for it in sws:
		var sw_default: bool = true if str(it[0]) == "grid" else false
		var cb := UIKit.check_box(str(it[1]), bool(_art_cfg_get(str(it[0]), sw_default)))
		cb.custom_minimum_size = Vector2(0, 44)
		cb.toggled.connect(func(on: bool): _art_cfg_set(str(it[0]), on))
		sw_flow.add_child(cb)
	content.add_child(sw_flow)
	content.add_child(UIKit.label("以上开关与画板左栏的图标按钮是同一份状态，改任一侧都会立刻生效。", 11, UIKit.FAINT, true))
	content.add_child(UIKit.hline())
	content.add_child(UIKit.label("画板左栏只显示工具图标（插件自绘图形，不用文字、不做可滚动的工具栏）；色卡、图层、图集、尺寸在画板右侧栏。", 11, UIKit.MUTED, true))
	var jump := UIKit.button("打开画板", "secondary", true)
	jump.pressed.connect(_open_art_screen)
	content.add_child(jump)


func _open_art_screen() -> void:
	if Engine.is_editor_hint() and OS.has_feature("editor"):
		EditorInterface.set_main_screen_editor("画板")
	else:
		notify.emit("请在 Godot 顶栏手动切到「画板」")


# ===========================================================================
# 安装更新（从仓库检查版本并把 addons/ 覆盖安装到当前工程）
# ===========================================================================

func _build_update() -> void:
	_section_intro("安装更新", "填好像素工坊的仓库地址后，「检查更新」对比仓库 VERSION，「安装更新」自动从仓库把 addons/ 覆盖安装到当前工程（覆盖前自动备份，失败自动回滚）。")
	if app.updater == null:
		content.add_child(UIKit.label("更新模块未就绪：请在 项目设置 → 插件 里启用「像素工坊核心」。", 12, UIKit.DANGER, true))
		return
	up_repo_edit = UIKit.line_edit("https://github.com/账号/仓库名，或 owner/repo（也支持 gitee.com）")
	up_repo_edit.text = app.updater.repo()
	up_repo_edit.custom_minimum_size = Vector2(0, 44)
	up_repo_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	up_repo_edit.text_submitted.connect(func(t: String): _on_update_save_repo(t))
	var open_b := UIKit.button("打开仓库页", "ghost", true)
	open_b.pressed.connect(_on_update_open_repo)
	var row1 := UIKit.hbox(8)
	row1.add_child(up_repo_edit)
	row1.add_child(open_b)
	content.add_child(row1)

	up_branch_edit = UIKit.line_edit("留空 = 自动探测 main / master / dev / develop")
	up_branch_edit.text = app.updater.branch()
	up_branch_edit.custom_minimum_size = Vector2(0, 44)
	up_branch_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	up_branch_edit.text_submitted.connect(func(t: String): _on_update_save_branch(t))
	var row1b := UIKit.hbox(8)
	row1b.add_child(up_branch_edit)
	var save_b := UIKit.button("保存地址", "secondary", true)
	save_b.pressed.connect(func(): _on_update_save_repo(up_repo_edit.text))
	row1b.add_child(save_b)
	content.add_child(row1b)

	var btns := UIKit.flow(8, 6)
	up_check_btn = UIKit.button("检查更新", "secondary", true)
	up_check_btn.custom_minimum_size = Vector2(110, 42)
	up_check_btn.pressed.connect(_on_update_check)
	btns.add_child(up_check_btn)
	up_install_btn = UIKit.button("安装更新", "primary", true)
	up_install_btn.custom_minimum_size = Vector2(120, 42)
	up_install_btn.pressed.connect(_on_update_install)
	btns.add_child(up_install_btn)
	up_cancel_btn = UIKit.button("取消", "ghost", true)
	up_cancel_btn.pressed.connect(func(): app.updater.cancel())
	btns.add_child(up_cancel_btn)
	var reload_b := UIKit.button("重新载入工程", "secondary", true)
	reload_b.tooltip_text = "覆盖脚本 / plugin.cfg 之后必须重新载入才会生效"
	reload_b.pressed.connect(_on_update_reload)
	btns.add_child(reload_b)
	var back_b := UIKit.button("打开备份目录", "ghost", true)
	back_b.pressed.connect(_on_update_open_backup)
	btns.add_child(back_b)
	content.add_child(btns)

	up_status_lbl = UIKit.label("", 13, UIKit.TEXT, true)
	up_status_lbl.custom_minimum_size = Vector2(0, 0)
	content.add_child(up_status_lbl)
	up_detail_lbl = UIKit.label("", 11, UIKit.MUTED, true)
	content.add_child(up_detail_lbl)
	content.add_child(UIKit.hline())
	content.add_child(UIKit.label(
		"更新范围只有仓库里的 addons/（六个插件目录），不会动你的游戏工程文件；被覆盖的原文件先备份到 user://tablet_forge/update_backup/。\n平板端（Android / 鸿蒙）需要工程目录可写（自编译模板 + 外置存储授权）才能落盘，写不进去时会明确报错。\n地址与开关都保存在 res://.tablet_forge/config.json 的 update 段，四个顶栏插件与 AI 助手共用同一份。",
		11, UIKit.FAINT, true))
	_sync_update_ui()


func _on_update_save_repo(t: String) -> void:
	if app.updater == null:
		return
	var err: String = app.updater.set_repo(t)
	if err != "":
		notify.emit(err)
		return
	notify.emit("仓库地址已保存")
	if up_branch_edit != null and is_instance_valid(up_branch_edit):
		app.updater.set_branch(up_branch_edit.text)
	_sync_update_ui()


func _on_update_save_branch(t: String) -> void:
	if app.updater != null:
		app.updater.set_branch(t)
		notify.emit("分支已保存")
		_sync_update_ui()


func _on_update_check() -> void:
	if app.updater == null:
		return
	app.updater.check()
	_sync_update_ui()


func _on_update_install() -> void:
	if app.updater == null:
		return
	if up_install_confirm == null:
		up_install_confirm = ConfirmationDialog.new()
		up_install_confirm.title = "确认从仓库安装更新"
		up_install_confirm.ok_button_text = "备份并安装"
		up_install_confirm.cancel_button_text = "取消"
		up_install_confirm.confirmed.connect(_do_update_install)
		add_child(up_install_confirm)
	var i: Dictionary = app.updater.last
	if str(i.get("remote", "")) == "":
		notify.emit("先点「检查更新」拿到仓库版本")
		return
	if not bool(i.get("has_update", false)):
		notify.emit("已经是最新版本，无需安装")
		return
	up_install_confirm.dialog_text = "将从仓库 %s（分支 %s）覆盖安装到当前工程：\n%s → %s\n\n被替换的文件先备份到 user://tablet_forge/update_backup/，中途失败自动回滚；只动 addons/ 目录，装完需要重新载入工程。" % [str(i.get("repo", "")), str(i.get("ref", "")), Version.text(), "v" + str(i.get("remote", ""))]
	up_install_confirm.popup_centered()


func _do_update_install() -> void:
	app.updater.install()
	_sync_update_ui()
	notify.emit("开始从仓库安装更新，进度见本页")


func _on_update_open_repo() -> void:
	var raw := ""
	if up_repo_edit != null and is_instance_valid(up_repo_edit):
		raw = up_repo_edit.text.strip_edges()
	if raw == "":
		raw = app.updater.repo()
	var url: String = app.updater.page_url(raw)
	if url == "":
		notify.emit("仓库地址不可用：填 owner/repo 或完整的 GitHub / Gitee 仓库页链接")
		return
	OS.shell_open(url)


func _on_update_open_backup() -> void:
	var d := OS.get_user_data_dir().path_join("tablet_forge/update_backup")
	if DirAccess.open(d) == null:
		notify.emit("还没有备份目录（安装过一次更新后自动生成）")
		return
	OS.shell_open(d)


func _on_update_reload() -> void:
	# EditorInterface 只在编辑器里存在（预设脚本以普通场景跑视图时没有）
	if not Engine.is_editor_hint() or not OS.has_feature("editor"):
		notify.emit("请在 Godot 编辑器里手动 项目 → 重新载入当前工程")
		return
	if not EditorInterface.has_method("restart_editor"):
		notify.emit("当前 Godot 版本不支持自动重启，请手动 项目 → 重新载入当前工程")
		return
	EditorInterface.restart_editor(true)


func _on_update_state(info: Dictionary) -> void:
	_sync_update_ui()


func _on_update_progress(done: int, total: int, path: String) -> void:
	if up_detail_lbl == null or not is_instance_valid(up_detail_lbl):
		return
	up_detail_lbl.text = "已写入 %d/%d · %s" % [done, total, path]


func _sync_update_ui() -> void:
	if app == null or app.updater == null:
		return
	var i: Dictionary = app.updater.last
	var local: String = Version.text()
	var remote := str(i.get("remote", ""))
	var checking := bool(i.get("checking", false))
	var err := str(i.get("error", ""))
	var head: String
	if checking:
		head = "正在处理：%s" % str(i.get("note", "请稍候…"))
	elif err != "":
		head = "失败：" + err
	elif remote == "":
		head = "当前版本 %s · 还没有检查过仓库" % local
	elif bool(i.get("has_update", false)):
		head = "当前 %s → 仓库 %s（分支 %s）· 可以安装" % [local, remote, str(i.get("ref", ""))]
	else:
		head = "当前 %s · 仓库已是最新（%s）" % [local, remote]
	if bool(i.get("installed", false)):
		head += "\n" + str(i.get("note", ""))
	if up_status_lbl != null and is_instance_valid(up_status_lbl):
		up_status_lbl.text = head
		var col: Color = UIKit.DANGER if err != "" else (UIKit.ACCENT if bool(i.get("has_update", false)) else UIKit.MUTED)
		up_status_lbl.add_theme_color_override("font_color", col)
	if up_detail_lbl != null and is_instance_valid(up_detail_lbl):
		var note := str(i.get("note_text", ""))
		up_detail_lbl.text = note if note != "" else str(i.get("note", ""))
	if up_install_btn != null and is_instance_valid(up_install_btn):
		up_install_btn.disabled = checking or not bool(i.get("has_update", false))
	if up_check_btn != null and is_instance_valid(up_check_btn):
		up_check_btn.disabled = checking


# ===========================================================================
# 关于
# ===========================================================================

func _load_about_icon() -> Texture2D:
	var svg_path := "res://addons/tablet_forge/icon.svg"
	if not FileAccess.file_exists(svg_path):
		return null
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(svg_path)
	var img := Image.new()
	if img.load_svg_from_buffer(bytes, 1.0) != OK:
		return null
	return ImageTexture.create_from_image(img)


func _build_about() -> void:
	content.add_child(UIKit.label("关于", 14, UIKit.TEXT))
	var card := UIKit.panel(UIKit.CARD, 14, UIKit.BORDER_SOFT, 1, Vector4(14, 14, 14, 14))
	var row := UIKit.hbox(12)
	var tex := _load_about_icon()
	if tex != null:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(64, 64)
		tr.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(tr)
	var tv := UIKit.vbox(4)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_child(UIKit.label("像素工坊 Pixel Forge", 16, UIKit.TEXT))
	tv.add_child(UIKit.label(Version.label() + " · 适配 Godot 4.7.x · 纯 GDScript", 12, UIKit.MUTED, true))
	tv.add_child(UIKit.label("开源协议：MIT License", 12, UIKit.ACCENT))
	row.add_child(tv)
	card.add_child(row)
	content.add_child(card)


	var btns := UIKit.flow(8, 6)
	var up_btn := UIKit.button("检查 / 安装更新", "secondary", true)
	up_btn.tooltip_text = "从仓库拉取最新版 addons/ 覆盖安装"
	up_btn.pressed.connect(func(): _set_section("update"))
	btns.add_child(up_btn)
	var lic_btn := UIKit.button("打开 LICENSE 文件", "secondary", true)
	lic_btn.pressed.connect(func():
		var p := ProjectSettings.globalize_path("res://addons/tablet_forge/LICENSE")
		if FileAccess.file_exists(p):
			OS.shell_open(p)
		else:
			notify.emit("未找到 LICENSE 文件")
	)
	btns.add_child(lic_btn)
	content.add_child(btns)
	if app.updater != null and bool(app.updater.last.get("installed", false)):
		content.add_child(UIKit.label("上次安装更新：%s" % str(app.updater.last.get("note", "")), 12, UIKit.ACCENT, true))

	content.add_child(UIKit.hline())
	content.add_child(UIKit.label("数据位置", 13, UIKit.TEXT))
	content.add_child(UIKit.label("项目配置（不含密钥）：res://.tablet_forge/config.json\n凭据：user://tablet_ai_forge/secrets.json（不随项目提交）\n开发页：res://.tablet_forge/lab.json（参考图副本在 .tablet_forge/refs/，流程可导出 dev_plan.md）\n会话 / 快照 / 记忆 / 画板 / 配乐数据：\n" + app.data_dir, 12, UIKit.MUTED, true))
	var data_btns := UIKit.flow(8, 6)
	var open_cfg := UIKit.button("打开项目配置目录", "secondary", true)
	open_cfg.pressed.connect(func(): OS.shell_open(app.project_root.path_join(".tablet_forge")))
	data_btns.add_child(open_cfg)
	var open_data := UIKit.button("打开项目数据目录", "secondary", true)
	open_data.pressed.connect(func(): OS.shell_open(app.data_dir))
	data_btns.add_child(open_data)
	content.add_child(data_btns)


func _build_vcmds() -> void:
	_section_intro("虚拟命令", "自定义指令与所需权限；{{input}} 接收补充输入。")
	vcmd_list_box = UIKit.vbox(4)
	content.add_child(vcmd_list_box)
	content.add_child(UIKit.hline(UIKit.BORDER))
	vcmd_form_title = UIKit.label("新建命令", 14, UIKit.TEXT)
	content.add_child(vcmd_form_title)
	content.add_child(UIKit.label("名称", 12, UIKit.MUTED))
	vcmd_name_edit = UIKit.line_edit("例如：检查脚本规范")
	vcmd_name_edit.max_length = 40
	content.add_child(vcmd_name_edit)
	content.add_child(UIKit.label("输入文本（交给 AI 的指令，可用 {{input}} 接收补充输入）", 12, UIKit.MUTED))
	vcmd_input_edit = UIKit.text_edit("写清楚要 AI 做什么……")
	vcmd_input_edit.custom_minimum_size = Vector2(0, 120)
	content.add_child(vcmd_input_edit)
	content.add_child(UIKit.label("需要的权限", 12, UIKit.MUTED))
	var pm := UIKit.flow(10, 2)
	vcmd_perm_checks.clear()
	for it in app.vcmd.PERM_OPTS:
		var k := str(it[0])
		var cb := UIKit.check_box(str(it[1]), k == "read")
		cb.tooltip_text = str(it[2])
		cb.custom_minimum_size = Vector2(0, 42)
		pm.add_child(cb)
		vcmd_perm_checks[k] = cb
	content.add_child(pm)
	var btns := UIKit.hbox(8)
	var save_b := UIKit.button("保存命令", "primary")
	save_b.pressed.connect(_on_vcmd_save)
	btns.add_child(save_b)
	var clear_b := UIKit.button("清空表单", "ghost")
	clear_b.pressed.connect(_on_vcmd_clear)
	btns.add_child(clear_b)
	content.add_child(btns)
	content.add_child(UIKit.label("写操作调用前需确认。", 11, UIKit.ACCENT, true))
	_rebuild_vcmd_list()


func _rebuild_vcmd_list() -> void:
	if vcmd_list_box == null or not is_instance_valid(vcmd_list_box):
		return
	UIKit.clear_children(vcmd_list_box)
	var items: Array = app.vcmd.all()
	if items.is_empty():
		vcmd_list_box.add_child(UIKit.label("还没有命令。", 12, UIKit.MUTED))
		return
	for i in range(items.size()):
		var c: Dictionary = items[i]
		var row := UIKit.hbox(8)
		var left := UIKit.vbox(2)
		left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		left.add_child(UIKit.label(str(c.get("name", "")), 14, UIKit.TEXT))
		var meta := str(app.vcmd.perms_summary(c.get("perms", [])))
		var preview := str(c.get("input", "")).replace("\n", " ").strip_edges()
		if preview.length() > 60:
			preview = preview.substr(0, 60) + "…"
		left.add_child(UIKit.label("权限：" + meta + (" · " + preview if preview != "" else ""), 11, UIKit.MUTED, true))
		row.add_child(left)
		var sw := CheckButton.new()
		sw.button_pressed = bool(c.get("enabled", true))
		sw.focus_mode = Control.FOCUS_NONE
		sw.tooltip_text = "启用 / 停用该命令"
		sw.toggled.connect(_on_vcmd_enabled_toggled.bind(str(c.get("id", ""))))
		row.add_child(sw)
		var eb := UIKit.button("编辑", "secondary", true)
		eb.pressed.connect(_on_vcmd_edit.bind(str(c.get("id", ""))))
		row.add_child(eb)
		var db := UIKit.button("删除", "danger", true)
		db.pressed.connect(_on_vcmd_delete.bind(str(c.get("id", ""))))
		row.add_child(db)
		vcmd_list_box.add_child(row)
		if i < items.size() - 1:
			vcmd_list_box.add_child(UIKit.hline())


func _on_vcmd_edit(id: String) -> void:
	var c: Dictionary = app.vcmd.find(id)
	if c.is_empty():
		return
	vcmd_edit_id = str(c.get("id", ""))
	if vcmd_form_title != null:
		vcmd_form_title.text = "编辑命令：" + str(c.get("name", ""))
	if vcmd_name_edit != null:
		vcmd_name_edit.text = str(c.get("name", ""))
	if vcmd_input_edit != null:
		vcmd_input_edit.text = str(c.get("input", ""))
	var perms: Array = c.get("perms", [])
	for k in vcmd_perm_checks.keys():
		if vcmd_perm_checks[k] != null and is_instance_valid(vcmd_perm_checks[k]):
			vcmd_perm_checks[k].button_pressed = str(k) in perms


func _on_vcmd_clear() -> void:
	vcmd_edit_id = ""
	if vcmd_form_title != null:
		vcmd_form_title.text = "新建命令"
	if vcmd_name_edit != null:
		vcmd_name_edit.text = ""
	if vcmd_input_edit != null:
		vcmd_input_edit.text = ""
	for k in vcmd_perm_checks.keys():
		if vcmd_perm_checks[k] != null and is_instance_valid(vcmd_perm_checks[k]):
			vcmd_perm_checks[k].button_pressed = str(k) == "read"


func _vcmd_selected_perms() -> Array:
	var out: Array = []
	for it in app.vcmd.PERM_OPTS:
		var k := str(it[0])
		if vcmd_perm_checks.has(k) and vcmd_perm_checks[k] != null and is_instance_valid(vcmd_perm_checks[k]) and vcmd_perm_checks[k].button_pressed:
			out.append(k)
	return out


func _on_vcmd_save() -> void:
	if vcmd_name_edit == null or vcmd_input_edit == null:
		return
	var nm := vcmd_name_edit.text.strip_edges()
	if nm == "":
		notify.emit("命令名称不能为空")
		return
	var txt := vcmd_input_edit.text
	var perms := _vcmd_selected_perms()
	if vcmd_edit_id != "":
		var ok_up: bool = app.vcmd.update(vcmd_edit_id, nm, txt, perms)
		if not ok_up:
			notify.emit("保存失败：名称与其他命令重复")
			return
	else:
		var made: Dictionary = app.vcmd.add(nm, txt, perms)
		if made.is_empty():
			notify.emit("保存失败：已有同名命令")
			return
	_on_vcmd_clear()
	_rebuild_vcmd_list()
	notify.emit("虚拟命令已保存")


func _on_vcmd_delete(id: String) -> void:
	if app.vcmd.remove(id):
		if vcmd_edit_id == id:
			_on_vcmd_clear()
		_rebuild_vcmd_list()


func _on_vcmd_enabled_toggled(on: bool, id: String) -> void:
	app.vcmd.set_enabled(id, on)

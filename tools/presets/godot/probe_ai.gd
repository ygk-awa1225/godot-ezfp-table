extends SceneTree
## 预设 AI 链路探针：校验配置、工具 schema、计费、HTTP 请求、工具循环、权限与界面。
## 由 tools/pf ai 启动本地 OpenAI 兼容 mock 后调用；PF_AI_MOCK_URL 指向 mock 的 /v1。

const APP_PATH := "res://addons/tablet_forge_core/core/app.gd"
const UIKIT_PATH := "res://addons/tablet_forge_core/ui/ui_kit.gd"

var _pass := 0
var _fail := 0


func _ok(tag: String, detail: String = "") -> void:
	_pass += 1
	print("[ai] OK ", tag, ("" if detail == "" else " :: " + detail))


func _bad(tag: String, detail: String = "") -> void:
	_fail += 1
	print("[ai] FAIL ", tag, ("" if detail == "" else " :: " + detail))


func _chk(cond: bool, tag: String, detail: String = "") -> void:
	if cond:
		_ok(tag, detail)
	else:
		_bad(tag, detail)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ui_root := Control.new()
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_root().add_child(ui_root)
	var UIKit = load(UIKIT_PATH)
	UIKit.apply_tree(ui_root)
	var host := Node.new()
	ui_root.add_child(host)
	var app = load(APP_PATH).new(host)
	await process_frame

	# ---- 1. 配置与凭据 ----
	var cs = app.config_store
	var primary: String = cs.primary_profile_id()
	var helper: String = cs.helper_profile_id()
	var profiles: Dictionary = cs.config.get("providers", {}).get("profiles", {})
	_chk(not cs.profile(primary).is_empty(), "配置：主模型 profile 存在", primary)
	_chk(not cs.profile(helper).is_empty(), "配置：省钱代理 profile 存在", helper)
	_chk(str(cs.profile(primary).get("base_url", "")) != "", "配置：主模型 Base URL 非空")
	var need_key := bool(cs.profile(primary).get("require_key", false))
	var has_key: bool = str(cs.get_secret(str(cs.profile(primary).get("api_key_ref", "")))) != ""
	print("[ai] INFO 主模型 require_key=", need_key, " 已配置密钥=", has_key,
		"（未填密钥时需到 设置 → 模型 填写，或切换本地 Ollama）")
	if need_key and not has_key:
		var r_nokey: Dictionary = await app.providers.chat(primary, [{"role": "user", "content": "hi"}])
		_chk(not bool(r_nokey.get("ok", false)) and "API Key" in str(r_nokey.get("error", "")),
			"配置：未填 Key 时拦截并给出明确提示", str(r_nokey.get("error", "")))
	else:
		_chk(not need_key or has_key, "配置：主模型 API Key 与 require_key 一致")
	_ok("配置：已注册 profile", str(profiles.keys()))
	_ok("权限：AI 权限模式", str(app.security.ai_permission()))
	var mcp_st: Dictionary = app.mcp.status_summary()
	_ok("MCP：当前状态", str(mcp_st))

	# ---- 2. 内置工具 schema ----
	var tool_defs: Array = app.tools.get_openai_tools()
	var bad_schemas: Array = []
	for td in tool_defs:
		var fn: Dictionary = td.get("function", {}) if typeof(td) == TYPE_DICTIONARY else {}
		var params: Dictionary = fn.get("parameters", {})
		var props = params.get("properties", null)
		var req = params.get("required", [])
		if str(td.get("type", "")) != "function" or str(fn.get("name", "")) == "" or str(fn.get("description", "")) == "" or typeof(params) != TYPE_DICTIONARY or str(params.get("type", "")) != "object" or typeof(props) != TYPE_DICTIONARY or typeof(req) != TYPE_ARRAY:
			bad_schemas.append(str(fn.get("name", "?")))
			continue
		for r in req:
			if not props.has(str(r)):
				bad_schemas.append(str(fn.get("name", "?")) + ":required 缺少 " + str(r))
	_chk(tool_defs.size() > 20, "工具：OpenAI 工具注册数量", str(tool_defs.size()))
	_chk(bad_schemas.is_empty(), "工具：全部 schema 合法", str(bad_schemas))
	_chk(app.tools.helper_tool_defs().size() == 3, "工具：省钱代理只读工具限制")
	var mutating_ok := true
	for td in tool_defs:
		var n := str(td.get("function", {}).get("name", ""))
		if n in ["write_file", "delete_path", "edit_scene"] and not app.tools.is_mutating(n):
			mutating_ok = false
	_chk(mutating_ok, "工具：高危写操作已标记 mutating")

	# ---- 3. 计费与用量归一 ----
	var usage: Dictionary = app.providers.normalize_usage({"prompt_tokens": 1000, "completion_tokens": 500, "prompt_tokens_details": {"cached_tokens": 200}})
	_chk(int(usage["cached"]) == 200 and int(usage["total"]) == 1500, "计费：usage 归一", str(usage))
	_chk(app.providers.cost_for(primary, usage) > 0.0, "计费：主模型费用计算", str(app.providers.cost_for(primary, usage)))
	_chk(app.providers.cost_for(helper, usage) == 0.0, "计费：本地代理零费用")

	# ---- 4. 在线链路（本地 mock OpenAI 兼容服务）----
	var mock_url := OS.get_environment("PF_AI_MOCK_URL")
	if mock_url == "":
		print("[ai] SKIP 在线链路（未设置 PF_AI_MOCK_URL）")
	else:
		var cfg: Dictionary = cs.config["providers"]
		var mock_prof := {
			"label": "本地验证 Mock", "base_url": mock_url, "model": "mock-model",
			"api_key_ref": "ai_probe_key", "require_key": true, "supports_tools": true,
			"timeout": 15, "temperature": 0.2,
			"pricing": {"mode": "flat", "flat": {"input": 1.0, "cached_input": 0.1, "output": 2.0}}
		}
		cfg["profiles"]["ai_probe_mock"] = mock_prof
		cfg["primary"] = "ai_probe_mock"
		cs.secrets["ai_probe_key"] = "sk-probe-valid"
		_chk(app.providers._headers(cs.profile("ai_probe_mock")).has("Authorization: Bearer sk-probe-valid"),
			"请求：API Key 注入 Authorization 头")
		var lm: Dictionary = await app.providers.list_models("ai_probe_mock")
		_chk(bool(lm.get("ok", false)) and (lm.get("models", []) as Array).has("mock-model"),
			"请求：GET /models 列模型", str(lm))

		var r1: Dictionary = await app.providers.chat("ai_probe_mock", [{"role": "user", "content": "你好"}])
		_chk(bool(r1.get("ok", false)) and str(r1.get("message", {}).get("content", "")) != "",
			"请求：POST /chat/completions 正常文本", str(r1.get("message", {}).get("content", "")))
		_chk(float(r1.get("cost", 0.0)) > 0.0, "计费：响应后写入费用", str(r1.get("cost")))

		cs.secrets["ai_probe_key"] = "unauthorized"
		var r401: Dictionary = await app.providers.chat("ai_probe_mock", [{"role": "user", "content": "测试鉴权"}])
		_chk(not bool(r401.get("ok", false)) and "401" in str(r401.get("error", "")),
			"错误：401 服务端错误解析", str(r401.get("error", "")))
		cs.secrets["ai_probe_key"] = "sk-probe-valid"

		# 工具循环：mock 第一轮返回 list_dir 的 tool_calls，第二轮返回总结文本
		var sig_msg: Array = []
		var sig_tool: Array = []
		var sig_done: Array = []
		app.agent.assistant_message.connect(func(m): sig_msg.append(m))
		app.agent.tool_finished.connect(func(i): sig_tool.append(i))
		app.agent.turn_finished.connect(func(i): sig_done.append(i))
		await app.agent.run_turn("请列出项目根目录")
		_chk(sig_tool.size() == 1 and bool(sig_tool[0].get("ok", false)),
			"工具循环：list_dir 执行成功", str(sig_tool))
		_chk(sig_msg.size() >= 1, "工具循环：收到助手总结消息")
		_chk(sig_done.size() == 1 and bool(sig_done[0].get("ok", false)),
			"工具循环：turn_finished.ok=true", str(sig_done))
		var has_tool_result := false
		for m in app.agent.messages:
			if str(m.get("role", "")) == "tool":
				has_tool_result = true
		_chk(has_tool_result, "会话：工具结果已写入消息历史")
		_chk(int(app.agent.session.get("tokens", {}).get("input", 0)) > 0, "会话：token 用量已累计")

		# 权限开关即时生效
		var sec_cfg: Dictionary = cs.config["security"]
		var old_perm: String = str(sec_cfg.get("ai_permission", "default"))
		sec_cfg["ai_permission"] = "none"
		var r_none: Dictionary = await app.tools.execute("list_dir", {"path": "res://"})
		_chk(not bool(r_none.get("ok", false)) and "无" in str(r_none.get("content", "")),
			"权限：AI 权限=无 时拒绝工具调用", str(r_none.get("content", "")))
		sec_cfg["ai_permission"] = old_perm

		# 省钱代理子任务
		cfg["profiles"]["ai_probe_helper"] = {
			"label": "本地验证 Helper", "base_url": mock_url, "model": "mock-model",
			"api_key_ref": "", "require_key": false, "supports_tools": true,
			"timeout": 15, "temperature": 0.2,
			"pricing": {"mode": "flat", "flat": {"input": 0.0, "cached_input": 0.0, "output": 0.0}}
		}
		cs.config["helper"]["profile"] = "ai_probe_helper"
		var hr: Dictionary = await app.agent._run_helper_tool({"task": "读取并摘要项目结构"})
		_chk(bool(hr.get("ok", false)), "省钱代理：只读子任务调用成功", str(hr.get("content", hr.get("error", ""))).substr(0, 80))

	# ---- 5. AI 相关界面 ----
	var views := {
		"chat": "res://addons/tablet_forge/ui/chat_view.gd",
		"settings": "res://addons/tablet_forge/ui/settings_view.gd",
		"main_panel": "res://addons/tablet_forge/ui/main_panel.gd",
	}
	for k in views.keys():
		var v: Control = load(views[k]).new()
		ui_root.add_child(v)
		await process_frame
		v.build(app)
		await process_frame
		if v.has_method("on_shown"):
			v.on_shown()
		await process_frame
		_chk(v.get_child_count() > 0, "界面：%s 构建成功" % k, "子节点=%d" % v.get_child_count())
		ui_root.remove_child(v)
		v.free()
		await process_frame

	print("[ai] ALL DONE pass=%d fail=%d" % [_pass, _fail])
	quit()

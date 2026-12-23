# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 权限网关：路径边界、高危操作分级、项目外路径授权、AI 权限档位（完全 / 默认 / 无）与审计。
## 默认档位：项目内放行、项目外逐次申请；受保护目录（凭据 / 配置 / 缓存）永远禁止 AI 直接访问。
## 插件自身代码默认禁止 AI 写入，可在 设置 → 权限与高危 → AI 修改插件 中按插件单独开放。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

signal approval_changed
signal audit_changed

const OP_TITLES := {
	"overwrite_existing": "覆盖已有文件",
	"delete": "删除或移动文件",
	"scene_edit": "修改场景",
	"project_settings": "修改项目设置",
	"network_download": "联网下载资源",
	"mcp_call": "调用 MCP 工具",
	"shell": "执行终端命令"
}

const OP_RISK := {
	"overwrite_existing": "medium",
	"delete": "high",
	"scene_edit": "high",
	"project_settings": "high",
	"network_download": "medium",
	"mcp_call": "medium",
	"shell": "high"
}

const AI_PERMISSIONS := ["full", "default", "none"]

## 允许单独开放给 AI 修改的插件目录清单（目录名即 addons/ 下的文件夹名）。
const PLUGIN_EDIT_CATALOG := [
	{"id": "fpmakers", "name": "FPMakers 总控", "desc": "顶栏总控页与模块开关注册表"},
	{"id": "tablet_forge_core", "name": "共享内核", "desc": "运行时 / 权限网关 / 配置 / UIKit（改动风险最高）"},
	{"id": "tablet_forge", "name": "AI 助手", "desc": "右侧面板、设置、对话、MCP"},
	{"id": "tablet_forge_lab", "name": "开发", "desc": "顶栏「开发」主屏幕"},
	{"id": "tablet_forge_art", "name": "画板", "desc": "顶栏「画板」主屏幕"},
	{"id": "tablet_forge_music", "name": "配乐", "desc": "顶栏「配乐」主屏幕"},
	{"id": "tablet_forge_3d", "name": "3D 白盒", "desc": "顶栏「3D」主屏幕"},
	{"id": "tablet_forge_tools", "name": "工具链", "desc": "顶栏「工具」主屏幕（音效库 / 关卡 / 命名空间 / 像素场景 / 纸艺场景）"}
]

var config_store
var project_root: String = ""
var project_cfg_dir: String = ""
var project_godot_dir: String = ""
var addon_dirs: Array = []
var app_data_dir: String = ""
var secrets_path: String = ""
var audit_path: String = ""
var approval_handler: Callable = Callable()

var _pending: Dictionary = {}
var _seq: int = 0
var _grants: Dictionary = {}


func _init(p_config_store, p_app_data_dir: String) -> void:
	config_store = p_config_store
	project_root = Util.norm_for_compare(config_store.project_root)
	project_cfg_dir = project_root.path_join(".tablet_forge")
	project_godot_dir = project_root.path_join(".godot")
	for _d in ["fpmakers", "tablet_forge_core", "tablet_forge", "tablet_forge_lab", "tablet_forge_art", "tablet_forge_music", "tablet_forge_3d", "tablet_forge_tools"]:
		addon_dirs.append(project_root.path_join("addons").path_join(_d))
	app_data_dir = Util.canonical_path(p_app_data_dir)
	secrets_path = Util.canonical_path(config_store.secrets_path)
	audit_path = app_data_dir.path_join("audit.jsonl")


# ---------------------------------------------------------------------------
# AI 权限档位与插件修改开放清单
# ---------------------------------------------------------------------------

## 当前 AI 权限档位：full（完全）/ default（默认）/ none（无）。
func ai_permission() -> String:
	var sec = config_store.config.get("security", {})
	var v := "default"
	if typeof(sec) == TYPE_DICTIONARY:
		v = str(sec.get("ai_permission", "default"))
	return v if v in AI_PERMISSIONS else "default"


static func plugin_edit_catalog() -> Array:
	return PLUGIN_EDIT_CATALOG


## 该插件目录是否已对 AI 开放写入（需同时打开总开关并勾选该插件）。
func plugin_edit_allowed(plugin_id: String) -> bool:
	if plugin_id == "":
		return false
	var sec = config_store.config.get("security", {})
	if typeof(sec) != TYPE_DICTIONARY:
		return false
	var pe = sec.get("plugin_edit", {})
	if typeof(pe) != TYPE_DICTIONARY or not bool(pe.get("enabled", false)):
		return false
	var allowed = pe.get("plugins", {})
	if typeof(allowed) == TYPE_DICTIONARY:
		return bool(allowed.get(plugin_id, false))
	if typeof(allowed) == TYPE_ARRAY:
		return plugin_id in allowed
	return false


func _plugin_id_for_path(abs_path: String) -> String:
	for _ad in addon_dirs:
		if Util.is_inside(abs_path, _ad):
			return str(_ad).get_file()
	return ""


func plugin_edit_allowed_for_path(abs_path: String) -> bool:
	return plugin_edit_allowed(_plugin_id_for_path(abs_path))


# ---------------------------------------------------------------------------
# 路径授权
# ---------------------------------------------------------------------------

## for_ai=false 用于人类操作（导入等）：始终不开放插件目录；AI 写入才检查插件开放清单。
func _internal_deny_reason(abs_path: String, access: String, for_ai: bool = true) -> String:
	if Util.is_inside(abs_path, app_data_dir) or abs_path == secrets_path:
		return "该路径属于插件内部数据或凭据，AI 不能直接访问"
	if Util.is_inside(abs_path, project_cfg_dir):
		return "res://.tablet_forge 是权限与插件配置目录，AI 不能直接读写"
	if Util.is_inside(abs_path, project_godot_dir):
		return "res://.godot 是 Godot 缓存目录，AI 不能直接读写"
	if access == "write":
		for _ad in addon_dirs:
			if Util.is_inside(abs_path, _ad):
				var pid := str(_ad).get_file()
				if for_ai and plugin_edit_allowed(pid):
					return ""
				return "res://addons/tablet_forge* 是插件自身代码，禁止 AI 修改（可在 设置 → 权限与高危 → AI 修改插件 中单独开放该插件）"
	return ""


func is_protected_for_write(abs_path: String, for_ai: bool = false) -> bool:
	return _internal_deny_reason(abs_path, "write", for_ai) != ""


func resolve_path(raw: String) -> String:
	return Util.canonical_path(raw, project_root)


func authorize_path(raw: String, access: String, tool: String, ctx: Dictionary = {}) -> Dictionary:
	var abs_path := resolve_path(raw)
	if raw.strip_edges() == "":
		return {"ok": false, "error": "路径不能为空", "abs": abs_path}
	var is_helper := bool(ctx.get("helper", false))
	var perm := ai_permission() if not is_helper else "default"
	if perm == "none":
		_record_audit({"event": "deny", "tool": tool, "op": access, "summary": _show_path(abs_path), "decision": "policy:ai_none"})
		return {"ok": false, "error": "当前 AI 权限为「无」：禁止读取或修改任何文件，也不能调用工具（可在 设置 → 权限与高危 → AI 权限 调整）", "abs": abs_path}
	var deny_reason := _internal_deny_reason(abs_path, access, not is_helper)
	if deny_reason != "":
		return {"ok": false, "error": deny_reason, "abs": abs_path}
	if Util.is_inside(abs_path, project_root):
		return {"ok": true, "abs": abs_path}
	# 以下全部是项目外的路径
	if is_helper:
		return {"ok": false, "error": "省钱代理只有项目内只读权限，不能访问项目外路径", "abs": abs_path}
	if perm == "full":
		_record_audit({"event": "allow", "tool": tool, "op": "outside_" + access, "summary": _show_path(abs_path), "decision": "policy:ai_full"})
		return {"ok": true, "abs": abs_path}
	var policy := str(config_store.config.get("security", {}).get("outside_project", "ask"))
	if policy == "deny":
		_record_audit({"event": "deny", "tool": tool, "op": "outside_" + access, "summary": _show_path(abs_path), "decision": "policy:deny"})
		return {"ok": false, "error": "策略禁止访问项目外路径：" + _show_path(abs_path), "abs": abs_path}
	if _has_path_grant(abs_path, access):
		return {"ok": true, "abs": abs_path}
	var is_write := access == "write"
	var is_dir := DirAccess.dir_exists_absolute(abs_path) or raw.strip_edges().ends_with("/") or abs_path.get_extension() == ""
	var req := {
		"kind": "outside_write" if is_write else "outside_read",
		"risk": "high" if is_write else "medium",
		"tool": tool,
		"op": "outside_" + access,
		"title": "在项目以外写入文件" if is_write else "访问项目以外的文件",
		"summary": ("写入 " if is_write else "读取 ") + _show_path(abs_path),
		"details": ("工具：%s\n路径：%s\n说明：项目外路径不受沙箱快照保护。%s" % [tool, abs_path, "写入可能覆盖或创建项目外的文件。" if is_write else "仅读取或列目录。"]),
		"grantable": true,
		"scope": {"type": "outside_path", "path": abs_path, "access": access, "recursive": is_dir}
	}
	var res: Dictionary = await _ask(req, ctx)
	if res.get("allow", false):
		return {"ok": true, "abs": abs_path, "granted": res.get("remember", false)}
	return {"ok": false, "error": "用户拒绝了项目外路径访问：" + _show_path(abs_path), "abs": abs_path}


# ---------------------------------------------------------------------------
# 高危操作确认
# ---------------------------------------------------------------------------

func require_operation(op: String, summary: String, details: String, ctx: Dictionary = {}, scope: Dictionary = {}) -> bool:
	if ctx.get("helper", false):
		_record_audit({"event": "deny", "tool": str(ctx.get("tool", "helper")), "op": op, "summary": summary, "decision": "helper_readonly"})
		return false
	var perm := ai_permission()
	if perm == "none":
		_record_audit({"event": "deny", "tool": str(ctx.get("tool", "")), "op": op, "summary": summary, "decision": "policy:ai_none"})
		return false
	var hr: Dictionary = config_store.config.get("security", {}).get("high_risk", {})
	var policy := str(hr.get(op, "ask" if op == "shell" else "allow"))
	if perm == "full":
		# 完全权限：自动允许全部操作；终端命令可绕过所有路径限制，仍保持每次确认。
		policy = "ask" if op == "shell" else "allow"
	elif op == "shell" and policy == "allow":
		# 终端命令可以绕过一切路径限制，因此即使配置被手工改成 allow，也强制确认。
		policy = "ask"
	if policy == "allow":
		_record_audit({"event": "allow", "tool": str(ctx.get("tool", "")), "op": op, "summary": summary, "decision": "policy:allow"})
		return true
	if policy == "deny":
		_record_audit({"event": "deny", "tool": str(ctx.get("tool", "")), "op": op, "summary": summary, "decision": "policy:deny"})
		return false
	if not scope.is_empty() and _has_scope_grant(scope):
		_record_audit({"event": "allow", "tool": str(ctx.get("tool", "")), "op": op, "summary": summary, "decision": "granted"})
		return true
	var req := {
		"kind": "high_risk",
		"op": op,
		"risk": str(OP_RISK.get(op, "high")),
		"tool": str(ctx.get("tool", "")),
		"title": str(OP_TITLES.get(op, op)),
		"summary": summary,
		"details": details,
		"grantable": not scope.is_empty(),
		"scope": scope
	}
	var res: Dictionary = await _ask(req, ctx)
	return bool(res.get("allow", false))


# ---------------------------------------------------------------------------
# 审批请求
# ---------------------------------------------------------------------------

func _ask(req: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	if ctx.get("helper", false):
		return {"allow": false, "remember": false}
	_seq += 1
	var id := "req_%d_%d" % [Util.now_unix(), _seq]
	var request := req.duplicate(true)
	request["id"] = id
	request["created_at"] = Util.now_iso()
	var allow := false
	var remember := false
	_record_audit({"event": "ask", "tool": request.get("tool", ""), "op": request.get("op", request.get("kind", "")), "summary": request.get("summary", ""), "decision": "pending"})
	if approval_handler.is_valid():
		var res = await approval_handler.call(request)
		if typeof(res) == TYPE_DICTIONARY:
			allow = bool(res.get("allow", false))
			remember = bool(res.get("remember", false))
	else:
		_pending[id] = {"request": request, "decision": "", "remember": false}
		approval_changed.emit()
		while _pending.has(id) and str(_pending[id].get("decision", "")) == "":
			await approval_changed
		if _pending.has(id):
			var entry: Dictionary = _pending[id]
			allow = str(entry.get("decision", "deny")) == "allow"
			remember = bool(entry.get("remember", false))
			_pending.erase(id)
		approval_changed.emit()
	if allow and remember and bool(request.get("grantable", false)):
		_add_scope_grant(request.get("scope", {}))
	_record_audit({"event": "allow" if allow else "deny", "tool": request.get("tool", ""), "op": request.get("op", request.get("kind", "")), "summary": request.get("summary", ""), "decision": ("allow_remember" if (allow and remember) else ("allow_once" if allow else "user_denied"))})
	return {"allow": allow, "remember": remember}


func resolve(id: String, allow: bool, remember: bool = false) -> void:
	if not _pending.has(id):
		return
	_pending[id]["decision"] = "allow" if allow else "deny"
	_pending[id]["remember"] = remember
	approval_changed.emit()


func get_pending_request():
	for id in _pending.keys():
		if str(_pending[id].get("decision", "")) == "":
			return _pending[id].get("request", {})
	return null


func has_pending() -> bool:
	return get_pending_request() != null


func cancel_pending() -> void:
	if _pending.is_empty():
		return
	for id in _pending.keys():
		if str(_pending[id].get("decision", "")) == "":
			_pending[id]["decision"] = "deny"
			_pending[id]["remember"] = false
	approval_changed.emit()


# ---------------------------------------------------------------------------
# 运行期授权（不落盘，编辑器重启即清空）
# ---------------------------------------------------------------------------

func _ttl_seconds() -> int:
	var minutes := int(config_store.config.get("security", {}).get("grant_ttl_minutes", 30))
	if minutes <= 0:
		return -1
	return minutes * 60


func _scope_key(scope: Dictionary) -> String:
	match str(scope.get("type", "")):
		"outside_path":
			var p := Util.norm_for_compare(str(scope.get("path", "")))
			return "outside:%s:%s" % [str(scope.get("access", "read")), p]
		"mcp":
			return "mcp:" + str(scope.get("key", ""))
		"tool":
			return "tool:" + str(scope.get("key", ""))
	return ""


func _add_scope_grant(scope: Dictionary) -> void:
	var key := _scope_key(scope)
	if key == "":
		return
	var ttl := _ttl_seconds()
	var exp := -1 if ttl < 0 else Util.now_unix() + ttl
	_grants[key] = {"exp": exp, "scope": scope.duplicate(true)}


func _grant_valid(entry: Dictionary) -> bool:
	var exp := int(entry.get("exp", -1))
	return exp < 0 or exp > Util.now_unix()


func _has_scope_grant(scope: Dictionary) -> bool:
	var key := _scope_key(scope)
	if key == "":
		return false
	for gkey in _grants.keys():
		if not _grant_valid(_grants[gkey]):
			continue
		if str(gkey) == key:
			return true
		# 路径授权：写权限同时覆盖读权限；目录授权递归覆盖子路径
		var g: Dictionary = _grants[gkey].get("scope", {})
		if str(g.get("type", "")) == "outside_path" and str(scope.get("type", "")) == "outside_path":
			var gpath := Util.norm_for_compare(str(g.get("path", "")))
			var npath := Util.norm_for_compare(str(scope.get("path", "")))
			var recursive := bool(g.get("recursive", false))
			var path_ok := gpath == npath or (recursive and Util.is_inside(npath, gpath))
			if not path_ok:
				continue
			var gacc := str(g.get("access", "read"))
			var nacc := str(scope.get("access", "read"))
			if gacc == "write" or gacc == nacc:
				return true
	return false


func _has_path_grant(abs_path: String, access: String) -> bool:
	return _has_scope_grant({"type": "outside_path", "path": abs_path, "access": access})


func clear_grants() -> void:
	_grants.clear()


# ---------------------------------------------------------------------------
# 审计日志
# ---------------------------------------------------------------------------

func _show_path(abs_path: String) -> String:
	return Util.display_path(abs_path, project_root)


func _record_audit(entry: Dictionary) -> void:
	var e := entry.duplicate(true)
	e["time"] = Util.now_iso()
	var dir := audit_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(audit_path, FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open(audit_path, FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line(JSON.stringify(e))
	f.close()
	audit_changed.emit()


func recent_audit(limit: int = 20) -> Array:
	if not FileAccess.file_exists(audit_path):
		return []
	var f := FileAccess.open(audit_path, FileAccess.READ)
	if f == null:
		return []
	var lines := f.get_as_text().split("\n", false)
	f.close()
	var out: Array = []
	var start := maxi(0, lines.size() - limit)
	for i in range(lines.size() - 1, start - 1, -1):
		var d = JSON.parse_string(lines[i])
		if typeof(d) == TYPE_DICTIONARY:
			out.append(d)
	return out

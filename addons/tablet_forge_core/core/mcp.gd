# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## MCP 客户端（Streamable HTTP）：initialize → notifications/initialized → tools/list → tools/call。
## 兼容直接返回 JSON 或 SSE（text/event-stream）两种响应体。stdio 服务器请先用 HTTP 桥接。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const Version = preload("res://addons/tablet_forge_core/version.gd")

signal changed

const PROTOCOL_CANDIDATES := ["2025-03-26", "2024-11-05"]

var config_store
var host: Node
var _states: Dictionary = {}
var _exposed: Dictionary = {}
var _seq: int = 0


func _init(p_config_store, p_host: Node) -> void:
	config_store = p_config_store
	host = p_host
	reload_from_config()


func reload_from_config() -> void:
	_states.clear()
	_exposed.clear()
	var servers = config_store.config.get("mcp", {}).get("servers", [])
	if typeof(servers) != TYPE_ARRAY:
		return
	for raw in servers:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var id := str(raw.get("id", "")).strip_edges()
		if id == "":
			continue
		_states[id] = {
			"config": raw.duplicate(true),
			"status": "disabled" if not bool(raw.get("enabled", true)) else "idle",
			"error": "",
			"tools": [],
			"session_id": "",
			"protocol": ""
		}
	changed.emit()


func state_ids() -> Array:
	return _states.keys()


func get_state(id: String) -> Dictionary:
	return _states.get(id, {})


func refresh_all() -> void:
	for id in _states.keys():
		if bool(_states[id]["config"].get("enabled", true)):
			await refresh_server(id)
		else:
			_states[id]["status"] = "disabled"
			_states[id]["error"] = ""
			_states[id]["tools"] = []
	_rebuild_exposed()
	changed.emit()


func _fail(id: String, message: String, code: int = 0) -> void:
	if not _states.has(id):
		return
	_states[id]["status"] = "error"
	_states[id]["error"] = message
	_states[id]["tools"] = []
	_states[id]["http_code"] = code
	_rebuild_exposed()
	changed.emit()


func _auth_headers(server: Dictionary, state: Dictionary, extra: PackedStringArray = PackedStringArray()) -> PackedStringArray:
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json, text/event-stream"])
	headers.append_array(extra)
	var ref := str(server.get("token_ref", "mcp_" + str(server.get("id", ""))))
	var token: String = str(config_store.get_secret(ref))
	if token != "":
		headers.append("Authorization: Bearer " + token)
	var custom = server.get("headers", {})
	if typeof(custom) == TYPE_DICTIONARY:
		for k in custom.keys():
			headers.append(str(k) + ": " + str(custom[k]))
	var sid := str(state.get("session_id", ""))
	if sid != "":
		headers.append("Mcp-Session-Id: " + sid)
	var proto := str(state.get("protocol", ""))
	if proto != "":
		headers.append("MCP-Protocol-Version: " + proto)
	return headers


func _post(server: Dictionary, state: Dictionary, payload: Dictionary, timeout: float = 0.0) -> Dictionary:
	var url := str(server.get("url", "")).strip_edges()
	if url == "" or not (url.begins_with("http://") or url.begins_with("https://")):
		return {"ok": false, "code": 0, "headers": PackedStringArray(), "body": "", "error": "MCP 服务器 URL 必须以 http:// 或 https:// 开头"}
	var req := HTTPRequest.new()
	req.timeout = timeout if timeout > 0.0 else float(server.get("timeout", 30))
	req.accept_gzip = true
	host.add_child(req)
	var err := req.request(url, _auth_headers(server, state), HTTPClient.METHOD_POST, JSON.stringify(payload))
	if err != OK:
		req.queue_free()
		return {"ok": false, "code": 0, "headers": PackedStringArray(), "body": "", "error": "无法发起 MCP 请求（错误码 %d）" % err}
	var res: Array = await req.request_completed
	req.queue_free()
	var result_code := int(res[0])
	var headers: PackedStringArray = res[2]
	var body := (res[3] as PackedByteArray).get_string_from_utf8()
	if result_code != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "code": 0, "headers": headers, "body": body, "error": "MCP 网络错误（错误码 %d）" % result_code}
	# 记录会话 ID
	for h in headers:
		if h.to_lower().begins_with("mcp-session-id:"):
			state["session_id"] = h.substr(h.find(":") + 1).strip_edges()
	return {"ok": true, "code": int(res[1]), "headers": headers, "body": body, "error": ""}


func _parse_body(body: String, expected_id) -> Dictionary:
	var trimmed := body.strip_edges()
	if trimmed == "":
		return {}
	if trimmed.begins_with("{"):
		var parsed = JSON.parse_string(trimmed)
		return parsed if typeof(parsed) == TYPE_DICTIONARY else {"_parse_error": "响应不是 JSON 对象"}
	var found: Dictionary = {}
	for line in trimmed.split("\n"):
		var l := line.strip_edges()
		if not l.begins_with("data:"):
			continue
		var data_s := l.substr(5).strip_edges()
		if data_s == "" or data_s == "[DONE]":
			continue
		var d = JSON.parse_string(data_s)
		if typeof(d) != TYPE_DICTIONARY:
			continue
		if expected_id != null and str(d.get("id", "")) == str(expected_id):
			return d
		if expected_id == null and (d.has("result") or d.has("error")):
			found = d
		elif not found.has("result") and not found.has("error") and (d.has("result") or d.has("error")):
			found = d
	if not found.is_empty():
		return found
	return {"_parse_error": "无法从 SSE 响应中找到 JSON-RPC 结果"}


func _format_rpc_error(err_obj) -> String:
	if typeof(err_obj) == TYPE_DICTIONARY:
		return str(err_obj.get("message", "未知 MCP 错误")) + ("（code %s）" % str(err_obj.get("code", "")) if err_obj.has("code") else "")
	return str(err_obj)


func _rpc(server: Dictionary, state: Dictionary, method: String, params: Dictionary, timeout: float = 0.0) -> Dictionary:
	_seq += 1
	var req_id := _seq
	var payload := {"jsonrpc": "2.0", "id": req_id, "method": method, "params": params}
	var res: Dictionary = await _post(server, state, payload, timeout)
	if not bool(res.get("ok", false)):
		return {"ok": false, "error": str(res.get("error", "MCP 请求失败")), "code": 0}
	var code := int(res.get("code", 0))
	if code < 200 or code >= 300:
		var extra := Util.truncate(str(res.get("body", "")).strip_edges(), 160)
		return {"ok": false, "error": "MCP HTTP %d%s" % [code, ("：" + extra) if extra != "" else ""], "code": code}
	var parsed: Dictionary = _parse_body(str(res.get("body", "")), req_id)
	if parsed.has("_parse_error"):
		return {"ok": false, "error": str(parsed["_parse_error"]), "code": code}
	if parsed.has("error"):
		return {"ok": false, "error": _format_rpc_error(parsed["error"]), "code": code}
	return {"ok": true, "result": parsed.get("result", {}), "code": code}


func _notify(server: Dictionary, state: Dictionary, method: String, params: Dictionary = {}) -> Dictionary:
	var res: Dictionary = await _post(server, state, {"jsonrpc": "2.0", "method": method, "params": params}, 15.0)
	if not bool(res.get("ok", false)):
		return {"ok": false, "error": str(res.get("error", ""))}
	var code := int(res.get("code", 0))
	if code < 200 or code >= 300:
		return {"ok": false, "error": "MCP HTTP %d" % code}
	return {"ok": true}


func refresh_server(id: String) -> void:
	if not _states.has(id):
		return
	var state: Dictionary = _states[id]
	var server: Dictionary = state["config"]
	if not bool(server.get("enabled", true)):
		state["status"] = "disabled"
		state["error"] = ""
		state["tools"] = []
		_rebuild_exposed()
		changed.emit()
		return
	state["status"] = "connecting"
	state["error"] = ""
	state["session_id"] = ""
	state["protocol"] = ""
	changed.emit()
	var init_ok := false
	var last_err := ""
	for proto in PROTOCOL_CANDIDATES:
		var init_res: Dictionary = await _rpc(server, state, "initialize", {
			"protocolVersion": proto,
			"capabilities": {},
			"clientInfo": {"name": "tablet_ai_forge", "version": Version.VERSION}
		}, 20.0)
		if bool(init_res.get("ok", false)):
			var r = init_res.get("result", {})
			state["protocol"] = str(r.get("protocolVersion", proto)) if typeof(r) == TYPE_DICTIONARY else proto
			init_ok = true
			break
		last_err = str(init_res.get("error", "初始化失败"))
		# 认证或网络错误重试没有意义；协议版本错误才换旧版本再试
		if not (last_err.to_lower().contains("protocol") or last_err.to_lower().contains("version")):
			break
	if not init_ok:
		_fail(id, "初始化失败：" + last_err)
		return
	var note: Dictionary = await _notify(server, state, "notifications/initialized", {})
	if not bool(note.get("ok", false)):
		_fail(id, "initialized 通知失败：" + str(note.get("error", "")))
		return
	var tools: Array = []
	var cursor := ""
	for page in range(6):
		var params := {} if cursor == "" else {"cursor": cursor}
		var list_res: Dictionary = await _rpc(server, state, "tools/list", params, 20.0)
		if not bool(list_res.get("ok", false)):
			_fail(id, "tools/list 失败：" + str(list_res.get("error", "")), int(list_res.get("code", 0)))
			return
		var r2 = list_res.get("result", {})
		if typeof(r2) == TYPE_DICTIONARY:
			var arr = r2.get("tools", [])
			if typeof(arr) == TYPE_ARRAY:
				for t in arr:
					if typeof(t) == TYPE_DICTIONARY and str(t.get("name", "")) != "":
						tools.append(t)
			cursor = str(r2.get("nextCursor", ""))
		if cursor == "":
			break
	state["tools"] = tools
	state["status"] = "ready"
	state["error"] = ""
	_rebuild_exposed()
	changed.emit()


func _rebuild_exposed() -> void:
	_exposed.clear()
	for id in _states.keys():
		var st: Dictionary = _states[id]
		if str(st.get("status", "")) != "ready":
			continue
		var server_name := str(st["config"].get("name", id))
		for t in st.get("tools", []):
			var tname := str(t.get("name", ""))
			if tname == "":
				continue
			var exposed := Util.mcp_tool_name(str(id), tname)
			var suffix := 2
			while _exposed.has(exposed):
				exposed = Util.mcp_tool_name(str(id), tname) + "_%d" % suffix
				suffix += 1
			var schema = t.get("inputSchema", {})
			if typeof(schema) != TYPE_DICTIONARY:
				schema = {"type": "object", "properties": {}}
			_exposed[exposed] = {"server": str(id), "server_name": server_name, "tool": tname, "schema": schema, "description": str(t.get("description", ""))}


func get_exposed_tools() -> Array:
	var out: Array = []
	var keys := _exposed.keys()
	keys.sort()
	for exposed in keys:
		var e: Dictionary = _exposed[exposed]
		var desc := "[MCP · %s] %s" % [str(e["server_name"]), str(e["description"])]
		if desc.strip_edges().ends_with("]"):
			desc += " 调用 MCP 服务器 %s 的工具 %s" % [str(e["server_name"]), str(e["tool"])]
		out.append({
			"type": "function",
			"function": {
				"name": str(exposed),
				"description": Util.truncate(desc, 900),
				"parameters": e["schema"]
			}
		})
	return out


func lookup_exposed(exposed: String) -> Dictionary:
	return _exposed.get(exposed, {})


func call_tool(server_id: String, tool_name: String, args: Dictionary) -> Dictionary:
	if not _states.has(server_id):
		return {"ok": false, "content": "MCP 服务器不存在：" + server_id}
	var state: Dictionary = _states[server_id]
	if str(state.get("status", "")) != "ready":
		return {"ok": false, "content": "MCP 服务器未连接：" + server_id + "（" + str(state.get("error", "未就绪")) + "）"}
	var server: Dictionary = state["config"]
	var res: Dictionary = await _rpc(server, state, "tools/call", {"name": tool_name, "arguments": args}, maxf(float(server.get("timeout", 30)), 30.0))
	if not bool(res.get("ok", false)):
		# 会话过期（HTTP 400/404）时重新初始化并重试一次
		var code := int(res.get("code", 0))
		if (code == 400 or code == 404) and str(state.get("session_id", "")) != "":
			await refresh_server(server_id)
			state = _states.get(server_id, {})
			if str(state.get("status", "")) == "ready":
				server = state["config"]
				res = await _rpc(server, state, "tools/call", {"name": tool_name, "arguments": args}, maxf(float(server.get("timeout", 30)), 30.0))
	if not bool(res.get("ok", false)):
		return {"ok": false, "content": "MCP 调用失败：" + str(res.get("error", "未知错误"))}
	var result = res.get("result", {})
	var texts: Array = []
	var is_error := false
	if typeof(result) == TYPE_DICTIONARY:
		is_error = bool(result.get("isError", false))
		var content = result.get("content", [])
		if typeof(content) == TYPE_ARRAY:
			for item in content:
				if typeof(item) != TYPE_DICTIONARY:
					continue
				match str(item.get("type", "")):
					"text":
						texts.append(str(item.get("text", "")))
					"image":
						texts.append("[图片结果 " + str(item.get("mimeType", "image")) + "，已省略]")
					"resource":
						var res_obj = item.get("resource", {})
						if typeof(res_obj) == TYPE_DICTIONARY and res_obj.has("text"):
							texts.append(str(res_obj.get("text", "")))
						else:
							texts.append("[资源结果]")
					_:
						texts.append(JSON.stringify(item))
		if result.has("structuredContent") and texts.is_empty():
			texts.append(JSON.stringify(result["structuredContent"]))
	var content_s := "\n".join(texts).strip_edges()
	if content_s == "":
		content_s = "（工具没有返回文本内容）"
	return {"ok": not is_error, "content": Util.truncate(content_s, 18000)}


func status_summary() -> Dictionary:
	var enabled := 0
	var ready := 0
	for id in _states.keys():
		var st: Dictionary = _states[id]
		if str(st.get("status", "")) != "disabled":
			enabled += 1
		if str(st.get("status", "")) == "ready":
			ready += 1
	return {"enabled": enabled, "ready": ready, "tools": _exposed.size()}

# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 模型调用与计费：支持三种协议 —— OpenAI 兼容（绝大多数服务商 / 本地推理）、
## Anthropic Messages、Google Gemini generateContent。
## 内部统一收发 OpenAI 风格的消息与 tool_calls，所以 agent / 工具循环不用改；
## profile 里 protocol 留空时按 base_url 自动判定，判定不出来的按 openai 处理。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

var config_store
var host: Node
var ledger


func _init(p_config_store, p_host: Node, p_ledger) -> void:
	config_store = p_config_store
	host = p_host
	ledger = p_ledger


## 请求协议：显式配置优先，否则按 Base URL 粗判（openai / anthropic / gemini）。
func protocol(profile: Dictionary) -> String:
	var p := str(profile.get("protocol", "")).strip_edges().to_lower()
	if p in ["openai", "anthropic", "gemini"]:
		return p
	var base := str(profile.get("base_url", "")).strip_edges().to_lower()
	if base.contains("anthropic.com"):
		return "anthropic"
	if base.contains("generativelanguage") or base.contains("/gemini"):
		return "gemini"
	return "openai"


func _chat_url(profile: Dictionary) -> String:
	var base := str(profile.get("base_url", "")).strip_edges().rstrip("/")
	if protocol(profile) == "anthropic":
		return _anthropic_url(profile)
	if base.ends_with("/chat/completions"):
		return base
	return base + "/chat/completions"


func _models_url(profile: Dictionary) -> String:
	var base := str(profile.get("base_url", "")).strip_edges().rstrip("/")
	if protocol(profile) == "anthropic":
		return base
	if base.ends_with("/chat/completions"):
		base = base.substr(0, base.length() - "/chat/completions".length())
	if base.ends_with("/models"):
		return base
	return base + "/models"


func _key_for(profile: Dictionary) -> String:
	var ref := str(profile.get("api_key_ref", ""))
	if ref == "":
		return ""
	return config_store.get_secret(ref)


func _headers(profile: Dictionary) -> PackedStringArray:
	var headers := PackedStringArray(["Content-Type: application/json"])
	var key := _key_for(profile)
	var proto := protocol(profile)
	if proto == "anthropic":
		# Anthropic 用 x-api-key + 版本号，不用 Bearer
		if key != "":
			headers.append("x-api-key: " + key)
		headers.append("anthropic-version: " + str(profile.get("api_version", "2023-06-01")))
		return headers
	if key != "":
		headers.append("Authorization: Bearer " + key)
	return headers


func _result_message(code: int) -> String:
	match code:
		HTTPRequest.RESULT_SUCCESS:
			return "成功"
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE:
			return "无法连接服务器（检查网络、Base URL，或 Ollama 是否已启动）"
		HTTPRequest.RESULT_TIMEOUT:
			return "请求超时"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "TLS 握手失败"
		HTTPRequest.RESULT_NO_RESPONSE:
			return "服务器没有响应"
		HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
			return "响应体超过大小限制"
	return "网络请求失败（错误码 %d）" % code


func chat(profile_id: String, messages: Array, tools: Array = [], max_tokens: int = 0, kind: String = "primary") -> Dictionary:
	var profile: Dictionary = config_store.profile(profile_id)
	if profile.is_empty():
		return {"ok": false, "error": "找不到模型配置：" + profile_id}
	var base_url := str(profile.get("base_url", "")).strip_edges()
	if base_url == "":
		return {"ok": false, "error": "模型配置缺少 Base URL"}
	if bool(profile.get("require_key", false)) and _key_for(profile) == "":
		return {"ok": false, "error": "尚未配置 API Key，请打开「设置 → 模型」填写并保存。"}
	var proto := protocol(profile)
	var url := _chat_url(profile)
	var body := {
		"model": str(profile.get("model", "")),
		"messages": messages,
		"stream": false
	}
	if max_tokens > 0:
		body["max_tokens"] = max_tokens
	var temp = profile.get("temperature", null)
	if temp != null:
		body["temperature"] = float(temp)
	var use_tools: bool = not tools.is_empty() and bool(profile.get("supports_tools", true))
	if use_tools:
		body["tools"] = tools
		body["tool_choice"] = "auto"
	if proto == "anthropic":
		url = _anthropic_url(profile)
		body = _to_anthropic(messages, tools if use_tools else [], maxi(max_tokens, int(profile.get("max_tokens", 4096))), profile)
	elif proto == "gemini":
		url = _gemini_url(profile)
		body = _to_gemini(messages, tools if use_tools else [], maxi(max_tokens, int(profile.get("max_tokens", 0))), profile)
	var req := HTTPRequest.new()
	req.timeout = float(profile.get("timeout", 120))
	req.accept_gzip = true
	host.add_child(req)
	var hdrs := _headers(profile)
	if proto == "gemini":
		var gk := _key_for(profile)
		if gk != "":
			hdrs.append("x-goog-api-key: " + gk)
	var err := req.request(url, hdrs, HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		req.queue_free()
		return {"ok": false, "error": "无法发起请求（错误码 %d）" % err}
	var res: Array = await req.request_completed
	req.queue_free()
	var result_code := int(res[0])
	var http_code := int(res[1])
	var raw: PackedByteArray = res[3]
	var text := raw.get_string_from_utf8()
	if result_code != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "error": _result_message(result_code)}
	var parsed = JSON.parse_string(text)
	if http_code < 200 or http_code >= 300:
		var msg := "HTTP %d" % http_code
		if typeof(parsed) == TYPE_DICTIONARY:
			var e = parsed.get("error", null)
			if typeof(e) == TYPE_DICTIONARY and e.has("message"):
				msg += "：" + str(e.get("message", ""))
			elif typeof(e) == TYPE_STRING:
				msg += "：" + e
		else:
			msg += "：" + Util.truncate(text.strip_edges(), 240)
		return {"ok": false, "error": msg, "http_code": http_code}
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "error": "模型返回了无法解析的内容：" + Util.truncate(text.strip_edges(), 200)}
	if proto == "anthropic":
		var pa: Dictionary = _from_anthropic(parsed)
		if not bool(pa.get("ok", false)):
			return {"ok": false, "error": str(pa.get("error", "Anthropic 响应解析失败"))}
		return _finish(profile_id, profile, kind, pa["message"], pa["usage"])
	if proto == "gemini":
		var pg: Dictionary = _from_gemini(parsed)
		if not bool(pg.get("ok", false)):
			return {"ok": false, "error": str(pg.get("error", "Gemini 响应解析失败"))}
		return _finish(profile_id, profile, kind, pg["message"], pg["usage"])
	var choices = parsed.get("choices", [])
	if typeof(choices) != TYPE_ARRAY or choices.is_empty():
		return {"ok": false, "error": "模型响应中没有 choices：" + Util.truncate(text.strip_edges(), 200)}
	var msg_obj = choices[0].get("message", {}) if typeof(choices[0]) == TYPE_DICTIONARY else {}
	if typeof(msg_obj) != TYPE_DICTIONARY:
		msg_obj = {}
	var message := {"role": "assistant", "content": msg_obj.get("content", "")}
	if message["content"] == null:
		message["content"] = ""
	if msg_obj.has("tool_calls") and typeof(msg_obj["tool_calls"]) == TYPE_ARRAY and not msg_obj["tool_calls"].is_empty():
		message["tool_calls"] = msg_obj["tool_calls"]
	return _finish(profile_id, profile, kind, message, normalize_usage(parsed.get("usage", {})), str(parsed.get("model", profile.get("model", ""))))


func _finish(profile_id: String, profile: Dictionary, kind: String, message: Dictionary, usage: Dictionary, model_name: String = "") -> Dictionary:
	var cost := cost_for(profile_id, usage)
	if ledger != null:
		ledger.record(profile_id, str(profile.get("model", "")), usage, cost, kind)
	return {"ok": true, "message": message, "usage": usage, "cost": cost,
		"model": model_name if model_name != "" else str(profile.get("model", ""))}


# ---------------------------------------------------------------------------
# Anthropic Messages 协议
# ---------------------------------------------------------------------------

func _anthropic_url(profile: Dictionary) -> String:
	var base := str(profile.get("base_url", "")).strip_edges().rstrip("/")
	if base.ends_with("/messages"):
		return base
	if base.ends_with("/v1"):
		return base + "/messages"
	return base + "/v1/messages"


func _to_anthropic(messages: Array, tools: Array, max_tokens: int, profile: Dictionary) -> Dictionary:
	var system_parts: Array[String] = []
	var conv: Array = []
	var names_by_id := {}
	for m in messages:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		var role := str(m.get("role", "user"))
		var content = m.get("content", "")
		if role == "system":
			system_parts.append(str(content))
			continue
		if role == "assistant" and typeof(m.get("tool_calls", null)) == TYPE_ARRAY:
			for tc in m["tool_calls"]:
				if typeof(tc) == TYPE_DICTIONARY:
					names_by_id[str(tc.get("id", ""))] = str(tc.get("function", {}).get("name", ""))
	var blocks: Array = []
	var last_role := ""
	for m2 in messages:
		if typeof(m2) != TYPE_DICTIONARY:
			continue
		var role2 := str(m2.get("role", "user"))
		if role2 == "system":
			continue
		var txt := str(m2.get("content", "")) if typeof(m2.get("content", "")) == TYPE_STRING else ""
		if role2 == "tool":
			# 工具回执：并入下一条 user 的 tool_result 块
			var blk := {"type": "tool_result", "tool_use_id": str(m2.get("tool_call_id", "")), "content": txt}
			_append_block(conv, "user", blk, last_role)
			last_role = "user"
			continue
		if role2 == "assistant":
			if txt.strip_edges() != "":
				_append_block(conv, "assistant", {"type": "text", "text": txt}, last_role)
			# 先切换 last_role，同一轮的 text 与 tool_use 才会并进同一条 assistant 消息
			last_role = "assistant"
			if typeof(m2.get("tool_calls", null)) == TYPE_ARRAY:
				for tc in m2["tool_calls"]:
					if typeof(tc) != TYPE_DICTIONARY:
						continue
					var fn: Dictionary = tc.get("function", {})
					var args = JSON.parse_string(str(fn.get("arguments", "{}")))
					_append_block(conv, "assistant", {"type": "tool_use", "id": str(tc.get("id", fn.get("name", "call"))),
						"name": str(fn.get("name", "")), "input": args if typeof(args) == TYPE_DICTIONARY else {}}, last_role)
			continue
		if txt != "":
			_append_block(conv, "user", {"type": "text", "text": txt}, last_role)
			last_role = "user"
	var body := {
		"model": str(profile.get("model", "")),
		"messages": conv,
		"max_tokens": maxi(256, max_tokens if max_tokens > 0 else 4096),
		"stream": false
	}
	if not system_parts.is_empty():
		body["system"] = "\n\n".join(system_parts)
	var temp = profile.get("temperature", null)
	if temp != null:
		body["temperature"] = float(temp)
	if not tools.is_empty():
		var at: Array = []
		for t in tools:
			if typeof(t) != TYPE_DICTIONARY:
				continue
			var fn: Dictionary = t.get("function", {})
			at.append({"name": str(fn.get("name", "")), "description": str(fn.get("description", "")),
				"input_schema": fn.get("parameters", {"type": "object", "properties": {}})})
		body["tools"] = at
	return body


func _append_block(conv: Array, role: String, blk: Dictionary, _last_role: String) -> void:
	# 是否合并只看上限上一条消息自己的 role：调用方传入的 last_role 在 assistant 切换后可能与 conv 末尾不一致
	if not conv.is_empty() and str(conv[conv.size() - 1].get("role", "")) == role and typeof(conv[conv.size() - 1].get("content", null)) == TYPE_ARRAY:
		(conv[conv.size() - 1]["content"] as Array).append(blk)
		return
	conv.append({"role": role, "content": [blk]})


func _from_anthropic(parsed) -> Dictionary:
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "error": "Anthropic 返回无法解析"}
	var blocks = parsed.get("content", [])
	var texts: Array[String] = []
	var calls: Array = []
	if typeof(blocks) == TYPE_ARRAY:
		for b in blocks:
			if typeof(b) != TYPE_DICTIONARY:
				continue
			var tp := str(b.get("type", ""))
			if tp == "text":
				texts.append(str(b.get("text", "")))
			elif tp == "tool_use":
				calls.append({"id": str(b.get("id", "")), "type": "function",
					"function": {"name": str(b.get("name", "")), "arguments": JSON.stringify(b.get("input", {}))}})
	var message := {"role": "assistant", "content": "".join(texts)}
	if not calls.is_empty():
		message["tool_calls"] = calls
	return {"ok": true, "message": message, "usage": normalize_usage(parsed.get("usage", {})),
		"model": str(parsed.get("model", ""))}


# ---------------------------------------------------------------------------
# Google Gemini 协议
# ---------------------------------------------------------------------------

func _gemini_url(profile: Dictionary) -> String:
	var base := str(profile.get("base_url", "")).strip_edges().rstrip("/")
	if base.contains(":generateContent"):
		return base
	if not (base.contains("/v1beta") or base.contains("/v1")):
		base = base + "/v1beta"
	return "%s/models/%s:generateContent" % [base, str(profile.get("model", "")).uri_encode()]


func _to_gemini(messages: Array, tools: Array, max_tokens: int, profile: Dictionary) -> Dictionary:
	var system_txt: Array[String] = []
	var contents: Array = []
	# Gemini 的 functionResponse 按名字回指，先从 assistant 的 tool_calls 建 id → name
	var gnames := {}
	for pm in messages:
		if typeof(pm) == TYPE_DICTIONARY and typeof(pm.get("tool_calls", null)) == TYPE_ARRAY:
			for ptc in pm["tool_calls"]:
				if typeof(ptc) == TYPE_DICTIONARY:
					gnames[str(ptc.get("id", ""))] = str(ptc.get("function", {}).get("name", ""))
	for m in messages:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		var role := str(m.get("role", "user"))
		var txt := str(m.get("content", "")) if typeof(m.get("content", "")) == TYPE_STRING else ""
		if role == "system":
			system_txt.append(txt)
			continue
		var parts: Array = []
		if role == "tool":
			var fname2: String = str(gnames.get(str(m.get("tool_call_id", "")), str(m.get("name", "tool"))))
			parts.append({"functionResponse": {"name": fname2, "response": _jsonish_value(txt)}})
		elif role == "assistant":
			if txt.strip_edges() != "":
				parts.append({"text": txt})
			if typeof(m.get("tool_calls", null)) == TYPE_ARRAY:
				for tc in m["tool_calls"]:
					if typeof(tc) != TYPE_DICTIONARY:
						continue
					var fn: Dictionary = tc.get("function", {})
					var args = JSON.parse_string(str(fn.get("arguments", "{}")))
					parts.append({"functionCall": {"name": str(fn.get("name", "")),
						"args": args if typeof(args) == TYPE_DICTIONARY else {}}})
		else:
			if txt != "":
				parts.append({"text": txt})
		if parts.is_empty():
			continue
		# 连续同一方合并
		if not contents.is_empty() and str(contents[contents.size() - 1].get("role", "")) == ("model" if role == "assistant" else "user"):
			(contents[contents.size() - 1]["parts"] as Array).append_array(parts)
		else:
			contents.append({"role": "model" if role == "assistant" else "user", "parts": parts})
	var body := {"contents": contents}
	if not system_txt.is_empty():
		body["systemInstruction"] = {"parts": [{"text": "\n\n".join(system_txt)}]}
	var gen := {}
	var temp = profile.get("temperature", null)
	if temp != null:
		gen["temperature"] = float(temp)
	if max_tokens > 0:
		gen["maxOutputTokens"] = max_tokens
	if not gen.is_empty():
		body["generationConfig"] = gen
	if not tools.is_empty():
		var decls: Array = []
		for t in tools:
			if typeof(t) != TYPE_DICTIONARY:
				continue
			var fn2: Dictionary = t.get("function", {})
			decls.append({"name": str(fn2.get("name", "")), "description": str(fn2.get("description", "")),
				"parameters": _gemini_schema(fn2.get("parameters", {"type": "object", "properties": {}}))})
		body["tools"] = [{"functionDeclarations": decls}]
	return body


## Gemini 的 schema 用大写类型名，这里递归转一遍
func _gemini_schema(node) -> Dictionary:
	if typeof(node) != TYPE_DICTIONARY:
		return {"type": "OBJECT", "properties": {}}
	var out := {}
	for k in node.keys():
		var v = node[k]
		if str(k) == "type" and typeof(v) == TYPE_STRING:
			out["type"] = str(v).to_upper()
		elif str(k) == "properties" and typeof(v) == TYPE_DICTIONARY:
			var props := {}
			for pk in (v as Dictionary).keys():
				props[pk] = _gemini_schema(v[pk])
			out["properties"] = props
		elif str(k) == "items":
			out["items"] = _gemini_schema(v)
		else:
			out[k] = v
	if not out.has("type"):
		out["type"] = "OBJECT"
	return out


func _from_gemini(parsed) -> Dictionary:
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "error": "Gemini 返回无法解析"}
	var cands = parsed.get("candidates", [])
	if typeof(cands) != TYPE_ARRAY or cands.is_empty():
		var er = parsed.get("error", null)
		return {"ok": false, "error": str(er.get("message", "没有 candidates")) if typeof(er) == TYPE_DICTIONARY else "Gemini 响应没有 candidates"}
	var content = cands[0].get("content", {})
	var parts = content.get("parts", []) if typeof(content) == TYPE_DICTIONARY else []
	var texts: Array[String] = []
	var calls: Array = []
	if typeof(parts) == TYPE_ARRAY:
		for i in range(parts.size()):
			var pt = parts[i]
			if typeof(pt) != TYPE_DICTIONARY:
				continue
			if pt.has("text"):
				texts.append(str(pt["text"]))
			elif pt.has("functionCall"):
				var fc: Dictionary = pt["functionCall"]
				calls.append({"id": "call_%d" % i, "type": "function",
					"function": {"name": str(fc.get("name", "")), "arguments": JSON.stringify(fc.get("args", {}))}})
	var message := {"role": "assistant", "content": "".join(texts)}
	if not calls.is_empty():
		message["tool_calls"] = calls
	return {"ok": true, "message": message, "usage": normalize_usage(parsed.get("usageMetadata", {})),
		"model": str(parsed.get("modelInfo", {}).get("modelVersion", parsed.get("model", "")))}


## 工具结果能解析成对象就原样回传，否则包一层 result 文本
func _jsonish_value(txt: String) -> Dictionary:
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) == TYPE_DICTIONARY:
		return parsed
	return {"result": txt}



func list_models(profile_id: String) -> Dictionary:
	var profile: Dictionary = config_store.profile(profile_id)
	if profile.is_empty():
		return {"ok": false, "error": "找不到模型配置：" + profile_id}
	var proto := protocol(profile)
	if proto == "anthropic":
		return {"ok": false, "error": "Anthropic 没有模型列表接口，请直接填写模型名（例如 claude-sonnet-4-5）"}
	var murl := _models_url(profile)
	var hdrs := _headers(profile)
	if proto == "gemini":
		var gbase := str(profile.get("base_url", "")).strip_edges().rstrip("/")
		if not (gbase.contains("/v1beta") or gbase.contains("/v1")):
			gbase += "/v1beta"
		murl = gbase + "/models"
		var gk := _key_for(profile)
		if gk != "":
			hdrs.append("x-goog-api-key: " + gk)
	var req := HTTPRequest.new()
	req.timeout = 15.0
	host.add_child(req)
	var err := req.request(murl, hdrs, HTTPClient.METHOD_GET)
	if err != OK:
		req.queue_free()
		return {"ok": false, "error": "无法发起请求（错误码 %d）" % err}
	var res: Array = await req.request_completed
	req.queue_free()
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "error": _result_message(int(res[0]))}
	var code := int(res[1])
	var text := (res[3] as PackedByteArray).get_string_from_utf8()
	if code < 200 or code >= 300:
		return {"ok": false, "error": "HTTP %d：%s" % [code, Util.truncate(text.strip_edges(), 200)]}
	var parsed = JSON.parse_string(text)
	var models: Array = []
	if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("data", null)) == TYPE_ARRAY:
		for m in parsed["data"]:
			if typeof(m) == TYPE_DICTIONARY and m.has("id"):
				models.append(str(m["id"]))
	if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("models", null)) == TYPE_ARRAY:
		for m2 in parsed["models"]:
			if typeof(m2) == TYPE_DICTIONARY and m2.has("name"):
				models.append(str(m2["name"]).replace("models/", ""))
	return {"ok": true, "models": models}


# ---------------------------------------------------------------------------
# 用量与计费
# ---------------------------------------------------------------------------

func normalize_usage(raw) -> Dictionary:
	var u := {"input": 0, "output": 0, "cached": 0, "total": 0}
	if typeof(raw) != TYPE_DICTIONARY:
		return u
	u["input"] = int(raw.get("prompt_tokens", raw.get("prompt_eval_count", raw.get("input_tokens", raw.get("promptTokenCount", 0)))))
	u["output"] = int(raw.get("completion_tokens", raw.get("eval_count", raw.get("output_tokens", raw.get("candidatesTokenCount", 0)))))
	var cached := int(raw.get("prompt_cache_hit_tokens", raw.get("cache_read_input_tokens", raw.get("cachedContentTokenCount", 0))))
	var details = raw.get("prompt_tokens_details", null)
	if typeof(details) == TYPE_DICTIONARY:
		cached = maxi(cached, int(details.get("cached_tokens", 0)))
	u["cached"] = clampi(cached, 0, int(u["input"]))
	u["total"] = int(raw.get("total_tokens", raw.get("totalTokenCount", int(u["input"]) + int(u["output"]))))
	return u


func is_peak_time(pricing: Dictionary, now_unix: int) -> bool:
	if str(pricing.get("mode", "flat")) != "peak":
		return false
	var dt := Time.get_datetime_dict_from_unix_time(now_unix)
	# Godot 的 weekday：0=周日，1=周一 … 6=周六；峰时只在上作日生效
	var wd := int(dt.get("weekday", 0))
	if wd == 0 or wd == 6:
		return false
	var hour := int(dt.get("hour", 0))
	var windows = pricing.get("peak_windows_utc", [[1, 4], [6, 10]])
	if typeof(windows) != TYPE_ARRAY:
		return false
	for w in windows:
		if typeof(w) == TYPE_ARRAY and w.size() >= 2:
			if hour >= int(w[0]) and hour < int(w[1]):
				return true
	return false


func cost_for(profile_id: String, usage: Dictionary, now_unix: int = 0) -> float:
	var profile: Dictionary = config_store.profile(profile_id)
	if profile.is_empty():
		return 0.0
	var pricing = profile.get("pricing", {})
	if typeof(pricing) != TYPE_DICTIONARY:
		return 0.0
	var rates = pricing.get("flat", {})
	if str(pricing.get("mode", "flat")) == "peak":
		rates = pricing.get("peak", {}) if is_peak_time(pricing, now_unix if now_unix > 0 else Util.now_unix()) else pricing.get("off_peak", {})
	if typeof(rates) != TYPE_DICTIONARY:
		rates = {}
	var r_in := float(rates.get("input", 0.0))
	var r_cached := float(rates.get("cached_input", 0.0))
	var r_out := float(rates.get("output", 0.0))
	var n_in := int(usage.get("input", 0))
	var n_cached := clampi(int(usage.get("cached", 0)), 0, n_in)
	var n_out := int(usage.get("output", 0))
	return (float(n_in - n_cached) * r_in + float(n_cached) * r_cached + float(n_out) * r_out) / 1000000.0

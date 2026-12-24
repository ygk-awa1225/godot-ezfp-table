# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## OpenAI 兼容的模型调用与计费。主模型与本地省钱代理共用这套接口。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

var config_store
var host: Node
var ledger


func _init(p_config_store, p_host: Node, p_ledger) -> void:
	config_store = p_config_store
	host = p_host
	ledger = p_ledger


func _chat_url(profile: Dictionary) -> String:
	var base := str(profile.get("base_url", "")).strip_edges().rstrip("/")
	if base.ends_with("/chat/completions"):
		return base
	return base + "/chat/completions"


func _models_url(profile: Dictionary) -> String:
	var base := str(profile.get("base_url", "")).strip_edges().rstrip("/")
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
	if not tools.is_empty() and bool(profile.get("supports_tools", true)):
		body["tools"] = tools
		body["tool_choice"] = "auto"
	var req := HTTPRequest.new()
	req.timeout = float(profile.get("timeout", 120))
	req.accept_gzip = true
	host.add_child(req)
	var err := req.request(_chat_url(profile), _headers(profile), HTTPClient.METHOD_POST, JSON.stringify(body))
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
	var usage := normalize_usage(parsed.get("usage", {}))
	var cost := cost_for(profile_id, usage)
	if ledger != null:
		ledger.record(profile_id, str(profile.get("model", "")), usage, cost, kind)
	return {"ok": true, "message": message, "usage": usage, "cost": cost, "model": str(parsed.get("model", profile.get("model", "")))}


func list_models(profile_id: String) -> Dictionary:
	var profile: Dictionary = config_store.profile(profile_id)
	if profile.is_empty():
		return {"ok": false, "error": "找不到模型配置：" + profile_id}
	var req := HTTPRequest.new()
	req.timeout = 15.0
	host.add_child(req)
	var err := req.request(_models_url(profile), _headers(profile), HTTPClient.METHOD_GET)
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
	return {"ok": true, "models": models}


# ---------------------------------------------------------------------------
# 用量与计费
# ---------------------------------------------------------------------------

func normalize_usage(raw) -> Dictionary:
	var u := {"input": 0, "output": 0, "cached": 0, "total": 0}
	if typeof(raw) != TYPE_DICTIONARY:
		return u
	u["input"] = int(raw.get("prompt_tokens", raw.get("prompt_eval_count", 0)))
	u["output"] = int(raw.get("completion_tokens", raw.get("eval_count", 0)))
	var cached := int(raw.get("prompt_cache_hit_tokens", 0))
	var details = raw.get("prompt_tokens_details", null)
	if typeof(details) == TYPE_DICTIONARY:
		cached = maxi(cached, int(details.get("cached_tokens", 0)))
	u["cached"] = clampi(cached, 0, int(u["input"]))
	u["total"] = int(raw.get("total_tokens", int(u["input"]) + int(u["output"])))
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

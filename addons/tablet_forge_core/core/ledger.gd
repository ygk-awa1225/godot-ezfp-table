# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 费用账本：累计主模型与省钱代理的 token 用量和花费，落盘到项目数据目录。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

signal changed

var ledger_path: String = ""
var data: Dictionary = {}


func _init(p_data_dir: String) -> void:
	ledger_path = Util.canonical_path(p_data_dir).path_join("ledger.json")
	load_data()


func _blank() -> Dictionary:
	return {
		"total_cost": 0.0,
		"helper_cost": 0.0,
		"calls": 0,
		"helper_calls": 0,
		"tokens": {"input": 0, "cached": 0, "output": 0, "total": 0},
		"by_model": {},
		"entries": []
	}


func load_data() -> void:
	var loaded = Util.read_json(ledger_path, {})
	if typeof(loaded) != TYPE_DICTIONARY:
		loaded = {}
	data = ConfigStoreMerge.merge(_blank(), loaded)


func save_data() -> void:
	Util.write_json(ledger_path, data)


func record(profile_id: String, model: String, usage: Dictionary, cost: float, kind: String = "primary") -> void:
	var tokens: Dictionary = data.get("tokens", {})
	tokens["input"] = int(tokens.get("input", 0)) + int(usage.get("input", 0))
	tokens["cached"] = int(tokens.get("cached", 0)) + int(usage.get("cached", 0))
	tokens["output"] = int(tokens.get("output", 0)) + int(usage.get("output", 0))
	tokens["total"] = int(tokens.get("input", 0)) + int(tokens.get("output", 0))
	data["tokens"] = tokens
	data["total_cost"] = float(data.get("total_cost", 0.0)) + cost
	data["calls"] = int(data.get("calls", 0)) + 1
	if kind == "helper":
		data["helper_cost"] = float(data.get("helper_cost", 0.0)) + cost
		data["helper_calls"] = int(data.get("helper_calls", 0)) + 1
	var by_model: Dictionary = data.get("by_model", {})
	var m: Dictionary = by_model.get(profile_id, {"calls": 0, "cost": 0.0, "input": 0, "output": 0})
	m["calls"] = int(m.get("calls", 0)) + 1
	m["cost"] = float(m.get("cost", 0.0)) + cost
	m["input"] = int(m.get("input", 0)) + int(usage.get("input", 0))
	m["output"] = int(m.get("output", 0)) + int(usage.get("output", 0))
	by_model[profile_id] = m
	data["by_model"] = by_model
	var entries: Array = data.get("entries", [])
	entries.append({
		"time": Util.now_iso(),
		"profile": profile_id,
		"model": model,
		"kind": kind,
		"input": int(usage.get("input", 0)),
		"cached": int(usage.get("cached", 0)),
		"output": int(usage.get("output", 0)),
		"cost": cost
	})
	while entries.size() > 200:
		entries.pop_front()
	data["entries"] = entries
	save_data()
	changed.emit()


# 内置的小型深合并，避免 Ledger 依赖 ConfigStore 的静态方法时产生预加载环。
class ConfigStoreMerge:
	static func merge(base: Dictionary, override: Dictionary) -> Dictionary:
		var out: Dictionary = base.duplicate(true)
		for k in override.keys():
			var v = override[k]
			if out.has(k) and typeof(out[k]) == TYPE_DICTIONARY and typeof(v) == TYPE_DICTIONARY:
				out[k] = merge(out[k], v)
			else:
				out[k] = v
		return out

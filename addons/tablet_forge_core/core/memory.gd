# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 固定记忆：手动固定或 AI 通过 remember 工具写入；forget 删除后立即从系统提示中消失。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

signal changed

const MAX_ITEM_CHARS := 1600
const PROMPT_BUDGET_CHARS := 12000

var config_store
var memory_path: String = ""
var items: Array = []
var _seq: int = 0


func _init(p_config_store, p_data_dir: String) -> void:
	config_store = p_config_store
	memory_path = Util.canonical_path(p_data_dir).path_join("memories.json")
	load_items()


func load_items() -> void:
	var loaded = Util.read_json(memory_path, [])
	items = loaded if typeof(loaded) == TYPE_ARRAY else []


func save_items() -> void:
	Util.write_json(memory_path, items)


func _max_items() -> int:
	return maxi(1, int(config_store.config.get("limits", {}).get("max_pinned", 40)))


func list_items() -> Array:
	return items.duplicate(true)


func count() -> int:
	return items.size()


func add(content: String, tag: String = "", source: String = "user") -> Dictionary:
	var text := content.strip_edges()
	if text == "":
		return {"ok": false, "error": "记忆内容不能为空"}
	if text.length() > MAX_ITEM_CHARS:
		return {"ok": false, "error": "单条记忆过长（上限 %d 字），请精简后再固定" % MAX_ITEM_CHARS}
	if items.size() >= _max_items():
		return {"ok": false, "error": "固定记忆已达上限（%d 条），请先在「记忆」页遗忘一些旧内容" % _max_items()}
	# 完全重复的内容不重复占用额度
	var low := text.to_lower()
	for it in items:
		if str(it.get("content", "")).strip_edges().to_lower() == low:
			return {"ok": true, "item": it, "duplicate": true}
	_seq += 1
	var item := {
		"id": "m_%d_%d" % [Util.now_unix(), _seq],
		"content": text,
		"tag": tag.strip_edges(),
		"source": source,
		"created_at": Util.now_iso()
	}
	items.append(item)
	save_items()
	changed.emit()
	return {"ok": true, "item": item}


func forget(id: String = "", query: String = "") -> Dictionary:
	var removed: Array = []
	if id.strip_edges() != "":
		for i in range(items.size() - 1, -1, -1):
			if str(items[i].get("id", "")) == id.strip_edges():
				removed.append(items[i])
				items.remove_at(i)
	elif query.strip_edges() != "":
		var q := query.strip_edges().to_lower()
		for i in range(items.size() - 1, -1, -1):
			var hay := (str(items[i].get("content", "")) + " " + str(items[i].get("tag", ""))).to_lower()
			if hay.contains(q):
				removed.append(items[i])
				items.remove_at(i)
	else:
		return {"ok": false, "error": "需要提供记忆 id 或 query"}
	if removed.is_empty():
		return {"ok": false, "error": "没有找到匹配的记忆"}
	save_items()
	changed.emit()
	return {"ok": true, "removed": removed, "count": removed.size()}


func clear_all() -> void:
	items.clear()
	save_items()
	changed.emit()


func prompt_block() -> String:
	if items.is_empty():
		return "（暂无固定记忆）"
	var out := ""
	var used := 0
	for it in items:
		var line := "- [#%s] %s%s\n" % [str(it.get("id", "")), str(it.get("content", "")), ("（标签：" + str(it.get("tag", "")) + "）") if str(it.get("tag", "")) != "" else ""]
		if used + line.length() > PROMPT_BUDGET_CHARS:
			out += "- （其余记忆因篇幅上限未载入）\n"
			break
		out += line
		used += line.length()
	return out

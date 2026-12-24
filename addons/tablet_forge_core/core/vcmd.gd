# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 虚拟命令集：用户自己定义的「命令」= 名称 + 输入文本 + 需要的权限。
## - 用户在设置页「虚拟命令」里增删改、启停，给每条命令写一段输入文本（交给 AI 的指令，可用 {{input}} 接收补充输入），
##   并勾选它需要的权限（读取 / 写文件 / 改场景 / 项目设置 / 联网 / 终端 / 每次确认）。
## - AI 通过 vcmd_list 查看、vcmd_run 调用；调用前由权限网关按命令声明的权限逐项审批。
## - 数据单独存 `user://.../vcmds.json`（不随项目提交，AI 无法直接读写项目外/内部数据）。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

signal changed

const PERM_OPTS := [
	["read", "读取项目", "只读项目内文件，不需要确认"],
	["write", "写文件", "写 / 覆盖项目内文件，调用前按「覆盖已有文件」策略审批"],
	["scene", "改场景", "修改 .tscn 场景，调用前按「修改场景」策略审批"],
	["settings", "项目设置", "修改 project.godot，调用前按「项目设置」策略审批"],
	["network", "联网下载", "下载公网资源，调用前按「联网下载」策略审批"],
	["shell", "终端命令", "执行终端命令，调用前按「终端命令」策略审批（每次必问）"],
	["confirm", "每次确认", "调用该命令前先向用户确认一次"]
]

## 权限键 → 权限网关的高危操作键（read / confirm 不走高危策略）
const PERM_OPS := {
	"write": "overwrite_existing",
	"scene": "scene_edit",
	"settings": "project_settings",
	"network": "network_download",
	"shell": "shell"
}

const MAX_NAME := 40
const MAX_INPUT := 4000

var store_path: String = ""
var items: Array = []
var _seq: int = 0


func _init(p_data_dir: String) -> void:
	store_path = Util.canonical_path(p_data_dir).path_join("vcmds.json")
	load_store()


static func _norm_perms(raw) -> Array:
	var out: Array = []
	if typeof(raw) == TYPE_ARRAY:
		for x in raw:
			var k := str(x)
			if (k in PERM_OPS) or k == "read" or k == "confirm":
				if not (k in out):
					out.append(k)
	return out


static func _norm_cmd(raw: Dictionary) -> Dictionary:
	return {
		"id": str(raw.get("id", "")),
		"name": str(raw.get("name", "")).strip_edges().substr(0, MAX_NAME),
		"input": str(raw.get("input", "")).substr(0, MAX_INPUT),
		"perms": _norm_perms(raw.get("perms", ["read"])),
		"enabled": bool(raw.get("enabled", true)),
		"updated": str(raw.get("updated", Util.now_iso()))
	}


func load_store() -> void:
	var loaded = Util.read_json(store_path, [])
	items = []
	if typeof(loaded) == TYPE_ARRAY:
		for raw in loaded:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var c: Dictionary = _norm_cmd(raw)
			if c["name"] != "":
				items.append(c)


func save_store() -> bool:
	return Util.write_json(store_path, items)


func all() -> Array:
	return items.duplicate(true)


func find(key: String) -> Dictionary:
	var k := key.strip_edges()
	if k == "":
		return {}
	for c in items:
		if str(c.get("id", "")) == k:
			return c.duplicate(true)
	for c in items:
		if str(c.get("name", "")).to_lower() == k.to_lower():
			return c.duplicate(true)
	return {}


func add(name: String, input_text: String, perms: Array) -> Dictionary:
	var nm := name.strip_edges().substr(0, MAX_NAME)
	if nm == "":
		return {}
	if not find(nm).is_empty():
		return {}
	_seq += 1
	var id := "vc_%d_%d" % [Util.now_unix(), _seq]
	while not find(id).is_empty():
		_seq += 1
		id = "vc_%d_%d" % [Util.now_unix(), _seq]
	var cmd := _norm_cmd({"id": id, "name": nm, "input": input_text, "perms": perms, "enabled": true, "updated": Util.now_iso()})
	items.append(cmd)
	save_store()
	changed.emit()
	return cmd.duplicate(true)


func update(id: String, name: String = "", input_text = null, perms = null, enabled = null) -> bool:
	for i in range(items.size()):
		var c: Dictionary = items[i]
		if str(c.get("id", "")) != id:
			continue
		if name != "":
			var nm := name.strip_edges().substr(0, MAX_NAME)
			# 改名不能撞到别的命令
			for j in range(items.size()):
				if j != i and str(items[j].get("name", "")).to_lower() == nm.to_lower():
					return false
			c["name"] = nm
		if input_text != null:
			c["input"] = str(input_text).substr(0, MAX_INPUT)
		if perms != null:
			c["perms"] = _norm_perms(perms)
		if enabled != null:
			c["enabled"] = bool(enabled)
		c["updated"] = Util.now_iso()
		items[i] = c
		save_store()
		changed.emit()
		return true
	return false


func remove(id: String) -> bool:
	for i in range(items.size()):
		if str(items[i].get("id", "")) == id:
			items.remove_at(i)
			save_store()
			changed.emit()
			return true
	return false


func set_enabled(id: String, on: bool) -> bool:
	return update(id, "", null, null, on)


## 命令的最终输入文本：{{input}} / {input} 替换成补充输入；没有占位符时把非空补充输入接在末尾。
static func command_text(cmd: Dictionary, extra_input: String = "") -> String:
	var txt := str(cmd.get("input", ""))
	var extra := extra_input.strip_edges()
	var has_ph: bool = txt.find("{{input}}") >= 0 or txt.find("{input}") >= 0
	txt = txt.replace("{{input}}", extra).replace("{input}", extra)
	if not has_ph and extra != "":
		if txt.strip_edges() != "":
			txt += "\n\n"
		txt += "补充输入：" + extra
	return txt


func perm_label(key: String) -> String:
	for it in PERM_OPTS:
		if str(it[0]) == key:
			return str(it[1])
	return key


func perms_summary(perms: Array) -> String:
	var names: Array = []
	for p in perms:
		names.append(perm_label(str(p)))
	if names.is_empty():
		return "无权限声明"
	return " · ".join(names)


## 把命令声明的权限映射成需要审批的高危操作键（去重保序）。
func required_ops(perms: Array) -> Array:
	var out: Array = []
	for p in perms:
		var op := str(PERM_OPS.get(str(p), ""))
		if op != "" and not (op in out):
			out.append(op)
	return out

# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 白色图标图集读取器：解析 atlas_icons.json，按名称/分类提供 AtlasTexture 切片。
## 图集为 8x8 网格、每格 16x16，共 64 枚白色线条图标（透明底）。

const ATLAS_PATH := "res://addons/tablet_forge_core/icons/atlas_icons_white.png"
const META_PATH := "res://addons/tablet_forge_core/icons/atlas_icons.json"

var _texture: Texture2D
var _sprites: Dictionary = {}      # name -> {cat, x, y, w, h}
var _by_cat: Dictionary = {}       # cat -> Array[name]
var _categories: Array[String] = []


func _init() -> void:
	_load()


func _load() -> void:
	if ResourceLoader.exists(ATLAS_PATH):
		_texture = load(ATLAS_PATH) as Texture2D
	var file := FileAccess.open(META_PATH, FileAccess.READ)
	if file == null:
		push_warning("图标图集元数据不可读: %s" % META_PATH)
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("图标图集元数据格式错误")
		return
	var data: Dictionary = parsed
	for item in data.get("sprites", []):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var name: String = str(item.get("name", ""))
		if name.is_empty() or _sprites.has(name):
			continue
		var cat: String = str(item.get("cat", ""))
		_sprites[name] = {
			"cat": cat,
			"x": int(item.get("x", 0)),
			"y": int(item.get("y", 0)),
			"w": int(item.get("w", 16)),
			"h": int(item.get("h", 16)),
		}
		if not _by_cat.has(cat):
			_by_cat[cat] = []
			_categories.append(cat)
		_by_cat[cat].append(name)


func has_texture() -> bool:
	return _texture != null


func get_texture() -> Texture2D:
	return _texture


## 按名称取一枚图标的 AtlasTexture；找不到返回 null。
func icon(name: String) -> AtlasTexture:
	if not _sprites.has(name) or _texture == null:
		return null
	var s: Dictionary = _sprites[name]
	var at := AtlasTexture.new()
	at.atlas = _texture
	at.region = Rect2(float(s["x"]), float(s["y"]), float(s["w"]), float(s["h"]))
	return at


## 取一枚图标的像素区域 Rect2；找不到返回空 Rect2。
func region_of(name: String) -> Rect2:
	if not _sprites.has(name):
		return Rect2()
	var s: Dictionary = _sprites[name]
	return Rect2(float(s["x"]), float(s["y"]), float(s["w"]), float(s["h"]))


## 某枚图标的分类字符串。
func category_of(name: String) -> String:
	if not _sprites.has(name):
		return ""
	return str(_sprites[name]["cat"])


## 全部分类名（含空字符串分类，代表未标注）。
func categories() -> Array[String]:
	return _categories.duplicate()


## 某个分类下的图标名称数组（顺序与图集一致）。
func names_in(cat: String) -> Array:
	return (_by_cat.get(cat, []) as Array).duplicate()


## 所有图标名称。
func all_names() -> Array:
	return _sprites.keys()


func count() -> int:
	return _sprites.size()

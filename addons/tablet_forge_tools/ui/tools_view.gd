# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 顶栏「工具」主屏幕：音效 / 关卡 / 命名空间 / 像素场景 四个平板端开发工具页。

signal fullscreen_requested(on: bool)

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const SfxView = preload("res://addons/tablet_forge_tools/ui/sfx_view.gd")
const LevelView = preload("res://addons/tablet_forge_tools/ui/level_view.gd")
const NamespaceView = preload("res://addons/tablet_forge_tools/ui/namespace_view.gd")
const PixelView = preload("res://addons/tablet_forge_tools/ui/pixel_view.gd")
const PaperView = preload("res://addons/tablet_forge_tools/ui/paper_view.gd")

const TABS := [["sfx", "音效"], ["level", "关卡"], ["ns", "命名空间"], ["pixel", "像素场景"], ["paper", "纸艺场景"]]

var app
var is_fullscreen: bool = false
var fs_btn: Button
var body: VBoxContainer
var _tab_btns: Dictionary = {}
var _panels: Dictionary = {}
var _views: Dictionary = {}
var _current: String = "sfx"
var _built: bool = false


func build(p_app) -> void:
	app = p_app
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)

	var top := UIKit.flow(6, 4)
	top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(UIKit.label("工具", 16, UIKit.TEXT))
	for tb in TABS:
		var key := str(tb[0])
		var b := UIKit.button(str(tb[1]), "tab")
		b.custom_minimum_size = Vector2(70, 42)
		b.pressed.connect(_set_tab.bind(key))
		top.add_child(b)
		_tab_btns[key] = b
	fs_btn = UIKit.button("全屏", "secondary", true)
	fs_btn.custom_minimum_size = Vector2(48, 42)
	fs_btn.tooltip_text = "全屏工具页（再点或按 Esc 退出）"
	fs_btn.pressed.connect(func(): fullscreen_requested.emit(not is_fullscreen))
	top.add_child(fs_btn)
	add_child(top)
	add_child(UIKit.hline())

	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	add_child(body)

	var sv := SfxView.new(); sv.build(app); body.add_child(sv); _views["sfx"] = sv; _panels["sfx"] = sv
	var lv := LevelView.new(); lv.build(app); body.add_child(lv); _views["level"] = lv; _panels["level"] = lv
	var nv := NamespaceView.new(); nv.build(app); body.add_child(nv); _views["ns"] = nv; _panels["ns"] = nv
	var pv := PixelView.new(); pv.build(app); body.add_child(pv); _views["pixel"] = pv; _panels["pixel"] = pv
	var ppv := PaperView.new(); ppv.build(app); body.add_child(ppv); _views["paper"] = ppv; _panels["paper"] = ppv

	UIKit.auto_scale(self)
	UIKit.apply_tree(self)
	UIKit.refresh_font(self)
	_built = true
	_set_tab(_current)


func _set_tab(key: String) -> void:
	if not _panels.has(key):
		key = "sfx"
	_current = key
	for k in _panels.keys():
		var p = _panels[k]
		if p != null and is_instance_valid(p):
			p.visible = k == key
	for k2 in _tab_btns.keys():
		var b: Button = _tab_btns[k2]
		if b != null and is_instance_valid(b):
			if k2 == key:
				UIKit.set_tab_active(b)
			else:
				UIKit.set_tab_inactive(b)
	if _views.has(key) and _views[key] != null and is_instance_valid(_views[key]):
		if _views[key].has_method("on_shown"):
			_views[key].call("on_shown")


func on_shown() -> void:
	if not _built:
		return
	if _views.has(_current) and _views[_current] != null and is_instance_valid(_views[_current]):
		if _views[_current].has_method("on_shown"):
			_views[_current].call("on_shown")


func set_fullscreen_state(on: bool) -> void:
	is_fullscreen = on
	if fs_btn != null and is_instance_valid(fs_btn):
		fs_btn.text = "退出全屏" if on else "全屏"


func _input(event: InputEvent) -> void:
	if is_fullscreen and is_visible_in_tree() and event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_ESCAPE:
			fullscreen_requested.emit(false)
			get_viewport().set_input_as_handled()

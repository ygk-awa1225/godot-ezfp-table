extends Control
## 预设截图：在非编辑器环境下按插件真实样式构建像素工坊各视图并截图。
## 用法: tools/pf shot [music,art,blockout3d,tools] [--tab=音效] [--mtab=音色] [--scroll] [--out=DIR] [--res=1280x800]

const APP_PATH := "res://addons/tablet_forge_core/core/app.gd"
const UIKIT_PATH := "res://addons/tablet_forge_core/ui/ui_kit.gd"
const VIEW_PATHS := {
	"music": "res://addons/tablet_forge_music/ui/music_view.gd",
	"art": "res://addons/tablet_forge_art/ui/board_view.gd",
	"blockout3d": "res://addons/tablet_forge_3d/ui/blockout_view.gd",
	"tools": "res://addons/tablet_forge_tools/ui/tools_view.gd",
}

var app
var UIKit
var current: Control = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UIKit = load(UIKIT_PATH)
	UIKit.apply_tree(self)
	var host := Node.new()
	host.name = "PreviewHost"
	add_child(host)
	app = load(APP_PATH).new(host)
	_run.call_deferred()


func _args() -> Array:
	var out: Array = []
	for a in OS.get_cmdline_user_args():
		for part in str(a).split(","):
			if str(part).strip_edges() != "":
				out.append(str(part).strip_edges())
	return out


func _shot_dir() -> String:
	for a in _args():
		if str(a).begins_with("out="):
			return str(a).substr(4)
	if OS.has_environment("PF_SHOT_DIR"):
		return OS.get_environment("PF_SHOT_DIR")
	return "res://shots"


func _run() -> void:
	var args := _args()
	var views: Array = []
	for a in args:
		var s := str(a)
		if s.begins_with("tab=") or s.begins_with("mtab=") or s.begins_with("scroll=") or s.begins_with("out="):
			continue
		if VIEW_PATHS.has(s):
			views.append(s)
	if views.is_empty():
		views = ["music", "art", "blockout3d", "tools"]
	DirAccess.make_dir_recursive_absolute(_shot_dir())
	for a in views:
		await _shoot(a)
	get_tree().quit()


func _shot_suffix() -> String:
	var out := ""
	for a in _args():
		var s := str(a)
		for pfx in ["tab=", "mtab=", "scroll="]:
			if s.begins_with(pfx):
				out += "_" + pfx.trim_suffix("=") + "_" + s.substr(pfx.length())
	return out


func _has_arg(pfx: String) -> bool:
	for a in _args():
		if str(a).begins_with(pfx):
			return true
	return false


func _do_scroll(v: Control, which: String) -> void:
	if which == "music":
		var sc = v.get("inspector_scroll")
		if sc != null and is_instance_valid(sc):
			await get_tree().process_frame
			sc.scroll_vertical = 100000
	elif which == "art":
		var sb = v.get("px_sidebar")
		var bodies = v.get("px_drawer_bodies")
		if sb != null and bodies != null:
			var sc: ScrollContainer = null
			for c in sb.get_children():
				if c is ScrollContainer:
					sc = c
					break
			if sc != null and bodies.has("layer"):
				await get_tree().process_frame
				sc.scroll_vertical = int((bodies["layer"] as Control).position.y)


func _shoot(which: String) -> void:
	if current != null and is_instance_valid(current):
		remove_child(current)
		current.free()
		current = null
	# 与各插件 root 相同：PanelContainer(BG) > MarginContainer(12,12,8,6) > view
	var root := PanelContainer.new()
	root.add_theme_stylebox_override("panel", UIKit.style(UIKit.BG, 0, Color(0, 0, 0, 0), 0, Vector4(0, 0, 0, 0)))
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 6)
	root.add_child(margin)
	var v: Control = load(VIEW_PATHS[which]).new()
	margin.add_child(v)
	current = root
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await get_tree().process_frame
	if which == "music":
		v.build(app)
		await get_tree().process_frame
		v.refresh_from_model()
		for a in _args():
			if str(a).begins_with("mtab="):
				v._on_inspector_rail(str(a).substr(5))
				v._sync_drawer()
	elif which == "tools":
		v.build(app)
		await get_tree().process_frame
		for a in _args():
			if str(a).begins_with("tab="):
				v._set_tab(str(a).substr(4))
		v.on_shown()
	else:
		v.build(app)
		await get_tree().process_frame
		if v.has_method("on_shown"):
			v.on_shown()
	if _has_arg("scroll="):
		await _do_scroll(v, which)
	for _i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var path := _shot_dir().path_join("%s%s.png" % [which, _shot_suffix()])
	var err := img.save_png(path)
	print("[shot] ", which, " -> ", path, " err=", err, " size=", img.get_size())

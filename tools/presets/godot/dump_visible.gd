extends SceneTree
## 预设控件树导出：列出四视图中所有可见控件的文本、位置与尺寸。
## 用法: tools/pf dump [music,art,blockout3d,tools] [--json] [--match=关键字]

const APP_PATH := "res://addons/tablet_forge_core/core/app.gd"
const PATHS := {
	"music": "res://addons/tablet_forge_music/ui/music_view.gd",
	"art": "res://addons/tablet_forge_art/ui/board_view.gd",
	"blockout3d": "res://addons/tablet_forge_3d/ui/blockout_view.gd",
	"tools": "res://addons/tablet_forge_tools/ui/tools_view.gd",
}

var _rows: Array[Dictionary] = []
var _json_mode: bool = false
var _match: String = ""


func _args() -> Array:
	var out: Array = []
	var env := OS.get_environment("PF_SCRIPT_ARGS")
	var raw: Array = []
	if env != "":
		raw = env.split(",", false)
	else:
		raw = OS.get_cmdline_user_args()
	for a in raw:
		for part in str(a).split(","):
			if str(part).strip_edges() != "":
				out.append(str(part).strip_edges())
	return out


func _vis(n: Node) -> bool:
	var p := n
	while p != null:
		if p is CanvasItem and not (p as CanvasItem).visible:
			return false
		p = p.get_parent()
	return true


func _walk(n: Node, which: String) -> void:
	if n is Control and _vis(n):
		var c := n as Control
		var label := ""
		if n is Button:
			label = (n as Button).text
		elif n is Label:
			label = (n as Label).text
		elif n is SpinBox:
			label = "SpinBox"
		elif n is HSlider or n is VSlider:
			label = n.get_class()
		elif n is LineEdit:
			label = "LineEdit:" + (n as LineEdit).text
		var r := c.get_global_rect()
		if label != "":
			var row := {
				"view": which,
				"class": str(n.get_class()),
				"name": str(n.name),
				"text": label,
				"x": int(r.position.x),
				"y": int(r.position.y),
				"w": int(r.size.x),
				"h": int(r.size.y),
			}
			if _match == "" or label.contains(_match) or str(n.name).contains(_match):
				_rows.append(row)
				if not _json_mode:
					print("%s|%s|%s|%d,%d|%d,%d" % [which, row["class"], label, row["x"], row["y"], row["w"], row["h"]])
	for ch in n.get_children():
		_walk(ch, which)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := _args()
	_json_mode = args.has("--json") or args.has("json")
	for a in args:
		if a.begins_with("--match="):
			_match = a.substr(8)
		elif a.begins_with("match="):
			_match = a.substr(6)
	var views: Array = []
	for a in args:
		if PATHS.has(a):
			views.append(a)
	if views.is_empty():
		views = ["music", "art", "blockout3d", "tools"]
	var ui_root := Control.new()
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_root().add_child(ui_root)
	var UIKit = load("res://addons/tablet_forge_core/ui/ui_kit.gd")
	UIKit.apply_tree(ui_root)
	var host := Node.new()
	ui_root.add_child(host)
	var app = load(APP_PATH).new(host)
	await process_frame
	for which in views:
		var holder := PanelContainer.new()
		holder.size = Vector2(1280, 800)
		ui_root.add_child(holder)
		var m := MarginContainer.new()
		m.add_theme_constant_override("margin_left", 12)
		m.add_theme_constant_override("margin_right", 12)
		m.add_theme_constant_override("margin_top", 8)
		m.add_theme_constant_override("margin_bottom", 6)
		m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		holder.add_child(m)
		var v: Control = load(PATHS[which]).new()
		m.add_child(v)
		v.build(app)
		await process_frame
		await process_frame
		if not _json_mode:
			print("===== ", which, " =====")
		_walk(v, which)
		holder.queue_free()
		await process_frame
	if _json_mode:
		print("<<<JSON>>>", JSON.stringify(_rows))
	quit()

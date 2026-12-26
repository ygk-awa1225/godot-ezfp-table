extends SceneTree
## 预设运行时探针：构建各视图并触发所有按钮/滑块/勾选回调，捕获 SCRIPT ERROR。
## 用法: tools/pf probe ui [music,art,...]

const APP_PATH := "res://addons/tablet_forge_core/core/app.gd"
const VIEW_PATHS := {
	"music": "res://addons/tablet_forge_music/ui/music_view.gd",
	"art": "res://addons/tablet_forge_art/ui/board_view.gd",
	"blockout3d": "res://addons/tablet_forge_3d/ui/blockout_view.gd",
	"tools": "res://addons/tablet_forge_tools/ui/tools_view.gd",
	"lab": "res://addons/tablet_forge_lab/lab_view.gd",
	"chat": "res://addons/tablet_forge/ui/chat_view.gd",
	"settings": "res://addons/tablet_forge/ui/settings_view.gd",
	"memory": "res://addons/tablet_forge/ui/memory_view.gd",
	"sandbox": "res://addons/tablet_forge/ui/sandbox_view.gd",
	"design": "res://addons/tablet_forge/ui/design_view.gd",
}

var ui_root: Control
var app


func _init() -> void:
	call_deferred("_run")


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


func _trigger(n: Node, which: String, depth: int) -> void:
	if depth > 30:
		return
	if n is Button:
		var b := n as Button
		print("[probe] BUTTON ", which, " :: ", b.text, " :: ", b.name)
		b.pressed.emit()
	elif n is HSlider:
		var s := n as HSlider
		if s.max_value > s.min_value:
			print("[probe] HSLIDER ", which, " :: ", s.name)
			s.value = clampf(s.min_value + (s.max_value - s.min_value) * 0.3, s.min_value, s.max_value)
	elif n is CheckBox:
		var c := n as CheckBox
		print("[probe] CHECKBOX ", which, " :: ", c.text)
		c.button_pressed = not c.button_pressed
	for ch in n.get_children():
		_trigger(ch, which, depth + 1)


func _run() -> void:
	ui_root = Control.new()
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_root().add_child(ui_root)
	var UIKit = load("res://addons/tablet_forge_core/ui/ui_kit.gd")
	UIKit.apply_tree(ui_root)
	var host := Node.new()
	ui_root.add_child(host)
	app = load(APP_PATH).new(host)
	await process_frame
	var args := _args()
	var views: Array = []
	for a in args:
		if VIEW_PATHS.has(a):
			views.append(a)
	if views.is_empty():
		views = VIEW_PATHS.keys()
	for which in views:
		print("[probe] ==== BUILD ", which, " ====")
		var v: Control = load(VIEW_PATHS[which]).new()
		ui_root.add_child(v)
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await process_frame
		v.build(app)
		await process_frame
		if v.has_method("on_shown"):
			v.on_shown()
		await process_frame
		_trigger(v, which, 0)
		await process_frame
		print("[probe] ==== DONE ", which, " ====")
		ui_root.remove_child(v)
		v.free()
	print("[probe] ALL DONE")
	quit()

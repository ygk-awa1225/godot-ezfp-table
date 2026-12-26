extends SceneTree
## 预设核心回归：调用各核心模块的主要 API 与导出链路。
## 用法: tools/pf probe core

const APP_PATH := "res://addons/tablet_forge_core/core/app.gd"


func _init() -> void:
	call_deferred("_run")


func _chk(label: String, res) -> void:
	if res is Dictionary:
		var ok = res.get("ok", res.get("success", null))
		print("[core] ", label, " -> ok=", ok, " err=", str(res.get("error", "")).substr(0, 120))
	else:
		print("[core] ", label, " -> ", str(res).substr(0, 160))


func _run() -> void:
	var ui_root := Control.new()
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_root().add_child(ui_root)
	var host := Node.new()
	ui_root.add_child(host)
	var app = load(APP_PATH).new(host)
	await process_frame
	var out := ProjectSettings.globalize_path("res://tmp")
	DirAccess.make_dir_recursive_absolute(out)

	_chk("music.add_track", app.music.add_track("测试轨", "pluck"))
	_chk("music.toggle_cell", app.music.toggle_cell(0, 0, "C5"))
	_chk("music.set_steps", app.music.set_steps(32))
	_chk("music.export_wav", app.music.export_wav(out + "/test.wav", false))
	_chk("music.export_midi", app.music.export_midi(out + "/test.mid", false))
	_chk("music.validate", app.music.validate_pattern(app.music.pattern))

	_chk("blockout.add", app.blockout3d.add_object({"name": "方块", "kind": "box", "pos": [1, 2, 3]}))
	_chk("blockout.export", app.blockout3d.export_scene("res://tmp/box.tscn"))
	_chk("blockout.summary", app.blockout3d.summary_text())

	var lv = app.levels.ensure_default()
	print("[core] level default id=", str(lv.get("id", "")))
	_chk("level.set_tile", app.levels.set_tile(str(lv.get("id", "")), 2, 3, 1))
	_chk("level.export_scene", app.levels.export_scene(str(lv.get("id", "")), "res://tmp/level.tscn"))

	_chk("pixel.render", app.pixel_scene.render(1))
	_chk("pixel.export_png", app.pixel_scene.export_png("res://tmp/pixel.png"))
	_chk("paper.render", app.paper_scene.render(1))
	_chk("paper.export_png", app.paper_scene.export_png("res://tmp/paper.png"))
	_chk("sfx.summary", app.sfx.summary_text())
	_chk("ns.export_code", app.namespaces.export_code(app.sfx.list_items(), app.levels.list_levels(), true))
	_chk("skills.list", app.skills.list_skills() if app.skills.has_method("list_skills") else "n/a")
	print("[core] ALL DONE")
	quit()

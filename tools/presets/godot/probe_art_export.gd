extends SceneTree
## 画板导出回归：保存 PNG、导出精灵表必须真的落盘并给出提示。

const UIKIT_PATH := "res://addons/tablet_forge_core/ui/ui_kit.gd"
const APP_PATH := "res://addons/tablet_forge_core/core/app.gd"
const BOARD_PATH := "res://addons/tablet_forge_art/ui/board_view.gd"

var _failed: int = 0


func _chk(ok: bool, label: String, extra: String = "") -> void:
	if ok:
		print("[export] OK ", label, (" | " + extra) if extra != "" else "")
	else:
		_failed += 1
		print("[export] FAIL ", label, (" | " + extra) if extra != "" else "")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ui_root := Control.new()
	get_root().add_child(ui_root)
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	(load(UIKIT_PATH) as Object).apply_tree(ui_root)
	var host := Node.new()
	ui_root.add_child(host)
	var app = load(APP_PATH).new(host)
	await process_frame

	var v: Control = load(BOARD_PATH).new()
	ui_root.add_child(v)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	v.build(app)
	await process_frame
	v.notify.connect(func(msg): print("[export] notify: ", msg))

	var c = v.px_canvas
	_chk(c != null, "像素画布已创建")
	c.tool = "pen"
	c.color = Color("#ff3366")
	c.call("_on_press", Vector2(20, 20), 0) if c.has_method("_on_press") else null

	var abs_png: String = v.call("_abs_of", "res://art/pf_test.png")
	print("[export] abs_png=", abs_png, " root=", app.project_root)
	v.px_path_edit.text = "res://art/pf_test.png"
	v.call("_pixel_save")
	await process_frame
	_chk(FileAccess.file_exists(ProjectSettings.globalize_path("res://art/pf_test.png")),
		"保存 PNG 落盘", ProjectSettings.globalize_path("res://art/pf_test.png"))
	_chk(str(v.px_status.text).find("已保存") >= 0, "保存后有成功提示", str(v.px_status.text))

	# 两帧 → 导出精灵表
	c.add_frame(true)
	await process_frame
	_chk(c.frame_count() >= 2, "新增帧成功", "frames=%d" % c.frame_count())
	v.call("_export_sheet_to", "res://art/pf_test_sheet.png")
	await process_frame
	var sheet_abs: String = ProjectSettings.globalize_path("res://art/pf_test_sheet.png")
	_chk(FileAccess.file_exists(sheet_abs), "精灵表落盘", sheet_abs)
	if FileAccess.file_exists(sheet_abs):
		var img := Image.new()
		img.load(sheet_abs)
		_chk(img.get_width() >= c.pixel_width * 2, "精灵表横向包含两帧", "%d×%d" % [img.get_width(), img.get_height()])
	_chk(str(v.px_status.text).find("图集") >= 0, "图集导出有成功提示", str(v.px_status.text))

	# 自由路径：绝对路径也能保存
	var custom_abs: String = OS.get_temp_dir().path_join("pf_abs_test.png")
	v.px_path_edit.text = custom_abs
	v.call("_pixel_save")
	await process_frame
	_chk(FileAccess.file_exists(custom_abs), "支持自由绝对路径导出", custom_abs)
	DirAccess.remove_absolute(custom_abs)

	# 顶栏「导出」路径：自由选择任意目录
	var free_abs: String = OS.get_temp_dir().path_join("pf_topbar_free.png")
	v.call("_on_export_path_selected", free_abs)
	await process_frame
	await process_frame
	_chk(FileAccess.file_exists(free_abs), "顶栏导出可自由选择任意路径", free_abs)
	if FileAccess.file_exists(free_abs):
		DirAccess.remove_absolute(free_abs)

	# 选区条：只在有选区时出现在画布下方
	c.call("select_all")
	await process_frame
	_chk(v.px_sel_bar != null and v.px_sel_bar.visible, "有选区时下方显示选区与变换条")
	c.call("clear_selection")
	await process_frame
	_chk(v.px_sel_bar != null and not v.px_sel_bar.visible, "无选区时选区条隐藏")

	# 图集栏目：容器存在、无播放/帧率残留；导出图集并入顶栏「导出」
	var has_atlas_section: bool = str(v.PX_SECTIONS).find("图集") >= 0
	_chk(has_atlas_section, "栏目已改为「图集」")
	_chk(v.px_sheet_mode_opt != null and v.px_sheet_mode_opt.is_inside_tree(), "图集排版选项可用")
	# 顶栏/左栏大量按钮走图标模式（text 被图标接管，语义存在 _pf_text 与 tooltip 里），
	# 这里把三者都收集起来判断，避免误判「按钮不见了」。
	var flow_txt: String = ""
	for n in v.find_children("*", "Button", true, false):
		var b := n as Button
		flow_txt += str(b.text) + "|"
		if b.has_meta("_pf_text"):
			flow_txt += str(b.get_meta("_pf_text")) + "|"
		flow_txt += str(b.tooltip_text) + "|"
	_chk(flow_txt.find("播放") < 0 and flow_txt.find("帧/秒") < 0, "已移除播放 / 帧率控件")
	_chk(flow_txt.find("导出图集") < 0, "已删掉侧栏「导出图集」按钮")
	var extra_menus: int = 0
	for pm in v.find_children("*", "PopupMenu", true, false):
		if not (pm.get_parent() is OptionButton):
			extra_menus += 1
	_chk(extra_menus == 0, "导出不再多一层模式菜单（点导出只要路径）", "extra=%d" % extra_menus)
	_chk(flow_txt.find("保存 PNG") < 0, "侧栏已去掉「保存 PNG」按钮")
	_chk(flow_txt.find("撤销") >= 0 and flow_txt.find("重做") >= 0, "顶栏有撤销 / 重做")
	# 多块时顶栏导出直接拼版输出图集
	var sheet_free: String = OS.get_temp_dir().path_join("pf_topbar_sheet.png")
	v._on_export_path_selected(sheet_free)
	await process_frame
	await process_frame
	_chk(FileAccess.file_exists(sheet_free), "顶栏导出（多块）自动输出图集", sheet_free)
	if FileAccess.file_exists(sheet_free):
		DirAccess.remove_absolute(sheet_free)

	# 缩放条独立在画布右下角
	var zb = v.find_child("ArtZoomBar", true, false)
	_chk(zb != null and zb.is_inside_tree(), "缩放条已创建")
	if zb != null:
		var zr: Rect2 = (zb as Control).get_global_rect()
		var cr: Rect2 = c.get_global_rect()
		_chk(zr.end.x >= cr.end.x - 30.0 and zr.end.y >= cr.end.y - 30.0, "缩放条在画布右下角",
			"zoom=(%d,%d) canvas=(%d,%d)" % [int(zr.end.x), int(zr.end.y), int(cr.end.x), int(cr.end.y)])
		_chk(v.find_children("*", "ScrollContainer", true, false).all(func(x): return true), "noop")

	print("[export] ALL DONE failed=%d" % _failed)
	quit()

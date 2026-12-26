# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 顶栏「3D」主屏幕：3D 白盒编辑器。
## 左侧对象列表 + 参数面板；右侧可旋转/缩放/点选/拖动的 3D 预览；可导出 .tscn。
## 数据由 App 的 blockout3d 管理器读写（res://.tablet_forge/blockout3d.json）。

signal fullscreen_requested(on: bool)

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const BlockoutData = preload("res://addons/tablet_forge_core/core/blockout3d.gd")

const KIND_ORDER := ["box", "sphere", "cylinder", "capsule", "plane", "prism"]
const KIND_CN := {"box": "方块", "sphere": "球体", "cylinder": "圆柱", "capsule": "胶囊", "plane": "平面", "prism": "棱柱"}
const PALETTE := ["#7DD3FC", "#5EEAD4", "#F6C177", "#FF8A8A", "#C4B5FD", "#6EE7B7", "#FDE68A", "#F0ABFC"]

var app
var is_fullscreen: bool = false
var status_lbl: Label
var count_lbl: Label
var objects_box: VBoxContainer
var list_scroll: ScrollContainer
var viewport_container: SubViewportContainer
var viewport: SubViewport
var camera: Camera3D
var light: DirectionalLight3D
var objects_root: Node3D
var grid_root: Node3D
var selected_id: String = ""
var kind_opt: OptionButton
var orbit_btn: Button
var move_btn: Button
var fs_btn: Button
var drag_mode: String = "orbit"

# 参数面板
var inspector_panel: PanelContainer
var inspector_body: VBoxContainer
var no_sel_lbl: Label
var insp_name: LineEdit
var insp_kind: OptionButton
var insp_pos: Array = []
var insp_rot: Array = []
var insp_size: Array = []
var insp_color: ColorPickerButton
var _syncing: bool = false
var _self_change: bool = false
var _list_sig: String = ""

# 视口交互
var _dragging: bool = false
var _drag_button: int = 0
var _drag_is_touch: bool = false
var _last_mouse: Vector2 = Vector2.ZERO
var _move_plane_y: float = 0.0
var _move_last_hit: Vector3 = Vector3.ZERO
var _moving: bool = false
var _touch_pts: Dictionary = {}
var _pinch_dist: float = 0.0
var _pinch_mid: Vector2 = Vector2.ZERO
var _pinch_active: bool = false

# 导出
var _export_dialog: FileDialog
var _overwrite_dialog: ConfirmationDialog
var _clear_confirm: ConfirmationDialog
var _pending_export: String = ""

var _build_ok: bool = false


func build(p_app) -> void:
	app = p_app
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	_build_toolbar()
	add_child(UIKit.hline())
	var body := HBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	add_child(body)
	# 按布局快照：体块列表 + 属性栏从左侧挪到右侧，3D 视口占左侧大块
	_build_viewport(body)
	_build_left(body)
	_build_dialogs()
	_build_ok = true
	_reload_all()
	UIKit.auto_scale(self)
	UIKit.apply_tree(self)
	UIKit.refresh_font(self)
	if app != null and app.blockout3d != null:
		if not app.blockout3d.changed.is_connected(_on_data_changed):
			app.blockout3d.changed.connect(_on_data_changed)


func _exit_tree() -> void:
	if app != null and app.blockout3d != null and is_instance_valid(app.blockout3d):
		if app.blockout3d.changed.is_connected(_on_data_changed):
			app.blockout3d.changed.disconnect(_on_data_changed)


func _build_toolbar() -> void:
	var bar := UIKit.flow(6, 5)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(UIKit.label("3D 白盒", 16, UIKit.TEXT))
	var hint := UIKit.label("点对象选中 · 空白处拖动转视角 · 滚轮缩放 · 移动模式拖动对象", 11, UIKit.FAINT)
	bar.add_child(hint)
	kind_opt = UIKit.option_button()
	kind_opt.custom_minimum_size = Vector2(86, 42)
	kind_opt.tooltip_text = "要添加的白盒体块类型"
	for k in KIND_ORDER:
		kind_opt.add_item(str(KIND_CN.get(k, k)))
	kind_opt.select(0)
	bar.add_child(kind_opt)
	var add_btn := UIKit.button("＋ 添加", "primary", true)
	add_btn.tooltip_text = "在原点附近添加一个所选类型的白盒对象"
	add_btn.pressed.connect(_on_add_pressed)
	bar.add_child(add_btn)
	var dup_btn := UIKit.button("复制", "secondary", true)
	dup_btn.tooltip_text = "复制选中的对象并略微错开位置"
	dup_btn.pressed.connect(_on_duplicate_pressed)
	bar.add_child(dup_btn)
	var del_btn := UIKit.button("删除", "danger", true)
	del_btn.tooltip_text = "删除选中的对象"
	del_btn.pressed.connect(_on_delete_pressed)
	bar.add_child(del_btn)
	orbit_btn = UIKit.button("旋转视角", "tab")
	orbit_btn.custom_minimum_size = Vector2(76, 42)
	orbit_btn.tooltip_text = "拖动空白处旋转镜头（触屏单指拖动）"
	orbit_btn.pressed.connect(_set_drag_mode.bind("orbit"))
	bar.add_child(orbit_btn)
	move_btn = UIKit.button("移动对象", "tab")
	move_btn.custom_minimum_size = Vector2(76, 42)
	move_btn.tooltip_text = "拖动已选对象，在地面（XZ 平面）上移动"
	move_btn.pressed.connect(_set_drag_mode.bind("move"))
	bar.add_child(move_btn)
	var export_btn := UIKit.button("导出 .tscn", "secondary", true)
	export_btn.tooltip_text = "把当前白盒导出为 Godot 场景，继续在编辑器里细化"
	export_btn.pressed.connect(_on_export_pressed)
	bar.add_child(export_btn)
	var reset_btn := UIKit.button("重置镜头", "ghost", true)
	reset_btn.pressed.connect(func():
		app.blockout3d.set_camera(BlockoutData.DEFAULT_CAMERA)
		_apply_camera()
		_set_status("镜头已重置")
	)
	bar.add_child(reset_btn)
	fs_btn = UIKit.button("全屏", "secondary", true)
	fs_btn.custom_minimum_size = Vector2(48, 42)
	fs_btn.tooltip_text = "全屏 3D 白盒（再点或按 Esc 退出）"
	fs_btn.pressed.connect(func(): fullscreen_requested.emit(not is_fullscreen))
	bar.add_child(fs_btn)
	add_child(bar)
	# 第二行：状态 + 计数
	var row2 := UIKit.hbox(8)
	status_lbl = UIKit.label("就绪", 11, UIKit.MUTED)
	UIKit.clip_label(status_lbl)
	row2.add_child(status_lbl)
	count_lbl = UIKit.label("0 个对象", 11, UIKit.FAINT)
	row2.add_child(count_lbl)
	add_child(row2)
	_set_drag_mode("orbit")


func _build_left(parent: HBoxContainer) -> void:
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(292, 0)
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 8)
	parent.add_child(left)

	var list_panel := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(10, 10, 10, 10))
	list_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var lv := UIKit.vbox(6)
	list_panel.add_child(lv)
	var lhead := UIKit.hbox(6)
	lhead.add_child(UIKit.label("白盒对象", 13, UIKit.TEXT))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lhead.add_child(sp)
	var empty_btn := UIKit.button("清空", "ghost", true)
	empty_btn.tooltip_text = "清空白盒里的全部对象"
	empty_btn.pressed.connect(_on_clear_pressed)
	lhead.add_child(empty_btn)
	lv.add_child(lhead)
	list_scroll = ScrollContainer.new()
	list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_scroll.custom_minimum_size = Vector2(0, 140)
	lv.add_child(list_scroll)
	objects_box = UIKit.vbox(4)
	objects_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_scroll.add_child(objects_box)
	left.add_child(list_panel)

	inspector_panel = UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(12, 10, 12, 10))
	inspector_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(inspector_panel)
	inspector_body = UIKit.vbox(8)
	inspector_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_panel.add_child(inspector_body)

	no_sel_lbl = UIKit.label("在左侧视图或右侧列表点选一个对象，这里可以改名称、类型、位置、角度、尺寸与颜色。", 11, UIKit.MUTED, true)
	inspector_body.add_child(no_sel_lbl)

	insp_name = UIKit.line_edit("对象名称")
	insp_name.max_length = 48
	insp_name.text_changed.connect(_on_inspector_name_changed)
	insp_name.text_submitted.connect(func(_t): _on_inspector_name_changed(insp_name.text))
	inspector_body.add_child(_field("名称", insp_name))

	insp_kind = UIKit.option_button()
	insp_kind.custom_minimum_size = Vector2(0, 42)
	for k in KIND_ORDER:
		insp_kind.add_item(str(KIND_CN.get(k, k)))
	insp_kind.item_selected.connect(_on_inspector_kind_changed)
	inspector_body.add_child(_field("类型", insp_kind))

	insp_pos = _build_vec_field(inspector_body, "位置（X / Y / Z，米）", 0.1, -500.0, 500.0, _on_inspector_vec_changed.bind("pos"))
	insp_rot = _build_vec_field(inspector_body, "旋转（X / Y / Z，度）", 5.0, -720.0, 720.0, _on_inspector_vec_changed.bind("rot"))
	insp_size = _build_vec_field(inspector_body, "尺寸（X / Y / Z，倍率）", 0.1, 0.05, 200.0, _on_inspector_vec_changed.bind("size"))

	insp_color = ColorPickerButton.new()
	insp_color.custom_minimum_size = Vector2(0, 42)
	insp_color.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	insp_color.focus_mode = Control.FOCUS_NONE
	insp_color.color_changed.connect(_on_inspector_color_changed)
	inspector_body.add_child(_field("颜色", insp_color))
	_show_inspector(false)


func _field(title: String, ctrl: Control) -> VBoxContainer:
	var v := UIKit.vbox(2)
	v.add_child(UIKit.label(title, 11, UIKit.MUTED))
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(ctrl)
	return v


func _build_vec_field(parent: VBoxContainer, title: String, step: float, lo: float, hi: float, cb: Callable) -> Array:
	var v := UIKit.vbox(2)
	v.add_child(UIKit.label(title, 11, UIKit.MUTED))
	var row := UIKit.hbox(4)
	var arr: Array = []
	for axis in ["X", "Y", "Z"]:
		var cell := UIKit.vbox(1)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var al := UIKit.label(str(axis), 10, UIKit.FAINT)
		cell.add_child(al)
		var sp := SpinBox.new()
		sp.min_value = lo
		sp.max_value = hi
		sp.step = step
		sp.allow_greater = true
		sp.allow_lesser = true
		sp.custom_minimum_size = Vector2(0, 42)
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sp.add_theme_font_size_override("font_size", 12)
		sp.value_changed.connect(func(_v): cb.call())
		cell.add_child(sp)
		row.add_child(cell)
		arr.append(sp)
	v.add_child(row)
	parent.add_child(v)
	return arr


func _build_viewport(parent: HBoxContainer) -> void:
	viewport_container = SubViewportContainer.new()
	viewport_container.stretch = true
	viewport_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	viewport_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	viewport_container.custom_minimum_size = Vector2(320, 320)
	viewport_container.mouse_filter = Control.MOUSE_FILTER_STOP
	viewport_container.gui_input.connect(_on_view_gui_input)
	parent.add_child(viewport_container)

	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.handle_input_locally = false
	viewport_container.add_child(viewport)

	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = UIKit.BG
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#C7D3E1")
	env.ambient_light_energy = 0.55
	we.environment = env
	viewport.add_child(we)

	light = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -35, 0)
	light.light_energy = 1.15
	light.light_color = Color("#FFF4E0")
	viewport.add_child(light)

	camera = Camera3D.new()
	camera.current = true
	camera.fov = 48.0
	camera.near = 0.05
	camera.far = 500.0
	viewport.add_child(camera)

	grid_root = _make_grid()
	viewport.add_child(grid_root)

	objects_root = Node3D.new()
	viewport.add_child(objects_root)


func _make_grid() -> Node3D:
	var root := Node3D.new()
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.30, 0.42, 0.55, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	for i in range(-10, 11):
		im.surface_add_vertex(Vector3(float(i), 0.0, -10.0))
		im.surface_add_vertex(Vector3(float(i), 0.0, 10.0))
		im.surface_add_vertex(Vector3(-10.0, 0.0, float(i)))
		im.surface_add_vertex(Vector3(10.0, 0.0, float(i)))
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	root.add_child(mi)
	# 坐标轴：X 红、Z 蓝
	for axis in [["x", Color(1.0, 0.45, 0.45, 0.85), Vector3(10, 0.01, 0), Vector3(-10, 0.01, 0)], ["z", Color(0.45, 0.68, 1.0, 0.85), Vector3(0, 0.01, 10), Vector3(0, 0.01, -10)]]:
		var aim := ImmediateMesh.new()
		var amat := StandardMaterial3D.new()
		amat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		amat.albedo_color = axis[1]
		amat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		aim.surface_begin(Mesh.PRIMITIVE_LINES, amat)
		aim.surface_add_vertex(axis[2])
		aim.surface_add_vertex(axis[3])
		aim.surface_end()
		var ami := MeshInstance3D.new()
		ami.mesh = aim
		root.add_child(ami)
	return root


func _build_dialogs() -> void:
	_export_dialog = FileDialog.new()
	_export_dialog.title = "导出 3D 白盒为场景（.tscn）"
	_export_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_export_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_export_dialog.use_native_dialog = false
	_export_dialog.filters = PackedStringArray(["*.tscn ; Godot 场景"])
	_export_dialog.current_dir = ProjectSettings.globalize_path("res://")
	_export_dialog.current_file = "blockout.tscn"
	_export_dialog.file_selected.connect(_on_export_selected)
	add_child(_export_dialog)

	_overwrite_dialog = ConfirmationDialog.new()
	_overwrite_dialog.title = "覆盖已有场景"
	_overwrite_dialog.ok_button_text = "覆盖并导出"
	_overwrite_dialog.cancel_button_text = "取消"
	_overwrite_dialog.confirmed.connect(_do_pending_export)
	add_child(_overwrite_dialog)

	_clear_confirm = ConfirmationDialog.new()
	_clear_confirm.title = "清空 3D 白盒"
	_clear_confirm.ok_button_text = "确认清空"
	_clear_confirm.cancel_button_text = "取消"
	_clear_confirm.confirmed.connect(_do_clear_objects)
	add_child(_clear_confirm)


func _set_status(text: String) -> void:
	if status_lbl != null and is_instance_valid(status_lbl):
		status_lbl.text = text


func _set_fullscreen_state(on: bool) -> void:
	is_fullscreen = on
	if fs_btn != null and is_instance_valid(fs_btn):
		fs_btn.text = "退出全屏" if on else "全屏"


func set_fullscreen_state(on: bool) -> void:
	_set_fullscreen_state(on)


func _input(event: InputEvent) -> void:
	if is_fullscreen and is_visible_in_tree() and event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_ESCAPE:
			fullscreen_requested.emit(false)
			get_viewport().set_input_as_handled()


func on_shown() -> void:
	if not _build_ok:
		return
	_reload_all()


# ---------------------------------------------------------------------------
# 数据 → 界面 / 3D 场景
# ---------------------------------------------------------------------------

func _on_data_changed() -> void:
	if not _build_ok:
		return
	if _self_change:
		# 本界面发起的改动：只刷新列表 / 3D / 计数，参数面板由调用方同步，避免输入框光标被重置
		_rebuild_list()
		_rebuild_scene()
		_refresh_count()
		return
	# 外部改动：整体刷新当前界面
	_reload_all()


func _apply_self_patch(patch: Dictionary) -> Dictionary:
	if selected_id == "":
		return {"ok": false, "error": "未选中对象"}
	_self_change = true
	var res: Dictionary = app.blockout3d.update_object(selected_id, patch)
	_self_change = false
	return res


func _reload_all() -> void:
	if app == null or app.blockout3d == null or not _build_ok:
		return
	var ids := _collect_ids()
	if selected_id != "" and not ids.has(selected_id):
		selected_id = ""
	_rebuild_list()
	_sync_inspector()
	_rebuild_scene()
	_apply_camera()
	_refresh_count()


func _collect_ids() -> Array:
	var arr: Array = []
	for o in app.blockout3d.list_objects():
		arr.append(str(o.get("id", "")))
	return arr


func _refresh_count() -> void:
	if count_lbl != null and is_instance_valid(count_lbl):
		count_lbl.text = "%d 个对象" % app.blockout3d.objects.size()


func _list_signature() -> String:
	var parts: Array = [selected_id]
	for o in app.blockout3d.list_objects():
		parts.append("%s|%s|%s|%s" % [str(o.get("id", "")), str(o.get("name", "")), str(o.get("kind", "")), str(o.get("color", ""))])
	return "\n".join(PackedStringArray(parts))


func _rebuild_list() -> void:
	if objects_box == null or not is_instance_valid(objects_box):
		return
	_list_sig = _list_signature()
	UIKit.clear_children(objects_box)
	var objs: Array = app.blockout3d.list_objects()
	if objs.is_empty():
		objects_box.add_child(UIKit.label("（空）点上方「＋ 添加」放第一个白盒体块。", 11, UIKit.MUTED, true))
		return
	for o in objs:
		var id := str(o.get("id", ""))
		var kind := str(o.get("kind", "box"))
		var b := UIKit.button("■ %s · %s" % [str(o.get("name", id)), str(KIND_CN.get(kind, kind))], "tab", true)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.custom_minimum_size = Vector2(0, 42)
		b.tooltip_text = "id=%s · kind=%s\n位置 %s\n旋转 %s · 尺寸 %s" % [id, kind, str(o.get("pos", [])), str(o.get("rot", [])), str(o.get("size", []))]
		var col := Color.from_string(str(o.get("color", BlockoutData.DEFAULT_COLOR)), Color(BlockoutData.DEFAULT_COLOR))
		b.add_theme_color_override("font_color", col.lerp(Color.WHITE, 0.35))
		if id == selected_id:
			UIKit.set_tab_active(b)
		else:
			UIKit.set_tab_inactive(b)
		b.pressed.connect(select_object.bind(id))
		objects_box.add_child(b)


func select_object(id: String) -> void:
	if selected_id == id:
		return
	selected_id = id
	_rebuild_list()
	_sync_inspector()
	_rebuild_scene()


func _show_inspector(show_it: bool) -> void:
	if no_sel_lbl != null and is_instance_valid(no_sel_lbl):
		no_sel_lbl.visible = not show_it
	for c in inspector_body.get_children():
		if c == no_sel_lbl:
			continue
		if c is Control:
			(c as Control).visible = show_it


func _sync_inspector() -> void:
	if inspector_body == null:
		return
	var o: Dictionary = app.blockout3d.get_object(selected_id) if selected_id != "" else {}
	if o.is_empty():
		_show_inspector(false)
		return
	_show_inspector(true)
	_syncing = true
	insp_name.text = str(o.get("name", ""))
	var kind := str(o.get("kind", "box"))
	insp_kind.select(maxi(0, KIND_ORDER.find(kind)))
	var pos: Array = o.get("pos", [0, 0, 0])
	var rot: Array = o.get("rot", [0, 0, 0])
	var size: Array = o.get("size", [1, 1, 1])
	for i in range(3):
		(insp_pos[i] as SpinBox).set_value_no_signal(float(pos[i]))
		(insp_rot[i] as SpinBox).set_value_no_signal(float(rot[i]))
		(insp_size[i] as SpinBox).set_value_no_signal(float(size[i]))
	insp_size[1].editable = kind != "plane"
	insp_size[1].modulate = Color(1, 1, 1, 0.45) if kind == "plane" else Color(1, 1, 1, 1)
	insp_color.color = Color.from_string(str(o.get("color", BlockoutData.DEFAULT_COLOR)), Color(BlockoutData.DEFAULT_COLOR))
	_syncing = false


func _rebuild_scene() -> void:
	if objects_root == null or not is_instance_valid(objects_root):
		return
	for c in objects_root.get_children():
		objects_root.remove_child(c)
		c.queue_free()
	for o in app.blockout3d.list_objects():
		if not bool(o.get("visible", true)):
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = app.blockout3d._make_mesh(str(o.get("kind", "box")))
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color.from_string(str(o.get("color", BlockoutData.DEFAULT_COLOR)), Color(BlockoutData.DEFAULT_COLOR))
		mat.roughness = 0.8
		mat.metallic = 0.0
		if str(o.get("id", "")) == selected_id:
			mat.emission_enabled = true
			mat.emission = Color(1.0, 0.82, 0.35)
			mat.emission_energy_multiplier = 0.35
		else:
			mat.emission_enabled = true
			mat.emission = mat.albedo_color
			mat.emission_energy_multiplier = 0.12
		mi.material_override = mat
		var p: Array = o.get("pos", [0, 0, 0])
		var r: Array = o.get("rot", [0, 0, 0])
		var s: Array = o.get("size", [1, 1, 1])
		mi.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
		mi.rotation_degrees = Vector3(float(r[0]), float(r[1]), float(r[2]))
		mi.scale = Vector3(float(s[0]), float(s[1]), float(s[2]))
		objects_root.add_child(mi)


func _apply_camera() -> void:
	if camera == null or not is_instance_valid(camera) or app == null or app.blockout3d == null:
		return
	var c: Dictionary = app.blockout3d.camera
	var yaw := deg_to_rad(float(c.get("yaw", 42.0)))
	var pitch := deg_to_rad(float(c.get("pitch", -26.0)))
	var dist := float(c.get("distance", 16.0))
	var t: Array = c.get("target", [0.0, 1.0, 0.0])
	var target := Vector3(float(t[0]), float(t[1]), float(t[2]))
	var dir := Vector3(cos(pitch) * sin(yaw), -sin(pitch), cos(pitch) * cos(yaw))
	camera.position = target + dir * dist
	camera.look_at(target, Vector3.UP)


# ---------------------------------------------------------------------------
# 工具栏操作
# ---------------------------------------------------------------------------

func _next_color() -> String:
	return str(PALETTE[app.blockout3d.objects.size() % PALETTE.size()])


func _default_size(kind: String) -> Array:
	if kind == "plane":
		return [6.0, 1.0, 6.0]
	if kind == "cylinder" or kind == "capsule":
		return [1.0, 2.0, 1.0]
	return [1.0, 1.0, 1.0]


func _on_add_pressed() -> void:
	var idx := maxi(0, kind_opt.selected)
	var kind := str(KIND_ORDER[idx])
	var size: Array = _default_size(kind)
	var n: int = app.blockout3d.objects.size()
	var spec := {
		"name": "%s %d" % [str(KIND_CN.get(kind, kind)), n + 1],
		"kind": kind,
		"pos": [float((n % 4) - 1.5) * 0.8, 0.0 if kind == "plane" else float(size[1]) * 0.5, float((n / 4) % 4) * -0.8],
		"rot": [0.0, 0.0, 0.0],
		"size": size,
		"color": _next_color()
	}
	var res: Dictionary = app.blockout3d.add_object(spec)
	if not bool(res.get("ok", false)):
		_set_status("添加失败：" + str(res.get("error", "")))
		return
	selected_id = str(res.get("id", ""))
	_reload_all()
	_set_status("已添加 %s（%s）" % [str(spec["name"]), selected_id])


func _on_duplicate_pressed() -> void:
	if selected_id == "":
		_set_status("先在列表或视图里选中对象")
		return
	var o: Dictionary = app.blockout3d.get_object(selected_id)
	if o.is_empty():
		return
	var spec := o.duplicate(true)
	spec.erase("id")
	spec["name"] = (str(o.get("name", "对象")) + " 副本").substr(0, 48)
	var p: Array = o.get("pos", [0, 0, 0])
	spec["pos"] = [float(p[0]) + 0.6, float(p[1]), float(p[2]) + 0.6]
	var res: Dictionary = app.blockout3d.add_object(spec)
	if bool(res.get("ok", false)):
		selected_id = str(res.get("id", ""))
		_reload_all()
		_set_status("已复制为 " + selected_id)
	else:
		_set_status("复制失败：" + str(res.get("error", "")))


func _on_delete_pressed() -> void:
	if selected_id == "":
		_set_status("先在列表或视图里选中要删除的对象")
		return
	if app.blockout3d.remove_object(selected_id):
		_set_status("已删除 " + selected_id)
		selected_id = ""
		_reload_all()
	else:
		_set_status("删除失败：找不到 " + selected_id)


func _on_clear_pressed() -> void:
	if app.blockout3d.objects.is_empty():
		return
	_clear_confirm.dialog_text = "将清空全部 %d 个白盒对象，且无法撤销。确定吗？" % app.blockout3d.objects.size()
	_clear_confirm.popup_centered()


func _do_clear_objects() -> void:
	var n: int = app.blockout3d.clear_objects()
	selected_id = ""
	_reload_all()
	_set_status("已清空 %d 个对象" % n)


func _set_drag_mode(mode: String) -> void:
	drag_mode = mode
	if orbit_btn != null and is_instance_valid(orbit_btn):
		if mode == "orbit":
			UIKit.set_tab_active(orbit_btn)
		else:
			UIKit.set_tab_inactive(orbit_btn)
	if move_btn != null and is_instance_valid(move_btn):
		if mode == "move":
			UIKit.set_tab_active(move_btn)
		else:
			UIKit.set_tab_inactive(move_btn)


func _on_export_pressed() -> void:
	if app.blockout3d.objects.is_empty():
		_set_status("白盒是空的：先添加对象再导出")
		return
	_export_dialog.popup_centered(Vector2(720, 480))


func _on_export_selected(abs_path: String) -> void:
	var res_path := abs_path
	if abs_path.begins_with(ProjectSettings.globalize_path("res://")):
		res_path = "res://" + abs_path.substr(ProjectSettings.globalize_path("res://").length())
	if not res_path.begins_with("res://"):
		_set_status("只能导出到项目目录内（res://）的 .tscn 文件")
		return
	if not res_path.ends_with(".tscn"):
		res_path += ".tscn"
	if FileAccess.file_exists(ProjectSettings.globalize_path(res_path)):
		_pending_export = res_path
		_overwrite_dialog.dialog_text = "场景已存在：\n%s\n\n覆盖后原文件会被替换（本回合快照里会保留旧版本）。" % res_path
		_overwrite_dialog.popup_centered()
		return
	_export_to(res_path)


func _do_pending_export() -> void:
	if _pending_export == "":
		return
	var p := _pending_export
	_pending_export = ""
	_export_to(p)


func _export_to(res_path: String) -> void:
	var res: Dictionary = app.blockout3d.export_scene(res_path)
	if not bool(res.get("ok", false)):
		_set_status("导出失败：" + str(res.get("error", "")))
		return
	_set_status("已导出 %d 个对象到 %s，可在文件系统里双击打开继续细化" % [int(res.get("nodes", 0)), res_path])
	app.notify_files_changed()


# ---------------------------------------------------------------------------
# 参数面板回调
# ---------------------------------------------------------------------------

func _on_inspector_name_changed(text: String) -> void:
	if _syncing or selected_id == "":
		return
	_apply_self_patch({"name": text.strip_edges().substr(0, 48)})


func _on_inspector_kind_changed(idx: int) -> void:
	if _syncing or selected_id == "":
		return
	if idx < 0 or idx >= KIND_ORDER.size():
		return
	var kind := str(KIND_ORDER[idx])
	_self_change = true
	app.blockout3d.update_object(selected_id, {"kind": kind})
	_self_change = false
	_sync_inspector()


func _on_inspector_vec_changed(field: String) -> void:
	if _syncing or selected_id == "":
		return
	var arr: Array = insp_pos
	if field == "rot":
		arr = insp_rot
	elif field == "size":
		arr = insp_size
	var vals: Array = [float((arr[0] as SpinBox).value), float((arr[1] as SpinBox).value), float((arr[2] as SpinBox).value)]
	_apply_self_patch({field: vals})


func _on_inspector_color_changed(col: Color) -> void:
	if _syncing or selected_id == "":
		return
	_apply_self_patch({"color": "#" + col.to_html(false)})


# ---------------------------------------------------------------------------
# 3D 视口交互：点选 / 旋转 / 移动 / 缩放
# ---------------------------------------------------------------------------

func _on_view_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_camera(-1.0)
			viewport_container.accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_camera(1.0)
			viewport_container.accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_press_view(mb.position, mb.button_index, false)
			else:
				_release_view()
			viewport_container.accept_event()
	elif event is InputEventMouseMotion:
		if _dragging and not _drag_is_touch:
			var mm := event as InputEventMouseMotion
			_drag_view(mm.position, mm.relative)
			viewport_container.accept_event()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touch_pts[st.index] = st.position
		else:
			_touch_pts.erase(st.index)
		if _touch_pts.size() >= 2:
			if _dragging:
				_release_view()
			_pinch_active = true
			var pts: Array = _touch_pts.values()
			_pinch_dist = (pts[0] as Vector2).distance_to(pts[1] as Vector2)
			_pinch_mid = ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5
		else:
			if _pinch_active:
				_pinch_active = false
				# 捏合后抬起一指时，让剩余手指直接接管单指操作，不必全部抬手重按
				if _touch_pts.size() == 1:
					var rem: Array = _touch_pts.values()
					_press_view(rem[0] as Vector2, MOUSE_BUTTON_LEFT, true)
			elif st.pressed:
				_press_view(st.position, MOUSE_BUTTON_LEFT, true)
			else:
				_release_view()
		viewport_container.accept_event()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if _touch_pts.has(sd.index):
			_touch_pts[sd.index] = sd.position
		if _pinch_active and _touch_pts.size() >= 2:
			var pts: Array = _touch_pts.values()
			var d: float = (pts[0] as Vector2).distance_to(pts[1] as Vector2)
			var mid: Vector2 = ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5
			if _pinch_dist > 1.0 and d > 1.0:
				var cam_d: Dictionary = app.blockout3d.camera
				var ratio: float = clampf(_pinch_dist / d, 0.5, 2.0)
				cam_d["distance"] = clampf(float(cam_d.get("distance", 16.0)) * ratio, 2.0, 120.0)
				_apply_camera()
			_pinch_dist = d
			# 双指平移中心：旋转镜头视角（移动模式下不动物体）
			if not _moving:
				var dm: Vector2 = mid - _pinch_mid
				var c: Dictionary = app.blockout3d.camera
				c["yaw"] = fposmod(float(c.get("yaw", 42.0)) - dm.x * 0.25, 360.0)
				c["pitch"] = clampf(float(c.get("pitch", -26.0)) - dm.y * 0.22, -85.0, 5.0)
				_apply_camera()
			_pinch_mid = mid
			viewport_container.accept_event()
		elif _dragging and _drag_is_touch:
			_drag_view(sd.position, sd.relative)
			viewport_container.accept_event()


func _press_view(pos: Vector2, button: int, is_touch: bool) -> void:
	_dragging = true
	_drag_button = button
	_drag_is_touch = is_touch
	_last_mouse = pos
	_moving = false
	if button == MOUSE_BUTTON_LEFT and drag_mode == "move" and selected_id != "":
		var o: Dictionary = app.blockout3d.get_object(selected_id)
		if not o.is_empty():
			var p: Array = o.get("pos", [0, 0, 0])
			_move_plane_y = float(p[1])
			_move_last_hit = _ray_to_plane(pos, _move_plane_y)
			_moving = true
		return
	if button == MOUSE_BUTTON_LEFT:
		var hit := _pick_object(pos)
		if hit != "":
			select_object(hit)


func _drag_view(pos: Vector2, rel: Vector2) -> void:
	var delta: Vector2 = pos - _last_mouse
	_last_mouse = pos
	if _moving:
		var hit := _ray_to_plane(pos, _move_plane_y)
		var move := Vector3(hit.x - _move_last_hit.x, 0.0, hit.z - _move_last_hit.z)
		_move_last_hit = hit
		if move.length_squared() > 0.0000001:
			_move_selected_by(move)
		return
	# 旋转视角：优先用事件相对位移（touch/鼠标都可用），保证连续
	var d: Vector2 = rel if rel != Vector2.ZERO else delta
	var c: Dictionary = app.blockout3d.camera
	c["yaw"] = fposmod(float(c.get("yaw", 42.0)) - d.x * 0.35, 360.0)
	c["pitch"] = clampf(float(c.get("pitch", -26.0)) - d.y * 0.3, -85.0, 5.0)
	_apply_camera()


func _release_view() -> void:
	_touch_pts.clear()
	_pinch_active = false
	if not _dragging:
		return
	_dragging = false
	_moving = false
	# 保存镜头 / 拖动结果（save_data 会发 changed，界面随之同步）
	app.blockout3d.save_data()


func _zoom_camera(dir: float, persist: bool = true) -> void:
	var c: Dictionary = app.blockout3d.camera
	c["distance"] = clampf(float(c.get("distance", 16.0)) + dir * 1.2, 2.0, 120.0)
	_apply_camera()
	if persist:
		app.blockout3d.save_data()


func _ray_to_plane(screen_pos: Vector2, plane_y: float) -> Vector3:
	if camera == null:
		return Vector3.ZERO
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return origin
	var t := (plane_y - origin.y) / dir.y
	if t < 0.0:
		return origin + dir * 0.0
	return origin + dir * t


func _move_selected_by(delta: Vector3) -> void:
	if selected_id == "":
		return
	for o in app.blockout3d.objects:
		if typeof(o) == TYPE_DICTIONARY and str(o.get("id", "")) == selected_id:
			var p: Array = o.get("pos", [0, 0, 0])
			var np := [clampf(float(p[0]) + delta.x, -500.0, 500.0), float(p[1]), clampf(float(p[2]) + delta.z, -500.0, 500.0)]
			o["pos"] = np
			break
	_rebuild_scene()
	_sync_inspector()
	_set_status("移动 %s 到 %s" % [selected_id, str(app.blockout3d.get_object(selected_id).get("pos", []))])


func _pick_object(pos: Vector2) -> String:
	if camera == null:
		return ""
	var origin := camera.project_ray_origin(pos)
	var dir := camera.project_ray_normal(pos)
	var best := ""
	var best_t := INF
	for o in app.blockout3d.list_objects():
		if not bool(o.get("visible", true)):
			continue
		var p: Array = o.get("pos", [0, 0, 0])
		var r: Array = o.get("rot", [0, 0, 0])
		var s: Array = o.get("size", [1, 1, 1])
		var basis := Basis.from_euler(Vector3(deg_to_rad(float(r[0])), deg_to_rad(float(r[1])), deg_to_rad(float(r[2]))))
		basis = basis.scaled(Vector3(float(s[0]), float(s[1]), float(s[2])))
		var xf := Transform3D(basis, Vector3(float(p[0]), float(p[1]), float(p[2])))
		var inv := xf.affine_inverse()
		var lo := inv * origin
		var ld := inv.basis * dir
		# 平面只做薄盒；球/胶囊仍用单位盒近似（略宽松，方便点中）
		var t := _ray_aabb(lo, ld, Vector3(-0.5, -0.5, -0.5), Vector3(0.5, 0.5, 0.5))
		if t >= 0.0 and t < best_t:
			if str(o.get("kind", "box")) == "sphere":
				# 球体：用解析球相交判断，避免方盒边角误选
				var sphere_t := _ray_sphere(lo, ld, 0.5)
				if sphere_t < 0.0:
					continue
				t = sphere_t
			elif str(o.get("kind", "box")) == "plane":
				# 平面：只在非常贴近平面时命中（薄盒）
				var plane_t := _ray_aabb(lo, ld, Vector3(-0.5, -0.02, -0.5), Vector3(0.5, 0.02, 0.5))
				if plane_t < 0.0:
					continue
				t = plane_t
			best_t = t
			best = str(o.get("id", ""))
	return best


func _ray_aabb(origin: Vector3, dir: Vector3, lo: Vector3, hi: Vector3) -> float:
	var tmin := 0.0
	var tmax := 1e9
	for i in range(3):
		var o: float = origin[i]
		var d: float = dir[i]
		var l: float = lo[i]
		var h: float = hi[i]
		if absf(d) < 0.000001:
			if o < l or o > h:
				return -1.0
		else:
			var t1 := (l - o) / d
			var t2 := (h - o) / d
			if t1 > t2:
				var tmp := t1
				t1 = t2
				t2 = tmp
			tmin = maxf(tmin, t1)
			tmax = minf(tmax, t2)
			if tmin > tmax:
				return -1.0
	return tmin if tmin >= 0.0 else -1.0


func _ray_sphere(origin: Vector3, dir: Vector3, radius: float) -> float:
	var a := dir.dot(dir)
	if a < 0.000001:
		return -1.0
	var b := 2.0 * origin.dot(dir)
	var c := origin.dot(origin) - radius * radius
	var disc := b * b - 4.0 * a * c
	if disc < 0.0:
		return -1.0
	var sq := sqrt(disc)
	var t1 := (-b - sq) / (2.0 * a)
	var t2 := (-b + sq) / (2.0 * a)
	if t1 >= 0.0:
		return t1
	if t2 >= 0.0:
		return t2
	return -1.0

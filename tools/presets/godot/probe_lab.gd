extends SceneTree
## 开发页回归：箭头连线（点 A → 点 B 成边）与上边栏固定编辑工具条。

const UIKIT_PATH := "res://addons/tablet_forge_core/ui/ui_kit.gd"
const APP_PATH := "res://addons/tablet_forge_core/core/app.gd"
const LAB_VIEW_PATH := "res://addons/tablet_forge_lab/lab_view.gd"

var _failed: int = 0


func _chk(ok: bool, label: String, extra: String = "") -> void:
	if ok:
		print("[lab] OK ", label, (" | " + extra) if extra != "" else "")
	else:
		_failed += 1
		print("[lab] FAIL ", label, (" | " + extra) if extra != "" else "")


func _click(flow, pos: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = pos
	flow.call("_gui_input", press)
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	rel.position = pos
	flow.call("_gui_input", rel)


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

	var v: Control = load(LAB_VIEW_PATH).new()
	ui_root.add_child(v)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	v.build(app)
	await process_frame

	# ---- 1. 编辑工具栏在页面上边栏（body 直属，不在画布 wrap 内） ----
	var wrap: Control = v._tab_panels.get("default")
	var tb: Control = v._edit_toolbar
	_chk(tb != null and is_instance_valid(tb), "上边栏工具条已创建")
	_chk(tb.get_parent() != wrap, "工具条在页面顶层而非画布浮层")
	_chk(tb.visible, "工具条默认可见（不靠点「编辑」展开）")
	_chk(tb.get_global_rect().end.y <= v._flow_default.get_global_rect().position.y + 1.0,
		"工具条位于画布上方，不遮挡节点", "tb.y=%d flow.y=%d" % [int(tb.get_global_rect().end.y), int(v._flow_default.get_global_rect().position.y)])
	v._on_rail_pressed("edit")
	await process_frame
	_chk(tb.visible, "点「修改」后工具条保持显示")

	# ---- 2. 箭头连线：点 A → 点 B 生成边 ----
	v.nodes = [
		{"id": "n1", "x": 10.0, "y": 20.0, "w": 190.0, "title": "A", "sub": ""},
		{"id": "n2", "x": 55.0, "y": 20.0, "w": 190.0, "title": "B", "sub": ""},
	]
	v.edges = []
	v._with_form = true
	v._edit_tool = "arrow"
	v._link_from = ""
	v._refresh_all()
	await process_frame
	var flow = v._flow_default
	_chk(flow.size.x > 100.0 and flow.size.y > 100.0, "画布有实际尺寸", "%s" % str(flow.size))
	var r1: Rect2 = flow.call("_node_rect", v.nodes[0])
	var r2: Rect2 = flow.call("_node_rect", v.nodes[1])
	var c1: Vector2 = r1.position + Vector2(20, 12)
	var c2: Vector2 = r2.position + Vector2(20, 12)
	_click(flow, c1)
	await process_frame
	_chk(v._link_from == "n1", "点第一个节点记为连线起点", "link_from=%s" % v._link_from)
	_chk(str(flow._link_from) == "n1", "画布内部连线起点未被刷新覆盖", "flow.link_from=%s" % str(flow._link_from))
	var edges_before: int = v.edges.size()
	_click(flow, c2)
	await process_frame
	_chk(v.edges.size() == edges_before + 1, "点第二个节点生成箭头", "edges=%s" % str(v.edges))
	_chk(v.edges.size() > 0 and str(v.edges[0][0]) == "n1" and str(v.edges[0][1]) == "n2", "箭头方向为 A→B", "edge=%s" % str(v.edges[0] if v.edges.size() > 0 else []))
	_chk(v._link_from == "" and str(flow._link_from) == "", "连线后起点清空")

	# ---- 3. 再点同一对节点不会重复成边；拖动仍可移动节点 ----
	_click(flow, c1)
	await process_frame
	_click(flow, c2)
	await process_frame
	_chk(v.edges.size() == edges_before + 1, "重复连同一对节点不新增重复边", "edges=%d" % v.edges.size())

	# 拖动 A
	var drag_press := InputEventMouseButton.new()
	drag_press.button_index = MOUSE_BUTTON_LEFT
	drag_press.pressed = true
	drag_press.position = c1
	flow.call("_gui_input", drag_press)
	var mm := InputEventMouseMotion.new()
	mm.position = c1 + Vector2(40, 30)
	flow.call("_gui_input", mm)
	var drag_rel := InputEventMouseButton.new()
	drag_rel.button_index = MOUSE_BUTTON_LEFT
	drag_rel.pressed = false
	drag_rel.position = c1 + Vector2(40, 30)
	flow.call("_gui_input", drag_rel)
	await process_frame
	_chk(float(v.nodes[0].get("x", 10.0)) > 10.0 or float(v.nodes[0].get("y", 20.0)) > 20.0,
		"按住拖动仍可移动节点", "pos=(%.1f,%.1f)" % [float(v.nodes[0].get("x", 0.0)), float(v.nodes[0].get("y", 0.0))])

	print("[lab] ALL DONE failed=%d" % _failed)
	quit()

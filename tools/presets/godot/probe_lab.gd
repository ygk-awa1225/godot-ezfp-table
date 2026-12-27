extends SceneTree
## 开发页回归：箭头连线（点 A → 点 B 成边）与上边栏固定编辑工具条。

const UIKIT_PATH := "res://addons/tablet_forge_core/ui/ui_kit.gd"
const UIKit := preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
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
	# 无头模式下根窗口固定 64×64，这里给测试根固定 1280×800 设计视口，
	# 让布局断言与真机 1280×800 下一致（不能被 64×64 小窗挤出屏幕）。
	var ui_root := Control.new()
	ui_root.position = Vector2.ZERO
	ui_root.size = Vector2(1280, 800)
	get_root().add_child(ui_root)
	(load(UIKIT_PATH) as Object).apply_tree(ui_root)
	ui_root.size = Vector2(1280, 800)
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

	# ---- 1. 编辑工具条已搬进右侧 LabRail 边栏：常驻右侧，画布让出边栏宽度 ----
	var wrap: Control = v._tab_panels.get("default")
	var tb: Control = v._edit_toolbar
	_chk(tb != null and is_instance_valid(tb), "编辑工具条已创建")
	_chk(tb == v._rail_panel and tb.get_parent() == wrap, "编辑工具条在右侧 LabRail 边栏内")
	_chk(tb.visible, "工具条默认可见（不靠点「编辑」展开）")
	_chk(v._flow_default.get_global_rect().end.x <= tb.get_global_rect().position.x + 1.0,
		"画布让出右侧边栏，不与工具条重叠", "flow.right=%d rail.x=%d" % [int(v._flow_default.get_global_rect().end.x), int(tb.get_global_rect().position.x)])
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

	# ---- 4. 「新建条目」工具下也能量指点移动（不需要先切箭头） ----
	v.nodes = [
		{"id": "n1", "x": 10.0, "y": 20.0, "w": 190.0, "title": "A", "sub": ""},
	]
	v.edges = []
	v._edit_tool = "create"
	v._link_from = ""
	v._refresh_all()
	await process_frame
	var flow2 = v._flow_default
	var pA: Vector2 = flow2.call("_node_rect", v.nodes[0]).position + Vector2(24, 14)
	var dv1 := InputEventMouseButton.new()
	dv1.button_index = MOUSE_BUTTON_LEFT
	dv1.pressed = true
	dv1.position = pA
	flow2.call("_gui_input", dv1)
	var dm := InputEventMouseMotion.new()
	dm.position = pA + Vector2(56, 42)
	flow2.call("_gui_input", dm)
	var dv2 := InputEventMouseButton.new()
	dv2.button_index = MOUSE_BUTTON_LEFT
	dv2.pressed = false
	dv2.position = pA + Vector2(56, 42)
	flow2.call("_gui_input", dv2)
	await process_frame
	_chk(float(v.nodes[0].get("x", 10.0)) > 11.0 or float(v.nodes[0].get("y", 20.0)) > 21.0,
		"单指按住即可移动（不用先切箭头工具）", "pos=(%.1f,%.1f)" % [float(v.nodes[0].get("x", 0.0)), float(v.nodes[0].get("y", 0.0))])

	# ---- 5. 长按节点 = 就地弹删除确认 ----
	var longs := []
	flow2.node_long_pressed.connect(func(nid: String): longs.append(nid))
	flow2.set("_pressed", true)
	flow2.set("_pressed_id", str(v.nodes[0].get("id", "")))
	flow2.set("_drag_active", false)
	flow2.set("_hold_done", false)
	flow2.set("_pressed_secs", 0.9)
	flow2._process(0.02)
	await process_frame
	_chk(longs.size() == 1, "长按发出 node_long_pressed", "%s" % str(longs))
	v._on_flow_node_long_pressed(str(v.nodes[0].get("id", "")))
	await process_frame
	_chk(v._confirm_panel != null and v._confirm_panel.visible, "长按后就地弹出删除确认条")
	var nrect: Rect2 = flow2.call("_node_rect", v.nodes[0])
	var prect: Rect2 = v._confirm_panel.get_global_rect()
	_chk(absf(prect.position.y - nrect.end.y) < 140.0 * UIKit.ui_scale or prect.position.y < nrect.position.y + 4.0,
		"确认条贴着被编辑的节点，不在页面别处", "panel.y=%d node.bottom=%d" % [int(prect.position.y), int(nrect.end.y)])
	var before_cnt: int = v.nodes.size()
	for btn in v._confirm_panel.find_children("*", "Button", true, false):
		if str((btn as Button).text) == "删除":
			(btn as Button).emit_signal("pressed")
			break
	await process_frame
	_chk(v.nodes.size() == before_cnt - 1, "确认后条目被删除", "%d → %d" % [before_cnt, v.nodes.size()])
	_chk(not v._confirm_panel.visible, "删除后确认条自动收起")

	# ---- 6. 点节点后操作条贴在节点旁（不是钉在页面顶部） ----
	v.nodes = [{"id": "n9", "x": 46.0, "y": 40.0, "w": 190.0, "title": "C", "sub": ""}]
	v._edit_tool = "arrow"
	v._refresh_all()
	await process_frame
	v._show_node_input("n9")
	await process_frame
	var n9r: Rect2 = v._flow_default.call("_node_rect", v.nodes[0])
	var ip: Rect2 = v._node_input_panel.get_global_rect()
	_chk(ip.position.y > n9r.position.y - 200.0 * UIKit.ui_scale and absf(ip.position.x - n9r.position.x) < 220.0 * UIKit.ui_scale,
		"操作条出现在被点节点旁边", "panel=(%d,%d) node=(%d,%d)" % [int(ip.position.x), int(ip.position.y), int(n9r.position.x), int(n9r.position.y)])

	print("[lab] ALL DONE failed=%d" % _failed)
	quit()

extends SceneTree
## 像素画板触控回归：绘制时不得平移/缩放画布，长按取色与双指手势仍可用。

const UIKIT_PATH := "res://addons/tablet_forge_core/ui/ui_kit.gd"
const PIXEL_CANVAS := preload("res://addons/tablet_forge_art/ui/pixel_canvas.gd")

var _failed: int = 0


func _chk(ok: bool, label: String, extra: String = "") -> void:
	if ok:
		print("[touch] OK ", label, (" | " + extra) if extra != "" else "")
	else:
		_failed += 1
		print("[touch] FAIL ", label, (" | " + extra) if extra != "" else "")


func _touch(c, index: int, pos: Vector2, pressed: bool) -> void:
	var st := InputEventScreenTouch.new()
	st.index = index
	st.position = pos
	st.pressed = pressed
	c.call("_gui_input", st)


func _drag(c, index: int, pos: Vector2) -> void:
	var sd := InputEventScreenDrag.new()
	sd.index = index
	sd.position = pos
	c.call("_gui_input", sd)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var ui_root := Control.new()
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_root().add_child(ui_root)
	(load(UIKIT_PATH) as Object).apply_tree(ui_root)

	var c = PIXEL_CANVAS.new(64, 64)
	c.size = Vector2(400, 400)
	ui_root.add_child(c)
	await process_frame

	# ---- 1. 单指铅笔绘制：拖过 12px 阈值后仍应继续画，而不是平移画布 ----
	c.zoom_to_fit()
	c.tool = "pen"
	c.color = Color("#ff0000")
	var undo_before: int = c.undo_stack.size()
	_touch(c, 0, Vector2(200, 200), true)
	_drag(c, 0, Vector2(240, 210))
	_drag(c, 0, Vector2(270, 230))
	_touch(c, 0, Vector2(270, 230), false)
	_chk(c.view_pan == Vector2.ZERO and c.view_zoom == 0.0,
		"单指绘制不移动/缩放画布", "pan=%s zoom=%s" % [str(c.view_pan), str(c.view_zoom)])
	_chk(c.undo_stack.size() > undo_before, "单指拖动产生绘制笔画")
	_chk(c.image.get_pixel(32, 32).a > 0.0 and c.image.get_pixel(43, 37).a > 0.0,
		"落笔起点与拖动终点都已画上像素")
	_chk(not c._touch_pan_mode and not c._touch_hold_done and c._touch_points.is_empty(),
		"单指绘制结束后触控状态干净")

	# ---- 2. 长按取色后单指拖动：仍可平移画布 ----
	c.zoom_to_fit()
	c.tool = "pen"
	while Time.get_ticks_msec() < 600:
		await process_frame
	_touch(c, 0, Vector2(200, 200), true)
	c._touch_start_ms = 1  # 模拟已按住超过 450ms
	c.call("_process", 0.016)
	_chk(c._touch_pan_mode, "长按取色后进入单指平移模式")
	_drag(c, 0, Vector2(260, 240))
	_chk(c.view_pan != Vector2.ZERO, "取色后拖动可平移画布", "pan=%s" % str(c.view_pan))
	_touch(c, 0, Vector2(260, 240), false)
	_chk(not c._touch_pan_mode, "抬起后退出单指平移模式")

	# ---- 3. 双指缩放/平移仍可用 ----
	c.zoom_to_fit()
	_touch(c, 0, Vector2(150, 150), true)
	_touch(c, 1, Vector2(250, 250), true)
	_drag(c, 0, Vector2(130, 130))
	_drag(c, 1, Vector2(270, 270))
	_chk(c.view_zoom > 0.0, "双指捏合触发缩放", "zoom=%s" % str(c.view_zoom))
	_touch(c, 0, Vector2(130, 130), false)
	_touch(c, 1, Vector2(270, 270), false)
	_chk(not c._touch_pan_mode, "双指抬起后清除平移模式")

	# ---- 4. 抓手工具单指平移仍可用 ----
	c.zoom_to_fit()
	c.tool = "hand"
	_touch(c, 0, Vector2(200, 200), true)
	_drag(c, 0, Vector2(240, 220))
	_chk(c.view_pan != Vector2.ZERO, "抓手工具单指拖动可平移画布", "pan=%s" % str(c.view_pan))
	_touch(c, 0, Vector2(240, 220), false)

	print("[touch] ALL DONE fails=", _failed)
	quit()

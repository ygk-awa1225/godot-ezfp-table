extends SceneTree
## 配乐回归：两条卷帘滑块尺寸触控友好、可拖动生效，音域文字变化不挤动工具条。

const UIKIT_PATH := "res://addons/tablet_forge_core/ui/ui_kit.gd"
const APP_PATH := "res://addons/tablet_forge_core/core/app.gd"
const MUSIC_VIEW_PATH := "res://addons/tablet_forge_music/ui/music_view.gd"

var _failed: int = 0


func _chk(ok: bool, label: String, extra: String = "") -> void:
	if ok:
		print("[music] OK ", label, (" | " + extra) if extra != "" else "")
	else:
		_failed += 1
		print("[music] FAIL ", label, (" | " + extra) if extra != "" else "")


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

	var v: Control = load(MUSIC_VIEW_PATH).new()
	ui_root.add_child(v)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	v.build(app)
	await process_frame
	await process_frame

	var hbar: HScrollBar = v.roll_hbar
	var vbar: VScrollBar = v.pitch_vbar
	_chk(hbar != null and hbar.size.y >= 28.0, "底部时间滑块高度足够触控", "h=%.0f" % (hbar.size.y if hbar != null else 0.0))
	_chk(vbar != null and (vbar.size.x >= 28.0 or not vbar.visible), "右侧音域滑块宽度足够触控", "w=%.0f visible=%s" % [(vbar.size.x if vbar != null else 0.0), str(vbar.visible if vbar != null else false)])

	# 拖动时间滑块 → 卷帘横向滚动
	var view_before: float = v.piano_roll.view_px
	if hbar != null and hbar.max_value > hbar.page:
		hbar.value = lerpf(hbar.min_value, hbar.max_value - hbar.page, 0.5)
		await process_frame
		_chk(absf(v.piano_roll.view_px - view_before) > 0.5, "拖时间滑块可横向滚动卷帘",
			"view %.1f→%.1f" % [view_before, v.piano_roll.view_px])
	else:
		_chk(false, "时间滑块可拖动", "max=%.1f page=%.1f" % [(hbar.max_value if hbar != null else 0.0), (hbar.page if hbar != null else 0.0)])

	# 拖动音域滑块 → 音域窗口移动且不挤压工具条
	if vbar != null and vbar.visible:
		var low_before: int = v.piano_roll.range_low
		var lbl_before: float = v.pitch_lbl.size.x
		var btn_before: float = v.vel_toggle_btn.position.x
		vbar.value = vbar.value + 12.0
		await process_frame
		_chk(v.piano_roll.range_low != low_before, "拖音域滑块可移动卷帘音域窗口",
			"low %d→%d" % [low_before, v.piano_roll.range_low])
		_chk(v.pitch_lbl.clip_text, "音域文字已裁剪锁定宽度")
		_chk(absf(v.pitch_lbl.size.x - lbl_before) < 0.5, "音域文字变化时自身宽度不变",
			"%.0f→%.0f" % [lbl_before, v.pitch_lbl.size.x])
		_chk(absf(v.vel_toggle_btn.position.x - btn_before) < 0.5, "音域文字变化不挤动同行按钮",
			"x %.0f→%.0f" % [btn_before, v.vel_toggle_btn.position.x])
	else:
		print("[music] SKIP 音域滑块当前隐藏（鼓轨或未定位）")

	print("[music] ALL DONE failed=%d" % _failed)
	quit()

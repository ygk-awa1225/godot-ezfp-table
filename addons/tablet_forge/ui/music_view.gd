# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 顶栏「配乐」主屏幕：芯片音序器工作台（独立原创实现）。
## 多轨（最多 8 轨）步进音序：每轨独立乐器（13 种含采样器）/和弦类型/混音/效果链；Pattern 库与 Playlist 歌曲编排；
## 16/32/64/128 步（最长 8 小节）、BPM、摇摆、主音量；25 键两八度钢琴卷帘 + 鼓组 8 件；
## 点击加音符、拖动移位、拖右缘改时值、右键删除、播放头跟随、力度/时值/移调、小节复制粘贴清空、鼓点填充；
## 撤销/重做、空格播放、Ctrl+Z/Y、试听单音、导出 44.1k 立体声 WAV 与标准 MIDI。与 AI 共用同一份 pattern。

const UIKit = preload("res://addons/tablet_forge/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge/core/util.gd")
const MusicStudio = preload("res://addons/tablet_forge/core/music_studio.gd")
const PianoRoll = preload("res://addons/tablet_forge/ui/piano_roll.gd")
const StereoMeter = preload("res://addons/tablet_forge/ui/stereo_meter.gd")
const WaveformView = preload("res://addons/tablet_forge/ui/waveform_view.gd")
const WavePreview = preload("res://addons/tablet_forge/ui/wave_preview.gd")
const ArrangeView = preload("res://addons/tablet_forge/ui/arrange_view.gd")
const DrumPad = preload("res://addons/tablet_forge/ui/drum_pad.gd")

signal notify(text: String)
signal fullscreen_requested(on: bool)

const TRACK_COLORS := [Color("#9BE8CF"), Color("#9CC2FF"), Color("#D7B8FF"), Color("#FFCF7A"), Color("#FF9FB2"), Color("#8FE3C0"), Color("#7FD0FF"), Color("#E8C27A")]
const INST_OPTS := [["pluck", "拨弦 pluck"], ["bass", "贝斯 bass"], ["pad", "柔和 pad"], ["sine", "正弦 sine"], ["triangle", "三角 tri"], ["square", "方波 square"], ["saw", "锯齿 saw"], ["pulse25", "脉冲25% pulse"], ["pulse12", "脉冲12% pulse"], ["bell", "钟琴 bell"], ["organ", "风琴 organ"], ["drumkit", "鼓组 drums"], ["sampler", "采样器 sampler"]]
const FX_OPTS := [["reverb", "混响", "混响空间感（循环尾音回卷）"], ["drive", "失真", "软削波过载，给 8bit 音色加颗粒"], ["crush", "降位", "位深与采样率降级，8bit 脏化"], ["chorus", "合唱", "调制延迟加厚音色"], ["comp", "压缩", "动态压缩并提升响度"], ["hp", "高通", "切掉低频，让混音更干净"]]
const MFX_OPTS := [["reverb", "主混响", "整首混响（母带级）"], ["drive", "主失真", "整首过载"], ["crush", "主降位", "整首降位（lo-fi / 8bit 母带）"], ["comp", "主压缩", "整首动态压缩"]]
const CHORD_OPTS := [["off", "单音"], ["major", "大三和弦"], ["minor", "小三和弦"], ["maj7", "大七和弦"], ["min7", "小七和弦"], ["sus4", "挂四和弦"], ["power", "五度强力和弦"], ["octave", "八度叠加"]]
const CHIP_INST_OPTS := [["square", "方波 square"], ["pulse25", "脉冲25% pulse"], ["pulse12", "脉冲12% pulse"], ["triangle", "三角 tri"], ["saw", "锯齿 saw"], ["drumkit", "鼓组 drums"]]
const DRAWER_TABS := [["track", "轨道"], ["mix", "混音"], ["fx", "效果"], ["bar", "小节"], ["export", "导出"]]
const CHIP_FX_KEYS := ["drive", "crush", "hp"]
const CHIP_MFX_KEYS := ["drive", "crush"]
const CHIP_MIX_HIDDEN := ["echo", "tone"]
const LEN_OPTS := [1, 2, 3, 4, 6, 8]
const BAR_STEPS := 16
const HIST_MAX := 40

var app
var playing: bool = false
var player: AudioStreamPlayer
var audition_player: AudioStreamPlayer
var play_btn: Button
var bpm_spin: SpinBox
var swing_spin: SpinBox
var step16_btn: Button
var step32_btn: Button
var step64_btn: Button
var step128_btn: Button
var track_tabs_scroll: ScrollContainer
var track_tabs: VBoxContainer
## 「音色」栏目（取代原来的下拉菜单）：平铺网格 + 波形预览 + 音调 / 占空比
var inst_btn: Button
var inst_grid: HFlowContainer
var inst_buttons: Dictionary = {}
var inst_cur_lbl: Label
var wave_preview
var tune_slider: HSlider
var tune_label: Label
var duty_slider: HSlider
var duty_label: Label
var duty_grp: Control
var duty_reset_btn: Button
## 和弦类型 chip 行（取代下拉）
var chord_flow: HFlowContainer
var chord_chips: Dictionary = {}
## Pattern / 小节 chip 行（取代下拉）
var patterns_row: HBoxContainer
var _pat_buttons: Array = []
var bars_row: HBoxContainer
var _bar_buttons: Array = []
var sample_root_label: Label
## 时值按钮（新音符长度 / 给选中音符套用）
var len_buttons: Dictionary = {}
var len_row_hint: Label
var _pending_inst: String = ""
var _inst_confirm_dialog: ConfirmationDialog
var vol_slider: HSlider
var vol_label: Label
var mute_btn: Button
var solo_btn: Button
var pan_slider: HSlider
var pan_label: Label
## 混音页与左侧机架里的同步声像控件（和轨道页的 pan_slider 指向同一份轨道 pan）
var pan_mix_slider: HSlider
var pan_mix_label: Label
var rack_pan_slider: HSlider
var rack_pan_label: Label
var echo_slider: HSlider
var echo_label: Label
var tone_slider: HSlider
var tone_label: Label
var master_slider: HSlider
var master_label: Label
var mode_pat_btn: Button
var mode_song_btn: Button
var playlist_scroll: ScrollContainer
var playlist_row: HBoxContainer
var playlist_info: Label
var fx_sliders: Dictionary = {}
var fx_labels: Dictionary = {}
var mfx_sliders: Dictionary = {}
var mfx_labels: Dictionary = {}
var sampler_row: HFlowContainer
var sample_edit: LineEdit
var sample_loop_check: CheckBox
var sample_dialog: FileDialog
var midi_dialog: FileDialog
var bar_copy_btn: Button
var bar_paste_btn: Button
var bar_clear_btn: Button
var bar_fill_btn: Button
var vel_spin: SpinBox
var undo_btn: Button
var redo_btn: Button
var piano_roll
var grid_scroll: ScrollContainer
var export_edit: LineEdit
var status_lbl: Label
var confirm_dialog: ConfirmationDialog
var trim_dialog: ConfirmationDialog
var _current_track: int = 0
var _sel_step: int = -1
var _new_len: int = 2
var _new_vel: int = 100
var _building: bool = false
var _hist: Array = []
var _fut: Array = []
var _vol_before = null
var _play_timer: Timer
var _play_t0: int = 0
var _loop_dur: float = 1.0
var _pending_trim_steps: int = 0
var _active_bar: int = 0
var _bar_clip: Dictionary = {}
var _mix_before = null
var _play_slot: int = 0
var _play_song_mode: bool = false
var _play_total_steps: int = 16
var _play_steps_per_pat: int = 16
var _stream_cache_key: String = ""
var _stream_cache: AudioStreamWAV = null
var _layout_sig: String = ""
var _step_ui_state: int = -1
var _mode_ui_state: String = ""
var _tab_buttons: Array = []
var _tab_active_idx: int = -1
var _tab_sig: String = ""
var _pl_buttons: Array = []
var _pl_active_idx: int = -1
var _pl_sig: String = ""
var _pat_sig: String = ""
var _save_dirty: bool = false
var _save_timer: Timer
var drawer: PanelContainer
var drawer_sections: Dictionary = {}
var drawer_tab_btns: Dictionary = {}
var _drawer_active: String = ""
var mode_lbl: Label
var meter
var waveform
var vel_toggle_btn: Button
var fs_btn: Button
var is_fullscreen: bool = false
var new_btn: Button
var new_dialog: AcceptDialog
var import_midi_btn: Button
var fx_groups: Dictionary = {}
var mfx_groups: Dictionary = {}
var mfx_title: Label
var mix_groups: Dictionary = {}
var _mode_ui_applied: String = ""
var _render_threads: Array = []
var _render_gen: int = 0
var _rendering: bool = false
var _render_want_play: bool = false
var _preview_timer: Timer
var _wave_cache: PackedFloat32Array = PackedFloat32Array()
var _wave_r_cache: PackedFloat32Array = PackedFloat32Array()
var _wave_total: int = 16
var _wave_key: String = ""
var _peaks_cache: PackedFloat32Array = PackedFloat32Array()
var _play_peaks: PackedFloat32Array = PackedFloat32Array()
var _play_sub: int = 4
# ---- v2：当前打开（main = 编排 / 某个调 = 卷帘）----
var open_btn: MenuButton
var open_btn_popup: PopupMenu
## true = 当前打开 main（编排整首）；false = 打开某个调（卷帘画音符）
var _open_main: bool = true
var _arrange_sel_clip: int = -1
var _arrange_sel_src: int = 0
var _arrange_play_step: int = -1
var rack: PanelContainer
var arrange_panel: VBoxContainer
var arrange_scroll: ScrollContainer
var arrange_view
var arr_sel_lbl: Label
var clip_plus_btn: Button
var clip_minus_btn: Button
var clip_del_btn: Button
var arr_new_btn: Button
var roll_panel: VBoxContainer
var roll_title_lbl: Label
var roll_back_btn: Button
var step_len_dec: Button
var step_len_inc: Button
var step_len_lbl: Label
var step_len_hint: Label
var del_note_top_btn: Button
var _step_len_applied: int = -1
# ---- v2：底部常驻面板（速度 + 音色/左右 + 波形列表 + 预览/波比）----
var bottom_panel: PanelContainer
var _bottom_mode: String = "inst"
var inst_mode_box: VBoxContainer
var pan_mode_box: VBoxContainer
var bottom_inst_btn: Button
var bottom_pan_btn: Button
var big_pan_slider: HSlider
var big_pan_lbl: Label
var bpm_dec_btn: Button
var bpm_inc_btn: Button
var bpm_lbl: Label
var swing_dec_btn: Button
var swing_inc_btn: Button
var swing_lbl: Label
var save_btn: Button
var export_btn: Button
var import_btn: Button
# ---- v2：页面最下面的鼓分区 ----
var drum_panel: PanelContainer
var drum_pad
var drum_title_lbl: Label


func build(p_app) -> void:
	app = p_app
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	set_process(false)

	# ---------------- 顶部走带行（v2）：播放 / 当前打开 main▾ / 导入 · 新建 · 保存 · 导出 / 全屏 ----------------
	var top := UIKit.flow(6, 4)
	top.add_child(UIKit.label("配乐", 16, UIKit.TEXT))
	mode_lbl = UIKit.label("标准", 11, UIKit.MUTED)
	mode_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(mode_lbl)
	play_btn = UIKit.button("播放", "primary")
	play_btn.custom_minimum_size = Vector2(78, 36)
	play_btn.tooltip_text = "播放 / 停止循环（空格）：main 播整首编排；打开某个调时只循环这个调"
	play_btn.pressed.connect(_toggle_play)
	top.add_child(play_btn)
	open_btn = MenuButton.new()
	open_btn.text = "main ▾"
	open_btn.custom_minimum_size = Vector2(110, 36)
	open_btn.tooltip_text = "当前打开：main = 编排整首（把下面的调拖进 Main）；调 1 / 调 2 = 上面变成该调的卷帘，画它自己的音符"
	open_btn_popup = open_btn.get_popup()
	open_btn_popup.id_pressed.connect(_on_open_menu_selected)
	open_btn.about_to_popup.connect(_rebuild_open_menu)
	top.add_child(open_btn)
	import_btn = UIKit.button("导入", "secondary", true)
	import_btn.tooltip_text = "导入 MIDI 文件（替换当前工程，可撤销）"
	import_btn.pressed.connect(func():
		if midi_dialog != null:
			midi_dialog.popup_centered_ratio(0.6))
	top.add_child(import_btn)
	import_midi_btn = import_btn
	new_btn = UIKit.button("新建", "secondary", true)
	new_btn.tooltip_text = "新建工程：标准 或 8bit 简化"
	new_btn.pressed.connect(func(): new_dialog.popup_centered())
	top.add_child(new_btn)
	save_btn = UIKit.button("保存", "secondary", true)
	save_btn.tooltip_text = "立即把当前配乐工程保存到 .tablet_forge/music.json"
	save_btn.pressed.connect(_on_save_pressed)
	top.add_child(save_btn)
	export_btn = UIKit.button("导出", "secondary", true)
	export_btn.tooltip_text = "main：按 Main 的 clip 编排导出整首；当前打开某个调：只导出这个调（WAV / MIDI 在下方「导出」里选）"
	export_btn.pressed.connect(_on_export)
	top.add_child(export_btn)
	fs_btn = UIKit.button("全屏", "secondary", true)
	fs_btn.custom_minimum_size = Vector2(52, 34)
	fs_btn.tooltip_text = "全屏配乐工作台（盖住编辑器两侧面板）；再点或按 Esc 退出"
	fs_btn.pressed.connect(func(): fullscreen_requested.emit(not is_fullscreen))
	top.add_child(fs_btn)
	var sp1 := Control.new()
	sp1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp1)
	meter = StereoMeter.new()
	meter.tooltip_text = "左右声道输出电平（播放时实时跳动）"
	top.add_child(meter)
	undo_btn = UIKit.button("撤销", "secondary", true)
	undo_btn.tooltip_text = "撤销配乐编辑"
	undo_btn.pressed.connect(_on_undo)
	top.add_child(undo_btn)
	redo_btn = UIKit.button("重做", "secondary", true)
	redo_btn.tooltip_text = "重做配乐编辑"
	redo_btn.pressed.connect(_on_redo)
	top.add_child(redo_btn)
	add_child(top)
	add_child(UIKit.hline())

	# 速度 / 摇摆 / 步数 的旧 SpinBox 不再放进顶栏（速度在底部面板有 ± 按钮）：
	# 仍保留对象并连信号，供工具 / 旧脚本读写（不进场景树，不占版面）。
	bpm_spin = UIKit.spin_box(40, 240, 1, 108)
	bpm_spin.value_changed.connect(_on_bpm_changed)
	swing_spin = UIKit.spin_box(0, 60, 1, 0)
	swing_spin.value_changed.connect(_on_swing_changed)

	# ---------------- 波形条：整段音频镜像波形（8bit 模式琥珀色），播放时走播放头 ----------------
	waveform = WaveformView.new()
	waveform.custom_minimum_size = Vector2(0, 52)
	waveform.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(waveform)

	# ---------------- 主体：左侧轨道机架 + 右侧钢琴卷帘 ----------------
	var body := UIKit.hbox(8)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(body)

	rack = UIKit.panel(UIKit.CARD, 10, UIKit.BORDER, 1, Vector4(6, 6, 6, 6))
	rack.custom_minimum_size = Vector2(172, 0)
	rack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(rack)
	var rack_v := UIKit.vbox(5)
	rack.add_child(rack_v)
	var rack_head := UIKit.hbox(4)
	rack_head.add_child(UIKit.label("轨道", 12, UIKit.MUTED))
	rack_v.add_child(rack_head)
	track_tabs_scroll = ScrollContainer.new()
	track_tabs_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	track_tabs_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	track_tabs_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	track_tabs_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	track_tabs = UIKit.vbox(4)
	track_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	track_tabs_scroll.add_child(track_tabs)
	rack_v.add_child(track_tabs_scroll)
	# 机架底部的声像（左右声道）快速调节：固定在轨道列表下方，不用打开抽屉就能调当前轨道的 L/R
	var rack_pan := UIKit.vbox(3)
	var rp_head := UIKit.hbox(4)
	rp_head.add_child(UIKit.label("声像 L/R", 11, UIKit.MUTED))
	var rp_sp := Control.new()
	rp_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rp_head.add_child(rp_sp)
	rack_pan_label = UIKit.label("居中", 11, UIKit.ACCENT)
	rp_head.add_child(rack_pan_label)
	rack_pan.add_child(rp_head)
	rack_pan_slider = HSlider.new()
	rack_pan_slider.min_value = -100
	rack_pan_slider.max_value = 100
	rack_pan_slider.step = 1
	rack_pan_slider.value = 0
	rack_pan_slider.custom_minimum_size = Vector2(80, 28)
	rack_pan_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rack_pan_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rack_pan_slider.tooltip_text = "当前轨道的左右声像：-100 全左 / 0 居中 / +100 全右（只改这一轨）"
	rack_pan_slider.value_changed.connect(_on_pan_changed)
	rack_pan_slider.drag_started.connect(_store_mix_before)
	rack_pan_slider.drag_ended.connect(func(_c): _commit_mix_history())
	rack_pan.add_child(rack_pan_slider)
	var pan_quick := UIKit.hbox(4)
	for q in [["L", -100, "当前轨道全左"], ["中", 0, "当前轨道居中"], ["R", 100, "当前轨道全右"]]:
		var qb := UIKit.button(str(q[0]), "secondary", true)
		qb.custom_minimum_size = Vector2(0, 30)
		qb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		qb.add_theme_font_size_override("font_size", 11)
		qb.tooltip_text = str(q[2])
		qb.pressed.connect(_on_pan_quick.bind(int(q[1])))
		pan_quick.add_child(qb)
	rack_pan.add_child(pan_quick)
	rack_v.add_child(rack_pan)
	var rack_btns := UIKit.hbox(4)
	var add_track_btn := UIKit.button("＋ 轨", "secondary", true)
	add_track_btn.tooltip_text = "新增一条轨道"
	add_track_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_track_btn.pressed.connect(_on_add_track)
	rack_btns.add_child(add_track_btn)
	var del_track_btn := UIKit.button("删轨", "ghost", true)
	del_track_btn.tooltip_text = "删除当前轨道"
	del_track_btn.pressed.connect(_on_remove_track)
	rack_btns.add_child(del_track_btn)
	rack_v.add_child(rack_btns)

	# 主区域：main = 编排视图（Main + 素材调）；当前打开某个调 = 卷帘（只画这个调自己的音符）
	var grid_panel := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(6, 6, 6, 6))
	grid_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(grid_panel)
	var main_v := UIKit.vbox(4)
	grid_panel.add_child(main_v)

	# ---- 编排视图（main）：把「调」拖进 Main 行 ----
	arrange_panel = UIKit.vbox(4)
	arrange_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_v.add_child(arrange_panel)
	var arr_tools := UIKit.flow(6, 4)
	arr_tools.add_child(UIKit.label("Main", 13, UIKit.TEXT))
	arr_tools.add_child(UIKit.label("把下面的调块拖进 Main；双击 clip 打开该调", 11, UIKit.FAINT))
	arr_sel_lbl = UIKit.label("", 11, UIKit.ACCENT)
	arr_sel_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	arr_tools.add_child(arr_sel_lbl)
	var arr_sp := Control.new()
	arr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arr_tools.add_child(arr_sp)
	clip_plus_btn = UIKit.button("＋1 小节", "secondary", true)
	clip_plus_btn.custom_minimum_size = Vector2(76, 32)
	clip_plus_btn.tooltip_text = "把选中的 clip 拉长 1 小节（前面有别的 clip 挡住就拉不动）"
	clip_plus_btn.pressed.connect(_on_clip_resize.bind(BAR_STEPS))
	arr_tools.add_child(clip_plus_btn)
	clip_minus_btn = UIKit.button("−1 小节", "secondary", true)
	clip_minus_btn.custom_minimum_size = Vector2(76, 32)
	clip_minus_btn.tooltip_text = "把选中的 clip 缩短 1 小节（最短 1 小节）"
	clip_minus_btn.pressed.connect(_on_clip_resize.bind(-BAR_STEPS))
	arr_tools.add_child(clip_minus_btn)
	clip_del_btn = UIKit.button("删除 clip", "ghost", true)
	clip_del_btn.tooltip_text = "从 Main 里删掉选中的 clip（至少保留 1 个 clip）"
	clip_del_btn.pressed.connect(_on_clip_delete)
	arr_tools.add_child(clip_del_btn)
	arr_new_btn = UIKit.button("＋ 新调", "secondary", true)
	arr_new_btn.tooltip_text = "新建一个空白 Pattern（调）"
	arr_new_btn.pressed.connect(_on_pattern_add)
	arr_tools.add_child(arr_new_btn)
	arrange_panel.add_child(arr_tools)
	arrange_scroll = ScrollContainer.new()
	arrange_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arrange_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	arrange_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	arrange_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	arrange_view = ArrangeView.new()
	arrange_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arrange_view.clip_selected.connect(_on_arrange_clip_selected)
	arrange_view.src_selected.connect(_on_arrange_src_selected)
	arrange_view.clip_move_requested.connect(_on_clip_move_requested)
	arrange_view.clip_add_requested.connect(_on_clip_add_requested)
	arrange_view.pattern_open_requested.connect(_on_arrange_open_pattern)
	arrange_view.notice.connect(func(t): notify.emit(t))
	arrange_scroll.add_child(arrange_view)
	arrange_panel.add_child(arrange_scroll)

	# ---- 卷帘区（当前打开某个调）：步长调整就在卷帘上方 ----
	roll_panel = UIKit.vbox(4)
	roll_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_v.add_child(roll_panel)
	var roll_tools := UIKit.flow(6, 4)
	roll_back_btn = UIKit.button("← Main 编排", "secondary", true)
	roll_back_btn.tooltip_text = "回到 main 编排（把调拖进 Main）"
	roll_back_btn.pressed.connect(func(): _set_open(-1))
	roll_tools.add_child(roll_back_btn)
	roll_title_lbl = UIKit.label("调 1 · 16 步", 13, UIKit.TEXT)
	roll_title_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	roll_tools.add_child(roll_title_lbl)
	roll_tools.add_child(UIKit.label("步长", 11, UIKit.MUTED))
	step_len_dec = UIKit.button("−", "secondary", true)
	step_len_dec.custom_minimum_size = Vector2(34, 32)
	step_len_dec.tooltip_text = "步长 −1：没选音符时改新音符步长；点选了已有音符时微调它的时值"
	step_len_dec.pressed.connect(_on_step_len_step.bind(-1))
	roll_tools.add_child(step_len_dec)
	step_len_lbl = UIKit.label("2 步", 12, UIKit.ACCENT)
	step_len_lbl.custom_minimum_size = Vector2(64, 0)
	step_len_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	step_len_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	roll_tools.add_child(step_len_lbl)
	step_len_inc = UIKit.button("＋", "secondary", true)
	step_len_inc.custom_minimum_size = Vector2(34, 32)
	step_len_inc.tooltip_text = "步长 +1：没选音符时改新音符步长；点选了已有音符时微调它的时值"
	step_len_inc.pressed.connect(_on_step_len_step.bind(1))
	roll_tools.add_child(step_len_inc)
	step_len_hint = UIKit.label("新音符时值；点已有音符后用 ± 微调它（拖右缘也行）", 11, UIKit.FAINT)
	step_len_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	roll_tools.add_child(step_len_hint)
	vel_toggle_btn = UIKit.button("力度", "tab")
	vel_toggle_btn.toggle_mode = true
	vel_toggle_btn.button_pressed = false
	vel_toggle_btn.custom_minimum_size = Vector2(52, 32)
	vel_toggle_btn.tooltip_text = "展开 / 收起底部力度通道（默认收起）"
	vel_toggle_btn.toggled.connect(_on_vel_toggle)
	roll_tools.add_child(vel_toggle_btn)
	del_note_top_btn = UIKit.button("删除所选", "ghost", true)
	del_note_top_btn.tooltip_text = "删除卷帘里选中的音符（右键点音符也可以）"
	del_note_top_btn.pressed.connect(_on_delete_selected)
	roll_tools.add_child(del_note_top_btn)
	roll_panel.add_child(roll_tools)
	grid_scroll = ScrollContainer.new()
	grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	piano_roll = PianoRoll.new()
	piano_roll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	piano_roll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	piano_roll.custom_minimum_size = Vector2(520, 200)
	piano_roll.note_clicked.connect(_on_note_clicked)
	piano_roll.note_right_clicked.connect(_on_note_right_clicked)
	piano_roll.note_drag_committed.connect(_on_note_drag_committed)
	piano_roll.velocity_committed.connect(_on_velocity_committed)
	piano_roll.paint_committed.connect(_on_paint_committed)
	piano_roll.note_foreign_clicked.connect(_on_note_foreign_clicked)
	piano_roll.show_velocity = false
	grid_scroll.add_child(piano_roll)
	roll_panel.add_child(grid_scroll)

	# ---------------- 底部抽屉：一次只展开一组，平板触屏好按 ----------------
	drawer = UIKit.panel(UIKit.CARD, 10, UIKit.BORDER, 1, Vector4(10, 8, 10, 8))
	var drawer_v := UIKit.vbox(6)
	drawer.add_child(drawer_v)
	add_child(drawer)

	# ---- 「音色」栏目：平铺按钮网格 + 实时波形预览 + 音调 / 占空比（不再用下拉菜单）----
	var sec_inst := UIKit.vbox(6)
	var inst_head := UIKit.flow(8, 4)
	inst_head.add_child(UIKit.label("音色 · 直接点选", 12, UIKit.TEXT))
	inst_cur_lbl = UIKit.label("", 11, UIKit.ACCENT)
	inst_head.add_child(inst_cur_lbl)
	sec_inst.add_child(inst_head)
	inst_grid = UIKit.flow(6, 6)
	inst_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sec_inst.add_child(inst_grid)
	_build_inst_buttons()
	# v2：底部常驻面板右侧的波形预览（音调/音高已在界面删除：音高直接在卷帘上画）
	wave_preview = WavePreview.new()
	wave_preview.custom_minimum_size = Vector2(176, 64)
	wave_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var shape_row := UIKit.flow(12, 6)
	duty_grp = UIKit.hbox(6)
	duty_grp.add_child(UIKit.label("占空比（波比）", 12, UIKit.MUTED))
	duty_slider = HSlider.new()
	duty_slider.min_value = 0
	duty_slider.max_value = 50
	duty_slider.step = 1
	duty_slider.value = 0
	duty_slider.custom_minimum_size = Vector2(150, 30)
	duty_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	duty_slider.tooltip_text = "方波 / 脉冲波的占空比；滑块拉到 0 表示使用音色预设（方波 50%、脉冲25 25%、脉冲12 12.5%）"
	duty_slider.value_changed.connect(_on_duty_changed)
	duty_slider.drag_started.connect(_store_mix_before)
	duty_slider.drag_ended.connect(func(_c): _commit_mix_history())
	duty_grp.add_child(duty_slider)
	duty_label = UIKit.label("预设", 11, UIKit.MUTED)
	duty_label.custom_minimum_size = Vector2(82, 0)
	duty_grp.add_child(duty_label)
	duty_reset_btn = UIKit.button("恢复预设", "ghost", true)
	duty_reset_btn.tooltip_text = "恢复该音色的预设占空比"
	duty_reset_btn.pressed.connect(func(): _on_duty_changed(0.0))
	duty_grp.add_child(duty_reset_btn)
	shape_row.add_child(duty_grp)
	sec_inst.add_child(shape_row)

	# 轨道属性（含采样器行与音符编辑行）
	var sec_track := UIKit.vbox(6)
	# 轨道属性行 1（自动换行：窄屏 / 放大界面时乐器、和弦、音量、声像、静音独奏自动折行不裁切）
	var row1 := UIKit.flow(10, 4)
	row1.add_child(UIKit.label("音色", 12, UIKit.MUTED))
	inst_btn = UIKit.button("拨弦 pluck", "secondary")
	inst_btn.custom_minimum_size = Vector2(148, 34)
	inst_btn.tooltip_text = "当前轨道的音色；点一下打开下方「音色」栏目，平铺点选并看波形预览"
	inst_btn.pressed.connect(func(): _on_drawer_tab("inst"))
	row1.add_child(inst_btn)
	row1.add_child(UIKit.label("音量", 12, UIKit.MUTED))
	vol_slider = HSlider.new()
	vol_slider.min_value = 0
	vol_slider.max_value = 150
	vol_slider.step = 1
	vol_slider.value = 100
	vol_slider.custom_minimum_size = Vector2(120, 30)
	vol_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vol_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vol_slider.value_changed.connect(_on_volume_changed)
	vol_slider.drag_started.connect(func(): _vol_before = app.music.pattern.duplicate(true))
	vol_slider.drag_ended.connect(func(_c): _commit_volume_history())
	row1.add_child(vol_slider)
	vol_label = UIKit.label("100%", 11, UIKit.MUTED)
	vol_label.custom_minimum_size = Vector2(38, 0)
	row1.add_child(vol_label)
	# 声像（左右声道）：轨道页直接可调，与机架、混音页的滑块实时同步
	row1.add_child(UIKit.label("声像", 12, UIKit.MUTED))
	pan_slider = HSlider.new()
	pan_slider.min_value = -100
	pan_slider.max_value = 100
	pan_slider.step = 1
	pan_slider.value = 0
	pan_slider.custom_minimum_size = Vector2(110, 30)
	pan_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pan_slider.tooltip_text = "左右声像：-100 全左 / 0 居中 / +100 全右（只影响当前轨道）"
	pan_slider.value_changed.connect(_on_pan_changed)
	pan_slider.drag_started.connect(_store_mix_before)
	pan_slider.drag_ended.connect(func(_c): _commit_mix_history())
	row1.add_child(pan_slider)
	pan_label = UIKit.label("居中", 11, UIKit.MUTED)
	pan_label.custom_minimum_size = Vector2(44, 0)
	row1.add_child(pan_label)
	mute_btn = UIKit.button("静音", "tab")
	mute_btn.toggle_mode = true
	mute_btn.custom_minimum_size = Vector2(52, 30)
	mute_btn.add_theme_font_size_override("font_size", 12)
	mute_btn.toggled.connect(_on_mute_toggled)
	row1.add_child(mute_btn)
	solo_btn = UIKit.button("独奏", "tab")
	solo_btn.toggle_mode = true
	solo_btn.custom_minimum_size = Vector2(52, 30)
	solo_btn.add_theme_font_size_override("font_size", 12)
	solo_btn.tooltip_text = "只播放独奏轨道"
	solo_btn.toggled.connect(_on_solo_toggled)
	row1.add_child(solo_btn)
	sec_track.add_child(row1)
	# 和弦类型：平铺 chip 行（取代下拉菜单）
	var chord_row := UIKit.flow(6, 4)
	chord_row.add_child(UIKit.label("和弦", 12, UIKit.MUTED))
	chord_flow = UIKit.flow(4, 4)
	chord_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for citem in CHORD_OPTS:
		var ckey := str(citem[0])
		var cb := UIKit.button(str(citem[1]), "tab")
		cb.custom_minimum_size = Vector2(0, 30)
		cb.add_theme_font_size_override("font_size", 11)
		cb.tooltip_text = "单音自动叠成「%s」；卷帘里手动叠了多个音时以手写和弦为准" % str(citem[1])
		cb.pressed.connect(_on_chord_type_pressed.bind(ckey))
		chord_flow.add_child(cb)
		chord_chips[ckey] = cb
	chord_row.add_child(chord_flow)
	sec_track.add_child(chord_row)

	# 采样器行（仅采样器轨道显示，自动换行避免窄屏裁切）
	sampler_row = UIKit.flow(6, 4)
	sampler_row.add_child(UIKit.label("采样", 12, UIKit.MUTED))
	sample_edit = UIKit.line_edit("res://audio/sample.wav")
	sample_edit.text = ""
	sample_edit.placeholder_text = "WAV 路径，例如 res://audio/kick.wav"
	sample_edit.custom_minimum_size = Vector2(220, 32)
	sample_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sample_edit.text_submitted.connect(func(_t): _commit_sample_path())
	sample_edit.focus_exited.connect(_commit_sample_path)
	sampler_row.add_child(sample_edit)
	var browse_btn := UIKit.button("选择 WAV", "secondary", true)
	browse_btn.tooltip_text = "从项目或磁盘选择 WAV 采样"
	browse_btn.pressed.connect(func(): sample_dialog.popup_centered_ratio(0.6))
	sampler_row.add_child(browse_btn)
	var aud_sample_btn := UIKit.button("试听", "secondary", true)
	aud_sample_btn.pressed.connect(_audition_sample)
	sampler_row.add_child(aud_sample_btn)
	sampler_row.add_child(UIKit.label("根音", 12, UIKit.MUTED))
	var root_dec := UIKit.button("−", "secondary", true)
	root_dec.custom_minimum_size = Vector2(32, 32)
	root_dec.tooltip_text = "采样根音降低一个半音"
	root_dec.pressed.connect(_on_sample_root_step.bind(-1))
	sampler_row.add_child(root_dec)
	sample_root_label = UIKit.label("C4", 12, UIKit.TEXT)
	sample_root_label.custom_minimum_size = Vector2(42, 0)
	sample_root_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sample_root_label.tooltip_text = "采样原始音高（C4 表示样本按 C4 播放不变调）"
	sampler_row.add_child(sample_root_label)
	var root_inc := UIKit.button("＋", "secondary", true)
	root_inc.custom_minimum_size = Vector2(32, 32)
	root_inc.tooltip_text = "采样根音升高一个半音"
	root_inc.pressed.connect(_on_sample_root_step.bind(1))
	sampler_row.add_child(root_inc)
	sample_loop_check = UIKit.check_box("循环", false)
	sample_loop_check.custom_minimum_size = Vector2(0, 28)
	sample_loop_check.add_theme_font_size_override("font_size", 12)
	sample_loop_check.tooltip_text = "按住音符时循环采样（适合持续音）"
	sample_loop_check.toggled.connect(_on_sample_loop_toggled)
	sampler_row.add_child(sample_loop_check)
	sampler_row.visible = false
	sec_track.add_child(sampler_row)

	# 轨道属性行 2：力度 / 移调（音符长度不再用下拉选：在卷帘上长按拖动连续画，拖音符右缘改时值）
	var row2 := UIKit.flow(6, 4)
	row2.add_child(UIKit.label("力度", 12, UIKit.MUTED))
	vel_spin = UIKit.spin_box(1, 127, 1, 100)
	vel_spin.custom_minimum_size = Vector2(78, 34)
	vel_spin.tooltip_text = "新音符的力度；选中音符时修改其力度"
	vel_spin.value_changed.connect(_on_vel_changed)
	row2.add_child(vel_spin)
	row2.add_child(UIKit.label("移调", 12, UIKit.MUTED))
	for tj in [[-12, "-12"], [-1, "-1"], [1, "+1"], [12, "+12"]]:
		var tb := UIKit.button(tj[1], "secondary", true)
		tb.custom_minimum_size = Vector2(34, 30)
		tb.add_theme_font_size_override("font_size", 11)
		tb.tooltip_text = "整轨移调 %d 半音" % int(tj[0])
		tb.pressed.connect(_transpose_current.bind(int(tj[0])))
		row2.add_child(tb)
	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(sp2)
	var del_note_btn := UIKit.button("删除所选", "ghost", true)
	del_note_btn.pressed.connect(_on_delete_selected)
	row2.add_child(del_note_btn)
	var clear_track_btn := UIKit.button("清空本轨", "ghost", true)
	clear_track_btn.pressed.connect(_on_clear_track)
	row2.add_child(clear_track_btn)
	sec_track.add_child(row2)
	# 时值（音符长度）：平板端明确入口 —— 新音符按所选长度绘制，选中音符后点数字直接套用；也能拖音符右缘
	var len_row := UIKit.flow(6, 4)
	len_row.add_child(UIKit.label("时值", 12, UIKit.MUTED))
	for lv in LEN_OPTS:
		var lb := UIKit.button(str(lv), "tab")
		lb.custom_minimum_size = Vector2(36, 30)
		lb.add_theme_font_size_override("font_size", 12)
		lb.tooltip_text = "%d 步：新音符按这个长度画；选中音符时点一下改成这个长度" % int(lv)
		lb.pressed.connect(_on_len_pressed.bind(int(lv)))
		len_row.add_child(lb)
		len_buttons[int(lv)] = lb
	len_row_hint = UIKit.label("步 · 新音符长度 / 选中音符点数字套用（也可拖音符右缘）", 11, UIKit.FAINT)
	len_row.add_child(len_row_hint)
	sec_track.add_child(len_row)
	drawer_sections["track"] = sec_track
	drawer_v.add_child(sec_track)

	# 混音行（自动换行）：声像 / 延迟 / 音色低通 / 总音量（延迟与音色在 8bit 模式隐藏）
	var sec_mix := UIKit.vbox(6)
	var mix_row := UIKit.flow(12, 6)
	mix_row.add_child(UIKit.label("声像", 12, UIKit.MUTED))
	pan_mix_slider = HSlider.new()
	pan_mix_slider.min_value = -100
	pan_mix_slider.max_value = 100
	pan_mix_slider.step = 1
	pan_mix_slider.value = 0
	pan_mix_slider.custom_minimum_size = Vector2(110, 30)
	pan_mix_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pan_mix_slider.tooltip_text = "左右声像：-100 全左 / +100 全右（与轨道页、左侧机架同步）"
	pan_mix_slider.value_changed.connect(_on_pan_changed)
	pan_mix_slider.drag_started.connect(_store_mix_before)
	pan_mix_slider.drag_ended.connect(func(_c): _commit_mix_history())
	mix_row.add_child(pan_mix_slider)
	pan_mix_label = UIKit.label("居中", 11, UIKit.MUTED)
	pan_mix_label.custom_minimum_size = Vector2(44, 0)
	mix_row.add_child(pan_mix_label)
	var echo_grp := UIKit.hbox(4)
	echo_grp.add_child(UIKit.label("延迟", 12, UIKit.MUTED))
	echo_slider = HSlider.new()
	echo_slider.min_value = 0
	echo_slider.max_value = 100
	echo_slider.step = 1
	echo_slider.value = 0
	echo_slider.custom_minimum_size = Vector2(100, 30)
	echo_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	echo_slider.tooltip_text = "附点八分延迟回声（循环时尾音回卷）"
	echo_slider.value_changed.connect(_on_echo_changed)
	echo_slider.drag_started.connect(_store_mix_before)
	echo_slider.drag_ended.connect(func(_c): _commit_mix_history())
	echo_grp.add_child(echo_slider)
	echo_label = UIKit.label("0%", 11, UIKit.MUTED)
	echo_label.custom_minimum_size = Vector2(40, 0)
	echo_grp.add_child(echo_label)
	mix_row.add_child(echo_grp)
	mix_groups["echo"] = echo_grp
	var tone_grp := UIKit.hbox(4)
	tone_grp.add_child(UIKit.label("音色", 12, UIKit.MUTED))
	tone_slider = HSlider.new()
	tone_slider.min_value = 0
	tone_slider.max_value = 100
	tone_slider.step = 1
	tone_slider.value = 100
	tone_slider.custom_minimum_size = Vector2(100, 30)
	tone_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tone_slider.tooltip_text = "低通亮度：越小越闷、越大越亮"
	tone_slider.value_changed.connect(_on_tone_changed)
	tone_slider.drag_started.connect(_store_mix_before)
	tone_slider.drag_ended.connect(func(_c): _commit_mix_history())
	tone_grp.add_child(tone_slider)
	tone_label = UIKit.label("100%", 11, UIKit.MUTED)
	tone_label.custom_minimum_size = Vector2(40, 0)
	tone_grp.add_child(tone_label)
	mix_row.add_child(tone_grp)
	mix_groups["tone"] = tone_grp
	mix_row.add_child(UIKit.label("总音量", 12, UIKit.MUTED))
	master_slider = HSlider.new()
	master_slider.min_value = 40
	master_slider.max_value = 150
	master_slider.step = 1
	master_slider.value = 100
	master_slider.custom_minimum_size = Vector2(100, 30)
	master_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	master_slider.tooltip_text = "整首配乐主输出音量"
	master_slider.value_changed.connect(_on_master_changed)
	master_slider.drag_started.connect(_store_mix_before)
	master_slider.drag_ended.connect(func(_c): _commit_mix_history())
	mix_row.add_child(master_slider)
	master_label = UIKit.label("100%", 11, UIKit.MUTED)
	master_label.custom_minimum_size = Vector2(40, 0)
	mix_row.add_child(master_label)
	sec_mix.add_child(mix_row)
	drawer_sections["mix"] = sec_mix
	drawer_v.add_child(sec_mix)

	# 效果行（自动换行）：每轨效果链 + 主效果
	var sec_fx := UIKit.vbox(6)
	var fx_row := UIKit.flow(10, 6)
	fx_row.add_child(UIKit.label("效果", 12, UIKit.MUTED))
	for item in FX_OPTS:
		var fkey := str(item[0])
		var fg := UIKit.hbox(3)
		var fcap := UIKit.label(str(item[1]), 11, UIKit.MUTED)
		fg.add_child(fcap)
		var fsl := HSlider.new()
		fsl.min_value = 0
		fsl.max_value = 100
		fsl.step = 1
		fsl.value = 0
		fsl.custom_minimum_size = Vector2(58, 26)
		fsl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		fsl.tooltip_text = str(item[2])
		fsl.value_changed.connect(_on_fx_changed.bind(fkey))
		fsl.drag_started.connect(_store_mix_before)
		fsl.drag_ended.connect(func(_c): _commit_mix_history())
		fg.add_child(fsl)
		var flbl := UIKit.label("0", 11, UIKit.FAINT)
		flbl.custom_minimum_size = Vector2(22, 0)
		fg.add_child(flbl)
		fx_row.add_child(fg)
		fx_groups[fkey] = fg
		fx_sliders[fkey] = fsl
		fx_labels[fkey] = flbl
	var sp_fx := Control.new()
	sp_fx.custom_minimum_size = Vector2(8, 0)
	fx_row.add_child(sp_fx)
	mfx_title = UIKit.label("主", 12, UIKit.MUTED)
	fx_row.add_child(mfx_title)
	for item in MFX_OPTS:
		var mkey := str(item[0])
		var mg := UIKit.hbox(3)
		var mcap := UIKit.label(str(item[1]).substr(1), 11, UIKit.MUTED)
		mg.add_child(mcap)
		var msl := HSlider.new()
		msl.min_value = 0
		msl.max_value = 100
		msl.step = 1
		msl.value = 0
		msl.custom_minimum_size = Vector2(58, 26)
		msl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		msl.tooltip_text = str(item[2])
		msl.value_changed.connect(_on_mfx_changed.bind(mkey))
		msl.drag_started.connect(_store_mix_before)
		msl.drag_ended.connect(func(_c): _commit_mix_history())
		mg.add_child(msl)
		var mlbl := UIKit.label("0", 11, UIKit.FAINT)
		mlbl.custom_minimum_size = Vector2(22, 0)
		mg.add_child(mlbl)
		fx_row.add_child(mg)
		mfx_groups[mkey] = mg
		mfx_sliders[mkey] = msl
		mfx_labels[mkey] = mlbl
	sec_fx.add_child(fx_row)
	drawer_sections["fx"] = sec_fx
	drawer_v.add_child(sec_fx)

	# 小节操作行（自动换行）：步数 / 选小节 / 复制 / 粘贴 / 清空 / 基础鼓点
	var sec_bar := UIKit.vbox(6)
	var step_row := UIKit.flow(4, 4)
	step_row.add_child(UIKit.label("步数", 12, UIKit.MUTED))
	for sp in [[16, "16 步"], [32, "32 步"], [64, "64 步"], [128, "128 步"]]:
		var stb := UIKit.button(str(sp[1]), "tab")
		stb.custom_minimum_size = Vector2(58, 32)
		stb.add_theme_font_size_override("font_size", 12)
		stb.tooltip_text = "当前调（Pattern）的步数：每小节 16 步，%d 步 = %d 小节" % [int(sp[0]), int(sp[0]) / BAR_STEPS]
		stb.pressed.connect(_request_steps.bind(int(sp[0])))
		step_row.add_child(stb)
		match int(sp[0]):
			16: step16_btn = stb
			32: step32_btn = stb
			64: step64_btn = stb
			128: step128_btn = stb
	sec_bar.add_child(step_row)
	var bar_row := UIKit.flow(6, 4)
	bar_row.add_child(UIKit.label("小节", 12, UIKit.MUTED))
	var bars_scroll := ScrollContainer.new()
	bars_scroll.custom_minimum_size = Vector2(180, 34)
	bars_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bars_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bars_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	bars_row = UIKit.hbox(4)
	bars_scroll.add_child(bars_row)
	bar_row.add_child(bars_scroll)
	bar_copy_btn = UIKit.button("复制小节", "secondary", true)
	bar_copy_btn.tooltip_text = "复制当前轨道的小节（16 步）到剪贴板"
	bar_copy_btn.pressed.connect(_on_copy_bar)
	bar_row.add_child(bar_copy_btn)
	bar_paste_btn = UIKit.button("粘贴小节", "secondary", true)
	bar_paste_btn.tooltip_text = "把剪贴板小节覆盖到当前小节"
	bar_paste_btn.pressed.connect(_on_paste_bar)
	bar_row.add_child(bar_paste_btn)
	bar_clear_btn = UIKit.button("清空小节", "ghost", true)
	bar_clear_btn.pressed.connect(_on_clear_bar)
	bar_row.add_child(bar_clear_btn)
	bar_fill_btn = UIKit.button("基础鼓点", "ghost", true)
	bar_fill_btn.tooltip_text = "给当前鼓组轨道的当前小节填入基础律动"
	bar_fill_btn.pressed.connect(_on_fill_drum_bar)
	bar_row.add_child(bar_fill_btn)
	var sp_bar := Control.new()
	sp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_row.add_child(sp_bar)
	var sc_hint := UIKit.label("空格 播放 · Ctrl+Z/Y 撤销重做 · 拖音符右缘改时值 · 拖底部力度条改力度", 11, UIKit.FAINT)
	bar_row.add_child(sc_hint)
	sec_bar.add_child(bar_row)
	drawer_sections["bar"] = sec_bar
	drawer_v.add_child(sec_bar)

	# 导出（自动换行避免窄屏挤在一起）
	var sec_export := UIKit.vbox(6)
	var export_row := UIKit.flow(6, 4)
	export_row.add_child(UIKit.label("导出", 12, UIKit.MUTED))
	export_edit = UIKit.line_edit("res://audio/theme.wav")
	export_edit.text = "res://audio/theme.wav"
	export_edit.custom_minimum_size = Vector2(200, 34)
	export_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	export_row.add_child(export_edit)
	var export_btn := UIKit.button("导出 WAV", "secondary", true)
	export_btn.pressed.connect(_on_export)
	export_row.add_child(export_btn)
	var midi_btn := UIKit.button("导出 MIDI", "secondary", true)
	midi_btn.tooltip_text = "导出标准 MIDI 文件（.mid）供其他音乐软件继续编辑"
	midi_btn.pressed.connect(_on_export_midi)
	export_row.add_child(midi_btn)
	sec_export.add_child(export_row)
	drawer_sections["export"] = sec_export
	drawer_v.add_child(sec_export)

	# ---------------- 底部常驻面板（v2）：速度 + 音色/左右 + 波形列表 + 预览/波比 ----------------
	bottom_panel = UIKit.panel(UIKit.CARD, 10, UIKit.BORDER, 1, Vector4(8, 6, 8, 6))
	var bp_row := UIKit.hbox(8)
	bottom_panel.add_child(bp_row)
	# 左列：速度 / 摇摆 ± + 音色/左右 模式切换
	var bp_left := UIKit.vbox(4)
	bp_left.custom_minimum_size = Vector2(178, 0)
	bp_row.add_child(bp_left)
	var spd_row := UIKit.hbox(3)
	spd_row.add_child(UIKit.label("速度", 11, UIKit.MUTED))
	bpm_dec_btn = UIKit.button("−", "secondary", true)
	bpm_dec_btn.custom_minimum_size = Vector2(32, 30)
	bpm_dec_btn.tooltip_text = "BPM −1"
	bpm_dec_btn.pressed.connect(_on_bpm_step.bind(-1.0))
	spd_row.add_child(bpm_dec_btn)
	bpm_lbl = UIKit.label("108", 13, UIKit.ACCENT)
	bpm_lbl.custom_minimum_size = Vector2(36, 0)
	bpm_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	spd_row.add_child(bpm_lbl)
	bpm_inc_btn = UIKit.button("＋", "secondary", true)
	bpm_inc_btn.custom_minimum_size = Vector2(32, 30)
	bpm_inc_btn.tooltip_text = "BPM +1"
	bpm_inc_btn.pressed.connect(_on_bpm_step.bind(1.0))
	spd_row.add_child(bpm_inc_btn)
	bp_left.add_child(spd_row)
	var sw_row := UIKit.hbox(3)
	sw_row.add_child(UIKit.label("摇摆", 11, UIKit.MUTED))
	swing_dec_btn = UIKit.button("−", "secondary", true)
	swing_dec_btn.custom_minimum_size = Vector2(32, 30)
	swing_dec_btn.tooltip_text = "摇摆 −5%"
	swing_dec_btn.pressed.connect(_on_swing_step.bind(-5.0))
	sw_row.add_child(swing_dec_btn)
	swing_lbl = UIKit.label("0%", 12, UIKit.ACCENT)
	swing_lbl.custom_minimum_size = Vector2(36, 0)
	swing_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sw_row.add_child(swing_lbl)
	swing_inc_btn = UIKit.button("＋", "secondary", true)
	swing_inc_btn.custom_minimum_size = Vector2(32, 30)
	swing_inc_btn.tooltip_text = "摇摆 +5%"
	swing_inc_btn.pressed.connect(_on_swing_step.bind(5.0))
	sw_row.add_child(swing_inc_btn)
	bp_left.add_child(sw_row)
	var bp_mode_row := UIKit.hbox(4)
	bottom_inst_btn = UIKit.button("♪ 音色", "tab")
	bottom_inst_btn.custom_minimum_size = Vector2(82, 32)
	bottom_inst_btn.tooltip_text = "底部面板：音色列表（8bit 只显示 6 种芯片音色）"
	bottom_inst_btn.pressed.connect(_on_drawer_tab.bind("inst"))
	bp_mode_row.add_child(bottom_inst_btn)
	bottom_pan_btn = UIKit.button("⇄ 左右", "tab")
	bottom_pan_btn.custom_minimum_size = Vector2(82, 32)
	bottom_pan_btn.tooltip_text = "底部面板：当前轨道的左右声像（L / 中 / R）"
	bottom_pan_btn.pressed.connect(_on_drawer_tab.bind("pan"))
	bp_mode_row.add_child(bottom_pan_btn)
	bp_left.add_child(bp_mode_row)
	# 中列：音色模式 = 音色平铺网格 + 占空比；左右模式 = 声像大滑条 + L/中/R
	var bp_mid_wrap := UIKit.vbox(2)
	bp_mid_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bp_row.add_child(bp_mid_wrap)
	inst_mode_box = sec_inst
	inst_mode_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bp_mid_wrap.add_child(inst_mode_box)
	pan_mode_box = UIKit.vbox(6)
	pan_mode_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pan_mode_box.visible = false
	var bp_pan_head := UIKit.hbox(6)
	bp_pan_head.add_child(UIKit.label("声像（左右）· 只改当前轨道", 12, UIKit.MUTED))
	big_pan_lbl = UIKit.label("居中", 12, UIKit.ACCENT)
	bp_pan_head.add_child(big_pan_lbl)
	pan_mode_box.add_child(bp_pan_head)
	big_pan_slider = HSlider.new()
	big_pan_slider.min_value = -100
	big_pan_slider.max_value = 100
	big_pan_slider.step = 1
	big_pan_slider.value = 0
	big_pan_slider.custom_minimum_size = Vector2(200, 30)
	big_pan_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	big_pan_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	big_pan_slider.tooltip_text = "当前轨道的左右声像：-100 全左 / 0 居中 / +100 全右"
	big_pan_slider.value_changed.connect(_on_pan_changed)
	big_pan_slider.drag_started.connect(_store_mix_before)
	big_pan_slider.drag_ended.connect(func(_c): _commit_mix_history())
	pan_mode_box.add_child(big_pan_slider)
	var bp_pan_quick := UIKit.hbox(4)
	for q in [["L 全左", -100], ["中 居中", 0], ["R 全右", 100]]:
		var bq := UIKit.button(str(q[0]), "secondary", true)
		bq.custom_minimum_size = Vector2(0, 32)
		bq.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bq.add_theme_font_size_override("font_size", 11)
		bq.pressed.connect(_on_pan_quick.bind(int(q[1])))
		bp_pan_quick.add_child(bq)
	pan_mode_box.add_child(bp_pan_quick)
	bp_mid_wrap.add_child(pan_mode_box)
	# 右列：波形预览 + 波比（占空比）在音色模式里已随 sec_inst；预览固定常驻
	var bp_right := UIKit.vbox(3)
	bp_right.custom_minimum_size = Vector2(196, 0)
	var bp_prev_head := UIKit.hbox(4)
	bp_prev_head.add_child(UIKit.label("波形预览", 11, UIKit.MUTED))
	bp_right.add_child(bp_prev_head)
	bp_right.add_child(wave_preview)
	bp_row.add_child(bp_right)
	add_child(bottom_panel)

	# ---------------- 页面最下面：鼓分区（独立一条，不进卷帘）----------------
	drum_panel = UIKit.panel(Color("#15110B"), 10, Color(1.0, 0.81, 0.48, 0.28), 1, Vector4(8, 5, 8, 6))
	var dp_v := UIKit.vbox(3)
	drum_panel.add_child(dp_v)
	var dp_head := UIKit.flow(8, 4)
	drum_title_lbl = UIKit.label("7 · 鼓（鼓类乐器）", 12, Color("#FFD89A"))
	dp_head.add_child(drum_title_lbl)
	dp_head.add_child(UIKit.label("页面最下面的专属分区 · 不进卷帘", 11, Color("#C9A97A")))
	dp_head.add_child(UIKit.label("底鼓 / 军鼓 / 闭镲 / 开镲 × 16 步：点或按住划动点亮 / 熄灭", 11, UIKit.FAINT))
	dp_v.add_child(dp_head)
	drum_pad = DrumPad.new()
	drum_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drum_pad.painted.connect(_on_drum_painted)
	dp_v.add_child(drum_pad)
	add_child(drum_panel)

	# ---------------- 底部面板标签栏 + 状态（自动换行，窄屏不裁切）----------------
	var bottom := UIKit.flow(5, 4)
	for item in DRAWER_TABS:
		var tb2 := UIKit.button(item[1], "tab")
		tb2.custom_minimum_size = Vector2(58, 34)
		tb2.add_theme_font_size_override("font_size", 12)
		tb2.pressed.connect(_on_drawer_tab.bind(item[0]))
		bottom.add_child(tb2)
		drawer_tab_btns[item[0]] = tb2
	status_lbl = UIKit.label("就绪", 11, UIKit.FAINT, true)
	status_lbl.custom_minimum_size = Vector2(120, 0)
	status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_lbl.clip_text = true
	bottom.add_child(status_lbl)
	add_child(bottom)

	player = AudioStreamPlayer.new()
	player.bus = "Master"
	add_child(player)
	audition_player = AudioStreamPlayer.new()
	audition_player.bus = "Master"
	add_child(audition_player)
	_play_timer = Timer.new()
	_play_timer.wait_time = 0.035
	_play_timer.timeout.connect(_on_play_tick)
	add_child(_play_timer)
	# 编辑后的延迟落盘：连续编辑只在停顿 0.35 秒后写一次 music.json，避免每次点击都同步写盘
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.35
	_save_timer.timeout.connect(_flush_save)
	add_child(_save_timer)
	# 编辑后延迟在后台生成波形与播放缓存（不打扰编辑，也不改状态栏）
	_preview_timer = Timer.new()
	_preview_timer.one_shot = true
	_preview_timer.wait_time = 0.4
	_preview_timer.timeout.connect(_on_preview_timeout)
	add_child(_preview_timer)

	confirm_dialog = ConfirmationDialog.new()
	confirm_dialog.title = "载入示例"
	confirm_dialog.dialog_text = "这会用示例编曲覆盖当前配乐工程，确定吗？"
	confirm_dialog.ok_button_text = "覆盖并载入"
	confirm_dialog.cancel_button_text = "取消"
	confirm_dialog.confirmed.connect(_on_load_demo)
	add_child(confirm_dialog)
	# 更新示例确认文案（依据当前模式）
	confirm_dialog.about_to_popup.connect(func():
		confirm_dialog.dialog_text = "这会用%s示例编曲覆盖当前工程，确定吗？" % (" 8bit " if _project_mode() == "chip" else "标准 "))

	trim_dialog = ConfirmationDialog.new()
	trim_dialog.title = "改为 16 步"
	trim_dialog.dialog_text = "第 17–32 步上有音符，切到 16 步会丢弃这些音符。继续吗？"
	trim_dialog.ok_button_text = "丢弃并切到 16 步"
	trim_dialog.cancel_button_text = "取消"
	trim_dialog.confirmed.connect(_on_trim_confirmed)
	trim_dialog.canceled.connect(func(): refresh_from_model())
	add_child(trim_dialog)

	_inst_confirm_dialog = ConfirmationDialog.new()
	_inst_confirm_dialog.title = "切换音色"
	_inst_confirm_dialog.ok_button_text = "清空并切换"
	_inst_confirm_dialog.cancel_button_text = "取消"
	_inst_confirm_dialog.confirmed.connect(_on_inst_confirm)
	_inst_confirm_dialog.canceled.connect(func(): _pending_inst = "")
	_inst_confirm_dialog.about_to_popup.connect(func():
		if _inst_confirm_dialog.get_label() != null:
			_inst_confirm_dialog.get_label().autowrap_mode = TextServer.AUTOWRAP_WORD_SMART)
	add_child(_inst_confirm_dialog)

	# 新建工程对话框：标准 / 8bit 简化（不是一键切换，要用户明确新建）
	new_dialog = AcceptDialog.new()
	new_dialog.title = "新建配乐工程"
	new_dialog.ok_button_text = "关闭"
	var nv := UIKit.vbox(10)
	var ntitle := UIKit.label("选择新建的工程类型（覆盖当前工程，可撤销）", 13, UIKit.TEXT)
	nv.add_child(ntitle)
	nv.add_child(UIKit.label("标准：完整工作台 — 13 种音色（含 8bit 芯片音色与采样器）、完整效果链、MIDI 导入导出。", 12, UIKit.MUTED, true))
	nv.add_child(UIKit.label("8bit 简化：只留方波 / 脉冲 / 三角 / 锯齿 / 鼓组，隐藏混响、合唱、压缩、延迟、采样器等 8bit 用不上的功能。", 12, UIKit.MUTED, true))
	var nrow := UIKit.hbox(8)
	var nstd := UIKit.button("新建 · 标准", "secondary")
	nstd.custom_minimum_size = Vector2(140, 40)
	nstd.pressed.connect(_on_new_project.bind("standard"))
	nrow.add_child(nstd)
	var nchip := UIKit.button("新建 · 8bit 简化", "primary")
	nchip.custom_minimum_size = Vector2(170, 40)
	nchip.pressed.connect(_on_new_project.bind("chip"))
	nrow.add_child(nchip)
	nv.add_child(nrow)
	new_dialog.add_child(nv)
	new_dialog.get_ok_button().visible = false
	add_child(new_dialog)

	sample_dialog = FileDialog.new()
	sample_dialog.title = "选择 WAV 采样"
	sample_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	sample_dialog.access = FileDialog.ACCESS_FILESYSTEM
	sample_dialog.filters = PackedStringArray(["*.wav ; WAV 音频"])
	sample_dialog.file_selected.connect(_on_sample_file_selected)
	add_child(sample_dialog)

	midi_dialog = FileDialog.new()
	midi_dialog.title = "导入 MIDI"
	midi_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	midi_dialog.access = FileDialog.ACCESS_FILESYSTEM
	midi_dialog.filters = PackedStringArray(["*.mid, *.midi ; MIDI 文件"])
	midi_dialog.file_selected.connect(_on_midi_file_selected)
	add_child(midi_dialog)

	_sync_drawer()
	refresh_from_model()
	UIKit.auto_scale(self)
	UIKit.apply_tree(self)
	UIKit.refresh_font(self)
	if app != null and not app.ui_scale_changed.is_connected(_on_app_ui_scale_changed):
		app.ui_scale_changed.connect(_on_app_ui_scale_changed)
	if app != null and not app.ui_font_changed.is_connected(_on_app_ui_font_changed):
		app.ui_font_changed.connect(_on_app_ui_font_changed)


func _on_app_ui_scale_changed() -> void:
	UIKit.apply_tree(self)
	call_deferred("_scroll_track_view")


func _on_app_ui_font_changed() -> void:
	UIKit.refresh_font(self)
	if waveform != null and is_instance_valid(waveform):
		waveform.queue_redraw()
	if piano_roll != null and is_instance_valid(piano_roll):
		piano_roll.queue_redraw()
	call_deferred("_scroll_track_view")


func set_fullscreen_state(on: bool) -> void:
	is_fullscreen = on
	if fs_btn != null and is_instance_valid(fs_btn):
		fs_btn.text = "退出全屏" if on else "全屏"


func _on_vel_toggle(on: bool) -> void:
	if piano_roll == null:
		return
	piano_roll.set_show_velocity(on)
	if app != null and not on:
		# 收起后给卷帘多留出空间
		call_deferred("_scroll_track_view")


# ---------------------------------------------------------------------------
# 底部抽屉 / 工程模式 / 新建
# ---------------------------------------------------------------------------

func _project_mode() -> String:
	if app == null:
		return "standard"
	return "chip" if str(app.music.pattern.get("mode", "standard")) == "chip" else "standard"


func _on_drawer_tab(key: String) -> void:
	if key == "inst" or key == "pan":
		# 底部常驻面板的「音色 / 左右」切换（不是抽屉，不收起）
		_bottom_mode = key
		_drawer_active = ""
		_sync_drawer()
		notify.emit("底部面板：" + ("音色与占空比" if key == "inst" else "左右声像"))
		return
	if _drawer_active == key:
		_drawer_active = ""
	else:
		_drawer_active = key
	_sync_drawer()


func _sync_drawer() -> void:
	if drawer == null:
		return
	if _drawer_active != "" and not drawer_sections.has(_drawer_active):
		_drawer_active = ""
	drawer.visible = _drawer_active != ""
	for key in drawer_sections.keys():
		var sec = drawer_sections[key]
		if sec != null:
			sec.visible = str(key) == _drawer_active
	for key in drawer_tab_btns.keys():
		var b = drawer_tab_btns[key]
		if b == null:
			continue
		if str(key) == _drawer_active:
			UIKit.set_tab_active(b)
		else:
			UIKit.set_tab_inactive(b)
	if inst_mode_box != null and is_instance_valid(inst_mode_box):
		inst_mode_box.visible = _bottom_mode == "inst"
	if pan_mode_box != null and is_instance_valid(pan_mode_box):
		pan_mode_box.visible = _bottom_mode == "pan"
	for pair in [[bottom_inst_btn, "inst"], [bottom_pan_btn, "pan"]]:
		var mb = pair[0]
		if mb != null and is_instance_valid(mb):
			if _bottom_mode == str(pair[1]):
				UIKit.set_tab_active(mb)
			else:
				UIKit.set_tab_inactive(mb)


func _on_new_project(pmode: String) -> void:
	if new_dialog != null:
		new_dialog.hide()
	if app == null:
		return
	_stop_play()
	_hist.append(app.music.pattern.duplicate(true))
	if _hist.size() > HIST_MAX:
		_hist.pop_front()
	_fut.clear()
	_commit_pattern(app.music.default_pattern(pmode))
	_current_track = 0
	_sel_step = -1
	_active_bar = 0
	_play_slot = 0
	_pending_inst = ""
	_pat_sig = ""
	_open_main = true
	_arrange_sel_clip = -1
	_arrange_sel_src = 0
	_arrange_play_step = -1
	_bottom_mode = "inst"
	_drawer_active = ""
	_set_new_len(2)
	refresh_from_model()
	_scroll_track_view()
	notify.emit("已新建 " + ("8bit 简化工程" if pmode == "chip" else "标准工程"))


func _build_inst_buttons() -> void:
	if inst_grid == null:
		return
	UIKit.clear_children(inst_grid)
	inst_buttons.clear()
	for item in INST_OPTS:
		var key := str(item[0])
		var b := UIKit.button(str(item[1]), "tab")
		b.custom_minimum_size = Vector2(0, 36)
		b.add_theme_font_size_override("font_size", 12)
		b.tooltip_text = "选用音色：" + str(item[1])
		b.pressed.connect(_on_inst_grid_pressed.bind(key))
		inst_grid.add_child(b)
		inst_buttons[key] = b


func _set_inst_options(mode: String) -> void:
	if inst_grid == null:
		return
	var chip_keys: Array = []
	for it in CHIP_INST_OPTS:
		chip_keys.append(str(it[0]))
	for k in inst_buttons.keys():
		var b = inst_buttons[k]
		if b != null and is_instance_valid(b):
			b.visible = mode != "chip" or str(k) in chip_keys


func _apply_mode_ui(p: Dictionary) -> void:
	var mode := "chip" if str(p.get("mode", "standard")) == "chip" else "standard"
	if mode == _mode_ui_applied:
		return
	_mode_ui_applied = mode
	if mode_lbl != null:
		if mode == "chip":
			mode_lbl.text = "8bit 简化"
			mode_lbl.add_theme_color_override("font_color", Color("#FFCF7A"))
		else:
			mode_lbl.text = "标准"
			mode_lbl.add_theme_color_override("font_color", UIKit.MUTED)
	_set_inst_options(mode)
	for k in fx_groups.keys():
		fx_groups[k].visible = mode != "chip" or str(k) in CHIP_FX_KEYS
	for k in mfx_groups.keys():
		mfx_groups[k].visible = mode != "chip" or str(k) in CHIP_MFX_KEYS
	if mfx_title != null:
		mfx_title.visible = mode != "chip" or CHIP_MFX_KEYS.size() > 0
	for k in mix_groups.keys():
		mix_groups[k].visible = mode != "chip" or not (str(k) in CHIP_MIX_HIDDEN)
	if import_midi_btn != null:
		import_midi_btn.visible = mode != "chip"
	if waveform != null:
		waveform.set_accent(Color("#FFCF7A") if mode == "chip" else Color("#9BE8CF"))
	_sync_drawer()


# ---------------------------------------------------------------------------
# 模型同步
# ---------------------------------------------------------------------------

func _pattern() -> Dictionary:
	return app.music.pattern


## 提交一份新工程数据。persist=false 时先只更新内存，停顿后再统一落盘（大幅降低连续编辑的卡顿）。
func _commit_pattern(p: Dictionary, persist: bool = false) -> void:
	if app == null:
		return
	app.music.set_pattern(p, persist)
	if persist:
		_save_dirty = false
		if _save_timer != null:
			_save_timer.stop()
	else:
		_save_dirty = true
		if _save_timer != null:
			_save_timer.start()


func _save_later() -> void:
	_save_dirty = true
	if _save_timer != null:
		_save_timer.start()


func _flush_save() -> void:
	if not _save_dirty or app == null:
		return
	_save_dirty = false
	app.music.save_pattern()


func _exit_tree() -> void:
	_flush_save()
	if _rendering:
		_rendering = false
		_render_gen += 1
	for t in _render_threads:
		if t != null and t.is_started():
			t.wait_to_finish()
	_render_threads.clear()


## 结构性签名：只有轨道列表 / 乐器 / 音域行数 / Pattern 名称数量 / 编排 / 模式 / 步数 / 当前轨
## 这些真正影响控件结构的内容变化时才重建页签与编排按钮，普通音符编辑只做轻量刷新。
func _structure_sig(p: Dictionary, tracks: Array) -> String:
	var parts := PackedStringArray()
	parts.append("%d|%s|%d|%d|%s|%s" % [int(p.get("steps", 16)), str(p.get("play_mode", "pattern")), int(p.get("active_pattern", 0)), int(p.get("bpm", 108)), str(p.get("playlist", [0])), str(int(p.get("swing", 0)))])
	for tr in tracks:
		var rows: Array = tr.get("rows", [])
		parts.append("%s:%s:%d:%s:%d" % [str(tr.get("id", "")), str(tr.get("name", "")), rows.size(), str(tr.get("instrument", "")), rows.size() if str(tr.get("instrument", "")) == "drumkit" else 0])
	var pats: Array = p.get("patterns", [])
	parts.append(str(pats.size()))
	for pt in pats:
		parts.append(str((pt as Dictionary).get("name", "")))
	return "\n".join(parts)


func _tracks() -> Array:
	return _pattern().get("tracks", [])


func _track_color(i: int) -> Color:
	return TRACK_COLORS[i % TRACK_COLORS.size()]


func refresh_from_model() -> void:
	if app == null or piano_roll == null:
		return
	_building = true
	var p: Dictionary = app.music.pattern
	# 打开对象与播放/导出模式保持一致：main = 整首编排(song)，打开某个调 = 只播/只导这个调(pattern)
	var want_mode: String = "song" if _open_main else "pattern"
	if str(p.get("play_mode", "pattern")) != want_mode:
		app.music.set_play_mode(want_mode)
		p = app.music.pattern
	var tracks: Array = p.get("tracks", [])
	_apply_mode_ui(p)
	_current_track = clampi(_current_track, 0, maxi(0, tracks.size() - 1))
	bpm_spin.set_value_no_signal(float(p.get("bpm", 108)))
	swing_spin.set_value_no_signal(float(p.get("swing", 0)))
	if bpm_lbl != null and is_instance_valid(bpm_lbl):
		bpm_lbl.text = str(int(round(float(p.get("bpm", 108)))))
	if swing_lbl != null and is_instance_valid(swing_lbl):
		swing_lbl.text = "%d%%" % int(round(float(p.get("swing", 0))))
	var st: int = clampi(int(p.get("steps", 16)), 16, 128)
	if st != _step_ui_state:
		_step_ui_state = st
		for pair in [[16, step16_btn], [32, step32_btn], [64, step64_btn], [128, step128_btn]]:
			if pair[1] != null:
				if st == int(pair[0]):
					UIKit.set_tab_active(pair[1])
				else:
					UIKit.set_tab_inactive(pair[1])
	master_slider.set_value_no_signal(int(round(clampf(float(p.get("master", 1.0)), 0.2, 1.5) * 100.0)))
	master_label.text = "%d%%" % int(round(clampf(float(p.get("master", 1.0)), 0.2, 1.5) * 100.0))
	_sel_step = clampi(_sel_step, -1, maxi(st - 1, -1))
	if _sel_step >= 0:
		if _current_track < tracks.size():
			var ncheck: Array = tracks[_current_track].get("notes", [])
			if _sel_step >= ncheck.size() or MusicStudio._note_list(ncheck[_sel_step]).is_empty():
				_sel_step = -1
		else:
			_sel_step = -1
	var sig: String = _structure_sig(p, tracks)
	var struct_changed: bool = sig != _layout_sig
	if struct_changed:
		_layout_sig = sig
		_rebuild_track_tabs()
	else:
		_restyle_track_tabs()
	_sync_track_controls()
	_sync_bar_controls()
	_sync_arrange_controls()
	_sync_drum_pad()
	_update_open_ui(p)
	_refresh_view_mode()
	_sync_drawer()
	_sync_fx_controls()
	piano_roll.set_model(p, _current_track, _sel_step, _track_color(_current_track), _track_colors())
	piano_roll.set_step_len(_new_len)
	_update_history_buttons()
	var notes_total := 0
	for tr in tracks:
		for n in tr.get("notes", []):
			notes_total += MusicStudio._note_list(n).size()
	if not playing:
		var pats: Array = p.get("patterns", [])
		var act: int = clampi(int(p.get("active_pattern", 0)), 0, maxi(0, pats.size() - 1))
		var pname := str(pats[act].get("name", "Pattern 1")) if act < pats.size() else "Pattern 1"
		status_lbl.text = "就绪 · %s · %d 轨 · %d 步（%d 小节）· BPM %d · %d 个音符" % [pname, tracks.size(), st, int(st / BAR_STEPS), int(p.get("bpm", 108)), notes_total]
	_building = false
	_schedule_preview()


func _track_colors() -> Array:
	var out: Array = []
	for i in range(_tracks().size()):
		out.append(_track_color(i))
	return out


func _rebuild_track_tabs() -> void:
	if track_tabs == null:
		return
	UIKit.clear_children(track_tabs)
	_tab_buttons.clear()
	var tracks: Array = _tracks()
	var sig_parts := PackedStringArray()
	for i in range(tracks.size()):
		var tr: Dictionary = tracks[i]
		sig_parts.append("%s|%s|%s" % [str(tr.get("id", "")), str(tr.get("name", "")), str(tr.get("instrument", ""))])
		var b := UIKit.button("● " + str(tr.get("name", "轨道 %d" % (i + 1))), "tab")
		b.custom_minimum_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 12)
		b.tooltip_text = str(tr.get("name", "")) + " · " + str(tr.get("instrument", ""))
		b.pressed.connect(_on_track_selected.bind(i))
		track_tabs.add_child(b)
		_tab_buttons.append(b)
	_tab_sig = "\n".join(sig_parts)
	_tab_active_idx = -1
	_apply_tab_style()
	_restyle_track_tabs()


func _apply_tab_style() -> void:
	for i in range(_tab_buttons.size()):
		var b = _tab_buttons[i]
		if b == null or not is_instance_valid(b):
			continue
		var col: Color = _track_color(i)
		if i == _current_track:
			UIKit.set_tab_active(b)
		else:
			UIKit.set_tab_inactive(b)
			b.add_theme_color_override("font_color", col.darkened(0.05))
			b.add_theme_color_override("font_hover_color", col)


func _restyle_track_tabs() -> void:
	if _tab_active_idx == _current_track or _tab_buttons.size() != _tracks().size():
		return
	_tab_active_idx = _current_track
	_apply_tab_style()


func _sync_track_controls() -> void:
	var tracks: Array = _tracks()
	if tracks.is_empty():
		return
	var tr: Dictionary = tracks[_current_track]
	var inst := str(tr.get("instrument", "pluck"))
	if inst_btn != null:
		inst_btn.text = _inst_label(inst)
	if inst_cur_lbl != null:
		inst_cur_lbl.text = "%s · %s" % [str(tr.get("name", "轨道")), _inst_label(inst)]
	for k in inst_buttons.keys():
		var ib = inst_buttons[k]
		if ib != null and is_instance_valid(ib):
			if str(k) == inst:
				UIKit.set_tab_active(ib)
			else:
				UIKit.set_tab_inactive(ib)
	var ctype := str(tr.get("chord_type", "major" if bool(tr.get("chord", false)) else "off"))
	var chord_off: bool = inst == "drumkit" or inst == "sampler"
	for ck in chord_chips.keys():
		var cb = chord_chips[ck]
		if cb == null or not is_instance_valid(cb):
			continue
		cb.disabled = chord_off
		if str(ck) == ctype:
			UIKit.set_tab_active(cb)
		else:
			UIKit.set_tab_inactive(cb)
	if sampler_row != null:
		sampler_row.visible = inst == "sampler"
	if inst == "sampler" and sample_edit != null:
		sample_edit.text = str(tr.get("sample_path", ""))
		if sample_root_label != null:
			sample_root_label.text = str(tr.get("sample_root", "C4"))
		sample_loop_check.set_pressed_no_signal(bool(tr.get("sample_loop", false)))
	# 音调 / 占空比 / 波形预览
	var tune_v: int = int(round(clampf(float(tr.get("tune", 0.0)), -24.0, 24.0)))
	if tune_slider != null:
		tune_slider.set_value_no_signal(tune_v)
	if tune_label != null:
		tune_label.text = _tune_text(tune_v)
	var duty_v: int = int(round(clampf(float(tr.get("duty", 0.0)), 0.0, 50.0)))
	if duty_slider != null:
		duty_slider.set_value_no_signal(duty_v)
	var is_pulse: bool = inst == "square" or inst == "pulse25" or inst == "pulse12"
	if duty_grp != null and is_instance_valid(duty_grp):
		duty_grp.visible = is_pulse
	if duty_label != null:
		duty_label.text = _duty_text(inst, duty_v)
	if wave_preview != null and is_instance_valid(wave_preview):
		wave_preview.set_inst(inst, float(duty_v), _track_color(_current_track))
	if piano_roll != null and is_instance_valid(piano_roll):
		piano_roll.duty_pct = float(duty_v)
		piano_roll.queue_redraw()
	_update_len_buttons()
	var vol_pct: int = int(round(float(tr.get("volume", 1.0)) * 100.0))
	vol_slider.set_value_no_signal(vol_pct)
	vol_label.text = "%d%%" % vol_pct
	mute_btn.set_pressed_no_signal(bool(tr.get("mute", false)))
	solo_btn.set_pressed_no_signal(bool(tr.get("solo", false)))
	var pan_v: int = int(round(clampf(float(tr.get("pan", 0.0)), -1.0, 1.0) * 100.0))
	_update_pan_ui(pan_v, true)
	var echo_v: int = int(round(clampf(float(tr.get("echo", 0.0)), 0.0, 100.0)))
	echo_slider.set_value_no_signal(echo_v)
	echo_label.text = "%d%%" % echo_v
	var tone_v: int = int(round(clampf(float(tr.get("tone", 100.0)), 0.0, 100.0)))
	tone_slider.set_value_no_signal(tone_v)
	tone_label.text = "%d%%" % tone_v
	var vels: Array = tr.get("vels", [])
	if _sel_step >= 0 and _sel_step < vels.size():
		_new_vel = clampi(int(vels[_sel_step]), 1, 127)
	vel_spin.set_value_no_signal(_new_vel)


func _sync_bar_controls() -> void:
	if bars_row == null:
		return
	var st: int = clampi(int(_pattern().get("steps", 16)), 16, 128)
	var bars: int = maxi(1, int(st / BAR_STEPS))
	_active_bar = clampi(_active_bar, 0, bars - 1)
	if _bar_buttons.size() != bars:
		UIKit.clear_children(bars_row)
		_bar_buttons.clear()
		for b in range(bars):
			var bb := UIKit.button("第 %d 小节" % (b + 1), "tab")
			bb.custom_minimum_size = Vector2(0, 30)
			bb.add_theme_font_size_override("font_size", 11)
			bb.tooltip_text = "跳到第 %d 小节（每小节 16 步）" % (b + 1)
			bb.pressed.connect(_on_bar_selected.bind(b))
			bars_row.add_child(bb)
			_bar_buttons.append(bb)
	_restyle_bars()


func _restyle_bars() -> void:
	for b in range(_bar_buttons.size()):
		var bb = _bar_buttons[b]
		if bb == null or not is_instance_valid(bb):
			continue
		if b == _active_bar:
			UIKit.set_tab_active(bb)
		else:
			UIKit.set_tab_inactive(bb)


func _pat_display_name(idx: int) -> String:
	var pats: Array = _pattern().get("patterns", [])
	if idx < 0 or idx >= pats.size():
		return "调 %d" % (idx + 1)
	var nm := str(pats[idx].get("name", ""))
	return "调 %d" % (idx + 1) if nm == "" else "调 %d · %s" % [idx + 1, nm]


## 检查 [start, start+len) 是否与已有 clip 重叠（ignore_idx 用于移动 / 拉伸自身）。
func _clips_can_place(start: int, len_steps: int, ignore_idx: int = -1) -> bool:
	if start < 0 or len_steps < BAR_STEPS:
		return false
	var clips: Array = app.music.playlist_clips()
	for i in range(clips.size()):
		if i == ignore_idx:
			continue
		var c: Dictionary = clips[i]
		var cs: int = int(c.get("start", 0))
		var ce: int = cs + int(c.get("len", BAR_STEPS))
		if start < ce and cs < start + len_steps:
			return false
	return true


func _sync_arrange_controls() -> void:
	if arrange_view == null or app == null or not is_instance_valid(arrange_view):
		return
	var p: Dictionary = _pattern()
	var pats: Array = p.get("patterns", [])
	var clips: Array = app.music.playlist_clips(p)
	_arrange_sel_clip = clampi(_arrange_sel_clip, -1, clips.size() - 1)
	_arrange_sel_src = clampi(_arrange_sel_src, 0, maxi(0, pats.size() - 1))
	arrange_view.set_state(clips, pats, clampi(int(p.get("steps", 16)), 16, 128), _tracks(), _track_colors(), _arrange_sel_clip, _arrange_sel_src, _arrange_play_step)
	if arr_sel_lbl != null and is_instance_valid(arr_sel_lbl):
		if _arrange_sel_clip >= 0 and _arrange_sel_clip < clips.size():
			var c: Dictionary = clips[_arrange_sel_clip]
			var s: int = int(c.get("start", 0)) / BAR_STEPS + 1
			var e: int = maxi(s, s + int(c.get("len", BAR_STEPS)) / BAR_STEPS - 1)
			arr_sel_lbl.text = "已选：%s · 第 %d–%d 小节" % [_pat_display_name(int(c.get("pat", 0))), s, e]
		else:
			arr_sel_lbl.text = "点 clip 选中；把下面的「调」拖进 Main 行"
	if clip_plus_btn != null and is_instance_valid(clip_plus_btn):
		clip_plus_btn.disabled = _arrange_sel_clip < 0
	if clip_minus_btn != null and is_instance_valid(clip_minus_btn):
		clip_minus_btn.disabled = _arrange_sel_clip < 0
	if clip_del_btn != null and is_instance_valid(clip_del_btn):
		clip_del_btn.disabled = _arrange_sel_clip < 0 or clips.size() <= 1


func _update_open_ui(p: Dictionary = {}) -> void:
	var pp: Dictionary = p if not p.is_empty() else _pattern()
	var pats: Array = pp.get("patterns", [])
	var act: int = clampi(int(pp.get("active_pattern", 0)), 0, maxi(0, pats.size() - 1))
	if open_btn != null and is_instance_valid(open_btn):
		open_btn.text = ("main ▾" if _open_main else "调 %d ▾" % (act + 1))
		open_btn.tooltip_text = ("当前打开：main（整首编排）" if _open_main else "当前打开：" + _pat_display_name(act) + "（卷帘里只画它自己的音符）") + "；点这里切换要打开的对象"
	if roll_title_lbl != null and is_instance_valid(roll_title_lbl):
		var st: int = clampi(int(pp.get("steps", 16)), 16, 128)
		var nt := ""
		var tracks: Array = pp.get("tracks", [])
		if _current_track >= 0 and _current_track < tracks.size():
			nt = str(tracks[_current_track].get("name", "")) + " · " + _inst_label(str(tracks[_current_track].get("instrument", "pluck")))
		roll_title_lbl.text = "%s · %d 步%s" % [_pat_display_name(act), st, (" · " + nt) if nt != "" else ""]


func _rebuild_open_menu() -> void:
	if open_btn_popup == null or app == null:
		return
	open_btn_popup.clear()
	var p: Dictionary = _pattern()
	var pats: Array = p.get("patterns", [])
	open_btn_popup.add_item("main（编排整首）", 0)
	open_btn_popup.set_item_checked(0, _open_main)
	if pats.size() > 0:
		open_btn_popup.add_separator("调（打开 = 上面变成这个调的卷帘）")
	for i in range(pats.size()):
		var id: int = i + 1
		var cur: bool = (not _open_main) and i == int(p.get("active_pattern", 0))
		open_btn_popup.add_item(_pat_display_name(i) + ("　● 正在打开" if cur else ""), id)


func _on_open_menu_selected(id: int) -> void:
	if app == null:
		return
	if id <= 0:
		_set_open(-1)
		return
	_set_open(id - 1)


## 切换「打开的对象」：-1 = main 编排；>=0 = 该调的卷帘（卷帘只画该调自己的音符）。
func _set_open(idx: int) -> void:
	if app == null:
		return
	var pats: Array = _pattern().get("patterns", [])
	if idx < 0:
		_stop_play()
		_open_main = true
		_sel_step = -1
		if str(_pattern().get("play_mode", "pattern")) != "song":
			app.music.set_play_mode("song")
		refresh_from_model()
		notify.emit("当前打开：main（整首编排）")
		return
	if pats.is_empty():
		return
	var target: int = clampi(idx, 0, pats.size() - 1)
	_stop_play()
	if target != int(_pattern().get("active_pattern", 0)):
		if not app.music.switch_pattern(target):
			refresh_from_model()
			return
		if str(_pattern().get("play_mode", "pattern")) != "pattern":
			app.music.set_play_mode("pattern")
		_open_main = false
		_sel_step = -1
		_arrange_sel_clip = -1
		refresh_from_model()
		_scroll_track_view()
	else:
		_open_main = false
		_sel_step = -1
		if str(_pattern().get("play_mode", "pattern")) != "pattern":
			app.music.set_play_mode("pattern")
		refresh_from_model()
		_scroll_track_view()
	notify.emit("当前打开：" + _pat_display_name(target))


func _refresh_view_mode() -> void:
	if arrange_panel != null and is_instance_valid(arrange_panel):
		arrange_panel.visible = _open_main
	if roll_panel != null and is_instance_valid(roll_panel):
		roll_panel.visible = not _open_main
	if rack != null and is_instance_valid(rack):
		rack.visible = not _open_main


func _on_arrange_clip_selected(idx: int) -> void:
	if _arrange_sel_clip == idx:
		return
	_arrange_sel_clip = idx
	_sync_arrange_controls()


func _on_arrange_src_selected(pat: int) -> void:
	if _arrange_sel_src == pat:
		return
	_arrange_sel_src = pat
	_sync_arrange_controls()


func _on_arrange_open_pattern(pat: int) -> void:
	_set_open(pat)


func _on_clip_add_requested(pat_idx: int, start: int) -> void:
	if _building or app == null:
		return
	var pats: Array = _pattern().get("patterns", [])
	if pats.is_empty():
		return
	var pi: int = clampi(pat_idx, 0, pats.size() - 1)
	var st: int = clampi(int(_pattern().get("steps", 16)), 16, 128)
	var stt: int = maxi(0, int(round(float(start) / float(BAR_STEPS))) * BAR_STEPS)
	var clips: Array = app.music.playlist_clips()
	if clips.size() >= MusicStudio.MAX_PLAYLIST:
		notify.emit("编排最多 %d 个 clip" % MusicStudio.MAX_PLAYLIST)
		return
	if not _clips_can_place(stt, st):
		notify.emit("第 %d 小节起放不进去：和已有 clip 重叠" % (stt / BAR_STEPS + 1))
		return
	_stop_play()
	var ok: bool = _edit_pattern(func(pp):
		var pl: Array = app.music.playlist_clips(pp)
		pl.append({"pat": pi, "start": stt, "len": st})
		pp["playlist"] = pl
		return true)
	if ok:
		_arrange_sel_clip = maxi(0, app.music.playlist_clips().size() - 1)
		_arrange_sel_src = pi
		refresh_from_model()
		notify.emit("已把「%s」放进 Main · 第 %d 小节起（%d 小节）" % [_pat_display_name(pi), stt / BAR_STEPS + 1, int(st / BAR_STEPS)])


func _on_clip_move_requested(idx: int, new_start: int) -> void:
	if _building or app == null:
		return
	var clips: Array = app.music.playlist_clips()
	if idx < 0 or idx >= clips.size():
		return
	var c: Dictionary = clips[idx]
	var stt: int = maxi(0, int(round(float(new_start) / float(BAR_STEPS))) * BAR_STEPS)
	if stt == int(c.get("start", 0)):
		return
	if not _clips_can_place(stt, int(c.get("len", BAR_STEPS)), idx):
		notify.emit("第 %d 小节已有别的 clip，不能移到那里" % (stt / BAR_STEPS + 1))
		return
	_stop_play()
	var ok: bool = _edit_pattern(func(pp):
		var pl: Array = app.music.playlist_clips(pp)
		if idx < 0 or idx >= pl.size():
			return false
		pl[idx]["start"] = stt
		pp["playlist"] = pl
		return true)
	if ok:
		_arrange_sel_clip = idx
		refresh_from_model()
		notify.emit("已移动到第 %d 小节" % (stt / BAR_STEPS + 1))


func _on_clip_resize(delta: int) -> void:
	if _building or app == null:
		return
	var clips: Array = app.music.playlist_clips()
	if _arrange_sel_clip < 0 or _arrange_sel_clip >= clips.size():
		notify.emit("先在 Main 行点选一个 clip")
		return
	var idx: int = _arrange_sel_clip
	var c: Dictionary = clips[idx]
	var cur_len: int = int(c.get("len", BAR_STEPS))
	var new_len: int = cur_len + delta
	if new_len < BAR_STEPS:
		notify.emit("clip 至少 1 小节（想删掉用「删除 clip」）")
		return
	if new_len > BAR_STEPS * MusicStudio.MAX_CLIP_BARS:
		notify.emit("clip 最长 %d 小节" % MusicStudio.MAX_CLIP_BARS)
		return
	var stt: int = int(c.get("start", 0))
	if not _clips_can_place(stt, new_len, idx):
		notify.emit("右边被别的 clip 挡住了，没法再加长")
		return
	_stop_play()
	var ok: bool = _edit_pattern(func(pp):
		var pl: Array = app.music.playlist_clips(pp)
		if idx < 0 or idx >= pl.size():
			return false
		pl[idx]["len"] = new_len
		pp["playlist"] = pl
		return true)
	if ok:
		refresh_from_model()
		notify.emit("%s：%d 小节" % [_pat_display_name(int(c.get("pat", 0))), int(new_len / BAR_STEPS)])


func _on_clip_delete() -> void:
	if _building or app == null:
		return
	var clips: Array = app.music.playlist_clips()
	if clips.size() <= 1:
		notify.emit("至少保留 1 个 clip")
		return
	if _arrange_sel_clip < 0 or _arrange_sel_clip >= clips.size():
		notify.emit("先在 Main 行点选一个 clip")
		return
	var idx: int = _arrange_sel_clip
	var nm: String = _pat_display_name(int(clips[idx].get("pat", 0)))
	_stop_play()
	var ok: bool = _edit_pattern(func(pp):
		var pl: Array = app.music.playlist_clips(pp)
		if pl.size() <= 1 or idx < 0 or idx >= pl.size():
			return false
		pl.remove_at(idx)
		pp["playlist"] = pl
		return true)
	if ok:
		_arrange_sel_clip = clampi(idx - 1, 0, maxi(0, app.music.playlist_clips().size() - 1))
		refresh_from_model()
		notify.emit("已从 Main 删除「%s」" % nm)


func _sync_fx_controls() -> void:
	var tracks: Array = _tracks()
	if tracks.is_empty() or fx_sliders.is_empty():
		return
	var tr: Dictionary = tracks[_current_track]
	var fx: Dictionary = tr.get("fx", {})
	for k in fx_sliders.keys():
		var v: int = int(round(clampf(float(fx.get(k, 0.0)), 0.0, 100.0)))
		fx_sliders[k].set_value_no_signal(v)
		fx_labels[k].text = str(v)
	var mfx: Dictionary = _pattern().get("master_fx", {})
	for k in mfx_sliders.keys():
		var mv: int = int(round(clampf(float(mfx.get(k, 0.0)), 0.0, 100.0)))
		mfx_sliders[k].set_value_no_signal(mv)
		mfx_labels[k].text = str(mv)


func _update_history_buttons() -> void:
	if undo_btn != null:
		undo_btn.disabled = _hist.is_empty()
	if redo_btn != null:
		redo_btn.disabled = _fut.is_empty()


func _edit_pattern(mutator: Callable) -> bool:
	if app == null:
		return false
	var before: Dictionary = app.music.pattern.duplicate(true)
	var p: Dictionary = before.duplicate(true)
	var res = mutator.call(p)
	if res == null or res == false:
		refresh_from_model()
		return false
	_hist.append(before)
	if _hist.size() > HIST_MAX:
		_hist.pop_front()
	_fut.clear()
	_stop_play()
	_commit_pattern(p)
	refresh_from_model()
	return true


func _on_undo() -> void:
	if _hist.is_empty():
		return
	_stop_play()
	_fut.append(app.music.pattern.duplicate(true))
	var prev: Dictionary = _hist.pop_back()
	_sel_step = -1
	_commit_pattern(prev)
	refresh_from_model()


func _on_redo() -> void:
	if _fut.is_empty():
		return
	_stop_play()
	_hist.append(app.music.pattern.duplicate(true))
	var nxt: Dictionary = _fut.pop_back()
	_sel_step = -1
	_commit_pattern(nxt)
	refresh_from_model()


# ---------------------------------------------------------------------------
# Pattern 库 / Playlist 编排 / 效果 / 采样器
# ---------------------------------------------------------------------------

func _push_history(before: Dictionary) -> void:
	_hist.append(before)
	if _hist.size() > HIST_MAX:
		_hist.pop_front()
	_fut.clear()


func _is_song_mode() -> bool:
	return str(_pattern().get("play_mode", "pattern")) == "song"


func _set_play_mode(mode: String) -> void:
	if _building or app == null:
		return
	if str(_pattern().get("play_mode", "pattern")) == mode:
		return
	_stop_play()
	app.music.set_play_mode(mode)
	refresh_from_model()
	notify.emit("播放模式：" + ("歌曲（按编排）" if mode == "song" else "Pattern（循环当前音型）"))


func _on_pattern_selected(idx: int) -> void:
	if _building or app == null:
		return
	if idx == int(_pattern().get("active_pattern", 0)):
		return
	_stop_play()
	var before: Dictionary = app.music.pattern.duplicate(true)
	if app.music.switch_pattern(idx):
		_push_history(before)
		_sel_step = -1
		refresh_from_model()
		_scroll_track_view()
		var pats: Array = _pattern().get("patterns", [])
		notify.emit("切换到 " + (str(pats[idx].get("name", "")) if idx < pats.size() else "Pattern"))


func _on_pattern_add() -> void:
	if app == null:
		return
	var before: Dictionary = app.music.pattern.duplicate(true)
	var idx: int = app.music.add_pattern("", false)
	if idx < 0:
		notify.emit("最多 %d 个 Pattern" % MusicStudio.MAX_PATTERNS)
		return
	_push_history(before)
	_stop_play()
	_sel_step = -1
	_arrange_sel_clip = -1
	_open_main = false
	_set_open(idx)
	notify.emit("已新建 " + _pat_display_name(idx) + "，正在它的卷帘里")


func _on_pattern_duplicate() -> void:
	if app == null:
		return
	var before: Dictionary = app.music.pattern.duplicate(true)
	var act: int = int(_pattern().get("active_pattern", 0))
	var idx: int = app.music.duplicate_pattern(act, "")
	if idx < 0:
		notify.emit("最多 %d 个 Pattern" % MusicStudio.MAX_PATTERNS)
		return
	_push_history(before)
	_stop_play()
	_sel_step = -1
	_arrange_sel_clip = -1
	_open_main = false
	_set_open(idx)
	notify.emit("已复制为 " + _pat_display_name(idx) + "，正在它的卷帘里")


func _on_pattern_delete() -> void:
	if app == null:
		return
	var pats: Array = _pattern().get("patterns", [])
	if pats.size() <= 1:
		notify.emit("至少保留一个 Pattern")
		return
	var before: Dictionary = app.music.pattern.duplicate(true)
	var act: int = int(_pattern().get("active_pattern", 0))
	if app.music.delete_pattern(act):
		_push_history(before)
		_stop_play()
		_sel_step = -1
		_arrange_sel_clip = -1
		_arrange_sel_src = clampi(_arrange_sel_src, 0, maxi(0, (_pattern().get("patterns", []) as Array).size() - 1))
		if _open_main:
			refresh_from_model()
		else:
			_open_main = false
			_set_open(clampi(int(_pattern().get("active_pattern", 0)), 0, maxi(0, (_pattern().get("patterns", []) as Array).size() - 1)))
		notify.emit("已删除 Pattern")


func _on_save_pressed() -> void:
	if app == null:
		return
	_commit_pattern(app.music.pattern, true)
	_save_dirty = false
	if _save_timer != null:
		_save_timer.stop()
	status_lbl.text = "已保存"
	notify.emit("已保存配乐工程到 .tablet_forge/music.json")


func _on_bpm_step(delta: float) -> void:
	if _building or app == null:
		return
	var cur: int = int(round(clampf(float(_pattern().get("bpm", 108)), 40.0, 240.0)))
	var nxt: int = clampi(cur + int(round(delta)), 40, 240)
	if nxt == cur:
		notify.emit("BPM 已到%s（%d）" % ["上限 240" if delta > 0 else "下限 40", cur])
		return
	_stop_play()
	_edit_pattern(func(p):
		p["bpm"] = nxt
		return true)


func _on_swing_step(delta: float) -> void:
	if _building or app == null:
		return
	var cur: float = clampf(float(_pattern().get("swing", 0.0)), 0.0, 60.0)
	var nxt: float = clampf(cur + delta, 0.0, 60.0)
	if is_equal_approx(nxt, cur):
		notify.emit("摇摆已到%s（%d%%）" % ["上限 60%" if delta > 0 else "下限 0%", int(round(cur))])
		return
	_stop_play()
	_edit_pattern(func(p):
		p["swing"] = nxt
		return true)


func _drum_track_index(p: Dictionary) -> int:
	var tracks: Array = p.get("tracks", [])
	for i in range(tracks.size()):
		if typeof(tracks[i]) == TYPE_DICTIONARY and str((tracks[i] as Dictionary).get("instrument", "")) == "drumkit":
			return i
	return -1


## 把「鼓组」轨上的 kick / snare / hat / openhat 格子同步到页面最下面的鼓分区。
func _sync_drum_pad() -> void:
	if drum_pad == null or app == null or not is_instance_valid(drum_pad):
		return
	var p: Dictionary = _pattern()
	var st: int = clampi(int(p.get("steps", 16)), 16, 128)
	var grid: Dictionary = {}
	for row in DrumPad.LANES:
		var arr: Array = []
		for i in range(st):
			arr.append(false)
		grid[str(row[0])] = arr
	var ti: int = _drum_track_index(p)
	if ti >= 0:
		var tr: Dictionary = p["tracks"][ti]
		var notes: Array = tr.get("notes", [])
		for s in range(mini(st, notes.size())):
			for nt in MusicStudio._note_list(notes[s]):
				var key := str(nt)
				if grid.has(key) and s < (grid[key] as Array).size():
					grid[key][s] = true
	drum_pad.set_state(grid, st, ti >= 0)


## 鼓分区被点 / 连涂：直接写进「鼓组」轨（没有就自动建一条），整笔只记一步撤销。
func _on_drum_painted(edits: Array) -> void:
	if _building or app == null or edits.is_empty():
		return
	_stop_play()
	var ti0: int = _drum_track_index(_pattern())
	if ti0 < 0 and _tracks().size() >= MusicStudio.MAX_TRACKS:
		notify.emit("轨道已满（最多 %d 轨），放不下鼓组轨" % MusicStudio.MAX_TRACKS)
		return
	var new_ti: int = ti0 if ti0 >= 0 else _tracks().size()
	var ok: bool = _edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, 128)
		var ti: int = _drum_track_index(p)
		var created: bool = false
		if ti < 0:
			var tracks: Array = p.get("tracks", [])
			if tracks.size() >= MusicStudio.MAX_TRACKS:
				return false
			var id := "trk%d" % (Time.get_ticks_msec() % 100000000)
			var tr_new: Dictionary = MusicStudio._make_track(id, "鼓", "drumkit", "off", MusicStudio.default_rows_for("drumkit"), st, MusicStudio._blank_notes(st), MusicStudio._filled_ints(st, 1), MusicStudio._filled_ints(st, 100), {"pan": 0.0, "echo": 0.0, "tone": 88.0})
			tracks.append(tr_new)
			p["tracks"] = tracks
			ti = tracks.size() - 1
			created = true
		var tr2: Dictionary = p["tracks"][ti]
		_ensure_arrays(tr2, st)
		var changed: bool = created
		for e in edits:
			if typeof(e) != TYPE_DICTIONARY:
				continue
			var key := str(e.get("drum", ""))
			var s: int = int(e.get("step", -1))
			var on: bool = bool(e.get("on", true))
			if (key != "kick" and key != "snare" and key != "hat" and key != "openhat") or s < 0 or s >= st:
				continue
			var cell: Array = tr2["notes"][s] if tr2["notes"][s] is Array else []
			if on:
				if not cell.has(key):
					cell.append(key)
					changed = true
			elif cell.has(key):
				cell.erase(key)
				changed = true
			tr2["notes"][s] = cell
			if cell.is_empty():
				tr2["lens"][s] = 1
				tr2["vels"][s] = 100
		return changed)
	if ok:
		_current_track = clampi(new_ti, 0, maxi(0, _tracks().size() - 1))
		_sel_step = -1
		refresh_from_model()
		notify.emit("鼓分区已更新" + ("（新建了「鼓」轨）" if ti0 < 0 else ""))


func _on_fx_changed(v: float, key: String) -> void:
	if fx_labels.has(key):
		fx_labels[key].text = str(int(v))
	_apply_live_mix("fx." + key, clampf(v, 0.0, 100.0))


func _on_mfx_changed(v: float, key: String) -> void:
	if mfx_labels.has(key):
		mfx_labels[key].text = str(int(v))
	_apply_live_mix("mfx." + key, clampf(v, 0.0, 100.0))


func _commit_sample_path() -> void:
	if _building or app == null or sample_edit == null:
		return
	var tracks: Array = _tracks()
	if tracks.is_empty():
		return
	var tr: Dictionary = tracks[_current_track]
	if str(tr.get("instrument", "")) != "sampler":
		return
	var path := sample_edit.text.strip_edges()
	if str(tr.get("sample_path", "")) == path:
		return
	app.music.set_sample_info(_current_track, path)
	refresh_from_model()


func _on_sample_file_selected(path: String) -> void:
	if app == null:
		return
	var p := path
	var loc := ProjectSettings.localize_path(path)
	if loc.begins_with("res://"):
		p = loc
	sample_edit.text = p
	app.music.set_sample_info(_current_track, p)
	refresh_from_model()
	notify.emit("采样已设置：" + p.get_file())


## 采样根音列表（C2…B6，按半音排列共 60 个，含 # 音）
static func _sample_root_list() -> Array:
	var names := ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
	var out: Array = []
	for octv in range(2, 7):
		for nm in names:
			out.append("%s%d" % [nm, octv])
	return out


func _on_sample_root_selected(idx: int) -> void:
	if _building or app == null:
		return
	var roots: Array = _sample_root_list()
	var root: String = str(roots[clampi(idx, 0, roots.size() - 1)])
	app.music.set_sample_info(_current_track, "", root)
	refresh_from_model()


## 采样根音 +/- 半音步进（取代原来的长下拉菜单）。
func _on_sample_root_step(delta: int) -> void:
	if _building or app == null or _tracks().is_empty():
		return
	var tr: Dictionary = _tracks()[_current_track]
	var roots: Array = _sample_root_list()
	var cur := str(tr.get("sample_root", "C4"))
	var ci: int = roots.find(cur)
	if ci < 0:
		ci = roots.find("C4")
	ci = clampi(ci + delta, 0, roots.size() - 1)
	_on_sample_root_selected(ci)


func _on_sample_loop_toggled(on: bool) -> void:
	if _building or app == null:
		return
	app.music.set_sample_info(_current_track, "", "", on)
	refresh_from_model()


func _audition_sample() -> void:
	if app == null:
		return
	var tracks: Array = _tracks()
	if tracks.is_empty():
		return
	var tr: Dictionary = tracks[_current_track]
	var key := str(tr.get("sample_root", "C4"))
	if MusicStudio.note_to_midi(key) < 0:
		key = "C4"
	_audition("sampler", key)


func _on_midi_file_selected(path: String) -> void:
	if app == null:
		return
	_stop_play()
	var before: Dictionary = app.music.pattern.duplicate(true)
	var res: Dictionary = app.music.import_midi(path)
	if not bool(res.get("ok", false)):
		status_lbl.text = "MIDI 导入失败：" + str(res.get("error", ""))
		notify.emit("MIDI 导入失败")
		return
	_push_history(before)
	_current_track = 0
	_sel_step = -1
	_active_bar = 0
	_play_slot = 0
	refresh_from_model()
	_scroll_track_view()
	status_lbl.text = "已导入 MIDI · %d 轨 · %d 步 · BPM %d" % [int(res.get("tracks", 0)), int(res.get("steps", 0)), int(res.get("bpm", 108))]
	notify.emit("MIDI 已导入：" + path.get_file())


# ---------------------------------------------------------------------------
# 轨道操作
# ---------------------------------------------------------------------------

func _on_track_selected(idx: int) -> void:
	if _building:
		return
	if idx == _current_track:
		return
	_stop_play()
	if _pending_inst != "":
		_pending_inst = ""
		if _inst_confirm_dialog != null and is_instance_valid(_inst_confirm_dialog):
			_inst_confirm_dialog.hide()
	_current_track = clampi(idx, 0, maxi(0, _tracks().size() - 1))
	_sel_step = -1
	refresh_from_model()
	_scroll_track_view()


func _scroll_track_view() -> void:
	call_deferred("_do_scroll_track_view")


func _do_scroll_track_view() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if grid_scroll == null or piano_roll == null or not is_instance_valid(piano_roll):
		return
	var rh: float = piano_roll._row_h()
	var max_scroll: float = maxf(0.0, piano_roll.size.y - grid_scroll.size.y)
	var rng: Vector2i = piano_roll.vis_range_for_track(_current_track)
	if rng.x >= 0 and max_scroll > 0.0:
		# 把当前轨道「有音符」的音域滚到视野中间
		var mid: float = float(rng.x + rng.y) * 0.5 * rh
		grid_scroll.scroll_vertical = int(clampf(mid - grid_scroll.size.y * 0.45, 0.0, max_scroll))
	else:
		grid_scroll.scroll_vertical = 0
	_scroll_to_bar(_active_bar)


func _scroll_to_bar(b: int) -> void:
	if grid_scroll == null or piano_roll == null:
		return
	var st: int = clampi(int(_pattern().get("steps", 16)), 16, 128)
	var bar: int = clampi(b, 0, maxi(0, int(st / BAR_STEPS) - 1))
	grid_scroll.scroll_horizontal = int(maxf(0.0, piano_roll.label_w() + float(bar * BAR_STEPS) * piano_roll._cell_w() - 4.0))


func _on_add_track() -> void:
	if app == null:
		return
	if _tracks().size() >= MusicStudio.MAX_TRACKS:
		notify.emit("最多 %d 轨" % MusicStudio.MAX_TRACKS)
		return
	var before: Dictionary = app.music.pattern.duplicate(true)
	var idx: int = app.music.add_track("轨道 %d" % (_tracks().size() + 1), "square")
	if idx < 0:
		return
	_hist.append(before)
	if _hist.size() > HIST_MAX:
		_hist.pop_front()
	_fut.clear()
	_current_track = idx
	_sel_step = -1
	refresh_from_model()
	notify.emit("已添加轨道")


func _on_remove_track() -> void:
	if _tracks().size() <= 1:
		notify.emit("至少保留一条轨道")
		return
	var before: Dictionary = app.music.pattern.duplicate(true)
	if not app.music.remove_track(_current_track):
		return
	_hist.append(before)
	if _hist.size() > HIST_MAX:
		_hist.pop_front()
	_fut.clear()
	_current_track = clampi(_current_track, 0, _tracks().size() - 1)
	_sel_step = -1
	refresh_from_model()
	notify.emit("已删除轨道")


func _inst_label(inst: String) -> String:
	for it in INST_OPTS:
		if str(it[0]) == inst:
			return str(it[1])
	return inst


func _tune_text(v: int) -> String:
	if v > 0:
		return "+%d 半音" % v
	if v < 0:
		return "%d 半音" % v
	return "0 半音"


func _fmt_pct(v: float) -> String:
	if absf(v - round(v)) < 0.05:
		return "%d%%" % int(round(v))
	return "%.1f%%" % v


func _duty_text(inst: String, duty_v: int) -> String:
	if duty_v <= 0:
		return "预设 %s" % _fmt_pct(MusicStudio.duty_effective(inst, 0.0) * 100.0)
	return "%d%%" % duty_v


## 网格按钮选中音色（取代原下拉菜单）。
func _on_inst_grid_pressed(inst: String) -> void:
	_request_instrument(inst)


## 切换音色。若新旧音色一方是鼓组 / 采样器（音名与鼓件 / 采样不通用，必须清空音符），
## 先弹确认，避免误点一下就把整轨音符清空；确认后仍可 Ctrl+Z 撤销。
func _request_instrument(inst: String) -> void:
	if _building or app == null or _tracks().is_empty():
		return
	var tr: Dictionary = _tracks()[_current_track]
	var old_inst := str(tr.get("instrument", "pluck"))
	if old_inst == inst:
		return
	var old_special: bool = old_inst == "drumkit" or old_inst == "sampler"
	var new_special: bool = inst == "drumkit" or inst == "sampler"
	var has_notes := false
	for n in tr.get("notes", []):
		if not MusicStudio._note_list(n).is_empty():
			has_notes = true
			break
	if (old_special != new_special) and has_notes and _inst_confirm_dialog != null:
		_pending_inst = inst
		_inst_confirm_dialog.dialog_text = "把「%s」改成「%s」会清空这条轨道上已有的音符（鼓件与音名不通用）。\n确定切换吗？切换后仍可撤销。" % [str(tr.get("name", "轨道")), _inst_label(inst)]
		_inst_confirm_dialog.popup_centered()
		return
	_apply_instrument(inst)


func _on_inst_confirm() -> void:
	if _inst_confirm_dialog != null and is_instance_valid(_inst_confirm_dialog):
		_inst_confirm_dialog.hide()
	if _pending_inst != "":
		var target := _pending_inst
		_pending_inst = ""
		_apply_instrument(target)


func _apply_instrument(inst: String) -> void:
	if _building or app == null or _tracks().is_empty():
		return
	var tr: Dictionary = _tracks()[_current_track]
	if str(tr.get("instrument", "")) == inst:
		return
	var steps: int = clampi(int(_pattern().get("steps", 16)), 16, 128)
	_edit_pattern(func(p):
		var tr2: Dictionary = p["tracks"][_current_track]
		var old_inst := str(tr2.get("instrument", "pluck"))
		tr2["instrument"] = inst
		var old_drum: bool = old_inst == "drumkit"
		var old_sampler: bool = old_inst == "sampler"
		var new_drum: bool = inst == "drumkit"
		var new_sampler: bool = inst == "sampler"
		if (new_drum and not old_drum) or (new_sampler and not old_sampler) or ((old_drum or old_sampler) and not (new_drum or new_sampler)):
			tr2["rows"] = MusicStudio.default_rows_for(inst)
			tr2["chord"] = false
			tr2["chord_type"] = "off"
			var ns: Array = []
			var ls: Array = []
			var vs: Array = []
			var dl: int = 2 if inst == "pad" else 1
			for i in range(steps):
				ns.append([])
				ls.append(dl)
				vs.append(100)
			tr2["notes"] = ns
			tr2["lens"] = ls
			tr2["vels"] = vs
		elif old_inst == "pluck" or old_inst == "bass" or old_inst == "pad":
			tr2["rows"] = MusicStudio.default_rows_for(inst)
		return true)
	_sel_step = -1
	_set_new_len(_default_note_len(inst))
	refresh_from_model()
	_scroll_track_view()
	notify.emit("音色：" + _inst_label(inst))


## 旧测试 / 对话预览的按下标选择入口：按当前工程模式的下拉列表下标映射到音色。
func _on_inst_selected(idx: int) -> void:
	var opts: Array = CHIP_INST_OPTS if _project_mode() == "chip" else INST_OPTS
	if idx < 0 or idx >= opts.size():
		return
	_apply_instrument(str(opts[idx][0]))


func _on_chord_type_pressed(ctype: String) -> void:
	if _building or app == null:
		return
	var ok: bool = _edit_pattern(func(p):
		var tr2: Dictionary = p["tracks"][_current_track]
		if str(tr2.get("instrument", "")) == "drumkit" or str(tr2.get("instrument", "")) == "sampler":
			return false
		tr2["chord_type"] = ctype
		tr2["chord"] = ctype != "off"
		return true)
	if not ok:
		notify.emit("鼓组 / 采样器轨道不支持自动和弦")
		return
	for item in CHORD_OPTS:
		if str(item[0]) == ctype:
			notify.emit("和弦类型：" + str(item[1]))
			return


## 兼容旧的按下标选择（0..CHORD_OPTS.size()-1）。
func _on_chord_type_selected(idx: int) -> void:
	if idx < 0 or idx >= CHORD_OPTS.size():
		return
	_on_chord_type_pressed(str(CHORD_OPTS[idx][0]))


func _on_chord_toggled(on: bool) -> void:
	if _building:
		return
	_edit_pattern(func(p):
		var tr2: Dictionary = p["tracks"][_current_track]
		if str(tr2.get("instrument", "")) == "drumkit":
			return false
		tr2["chord_type"] = "major" if on else "off"
		tr2["chord"] = on
		return true)


func _on_mute_toggled(on: bool) -> void:
	if _building:
		return
	_edit_pattern(func(p):
		p["tracks"][_current_track]["mute"] = on
		return true)


func _on_solo_toggled(on: bool) -> void:
	if _building:
		return
	_edit_pattern(func(p):
		p["tracks"][_current_track]["solo"] = on
		return true)


func _on_volume_changed(v: float) -> void:
	if vol_label != null:
		vol_label.text = "%d%%" % int(v)
	if _building or app == null:
		return
	var p: Dictionary = app.music.pattern.duplicate(true)
	var tracks: Array = p.get("tracks", [])
	if _current_track < 0 or _current_track >= tracks.size():
		return
	tracks[_current_track]["volume"] = clampf(v / 100.0, 0.0, 1.5)
	_commit_pattern(p)
	piano_roll.set_model(app.music.pattern, _current_track, _sel_step, _track_color(_current_track))


func _commit_volume_history() -> void:
	if _vol_before == null:
		return
	var before: Dictionary = _vol_before
	_vol_before = null
	if JSON.stringify(before) != JSON.stringify(app.music.pattern):
		_hist.append(before)
		if _hist.size() > HIST_MAX:
			_hist.pop_front()
		_fut.clear()
		_update_history_buttons()


func _store_mix_before() -> void:
	if app != null:
		_mix_before = app.music.pattern.duplicate(true)


func _commit_mix_history() -> void:
	if _mix_before == null or app == null:
		return
	var before: Dictionary = _mix_before
	_mix_before = null
	if JSON.stringify(before) != JSON.stringify(app.music.pattern):
		_hist.append(before)
		if _hist.size() > HIST_MAX:
			_hist.pop_front()
		_fut.clear()
		_update_history_buttons()


func _apply_live_mix(key: String, value: float) -> void:
	if _building or app == null:
		return
	var p: Dictionary = app.music.pattern.duplicate(true)
	var tracks: Array = p.get("tracks", [])
	if _current_track < 0 or _current_track >= tracks.size():
		return
	if key == "master":
		p["master"] = value
	elif key.begins_with("mfx."):
		var mfx: Dictionary = p.get("master_fx", {})
		mfx[key.substr(4)] = value
		p["master_fx"] = mfx
	elif key.begins_with("fx."):
		var fx: Dictionary = tracks[_current_track].get("fx", {})
		fx[key.substr(3)] = value
		tracks[_current_track]["fx"] = fx
	else:
		tracks[_current_track][key] = value
	_commit_pattern(p)
	# 声像 / 音量 / 效果改动后 0.4 秒静默重渲染，波形条与电平随左右声道变化更新
	_schedule_preview()


func _on_pan_changed(v: float) -> void:
	var iv: int = int(v)
	_update_pan_ui(iv, true)
	_apply_live_mix("pan", clampf(v / 100.0, -1.0, 1.0))


func _pan_text(iv: int) -> String:
	if iv < -5:
		return "L%d" % absi(iv)
	if iv > 5:
		return "R%d" % iv
	return "居中"


## 同步三处声像控件（轨道页 / 混音页 / 左侧机架）的文字与滑块。
func _update_pan_ui(iv: int, set_sliders: bool) -> void:
	var txt: String = _pan_text(iv)
	for lbl in [pan_label, pan_mix_label, rack_pan_label, big_pan_lbl]:
		if lbl != null and is_instance_valid(lbl):
			lbl.text = txt
			lbl.add_theme_color_override("font_color", UIKit.ACCENT if iv != 0 else UIKit.MUTED)
	if set_sliders:
		for sl in [pan_slider, pan_mix_slider, rack_pan_slider, big_pan_slider]:
			if sl != null and is_instance_valid(sl):
				sl.set_value_no_signal(float(iv))


## 机架上的 L / 中 / R 快捷声像按钮：一键把当前轨道声像设到全左 / 居中 / 全右（可撤销）。
func _on_pan_quick(v: int) -> void:
	if app == null or _building:
		return
	var tracks: Array = _tracks()
	if _current_track < 0 or _current_track >= tracks.size():
		return
	var cur: int = int(round(clampf(float(tracks[_current_track].get("pan", 0.0)), -1.0, 1.0) * 100.0))
	if cur == v:
		_update_pan_ui(v, true)
		return
	_store_mix_before()
	_update_pan_ui(v, true)
	_apply_live_mix("pan", clampf(float(v) / 100.0, -1.0, 1.0))
	_commit_mix_history()


func _on_echo_changed(v: float) -> void:
	if echo_label != null:
		echo_label.text = "%d%%" % int(v)
	_apply_live_mix("echo", clampf(v, 0.0, 100.0))


func _on_tone_changed(v: float) -> void:
	if tone_label != null:
		tone_label.text = "%d%%" % int(v)
	_apply_live_mix("tone", clampf(v, 0.0, 100.0))


func _on_master_changed(v: float) -> void:
	if master_label != null:
		master_label.text = "%d%%" % int(v)
	_apply_live_mix("master", clampf(v / 100.0, 0.4, 1.5))


## 整轨音调（半音）：实时写入当前轨道并刷新波形预览。
func _on_tune_changed(v: float) -> void:
	var tv: int = int(round(clampf(v, -24.0, 24.0)))
	if tune_slider != null and absf(tune_slider.value - float(tv)) > 0.01:
		tune_slider.set_value_no_signal(float(tv))
	if tune_label != null:
		tune_label.text = _tune_text(tv)
	if _tracks().is_empty():
		return
	_apply_live_mix("tune", float(tv))
	_refresh_wave_preview_live()


## 方波 / 脉冲波占空比（波比）：0 = 音色预设，3..50 = 自定义百分比。
func _on_duty_changed(v: float) -> void:
	var dv: int = int(round(clampf(v, 0.0, 50.0)))
	if duty_slider != null and absf(duty_slider.value - float(dv)) > 0.01:
		duty_slider.set_value_no_signal(float(dv))
	if _tracks().is_empty():
		return
	var inst := str(_tracks()[_current_track].get("instrument", "pluck"))
	if not (inst == "square" or inst == "pulse25" or inst == "pulse12"):
		return
	if dv > 0 and dv < 3:
		dv = 3
	if duty_label != null:
		duty_label.text = _duty_text(inst, dv)
	_apply_live_mix("duty", float(dv))
	_refresh_wave_preview_live()


func _refresh_wave_preview_live() -> void:
	if _tracks().is_empty():
		return
	var tr: Dictionary = _tracks()[_current_track]
	var inst := str(tr.get("instrument", "pluck"))
	var dv: float = clampf(float(tr.get("duty", 0.0)), 0.0, 50.0)
	if wave_preview != null and is_instance_valid(wave_preview):
		wave_preview.set_inst(inst, dv, _track_color(_current_track))
	if piano_roll != null and is_instance_valid(piano_roll):
		piano_roll.duty_pct = dv
		piano_roll.queue_redraw()


func _transpose_current(semitone: int) -> void:
	var is_drum: bool = str(_tracks()[_current_track].get("instrument", "")) == "drumkit"
	if is_drum:
		notify.emit("鼓组轨道不移调")
		return
	_edit_pattern(func(p):
		var tr2: Dictionary = p["tracks"][_current_track]
		var notes: Array = tr2.get("notes", [])
		for i in range(notes.size()):
			var cell: Array = notes[i] if notes[i] is Array else MusicStudio._note_list(notes[i])
			for j in range(cell.size()):
				var m := MusicStudio.note_to_midi(str(cell[j]))
				if m < 0:
					continue
				cell[j] = MusicStudio.midi_to_note(clampi(m + semitone, 12, 108))
			notes[i] = cell
		tr2["notes"] = notes
		return true)
	_sel_step = -1
	# _edit_pattern 内已刷新，无需重复
	notify.emit("当前轨道移调 %+d 半音" % semitone)


func _on_clear_track() -> void:
	_edit_pattern(func(p):
		var tr2: Dictionary = p["tracks"][_current_track]
		var st: int = clampi(int(p.get("steps", 16)), 16, 128)
		var inst := str(tr2.get("instrument", "pluck"))
		var ns: Array = []
		var ls: Array = []
		var vs: Array = []
		var dl: int = 2 if inst == "pad" else 1
		for i in range(st):
			ns.append(null)
			ls.append(dl)
			vs.append(100)
		tr2["notes"] = ns
		tr2["lens"] = ls
		tr2["vels"] = vs
		return true)
	_sel_step = -1
	refresh_from_model()
	notify.emit("已清空当前轨道")


# ---------------------------------------------------------------------------
# 音符编辑
# ---------------------------------------------------------------------------

func _audition(inst: String, notes) -> void:
	if app == null or audition_player == null:
		return
	var keys: Array = MusicStudio._note_list(notes)
	if keys.is_empty():
		keys = ["C4"]
	if inst != "drumkit" and inst != "sampler":
		var valid: Array = []
		for k in keys:
			if MusicStudio.note_to_midi(str(k)) >= 0:
				valid.append(str(k))
		keys = valid if not valid.is_empty() else ["C4"]
	if inst == "sampler":
		audition_player.stream = app.music.render_track_note_stream(_current_track, keys, 0.5)
	else:
		# 试听带上当前轨的和弦类型；卷帘里叠了多个音就同时响多个音（真正的和弦）
		var ctype := "off"
		if _current_track >= 0 and _current_track < _tracks().size():
			ctype = str(_tracks()[_current_track].get("chord_type", "off"))
		audition_player.stream = app.music.render_note_stream(inst, keys, 0.24, ctype)
	audition_player.play()
	_bump_lab_audition()


## 每次试听给项目 .tablet_forge/lab.json 的 stats.auditions +1（开发页 → 统计 → 音色试听）。
func _bump_lab_audition() -> void:
	if app == null:
		return
	var root: String = str(app.project_root)
	if root == "":
		return
	var path: String = root.path_join(".tablet_forge").path_join("lab.json")
	var d = Util.read_json(path, {})
	if typeof(d) != TYPE_DICTIONARY:
		d = {}
	var st = d.get("stats", {})
	if typeof(st) != TYPE_DICTIONARY:
		st = {}
	st["auditions"] = int(st.get("auditions", 0)) + 1
	d["stats"] = st
	var dir: String = path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	Util.write_json(path, d)


func _ensure_arrays(tr: Dictionary, steps: int) -> void:
	var notes = tr.get("notes", null)
	var lens = tr.get("lens", null)
	var vels = tr.get("vels", null)
	if not (notes is Array):
		notes = []
		tr["notes"] = notes
	if not (lens is Array):
		lens = []
		tr["lens"] = lens
	if not (vels is Array):
		vels = []
		tr["vels"] = vels
	var dl: int = 2 if str(tr.get("instrument", "pluck")) == "pad" else 1
	# 旧格式单音归一成音名数组（多音=和弦）
	for i in range(notes.size()):
		if not (notes[i] is Array):
			notes[i] = MusicStudio._note_list(notes[i])
	while notes.size() < steps:
		notes.append([])
	while lens.size() < steps:
		lens.append(dl)
	while vels.size() < steps:
		vels.append(100)
	while notes.size() > steps:
		notes.pop_back()
	while lens.size() > steps:
		lens.pop_back()
	while vels.size() > steps:
		vels.pop_back()


func _on_velocity_committed(step: int, vel: int) -> void:
	if app == null:
		return
	var nv: int = clampi(vel, 1, 127)
	_edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, 128)
		var tr2: Dictionary = p["tracks"][_current_track]
		_ensure_arrays(tr2, st)
		if step < 0 or step >= st or MusicStudio._note_list(tr2["notes"][step]).is_empty():
			return false
		if int(tr2["vels"][step]) == nv:
			return false
		tr2["vels"][step] = nv
		_sel_step = step
		_new_vel = nv
		return true)


func _default_note_len(inst: String) -> int:
	# 默认新音符步长 2（鼓轨固定 1 步）；之后在卷帘上方「步长 − ＋」随时微调
	return 1 if inst == "drumkit" else 2


## 某格是否被「前面同音高的长音符」占住了（用于不吞已有音符的判断）。
func _occupied_after(tr: Dictionary, step: int, pitch: String) -> bool:
	var notes: Array = tr.get("notes", [])
	var lens: Array = tr.get("lens", [])
	for k in range(0, mini(step, notes.size())):
		if not MusicStudio._note_list(notes[k]).has(pitch):
			continue
		var ln: int = int(lens[k]) if k < lens.size() else 1
		if k + ln > step:
			return true
	return false


## 平板端连续绘制：卷帘把「本次笔画」按行拆成若干段 {step, pitch, len} 交进来（整笔只记一步撤销）。
## 新规则：只合并本次笔画里连续画过的格子；相邻的已有音符保持独立（不吞已有音符、不覆盖）。
func _on_paint_committed(cells: Array) -> void:
	if app == null or cells.is_empty() or _building:
		return
	_stop_play()
	var last_pitch := ""
	var last_step := -1
	var last_cell: Array = []
	_sel_step = -1
	var ok: bool = _edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, 128)
		var ti: int = clampi(_current_track, 0, maxi(0, p.get("tracks", []).size() - 1))
		var tr2: Dictionary = p["tracks"][ti]
		_ensure_arrays(tr2, st)
		var touched: bool = false
		for c in cells:
			if typeof(c) != TYPE_DICTIONARY:
				continue
			var s: int = int(c.get("step", -1))
			var pt: String = str(c.get("pitch", ""))
			var ln: int = int(c.get("len", _new_len))
			if s < 0 or s >= st or pt == "" or ln <= 0:
				continue
			# 起点已被同音高音符占用（或落在它时值里）→ 跳过：不覆盖、不合并已有音符
			var cell0: Array = tr2["notes"][s] if tr2["notes"][s] is Array else []
			if cell0.has(pt) or _occupied_after(tr2, s, pt):
				continue
			cell0.append(pt)
			tr2["notes"][s] = cell0
			tr2["lens"][s] = clampi(ln, 1, mini(MusicStudio.MAX_NOTE_LEN, st - s))
			tr2["vels"][s] = clampi(_new_vel, 1, 127)
			touched = true
			last_step = s
			last_pitch = pt
			last_cell = cell0.duplicate()
		return touched)
	if ok and last_step >= 0:
		_set_active_bar(int(last_step / BAR_STEPS), false)
		var tracks: Array = _tracks()
		if _current_track >= 0 and _current_track < tracks.size():
			_audition(str(tracks[_current_track].get("instrument", "pluck")), last_cell)


## 卷帘上点到了别的轨道的音符：自动切到那条轨道并选中该音符。
func _on_note_foreign_clicked(step: int, track: int, pitch: String = "") -> void:
	if _building or app == null:
		return
	var tracks: Array = _tracks()
	if track < 0 or track >= tracks.size():
		return
	_stop_play()
	var changed: bool = track != _current_track
	_current_track = track
	_sel_step = step
	refresh_from_model()
	var tr: Dictionary = tracks[track]
	var notes: Array = tr.get("notes", [])
	if step >= 0 and step < notes.size():
		_building = true
		_sync_track_controls()
		_building = false
		var cell: Array = MusicStudio._note_list(notes[step])
		if not cell.is_empty():
			_audition(str(tr.get("instrument", "pluck")), cell)
	if changed:
		notify.emit("已切到轨道：" + str(tr.get("name", "")))


func _on_cell_clicked(row_idx, step: int) -> void:
	if app == null:
		return
	_stop_play()
	var ok: bool = _edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, 128)
		var ti: int = clampi(_current_track, 0, maxi(0, p.get("tracks", []).size() - 1))
		var tr2: Dictionary = p["tracks"][ti]
		_ensure_arrays(tr2, st)
		var rows: Array = tr2.get("rows", [])
		var pitch := ""
		if typeof(row_idx) == TYPE_STRING:
			pitch = str(row_idx)
		else:
			var ri: int = int(row_idx)
			if ri >= 0 and ri < rows.size():
				pitch = str(rows[ri])
			elif ri >= 0 and ri < piano_roll.rows.size():
				pitch = str(piano_roll.rows[ri])
		if pitch == "" or step < 0 or step >= st:
			return false
		var notes: Array = tr2["notes"]
		var lens: Array = tr2["lens"]
		var vels: Array = tr2["vels"]
		var cell: Array = notes[step] if notes[step] is Array else []
		if cell.has(pitch):
			cell.erase(pitch)
			_sel_step = step if not cell.is_empty() else -1
		else:
			cell.append(pitch)
			_sel_step = step
		notes[step] = cell
		if cell.is_empty():
			lens[step] = 1
			vels[step] = 100
		else:
			lens[step] = clampi(_new_len, 1, 8)
			vels[step] = clampi(_new_vel, 1, 127)
		return true)
	if ok and step >= 0:
		_set_active_bar(int(step / BAR_STEPS), false)
		var tracks: Array = _tracks()
		if _current_track >= 0 and _current_track < tracks.size():
			var trc: Dictionary = tracks[_current_track]
			var ncur: Array = trc.get("notes", [])
			if step < ncur.size():
				var cell2: Array = MusicStudio._note_list(ncur[step])
				if not cell2.is_empty():
					_audition(str(trc.get("instrument", "pluck")), cell2)


func _on_note_clicked(step: int, pitch: String = "") -> void:
	_sel_step = step
	if step >= 0:
		_set_active_bar(int(step / BAR_STEPS), false)
	var tracks: Array = _tracks()
	if _current_track >= 0 and _current_track < tracks.size():
		var tr: Dictionary = tracks[_current_track]
		var notes: Array = tr.get("notes", [])
		if step >= 0 and step < notes.size():
			var cell: Array = MusicStudio._note_list(notes[step])
			if not cell.is_empty():
				var inst := str(tr.get("instrument", "pluck"))
				_building = true
				_sync_track_controls()
				_building = false
				piano_roll.set_selected(step)
				_audition(inst, cell)


func _on_note_right_clicked(step: int, pitch: String = "") -> void:
	_edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, 128)
		var tr2: Dictionary = p["tracks"][_current_track]
		_ensure_arrays(tr2, st)
		if step < 0 or step >= st:
			return false
		var cell: Array = tr2["notes"][step] if tr2["notes"][step] is Array else []
		if pitch != "" and cell.has(pitch):
			cell.erase(pitch)
		else:
			cell.clear()
		tr2["notes"][step] = cell
		if cell.is_empty():
			tr2["lens"][step] = 1
			tr2["vels"][step] = 100
			if _sel_step == step:
				_sel_step = -1
		return true)


func _on_note_drag_committed(step: int, new_step: int, new_len: int, pitch: String = "") -> void:
	var new_sel: int = new_step
	_edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, 128)
		var tr2: Dictionary = p["tracks"][_current_track]
		_ensure_arrays(tr2, st)
		var notes: Array = tr2["notes"]
		var lens: Array = tr2["lens"]
		var vels: Array = tr2["vels"]
		if step < 0 or step >= st:
			return false
		var src_cell: Array = notes[step] if notes[step] is Array else []
		if src_cell.is_empty():
			return false
		# 拖拽单个音（和弦里只移动点中的那个音）
		var move_pitch: String = pitch if pitch != "" and src_cell.has(pitch) else str(src_cell[0])
		var ln: int = clampi(new_len, 1, MusicStudio.MAX_NOTE_LEN)
		if new_step != step:
			if new_step < 0 or new_step >= st:
				return false
			ln = mini(ln, st - new_step)
			var dst_cell: Array = notes[new_step] if notes[new_step] is Array else []
			if not dst_cell.has(move_pitch):
				dst_cell.append(move_pitch)
			notes[new_step] = dst_cell
			lens[new_step] = ln
			vels[new_step] = vels[step]
			src_cell.erase(move_pitch)
			notes[step] = src_cell
			if src_cell.is_empty():
				lens[step] = 1
				vels[step] = 100
		else:
			lens[step] = mini(ln, st - step)
		return true)
	_sel_step = new_sel
	refresh_from_model()


## 旧「时值」按钮入口（保留兼容旧测试）：设为新音符步长；已选中音符时同时套用到它。
func _on_len_pressed(lv: int) -> void:
	_set_new_len(lv)
	if _sel_step >= 0:
		if _apply_len_to_selected(lv):
			notify.emit("选中音符时值：%d 步" % _new_len)
			return
	notify.emit("新音符步长：%d 步" % _new_len)


## 设置「新音符步长」（1–16 步）：卷帘上方「步长 − N ＋」与「时值」按钮都走这里。
func _set_new_len(lv: int) -> void:
	_new_len = clampi(lv, 1, 16)
	if piano_roll != null and is_instance_valid(piano_roll):
		piano_roll.set_step_len(_new_len)
	_update_len_buttons()


## 当前选中的音符时值（没选中 / 鼓轨 返回 -1）。
func _selected_note_len() -> int:
	if app == null or _sel_step < 0:
		return -1
	var tracks: Array = _tracks()
	if _current_track < 0 or _current_track >= tracks.size():
		return -1
	var tr: Dictionary = tracks[_current_track]
	if str(tr.get("instrument", "pluck")) == "drumkit":
		return -1
	var notes: Array = tr.get("notes", [])
	var lens: Array = tr.get("lens", [])
	if _sel_step >= notes.size() or MusicStudio._note_list(notes[_sel_step]).is_empty():
		return -1
	return clampi(int(lens[_sel_step]) if _sel_step < lens.size() else 1, 1, MusicStudio.MAX_NOTE_LEN)


func _update_len_buttons() -> void:
	for lv in len_buttons.keys():
		var b = len_buttons[lv]
		if b == null or not is_instance_valid(b):
			continue
		if int(lv) == _new_len:
			UIKit.set_tab_active(b)
		else:
			UIKit.set_tab_inactive(b)
	if len_row_hint != null and is_instance_valid(len_row_hint):
		len_row_hint.text = "新音符按 %d 步画；卷帘上方「步长 − ＋」可微调，选中音符后改的是它的时值" % _new_len
	var sl: int = _selected_note_len()
	if step_len_lbl != null and is_instance_valid(step_len_lbl):
		if sl > 0:
			step_len_lbl.text = "%d 步·所选" % sl
			step_len_lbl.add_theme_color_override("font_color", Color("#FFCF7A"))
		else:
			step_len_lbl.text = "%d 步" % _new_len
			step_len_lbl.add_theme_color_override("font_color", UIKit.ACCENT)
	if step_len_hint != null and is_instance_valid(step_len_hint):
		if sl > 0:
			step_len_hint.text = "正在微调所选音符（%d 步）：± 改它；点空白处取消选择" % sl
		else:
			step_len_hint.text = "新音符时值；点已有音符后用 ± 微调它（拖右缘也行）"
	if del_note_top_btn != null and is_instance_valid(del_note_top_btn):
		del_note_top_btn.disabled = _sel_step < 0


## 卷帘上方「步长 − / ＋」：有选中音符 → 微调它的时值；没选中 → 改新音符步长。
func _on_step_len_step(delta: int) -> void:
	if _building or app == null:
		return
	var sl: int = _selected_note_len()
	if sl > 0 and _sel_step >= 0:
		var want: int = clampi(sl + delta, 1, MusicStudio.MAX_NOTE_LEN)
		if want == sl:
			notify.emit("时值已到%d（%d 步）" % ["上限" if delta > 0 else "下限", sl])
			return
		if _apply_len_to_selected(want):
			notify.emit("所选音符时值：%d 步" % _selected_note_len())
		else:
			notify.emit("右边被已有音符或小节末尾挡住了，没法加长")
		_update_len_buttons()
		return
	var nv: int = clampi(_new_len + delta, 1, 16)
	if nv == _new_len:
		notify.emit("新音符步长已到%s（%d 步）" % ["上限 16" if delta > 0 else "下限 1", _new_len])
		return
	_set_new_len(nv)
	notify.emit("新音符步长：%d 步（画一下就是 %d 格，往右补空位、遇已有音符停）" % [nv, nv])


## 给选中音符套用时值。加长时遇到右边同音高已有音符 / 小节末尾 → 失败（不吞已有音符）。
func _apply_len_to_selected(lv: int) -> bool:
	if _building or _sel_step < 0 or app == null:
		return false
	var tracks: Array = _tracks()
	if _current_track < 0 or _current_track >= tracks.size():
		return false
	if str(tracks[_current_track].get("instrument", "pluck")) == "drumkit":
		notify.emit("鼓轨的格子固定 1 步，没有时值可调")
		return false
	var target_step: int = _sel_step
	var ok: bool = _edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, 128)
		var ti: int = clampi(_current_track, 0, maxi(0, p.get("tracks", []).size() - 1))
		var tr2: Dictionary = p["tracks"][ti]
		_ensure_arrays(tr2, st)
		if target_step < 0 or target_step >= st:
			return false
		var cell: Array = MusicStudio._note_list(tr2["notes"][target_step])
		if cell.is_empty():
			return false
		var old_l: int = int(tr2["lens"][target_step])
		var nl: int = clampi(lv, 1, mini(MusicStudio.MAX_NOTE_LEN, st - target_step))
		if nl == old_l:
			return false
		if nl > old_l:
			for k in range(target_step + 1, mini(st, target_step + nl)):
				if MusicStudio._note_list(tr2["notes"][k]).has(str(cell[0])):
					return false
		tr2["lens"][target_step] = nl
		return true)
	if ok:
		_sel_step = target_step
	return ok


## 兼容旧测试 / 对话预览：按 LEN_OPTS 下标（0→1 步, 1→2 步, 2→3 步, 3→4 步…）修改所选音符时值。
func _on_len_selected(idx: int) -> void:
	if idx < 0 or idx >= LEN_OPTS.size():
		return
	var lv: int = int(LEN_OPTS[idx])
	_set_new_len(lv)
	if not _building and _sel_step >= 0:
		_apply_len_to_selected(lv)


func _on_vel_changed(v: float) -> void:
	_new_vel = clampi(int(v), 1, 127)
	if _building or _sel_step < 0:
		return
	var target_step: int = _sel_step
	_edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, 128)
		var tr2: Dictionary = p["tracks"][_current_track]
		_ensure_arrays(tr2, st)
		if target_step < 0 or target_step >= st or MusicStudio._note_list(tr2["notes"][target_step]).is_empty():
			return false
		tr2["vels"][target_step] = _new_vel
		return true)


func _on_delete_selected() -> void:
	if _sel_step < 0:
		notify.emit("先点选一个音符")
		return
	_on_note_right_clicked(_sel_step)


# ---------------------------------------------------------------------------
# 步数 / 速度 / 摇摆
# ---------------------------------------------------------------------------

func _request_steps(target: int) -> void:
	if _building or app == null:
		return
	var cur: int = clampi(int(_pattern().get("steps", 16)), 16, 128)
	if cur == target:
		refresh_from_model()
		return
	if target < cur:
		var has_tail := false
		for tr in _tracks():
			var notes: Array = tr.get("notes", [])
			for i in range(target, notes.size()):
				if notes[i] != null:
					has_tail = true
					break
			if has_tail:
				break
		if has_tail:
			_pending_trim_steps = target
			trim_dialog.title = "改为 %d 步" % target
			trim_dialog.dialog_text = "第 %d–%d 步（%d 小节之后）还有音符，切到 %d 步会丢弃这些音符。继续吗？" % [target + 1, cur, int(target / BAR_STEPS), target]
			trim_dialog.ok_button_text = "丢弃并切到 %d 步" % target
			trim_dialog.popup_centered()
			return
	_apply_steps(target)


func _on_trim_confirmed() -> void:
	var target: int = _pending_trim_steps if _pending_trim_steps > 0 else 16
	_pending_trim_steps = 0
	_apply_steps(target)


func _apply_steps(target: int) -> void:
	_stop_play()
	_edit_pattern(func(p):
		p["steps"] = target
		for tr in p.get("tracks", []):
			var inst := str(tr.get("instrument", "pluck"))
			var notes = tr.get("notes", [])
			var lens = tr.get("lens", [])
			var vels = tr.get("vels", [])
			if not (notes is Array):
				notes = []
			if not (lens is Array):
				lens = []
			if not (vels is Array):
				vels = []
			while notes.size() < target:
				notes.append(null)
			while lens.size() < target:
				lens.append(2 if inst == "pad" else 1)
			while vels.size() < target:
				vels.append(100)
			notes.resize(target)
			lens.resize(target)
			vels.resize(target)
			tr["notes"] = notes
			tr["lens"] = lens
			tr["vels"] = vels
		return true)
	_sel_step = -1
	refresh_from_model()


# ---------------------------------------------------------------------------
# 小节操作（每小节 16 步）
# ---------------------------------------------------------------------------

func _on_bar_selected(idx: int) -> void:
	_active_bar = clampi(idx, 0, maxi(0, int(clampi(int(_pattern().get("steps", 16)), 16, 128) / BAR_STEPS) - 1))
	_scroll_to_bar(_active_bar)


func _set_active_bar(b: int, scroll: bool = false) -> void:
	var bars: int = maxi(1, int(clampi(int(_pattern().get("steps", 16)), 16, 128) / BAR_STEPS))
	_active_bar = clampi(b, 0, bars - 1)
	_restyle_bars()
	if scroll:
		_scroll_to_bar(_active_bar)


func _on_copy_bar() -> void:
	var st: int = clampi(int(_pattern().get("steps", 16)), 16, 128)
	var b: int = clampi(_active_bar, 0, maxi(0, int(st / BAR_STEPS) - 1))
	var tracks: Array = _tracks()
	if _current_track < 0 or _current_track >= tracks.size():
		return
	var tr: Dictionary = tracks[_current_track]
	var base: int = b * BAR_STEPS
	var notes: Array = tr.get("notes", [])
	var lens: Array = tr.get("lens", [])
	var vels: Array = tr.get("vels", [])
	var cn: Array = []
	var cl: Array = []
	var cv: Array = []
	for i in range(BAR_STEPS):
		var idx: int = base + i
		cn.append(MusicStudio._note_list(notes[idx] if idx < notes.size() else null).duplicate())
		cl.append(int(lens[idx]) if idx < lens.size() else 1)
		cv.append(int(vels[idx]) if idx < vels.size() else 100)
	_bar_clip = {"notes": cn, "lens": cl, "vels": cv, "bar": b, "track": _current_track}
	notify.emit("已复制第 %d 小节" % (b + 1))


func _on_paste_bar() -> void:
	if _bar_clip.is_empty():
		notify.emit("先复制一个小节")
		return
	var target_bar: int = _active_bar
	var clip: Dictionary = _bar_clip.duplicate(true)
	var ok: bool = _edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, 128)
		var tr2: Dictionary = p["tracks"][_current_track]
		_ensure_arrays(tr2, st)
		var inst := str(tr2.get("instrument", "pluck"))
		var drum_rows: Array = tr2.get("rows", [])
		var base: int = target_bar * BAR_STEPS
		for i in range(BAR_STEPS):
			var idx: int = base + i
			if idx >= st:
				break
			var nv: Array = MusicStudio._note_list(clip["notes"][i])
			if inst == "drumkit":
				var kept: Array = []
				for d in nv:
					if str(d) in drum_rows:
						kept.append(str(d))
				nv = kept
			tr2["notes"][idx] = nv
			tr2["lens"][idx] = clampi(int(clip["lens"][i]), 1, mini(8, st - idx))
			tr2["vels"][idx] = clampi(int(clip["vels"][i]), 1, 127)
		return true)
	if ok:
		_sel_step = -1
		notify.emit("已粘贴到第 %d 小节" % (target_bar + 1))


func _on_clear_bar() -> void:
	var target_bar: int = _active_bar
	var ok: bool = _edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, 128)
		var tr2: Dictionary = p["tracks"][_current_track]
		_ensure_arrays(tr2, st)
		var inst := str(tr2.get("instrument", "pluck"))
		var dl: int = 2 if inst == "pad" else 1
		var base: int = target_bar * BAR_STEPS
		for i in range(BAR_STEPS):
			var idx: int = base + i
			if idx >= st:
				break
			tr2["notes"][idx] = []
			tr2["lens"][idx] = dl
			tr2["vels"][idx] = 100
		return true)
	if ok:
		_sel_step = -1
		notify.emit("已清空第 %d 小节" % (target_bar + 1))


func _on_fill_drum_bar() -> void:
	if _current_track < 0 or _current_track >= _tracks().size():
		return
	if str(_tracks()[_current_track].get("instrument", "")) != "drumkit":
		notify.emit("「基础鼓点」只作用于鼓组轨道")
		return
	var target_bar: int = _active_bar
	var ok: bool = _edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, 128)
		var tr2: Dictionary = p["tracks"][_current_track]
		_ensure_arrays(tr2, st)
		var drum_rows: Array = tr2.get("rows", [])
		if drum_rows.is_empty():
			return false
		var base: int = target_bar * BAR_STEPS
		for i in range(BAR_STEPS):
			var idx: int = base + i
			if idx >= st:
				break
			tr2["notes"][idx] = []
			tr2["lens"][idx] = 1
			tr2["vels"][idx] = 100
		for cfg in [[0, "kick", 112], [8, "kick", 112], [4, "snare", 104], [12, "snare", 104], [2, "hat", 82], [6, "hat", 76], [10, "hat", 82], [14, "hat", 76], [7, "rim", 70], [15, "rim", 66]]:
			var step_i: int = base + int(cfg[0])
			var dr := str(cfg[1])
			if step_i < st and dr in drum_rows:
				var dcell: Array = tr2["notes"][step_i] if tr2["notes"][step_i] is Array else []
				if not dcell.has(dr):
					dcell.append(dr)
				tr2["notes"][step_i] = dcell
				tr2["vels"][step_i] = clampf(int(cfg[2]), 1, 127)
		return true)
	if ok:
		notify.emit("已给第 %d 小节填入基础鼓点" % (target_bar + 1))


func _on_bpm_changed(v: float) -> void:
	if _building or app == null:
		return
	_edit_pattern(func(p):
		p["bpm"] = int(v)
		return true)


func _on_swing_changed(v: float) -> void:
	if _building or app == null:
		return
	_edit_pattern(func(p):
		p["swing"] = clampf(v, 0.0, 60.0)
		return true)


func _on_load_demo() -> void:
	_stop_play()
	_hist.append(app.music.pattern.duplicate(true))
	if _hist.size() > HIST_MAX:
		_hist.pop_front()
	_fut.clear()
	_commit_pattern(app.music.default_pattern(_project_mode()))
	_current_track = 0
	_sel_step = -1
	_active_bar = 0
	_play_slot = 0
	_open_main = true
	_arrange_sel_clip = -1
	_arrange_sel_src = 0
	_arrange_play_step = -1
	_bottom_mode = "inst"
	refresh_from_model()
	_scroll_track_view()
	notify.emit("已载入示例编曲")


# ---------------------------------------------------------------------------
# 键盘快捷键（仅配乐页可见且焦点不在输入框/按钮上时）
# ---------------------------------------------------------------------------

func _shortcut_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _building or app == null:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).keycode == KEY_ESCAPE and is_fullscreen:
		fullscreen_requested.emit(false)
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	var fo: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if fo is LineEdit or fo is TextEdit or fo is BaseButton or fo is SpinBox:
		return
	if k.ctrl_pressed or k.meta_pressed:
		if k.keycode == KEY_Z:
			if k.shift_pressed:
				_on_redo()
			else:
				_on_undo()
			get_viewport().set_input_as_handled()
		elif k.keycode == KEY_Y:
			_on_redo()
			get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_SPACE:
		_toggle_play()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# 兼容旧测试 / 对话预览的格子切换（按行索引）
# ---------------------------------------------------------------------------

func _toggle_cell(row_idx: int, step: int) -> void:
	if app == null:
		return
	if _building:
		return
	_stop_play()
	var p: Dictionary = app.music.pattern.duplicate(true)
	var st: int = clampi(int(p.get("steps", 16)), 16, 128)
	var tracks: Array = p.get("tracks", [])
	if _current_track < 0 or _current_track >= tracks.size():
		return
	var tr2: Dictionary = tracks[_current_track]
	_ensure_arrays(tr2, st)
	var rows: Array = tr2.get("rows", [])
	if row_idx < 0 or row_idx >= rows.size() or step < 0 or step >= st:
		return
	var pitch := str(rows[row_idx])
	var cell: Array = tr2["notes"][step] if tr2["notes"][step] is Array else []
	if cell.has(pitch):
		cell.erase(pitch)
	else:
		cell.append(pitch)
	tr2["notes"][step] = cell
	if cell.is_empty():
		tr2["lens"][step] = 1
		tr2["vels"][step] = 100
	else:
		tr2["lens"][step] = _default_note_len(str(tr2.get("instrument", "pluck")))
		tr2["vels"][step] = _new_vel
	_hist.append(app.music.pattern.duplicate(true))
	if _hist.size() > HIST_MAX:
		_hist.pop_front()
	_fut.clear()
	_commit_pattern(p)
	refresh_from_model()


# ---------------------------------------------------------------------------
# 播放
# ---------------------------------------------------------------------------

func _pattern_key(song_mode: bool) -> String:
	return JSON.stringify(app.music.pattern) + ("|song" if song_mode else "|pattern")


func _toggle_play() -> void:
	if playing:
		_stop_play()
		return
	if app == null:
		return
	var song_mode: bool = _is_song_mode()
	var key: String = _pattern_key(song_mode)
	if _rendering:
		if _render_want_play:
			_cancel_render()
		else:
			# 后台预览渲染中：升级为「渲染完立即播放」
			_render_want_play = true
			if play_btn != null:
				play_btn.text = "取消"
			if status_lbl != null:
				status_lbl.text = "正在生成音频…（后台渲染，不影响编辑）"
		return
	if _stream_cache != null and _stream_cache_key == key:
		_begin_play(_stream_cache, _peaks_cache, song_mode)
		return
	_start_render(song_mode, key, true)


## 在后台线程离线渲染音频、左右声道峰值与波形；want_play=true 时完成后立即播放，否则只静默更新波形与缓存。
func _start_render(song_mode: bool, key: String, want_play: bool) -> void:
	if app == null:
		return
	_render_gen += 1
	var gen: int = _render_gen
	_rendering = true
	_render_want_play = want_play
	if want_play:
		if play_btn != null:
			play_btn.text = "取消"
		if status_lbl != null:
			status_lbl.text = "正在生成音频…（后台渲染，不影响编辑）"
	var snapshot: Dictionary = app.music.pattern.duplicate(true)
	var p_dir: String = app.music.store_path.get_base_dir()
	var job := func() -> Dictionary:
		var ms = MusicStudio.new(p_dir)
		ms.pattern = snapshot
		var stream: AudioStreamWAV = ms.render_song_stream() if song_mode else ms.render_stream()
		var total: int = ms.song_total_steps() if song_mode else clampi(int(snapshot.get("steps", 16)), 16, 128)
		var peaks: PackedFloat32Array = ms.stream_peaks(stream, total, 4)
		var lr: Array = ms.stream_waveform_lr(stream, 400)
		return {"gen": gen, "key": key, "song": song_mode, "stream": stream, "peaks": peaks, "wave_l": lr[0], "wave_r": lr[1], "total": total, "want_play": want_play}
	var t := Thread.new()
	var err: int = t.start(job)
	if err != OK:
		_rendering = false
		_render_want_play = false
		if play_btn != null:
			play_btn.text = "播放"
		if want_play and status_lbl != null:
			status_lbl.text = "无法创建渲染线程（%d）" % err
		return
	_render_threads.append(t)
	set_process(true)


func _cancel_render() -> void:
	if not _rendering:
		return
	_rendering = false
	_render_want_play = false
	_render_gen += 1
	if play_btn != null:
		play_btn.text = "播放"
	if status_lbl != null:
		status_lbl.text = "已取消生成音频"
	if _preview_timer != null:
		_preview_timer.start()


func _schedule_preview() -> void:
	if _preview_timer == null or app == null:
		return
	_preview_timer.start()


func _on_preview_timeout() -> void:
	if app == null or playing or _rendering:
		return
	var song_mode: bool = _is_song_mode()
	var key: String = _pattern_key(song_mode)
	if _wave_key == key and _stream_cache != null:
		return
	_start_render(song_mode, key, false)


func _process(_delta: float) -> void:
	if _render_threads.is_empty():
		set_process(false)
		return
	var i: int = _render_threads.size() - 1
	while i >= 0:
		var t: Thread = _render_threads[i]
		if t != null and t.is_started() and not t.is_alive():
			var res = t.wait_to_finish()
			_render_threads.remove_at(i)
			if typeof(res) == TYPE_DICTIONARY and int(res.get("gen", -1)) == _render_gen and _rendering:
				_rendering = false
				var want: bool = bool(res.get("want_play", false)) and _render_want_play
				_render_want_play = false
				_stream_cache = res["stream"]
				_stream_cache_key = str(res.get("key", ""))
				_peaks_cache = res["peaks"]
				_wave_cache = res.get("wave_l", PackedFloat32Array())
				_wave_r_cache = res.get("wave_r", PackedFloat32Array())
				_wave_total = int(res.get("total", 16))
				_wave_key = _stream_cache_key
				if waveform != null and is_instance_valid(waveform):
					waveform.set_grid(_wave_total, BAR_STEPS)
					waveform.set_wave_lr(_wave_cache, _wave_r_cache, _wave_key, _wave_total)
				if want:
					_begin_play(_stream_cache, _peaks_cache, bool(res.get("song", false)))
		i -= 1
	if _render_threads.is_empty():
		set_process(false)


func _begin_play(stream: AudioStreamWAV, peaks: PackedFloat32Array, song_mode: bool) -> void:
	if app == null or stream == null:
		return
	player.stream = stream
	player.play()
	playing = true
	play_btn.text = "停止"
	_play_song_mode = song_mode
	_play_steps_per_pat = clampi(int(app.music.pattern.get("steps", 16)), 16, 128)
	_play_total_steps = app.music.song_total_steps() if song_mode else _play_steps_per_pat
	_loop_dur = maxf(float(stream.loop_end) / float(stream.mix_rate), 0.05)
	_play_peaks = peaks
	_play_sub = 4
	_play_t0 = Time.get_ticks_msec()
	_play_timer.start()
	piano_roll.set_play_step(-1)
	if meter != null:
		meter.reset()
	if waveform != null and is_instance_valid(waveform):
		waveform.set_play_frac(0.0)
	if song_mode:
		status_lbl.text = "歌曲播放 · %d 个 clip · %d 步 · BPM %d · %.2f 秒" % [app.music.playlist_clips().size(), _play_total_steps, int(app.music.pattern.get("bpm", 108)), _loop_dur]
	else:
		status_lbl.text = "循环播放 · BPM %d · 摇摆 %d%% · %d 步 · %.2f 秒" % [int(app.music.pattern.get("bpm", 108)), int(app.music.pattern.get("swing", 0)), _play_steps_per_pat, _loop_dur]


func _stop_play() -> void:
	if _rendering:
		_rendering = false
		_render_want_play = false
		_render_gen += 1
	if _play_timer != null and not _play_timer.is_stopped():
		_play_timer.stop()
	if playing:
		player.stop()
		playing = false
	if play_btn != null:
		play_btn.text = "播放"
	if piano_roll != null:
		piano_roll.set_play_step(-1)
	if arrange_view != null and is_instance_valid(arrange_view):
		arrange_view.set_play_step(-1)
	if drum_pad != null and is_instance_valid(drum_pad):
		drum_pad.set_play_step(-1)
	_arrange_play_step = -1
	if meter != null:
		meter.reset()
	if waveform != null and is_instance_valid(waveform):
		waveform.clear_playhead()


func _follow_playhead(step: int) -> void:
	if grid_scroll == null or piano_roll == null:
		return
	var cw: float = piano_roll._cell_w()
	var lw: float = piano_roll.label_w()
	var sx: float = lw + float(step) * cw
	var view_x: float = float(grid_scroll.scroll_horizontal)
	var view_w: float = maxf(grid_scroll.size.x, 200.0)
	if sx < view_x + lw or sx + cw > view_x + view_w - 6.0:
		grid_scroll.scroll_horizontal = int(maxf(0.0, sx - lw + 2.0))


func _update_stereo_meter(pos: float, step_sec: float) -> void:
	if meter == null or _play_peaks.is_empty():
		return
	var step_pos: float = pos / maxf(step_sec, 0.001)
	var gi: int = int(step_pos)
	var frac: float = step_pos - floor(step_pos)
	var sub_i: int = clampi(int(frac * float(_play_sub)), 0, _play_sub - 1)
	var idx: int = (gi * _play_sub + sub_i) * 2
	if idx + 1 < _play_peaks.size():
		meter.set_levels(_play_peaks[idx], _play_peaks[idx + 1])


func _on_play_tick() -> void:
	if not playing or piano_roll == null:
		return
	var elapsed: float = float(Time.get_ticks_msec() - _play_t0) / 1000.0
	var pos: float = fmod(elapsed, maxf(_loop_dur, 0.05))
	var p: Dictionary = app.music.pattern
	var bpm: float = maxf(float(p.get("bpm", 108)), 20.0)
	var step_sec: float = 60.0 / bpm / 4.0
	_update_stereo_meter(pos, step_sec)
	if waveform != null and is_instance_valid(waveform):
		waveform.set_play_frac(clampf(pos / maxf(_loop_dur, 0.05), 0.0, 1.0))
	var st: int = clampi(int(p.get("steps", 16)), 16, 128)
	if _play_song_mode:
		# 整首编排：Main 行播放头走全局步；鼓分区与（打开某个调时的）卷帘跟着走
		var total: int = maxi(_play_total_steps, 1)
		var gstep: int = int(pos / step_sec) % total
		_arrange_play_step = gstep
		if arrange_view != null and is_instance_valid(arrange_view):
			arrange_view.set_play_step(gstep)
		if drum_pad != null and is_instance_valid(drum_pad):
			drum_pad.set_play_step(gstep % st)
		if _open_main:
			piano_roll.set_play_step(-1)
		else:
			piano_roll.set_play_step(gstep % st)
		var clips: Array = app.music.playlist_clips(p)
		var cur: int = -1
		for i in range(clips.size()):
			var c: Dictionary = clips[i]
			if gstep >= int(c.get("start", 0)) and gstep < int(c.get("start", 0)) + int(c.get("len", BAR_STEPS)):
				cur = i
				break
		var who := ""
		if cur >= 0:
			who = " · " + _pat_display_name(int(clips[cur].get("pat", 0)))
		status_lbl.text = "歌曲 · 第 %d 小节 · 步 %d/%d%s · BPM %d" % [int(gstep / BAR_STEPS) + 1, gstep % BAR_STEPS + 1, BAR_STEPS, who, int(bpm)]
		return
	# 单 pattern 循环（打开某个调 = 只循环这个调）
	var step: int = int(pos / step_sec) % st
	piano_roll.set_play_step(step)
	if not _open_main:
		_follow_playhead(step)
	if drum_pad != null and is_instance_valid(drum_pad):
		drum_pad.set_play_step(step)
	if arrange_view != null and is_instance_valid(arrange_view):
		arrange_view.set_play_step(-1)


# ---------------------------------------------------------------------------
# 导出
# ---------------------------------------------------------------------------

func _abs_export_path(raw: String, ext: String) -> String:
	var p := raw.strip_edges()
	if p == "":
		p = "res://audio/theme." + ext
	if p.begins_with("res://") or p.begins_with("user://"):
		return ProjectSettings.globalize_path(p)
	return Util.canonical_path(p, app.project_root)


func _on_export() -> void:
	_stop_play()
	var raw := export_edit.text.strip_edges()
	if raw == "":
		raw = "res://audio/theme.wav"
		export_edit.text = raw
	if not raw.to_lower().ends_with(".wav"):
		status_lbl.text = "导出路径必须以 .wav 结尾"
		notify.emit("导出路径需要 .wav 结尾")
		return
	var abs_path := _abs_export_path(raw, "wav")
	var res: Dictionary = app.music.export_wav(abs_path, _is_song_mode())
	if not bool(res.get("ok", false)):
		status_lbl.text = "导出失败：" + str(res.get("error", ""))
		notify.emit("导出失败")
		return
	app.notify_files_changed()
	var scope_txt: String = "整首编排" if _is_song_mode() else ("当前调 " + _pat_display_name(int(_pattern().get("active_pattern", 0))))
	status_lbl.text = "已导出 %s · %s · %.2f 秒" % [raw, Util.format_bytes(int(res.get("size", 0))), float(res.get("duration_sec", 0.0))]
	notify.emit("WAV 已导出（%s）：%s" % [scope_txt, raw])


func _on_export_midi() -> void:
	_stop_play()
	var raw := export_edit.text.strip_edges()
	if raw == "":
		raw = "res://audio/theme.wav"
	var base := raw.get_basename()
	if base == "":
		base = "res://audio/theme"
	var mid_raw := base + ".mid"
	var abs_path := _abs_export_path(mid_raw, "mid")
	var res: Dictionary = app.music.export_midi(abs_path, _is_song_mode())
	if not bool(res.get("ok", false)):
		status_lbl.text = "MIDI 导出失败：" + str(res.get("error", ""))
		notify.emit("MIDI 导出失败")
		return
	app.notify_files_changed()
	var scope_txt: String = "整首编排" if _is_song_mode() else ("当前调 " + _pat_display_name(int(_pattern().get("active_pattern", 0))))
	status_lbl.text = "已导出 %s · %s · %d 轨" % [mid_raw, Util.format_bytes(int(res.get("size", 0))), int(res.get("tracks", 0))]
	notify.emit("MIDI 已导出（%s）：%s" % [scope_txt, mid_raw])

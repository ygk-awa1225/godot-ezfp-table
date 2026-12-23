# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends VBoxContainer
## 顶栏「配乐」主屏幕：芯片音序器工作台（独立原创实现）。
## 多轨（最多 8 轨）步进音序：每轨独立乐器（13 种含采样器）/和弦类型/混音/效果链；Pattern 库与 Playlist 歌曲编排；
## 16–2048 自由步（长度可无限延长）、BPM、摇摆、主音量；完整 MIDI 0–127 音域卷帘 + 鼓组 16 件；
## 点击/拖动加音符、长按删除、播放头跟随、力度/时值/移调、自由鼓点填充；
## Main 主旋律与「乐段 N 旋律」统一轨道行，按住拖入；属性抽屉自下向上展开，不挡右侧视野。
## 撤销/重做、空格播放、Ctrl+Z/Y、试听单音、导出 44.1k 立体声 WAV 与标准 MIDI。与 AI 共用同一份 pattern。

const UIKit = preload("res://addons/tablet_forge_core/ui/ui_kit.gd")
const Util = preload("res://addons/tablet_forge_core/core/util.gd")
const MusicStudio = preload("res://addons/tablet_forge_core/core/music_studio.gd")
const PianoRoll = preload("res://addons/tablet_forge_music/ui/piano_roll.gd")
const StereoMeter = preload("res://addons/tablet_forge_music/ui/stereo_meter.gd")
const WaveformView = preload("res://addons/tablet_forge_music/ui/waveform_view.gd")
const WavePreview = preload("res://addons/tablet_forge_music/ui/wave_preview.gd")
const ArrangeView = preload("res://addons/tablet_forge_music/ui/arrange_view.gd")
const EnvGraph = preload("res://addons/tablet_forge_music/ui/env_graph.gd")

signal notify(text: String)
signal fullscreen_requested(on: bool)

const TRACK_COLORS := [Color("#4FA8E0"), Color("#9CC2FF"), Color("#D7B8FF"), Color("#F2B84B"), Color("#FF9FB2"), Color("#8FE3C0"), Color("#7FD0FF"), Color("#E8C27A")]
const INST_OPTS := [["pluck", "拨弦 pluck"], ["bass", "贝斯 bass"], ["pad", "柔和 pad"], ["sine", "正弦 sine"], ["triangle", "三角 tri"], ["square", "方波 square"], ["saw", "锯齿 saw"], ["pulse25", "脉冲25% pulse"], ["pulse12", "脉冲12% pulse"], ["bell", "钟琴 bell"], ["organ", "风琴 organ"], ["lead", "主音 lead"], ["chipbass", "芯片贝斯 chipbass"], ["sub", "次低音 sub"], ["fm", "电钢 fm"], ["brass", "铜管 brass"], ["strings", "弦乐 strings"], ["flute", "长笛 flute"], ["marimba", "马林巴 marimba"], ["koto", "古筝 koto"], ["noise", "噪声 noise"], ["drumkit", "鼓组 drums"], ["sampler", "采样器 sampler"]]
const FX_OPTS := [["reverb", "混响", "混响空间感（循环尾音回卷）"], ["drive", "失真", "软削波过载，给 8bit 音色加颗粒"], ["crush", "降位", "位深与采样率降级，8bit 脏化"], ["chorus", "合唱", "调制延迟加厚音色"], ["comp", "压缩", "动态压缩并提升响度"], ["hp", "高通", "切掉低频，让混音更干净"]]
const MFX_OPTS := [["reverb", "主混响", "整首混响（母带级）"], ["drive", "主失真", "整首过载"], ["crush", "主降位", "整首降位（lo-fi / 8bit 母带）"], ["comp", "主压缩", "整首动态压缩"]]
const CHORD_OPTS := [["off", "单音"], ["major", "大三和弦"], ["minor", "小三和弦"], ["maj7", "大七和弦"], ["min7", "小七和弦"], ["sus4", "挂四和弦"], ["power", "五度强力和弦"], ["octave", "八度叠加"]]
const CHIP_INST_OPTS := [["square", "方波 square"], ["pulse25", "脉冲25% pulse"], ["pulse12", "脉冲12% pulse"], ["triangle", "三角 tri"], ["saw", "锯齿 saw"], ["lead", "主音 lead"], ["chipbass", "芯片贝斯 chipbass"], ["noise", "噪声 noise"], ["drumkit", "鼓组 drums"]]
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
## Pattern chip 行（取代下拉）
var patterns_row: HBoxContainer
var _pat_buttons: Array = []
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
# ---- 右侧属性检查器（横向折叠；内部按节手风琴展开）----
## 底部属性抽屉页签：方向改回「自下向上」纵向折叠，不再占用右侧视野。
const INSPECTOR_TABS := [
	["inst", "音色"], ["track", "轨道"], ["env", "包络"],
	["scale", "调式"], ["mix", "混音"], ["fx", "效果"],
	["loop", "循环"], ["export", "导出"]
]
var inspector: PanelContainer
var inspector_scroll: ScrollContainer
var inspector_sections: VBoxContainer
var inspector_rail: HBoxContainer
var inspector_rail_btns: Dictionary = {}
var inspector_headers: Dictionary = {}
var inspector_bodies: Dictionary = {}
var _insp_open: bool = false
var _insp_section: String = "inst"
var inspector_close_btn: Button
var _insp_collapsed_width: int = -1
# ---- 折叠：左侧轨栏（横向）与顶部编排（纵向）----
var rack_fold_btn: Button
var rack_body: VBoxContainer
var _rack_collapsed: bool = false
var seq_fold_btn: Button
var arrange_body: VBoxContainer
var _seq_collapsed: bool = false
# ---- 新机制控件：节拍器 / 包络 / 调式 / 循环 ----
var pitch_slider: HSlider
var pitch_lbl: Label
var _pitch_manual: bool = false

var metro_btn: Button
var metro_player: AudioStreamPlayer
var _metro_on: bool = false
var _metro_click: AudioStreamWAV
var _metro_accent: AudioStreamWAV
var _metro_beat_idx: int = -1
var _play_loop_start_sec: float = 0.0
var _play_stream_dur: float = 1.0
var env_graph
var env_atk_slider: HSlider
var env_atk_lbl: Label
var env_rel_slider: HSlider
var env_rel_lbl: Label
var env_vib_slider: HSlider
var env_vib_lbl: Label
var env_rate_slider: HSlider
var env_rate_lbl: Label
var env_delay_slider: HSlider
var env_delay_lbl: Label
var scale_key_btns: Dictionary = {}
var scale_type_btns: Dictionary = {}
var scale_lock_btn: Button
var scale_info_lbl: Label
var loop_toggle_btn: Button
var loop_a_btn: Button
var loop_b_btn: Button
var loop_info_lbl: Label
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
var roll_hbar: HScrollBar
var arr_hbar: HScrollBar
var _syncing_hbar: bool = false
var _roll_extend_armed: bool = true
var _arr_extend_armed: bool = true
var _arrange_bars_extra: int = 0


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
	play_btn.tooltip_text = "播放 / 停止（空格）：整首 = 按编排播放；乐段 = 只循环当前乐段；开启循环区间后只循环 A–B"
	play_btn.pressed.connect(_toggle_play)
	top.add_child(play_btn)
	open_btn = MenuButton.new()
	open_btn.text = "main ▾"
	open_btn.custom_minimum_size = Vector2(110, 36)
	open_btn.tooltip_text = "播放范围：整首 = 按 Main 编排播放并编辑当前乐段；乐段 n = 只循环并编辑该乐段（下方卷帘同时显示该乐段）"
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
	export_btn.tooltip_text = "整首：按 Main 的 clip 编排导出整首；乐段：只导出当前乐段（WAV / MIDI 在右侧「导出」里选）"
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
	metro_btn = UIKit.button("节拍", "tab", true, "sine")
	metro_btn.toggle_mode = true
	metro_btn.custom_minimum_size = Vector2(58, 34)
	metro_btn.tooltip_text = "节拍器：播放时每拍响一下（每 16 步第一拍重音）；不影响导出"
	metro_btn.toggled.connect(_on_metro_toggled)
	top.add_child(metro_btn)
	add_child(top)
	add_child(UIKit.hline())

	# 速度 / 摇摆的旧 SpinBox 不再显示在顶栏（速度 / 摇摆底部细状态栏有 ± 按钮）：
	# 保留对象并连信号，供刷新逻辑同步数值；隐藏挂在树上，随视图一起释放，避免脱离场景树泄漏。
	bpm_spin = UIKit.spin_box(40, 240, 1, 108)
	bpm_spin.visible = false
	bpm_spin.value_changed.connect(_on_bpm_changed)
	add_child(bpm_spin)
	swing_spin = UIKit.spin_box(0, 60, 1, 0)
	swing_spin.visible = false
	swing_spin.value_changed.connect(_on_swing_changed)
	add_child(swing_spin)

	# ---------------- 主体：左侧轨道机架 + 编辑区；底部属性抽屉（自下向上纵向折叠）----------------
	var body := UIKit.hbox(8)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(body)

	# 底部横向属性页签栏（常驻一条，点开抽屉向上展开，不挡右侧视野）
	inspector_rail = UIKit.hbox(4)
	inspector_rail.custom_minimum_size = Vector2(0, 44)
	inspector_rail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for item in INSPECTOR_TABS:
		var rkey := str(item[0])
		var rb := UIKit.button(str(item[1]), "tab", true)
		rb.custom_minimum_size = Vector2(64, 40)
		rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rb.add_theme_font_size_override("font_size", 12)
		rb.tooltip_text = "打开底部属性抽屉：「%s」" % str(item[1])
		rb.pressed.connect(_on_inspector_rail.bind(rkey))
		inspector_rail.add_child(rb)
		inspector_rail_btns[rkey] = rb
	add_child(inspector_rail)

	inspector = UIKit.panel(UIKit.CARD, 10, UIKit.BORDER, 1, Vector4(8, 6, 8, 6))
	inspector.custom_minimum_size = Vector2(0, 260)
	inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector.visible = false
	add_child(inspector)
	var ins_v := UIKit.vbox(4)
	inspector.add_child(ins_v)
	var ins_head := UIKit.hbox(4)
	var ins_title := UIKit.label("属性", 12, UIKit.TEXT)
	ins_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ins_head.add_child(ins_title)
	inspector_close_btn = UIKit.button("收起", "ghost", true)
	inspector_close_btn.custom_minimum_size = Vector2(66, 40)
	inspector_close_btn.tooltip_text = "向下收起底部属性抽屉"
	inspector_close_btn.pressed.connect(_close_inspector)
	ins_head.add_child(inspector_close_btn)
	ins_v.add_child(ins_head)
	ins_v.add_child(UIKit.hline())
	inspector_scroll = ScrollContainer.new()
	inspector_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inspector_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inspector_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	ins_v.add_child(inspector_scroll)
	inspector_sections = UIKit.vbox(4)
	inspector_sections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_scroll.add_child(inspector_sections)

	rack = UIKit.panel(UIKit.CARD, 10, UIKit.BORDER, 1, Vector4(6, 6, 6, 6))
	rack.custom_minimum_size = Vector2(172, 0)
	rack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(rack)
	var rack_v := UIKit.vbox(5)
	rack.add_child(rack_v)
	var rack_head := UIKit.hbox(4)
	var rack_title := UIKit.label("轨道", 12, UIKit.MUTED)
	rack_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rack_head.add_child(rack_title)
	rack_fold_btn = UIKit.button("‹", "ghost", true)
	rack_fold_btn.custom_minimum_size = Vector2(32, 36)
	rack_fold_btn.tooltip_text = "折叠 / 展开左侧轨道栏（横向折叠，把空间让给时间轴与卷帘）"
	rack_fold_btn.pressed.connect(_toggle_rack_fold)
	rack_head.add_child(rack_fold_btn)
	rack_v.add_child(rack_head)
	rack_body = UIKit.vbox(5)
	rack_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rack_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rack_v.add_child(rack_body)
	track_tabs_scroll = ScrollContainer.new()
	track_tabs_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	track_tabs_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	track_tabs_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	track_tabs_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	track_tabs = UIKit.vbox(4)
	track_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	track_tabs_scroll.add_child(track_tabs)
	rack_body.add_child(track_tabs_scroll)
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
	rack_body.add_child(rack_btns)

	# 主区域：main = 编排视图（Main + 素材调）；当前打开某个调 = 卷帘（只画这个调自己的音符）
	var grid_panel := UIKit.panel(UIKit.CARD, 12, UIKit.BORDER, 1, Vector4(6, 6, 6, 6))
	grid_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(grid_panel)
	var main_v := UIKit.vbox(4)
	grid_panel.add_child(main_v)
	# 波形条放在卷帘/编排正上方，与下面的网格同一宽度、同一时间窗（拍组线逐像素对齐）
	waveform = WaveformView.new()
	waveform.custom_minimum_size = Vector2(0, 42)
	waveform.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_v.add_child(waveform)

	# ---- 编排视图（main）：把「调」拖进 Main 行 ----
	arrange_panel = UIKit.vbox(4)
	main_v.add_child(arrange_panel)
	arrange_body = UIKit.vbox(4)
	arrange_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arrange_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	arrange_panel.add_child(arrange_body)
	var arr_tools := UIKit.flow(4, 4)
	arr_tools.add_child(UIKit.label("轨道 · 按住拖入 Main", 12, UIKit.MUTED))
	var arr_sp := Control.new()
	arr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arr_tools.add_child(arr_sp)
	clip_del_btn = UIKit.button("删 clip", "ghost", true)
	clip_del_btn.tooltip_text = "从 Main 里删掉选中的 clip（至少保留 1 个 clip）"
	clip_del_btn.pressed.connect(_on_clip_delete)
	arr_tools.add_child(clip_del_btn)
	arr_new_btn = UIKit.button("＋乐段", "secondary", true)
	arr_new_btn.custom_minimum_size = Vector2(0, 32)
	arr_new_btn.tooltip_text = "新建一个空白乐段（Pattern）"
	arr_new_btn.pressed.connect(_on_pattern_add)
	arr_tools.add_child(arr_new_btn)
	arrange_body.add_child(arr_tools)
	arrange_scroll = ScrollContainer.new()
	arrange_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arrange_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	arrange_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	arrange_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	arrange_view = ArrangeView.new()
	arrange_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arrange_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	arrange_view.clip_selected.connect(_on_arrange_clip_selected)
	arrange_view.src_selected.connect(_on_arrange_src_selected)
	arrange_view.clip_move_requested.connect(_on_clip_move_requested)
	arrange_view.clip_add_requested.connect(_on_clip_add_requested)
	arrange_view.pattern_open_requested.connect(_on_arrange_open_pattern)
	arrange_view.view_changed.connect(_on_arr_view_changed)
	arrange_scroll.add_child(arrange_view)
	arrange_body.add_child(arrange_scroll)
	arr_hbar = HScrollBar.new()
	arr_hbar.custom_minimum_size = Vector2(0, 16)
	arr_hbar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arr_hbar.min_value = 0
	arr_hbar.step = 1
	arr_hbar.value_changed.connect(_on_arr_hbar_changed)
	arrange_body.add_child(arr_hbar)

	# ---- 卷帘区（当前打开某个调）：步长调整就在卷帘上方 ----
	roll_panel = UIKit.vbox(4)
	roll_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_v.add_child(roll_panel)
	var roll_tools := UIKit.hbox(6)
	roll_title_lbl = UIKit.label("乐段 1", 13, UIKit.TEXT)
	roll_title_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	roll_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roll_title_lbl.clip_text = true
	roll_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	roll_title_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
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
	step_len_hint = null
	vel_toggle_btn = UIKit.button("力度", "tab")
	vel_toggle_btn.toggle_mode = true
	vel_toggle_btn.button_pressed = false
	vel_toggle_btn.custom_minimum_size = Vector2(52, 32)
	vel_toggle_btn.tooltip_text = "展开 / 收起底部力度通道（默认收起）"
	vel_toggle_btn.toggled.connect(_on_vel_toggle)
	roll_tools.add_child(vel_toggle_btn)
	del_note_top_btn = UIKit.button("删除所选", "ghost", true)
	del_note_top_btn.tooltip_text = "删除卷帘里选中的音符（长按音符也可以）"
	del_note_top_btn.pressed.connect(_on_delete_selected)
	roll_tools.add_child(del_note_top_btn)
	roll_panel.add_child(roll_tools)

	# 全 MIDI 0–127 音域窗口：拖动条在 0..103 间滑动，覆盖 C-1 到 G9 所有音高
	var pitch_row := UIKit.hbox(6)
	pitch_row.add_child(UIKit.label("音域", 11, UIKit.MUTED))
	pitch_slider = HSlider.new()
	pitch_slider.min_value = 0
	pitch_slider.max_value = 103
	pitch_slider.step = 1
	pitch_slider.custom_minimum_size = Vector2(0, 28)
	pitch_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pitch_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pitch_slider.tooltip_text = "拖动切换卷帘可视的 25 个半音窗口（完整 MIDI 0–127）"
	pitch_slider.value_changed.connect(_on_pitch_window_changed)
	pitch_row.add_child(pitch_slider)
	pitch_lbl = UIKit.label("C4–C5", 11, UIKit.ACCENT)
	pitch_lbl.custom_minimum_size = Vector2(96, 0)
	pitch_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pitch_row.add_child(pitch_lbl)
	var pitch_auto_btn := UIKit.button("自动", "ghost", true)
	pitch_auto_btn.tooltip_text = "按当前轨道音符自动定位音域窗口"
	pitch_auto_btn.pressed.connect(func(): _pitch_manual = false; _sync_pitch_window())
	pitch_row.add_child(pitch_auto_btn)
	roll_panel.add_child(pitch_row)
	grid_scroll = ScrollContainer.new()
	grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# 卷帘行多（25 键旋律 / 16 件鼓）时允许纵向滚动，避免把底部常驻面板顶出屏幕
	grid_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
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
	piano_roll.drum_edits.connect(_on_roll_drum_edits)
	piano_roll.view_changed.connect(_on_roll_view_changed)
	grid_scroll.add_child(piano_roll)
	roll_panel.add_child(grid_scroll)
	roll_hbar = HScrollBar.new()
	roll_hbar.custom_minimum_size = Vector2(0, 16)
	roll_hbar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roll_hbar.min_value = 0
	roll_hbar.step = 1
	roll_hbar.value_changed.connect(_on_roll_hbar_changed)
	roll_panel.add_child(roll_hbar)

	# ---------------- 右侧属性面板的各节（外面套可折叠节标题，由 _make_inspector_section 挂载）----------------
	# ---- 「音色」节：波形预览 + 平铺按钮网格 + 占空比 ----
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
	wave_preview = WavePreview.new()
	wave_preview.custom_minimum_size = Vector2(0, 58)
	wave_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sec_inst.add_child(wave_preview)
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
	_make_inspector_section("inst", "音色", "piano", sec_inst)

	# 轨道属性（含采样器行与音符编辑行）
	var sec_track := UIKit.vbox(6)
	# 轨道属性行 1（自动换行：窄屏 / 放大界面时乐器、和弦、音量、声像、静音独奏自动折行不裁切）
	var row1 := UIKit.flow(10, 4)
	row1.add_child(UIKit.label("音色", 12, UIKit.MUTED))
	inst_btn = UIKit.button("拨弦 pluck", "secondary")
	inst_btn.custom_minimum_size = Vector2(148, 34)
	inst_btn.tooltip_text = "当前轨道的音色；点一下在右侧属性面板打开「音色」节，平铺点选并看波形预览"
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
	_make_inspector_section("track", "轨道", "rows", sec_track)

	# 混音区：窄检查器里改为纵向四行（声像 / 延迟 / 音色低通 / 总音量），避免自动换行把标签和滑块拆散
	var sec_mix := UIKit.vbox(6)
	var mix_row := UIKit.vbox(4)
	sec_mix.add_child(mix_row)
	var pan_mix_row := UIKit.hbox(6)
	var pan_mix_cap := UIKit.label("声像", 12, UIKit.MUTED)
	pan_mix_cap.custom_minimum_size = Vector2(52, 0)
	pan_mix_row.add_child(pan_mix_cap)
	pan_mix_slider = HSlider.new()
	pan_mix_slider.min_value = -100
	pan_mix_slider.max_value = 100
	pan_mix_slider.step = 1
	pan_mix_slider.value = 0
	pan_mix_slider.custom_minimum_size = Vector2(110, 30)
	pan_mix_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pan_mix_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pan_mix_slider.tooltip_text = "左右声像：-100 全左 / +100 全右（与轨道页、左侧机架同步）"
	pan_mix_slider.value_changed.connect(_on_pan_changed)
	pan_mix_slider.drag_started.connect(_store_mix_before)
	pan_mix_slider.drag_ended.connect(func(_c): _commit_mix_history())
	pan_mix_row.add_child(pan_mix_slider)
	pan_mix_label = UIKit.label("居中", 11, UIKit.MUTED)
	pan_mix_label.custom_minimum_size = Vector2(44, 0)
	pan_mix_row.add_child(pan_mix_label)
	mix_row.add_child(pan_mix_row)
	var echo_grp := UIKit.hbox(6)
	var echo_cap := UIKit.label("延迟", 12, UIKit.MUTED)
	echo_cap.custom_minimum_size = Vector2(52, 0)
	echo_grp.add_child(echo_cap)
	echo_slider = HSlider.new()
	echo_slider.min_value = 0
	echo_slider.max_value = 100
	echo_slider.step = 1
	echo_slider.value = 0
	echo_slider.custom_minimum_size = Vector2(110, 30)
	echo_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	echo_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	echo_slider.tooltip_text = "附点八分延迟回声（循环时尾音回卷）"
	echo_slider.value_changed.connect(_on_echo_changed)
	echo_slider.drag_started.connect(_store_mix_before)
	echo_slider.drag_ended.connect(func(_c): _commit_mix_history())
	echo_grp.add_child(echo_slider)
	echo_label = UIKit.label("0%", 11, UIKit.MUTED)
	echo_label.custom_minimum_size = Vector2(44, 0)
	echo_grp.add_child(echo_label)
	mix_row.add_child(echo_grp)
	mix_groups["echo"] = echo_grp
	var tone_grp := UIKit.hbox(6)
	var tone_cap := UIKit.label("音色", 12, UIKit.MUTED)
	tone_cap.custom_minimum_size = Vector2(52, 0)
	tone_grp.add_child(tone_cap)
	tone_slider = HSlider.new()
	tone_slider.min_value = 0
	tone_slider.max_value = 100
	tone_slider.step = 1
	tone_slider.value = 100
	tone_slider.custom_minimum_size = Vector2(110, 30)
	tone_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tone_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tone_slider.tooltip_text = "低通亮度：越小越闷、越大越亮"
	tone_slider.value_changed.connect(_on_tone_changed)
	tone_slider.drag_started.connect(_store_mix_before)
	tone_slider.drag_ended.connect(func(_c): _commit_mix_history())
	tone_grp.add_child(tone_slider)
	tone_label = UIKit.label("100%", 11, UIKit.MUTED)
	tone_label.custom_minimum_size = Vector2(44, 0)
	tone_grp.add_child(tone_label)
	mix_row.add_child(tone_grp)
	mix_groups["tone"] = tone_grp
	var master_row := UIKit.hbox(6)
	var master_cap := UIKit.label("总音量", 12, UIKit.MUTED)
	master_cap.custom_minimum_size = Vector2(52, 0)
	master_row.add_child(master_cap)
	master_slider = HSlider.new()
	master_slider.min_value = 40
	master_slider.max_value = 150
	master_slider.step = 1
	master_slider.value = 100
	master_slider.custom_minimum_size = Vector2(110, 30)
	master_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	master_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	master_slider.tooltip_text = "整首配乐主输出音量"
	master_slider.value_changed.connect(_on_master_changed)
	master_slider.drag_started.connect(_store_mix_before)
	master_slider.drag_ended.connect(func(_c): _commit_mix_history())
	master_row.add_child(master_slider)
	master_label = UIKit.label("100%", 11, UIKit.MUTED)
	master_label.custom_minimum_size = Vector2(44, 0)
	master_row.add_child(master_label)
	mix_row.add_child(master_row)
	_make_inspector_section("mix", "混音", "equalizer", sec_mix)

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
	_make_inspector_section("fx", "效果", "shapes", sec_fx)

	# 长度直接按「步」设置（不再有 16 步小节复制/粘贴/清空机制）；卷帘拖到底也会自动加长。
	var sec_len := UIKit.vbox(6)
	var step_row := UIKit.flow(4, 4)
	step_row.add_child(UIKit.label("长度", 12, UIKit.MUTED))
	for sp in [[16, "16"], [32, "32"], [64, "64"], [128, "128"], [256, "256"], [512, "512"], [1024, "1024"], [2048, "2048"]]:
		var stb := UIKit.button(str(sp[1]) + " 步", "tab")
		stb.custom_minimum_size = Vector2(0, 36)
		stb.add_theme_font_size_override("font_size", 12)
		stb.tooltip_text = "把当前旋律长度设为 %d 步" % int(sp[0])
		stb.pressed.connect(_request_steps.bind(int(sp[0])))
		step_row.add_child(stb)
		match int(sp[0]):
			16: step16_btn = stb
			32: step32_btn = stb
			64: step64_btn = stb
			128: step128_btn = stb
	sec_len.add_child(step_row)
	bar_fill_btn = UIKit.button("基础鼓点", "secondary", true)
	bar_fill_btn.tooltip_text = "给当前鼓组轨道填入基础律动"
	bar_fill_btn.pressed.connect(_on_fill_drum_bar)
	sec_len.add_child(bar_fill_btn)
	var track_body_wrap = inspector_headers.get("track", {}).get("body", null)
	if track_body_wrap != null and track_body_wrap.get_child_count() > 0:
		track_body_wrap.get_child(0).add_child(sec_len)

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
	_make_inspector_section("export", "导出", "upload", sec_export)

	# ---------------- 轨道包络（FamiStudio 式乐器包络宏）：起音 / 释音 / 颤音深度·速率·延迟 ----------------
	var sec_env := UIKit.vbox(6)
	env_graph = EnvGraph.new()
	env_graph.custom_minimum_size = Vector2(0, 88)
	env_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sec_env.add_child(env_graph)
	sec_env.add_child(UIKit.label("起音 / 释音为 0 表示跟随音色预设；颤音深度单位音分（100 = 半音），延迟后才开始颤", 11, UIKit.FAINT, true))
	var env_atk_row := UIKit.hbox(6)
	env_atk_row.add_child(UIKit.label("起音", 11, UIKit.MUTED))
	env_atk_slider = HSlider.new()
	env_atk_slider.min_value = 0
	env_atk_slider.max_value = 800
	env_atk_slider.step = 10
	env_atk_slider.custom_minimum_size = Vector2(80, 28)
	env_atk_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	env_atk_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	env_atk_slider.tooltip_text = "起音时长（毫秒）；0 = 跟随音色预设"
	env_atk_slider.value_changed.connect(_on_env_changed.bind("atk"))
	env_atk_slider.drag_started.connect(_store_mix_before)
	env_atk_slider.drag_ended.connect(func(_c): _commit_mix_history())
	env_atk_row.add_child(env_atk_slider)
	env_atk_lbl = UIKit.label("跟随", 11, UIKit.MUTED)
	env_atk_lbl.custom_minimum_size = Vector2(56, 0)
	env_atk_row.add_child(env_atk_lbl)
	sec_env.add_child(env_atk_row)
	var env_rel_row := UIKit.hbox(6)
	env_rel_row.add_child(UIKit.label("释音", 11, UIKit.MUTED))
	env_rel_slider = HSlider.new()
	env_rel_slider.min_value = 0
	env_rel_slider.max_value = 800
	env_rel_slider.step = 10
	env_rel_slider.custom_minimum_size = Vector2(80, 28)
	env_rel_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	env_rel_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	env_rel_slider.tooltip_text = "释音时长（毫秒）；0 = 跟随音色预设（适合做渐弱收尾）"
	env_rel_slider.value_changed.connect(_on_env_changed.bind("rel"))
	env_rel_slider.drag_started.connect(_store_mix_before)
	env_rel_slider.drag_ended.connect(func(_c): _commit_mix_history())
	env_rel_row.add_child(env_rel_slider)
	env_rel_lbl = UIKit.label("跟随", 11, UIKit.MUTED)
	env_rel_lbl.custom_minimum_size = Vector2(56, 0)
	env_rel_row.add_child(env_rel_lbl)
	sec_env.add_child(env_rel_row)
	var env_vib_row := UIKit.hbox(6)
	env_vib_row.add_child(UIKit.label("颤音", 11, UIKit.MUTED))
	env_vib_slider = HSlider.new()
	env_vib_slider.min_value = 0
	env_vib_slider.max_value = 200
	env_vib_slider.step = 5
	env_vib_slider.custom_minimum_size = Vector2(80, 28)
	env_vib_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	env_vib_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	env_vib_slider.tooltip_text = "颤音深度（音分，100 = 半音）；0 = 关闭"
	env_vib_slider.value_changed.connect(_on_env_changed.bind("vib_depth"))
	env_vib_slider.drag_started.connect(_store_mix_before)
	env_vib_slider.drag_ended.connect(func(_c): _commit_mix_history())
	env_vib_row.add_child(env_vib_slider)
	env_vib_lbl = UIKit.label("关", 11, UIKit.MUTED)
	env_vib_lbl.custom_minimum_size = Vector2(56, 0)
	env_vib_row.add_child(env_vib_lbl)
	sec_env.add_child(env_vib_row)
	var env_rate_row := UIKit.hbox(6)
	env_rate_row.add_child(UIKit.label("速率", 11, UIKit.MUTED))
	env_rate_slider = HSlider.new()
	env_rate_slider.min_value = 0
	env_rate_slider.max_value = 12
	env_rate_slider.step = 0.5
	env_rate_slider.custom_minimum_size = Vector2(80, 28)
	env_rate_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	env_rate_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	env_rate_slider.tooltip_text = "颤音速率（Hz）；0 = 默认 5.5Hz"
	env_rate_slider.value_changed.connect(_on_env_changed.bind("vib_rate"))
	env_rate_slider.drag_started.connect(_store_mix_before)
	env_rate_slider.drag_ended.connect(func(_c): _commit_mix_history())
	env_rate_row.add_child(env_rate_slider)
	env_rate_lbl = UIKit.label("默认", 11, UIKit.MUTED)
	env_rate_lbl.custom_minimum_size = Vector2(56, 0)
	env_rate_row.add_child(env_rate_lbl)
	sec_env.add_child(env_rate_row)
	var env_delay_row := UIKit.hbox(6)
	env_delay_row.add_child(UIKit.label("延迟", 11, UIKit.MUTED))
	env_delay_slider = HSlider.new()
	env_delay_slider.min_value = 0
	env_delay_slider.max_value = 800
	env_delay_slider.step = 10
	env_delay_slider.custom_minimum_size = Vector2(80, 28)
	env_delay_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	env_delay_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	env_delay_slider.tooltip_text = "颤音延迟（毫秒）：音符响起多久后才开始颤"
	env_delay_slider.value_changed.connect(_on_env_changed.bind("vib_delay"))
	env_delay_slider.drag_started.connect(_store_mix_before)
	env_delay_slider.drag_ended.connect(func(_c): _commit_mix_history())
	env_delay_row.add_child(env_delay_slider)
	env_delay_lbl = UIKit.label("0 ms", 11, UIKit.MUTED)
	env_delay_lbl.custom_minimum_size = Vector2(56, 0)
	env_delay_row.add_child(env_delay_lbl)
	sec_env.add_child(env_delay_row)
	var env_reset := UIKit.button("全部恢复预设", "ghost", true)
	env_reset.tooltip_text = "清空本轨包络宏（回到音色自带的包络与无颤音）"
	env_reset.pressed.connect(_on_env_reset)
	sec_env.add_child(env_reset)
	_make_inspector_section("env", "包络", "curve", sec_env)

	# ---------------- 调式（Bosca Ceoil Blue 式音阶约束）：主音 / 调式 / 锁定调内音 ----------------
	var sec_scale := UIKit.vbox(6)
	sec_scale.add_child(UIKit.label("选好主音与调式后，卷帘键盘会标出调内音；开启锁定后绘制会自动吸附到最近的调内音。", 11, UIKit.FAINT, true))
	var sk_row := UIKit.flow(3, 4)
	sk_row.add_child(UIKit.label("主音", 11, UIKit.MUTED))
	for ki in range(12):
		var kb := UIKit.button(str(MusicStudio.KEY_NAMES[ki]), "tab", true)
		kb.custom_minimum_size = Vector2(30, 30)
		kb.add_theme_font_size_override("font_size", 11)
		kb.tooltip_text = "主音 %s" % str(MusicStudio.KEY_NAMES[ki])
		kb.pressed.connect(_on_scale_key_pressed.bind(ki))
		sk_row.add_child(kb)
		scale_key_btns[ki] = kb
	sec_scale.add_child(sk_row)
	var st_row := UIKit.flow(3, 4)
	st_row.add_child(UIKit.label("调式", 11, UIKit.MUTED))
	for sit in MusicStudio.SCALE_OPTS:
		var stb := UIKit.button(str(sit[1]), "tab", true)
		stb.custom_minimum_size = Vector2(0, 30)
		stb.add_theme_font_size_override("font_size", 11)
		stb.tooltip_text = "调式：%s" % str(sit[1])
		stb.pressed.connect(_on_scale_type_pressed.bind(str(sit[0])))
		st_row.add_child(stb)
		scale_type_btns[str(sit[0])] = stb
	sec_scale.add_child(st_row)
	scale_lock_btn = UIKit.button("锁定调内音", "tab", true, "guard")
	scale_lock_btn.toggle_mode = true
	scale_lock_btn.custom_minimum_size = Vector2(0, 34)
	scale_lock_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scale_lock_btn.tooltip_text = "开启后：在卷帘空白处点击 / 拖动绘制时，离调音自动吸附到最近的调内音（已写好的音符不受影响）"
	scale_lock_btn.toggled.connect(_on_scale_lock_toggled)
	sec_scale.add_child(scale_lock_btn)
	scale_info_lbl = UIKit.label("", 11, UIKit.ACCENT, true)
	sec_scale.add_child(scale_info_lbl)
	_make_inspector_section("scale", "调式", "scale", sec_scale)

	# ---------------- 循环区间 A/B（BeepBox / FamiStudio 式区间循环）----------------
	var sec_loop := UIKit.vbox(6)
	sec_loop.add_child(UIKit.label("先点卷帘选中起始步，再设 A / B 点；时间轴标尺显示循环区间，播放只在该区间内循环。", 11, UIKit.FAINT, true))
	loop_toggle_btn = UIKit.button("启用循环区间", "tab", true, "redo")
	loop_toggle_btn.toggle_mode = true
	loop_toggle_btn.custom_minimum_size = Vector2(0, 34)
	loop_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	loop_toggle_btn.tooltip_text = "开关循环区间；关闭时整首 / 当前乐段完整循环"
	loop_toggle_btn.toggled.connect(_on_loop_toggled)
	sec_loop.add_child(loop_toggle_btn)
	var lrow := UIKit.flow(6, 4)
	loop_a_btn = UIKit.button("设 A 点", "secondary", true)
	loop_a_btn.tooltip_text = "把循环起点 A 设在当前步（长按音符或点时间轴选步）"
	loop_a_btn.pressed.connect(_on_loop_a)
	lrow.add_child(loop_a_btn)
	loop_b_btn = UIKit.button("设 B 点", "secondary", true)
	loop_b_btn.tooltip_text = "把循环终点 B 设在当前步"
	loop_b_btn.pressed.connect(_on_loop_b)
	lrow.add_child(loop_b_btn)
	var loop_fit_btn := UIKit.button("整首", "ghost", true)
	loop_fit_btn.tooltip_text = "把循环区间恢复为整个歌曲长度"
	loop_fit_btn.pressed.connect(_on_loop_fit_all)
	lrow.add_child(loop_fit_btn)
	sec_loop.add_child(lrow)
	loop_info_lbl = UIKit.label("", 11, UIKit.MUTED, true)
	sec_loop.add_child(loop_info_lbl)
	_make_inspector_section("loop", "循环", "redo", sec_loop)
	_order_inspector_sections()

	# ---------------- 底部状态栏（速度 / 摇摆 / 状态 / 快捷键提示）----------------
	var foot := UIKit.panel(UIKit.PANEL, 10, UIKit.BORDER, 1, Vector4(8, 4, 8, 4))
	var foot_row := UIKit.hbox(8)
	foot_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(foot_row)
	foot_row.add_child(UIKit.label("速度", 11, UIKit.MUTED))
	bpm_dec_btn = UIKit.button("−", "secondary", true)
	bpm_dec_btn.custom_minimum_size = Vector2(30, 28)
	bpm_dec_btn.tooltip_text = "BPM −1"
	bpm_dec_btn.pressed.connect(_on_bpm_step.bind(-1.0))
	foot_row.add_child(bpm_dec_btn)
	bpm_lbl = UIKit.label("108", 13, UIKit.ACCENT)
	bpm_lbl.custom_minimum_size = Vector2(34, 0)
	bpm_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	foot_row.add_child(bpm_lbl)
	bpm_inc_btn = UIKit.button("＋", "secondary", true)
	bpm_inc_btn.custom_minimum_size = Vector2(30, 28)
	bpm_inc_btn.tooltip_text = "BPM +1"
	bpm_inc_btn.pressed.connect(_on_bpm_step.bind(1.0))
	foot_row.add_child(bpm_inc_btn)
	foot_row.add_child(UIKit.label("摇摆", 11, UIKit.MUTED))
	swing_dec_btn = UIKit.button("−", "secondary", true)
	swing_dec_btn.custom_minimum_size = Vector2(30, 28)
	swing_dec_btn.tooltip_text = "摇摆 −5%"
	swing_dec_btn.pressed.connect(_on_swing_step.bind(-5.0))
	foot_row.add_child(swing_dec_btn)
	swing_lbl = UIKit.label("0%", 12, UIKit.ACCENT)
	swing_lbl.custom_minimum_size = Vector2(34, 0)
	swing_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	foot_row.add_child(swing_lbl)
	swing_inc_btn = UIKit.button("＋", "secondary", true)
	swing_inc_btn.custom_minimum_size = Vector2(30, 28)
	swing_inc_btn.tooltip_text = "摇摆 +5%"
	swing_inc_btn.pressed.connect(_on_swing_step.bind(5.0))
	foot_row.add_child(swing_inc_btn)
	status_lbl = UIKit.label("就绪", 11, UIKit.FAINT, true)
	status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_lbl.clip_text = true
	foot_row.add_child(status_lbl)
	add_child(foot)

	player = AudioStreamPlayer.new()
	player.bus = "Master"
	add_child(player)
	metro_player = AudioStreamPlayer.new()
	metro_player.bus = "Master"
	add_child(metro_player)
	_metro_accent = _make_click_stream(1660.0)
	_metro_click = _make_click_stream(1080.0)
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
	nv.add_child(UIKit.label("标准：完整工作台 — 21 种旋律音色 + 16 件鼓（含 8bit 芯片音色与采样器）、完整效果链、MIDI 导入导出。", 12, UIKit.MUTED, true))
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
# 属性面板入口 / 工程模式 / 新建
# ---------------------------------------------------------------------------

func _project_mode() -> String:
	if app == null:
		return "standard"
	return "chip" if str(app.music.pattern.get("mode", "standard")) == "chip" else "standard"


func _on_drawer_tab(key: String) -> void:
	# 兼容旧入口：音色 = 打开属性面板音色节；pan = 打开混音节
	var k: String = "mix" if key == "pan" else key
	if not inspector_bodies.has(k):
		return
	_insp_section = k
	_insp_open = true
	_sync_drawer()


func _on_inspector_rail(key: String) -> void:
	if not inspector_bodies.has(key):
		return
	if _insp_open and _insp_section == key:
		_insp_open = false
	else:
		_insp_open = true
		_insp_section = key
	_sync_drawer()


func _on_inspector_section(key: String) -> void:
	if not inspector_bodies.has(key):
		return
	if _insp_open and _insp_section == key:
		_insp_section = ""
	else:
		_insp_section = key
		_insp_open = true
	_sync_drawer()


func _close_inspector() -> void:
	_insp_open = false
	_sync_drawer()


func _make_inspector_section(key: String, title: String, icon_alias: String, body: Control) -> void:
	if inspector_sections == null:
		return
	var box := UIKit.vbox(3)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head := UIKit.button(title, "tab", false, icon_alias)
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.clip_text = true
	head.custom_minimum_size = Vector2(0, 34)
	head.add_theme_font_size_override("font_size", 12)
	head.tooltip_text = "展开 / 收起「%s」属性节" % title
	head.pressed.connect(_on_inspector_section.bind(key))
	box.add_child(head)
	var wrap := UIKit.panel(UIKit.PANEL, 8, UIKit.BORDER_SOFT, 1, Vector4(8, 6, 8, 6))
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if body.get_parent() != null:
		body.get_parent().remove_child(body)
	wrap.add_child(body)
	box.add_child(wrap)
	inspector_sections.add_child(box)
	inspector_headers[key] = {"btn": head, "title": title, "body": wrap, "box": box}
	inspector_bodies[key] = wrap


func _order_inspector_sections() -> void:
	if inspector_sections == null:
		return
	var idx: int = 0
	for item in INSPECTOR_TABS:
		var key := str(item[0])
		if inspector_headers.has(key):
			inspector_sections.move_child(inspector_headers[key]["box"], idx)
			idx += 1


func _toggle_rack_fold() -> void:
	_rack_collapsed = not _rack_collapsed
	if rack_body != null and is_instance_valid(rack_body):
		rack_body.visible = not _rack_collapsed
	if rack != null and is_instance_valid(rack):
		rack.custom_minimum_size = Vector2(42, 0) if _rack_collapsed else Vector2(172, 0)
	if rack_fold_btn != null and is_instance_valid(rack_fold_btn):
		rack_fold_btn.text = "›" if _rack_collapsed else "‹"
		rack_fold_btn.tooltip_text = "展开左侧轨道栏" if _rack_collapsed else "横向折叠左侧轨道栏（把空间让给时间轴与卷帘）"
	call_deferred("_scroll_track_view")


func _toggle_seq_fold() -> void:
	_seq_collapsed = not _seq_collapsed
	if arrange_body != null and is_instance_valid(arrange_body):
		arrange_body.visible = not _seq_collapsed
	if seq_fold_btn != null and is_instance_valid(seq_fold_btn):
		seq_fold_btn.text = "展开编排" if _seq_collapsed else "收起编排"
		UIKit.set_button_icon(seq_fold_btn, "arrow_right" if _seq_collapsed else "arrow_left", UIKit.MUTED, 13)
	call_deferred("_scroll_track_view")


func _sync_drawer() -> void:
	if inspector == null or not is_instance_valid(inspector):
		return
	if _insp_section != "" and not inspector_bodies.has(_insp_section):
		_insp_section = ""
	var open: bool = _insp_open and _insp_section != ""
	inspector.visible = open
	for key in inspector_bodies.keys():
		var body = inspector_bodies[key]
		if body != null and is_instance_valid(body):
			body.visible = open and str(key) == _insp_section
		var info: Dictionary = inspector_headers.get(key, {})
		var hb = info.get("btn", null)
		if hb != null and is_instance_valid(hb):
			if open and str(key) == _insp_section:
				UIKit.set_tab_active(hb)
			else:
				UIKit.set_tab_inactive(hb)
	for key in inspector_rail_btns.keys():
		var rb = inspector_rail_btns[key]
		if rb == null or not is_instance_valid(rb):
			continue
		if open and _insp_section == str(key):
			UIKit.set_tab_active(rb)
		else:
			UIKit.set_tab_inactive(rb)
	if inspector_close_btn != null and is_instance_valid(inspector_close_btn):
		inspector_close_btn.visible = open
	_sync_inspector_headers()


func _sync_inspector_headers() -> void:
	if inspector_headers.is_empty():
		return
	var tracks: Array = _tracks()
	var p: Dictionary = _pattern() if app != null else {}
	var inst := ""
	var tr_name := ""
	var tr_mute := false
	var tr_solo := false
	var tr_vol := 1.0
	var env_txt := "随音色"
	var fx_count := 0
	if not tracks.is_empty() and _current_track >= 0 and _current_track < tracks.size():
		var tr: Dictionary = tracks[_current_track]
		inst = str(tr.get("instrument", "pluck"))
		tr_name = str(tr.get("name", "轨道"))
		tr_mute = bool(tr.get("mute", false))
		tr_solo = bool(tr.get("solo", false))
		tr_vol = float(tr.get("volume", 1.0))
		var env: Dictionary = tr.get("env", {})
		var parts := PackedStringArray()
		if int(env.get("atk", 0)) > 0:
			parts.append("起 %d" % int(env.get("atk", 0)))
		if int(env.get("rel", 0)) > 0:
			parts.append("释 %d" % int(env.get("rel", 0)))
		if int(env.get("vib_depth", 0)) > 0:
			parts.append("颤 %d" % int(env.get("vib_depth", 0)))
		if not parts.is_empty():
			env_txt = " / ".join(parts)
		var fx: Dictionary = tr.get("fx", {})
		for k in fx.keys():
			if float(fx[k]) > 0.5:
				fx_count += 1
	var st: int = int(p.get("steps", 16))
	var scale_key_now: String = str(p.get("scale", "chromatic"))
	var scale_txt: String = MusicStudio.scale_label(scale_key_now)
	if scale_key_now != "chromatic":
		scale_txt = "%s %s%s" % [MusicStudio.key_label(int(p.get("key", 0))), scale_txt, " · 锁定" if bool(p.get("scale_lock", false)) else ""]
	var lp: Dictionary = p.get("loop", {})
	var loop_txt := "关"
	if bool(lp.get("enabled", false)):
		var lstart: int = int(lp.get("start", 0))
		var lend: int = int(lp.get("end", st))
		loop_txt = "步 %d–%d" % [lstart + 1, lend]
	var summaries := {
		"inst": _inst_label(inst),
		"track": tr_name + (" · 静音" if tr_mute else (" · 独奏" if tr_solo else "")),
		"env": env_txt,
		"scale": scale_txt,
		"mix": "音量 %d%%" % int(round(tr_vol * 100.0)),
		"fx": ("%d 项" % fx_count) if fx_count > 0 else "无",
		"loop": loop_txt,
		"export": "WAV / MIDI"
	}
	for key in inspector_headers.keys():
		var info: Dictionary = inspector_headers[key]
		var hb = info.get("btn", null)
		if hb != null and is_instance_valid(hb):
			var sm: String = str(summaries.get(str(key), ""))
			hb.text = str(info.get("title", "")) + (" · " + sm if sm != "" else "")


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
	_play_slot = 0
	_pending_inst = ""
	_pat_sig = ""
	_open_main = true
	_arrange_sel_clip = -1
	_arrange_sel_src = 0
	_arrange_play_step = -1
	_insp_section = "inst"
	_insp_open = false
	_set_new_len(2)
	refresh_from_model()
	_scroll_track_view()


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
			mode_lbl.add_theme_color_override("font_color", Color("#F2B84B"))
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
		waveform.set_accent(Color("#F2B84B") if mode == "chip" else Color("#4FA8E0"))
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
	var st: int = clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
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
	_sync_arrange_controls()
	_update_open_ui(p)
	_refresh_view_mode()
	_sync_fx_controls()
	_sync_scale_controls()
	_sync_env_controls()
	_sync_loop_controls()
	_sync_drawer()
	piano_roll.set_model(p, _current_track, _sel_step, _track_color(_current_track), _track_colors())
	_sync_pitch_window()
	piano_roll.set_step_len(_new_len)
	_sync_scrollbars()
	_sync_wave_window()
	_update_history_buttons()
	var notes_total := 0
	for tr in tracks:
		for n in tr.get("notes", []):
			notes_total += MusicStudio._note_list(n).size()
	if not playing:
		var pats: Array = p.get("patterns", [])
		var act: int = clampi(int(p.get("active_pattern", 0)), 0, maxi(0, pats.size() - 1))
		var pname := str(pats[act].get("name", "Pattern 1")) if act < pats.size() else "Pattern 1"
		status_lbl.text = "%s · %d 步" % [pname, st]
	_building = false
	_sync_scrollbars()
	_sync_wave_window()
	_scroll_track_view()
	_schedule_preview.call_deferred()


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
		b.custom_minimum_size = Vector2(0, 56)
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
	var is_pulse: bool = inst == "square" or inst == "pulse25" or inst == "pulse12" or inst == "lead"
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


func _on_pitch_window_changed(v: float) -> void:
	if _building or piano_roll == null:
		return
	_pitch_manual = true
	piano_roll.set_pitch_window(int(round(v)))
	_update_pitch_label()


func _sync_pitch_window() -> void:
	if piano_roll == null or not is_instance_valid(piano_roll) or piano_roll.drum_mode:
		if pitch_row_visible():
			pitch_lbl.text = "鼓组 16 件"
		return
	if _pitch_manual:
		var lo: int = clampi(int(round(float(pitch_slider.value))), 0, 103)
		piano_roll.set_pitch_window(lo)
	else:
		piano_roll.set_auto_range()
		if pitch_slider != null:
			pitch_slider.set_value_no_signal(clampf(float(piano_roll.range_low), 0.0, 103.0))
	_update_pitch_label()
	piano_roll.queue_redraw()


func pitch_row_visible() -> bool:
	return pitch_lbl != null and is_instance_valid(pitch_lbl)


func _update_pitch_label() -> void:
	if pitch_lbl == null or not is_instance_valid(pitch_lbl):
		return
	var lo: int = clampi(int(piano_roll.range_low), 0, 127)
	var hi: int = clampi(int(piano_roll.range_high), lo, 127)
	pitch_lbl.text = "%s–%s" % [MusicStudio.midi_to_note(lo), MusicStudio.midi_to_note(hi)]


func _pat_display_name(idx: int) -> String:
	var pats: Array = _pattern().get("patterns", [])
	if idx < 0 or idx >= pats.size():
		return "乐段 %d" % (idx + 1)
	var nm := str(pats[idx].get("name", ""))
	return "乐段 %d" % (idx + 1) if nm == "" else "乐段 %d · %s" % [idx + 1, nm]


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
	arrange_view.set_state(clips, pats, clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS), _tracks(), _track_colors(), _arrange_sel_clip, _arrange_sel_src, _arrange_play_step, _arrange_bars_extra)
	var lp: Dictionary = p.get("loop", {})
	arrange_view.set_loop(bool(lp.get("enabled", false)), int(lp.get("start", 0)), int(lp.get("end", clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS))))
	if clip_plus_btn != null and is_instance_valid(clip_plus_btn):
		clip_plus_btn.disabled = _arrange_sel_clip < 0
	if clip_minus_btn != null and is_instance_valid(clip_minus_btn):
		clip_minus_btn.disabled = _arrange_sel_clip < 0
	if clip_del_btn != null and is_instance_valid(clip_del_btn):
		clip_del_btn.disabled = _arrange_sel_clip < 0 or clips.size() <= 1
	_sync_scrollbars()


func _update_open_ui(p: Dictionary = {}) -> void:
	var pp: Dictionary = p if not p.is_empty() else _pattern()
	var pats: Array = pp.get("patterns", [])
	var act: int = clampi(int(pp.get("active_pattern", 0)), 0, maxi(0, pats.size() - 1))
	if open_btn != null and is_instance_valid(open_btn):
		open_btn.text = ("整首 ▾" if _open_main else "乐段 %d ▾" % (act + 1))
		open_btn.tooltip_text = ""
	if roll_title_lbl != null and is_instance_valid(roll_title_lbl):
		var tracks2: Array = pp.get("tracks", [])
		var nt := ""
		if _current_track >= 0 and _current_track < tracks2.size():
			nt = str(tracks2[_current_track].get("name", ""))
		roll_title_lbl.text = _pat_display_name(act) + ((" · " + nt) if nt != "" else "")
		roll_title_lbl.tooltip_text = roll_title_lbl.text


func _rebuild_open_menu() -> void:
	if open_btn_popup == null or app == null:
		return
	open_btn_popup.clear()
	var p: Dictionary = _pattern()
	var pats: Array = p.get("patterns", [])
	open_btn_popup.add_item("整首（按 Main 编排播放）", 0)
	open_btn_popup.set_item_checked(0, _open_main)
	if pats.size() > 0:
		open_btn_popup.add_separator("乐段（只循环该乐段）")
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


func _refresh_view_mode() -> void:
	# 统一工作台：轨栏 / 编排 / 波形 / 卷帘 / 右侧属性检查器 同时协作。
	# 「整首 vs 乐段」只切换播放范围；编排与卷帘不再互相隐藏（折叠交给各自的折叠按钮）。
	if arrange_panel != null and is_instance_valid(arrange_panel):
		arrange_panel.visible = true
	if roll_panel != null and is_instance_valid(roll_panel):
		roll_panel.visible = true
	if rack != null and is_instance_valid(rack):
		rack.visible = true
	_sync_scrollbars()
	_sync_wave_window()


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
	var st: int = clampi(int(_pattern().get("steps", 16)), 16, MusicStudio.MAX_STEPS)
	var stt: int = maxi(0, int(round(float(start) / float(BAR_STEPS))) * BAR_STEPS)
	var clips: Array = app.music.playlist_clips()
	if clips.size() >= MusicStudio.MAX_PLAYLIST:
		return
	if not _clips_can_place(stt, st):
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


func _on_clip_resize(delta: int) -> void:
	if _building or app == null:
		return
	var clips: Array = app.music.playlist_clips()
	if _arrange_sel_clip < 0 or _arrange_sel_clip >= clips.size():
		return
	var idx: int = _arrange_sel_clip
	var c: Dictionary = clips[idx]
	var cur_len: int = int(c.get("len", BAR_STEPS))
	var new_len: int = cur_len + delta
	if new_len < BAR_STEPS:
		return
	if new_len > BAR_STEPS * MusicStudio.MAX_CLIP_BARS:
		return
	var stt: int = int(c.get("start", 0))
	if not _clips_can_place(stt, new_len, idx):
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


func _on_clip_delete() -> void:
	if _building or app == null:
		return
	var clips: Array = app.music.playlist_clips()
	if clips.size() <= 1:
		return
	if _arrange_sel_clip < 0 or _arrange_sel_clip >= clips.size():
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


func _on_metro_toggled(on: bool) -> void:
	if _building:
		return
	_metro_on = on
	if _play_timer != null:
		_play_timer.wait_time = 0.02 if on else 0.035
	if not on and metro_player != null:
		metro_player.stop()
	if status_lbl != null and not playing:
		status_lbl.text = "节拍器已开启（播放时每拍响一下）" if on else "就绪"


func _make_click_stream(freq: float) -> AudioStreamWAV:
	var sr: int = MusicStudio.SAMPLE_RATE
	var n: int = int(0.045 * float(sr))
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		var t: float = float(i) / float(sr)
		var env: float = exp(-t * 85.0)
		var sv: float = sin(TAU * freq * t) * env * 0.6
		bytes.encode_s16(i * 2, int(clampf(sv, -1.0, 1.0) * 32767.0))
	var st := AudioStreamWAV.new()
	st.format = AudioStreamWAV.FORMAT_16_BITS
	st.mix_rate = sr
	st.stereo = false
	st.data = bytes
	return st


# ---------------------------------------------------------------------------
# 轨道包络宏 / 调式锁定 / 循环区间（新机制）
# ---------------------------------------------------------------------------

func _fmt_env_ms(v: int, zero_txt: String) -> String:
	return zero_txt if v <= 0 else "%d ms" % v


func _on_env_changed(v: float, key: String) -> void:
	if _building or app == null:
		return
	var tracks: Array = _tracks()
	if _current_track < 0 or _current_track >= tracks.size():
		return
	var env: Dictionary = (tracks[_current_track].get("env", {}) as Dictionary).duplicate(true)
	if key == "vib_rate":
		env[key] = clampf(v, 0.0, 12.0)
	else:
		env[key] = int(round(clampf(v, 0.0, 800.0 if key != "vib_depth" else 200.0)))
	var p: Dictionary = app.music.pattern.duplicate(true)
	p["tracks"][_current_track]["env"] = env
	_commit_pattern(p)
	_sync_env_controls()
	_schedule_preview()


func _on_env_reset() -> void:
	if _building or app == null:
		return
	_edit_pattern(func(p):
		if _current_track >= 0 and _current_track < (p.get("tracks", []) as Array).size():
			p["tracks"][_current_track]["env"] = {"atk": 0, "rel": 0, "vib_depth": 0, "vib_rate": 0.0, "vib_delay": 0}
			return true
		return false)


func _sync_env_controls() -> void:
	if env_atk_slider == null or not is_instance_valid(env_atk_slider):
		return
	var tracks: Array = _tracks()
	if tracks.is_empty() or _current_track < 0 or _current_track >= tracks.size():
		return
	var env: Dictionary = tracks[_current_track].get("env", {})
	var atk_v: int = int(env.get("atk", 0))
	var rel_v: int = int(env.get("rel", 0))
	var vib_v: int = int(env.get("vib_depth", 0))
	var rate_v: float = float(env.get("vib_rate", 0.0))
	var delay_v: int = int(env.get("vib_delay", 0))
	env_atk_slider.set_value_no_signal(float(atk_v))
	env_rel_slider.set_value_no_signal(float(rel_v))
	env_vib_slider.set_value_no_signal(float(vib_v))
	env_rate_slider.set_value_no_signal(rate_v)
	env_delay_slider.set_value_no_signal(float(delay_v))
	env_atk_lbl.text = _fmt_env_ms(atk_v, "跟随")
	env_rel_lbl.text = _fmt_env_ms(rel_v, "跟随")
	env_vib_lbl.text = "关" if vib_v <= 0 else "%d 分" % vib_v
	env_rate_lbl.text = "默认" if rate_v <= 0.05 else "%.1f Hz" % rate_v
	env_delay_lbl.text = "%d ms" % delay_v
	if env_graph != null and is_instance_valid(env_graph):
		env_graph.set_params(float(atk_v), float(rel_v), float(vib_v), rate_v, float(delay_v), _track_color(_current_track))


func _on_scale_key_pressed(key_idx: int) -> void:
	if _building or app == null:
		return
	_edit_pattern(func(p):
		p["key"] = clampi(key_idx, 0, 11)
		return true)


func _on_scale_type_pressed(scale_key: String) -> void:
	if _building or app == null:
		return
	_edit_pattern(func(p):
		p["scale"] = scale_key
		if scale_key == "chromatic":
			p["scale_lock"] = false
		return true)


func _on_scale_lock_toggled(on: bool) -> void:
	if _building or app == null:
		return
	_edit_pattern(func(p):
		p["scale_lock"] = on
		return true)


func _sync_scale_controls() -> void:
	if scale_info_lbl == null or not is_instance_valid(scale_info_lbl):
		return
	var p: Dictionary = _pattern() if app != null else {}
	var key_idx: int = clampi(int(p.get("key", 0)), 0, 11)
	var scale_key: String = str(p.get("scale", "chromatic"))
	var locked: bool = bool(p.get("scale_lock", false))
	for k in scale_key_btns.keys():
		var kb = scale_key_btns[k]
		if kb != null and is_instance_valid(kb):
			if int(k) == key_idx:
				UIKit.set_tab_active(kb)
			else:
				UIKit.set_tab_inactive(kb)
	for k in scale_type_btns.keys():
		var sb = scale_type_btns[k]
		if sb != null and is_instance_valid(sb):
			if str(k) == scale_key:
				UIKit.set_tab_active(sb)
			else:
				UIKit.set_tab_inactive(sb)
	var chromatic: bool = scale_key == "chromatic"
	if scale_lock_btn != null and is_instance_valid(scale_lock_btn):
		scale_lock_btn.set_pressed_no_signal(locked and not chromatic)
		scale_lock_btn.disabled = chromatic
		scale_lock_btn.tooltip_text = "先选一个调式（大调 / 小调 / 五声音阶等）才能锁定绘制" if chromatic else "开启后：卷帘里绘制 / 拖动音符会自动吸附到最近的调内音（鼓组不受影响）"
		if locked and not chromatic:
			UIKit.set_tab_active(scale_lock_btn)
		else:
			UIKit.set_tab_inactive(scale_lock_btn)
	var pcs: Array = MusicStudio.scale_pcs(scale_key, key_idx)
	if piano_roll != null and is_instance_valid(piano_roll):
		piano_roll.set_scale_guide([] if chromatic else pcs, locked and not chromatic)
	if scale_key == "chromatic":
		scale_info_lbl.text = "半音阶：不限制音级（选择大调 / 小调 / 五声音阶等可显示调内音）"
	else:
		var names := PackedStringArray()
		for pc in pcs:
			names.append(str(MusicStudio.KEY_NAMES[int(pc) % 12]))
		scale_info_lbl.text = "%s %s · 调内音：%s%s" % [MusicStudio.key_label(key_idx), MusicStudio.scale_label(scale_key), " ".join(names), " · 绘制已锁定" if locked else ""]


func _on_loop_toggled(on: bool) -> void:
	if _building or app == null:
		return
	var lp: Dictionary = _pattern().get("loop", {})
	var st: int = int(lp.get("start", 0))
	var ed: int = int(lp.get("end", _pattern().get("steps", 16)))
	_edit_pattern(func(p):
		p["loop"] = {"enabled": on, "start": st, "end": ed}
		return true)


func _on_loop_a() -> void:
	if _building or app == null:
		return
	var start_step: int = maxi(0, _sel_step)
	var lp: Dictionary = _pattern().get("loop", {})
	var ed: int = maxi(int(lp.get("end", int(_pattern().get("steps", 16)))), start_step + 1)
	_edit_pattern(func(p):
		p["loop"] = {"enabled": true, "start": start_step, "end": ed}
		return true)


func _on_loop_b() -> void:
	if _building or app == null:
		return
	var end_step: int = maxi(1, _sel_step + 1 if _sel_step >= 0 else int(_pattern().get("steps", 16)))
	var lp: Dictionary = _pattern().get("loop", {})
	var st: int = mini(int(lp.get("start", 0)), maxi(0, end_step - 1))
	_edit_pattern(func(p):
		p["loop"] = {"enabled": true, "start": st, "end": end_step}
		return true)


func _on_loop_fit_all() -> void:
	if _building or app == null:
		return
	var p0: Dictionary = _pattern()
	var total: int = maxi(int(p0.get("steps", 16)), app.music.song_total_steps() if _is_song_mode() else int(p0.get("steps", 16)))
	_edit_pattern(func(p):
		p["loop"] = {"enabled": true, "start": 0, "end": total}
		return true)


func _sync_loop_controls() -> void:
	if loop_info_lbl == null or not is_instance_valid(loop_info_lbl):
		return
	var p: Dictionary = _pattern() if app != null else {}
	var lp: Dictionary = p.get("loop", {})
	var en: bool = bool(lp.get("enabled", false))
	var st: int = int(lp.get("start", 0))
	var ed: int = int(lp.get("end", int(p.get("steps", 16))))
	if loop_toggle_btn != null and is_instance_valid(loop_toggle_btn):
		loop_toggle_btn.set_pressed_no_signal(en)
		if en:
			UIKit.set_tab_active(loop_toggle_btn)
		else:
			UIKit.set_tab_inactive(loop_toggle_btn)
	loop_info_lbl.text = "A 第 %d 步 → B 第 %d 步（循环 %d 步）· %s" % [st + 1, ed, maxi(1, ed - st), "已启用" if en else "未启用"]
	if loop_a_btn != null and is_instance_valid(loop_a_btn):
		loop_a_btn.text = "设 A 点（第 %d 步）" % (maxi(0, _sel_step) + 1)
	if loop_b_btn != null and is_instance_valid(loop_b_btn):
		loop_b_btn.text = "设 B 点（第 %d 步）" % (maxi(0, _sel_step) + 1)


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


func _on_pattern_add() -> void:
	if app == null:
		return
	var before: Dictionary = app.music.pattern.duplicate(true)
	var idx: int = app.music.add_pattern("", false)
	if idx < 0:
		return
	_push_history(before)
	_stop_play()
	_sel_step = -1
	_arrange_sel_clip = -1
	_open_main = false
	_set_open(idx)


func _on_pattern_duplicate() -> void:
	if app == null:
		return
	var before: Dictionary = app.music.pattern.duplicate(true)
	var act: int = int(_pattern().get("active_pattern", 0))
	var idx: int = app.music.duplicate_pattern(act, "")
	if idx < 0:
		return
	_push_history(before)
	_stop_play()
	_sel_step = -1
	_arrange_sel_clip = -1
	_open_main = false
	_set_open(idx)


func _on_pattern_delete() -> void:
	if app == null:
		return
	var pats: Array = _pattern().get("patterns", [])
	if pats.size() <= 1:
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


func _on_save_pressed() -> void:
	if app == null:
		return
	_commit_pattern(app.music.pattern, true)
	_save_dirty = false
	if _save_timer != null:
		_save_timer.stop()
	status_lbl.text = "已保存"


func _on_bpm_step(delta: float) -> void:
	if _building or app == null:
		return
	var cur: int = int(round(clampf(float(_pattern().get("bpm", 108)), 40.0, 240.0)))
	var nxt: int = clampi(cur + int(round(delta)), 40, 240)
	if nxt == cur:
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


## 鼓组也是乐器：在卷帘里直接把鼓点写进当前鼓组轨（整笔只记一步撤销）。
func _on_roll_drum_edits(edits: Array) -> void:
	if _building or app == null or edits.is_empty():
		return
	_stop_play()
	var ok: bool = _edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
		var tracks: Array = p.get("tracks", [])
		var ti: int = clampi(_current_track, 0, maxi(0, tracks.size() - 1))
		if ti < 0 or ti >= tracks.size():
			return false
		var tr2: Dictionary = tracks[ti]
		if str(tr2.get("instrument", "")) != "drumkit":
			return false
		_ensure_arrays(tr2, st)
		var changed: bool = false
		for e in edits:
			if typeof(e) != TYPE_DICTIONARY:
				continue
			var key: String = str(e.get("drum", ""))
			var sd: int = int(e.get("step", -1))
			var on: bool = bool(e.get("on", true))
			if not (key in MusicStudio.DRUM_INSTRUMENTS) or sd < 0 or sd >= st:
				continue
			var cell: Array = tr2["notes"][sd] if tr2["notes"][sd] is Array else []
			if on and not cell.has(key):
				cell.append(key)
				changed = true
			elif not on and cell.has(key):
				cell.erase(key)
				changed = true
			tr2["notes"][sd] = cell
			tr2["lens"][sd] = 1
			tr2["vels"][sd] = clampi(_new_vel, 1, 127) if not cell.is_empty() else 100
		return changed)
	if ok:
		_sel_step = -1
		refresh_from_model()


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
		return
	_push_history(before)
	_current_track = 0
	_sel_step = -1
	_play_slot = 0
	refresh_from_model()
	_scroll_track_view()
	status_lbl.text = "已导入 MIDI · %d 轨 · %d 步 · BPM %d" % [int(res.get("tracks", 0)), int(res.get("steps", 0)), int(res.get("bpm", 108))]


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


func _on_add_track() -> void:
	if app == null:
		return
	if _tracks().size() >= MusicStudio.MAX_TRACKS:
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


func _on_remove_track() -> void:
	if _tracks().size() <= 1:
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
	var steps: int = clampi(int(_pattern().get("steps", 16)), 16, MusicStudio.MAX_STEPS)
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
		return
	for item in CHORD_OPTS:
		if str(item[0]) == ctype:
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


func _on_clear_track() -> void:
	_edit_pattern(func(p):
		var tr2: Dictionary = p["tracks"][_current_track]
		var st: int = clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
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
		var st: int = clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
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
		var st: int = clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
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


func _on_cell_clicked(row_idx, step: int) -> void:
	if app == null:
		return
	_stop_play()
	var ok: bool = _edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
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
		var st: int = clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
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
		var st: int = clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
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
		_apply_len_to_selected(lv)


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
		len_row_hint.text = ""
	var sl: int = _selected_note_len()
	if step_len_lbl != null and is_instance_valid(step_len_lbl):
		if sl > 0:
			step_len_lbl.text = "%d 步·所选" % sl
			step_len_lbl.add_theme_color_override("font_color", Color("#F2B84B"))
		else:
			step_len_lbl.text = "%d 步" % _new_len
			step_len_lbl.add_theme_color_override("font_color", UIKit.ACCENT)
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
			return
		_apply_len_to_selected(want)
		_update_len_buttons()
		return
	var nv: int = clampi(_new_len + delta, 1, 16)
	if nv == _new_len:
		return
	_set_new_len(nv)


## 给选中音符套用时值。加长时遇到右边同音高已有音符 / 尾端 → 失败（不吞已有音符）。
func _apply_len_to_selected(lv: int) -> bool:
	if _building or _sel_step < 0 or app == null:
		return false
	var tracks: Array = _tracks()
	if _current_track < 0 or _current_track >= tracks.size():
		return false
	if str(tracks[_current_track].get("instrument", "pluck")) == "drumkit":
		return false
	var target_step: int = _sel_step
	var ok: bool = _edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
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
		var st: int = clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
		var tr2: Dictionary = p["tracks"][_current_track]
		_ensure_arrays(tr2, st)
		if target_step < 0 or target_step >= st or MusicStudio._note_list(tr2["notes"][target_step]).is_empty():
			return false
		tr2["vels"][target_step] = _new_vel
		return true)


func _on_delete_selected() -> void:
	if _sel_step < 0:
		return
	_on_note_right_clicked(_sel_step)


# ---------------------------------------------------------------------------
# 步数 / 速度 / 摇摆
# ---------------------------------------------------------------------------

func _request_steps(target: int) -> void:
	if _building or app == null:
		return
	var cur: int = clampi(int(_pattern().get("steps", 16)), 16, MusicStudio.MAX_STEPS)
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
			trim_dialog.dialog_text = "第 %d–%d 步之后还有音符，切到 %d 步会丢弃这些音符。继续吗？" % [target + 1, cur, target]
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


func _on_fill_drum_bar() -> void:
	if _current_track < 0 or _current_track >= _tracks().size():
		return
	if str(_tracks()[_current_track].get("instrument", "")) != "drumkit":
		return
	var base_step: int = maxi(0, _sel_step)
	_edit_pattern(func(p):
		var st: int = clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
		var tr2: Dictionary = p["tracks"][_current_track]
		_ensure_arrays(tr2, st)
		var drum_rows: Array = tr2.get("rows", [])
		if drum_rows.is_empty():
			return false
		var base: int = base_step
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
	_play_slot = 0
	_open_main = true
	_arrange_sel_clip = -1
	_arrange_sel_src = 0
	_arrange_play_step = -1
	refresh_from_model()
	_scroll_track_view()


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
	var st: int = clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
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
# 横向滚动条 / 自动加长 / 波形对齐
# ---------------------------------------------------------------------------

func _sync_scrollbars() -> void:
	if roll_hbar == null or arr_hbar == null:
		return
	_syncing_hbar = true
	if piano_roll != null and is_instance_valid(piano_roll):
		var cw: float = piano_roll.cell_w()
		var content: float = piano_roll.content_w()
		var vw: float = maxf(piano_roll.size.x - piano_roll.label_w() - 2.0, 10.0)
		var extra: float = cw * 16.0 if piano_roll.steps < MusicStudio.MAX_STEPS else 0.0
		roll_hbar.min_value = 0.0
		roll_hbar.page = vw
		roll_hbar.max_value = maxf(content, vw) + extra
		roll_hbar.value = piano_roll.view_px
	if arrange_view != null and is_instance_valid(arrange_view):
		var bw: float = arrange_view.bar_w()
		var content2: float = arrange_view.content_w()
		var vw2: float = maxf(arrange_view.size.x - arrange_view.label_w() - 2.0, 10.0)
		var extra2: float = bw * 2.0 if arrange_view.bars < 64 else 0.0
		arr_hbar.min_value = 0.0
		arr_hbar.page = vw2
		arr_hbar.max_value = maxf(content2, vw2) + extra2
		arr_hbar.value = arrange_view.view_px
	_syncing_hbar = false


func _on_roll_view_changed(_px: float) -> void:
	if _syncing_hbar:
		return
	_sync_scrollbars()
	_sync_wave_window()


func _on_arr_view_changed(_px: float) -> void:
	if _syncing_hbar:
		return
	_sync_scrollbars()
	_sync_wave_window()


## 卷帘滚动条：拖动 → 卷帘横向滚动 + 波形时间窗同步；拖到最右端 → 自动加 32 步继续延长。
func _on_roll_hbar_changed(v: float) -> void:
	if _syncing_hbar:
		return
	if piano_roll != null and is_instance_valid(piano_roll):
		piano_roll.set_view_px(v)
	_sync_scrollbars()
	_sync_wave_window()
	if roll_hbar.value >= roll_hbar.max_value - roll_hbar.page - 1.0:
		if _roll_extend_armed:
			_extend_roll_steps()
	else:
		_roll_extend_armed = true


## 卷帘自动加长：步数 +32（最多到 2048 步），可撤销。
func _extend_roll_steps() -> void:
	if _building or app == null:
		return
	var st: int = clampi(int(_pattern().get("steps", 16)), 16, MusicStudio.MAX_STEPS)
	if st >= MusicStudio.MAX_STEPS:
		return
	_roll_extend_armed = false
	_stop_play()
	var target: int = mini(st + 32, MusicStudio.MAX_STEPS)
	var ok: bool = _edit_pattern(func(p):
		p["steps"] = target
		return true)
	if ok:
		refresh_from_model()


## 编排滚动条：拖动 → Main 横向滚动 + 波形同步；拖到最右端 → 时间轴自动加长。
func _on_arr_hbar_changed(v: float) -> void:
	if _syncing_hbar:
		return
	if arrange_view != null and is_instance_valid(arrange_view):
		arrange_view.set_view_px(v)
	_sync_scrollbars()
	_sync_wave_window()
	if arr_hbar.value >= arr_hbar.max_value - arr_hbar.page - 1.0:
		if _arr_extend_armed:
			_arr_extend_armed = false
			_arrange_bars_extra = mini(_arrange_bars_extra + 2, 32)
			_sync_arrange_controls()
	else:
		_arr_extend_armed = true


## 让顶部波形的时间窗 = 当前视图（卷帘或编排）的可视时间窗，和下方拍线逐像素对齐。
func _sync_wave_window() -> void:
	if waveform == null or not is_instance_valid(waveform):
		return
	if _open_main and arrange_view != null and is_instance_valid(arrange_view):
		var sp: Vector2 = arrange_view.visible_step_span()
		waveform.set_window(sp.x, sp.y, arrange_view.label_w())
	elif piano_roll != null and is_instance_valid(piano_roll):
		var sp2: Vector2 = piano_roll.visible_step_span()
		waveform.set_window(sp2.x, sp2.y, piano_roll.label_w())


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
		var total: int = ms.song_total_steps() if song_mode else clampi(int(snapshot.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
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
					_sync_wave_window()
				if want:
					_begin_play(_stream_cache, _peaks_cache, bool(res.get("song", false)))
		i -= 1
	if _render_threads.is_empty():
		set_process(false)


func _begin_play(stream: AudioStreamWAV, peaks: PackedFloat32Array, song_mode: bool) -> void:
	if app == null or stream == null:
		return
	var p_now: Dictionary = app.music.pattern
	var bpm_now: float = maxf(float(p_now.get("bpm", 108)), 20.0)
	var step_sec_now: float = 60.0 / bpm_now / 4.0
	var total_samples: float = float(stream.data.size()) / 4.0
	var stream_total: float = maxf(total_samples / float(stream.mix_rate), 0.05)
	_play_song_mode = song_mode
	_play_steps_per_pat = clampi(int(p_now.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
	_play_total_steps = app.music.song_total_steps() if song_mode else _play_steps_per_pat
	# 循环区间 A/B：直接改 AudioStreamWAV 的 loop_begin/loop_end（单位：采样帧），并从循环起点开始播放
	var loop_begin_sec: float = 0.0
	var loop_end_sec: float = stream_total
	var lp: Dictionary = p_now.get("loop", {})
	var loop_used: bool = bool(lp.get("enabled", false))
	if loop_used:
		var ls: int = clampi(int(lp.get("start", 0)), 0, maxi(0, _play_total_steps - 1))
		var le: int = clampi(int(lp.get("end", _play_total_steps)), ls + 1, _play_total_steps)
		loop_begin_sec = clampf(float(ls) * step_sec_now, 0.0, maxf(stream_total - 0.02, 0.0))
		loop_end_sec = clampf(float(le) * step_sec_now, loop_begin_sec + 0.02, stream_total)
		loop_used = loop_end_sec > loop_begin_sec + 0.02
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = int(round(loop_begin_sec * float(stream.mix_rate)))
	stream.loop_end = int(round(loop_end_sec * float(stream.mix_rate)))
	player.stream = stream
	player.play(loop_begin_sec)
	playing = true
	play_btn.text = "停止"
	_loop_dur = maxf(loop_end_sec - loop_begin_sec, 0.05)
	_play_loop_start_sec = loop_begin_sec
	_play_stream_dur = stream_total
	_play_peaks = peaks
	_play_sub = 4
	_play_t0 = Time.get_ticks_msec()
	_play_timer.wait_time = 0.02 if _metro_on else 0.035
	_play_timer.start()
	_metro_beat_idx = int(floor(loop_begin_sec / maxf(step_sec_now * 4.0, 0.01))) - 1
	piano_roll.set_play_step(-1)
	if meter != null:
		meter.reset()
	if waveform != null and is_instance_valid(waveform):
		waveform.set_play_frac(0.0)
	var loop_tail: String = ""
	if loop_used:
		loop_tail = " · 循环第 %d–%d 步" % [int(lp.get("start", 0)) + 1, maxi(int(lp.get("end", 16)), int(lp.get("start", 0)) + 1)]
	if song_mode:
		status_lbl.text = "歌曲播放 · %d 个 clip · %d 步 · BPM %d · %.2f 秒%s" % [app.music.playlist_clips().size(), _play_total_steps, int(p_now.get("bpm", 108)), _loop_dur, loop_tail]
	else:
		status_lbl.text = "循环播放 · BPM %d · 摇摆 %d%% · %d 步 · %.2f 秒%s" % [int(p_now.get("bpm", 108)), int(p_now.get("swing", 0)), _play_steps_per_pat, _loop_dur, loop_tail]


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
	if metro_player != null and metro_player.playing:
		metro_player.stop()
	_metro_beat_idx = -1
	if play_btn != null:
		play_btn.text = "播放"
	if piano_roll != null:
		piano_roll.set_play_step(-1)
	if arrange_view != null and is_instance_valid(arrange_view):
		arrange_view.set_play_step(-1)
	_arrange_play_step = -1
	if meter != null:
		meter.reset()
	if waveform != null and is_instance_valid(waveform):
		waveform.clear_playhead()


func _follow_playhead(step: int) -> void:
	if piano_roll == null or not is_instance_valid(piano_roll):
		return
	piano_roll.scroll_to_step(step)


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
	var pos: float = _play_loop_start_sec + fmod(elapsed, maxf(_loop_dur, 0.05))
	var p: Dictionary = app.music.pattern
	var bpm: float = maxf(float(p.get("bpm", 108)), 20.0)
	var step_sec: float = 60.0 / bpm / 4.0
	_update_stereo_meter(pos, step_sec)
	if _metro_on and metro_player != null and is_instance_valid(metro_player):
		var beat_len: float = maxf(step_sec * 4.0, 0.02)
		var beat_idx: int = int(floor((pos - _play_loop_start_sec) / beat_len))
		if beat_idx != _metro_beat_idx:
			_metro_beat_idx = beat_idx
			metro_player.stream = _metro_accent if (beat_idx % 4) == 0 else _metro_click
			metro_player.play()
	if waveform != null and is_instance_valid(waveform):
		waveform.set_play_frac(clampf(pos / maxf(_play_stream_dur, 0.05), 0.0, 1.0))
	var st: int = clampi(int(p.get("steps", 16)), 16, MusicStudio.MAX_STEPS)
	if _play_song_mode:
		# 整首编排：Main 行播放头走全局步；鼓分区与（打开某个调时的）卷帘跟着走
		var total: int = maxi(_play_total_steps, 1)
		var gstep: int = int(pos / step_sec) % total
		_arrange_play_step = gstep
		if arrange_view != null and is_instance_valid(arrange_view):
			arrange_view.set_play_step(gstep)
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
		status_lbl.text = "歌曲 · 第 %d 步 / 共 %d 步%s · BPM %d" % [gstep + 1, total, who, int(bpm)]
		return
	# 单 pattern 循环（打开某个调 = 只循环这个调）
	var step: int = int(pos / step_sec) % st
	piano_roll.set_play_step(step)
	if not _open_main:
		_follow_playhead(step)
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
		return
	var abs_path := _abs_export_path(raw, "wav")
	var res: Dictionary = app.music.export_wav(abs_path, _is_song_mode())
	if not bool(res.get("ok", false)):
		status_lbl.text = "导出失败：" + str(res.get("error", ""))
		return
	app.notify_files_changed()
	var scope_txt: String = "整首编排" if _is_song_mode() else ("当前调 " + _pat_display_name(int(_pattern().get("active_pattern", 0))))
	status_lbl.text = "已导出 %s · %s · %.2f 秒" % [raw, Util.format_bytes(int(res.get("size", 0))), float(res.get("duration_sec", 0.0))]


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
		return
	app.notify_files_changed()
	var scope_txt: String = "整首编排" if _is_song_mode() else ("当前调 " + _pat_display_name(int(_pattern().get("active_pattern", 0))))
	status_lbl.text = "已导出 %s · %s · %d 轨" % [mid_raw, Util.format_bytes(int(res.get("size", 0))), int(res.get("tracks", 0))]

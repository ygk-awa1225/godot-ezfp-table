# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## Pixel Forge 音乐工作室：最多 8 轨 × 16–2048 步（自由长度，拖到底自动加长）的离线芯片合成器、采样器与音序器。
## 人机共用同一份工程：25 键两八度音域（鼓组 16 件）、每音符时值/力度、每轨乐器（含 WAV 采样器）/和弦类型/音量/声像/延迟/音色滤波/效果链（混响/失真/降位/合唱/压缩/高通）/静音/独奏、摇摆与主音量、主效果。
## 多 Pattern 音型库 + Playlist 段落编排（歌曲模式），可渲染整曲。离线渲染为 44.1kHz 16-bit 立体声 WAV（循环无缝、效果尾音回卷、smpl 循环块），
## 可导出 / 导入标准 MIDI（SMF format 1）。不依赖任何音频素材或第三方代码。

const Util = preload("res://addons/tablet_forge_core/core/util.gd")

signal changed

const STEPS := 16
const MAX_STEPS := 2048
const MAX_TRACKS := 8
const SAMPLE_RATE := 44100
const MELODIC_INSTRUMENTS := ["pluck", "bass", "pad", "sine", "triangle", "square", "saw", "pulse25", "pulse12", "bell", "organ", "lead", "chipbass", "sub", "fm", "brass", "strings", "flute", "marimba", "koto", "noise"]
const DRUM_INSTRUMENTS := ["kick", "snare", "hat", "openhat", "clap", "tom", "rim", "cowbell", "shaker", "crash", "ride", "clave", "woodblock", "conga", "zap", "sub808"]
const ALL_INSTRUMENTS := ["pluck", "bass", "pad", "sine", "triangle", "square", "saw", "pulse25", "pulse12", "bell", "organ", "lead", "chipbass", "sub", "fm", "brass", "strings", "flute", "marimba", "koto", "noise", "drumkit", "sampler"]
const CHIP_INSTRUMENTS := ["square", "pulse25", "pulse12", "triangle", "saw", "lead", "chipbass", "noise", "drumkit"]
const MAX_PATTERNS := 16
const MAX_PLAYLIST := 32
const MAX_NOTE_LEN := 32
const MAX_CLIP_BARS := 128
const FX_KEYS := ["reverb", "drive", "crush", "chorus", "comp", "hp"]
const MASTER_FX_KEYS := ["reverb", "drive", "crush", "comp"]
const DEFAULT_DRUM_ROWS := ["kick", "snare", "hat", "openhat", "clap", "tom", "rim", "cowbell", "shaker", "crash", "ride", "clave", "woodblock", "conga", "zap", "sub808"]
const CHORD_TYPES := ["off", "major", "minor", "maj7", "min7", "sus4", "power", "octave"]
## 调式（参照 Bosca Ceoil Blue 的「音阶约束」机制）：卷帘开启锁定时，离调音会自动吸附到最近的调内音。
const SCALE_OPTS := [["chromatic", "半音阶"], ["major", "自然大调"], ["minor", "自然小调"], ["penta", "五声音阶"], ["dorian", "多利亚"], ["mixolydian", "混合利底亚"], ["blues", "蓝调"]]
const SCALE_INTERVALS := {
	"chromatic": [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11],
	"major": [0, 2, 4, 5, 7, 9, 11],
	"minor": [0, 2, 3, 5, 7, 8, 10],
	"penta": [0, 2, 4, 7, 9],
	"dorian": [0, 2, 3, 5, 7, 9, 10],
	"mixolydian": [0, 2, 4, 5, 7, 9, 10],
	"blues": [0, 3, 5, 6, 7, 10]
}
const KEY_NAMES := ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
## 轨道默认包络宏（0 表示沿用音色预设；vib_depth 单位：音分 cents，1 半音 = 100）。
const DEFAULT_ENV := {"atk": 0, "rel": 0, "vib_depth": 0, "vib_rate": 0.0, "vib_delay": 0}
const CHORD_INTERVALS := {
	"off": [0], "major": [0, 4, 7], "minor": [0, 3, 7], "maj7": [0, 4, 7, 11],
	"min7": [0, 3, 7, 10], "sus4": [0, 5, 7], "power": [0, 7], "octave": [0, 12]
}
const INSTRUMENT_LABELS := {
	"pluck": "拨弦 pluck", "bass": "低音 bass", "pad": "铺底 pad", "sine": "正弦 sine",
	"triangle": "三角 triangle", "square": "方波 square", "saw": "锯齿 saw",
	"pulse25": "脉冲25% pulse", "pulse12": "脉冲12% pulse", "bell": "钟琴 bell",
	"organ": "风琴 organ", "lead": "主音 lead", "chipbass": "芯片贝斯 chipbass",
	"sub": "次低音 sub", "fm": "电钢 fm", "brass": "铜管 brass", "strings": "弦乐 strings",
	"flute": "长笛 flute", "marimba": "马林巴 marimba", "koto": "古筝 koto",
	"noise": "噪声 noise", "drumkit": "鼓组 drumkit", "sampler": "采样器 sampler"
}

var store_path: String = ""
var pattern: Dictionary = {}
var _sample_cache: Dictionary = {}


static func note_to_midi(note: String) -> int:
	var s := note.strip_edges()
	if s.length() < 2:
		return -1
	var letter := s.substr(0, 1).to_upper()
	var base := {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}.get(letter, -999)
	if base == -999:
		return -1
	var idx := 1
	var acc := 0
	while idx < s.length() and (s[idx] == "#" or s[idx] == "b"):
		acc += 1 if s[idx] == "#" else -1
		idx += 1
	var octv := int(s.substr(idx))
	if octv < -1 or octv > 9:
		return -1
	return base + acc + (octv + 1) * 12


static func midi_to_note(midi: int) -> String:
	var names := ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
	var m: int = clampi(midi, 0, 127)
	return "%s%d" % [names[m % 12], int(m / 12) - 1]


static func midi_to_freq(midi: int) -> float:
	return 440.0 * pow(2.0, float(midi - 69) / 12.0)


## 旋律轨音域覆盖完整 MIDI 0–127（C-1 到 G9），不再按乐器把音域锁死在两八度。
static func default_rows_for(inst: String) -> Array:
	if inst == "drumkit":
		return DEFAULT_DRUM_ROWS.duplicate()
	var out: Array = []
	for m in range(128):
		out.append(midi_to_note(m))
	return out


static func _default_len_for(inst: String) -> int:
	return 2 if inst == "pad" else 1


## 归一化任意音符值为 Array[String]：兼容旧存档的单音 String / null 与新式多音数组。
## 每一步可容纳多个音名，同一 step 上的多个音即为和弦。
static func _note_list(value) -> Array:
	if value == null:
		return []
	var t: int = typeof(value)
	if t == TYPE_STRING:
		var s: String = str(value).strip_edges()
		return [s] if s != "" else []
	if t == TYPE_ARRAY:
		var out: Array = []
		for x in value:
			if typeof(x) == TYPE_STRING:
				var s2: String = str(x).strip_edges()
				if s2 != "" and not out.has(s2):
					out.append(s2)
		return out
	return []


## 空音符数组：每一步都是空数组（可容纳多个音）。
static func _blank_notes(n: int) -> Array:
	var out: Array = []
	for i in range(n):
		out.append([])
	return out


static func _filled_ints(n: int, v: int) -> Array:
	var out: Array = []
	for i in range(n):
		out.append(v)
	return out


static func _make_track(id: String, name: String, inst: String, chord_type: String, rows: Array, steps: int, notes: Array = [], lens: Array = [], vels: Array = [], extras: Dictionary = {}) -> Dictionary:
	var ns: Array = []
	for i in range(steps):
		ns.append(_note_list(notes[i] if i < notes.size() else null))
	var ls: Array = lens.duplicate()
	var vs: Array = vels.duplicate()
	while ls.size() < steps:
		ls.append(_default_len_for(inst))
	while vs.size() < steps:
		vs.append(100)
	ls.resize(steps)
	vs.resize(steps)
	var tr := {
		"id": id, "name": name, "instrument": inst,
		"chord_type": chord_type, "chord": chord_type != "off" and inst != "drumkit" and inst != "sampler",
		"mute": false, "solo": false, "volume": 1.0,
		"pan": 0.0, "echo": 0.0, "tone": 100.0,
		"fx": _sanitize_fx({}),
		"sample_path": "", "sample_root": "C4", "sample_gain": 1.0, "sample_loop": false,
		"tune": 0.0, "duty": 0.0,
		"env": _sanitize_env({}),
		"rows": rows.duplicate(), "notes": ns, "lens": ls, "vels": vs
	}
	for k in extras.keys():
		tr[k] = extras[k]
	return tr


static func default_pattern(p_mode: String = "standard") -> Dictionary:
	if str(p_mode) == "chip":
		return _default_chip_pattern()
	var steps: int = STEPS
	var lead_notes: Array = _blank_notes(steps)
	var bass_notes: Array = _blank_notes(steps)
	var pad_notes: Array = _blank_notes(steps)
	var drum_notes: Array = _blank_notes(steps)
	# 旋律轨：单音（可在卷帘上叠成和弦）
	lead_notes[0] = ["C5"]
	lead_notes[2] = ["E5"]
	lead_notes[4] = ["G5"]
	lead_notes[6] = ["E5"]
	lead_notes[8] = ["A5"]
	lead_notes[10] = ["G5"]
	lead_notes[12] = ["E5"]
	lead_notes[14] = ["D5"]
	bass_notes[0] = ["C2"]
	bass_notes[3] = ["C2"]
	bass_notes[4] = ["C2"]
	bass_notes[8] = ["G2"]
	bass_notes[11] = ["G2"]
	bass_notes[12] = ["A2"]
	# 和弦轨：默认演示「一步多音」——每步同时叠三个音构成真正的和弦
	pad_notes[0] = ["C4", "E4", "G4"]
	pad_notes[8] = ["A3", "C4", "E4"]
	pad_notes[12] = ["F3", "A3", "C4"]
	# 鼓组：一步可叠多件（底鼓 + 闭镲同时）
	for i in [0, 8]:
		drum_notes[i] = ["kick", "hat"]
	for i in [4, 12]:
		drum_notes[i] = ["snare", "hat"]
	for i in [2, 6, 10, 14]:
		drum_notes[i] = ["hat"]
	var lead_lens: Array = _filled_ints(steps, 1)
	var bass_lens: Array = _filled_ints(steps, 1)
	var pad_lens: Array = _filled_ints(steps, 2)
	var drum_lens: Array = _filled_ints(steps, 1)
	var tracks: Array = [
		_make_track("lead", "主旋律", "pluck", "off", default_rows_for("pluck"), steps, lead_notes, lead_lens, _filled_ints(steps, 100), {"pan": -0.15, "echo": 16.0, "tone": 94.0}),
		_make_track("bass", "低音", "bass", "off", default_rows_for("bass"), steps, bass_notes, bass_lens, _filled_ints(steps, 104), {"pan": 0.0, "echo": 0.0, "tone": 78.0}),
		_make_track("pad", "和弦", "pad", "major", default_rows_for("pad"), steps, pad_notes, pad_lens, _filled_ints(steps, 86), {"pan": 0.2, "echo": 26.0, "tone": 76.0}),
		_make_track("drums", "鼓组", "drumkit", "off", default_rows_for("drumkit"), steps, drum_notes, drum_lens, _filled_ints(steps, 106), {"pan": 0.0, "echo": 6.0, "tone": 100.0})
	]
	var pat_data: Dictionary = {}
	for tr in tracks:
		pat_data[str(tr["id"])] = {"notes": (tr["notes"] as Array).duplicate(), "lens": (tr["lens"] as Array).duplicate(), "vels": (tr["vels"] as Array).duplicate()}
	return {
		"mode": "standard",
		"bpm": 108, "steps": steps, "swing": 0, "master": 1.0,
		"key": 0, "scale": "chromatic", "scale_lock": false,
		"loop": {"enabled": false, "start": 0, "end": steps},
		"master_fx": {"reverb": 0.0, "drive": 0.0, "crush": 0.0, "comp": 0.0},
		"tracks": tracks,
		"patterns": [{"name": "Pattern 1", "data": pat_data}],
		"active_pattern": 0,
		"playlist": [0],
		"play_mode": "pattern"
	}


## 8bit 简化模式的新建工程：只保留芯片四音色轨道（两路脉冲 + 三角贝斯 + 噪声鼓），16 步起步。
static func _default_chip_pattern() -> Dictionary:
	var steps: int = STEPS
	var p1_notes: Array = _blank_notes(steps)
	var p2_notes: Array = _blank_notes(steps)
	var tri_notes: Array = _blank_notes(steps)
	var drum_notes: Array = _blank_notes(steps)
	for pair in [[0, "C5"], [2, "E5"], [4, "G5"], [6, "C6"], [8, "B5"], [10, "G5"], [12, "E5"], [14, "D5"]]:
		p1_notes[int(pair[0])] = [str(pair[1])]
	for pair in [[0, "G4"], [4, "E4"], [8, "A4"], [12, "F4"]]:
		p2_notes[int(pair[0])] = [str(pair[1])]
	for pair in [[0, "C2"], [2, "C2"], [4, "C2"], [6, "D2"], [8, "F2"], [10, "F2"], [12, "G2"], [14, "G2"]]:
		tri_notes[int(pair[0])] = [str(pair[1])]
	for i in [0, 8]:
		drum_notes[i] = ["kick", "hat"]
	for i in [4, 12]:
		drum_notes[i] = ["snare", "hat"]
	for i in [2, 6, 10, 14]:
		drum_notes[i] = ["hat"]
	var l1: Array = _filled_ints(steps, 1)
	var l2: Array = _filled_ints(steps, 1)
	var l3: Array = _filled_ints(steps, 1)
	var l4: Array = _filled_ints(steps, 1)
	var tracks: Array = [
		_make_track("pulse1", "脉冲1", "pulse25", "off", default_rows_for("pulse25"), steps, p1_notes, l1, _filled_ints(steps, 108), {"pan": -0.28}),
		_make_track("pulse2", "脉冲2", "pulse12", "off", default_rows_for("pulse12"), steps, p2_notes, l2, _filled_ints(steps, 88), {"pan": 0.28, "volume": 0.86}),
		_make_track("tri", "三角贝斯", "triangle", "off", default_rows_for("bass"), steps, tri_notes, l3, _filled_ints(steps, 104), {"pan": 0.0}),
		_make_track("noise", "噪声鼓", "drumkit", "off", default_rows_for("drumkit"), steps, drum_notes, l4, _filled_ints(steps, 106), {"pan": 0.0, "volume": 0.95})
	]
	var pat_data: Dictionary = {}
	for tr in tracks:
		pat_data[str(tr["id"])] = {"notes": (tr["notes"] as Array).duplicate(), "lens": (tr["lens"] as Array).duplicate(), "vels": (tr["vels"] as Array).duplicate()}
	return {
		"mode": "chip",
		"bpm": 128, "steps": steps, "swing": 0, "master": 1.0,
		"key": 0, "scale": "chromatic", "scale_lock": false,
		"loop": {"enabled": false, "start": 0, "end": steps},
		"master_fx": {"reverb": 0.0, "drive": 0.0, "crush": 0.0, "comp": 0.0},
		"tracks": tracks,
		"patterns": [{"name": "Pattern 1", "data": pat_data}],
		"active_pattern": 0,
		"playlist": [0],
		"play_mode": "pattern"
	}


## 从渲染好的立体声流里按每步 4 段提取左右声道峰值，用于播放时的 L/R 电平表（在渲染线程里调用）。
func stream_peaks(st: AudioStreamWAV, total_steps: int, sub: int = 4) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var seg_total: int = maxi(total_steps, 1) * sub
	out.resize(seg_total * 2)
	out.fill(0.0)
	if st == null:
		return out
	var d: PackedByteArray = st.data
	var frames: int = int(d.size() / 4)
	if frames <= 0:
		return out
	for i in range(0, frames, 4):
		var seg: int = mini(int(float(i) * float(seg_total) / float(frames)), seg_total - 1)
		var l: float = absf(float(d.decode_s16(i * 4)) / 32767.0)
		var r: float = absf(float(d.decode_s16(i * 4 + 2)) / 32767.0)
		if l > out[seg * 2]:
			out[seg * 2] = l
		if r > out[seg * 2 + 1]:
			out[seg * 2 + 1] = r
	return out


## 整段音频的镜像波形峰值（bins 个分箱，取左右声道绝对值最大），供配乐工作台的波形条绘制。
func stream_waveform(st: AudioStreamWAV, bins: int = 400) -> PackedFloat32Array:
	var n: int = maxi(bins, 8)
	var out := PackedFloat32Array()
	out.resize(n)
	out.fill(0.0)
	if st == null:
		return out
	var d: PackedByteArray = st.data
	var frames: int = int(d.size() / 4)
	if frames <= 0:
		return out
	for f in range(frames):
		var seg: int = mini(int(float(f) * float(n) / float(frames)), n - 1)
		var l: float = absf(float(d.decode_s16(f * 4)) / 32767.0)
		var r: float = absf(float(d.decode_s16(f * 4 + 2)) / 32767.0)
		var v: float = maxf(l, r)
		if v > out[seg]:
			out[seg] = v
	return out


## 左右声道分开的整段波形峰值（bins 个分箱）：返回 [PackedFloat32Array 左, PackedFloat32Array 右]。
## 波形条上半画 L、下半画 R，做声像（左右声道）调整时能直接看出两边的变化。
func stream_waveform_lr(st: AudioStreamWAV, bins: int = 400) -> Array:
	var n: int = maxi(bins, 8)
	var l_out := PackedFloat32Array()
	var r_out := PackedFloat32Array()
	l_out.resize(n)
	r_out.resize(n)
	l_out.fill(0.0)
	r_out.fill(0.0)
	if st == null:
		return [l_out, r_out]
	var d: PackedByteArray = st.data
	var frames: int = int(d.size() / 4)
	if frames <= 0:
		return [l_out, r_out]
	for f in range(frames):
		var seg: int = mini(int(float(f) * float(n) / float(frames)), n - 1)
		var l: float = absf(float(d.decode_s16(f * 4)) / 32767.0)
		var r: float = absf(float(d.decode_s16(f * 4 + 2)) / 32767.0)
		if l > l_out[seg]:
			l_out[seg] = l
		if r > r_out[seg]:
			r_out[seg] = r
	return [l_out, r_out]


## 方波 / 脉冲波的实际占空比（0..1）：duty_pct 为 0 时用乐器预设，否则用轨道自定义（3%–50%）。
static func duty_effective(inst: String, duty_pct: float = 0.0) -> float:
	var d := 0.5
	if inst == "pulse25":
		d = 0.25
	elif inst == "pulse12":
		d = 0.125
	elif inst == "lead":
		d = 0.3
	if duty_pct > 0.0 and (inst == "square" or inst == "pulse25" or inst == "pulse12" or inst == "lead"):
		d = clampf(duty_pct / 100.0, 0.03, 0.5)
	return d


## 一个周期的音色波形（-1..1），用于「音色」栏目里的实时波形预览与卷帘音符块纹路。
## 波形形状与 _render_pitched / _render_drum 保持一致；drumkit 用固定种子噪声，重绘不闪烁。
static func instrument_wave_preview(inst: String, duty_pct: float = 0.0, points: int = 48) -> PackedFloat32Array:
	var n: int = maxi(8, points)
	var out := PackedFloat32Array()
	out.resize(n)
	var inst_v: String = inst if inst in ALL_INSTRUMENTS else "pluck"
	var duty_eff: float = duty_effective(inst_v, duty_pct)
	var peak := 0.0001
	for i in range(n):
		var ph: float = float(i) / float(n)
		var p: float = ph * TAU
		var x := 0.0
		match inst_v:
			"pluck":
				var tri: float = 2.0 * absf(2.0 * (ph - floor(ph + 0.5))) - 1.0
				var saw1: float = 2.0 * (ph - floor(ph + 0.5))
				x = 0.55 * tri + 0.35 * sin(p) + 0.14 * saw1
			"bass":
				x = 0.46 * (1.0 if sin(p) >= 0.0 else -1.0) + 0.52 * sin(p * 0.5) + 0.12 * sin(p * 2.0)
			"pad":
				x = (sin(p) + 0.55 * sin(p * 1.004) + 0.55 * sin(p * 0.996) + 0.22 * sin(p * 2.0)) * 0.42
			"sine":
				x = sin(p)
			"triangle":
				x = 2.0 * absf(2.0 * (ph - floor(ph + 0.5))) - 1.0
			"square":
				x = (1.0 if ph < duty_eff else -1.0) * 0.82 + 0.18 * sin(p)
			"pulse25", "pulse12":
				var pg: float = 0.8 if inst_v == "pulse25" else 0.78
				x = (1.0 if ph < duty_eff else -1.0) * pg + (1.0 - pg) * sin(p)
			"saw":
				x = 2.0 * (ph - floor(ph + 0.5)) * 0.8 + 0.2 * sin(p)
			"bell":
				x = sin(p + 2.4 * sin(p * 3.0)) + 0.22 * sin(p * 2.0)
			"organ":
				x = (sin(p) + 0.52 * sin(p * 2.0) + 0.3 * sin(p * 3.0) + 0.16 * sin(p * 4.0)) * 0.48
			"lead":
				x = (1.0 if ph < 0.3 else -1.0) * 0.72 + 0.26 * sin(p * 2.0) + 0.12 * sin(p * 0.5)
			"chipbass":
				var tri_c: float = 2.0 * absf(2.0 * (ph - floor(ph + 0.5))) - 1.0
				x = 0.46 * tri_c + 0.42 * (1.0 if ph < 0.5 else -1.0) + 0.12 * sin(p * 0.5)
			"sub":
				x = sin(p) + 0.12 * sin(p * 2.0)
			"fm":
				x = sin(p + 1.9 * sin(p * 2.0)) + 0.14 * sin(p * 2.0)
			"brass":
				var saw_b: float = 2.0 * (ph - floor(ph + 0.5))
				x = 0.62 * saw_b + 0.38 * sin(p) + 0.12 * sin(p * 2.0)
			"strings":
				var s1: float = 2.0 * (ph - floor(ph + 0.5))
				var s2: float = 2.0 * (fposmod(ph * 1.006, 1.0) - 0.5)
				var s3: float = 2.0 * (fposmod(ph * 0.994, 1.0) - 0.5)
				x = (s1 + s2 + s3) * 0.28 + 0.12 * sin(p * 2.0)
			"flute":
				x = sin(p) + 0.2 * sin(p * 2.0) + 0.06 * sin(p * 3.0)
			"marimba":
				x = sin(p) + 0.34 * sin(p * 4.0) + 0.16 * sin(p * 2.0)
			"koto":
				var tri_k: float = 2.0 * absf(2.0 * (ph - floor(ph + 0.5))) - 1.0
				var saw_k: float = 2.0 * (ph - floor(ph + 0.5))
				x = 0.46 * tri_k + 0.36 * saw_k + 0.2 * sin(p * 2.0)
			"noise":
				var hsh_n: float = fposmod(sin(float(i) * 12.9898 + 78.233) * 43758.5453, 1.0)
				x = (hsh_n * 2.0 - 1.0) * 0.9
			"drumkit":
				# 确定性噪声（固定公式，重绘不闪烁），尾巴衰减模拟鼓件冲击
				var hsh: float = fposmod(sin(float(i) * 12.9898 + 4.1414) * 43758.5453, 1.0)
				x = (hsh * 2.0 - 1.0) * exp(-float(i) / float(n) * 2.4) * 0.9
			"sampler":
				x = sin(p) * 0.9
			_:
				x = sin(p)
		out[i] = x
		peak = maxf(peak, absf(x))
	for i in range(n):
		out[i] = clampf(out[i] / peak * 0.95, -1.0, 1.0)
	return out


func _init(p_data_dir: String) -> void:
	store_path = Util.canonical_path(p_data_dir).path_join("music.json")
	load_pattern()


func load_pattern() -> void:
	var loaded = Util.read_json(store_path, null)
	if typeof(loaded) == TYPE_DICTIONARY:
		pattern = validate_pattern(loaded)
	else:
		pattern = validate_pattern(default_pattern())


func save_pattern() -> void:
	Util.write_json(store_path, pattern)


func set_pattern(p: Dictionary, persist: bool = true) -> void:
	pattern = validate_pattern(p)
	if persist:
		save_pattern()
	changed.emit()


func steps() -> int:
	return clampi(int(pattern.get("steps", STEPS)), 16, MAX_STEPS)


func duration_sec(p: Dictionary = {}) -> float:
	var use_p: Dictionary = pattern if p.is_empty() else p
	var bpm: float = maxf(float(use_p.get("bpm", 108)), 20.0)
	return float(int(use_p.get("steps", STEPS))) * 60.0 / bpm / 4.0


## 步数按 4 步（一拍）向上取整，16..2048；无小节机制，卷帘拖到底自动加长 32 步。
static func _norm_steps(raw_steps: int) -> int:
	var v: int = int(ceil(float(maxi(raw_steps, 16)) / 4.0)) * 4
	return clampi(v, 16, MAX_STEPS)


static func _norm_chord_type(value) -> String:
	var s := str(value).strip_edges().to_lower()
	match s:
		"", "off", "none", "false", "0": return "off"
		"major", "maj", "triad", "true", "1": return "major"
		"minor", "min", "m": return "minor"
		"maj7", "major7", "7": return "maj7"
		"min7", "minor7", "m7": return "min7"
		"sus4", "sus": return "sus4"
		"power", "5": return "power"
		"octave", "oct": return "octave"
	return s if s in CHORD_TYPES else "off"


func replace_from_ai(p: Dictionary, mode: String = "replace", track_id: String = "") -> Dictionary:
	if typeof(p) != TYPE_DICTIONARY:
		return {"ok": false, "error": "pattern 必须是对象"}
	var base: Dictionary = pattern.duplicate(true)
	if mode == "merge":
		for k in ["mode", "bpm", "steps", "swing", "master", "master_fx", "play_mode", "playlist", "key", "scale", "scale_lock", "loop"]:
			if p.get(k, null) != null:
				base[k] = p[k]
		var incoming = p.get("tracks", [])
		if typeof(incoming) == TYPE_ARRAY:
			var cur_tracks: Array = base.get("tracks", [])
			for it in incoming:
				if typeof(it) != TYPE_DICTIONARY:
					continue
				var tid := str(it.get("id", ""))
				var found := false
				for j in range(cur_tracks.size()):
					if str(cur_tracks[j].get("id", "")) == tid:
						var merged: Dictionary = (cur_tracks[j] as Dictionary).duplicate(true)
						for k in it.keys():
							merged[k] = it[k]
						cur_tracks[j] = merged
						found = true
						break
				if not found and cur_tracks.size() < MAX_TRACKS:
					cur_tracks.append(it)
			base["tracks"] = cur_tracks
	elif mode == "clear_track":
		var st: int = _norm_steps(int(base.get("steps", STEPS)))
		for tr in base.get("tracks", []):
			if str(tr.get("id", "")) == track_id:
				tr["notes"] = _blank_notes(st)
				tr["lens"] = _filled_ints(st, _default_len_for(str(tr.get("instrument", "pluck"))))
				tr["vels"] = _filled_ints(st, 100)
		pattern = validate_pattern(base)
		save_pattern()
		changed.emit()
		return {"ok": true, "pattern": pattern.duplicate(true)}
	elif mode != "replace":
		return {"ok": false, "error": "mode 只能是 replace / merge / clear_track"}
	else:
		base = p.duplicate(true)
	pattern = validate_pattern(base)
	save_pattern()
	changed.emit()
	return {"ok": true, "pattern": pattern.duplicate(true)}


## 某调式在某主音下的音级集合（0-11，升序）。
static func scale_pcs(scale_key: String, key_idx: int) -> Array:
	var iv = SCALE_INTERVALS.get(scale_key, SCALE_INTERVALS["chromatic"])
	var out: Array = []
	for v in iv:
		out.append((int(v) + (key_idx % 12) + 12) % 12)
	out.sort()
	return out


static func scale_label(scale_key: String) -> String:
	for item in SCALE_OPTS:
		if str(item[0]) == scale_key:
			return str(item[1])
	return "半音阶"


static func key_label(key_idx: int) -> String:
	return str(KEY_NAMES[clampi(key_idx, 0, 11)])


static func is_in_scale(midi: int, key_idx: int, scale_key: String) -> bool:
	if scale_key == "" or scale_key == "chromatic":
		return true
	return (((midi % 12) + 12) % 12) in scale_pcs(scale_key, key_idx)


## 把任意 MIDI 音吸附到最近的调内音（等距时优先向上，平板点击更直觉）。
static func snap_to_scale(midi: int, key_idx: int, scale_key: String) -> int:
	if scale_key == "" or scale_key == "chromatic":
		return midi
	var pcs: Array = scale_pcs(scale_key, key_idx)
	for d in range(0, 7):
		for sgn in [0, 1, -1]:
			var cand: int = midi + sgn * d
			if cand >= 0 and cand <= 127 and ((cand % 12) in pcs):
				return cand
	return midi


static func _sanitize_env(raw) -> Dictionary:
	var src: Dictionary = raw if typeof(raw) == TYPE_DICTIONARY else {}
	return {
		"atk": clampi(int(round(float(src.get("atk", 0.0)))), 0, 800),
		"rel": clampi(int(round(float(src.get("rel", 0.0)))), 0, 800),
		"vib_depth": clampi(int(round(float(src.get("vib_depth", 0.0)))), 0, 200),
		"vib_rate": clampf(float(src.get("vib_rate", 0.0)), 0.0, 12.0),
		"vib_delay": clampi(int(round(float(src.get("vib_delay", 0.0)))), 0, 800)
	}


## 循环 A/B 以「步」为单位自由设置，不绑定任何小节网格。
static func _sanitize_loop(raw, total_steps: int) -> Dictionary:
	var src: Dictionary = raw if typeof(raw) == TYPE_DICTIONARY else {}
	var cover: int = maxi(STEPS, int(maxi(total_steps, STEPS)))
	var max_start: int = maxi(0, cover - 1)
	var start: int = clampi(int(round(float(src.get("start", 0.0)))), 0, max_start)
	var end: int = clampi(int(round(float(src.get("end", cover)))), start + 1, cover)
	return {"enabled": bool(src.get("enabled", false)), "start": start, "end": end}


static func _sanitize_fx(raw) -> Dictionary:
	var out: Dictionary = {}
	var src: Dictionary = raw if typeof(raw) == TYPE_DICTIONARY else {}
	for k in FX_KEYS:
		out[k] = clampf(float(src.get(k, 0.0)), 0.0, 100.0)
	return out


static func _sanitize_master_fx(raw) -> Dictionary:
	var out: Dictionary = {}
	var src: Dictionary = raw if typeof(raw) == TYPE_DICTIONARY else {}
	for k in MASTER_FX_KEYS:
		out[k] = clampf(float(src.get(k, 0.0)), 0.0, 100.0)
	return out


static func _sanitize_notes_arrays(raw_notes, raw_lens, raw_vels, steps_v: int, def_len: int) -> Dictionary:
	var notes: Array = []
	var lens: Array = []
	var vels: Array = []
	for i in range(steps_v):
		var n = null
		if typeof(raw_notes) == TYPE_ARRAY and i < raw_notes.size():
			n = raw_notes[i]
		# 统一归一成音名数组：兼容旧存档的单音 String / null 与新式多音数组
		notes.append(_note_list(n))
		var lv: int = def_len
		if typeof(raw_lens) == TYPE_ARRAY and i < raw_lens.size():
			lv = int(raw_lens[i])
		lens.append(clampi(lv, 1, MAX_NOTE_LEN))
		var vv: int = 100
		if typeof(raw_vels) == TYPE_ARRAY and i < raw_vels.size():
			vv = int(raw_vels[i])
		vels.append(clampi(vv, 1, 127))
	return {"notes": notes, "lens": lens, "vels": vels}


static func _norm_note_or(value, fallback: String) -> String:
	var s := str(value).strip_edges()
	if s != "" and note_to_midi(s) >= 0:
		return s
	return fallback


func validate_pattern(raw: Dictionary) -> Dictionary:
	var steps_v: int = _norm_steps(int(raw.get("steps", STEPS)))
	var out: Dictionary = {
		"mode": "chip" if str(raw.get("mode", "standard")) == "chip" else "standard",
		"bpm": clampi(int(raw.get("bpm", 108)), 40, 240),
		"steps": steps_v,
		"swing": clampf(float(raw.get("swing", 0)), 0.0, 60.0),
		"master": clampf(float(raw.get("master", 1.0)), 0.2, 1.5),
		"master_fx": _sanitize_master_fx(raw.get("master_fx", {})),
		"key": clampi(int(round(float(raw.get("key", 0)))), 0, 11),
		"scale": str(raw.get("scale", "chromatic")) if SCALE_INTERVALS.has(str(raw.get("scale", "chromatic"))) else "chromatic",
		"scale_lock": bool(raw.get("scale_lock", false)),
		"tracks": []
	}
	var src_tracks = raw.get("tracks", [])
	if typeof(src_tracks) != TYPE_ARRAY or src_tracks.is_empty():
		src_tracks = default_pattern()["tracks"]
	var count := 0
	for t in src_tracks:
		if count >= MAX_TRACKS or typeof(t) != TYPE_DICTIONARY:
			break
		count += 1
		var inst := str(t.get("instrument", "pluck")).to_lower()
		if not (inst in ALL_INSTRUMENTS):
			inst = "pluck"
		var is_drum: bool = inst == "drumkit"
		# rows：旧版 8 音阶自动升级为完整 MIDI 0-127 / 鼓组 16 件
		var rows: Array = []
		var raw_rows = t.get("rows", [])
		if typeof(raw_rows) == TYPE_ARRAY:
			for r in raw_rows:
				if rows.size() >= 128:
					break
				var rs := str(r).strip_edges()
				if rs != "":
					rows.append(rs)
		var legacy_lead := ["C5", "D5", "E5", "F5", "G5", "A5", "B5", "C6"]
		var legacy_bass := ["C2", "D2", "E2", "F2", "G2", "A2", "B2", "C3"]
		var legacy_pad := ["C4", "D4", "E4", "F4", "G4", "A4", "B4", "C5"]
		if is_drum:
			if rows.is_empty():
				rows = DEFAULT_DRUM_ROWS.duplicate()
			else:
				# 旧版 6 件鼓组补齐 rim / cowbell
				var all_known := true
				for r in rows:
					if not (str(r) in DRUM_INSTRUMENTS):
						all_known = false
				if all_known and rows.size() < DEFAULT_DRUM_ROWS.size():
					for dr in DEFAULT_DRUM_ROWS:
						if not (dr in rows):
							rows.append(dr)
		elif rows.is_empty() or rows == legacy_lead or rows == legacy_bass or rows == legacy_pad:
			rows = default_rows_for(inst)
		var def_len: int = _default_len_for(inst)
		var san: Dictionary = _sanitize_notes_arrays(t.get("notes", []), t.get("lens", []), t.get("vels", []), steps_v, def_len)
		var chord_type := "off"
		# 和弦仅对旋律乐器生效：鼓组与采样器都不叠音（与 _render_track_notes 保持一致）
		if not is_drum and inst != "sampler":
			if t.has("chord_type"):
				chord_type = _norm_chord_type(t.get("chord_type", "off"))
			elif bool(t.get("chord", false)):
				chord_type = "major"
		out["tracks"].append({
			"id": str(t.get("id", "track%d" % (count - 1))),
			"name": str(t.get("name", "轨道 %d" % count)),
			"instrument": inst,
			"chord_type": chord_type,
			"chord": chord_type != "off" and not is_drum and inst != "sampler",
			"mute": bool(t.get("mute", false)),
			"solo": bool(t.get("solo", false)),
			"volume": clampf(float(t.get("volume", 1.0)), 0.0, 1.5),
			"pan": clampf(float(t.get("pan", 0.0)), -1.0, 1.0),
			"echo": clampf(float(t.get("echo", 0.0)), 0.0, 100.0),
			"tone": clampf(float(t.get("tone", 100.0)), 0.0, 100.0),
			"fx": _sanitize_fx(t.get("fx", {})),
			"sample_path": str(t.get("sample_path", "")),
			"sample_root": _norm_note_or(t.get("sample_root", "C4"), "C4"),
			"sample_gain": clampf(float(t.get("sample_gain", 1.0)), 0.1, 2.0),
			"sample_loop": bool(t.get("sample_loop", false)),
			"tune": clampf(float(t.get("tune", 0.0)), -24.0, 24.0),
			"duty": clampf(float(t.get("duty", 0.0)), 0.0, 50.0),
			"env": _sanitize_env(t.get("env", {})),
			"rows": rows,
			"notes": san["notes"],
			"lens": san["lens"],
			"vels": san["vels"]
		})
	# 多 Pattern 音型库：每个 pattern 只存各轨的音符/时值/力度；当前轨道的 notes 即 active pattern 的内容
	var patterns: Array = []
	var raw_pats = raw.get("patterns", [])
	if typeof(raw_pats) == TYPE_ARRAY and not raw_pats.is_empty():
		for rp in raw_pats:
			if patterns.size() >= MAX_PATTERNS:
				break
			if typeof(rp) != TYPE_DICTIONARY:
				continue
			var pdata_in = rp.get("data", {})
			var pdata_out: Dictionary = {}
			for tr in out["tracks"]:
				var tid := str(tr["id"])
				var dl: int = _default_len_for(str(tr["instrument"]))
				var d = pdata_in.get(tid, {}) if typeof(pdata_in) == TYPE_DICTIONARY else {}
				if typeof(d) == TYPE_DICTIONARY:
					pdata_out[tid] = _sanitize_notes_arrays(d.get("notes", []), d.get("lens", []), d.get("vels", []), steps_v, dl)
				else:
					pdata_out[tid] = _sanitize_notes_arrays([], [], [], steps_v, dl)
			patterns.append({"name": str(rp.get("name", "Pattern %d" % (patterns.size() + 1))), "data": pdata_out})
	if patterns.is_empty():
		var data0: Dictionary = {}
		for tr in out["tracks"]:
			data0[str(tr["id"])] = {"notes": (tr["notes"] as Array).duplicate(), "lens": (tr["lens"] as Array).duplicate(), "vels": (tr["vels"] as Array).duplicate()}
		patterns.append({"name": "Pattern 1", "data": data0})
	var active: int = clampi(int(raw.get("active_pattern", 0)), 0, patterns.size() - 1)
	for tr in out["tracks"]:
		patterns[active]["data"][str(tr["id"])] = {"notes": (tr["notes"] as Array).duplicate(), "lens": (tr["lens"] as Array).duplicate(), "vels": (tr["vels"] as Array).duplicate()}
	out["patterns"] = patterns
	out["active_pattern"] = active
	var pl: Array = []
	var raw_pl = raw.get("playlist", [])
	if typeof(raw_pl) == TYPE_ARRAY:
		var cursor: int = 0
		for v in raw_pl:
			if pl.size() >= MAX_PLAYLIST:
				break
			if typeof(v) == TYPE_DICTIONARY:
				pl.append(_norm_clip(v, active, patterns.size(), steps_v))
			elif typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
				# 旧版整数 playlist（一段一个 Pattern）→ 按顺序展开成 clip
				pl.append({"pat": clampi(int(v), 0, patterns.size() - 1), "start": cursor, "len": steps_v})
				cursor += steps_v
	if pl.is_empty():
		pl.append({"pat": active, "start": 0, "len": steps_v})
	out["playlist"] = pl
	out["play_mode"] = "song" if str(raw.get("play_mode", "pattern")) == "song" else "pattern"
	out["loop"] = _sanitize_loop(raw.get("loop", {}), maxi(steps_v, clips_total_steps(pl)))
	return out


# ---------------------------------------------------------------------------
# 编辑辅助（界面 / 对话预览 / 工具共用）
# ---------------------------------------------------------------------------

func set_steps(steps_v: int) -> void:
	var target: int = _norm_steps(steps_v)
	if target == steps():
		return
	var p: Dictionary = pattern.duplicate(true)
	p["steps"] = target
	for tr in p.get("tracks", []):
		var inst := str(tr.get("instrument", "pluck"))
		var notes: Array = tr.get("notes", [])
		var lens: Array = tr.get("lens", [])
		var vels: Array = tr.get("vels", [])
		while notes.size() < target:
			notes.append([])
		while lens.size() < target:
			lens.append(_default_len_for(inst))
		while vels.size() < target:
			vels.append(100)
		notes.resize(target)
		lens.resize(target)
		vels.resize(target)
		tr["notes"] = notes
		tr["lens"] = lens
		tr["vels"] = vels
	set_pattern(p)


func set_meta_field(key: String, value) -> void:
	var p: Dictionary = pattern.duplicate(true)
	p[key] = value
	set_pattern(p)


func toggle_cell(track_idx: int, step: int, note: String = "") -> Dictionary:
	var p: Dictionary = pattern.duplicate(true)
	var tracks: Array = p.get("tracks", [])
	if track_idx < 0 or track_idx >= tracks.size():
		return {"ok": false, "error": "轨道不存在"}
	var st: int = _norm_steps(int(p.get("steps", STEPS)))
	var tr: Dictionary = tracks[track_idx]
	var notes: Array = tr.get("notes", _blank_notes(st))
	var lens: Array = tr.get("lens", _filled_ints(st, _default_len_for(str(tr.get("instrument", "pluck")))))
	var vels: Array = tr.get("vels", _filled_ints(st, 100))
	while notes.size() < st:
		notes.append([])
	while lens.size() < st:
		lens.append(1)
	while vels.size() < st:
		vels.append(100)
	if step < 0 or step >= st:
		return {"ok": false, "error": "步数越界"}
	var rows: Array = tr.get("rows", ["C4"])
	var pitch: String = note if note != "" else ("C4" if "C4" in rows else (str(rows[0]) if not rows.is_empty() else "C4"))
	var cell: Array = _note_list(notes[step])
	var active := false
	if cell.has(pitch):
		cell.erase(pitch)
		active = false
	else:
		cell.append(pitch)
		active = true
	notes[step] = cell
	if cell.is_empty():
		lens[step] = 1
		vels[step] = 100
	else:
		lens[step] = _default_len_for(str(tr.get("instrument", "pluck")))
		vels[step] = 100
	tr["notes"] = notes
	tr["lens"] = lens
	tr["vels"] = vels
	set_pattern(p)
	return {"ok": true, "active": active, "note": pitch, "notes": cell.duplicate()}


## 设置某一步的全部音符。pitch 可为单个音名 String 或音名数组（多音=和弦）。
func update_note(track_idx: int, step: int, pitch, len_steps: int, velocity: int) -> void:
	var p: Dictionary = pattern.duplicate(true)
	var tracks: Array = p.get("tracks", [])
	if track_idx < 0 or track_idx >= tracks.size():
		return
	var st: int = _norm_steps(int(p.get("steps", STEPS)))
	var tr: Dictionary = tracks[track_idx]
	var notes: Array = tr.get("notes", _blank_notes(st))
	var lens: Array = tr.get("lens", _filled_ints(st, 1))
	var vels: Array = tr.get("vels", _filled_ints(st, 100))
	while notes.size() < st:
		notes.append([])
	while lens.size() < st:
		lens.append(1)
	while vels.size() < st:
		vels.append(100)
	if step < 0 or step >= st:
		return
	notes[step] = _note_list(pitch)
	lens[step] = clampi(len_steps, 1, MAX_NOTE_LEN)
	vels[step] = clampi(velocity, 1, 127)
	tr["notes"] = notes
	tr["lens"] = lens
	tr["vels"] = vels
	set_pattern(p)


func clear_track(track_idx: int) -> void:
	var p: Dictionary = pattern.duplicate(true)
	var tracks: Array = p.get("tracks", [])
	if track_idx < 0 or track_idx >= tracks.size():
		return
	var st: int = _norm_steps(int(p.get("steps", STEPS)))
	var tr: Dictionary = tracks[track_idx]
	tr["notes"] = _blank_notes(st)
	tr["lens"] = _filled_ints(st, _default_len_for(str(tr.get("instrument", "pluck"))))
	tr["vels"] = _filled_ints(st, 100)
	set_pattern(p)


func add_track(p_name: String = "", instrument: String = "pluck") -> int:
	var p: Dictionary = pattern.duplicate(true)
	var tracks: Array = p.get("tracks", [])
	if tracks.size() >= MAX_TRACKS:
		return -1
	var inst: String = instrument if instrument in ALL_INSTRUMENTS else "pluck"
	var st: int = _norm_steps(int(p.get("steps", STEPS)))
	var id := "trk%d" % Time.get_ticks_msec()
	var nm: String = p_name if p_name != "" else "轨道 %d" % (tracks.size() + 1)
	var tr := _make_track(id, nm, inst, "off", default_rows_for(inst), st, _blank_notes(st), _filled_ints(st, _default_len_for(inst)), _filled_ints(st, 100), {"pan": 0.0, "echo": 10.0 if inst != "drumkit" else 0.0, "tone": 88.0})
	tracks.append(tr)
	p["tracks"] = tracks
	set_pattern(p)
	return tracks.size() - 1


func remove_track(track_idx: int) -> bool:
	var p: Dictionary = pattern.duplicate(true)
	var tracks: Array = p.get("tracks", [])
	if tracks.size() <= 1 or track_idx < 0 or track_idx >= tracks.size():
		return false
	tracks.remove_at(track_idx)
	p["tracks"] = tracks
	set_pattern(p)
	return true


func transpose_track(track_idx: int, semitones: int) -> void:
	var p: Dictionary = pattern.duplicate(true)
	var tracks: Array = p.get("tracks", [])
	if track_idx < 0 or track_idx >= tracks.size():
		return
	var tr: Dictionary = tracks[track_idx]
	if str(tr.get("instrument", "")) == "drumkit":
		return
	var notes: Array = tr.get("notes", [])
	for i in range(notes.size()):
		var cell: Array = _note_list(notes[i])
		if cell.is_empty():
			continue
		for j in range(cell.size()):
			var m := note_to_midi(str(cell[j]))
			if m < 0:
				continue
			cell[j] = midi_to_note(clampi(m + semitones, 12, 108))
		notes[i] = cell
	tr["notes"] = notes
	set_pattern(p)


# ---------------------------------------------------------------------------
# 多 Pattern 音型库 / Playlist 段落编排（类 FL 的 Pattern + Song）
# ---------------------------------------------------------------------------

func _blank_pat_data(steps_v: int, tracks: Array) -> Dictionary:
	var data: Dictionary = {}
	for tr in tracks:
		var def_len: int = _default_len_for(str(tr.get("instrument", "pluck")))
		data[str(tr.get("id", ""))] = {"notes": _blank_notes(steps_v), "lens": _filled_ints(steps_v, def_len), "vels": _filled_ints(steps_v, 100)}
	return data


func _load_pat_into_tracks(p: Dictionary, idx: int) -> void:
	var pats: Array = p.get("patterns", [])
	if idx < 0 or idx >= pats.size():
		return
	var data: Dictionary = pats[idx].get("data", {})
	var st: int = _norm_steps(int(p.get("steps", STEPS)))
	for tr in p.get("tracks", []):
		var tid := str(tr.get("id", ""))
		var d = data.get(tid, {})
		var inst := str(tr.get("instrument", "pluck"))
		var san: Dictionary = _sanitize_notes_arrays(d.get("notes", []) if typeof(d) == TYPE_DICTIONARY else [], d.get("lens", []) if typeof(d) == TYPE_DICTIONARY else [], d.get("vels", []) if typeof(d) == TYPE_DICTIONARY else [], st, _default_len_for(inst))
		tr["notes"] = san["notes"]
		tr["lens"] = san["lens"]
		tr["vels"] = san["vels"]


func switch_pattern(idx: int) -> bool:
	var p: Dictionary = pattern.duplicate(true)
	var pats: Array = p.get("patterns", [])
	if idx < 0 or idx >= pats.size() or idx == int(p.get("active_pattern", 0)):
		return false
	p["active_pattern"] = idx
	_load_pat_into_tracks(p, idx)
	set_pattern(p)
	return true


func add_pattern(p_name: String = "", copy_current: bool = false) -> int:
	var p: Dictionary = pattern.duplicate(true)
	var pats: Array = p.get("patterns", [])
	if pats.size() >= MAX_PATTERNS:
		return -1
	var st: int = _norm_steps(int(p.get("steps", STEPS)))
	var nm: String = p_name if p_name != "" else "Pattern %d" % (pats.size() + 1)
	var data: Dictionary = {}
	if copy_current:
		for tr in p.get("tracks", []):
			var tid := str(tr.get("id", ""))
			data[tid] = {
				"notes": (tr.get("notes", _blank_notes(st)) as Array).duplicate(),
				"lens": (tr.get("lens", _filled_ints(st, 1)) as Array).duplicate(),
				"vels": (tr.get("vels", _filled_ints(st, 100)) as Array).duplicate()
			}
	else:
		data = _blank_pat_data(st, p.get("tracks", []))
	pats.append({"name": nm, "data": data})
	p["patterns"] = pats
	p["active_pattern"] = pats.size() - 1
	_load_pat_into_tracks(p, pats.size() - 1)
	set_pattern(p)
	return pats.size() - 1


func duplicate_pattern(idx: int, p_name: String = "") -> int:
	var p: Dictionary = pattern.duplicate(true)
	var pats: Array = p.get("patterns", [])
	if idx < 0 or idx >= pats.size() or pats.size() >= MAX_PATTERNS:
		return -1
	var st: int = _norm_steps(int(p.get("steps", STEPS)))
	var src_data: Dictionary = pats[idx].get("data", {})
	var data: Dictionary = {}
	for tr in p.get("tracks", []):
		var tid := str(tr.get("id", ""))
		var d = src_data.get(tid, {})
		var inst := str(tr.get("instrument", "pluck"))
		var san: Dictionary = _sanitize_notes_arrays(d.get("notes", []) if typeof(d) == TYPE_DICTIONARY else [], d.get("lens", []) if typeof(d) == TYPE_DICTIONARY else [], d.get("vels", []) if typeof(d) == TYPE_DICTIONARY else [], st, _default_len_for(inst))
		data[tid] = san
	var nm: String = p_name if p_name != "" else str(pats[idx].get("name", "Pattern")) + " 副本"
	pats.append({"name": nm, "data": data})
	p["patterns"] = pats
	p["active_pattern"] = pats.size() - 1
	_load_pat_into_tracks(p, pats.size() - 1)
	set_pattern(p)
	return pats.size() - 1


func delete_pattern(idx: int) -> bool:
	var p: Dictionary = pattern.duplicate(true)
	var pats: Array = p.get("patterns", [])
	if pats.size() <= 1 or idx < 0 or idx >= pats.size():
		return false
	var old_active: int = int(p.get("active_pattern", 0))
	pats.remove_at(idx)
	var new_active: int = old_active - 1 if idx < old_active else old_active
	new_active = clampi(new_active, 0, pats.size() - 1)
	p["patterns"] = pats
	p["active_pattern"] = new_active
	var pl: Array = []
	for v in p.get("playlist", []):
		var clip: Dictionary = _norm_clip(v, idx, pats.size() + 1, clampi(int(p.get("steps", STEPS)), 16, MAX_STEPS))
		var pat_i: int = int(clip.get("pat", 0))
		if pat_i == idx:
			continue
		if pat_i > idx:
			clip["pat"] = pat_i - 1
		pl.append(clip)
	if pl.is_empty():
		pl.append({"pat": new_active, "start": 0, "len": clampi(int(p.get("steps", STEPS)), 16, MAX_STEPS)})
	p["playlist"] = pl
	_load_pat_into_tracks(p, new_active)
	set_pattern(p)
	return true


func rename_pattern(idx: int, p_name: String) -> void:
	var p: Dictionary = pattern.duplicate(true)
	var pats: Array = p.get("patterns", [])
	if idx < 0 or idx >= pats.size():
		return
	var nm := p_name.strip_edges()
	pats[idx]["name"] = nm if nm != "" else "Pattern %d" % (idx + 1)
	p["patterns"] = pats
	set_pattern(p)


## 把单个 playlist 项归一成 clip：{pat, start, len}（单位为步，自由定位不按小节吸附）。
## 旧版整数写法（一个 int = 一段 Pattern）按顺序自动展开成 clip，便于旧存档迁移。
func _norm_clip(v, fallback_idx: int, pat_count: int, st: int) -> Dictionary:
	var per_bar: int = 4
	if typeof(v) == TYPE_DICTIONARY:
		var pat_i: int = clampi(int(v.get("pat", fallback_idx)), 0, maxi(0, pat_count - 1))
		var stt: int = maxi(0, int(v.get("start", 0)))
		stt = int(round(float(stt) / float(per_bar))) * per_bar
		var ln: int = int(v.get("len", st))
		ln = clampi(int(round(float(ln) / float(per_bar))) * per_bar, per_bar, per_bar * MAX_CLIP_BARS)
		return {"pat": pat_i, "start": stt, "len": ln}
	return {"pat": clampi(int(v), 0, maxi(0, pat_count - 1)), "start": 0, "len": clampi(st, per_bar, per_bar * MAX_CLIP_BARS)}


## 读取编排 clip 列表（始终返回 [{pat,start,len}]；旧数据自动按顺序展开）。
func playlist_clips(p: Dictionary = {}) -> Array:
	var use_p: Dictionary = pattern if p.is_empty() else p
	var pats: Array = use_p.get("patterns", [])
	var st: int = clampi(int(use_p.get("steps", STEPS)), 16, MAX_STEPS)
	var out: Array = []
	var cursor: int = 0
	var raw_pl = use_p.get("playlist", [])
	if typeof(raw_pl) == TYPE_ARRAY:
		for v in raw_pl:
			if out.size() >= MAX_PLAYLIST * 4:
				break
			var c: Dictionary = _norm_clip(v, 0, pats.size(), st)
			if typeof(v) != TYPE_DICTIONARY:
				c["start"] = cursor
				cursor += int(c["len"])
			out.append(c)
	if out.is_empty():
		out.append({"pat": clampi(int(use_p.get("active_pattern", 0)), 0, maxi(0, pats.size() - 1)), "start": 0, "len": st})
	return out


## 编排总步数 = 所有 clip 的最远结束点（至少 16 步）。
static func clips_total_steps(clips: Array) -> int:
	var mx: int = STEPS
	for c in clips:
		if typeof(c) == TYPE_DICTIONARY:
			mx = maxi(mx, int(c.get("start", 0)) + int(c.get("len", STEPS)))
	return mx


func set_playlist(arr: Array) -> void:
	var p: Dictionary = pattern.duplicate(true)
	var pats: Array = p.get("patterns", [])
	var st: int = clampi(int(p.get("steps", STEPS)), 16, MAX_STEPS)
	var pl: Array = []
	var cursor: int = 0
	for v in arr:
		if pl.size() >= MAX_PLAYLIST:
			break
		if typeof(v) == TYPE_DICTIONARY:
			pl.append(_norm_clip(v, 0, pats.size(), st))
		else:
			pl.append({"pat": clampi(int(v), 0, maxi(0, pats.size() - 1)), "start": cursor, "len": st})
			cursor += st
	if pl.is_empty():
		pl.append({"pat": clampi(int(p.get("active_pattern", 0)), 0, maxi(0, pats.size() - 1)), "start": 0, "len": st})
	p["playlist"] = pl
	set_pattern(p)


## 检查 [start, start+len) 这段是否与已有 clip 重叠（ignore_idx 用于移动/拉伸自身）。
func can_place_clip(start: int, len_steps: int, ignore_idx: int = -1) -> bool:
	if start < 0 or len_steps < STEPS:
		return false
	var clips: Array = playlist_clips()
	for i in range(clips.size()):
		if i == ignore_idx:
			continue
		var c: Dictionary = clips[i]
		var cs: int = int(c.get("start", 0))
		var ce: int = cs + int(c.get("len", STEPS))
		if start < ce and cs < start + len_steps:
			return false
	return true


## 在 start 处放入一个 clip（len=0 表示用该 Pattern 的整段长度）；重叠或越界返回 -1。
func add_clip(pat_idx: int, start: int, len_steps: int = 0) -> int:
	var p: Dictionary = pattern.duplicate(true)
	var pats: Array = p.get("patterns", [])
	var st: int = clampi(int(p.get("steps", STEPS)), 16, MAX_STEPS)
	var pl: Array = playlist_clips(p)
	if pl.size() >= MAX_PLAYLIST or pats.is_empty():
		return -1
	var pi: int = clampi(pat_idx, 0, pats.size() - 1)
	var ln: int = len_steps if len_steps > 0 else st
	var stt: int = maxi(0, int(round(float(start) / float(STEPS))) * STEPS)
	if not can_place_clip(stt, ln):
		return -1
	pl.append({"pat": pi, "start": stt, "len": ln})
	p["playlist"] = pl
	set_pattern(p)
	return pl.size() - 1


func move_clip(idx: int, new_start: int) -> bool:
	var p: Dictionary = pattern.duplicate(true)
	var pl: Array = playlist_clips(p)
	if idx < 0 or idx >= pl.size():
		return false
	var c: Dictionary = pl[idx]
	var ln: int = int(c.get("len", STEPS))
	var stt: int = maxi(0, int(round(float(new_start) / float(STEPS))) * STEPS)
	if stt == int(c.get("start", 0)):
		return false
	c["start"] = stt
	if not can_place_clip(stt, ln, idx):
		return false
	pl[idx] = c
	p["playlist"] = pl
	set_pattern(p)
	return true


func resize_clip(idx: int, new_len: int) -> bool:
	var p: Dictionary = pattern.duplicate(true)
	var pl: Array = playlist_clips(p)
	if idx < 0 or idx >= pl.size():
		return false
	var c: Dictionary = pl[idx]
	var ln: int = clampi(int(round(float(new_len) / float(STEPS))) * STEPS, STEPS, STEPS * MAX_CLIP_BARS)
	var stt: int = int(c.get("start", 0))
	if ln == int(c.get("len", STEPS)):
		return false
	if not can_place_clip(stt, ln, idx):
		return false
	c["len"] = ln
	pl[idx] = c
	p["playlist"] = pl
	set_pattern(p)
	return true


func remove_clip(idx: int) -> bool:
	var p: Dictionary = pattern.duplicate(true)
	var pl: Array = playlist_clips(p)
	if pl.size() <= 1 or idx < 0 or idx >= pl.size():
		return false
	pl.remove_at(idx)
	p["playlist"] = pl
	set_pattern(p)
	return true


func set_play_mode(mode: String) -> void:
	var p: Dictionary = pattern.duplicate(true)
	p["play_mode"] = "song" if mode == "song" else "pattern"
	set_pattern(p)


func song_total_steps() -> int:
	return clips_total_steps(playlist_clips())


func song_duration_sec() -> float:
	return float(song_total_steps()) * 60.0 / maxf(float(pattern.get("bpm", 108)), 20.0) / 4.0


func set_track_fx(track_idx: int, key: String, value: float) -> void:
	if not (key in FX_KEYS):
		return
	var p: Dictionary = pattern.duplicate(true)
	var tracks: Array = p.get("tracks", [])
	if track_idx < 0 or track_idx >= tracks.size():
		return
	var fx: Dictionary = tracks[track_idx].get("fx", {})
	fx[key] = clampf(value, 0.0, 100.0)
	tracks[track_idx]["fx"] = fx
	set_pattern(p)


func set_master_fx(key: String, value: float) -> void:
	if not (key in MASTER_FX_KEYS):
		return
	var p: Dictionary = pattern.duplicate(true)
	var fx: Dictionary = p.get("master_fx", {})
	fx[key] = clampf(value, 0.0, 100.0)
	p["master_fx"] = fx
	set_pattern(p)


func set_sample_info(track_idx: int, sample_path: String, sample_root: String = "", loop_sample = null) -> void:
	var p: Dictionary = pattern.duplicate(true)
	var tracks: Array = p.get("tracks", [])
	if track_idx < 0 or track_idx >= tracks.size():
		return
	tracks[track_idx]["sample_path"] = sample_path
	if sample_root != "":
		tracks[track_idx]["sample_root"] = _norm_note_or(sample_root, "C4")
	if loop_sample != null:
		tracks[track_idx]["sample_loop"] = bool(loop_sample)
	set_pattern(p)


# ---------------------------------------------------------------------------
# 离线合成（44.1kHz 立体声）
# ---------------------------------------------------------------------------

func _active_track_flags(tracks: Array) -> Array:
	var any_solo := false
	for tr in tracks:
		if bool(tr.get("solo", false)):
			any_solo = true
	var out: Array = []
	for tr in tracks:
		if any_solo:
			out.append(bool(tr.get("solo", false)))
		else:
			out.append(not bool(tr.get("mute", false)))
	return out


func _render_stream(pattern_in: Dictionary, loop: bool = true, steps_limit: int = 0) -> AudioStreamWAV:
	var p := validate_pattern(pattern_in)
	var total_steps: int = int(p.get("steps", STEPS))
	if steps_limit > 0:
		total_steps = mini(total_steps, steps_limit)
	return _render_mix(p, total_steps, {}, loop)


## 把 Main 里的 clip 编排展开成整首长度的音符表：
## 每个 clip 从 start 起铺 len 步；len 大于 Pattern 本身步数时循环重复；跨出 clip 的长音符在 clip 末尾截断。
func _song_note_map(p: Dictionary) -> Dictionary:
	var st: int = clampi(int(p.get("steps", STEPS)), 16, MAX_STEPS)
	var clips: Array = playlist_clips(p)
	var pats: Array = p.get("patterns", [])
	var total: int = clips_total_steps(clips)
	var map: Dictionary = {}
	var tracks: Array = p.get("tracks", [])
	for ti in range(tracks.size()):
		var tid := str(tracks[ti].get("id", ""))
		var def_len: int = _default_len_for(str(tracks[ti].get("instrument", "pluck")))
		var cn: Array = []
		var cl: Array = []
		var cv: Array = []
		for i in range(total):
			cn.append([])
			cl.append(1)
			cv.append(100)
		for c in clips:
			var slot: int = clampi(int(c.get("pat", 0)), 0, maxi(0, pats.size() - 1))
			var d = {}
			if slot < pats.size():
				d = (pats[slot] as Dictionary).get("data", {}).get(tid, {})
			var n_arr: Array = d.get("notes", []) if typeof(d) == TYPE_DICTIONARY else []
			var l_arr: Array = d.get("lens", []) if typeof(d) == TYPE_DICTIONARY else []
			var v_arr: Array = d.get("vels", []) if typeof(d) == TYPE_DICTIONARY else []
			var c_start: int = int(c.get("start", 0))
			var c_len: int = int(c.get("len", st))
			for i in range(c_len):
				var pos: int = c_start + i
				if pos < 0 or pos >= total:
					continue
				var src_i: int = i % st
				cn[pos] = _note_list(n_arr[src_i] if src_i < n_arr.size() else null)
				var ln_i: int = int(l_arr[src_i]) if src_i < l_arr.size() else def_len
				cl[pos] = clampi(ln_i, 1, mini(MAX_NOTE_LEN, c_len - i))
				cv[pos] = clampi(int(v_arr[src_i]) if src_i < v_arr.size() else 100, 1, 127)
		map[ti] = {"notes": cn, "lens": cl, "vels": cv}
	return {"map": map, "total_steps": total}


func render_song_stream() -> AudioStreamWAV:
	var p := validate_pattern(pattern)
	var sm: Dictionary = _song_note_map(p)
	return _render_mix(p, int(sm["total_steps"]), sm["map"], true)


func _render_mix(p: Dictionary, total_steps: int, note_map: Dictionary, loop: bool) -> AudioStreamWAV:
	var bpm := float(p.get("bpm", 108))
	var step_sec := 60.0 / bpm / 4.0
	var step_samples := int(round(step_sec * SAMPLE_RATE))
	var swing_offset := int(round(float(step_samples) * float(p.get("swing", 0.0)) / 100.0))
	var loop_samples: int = step_samples * total_steps
	if loop_samples <= 0:
		loop_samples = 1
	var mfx: Dictionary = p.get("master_fx", {})
	var master_extra: int = int(SAMPLE_RATE * 1.5) if float(mfx.get("reverb", 0.0)) > 0.5 else 0
	var mix_l := PackedFloat32Array()
	mix_l.resize(loop_samples + master_extra)
	mix_l.fill(0.0)
	var mix_r := PackedFloat32Array()
	mix_r.resize(loop_samples + master_extra)
	mix_r.fill(0.0)
	var tracks: Array = p["tracks"]
	var active := _active_track_flags(tracks)
	for ti in range(tracks.size()):
		if not bool(active[ti]):
			continue
		var tr: Dictionary = tracks[ti]
		var fx: Dictionary = tr.get("fx", {})
		var echo_amt: float = clampf(float(tr.get("echo", 0.0)), 0.0, 100.0)
		var delay_smp: int = maxi(int(round(step_sec * 3.0 * SAMPLE_RATE)), 1) if echo_amt > 0.5 else 0
		var extra: int = int(SAMPLE_RATE * 0.6)
		if delay_smp > 0:
			extra += delay_smp * 4
		if float(fx.get("reverb", 0.0)) > 0.5:
			extra += int(SAMPLE_RATE * 1.5)
		if float(fx.get("chorus", 0.0)) > 0.5:
			extra += int(SAMPLE_RATE * 0.08)
		var tb := PackedFloat32Array()
		tb.resize(loop_samples + extra)
		tb.fill(0.0)
		_render_track_notes(tb, tr, step_samples, swing_offset, step_sec, total_steps, ti, note_map.get(ti, {}))
		# 音色低通
		var tone_amt: float = clampf(float(tr.get("tone", 100.0)), 0.0, 100.0)
		if tone_amt < 99.0:
			var fc: float = 350.0 + pow(tone_amt / 100.0, 2.2) * 15500.0
			var coef: float = 1.0 - exp(-TAU * fc / float(SAMPLE_RATE))
			var y := 0.0
			for i in range(tb.size()):
				y += coef * (tb[i] - y)
				tb[i] = y
		# 每轨效果链：高通 → 失真 → 降位 → 合唱 → 延迟 → 混响 → 压缩
		var hp_amt: float = clampf(float(fx.get("hp", 0.0)), 0.0, 100.0)
		if hp_amt > 0.5:
			_fx_highpass(tb, hp_amt)
		var drive_amt: float = clampf(float(fx.get("drive", 0.0)), 0.0, 100.0)
		if drive_amt > 0.5:
			_fx_drive(tb, drive_amt)
		var crush_amt: float = clampf(float(fx.get("crush", 0.0)), 0.0, 100.0)
		if crush_amt > 0.5:
			_fx_crush(tb, crush_amt)
		var chorus_amt: float = clampf(float(fx.get("chorus", 0.0)), 0.0, 100.0)
		if chorus_amt > 0.5:
			_fx_chorus(tb, chorus_amt)
		if delay_smp > 0:
			_fx_echo(tb, echo_amt, delay_smp)
		var reverb_amt: float = clampf(float(fx.get("reverb", 0.0)), 0.0, 100.0)
		if reverb_amt > 0.5:
			_fx_reverb(tb, reverb_amt, 0)
		var comp_amt: float = clampf(float(fx.get("comp", 0.0)), 0.0, 100.0)
		if comp_amt > 0.5:
			_fx_comp(tb, comp_amt)
		for i in range(loop_samples, tb.size()):
			tb[i % loop_samples] += tb[i]
		# 等功率声像
		var pan: float = clampf(float(tr.get("pan", 0.0)), -1.0, 1.0)
		var ang: float = (pan + 1.0) * PI * 0.25
		var gl: float = cos(ang)
		var gr: float = sin(ang)
		for i in range(loop_samples):
			var s: float = tb[i]
			mix_l[i] += s * gl
			mix_r[i] += s * gr
	# 主效果链：失真 → 降位 → 混响 → 压缩
	var m_drive: float = clampf(float(mfx.get("drive", 0.0)), 0.0, 100.0)
	var m_crush: float = clampf(float(mfx.get("crush", 0.0)), 0.0, 100.0)
	var m_reverb: float = clampf(float(mfx.get("reverb", 0.0)), 0.0, 100.0)
	var m_comp: float = clampf(float(mfx.get("comp", 0.0)), 0.0, 100.0)
	if m_drive > 0.5:
		_fx_drive(mix_l, m_drive)
		_fx_drive(mix_r, m_drive)
	if m_crush > 0.5:
		_fx_crush(mix_l, m_crush)
		_fx_crush(mix_r, m_crush)
	if m_reverb > 0.5:
		_fx_reverb(mix_l, m_reverb, 0)
		_fx_reverb(mix_r, m_reverb, 23)
		for i in range(loop_samples, mix_l.size()):
			mix_l[i % loop_samples] += mix_l[i]
			mix_r[i % loop_samples] += mix_r[i]
	if m_comp > 0.5:
		_fx_comp(mix_l, m_comp)
		_fx_comp(mix_r, m_comp)
	var master: float = clampf(float(p.get("master", 1.0)), 0.2, 1.5) * 0.9
	var bytes := PackedByteArray()
	bytes.resize(loop_samples * 4)
	var out_i := 0
	for i in range(loop_samples):
		var l: float = mix_l[i] * master
		var r: float = mix_r[i] * master
		l = l / (1.0 + absf(l) * 0.32)
		r = r / (1.0 + absf(r) * 0.32)
		bytes.encode_s16(out_i, int(clampf(l, -1.0, 1.0) * 32767.0))
		bytes.encode_s16(out_i + 2, int(clampf(r, -1.0, 1.0) * 32767.0))
		out_i += 4
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = true
	stream.data = bytes
	if loop:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = loop_samples
	return stream


func _fx_echo(tb: PackedFloat32Array, echo_amt: float, delay_smp: int) -> void:
	var wet: float = echo_amt / 100.0 * 0.62
	var dry := tb.duplicate()
	for k in range(1, 5):
		var shift: int = delay_smp * k
		if shift >= tb.size():
			break
		var g: float = wet * pow(0.44, k - 1)
		var lim: int = tb.size() - shift
		for i in range(lim):
			var sv: float = dry[i]
			if sv != 0.0:
				tb[i + shift] += sv * g


func _fx_highpass(tb: PackedFloat32Array, amount: float) -> void:
	var fc: float = 20.0 + pow(amount / 100.0, 2.0) * 2600.0
	var rc: float = 1.0 / (TAU * fc)
	var dt: float = 1.0 / float(SAMPLE_RATE)
	var a: float = rc / (rc + dt)
	var prev_x := 0.0
	var prev_y := 0.0
	for i in range(tb.size()):
		var x: float = tb[i]
		var y: float = a * (prev_y + x - prev_x)
		prev_x = x
		prev_y = y
		tb[i] = y


func _fx_drive(tb: PackedFloat32Array, amount: float) -> void:
	var pre: float = 1.0 + amount / 100.0 * 11.0
	for i in range(tb.size()):
		tb[i] = tanh(tb[i] * pre) * 0.92


func _fx_crush(tb: PackedFloat32Array, amount: float) -> void:
	var a: float = clampf(amount / 100.0, 0.0, 1.0)
	var bits: float = lerpf(12.0, 2.5, a)
	var levels: float = pow(2.0, bits)
	var hold: int = 1 + int(round(a * 18.0))
	var held := 0.0
	var counter := 0
	for i in range(tb.size()):
		if counter == 0:
			held = round(tb[i] * levels) / levels
		counter += 1
		if counter >= hold:
			counter = 0
		tb[i] = held


func _fx_chorus(tb: PackedFloat32Array, amount: float) -> void:
	var a: float = clampf(amount / 100.0, 0.0, 1.0)
	var base: int = int(SAMPLE_RATE * 0.013)
	var amp: float = SAMPLE_RATE * 0.0045 * (0.35 + a)
	var wet: float = a * 0.55
	var dry := tb.duplicate()
	var phase := 0.0
	var inc: float = TAU * 0.4 / float(SAMPLE_RATE)
	for i in range(tb.size()):
		var d: int = base + int(round(amp * (0.5 + 0.5 * sin(phase))))
		phase += inc
		if phase > TAU:
			phase -= TAU
		var src: int = i - d
		if src >= 0:
			tb[i] = dry[i] + dry[src] * wet


func _fx_reverb(tb: PackedFloat32Array, amount: float, offset: int) -> void:
	var a: float = clampf(amount / 100.0, 0.0, 1.0)
	var n: int = tb.size()
	var dry := tb.duplicate()
	var sum_buf := PackedFloat32Array()
	sum_buf.resize(n)
	sum_buf.fill(0.0)
	var scale: float = float(SAMPLE_RATE) / 44100.0
	var combs := [1116, 1188, 1277, 1356]
	var feedback: float = 0.68 + 0.26 * a
	var damp: float = 0.28
	for ci in range(combs.size()):
		var cd: int = maxi(int(round(float(combs[ci] + offset) * scale)), 16)
		var buf := PackedFloat32Array()
		buf.resize(cd)
		buf.fill(0.0)
		var idx := 0
		var filt := 0.0
		for i in range(n):
			var y: float = buf[idx]
			filt = y * (1.0 - damp) + filt * damp
			buf[idx] = dry[i] + filt * feedback
			idx += 1
			if idx >= cd:
				idx = 0
			sum_buf[i] += y
	var allpass := [556, 441]
	for ai in range(allpass.size()):
		var ad: int = maxi(int(round(float(allpass[ai] + offset) * scale)), 8)
		var abuf := PackedFloat32Array()
		abuf.resize(ad)
		abuf.fill(0.0)
		var aidx := 0
		for i in range(n):
			var in_v: float = sum_buf[i]
			var out_v: float = abuf[aidx] - in_v
			abuf[aidx] = in_v + abuf[aidx] * 0.5
			aidx += 1
			if aidx >= ad:
				aidx = 0
			sum_buf[i] = out_v
	var wet: float = a * 0.11
	for i in range(n):
		tb[i] = dry[i] + sum_buf[i] * wet


func _fx_comp(tb: PackedFloat32Array, amount: float) -> void:
	var a: float = clampf(amount / 100.0, 0.0, 1.0)
	var thresh: float = lerpf(0.38, 0.05, a)
	var ratio: float = 1.0 + a * 6.0
	var att: float = 1.0 - exp(-1.0 / (float(SAMPLE_RATE) * 0.006))
	var rel: float = 1.0 - exp(-1.0 / (float(SAMPLE_RATE) * 0.14))
	var makeup: float = 1.0 + a * 0.9
	var env := 0.0
	var inv_ratio: float = 1.0 / ratio
	for i in range(tb.size()):
		var x: float = absf(tb[i])
		if x > env:
			env += att * (x - env)
		else:
			env += rel * (x - env)
		if env > thresh and env > 0.00001:
			var gain: float = pow(env / thresh, inv_ratio - 1.0)
			tb[i] *= gain * makeup
		else:
			tb[i] *= makeup


func _render_track_notes(tb: PackedFloat32Array, tr: Dictionary, step_samples: int, swing_offset: int, step_sec: float, total_steps: int, ti: int, src: Dictionary = {}) -> void:
	var notes: Array = src.get("notes", tr.get("notes", []))
	var lens: Array = src.get("lens", tr.get("lens", []))
	var vels: Array = src.get("vels", tr.get("vels", []))
	var inst := str(tr.get("instrument", "pluck"))
	var is_drum: bool = inst == "drumkit"
	var is_sampler: bool = inst == "sampler"
	var sample_res: Dictionary = {}
	if is_sampler:
		sample_res = _resolve_sample(str(tr.get("sample_path", "")))
	var vol: float = clampf(float(tr.get("volume", 1.0)), 0.0, 1.5)
	var tune_semi: float = clampf(float(tr.get("tune", 0.0)), -24.0, 24.0)
	var freq_mul: float = pow(2.0, tune_semi / 12.0)
	var duty_pct: float = clampf(float(tr.get("duty", 0.0)), 0.0, 50.0)
	var env: Dictionary = tr.get("env", {})
	var atk_ms: float = clampf(float(env.get("atk", 0.0)), 0.0, 800.0)
	var rel_ms: float = clampf(float(env.get("rel", 0.0)), 0.0, 800.0)
	var vib_depth: float = clampf(float(env.get("vib_depth", 0.0)), 0.0, 200.0)
	var vib_rate: float = clampf(float(env.get("vib_rate", 0.0)), 0.0, 12.0)
	var vib_delay: float = clampf(float(env.get("vib_delay", 0.0)), 0.0, 800.0)
	var chord_type := _norm_chord_type(tr.get("chord_type", "major" if bool(tr.get("chord", false)) else "off"))
	var chord_intervals: Array = CHORD_INTERVALS.get(chord_type, [0]) if (not is_drum and not is_sampler) else [0]
	for step in range(total_steps):
		if step >= notes.size():
			break
		var cell: Array = _note_list(notes[step])
		if cell.is_empty():
			continue
		var start_idx: int = step * step_samples
		if step % 2 == 1:
			start_idx += swing_offset
		if start_idx >= tb.size():
			continue
		var vel: float = 100.0
		if step < vels.size():
			vel = float(vels[step])
		var gain: float = vol * clampf(vel / 100.0, 0.05, 1.5)
		# 同一 step 上叠了多个音：按音数均分增益，避免和弦叠加削波
		var poly_gain: float = gain / sqrt(maxf(float(cell.size()), 1.0))
		var len_steps: int = 1
		if step < lens.size():
			len_steps = clampi(int(lens[step]), 1, MAX_NOTE_LEN)
		var dur_smp: int = maxi(int(round(step_sec * float(len_steps) * SAMPLE_RATE)), int(step_samples * 0.4))
		# 手写多音（和弦）优先：该步已有多个音时只用这些音，不再叠加自动和弦类型
		var intervals: Array = chord_intervals if cell.size() == 1 else [0]
		for ni in range(cell.size()):
			var key_s := str(cell[ni]).strip_edges()
			if is_drum:
				_render_drum(tb, start_idx, key_s.to_lower(), poly_gain * 0.95, step * 131 + ti * 37 + ni * 11 + 7, freq_mul)
				continue
			var midi := note_to_midi(key_s)
			if midi < 0:
				continue
			if is_sampler:
				if bool(sample_res.get("ok", false)):
					var root_midi: int = note_to_midi(str(tr.get("sample_root", "C4")))
					if root_midi < 0:
						root_midi = 60
					var smp_gain: float = poly_gain * clampf(float(tr.get("sample_gain", 1.0)), 0.1, 2.0)
					_render_sampler(tb, start_idx, dur_smp, sample_res["samples"], int(sample_res["rate"]), midi_to_freq(root_midi), midi_to_freq(midi), smp_gain, bool(tr.get("sample_loop", false)))
				continue
			for ii in range(intervals.size()):
				var iv: int = int(intervals[ii])
				var m2: int = clampi(midi + iv, 0, 127)
				var amp: float = poly_gain * (1.0 if ii == 0 else 0.62)
				_render_pitched(tb, start_idx, dur_smp, inst, midi_to_freq(m2) * freq_mul, amp, step * 17 + ti * 5 + ni * 7 + ii * 3 + 1, duty_pct, atk_ms, rel_ms, vib_depth, vib_rate, vib_delay)


func _render_pitched(tb: PackedFloat32Array, start_idx: int, dur_samples: int, inst: String, freq: float, gain: float, _seed_val: int, duty_pct: float = 0.0, atk_ms: float = 0.0, rel_ms: float = 0.0, vib_depth: float = 0.0, vib_rate: float = 0.0, vib_delay: float = 0.0) -> void:
	var total := tb.size()
	if start_idx < 0 or start_idx >= total or dur_samples <= 0 or freq <= 0.0:
		return
	var n: int = mini(dur_samples, total - start_idx)
	if n <= 0:
		return
	var sr := float(SAMPLE_RATE)
	var dur_sec := float(n) / sr
	var w := TAU * freq / sr
	var amp := 0.34
	var atk_sec := 0.003
	var rel_sec := 0.02
	var decay_curve := 0.0
	var sustain_drop := 7.0
	var is_pad := false
	match inst:
		"pluck":
			amp = 0.5
			atk_sec = 0.002
			rel_sec = 0.04
			decay_curve = 0.5
		"bass":
			amp = 0.44
			atk_sec = 0.003
			rel_sec = 0.025
			sustain_drop = 9.0
		"pad":
			amp = 0.36
			atk_sec = 0.1
			rel_sec = 0.24
			is_pad = true
			sustain_drop = 2.0
		"sine":
			amp = 0.42
			atk_sec = 0.004
			rel_sec = 0.03
		"triangle":
			amp = 0.4
			atk_sec = 0.002
			rel_sec = 0.015
		"square":
			amp = 0.25
			atk_sec = 0.002
			rel_sec = 0.014
		"saw":
			amp = 0.3
			atk_sec = 0.002
			rel_sec = 0.018
		"pulse25":
			amp = 0.27
			atk_sec = 0.002
			rel_sec = 0.014
		"pulse12":
			amp = 0.26
			atk_sec = 0.002
			rel_sec = 0.012
		"bell":
			amp = 0.36
			atk_sec = 0.002
			rel_sec = 0.05
			decay_curve = 0.55
		"organ":
			amp = 0.3
			atk_sec = 0.008
			rel_sec = 0.04
			sustain_drop = 4.0
		"lead":
			amp = 0.27
			atk_sec = 0.003
			rel_sec = 0.02
			sustain_drop = 5.0
		"chipbass":
			amp = 0.42
			atk_sec = 0.002
			rel_sec = 0.02
			sustain_drop = 6.0
		"sub":
			amp = 0.48
			atk_sec = 0.008
			rel_sec = 0.06
			sustain_drop = 2.5
		"fm":
			amp = 0.34
			atk_sec = 0.002
			rel_sec = 0.06
			decay_curve = 0.55
		"brass":
			amp = 0.3
			atk_sec = 0.022
			rel_sec = 0.04
			sustain_drop = 4.5
		"strings":
			amp = 0.3
			atk_sec = 0.08
			rel_sec = 0.18
			is_pad = true
			sustain_drop = 2.4
		"flute":
			amp = 0.34
			atk_sec = 0.03
			rel_sec = 0.05
			sustain_drop = 3.0
		"marimba":
			amp = 0.44
			atk_sec = 0.001
			rel_sec = 0.02
			decay_curve = 0.34
		"koto":
			amp = 0.42
			atk_sec = 0.001
			rel_sec = 0.03
			decay_curve = 0.45
		"noise":
			amp = 0.24
			atk_sec = 0.002
			rel_sec = 0.02
			decay_curve = 0.5
	if is_pad:
		atk_sec = minf(atk_sec, dur_sec * 0.3)
		rel_sec = minf(rel_sec, maxf(dur_sec * 0.35, 0.02))
	# 轨道包络宏（FamiStudio 式乐器包络）：0 = 沿用当前音色预设；>0 时覆盖起音/释音时长
	if atk_ms > 0.5:
		atk_sec = clampf(atk_ms / 1000.0, 0.001, maxf(dur_sec * 0.5, 0.002))
	if rel_ms > 0.5:
		rel_sec = clampf(rel_ms / 1000.0, 0.004, maxf(dur_sec * 0.85, 0.006))
	var use_vib: bool = vib_depth > 0.5 and inst != "noise"
	var vib_ratio: float = vib_depth / 1200.0
	var vib_hz: float = vib_rate if vib_rate > 0.05 else 5.5
	var vib_delay_sec: float = vib_delay / 1000.0
	var inv_sr := 1.0 / sr
	var hold_gain: float = 1.0 - 0.24 * exp(-dur_sec * sustain_drop)
	var prng := RandomNumberGenerator.new()
	prng.seed = int(_seed_val) * 2654435761 + 424242
	var prev_breath := 0.0
	# 方波 / 脉冲波的占空比（波比）：0 表示按乐器预设（方波 50%、脉冲25 25%、脉冲12 12.5%），否则用轨道自定义 3%–50%
	var duty_eff := 0.5
	if inst == "pulse25":
		duty_eff = 0.25
	elif inst == "pulse12":
		duty_eff = 0.125
	if duty_pct > 0.0 and (inst == "square" or inst == "pulse25" or inst == "pulse12" or inst == "lead"):
		duty_eff = clampf(duty_pct / 100.0, 0.03, 0.5)
	var p_acc: float = 0.0
	for i in range(n):
		var t := float(i) * inv_sr
		var p := w * float(i)
		if use_vib:
			p = p_acc
			var vmod: float = 1.0
			var vd: float = t - vib_delay_sec
			if vd > 0.0:
				vmod += vib_ratio * minf(vd / 0.12, 1.0) * sin(TAU * vib_hz * vd)
			p_acc += w * vmod
		var x := 0.0
		if inst == "pluck":
			var tri: float = 2.0 * absf(2.0 * (p / TAU - floor(p / TAU + 0.5))) - 1.0
			var saw: float = 2.0 * (p / TAU - floor(p / TAU + 0.5))
			x = 0.55 * tri + 0.35 * sin(p) + 0.14 * saw
		elif inst == "bass":
			var sq: float = 1.0 if sin(p) >= 0.0 else -1.0
			x = 0.46 * sq + 0.52 * sin(p * 0.5) + 0.12 * sin(p * 2.0)
		elif inst == "pad":
			x = (sin(p) + 0.55 * sin(p * 1.004) + 0.55 * sin(p * 0.996) + 0.22 * sin(p * 2.0)) * 0.42
		elif inst == "sine":
			x = sin(p)
		elif inst == "triangle":
			x = 2.0 * absf(2.0 * (p / TAU - floor(p / TAU + 0.5))) - 1.0
		elif inst == "square":
			var cyc0: float = p / TAU - floor(p / TAU)
			x = (1.0 if cyc0 < duty_eff else -1.0) * 0.82 + 0.18 * sin(p)
		elif inst == "pulse25":
			var cyc1: float = p / TAU - floor(p / TAU)
			x = (1.0 if cyc1 < duty_eff else -1.0) * 0.8 + 0.16 * sin(p)
		elif inst == "pulse12":
			var cyc2: float = p / TAU - floor(p / TAU)
			x = (1.0 if cyc2 < duty_eff else -1.0) * 0.8 + 0.14 * sin(p)
		elif inst == "saw":
			var s2: float = p / TAU - floor(p / TAU + 0.5)
			x = 2.0 * s2 * 0.8 + 0.2 * sin(p)
		elif inst == "bell":
			var idx: float = 2.4 * exp(-t * 5.0)
			x = sin(p + idx * sin(p * 3.0)) + 0.22 * sin(p * 2.0) * exp(-t * 3.0)
		elif inst == "organ":
			x = (sin(p) + 0.52 * sin(p * 2.0) + 0.3 * sin(p * 3.0) + 0.16 * sin(p * 4.0)) * 0.48
		elif inst == "lead":
			# 芯片主音：方波 + 轻微颤音（5.6Hz 相位调制）
			var vp: float = p + 0.32 * (p / TAU) * sin(TAU * 5.6 * t)
			var cyc_l: float = vp / TAU - floor(vp / TAU)
			x = (1.0 if cyc_l < duty_eff else -1.0) * 0.74 + 0.2 * sin(p * 2.0) + 0.1 * sin(p * 0.5)
		elif inst == "chipbass":
			var cyc_b: float = p / TAU - floor(p / TAU)
			var tri_b: float = 2.0 * absf(2.0 * (cyc_b - floor(cyc_b + 0.5))) - 1.0
			x = 0.46 * tri_b + 0.42 * (1.0 if cyc_b < 0.5 else -1.0) + 0.12 * sin(p * 0.5)
		elif inst == "sub":
			x = sin(p) + 0.12 * sin(p * 2.0)
		elif inst == "fm":
			var idx_f: float = 1.9 * exp(-t * 3.0)
			x = sin(p + idx_f * sin(p * 2.0)) + 0.14 * sin(p * 2.0) * exp(-t * 2.0)
		elif inst == "brass":
			var s_b: float = p / TAU - floor(p / TAU + 0.5)
			var env_b: float = 0.55 + 0.45 * minf(t / 0.03, 1.0)
			x = (2.0 * s_b * 0.62 + 0.38 * sin(p) + 0.12 * sin(p * 2.0)) * env_b
		elif inst == "strings":
			var s_a: float = p / TAU - floor(p / TAU + 0.5)
			var s_c: float = p * 1.006 / TAU - floor(p * 1.006 / TAU + 0.5)
			var s_d: float = p * 0.994 / TAU - floor(p * 0.994 / TAU + 0.5)
			x = (2.0 * s_a + 2.0 * s_c + 2.0 * s_d) * 0.28 + 0.12 * sin(p * 2.0)
		elif inst == "flute":
			var nz_f: float = prng.randf_range(-1.0, 1.0)
			prev_breath = prev_breath * 0.82 + nz_f * 0.18
			x = sin(p) + 0.2 * sin(p * 2.0) + 0.06 * sin(p * 3.0) + prev_breath * 0.2 * (1.0 - exp(-t * 14.0))
		elif inst == "marimba":
			x = sin(p) + 0.34 * sin(p * 4.0) * exp(-t * 12.0) + 0.16 * sin(p * 2.0) * exp(-t * 7.0)
		elif inst == "koto":
			var cyc_k: float = p / TAU - floor(p / TAU)
			var tri_k: float = 2.0 * absf(2.0 * (cyc_k - floor(cyc_k + 0.5))) - 1.0
			var saw_k: float = p / TAU - floor(p / TAU + 0.5)
			x = 0.46 * tri_k + 0.34 * saw_k + 0.2 * sin(p * 2.0) * exp(-t * 5.0)
		elif inst == "noise":
			var nz_raw: float = prng.randf_range(-1.0, 1.0)
			prev_breath = prev_breath * 0.45 + nz_raw * 0.55
			x = prev_breath
		else:
			x = sin(p)
		var env := 1.0
		if t < atk_sec:
			env = t / atk_sec
		if decay_curve > 0.0:
			env *= exp(-t / maxf(dur_sec * decay_curve, 0.025))
		else:
			env *= hold_gain + (1.0 - hold_gain) * exp(-t * sustain_drop)
		var remain: float = dur_sec - t
		if remain < rel_sec:
			env *= maxf(remain / rel_sec, 0.0)
		tb[start_idx + i] += x * env * amp * gain


func _render_drum(tb: PackedFloat32Array, start_idx: int, key: String, gain: float, seed_val: int, freq_mul: float = 1.0) -> void:
	var total := tb.size()
	if start_idx < 0 or start_idx >= total:
		return
	var dur_s := 0.42
	if key == "crash" or key == "ride" or key == "sub808":
		dur_s = 1.1
	elif key == "zap":
		dur_s = 0.6
	var n: int = mini(int(dur_s * SAMPLE_RATE), total - start_idx)
	if n <= 0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val * 2654435761 + 98765
	var sr := float(SAMPLE_RATE)
	var inv_sr := 1.0 / sr
	var ph_kick := 0.0
	var ph_tom := 0.0
	var ph_metal := 0.0
	var prev_noise := 0.0
	for i in range(n):
		var t := float(i) * inv_sr
		var x := 0.0
		match key:
			"kick":
				var f: float = (46.0 + 128.0 * exp(-t * 32.0)) * freq_mul
				ph_kick += TAU * f * inv_sr
				var body: float = sin(ph_kick) * exp(-t * 9.0)
				var click: float = rng.randf_range(-1.0, 1.0) * exp(-t * 180.0) * 0.35
				x = (body * 0.98 + click) * 0.95
			"snare":
				var nz: float = rng.randf_range(-1.0, 1.0)
				prev_noise = prev_noise * 0.35 + nz * 0.65
				x = (nz * 0.48 + prev_noise * 0.25) * exp(-t * 17.0) + sin(TAU * 186.0 * freq_mul * t) * exp(-t * 26.0) * 0.36 + sin(TAU * 332.0 * freq_mul * t) * exp(-t * 34.0) * 0.16
			"hat":
				var n2: float = rng.randf_range(-1.0, 1.0)
				ph_metal += TAU * 6120.0 * freq_mul * inv_sr
				x = ((n2 - prev_noise) * 0.34 + sin(ph_metal) * 0.05) * exp(-t * 68.0)
				prev_noise = n2
			"openhat":
				var n3: float = rng.randf_range(-1.0, 1.0)
				ph_metal += TAU * 5870.0 * freq_mul * inv_sr
				x = ((n3 - prev_noise) * 0.3 + sin(ph_metal) * 0.05) * exp(-t * 17.0)
				prev_noise = n3
			"clap":
				var n4: float = rng.randf_range(-1.0, 1.0)
				var cenv: float = exp(-t * 26.0)
				if t > 0.011:
					cenv = maxf(cenv, 0.72 * exp(-(t - 0.011) * 34.0))
				if t > 0.023:
					cenv = maxf(cenv, 0.85 * exp(-(t - 0.023) * 22.0))
				x = n4 * 0.55 * cenv
			"tom":
				var f2: float = (86.0 + 86.0 * exp(-t * 18.0)) * freq_mul
				ph_tom += TAU * f2 * inv_sr
				x = sin(ph_tom) * exp(-t * 11.0) * 0.82
			"rim":
				var n5: float = rng.randf_range(-1.0, 1.0)
				x = (n5 * 0.4 + sin(TAU * 880.0 * freq_mul * t) * 0.35 + sin(TAU * 1320.0 * freq_mul * t) * 0.18) * exp(-t * 130.0) * 0.9
			"cowbell":
				var sq_a: float = 1.0 if sin(TAU * 545.0 * freq_mul * t) >= 0.0 else -1.0
				var sq_b: float = 1.0 if sin(TAU * 815.0 * freq_mul * t) >= 0.0 else -1.0
				x = (sq_a + sq_b) * 0.24 * exp(-t * 17.0)
			"shaker":
				var n6: float = rng.randf_range(-1.0, 1.0)
				x = (n6 - prev_noise) * 0.42 * exp(-t * 85.0)
				prev_noise = n6
			"crash":
				var n7: float = rng.randf_range(-1.0, 1.0)
				ph_metal += TAU * 4130.0 * freq_mul * inv_sr
				x = ((n7 - prev_noise) * 0.38 + (sin(ph_metal) + sin(ph_metal * 1.31)) * 0.055) * exp(-t * 4.6)
				prev_noise = n7
			"ride":
				var n8: float = rng.randf_range(-1.0, 1.0)
				ph_metal += TAU * 5320.0 * freq_mul * inv_sr
				x = ((n8 - prev_noise) * 0.16 + sin(ph_metal) * 0.12 + sin(ph_metal * 1.52) * 0.07) * exp(-t * 22.0)
				prev_noise = n8
			"clave":
				x = (sin(TAU * 2480.0 * freq_mul * t) * 0.72 + sin(TAU * 3720.0 * freq_mul * t) * 0.3) * exp(-t * 82.0) * 0.9
			"woodblock":
				x = (sin(TAU * 1180.0 * freq_mul * t) * 0.7 + sin(TAU * 1740.0 * freq_mul * t) * 0.35) * exp(-t * 105.0) * 0.85
			"conga":
				var f_c: float = (150.0 + 95.0 * exp(-t * 28.0)) * freq_mul
				ph_tom += TAU * f_c * inv_sr
				x = (sin(ph_tom) + 0.15 * sin(ph_tom * 2.0)) * exp(-t * 14.0) * 0.8
			"zap":
				var f_z: float = (150.0 + 1900.0 * exp(-t * 38.0)) * freq_mul
				ph_metal += TAU * f_z * inv_sr
				x = sin(ph_metal) * exp(-t * 16.0) * 0.55
			"sub808":
				var f_8: float = (42.0 + 95.0 * exp(-t * 38.0)) * freq_mul
				ph_kick += TAU * f_8 * inv_sr
				x = sin(ph_kick) * exp(-t * 4.2) * 0.95
			_:
				x = rng.randf_range(-1.0, 1.0) * 0.2 * exp(-t * 40.0)
		tb[start_idx + i] += x * gain * 0.62


# ---------------------------------------------------------------------------
# WAV 采样器：解析 PCM WAV 并在离线渲染中按音高重采样
# ---------------------------------------------------------------------------

static func resolve_sample_path(p: String) -> String:
	var s := p.strip_edges()
	if s == "":
		return ""
	if s.begins_with("res://") or s.begins_with("user://"):
		return ProjectSettings.globalize_path(s)
	return s


static func load_wav_file(abs_path: String) -> Dictionary:
	if abs_path == "" or not FileAccess.file_exists(abs_path):
		return {"ok": false, "error": "文件不存在"}
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "无法读取文件"}
	var data := f.get_buffer(f.get_length())
	f.close()
	if data.size() < 44 or data.slice(0, 4).get_string_from_ascii() != "RIFF" or data.slice(8, 12).get_string_from_ascii() != "WAVE":
		return {"ok": false, "error": "不是有效的 WAV 文件"}
	var pos := 12
	var fmt_tag := 1
	var ch := 1
	var rate := 44100
	var bits := 16
	var pcm := PackedByteArray()
	while pos + 8 <= data.size():
		var cid := data.slice(pos, pos + 4).get_string_from_ascii()
		var csz: int = data.decode_u32(pos + 4)
		var body: int = pos + 8
		if cid == "fmt " and csz >= 16 and body + 16 <= data.size():
			fmt_tag = data.decode_u16(body)
			ch = maxi(1, data.decode_u16(body + 2))
			rate = maxi(1, data.decode_u32(body + 4))
			bits = data.decode_u16(body + 14)
			if fmt_tag == 0xFFFE and csz >= 26 and body + 26 <= data.size():
				fmt_tag = data.decode_u16(body + 24)
		elif cid == "data":
			var avail: int = mini(csz, data.size() - body)
			if avail > 0:
				pcm = data.slice(body, body + avail)
		pos = body + csz + (csz & 1)
	if pcm.is_empty() or ch <= 0 or bits <= 0:
		return {"ok": false, "error": "WAV 缺少音频数据"}
	var bytes_per: int = bits / 8
	var frames: int = int(pcm.size() / (bytes_per * ch))
	if frames <= 0:
		return {"ok": false, "error": "WAV 为空"}
	var samples := PackedFloat32Array()
	samples.resize(frames)
	var inv: float = 1.0 / float(ch)
	for i in range(frames):
		var acc := 0.0
		for c in range(ch):
			var off: int = (i * ch + c) * bytes_per
			var v := 0.0
			if fmt_tag == 3 and bits == 32:
				v = pcm.decode_float(off)
			elif bits == 8:
				v = (float(pcm[off]) - 128.0) / 128.0
			elif bits == 16:
				v = float(pcm.decode_s16(off)) / 32768.0
			elif bits == 24:
				var raw: int = int(pcm[off]) | (int(pcm[off + 1]) << 8) | (int(pcm[off + 2]) << 16)
				if raw & 0x800000:
					raw -= 0x1000000
				v = float(raw) / 8388608.0
			elif bits == 32:
				v = float(pcm.decode_s32(off)) / 2147483648.0
			acc += v
		samples[i] = acc * inv
	return {"ok": true, "samples": samples, "rate": rate, "channels": ch, "bits": bits, "frames": frames}


func _resolve_sample(sample_path: String) -> Dictionary:
	var abs_p := resolve_sample_path(sample_path)
	if abs_p == "":
		return {"ok": false}
	if _sample_cache.has(abs_p):
		return _sample_cache[abs_p]
	var res: Dictionary = load_wav_file(abs_p)
	_sample_cache[abs_p] = res
	return res


func clear_sample_cache() -> void:
	_sample_cache.clear()


func _render_sampler(tb: PackedFloat32Array, start_idx: int, dur_samples: int, samples: PackedFloat32Array, rate: int, root_freq: float, freq: float, gain: float, loop_sample: bool) -> void:
	var total := tb.size()
	if start_idx < 0 or start_idx >= total or dur_samples <= 0 or samples.is_empty() or root_freq <= 0.0 or freq <= 0.0:
		return
	var n: int = mini(dur_samples, total - start_idx)
	if n <= 0:
		return
	var slen: int = samples.size()
	var step: float = (freq / root_freq) * (float(rate) / float(SAMPLE_RATE))
	var pos := 0.0
	var rel_n: int = mini(int(SAMPLE_RATE * 0.012), n)
	for i in range(n):
		if pos >= float(slen - 1):
			if not loop_sample:
				break
			pos = fmod(pos, float(slen))
		var i0: int = int(pos)
		var frac: float = pos - float(i0)
		var i1: int = i0 + 1
		if i1 >= slen:
			i1 = 0
		var sv: float = samples[i0] * (1.0 - frac) + samples[i1] * frac
		var env := 1.0
		if i >= n - rel_n:
			env = float(n - i) / float(maxi(rel_n, 1))
		tb[start_idx + i] += sv * gain * env
		pos += step


func render_track_note_stream(track_idx: int, notes, dur_sec: float = 0.5) -> AudioStreamWAV:
	var tracks: Array = pattern.get("tracks", [])
	if track_idx < 0 or track_idx >= tracks.size():
		return render_note_stream("pluck", notes, dur_sec)
	var tr: Dictionary = tracks[track_idx]
	var inst := str(tr.get("instrument", "pluck"))
	var env: Dictionary = tr.get("env", {})
	if inst != "sampler":
		return render_note_stream(inst, notes, dur_sec, str(tr.get("chord_type", "off")), float(tr.get("duty", 0.0)), float(tr.get("tune", 0.0)), env)
	var dur_samples: int = maxi(int(round(dur_sec * SAMPLE_RATE)), 400)
	var buf := PackedFloat32Array()
	buf.resize(dur_samples)
	buf.fill(0.0)
	var res: Dictionary = _resolve_sample(str(tr.get("sample_path", "")))
	var keys: Array = _note_list(notes)
	if keys.is_empty():
		keys = ["C4"]
	var poly: float = 1.0 / sqrt(maxf(float(keys.size()), 1.0))
	var root_midi: int = note_to_midi(str(tr.get("sample_root", "C4")))
	if root_midi < 0:
		root_midi = 60
	var smp_mul: float = pow(2.0, clampf(float(tr.get("tune", 0.0)), -24.0, 24.0) / 12.0)
	for key in keys:
		var midi := note_to_midi(str(key).strip_edges())
		if midi < 0:
			midi = 60
		if bool(res.get("ok", false)):
			_render_sampler(buf, 0, dur_samples, res["samples"], int(res["rate"]), midi_to_freq(root_midi), midi_to_freq(midi) * smp_mul, 0.8 * poly * clampf(float(tr.get("sample_gain", 1.0)), 0.1, 2.0), false)
		else:
			_render_pitched(buf, 0, dur_samples, "sine", midi_to_freq(midi) * smp_mul, 0.5 * poly, 3)
	var bytes := PackedByteArray()
	bytes.resize(dur_samples * 2)
	for i in range(dur_samples):
		var x: float = buf[i]
		x = x / (1.0 + absf(x) * 0.32)
		bytes.encode_s16(i * 2, int(clampf(x, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = bytes
	return stream


func render_stream() -> AudioStreamWAV:
	return _render_stream(pattern, true)


## 试听一个音或一组音（和弦）。notes 可为单个音名 String 或音名数组。
func render_note_stream(inst: String, notes, dur_sec: float = 0.32, chord_type: String = "off", duty_pct: float = 0.0, tune_semi: float = 0.0, env: Dictionary = {}) -> AudioStreamWAV:
	var atk_ms: float = clampf(float(env.get("atk", 0.0)), 0.0, 800.0)
	var rel_ms: float = clampf(float(env.get("rel", 0.0)), 0.0, 800.0)
	var vib_depth: float = clampf(float(env.get("vib_depth", 0.0)), 0.0, 200.0)
	var vib_rate: float = clampf(float(env.get("vib_rate", 0.0)), 0.0, 12.0)
	var vib_delay: float = clampf(float(env.get("vib_delay", 0.0)), 0.0, 800.0)
	var inst_v: String = inst if inst in ALL_INSTRUMENTS else "pluck"
	var fmul: float = pow(2.0, clampf(tune_semi, -24.0, 24.0) / 12.0)
	var dur_samples: int = maxi(int(round(dur_sec * SAMPLE_RATE)), 400)
	var buf := PackedFloat32Array()
	buf.resize(dur_samples)
	buf.fill(0.0)
	var keys: Array = _note_list(notes)
	if keys.is_empty():
		keys = ["C4"]
	var poly: float = 1.0 / sqrt(maxf(float(keys.size()), 1.0))
	if inst_v == "drumkit" or inst_v == "sampler":
		# 鼓组与采样器叠和弦没有意义，逐个音试听
		for key in keys:
			var key_s := str(key).strip_edges()
			var midi_d := note_to_midi(key_s)
			if inst_v == "drumkit":
				_render_drum(buf, 0, key_s.to_lower(), 0.8 * poly, 11, fmul)
			else:
				if midi_d < 0:
					midi_d = 60
				_render_pitched(buf, 0, dur_samples, "sine", midi_to_freq(midi_d) * fmul, 0.8 * poly, 7, duty_pct)
	else:
		# 试听与整曲渲染用同一套和弦音程：卷帘里叠了几个音就同时响几个；只有一个音时才叠加轨道和弦类型
		var intervals: Array = CHORD_INTERVALS.get(_norm_chord_type(chord_type), [0]) if keys.size() == 1 else [0]
		for key in keys:
			var midi := note_to_midi(str(key).strip_edges())
			if midi < 0:
				midi = 60
			for ii in range(intervals.size()):
				var iv: int = int(intervals[ii])
				var m2: int = clampi(midi + iv, 0, 127)
				var amp: float = 0.8 * poly * (1.0 if ii == 0 else 0.62)
				_render_pitched(buf, 0, dur_samples, inst_v, midi_to_freq(m2) * fmul, amp, 7 + ii * 3, duty_pct, atk_ms, rel_ms, vib_depth, vib_rate, vib_delay)
	var bytes := PackedByteArray()
	bytes.resize(dur_samples * 2)
	for i in range(dur_samples):
		var x: float = buf[i]
		x = x / (1.0 + absf(x) * 0.32)
		bytes.encode_s16(i * 2, int(clampf(x, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = bytes
	return stream


func export_wav(abs_output_path: String, as_song: bool = false) -> Dictionary:
	if not abs_output_path.to_lower().ends_with(".wav"):
		return {"ok": false, "error": "导出文件必须是 .wav 扩展名"}
	var dir := abs_output_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		var mk := DirAccess.make_dir_recursive_absolute(dir)
		if mk != OK:
			return {"ok": false, "error": "无法创建导出目录：" + dir}
	var stream := render_song_stream() if as_song else render_stream()
	var err := stream.save_to_wav(abs_output_path)
	if err != OK:
		return {"ok": false, "error": "写入 WAV 失败（错误码 %d）" % err}
	var loop_frames: int = int(stream.data.size() / 4)
	_append_wav_loop(abs_output_path, loop_frames)
	var f := FileAccess.open(abs_output_path, FileAccess.READ)
	var size := f.get_length() if f != null else 0
	if f != null:
		f.close()
	var total_steps: int = song_total_steps() if as_song else steps()
	var dur: float = song_duration_sec() if as_song else duration_sec()
	return {"ok": true, "path": abs_output_path, "size": size, "bpm": int(pattern.get("bpm", 108)), "steps": total_steps, "duration_sec": round(dur * 100.0) / 100.0, "loop_frames": loop_frames, "song": as_song}


static func _append_wav_loop(abs_path: String, loop_frames: int) -> void:
	# 给导出的 WAV 追加 smpl 循环块（0 → loop_frames-1 正向循环），Godot 导入选「Detect From WAV」即可自动循环
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return
	var data := f.get_buffer(f.get_length())
	f.close()
	if data.size() < 44 or data.slice(0, 4).get_string_from_ascii() != "RIFF" or data.slice(8, 12).get_string_from_ascii() != "WAVE":
		return
	if data.get_string_from_ascii().find("smpl") >= 0:
		return
	var chunk := PackedByteArray()
	chunk.resize(68)
	chunk.encode_u32(0, 0x6C706D73)  # "smpl"
	chunk.encode_u32(4, 60)
	chunk.encode_u32(8, 0)           # manufacturer
	chunk.encode_u32(12, 0)          # product
	chunk.encode_u32(16, int(round(1000000000.0 / float(SAMPLE_RATE))))  # sample period (ns)
	chunk.encode_u32(20, 60)         # MIDI unity note
	chunk.encode_u32(24, 0)          # pitch fraction
	chunk.encode_u32(28, 0)          # SMPTE format
	chunk.encode_u32(32, 0)          # SMPTE offset
	chunk.encode_u32(36, 1)          # loop count
	chunk.encode_u32(40, 0)          # sampler data
	chunk.encode_u32(44, 0)          # cue point id
	chunk.encode_u32(48, 0)          # loop type: forward
	chunk.encode_u32(52, 0)          # loop start frame
	chunk.encode_u32(56, maxi(loop_frames - 1, 0))  # loop end frame (inclusive)
	chunk.encode_u32(60, 0)          # fraction
	chunk.encode_u32(64, 0)          # play count (0 = infinite)
	var riff_size: int = data.decode_u32(4) + chunk.size()
	data.encode_u32(4, riff_size)
	data.append_array(chunk)
	var out := FileAccess.open(abs_path, FileAccess.WRITE)
	if out == null:
		return
	out.store_buffer(data)
	out.close()


# ---------------------------------------------------------------------------
# MIDI 导出（标准 MIDI 文件，SMF format 1）
# ---------------------------------------------------------------------------

static func _vlq(v: int) -> PackedByteArray:
	var val: int = maxi(v, 0)
	var out := PackedByteArray()
	out.append(val & 0x7F)
	val >>= 7
	while val > 0:
		out.append((val & 0x7F) | 0x80)
		val >>= 7
	var rev := PackedByteArray()
	for i in range(out.size() - 1, -1, -1):
		rev.append(out[i])
	return rev


static func _be32(v: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.append((v >> 24) & 0xFF)
	b.append((v >> 16) & 0xFF)
	b.append((v >> 8) & 0xFF)
	b.append(v & 0xFF)
	return b


static func _be16(v: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.append((v >> 8) & 0xFF)
	b.append(v & 0xFF)
	return b


static func _ascii(s: String) -> PackedByteArray:
	return s.to_utf8_buffer()


static func _drum_midi(key: String) -> int:
	return {"kick": 36, "snare": 38, "hat": 42, "openhat": 46, "clap": 39, "tom": 45, "rim": 37, "cowbell": 56,
		"shaker": 82, "crash": 49, "ride": 51, "clave": 75, "woodblock": 76, "conga": 63, "zap": 72, "sub808": 35}.get(key.to_lower(), 38)


static func _program_for(inst: String) -> int:
	return {
		"pluck": 80, "bass": 38, "pad": 89, "sine": 80, "triangle": 80,
		"square": 80, "saw": 81, "pulse25": 80, "pulse12": 80, "bell": 14, "organ": 19,
		"lead": 80, "chipbass": 38, "sub": 38, "fm": 4, "brass": 61, "strings": 48,
		"flute": 73, "marimba": 12, "koto": 107, "noise": 80, "drumkit": 0, "sampler": 80
	}.get(inst, 80)


func back_to_note(pitch: String, inst: String) -> int:
	if inst == "drumkit":
		return _drum_midi(pitch)
	return note_to_midi(pitch)


static func _cmp_midi_event(a: Dictionary, b: Dictionary) -> bool:
	var ta: int = int(a["tick"])
	var tb: int = int(b["tick"])
	if ta != tb:
		return ta < tb
	return int(a["ord"]) < int(b["ord"])


func _midi_track_chunk(events: Array, _channel: int) -> PackedByteArray:
	events.sort_custom(func(a, b): return _cmp_midi_event(a, b))
	var body := PackedByteArray()
	var last_tick := 0
	for ev in events:
		var tk: int = int(ev["tick"])
		body.append_array(_vlq(maxi(tk - last_tick, 0)))
		last_tick = tk
		body.append_array(ev["bytes"])
	body.append_array(_vlq(0))
	body.append(0xFF)
	body.append(0x2F)
	body.append(0x00)
	var chunk := PackedByteArray()
	chunk.append_array(_ascii("MTrk"))
	chunk.append_array(_be32(body.size()))
	chunk.append_array(body)
	return chunk


func export_midi(abs_output_path: String, as_song: bool = false) -> Dictionary:
	if not (abs_output_path.to_lower().ends_with(".mid") or abs_output_path.to_lower().ends_with(".midi")):
		return {"ok": false, "error": "导出文件必须是 .mid / .midi 扩展名"}
	var dir := abs_output_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		var mk := DirAccess.make_dir_recursive_absolute(dir)
		if mk != OK:
			return {"ok": false, "error": "无法创建导出目录：" + dir}
	var p := validate_pattern(pattern)
	var bpm: float = maxf(float(p.get("bpm", 108)), 20.0)
	var steps_v: int = int(p.get("steps", STEPS))
	var song_map: Dictionary = {}
	if as_song:
		var sm: Dictionary = _song_note_map(p)
		song_map = sm["map"]
		steps_v = int(sm["total_steps"])
	var step_ticks := 120   # 480 PPQ 下的 16 分音符
	var swing_ticks: int = int(round(float(step_ticks) * float(p.get("swing", 0.0)) / 100.0))
	var tracks: Array = p.get("tracks", [])
	var mtracks: Array = []
	var meta := PackedByteArray()
	meta.append_array(_vlq(0))
	meta.append(0xFF)
	meta.append(0x03)
	var tname := _ascii("Pixel Forge")
	meta.append(tname.size())
	meta.append_array(tname)
	meta.append_array(_vlq(0))
	meta.append(0xFF)
	meta.append(0x51)
	meta.append(0x03)
	var uspq: int = int(round(60000000.0 / bpm))
	meta.append((uspq >> 16) & 0xFF)
	meta.append((uspq >> 8) & 0xFF)
	meta.append(uspq & 0xFF)
	meta.append_array(_vlq(0))
	meta.append(0xFF)
	meta.append(0x58)
	meta.append(0x04)
	meta.append(0x04)
	meta.append(0x02)
	meta.append(0x18)
	meta.append(0x08)
	meta.append_array(_vlq(0))
	meta.append(0xFF)
	meta.append(0x2F)
	meta.append(0x00)
	var c0 := PackedByteArray()
	c0.append_array(_ascii("MTrk"))
	c0.append_array(_be32(meta.size()))
	c0.append_array(meta)
	mtracks.append(c0)
	var ch_idx := 0
	for ti in range(tracks.size()):
		var tr: Dictionary = tracks[ti]
		var inst := str(tr.get("instrument", "pluck"))
		var is_drum: bool = inst == "drumkit"
		var is_sampler: bool = inst == "sampler"
		var ch: int = 9 if is_drum else int(ch_idx % 8)
		if not is_drum:
			ch_idx += 1
		if ch >= 8 and ch != 9:
			ch = ch + 1
		var events: Array = []
		var nm := str(tr.get("name", "Track %d" % (ti + 1)))
		events.append({"tick": 0, "ord": -10, "bytes": _meta_text(0x03, nm)})
		if not is_drum:
			events.append({"tick": 0, "ord": -5, "bytes": PackedByteArray([0xC0 | ch, _program_for(inst)])})
		var nsrc: Dictionary = song_map.get(ti, tr) if as_song else tr
		var notes: Array = nsrc.get("notes", tr.get("notes", []))
		var lens: Array = nsrc.get("lens", tr.get("lens", []))
		var vels: Array = nsrc.get("vels", tr.get("vels", []))
		var vol: float = clampf(float(tr.get("volume", 1.0)), 0.0, 1.5)
		var chord_type := _norm_chord_type(tr.get("chord_type", "major" if bool(tr.get("chord", false)) else "off"))
		var intervals: Array = CHORD_INTERVALS.get(chord_type, [0]) if (not is_drum and not is_sampler) else [0]
		for step in range(mini(steps_v, notes.size())):
			var cell: Array = _note_list(notes[step])
			if cell.is_empty():
				continue
			var len_steps: int = 1
			if step < lens.size():
				len_steps = clampi(int(lens[step]), 1, MAX_NOTE_LEN)
			var vel: int = 100
			if step < vels.size():
				vel = clampi(int(round(float(vels[step]) * vol)), 1, 127)
			var start_tick: int = step * step_ticks + (swing_ticks if (step % 2 == 1) else 0)
			var end_tick: int = start_tick + (step_ticks if is_drum else step_ticks * len_steps)
			for key_s in cell:
				var midis: Array = []
				if is_drum:
					midis = [_drum_midi(str(key_s))]
				else:
					var base_m := note_to_midi(str(key_s))
					if base_m < 0:
						continue
					for iv in intervals:
						midis.append(base_m + int(iv))
				for m in midis:
					var mm: int = clampi(int(m), 0, 127)
					events.append({"tick": start_tick, "ord": 1, "bytes": PackedByteArray([0x90 | ch, mm, vel])})
					events.append({"tick": end_tick, "ord": 0, "bytes": PackedByteArray([0x80 | ch, mm, 0])})
		mtracks.append(_midi_track_chunk(events, ch))
	var out := PackedByteArray()
	out.append_array(_ascii("MThd"))
	out.append_array(_be32(6))
	out.append_array(_be16(1))
	out.append_array(_be16(mtracks.size()))
	out.append_array(_be16(480))
	for mt in mtracks:
		out.append_array(mt)
	var f := FileAccess.open(abs_output_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "无法写入 MIDI 文件"}
	f.store_buffer(out)
	f.close()
	var dur: float = float(steps_v) * 60.0 / bpm / 4.0
	return {"ok": true, "path": abs_output_path, "size": out.size(), "bpm": int(p.get("bpm", 108)), "tracks": mtracks.size(), "duration_sec": round(dur * 100.0) / 100.0, "song": as_song}


static func _meta_text(kind: int, text: String) -> PackedByteArray:
	var b := PackedByteArray()
	b.append(0xFF)
	b.append(kind)
	var tb := _ascii(text.substr(0, 64))
	b.append(tb.size())
	b.append_array(tb)
	return b


# ---------------------------------------------------------------------------
# MIDI 导入（SMF format 0/1）
# ---------------------------------------------------------------------------

static func _midi_be16(data: PackedByteArray, off: int) -> int:
	return (int(data[off]) << 8) | int(data[off + 1])


static func _midi_be32(data: PackedByteArray, off: int) -> int:
	return (int(data[off]) << 24) | (int(data[off + 1]) << 16) | (int(data[off + 2]) << 8) | int(data[off + 3])


static func _midi_read_vlq(data: PackedByteArray, pos: int) -> Array:
	var val := 0
	var p := pos
	for _i in range(4):
		if p >= data.size():
			return [val, p]
		var b: int = data[p]
		p += 1
		val = (val << 7) | (b & 0x7F)
		if (b & 0x80) == 0:
			break
	return [val, p]


static func _midi_inst_for_program(prog: int) -> String:
	if prog >= 32 and prog <= 39:
		return "bass"
	if prog >= 16 and prog <= 23:
		return "organ"
	if prog >= 88 and prog <= 95:
		return "pad"
	if prog >= 8 and prog <= 15:
		return "bell"
	if prog >= 24 and prog <= 31:
		return "saw"
	return "pluck"


static func _midi_drum_key(midi: int) -> String:
	match midi:
		35, 36:
			return "kick"
		38, 40:
			return "snare"
		42, 44:
			return "hat"
		46:
			return "openhat"
		39:
			return "clap"
		41, 43, 45, 47, 48, 50:
			return "tom"
		37, 54, 56:
			return "rim"
		52, 53, 55:
			return "cowbell"
		49, 57:
			return "crash"
		51, 59, 60:
			return "ride"
		70, 82:
			return "shaker"
		75:
			return "clave"
		76:
			return "woodblock"
		63, 64, 62:
			return "conga"
		72:
			return "zap"
	return "kick"


func import_midi(abs_path: String) -> Dictionary:
	if not FileAccess.file_exists(abs_path):
		return {"ok": false, "error": "MIDI 文件不存在"}
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "无法读取 MIDI"}
	var data := f.get_buffer(f.get_length())
	f.close()
	if data.size() < 14 or data.slice(0, 4).get_string_from_ascii() != "MThd":
		return {"ok": false, "error": "不是有效的 MIDI 文件"}
	var ntrks: int = _midi_be16(data, 10)
	var division: int = _midi_be16(data, 12)
	if division <= 0:
		division = 480
	var ticks_per_step: float = float(division) / 4.0
	var tempo_us: int = 500000
	var pos: int = 8 + _midi_be32(data, 4)
	var notes_by_ch: Dictionary = {}
	var active: Dictionary = {}
	var program: Dictionary = {}
	for _tr_i in range(ntrks):
		if pos + 8 > data.size():
			break
		var cid := data.slice(pos, pos + 4).get_string_from_ascii()
		var csz: int = _midi_be32(data, pos + 4)
		var body: int = pos + 8
		var end: int = mini(body + csz, data.size())
		pos = body + csz
		if cid != "MTrk":
			continue
		var tick := 0
		var p := body
		var running := 0
		while p < end:
			var dl: Array = _midi_read_vlq(data, p)
			tick += int(dl[0])
			p = int(dl[1])
			if p >= end:
				break
			var st: int = data[p]
			if st >= 0x80:
				p += 1
				if st < 0xF0:
					running = st
			else:
				if running == 0:
					break
				st = running
			if st == 0xFF:
				if p >= end:
					break
				var mtype: int = data[p]
				p += 1
				var ml: Array = _midi_read_vlq(data, p)
				var mlen: int = int(ml[0])
				p = int(ml[1])
				if mtype == 0x51 and mlen >= 3 and p + 3 <= end:
					tempo_us = (int(data[p]) << 16) | (int(data[p + 1]) << 8) | int(data[p + 2])
				p += mlen
				if mtype == 0x2F:
					break
				continue
			if st == 0xF0 or st == 0xF7:
				var sl: Array = _midi_read_vlq(data, p)
				p = int(sl[1]) + int(sl[0])
				continue
			var kind: int = st & 0xF0
			var ch: int = st & 0x0F
			if kind == 0xC0 or kind == 0xD0:
				if p >= end:
					break
				var d0: int = data[p]
				p += 1
				if kind == 0xC0:
					program[ch] = d0
			else:
				if p + 1 >= end:
					break
				var a0: int = data[p]
				var a1: int = data[p + 1]
				p += 2
				if kind == 0x90 and a1 > 0:
					if not active.has(ch):
						active[ch] = {}
					active[ch][a0] = [tick, a1]
				elif kind == 0x80 or (kind == 0x90 and a1 == 0):
					if active.has(ch) and active[ch].has(a0):
						var nstart: Array = active[ch][a0]
						active[ch].erase(a0)
						if not notes_by_ch.has(ch):
							notes_by_ch[ch] = []
						notes_by_ch[ch].append({"start": int(nstart[0]), "dur": maxi(tick - int(nstart[0]), 1), "note": a0, "vel": int(nstart[1])})
	if notes_by_ch.is_empty():
		return {"ok": false, "error": "MIDI 中没有可导入的音符"}
	var bpm: int = clampi(int(round(60000000.0 / float(maxi(tempo_us, 1)))), 40, 240)
	var channels: Array = notes_by_ch.keys()
	channels.sort_custom(func(a, b): return notes_by_ch[a].size() > notes_by_ch[b].size())
	var max_step := 0
	var out_tracks: Array = []
	for ch in channels:
		if out_tracks.size() >= MAX_TRACKS:
			break
		var evs: Array = notes_by_ch[ch]
		var is_drum: bool = int(ch) == 9
		var inst := "drumkit" if is_drum else _midi_inst_for_program(int(program.get(int(ch), 0)))
		var lo := 127
		var hi := 0
		var ev_steps: Array = []
		for ev in evs:
			var step_i: int = int(round(float(ev["start"]) / ticks_per_step))
			var len_s: int = clampi(int(round(float(ev["dur"]) / ticks_per_step)), 1, 8)
			if step_i < 0 or step_i >= MAX_STEPS:
				continue
			ev_steps.append({"step": step_i, "len": len_s, "ev": ev})
			if not is_drum:
				lo = mini(lo, int(ev["note"]))
				hi = maxi(hi, int(ev["note"]))
			max_step = maxi(max_step, step_i + len_s)
		if ev_steps.is_empty():
			continue
		var rows: Array = []
		if is_drum:
			rows = DEFAULT_DRUM_ROWS.duplicate()
		else:
			if hi - lo > 31:
				hi = lo + 31
			for m in range(lo, hi + 1):
				rows.append(midi_to_note(m))
			if rows.is_empty():
				rows = default_rows_for(inst)
		var st_target: int = _norm_steps(max_step)
		var notes: Array = _blank_notes(st_target)
		var lens: Array = _filled_ints(st_target, _default_len_for(inst))
		var vels: Array = _filled_ints(st_target, 100)
		for item in ev_steps:
			var s_i: int = int(item["step"])
			if s_i >= st_target:
				continue
			var ev2: Dictionary = item["ev"]
			var cell: Array = notes[s_i] if notes[s_i] is Array else []
			if is_drum:
				var dk := _midi_drum_key(int(ev2["note"]))
				if not cell.has(dk):
					cell.append(dk)
				lens[s_i] = 1
			else:
				var nm := midi_to_note(int(ev2["note"]))
				if not cell.has(nm):
					cell.append(nm)
				lens[s_i] = clampi(int(item["len"]), 1, 8)
			notes[s_i] = cell
			vels[s_i] = maxi(vels[s_i], clampi(int(ev2["vel"]), 1, 127))
		out_tracks.append(_make_track("midi%d" % out_tracks.size(), "MIDI %d" % (out_tracks.size() + 1), inst, "off", rows, st_target, notes, lens, vels, {"pan": 0.0, "echo": 0.0, "tone": 96.0}))
	var max_st: int = 16
	for tr in out_tracks:
		max_st = maxi(max_st, (tr.get("notes", []) as Array).size())
	var np: Dictionary = {
		"bpm": bpm, "steps": max_st, "swing": 0, "master": 1.0,
		"master_fx": {"reverb": 0.0, "drive": 0.0, "crush": 0.0, "comp": 0.0},
		"tracks": out_tracks
	}
	set_pattern(np)
	return {"ok": true, "tracks": out_tracks.size(), "steps": max_st, "bpm": bpm, "notes": notes_by_ch.size(), "path": abs_path}

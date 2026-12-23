# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 黑色极简风格的 UI 工具集：统一颜色、圆角、按钮与输入框样式。

const BG := Color("#050506")
const PANEL := Color("#0A0A0C")
const CARD := Color("#101113")
const CARD2 := Color("#16181B")
const CARD3 := Color("#1E2126")
const BORDER := Color("#282B31")
const BORDER_SOFT := Color("#1A1C20")
const TEXT := Color("#FFFFFF")
const TEXT2 := Color("#CFD2D8")
const MUTED := Color("#8A8E97")
const FAINT := Color("#60646D")
## 主色：黑底白字 + 海蓝主强调 + 琥珀警告；整套界面只用这四种基调与它们的明暗阶。
const ACCENT := Color("#4FA8E0")
const ACCENT_BG := Color("#0C2231")
const ACCENT_BORDER := Color("#255C7D")
const ON_ACCENT := Color("#03101A")
const DANGER := Color("#F07178")
const DANGER_BG := Color("#2A1215")
const DANGER_BORDER := Color("#5C2A2E")
const WARN := Color("#F2B84B")
const WARN_BG := Color("#251B0B")
const WARN_BORDER := Color("#5C4419")
const SUCCESS := Color("#79C7EE")
const SUCCESS_BG := Color("#0C2231")
const BLUE := Color("#4FA8E0")
const PURPLE := Color("#F2B84B")

## 纯文字界面：不使用任何 UI 图标图集，避免图标映射与资源维护负担。
const FONT_SM := 12
const FONT_BASE := 14
const FONT_MD := 16
const FONT_LG := 20

## 全局界面缩放（设置 → 后台与界面 → 界面大小）：1.0 = 100%，触屏/Android 自动模式默认 130%。
static var ui_scale: float = 1.0


static func set_ui_scale(s: float) -> void:
	ui_scale = clampf(s, 0.6, 2.4)


## 触屏设备（华为 / 鸿蒙 / 安卓平板）上，部分定制系统不会在输入框获得焦点时自动弹出软键盘。
## 这里在 focus_entered 时显式调用 DisplayServer.virtual_keyboard_show 兜底；桌面端无虚拟键盘能力时自动跳过。
## 位置取输入框在屏幕上的底部中点，便于输入法贴近光标。
static func show_virtual_keyboard(control: Control) -> void:
	if control == null or not is_instance_valid(control):
		return
	# has_feature 在桌面端为 false（自动跳过）；在 Android / 鸿蒙 / 触屏设备为 true。
	# 不用 is_touchscreen_available()/OS.get_name() 判定，避免鸿蒙等定制系统上报值不同而被误跳过。
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return
	var g: Rect2 = control.get_global_rect()
	var text: String = ""
	if control is LineEdit:
		text = (control as LineEdit).text
	elif control is TextEdit:
		text = (control as TextEdit).get_line(0)
	DisplayServer.virtual_keyboard_show(text, g)


## 给输入框挂上虚拟键盘兜底：获得焦点时弹出软键盘。
static func hook_virtual_keyboard(control: Control) -> void:
	if control == null or not is_instance_valid(control):
		return
	# 用控件自身的 call_deferred 让布局先完成，再取全局坐标弹键盘。
	if not control.focus_entered.is_connected(_on_field_focused):
		control.focus_entered.connect(_on_field_focused.bind(control))


static func _on_field_focused(control: Control) -> void:
	# focus_entered 触发时控件已在树中并完成布局，直接弹出即可。
	show_virtual_keyboard(control)


static func sc(v: float) -> float:
	return v * ui_scale


static func fs(base_size: int) -> int:
	return maxi(1, int(round(float(base_size) * ui_scale)))


## 把一棵控件树里的字号、最小尺寸、容器间距按全局缩放重算。
## 原始值记录在节点 meta 里，同一节点反复调用不会叠加放大；新建的节点会先记录当前（基准）值再缩放。
## scale_mul <= 0 时用全局 ui_scale；传入具体值则只缩放这棵子树（如右侧停靠栏按实际宽度自适应）。
## 子树根会记录缩放组，之后动态加进来的子控件沿用同一系数。
static func apply_tree(root: Node, scale_mul: float = -1.0) -> void:
	if root == null or not is_instance_valid(root):
		return
	var mul: float = ui_scale if scale_mul <= 0.0 else clampf(scale_mul, 0.5, 2.4)
	if scale_mul > 0.0:
		root.set_meta("_ui_scale_group", mul)
	_apply_node(root, mul)


static func _apply_node(n: Node, mul: float = ui_scale) -> void:
	if n is Control:
		var c := n as Control
		if c.has_meta("_fs_base"):
			var fb: float = float(c.get_meta("_fs_base"))
			c.add_theme_font_size_override("font_size", maxi(1, int(round(fb * mul))))
		elif c is Label or c is Button or c is LineEdit or c is TextEdit:
			var cur: float = float(c.get_theme_font_size("font_size"))
			if cur > 0.0:
				c.set_meta("_fs_base", cur)
				c.add_theme_font_size_override("font_size", maxi(1, int(round(cur * mul))))
		var base_cms: Vector2
		if c.has_meta("_cms_base"):
			base_cms = c.get_meta("_cms_base")
		else:
			base_cms = c.custom_minimum_size
			c.set_meta("_cms_base", base_cms)
		# 布局尺寸温和放大：字号按 mul 全量放大，但控件最小尺寸/间距只放大约 1/3，
		# 避免高缩放（130%~200%）下所有控件累加后超出屏幕、底部按钮点不到。
		var layout_mul: float = 1.0 + (mul - 1.0) * 0.3
		# 只放大高度，不放大宽度：停靠面板/侧栏宽度由编辑器决定，横向再乘缩放会直接把按钮和文字挤出屏幕。
		c.custom_minimum_size = Vector2(base_cms.x, round(base_cms.y * layout_mul))
		var cbase: Dictionary
		if c.has_meta("_const_base"):
			cbase = c.get_meta("_const_base")
		else:
			cbase = {}
			for cname in ["separation", "h_separation", "v_separation", "margin_left", "margin_right", "margin_top", "margin_bottom"]:
				if c.has_theme_constant_override(cname):
					cbase[cname] = c.get_theme_constant(cname)
			c.set_meta("_const_base", cbase)
		for cname2 in cbase.keys():
			c.add_theme_constant_override(str(cname2), int(round(float(cbase[cname2]) * layout_mul)))
		if c.has_method("on_ui_scale_changed"):
			c.call("on_ui_scale_changed")
	for ch in n.get_children():
		_apply_node(ch, mul)


## 自动缩放：子树里以后新加的控件（对话气泡、轨道页签、图层列表等）也会按当前缩放处理。
static func auto_scale(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	if not root.has_meta("_auto_scale_on"):
		root.set_meta("_auto_scale_on", true)
		root.child_entered_tree.connect(_on_child_entered)
	for ch in root.get_children():
		auto_scale(ch)


static func _on_child_entered(child: Node) -> void:
	if child == null or not is_instance_valid(child):
		return
	auto_scale(child)
	if child is Control and not child.has_meta("_fs_base") and not child.has_meta("_cms_base"):
		var mul := _inherit_scale_group(child)
		if mul > 0.0:
			apply_tree.call_deferred(child, mul)
		else:
			apply_tree.call_deferred(child)


## 查找祖先上的局部缩放组（右侧停靠栏等）；没有则返回 -1 表示沿用全局缩放。
static func _inherit_scale_group(n: Node) -> float:
	var p: Node = n.get_parent()
	while p != null:
		if p.has_meta("_ui_scale_group"):
			return float(p.get_meta("_ui_scale_group"))
		p = p.get_parent()
	return -1.0


# ---------------------------------------------------------------------------
# 字体包（设置 → 后台与界面 → 字体包）：AI 面板 / 画板 / 配乐（含自绘卷帘、波形条、电平表）共用同一字体。
# 预设走系统字体（SystemFont，按优先级回退）；也支持加载项目内或磁盘上的 ttf / otf / ttc / woff 字体文件。
# ---------------------------------------------------------------------------
const FONT_PACKS := [
	["default", "内置默认（无衬线）"],
	["sans", "系统黑体（思源黑体 / 苹方 / 雅黑）"],
	["serif", "系统宋体（思源宋体 / 宋体）"],
	["kai", "系统楷体（霞鹜文楷 / 楷体）"],
	["mono", "系统等宽（等宽 / 像素感）"],
	["custom", "自定义字体包（ttf / otf / ttc / woff）"]
]
const FONT_PACK_FAMILIES := {
	"sans": ["Noto Sans CJK SC", "Source Han Sans SC", "PingFang SC", "Microsoft YaHei", "WenQuanYi Micro Hei", "Droid Sans Fallback", "sans-serif"],
	"serif": ["Noto Serif CJK SC", "Source Han Serif SC", "Songti SC", "STSong", "SimSun", "serif"],
	"kai": ["LXGW WenKai", "LXGW WenKai Screen", "Kaiti SC", "STKaiti", "KaiTi", "AR PL UKai CN", "serif"],
	"mono": ["Noto Sans Mono CJK SC", "Sarasa Mono SC", "JetBrains Mono", "Cascadia Mono", "Consolas", "DejaVu Sans Mono", "monospace"]
}

static var font_pack: String = "default"
static var font_file: String = ""
static var last_font_error: String = ""
static var _font: Font = null
static var _font_theme: Theme = null


static func font_pack_label(pack: String) -> String:
	for it in FONT_PACKS:
		if str(it[0]) == pack:
			return str(it[1])
	return "内置默认（无衬线）"


static func font_file_abs(p: String) -> String:
	var raw := p.strip_edges()
	if raw == "":
		return ""
	if raw.begins_with("res://") or raw.begins_with("user://"):
		return ProjectSettings.globalize_path(raw)
	return raw


static func font_file_exists(p: String) -> bool:
	var abs_p: String = font_file_abs(p)
	return abs_p != "" and FileAccess.file_exists(abs_p)


static func _load_font_file(p: String) -> Font:
	var abs_p: String = font_file_abs(p)
	if abs_p == "" or not FileAccess.file_exists(abs_p):
		return null
	var ff := FontFile.new()
	var err: int = ff.load_dynamic_font(abs_p)
	if err != OK:
		return null
	return ff


## 应用字体包。失败时不改动当前已生效的字体，只写 last_font_error 说明原因。
static func set_font_pack(pack: String, file_path: String = "") -> bool:
	var p: String = pack if pack != "" else "default"
	if not FONT_PACK_FAMILIES.has(p) and p != "default" and p != "custom":
		p = "default"
	var cleaned: String = file_path.strip_edges()
	last_font_error = ""
	var new_font: Font = null
	match p:
		"default":
			pass
		"custom":
			if cleaned == "":
				last_font_error = "还没有选择字体文件"
				return false
			new_font = _load_font_file(cleaned)
			if new_font == null:
				last_font_error = "无法加载字体文件（需为 ttf / otf / ttc / woff）：%s" % cleaned
				return false
		_:
			var sf := SystemFont.new()
			sf.font_names = PackedStringArray(FONT_PACK_FAMILIES[p])
			new_font = sf
	font_pack = p
	font_file = cleaned
	_font = new_font
	_font_theme = null
	return true


## 插件退出时清理静态字体/主题缓存，避免退出时资源仍被静态变量持有。
static func cleanup_static() -> void:
	_font = null
	_font_theme = null


## 当前生效字体（内置默认时为 null，控件走引擎默认字体）。
static func current_font() -> Font:
	return _font


## 共享主题资源：字体 + 滚动条 + 弹窗/Tooltip/菜单。挂到插件根控件后整棵子树都使用同一套视觉。
static func font_theme_resource() -> Theme:
	if _font_theme == null:
		var t := Theme.new()
		if _font != null:
			t.default_font = _font
		var empty := style(Color(0, 0, 0, 0), 4, Color(0, 0, 0, 0), 0, Vector4(0, 0, 0, 0))
		var grab := style(CARD3, 4, Color(0, 0, 0, 0), 0, Vector4(0, 0, 0, 0))
		var grab_hot := style(Color("#3A536E"), 4, Color(0, 0, 0, 0), 0, Vector4(0, 0, 0, 0))
		for bar in ["VScrollBar", "HScrollBar"]:
			for st in ["scroll", "scroll_focus"]:
				t.set_stylebox(st, bar, empty)
			t.set_stylebox("grabber", bar, grab)
			t.set_stylebox("grabber_highlight", bar, grab_hot)
			t.set_stylebox("grabber_pressed", bar, grab_hot)
		t.set_stylebox("panel", "TooltipPanel", style(CARD3, 8, BORDER, 1, Vector4(10, 6, 10, 6)))
		t.set_color("font_color", "TooltipLabel", TEXT)
		t.set_font_size("font_size", "TooltipLabel", 12)
		t.set_stylebox("panel", "PopupMenu", style(CARD, 10, BORDER, 1, Vector4(6, 6, 6, 6)))
		t.set_stylebox("hover", "PopupMenu", style(ACCENT_BG, 6, ACCENT_BORDER, 1, Vector4(8, 4, 8, 4)))
		t.set_stylebox("focus", "PopupMenu", style(Color(0, 0, 0, 0), 6, ACCENT, 1, Vector4(0, 0, 0, 0)))
		t.set_color("font_color", "PopupMenu", TEXT2)
		t.set_color("font_hover_color", "PopupMenu", ACCENT)
		t.set_color("font_disabled_color", "PopupMenu", FAINT)
		t.set_color("font_accelerator_color", "PopupMenu", MUTED)
		t.set_font_size("font_size", "PopupMenu", 13)
		t.set_stylebox("panel", "PopupPanel", style(CARD, 10, BORDER, 1, Vector4(4, 4, 4, 4)))
		_font_theme = t
	return _font_theme


## 把字体主题挂到控件树根部（子树继承），并让所有自绘控件重绘一次。
static func refresh_font(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	if root is Control:
		(root as Control).theme = font_theme_resource()
	_redraw_all(root)


static func _redraw_all(n: Node) -> void:
	if n is CanvasItem:
		(n as CanvasItem).queue_redraw()
	for ch in n.get_children():
		_redraw_all(ch)


## 自绘控件取字体：字体包生效时用打包字体，否则用控件默认字体。
static func draw_font(ctrl: Control) -> Font:
	if _font != null:
		return _font
	return ctrl.get_theme_default_font()


static func icon_tex(_alias: String) -> Texture2D:
	return null


## 已停用图标映射：所有按钮/徽章只用文字，兼容旧调用但不再解析图标别名。
static func auto_icon(_text: String) -> String:
	return ""


static func resolve_icon(_text: String, _icon_alias: String = "") -> String:
	return ""


static func _apply_button_icon(_b: Button, _alias: String, _size_px: int, _color: Color) -> void:
	pass


static func set_button_icon(_b: Button, _alias: String, _color: Color = Color.TRANSPARENT, _size_px: int = 16) -> void:
	pass


static func style(bg: Color, radius: int = 10, border_color: Color = Color(0, 0, 0, 0), border_width: int = 0, margins: Vector4 = Vector4(14, 10, 14, 10)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.border_color = border_color
	sb.border_width_left = border_width
	sb.border_width_right = border_width
	sb.border_width_top = border_width
	sb.border_width_bottom = border_width
	sb.content_margin_left = margins.x
	sb.content_margin_top = margins.y
	sb.content_margin_right = margins.z
	sb.content_margin_bottom = margins.w
	sb.anti_aliasing = true
	return sb


static func panel(bg: Color = CARD, radius: int = 12, border_color: Color = BORDER, border_width: int = 1, margins: Vector4 = Vector4(14, 12, 14, 12)) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := style(bg, radius, border_color, border_width, margins)
	sb.shadow_color = Color(0, 0, 0, 0.22)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 2)
	p.add_theme_stylebox_override("panel", sb)
	return p


static func label(text: String, size: int = FONT_BASE, color: Color = TEXT, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


static func title(text: String, size: int = FONT_MD) -> Label:
	return label(text, size, TEXT)


static func muted(text: String, size: int = FONT_SM) -> Label:
	return label(text, size, MUTED, true)


static func button(text: String, kind: String = "secondary", small: bool = false, icon_alias: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# 触屏优先：所有按钮命中高度 ≥40px（普通 44px，配合触屏 130% 缩放约 48px）。
	var h := 40 if small else 44
	b.custom_minimum_size = Vector2(0, h)
	var fs := 12 if small else 13
	b.add_theme_font_size_override("font_size", fs)
	var m := Vector4(12, 5, 12, 5) if small else Vector4(15, 7, 15, 7)
	var bg_n := CARD2
	var bg_h := CARD3
	var bg_p := CARD
	var fg := TEXT
	var bd := BORDER
	var bw := 1
	var radius := 9
	var icon_size := 15
	match kind:
		"primary":
			bg_n = ACCENT
			bg_h = Color("#73C2EE")
			bg_p = Color("#2F8DC7")
			fg = ON_ACCENT
			bd = ACCENT
			bw = 0
		"ghost":
			bg_n = Color(0, 0, 0, 0)
			bg_h = CARD2
			bg_p = CARD3
			fg = TEXT2
			bd = Color(0, 0, 0, 0)
			bw = 0
		"danger":
			bg_n = DANGER_BG
			bg_h = Color("#3B1B20")
			bg_p = Color("#4A2228")
			fg = DANGER
			bd = DANGER_BORDER
		"chip":
			bg_n = CARD
			bg_h = CARD2
			bg_p = CARD3
			fg = TEXT2
			bd = BORDER_SOFT
			m = Vector4(9, 4, 9, 4)
			b.custom_minimum_size = Vector2(0, 34)
			b.add_theme_font_size_override("font_size", 11)
			radius = 12
			icon_size = 12
		"tab":
			bg_n = Color(0, 0, 0, 0)
			bg_h = CARD2
			bg_p = CARD3
			fg = MUTED
			bd = Color(0, 0, 0, 0)
			bw = 0
			b.custom_minimum_size = Vector2(0, 40)
			b.add_theme_font_size_override("font_size", 12)
			m = Vector4(4, 4, 4, 4)
			radius = 8
			icon_size = 12
	if small:
		icon_size = 14
	b.add_theme_stylebox_override("normal", style(bg_n, radius, bd, bw, m))
	b.add_theme_stylebox_override("hover", style(bg_h, radius, bd, bw, m))
	b.add_theme_stylebox_override("pressed", style(bg_p, radius, bd, bw, m))
	b.add_theme_stylebox_override("disabled", style(bg_n, radius, BORDER_SOFT, bw, m))
	b.add_theme_stylebox_override("focus", style(Color(0, 0, 0, 0), radius, Color(0, 0, 0, 0), 0, m))
	for cname in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(cname, fg)
	b.add_theme_color_override("font_disabled_color", FAINT)
	var alias := resolve_icon(text, icon_alias)
	if alias != "":
		_apply_button_icon(b, alias, icon_size, fg)
	return b


static func set_button_kind(b: Button, kind: String, small: bool = false) -> void:
	# 仅用于强调按钮（active tab / 主操作）重新套用样式
	var active_style := style(CARD2, 9, BORDER, 1, Vector4(14, 6, 14, 6) if not small else Vector4(10, 4, 10, 4))
	var hover := style(CARD3, 9, BORDER, 1, Vector4(14, 6, 14, 6) if not small else Vector4(10, 4, 10, 4))
	b.add_theme_stylebox_override("normal", active_style)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", TEXT)
	b.add_theme_color_override("font_pressed_color", TEXT)
	for cn in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(cn, TEXT)


static func set_tab_inactive(b: Button) -> void:
	var empty := style(Color(0, 0, 0, 0), 8, Color(0, 0, 0, 0), 0, Vector4(6, 4, 6, 4))
	b.add_theme_stylebox_override("normal", empty)
	b.add_theme_stylebox_override("hover", style(CARD2, 8, Color(0, 0, 0, 0), 0, Vector4(6, 4, 6, 4)))
	b.add_theme_stylebox_override("pressed", style(CARD3, 8, Color(0, 0, 0, 0), 0, Vector4(6, 4, 6, 4)))
	for cname in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(cname, MUTED)
	for cn in ["icon_normal_color", "icon_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(cn, MUTED)
	b.add_theme_color_override("icon_hover_color", TEXT)


static func set_tab_active(b: Button) -> void:
	var active := style(CARD2, 8, ACCENT_BORDER, 1, Vector4(4, 4, 4, 4))
	active.border_width_bottom = 2
	active.border_color = ACCENT
	var hover := style(CARD3, 8, ACCENT_BORDER, 1, Vector4(4, 4, 4, 4))
	hover.border_width_bottom = 2
	hover.border_color = ACCENT
	b.add_theme_stylebox_override("normal", active)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	for cname in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(cname, ACCENT)
	for cn in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(cn, ACCENT)


static func line_edit(placeholder: String = "", secret: bool = false) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.secret = secret
	e.custom_minimum_size = Vector2(0, 42)
	e.add_theme_font_size_override("font_size", 14)
	e.add_theme_color_override("font_color", TEXT)
	e.add_theme_color_override("font_placeholder_color", FAINT)
	e.add_theme_color_override("caret_color", ACCENT)
	e.add_theme_color_override("selection_color", Color(0.31, 0.66, 0.88, 0.32))
	e.add_theme_stylebox_override("normal", style(CARD, 9, BORDER, 1, Vector4(11, 7, 11, 7)))
	e.add_theme_stylebox_override("focus", style(CARD, 9, ACCENT_BORDER, 1, Vector4(11, 7, 11, 7)))
	e.add_theme_stylebox_override("read_only", style(CARD, 9, BORDER_SOFT, 1, Vector4(11, 7, 11, 7)))
	hook_virtual_keyboard(e)
	return e


static func text_edit(placeholder: String = "") -> TextEdit:
	var e := TextEdit.new()
	e.placeholder_text = placeholder
	e.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	e.add_theme_font_size_override("font_size", 14)
	e.add_theme_color_override("font_color", TEXT)
	e.add_theme_color_override("font_placeholder_color", FAINT)
	e.add_theme_color_override("caret_color", ACCENT)
	e.add_theme_color_override("selection_color", Color(0.31, 0.66, 0.88, 0.32))
	e.add_theme_stylebox_override("normal", style(CARD, 10, BORDER, 1, Vector4(12, 10, 12, 10)))
	e.add_theme_stylebox_override("focus", style(CARD, 10, ACCENT_BORDER, 1, Vector4(12, 10, 12, 10)))
	e.add_theme_stylebox_override("read_only", style(Color("#0C0D0F"), 10, BORDER_SOFT, 1, Vector4(12, 10, 12, 10)))
	hook_virtual_keyboard(e)
	return e


static func option_button() -> OptionButton:
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	o.fit_to_longest_item = false
	o.clip_text = true
	o.custom_minimum_size = Vector2(0, 42)
	o.add_theme_font_size_override("font_size", 14)
	o.add_theme_color_override("font_color", TEXT)
	o.add_theme_color_override("font_hover_color", TEXT)
	o.add_theme_color_override("font_pressed_color", TEXT)
	o.add_theme_color_override("font_focus_color", TEXT)
	o.add_theme_stylebox_override("normal", style(CARD, 9, BORDER, 1, Vector4(12, 6, 12, 6)))
	o.add_theme_stylebox_override("hover", style(CARD2, 9, BORDER, 1, Vector4(12, 6, 12, 6)))
	o.add_theme_stylebox_override("pressed", style(CARD3, 9, BORDER, 1, Vector4(12, 6, 12, 6)))
	o.add_theme_stylebox_override("focus", style(CARD, 9, BORDER, 1, Vector4(12, 6, 12, 6)))
	return o


static func spin_box(min_v: float, max_v: float, step: float = 1.0, value: float = 0.0) -> SpinBox:
	var sp := SpinBox.new()
	sp.min_value = min_v
	sp.max_value = max_v
	sp.step = step
	sp.value = value
	sp.custom_minimum_size = Vector2(104, 42)
	sp.add_theme_font_size_override("font_size", 14)
	sp.add_theme_color_override("font_color", TEXT)
	sp.get_line_edit().add_theme_color_override("font_color", TEXT)
	sp.get_line_edit().add_theme_stylebox_override("normal", style(CARD, 9, BORDER, 1, Vector4(10, 6, 10, 6)))
	sp.get_line_edit().add_theme_stylebox_override("focus", style(CARD, 9, ACCENT_BORDER, 1, Vector4(10, 6, 10, 6)))
	return sp


static func check_box(text: String, pressed: bool = false) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	# 复选框文字不可换行：允许在窄面板里省略显示，完整文案放提示，否则长文案会把停靠面板撑出屏幕。
	c.clip_text = true
	if text.length() > 12:
		c.tooltip_text = text
	c.button_pressed = pressed
	c.focus_mode = Control.FOCUS_NONE
	c.add_theme_font_size_override("font_size", 14)
	c.add_theme_color_override("font_color", TEXT2)
	c.add_theme_color_override("font_hover_color", TEXT)
	c.add_theme_color_override("font_pressed_color", TEXT)
	c.add_theme_color_override("font_focus_color", TEXT2)
	c.custom_minimum_size = Vector2(0, 42)
	return c


static func hline(color: Color = BORDER_SOFT) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(0, 1)
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return r


static func vspace(h: int = 10) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


static func hbox(sep: int = 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func vbox(sep: int = 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func flow(h_sep: int = 8, v_sep: int = 8) -> HFlowContainer:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", h_sep)
	f.add_theme_constant_override("v_separation", v_sep)
	return f


static func chip(text: String, fg: Color = TEXT2, bg: Color = CARD, border: Color = BORDER, _icon_alias: String = "") -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", style(bg, 9, border, 1, Vector4(10, 5, 10, 5)))
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	var l := label(text, 12, fg)
	l.name = "ChipLabel"
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	return p


static func set_chip(p: PanelContainer, text: String, fg: Color = TEXT2, bg: Color = CARD, border: Color = BORDER) -> void:
	if not is_instance_valid(p):
		return
	var l = p.find_child("ChipLabel", true, false)
	if l != null:
		l.text = text
		l.add_theme_color_override("font_color", fg)
	p.add_theme_stylebox_override("panel", style(bg, 9, border, 1, Vector4(10, 5, 10, 5)))


static func rich_text(text: String, size: int = 14, color: Color = TEXT) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = false
	r.fit_content = true
	r.scroll_active = false
	r.selection_enabled = true
	r.context_menu_enabled = true
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_font_size_override("bold_font_size", size)
	r.add_theme_font_size_override("italics_font_size", size)
	r.add_theme_color_override("default_color", color)
	r.text = text
	return r


## 让标签可换行/可收缩，避免长标题把停靠面板撑出屏幕。
static func soft_label(l: Label, wrap: bool = true, clip: bool = false) -> Label:
	if l == null:
		return l
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if clip:
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


static func clip_label(l: Label) -> Label:
	return soft_label(l, false, true)


static func section_header(text: String, desc: String = "") -> VBoxContainer:
	var v := vbox(3)
	v.add_child(label(text, 16, TEXT))
	if desc != "":
		v.add_child(label(desc, 12, MUTED, true))
	return v


static func clear_children(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()

# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
extends RefCounted
## 跨模块胶水约定：各独立插件目录之间只通过这里的约定对接。
## 各插件目录可以单独修改；彼此只通过共享运行时 App（app.gd）与下列约定通信：
##   1. 共享运行时：app.gd 的 AppScript.shared() 单例（配置 / 项目数据目录 / 配乐 / 3D / 工具链引擎）
##   2. 跨插件信号（app.gd）：
##        open_tool(kind, payload)      请求打开某个主屏幕（"lab" / "image" / "music"）
##        ui_request(action, payload)   插件间通知（music_changed 等）
##        ui_scale_changed / ui_font_changed  界面缩放 / 字体包变更
##   3. 工程内数据目录：res://.tablet_forge/（配置、配乐工程、画板、关卡、音效与场景数据）

const MAIN_SCREENS := {
	"lab": "开发",
	"image": "画板",
	"music": "配乐"
}


## 请求打开某个主屏幕（实际通过共享 App 的 open_tool 信号，由对应插件响应）。
static func request_open_tool(app, kind: String, payload: Dictionary = {}) -> void:
	if app == null:
		return
	app.open_tool.emit(kind, payload)


## 请求把主屏幕切到指定名称；该插件未启用时返回 false，不报错。
static func focus_main_screen(kind: String) -> bool:
	var screen := str(MAIN_SCREENS.get(kind, ""))
	if screen == "" or not EditorInterface.has_method("set_main_screen_editor"):
		return false
	EditorInterface.set_main_screen_editor(screen)
	return true

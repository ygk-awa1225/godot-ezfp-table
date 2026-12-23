# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
@tool
extends EditorPlugin
## 像素工坊共享内核（基础插件）：只提供共享代码，不注册任何界面或主屏幕。
## 目录分工：
##   core/  运行时总装、权限、沙箱、模型、MCP、工具、配乐引擎、虚拟命令、工具类
##   ui/    共享 UI 组件（ui_kit.gd）
##   界面统一纯文字视觉，不使用任何图标图集资源
##   glue.gd 跨模块胶水约定：记录独立模块之间通过共享 App 信号的接线约定
##   六个功能模块（AI 助手 / 开发 / 画板 / 配乐 / 3D / 工具链）与 FPMakers 总控都通过 res://addons/tablet_forge_core/ 引用公共库。

const Glue = preload("res://addons/tablet_forge_core/glue.gd")
const AppScript = preload("res://addons/tablet_forge_core/core/app.gd")

var _app = null


func _enter_tree() -> void:
	# 共享内核负责持有运行时单例：进入时创建/登记，全部插件退出后由最后一个释放。
	_app = AppScript.shared()
	if _app != null:
		AppScript.retain(self)


func _exit_tree() -> void:
	_app = null
	AppScript.release(self)

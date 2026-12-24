# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件为独立原创实现，不依赖任何第三方代码或音频素材。
# =============================================================================
@tool
extends EditorPlugin
## 像素工坊共享内核（基础插件）：只提供共享代码，不注册任何界面或主屏幕。
## 所有数据（配置 / 开发页 / AI 会话与快照 / 画板 / 配乐 / 3D 白盒 / 音效 / 关卡 / 场景）统一保存在工程目录 res://.tablet_forge/。
## 目录分工：
##   core/  运行时总装、配置、安全与沙箱、记忆与会话、模型代理、MCP、工具、配乐引擎、3D 白盒、音效库、关卡、命名空间、像素/纸艺场景、内置 Skills
##   ui/    共享 UI 组件（ui_kit.gd）
##   界面统一纯文字视觉，不使用任何图标图集资源
##   glue.gd 跨模块胶水约定：记录独立模块之间通过共享 App 信号的接线约定
##   AI 助手与五个顶栏工具模块（像素开发 / 像素画板 / 像素配乐 / 像素 3D 白盒 / 像素工具链）都通过 res://addons/tablet_forge_core/ 引用公共库。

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

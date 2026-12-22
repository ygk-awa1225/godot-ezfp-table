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
##   icons/ 白色图标图集（atlas_icons_white.png / atlas_icons.json / icon_atlas.gd）
##   glue.gd 胶水层：记录并集中五个插件之间的接线约定
## AI 助手、开发、画板、配乐四个插件都通过 res://addons/tablet_forge_core/ 引用它。

const Glue = preload("res://addons/tablet_forge_core/glue.gd")


func _enter_tree() -> void:
	# 仅确保共享内核可解析（glue 引用会带入 core 依赖）。本插件不注册任何界面。
	if Glue == null:
		pass


func _exit_tree() -> void:
	pass

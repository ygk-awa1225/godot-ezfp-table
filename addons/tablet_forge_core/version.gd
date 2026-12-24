# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件由 tools/version.py 生成，请勿手工修改；版本号唯一来源 = 仓库根目录 VERSION 文件。
# =============================================================================
extends RefCounted
## 像素工坊统一版本信息：共享内核、AI 助手与五个顶栏插件共用同一个版本号。

const VERSION := "0.0.2.202612242148"
const NAME := "Pixel Forge"
const DISPLAY_NAME := "像素工坊"


## 形如 "v1.2.0"
static func text() -> String:
	return "v" + VERSION


## 形如 "版本 1.2.0"
static func label() -> String:
	return "版本 " + VERSION

# 像素工坊 Pixel Forge

[![Godot 4.7.x](https://img.shields.io/badge/Godot-4.7.x-478cbf?logo=godotengine)](https://godotengine.org/)
[![AI 生成](https://img.shields.io/badge/AI-生成-blueviolet?logo=sparkles)](https://github.com/ygk-awa1225/godot-ezfp-table)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-平板%20%2F%20桌面-orange)](#安装)

面向**平板端像素游戏开发**的 Godot 编辑器插件套件：把「和 AI 对话」与「真正动手改项目」接在一起——开发页用参考图标注理清流程，画板画像素，配乐做芯片音乐，AI 面板直接改文件、改场景、改设置，全部走同一套权限网关与可恢复沙箱。

纯 GDScript，无第三方依赖，实测基线 **Godot 4.7.2-stable**，MIT 协议。

## 功能

| 能力 | 说明 |
|---|---|
| 🤖 AI 助手 | 右侧停靠面板 + 全屏专注浮层；对话区可内嵌可编辑画布 / 卷帘，改文件走严格权限审批与沙箱回滚 |
| 🛠 开发页 | 空白画布 + 就地弹出的底部工具栏（箭头 / 创建条目 / 想法 / 参考图）；拖点连线，想法记事本随写随存，导出 `dev_plan.md` |
| 🎨 画板 | 多图层、动画帧、洋葱皮、双轴镜像、选区变换、渐变、精灵表导出 |
| 🎵 配乐 | 类 FL 编排（Main 把「调」当 clip 拖入）、按秒对齐的时间轴、波形与卷帘共用时间窗、21 种旋律音色 + 16 件鼓、双声道、WAV/MIDI 导入导出 |
| ⚙️ 设置 | 模型与计费、权限与高危、AI 功能开关、虚拟命令集、MCP、资源导入、界面大小与字体包、后台常亮 |

整套拆成 **1 个共享内核 + 4 个功能插件**，彼此以胶水层（共享 `App` 单例 + 信号）相连，改哪个只动哪个目录：

| 插件目录 | 名称 | 负责 |
|---|---|---|
| `tablet_forge_core/` | 像素工坊核心（基础插件） | 运行时总装、权限、沙箱、模型代理、MCP、工具、配乐引擎、虚拟命令、UIKit、白色图标图集、`glue.gd` 胶水约定 |
| `tablet_forge/` | 像素工坊 Pixel Forge | AI 助手停靠面板 + 全屏浮层 + 设置/记忆/沙箱页 + 快速画板 |
| `tablet_forge_lab/` | 像素开发 | 顶栏「开发」主屏幕：空白画布 + 弹出工具栏 + 想法记事本 |
| `tablet_forge_art/` | 像素画板 | 顶栏「画板」主屏幕 + 像素画布组件 |
| `tablet_forge_music/` | 像素配乐 | 顶栏「配乐」主屏幕：编排 / 卷帘 / 波形 / 音色 |

## 图标资源

内置白色线条图标图集（8×8 / 64 枚，透明底，约 2KB），位于 `addons/tablet_forge_core/icons/`，含 `atlas_icons_white.png`、`atlas_icons.json`（名称/分类/格坐标）与 `icon_atlas.gd` 读取器，UI 可按名称或分类取 `AtlasTexture` 切片。

## 安装

1. 把 `addons/` 下的五个目录复制到你的项目 `res://addons/`：
   `tablet_forge_core/`、`tablet_forge/`、`tablet_forge_lab/`、`tablet_forge_art/`、`tablet_forge_music/`。
2. 编辑器菜单 **项目设置 → 插件**，**先启用「像素工坊核心」**，再启用「像素工坊 Pixel Forge」「像素开发」「像素画板」「像素配乐」。
3. 右侧检查器同区出现「AI 助手」停靠页，顶栏出现「开发 / 画板 / 配乐」三个主屏幕。

> 交付 zip 解压即规范目录结构；设计稿见 [`design/design-v2.html`](design/design-v2.html)。

## 目录结构

```
addons/
├── tablet_forge_core/        # 基础插件：共享内核（core/ + ui_kit + icons + glue.gd）
│   ├── core/                 #   运行时总装 / 权限 / 沙箱 / 模型 / MCP / 工具 / 配乐引擎 / 虚拟命令
│   ├── ui/ui_kit.gd          #   共享 UI 组件（样式 / 字体 / 缩放 / 虚拟键盘兜底）
│   ├── icons/                #   白色图标图集（64 枚 8×8）
│   └── glue.gd               #   胶水层：五插件之间的接线约定
├── tablet_forge/             # AI 助手（plugin.gd + ui/ 主面板 / 对话 / 设置 / 记忆 / 沙箱 / 快速画板）
├── tablet_forge_lab/         # 开发页（lab_view / lab_flow / lab_canvas）
├── tablet_forge_art/         # 画板（ui/board_view + pixel_canvas + whiteboard）
├── tablet_forge_music/       # 配乐（ui/music_view + piano_roll + arrange_view + waveform_view + wave_preview + stereo_meter）
design/                       # 设计稿网页
```

**拆分与胶水**：四个功能插件只依赖 `tablet_forge_core`，彼此通过共享 `App`（`AppScript.shared()`）单例与信号通信——`open_tool`（请求打开某个主屏幕）、`ui_request`（`ai_artifact` / `music_changed` / `art_to_ai`）、`ui_scale_changed` / `ui_font_changed`。AI 面板内嵌预览引用的 `PixelCanvas` / `PianoRoll` 分别来自 `tablet_forge_art/ui/` 与 `tablet_forge_music/ui/`，路径集中在 `tablet_forge_core/glue.gd`。改单个插件时只需动它自己的目录。

> 交付 zip 与仓库均不含截图，保持最小体积；README 不放图片。

## 协议

[MIT](LICENSE) —— 可自由使用、修改、分发。

## 欢迎指出问题！

有 bug、体验问题或想法，直接开 [Issue](https://github.com/ygk-awa1225/godot-ezfp-table/issues)。

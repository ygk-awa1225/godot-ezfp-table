# 像素工坊 Pixel Forge

[![Godot 4.7.x](https://img.shields.io/badge/Godot-4.7.x-478cbf?logo=godotengine)](https://godotengine.org/)
[![Version](https://img.shields.io/badge/version-0.0.2.202612251944-blue.svg)](CHANGELOG.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-平板%20%2F%20桌面-orange)](#安装)
[![AI Training: Allowed](https://img.shields.io/badge/AI%20Training-Allowed-brightgreen.svg)](#ai-训练与界面规范)

面向**平板端完整游戏开发**的 Godot 编辑器插件套件，由 **1 个共享内核库 + AI 助手 + 5 个顶栏工具插件**（共 7 个目录）组成。把 `addons/` 下需要的目录复制进任意 Godot 4.7 工程并在项目设置里启用即可使用：开发页定项目内容与设计规格，画板 / 配乐 / 3D 白盒 / 音效库 / 关卡 / 像素与纸艺场景把项目做到底，AI 助手作为可选的右侧面板在需要时协助读写项目、跑工具与检查素材。全部工具数据写入工程内 `res://.tablet_forge/`，随工程提交、迁移与协作。

纯 GDScript，无第三方依赖，实测基线 **Godot 4.7.2-stable**，MIT 协议。

## 功能

| 能力 | 说明 |
|---|---|
| AI 助手 | 右侧停靠面板 + 全屏专注浮层（在检查器同区显示为「AI 助手」页签）；对话区可内嵌可编辑画布 / 卷帘，改文件走严格权限审批与沙箱回滚；支持上下文裁剪 / 摘要、费用上限、按需增量快照 |
| 内置 AI Skills | 仅供 AI 按需读取的生成类专家技能：**pixelcore**（像素画/场景生成）、**papercraft**（纸艺立体书生成）、**atlas**（精灵/背景/动画/图块/UI 图标/角色一致性/3D/PBR/抠图等素材生成）；系统提示只给目录，AI 用 `skill_list / skill_read / skill_search` 按需分段读全文 |
| 开发页（默认主页面） | 顶栏「开发」：首标签「项目」维护项目主要内容与 14 项设计规格（AI 每轮按它工作），工作台画布拆节点、记想法 + 参考图标注；「AI」标签为开发助手对话与 AI 标注/整理流程；「统计」汇总步骤 / 标注 / 守则进度与过程计数 |
| 画板 | 像素画工作室 + 整图编辑：**左侧紧凑工具轨（竖排窄色板 + 3 列绘制工具）+ 右侧紧凑常驻栏**（调色板预设 / 编辑 / 笔刷与画布 / 选区与变换 / 视图 / 图层 / 动画 / 文件；平板端不设主副颜色，控件高度紧凑）；滑块配触屏步进按钮，改变画布尺寸**保留已画内容且可撤销**；顶栏「保存到项目」按导出倍率输出 PNG、多帧同时输出精灵表，「发送给 AI」先确认再发起请求；真像素层、混合模式、帧时间轴、洋葱皮、镜像对称、选区变换、渐变与精灵表导出 |
| 配乐 | 触控轨道编辑器：`Main 主旋律` 与「旋律 1..N」是统一高度、统一步数的轨道行，按住拖入编排、长按打开卷帘；卷帘覆盖完整 MIDI 0–127 音域（细化的 16 宽纵向音域滑块 + 16 高横向时间滑块，把高度让给卷帘），**卷帘与编排支持双指捏合缩放与平移**；调式锁定、每轨包络、自由步 A/B 循环、21 种旋律音色 + 16 件鼓、双声道、WAV/MIDI 导入导出 |
| 3D 白盒 | 顶栏「3D 白盒」（与 Godot 原生「3D」区分，右侧体块列表 + 属性栏、左侧大视口）：点选/拖动/旋转/缩放体块（box / sphere / cylinder / capsule / plane / prism），**单指旋转、双指捏合缩放与平移**；导出带 `StaticBody3D` / `CollisionShape3D` / `Camera3D` / `DirectionalLight3D` 的可运行 `.tscn` |
| 工具链 | 顶栏「工具」：**音效**（导入/试听/调参，`sfx.<id>` 引用）、**关卡**（瓦片 + 实体快速关卡编辑器，导出带 `StaticBody2D` / `CollisionPolygon2D` / `Camera2D` 的 `.tscn` 与 `.json`）、**命名空间**（生成 `pf_namespace.gd` / `pf_audio.gd`，自动导出不覆盖手改脚本，手动导出才覆盖）、**像素场景**（pixelcore 风格声明式渲染 + 自检 + PNG/精灵表）、**纸艺场景**（papercraft 风格折纸立体书场景 + 自检 + PNG/精灵表）；场景渲染在后台线程执行，不卡编辑器 |
| 素材质检 | 按 atlas 规范：`asset_inspect`（透明/包围盒/留白/色板/无缝平铺/2 的幂）、`asset_greenscreen`（绿幕抠图去溢色）、`asset_slice_sheet`（均匀网格精灵表切片） |
| AI 设置 | 模型与计费、上下文/预算、默认注入句子、全部插件（实时开关各独立插件 + 界面大小 / 字体包 / 自定义字体文件 / 屏幕常亮 / 切后台保存 / 默认进入开发页 / 触屏自动全屏）、权限与高危（AI 权限「完全 / 默认 / 无」+ 按插件开放 AI 修改）、AI 功能开关、虚拟命令、MCP 配置与文档、资源导入、关于 |

## AI 训练与界面规范

> **可用于 AI 训练**：本仓库的代码、界面截图、[禁止删去标注图](docs/UI_GUARDRAILS.md)与 [结构化标注 `ui_guardrails.json`](docs/ui_guardrails.json) **明确授权用于 AI 训练、界面修改规范与自动校验**（MIT 协议，保留版权声明即可）。

为避免后续 AI 误删核心入口，仓库提供四张实跑截图标注（`docs/ui-guardrails/`）与机器可读规范 `docs/ui_guardrails.json`：红框 +「禁止删去」标记的控件与区块，后续修改界面时**一律不得删去、隐藏或整体搬移**，只允许调整对齐、间距、紧凑度与尺寸。详细规则见 [docs/UI_GUARDRAILS.md](docs/UI_GUARDRAILS.md)。

配套一键验证与截图预设见 [docs/PRESET_SCRIPTS.md](docs/PRESET_SCRIPTS.md)：`tools/pf all`（语法 + 运行时探针 + 四视图截图 + 审计）、`tools/pf ai`（本地 mock 实跑 AI 全链路检查）、`tools/pf shot`、`tools/pf dump --match=...`、`tools/pf guardrails`、`tools/pf diff --before=...`、`tools/pf pack`。

## 插件组成

| 插件目录 | 名称 | 负责 |
|---|---|---|
| `tablet_forge_core/` | 像素工坊核心（共享内核库） | 公共运行时 `App`、项目配置、权限网关、沙箱、记忆/会话、模型代理、MCP、内置工具、虚拟命令、配乐引擎、UIKit、内置 Skills 与全部数据/渲染模块（`pixel_scene` / `paper_scene` / `asset_toolkit` / `sfx_library` / `level_store` / `namespace_registry` / `blockout3d` / `skills_library`）、`glue.gd` 跨模块约定。不注册主屏幕 |
| `tablet_forge/` | AI 助手 | 右侧停靠 AI 面板 + 全屏浮层 + AI 设置/记忆/沙箱页 + 快速画板（无顶栏主屏幕） |
| `tablet_forge_lab/` | 像素开发 | 顶栏「开发」主屏幕：项目内容 / 工作台画布 / AI / 统计 |
| `tablet_forge_art/` | 像素画板 | 顶栏「画板」主屏幕：右侧常驻栏目 + 保存到项目 / 发送给 AI + 整图编辑 |
| `tablet_forge_music/` | 像素配乐 | 顶栏「配乐」主屏幕：触控轨道编辑器 + 完整音域卷帘 + 属性抽屉 |
| `tablet_forge_3d/` | 像素 3D 白盒 | 顶栏「3D 白盒」主屏幕：体块编辑、单指旋转 / 双指缩放、导出带碰撞相机灯光的场景 |
| `tablet_forge_tools/` | 像素工具链 | 顶栏「工具」主屏幕：音效 / 关卡 / 命名空间 / 像素场景 / 纸艺场景 |

每个功能插件都是独立 `EditorPlugin`，互不直接引用；它们只共享 `tablet_forge_core` 的公共库，并通过 `App`（`AppScript.shared()`）单例与信号通信：`open_tool`（打开主屏幕）、`ui_request`（`ai_artifact` / `ai_settings` / `art_to_ai` 等）、`focus_panel_requested`、`files_changed`、`ui_scale_changed`、`ui_font_changed`。

## 内置 Skills 与文档

- 内置技能原文位于 `addons/tablet_forge_core/skills/`：`pixelcore/`（含 16 篇 references）、`papercraft/`（含 17 篇 references）、`atlas/`（10 个生成类子 skill）。技能只给 AI 用，不提供人工浏览页。
- 系统提示只注入技能目录与使用规则；AI 需要时调用 `skill_read`（支持 `offset` 分页与 `part="references/xxx.md"` 读参考文件）或 `skill_search` 搜关键词。
- 自定义技能：把 `<技能名>/SKILL.md`（带 `name` / `description` frontmatter）放到项目内 `res://.tablet_forge/skills/`，会自动出现在技能目录里。
- MCP 工具使用文档见 [docs/MCP_TOOLS.md](docs/MCP_TOOLS.md)（也可在 AI 面板 设置 → MCP 配置 里展开、复制）。

## 安装

1. 把 `addons/` 下的七个目录复制到你的项目 `res://addons/`：
   `tablet_forge_core/`、`tablet_forge/`、`tablet_forge_lab/`、`tablet_forge_art/`、`tablet_forge_music/`、`tablet_forge_3d/`、`tablet_forge_tools/`。
2. 编辑器菜单 **项目设置 → 插件**，勾选启用 **「像素工坊核心」**；需要 AI 助手就同时启用「像素工坊 Pixel Forge」，需要哪些顶栏工具就启用对应的 开发 / 画板 / 配乐 / 3D 白盒 / 工具链 插件（也可以只启用其中几个）。
3. 顶栏出现「开发 / 画板 / 配乐 / 3D / 工具」主屏幕并默认进入「开发 → 项目」；右侧检查器同区出现「AI 助手」页签（启用 AI 插件时）。
4. 之后也可以在 AI 助手 设置 →「全部插件」里集中查看 / 实时开关各个独立插件与统一界面设置；插件开关会写回 `project.godot`。不再有单独的 FPMakers 总控插件。

## 数据目录（随工程保存）

工具数据都写在工程目录 `res://.tablet_forge/`，可用编辑器或文本工具查看、修改、版本管理：

```
res://.tablet_forge/
├── config.json          # 界面缩放 / 字体、后台与启动项、项目设计规格（design）、范围守则（board.notes）
├── lab.json             # 开发页工作台画布：节点、连线、想法、标注、AI 对话等
├── music_project.json   # 配乐曲目 / 轨道 / 音符 / 混音 / 效果
├── blockout3d.json      # 3D 白盒体块
├── sfx.json             # 音效库登记（音频文件本体在 res://audio/sfx/）
├── levels.json          # 快速关卡
├── namespaces.json      # 命名空间自定义键
├── pixel_scene.json     # 像素场景
├── paper_scene.json     # 纸艺场景
├── boards/              # 画板保存的工程内画布（PNG / 图像编辑数据）
└── …                    # AI 会话 / 快照 / 记忆 / 审计与其它运行时数据
```

API Key / MCP Token 等凭据单独存在 `user://tablet_ai_forge/secrets.json`（不随项目提交）。

## 目录结构

```
addons/
├── tablet_forge_core/        # 共享内核库（公共代码，不注册主屏幕）
│   ├── core/                 #   app / config / security / sandbox / ledger / memory / session_store /
│   │                         #   providers / mcp / agent / tools / vcmd / skills_library /
│   │                         #   music_studio / blockout3d / sfx_library / level_store /
│   │                         #   namespace_registry / pixel_scene / paper_scene / asset_toolkit / util
│   ├── skills/               #   内置 Agent Skills 原文（pixelcore / papercraft / atlas）
│   ├── ui/ui_kit.gd          #   共享 UI 组件（纯文字样式 / 字体 / 缩放 / 虚拟键盘兜底）
│   ├── glue.gd               #   跨模块约定
│   └── version.gd            #   由 tools/version.py 生成
├── tablet_forge/             # 独立插件：AI 助手（ui/ 主面板 / 对话 / 设置 / 记忆 / 沙箱 / 快速画板）
├── tablet_forge_lab/         # 独立插件：开发页（lab_view / lab_flow / lab_canvas）
├── tablet_forge_art/         # 独立插件：画板（ui/board_view + pixel_canvas + whiteboard）
├── tablet_forge_music/       # 独立插件：配乐（ui/music_view + piano_roll + arrange_view + 包络 / 波形 / 电平）
├── tablet_forge_3d/          # 独立插件：3D 白盒（ui/blockout_view）
├── tablet_forge_tools/       # 独立插件：工具链（ui/tools_view + sfx_view + level_view + namespace_view + pixel_view + paper_view）
docs/                         # MCP_TOOLS.md
```

> 交付 zip 与仓库均不含截图，保持最小体积；README 不放图片。

## 版本号与发版

- **唯一事实源**：仓库根目录 [`VERSION`](VERSION)。正式版为语义化版本 `X.Y.Z`，测试版在末尾加 12 位时间戳 `X.Y.Z.YYYYMMDDHHMM`，对外显示统一加 `v` 前缀；当前版本见 `VERSION`。共享内核、AI 助手与五个顶栏插件共用同一个版本号，运行时代码统一从 `addons/tablet_forge_core/version.gd` 读取。
- **自动同步**：`tools/version.py` 负责写全部 `addons/*/plugin.cfg` 的 `version`、生成 `version.gd`、更新 README 版本徽章与 `CHANGELOG.md`，这些派生位置不要手改。

```bash
python3 tools/version.py show            # 查看当前版本
python3 tools/version.py check           # 校验全部派生位置与 VERSION 一致（不一致退出码 1）
python3 tools/version.py sync            # 按 VERSION 重新同步派生文件
python3 tools/version.py bump test       # 生成测试版 0.0.2.<当前时间 YYYYMMDDHHMM>
python3 tools/version.py bump test --base 0.0.3 --time 202612232124  # 指定基础版本与时间戳
python3 tools/version.py bump patch      # 正式版升级（也支持 minor / major / 1.3.0）
python3 tools/version.py bump minor --notes "- 新增 xxx" --notes "- 修复 yyy"
```

- **发版流程**：`bump` → 补全 `CHANGELOG.md` → 提交 `release: vX.Y.Z...` → 附注标签 `vX.Y.Z...` → `git push origin main --tags` → GitHub Release 上传由 `addons/`、`docs/`、`README.md`、`LICENSE`、`CHANGELOG.md`、`VERSION`、`tools/` 打包的 zip；测试版 Release 勾选 pre-release（预发布）。历史记录见 [`CHANGELOG.md`](CHANGELOG.md)。

## 协议

[MIT](LICENSE) —— 可自由使用、修改、分发。内置 Skills 原文来自 [xikhar/pixelcore](https://github.com/xikhar/pixelcore)、[xikhar/papercraft](https://github.com/xikhar/papercraft)、[xikhar/atlas](https://github.com/xikhar/atlas)，均为 MIT 许可（详见 `addons/tablet_forge_core/skills/NOTICE.md`）。

## 欢迎指出问题！

有 bug、体验问题或想法，直接开 [Issue](https://github.com/ygk-awa1225/godot-ezfp-table/issues)。

# 像素工坊 Pixel Forge

[![Godot 4.7.x](https://img.shields.io/badge/Godot-4.7.x-478cbf?logo=godotengine)](https://godotengine.org/)
[![Version](https://img.shields.io/badge/version-0.2.0.2612271727-blue.svg)](CHANGELOG.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-平板%20%2F%20桌面-orange)](#安装)
[![AI Training: Allowed](https://img.shields.io/badge/AI%20Training-Allowed-brightgreen.svg)](#ai-训练与界面规范)

面向**平板端完整游戏开发**的 Godot 编辑器插件套件，由 **1 个共享内核库 + AI 助手 + 4 个顶栏工具插件**（共 6 个目录）组成。把 `addons/` 下需要的目录复制进任意 Godot 4.7 工程并在项目设置里启用即可使用：开发页定项目内容与设计规格，画板 / 配乐 / 3D 白盒把项目做到底，AI 助手作为可选的右侧面板在需要时协助读写项目、跑工具与检查素材。全部工具数据写入工程内 `res://.tablet_forge/`，随工程提交、迁移与协作。

纯 GDScript，无第三方依赖，实测基线 **Godot 4.7.2-stable**，MIT 协议。

## 功能

| 能力 | 说明 |
|---|---|
| AI 助手 | 右侧停靠面板 + 全屏专注浮层（在检查器同区显示为「AI 助手」页签）；对话区可内嵌可编辑画布 / 卷帘，改文件走严格权限审批与沙箱回滚；支持上下文裁剪 / 摘要、费用上限、按需增量快照 |
| 内置 AI Skills | 仅供 AI 按需读取的生成类专家技能：**pixelcore**（像素画/场景生成）、**papercraft**（纸艺立体书生成）、**atlas**（精灵/背景/动画/图块/UI 图标/角色一致性/3D/PBR/抠图等素材生成）；系统提示只给目录，AI 用 `skill_list / skill_read / skill_search` 按需分段读全文 |
| 开发页（默认主页面） | 顶栏「开发」：首标签「项目」维护项目主要内容与 14 项设计规格（AI 每轮按它工作），工作台画布拆节点、记想法 + 参考图标注；**点节点即在被点节点的旁边就地弹出操作条**（连线 / 新建下游 / 拖动 / 删除 / 完成 / 收起），不再要求回上边栏找工具；**单指按住节点直接拖动**（不用先切「箭头」工具）；**长按节点 = 就地弹删除确认**（按住时节点右下角会长出进度环做反馈），**长按空白 = 在手指位置新建条目并立刻可以打字**；「AI」标签为开发助手对话与 AI 标注/整理流程；「统计」汇总步骤 / 标注 / 守则进度与过程计数 |
| 画板 | **只有一页像素画**：左栏**只有插件自绘图标**（24 格矢量 → 超采样光栅化，55 枚，随界面缩放重画，不用文字、不引外部图标集），**没有可滑动的工具栏**：11 个工具单列 + 底部固定的撤销 / 重做 / 像素网格 / 形状填充 / 左右镜像 / 上下镜像图标；右侧常驻栏顶部是**色卡 —— 横向铺开**（按右侧栏宽度自动反算列数，每排最多 12 色，不按 2 列堆叠），并且**色卡单独比界面默认再小 0.3**（`PAL_SCALE_MINUS`，1.5 → 色卡 1.2），下面依次是 预设 · ＋色/－色/重置 · 笔刷大小 · 图层 · 图集 · 画布尺寸 · 路径；**导出只有一个入口**（顶栏「导出」点击只要求指定路径；多块自动拼版图集；`Ctrl/Cmd+S` 存当前路径），**路径默认为空、不预置文件名**；「选区与变换」不常驻侧栏，只在有选区时以画布下方一条图标出现；网格 / 填充 / 镜像 / 导出倍率 / 图集排版 / 导出路径共存在 `config.json` 的 `art` 段，**设置 → 画板** 可集中改，与画板图标同一份状态；真像素层、混合模式、选区变换、渐变、发送给 AI 前先确认 |
| 配乐 | 触控轨道编辑器：`Main 主旋律` 与「旋律 1..N」是统一高度、统一步数的轨道行，按住拖入编排、长按打开卷帘；卷帘覆盖完整 MIDI 0–127 音域（细化的 16 宽纵向音域滑块 + 16 高横向时间滑块，把高度让给卷帘），**卷帘与编排支持双指捏合缩放与平移**；调式锁定、每轨包络、自由步 A/B 循环、21 种旋律音色 + 16 件鼓、双声道、WAV/MIDI 导入导出 |
| 3D 白盒 | 顶栏「3D 白盒」（与 Godot 原生「3D」区分，右侧体块列表 + 属性栏、左侧大视口）：点选/拖动/旋转/缩放体块（box / sphere / cylinder / capsule / plane / prism），**单指旋转、双指捏合缩放与平移**；导出带 `StaticBody3D` / `CollisionShape3D` / `Camera3D` / `DirectionalLight3D` 的可运行 `.tscn` |
| 素材质检 | 按 atlas 规范：`asset_inspect`（透明/包围盒/留白/色板/无缝平铺/2 的幂）、`asset_greenscreen`（绿幕抠图去溢色）、`asset_slice_sheet`（均匀网格精灵表切片） |
| 界面缩放 | 所有 UI 默认整体放大 1.5 倍（`UIKit.SCALE_BASE`；画板色卡单独再小 0.3 = 1.2 倍，字号 / 控件宽高 / 间距 / 圆角内边距 / 描边 / 锚点浮层全量变换）；设置 → 全部插件 → 界面大小 只做 80%–200% 的相对微调，档位标签直接显示最终生效百分比（默认档 = 150%，自动档桌面 150% / 触屏 195%） |
| 安装更新 | 设置 → 安装更新：填仓库地址（GitHub / Gitee 仓库页链接或 `owner/repo`，可选分支）→「检查更新」读仓库 `VERSION` 对比 →「安装更新」自动把仓库 `addons/` 覆盖安装到当前工程；覆盖前备份到 `user://tablet_forge/update_backup/`、任一步失败整批回滚、完成后提示重新载入；只走 HTTPRequest + raw 文件 + trees 接口，不依赖 git 与解压，平板端同样可用 |
| 性能守卫 | 面向**无显卡 / 无声卡**设备：`EditorBridge` 每秒用帧时 EMA 自动判定掉帧（<50fps 进入 `perf_low`，>65fps 解除），装饰与重活随之降级——开发页点阵纸面改为一格纹理平铺（1 次绘制代替上千个 `draw_rect`）、节点样式盒按「缩放 + 状态」缓存复用、画板逐像素网格改为两张平铺纹理（2 次绘制代替 ~190 条线）、缩略图与呼吸动画跳过、画布状态落盘去抖（0.7s / 性能模式 2.2s 合并一次），`_process` 只在待判定长按时开启；探测不到音频输出时播放与实时音频预览渲染直接跳过并提示，编辑与导出不受影响；可在 **设置 → 全部插件 → 性能模式** 强制开启（`config.background.perf_low`） |
| AI 设置 | 模型与计费（**支持三家协议：OpenAI 兼容 / Anthropic Messages / Google Gemini**，12 个服务商模板一键填地址与协议）、画板（导出路径 / 倍率 / 图集排版 / 网格与镜像开关）、上下文/预算、系统注入句子、全部插件（实时开关各独立插件 + 界面大小 / 字体包 / 自定义字体文件 / 屏幕常亮 / 切后台保存 / 默认进入开发页 / 触屏自动全屏）、权限与高危（AI 权限「完全 / 默认 / 无」+ 按插件开放 AI 修改）、AI 功能开关、虚拟命令、MCP 配置与文档、资源导入、关于、**安装更新（从仓库检查版本并覆盖安装 addons/）** |

## AI 训练与界面规范

> **可用于 AI 训练**：本仓库的代码、界面截图、[禁止删去标注图](docs/UI_GUARDRAILS.md)与 [结构化标注 `ui_guardrails.json`](docs/ui_guardrails.json) **明确授权用于 AI 训练、界面修改规范与自动校验**（MIT 协议，保留版权声明即可）。

为避免后续 AI 误删核心入口，仓库提供三张实跑截图标注（`docs/ui-guardrails/`）与机器可读规范 `docs/ui_guardrails.json`：红框 +「禁止删去」标记的控件与区块，后续修改界面时**一律不得删去、隐藏或整体搬移**，只允许调整对齐、间距、紧凑度与尺寸。详细规则见 [docs/UI_GUARDRAILS.md](docs/UI_GUARDRAILS.md)。

配套一键验证与截图预设见 [docs/PRESET_SCRIPTS.md](docs/PRESET_SCRIPTS.md)：`tools/pf all`（语法 + 运行时探针 + 三视图截图 + 审计）、`tools/pf ai`（本地 mock 实跑 AI 全链路检查）、`tools/pf shot`、`tools/pf dump --match=...`、`tools/pf guardrails`、`tools/pf diff --before=...`、`tools/pf pack`。

## 插件组成

| 插件目录 | 名称 | 负责 |
|---|---|---|
| `tablet_forge_core/` | 像素工坊核心（共享内核库） | 公共运行时 `App`、项目配置、权限网关、沙箱、记忆/会话、模型代理、MCP、内置工具、虚拟命令、配乐引擎、UIKit、内置 Skills 与全部数据/渲染模块（`pixel_scene` / `paper_scene` / `asset_toolkit` / `sfx_library` / `level_store` / `namespace_registry` / `blockout3d` / `skills_library`）、`glue.gd` 跨模块约定。不注册主屏幕 |
| `tablet_forge/` | AI 助手 | 右侧停靠 AI 面板 + 全屏浮层 + AI 设置/记忆/沙箱页 + 快速画板（无顶栏主屏幕） |
| `tablet_forge_lab/` | 像素开发 | 顶栏「开发」主屏幕：项目内容 / 工作台画布 / AI / 统计 |
| `tablet_forge_art/` | 像素画板 | 顶栏「画板」主屏幕：左侧一栏色卡与工具 + 右侧常驻栏目 + 单一导出口 + 发送给 AI |
| `tablet_forge_music/` | 像素配乐 | 顶栏「配乐」主屏幕：触控轨道编辑器 + 完整音域卷帘 + 属性抽屉 |
| `tablet_forge_3d/` | 像素 3D 白盒 | 顶栏「3D 白盒」主屏幕：体块编辑、单指旋转 / 双指缩放、导出带碰撞相机灯光的场景 |

每个功能插件都是独立 `EditorPlugin`，互不直接引用；它们只共享 `tablet_forge_core` 的公共库，并通过 `App`（`AppScript.shared()`）单例与信号通信：`open_tool`（打开主屏幕）、`ui_request`（`ai_artifact` / `ai_settings` / `art_to_ai` 等）、`focus_panel_requested`、`files_changed`、`ui_scale_changed`、`ui_font_changed`。

## 内置 Skills 与文档

- 内置技能原文位于 `addons/tablet_forge_core/skills/`：`pixelcore/`（含 16 篇 references）、`papercraft/`（含 17 篇 references）、`atlas/`（10 个生成类子 skill）。技能只给 AI 用，不提供人工浏览页。
- 系统提示只注入技能目录与使用规则；AI 需要时调用 `skill_read`（支持 `offset` 分页与 `part="references/xxx.md"` 读参考文件）或 `skill_search` 搜关键词。
- 自定义技能：把 `<技能名>/SKILL.md`（带 `name` / `description` frontmatter）放到项目内 `res://.tablet_forge/skills/`，会自动出现在技能目录里。
- MCP 工具使用文档见 [docs/MCP_TOOLS.md](docs/MCP_TOOLS.md)（也可在 AI 面板 设置 → MCP 配置 里展开、复制）。

## 安装

1. 把 `addons/` 下的六个目录复制到你的项目 `res://addons/`：
   `tablet_forge_core/`、`tablet_forge/`、`tablet_forge_lab/`、`tablet_forge_art/`、`tablet_forge_music/`、`tablet_forge_3d/`。
2. 编辑器菜单 **项目设置 → 插件**，勾选启用 **「像素工坊核心」**；需要 AI 助手就同时启用「像素工坊 Pixel Forge」，需要哪些顶栏工具就启用对应的 开发 / 画板 / 配乐 / 3D 白盒 插件（也可以只启用其中几个）。
3. 顶栏出现「开发 / 画板 / 配乐 / 3D」主屏幕并默认进入「开发 → 项目」；右侧检查器同区出现「AI 助手」页签（启用 AI 插件时）。
4. 之后也可以在 AI 助手 设置 →「全部插件」里集中查看 / 实时开关各个独立插件与统一界面设置；插件开关会写回 `project.godot`。不再有单独的 FPMakers 总控插件。

### 更新已装的像素工坊

在 AI 助手 **设置 → 安装更新** 填写仓库地址（例如 `你的账号/godot-ezfp-table` 或完整仓库页链接），点「检查更新」对比版本，再点「安装更新」自动从仓库拉取 `addons/` 覆盖安装到当前工程。
覆盖前会自动备份被替换的文件，中途失败则整批回滚；装完点「重新载入工程」（或手动 项目 → 重新载入当前工程）生效。
安卓 / 鸿蒙端需要工程目录可写（自编译模板 + 外置存储授权），写不进去时界面会直接报错而不会静默失败。

## 数据目录（随工程保存）

工具数据都写在工程目录 `res://.tablet_forge/`，可用编辑器或文本工具查看、修改、版本管理：

```
res://.tablet_forge/
├── config.json          # 界面缩放 / 字体、后台与启动项、画板状态（art）、仓库地址（update）、项目设计规格（design）、范围守则（board.notes）
├── update_log.json      # 安装更新的历史（来源版本 → 目标版本、文件数、备份目录），最多保留 20 条
├── lab.json             # 开发页工作台画布：节点、连线、想法、标注、AI 对话等
├── music_project.json   # 配乐曲目 / 轨道 / 音符 / 混音 / 效果
├── blockout3d.json      # 3D 白盒体块
├── sfx.json             # 音效库登记（音频文件本体在 res://audio/sfx/）
├── levels.json          # 快速关卡
├── namespaces.json      # 命名空间自定义键
├── pixel_scene.json     # 像素场景
├── paper_scene.json     # 纸艺场景
├── boards/              # 画板落盘的 PNG 与像素画布状态（pixel_canvas.json）
└── …                    # AI 会话 / 快照 / 记忆 / 审计与其它运行时数据
```

API Key / MCP Token 等凭据单独存在 `user://tablet_ai_forge/secrets.json`（不随项目提交）。

## 目录结构

```
addons/
├── tablet_forge_core/        # 共享内核库（公共代码，不注册主屏幕）
│   ├── core/                 #   app / config / security / sandbox / ledger / memory / session_store /
│   │                         #   providers / mcp / agent / tools / vcmd / skills_library / updater（安装更新）/
│   │                         #   music_studio / blockout3d / sfx_library / level_store /
│   │                         #   namespace_registry / pixel_scene / paper_scene / asset_toolkit / util
│   ├── skills/               #   内置 Agent Skills 原文（pixelcore / papercraft / atlas）
│   ├── ui/ui_kit.gd          #   共享 UI 组件（纯文字样式 / 字体 / 缩放 / 虚拟键盘兜底）
│   ├── glue.gd               #   跨模块约定
│   └── version.gd            #   由 tools/version.py 生成
├── tablet_forge/             # 独立插件：AI 助手（ui/ 主面板 / 对话 / 设置 / 记忆 / 沙箱 / 快速画板）
├── tablet_forge_lab/         # 独立插件：开发页（lab_view / lab_flow / lab_canvas）
├── tablet_forge_art/         # 独立插件：画板（ui/board_view + pixel_canvas）
├── tablet_forge_music/       # 独立插件：配乐（ui/music_view + piano_roll + arrange_view + 包络 / 波形 / 电平）
├── tablet_forge_3d/          # 独立插件：3D 白盒（ui/blockout_view）
docs/                         # MCP_TOOLS.md
```

> 交付 zip 与仓库均不含截图，保持最小体积；README 不放图片。

## 版本号与发版

格式（详见 [`docs/VERSIONING.md`](docs/VERSIONING.md)）：

```
v大版本.恶性修复.小更新.时间        例：v0.1.0.2612271621
```

- **大版本**：不兼容改动（数据格式 / 目录结构 / 插件拆分），进位后两段归零。
- **恶性修复 / 中等改动**：崩溃、导入报错、界面整块消失、丢数据、严重掉帧的修复，以及主屏幕交互重写级别的中等改动，进位后小更新归零。
- **小更新**：文案、间距、图标、开关、日志、回归脚本等小改动。
- **时间**：10 位 `YYMMDDHHMM`（本地时间）。带时间段 = 测试版，GitHub Release 勾 pre-release；对外显示统一加 `v`。

- **唯一事实源**：仓库根目录 [`VERSION`](VERSION)。共享内核、AI 助手与四个顶栏插件共用同一个版本号，运行时代码统一从 `addons/tablet_forge_core/version.gd` 读取，禁止在界面或文档里手写版本字符串。

```bash
python3 tools/version.py show                                  # 当前版本
python3 tools/version.py check                                 # 校验 VERSION / plugin.cfg / version.gd / README / CHANGELOG 一致
python3 tools/version.py bump                                  # 默认：小更新 +1 + 当前时间
python3 tools/version.py bump hot --notes "- 修复导入后报错"    # 恶性修复 / 中等改动 +1，小更新归零
python3 tools/version.py bump major --notes "- 目录结构调整"     # 大版本 +1，后两段归零
python3 tools/version.py bump hot --time 2612271621            # 固定时间戳（补记录 / 复现）
python3 tools/version.py bump major --confirm-formal           # 正式版（去掉时间段，需 v1.0.0 以上）
```

## 协议

[MIT](LICENSE) —— 可自由使用、修改、分发。内置 Skills 原文来自 [xikhar/pixelcore](https://github.com/xikhar/pixelcore)、[xikhar/papercraft](https://github.com/xikhar/papercraft)、[xikhar/atlas](https://github.com/xikhar/atlas)，均为 MIT 许可（详见 `addons/tablet_forge_core/skills/NOTICE.md`）。

## 欢迎指出问题！

有 bug、体验问题或想法，直接开 [Issue](https://github.com/ygk-awa1225/godot-ezfp-table/issues)。

# 像素工坊 Pixel Forge

[![Godot 4.7.x](https://img.shields.io/badge/Godot-4.7.x-478cbf?logo=godotengine)](https://godotengine.org/)
[![Version](https://img.shields.io/badge/version-0.0.2.202612232220-blue.svg)](CHANGELOG.md)
[![AI 生成](https://img.shields.io/badge/AI-生成-blueviolet?logo=sparkles)](https://github.com/ygk-awa1225/godot-ezfp-table)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-平板%20%2F%20桌面-orange)](#安装)

面向**平板端完整游戏开发**的 Godot 编辑器插件套件：以「开发」页为主页面定项目内容与设计规格，AI 助手为辅助，用内置的专家 Skills（pixelcore / papercraft / atlas）按需读取方法论，再用画板、配乐、3D 白盒、音效库、快速关卡、像素/纸艺场景、素材质检工具把项目做到底——全部走同一套权限网关与可恢复沙箱。

纯 GDScript，无第三方依赖，实测基线 **Godot 4.7.2-stable**，MIT 协议。

## 功能

| 能力 | 说明 |
|---|---|
| 🤖 AI 助手 | 右侧停靠面板 + 全屏专注浮层（130% 缩放下按面板宽度自适应不裁切）；对话区可内嵌可编辑画布 / 卷帘，改文件走严格权限审批与沙箱回滚 |
| 🧠 内置 AI Skills | 仅供 AI 按需读取的生成类专家技能（不面向人工阅读）：**pixelcore**（像素画/场景生成）、**papercraft**（纸艺立体书生成）、**atlas**（精灵/背景/动画/图块/UI 图标/角色一致性/3D/PBR/抠图等素材生成）；系统提示只给目录，AI 用 `skill_list / skill_read / skill_search` 按需分段读全文 |
| 🛠 开发页（主页面） | 默认打开的主屏幕：首标签「项目」维护项目主要内容与 14 项设计规格（AI 每轮按它工作），另有画布拆节点、AI 约定、项目统计 |
| 🎨 画板 | **编辑区最大化**：顶栏按钮点击弹出抽屉（工具 / 颜色 / 图层 / 帧），不设常驻侧栏与下边栏；像素大小改为拖动条；单指绘制、长按取色、双指捏合缩放与平移；真像素层、混合模式、帧时间轴、洋葱皮、镜像对称、调色板预设、选区变换、渐变与精灵表导出 |
| 🎵 配乐 | **触控轨道编辑器**（无小节机制）：`Main 主旋律` 与「乐段 1..N 旋律」是统一高度、统一时长的轨道行，按住拖入编排、长按打开卷帘；长度按步自由设置 16–2048 步，卷帘覆盖完整 MIDI 0–127 音域（可视窗 + 音域拖动条）；左侧轨栏可横向折叠，属性抽屉自底部向上展开（音色 / 轨道 / 包络 / 调式 / 混音 / 效果 / 循环 / 导出），不设右侧栏；调式锁定、每轨包络宏、自由步 A/B 循环、21 种旋律音色 + 16 件鼓、双声道、WAV/MIDI 导入导出 |
| 🧊 3D 白盒 | 顶栏「3D」：点选/拖动/旋转/缩放体块（box / sphere / cylinder / capsule / plane / prism），导出可继续细化的 `.tscn` |
| 🧰 工具链 | 顶栏「工具」：**音效**（导入/试听/调参，`sfx.<id>` 引用）、**关卡**（瓦片 + 实体快速关卡编辑器，导出 `.tscn/.json`）、**命名空间**（生成 `pf_namespace.gd` / `pf_audio.gd`）、**像素场景**（pixelcore 风格声明式渲染 + 自检 + PNG/精灵表）、**纸艺场景**（papercraft 风格折纸立体书场景 + 自检 + PNG/精灵表） |
| 🔍 素材质检 | 按 atlas 规范：`asset_inspect`（透明/包围盒/留白/色板/无缝平铺/2 的幂）、`asset_greenscreen`（绿幕抠图去溢色）、`asset_slice_sheet`（均匀网格精灵表切片） |
| ⚙️ 设置 | **FPMakers 总控**统一管理六个独立模块的实时开关与共用设置（界面大小 / 字体包 / 屏幕常亮 / 切后台保存 / 默认主页 / 触屏自动全屏）；AI 设置保留模型与计费、权限与高危、默认注入句子、AI 功能开关、虚拟命令集、MCP 配置与文档、资源导入 |

整套拆成 **1 个总控粘合插件 + 1 个共享内核库 + 6 个独立功能插件**（共 8 个目录）：每个功能都是可单独启停的 EditorPlugin，`fpmakers` 统一登记模块、实时开关并集中共用设置：

| 插件目录 | 名称 | 负责 |
|---|---|---|
| `fpmakers/` | FPMakers 总控 | **统一粘合层**：模块注册表、实时开关（`EditorInterface.set_plugin_enabled`，写回 `project.godot`）、统一设置与主屏幕跳转；首次启用自动打开内核与全部已安装模块 |
| `tablet_forge_core/` | 像素工坊核心（共享内核库） | 公共运行时 App、权限、沙箱、模型代理、MCP、工具、配乐引擎、虚拟命令、UIKit、内置 Skills 与全部数据/渲染模块（`pixel_scene` / `paper_scene` / `asset_toolkit` / `sfx_library` / `level_store` / `namespace_registry` / `blockout3d` / `skills_library`）、`glue.gd` 跨模块约定 |
| `tablet_forge/` | AI 助手 | 右侧停靠 AI 面板 + 全屏浮层 + AI 设置/记忆/沙箱页 + 快速画板（无顶栏主屏幕） |
| `tablet_forge_lab/` | 像素开发 | 顶栏「开发」主屏幕（默认主页面）：项目内容 / 画布 / AI / 统计 |
| `tablet_forge_art/` | 像素画板 | 顶栏「画板」主屏幕：编辑区最大化 + 点击弹出抽屉 |
| `tablet_forge_music/` | 像素配乐 | 顶栏「配乐」主屏幕：触控轨道编辑器 + 完整音域卷帘 + 底部属性抽屉 |
| `tablet_forge_3d/` | 像素 3D 白盒 | 顶栏「3D」主屏幕：体块编辑、拖拽旋转、导出场景 |
| `tablet_forge_tools/` | 像素工具链 | 顶栏「工具」主屏幕：音效 / 关卡 / 命名空间 / 像素场景 / 纸艺场景 |

## 内置 Skills 与文档

- 内置技能原文位于 `addons/tablet_forge_core/skills/`：`pixelcore/`（含 16 篇 references）、`papercraft/`（含 17 篇 references）、`atlas/`（10 个生成类子 skill）。技能只给 AI 用，不提供人工浏览页。
- 系统提示只注入技能目录与使用规则；AI 需要时调用 `skill_read`（支持 `offset` 分页与 `part="references/xxx.md"` 读参考文件）或 `skill_search` 搜关键词。
- 自定义技能：把 `<技能名>/SKILL.md`（带 `name` / `description` frontmatter）放到项目内 `res://.tablet_forge/skills/`，会自动出现在技能目录里。
- MCP 工具使用文档见 [docs/MCP_TOOLS.md](docs/MCP_TOOLS.md)（也可在 设置 → MCP 配置 里展开、复制）。

## FPMakers 总控（胶水插件）

`addons/fpmakers/` 是整个套件唯一需要手动启用的插件：

- **首次启用自动开通**：检测到没有任何功能模块开启时，自动启用共享内核 `tablet_forge_core` 与全部已安装模块，之后只改 `project.godot` 的 `[editor_plugins]`，无需手动逐个勾选。
- **实时开关**：左侧「FPMakers」停靠面板（或 **项目 → 工具 → FPMakers 总控**）列出六个独立模块（AI 助手 / 开发 / 画板 / 配乐 / 3D 白盒 / 工具链）与运行状态；点按钮即调用编辑器插件开关，立即装卸且写回 `project.godot`，关闭任一模块不影响其它模块；支持「全部开启 / 全部停用 / 刷新状态」。
- **统一设置**：界面大小（70%–200% 或自动触屏 130%）、字体包与自定义字体文件、保持屏幕常亮、切后台自动保存、打开编辑器默认进入「开发」页、触屏首次进主屏自动全屏——全部写入 `res://.tablet_forge/config.json` 的 `ui.* / background.* / fpmakers.*`，六个模块共用。
- **快捷入口**：一键切到各主屏幕、打开 AI 设置、打开配置目录。
- **纯文字界面**：不使用任何图标图集；触控控件命中区 ≥ 42–44px。

模块之间仍然只通过共享 `App` 单例与信号通信（`open_tool` / `ui_request` / `ui_scale_changed` / `ui_font_changed`）；新增模块时只需在新的独立插件目录里实现 `EditorPlugin`，再到 `fpmakers/hub.gd` 的 `MODULES` 登记一行即可被统一管理。

## 安装

1. 把 `addons/` 下的八个目录复制到你的项目 `res://addons/`：
   `fpmakers/`、`tablet_forge_core/`、`tablet_forge/`、`tablet_forge_lab/`、`tablet_forge_art/`、`tablet_forge_music/`、`tablet_forge_3d/`、`tablet_forge_tools/`。
2. 编辑器菜单 **项目设置 → 插件**，只需启用 **「FPMakers 总控」**：首次启用会自动开启「像素工坊核心」与全部已安装功能模块；也可随时在左侧「FPMakers」停靠面板里单独开关任一模块。
3. 顶栏出现「开发 / 画板 / 配乐 / 3D / 工具」五个主屏幕并默认进入「开发 → 项目」；右侧检查器同区出现「AI 助手」停靠页；左侧出现「FPMakers」总控面板。

## 目录结构

```
addons/
├── fpmakers/                 # FPMakers 总控（总控插件：模块登记 / 实时开关 / 统一设置 / 快捷入口）
│   ├── hub.gd                #   模块注册表与开关、统一设置读写、主屏幕跳转
│   └── hub_panel.gd          #   左侧停靠面板（纯文字、触控 44px）
├── tablet_forge_core/        # 共享内核库（公共代码，不注册主屏幕）
│   ├── core/                 #   运行时总装 / 权限 / 沙箱 / 模型 / MCP / 工具 /
│   │                         #   像素场景 / 纸艺场景 / 素材质检 / 音效库 / 关卡 /
│   │                         #   命名空间 / 3D 白盒 / 虚拟命令 / 配乐引擎 / Skills 库
│   ├── skills/               #   内置 Agent Skills 原文（pixelcore / papercraft / atlas）
│   ├── ui/ui_kit.gd          #   共享 UI 组件（纯文字样式 / 字体 / 缩放 / 虚拟键盘兜底）
│   └── glue.gd               #   跨模块接线约定
├── tablet_forge/             # 独立模块：AI 助手（ui/ 主面板 / 对话 / 设置 / 记忆 / 沙箱 / 快速画板）
├── tablet_forge_lab/         # 独立模块：开发页（lab_view / lab_flow / lab_canvas）
├── tablet_forge_art/         # 独立模块：画板（ui/board_view + pixel_canvas + whiteboard）
├── tablet_forge_music/       # 独立模块：配乐（ui/music_view + piano_roll + arrange_view + env_graph + waveform_view + wave_preview + stereo_meter）
├── tablet_forge_3d/          # 独立模块：3D 白盒（ui/blockout_view）
├── tablet_forge_tools/       # 独立模块：平板端工具链（ui/tools_view + sfx_view + level_view + level_canvas + namespace_view + pixel_view + paper_view）
docs/                         # MCP_TOOLS.md（AI 技能说明在 README，不单独给人工看）
```

**拆分与胶水**：六个功能模块各自是独立 `EditorPlugin`，互不直接引用；它们只共享 `tablet_forge_core` 的公共库，并通过 `App`（`AppScript.shared()`）单例信号通信——`open_tool`（请求打开某个主屏幕）、`ui_request`（`ai_artifact` / `ai_settings` / `open_fpmakers` / `art_to_ai`）、`ui_scale_changed` / `ui_font_changed`。`fpmakers/hub.gd` 是唯一的总控登记表与开关/统一设置入口，`fpmakers/hub_panel.gd` 是统一面板；AI 面板内嵌预览引用的 `PixelCanvas` / `PianoRoll` 路径仍集中在 `tablet_forge_core/glue.gd`。改某个模块只需动它自己的目录，新增/下线模块只改 `fpmakers/hub.gd` 的 `MODULES`。

> 交付 zip 与仓库均不含截图，保持最小体积；README 不放图片。

## 版本号与发版

- **唯一事实源**：仓库根目录 [`VERSION`](VERSION)。正式版为语义化版本 `X.Y.Z`，测试版在末尾加 12 位时间戳 `X.Y.Z.YYYYMMDDHHMM`，对外显示统一加 `v` 前缀（当前测试版 `v0.0.2.202612232124`）。总控、共享内核与六个功能模块共用同一个版本号，运行时代码统一从 `addons/tablet_forge_core/version.gd` 读取（FPMakers 总控面板、AI 设置「关于」页、MCP 握手信息）。
- **自动同步**：`tools/version.py` 负责写 8 个 `addons/*/plugin.cfg` 的 `version`、生成 `version.gd`、更新 README 版本徽章与 `CHANGELOG.md`，这些派生位置不要手改。

```bash
python3 tools/version.py show            # 查看当前版本
python3 tools/version.py check           # 校验全部派生位置与 VERSION 一致（不一致退出码 1）
python3 tools/version.py sync            # 按 VERSION 重新同步派生文件
python3 tools/version.py bump test       # 生成测试版 0.0.2.<当前时间 YYYYMMDDHHMM>
python3 tools/version.py bump test --base 0.0.3 --time 202612232124  # 指定基础版本与时间戳
python3 tools/version.py bump patch      # 正式版升级（也支持 minor / major / 1.3.0）
python3 tools/version.py bump minor --notes "- 新增 xxx" --notes "- 修复 yyy"
```

- **发版流程**：`bump` → 补全 `CHANGELOG.md` → 提交 `release: vX.Y.Z...` → 附注标签 `vX.Y.Z...` → `git push origin main --tags` → GitHub Release 上传由 `addons/`、`docs/`、`README.md`、`LICENSE`、`CHANGELOG.md`、`VERSION` 打包的 zip；测试版 Release 勾选 pre-release（预发布）。历史记录见 [`CHANGELOG.md`](CHANGELOG.md)。

## 协议

[MIT](LICENSE) —— 可自由使用、修改、分发。内置 Skills 原文来自 [xikhar/pixelcore](https://github.com/xikhar/pixelcore)、[xikhar/papercraft](https://github.com/xikhar/papercraft)、[xikhar/atlas](https://github.com/xikhar/atlas)，均为 MIT 许可（详见 `addons/tablet_forge_core/skills/NOTICE.md`）。

## 欢迎指出问题！

有 bug、体验问题或想法，直接开 [Issue](https://github.com/ygk-awa1225/godot-ezfp-table/issues)。

# 像素工坊 Pixel Forge

[![Godot 4.7.x](https://img.shields.io/badge/Godot-4.7.x-478cbf?logo=godotengine)](https://godotengine.org/)
[![Version](https://img.shields.io/badge/version-0.0.2.202612232252-blue.svg)](CHANGELOG.md)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-平板%20%2F%20桌面-orange)](#安装)

面向**平板端完整游戏开发**的 Godot 编辑器插件套件。不是 AI 玩具，也没有总控面板：它由 **1 个共享内核库 + 5 个独立编辑器插件**组成，把 `addons/` 下的目录复制进任意 Godot 4.7 工程、在项目设置里勾选启用，就能直接在顶栏得到「开发 / 画板 / 配乐 / 3D / 工具」五个工作主屏幕。

纯 GDScript，无第三方依赖，数据全部写在工程目录 `res://.tablet_forge/` 随工程提交、迁移与协作，实测基线 **Godot 4.7.2-stable**，MIT 协议。

## 功能

| 插件 | 顶栏 | 说明 |
|---|---|---|
| 像素开发 | 开发（默认主页面） | 「项目」页整理项目主要内容与设计规格（核心循环 / 范围 / 发布标准等，存 `config.design`），在工作台画布上拆节点、加标注、记想法、放参考图；「统计」页汇总步骤 / 标注 / 守则进度与过程计数 |
| 像素画板 | 画板 | 像素画与图像编辑两种子模式；**右侧五个栏目常驻展开**（工具 / 颜色 / 图层 / 动画 / 文件），不用弹窗抽屉也不折叠；真像素层、混合模式、帧时间轴、洋葱皮、镜像对称、调色板、选区变换、渐变与精灵表导出；顶栏「保存到项目」直接把当前画布导出到 `res://` |
| 像素配乐 | 配乐 | 触控轨道编辑器：`Main` 与「旋律 1..N」是统一高度同一步数的轨道行，按步拖入音符，卷帘覆盖完整 MIDI 音域；调式锁定、每轨包络、自由步 A/B 循环、21 种旋律音色 + 16 件鼓、双声道、WAV/MIDI 导入导出；键盘和弦、鼓机、效果与混音 |
| 3D 白盒 | 3D | 点选 / 拖动 / 旋转 / 缩放体块（方块、球、圆柱、胶囊、平面、棱柱），导出可继续细化的 `.tscn` 场景 |
| 工具链 | 工具 | 音效库（导入 / 试听 / 调参，`sfx.<id>` 引用）、快速关卡（瓦片 + 实体，导出 `.tscn` / `.json`）、命名空间（生成 `pf_namespace.gd` / `pf_audio.gd`）、像素场景、纸艺场景（声明式渲染 + 自检 + PNG / 精灵表） |
| 共享内核库 | — | 公共运行时 `App`、配置读写 `ConfigStore`、UIKit（缩放 / 字体 / 纯文字控件）、配乐 / 3D 白盒 / 音效库 / 关卡 / 命名空间 / 像素场景 / 纸艺场景引擎与编辑器桥接 |

## 插件组成

| 插件目录 | 名称 | 负责 |
|---|---|---|
| `tablet_forge_core/` | 像素工坊共享内核库 | 公共运行时 `App`（`AppScript.shared()` 单例）、`ConfigStore`、UIKit、`glue.gd` 跨模块约定，以及配乐 / 3D 白盒 / 音效库 / 关卡 / 命名空间 / 像素场景 / 纸艺场景引擎。不注册主屏幕，其余插件共用 |
| `tablet_forge_lab/` | 像素开发 | 顶栏「开发」主屏幕：项目内容 / 项目规格 / 工作台画布 / 参考图标注 / 统计 |
| `tablet_forge_art/` | 像素画板 | 顶栏「画板」主屏幕：像素画工作室 + 图像编辑工作室 |
| `tablet_forge_music/` | 像素配乐 | 顶栏「配乐」主屏幕：触控轨道 + 卷帘 + 属性面板 |
| `tablet_forge_3d/` | 像素 3D 白盒 | 顶栏「3D」主屏幕：体块编辑与场景导出 |
| `tablet_forge_tools/` | 像素工具链 | 顶栏「工具」主屏幕：音效 / 关卡 / 命名空间 / 像素场景 / 纸艺场景 |

五个顶栏插件各自是独立 `EditorPlugin`，互不直接引用，只通过共享内核的 `App` 单例与信号（`open_tool` / `ui_request` / `ui_scale_changed` / `ui_font_changed` / `files_changed`）通信；可任意只启用其中几个。

## 安装

1. 把 `addons/` 下的六个目录复制到你的工程 `res://addons/`：
   `tablet_forge_core/`、`tablet_forge_lab/`、`tablet_forge_art/`、`tablet_forge_music/`、`tablet_forge_3d/`、`tablet_forge_tools/`。
2. 编辑器菜单 **项目设置 → 插件**，勾选启用 **「像素工坊共享内核库」**（必须）以及你要用的顶栏插件（开发 / 画板 / 配乐 / 3D / 工具）。
3. 顶栏出现「开发 / 画板 / 配乐 / 3D / 工具」五个主屏幕，打开编辑器默认进入「开发 → 项目」。
4. 首次保存后插件数据会写入工程内 `res://.tablet_forge/`；提交工程时一并提交该目录即可。

不需要额外的全局设置面板或开关总控；插件启停直接在 Godot 的项目设置 → 插件里控制。

## 数据目录（随工程保存）

所有数据都在工程目录 `res://.tablet_forge/`，可用编辑器或文本工具直接查看、修改、版本管理：

```
res://.tablet_forge/
├── config.json          # 界面缩放 / 字体、背景行为、项目设计规格（design）、范围守则（board.notes）
├── lab.json             # 开发页工作台画布：节点、连线、想法、标注等
├── music_project.json   # 配乐曲目 / 轨道 / 音符 / 混音 / 效果
├── blockout3d.json      # 3D 白盒体块
├── sfx.json             # 音效库登记（音频文件本体在 res://audio/sfx/）
├── levels.json          # 快速关卡
├── namespaces.json      # 命名空间自定义键
├── pixel_scene.json     # 像素场景
├── paper_scene.json     # 纸艺场景
└── boards/              # 画板保存的工程内画布（PNG / 图像编辑数据）
```

## 目录结构

```
addons/
├── tablet_forge_core/        # 共享内核库（公共代码，不注册主屏幕）
│   ├── plugin.gd
│   ├── core/                 # app / config / editor_bridge / music_studio / blockout3d /
│   │                         # sfx_library / level_store / namespace_registry /
│   │                         # pixel_scene / paper_scene / asset_toolkit / util
│   ├── ui/ui_kit.gd          # 共享 UI 组件（纯文字样式 / 字体 / 缩放 / 虚拟键盘兜底）
│   ├── glue.gd               # 跨模块约定
│   └── version.gd            # 由 tools/version.py 生成
├── tablet_forge_lab/         # 顶栏「开发」（lab_view / lab_flow / lab_canvas）
├── tablet_forge_art/         # 顶栏「画板」（board_view / pixel_canvas / whiteboard / pixel_scene)
├── tablet_forge_music/       # 顶栏「配乐」（music_view / piano_roll / arrange_view / 包络 / 波形）
├── tablet_forge_3d/          # 顶栏「3D」（blockout_view）
└── tablet_forge_tools/       # 顶栏「工具」（tools_view / sfx_view / level_view / namespace_view / pixel_view / paper_view）
```

> 交付 zip 与仓库均不含截图，保持最小体积；README 不放图片。

## 版本号与发版

- **唯一事实源**：仓库根目录 [`VERSION`](VERSION)。正式版为语义化版本 `X.Y.Z`，测试版在末尾加 12 位时间戳 `X.Y.Z.YYYYMMDDHHMM`，对外显示统一加 `v` 前缀；当前版本见 `VERSION`。共享内核与五个功能插件共用同一个版本号，运行时代码统一从 `addons/tablet_forge_core/version.gd` 读取。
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

- **发版流程**：`bump` → 补全 `CHANGELOG.md` → 提交 `release: vX.Y.Z...` → 附注标签 `vX.Y.Z...` → `git push origin main --tags` → GitHub Release 上传由 `addons/`、`README.md`、`LICENSE`、`CHANGELOG.md`、`VERSION` 打包的 zip；测试版 Release 勾选 pre-release（预发布）。历史记录见 [`CHANGELOG.md`](CHANGELOG.md)。

## 协议

[MIT](LICENSE) —— 可自由使用、修改、分发。全部源码为独立原创实现，不含任何第三方代码或外部音频素材。

## 欢迎指出问题！

有 bug、体验问题或想法，直接开 [Issue](https://github.com/ygk-awa1225/godot-ezfp-table/issues)。

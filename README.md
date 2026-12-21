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

四个插件共享同一份配置 / 沙箱 / 会话 / 工程文件，AI 预览可直接写回项目。

## 截图

> 截图以在线链接展示，交付 zip 不含截图，下载体积更小。

<div align="center">
<img src="https://raw.githubusercontent.com/ygk-awa1225/godot-ezfp-table/main/screenshots/00-chat-welcome.png" width="45%" alt="AI 助手">
<img src="https://raw.githubusercontent.com/ygk-awa1225/godot-ezfp-table/main/screenshots/14-board-pixel.png" width="45%" alt="像素画板">
<img src="https://raw.githubusercontent.com/ygk-awa1225/godot-ezfp-table/main/screenshots/16-music-main.png" width="45%" alt="配乐编排">
<img src="https://raw.githubusercontent.com/ygk-awa1225/godot-ezfp-table/main/screenshots/19-settings-vcmds.png" width="45%" alt="虚拟命令设置">
</div>

内置白色图标图集（8×8 / 64 枚线条图标，透明底）：

<div align="center">
<img src="https://raw.githubusercontent.com/ygk-awa1225/godot-ezfp-table/main/screenshots/atlas-icons-white-preview.png" width="70%" alt="白色图标图集">
</div>

更多截图（开发页 / 权限 / MCP / 全屏等）见 [`screenshots/`](https://github.com/ygk-awa1225/godot-ezfp-table/tree/main/screenshots)。

## 安装

1. 把 `addons/` 下的四个目录复制到你的项目 `res://addons/`：
   `tablet_forge/`、`tablet_forge_lab/`、`tablet_forge_art/`、`tablet_forge_music/`。
2. 编辑器菜单 **项目设置 → 插件**，启用「像素工坊 Pixel Forge」「像素开发」「像素画板」「像素配乐」。
3. 右侧检查器同区出现「AI 助手」停靠页，顶栏出现「开发 / 画板 / 配乐」三个主屏幕。

> 交付 zip 解压即规范目录结构；设计稿见 [`design/design-v2.html`](design/design-v2.html)。

## 目录结构

```
addons/
├── tablet_forge/        # AI 助手（停靠面板 + 全屏浮层 + 权限沙箱 + 设置）
├── tablet_forge_lab/    # 开发页（空白画布 + 弹出工具栏 + 想法记事本）
├── tablet_forge_art/    # 像素画板
├── tablet_forge_music/  # 配乐（编排 / 卷帘 / 波形 / 音色）
screenshots/             # 界面截图（仅在 GitHub 仓库，不进交付 zip）
design/                  # 设计稿网页
```

> 交付 zip 不含 screenshots（体积最小）；上方截图通过 GitHub 在线链接展示。

## 协议

[MIT](LICENSE) —— 可自由使用、修改、分发。

## 欢迎指出问题！

有 bug、体验问题或想法，直接开 [Issue](https://github.com/ygk-awa1225/godot-ezfp-table/issues)。

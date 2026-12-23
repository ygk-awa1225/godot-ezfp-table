# 更新日志

本项目版本号分两类，整套插件（总控 + 内核 + 六个功能模块）共用同一个版本号：

- **正式版**：语义化版本 `X.Y.Z`（遵循[语义化版本 2.0.0](https://semver.org/lang/zh-CN/)）；
- **测试版**：`X.Y.Z.<YYYYMMDDHHMM>`，在语义化版本后追加 12 位构建时间，对外显示统一加 `v` 前缀（如 `v0.0.2.202612232124`）。

唯一事实源是仓库根目录的 [`VERSION`](VERSION)；修改与发版请用 `tools/version.py`（`bump test` 自动生成当前时间戳的测试版），它会同步全部 `plugin.cfg`、`version.gd`、README 徽章与本文件。测试版 GitHub Release 一律标记为 pre-release。

## [0.0.2.202612232124] - 2026-12-23（测试版）

> 测试版：用于验证 fpmaker 最新版集成与统一版本号机制，非稳定版本，请勿用于正式发布。

### 新增
- **统一版本号机制**：仓库根 `VERSION` 作为唯一事实源，`tools/version.py` 提供 `show / sync / check / bump` 命令，自动同步 8 个插件的 `plugin.cfg`、内核 `version.gd`、README 徽章与 `CHANGELOG.md`；`check` 可接入提交前校验，`bump` 一键升级并写入更新日志。
- **测试版时间戳版号**：支持 `X.Y.Z.YYYYMMDDHHMM` 格式，`bump test`（可配 `--base` / `--time`）可一键生成如 `0.0.2.202612232124` 的测试版并同步全部文件。
- 运行时统一版本出口 `addons/tablet_forge_core/version.gd`（`VERSION` / `text()` / `label()`），FPMakers 总控面板、AI 设置「关于」页与 MCP 握手信息统一读取它，不再各自手写版本号。
- 新增本 `CHANGELOG.md` 与 `VERSION` 交付说明；README 增加版本徽章与「版本号与发版」章节。

### 变更
- 仓库同步为 fpmaker 最新版：**FPMakers 总控 + 共享内核 + 六个独立功能模块**（AI 助手 / 开发 / 画板 / 配乐 / 3D 白盒 / 工具链，共 8 个插件目录），新增 `tablet_forge_3d` 与 `tablet_forge_tools`（音效库 / 快速关卡 / 命名空间 / 像素场景 / 纸艺场景）。
- 内核新增内置 AI Skills（`pixelcore` / `papercraft` / `atlas`）、素材质检、3D 白盒与工具链数据模块。
- 八个插件的版本号统一为测试版 `0.0.2.202612232124`，移除 `plugin.cfg` 描述中与实际版本对不上的手写版本字样（如 `v1.2.0`、`v3`、`v6`、`v1.1 起`）。
- 全面移除旧版图标图集与截图残留，交付包保持最小体积。

### 修复
- 修复各模块版本号各自为政（1.0.0 / 1.1.0 / 1.2.0 混用）的问题。

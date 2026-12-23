# 内置 AI Skills 来源与许可

本目录内置了开源 Agent Skills 的原文（仅供 AI 通过 skill_read 按需读取，不面向人工阅读；均为 MIT 许可）：

- pixelcore — https://github.com/xikhar/pixelcore （MIT，作者 xikhar）
- papercraft — https://github.com/xikhar/papercraft （MIT，作者 xikhar）
- atlas — https://github.com/xikhar/atlas （MIT，作者 xikhar；仅保留素材生成类子技能：asset-core / sprite-gen / background2d-gen / animation2d-gen / tileset-gen / ui-icon-gen / character-consistency / model3d-gen / pbr-texture-gen / greenscreen）

原文中的 `scripts/`、`assets/`（WebGL/Three.js 引擎）不随本插件分发；在像素工坊中由
`pixel_scene.gd` / `paper_scene.gd` / `asset_toolkit.gd` 与对应 `*_get / *_edit / *_check / *_render`
AI 工具承担“画出来、验达标、导出去”的执行层。技能文档负责方法论、数值与检查清单。

自定义技能：把 `<技能名>/SKILL.md` 放到项目内 `res://.tablet_forge/skills/` 即可被自动发现。

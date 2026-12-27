# 预设快速脚本 · `tools/pf`

把界面修改、验证、截图、标注、对比与打包中反复执行的流程固化为一组预设，统一从一个入口调用，避免每次手写临时脚本。

```bash
tools/pf help
```

## 环境准备

- 需要 Godot **4.7.x** 可执行文件，按以下顺序自动查找：`GODOT_BIN` 环境变量 → `PATH` 中的 `godot` / `godot4` → `~/.local/bin`、`/opt/godot*`。
- Linux 无头环境需 `xvfb-run`（`sudo apt install xvfb`），脚本默认自动套 `xvfb-run`；真实桌面可设 `PF_NO_XVFB=1`。
- 标注图与对比图需要 Pillow：`sudo pip3 install pillow`。
- 预览工程自动在 `/tmp/pf-preset-preview` 生成并软链当前仓库 `addons`，**不污染仓库**；可用 `PF_WORK_DIR` 改位置，`tools/pf clean` 清理。

```bash
GODOT_BIN=/path/to/Godot_v4.7.2-stable_linux.x86_64 tools/pf env
```

## 命令一览

| 命令 | 作用 | 常用参数 |
|---|---|---|
| `syntax`（别名 `check`） | 全量 GDScript 语法检查（`--check-only`） | 无 |
| `shot` | 实跑三视图并截图到 `.pf-shots/` | `music,art,blockout3d`、`--mtab=音色`、`--scroll`、`--out=DIR`、`--res=1280x800` |
| `dump` | 导出可见控件文本/坐标/尺寸 | 视图名、`--match=关键词`、`--json` |
| `probe` | 运行时回调探针、核心导出回归、画板触控/导出回归、开发页与配乐回归 | `ui` / `core` / `art` / `lab` / `music` / `export` / `all`；`ui` 后可接视图名（不接则全 9 视图） |
| `audit` | 死控件、信号断链、不可达函数、4.7 API 残留、规范删除项残留 | `--spec=原始UI修改JSON`、`--only=api47,signals`、`--json` |
| `api47` | 只扫 Godot 4.7 废弃 API | 无 |
| `ai` | 启动本地 OpenAI 兼容 mock，实跑 AI 全链路检查（配置 / 工具 / 计费 / 请求 / 工具循环 / 权限 / 省钱代理 / 界面） | 无 |
| `guardrails` | 由 `docs/ui-guardrails/ui_guardrails.json` + 截图生成「禁止删去」红框图 | `--shots=DIR`、`--out=DIR`、`--config=PATH`、`--sync=""` |
| `diff` | 改动前 / 改动后截图左右并排对比 | `--before=DIR`、`--after=DIR`、`--views=music,art`、`--out=DIR`、`--caption=说明` |
| `pack` | 按 `VERSION` 打包当前工作树为 zip（排除 `.git`、`.pf-shots` 等隐藏目录） | `[输出.zip]` |
| `all` | 一键执行 `syntax` + `probe all` + `shot` + `audit` | 无 |
| `clean` | 删除临时预览工程 | 无 |

环境变量：`GODOT_BIN`、`PF_RES`、`PF_SHOT_DIR`、`PF_WORK_DIR`、`PF_NO_XVFB`。

> `probe art` 专门回归像素画板触控：单指绘制不得平移/缩放画布，长按取色后平移、双指缩放、抓手平移仍可用。
>
> `probe lab` 回归开发页：编辑工具条常驻页面上边栏、箭头工具点 A 点 B 连线且不重复成边、拖动节点可移动；`probe music` 回归配乐：两条滚动条可拖动且音域文字锁宽不挤动按钮；`probe export` 回归画板：PNG/图集导出与自由路径保存、缩放条悬浮在画布右下角、「图集制作」栏目替代动画帧。
>
> `probe` 以探针打印的 `ALL DONE` 与无 `SCRIPT ERROR` 为判定标准；Godot 4.7 在构建多视图后的退出阶段偶尔清理挂起或中止，运行器会在完成标记出现后主动收尾，不影响判定。`all` 的 UI 探针固定跑主视图（其余辅助视图可用 `tools/pf probe ui` 单独跑）。

## 常用组合

```bash
# 改完界面后的一键回归
tools/pf all

# 看某个控件还在不在、放在哪（如排查重复/残留）
tools/pf dump music --match=步长
tools/pf dump music --match=播放 --json

# 截图指定抽屉页签 / 子页签 / 滚到底
tools/pf shot music --mtab=音色 --scroll

# 对照用户给的 UI 修改规范查「要求删除却仍存在」的控件
tools/pf audit --spec=/path/to/spec.json

# 仅扫 Godot 4.7 废弃 API（emission_multiplier / RigidBody3D.mode / clamped）
tools/pf api47

# 检查 AI 功能是否正常（不消耗真实 API 额度，不改动磁盘配置）
tools/pf ai

# 规范图重生成（读取 docs/ui-guardrails/ui_guardrails.json，不硬编码红框坐标）
tools/pf shot && tools/pf guardrails

# 前后对比与交付打包
tools/pf diff --before=/path/to/before-shots --caption="紧凑式重排"
tools/pf pack
```

## AI 修改界面的标准流程

1. `tools/pf shot` 留基线，`tools/pf dump` 读取当前顺序与坐标（**不要凭记忆猜摆放方式**）。
2. 对照 [UI_GUARDRAILS.md](UI_GUARDRAILS.md) 与 `docs/ui-guardrails/ui_guardrails.json`，红框「禁止删去」区块只可调间距/对齐/尺寸，不得删改或搬移。
3. 修改代码后执行 `tools/pf all`，确认语法、运行时回调、截图与审计无新增问题。
4. 用 `tools/pf dump --match=...` 核对新增/删除控件是否真的生效；用 `tools/pf guardrails` 同步规范图；必要时用 `tools/pf diff` 生成前后对比。

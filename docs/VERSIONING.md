# 像素工坊 Pixel Forge · 版本号规范

> 本文件是版本号的**唯一规则说明**。`VERSION` 是唯一事实源，`tools/version.py` 负责把版本号同步到
> 全部 `addons/*/plugin.cfg`、`addons/tablet_forge_core/version.gd`、README 徽章与 `CHANGELOG.md`。
> 不要手工改这些派生文件；改版本只跑脚本。

## 一、格式

```
v大版本.恶性修复.小更新.时间
```

| 段 | 名称 | 什么时候 +1 |
| --- | --- | --- |
| 1 | **大版本** | 不兼容改动：数据格式变更、目录结构调整、插件拆分/合并、要求用户重新安装或迁移工程 |
| 2 | **恶性修复 / 中等改动** | 致命问题修复：编译失败、导入报错、界面整块消失、画布黑屏、丢存档、越权写文件、死循环掉帧；以及中等改动：某个主屏幕的交互逻辑重写、导出流程重做、权限策略调整 |
| 3 | **小更新** | 小改动：文案、间距、图标微调、新增一个开关、日志与注释、回归脚本补充 |
| 4 | **时间** | 构建时间，**10 位** `YYMMDDHHMM`（本地时间），如 `2612271621` = 2026-12-27 16:21 |

进位规则（只影响前三段，第四段永远取当前时间）：

- 小更新 +1：`0.1.3.2612271000` → `0.1.4.2612271621`
- 恶性修复 / 中等改动 +1：**小更新归零**：`0.1.4.2612271621` → `0.2.0.2612280930`
- 大版本 +1：**恶性修复与小更新都归零**：`0.2.0.xxxx` → `1.0.0.xxxx`

显示约定：

- 对外一律带 `v` 前缀（`v0.2.0.2612280930`）；`VERSION` 文件与 `plugin.cfg` 里**不带** `v`。
- 运行时只从 `addons/tablet_forge_core/version.gd` 取版本（`VERSION` / `text()` / `label()`），
  「安装更新」也拿它和仓库根目录的 `VERSION` 比对，禁止在任何界面里手写版本字符串。
- 未打 tag 的带时间戳版本一律视为**测试版**，GitHub Release 必须勾选 pre-release；
  去掉时间段的正式版（`1.0.0`）只允许在 `大版本 >= 1` 时人工用 `--confirm-formal` 生成。

## 二、怎么用

```bash
python3 tools/version.py show                 # 打印当前版本
python3 tools/version.py check                # 校验 VERSION / plugin.cfg / version.gd / README / CHANGELOG 是否一致
python3 tools/version.py sync                 # 只把当前 VERSION 同步到派生文件

python3 tools/version.py bump                 # 默认：小更新 +1 + 当前时间戳
python3 tools/version.py bump change          # 同默认
python3 tools/version.py bump hot             # 恶性修复 / 中等改动 +1，小更新归零
python3 tools/version.py bump medium          # hot 的别名
python3 tools/version.py bump major           # 大版本 +1，后两段归零
python3 tools/version.py bump 0.2.0           # 直接指定基础版本
python3 tools/version.py bump hot --notes "- 修复导入后 AI 面板不出现" --date 2026-12-27
python3 tools/version.py bump --time 2612271621        # 固定时间戳（补记录 / 复现用）
python3 tools/version.py bump major --confirm-formal    # 生成不带时间的正式版
```

`bump` 会顺手在 `CHANGELOG.md` 顶部插入 `## [新版本] - 日期` 段落；`--notes` 可重复传，
或用 `--notes-file` 从 Markdown 文件读条目。

## 三、发版后

```bash
git add -A && git commit -m "release: v0.2.0.2612280930"
git tag -a v0.2.0.2612280930 -m "像素工坊 v0.2.0.2612280930"
git push origin main --tags
```

测试版 GitHub Release 勾选 pre-release；正式版（不带时间段）才不勾。

## 四、旧规则迁移说明

`v0.0.18` 及之前用的是「补丁号 +0.0.1 + 12 位时间戳 `X.Y.Z.YYYYMMDDHHMM`」：

- 旧第 2 段（恒为 0）对应现在的**恶性修复 / 中等改动**位；旧第 3 段对应现在的**小更新**位。
- 时间戳从 12 位改为 10 位 `YYMMDDHHMM`。脚本仍能**读取**旧的 12 位版本（便于回溯历史），
  但新生成的版本一律用 10 位。
- 首个按本规范发布的版本是 `v0.1.0.2612271621`：这一版修的是「导入后上千条报错、
  AI 面板与顶栏主屏幕消失、画板工具栏只有一排空方块」——属于恶性修复，因此第 2 段进 1、第 3 段归零。

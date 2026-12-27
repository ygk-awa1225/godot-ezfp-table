#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""像素工坊 Pixel Forge 统一版本号工具。

版本号的唯一事实源是仓库根目录的 VERSION 文件；规则见 docs/VERSIONING.md。
格式：大版本.恶性修复.小更新.时间（时间 = 10 位 YYMMDDHHMM，界面显示统一加 v 前缀）。
不带时间段即正式版（仅大版本 >= 1，且必须 --confirm-formal 人工确认）。
本脚本负责把 VERSION 同步到所有派生位置（全部 addons/*/plugin.cfg、version.gd、README 徽章、CHANGELOG），并在发版前做一致性校验：

  python3 tools/version.py show              # 打印当前版本
  python3 tools/version.py sync              # 从 VERSION 同步所有派生文件
  python3 tools/version.py check             # 校验所有派生文件与 VERSION 一致
  python3 tools/version.py bump              # 默认：小更新 +1，并追加当前时间
  python3 tools/version.py bump hot          # 恶性修复 / 中等改动 +1，小更新归零
  python3 tools/version.py bump major        # 大版本 +1，后两段归零
  python3 tools/version.py bump patch        # 同 bump（小更新 +1）
  python3 tools/version.py bump minor        # 同 hot（中等改动）
  python3 tools/version.py bump 0.2.0        # 直接指定目标版本
  python3 tools/version.py bump same         # 只换时间戳，不动三段数字
  python3 tools/version.py bump hot --time 2612271621

派生位置（均由本脚本维护，不要手改）：
  - addons/<每个插件>/plugin.cfg 的 version="..."
  - addons/tablet_forge_core/version.gd 的 const VERSION := "..."
  - README.md 顶部的 version 徽章
  - CHANGELOG.md 的版本标题（bump / check 使用）
"""

from __future__ import annotations

import argparse
import datetime as _dt
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VERSION_FILE = ROOT / "VERSION"
CHANGELOG_FILE = ROOT / "CHANGELOG.md"
README_FILE = ROOT / "README.md"
ADDONS_DIR = ROOT / "addons"
VERSION_GD = ADDONS_DIR / "tablet_forge_core" / "version.gd"

# 大版本.恶性修复.小更新[.时间]；时间 10 位 YYMMDDHHMM（旧的 12 位 YYYYMMDDHHMM 仍可读取）
SEMVER_RE = re.compile(r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:\.(\d{10}|\d{12}))?$")
# 三段进位语义见 docs/VERSIONING.md
HOT_TARGETS = {"hot", "hotfix", "medium", "fix", "critical", "minor"}
SMALL_TARGETS = {"change", "default", "patch", "small", "patch-test", "minor+"}
BASE_VERSION_RE = re.compile(r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$")
PLUGIN_VERSION_RE = re.compile(r'^(version=")([^"]*)(")', re.MULTILINE)
README_BADGE_RE = re.compile(r"(https://img\.shields\.io/badge/version-)([0-9A-Za-z.\-]+)(-blue\.svg)")
GD_VERSION_RE = re.compile(r'^(const VERSION := ")([^"]*)(")', re.MULTILINE)

VERSION_GD_TEMPLATE = """# =============================================================================
# 像素工坊 Pixel Forge — Copyright (c) 2026 Pixel Forge Contributors
# SPDX-License-Identifier: MIT  (详见本插件目录下的 LICENSE 文件)
# 本文件由 tools/version.py 生成，请勿手工修改；版本号唯一来源 = 仓库根目录 VERSION 文件。
# =============================================================================
extends RefCounted
## 像素工坊统一版本信息：共享内核、AI 助手与四个顶栏插件共用同一个版本号。

const VERSION := "{version}"
const NAME := "Pixel Forge"
const DISPLAY_NAME := "像素工坊"


## 形如 "v1.2.0"
static func text() -> String:
	return "v" + VERSION


## 形如 "版本 1.2.0"
static func label() -> String:
	return "版本 " + VERSION
"""


def fail(msg: str) -> "NoReturn":
    print(f"[version] 错误：{msg}", file=sys.stderr)
    raise SystemExit(1)


def _write(path: Path, text: str) -> None:
    path.write_text(text, encoding="utf-8", newline="\n")


def normalize_version(raw: str) -> str:
    raw = raw.strip()
    if raw.startswith("v"):
        raw = raw[1:]
    if not SEMVER_RE.match(raw):
        fail(f"版本号格式不合法：{raw!r}（应为 大版本.恶性修复.小更新[.YYMMDDHHMM]，如 0.1.0.2612271621）")
    return raw


def is_test_version(version: str) -> bool:
    m = SEMVER_RE.match(version)
    return bool(m and m.group(4))


def read_version() -> str:
    if not VERSION_FILE.exists():
        fail("找不到 VERSION 文件")
    lines = [ln.strip() for ln in VERSION_FILE.read_text(encoding="utf-8").splitlines() if ln.strip()]
    if not lines:
        fail("VERSION 文件为空")
    return normalize_version(lines[0])


def plugin_cfgs() -> list[Path]:
    if not ADDONS_DIR.is_dir():
        fail("找不到 addons/ 目录")
    cfgs = sorted(p for p in ADDONS_DIR.glob("*/plugin.cfg") if p.is_file())
    if not cfgs:
        fail("addons/ 下没有找到任何 plugin.cfg")
    return cfgs


def sync(version: str) -> list[str]:
    """把 version 写入全部派生位置，返回改动的文件列表。"""
    changed: list[str] = []

    # 1) 各插件 plugin.cfg
    for cfg in plugin_cfgs():
        text = cfg.read_text(encoding="utf-8")
        if not PLUGIN_VERSION_RE.search(text):
            fail(f"{cfg.relative_to(ROOT)} 缺少 version=\"...\" 字段")
        new_text, n = PLUGIN_VERSION_RE.subn(lambda m: f"{m.group(1)}{version}{m.group(3)}", text, count=1)
        if n != 1:
            fail(f"写入版本号失败：{cfg.relative_to(ROOT)}")
        if new_text != text:
            _write(cfg, new_text)
            changed.append(str(cfg.relative_to(ROOT)))

    # 2) 内核 version.gd（整体模板生成，保证格式统一）
    new_gd = VERSION_GD_TEMPLATE.format(version=version)
    if not VERSION_GD.exists() or VERSION_GD.read_text(encoding="utf-8") != new_gd:
        VERSION_GD.write_text(new_gd, encoding="utf-8", newline="\n")
        changed.append(str(VERSION_GD.relative_to(ROOT)))

    # 3) README 版本徽章
    if README_FILE.exists():
        readme = README_FILE.read_text(encoding="utf-8")
        if README_BADGE_RE.search(readme):
            new_readme = README_BADGE_RE.sub(lambda m: f"{m.group(1)}{version}{m.group(3)}", readme)
            if new_readme != readme:
                _write(README_FILE, new_readme)
                changed.append("README.md")
        else:
            # 徽章被删掉时自动补到第一个徽章后面
            lines = readme.splitlines(keepends=True)
            badge = f"[![Version](https://img.shields.io/badge/version-{version}-blue.svg)](CHANGELOG.md)\n"
            insert_at = 0
            for i, line in enumerate(lines):
                if line.startswith("[!["):
                    insert_at = i + 1
            lines.insert(insert_at, badge)
            _write(README_FILE, "".join(lines))
            changed.append("README.md")

    return changed


def check(version: str) -> list[str]:
    """返回所有不一致项；空列表表示全部通过。"""
    problems: list[str] = []

    cfgs = plugin_cfgs()
    for cfg in cfgs:
        m = PLUGIN_VERSION_RE.search(cfg.read_text(encoding="utf-8"))
        if not m:
            problems.append(f"{cfg.relative_to(ROOT)}: 缺少 version 字段")
        elif m.group(2) != version:
            problems.append(f"{cfg.relative_to(ROOT)}: version={m.group(2)}，应为 {version}")

    if not VERSION_GD.exists():
        problems.append("addons/tablet_forge_core/version.gd: 文件不存在")
    else:
        m = GD_VERSION_RE.search(VERSION_GD.read_text(encoding="utf-8"))
        if not m:
            problems.append("addons/tablet_forge_core/version.gd: 缺少 const VERSION")
        elif m.group(2) != version:
            problems.append(f"addons/tablet_forge_core/version.gd: VERSION={m.group(2)}，应为 {version}")
        expected = VERSION_GD_TEMPLATE.format(version=version)
        if VERSION_GD.read_text(encoding="utf-8") != expected:
            problems.append("addons/tablet_forge_core/version.gd: 内容与模板不一致（请运行 sync）")

    if README_FILE.exists():
        m = README_BADGE_RE.search(README_FILE.read_text(encoding="utf-8"))
        if not m:
            problems.append("README.md: 缺少 version 徽章")
        elif m.group(2) != version:
            problems.append(f"README.md: 徽章 version-{m.group(2)}，应为 {version}")

    if CHANGELOG_FILE.exists():
        changelog = CHANGELOG_FILE.read_text(encoding="utf-8")
        if not re.search(rf"^## \[{re.escape(version)}\]", changelog, re.MULTILINE):
            problems.append(f"CHANGELOG.md: 缺少 ## [{version}] 条目")
    else:
        problems.append("CHANGELOG.md: 文件不存在")

    return problems


def now_stamp() -> str:
    """构建时间戳：YYMMDDHHMM（10 位）。"""
    return _dt.datetime.now().strftime("%y%m%d%H%M")


def _bump_part(version: str, part: str) -> str:
    m = SEMVER_RE.match(version)
    assert m is not None
    major, hot, small = int(m.group(1)), int(m.group(2)), int(m.group(3))
    key = (part or "change").strip().lower()
    if key == "major":                      # 大版本：不兼容改动，后两段归零
        return f"{major + 1}.0.0"
    if key == "same":                       # 只换时间戳
        return f"{major}.{hot}.{small}"
    if key in HOT_TARGETS:                  # 恶性修复 / 中等改动：小更新归零
        return f"{major}.{hot + 1}.0"
    if key in SMALL_TARGETS:                # 小更新
        return f"{major}.{hot}.{small + 1}"
    fail(f"未知的升级类型：{part!r}（可用 major / hot / medium / minor / change / patch / same 或显式版本号）")


def _base_of(version: str) -> str:
    """去掉时间戳，返回 大版本.恶性修复.小更新 基础版本。"""
    m = SEMVER_RE.match(version)
    assert m is not None
    return f"{m.group(1)}.{m.group(2)}.{m.group(3)}"


def _test_version(base: str, time_str: str | None) -> str:
    base = normalize_version(base)
    if not BASE_VERSION_RE.match(base):
        fail(f"测试版的基础版本不合法：{base!r}（应为 X.Y.Z，如 0.0.2）")
    ts = (time_str or now_stamp()).strip()
    if not re.fullmatch(r"\d{10}", ts):
        fail(f"时间戳不合法：{ts!r}（应为 10 位 YYMMDDHHMM，例如 2612271621）")
    return f"{base}.{ts}"


def _insert_changelog(version: str, notes: list[str], date_str: str) -> None:
    if CHANGELOG_FILE.exists():
        text = CHANGELOG_FILE.read_text(encoding="utf-8")
    else:
        text = "# 更新日志\n"
    if re.search(rf"^## \[{re.escape(version)}\]", text, re.MULTILINE):
        fail(f"CHANGELOG.md 里已经存在 [{version}] 条目")

    if not notes:
        notes = ["- 请在此填写本次更新的内容"]
    section = f"## [{version}] - {date_str}\n\n" + "\n".join(notes) + "\n\n"

    m = re.search(r"^## \[", text, re.MULTILINE)
    if m:
        new_text = text[:m.start()] + section + text[m.start():]
    else:
        if not text.endswith("\n"):
            text += "\n"
        new_text = text + "\n" + section
    _write(CHANGELOG_FILE, new_text.rstrip("\n") + "\n")


def main() -> int:
    parser = argparse.ArgumentParser(description="像素工坊统一版本号工具（唯一事实源：VERSION）")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("show", help="打印当前版本号")
    sub.add_parser("sync", help="把 VERSION 同步到全部派生文件")
    sub.add_parser("check", help="校验所有派生文件与 VERSION 一致")

    p_bump = sub.add_parser("bump", help="升级版本号并同步（默认小更新 +1 并追加 10 位时间戳）")
    p_bump.add_argument("target", nargs="?", default="change",
                        help="默认 change（小更新 +1）；也可用 hot / medium / minor / major / same / patch / test / formal / 显式版本号")
    p_bump.add_argument("--base", default=None, help="基础版本 大版本.恶性修复.小更新（默认按当前版本推算）")
    p_bump.add_argument("--time", help="时间戳 YYMMDDHHMM（10 位，默认取当前本地时间）")
    p_bump.add_argument("--confirm-formal", action="store_true",
                        help="确认生成正式版（v1.0.0 及以上）；未加此参数时拒绝切到正式版")
    p_bump.add_argument("--notes", action="append", default=[], help="更新说明条目，可重复传入多条")
    p_bump.add_argument("--notes-file", help="从文件读取更新说明（Markdown）")
    p_bump.add_argument("--date", default=_dt.date.today().isoformat(), help="CHANGELOG 日期（默认今天）")

    args = parser.parse_args()

    if args.cmd == "show":
        print(read_version())
        return 0

    if args.cmd == "check":
        version = read_version()
        problems = check(version)
        if problems:
            print(f"[version] 校验失败（VERSION = {version}）：", file=sys.stderr)
            for p in problems:
                print(f"  - {p}", file=sys.stderr)
            return 1
        print(f"[version] 校验通过：{version}（所有 plugin.cfg / version.gd / README / CHANGELOG 一致）")
        return 0

    if args.cmd == "sync":
        version = read_version()
        changed = sync(version)
        if changed:
            print(f"[version] 已同步到 {version}：")
            for c in changed:
                print(f"  - {c}")
        else:
            print(f"[version] 所有派生文件已是 {version}，无需修改")
        return 0

    if args.cmd == "bump":
        old = read_version()
        old_base = _base_of(old)
        target = args.target
        if target in ("formal",):
            new = "1.0.0"
        elif target in SMALL_TARGETS:
            base = normalize_version(args.base) if args.base else _bump_part(old_base, "change")
            new = _test_version(base, args.time)
        elif target in HOT_TARGETS:
            base = normalize_version(args.base) if args.base else _bump_part(old_base, target)
            new = _test_version(base, args.time)
        elif target == "same":
            base = normalize_version(args.base) if args.base else old_base
            new = _test_version(base, args.time)
        elif target == "test":
            base = normalize_version(args.base) if args.base else old_base
            new = _test_version(base, args.time)
        elif target in ("major", "minor", "patch", "hot", "medium"):
            new = _bump_part(old_base, target)
        else:
            new = normalize_version(target)
        if not is_test_version(new):
            m = BASE_VERSION_RE.match(new)
            if not m or int(m.group(1)) < 1:
                fail("正式版必须为 v1.0.0 及以上；当前版本线请用 `bump`（小更新）或 `bump hot`（恶性修复 / 中等改动）")
            if not args.confirm_formal:
                fail(f"切换到正式版 v{new} 需要确认：请在命令末尾追加 --confirm-formal（或改回默认 `bump` 生成测试版）")
        if new == old:
            fail(f"目标版本 {new} 与当前版本相同")
        notes: list[str] = []
        if args.notes_file:
            notes.extend(ln for ln in Path(args.notes_file).read_text(encoding="utf-8").splitlines() if ln.strip())
        notes.extend(args.notes)
        _write(VERSION_FILE, new + "\n")
        sync(new)
        _insert_changelog(new, notes, args.date)
        kind = "测试版" if is_test_version(new) else "正式版"
        print(f"[version] {old} -> {new}（{kind}）已更新 VERSION / plugin.cfg / version.gd / README / CHANGELOG")
        print("[version] 下一步：")
        print(f'  git add -A && git commit -m "release: v{new}"')
        print(f"  git tag -a v{new} -m \"像素工坊 v{new}\" && git push origin main --tags")
        if is_test_version(new):
            print("[version] 带时间戳即测试版：发布 GitHub Release 时请勾选 pre-release（预发布）。")
        return 0

    return 2


if __name__ == "__main__":
    raise SystemExit(main())

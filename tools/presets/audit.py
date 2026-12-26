#!/usr/bin/env python3
"""预设：界面与代码审计（多余 / 缺失 / 多出 / 替换未清）。

用法:
  tools/pf audit                     # 死控件 + 断链信号 + 疑似不可达函数
  tools/pf audit --spec=spec.json    # 额外对照「UI 修改」规范 JSON，查要求删除却仍残留的控件
  tools/pf audit --json              # 机器可读输出
"""
import argparse
import glob
import json
import os
import re
import sys

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
UI_ROOTS = {
    "music": "addons/tablet_forge_music/ui",
    "art": "addons/tablet_forge_art/ui",
    "blockout3d": "addons/tablet_forge_3d/ui",
    "tools": "addons/tablet_forge_tools/ui",
}
UI_TYPES = (
    r"HSlider|VScrollBar|HScrollBar|Button|Label|SpinBox|CheckBox|OptionButton|"
    r"LineEdit|Panel|Control|HBoxContainer|VBoxContainer|GridContainer|"
    r"HFlowContainer|VFlowContainer|ScrollContainer|PanelContainer|MenuButton|CanvasLayer"
)
LIFECYCLE = {
    "_init", "_ready", "_enter_tree", "_exit_tree", "_process", "_physics_process",
    "_input", "_unhandled_input", "_gui_input", "_draw", "_notification",
    "_get_configuration_warnings", "build", "on_shown", "refresh_from_model",
}


def scan_dead_vars(files: dict) -> list:
    out = []
    for rel, src in files.items():
        decls = re.findall(r"^(?:@\w+\s+)?var\s+(\w+)\s*:\s*(" + UI_TYPES + r")\b", src, re.M)
        for name, typ in decls:
            assigns = re.findall(r"(?<![\w.])" + re.escape(name) + r"\s*=(?!=)", src)
            if not assigns:
                out.append({"file": rel, "var": name, "type": typ, "issue": "声明但从未实例化"})
    return out


def scan_signals(files: dict) -> list:
    whole = "\n".join(files.values())
    out = []
    for rel, src in files.items():
        for sig in re.findall(r"^signal\s+(\w+)", src, re.M):
            emits = len(re.findall(r"(?<![\w.])" + sig + r"\.emit\b", whole))
            conns = len(re.findall(r"\b" + sig + r"\.connect\b", whole))
            if emits == 0 or conns == 0:
                out.append({"file": rel, "signal": sig, "emit": emits, "connect": conns,
                            "issue": "从未发射" if emits == 0 else "从未连接"})
    return out


def scan_dead_funcs(files: dict) -> list:
    whole = "\n".join(files.values())
    out = []
    for rel, src in files.items():
        for fn in re.findall(r"^\s*func\s+(\w+)\s*\(", src, re.M):
            if fn in LIFECYCLE or not fn.startswith("_"):
                continue
            # 包含字符串形式的 Callable(self, "_on_xxx") / connect("_on_xxx") 绑定
            refs = len(re.findall(r"(?<![\w.])" + re.escape(fn) + r"\b", whole))
            if refs <= 1:
                out.append({"file": rel, "func": fn, "issue": "疑似不可达（仅定义处出现）"})
    return out


def scan_spec(spec_path: str, files: dict) -> list:
    """对照用户给的 UI 修改 JSON（或 codebuddy_meta.fullText），列出 deleted 但仍可见的控件。"""
    obj = json.load(open(spec_path, encoding="utf-8"))
    if isinstance(obj, dict) and "providerData" in obj:
        obj = obj["providerData"]["acpResourceLink"]["codebuddy_meta"]["fullText"]
        obj = json.loads(obj) if isinstance(obj, str) else obj
    if isinstance(obj, str):
        obj = json.loads(obj)
    views = obj.get("views", {})
    out = []
    for vname, v in views.items():
        root = UI_ROOTS.get(vname)
        if not root:
            continue
        src = "\n".join(s for r, s in files.items() if r.startswith(root + "/"))
        for ch in v.get("changes", []):
            if not ch.get("deleted"):
                continue
            leaf = str(ch.get("path", [""])[-1]).strip("「」 ").strip()
            if len(leaf) < 2:
                continue
            pat = r'(?:UIKit\.(?:label|button|check_box|spin_box)\s*\(\s*"|text\s*=\s*")' + re.escape(leaf) + r'"'
            hits = len(re.findall(pat, src))
            if hits:
                out.append({"view": vname, "text": leaf, "hits": hits,
                            "path": " > ".join(ch.get("path", [])[1:]),
                            "issue": "规范标记 deleted，但代码仍存在"})
    return out


API47 = [
    (r"\bemission_multiplier\b", "emission_multiplier → emission_energy_multiplier"),
    (r"\bRigidBody3D\b(?s:.*?)\.mode\s*=", "RigidBody3D.mode 已移除 → 改用 freeze"),
    (r"\.clamped\s*\(", ".clamped() → .limit_length()"),
]


def scan_godot47(files: dict) -> list:
    out = []
    for rel, src in files.items():
        for lineno, line in enumerate(src.splitlines(), 1):
            for pat, hint in API47:
                if pat == API47[1][0]:
                    continue  # 跨行规则单独在文件级判断
                if re.search(pat, line):
                    out.append({"file": rel, "line": lineno, "issue": hint})
        if re.search(API47[1][0], src) and re.search(r"(?<![\w.])\.mode\s*=", src):
            out.append({"file": rel, "line": 0, "issue": API47[1][1]})
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--spec", default=None, help="原始 UI 修改规范 JSON 路径")
    ap.add_argument("--only", default=None, help="只跑指定检查项（逗号分隔，如 api47,broken_signals）")
    ap.add_argument("--json", action="store_true", help="输出 JSON")
    args = ap.parse_args()

    aliases = {
        "api47": "api47_deprecations", "signals": "broken_signals",
        "dead": "dead_ui_vars", "funcs": "unreachable_funcs", "spec": "spec_leftovers",
    }
    only = {aliases.get(k.strip(), k.strip()) for k in args.only.split(",")} if args.only else None
    paths = sorted(glob.glob(os.path.join(REPO, "addons", "**", "*.gd"), recursive=True))
    files = {os.path.relpath(p, REPO): open(p, encoding="utf-8").read() for p in paths}
    report = {
        "dead_ui_vars": scan_dead_vars(files),
        "broken_signals": scan_signals(files),
        "unreachable_funcs": scan_dead_funcs(files),
        "api47_deprecations": scan_godot47(files),
    }
    if args.spec:
        report["spec_leftovers"] = scan_spec(args.spec, files)
    if only:
        report = {k: v for k, v in report.items() if k in only}

    if args.json:
        print(json.dumps(report, ensure_ascii=False, indent=2))
    else:
        labels = {
            "dead_ui_vars": "声明但从未实例化的 UI 控件",
            "broken_signals": "信号断链（未发射 / 未连接）",
            "unreachable_funcs": "疑似不可达私有函数",
            "api47_deprecations": "Godot 4.7 废弃 API 残留",
            "spec_leftovers": "规范删除项残留",
        }
        for key, items in report.items():
            print("=== %s (%d) ===" % (labels[key], len(items)))
            for it in items:
                loc = it.get("file") or it.get("view")
                if it.get("line"):
                    loc += ":" + str(it["line"])
                detail = it.get("var") or it.get("signal") or it.get("func") or it.get("text") or ""
                print("  %s | %s | %s" % (loc, detail, it["issue"]))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

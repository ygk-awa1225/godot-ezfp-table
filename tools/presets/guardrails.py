#!/usr/bin/env python3
"""预设：根据「禁止删去」规范 JSON + 实跑截图，生成红框标注图并同步到仓库 docs/ui-guardrails。

用法: tools/pf guardrails [--shots=DIR] [--out=DIR] [--config=PATH]
规范源: docs/ui-guardrails/ui_guardrails.json（含每个视图的 forbidden_delete.region）
"""
import argparse
import json
import os
import shutil
import sys

try:
    from PIL import Image, ImageDraw, ImageFont
except ImportError:
    sys.exit("需要 Pillow: sudo pip3 install pillow")

BG = (14, 15, 18)
RED = (242, 82, 88)
RED_SOFT = (242, 82, 88, 30)
WHITE = (242, 242, 244)
MUTED = (160, 166, 176)
GOLD = (242, 184, 75)

FONT_CANDIDATES = [
    ("/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc",
     "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"),
    ("/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc",
     "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc"),
    ("/System/Library/Fonts/PingFang.ttc", "/System/Library/Fonts/PingFang.ttc"),
]


def font(bold: bool, size: int):
    for fb, fr in FONT_CANDIDATES:
        path = fb if bold else fr
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size, index=2)
            except Exception:
                return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def rect_of(region: dict) -> tuple:
    """region 为 (x, y, w, h)，转换为 PIL 的 (x1, y1, x2, y2)。"""
    x, y, w, h = (int(region[k]) for k in ("x", "y", "w", "h"))
    return (x, y, x + w, y + h)


def main() -> int:
    repo = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    ap = argparse.ArgumentParser()
    ap.add_argument("--shots", default=None, help="截图目录，缺省用 tools/pf shot 的输出目录")
    ap.add_argument("--out", default=None, help="标注图输出目录，缺省为仓库 docs/ui-guardrails")
    ap.add_argument("--config", default=os.path.join(repo, "docs/ui-guardrails/ui_guardrails.json"))
    ap.add_argument("--sync", default=os.path.join(repo, "docs/ui-guardrails"), help="同时同步到该目录，传空字符串关闭")
    args = ap.parse_args()

    cfg = json.load(open(args.config, encoding="utf-8"))
    shots = args.shots or os.environ.get("PF_SHOT_DIR") or os.path.join(repo, ".pf-shots")
    out = args.out or os.path.join(repo, "docs/ui-guardrails")
    os.makedirs(out, exist_ok=True)
    if args.sync:
        os.makedirs(args.sync, exist_ok=True)

    fb, fr = font(True, 24), font(False, 16)
    fb16, fr15, fb14 = font(True, 16), font(False, 15), font(True, 14)
    count = 0
    for key, view in cfg.get("views", {}).items():
        shot = os.path.join(shots, key + ".png")
        if not os.path.exists(shot):
            print("[guardrails] 跳过 %s：缺少截图 %s" % (key, shot))
            continue
        img = Image.open(shot).convert("RGB")
        W, H = img.size
        items = view.get("forbidden_delete", [])
        notes = view.get("additional_rules", [])
        info_h = 26 + 28 * len(items) + 24 + 24 * len(notes) + 18
        top_h = 56
        canvas = Image.new("RGB", (W, top_h + H + info_h), BG)
        d = ImageDraw.Draw(canvas, "RGBA")
        d.rectangle([0, 0, W, top_h], fill=(24, 26, 31))
        d.rectangle([0, 0, 6, top_h], fill=RED)
        d.text((20, 11), view.get("title", key), font=fb, fill=WHITE)
        d.text((W - 470, 16), "红框 +「禁止删去」= AI 后续修改不得删改", font=fr, fill=GOLD)
        canvas.paste(img, (0, top_h))

        y0 = top_h
        for i, it in enumerate(items):
            x1, y1, x2, y2 = rect_of(it["region"])
            box = (max(2, x1), y0 + max(2, y1), max(2, min(x2, W - 2)), y0 + max(2, min(y2, H - 2)))
            if box[2] <= box[0] or box[3] <= box[1]:
                continue
            d.rectangle(box, fill=RED_SOFT)
            d.rounded_rectangle(box, radius=7, outline=RED, width=3)
            badge = "禁止删去 %s" % it.get("id", str(i + 1))
            tw = d.textlength(badge, font=fb14)
            bx, by = box[0] + 4, box[1] + 2
            d.rounded_rectangle([bx, by, bx + tw + 16, by + 24], radius=5, fill=RED)
            d.text((bx + 8, by + 3), badge, font=fb14, fill=(255, 255, 255))

        iy = y0 + H + 10
        d.text((20, iy), "禁止删去清单（编号对应上方红框）", font=font(True, 20), fill=WHITE)
        iy += 34
        for i, it in enumerate(items):
            d.rounded_rectangle([20, iy + 2, 44, iy + 24], radius=5, fill=RED)
            d.text((27, iy + 3), str(it.get("id", i + 1)), font=fb14, fill=(255, 255, 255))
            d.text((56, iy), it.get("name", ""), font=fb16, fill=WHITE)
            d.text((600, iy + 2), it.get("reason", ""), font=fr15, fill=MUTED)
            iy += 28
        iy += 8
        d.line([(20, iy), (W - 20, iy)], fill=(60, 64, 72), width=1)
        iy += 12
        for ex in notes:
            d.text((20, iy), "※ " + ex, font=fr15, fill=GOLD)
            iy += 24

        filename = "禁止删去-%s.png" % view.get("title", key).split(" · ")[0]
        path = os.path.join(out, filename)
        canvas.save(path)
        if args.sync and os.path.abspath(out) != os.path.abspath(args.sync):
            shutil.copy(path, os.path.join(args.sync, filename))
        print("[guardrails] saved", path, canvas.size)
        count += 1

    if args.sync and os.path.abspath(out) != os.path.abspath(args.sync):
        dst_cfg = os.path.join(args.sync, "ui_guardrails.json")
        if os.path.abspath(args.config) != os.path.abspath(dst_cfg):
            shutil.copy(args.config, dst_cfg)
    print("[guardrails] 完成 %d 张标注图" % count)
    return 0 if count > 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())

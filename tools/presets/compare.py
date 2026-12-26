#!/usr/bin/env python3
"""预设：把改动前 / 改动后的实跑截图拼成左右对比图。

用法: tools/pf diff [--before=DIR] [--after=DIR] [--views=music,art] [--out=DIR] [--caption=说明]
"""
import argparse
import os
import sys

try:
    from PIL import Image, ImageDraw, ImageFont
except ImportError:
    sys.exit("需要 Pillow: sudo pip3 install pillow")

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BG = (14, 15, 18)
WHITE = (242, 242, 244)
MUTED = (160, 166, 176)
GOLD = (242, 184, 75)
LABELS = {
    "music": "配乐工作台",
    "art": "像素画板",
    "blockout3d": "3D 白盒",
    "tools": "工具链",
}


def fnt(size: int, bold: bool = False):
    for p in [
        "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc" if bold else "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
        "/System/Library/Fonts/PingFang.ttc",
    ]:
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size, index=2)
            except Exception:
                return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--before", default=None, help="改动前截图目录")
    ap.add_argument("--after", default=os.path.join(REPO, ".pf-shots"))
    ap.add_argument("--views", default="music,art,blockout3d,tools")
    ap.add_argument("--out", default=os.path.join(REPO, ".pf-compare"))
    ap.add_argument("--caption", default="改动前 / 改动后 对比")
    args = ap.parse_args()
    if not args.before:
        sys.exit("请指定 --before=改动前截图目录")
    os.makedirs(args.out, exist_ok=True)
    fb, fr = fnt(22, True), fnt(18)
    count = 0
    for view in [v.strip() for v in args.views.split(",") if v.strip()]:
        bp = os.path.join(args.before, view + ".png")
        ap_ = os.path.join(args.after, view + ".png")
        if not (os.path.exists(bp) and os.path.exists(ap_)):
            print("[diff] 跳过 %s：缺少 %s 或 %s" % (view, bp, ap_))
            continue
        b = Image.open(bp).convert("RGB")
        a = Image.open(ap_).convert("RGB")
        w, h = 922, 576
        b, a = b.resize((w, h), Image.LANCZOS), a.resize((w, h), Image.LANCZOS)
        pad, gap, top = 16, 16, 86
        W = pad * 2 + w * 2 + gap
        H = top + h + pad
        canvas = Image.new("RGB", (W, H), BG)
        d = ImageDraw.Draw(canvas)
        d.text((pad, 12), "%s · %s" % (LABELS.get(view, view), args.caption), font=fb, fill=WHITE)
        d.text((pad, 46), "改动前", font=fr, fill=MUTED)
        d.text((pad + w + gap, 46), "改动后", font=fr, fill=GOLD)
        canvas.paste(b, (pad, top))
        canvas.paste(a, (pad + w + gap, top))
        out = os.path.join(args.out, "对比-%s.png" % LABELS.get(view, view))
        canvas.save(out)
        print("[diff] saved", out, canvas.size)
        count += 1
    return 0 if count > 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())

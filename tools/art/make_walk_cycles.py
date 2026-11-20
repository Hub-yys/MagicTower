# -*- coding: utf-8 -*-
"""把四个方向**循环实际播放**的帧拼成一张紧凑对照条（docs/walk_cycles.png）。

与 `make_walk_sheet.py` 的区别：
  · `make_walk_sheet.py` 列的是**目录里的全部帧**（包括没被播放的备选帧），
    用来核对素材本身有没有问题；
  · 这个脚本只列 `WALK_CYCLE_FRAMES` 真正会播的那几帧，一眼就能看出循环长什么样。

每行共用同一个裁切框，所以帧与帧之间的位置差 = 真实的抬脚/落脚下沉，
而不是"每格都居中"的假象。

用法：
    PYTHONIOENCODING=utf-8 py -u tools/art/make_walk_cycles.py
"""

import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(os.path.dirname(HERE))
ANIM = os.path.join(PROJ, "assets", "sprites", "anim")
OUT = os.path.join(PROJ, "docs", "walk_cycles.png")

# 与 scripts/board/board_view.gd 的 WALK_CYCLE_FRAMES / WALK_CYCLE_GRIDS 保持一致。
# (动作, 中文名, 循环帧数, fps, 一个循环走几格)
ROWS = [
    ("walk_down",  "向下 ↓", 7,  12.0, 1.0),
    ("walk_up",    "向上 ↑", 6,  12.0, 1.0),
    ("walk_left",  "向左 ←", 12, 15.0, 2.0),
    ("walk_right", "向右 →", 12, 15.0, 2.0),
]

FRAME_H = 148
GAP = 8
LABEL_W = 340
MARGIN = 18
BG = (13, 21, 29)
ROW_BG = (21, 34, 45)
TXT = (208, 228, 238)
DIM = (118, 146, 158)
ACCENT = (92, 208, 226)


def font(size):
    for name in ("msyh.ttc", "msyhbd.ttc", "simhei.ttf"):
        p = os.path.join("C:/Windows/Fonts", name)
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size)
            except Exception:
                pass
    return ImageFont.load_default()


def load_cycle(action, n):
    out = []
    for i in range(n):
        p = os.path.join(ANIM, "%s_%03d.png" % (action, i))
        if not os.path.exists(p):
            break
        out.append(Image.open(p).convert("RGBA"))
    return out


def main():
    rows = []
    for action, cn, cyc, fps, grids in ROWS:
        frames = load_cycle(action, cyc)
        if not frames:
            print("skip %s（没有帧）" % action)
            continue
        box = None
        for im in frames:
            bb = im.getbbox()
            if bb is None:
                continue
            box = list(bb) if box is None else [
                min(box[0], bb[0]), min(box[1], bb[1]),
                max(box[2], bb[2]), max(box[3], bb[3])]
        if box is None:
            continue
        cw = int((box[2] - box[0]) * FRAME_H / float(box[3] - box[1]))
        rows.append((action, cn, cyc, fps, grids, frames, box, cw))

    if not rows:
        print("没有可用帧")
        return 1

    body_w = max(len(r[5]) * (r[7] + GAP) for r in rows)
    W = MARGIN * 2 + LABEL_W + body_w
    H = MARGIN * 2 + 54 + len(rows) * (FRAME_H + 30)

    sheet = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(sheet)
    f_title = font(24)
    f_name = font(21)
    f_meta = font(15)
    f_num = font(14)

    d.text((MARGIN, MARGIN - 2), "深海魔塔 · 四方向走路循环（实际播放的帧）",
           font=f_title, fill=TXT)
    d.text((MARGIN, MARGIN + 28),
           "每行同一裁切框；数字 = 帧序号。侧向 12 帧循环两格（左右腿各迈一次），上下 6~7 帧各一格。",
           font=f_meta, fill=DIM)

    y = MARGIN + 54
    for action, cn, cyc, fps, grids, frames, box, cw in rows:
        d.rectangle([MARGIN - 8, y - 6, W - MARGIN + 8, y + FRAME_H + 22], fill=ROW_BG)
        d.text((MARGIN, y + 6), cn, font=f_name, fill=ACCENT)
        d.text((MARGIN, y + 36), action, font=f_meta, fill=DIM)
        d.text((MARGIN, y + 58), "%d 帧 · %.0f fps" % (len(frames), fps), font=f_meta, fill=TXT)
        d.text((MARGIN, y + 80), "一个循环走 %.0f 格" % grids, font=f_meta, fill=DIM)
        d.text((MARGIN, y + 102), "每帧 %.2f 秒" % (1.0 / fps), font=f_meta, fill=DIM)

        x = MARGIN + LABEL_W
        for k, im in enumerate(frames):
            cell = im.crop(box).resize((cw, FRAME_H), Image.LANCZOS)
            sheet.paste(cell, (x, y), cell)
            d.rectangle([x, y, x + cw - 1, y + FRAME_H - 1], outline=(46, 68, 82))
            d.text((x + 4, y + FRAME_H + 2), "%02d" % k, font=f_num, fill=TXT)
            x += cw + GAP
        y += FRAME_H + 30

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    sheet.save(OUT)
    print("CYCLES %s (%dx%d)" % (OUT, W, H))
    return 0


if __name__ == "__main__":
    sys.exit(main())

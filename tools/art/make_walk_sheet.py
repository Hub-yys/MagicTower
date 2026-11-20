# -*- coding: utf-8 -*-
"""把四个方向的走路帧拼成一张对照图（docs/walk_frames.png）。

用法：
    PYTHONIOENCODING=utf-8 py -u tools/art/make_walk_sheet.py

为什么单独写一个脚本：帧图是给人看的验收物，不是游戏资源。
每次改了 assets/sprites/anim/ 下的帧，重跑一次就能刷新这张图。

排版规则：
  · 每个方向一行，行首写方向名 + 实际帧数 + 循环用到的帧数。
  · 所有帧共用**同一个裁切框**（取该方向全部帧 alpha 并集的包围盒），
    这样肉眼能直接看出脚底有没有上下漂、身体有没有左右晃。
  · 循环播放用到的帧用浅色描边标出来，之外的帧用灰底（说明它们是"备选"）。
"""

import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(os.path.dirname(HERE))
ANIM = os.path.join(PROJ, "assets", "sprites", "anim")
OUT = os.path.join(PROJ, "docs", "walk_frames.png")

# 方向 → (中文名, 循环实际用到的帧数, 播放 fps)
# 循环帧数与 scripts/board/board_view.gd 的 WALK_CYCLE_FRAMES 一致。
DIRS = [
    ("walk_down",  "向下", 7,  12.0),
    ("walk_up",    "向上", 6,  12.0),
    ("walk_left",  "向左", 12, 15.0),
    ("walk_right", "向右", 12, 15.0),
]

TARGET_H = 132          # 每帧内容的显示高度
PAD_X = 6               # 帧与帧的横向间距
PAD_Y = 10              # 行间距
LABEL_W = 268           # 行首文字区宽
MARGIN = 24
BG = (16, 26, 34)
ROW_BG = (22, 36, 47)
CYCLE_BG = (28, 52, 66)
TXT = (206, 226, 236)
TXT_DIM = (120, 148, 160)
ACCENT = (86, 200, 220)


def load_frames(action):
    out = []
    i = 0
    while True:
        p = os.path.join(ANIM, "%s_%03d.png" % (action, i))
        if not os.path.exists(p):
            break
        out.append((p, Image.open(p).convert("RGBA")))
        i += 1
    return out


def union_bbox(frames, pad=6):
    box = None
    for _p, im in frames:
        bb = im.getbbox()
        if bb is None:
            continue
        if box is None:
            box = list(bb)
        else:
            box[0] = min(box[0], bb[0])
            box[1] = min(box[1], bb[1])
            box[2] = max(box[2], bb[2])
            box[3] = max(box[3], bb[3])
    if box is None:
        return (0, 0, 256, 256)
    w, h = frames[0][1].size
    return (max(0, box[0] - pad), max(0, box[1] - pad),
            min(w, box[2] + pad), min(h, box[3] + pad))


def main():
    rows = []
    for action, cn, cyc, fps in DIRS:
        frames = load_frames(action)
        if not frames:
            print("skip %s（没有帧）" % action)
            continue
        rows.append((action, cn, cyc, fps, frames))

    if not rows:
        print("没有找到任何帧，检查 %s" % ANIM)
        return 1

    # 每行的帧数可能不同，画布按最多的那行定宽。
    max_cols = max(len(r[4]) for r in rows)
    cell_h = TARGET_H
    cell_w = 0
    for _a, _c, _cy, _f, frames in rows:
        bb = union_bbox(frames)
        cw = (bb[2] - bb[0]) * TARGET_H / float(bb[3] - bb[1])
        cell_w = max(cell_w, int(cw))

    W = MARGIN * 2 + LABEL_W + max_cols * (cell_w + PAD_X)
    H = MARGIN * 2 + 56 + len(rows) * (cell_h + PAD_Y + 22)

    sheet = Image.new("RGBA", (W, H), BG + (255,))
    d = ImageDraw.Draw(sheet)

    try:
        font = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 19)
        font_s = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 15)
        font_xs = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 13)
    except Exception:
        font = font_s = font_xs = ImageFont.load_default()

    d.text((MARGIN, MARGIN - 4), "深海魔塔 · 四方向走路帧", font=font, fill=TXT)
    d.text((MARGIN, MARGIN + 24),
           "每行共用同一裁切框（这样能直接看出脚底有没有飘）；亮边框 = 循环实际播放的帧",
           font=font_xs, fill=TXT_DIM)

    y = MARGIN + 56
    for action, cn, cyc, fps, frames in rows:
        bb = union_bbox(frames)
        cw_src, ch_src = bb[2] - bb[0], bb[3] - bb[1]
        col_w = int(cw_src * TARGET_H / float(ch_src))

        # 行底
        d.rectangle([MARGIN - 8, y - 4, W - MARGIN + 8, y + cell_h + 18], fill=ROW_BG)

        d.text((MARGIN, y + 6), cn, font=font, fill=ACCENT)
        d.text((MARGIN, y + 34), action, font=font_xs, fill=TXT_DIM)
        d.text((MARGIN, y + 54), "%d 帧 · 循环 %d 帧" % (len(frames), min(cyc, len(frames))),
               font=font_s, fill=TXT)
        d.text((MARGIN, y + 78), "%.0f fps · 一格走 %.2f 格" %
               (fps, (1.0 if action in ("walk_up", "walk_down") else 2.0) / 12.0 * 12.0),
               font=font_xs, fill=TXT_DIM)

        x = MARGIN + LABEL_W
        for idx, (_p, im) in enumerate(frames):
            cell = im.crop(bb).resize((col_w, cell_h), Image.LANCZOS)
            in_cycle = idx < cyc
            if not in_cycle:
                # 循环之外的帧压暗，提示"这些是备选，当前没播"
                d.rectangle([x, y, x + col_w - 1, y + cell_h - 1], fill=CYCLE_BG)
            sheet.alpha_composite(cell, (x, y))
            edge = ACCENT if in_cycle else (44, 62, 74)
            d.rectangle([x, y, x + col_w - 1, y + cell_h - 1], outline=edge)
            d.text((x + 3, y + cell_h + 2), "%02d" % idx, font=font_xs,
                   fill=TXT if in_cycle else (70, 92, 104))
            x += col_w + PAD_X

        y += cell_h + PAD_Y + 22

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    sheet.convert("RGB").save(OUT)
    print("SHEET %s (%dx%d)" % (OUT, W, H))
    total = sum(len(r[4]) for r in rows)
    print("帧总数=%d" % total)
    return 0


if __name__ == "__main__":
    sys.exit(main())

# -*- coding: utf-8 -*-
"""主角 + 怪物（14 张）的对照大图，供人工视觉复核。

用法：
    py preview_fish.py               # → tools/art/_fish_preview.png
    py preview_fish.py --zoom 6      # 每格放大倍数（默认 4 → 每格 192px）

版面（三层，方便逐条核验交付要求）：
    第一行  player_down / player_up / player_side       —— 主角三视图
    第二行  怪物 1~5（弱档 → 中档）
    第三行  怪物 6~10（中档 → 强档）
    第四行  全部 14 张缩到 48px 原尺寸 —— 检查「48px 下是否可辨识」

背景用**深海色**（不是灰色）：白边 / 糊边 / 背景残留在深底上最容易暴露。
"""

from __future__ import annotations

import argparse
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

APP_ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
SPRITE_DIR = os.path.join(APP_ROOT, "assets", "sprites")
OUT_PATH = os.path.join(HERE, "_fish_preview.png")

PLAYERS = ["player_down", "player_up", "player_side"]
WEAK = ["slime", "bat", "skeleton", "zombie", "orc"]
STRONG = ["golem", "wraith", "knight", "dragon", "boss"]
ALL = PLAYERS + WEAK + STRONG

# 深海底：直接用规范 §1 的「深海最暗 / 深海基色 / 地面砖受光」
BG = (10, 26, 36, 255)          # #0a1a24
CELL_BG = (22, 61, 74, 255)     # #163d4a
CHECKER = (31, 85, 102, 255)    # #1f5566
TEXT = (224, 244, 247, 255)     # #e0f4f7
TEXT_DIM = (143, 179, 189, 255)  # #8fb3bd
ACCENT = (127, 223, 208, 255)   # #7fdfd0
MISSING = (255, 93, 108, 255)   # #ff5d6c


def load_font(size):
    for path in (r"C:\Windows\Fonts\consola.ttf",
                 r"C:\Windows\Fonts\segoeui.ttf",
                 r"C:\Windows\Fonts\arial.ttf"):
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size)
            except Exception:
                continue
    return ImageFont.load_default()


ROWS = [
    ("PLAYER  (fat fish, 3 views)", PLAYERS),
    ("MONSTERS 1-5  (weak -> mid)", WEAK),
    ("MONSTERS 6-10  (mid -> strong)", STRONG),
]


def _cell(sheet, d, name, x, y, cell, zoom, font, label_col=TEXT,
          checker=True, outline_box=True):
    """画一格：底 → 棋盘（可选）→ 精灵 → 名字。"""
    if checker:
        d.rectangle([x - 4, y - 4, x + cell + 4, y + cell + 4], fill=CELL_BG)
        sq = max(6, zoom * 6)
        for by in range(y, y + cell, sq):
            for bx in range(x, x + cell, sq):
                if ((bx - x) // sq + (by - y) // sq) % 2 == 0:
                    d.rectangle([bx, by, min(bx + sq, x + cell) - 1,
                                 min(by + sq, y + cell) - 1], fill=CHECKER)
    path = os.path.join(SPRITE_DIR, name + ".png")
    if not os.path.exists(path):
        d.rectangle([x, y, x + cell, y + cell], outline=MISSING, width=3)
        d.text((x + 6, y + cell // 2), "MISSING", font=font, fill=MISSING)
        d.text((x, y + cell + 4), name, font=font, fill=MISSING)
        return
    sp = Image.open(path).convert("RGBA")
    if zoom != 1:
        # 放大用 NEAREST：像素边界一眼可见（检查糊边就靠它）
        sp = sp.resize((cell, cell), Image.NEAREST)
    sheet.alpha_composite(sp, (x, y))
    d.text((x, y + cell + 4), name, font=font, fill=label_col)


def build(zoom=4):
    cell = 48 * zoom
    pad = 14
    label_h = 22
    cw = cell + pad * 2
    ch = cell + pad * 2 + label_h
    cols = 5
    row_header = 26
    title_h = 40

    W = cols * cw + pad
    H = title_h + len(ROWS) * (row_header + ch) + ch + pad * 2
    sheet = Image.new("RGBA", (W, H), BG)
    d = ImageDraw.Draw(sheet)
    font = load_font(max(11, zoom * 3))
    head_font = load_font(14)
    title_font = load_font(21)
    tiny_font = load_font(10)

    d.text((pad, 10), "MagicTower  DEEPSEA  -  player + monsters  (14 sprites)   zoom=%dx"
           % zoom, font=title_font, fill=TEXT)

    # ---- 前三行：分组 + 放大 ----
    y = title_h
    for (title, names) in ROWS:
        d.text((pad, y), title, font=head_font, fill=ACCENT)
        y += row_header
        for k, name in enumerate(names):
            x = pad + k * cw
            _cell(sheet, d, name, x, y, cell, zoom, font)
        y += ch

    # ---- 最后一行：48px 原尺寸（检验真实可辨识度）----
    d.text((pad, y), "ACTUAL SIZE  48x48  (this is what the player sees)",
           font=head_font, fill=ACCENT)
    y += row_header
    small = 48
    for k, name in enumerate(ALL):
        x = pad + k * (small + pad // 2 + 8)
        d.rectangle([x - 3, y - 3, x + small + 3, y + small + 3], fill=CELL_BG)
        path = os.path.join(SPRITE_DIR, name + ".png")
        if os.path.exists(path):
            sheet.alpha_composite(Image.open(path).convert("RGBA"), (x, y))
        d.text((x - 2, y + small + 3), name.replace("player_", "p_")[:9],
               font=tiny_font, fill=TEXT_DIM)

    return sheet


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--zoom", type=int, default=4)
    ap.add_argument("--out", default=OUT_PATH)
    args = ap.parse_args()
    sheet = build(args.zoom)
    sheet.save(args.out)
    print("preview ->", args.out, sheet.size)
    missing = [n for n in ALL
               if not os.path.exists(os.path.join(SPRITE_DIR, n + ".png"))]
    if missing:
        print("!! MISSING:", ", ".join(missing))
        return 1
    print("all 14 sprites present.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

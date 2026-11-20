# -*- coding: utf-8 -*-
"""把全部精灵拼成一张对照大图，用于人工视觉复核。

用法：
    py preview.py                # 生成 _art_preview.png
    py preview.py --zoom 4       # 每格放大倍数（默认 4 → 每格 192px）
    py preview.py --only terrain # 只看某组

版面：每格 = 放大后的精灵 + 底部名字条；背景深灰，便于发现白边/糊边/残留。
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
PREVIEW_PATH = os.path.join(HERE, "_art_preview.png")

# 契约 §9 顺序：地形/物件 → 怪物 → 玩家
GROUPS = {
    "terrain": [
        "floor", "wall", "stairs_up", "stairs_down", "door_yellow", "door_blue",
        "door_red", "key_yellow", "key_blue", "key_red", "potion_red", "potion_blue",
        "gem_red", "gem_blue", "gold", "sword", "shield", "npc", "shop", "exit",
    ],
    "monster": [
        "slime", "bat", "skeleton", "zombie", "orc",
        "golem", "wraith", "knight", "dragon", "boss",
    ],
    "player": ["player_down", "player_up", "player_side"],
}
ALL_NAMES = [n for g in GROUPS.values() for n in g]

# 预览背景：深灰（与游戏内地面接近，白边/糊边一眼可见）
BG = (44, 46, 54, 255)
CELL_BG = (58, 61, 72, 255)
TILE_MARK = (86, 90, 104, 255)
TEXT_COL = (224, 228, 236, 255)
MISSING_COL = (198, 62, 62, 255)


def load_font(size):
    """尽量找一个能显示拉丁字母的字体，找不到就用默认位图字体。"""
    candidates = [
        r"C:\Windows\Fonts\consola.ttf",
        r"C:\Windows\Fonts\segoeui.ttf",
        r"C:\Windows\Fonts\arial.ttf",
    ]
    for path in candidates:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size)
            except Exception:
                continue
    return ImageFont.load_default()


def build(zoom=4, cols=7, only=None):
    names = []
    for g, ns in GROUPS.items():
        if only and only != g:
            continue
        names.extend(ns)
    if not names:
        names = ALL_NAMES

    cell = 48 * zoom
    pad = 10
    label_h = 20
    cw = cell + pad * 2
    ch = cell + pad * 2 + label_h
    rows = (len(names) + cols - 1) // cols

    title_h = 34
    W = cols * cw
    H = rows * ch + title_h
    sheet = Image.new("RGBA", (W, H), BG)
    d = ImageDraw.Draw(sheet)
    font = load_font(13)
    title_font = load_font(19)
    d.text((pad, 9), "MagicTower  sprites  (%d)  zoom=%dx" % (len(names), zoom),
           font=title_font, fill=TEXT_COL)

    # 棋盘格背景，方便看透明区
    for idx, name in enumerate(names):
        r, k = divmod(idx, cols)
        x = k * cw + pad
        y = title_h + r * ch + pad
        # 格底 + 32px 棋盘格
        d.rectangle([x - pad + 2, y - pad + 2, x + cell + pad - 2, y + cell + pad - 2],
                    fill=CELL_BG)
        sq = max(6, zoom * 6)
        for by in range(y, y + cell, sq):
            for bx in range(x, x + cell, sq):
                if ((bx - x) // sq + (by - y) // sq) % 2 == 0:
                    d.rectangle([bx, by, min(bx + sq, x + cell) - 1,
                                 min(by + sq, y + cell) - 1], fill=TILE_MARK)

        path = os.path.join(SPRITE_DIR, name + ".png")
        if not os.path.exists(path):
            d.rectangle([x, y, x + cell, y + cell], outline=MISSING_COL, width=3)
            d.text((x + 6, y + cell // 2), "MISSING", font=font, fill=MISSING_COL)
            d.text((x, y + cell + 4), name, font=font, fill=MISSING_COL)
            continue

        sp = Image.open(path).convert("RGBA")
        if zoom != 1:
            sp = sp.resize((cell, cell), Image.NEAREST)
        sheet.alpha_composite(sp, (x, y))
        d.text((x, y + cell + 4), name, font=font, fill=TEXT_COL)

    return sheet


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--zoom", type=int, default=4)
    ap.add_argument("--cols", type=int, default=7)
    ap.add_argument("--only", default=None, choices=list(GROUPS.keys()))
    ap.add_argument("--out", default=PREVIEW_PATH)
    args = ap.parse_args()
    sheet = build(args.zoom, args.cols, args.only)
    sheet.save(args.out)
    print("preview ->", args.out, sheet.size)


if __name__ == "__main__":
    main()

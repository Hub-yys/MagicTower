# -*- coding: utf-8 -*-
"""art-scene 的专属对照图 / 平铺测试图工具。

    py preview_scene.py                # 两张都生成
    py preview_scene.py --only atlas   # 只出 20 张对照大图
    py preview_scene.py --only tile    # 只出平铺测试图

产出（都写在 tools/art/ 下）：
    _scene_preview.png   20 张精灵的对照大图（放大 4× + 名字 + 深色底 + 棋盘格）
    _scene_tiletest.png  floor / wall 的 3×3（以及 5×5）无缝平铺测试图

**平铺测试图是这个文件存在的主要理由**：单看一张 48×48 的 tile 永远看不出接缝，
只有拼起来才知道。两张并排摆着，接缝立刻现形。
"""

from __future__ import annotations

import argparse
import os
import sys

from PIL import Image, ImageDraw, ImageFont

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

APP_ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
SPRITE_DIR = os.path.join(APP_ROOT, "assets", "sprites")

PREVIEW_OUT = os.path.join(HERE, "_scene_preview.png")
TILE_OUT = os.path.join(HERE, "_scene_tiletest.png")

# 契约 §3「地形 / 物件」清单 —— 与 order 一致，一个不多一个不少
NAMES = [
    "floor", "wall", "stairs_up", "stairs_down",
    "door_yellow", "door_blue", "door_red",
    "key_yellow", "key_blue", "key_red",
    "potion_red", "potion_blue", "gem_red", "gem_blue",
    "gold", "sword", "shield", "npc", "shop", "exit",
]

# 深色底：与游戏内海底环境接近，白边 / 糊边 / 背景残留一眼可见
BG = (10, 26, 36, 255)
CELL_BG = (18, 42, 54, 255)
CHECK = (26, 58, 74, 255)
TEXT = (224, 244, 247, 255)
TEXT_DIM = (143, 179, 189, 255)
TITLE = (127, 223, 208, 255)
MISSING = (255, 93, 108, 255)


def load_font(size):
    """找一个能显示**中文**的字体 —— 本项目的标题和说明都要用中文。"""
    for path in (r"C:\Windows\Fonts\msyh.ttc",
                 r"C:\Windows\Fonts\msyhl.ttc",
                 r"C:\Windows\Fonts\simhei.ttf",
                 r"C:\Windows\Fonts\Deng.ttf",
                 r"C:\Windows\Fonts\consola.ttf",
                 r"C:\Windows\Fonts\segoeui.ttf"):
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size)
            except Exception:
                continue
    return ImageFont.load_default()


def _draw_checker(d, x, y, cell, sq):
    """棋盘格底：透明区一眼能看出来（也方便发现「本该透明却有底色」）。"""
    d.rectangle([x, y, x + cell - 1, y + cell - 1], fill=CELL_BG)
    for by in range(0, cell, sq):
        for bx in range(0, cell, sq):
            if ((bx // sq) + (by // sq)) % 2 == 0:
                d.rectangle([x + bx, y + by,
                             min(x + bx + sq, x + cell) - 1,
                             min(y + by + sq, y + cell) - 1], fill=CHECK)


def build_atlas(zoom=4, cols=5):
    """20 张精灵的对照大图。zoom=4 → 每格 192px，与规范 §6 的要求一致。"""
    cell = 48 * zoom
    pad = 12
    label_h = 22
    cw = cell + pad * 2
    ch = cell + pad * 2 + label_h
    rows = (len(NAMES) + cols - 1) // cols
    title_h = 44

    W = cols * cw
    H = rows * ch + title_h
    sheet = Image.new("RGBA", (W, H), BG)
    d = ImageDraw.Draw(sheet)
    font = load_font(13)
    title_font = load_font(19)

    d.text((pad, 8), "MagicTower  深海地形 / 道具  (%d 张)  zoom=%dx"
           % (len(NAMES), zoom), font=title_font, fill=TITLE)
    d.text((pad, 28), "深色底 + 棋盘格；floor/wall 应铺满、其余应透明",
           font=font, fill=TEXT_DIM)

    for idx, name in enumerate(NAMES):
        r, k = divmod(idx, cols)
        x = k * cw + pad
        y = title_h + r * ch + pad
        _draw_checker(d, x, y, cell, max(6, zoom * 6))

        path = os.path.join(SPRITE_DIR, name + ".png")
        if not os.path.exists(path):
            d.rectangle([x, y, x + cell, y + cell], outline=MISSING, width=3)
            d.text((x + 8, y + cell // 2), "MISSING", font=font, fill=MISSING)
            d.text((x, y + cell + 5), name, font=font, fill=MISSING)
            continue

        sp = Image.open(path).convert("RGBA")
        # 平铺类用 NEAREST（要看真实像素），其它用 NEAREST 也一样 —— 都是 4 倍整放大
        sp = sp.resize((cell, cell), Image.NEAREST)
        sheet.alpha_composite(sp, (x, y))
        d.text((x, y + cell + 5), name, font=font, fill=TEXT)

    return sheet


def build_tiletest(zoom=4, n=3, tile_names=("floor", "wall")):
    """平铺测试：每种 tile 拼 n×n，**不留任何间距** —— 有缝就现形。

    n=3 是规范要求的；同时也会拼一版 5×5 放在右边，边界效应更容易看出来。
    """
    cell = 48
    big = cell * zoom
    pad = 16
    label_h = 26
    gap = 28

    panels = []
    for name in tile_names:
        path = os.path.join(SPRITE_DIR, name + ".png")
        if not os.path.exists(path):
            panels.append(None)
            continue
        sp = Image.open(path).convert("RGBA")
        for count in (n, 5):
            board = Image.new("RGBA", (cell * count, cell * count), BG)
            for ty in range(count):
                for tx in range(count):
                    board.alpha_composite(sp, (tx * cell, ty * cell))
            # 放大后再切块，避免放大造成的插值掩盖接缝
            board = board.resize((cell * count * zoom, cell * count * zoom),
                                 Image.NEAREST)
            panels.append((name, count, board))

    W = sum(p[2].width for p in panels if p) + gap * (len(panels) + 1)
    maxh = max((p[2].height for p in panels if p), default=big)
    H = maxh + pad * 2 + label_h + 34
    sheet = Image.new("RGBA", (W, H), BG)
    d = ImageDraw.Draw(sheet)
    font = load_font(13)
    title_font = load_font(19)
    d.text((pad, 8), "无缝平铺测试 —— floor / wall  3×3 与 5×5（按 NEAREST 放大 %d×）"
           % zoom, font=title_font, fill=TITLE)
    d.text((pad, H - 22),
           "接缝检查：砖缝网格应连续、无横向明暗带、无 1px 亮/暗竖线、无颜色跳变",
           font=font, fill=TEXT_DIM)

    x = gap
    for p in panels:
        if p is None:
            continue
        name, count, board = p
        y = 34 + pad
        sheet.alpha_composite(board, (x, y))
        d.text((x, y + board.height + 6), "%s  %d×%d" % (name, count, count),
               font=font, fill=TEXT)
        # 标出接缝位置（红点线），方便对着看
        for i in range(1, count):
            sx = x + i * cell * zoom
            for yy in range(y, y + board.height, 12):
                d.line([sx, yy, sx, min(yy + 5, y + board.height - 1)],
                       fill=(255, 93, 108, 110))
            sy = y + i * cell * zoom
            for xx in range(x, x + board.width, 12):
                d.line([xx, sy, min(xx + 5, x + board.width - 1), sy],
                       fill=(255, 93, 108, 110))
        x += board.width + gap

    return sheet


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--zoom", type=int, default=4)
    ap.add_argument("--only", default=None, choices=["atlas", "tile"])
    ap.add_argument("--sprites", default=None,
                    help="改从这个目录读精灵（默认 assets/sprites）")
    args = ap.parse_args()

    global SPRITE_DIR
    if args.sprites:
        SPRITE_DIR = args.sprites

    if args.only in (None, "atlas"):
        sheet = build_atlas(args.zoom)
        sheet.save(PREVIEW_OUT)
        print("atlas  ->", PREVIEW_OUT, sheet.size)
    if args.only in (None, "tile"):
        sheet = build_tiletest(args.zoom)
        sheet.save(TILE_OUT)
        print("tile   ->", TILE_OUT, sheet.size)


if __name__ == "__main__":
    main()

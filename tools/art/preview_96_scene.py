# -*- coding: utf-8 -*-
"""96×96 版本的对照图 / 平铺测试图工具。

    py preview_96_scene.py              # 两张都生成
    py preview_96_scene.py --only atlas
    py preview_96_scene.py --only tile

产出（都写在 tools/art/ 下）：
    _96_preview.png    30 张精灵的对照大图（放大 4× + 名字 + 深色底 + 棋盘格）
                       **底部另有一行 96px 原尺寸**，用来判断"玩家实际看到的清晰度"
    _96_tiletest.png   floor / wall 的 3×3 与 5×5 无缝平铺测试图

尺寸全部从 `core.SIZE` 派生，不写死尺寸。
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

import core  # noqa: E402

APP_ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
SPRITE_DIR = os.path.join(APP_ROOT, "assets", "sprites")

PREVIEW_OUT = os.path.join(HERE, "_96_preview.png")
TILE_OUT = os.path.join(HERE, "_96_tiletest.png")

NAMES = [
    # 地形 / 门
    "floor", "wall", "stairs_up", "stairs_down",
    "door_yellow", "door_blue", "door_red",
    # 钥匙 / 药水 / 宝石
    "key_yellow", "key_blue", "key_red",
    "potion_red", "potion_blue", "gem_red", "gem_blue",
    # 其它道具
    "gold", "sword", "shield", "npc", "shop", "exit",
    # 怪物（强度由弱到强）
    "slime", "bat", "skeleton", "zombie", "orc",
    "golem", "wraith", "knight", "dragon", "boss",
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


def _load(name):
    path = os.path.join(SPRITE_DIR, name + ".png")
    if not os.path.exists(path):
        return None
    return Image.open(path).convert("RGBA")


def build_atlas(zoom=4, cols=6):
    """30 张精灵的对照大图 + 底部一行 96px 原尺寸。

    zoom=4 → 每格 256px。最后一整行是 **1:1 原尺寸**（不放大），
    那才是玩家在棋盘上真正看到的清晰度。
    """
    S = core.SIZE
    cell = S * zoom
    pad = 10
    label_h = 20
    cw = cell + pad * 2
    ch = cell + pad * 2 + label_h
    rows = (len(NAMES) + cols - 1) // cols
    title_h = 46

    # ---- 原尺寸行的版面 ----
    strip_pad = 8
    strip_cell = S + strip_pad * 2 + 14
    strip_cols = min(len(NAMES), (cols * cw) // strip_cell)
    strip_rows = (len(NAMES) + strip_cols - 1) // strip_cols
    strip_h = strip_rows * strip_cell + 26

    W = cols * cw
    H = title_h + rows * ch + strip_h
    sheet = Image.new("RGBA", (W, H), BG)
    d = ImageDraw.Draw(sheet)
    font = load_font(13)
    title_font = load_font(19)
    small = load_font(11)

    d.text((pad, 6), "MagicTower  深海场景 + 怪物  (%d 张)  %d×%d  zoom=%dx"
           % (len(NAMES), S, S, zoom), font=title_font, fill=TITLE)
    d.text((pad, 28), "深色底 + 棋盘格；floor/wall 应铺满、其余应透明。"
                      "最下方一行是 %dpx 原尺寸（玩家实际看到的清晰度）。" % S,
           font=font, fill=TEXT_DIM)

    for idx, name in enumerate(NAMES):
        r, k = divmod(idx, cols)
        x = k * cw + pad
        y = title_h + r * ch + pad
        _draw_checker(d, x, y, cell, max(6, zoom * 8))
        sp = _load(name)
        if sp is None:
            d.rectangle([x, y, x + cell, y + cell], outline=MISSING, width=3)
            d.text((x + 8, y + cell // 2), "MISSING", font=font, fill=MISSING)
            d.text((x, y + cell + 5), name, font=font, fill=MISSING)
            continue
        sheet.alpha_composite(sp.resize((cell, cell), Image.NEAREST), (x, y))
        d.text((x, y + cell + 5), name, font=font, fill=TEXT)

    # ---- 原尺寸行 ----
    sy0 = title_h + rows * ch + 8
    d.text((pad, sy0 - 4), "%dpx 原尺寸（1:1，不放大）—— 检查清晰度 / 糊边 / 白边"
           % S, font=font, fill=TITLE)
    for idx, name in enumerate(NAMES):
        r, k = divmod(idx, strip_cols)
        x = k * strip_cell + strip_pad
        y = sy0 + 18 + r * strip_cell
        d.rectangle([x - 3, y - 3, x + S + 2, y + S + 2], fill=CELL_BG)
        sp = _load(name)
        if sp is None:
            continue
        sheet.alpha_composite(sp, (x, y))
        d.text((x - 2, y + S + 2), name, font=small, fill=TEXT_DIM)

    return sheet


def build_tiletest(zoom=3, tile_names=("floor", "wall")):
    """平铺测试：每种 tile 拼 3×3 与 5×5，**不留任何间距** —— 有缝就现形。"""
    S = core.SIZE
    pad = 16
    gap = 26

    panels = []
    for name in tile_names:
        sp = _load(name)
        if sp is None:
            continue
        for count in (3, 5):
            board = Image.new("RGBA", (S * count, S * count), BG)
            for ty in range(count):
                for tx in range(count):
                    board.alpha_composite(sp, (tx * S, ty * S))
            board = board.resize((S * count * zoom, S * count * zoom),
                                 Image.NEAREST)
            panels.append((name, count, board))

    W = sum(p[2].width for p in panels) + gap * (len(panels) + 1)
    maxh = max((p[2].height for p in panels), default=S * 5)
    H = maxh + pad * 2 + 30 + 26
    sheet = Image.new("RGBA", (W, H), BG)
    d = ImageDraw.Draw(sheet)
    font = load_font(13)
    title_font = load_font(19)
    d.text((pad, 8), "无缝平铺测试 —— floor / wall  3×3 与 5×5（NEAREST 放大 %d×，%dpx tile）"
           % (zoom, S), font=title_font, fill=TITLE)

    x = gap
    for (name, count, board) in panels:
        y = 36 + pad
        sheet.alpha_composite(board, (x, y))
        d.text((x, y + board.height + 6), "%s  %d×%d" % (name, count, count),
               font=font, fill=TEXT)
        # 接缝参考线（点线），方便对着看
        for i in range(1, count):
            sx = x + i * S * zoom
            for yy in range(y, y + board.height, 12):
                d.line([sx, yy, sx, min(yy + 5, y + board.height - 1)],
                       fill=(255, 93, 108, 110))
            sy = y + i * S * zoom
            for xx in range(x, x + board.width, 12):
                d.line([xx, sy, min(xx + 5, x + board.width - 1), sy],
                       fill=(255, 93, 108, 110))
        x += board.width + gap

    d.text((pad, H - 22),
           "接缝检查：砖纹应连续贯穿、无横向明暗带、无 1px 亮/暗线、无颜色跳变",
           font=font, fill=TEXT_DIM)
    return sheet


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--zoom", type=int, default=4)
    ap.add_argument("--only", default=None, choices=["atlas", "tile"])
    args = ap.parse_args()

    if args.only in (None, "atlas"):
        sheet = build_atlas(args.zoom)
        sheet.save(PREVIEW_OUT)
        print("atlas ->", PREVIEW_OUT, sheet.size)
    if args.only in (None, "tile"):
        sheet = build_tiletest()
        sheet.save(TILE_OUT)
        print("tile  ->", TILE_OUT, sheet.size)


if __name__ == "__main__":
    main()

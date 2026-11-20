# -*- coding: utf-8 -*-
"""鲸鱼娘主角三视图对照大图 —— 人工视觉复核专用（64×64 版）。

用法::

    py preview_chibi.py                 # → tools/art/_chibi_preview.png
    py preview_chibi.py --zoom 4
    py preview_chibi.py --no-ref        # 不并排参考图

版面（五层，逐条对应交付自检）：
    0. REFERENCE  并排放用户给的参考图（_ref_char.png），方便直接对照
    1. ZOOM       每张放大 N×（NEAREST —— 像素边界一眼可见，专查糊边/白边）
    2. SCENE      贴在**真实 floor + wall 平铺底图**上（查"和深海背景是否违和"）
    3. ACTUAL     **64px 原尺寸**行（玩家真正看到的尺寸 —— 可辨识度只能在这层判断）
    4. FIELD      3×3 拼一片 floor/wall（看主角在整屏里会不会糊进背景）
    另附 MASK 行：alpha 剪影（查背景残留 / 白边）

背景色一律用规范 §1 的深海值，不用灰色 —— 白边在深底上才暴露得快。
⚠️ 尺寸**不写死**：一律从 sprite 实际尺寸读，这样 48→64 迁移时本脚本不用改。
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
REF_PATH = os.path.join(HERE, "_ref_char.png")
OLD_REF_PATH = os.path.join(HERE, "_old64_strip.png")   # 归档的 64px 旧版（供对比）
OUT_PATH = os.path.join(HERE, "_chibi_preview.png")

# 游戏内实际显示尺寸（256px 源按此尺寸绘制，见 player.py 顶部注释）
DISPLAY_SIZE = 96

NAMES = ["player_down", "player_up", "player_side"]
LABEL = {"player_down": "down  (front: all 9 features)",
         "player_up": "up    (back: hair + headdress + fin ears)",
         "player_side": "side  (faces RIGHT, one eye)"}

# 规范 §1 深海色（预查看板和游戏内背景一致，才查得出"违和"）
BG = (10, 26, 36, 255)          # SEA_ABYSS  #0a1a24
PANEL = (22, 61, 74, 255)       # SEA_BASE   #163d4a
CHECKER = (31, 85, 102, 255)    # SEA_LIGHT  #1f5566
TEXT = (224, 244, 247, 255)     # #e0f4f7
TEXT_DIM = (143, 179, 189, 255)  # #8fb3bd
ACCENT = (127, 223, 208, 255)   # #7fdfd0
WARN = (255, 93, 108, 255)      # #ff5d6c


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


def _sprite(name):
    path = os.path.join(SPRITE_DIR, name + ".png")
    if not os.path.exists(path):
        return None
    return Image.open(path).convert("RGBA")


def sprite_size():
    """从实际文件读精灵边长（不写死 48/64 —— 迁移期也不会错）。"""
    for n in NAMES:
        im = _sprite(n)
        if im is not None:
            return im.size[0]
    return 64


def _checker_bg(d, x, y, cell, zoom, tile=6):
    d.rectangle([x - 4, y - 4, x + cell + 4, y + cell + 4], fill=PANEL)
    sq = max(6, tile * zoom // 2)
    for by in range(y, y + cell, sq):
        for bx in range(x, x + cell, sq):
            if ((bx - x) // sq + (by - y) // sq) % 2 == 0:
                d.rectangle([bx, by, min(bx + sq, x + cell) - 1,
                             min(by + sq, y + cell) - 1], fill=CHECKER)


def _tiles(base):
    """取真实的 floor / wall，拼成 2×2 的无缝底图。"""
    floor, wall = _sprite("floor"), _sprite("wall")
    if floor is None or wall is None:
        return None
    if floor.size[0] != base:
        floor = floor.resize((base, base), Image.LANCZOS)
        wall = wall.resize((base, base), Image.LANCZOS)
    out = Image.new("RGBA", (base * 2, base * 2), PANEL)
    for ty in range(2):
        for tx in range(2):
            out.alpha_composite(wall if (tx + ty) == 0 else floor,
                                (tx * base, ty * base))
    return out


def build(zoom=4, with_field=True, with_ref=True):
    S = sprite_size()
    cell = S * zoom
    pad = 16
    label_h = 26
    cw = cell + pad * 2
    ch = cell + pad * 2 + label_h
    cols = 3
    head_h = 28
    title_h = 46
    small_gap = 16
    ref_h = 300 if with_ref else 0

    H = title_h + ref_h
    H += head_h + ch                     # ZOOM
    H += head_h + S * 2 + 44             # SCENE
    H += head_h + S + 48                 # ACTUAL
    if os.path.exists(OLD_REF_PATH):
        H += head_h + 190 + 26           # OLD vs NEW 对比行
    if with_field:
        H += head_h + S * 3 + 36         # FIELD
    H += pad * 2 + 28                    # 脚注

    W = max(cols * cw + pad, 3 * (S + small_gap + 76) + pad * 2,
            (S * 3 + pad * 2 + 40))
    sheet = Image.new("RGBA", (W, H), BG)
    d = ImageDraw.Draw(sheet)
    title_font = load_font(22)
    head_font = load_font(15)
    font = load_font(max(11, zoom * 3))
    tiny = load_font(11)

    d.text((pad, 12), "MagicTower  WHALE-GIRL PLAYER  %dx%d   zoom=%dx" % (S, S, zoom),
           font=title_font, fill=TEXT)
    y = title_h

    # ---- 0) REFERENCE ----
    if with_ref:
        d.text((pad, y), "0) REFERENCE  (user-provided, all design follows this)",
               font=head_font, fill=ACCENT)
        y += head_h
        if os.path.exists(REF_PATH):
            ref = Image.open(REF_PATH).convert("RGBA")
            scale = ref_h / float(ref.size[1])
            rw = max(1, int(ref.size[0] * scale))
            d.rectangle([pad - 4, y - 4, pad + rw + 4, y + ref_h + 4], fill=PANEL)
            sheet.alpha_composite(ref.resize((rw, ref_h), Image.LANCZOS), (pad, y))
            d.text((pad + rw + 20, y + 10),
                   "9 features to restore:", font=head_font, fill=TEXT)
            feats = [
                "1 long fluffy blue curls",
                "2 white lace maid headdress",
                "3 white feathered fin ears",
                "4 single ahoge on top",
                "5 white lace apron + BLUE WHALE",
                "6 navy dress + lace hem + gold trim",
                "7 navy bow collar + gem",
                "8 chibi big eyes (blue, 2 highlights)",
                "9 white lace cuffs + navy sleeves",
            ]
            for k, f in enumerate(feats):
                d.text((pad + rw + 20, y + 36 + k * 20), f, font=tiny,
                       fill=TEXT if k != 4 else ACCENT)
            y += ref_h + 16

    # ---- 1) ZOOM ----
    d.text((pad, y), "1) ZOOM %dx NEAREST  (white fringe / blur / residue)" % zoom,
           font=head_font, fill=ACCENT)
    y += head_h
    for k, name in enumerate(NAMES):
        x = pad + k * cw
        _checker_bg(d, x, y, cell, zoom)
        sp = _sprite(name)
        if sp is None:
            d.rectangle([x, y, x + cell, y + cell], outline=WARN, width=3)
            d.text((x + 8, y + cell // 2), "MISSING", font=font, fill=WARN)
        else:
            sheet.alpha_composite(sp.resize((cell, cell), Image.NEAREST), (x, y))
        d.text((x, y + cell + 6), name, font=font, fill=TEXT)
        d.text((x, y + cell + 8 + zoom * 4), LABEL[name], font=tiny, fill=TEXT_DIM)
    y += ch

    # ---- 2) SCENE ----
    d.text((pad, y), "2) SCENE  on real floor/wall  (reads against deep sea?)",
           font=head_font, fill=ACCENT)
    y += head_h
    tiles = _tiles(S)
    for k, name in enumerate(NAMES):
        x = pad + k * cw
        if tiles is not None:
            d.rectangle([x - 4, y - 4, x + cell + 4, y + cell + 4], fill=PANEL)
            sheet.alpha_composite(tiles.resize((cell, cell), Image.NEAREST), (x, y))
        else:
            _checker_bg(d, x, y, cell, zoom)
        sp = _sprite(name)
        if sp is not None:
            sheet.alpha_composite(sp.resize((cell, cell), Image.NEAREST), (x, y))
        d.text((x, y + cell + 6), name + "  @scene", font=font, fill=TEXT)
    y += ch

    # ---- 3) ACTUAL SIZE ----
    d.text((pad, y), "3) ACTUAL SIZE %dx%d  (THIS is what the player sees)" % (S, S),
           font=head_font, fill=ACCENT)
    y += head_h
    for k, name in enumerate(NAMES):
        x = pad + k * (S + small_gap + 76)
        d.rectangle([x - 5, y - 5, x + S + 5, y + S + 5], fill=PANEL)
        sp = _sprite(name)
        if sp is not None:
            sheet.alpha_composite(sp, (x, y))
        d.text((x + S + 8, y + 10), name, font=tiny, fill=TEXT)
        d.text((x + S + 8, y + 28), "%dpx" % S, font=tiny, fill=TEXT_DIM)
    y += S + 48

    # ---- 3b) OLD vs NEW 三者对比（Lead 明确要求）----
    if os.path.exists(OLD_REF_PATH):
        d.text((pad, y), "3b) COMPARE   reference  |  NEW %dpx  |  OLD 64px" % S,
               font=head_font, fill=ACCENT)
        y += head_h
        # 参考图
        if os.path.exists(REF_PATH):
            ref = Image.open(REF_PATH).convert("RGBA")
            rh = 190
            rw = max(1, int(ref.size[0] * rh / float(ref.size[1])))
            d.rectangle([pad - 4, y - 4, pad + rw + 4, y + rh + 4], fill=PANEL)
            sheet.alpha_composite(ref.resize((rw, rh), Image.LANCZOS), (pad, y))
            d.text((pad, y + rh + 8), "reference", font=tiny, fill=TEXT_DIM)
        # 新版（放大到 190）
        x2 = pad + 250
        d.rectangle([x2 - 4, y - 4, x2 + 190 + 4, y + 190 + 4], fill=PANEL)
        nd = _sprite("player_down")
        if nd is not None:
            sheet.alpha_composite(nd.resize((190, 190), Image.NEAREST), (x2, y))
        d.text((x2, y + 198), "NEW %dpx" % S, font=tiny, fill=ACCENT)
        # 旧版（64px 放大到 190）
        x3 = x2 + 218
        d.rectangle([x3 - 4, y - 4, x3 + 190 + 4, y + 190 + 4], fill=PANEL)
        old = Image.open(OLD_REF_PATH).convert("RGBA")
        if old.size[0] > 64 * 3:      # 归档的是横排 3 张 → 取第一张
            old = old.crop((0, 0, old.size[1], old.size[1]))
        sheet.alpha_composite(old.resize((190, 190), Image.NEAREST), (x3, y))
        d.text((x3, y + 198), "OLD 64px", font=tiny, fill=TEXT_DIM)
        y += 190 + 26

    # ---- 3c) **256 原尺寸 vs 96 缩小版**（Lead 本轮的核心自检）----
    #  玩家实际看到的是 96px。如果 256→96 缩完变糊，那 256 就白画了。
    d.text((pad, y), "3c) %dpx SOURCE  vs  %dpx DISPLAY  (what the player actually sees)"
           % (S, DISPLAY_SIZE), font=head_font, fill=ACCENT)
    y += head_h
    nd = _sprite("player_down")
    if nd is not None:
        bh = 210
        # 左：256 原尺寸（NEAREST 放大，看笔触细节）
        d.rectangle([pad - 4, y - 4, pad + bh + 4, y + bh + 4], fill=PANEL)
        sheet.alpha_composite(nd.resize((bh, bh), Image.NEAREST), (pad, y))
        d.text((pad, y + bh + 8), "%dpx source" % S, font=tiny, fill=TEXT_DIM)
        # 中：缩到 96 再放大显示（模拟游戏内）
        x4 = pad + bh + 40
        d.rectangle([x4 - 4, y - 4, x4 + bh + 4, y + bh + 4], fill=PANEL)
        disp = nd.resize((DISPLAY_SIZE, DISPLAY_SIZE), Image.LANCZOS)
        sheet.alpha_composite(disp.resize((bh, bh), Image.LANCZOS), (x4, y))
        d.text((x4, y + bh + 8), "%dpx in-game display" % DISPLAY_SIZE,
               font=tiny, fill=ACCENT)
        # 右：96px 原尺寸（1:1，不加放大）
        x5 = x4 + bh + 40
        d.rectangle([x5 - 4, y - 4, x5 + DISPLAY_SIZE + 4, y + DISPLAY_SIZE + 4],
                    fill=PANEL)
        sheet.alpha_composite(disp, (x5, y))
        d.text((x5, y + DISPLAY_SIZE + 10), "1:1 actual", font=tiny, fill=TEXT)
    y += 210 + 30

    # ---- 4) FIELD ----
    if with_field:
        d.text((pad, y), "4) FIELD  3x3 tiles, player standing center",
               font=head_font, fill=ACCENT)
        y += head_h
        if tiles is not None:
            fx, fy = pad + 6, y
            sheet.alpha_composite(tiles.resize((S * 3, S * 3), Image.NEAREST), (fx, fy))
            sp = _sprite("player_down")
            if sp is not None:
                sheet.alpha_composite(sp, (fx + S, fy + S))
            d.text((fx + S * 3 + 16, fy + S + 8), "<- player_down at 1:1",
                   font=tiny, fill=TEXT_DIM)
        y += S * 3 + 36

    # ---- 脚注 ----
    d.text((pad, H - pad - 22),
           "CHECK: blue curls + white headdress + fin ears + WHITE APRON WITH WHALE readable "
           "at %dpx?  side must face RIGHT.  no white fringe." % S,
           font=tiny, fill=TEXT_DIM)

    return sheet


def alpha_mask_sheet(zoom=4):
    """剪影图：alpha 打成纯白贴深底，查背景残留与白边。"""
    S = sprite_size()
    cell = S * zoom
    pad = 12
    W = 3 * (cell + pad * 2)
    H = cell + pad * 2 + 30
    sheet = Image.new("RGBA", (W, H), BG)
    d = ImageDraw.Draw(sheet)
    font = load_font(12)
    for k, name in enumerate(NAMES):
        x = pad + k * (cell + pad * 2)
        y = pad + 20
        d.rectangle([x - 4, y - 4, x + cell + 4, y + cell + 4], fill=PANEL)
        sp = _sprite(name)
        if sp is not None:
            a = sp.getchannel("A").point(lambda v: 255 if v > 0 else 0)
            white = Image.merge("RGBA", (a, a, a, a))
            sheet.alpha_composite(white.resize((cell, cell), Image.NEAREST), (x, y))
            lo, hi = sp.getchannel("A").getextrema()
            d.text((x, y + cell + 4), "%s  alpha %d..%d" % (name, lo, hi),
                   font=font, fill=TEXT_DIM)
    d.text((pad, 2), "MASK (alpha silhouette) - no stray pixels outside body?",
           font=font, fill=ACCENT)
    return sheet


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--zoom", type=int, default=4)
    ap.add_argument("--out", default=OUT_PATH)
    ap.add_argument("--no-field", action="store_true")
    ap.add_argument("--no-ref", action="store_true")
    args = ap.parse_args()

    sheet = build(args.zoom, not args.no_field, not args.no_ref)
    sheet.save(args.out)
    mask_path = args.out.replace(".png", "_mask.png")
    alpha_mask_sheet(args.zoom).save(mask_path)
    print("preview ->", args.out, sheet.size)
    print("mask    ->", mask_path)

    missing = [n for n in NAMES if not os.path.exists(os.path.join(SPRITE_DIR, n + ".png"))]
    if missing:
        print("!! MISSING:", ", ".join(missing))
        return 1
    for n in NAMES:
        im = _sprite(n)
        print("  %-13s %s %s" % (n, im.size, im.mode))
    return 0


if __name__ == "__main__":
    sys.exit(main())

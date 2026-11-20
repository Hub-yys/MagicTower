# -*- coding: utf-8 -*-
"""10 只深海怪物（96×96）的对照图。

    py preview_monsters.py

产出 `_mon_preview.png`：
  * 上排：4× 放大 + 名字（看细节）
  * 下排：**96px 原尺寸**（看玩家实际看到的清晰度）
  * 右侧：**强度递进条**（把 10 只按 slime→boss 排在一条线上，检查曲线）

尺寸全部从 `core.SIZE` 派生。
"""

from __future__ import annotations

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
OUT = os.path.join(HERE, "_mon_preview.png")

# 槽位 → 深海生物（顺序即强度递进：1 最弱 → 10 塔主）
MONSTERS = [
    ("slime", "水母"), ("bat", "蝠鲼"), ("skeleton", "骨鱼"),
    ("zombie", "鹅颈藤壶"), ("orc", "龙虾"), ("golem", "寄居蟹"),
    ("wraith", "幽灵鱼"), ("knight", "螃蟹"), ("dragon", "鲨鱼"),
    ("boss", "深海鮟鱇"),
]

BG = (8, 22, 32, 255)
CELL_BG = (16, 38, 50, 255)
TEXT = (224, 244, 247, 255)
DIM = (143, 179, 189, 255)
TITLE = (127, 223, 208, 255)


def load_font(size):
    for p in (r"C:\Windows\Fonts\msyh.ttc", r"C:\Windows\Fonts\msyhl.ttc",
              r"C:\Windows\Fonts\simhei.ttf", r"C:\Windows\Fonts\Deng.ttf"):
        if os.path.exists(p):
            try:
                return ImageFont.truetype(p, size)
            except Exception:
                pass
    return ImageFont.load_default()


def main():
    S = core.SIZE
    zoom = 4
    D = S * zoom
    cols = 5
    rows = 2
    pad = 10
    label_h = 26
    cw = D + pad * 2
    ch = D + pad * 2 + label_h
    title_h = 48

    # 底部原尺寸行
    strip_cell = S + 10 + 16
    strip_h = strip_cell + 26

    W = cols * cw
    H = title_h + rows * ch + strip_h + 46
    sheet = Image.new("RGBA", (W, H), BG)
    d = ImageDraw.Draw(sheet)
    f = load_font(13)
    ft = load_font(20)
    fs = load_font(11)

    d.text((pad, 6), "MagicTower  深海怪物 %d 只  (%d×%d)  zoom=%d×"
           % (len(MONSTERS), S, S, zoom), font=ft, fill=TITLE)
    d.text((pad, 30), "上排＝4× 放大看细节；下方＝%dpx 原尺寸（玩家实际看到的）"
                      "；按 slime→boss 顺序即强度递进" % S, font=f, fill=DIM)

    for idx, (name, label) in enumerate(MONSTERS):
        r, k = divmod(idx, cols)
        x = k * cw + pad
        y = title_h + r * ch + pad
        d.rectangle([x, y, x + D - 1, y + D - 1], fill=CELL_BG)
        path = os.path.join(SPRITE_DIR, name + ".png")
        if os.path.exists(path):
            sp = Image.open(path).convert("RGBA").resize((D, D), Image.NEAREST)
            sheet.alpha_composite(sp, (x, y))
        d.text((x, y + D + 4), "%d. %s  (%s)" % (idx + 1, label, name),
               font=f, fill=TEXT)

    # ---- 原尺寸行 ----
    sy = title_h + rows * ch + 6
    d.text((pad, sy), "%dpx 原尺寸（1:1）—— 检查清晰度 / 糊边 / 白边" % S,
           font=f, fill=TITLE)
    for idx, (name, label) in enumerate(MONSTERS):
        x = idx * strip_cell + pad
        y = sy + 20
        d.rectangle([x - 3, y - 3, x + S + 2, y + S + 2], fill=CELL_BG)
        path = os.path.join(SPRITE_DIR, name + ".png")
        if os.path.exists(path):
            sheet.alpha_composite(Image.open(path).convert("RGBA"), (x, y))
        d.text((x - 2, y + S + 4), label, font=fs, fill=DIM)

    sheet.save(OUT)
    print("monsters ->", OUT, sheet.size)


if __name__ == "__main__":
    main()

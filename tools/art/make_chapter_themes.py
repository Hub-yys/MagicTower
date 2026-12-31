# -*- coding: utf-8 -*-
"""make_chapter_themes.py —— 为六章生成各自的地面/墙体主题贴图。

复用原版 floor/wall 的纹理细节做亮度底，再按各章调色板重新着色、叠加主题纹样：
  1 潮汐浅层  浅青海水 / 暖沙礁石 / 水纹与贝壳
  2 珊瑚回廊  粉橙珊瑚 / 紫色海葵 / 发光触须
  3 沉船墓场  腐木甲板 / 幽绿船壳 / 铁钉与锈迹
  4 深渊裂谷  深紫黑岩 / 橙红熔缝 / 热泉微光
  5 鲸骨王庭  冷蓝石碑 / 象牙巨骨 / 魂火与暗金纹
  6 海皇王座  黑曜石 / 金色王纹 / 白蓝强光

输出 assets/sprites/chapter/ch{1..6}_{floor,wall}.png（96×96，PNG）。
运行：python tools/art/make_chapter_themes.py
"""

import math
import os
import random
from PIL import Image, ImageDraw, ImageFilter, ImageOps

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SRC = os.path.join(ROOT, "assets", "sprites")
OUT = os.path.join(SRC, "chapter")
SZ = 96
SS = 4
BIG = SZ * SS


def hx(s):
    s = s.lstrip("#")
    return tuple(int(s[i:i + 2], 16) for i in (0, 2, 4))


THEMES = {
    1: {  # 潮汐浅层：暖亮、清透
        "floor": ("#165d6c", "#3fb7b4", "#c4f1df"),
        "wall": ("#0b3140", "#337b78", "#d6c995"),
        "glow": "#baf7ed",
        "decor": "#f7dca6",
    },
    2: {  # 珊瑚回廊：粉橙 + 紫
        "floor": ("#331d4d", "#8f3e8e", "#ffb27d"),
        "wall": ("#251438", "#632a72", "#ff8f88"),
        "glow": "#ffcf9d",
        "decor": "#74e0d4",
    },
    3: {  # 沉船墓场：腐木褐 + 幽绿
        "floor": ("#1d1914", "#543b29", "#b89b67"),
        "wall": ("#102521", "#2c5147", "#76b996"),
        "glow": "#7fe0a4",
        "decor": "#d8a75d",
    },
    4: {  # 深渊裂谷：黑紫 + 熔岩橙
        "floor": ("#100e1c", "#3a2058", "#ff9a57"),
        "wall": ("#090b14", "#292139", "#d44b52"),
        "glow": "#ff6a3d",
        "decor": "#ffc07a",
    },
    5: {  # 鲸骨王庭：冷蓝 + 象牙白
        "floor": ("#182538", "#526f8d", "#ede5ce"),
        "wall": ("#112033", "#3b506b", "#d9d6c2"),
        "glow": "#7fdfff",
        "decor": "#e8dcc2",
    },
    6: {  # 海皇王座：黑曜石 + 金 + 白蓝
        "floor": ("#100f19", "#332d46", "#ffd678"),
        "wall": ("#080912", "#21223e", "#ffd062"),
        "glow": "#d8f3ff",
        "decor": "#ffc44d",
    },
}


def base_gray(name):
    im = Image.open(os.path.join(SRC, name + ".png")).convert("RGB")
    im = im.resize((BIG, BIG), Image.Resampling.LANCZOS)
    return ImageOps.grayscale(im)


def colored(name, pal):
    dark, mid, hi = pal
    return ImageOps.colorize(base_gray(name), black=hx(dark), mid=hx(mid), white=hx(hi),
                             midpoint=104).convert("RGBA")


def overlay(img, alpha=190):
    return img.filter(ImageFilter.GaussianBlur(0.35)).convert("RGBA")


def scaled(points):
    return [(int(x * SS), int(y * SS)) for x, y in points]


def add_floor_motif(ch, img, rnd, th):
    ov = Image.new("RGBA", (BIG, BIG), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    glow = hx(th["glow"])
    decor = hx(th["decor"])
    dark = hx(th["wall"][0])
    if ch == 1:  # 水流弧线 + 小贝壳
        for i in range(4):
            y0 = 14 + i * 22 + rnd.randint(-3, 3)
            pts = [(4 + x * 1.0, y0 + 3.5 * math.sin(x / 11.0 + i * 0.8)) for x in range(0, 89, 3)]
            d.line(scaled(pts), fill=glow + (78,), width=max(1, SS // 2))
        for cx, cy in [(22, 69), (71, 23), (78, 77)]:
            r = 5.5
            d.pieslice(scaled([(cx - r, cy - r), (cx + r, cy + r)]), 205, 335, outline=decor + (180,), width=SS)
            for a in (-24, 0, 24):
                rad = math.radians(270 + a)
                d.line(scaled([(cx, cy), (cx + r * 0.92 * math.cos(rad), cy + r * 0.92 * math.sin(rad))]),
                       fill=decor + (166,), width=max(1, SS - 1))
    elif ch == 2:  # 珊瑚枝 + 荧光孢点
        for bx, by, ln, c in [(22, 70, 28, decor), (66, 24, 26, (255, 126, 139))]:
            d.line(scaled([(bx, by), (bx + 2, by - ln)]), fill=c + (172,), width=SS + 1)
            for k, (dx, dy) in enumerate([(4, -9), (-5, -14), (7, -21)]):
                d.line(scaled([(bx + 1, by - ln * 0.42 - k * 3), (bx + dx, by - ln * 0.42 - k * 3 + dy)]),
                       fill=c + (170,), width=SS - 1)
                d.ellipse(scaled([(bx + dx - 2.4, by - ln * 0.42 - k * 3 + dy - 2.4),
                                  (bx + dx + 2.4, by - ln * 0.42 - k * 3 + dy + 2.4)]), fill=glow + (165,))
        for _ in range(9):
            x, y = rnd.randint(9, 87), rnd.randint(9, 87)
            r = rnd.choice([1.0, 1.4, 1.8])
            d.ellipse(scaled([(x - r, y - r), (x + r, y + r)]), fill=glow + (150,))
    elif ch == 3:  # 木板缝、铁钉、霉绿
        for y in (26, 50, 74):
            d.line(scaled([(3, y + rnd.randint(-2, 2)), (93, y + rnd.randint(-2, 2))]),
                   fill=dark + (160,), width=SS)
        for y in (31, 55, 79):
            d.line(scaled([(6, y + rnd.randint(-1, 1)), (90, y + rnd.randint(-1, 1))]),
                   fill=decor + (44,), width=max(1, SS // 2))
        for cx, cy in [(16, 19), (79, 40), (33, 62), (76, 86)]:
            d.ellipse(scaled([(cx - 1.3, cy - 1.3), (cx + 1.3, cy + 1.3)]), fill=(44, 40, 34, 230))
            d.point(scaled([(cx + 0.8, cy + 0.8)]), fill=(227, 192, 122, 190))
        for x, y, r in [(56, 70, 7), (18, 47, 5)]:
            d.ellipse(scaled([(x - r, y - r * 0.6), (x + r, y + r * 0.6)]), fill=glow + (28,))
    elif ch == 4:  # 熔缝：折线发光 + 暗色裂纹
        for bx, by, dx, dy in [(12, 30, 32, 18), (61, 72, 25, -28), (47, 14, 27, 31)]:
            pts = [(bx, by)]
            px, py = bx, by
            for k in range(1, 5):
                px += dx / 4 + rnd.uniform(-3, 3)
                py += dy / 4 + rnd.uniform(-3, 3)
                pts.append((px, py))
            d.line(scaled(pts), fill=glow + (175,), width=SS)
            d.line(scaled(pts), fill=(255, 213, 132, 205), width=max(1, SS - 2))
            for k in (1, 3):
                sx, sy = pts[k]
                d.line(scaled([(sx, sy), (sx + rnd.choice([-7, 7]), sy + rnd.choice([-6, 6]))]),
                       fill=(255, 111, 67, 128), width=max(1, SS // 2))
    elif ch == 5:  # 骨肋拱线 + 魂火点
        for i in range(2):
            x0 = 19 + i * 50
            pts = [(x0 + 15 * math.sin(t * math.pi), 83 - t * 66) for t in [k / 14.0 for k in range(15)]]
            d.line(scaled(pts), fill=decor + (118,), width=SS + 1)
            d.line(scaled([(p[0] + 2, p[1]) for p in pts]), fill=(255, 255, 242, 72), width=max(1, SS // 2))
        for cx, cy in [(14, 24), (80, 65), (53, 20)]:
            d.ellipse(scaled([(cx - 2.3, cy - 2.3), (cx + 2.3, cy + 2.3)]), fill=glow + (170,))
            d.ellipse(scaled([(cx - 5.5, cy - 5.5), (cx + 5.5, cy + 5.5)]), outline=glow + (55,), width=SS // 2)
    elif ch == 6:  # 黑曜石金线菱纹 + 白蓝高光
        for cx, cy, r in [(25, 27, 10), (72, 73, 13), (74, 23, 7)]:
            pts = [(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)]
            d.line(scaled(pts + [pts[0]]), fill=decor + (160,), width=SS)
            d.line(scaled([(cx, cy - r * 0.5), (cx + r * 0.5, cy), (cx, cy + r * 0.5), (cx - r * 0.5, cy),
                           (cx, cy - r * 0.5)]), fill=glow + (100,), width=max(1, SS // 2))
        d.line(scaled([(5, 52), (91, 52)]), fill=decor + (56,), width=max(1, SS // 2))
    return overlay(Image.alpha_composite(img, ov), 0)


def add_wall_motif(ch, img, rnd, th):
    ov = Image.new("RGBA", (BIG, BIG), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    glow = hx(th["glow"])
    decor = hx(th["decor"])
    dark = hx(th["wall"][0])
    if ch == 1:  # 浅滩礁石：水珠、沙纹、贝壳
        for y in (22, 47, 72):
            pts = [(4 + x, y + 2.0 * math.sin(x / 8.0 + y)) for x in range(0, 89, 4)]
            d.line(scaled(pts), fill=decor + (80,), width=max(1, SS // 2))
        for cx, cy in [(24, 33), (68, 20), (76, 68), (34, 78)]:
            d.ellipse(scaled([(cx - 3.2, cy - 3.2), (cx + 3.2, cy + 3.2)]), outline=glow + (145,), width=SS)
            d.ellipse(scaled([(cx - 1.2, cy - 1.2), (cx + 1.2, cy + 1.2)]), fill=(236, 252, 244, 210))
    elif ch == 2:  # 海葵触手与珊瑚簇
        for i in range(7):
            x = 14 + i * 11
            top = 22 + rnd.randint(-8, 7)
            pts = [(x + 5 * math.sin(t * math.pi), 82 - t * (82 - top)) for t in [k / 10.0 for k in range(11)]]
            d.line(scaled(pts), fill=(255, 148, 151, 120), width=SS + 1)
            d.ellipse(scaled([(pts[-1][0] - 2.4, pts[-1][1] - 2.4), (pts[-1][0] + 2.4, pts[-1][1] + 2.4)]),
                      fill=glow + (185,))
        for cx, cy in [(27, 57), (72, 65)]:
            d.ellipse(scaled([(cx - 7, cy - 4), (cx + 7, cy + 4)]), fill=(207, 76, 128, 75))
    elif ch == 3:  # 锈铁铆钉与破裂木板
        for y in (30, 59):
            d.line(scaled([(6, y), (90, y + rnd.randint(-2, 2))]), fill=dark + (180,), width=SS + 1)
        for cx, cy in [(15, 16), (47, 16), (80, 16), (15, 78), (48, 78), (82, 78)]:
            d.ellipse(scaled([(cx - 2.0, cy - 2.0), (cx + 2.0, cy + 2.0)]), fill=decor + (200,))
            d.ellipse(scaled([(cx - 0.9, cy - 0.9), (cx + 0.9, cy + 0.9)]), fill=(27, 34, 31, 220))
        for x0, y0 in [(52, 39), (19, 61)]:
            d.line(scaled([(x0, y0), (x0 + 19, y0 - 5), (x0 + 24, y0 + 2)]), fill=glow + (100,), width=max(1, SS // 2))
    elif ch == 4:  # 玄武岩断缝 + 岩浆裂缝
        for x0, y0, pts in [(15, 19, [(0, 0), (10, 13), (7, 27), (21, 37)]),
                            (67, 61, [(0, 0), (-9, 11), (-6, 21), (-17, 30)])]:
            p = [(x0 + a, y0 + b) for a, b in pts]
            d.line(scaled(p), fill=glow + (185,), width=SS + 1)
            d.line(scaled(p), fill=(255, 191, 112, 190), width=max(1, SS // 2))
        for cx, cy in [(78, 24), (24, 72), (52, 49)]:
            d.ellipse(scaled([(cx - 2.5, cy - 2.5), (cx + 2.5, cy + 2.5)]), outline=(255, 137, 77, 115), width=SS)
    elif ch == 5:  # 象牙肋柱 + 魂火徽记
        for x0 in (28, 68):
            pts = [(x0 + 7 * math.sin(t * math.pi * 0.8), 87 - t * 76) for t in [k / 12.0 for k in range(13)]]
            d.line(scaled(pts), fill=decor + (165,), width=SS + 2)
            d.line(scaled([(p[0] + 2, p[1] - 1) for p in pts]), fill=(255, 253, 234, 88), width=max(1, SS // 2))
        for cx, cy in [(48, 30), (16, 62), (80, 65)]:
            pts = [(cx, cy - 5), (cx + 3, cy), (cx, cy + 5), (cx - 3, cy)]
            d.line(scaled(pts + [pts[0]]), fill=glow + (190,), width=SS)
    elif ch == 6:  # 王座黑曜石金边 + 冠形纹
        for cx in (24, 72):
            pts = [(cx - 12, 62), (cx - 12, 40), (cx - 7, 49), (cx, 31), (cx + 7, 49), (cx + 12, 40), (cx + 12, 62)]
            d.line(scaled(pts + [pts[0]]), fill=decor + (180,), width=SS + 1)
            d.ellipse(scaled([(cx - 2.6, 51), (cx + 2.6, 56.2)]), fill=glow + (155,))
        for y in (16, 80):
            d.line(scaled([(5, y), (91, y)]), fill=decor + (88,), width=SS)
            for x in range(13, 91, 18):
                d.line(scaled([(x, y - 3), (x + 4, y), (x, y + 3), (x - 4, y), (x, y - 3)]),
                       fill=glow + (82,), width=max(1, SS // 2))
    return Image.alpha_composite(img, ov)


def main():
    os.makedirs(OUT, exist_ok=True)
    for ch in range(1, 7):
        th = THEMES[ch]
        rnd = random.Random(8800 + ch)
        fl = colored("floor", th["floor"])
        fl = add_floor_motif(ch, fl, rnd, th)
        fl = fl.resize((SZ, SZ), Image.Resampling.LANCZOS).convert("RGB")
        fl.save(os.path.join(OUT, "ch%d_floor.png" % ch))
        rnd = random.Random(9900 + ch)
        wl = colored("wall", th["wall"])
        wl = add_wall_motif(ch, wl, rnd, th)
        wl = wl.resize((SZ, SZ), Image.Resampling.LANCZOS).convert("RGB")
        wl.save(os.path.join(OUT, "ch%d_wall.png" % ch))
        print("  ch%d floor/wall -> %s" % (ch, OUT))
    print("CHAPTER_THEMES_GEN=OK")


if __name__ == "__main__":
    main()

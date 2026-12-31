# -*- coding: utf-8 -*-
"""2.0 Phase 2 扩充武器库（15 把新武器 + 1 枚海魂扩容珠）256x256 图标生成器。"""

from __future__ import annotations

import math
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

OUT_DIR = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", "..", "assets", "sprites"))
SHOT_OUT = r"C:\Users\86176\.gemini\antigravity\brain\08750dda-b846-48ae-8f42-f99b015e74e0\scratch\weapons_v2_sheet.png"

OUTLINE = (12, 24, 34, 255)
S = 512.0 / 96.0


class Canvas:
    def __init__(self) -> None:
        self.img = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
        self.draw = ImageDraw.Draw(self.img, "RGBA")

    def _p(self, x: float, y: float):
        return (x * S, y * S)

    def poly(self, pts, fill, outline=None, width: float = 0.0):
        spts = [self._p(x, y) for x, y in pts]
        self.draw.polygon(spts, fill=fill)
        if outline is not None and width > 0:
            closed = spts + [spts[0]]
            self.draw.line(closed, fill=outline, width=max(2, int(round(width * S))), joint="curve")

    def circle(self, cx: float, cy: float, r: float, fill, outline=None, width: float = 0.0):
        x0, y0 = (cx - r) * S, (cy - r) * S
        x1, y1 = (cx + r) * S, (cy + r) * S
        self.draw.ellipse([x0, y0, x1, y1], fill=fill,
                          outline=outline if (outline is not None and width > 0) else None,
                          width=max(2, int(round(width * S))) if width > 0 else 0)


def star_pts(cx: float, cy: float, r_out: float, r_in: float, n: int):
    pts = []
    for i in range(n * 2):
        ang = -math.pi * 0.5 + i * math.pi / n
        r = r_out if (i % 2 == 0) else r_in
        pts.append((cx + math.cos(ang) * r, cy + math.sin(ang) * r))
    return pts


def _rot(pts, cx, cy, deg):
    rad = math.radians(deg)
    ca, sa = math.cos(rad), math.sin(rad)
    out = []
    for x, y in pts:
        dx, dy = x - cx, y - cy
        out.append((cx + dx * ca - dy * sa, cy + dx * sa + dy * ca))
    return out


def _glow(c: Canvas, cx: float, cy: float, rx: float, ry: float, col, alpha: float, blur: float = 6.0):
    layer = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer, "RGBA")
    d.ellipse([(cx - rx) * S, (cy - ry) * S, (cx + rx) * S, (cy + ry) * S],
              fill=(col[0], col[1], col[2], int(255 * alpha)))
    layer = layer.filter(ImageFilter.GaussianBlur(blur * 3.0))
    c.img = Image.alpha_composite(c.img, layer)
    c.draw = ImageDraw.Draw(c.img, "RGBA")


def _poly(c: Canvas, pts, fill, outline=OUTLINE, ow=3.2):
    if ow > 0:
        c.poly(pts, fill, outline=outline, width=ow)
    else:
        c.poly(pts, fill)


def _sparkle(c: Canvas, x: float, y: float, r: float, col=(235, 252, 255)):
    pts = star_pts(x, y, r, r * 0.28, 4)
    c.poly(pts, (*col, 240))


def _make_canvas() -> Canvas:
    return Canvas()


# ---- 1. 霜月细剑 sword_frost ----
def draw_sword_frost() -> Canvas:
    c = _make_canvas()
    cx, cy = 48.0, 48.0
    _glow(c, 52, 42, 34, 34, (110, 232, 255), 0.34, 8.0)
    # 细长冰晶刺剑（斜 45°）
    blade = _rot([(48, 8), (52.5, 18), (51.5, 62), (44.5, 62), (43.5, 18)], cx, cy, 42)
    blade_hi = _rot([(48, 10), (51.2, 18), (50.2, 60), (48, 60)], cx, cy, 42)
    _poly(c, blade, (145, 236, 255, 255), OUTLINE, 2.8)
    _poly(c, blade_hi, (226, 252, 255, 255), ow=0)
    # 霜月护手（新月弯弧）
    guard = _rot([(32, 58), (38, 64), (58, 64), (64, 58), (56, 68), (40, 68)], cx, cy, 42)
    _poly(c, guard, (76, 178, 224, 255), OUTLINE, 2.6)
    grip = _rot([(45.5, 66), (50.5, 66), (50.5, 80), (45.5, 80)], cx, cy, 42)
    _poly(c, grip, (38, 66, 98, 255), OUTLINE, 2.4)
    pom = _rot([(48, 83)], cx, cy, 42)[0]
    c.circle(pom[0], pom[1], 5.2, (140, 235, 255, 255), outline=OUTLINE, width=2.4)
    _sparkle(c, 71, 22, 6.2)
    _sparkle(c, 58, 34, 4.0)
    return c


# ---- 2. 深渊巨剑 sword_abyss ----
def draw_sword_abyss() -> Canvas:
    c = _make_canvas()
    cx, cy = 48.0, 48.0
    _glow(c, 50, 46, 38, 38, (88, 130, 255), 0.36, 9.0)
    # 阔刃重剑
    blade = _rot([(48, 6), (59, 20), (57, 62), (39, 62), (37, 20)], cx, cy, 42)
    blade_l = _rot([(48, 8), (48, 60), (40.5, 60), (39, 21)], cx, cy, 42)
    core_vein = _rot([(48, 15), (51, 24), (50, 56), (46, 56), (45, 24)], cx, cy, 42)
    _poly(c, blade, (74, 108, 168, 255), OUTLINE, 3.2)
    _poly(c, blade_l, (132, 178, 232, 255), ow=0)
    _poly(c, core_vein, (72, 234, 255, 255), ow=0)
    # 重型骨翼护手
    guard = _rot([(28, 59), (40, 56), (56, 56), (68, 59), (60, 69), (36, 69)], cx, cy, 42)
    _poly(c, guard, (218, 168, 72, 255), OUTLINE, 2.8)
    grip = _rot([(44.5, 68), (51.5, 68), (51.5, 84), (44.5, 84)], cx, cy, 42)
    _poly(c, grip, (46, 34, 62, 255), OUTLINE, 2.6)
    gem = _rot([(48, 63)], cx, cy, 42)[0]
    c.circle(gem[0], gem[1], 4.8, (112, 244, 255, 255), outline=OUTLINE, width=2.0)
    _sparkle(c, 74, 20, 6.5, (180, 248, 255))
    return c


# ---- 3. 海光法杖 staff_arcane ----
def draw_staff_arcane() -> Canvas:
    c = _make_canvas()
    cx, cy = 48.0, 48.0
    orb_p = _rot([(48, 20)], cx, cy, 38)[0]
    _glow(c, orb_p[0], orb_p[1], 24, 24, (148, 198, 255), 0.45, 8.0)
    shaft = _rot([(45.5, 26), (50.5, 26), (51.5, 86), (44.5, 86)], cx, cy, 38)
    _poly(c, shaft, (94, 134, 168, 255), OUTLINE, 2.8)
    # 杖头月牙托座
    cradle = _rot([(35, 19), (41, 29), (55, 29), (61, 19), (55, 34), (41, 34)], cx, cy, 38)
    _poly(c, cradle, (224, 184, 92, 255), OUTLINE, 2.6)
    c.circle(orb_p[0], orb_p[1], 11.5, (112, 224, 255, 255), outline=OUTLINE, width=2.8)
    c.circle(orb_p[0] - 3.0, orb_p[1] - 3.0, 5.2, (232, 252, 255, 255))
    _sparkle(c, orb_p[0] + 12, orb_p[1] - 10, 5.5)
    return c


# ---- 4. 雷鳗魔杖 staff_storm ----
def draw_staff_storm() -> Canvas:
    c = _make_canvas()
    cx, cy = 48.0, 48.0
    tip = _rot([(48, 18)], cx, cy, 38)[0]
    _glow(c, tip[0], tip[1], 26, 26, (196, 128, 255), 0.45, 8.0)
    shaft = _rot([(45.5, 28), (50.5, 28), (50.5, 84), (45.5, 84)], cx, cy, 38)
    _poly(c, shaft, (74, 58, 128, 255), OUTLINE, 2.8)
    # 闪电分叉杖首
    bolt = _rot([(48, 8), (57, 17), (50, 21), (59, 30), (45, 29), (49, 22), (39, 17)], cx, cy, 38)
    _poly(c, bolt, (255, 226, 86, 255), OUTLINE, 2.6)
    c.circle(tip[0], tip[1] + 2, 7.2, (194, 134, 255, 255), outline=OUTLINE, width=2.4)
    _sparkle(c, tip[0] + 14, tip[1] - 4, 5.8, (255, 244, 150))
    _sparkle(c, tip[0] - 12, tip[1] + 10, 4.2, (218, 168, 255))
    return c


# ---- 5. 漩涡权杖 staff_vortex ----
def draw_staff_vortex() -> Canvas:
    c = _make_canvas()
    cx, cy = 48.0, 48.0
    head = _rot([(48, 22)], cx, cy, 35)[0]
    _glow(c, head[0], head[1], 28, 28, (96, 164, 255), 0.45, 8.5)
    shaft = _rot([(44.5, 32), (51.5, 32), (52, 86), (44, 86)], cx, cy, 35)
    _poly(c, shaft, (52, 76, 118, 255), OUTLINE, 2.8)
    # 漩涡海螺权杖头
    c.circle(head[0], head[1], 15.0, (44, 98, 166, 255), outline=OUTLINE, width=3.0)
    c.circle(head[0], head[1], 10.2, (98, 198, 255, 255), outline=OUTLINE, width=2.0)
    c.circle(head[0], head[1], 5.2, (206, 246, 255, 255))
    # 环绕流光弧
    for ang in (20, 140, 260):
        px = head[0] + math.cos(math.radians(ang)) * 14.5
        py = head[1] + math.sin(math.radians(ang)) * 14.5
        c.circle(px, py, 3.4, (226, 178, 255, 255), outline=OUTLINE, width=1.6)
    _sparkle(c, head[0] + 15, head[1] - 12, 5.2)
    return c


# ---- 6. 珊瑚长棍 rod_coral ----
def draw_rod_coral() -> Canvas:
    c = _make_canvas()
    cx, cy = 48.0, 48.0
    _glow(c, 48, 48, 34, 34, (255, 142, 112), 0.30, 8.0)
    rod = _rot([(44, 10), (52, 10), (52, 86), (44, 86)], cx, cy, 42)
    _poly(c, rod, (232, 116, 98, 255), OUTLINE, 3.0)
    for y in (16, 32, 64, 80):
        band = _rot([(42.5, y - 3), (53.5, y - 3), (53.5, y + 3), (42.5, y + 3)], cx, cy, 42)
        _poly(c, band, (242, 198, 92, 255), OUTLINE, 2.2)
    _sparkle(c, 72, 24, 5.2, (255, 232, 175))
    return c


# ---- 7. 盘龙定海棍 rod_dragon ----
def draw_rod_dragon() -> Canvas:
    c = _make_canvas()
    cx, cy = 48.0, 48.0
    _glow(c, 48, 48, 38, 38, (255, 198, 66), 0.40, 9.0)
    rod = _rot([(43.5, 7), (52.5, 7), (52.5, 89), (43.5, 89)], cx, cy, 42)
    _poly(c, rod, (186, 48, 46, 255), OUTLINE, 3.2)
    # 两端鎏金定海箍
    for y0, y1 in ((7, 20), (76, 89)):
        cap = _rot([(41.5, y0), (54.5, y0), (54.5, y1), (41.5, y1)], cx, cy, 42)
        _poly(c, cap, (250, 204, 72, 255), OUTLINE, 2.8)
    # 盘绕金龙纹
    for idx in range(5):
        y = 26 + idx * 10.5
        coil = _rot([(40, y), (56, y + 5), (56, y + 9), (40, y + 4)], cx, cy, 42)
        _poly(c, coil, (255, 222, 108, 255), OUTLINE, 1.8)
    _sparkle(c, 76, 20, 6.8, (255, 242, 156))
    _sparkle(c, 22, 74, 5.4, (255, 230, 130))
    return c


# ---- 8. 双节鲸骨棍 rod_whale ----
def draw_rod_whale() -> Canvas:
    c = _make_canvas()
    _glow(c, 48, 48, 34, 34, (198, 236, 255), 0.30, 8.0)
    # 铁链连接弧
    for i in range(6):
        t = i / 5.0
        lx = 34 + t * 28
        ly = 24 - math.sin(t * math.pi) * 10
        c.circle(lx, ly, 4.2, (132, 166, 192, 255), outline=OUTLINE, width=2.0)
    # 左鲸骨节
    left_rod = _rot([(24, 24), (34, 24), (34, 78), (24, 78)], 29, 51, 14)
    right_rod = _rot([(62, 24), (72, 24), (72, 78), (62, 78)], 67, 51, -14)
    _poly(c, left_rod, (226, 238, 246, 255), OUTLINE, 3.0)
    _poly(c, right_rod, (226, 238, 246, 255), OUTLINE, 3.0)
    # 海蓝缠柄
    lg = _rot([(23.5, 58), (34.5, 58), (34.5, 74), (23.5, 74)], 29, 51, 14)
    rg = _rot([(61.5, 58), (72.5, 58), (72.5, 74), (61.5, 74)], 67, 51, -14)
    _poly(c, lg, (58, 164, 212, 255), OUTLINE, 2.2)
    _poly(c, rg, (58, 164, 212, 255), OUTLINE, 2.2)
    _sparkle(c, 48, 16, 5.0)
    return c


# ---- 9. 锯齿回旋镖 dagger_boomerang ----
def draw_dagger_boomerang() -> Canvas:
    c = _make_canvas()
    _glow(c, 48, 48, 34, 34, (74, 226, 138), 0.34, 8.0)
    pts = [
        (16, 30), (34, 20), (62, 24), (80, 42), (76, 76),
        (60, 74), (60, 48), (44, 38), (22, 42),
    ]
    _poly(c, pts, (62, 186, 132, 255), OUTLINE, 3.0)
    edge = [(18, 30), (35, 22), (61, 26), (77, 43), (74, 72), (68, 69), (68, 44), (54, 32), (34, 29)]
    _poly(c, edge, (182, 252, 212, 255), ow=0)
    c.circle(55, 36, 5.0, (245, 206, 86, 255), outline=OUTLINE, width=2.0)
    _sparkle(c, 74, 34, 5.5, (192, 255, 210))
    return c


# ---- 10. 影鳞苦无 dagger_kunai ----
def draw_dagger_kunai() -> Canvas:
    c = _make_canvas()
    _glow(c, 50, 44, 32, 32, (82, 242, 178), 0.34, 8.0)
    # 扇形三枚苦无（一眼看出 3 发齐射）
    for deg, dx, dy, col in (
        (-24, -10, 4, (56, 138, 132, 255)),
        (24, 10, 6, (56, 138, 132, 255)),
        (0, 0, -2, (86, 224, 172, 255)),
    ):
        cx, cy = 48.0 + dx, 48.0 + dy
        blade = _rot([(cx, cy - 30), (cx + 9, cy - 4), (cx, cy + 8), (cx - 9, cy - 4)], cx, cy, deg)
        handle = _rot([(cx - 2.5, cy + 8), (cx + 2.5, cy + 8), (cx + 2.5, cy + 22), (cx - 2.5, cy + 22)], cx, cy, deg)
        _poly(c, blade, col, OUTLINE, 2.6)
        _poly(c, handle, (36, 54, 68, 255), OUTLINE, 2.0)
        ring = _rot([(cx, cy + 26)], cx, cy, deg)[0]
        c.circle(ring[0], ring[1], 5.2, (224, 196, 98, 255), outline=OUTLINE, width=2.2)
        c.circle(ring[0], ring[1], 2.2, (16, 36, 48, 255))
    _sparkle(c, 48, 16, 5.2)
    return c


# ---- 11. 舰载手炮 cannon_hand ----
def draw_cannon_hand() -> Canvas:
    c = _make_canvas()
    _glow(c, 68, 34, 24, 24, (255, 148, 56), 0.42, 8.0)
    # 粗壮黄铜舰炮筒
    barrel = _rot([(24, 34), (72, 28), (74, 54), (24, 50)], 48, 44, -22)
    _poly(c, barrel, (62, 78, 96, 255), OUTLINE, 3.2)
    muzzle = _rot([(68, 25), (78, 25), (78, 57), (68, 57)], 48, 44, -22)
    _poly(c, muzzle, (228, 172, 68, 255), OUTLINE, 2.8)
    band = _rot([(44, 31), (52, 31), (52, 53), (44, 53)], 48, 44, -22)
    _poly(c, band, (228, 172, 68, 255), OUTLINE, 2.2)
    # 木质握柄
    stock = [(18, 54), (36, 50), (34, 76), (20, 74)]
    _poly(c, stock, (132, 82, 46, 255), OUTLINE, 2.8)
    # 炮口火花
    c.circle(76, 28, 7.5, (255, 138, 42, 255))
    c.circle(76, 28, 4.0, (255, 242, 168, 255))
    return c


# ---- 12. 迫击海雷筒 cannon_mortar ----
def draw_cannon_mortar() -> Canvas:
    c = _make_canvas()
    _glow(c, 58, 30, 28, 28, (255, 112, 44), 0.42, 8.5)
    # 底座支架
    base = [(18, 76), (78, 76), (72, 64), (24, 64)]
    _poly(c, base, (112, 72, 44, 255), OUTLINE, 3.0)
    # 仰角重迫击炮管
    tube = _rot([(34, 22), (62, 22), (60, 70), (36, 70)], 48, 48, 26)
    _poly(c, tube, (54, 66, 82, 255), OUTLINE, 3.2)
    rim = _rot([(31, 18), (65, 18), (65, 27), (31, 27)], 48, 48, 26)
    _poly(c, rim, (236, 178, 66, 255), OUTLINE, 2.8)
    # 炮口探出的炽热海雷
    mine = _rot([(48, 13)], 48, 48, 26)[0]
    c.circle(mine[0], mine[1], 9.5, (238, 86, 46, 255), outline=OUTLINE, width=2.6)
    c.circle(mine[0] - 2.5, mine[1] - 2.5, 3.8, (255, 226, 128, 255))
    return c


# ---- 13. 霰弹火铳 cannon_flak ----
def draw_cannon_flak() -> Canvas:
    c = _make_canvas()
    _glow(c, 68, 40, 26, 26, (255, 178, 74), 0.36, 8.0)
    # 喇叭口大口径火铳
    barrel = _rot([(26, 38), (68, 34), (82, 26), (82, 56), (68, 48), (26, 46)], 48, 44, -18)
    _poly(c, barrel, (78, 92, 108, 255), OUTLINE, 3.0)
    collar = _rot([(64, 32), (72, 30), (72, 52), (64, 50)], 48, 44, -18)
    _poly(c, collar, (238, 182, 72, 255), OUTLINE, 2.4)
    stock = _rot([(12, 42), (34, 38), (32, 54), (14, 62)], 48, 44, -18)
    _poly(c, stock, (148, 88, 48, 255), OUTLINE, 2.8)
    # 散射弹丸亮点
    for x, y in ((84, 24), (88, 34), (84, 44)):
        c.circle(x, y, 3.2, (255, 214, 102, 255), outline=OUTLINE, width=1.4)
    return c


# ---- 14. 深海燧发枪 gun_flint ----
def draw_gun_flint() -> Canvas:
    c = _make_canvas()
    _glow(c, 54, 44, 34, 24, (132, 198, 255), 0.34, 8.0)
    # 细长精准燧发枪身
    barrel = _rot([(28, 37), (86, 37), (86, 44), (28, 45)], 48, 48, -28)
    _poly(c, barrel, (164, 204, 232, 255), OUTLINE, 2.8)
    stock = _rot([(10, 44), (58, 43), (54, 51), (26, 54), (14, 64)], 48, 48, -28)
    _poly(c, stock, (124, 78, 46, 255), OUTLINE, 2.8)
    lock = _rot([(38, 35), (48, 35), (48, 48), (38, 48)], 48, 48, -28)
    _poly(c, lock, (238, 192, 82, 255), OUTLINE, 2.2)
    _sparkle(c, 81, 25, 5.8, (215, 246, 255))
    return c


# ---- 15. 连发气泡机枪 gun_bubble ----
def draw_gun_bubble() -> Canvas:
    c = _make_canvas()
    _glow(c, 56, 44, 34, 30, (92, 224, 255), 0.38, 8.0)
    # 透明蓝晶气泡弹鼓
    c.circle(46, 56, 15.0, (76, 198, 242, 255), outline=OUTLINE, width=2.8)
    c.circle(42, 52, 5.5, (212, 248, 255, 255))
    # 机枪枪身 + 三联高压枪管
    body = [(22, 34), (62, 34), (62, 52), (22, 52)]
    _poly(c, body, (54, 96, 134, 255), OUTLINE, 3.0)
    for y in (36, 42, 48):
        pipe = [(62, y - 2), (84, y - 2), (84, y + 2), (62, y + 2)]
        _poly(c, pipe, (164, 218, 244, 255), OUTLINE, 2.0)
    grip = [(24, 52), (34, 52), (30, 74), (20, 74)]
    _poly(c, grip, (42, 62, 84, 255), OUTLINE, 2.6)
    for x, y, r in ((86, 30, 4.5), (90, 42, 3.6), (85, 54, 3.2)):
        c.circle(x, y, r, (158, 244, 255, 255), outline=OUTLINE, width=1.6)
    return c


# ---- 16. 海魂扩容珠 cost_pearl ----
def draw_cost_pearl() -> Canvas:
    c = _make_canvas()
    cx, cy = 48.0, 48.0
    _glow(c, cx, cy, 38, 38, (118, 232, 255), 0.48, 9.5)
    # 外圈星环鎏金托架
    ring_pts = star_pts(cx, cy, 34.0, 26.0, 8)
    _poly(c, ring_pts, (242, 198, 86, 255), OUTLINE, 2.8)
    # 珍珠核心
    c.circle(cx, cy, 22.0, (72, 196, 242, 255), outline=OUTLINE, width=3.0)
    c.circle(cx - 2.0, cy - 2.0, 15.0, (148, 236, 255, 255))
    c.circle(cx - 7.0, cy - 7.0, 6.2, (244, 253, 255, 255))
    # 居中扩容 + 印记
    plus_v = [(cx - 2.6, cy - 10), (cx + 2.6, cy - 10), (cx + 2.6, cy + 10), (cx - 2.6, cy + 10)]
    plus_h = [(cx - 10, cy - 2.6), (cx + 10, cy - 2.6), (cx + 10, cy + 2.6), (cx - 10, cy + 2.6)]
    _poly(c, plus_v, (255, 244, 178, 255), OUTLINE, 1.8)
    _poly(c, plus_h, (255, 244, 178, 255), OUTLINE, 1.8)
    _sparkle(c, 76, 20, 6.0)
    _sparkle(c, 22, 74, 4.6)
    return c


ITEMS = [
    ("sword_frost", draw_sword_frost),
    ("sword_abyss", draw_sword_abyss),
    ("staff_arcane", draw_staff_arcane),
    ("staff_storm", draw_staff_storm),
    ("staff_vortex", draw_staff_vortex),
    ("rod_coral", draw_rod_coral),
    ("rod_dragon", draw_rod_dragon),
    ("rod_whale", draw_rod_whale),
    ("dagger_boomerang", draw_dagger_boomerang),
    ("dagger_kunai", draw_dagger_kunai),
    ("cannon_hand", draw_cannon_hand),
    ("cannon_mortar", draw_cannon_mortar),
    ("cannon_flak", draw_cannon_flak),
    ("gun_flint", draw_gun_flint),
    ("gun_bubble", draw_gun_bubble),
    ("cost_pearl", draw_cost_pearl),
]


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    os.makedirs(os.path.dirname(SHOT_OUT), exist_ok=True)
    sheet = Image.new("RGBA", (4 * 256, 4 * 256), (12, 30, 42, 255))
    for idx, (name, fn) in enumerate(ITEMS):
        c = fn()
        out_path = os.path.join(OUT_DIR, f"{name}.png")
        img = c.img.resize((256, 256), Image.LANCZOS)
        img.save(out_path)
        sheet.paste(img, ((idx % 4) * 256, (idx // 4) * 256), img)
        print(f"[art] wrote {out_path}")
    sheet.save(SHOT_OUT)
    print(f"[art] contact sheet -> {SHOT_OUT}")


if __name__ == "__main__":
    main()

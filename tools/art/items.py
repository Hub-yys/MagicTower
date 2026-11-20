# -*- coding: utf-8 -*-
"""深海版道具 / 人物 / 建筑精灵（见 docs/ART_STYLE_DEEPSEA.md §4）。

  key_yellow key_blue key_red         鱼骨钥匙 / 贝壳钥匙（按颜色区分）
  potion_red potion_blue              气泡瓶 / 海螺药剂
  gem_red    gem_blue                 红珍珠 / 海蓝宝石
  gold  sword  shield  npc  shop     贝壳币 / 剑鱼喙 / 龟甲盾 / 老海龟 / 沉船宝箱

图标造型遵循经典 RPG 语汇：48px 下靠**剪影**辨认，细节只做打光与高光。
所有图标都留出同一圈边距（约 8% 画布），保证网格排列时视觉大小一致。

深海化不是「换个颜色」：每一件都要能被读出「这是海里的东西」——
所以钥匙的头是贝壳、剑的刃是剑鱼的长吻、盾是龟壳、商店是长了珊瑚的沉船宝箱。
"""

from __future__ import annotations

import math
import random

from PIL import ImageChops, ImageFilter

import core
from core import Canvas, circle_pts, star_pts
import palette as P
from terrain import arch_pts, scallop, scallop_mask, sector_pts, lw, PX


# ===========================================================================
# 三色组
# ===========================================================================
def _shell_group(idx):
    """0/1/2 → 黄 / 蓝 / 红 贝壳三色组（规范 §1 通用强调色）。"""
    return [
        (P.SHELL_Y_DARK, P.SHELL_Y_BASE, P.SHELL_Y_LIGHT, P.SHELL_Y_SPEC),
        (P.SHELL_B_DARK, P.SHELL_B_BASE, P.SHELL_B_LIGHT, P.SHELL_B_SPEC),
        (P.SHELL_R_DARK, P.SHELL_R_BASE, P.SHELL_R_LIGHT, P.SHELL_R_SPEC),
    ][idx]


# ===========================================================================
# key —— 鱼骨钥匙（贝壳头 + 鱼骨杆 + 齿）
# ===========================================================================
def draw_key(idx):
    """深海钥匙：**扇形贝壳头** + 鱼骨杆 + 侧向齿。

    识别靠三件事，缺一不可：
      * 贝壳头够大够宽（占画布近一半），扇贝的放射棱在小尺寸下仍然立得住；
      * 杆是竖直的**鱼骨**（中脊 + 两侧肋），这是「深海」而不是「通用钥匙」；
      * 齿向右伸出、两枚，位置在杆的下三分之一。
    """
    dark, base, light, spec = _shell_group(idx)
    c = Canvas()

    # ---- 杆：鱼骨（中脊 + 一圈肋）----
    shaft_x0, shaft_x1 = -0.105, 0.105
    shaft_top, shaft_bot = 0.02, 0.90
    c.rect(shaft_x0, shaft_top, shaft_x1, shaft_bot, P.BONEWHITE_DARK, radius=0.03)
    c.rect(shaft_x0, shaft_top, 0.02, shaft_bot, P.BONEWHITE_BASE, radius=0.03)
    c.rect(-0.075, shaft_top, -0.005, shaft_bot, P.BONEWHITE_LIGHT, radius=0.02)
    # 鱼肋（左右一小截一小截，像脊椎骨的棘）
    for i in range(4):
        y = 0.24 + i * 0.155
        c.ellipse(0.0, y, 0.115, 0.040, P.BONEWHITE_DARK)
        c.ellipse(-0.012, y - 0.010, 0.075, 0.024, P.BONEWHITE_LIGHT)

    # ---- 齿：两根向右伸出的方块（钥匙的经典特征）----
    for ty, th in ((0.58, 0.145), (0.80, 0.145)):
        c.rect(shaft_x1 - 0.01, ty, 0.50, ty + th, dark, radius=0.025)
        c.rect(shaft_x1 - 0.01, ty, 0.50, ty + th * 0.60, base, radius=0.025)
        c.rect(shaft_x1 - 0.01, ty + 0.008, 0.42, ty + th * 0.28, light, radius=0.02)
    # 杆末端球
    c.circle(0.0, shaft_bot - 0.03, 0.115, dark)
    c.circle(0.0, shaft_bot - 0.04, 0.088, base)
    c.circle(-0.028, shaft_bot - 0.070, 0.038, light)

    # ---- 头：扇形贝壳（向上张开）----
    um = (0.0, 0.02)
    scallop(c, um, 0.72, -172, -8, 6, dark, base, light, spec, rib_w=1.3)

    # ---- 贝壳与杆之间的金箍（把两个部件「接」起来，不能浮着）----
    c.rect(-0.145, -0.02, 0.145, 0.10, P.COIN_DARK, radius=0.02)
    c.rect(-0.145, -0.02, 0.145, 0.035, P.COIN_BASE, radius=0.02)
    c.rect(-0.145, -0.018, -0.02, 0.028, P.COIN_LIGHT, radius=0.02)

    # ---- 贝壳顶部的系绳孔 ----
    c.circle(0.0, -0.50, 0.060, P.INK)
    c.circle(0.0, -0.50, 0.040, core.with_alpha(P.SEA_SHADOW, 0.55))
    return c.finish()


# ===========================================================================
# potion —— 气泡瓶 / 海螺药剂
# ===========================================================================
def draw_potion(which):
    """圆肚玻璃瓶：瓶颈 + 贝壳塞 + 液面 + 玻璃高光 + 上浮气泡。

    两个颜色的**瓶型不同**（红=圆肚烧瓶，蓝=海螺螺壳），
    所以哪怕在灰度下也不会认错。
    """
    red = which == "red"
    if red:
        dark, base, light, spec = P.POT_R_DARK, P.POT_R_BASE, P.POT_R_LIGHT, P.POT_R_SPEC
    else:
        dark, base, light, spec = P.POT_B_DARK, P.POT_B_BASE, P.POT_B_LIGHT, P.POT_B_SPEC
    c = Canvas()

    if red:
        # ---- 红：圆肚烧瓶（借海螺当瓶塞）----
        body = [(-0.46, 0.18), (-0.42, 0.52), (-0.22, 0.82), (0.0, 0.88),
                (0.22, 0.82), (0.42, 0.52), (0.46, 0.18)]
        neck_top = -0.40
        outline = body + [(0.42, 0.08), (0.19, neck_top + 0.10),
                          (0.19, neck_top), (-0.19, neck_top),
                          (-0.19, neck_top + 0.10), (-0.42, 0.08)]
        c.poly(outline, P.PEARL_BASE)

        # 液体：瓶肚充满（颜色识别全靠这块面积，必须够大够饱和）
        liq_y = 0.12
        liquid = [(-0.435, liq_y), (-0.41, 0.46), (-0.21, 0.81), (0.0, 0.865),
                  (0.21, 0.81), (0.41, 0.46), (0.435, liq_y)]
        c.poly(liquid, base)
        c.ellipse(0.0, liq_y, 0.432, 0.082, light)          # 液面
        c.poly([(-0.36, 0.58), (0.36, 0.58), (0.20, 0.81), (0.0, 0.865),
                (-0.20, 0.81)], dark, blur=2.4)             # 底部沉淀
        # 上浮气泡（「气泡瓶」的招牌）
        for (bx, by, br) in [(-0.17, 0.44, 0.052), (0.13, 0.62, 0.038),
                             (-0.02, 0.72, 0.030), (0.24, 0.36, 0.026)]:
            c.circle(bx, by, br, light)
            c.circle(bx - br * 0.30, by - br * 0.30, br * 0.34, spec)
        # 玻璃高光
        c.line([(-0.30, 0.34), (-0.34, 0.22)], P.PEARL_SPEC, lw(0.075))
        c.circle(-0.22, 0.54, 0.072, P.PEARL_SPEC)
        c.circle(0.25, 0.46, 0.042, core.with_alpha(P.PEARL_SPEC, 0.70))

        # 颈
        c.poly([(-0.19, neck_top), (0.19, neck_top), (0.19, 0.22), (-0.19, 0.22)],
               P.PEARL_BASE)
        c.poly([(-0.19, neck_top), (-0.02, neck_top), (-0.02, 0.22), (-0.19, 0.22)],
               P.PEARL_LIGHT)
        c.ellipse(0.0, 0.20, 0.186, 0.046, light)
        # 瓶口绳圈
        c.rect(-0.235, neck_top + 0.01, 0.235, neck_top + 0.085, P.CONCH_DARK, radius=0.02)
    else:
        # ---- 蓝：海螺药剂 —— 一只螺壳**当瓶子**，开口朝左上，里面是药液 ----
        # 关键是读成「螺」：圆锥螺旋 + 侧面一圈圈的螺层 + 顶端尖。
        # 早先画了一整块不规则形体 + 弧线，48px 下变成一颗带梗的橙子。
        # 现在用**同心递减的椭圆**堆出螺旋塔（从底到尖，逐层缩小并上移），
        # 这是螺壳最强的识别特征；再压一条螺旋接缝把层与层连起来。
        n = 5
        for i in range(n):
            t = i / (n - 1.0)
            cx_ = 0.10 + 0.20 * t
            cy_ = 0.44 - 1.00 * t
            rx_ = 0.62 - 0.42 * t
            ry_ = 0.55 - 0.36 * t
            col = [P.CONCH_DARK, P.CONCH_BASE, P.CONCH_LIGHT,
                   P.CONCH_BASE, P.CONCH_DARK][i]
            c.ellipse(cx_, cy_, rx_, ry_, col)
        # 每层之间压一道暗缝（螺层的分界）
        for i in range(n - 1):
            t = i / (n - 1.0)
            rx_ = (0.62 - 0.42 * t) * 1.02
            ry_ = (0.55 - 0.36 * t) * 1.02
            c.arc(0.10 + 0.20 * t, 0.44 - 1.00 * t, rx_, ry_,
                  160, 380, P.CONCH_DARK, lw(0.045))
        # 顶端螺尖
        c.poly([(0.28, -0.62), (0.40, -0.86), (0.20, -0.72)], P.CONCH_DARK)
        c.poly([(0.28, -0.64), (0.37, -0.82), (0.23, -0.72)], P.CONCH_LIGHT)
        # 壳口（左上）：一圈亮边 + 里面是饱和的蓝色药液 + 气泡
        rim = c.ellipse_mask(-0.30, 0.16, 0.40, 0.34)
        c.paint(rim, P.PEARL_BASE)
        liquid = c.ellipse_mask(-0.30, 0.19, 0.32, 0.26)
        c.paint(liquid, base)
        c.paint(Canvas.clip(c.ellipse_mask(-0.30, 0.06, 0.26, 0.085), liquid), light)
        for (bx, by, br) in [(-0.34, 0.20, 0.055), (-0.18, 0.32, 0.038),
                             (-0.44, 0.30, 0.028)]:
            c.paint(Canvas.clip(c.ellipse_mask(bx, by, br, br), liquid), spec)
        # 壳口的亮唇（螺壳开口那圈厚厚的壳缘）
        c.arc(-0.30, 0.16, 0.40, 0.34, 120, 330, P.CONCH_SPEC, lw(0.055))
        # 壳体的受光面
        c.ellipse(0.26, 0.10, 0.14, 0.20, core.with_alpha(P.CONCH_SPEC, 0.65))
        c.ellipse(0.28, 0.05, 0.065, 0.09, core.with_alpha(P.PEARL_SPEC, 0.85))

    # ---- 底部接触阴影（不参与描边）----
    c.paint_ghost(c.ellipse_mask(0.0, 0.88, 0.34, 0.055),
                  core.with_alpha(P.SEA_SHADOW, 0.55))
    return c.finish()


# ===========================================================================
# gem —— gem_red = 红珍珠（球面）；gem_blue = 海蓝宝石（刻面）
# ===========================================================================
def draw_gem(which):
    """两颗宝石**造型完全不同**：红珍珠是圆球、海蓝宝石是刻面棱柱。

    这样即使色盲 / 灰度下也分得开 —— 而且更符合 §4 的映射
    （珍珠 vs 海蓝宝石本来就是两种东西）。
    """
    c = Canvas()

    if which == "red":
        # ---- 红珍珠：球面 + 珠光 + 一点点漩涡纹（贝壳里的珍珠）----
        dark, base, light, spec = (P.GEMPEARL_DARK, P.GEMPEARL_BASE,
                                   P.GEMPEARL_LIGHT, P.GEMPEARL_SPEC)
        # 托座（一颗小贝壳，把珍珠「托」起来 —— 珍珠不会自己悬空）
        um = (0.0, 0.96)
        scallop(c, um, 0.72, -172, -8, 5,
                P.SHELL_Y_DARK, P.SHELL_Y_BASE, P.SHELL_Y_LIGHT, P.SHELL_Y_SPEC,
                rib_w=1.2)

        cx, cy, r = 0.0, -0.10, 0.62
        c.circle(cx, cy + 0.03, r * 1.02, dark)             # 球体暗底
        c.circle(cx, cy, r, base)
        c.circle(cx - r * 0.16, cy - r * 0.18, r * 0.74, light)   # 受光面
        c.circle(cx - r * 0.30, cy - r * 0.34, r * 0.34, spec)    # 高光
        c.circle(cx - r * 0.36, cy - r * 0.40, r * 0.14, P.PEARL_SPEC)
        # 珠光虹彩：右下方一道淡水青反光（不是纯白，才有「珍珠」的晕彩）
        c.ellipse(cx + r * 0.28, cy + r * 0.36, r * 0.30, r * 0.18,
                  core.with_alpha(P.PEARL_SHEEN, 0.55))
        # 底部反射光
        c.ellipse(cx + r * 0.06, cy + r * 0.72, r * 0.36, r * 0.10,
                  core.with_alpha(light, 0.40))
        return c.finish()

    # ---- 海蓝宝石：经典六面孔切宝石 ----
    dark, base, light, spec = P.AQUA_DARK, P.AQUA_BASE, P.AQUA_LIGHT, P.AQUA_SPEC
    top_y = -0.52
    girdle_y = -0.04
    tip_y = 0.84
    hw = 0.58

    c.poly([(-hw, girdle_y), (hw, girdle_y), (0.0, tip_y)], dark)          # 亭部
    c.poly([(-hw, girdle_y), (hw, girdle_y), (0.34, top_y), (-0.34, top_y)],
           base)                                                            # 冠部
    # 刻面
    c.poly([(-hw, girdle_y), (-0.34, top_y), (-0.02, top_y), (-0.02, girdle_y)],
           light)                                                           # 冠左
    c.poly([(hw, girdle_y), (0.34, top_y), (0.06, top_y), (0.06, girdle_y)],
           core.mix(base, light, 0.42))                                     # 冠右
    c.poly([(-0.34, top_y), (0.34, top_y), (0.24, top_y + 0.14),
            (-0.24, top_y + 0.14)], spec)                                   # 台面
    c.poly([(-hw, girdle_y), (-0.02, girdle_y), (0.0, tip_y)], light)       # 亭左
    c.poly([(hw * 0.55, girdle_y), (hw, girdle_y), (0.0, tip_y)],
           core.mix(dark, base, 0.60))                                      # 亭右
    # 腰线
    c.line([(-hw, girdle_y), (hw, girdle_y)], core.mix(light, spec, 0.65), lw(0.055))
    # 星芒高光
    c.poly(star_pts(-0.16, -0.22, 0.17, 0.055, n=4, phase=-math.pi / 2), spec)
    c.circle(0.19, -0.14, 0.055, core.with_alpha(spec, 0.85))
    return c.finish()


# ===========================================================================
# gold —— 贝壳币 / 金沙
# ===========================================================================
def draw_gold():
    """一小堆贝壳币：底层 3 枚 + 上层 2 枚，每枚都有清晰轮廓（不要糊成一团）。

    深海版把「圆金币」换成**扇贝壳形的币**：每枚都是一小片扇贝，
    币面是放射棱 —— 一眼就看得出是「海里的钱」。
    """
    c = Canvas()

    def coin(cx, cy, r, ang=0.0):
        # 一枚贝壳币：一小段扇贝 + 币面的一颗小珍珠
        c.circle(cx, cy, r, core.mix(P.COIN_DARK, P.SEA_SHADOW, 0.35))
        c.circle(cx, cy, r * 0.94, P.COIN_DARK)
        c.circle(cx - r * 0.10, cy - r * 0.12, r * 0.84, P.COIN_BASE)
        # 放射贝棱（币面纹）
        for k in range(5):
            a = math.radians(-150 + 30 * k + ang)
            c.line([(cx, cy + r * 0.30),
                    (cx + r * 0.86 * math.cos(a), cy + r * 0.30 + r * 0.86 * math.sin(a))],
                   core.mix(P.COIN_DARK, P.COIN_BASE, 0.55), 1.3, cap=False)
        # 同心的贝缘
        c.circle(cx, cy, r * 0.30, P.COIN_DARK)
        c.circle(cx, cy, r * 0.22, P.COIN_LIGHT)
        c.circle(cx - r * 0.07, cy - r * 0.07, r * 0.09, P.COIN_SPEC)
        # 顶部高光
        c.ellipse(cx - r * 0.34, cy - r * 0.44, r * 0.34, r * 0.20,
                  core.with_alpha(P.COIN_SPEC, 0.85))

    # 底层三枚
    coin(-0.46, 0.54, 0.30)
    coin(0.0, 0.64, 0.30)
    coin(0.46, 0.54, 0.30)
    # 上层两枚
    coin(-0.22, 0.16, 0.28)
    coin(0.24, 0.10, 0.27)
    # 最顶一枚侧立
    coin(0.02, -0.40, 0.26)
    # 撒落的金沙（极小颗粒，只做点缀）
    rng = random.Random(9)
    for _ in range(9):
        sx = rng.uniform(-0.80, 0.80)
        sy = rng.uniform(0.30, 0.92)
        sr = rng.uniform(0.018, 0.034)
        c.circle(sx, sy, sr, P.SAND_BASE)
        c.circle(sx - sr * 0.30, sy - sr * 0.30, sr * 0.40, P.SAND_LIGHT)
    return c.finish()


# ===========================================================================
# sword —— 剑鱼喙
# ===========================================================================
def draw_sword():
    """剑鱼的长吻当刃，鱼骨当护手/柄。

    刃必须是**细长、从根部向尖端收窄、带一点弧度**的长吻 —— 才能和普通长剑区分开。
    长吻上的侧线 + 尖端的小尖齿是剑鱼的特征。
    """
    c = Canvas()
    tip = (0.10, -0.96)
    root_l = (-0.10, -0.44)
    root_r = (0.24, -0.44)
    guard_y = 0.02

    # 长吻（刃）：两段收窄的锥形 + 中脊
    c.poly([tip, (root_r[0], guard_y), (root_l[0], guard_y)], P.ROSTRUM_BASE)
    c.poly([tip, (0.10, guard_y), (root_l[0], guard_y)], P.ROSTRUM_LIGHT)  # 左受光
    c.poly([tip, (root_r[0], guard_y), (0.10, guard_y)], P.ROSTRUM_DARK)   # 右暗面
    c.line([(0.06, -0.90), (0.06, guard_y - 0.04)], P.ROSTRUM_DARK, lw(0.030), cap=False)
    c.line([tip, (root_l[0] + 0.02, guard_y - 0.06)], P.ROSTRUM_SPEC, lw(0.026), cap=False)
    # 长吻侧面的小齿（剑鱼吻上的锯齿）
    # ⚠️ 齿的根部**必须贴住刃的右边缘**，否则 64px 下会看成一串飘在空中的碎点。
    # 刃的右边缘在高度 y 处 = root_r 到 tip 连线上插值：
    #   x_edge(y) = lerp(root_r.x, tip.x, (root_r.y - y) / (root_r.y - tip.y))
    # 原先写死 x=0.185 只是"大概在右边"，64px 放大后就露馅了。
    def _edge_x(y):
        t = (guard_y - y) / (guard_y - tip[1])
        return root_r[0] + (tip[0] - root_r[0]) * t

    for i in range(3):
        y = -0.24 - i * 0.20
        ex = _edge_x(y)
        c.poly([(ex - 0.012, y), (ex + 0.070, y - 0.050),
                (ex - 0.012, y - 0.092)], P.ROSTRUM_DARK)

    # 护手：鱼骨横杆 + 两端的球
    c.rect(-0.48, guard_y - 0.055, 0.52, guard_y + 0.115, P.BONEWHITE_DARK, radius=0.03)
    c.rect(-0.48, guard_y - 0.055, 0.52, guard_y + 0.028, P.BONEWHITE_BASE, radius=0.03)
    c.rect(-0.48, guard_y - 0.052, 0.0, guard_y + 0.008, P.BONEWHITE_LIGHT, radius=0.03)
    c.circle(-0.48, guard_y + 0.030, 0.090, P.BONEWHITE_DARK)
    c.circle(-0.48, guard_y + 0.022, 0.070, P.BONEWHITE_LIGHT)
    c.circle(0.52, guard_y + 0.030, 0.090, P.BONEWHITE_DARK)
    c.circle(0.52, guard_y + 0.022, 0.070, P.BONEWHITE_BASE)
    # 护手中央的金箍（深海金饰）
    c.rect(-0.10, guard_y - 0.075, 0.20, guard_y + 0.135, P.COIN_DARK, radius=0.02)
    c.rect(-0.10, guard_y - 0.075, 0.20, guard_y + 0.045, P.COIN_BASE, radius=0.02)
    c.rect(-0.10, guard_y - 0.072, 0.03, guard_y + 0.015, P.COIN_LIGHT, radius=0.02)

    # 握柄：鱼骨（一节一节的脊椎）
    c.rect(-0.095, guard_y + 0.115, 0.205, 0.74, P.BONEWHITE_DARK, radius=0.03)
    c.rect(-0.095, guard_y + 0.115, 0.02, 0.74, P.BONEWHITE_LIGHT, radius=0.03)
    for i in range(3):
        y = guard_y + 0.24 + i * 0.17
        c.ellipse(0.05, y, 0.115, 0.040, P.BONEWHITE_DARK)
        c.ellipse(0.035, y - 0.010, 0.075, 0.024, P.BONEWHITE_SPEC)

    # 柄头（pearl pommel）
    c.circle(0.05, 0.82, 0.125, P.PEARL_DARK)
    c.circle(0.05, 0.815, 0.100, P.PEARL_BASE)
    c.circle(0.012, 0.780, 0.042, P.PEARL_SPEC)
    return c.finish()


# ===========================================================================
# shield —— 龟甲盾
# ===========================================================================
def draw_shield():
    """龟甲盾：**拱形甲壳** + 六边形甲片 + 深色甲片缝 + 一圈皮肤裙边。

    识别点全在「甲片拼接」上：龟壳是六边形网格，
    不像普通盾牌那样是一整块面板加个徽记。
    """
    c = Canvas()

    # 外轮廓：上拱下圆的甲壳
    shell = [(-0.72, 0.36), (-0.66, -0.16), (-0.44, -0.58), (0.0, -0.80),
             (0.44, -0.58), (0.66, -0.16), (0.72, 0.36), (0.46, 0.68),
             (0.0, 0.86), (-0.46, 0.68)]
    # 龟壳下的皮肤裙边（稍微外扩一圈，露出发绿的皮）
    skirt = [(x * 1.10, y * 1.08 + 0.02) for (x, y) in shell]
    c.poly(skirt, P.TURTLE_SKIN_DARK)
    c.poly(shell, P.TURTLE_DARK)
    inner = [(x * 0.92, y * 0.92) for (x, y) in shell]
    c.poly(inner, P.TURTLE_BASE)

    # 甲片：中央一块六边形 + 周围六块，用深色缝隔开
    c.poly(circle_pts(0.0, -0.04, 0.30, n=6, phase=math.pi / 6), P.TURTLE_LIGHT)
    c.poly(circle_pts(0.0, -0.04, 0.245, n=6, phase=math.pi / 6), P.TURTLE_SPEC)
    for (px_, py_, rr) in [(0.0, -0.50, 0.20), (-0.44, -0.24, 0.20),
                           (0.44, -0.24, 0.20), (-0.44, 0.28, 0.20),
                           (0.44, 0.28, 0.20), (0.0, 0.48, 0.20)]:
        c.poly(circle_pts(px_, py_, rr, n=6, phase=math.pi / 6), P.TURTLE_PLATE)
        c.poly(circle_pts(px_, py_, rr * 0.82, n=6, phase=math.pi / 6),
               core.mix(P.TURTLE_BASE, P.TURTLE_LIGHT, 0.55))
        c.poly(circle_pts(px_ - 0.02, py_ - 0.03, rr * 0.44, n=6, phase=math.pi / 6),
               core.mix(P.TURTLE_LIGHT, P.TURTLE_SPEC, 0.55))

    # 受光的左上大弧（龟壳的圆顶）
    c.arc(0.0, 0.06, 0.78, 0.80, 186, 300, P.TURTLE_SPEC, lw(0.070))
    # 右下压暗
    c.arc(0.0, 0.06, 0.74, 0.76, 14, 120,
          core.mix(P.TURTLE_DARK, P.SEA_SHADOW, 0.45), lw(0.060))

    # 甲壳外缘的金箍（与项目里的金色语言统一）
    c.line(shell + [shell[0]], P.COIN_DARK, lw(0.075))
    c.line([(-0.72, 0.34), (-0.66, -0.16), (-0.44, -0.58), (0.0, -0.80)],
           P.COIN_BASE, lw(0.050), cap=False)
    c.line([(0.0, -0.80), (0.44, -0.58), (0.66, -0.16), (0.72, 0.34)],
           core.mix(P.COIN_DARK, P.COIN_BASE, 0.55), lw(0.050), cap=False)

    # 甲片上的小铆钉（把「盾」的功能感补上）
    for (rx, ry) in [(-0.58, -0.02), (0.58, -0.02), (-0.34, 0.54), (0.34, 0.54)]:
        c.circle(rx, ry, 0.052, P.COIN_DARK)
        c.circle(rx, ry, 0.038, P.COIN_BASE)
        c.circle(rx - 0.012, ry - 0.012, 0.016, P.COIN_SPEC)
    return c.finish()


# ===========================================================================
# npc —— 老海龟
# ===========================================================================
def draw_npc():
    """老海龟：背对自己坐着，头从壳里探出来 + 白须 + 单片眼镜 + 珊瑚拐杖。

    识别顺序（48px 下按这个顺序被读到）：**龟壳剪影 → 探出来的头 → 白须**。
    所以壳要占满下半身、头要够宽够扁（龟头是扁的，不是圆的）、胡须要够白。
    """
    c = Canvas()

    # ---- 龟壳（从背后看，占下半身；壳顶压到 0.20，给头让出上半）----
    shell = [(-0.86, 0.94), (-0.90, 0.56), (-0.66, 0.24), (-0.30, 0.14),
             (0.30, 0.14), (0.66, 0.24), (0.90, 0.56), (0.86, 0.94)]
    c.poly(shell, P.TURTLE_SKIN_DARK)
    inner_shell = [(-0.78, 0.90), (-0.82, 0.56), (-0.60, 0.30), (-0.26, 0.22),
                   (0.26, 0.22), (0.60, 0.30), (0.82, 0.56), (0.78, 0.90)]
    c.poly(inner_shell, P.TURTLE_BASE)
    # 甲片（六边形网格 = 龟壳最强的识别特征）
    for (px_, py_, rr) in [(0.0, 0.46, 0.28), (-0.44, 0.60, 0.22),
                           (0.44, 0.60, 0.22), (0.0, 0.82, 0.22)]:
        c.poly(circle_pts(px_, py_, rr, n=6, phase=math.pi / 6), P.TURTLE_PLATE)
        c.poly(circle_pts(px_, py_, rr * 0.80, n=6, phase=math.pi / 6),
               core.mix(P.TURTLE_BASE, P.TURTLE_LIGHT, 0.50))
        c.poly(circle_pts(px_ - 0.02, py_ - 0.03, rr * 0.40, n=6, phase=math.pi / 6),
               core.mix(P.TURTLE_LIGHT, P.TURTLE_SPEC, 0.55))
    c.arc(0.0, 0.62, 0.80, 0.40, 190, 298, P.TURTLE_SPEC, lw(0.062))
    # 壳顶的裙边（壳盖住身体的那条边，要有一道亮棱）
    c.line([(-0.78, 0.90), (-0.82, 0.56), (-0.60, 0.30), (0.0, 0.20),
            (0.60, 0.30), (0.82, 0.56), (0.78, 0.90)],
           core.mix(P.TURTLE_LIGHT, P.TURTLE_SPEC, 0.45), lw(1.8), cap=False)

    # ---- 脖子 + 头（龟头是**扁宽**的，不是圆球；要占画面上半，不能被壳压没）----
    c.poly([(-0.26, 0.10), (0.26, 0.10), (0.20, -0.22), (-0.20, -0.22)],
           P.ELDER_SKIN_DARK)
    head = [(-0.60, -0.20), (-0.62, -0.48), (-0.50, -0.72), (-0.26, -0.86),
            (0.0, -0.90), (0.26, -0.86), (0.50, -0.72), (0.62, -0.48),
            (0.60, -0.20), (0.34, -0.10), (-0.34, -0.10)]
    c.poly(head, P.ELDER_SKIN_DARK)
    head_in = [(-0.52, -0.22), (-0.54, -0.48), (-0.43, -0.68), (-0.22, -0.80),
               (0.08, -0.80), (0.08, -0.22)]
    c.poly(head_in, P.ELDER_SKIN_BASE)
    c.poly([(-0.50, -0.26), (-0.51, -0.48), (-0.41, -0.65), (-0.24, -0.72),
            (-0.26, -0.26)], P.ELDER_SKIN_LIGHT, blur=1.6)
    # 头顶的斑（老海龟的鳞片花纹）
    # 64px 新增：鳞片从"三个大椭圆"升级成"**带深色轮廓的小鳞片**"。
    # 48px 下只能画成一片色块；64px 有余量画出鳞片的边界，
    # 头部立刻从"光滑圆顶"变成"老龟的头"——这是放大后加细节的典型例子。
    for (px_, py_, rx_, ry_, ang) in [
            (-0.12, -0.72, 0.105, 0.048, 0.0),
            (0.20, -0.64, 0.095, 0.048, -0.20),
            (0.40, -0.44, 0.078, 0.042, -0.35),
            (-0.34, -0.60, 0.070, 0.040, 0.25)]:
        plate = c.ellipse_mask(px_, py_, rx_, ry_)
        c.paint(plate, core.mix(P.ELDER_SKIN_DARK, P.TURTLE_DARK, 0.62))
        # 鳞片边界（一圈更深的细线）+ 上沿受光
        c.paint(Canvas.cut(c.ellipse_mask(px_, py_, rx_ * 1.14, ry_ * 1.20), plate),
                core.mix(P.ELDER_SKIN_DARK, P.INK, 0.45))
        c.paint(Canvas.clip(c.ellipse_mask(px_ - rx_ * 0.10, py_ - ry_ * 0.34,
                                           rx_ * 0.62, ry_ * 0.40), plate),
                core.mix(P.ELDER_SKIN_LIGHT, P.TURTLE_DARK, 0.42))

    # ---- 眼睛（左眼戴单片眼镜 = 老学者）----
    c.circle(-0.28, -0.48, 0.135, P.PEARL_BASE)            # 镜片底
    c.circle(-0.28, -0.48, 0.106, P.INK)
    c.circle(-0.298, -0.508, 0.042, P.PEARL_SPEC)          # 高光
    c.stroke_ellipse(-0.28, -0.48, 0.148, 0.148, P.ELDER_GLASS_RIM, lw(0.032))
    c.line([(-0.14, -0.48), (0.04, -0.36)], P.ELDER_GLASS_RIM, lw(0.028), cap=False)

    c.circle(0.24, -0.46, 0.105, P.PEARL_BASE)
    c.circle(0.24, -0.46, 0.080, P.INK)
    c.circle(0.224, -0.488, 0.032, P.PEARL_SPEC)
    # 眼周的皱纹（老，但不可怕）
    for yy in (-0.28, -0.24):
        c.line([(-0.48, yy), (-0.12, yy - 0.02)],
               core.mix(P.ELDER_SKIN_DARK, P.INK, 0.30), lw(0.024), cap=False)

    # ---- 白须（最亮的识别点，必须够白够大）----
    c.poly([(-0.38, -0.16), (0.38, -0.16), (0.30, 0.12), (-0.30, 0.12)],
           P.ELDER_BEARD)
    c.poly([(-0.28, 0.06), (0.28, 0.06), (0.17, 0.30), (-0.17, 0.30)],
           core.mix(P.ELDER_BEARD, P.PEARL_LIGHT, 0.55))
    c.poly([(-0.12, 0.26), (0.12, 0.26), (0.0, 0.44)], P.ELDER_BEARD)
    # 嘴（抿着，一点点笑）
    c.arc(0.0, -0.24, 0.13, 0.085, 16, 164, P.INK, lw(0.034))

    # ---- 前肢（扁扁的龟鳍手，搭在壳沿上）----
    for sgn in (-1, 1):
        c.ellipse(sgn * 0.74, 0.48, 0.21, 0.13, P.ELDER_SKIN_BASE)
        c.ellipse(sgn * 0.74 - 0.03, 0.45, 0.14, 0.075, P.ELDER_SKIN_LIGHT)

    # ---- 手里的珊瑚拐杖（暖色点缀，避免整体发闷）----
    c.line([(0.74, 0.96), (0.78, 0.02)], P.CORAL_PINK_DARK, lw(0.070))
    c.line([(0.752, 0.96), (0.792, 0.02)], P.CORAL_PINK_BASE, lw(0.038))
    c.circle(0.785, -0.07, 0.115, P.CORAL_PINK_DARK)
    c.circle(0.785, -0.08, 0.090, P.CORAL_PINK_BASE)
    c.circle(0.752, -0.118, 0.038, P.CORAL_PINK_SPEC)
    return c.finish()


# ===========================================================================
# shop —— 沉船宝箱（长着珊瑚）
# ===========================================================================
def draw_shop():
    """沉船宝箱：拱形箱盖 + 朽木箱体 + 金箍 + 珊瑚从缝里长出来。

    识别：「宝箱」的拱盖 + 金锁 + 木条横纹，这三样在小尺寸下最稳。
    再加一枝珊瑚与藤壶，就立刻从「陆地宝箱」变成「沉船宝箱」。
    """
    c = Canvas()

    # ---- 箱体（朽木）----
    c.rect(-0.80, 0.02, 0.80, 0.90, P.WRECK_DARK, radius=0.05)
    c.rect(-0.80, 0.02, 0.16, 0.90, P.WRECK_BASE, radius=0.05)
    # 木板横纹
    for i in range(3):
        y = 0.20 + i * 0.24
        c.line([(-0.78, y), (0.78, y)],
               core.mix(P.WRECK_DARK, P.WRECK_BASE, 0.42), lw(0.028), cap=False)
        c.line([(-0.78, y + 0.022), (0.78, y + 0.022)],
               core.mix(P.WRECK_BASE, P.WRECK_LIGHT, 0.35), lw(0.018), cap=False)
    # 左侧受光
    c.rect(-0.80, 0.02, -0.54, 0.90, P.WRECK_LIGHT, radius=0.05, blur=2.0)

    # ---- 拱形箱盖 ----
    lid = arch_pts(-0.86, -0.56, 0.86, 0.06, n=30)
    c.poly(lid, P.WRECK_DARK)
    lid_in = arch_pts(-0.80, -0.50, 0.80, 0.03, n=30)
    c.poly(lid_in, P.WRECK_BASE)
    # 盖子上的木条（顺着拱形）
    for i in range(3):
        yy = -0.40 + i * 0.14
        c.arc(0.0, 0.10, 0.72, 0.52, 196, 344,
              core.mix(P.WRECK_DARK, P.WRECK_BASE, 0.35), lw(0.020))
    c.arc(0.0, 0.06, 0.74, 0.56, 200, 330, P.WRECK_LIGHT, lw(0.055))

    # ---- 金箍（两道竖 + 盖沿一道横）----
    for gx in (-0.44, 0.44):
        c.rect(gx - 0.075, -0.50, gx + 0.075, 0.90, P.COIN_DARK, radius=0.02)
        c.rect(gx - 0.075, -0.50, gx - 0.018, 0.90, P.COIN_BASE, radius=0.02)
        c.rect(gx - 0.075, -0.50, gx - 0.048, 0.90, P.COIN_LIGHT, radius=0.02)
    c.rect(-0.86, -0.02, 0.86, 0.075, P.COIN_DARK, radius=0.02)
    c.rect(-0.86, -0.02, 0.86, 0.020, P.COIN_BASE, radius=0.02)
    # 箍上的铆钉
    for rx in (-0.44, 0.44):
        for ry in (-0.30, 0.22, 0.66):
            c.circle(rx, ry, 0.040, P.COIN_DARK)
            c.circle(rx, ry, 0.028, P.COIN_LIGHT)

    # ---- 锁（宝箱的心脏）----
    c.circle(0.0, 0.36, 0.245, P.INK)
    c.circle(0.0, 0.36, 0.215, P.COIN_DARK)
    c.circle(0.0, 0.36, 0.185, P.COIN_BASE)
    c.circle(-0.055, 0.310, 0.070, P.COIN_LIGHT)
    # 锁孔做成一枚小珍珠（与门的语言统一）
    c.circle(0.0, 0.36, 0.115, P.PEARL_DARK)
    c.circle(0.0, 0.352, 0.098, P.PEARL_BASE)
    c.circle(-0.030, 0.318, 0.042, P.PEARL_SPEC)
    c.circle(0.0, 0.375, 0.032, P.INK)
    c.poly([(-0.016, 0.385), (0.016, 0.385), (0.028, 0.445), (-0.028, 0.445)], P.INK)

    # ---- 藤壶（贴在箱体上）----
    for (bx, by, br) in [(-0.66, 0.60, 0.062), (0.70, 0.78, 0.050),
                         (0.58, 0.16, 0.044)]:
        c.ellipse(bx, by + br * 0.20, br, br * 0.62, P.BARNACLE_DARK)
        c.ellipse(bx, by, br * 0.86, br * 0.56, P.BARNACLE_BASE)
        c.circle(bx, by - br * 0.02, br * 0.20, P.SEA_SHADOW)

    # ---- 从盖顶长出的珊瑚（沉船的关键故事点）----
    from terrain import _coral  # 局部导入避免循环依赖
    _coral(c, 0.34, -0.66, 0.155, 5)
    _coral(c, -0.56, -0.50, 0.120, 7)
    return c.finish()


# ===========================================================================
def build_all():
    return {
        "key_yellow": draw_key(0),
        "key_blue": draw_key(1),
        "key_red": draw_key(2),
        "potion_red": draw_potion("red"),
        "potion_blue": draw_potion("blue"),
        "gem_red": draw_gem("red"),
        "gem_blue": draw_gem("blue"),
        "gold": draw_gold(),
        "sword": draw_sword(),
        "shield": draw_shield(),
        "npc": draw_npc(),
        "shop": draw_shop(),
    }


if __name__ == "__main__":
    import os

    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.abspath(os.path.join(here, "..", ".."))
    out = os.path.join(root, "assets", "sprites")
    for name, img in build_all().items():
        core.save(img, name, out)
        print("  %-14s %s" % (name, img.size))

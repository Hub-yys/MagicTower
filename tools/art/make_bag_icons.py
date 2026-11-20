#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""背包 4 张新道具图标（task-9「需求3：增加背包玩法」）。

    elixir      深海灵药   高挑细颈瓶，青蓝→深蓝液体，紫软木塞，淡金星点
    bomb        深海炸弹   深海铁球 + 盘绕引信（火星）+ 珊瑚斑 / 藤壶附着
    revive      潮汐之心   半透明水母状心脏（珍珠核），粉紫+青，外圈潮汐环光
    scroll_tp   回城卷轴   卷起羊皮纸（上下木轴）+ 青色漩涡传送门符号

输出：assets/sprites/{elixir,bomb,revive,scroll_tp}.png（96x96 RGBA）
附带：docs/bag_icons_preview.png（对照大图，供人眼验收）

规格与既有素材完全一致（实测 potion_red / gem_red / sword 均为 96x96）：
  * 4x 超采样（384 画布）→ LANCZOS 降到 96
  * 统一墨色描边环（core.finish 的 alpha 膨胀，INK #08161d）
  * 统一光照：垂直渐变（上亮下暗）+ 顶部冷青轮廓光
  * 贴地接触阴影走 paint_ghost（不参与描边，否则描边会被底边硬切）

画风对齐既有素材：**大块平涂 + 2~3 层明暗 + 单个大柔光高光**，
不做细密纹理（96px 下细纹只会糊成脏块）。

色板约定：**本文件不出现魔法色值**。palette.py 里没有的中间色，
一律用 core.mix() 从既有常量派生，集中写在下方派生色表里，
绘制函数只引用名字。（palette.py 本轮不在可写范围内，故派生色就近收在此处。）

用法（项目根目录）：
    PYTHONIOENCODING=utf-8 py -u tools/art/make_bag_icons.py
"""
from __future__ import annotations

import math
import os
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

_HERE = os.path.dirname(os.path.abspath(__file__))
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

import core                                                    # noqa: E402
import palette as P                                            # noqa: E402
from core import Canvas, star_pts                              # noqa: E402

PROJ = os.path.dirname(os.path.dirname(_HERE))
SPRITES = os.path.join(PROJ, "assets", "sprites")
DOCS = os.path.join(PROJ, "docs")

# 线宽（**输出像素**，与 core.OUTLINE_W 同一量纲）
W_FUSE = 4.8          # 引信绳
W_WRAP = 1.7          # 引信缠绕纹
W_SWIRL = 3.6         # 传送门漩涡主线
W_RING = 2.3          # 传送门外环
W_RIB = 1.8           # 水母伞隔膜

# 安全区：主体 |坐标| 尽量不超过 SAFE，保证 2.1px 描边不被画布硬切。
SAFE = 0.90

# ===========================================================================
# 派生色表 —— 全部由 palette 现存色 mix 而来（本文件唯一允许"造色"的地方）
# ===========================================================================
# --- elixir：青蓝 → 深蓝的药液 ---
ELX_TEAL = P.CORAL_POLYP                       # #7fdfd0 冷青（液面）
ELX_TEAL_LIT = core.mix(P.CORAL_POLYP, P.PEARL_SPEC, 0.42)
ELX_CYAN = core.mix(P.CORAL_POLYP, P.POT_B_BASE, 0.48)
ELX_BLUE = P.POT_B_BASE                        # 中段青蓝
ELX_NAVY = P.POT_B_DARK                        # 深蓝
ELX_ABYSS = core.mix(P.POT_B_DARK, P.SEA_ABYSS, 0.55)   # 瓶底沉积
ELX_GLASS = core.mix(P.PEARL_BASE, P.SEA_BEAM, 0.22)    # 玻璃（偏冷，不抢液色）
ELX_GLASS_DK = core.mix(P.PEARL_DARK, P.SEA_BASE, 0.30)
# 紫软木塞：螺壳紫 + 珊瑚紫 = 明确的紫（不是灰）
CORK_DARK = core.mix(P.HERMIT_SHELL_DARK, P.SEA_SHADOW, 0.34)
CORK_BASE = core.mix(P.HERMIT_SHELL_BASE, P.CORAL_BASE, 0.62)
CORK_LIGHT = core.mix(P.HERMIT_SHELL_LIGHT, P.CORAL_LIGHT, 0.55)
CORK_SPEC = core.mix(P.HERMIT_SHELL_SPEC, P.CORAL_LIGHT, 0.40)

# --- bomb：深海铁球 + 珊瑚斑 / 藤壶 ---
BMB_IRON = P.IRON_BASE
BMB_IRON_DK = P.IRON_DARK
BMB_IRON_LT = P.IRON_LIGHT
BMB_IRON_SPEC = P.IRON_SPEC
BMB_SOCK = core.mix(P.IRON_DARK, P.IRON_BASE, 0.35)
CORAL_PATCH = core.mix(P.CORAL_PINK_DARK, P.IRON_DARK, 0.42)      # 珊瑚斑主体
CORAL_PATCH_LT = core.mix(P.CORAL_PINK_BASE, P.IRON_BASE, 0.40)   # 珊瑚斑受光边
FUSE_BASE = core.mix(P.WOOD_BASE, P.LEATHER_DARK, 0.30)         # 引信绳
FUSE_LIGHT = core.mix(P.WOOD_LIGHT, P.CONCH_BASE, 0.26)
FUSE_DK = core.mix(P.WOOD_DARK, P.SEA_SHADOW, 0.45)
FUSE_EMBER = P.ANGLER_LURE_BASE        # #ffd166
FUSE_EMBER_HOT = P.ANGLER_LURE_SPEC    # #fff6d0

# --- revive：粉紫 → 青的双色灵体（顶部刻意压饱和，否则会被 rim 洗成白）---
REV_TOP = core.mix(P.JELLY_CORE, P.CORAL_PINK_BASE, 0.46)    # 深粉
REV_PINK = core.mix(P.JELLY_CORE, P.CORAL_PINK_BASE, 0.22)   # 粉
REV_VIOLET = core.mix(P.JELLY_CORE, P.CORAL_BASE, 0.62)      # 粉紫
REV_TEAL = core.mix(P.JELLY_BASE, P.CORAL_BASE, 0.26)        # 青
REV_DEEP = core.mix(P.JELLY_DARK, P.CORAL_BASE, 0.20)        # 底部深青
REV_RIM = P.JELLY_GLOW
REV_CORE = core.mix(P.PEARL_SPEC, P.JELLY_LIGHT, 0.30)
REV_RING = core.mix(P.JELLY_DARK, P.CORAL_POLYP, 0.55)       # 饱和青（不能是白，否则糊成灰雾）
REV_RING_HOT = core.mix(P.JELLY_LIGHT, P.CORAL_POLYP, 0.40)  # 亮但不白

# --- scroll：羊皮纸 + 木轴 + 青漩涡 ---
PAPER_DK = P.BONE_DARK          # #8d8370 纸边
PAPER_BASE = P.BONE_BASE        # #ddd4bd 纸面
PAPER_LT = P.BONE_LIGHT         # #f4eedc 受光
PAPER_CHAR = core.mix(P.WOOD_DARK, P.SEA_SHADOW, 0.42)       # 焦边
PAPER_STAIN = core.mix(P.BONE_DARK, P.WOOD_BASE, 0.42)       # 水渍
SCROLL_ROLL_DK = P.WOOD_DARK
SCROLL_ROLL = P.WOOD_BASE
SCROLL_ROLL_LT = P.WOOD_LIGHT
SCROLL_ROLL_SPEC = P.WOOD_SPEC
SCROLL_TEAL = core.mix(P.CORAL_POLYP, P.SEA_DEEP, 0.20)      # 漩涡青（要显眼）
SCROLL_TEAL_LT = P.JELLY_GLOW
SCROLL_TEAL_HOT = P.PEARL_SPEC

ELX_LIQUID = [(0.00, ELX_TEAL_LIT), (0.09, ELX_TEAL), (0.28, ELX_CYAN),
              (0.56, ELX_BLUE), (0.84, ELX_NAVY), (1.00, ELX_ABYSS)]
REV_SHELL = [(0.00, REV_TOP), (0.26, REV_PINK), (0.56, REV_VIOLET),
             (0.82, REV_TEAL), (1.00, REV_DEEP)]
ROLL_GRAD = [(0.00, SCROLL_ROLL_DK), (0.16, SCROLL_ROLL),
             (0.34, SCROLL_ROLL_LT), (0.52, SCROLL_ROLL_SPEC),
             (0.72, SCROLL_ROLL), (1.00, SCROLL_ROLL_DK)]
PAPER_GRAD = [(0.00, PAPER_LT), (0.30, PAPER_BASE), (0.74, PAPER_BASE),
              (1.00, PAPER_DK)]


# ===========================================================================
# 小工具
# ===========================================================================
def _rgb(color):
    c = core._c(color)
    return (c[0], c[1], c[2])


def _ramp(stops, t):
    """按 (位置, 颜色) 表线性插值出一个 RGB。"""
    t = core.clamp01(t)
    for i in range(len(stops) - 1):
        p0, c0 = stops[i]
        p1, c1 = stops[i + 1]
        if t <= p1 or i == len(stops) - 2:
            u = 0.0 if p1 <= p0 else core.clamp01((t - p0) / (p1 - p0))
            return _rgb(core.mix(c0, c1, u))
    return _rgb(stops[-1][1])


def paint_vgrad(c, mask, stops, y0, y1):
    """在 mask 内沿竖向铺一条渐变（Canvas 只有平涂，渐变在这里补）。"""
    size = c.size
    top = c.p(y0)
    span = max(1.0, c.p(y1) - top)
    grad = Image.new("RGB", (size, size))
    d = ImageDraw.Draw(grad)
    for y in range(size):
        d.line([(0, y), (size, y)], fill=_ramp(stops, (y - top) / span))
    r, g, b = grad.split()
    c.img = Image.alpha_composite(c.img, Image.merge("RGBA", (r, g, b, mask)))
    return mask


def soften(mask, r):
    return mask.filter(ImageFilter.GaussianBlur(r))


def _catmull(p0, p1, p2, p3, t):
    """Catmull-Rom 样条插值（标量）。"""
    t2 = t * t
    t3 = t2 * t
    return 0.5 * (2.0 * p1 + (-p0 + p2) * t
                  + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
                  + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


def profile_mask(c, prof, steps=10):
    """由 ``[(y, half_width), ...]``（从上到下）生成左右对称的平滑剪影遮罩。

    比"堆几个圆角矩形"更能做出瓶 / 塔 / 伞这类有机轮廓：控制点之间走
    Catmull-Rom，肩线自然收拢，不会在收肩处露出矩形台阶。
    """
    m = len(prof)
    right = []
    for i in range(m - 1):
        p0 = prof[max(0, i - 1)]
        p1, p2 = prof[i], prof[i + 1]
        p3 = prof[min(m - 1, i + 2)]
        for k in range(steps):
            t = k / float(steps)
            right.append((_catmull(p0[1], p1[1], p2[1], p3[1], t),
                          _catmull(p0[0], p1[0], p2[0], p3[0], t)))
    right.append((prof[-1][1], prof[-1][0]))
    left = [(-x, y) for (x, y) in reversed(right)]
    return c.poly_mask(right + left)


def polyline_at(pts, t):
    """折线上按比例 t（0..1）取点，并返回该处法向单位向量。"""
    segs = []
    total = 0.0
    for i in range(len(pts) - 1):
        d = math.hypot(pts[i + 1][0] - pts[i][0], pts[i + 1][1] - pts[i][1])
        segs.append(d)
        total += d
    if total <= 0:
        return pts[0][0], pts[0][1], (0.0, -1.0)
    target = core.clamp01(t) * total
    acc = 0.0
    for i, d in enumerate(segs):
        if acc + d >= target or i == len(segs) - 1:
            u = 0.0 if d <= 0 else (target - acc) / d
            x = pts[i][0] + (pts[i + 1][0] - pts[i][0]) * u
            y = pts[i][1] + (pts[i + 1][1] - pts[i][1]) * u
            tx = pts[i + 1][0] - pts[i][0]
            ty = pts[i + 1][1] - pts[i][1]
            n = math.hypot(tx, ty) or 1.0
            return x, y, (-ty / n, tx / n)
        acc += d
    return pts[-1][0], pts[-1][1], (0.0, -1.0)


def sparkle(c, x, y, r, hot, warm, rays=4):
    """四芒星点：中心亮点 + 两根交叉的细芒（比 5 角星更像"闪"）。"""
    c.glow(soften(c.ellipse_mask(x, y, r * 1.5, r * 1.5), 7.0), warm, 0.55)
    c.poly(star_pts(x, y, r, r * 0.20, rays), hot)
    c.circle(x, y, r * 0.30, P.PEARL_SPEC)


def contact_shadow(c, cx, cy, rx, ry, strength=0.50):
    """贴地接触阴影：走 ghost 层，不参与描边膨胀。"""
    c.paint_ghost(soften(c.ellipse_mask(cx, cy, rx, ry), 9.0),
                  core.with_alpha(P.SEA_SHADOW, strength))


def heart_pts(n=180, cy=0.0, height=1.28):
    """经典心形参数曲线，等比缩放到指定高度并居中于 cy。"""
    raw = []
    for i in range(n):
        t = 2.0 * math.pi * i / float(n)
        x = 16.0 * (math.sin(t) ** 3)
        y = (13.0 * math.cos(t) - 5.0 * math.cos(2.0 * t)
             - 2.0 * math.cos(3.0 * t) - math.cos(4.0 * t))
        raw.append((x, -y))                      # 图像坐标 y 向下
    xs = [p[0] for p in raw]
    ys = [p[1] for p in raw]
    cx0 = (min(xs) + max(xs)) / 2.0
    s = height / (max(ys) - min(ys))
    y0 = min(ys)
    return [((x - cx0) * s, (y - y0) * s - height * 0.5 + cy) for (x, y) in raw]


def wavy(x0, x1, y, amp, phase, n=30):
    """一条轻微波浪的水平线（旧纸的边缘）。"""
    out = []
    for i in range(n + 1):
        t = i / float(n)
        out.append((x0 + (x1 - x0) * t, y + amp * math.sin(t * 5.2 + phase)))
    return out


# ===========================================================================
# 1) elixir —— 深海灵药
# ===========================================================================
def draw_elixir():
    c = Canvas()

    # ---- 瓶身剪影：细长颈 + 自然收肩 + 圆底（profile_mask 平滑）----
    prof = [(-0.690, 0.132),
            (-0.652, 0.162),      # 瓶口唇
            (-0.616, 0.152),
            (-0.580, 0.090),      # 收颈
            (-0.532, 0.078),
            (-0.140, 0.080),      # 长颈（"高挑"的关键）
            (-0.050, 0.162),
            (0.048, 0.302),
            (0.170, 0.368),
            (0.520, 0.374),
            (0.700, 0.342),
            (0.798, 0.250),
            (0.842, 0.122),
            (0.846, 0.000)]
    glass = profile_mask(c, prof, steps=10)

    # ---- 玻璃底（上亮下暗，但比药液淡）----
    paint_vgrad(c, glass, [(0.00, P.PEARL_LIGHT), (0.35, ELX_GLASS),
                           (1.00, ELX_GLASS_DK)], -0.690, 0.846)
    # 右侧圆柱暗面 + 左侧受光
    c.paint(Canvas.clip(soften(c.rect_mask(0.180, -0.60, 0.46, 0.90), 12.0), glass),
            core.with_alpha(P.SEA_BASE, 0.20))
    c.paint(Canvas.clip(soften(c.rect_mask(-0.46, -0.60, -0.140, 0.90), 14.0), glass),
            core.with_alpha(P.PEARL_SPEC, 0.22))

    # ---- 药液：灌到瓶肩，青 → 深蓝（不做花哨，纯渐变 + 液面）----
    liquid = Canvas.clip(c.rect_mask(-0.62, 0.006, 0.62, 1.00), glass)
    paint_vgrad(c, liquid, ELX_LIQUID, 0.006, 0.846)
    # 液面：亮椭圆 + 一道更亮的反光唇
    c.paint(Canvas.clip(c.ellipse_mask(0.0, 0.014, 0.344, 0.074), glass), ELX_TEAL)
    c.paint(Canvas.clip(c.ellipse_mask(-0.052, 0.002, 0.238, 0.040), glass),
            ELX_TEAL_LIT)
    # 4 颗上浮气泡（和 potion_red 同款，保持家族感）
    for (bx, by, br) in [(-0.190, 0.300, 0.048), (0.150, 0.452, 0.036),
                         (0.006, 0.596, 0.026), (0.238, 0.240, 0.022)]:
        c.paint(Canvas.clip(c.ellipse_mask(bx, by, br, br * 0.94), liquid),
                core.with_alpha(ELX_TEAL_LIT, 0.78))
        c.paint(Canvas.clip(c.ellipse_mask(bx - br * 0.30, by - br * 0.32,
                                           br * 0.36, br * 0.30), liquid),
                P.PEARL_SPEC)
    # 瓶底沉积
    c.paint(Canvas.clip(soften(c.ellipse_mask(0.0, 0.860, 0.372, 0.104), 8.0), glass),
            core.with_alpha(ELX_ABYSS, 0.85))

    # ---- 玻璃高光：一根竖条（RPG 药水图标的标准语汇）----
    c.paint(Canvas.clip(c.rect_mask(-0.296, 0.176, -0.222, 0.660, radius=0.030), glass),
            P.PEARL_SPEC)
    c.paint(Canvas.clip(soften(c.rect_mask(-0.302, 0.150, -0.208, 0.700, radius=0.040),
                               3.5), glass),
            core.with_alpha(P.PEARL_SPEC, 0.45))
    # 瓶肩大柔光（既有素材的"一个强中心高光"）
    c.paint(Canvas.clip(soften(c.ellipse_mask(-0.230, 0.300, 0.190, 0.150), 10.0), glass),
            core.with_alpha(P.PEARL_SPEC, 0.34))
    # 细颈高光
    c.paint(Canvas.clip(c.rect_mask(-0.052, -0.500, -0.014, -0.200, radius=0.016), glass),
            core.with_alpha(P.PEARL_SPEC, 0.88))
    # 瓶口亮边
    c.paint(Canvas.clip(c.rect_mask(-0.150, -0.678, 0.150, -0.646, radius=0.014), glass),
            P.PEARL_SPEC)

    # ---- 金饰：颈根金箍（在瓶颈上，不压软木塞）----
    c.paint(Canvas.clip(c.rect_mask(-0.104, -0.512, 0.104, -0.436, radius=0.018), glass),
            P.GOLD_DARK)
    c.paint(Canvas.clip(c.rect_mask(-0.104, -0.512, 0.104, -0.474, radius=0.014), glass),
            P.GOLD_BASE)
    c.paint(Canvas.clip(c.rect_mask(-0.104, -0.508, 0.104, -0.492, radius=0.008), glass),
            P.GOLD_LIGHT)

    # ---- 紫软木塞：整块坐在瓶口上，够高、够紫 ----
    cork = Canvas.union(
        c.rect_mask(-0.118, -0.870, 0.118, -0.690, radius=0.030),
        c.ellipse_mask(0.0, -0.868, 0.118, 0.044),
        c.rect_mask(-0.132, -0.716, 0.132, -0.686, radius=0.014))
    c.paint(cork, CORK_BASE)
    c.paint(Canvas.clip(c.rect_mask(-0.132, -0.880, -0.032, -0.680), cork), CORK_LIGHT)
    c.paint(Canvas.clip(soften(c.rect_mask(0.048, -0.880, 0.132, -0.680), 4.0), cork),
            core.with_alpha(CORK_DARK, 0.85))
    c.paint(Canvas.clip(c.ellipse_mask(-0.046, -0.874, 0.062, 0.026), cork), CORK_SPEC)
    # 极简软木颗粒（3 点足够，再多就脏）
    for (mx, my, mr) in [(-0.070, -0.802, 0.013), (0.034, -0.766, 0.011),
                         (0.062, -0.836, 0.009)]:
        c.paint(Canvas.clip(c.ellipse_mask(mx, my, mr, mr), cork), CORK_DARK)

    # ---- 淡金光晕 + 星点（"比红药水贵重"的唯一信号）----
    c.paint_ghost(soften(c.ellipse_mask(0.0, 0.140, 0.560, 0.640), 20.0),
                  core.with_alpha(P.GOLD_LIGHT, 0.13))
    sparkle(c, 0.502, -0.238, 0.070, P.GOLD_SPEC, P.GOLD_LIGHT)
    sparkle(c, -0.478, -0.052, 0.050, P.GOLD_SPEC, P.GOLD_LIGHT)
    sparkle(c, 0.436, 0.520, 0.038, P.GOLD_SPEC, P.GOLD_BASE)

    contact_shadow(c, 0.0, 0.862, 0.292, 0.040, 0.55)
    # rim_band 收窄：软木塞就在内容最顶端，默认 0.30 的轮廓光会把它洗成灰白，
    # 紫塞子必须活下来。
    return c.finish(rim_band=0.13)


# ===========================================================================
# 2) bomb —— 深海炸弹
# ===========================================================================
def _barnacle(c, x, y, r, region):
    """一枚藤壶：灰白锥壳 + 火山口 + 受光边（与沉船宝箱同一套生物）。"""
    c.paint(Canvas.clip(c.ellipse_mask(x, y, r, r * 0.92), region), P.BARNACLE_BASE)
    c.paint(Canvas.clip(c.ellipse_mask(x, y + r * 0.14, r * 0.84, r * 0.74), region),
            P.BARNACLE_DARK)
    c.paint(Canvas.clip(c.ellipse_mask(x, y + r * 0.14, r * 0.42, r * 0.34), region),
            P.BARNACLE_ORIFICE)
    c.paint(Canvas.clip(c.ellipse_mask(x - r * 0.30, y - r * 0.34, r * 0.32, r * 0.20),
                        region), P.BARNACLE_LIGHT)


def draw_bomb():
    c = Canvas()

    CX, CY, R = 0.0, 0.212, 0.618
    ball = c.ellipse_mask(CX, CY, R, R)

    # ---- 铁球：一个球体，全靠明暗撑体积（不堆结构）----
    c.paint(ball, BMB_IRON)
    # 右下大暗面
    c.paint(Canvas.clip(soften(c.ellipse_mask(CX + 0.250, CY + 0.270,
                                              0.470, 0.440), 15.0), ball),
            core.with_alpha(BMB_IRON_DK, 0.92))
    # 左下 / 底部再压一层
    c.paint(Canvas.clip(soften(c.ellipse_mask(CX - 0.180, CY + 0.520,
                                              0.320, 0.220), 12.0), ball),
            core.with_alpha(P.SEA_SHADOW, 0.44))
    # 左上大柔光
    c.paint(Canvas.clip(soften(c.ellipse_mask(CX - 0.218, CY - 0.208,
                                              0.400, 0.360), 13.0), ball),
            core.with_alpha(BMB_IRON_LT, 0.90))
    # 中心强高光（既有素材的"一个大而柔的白斑"）
    c.paint(Canvas.clip(soften(c.ellipse_mask(CX - 0.256, CY - 0.250,
                                              0.152, 0.128), 7.0), ball),
            core.with_alpha(BMB_IRON_SPEC, 0.85))
    c.paint(Canvas.clip(c.ellipse_mask(CX - 0.262, CY - 0.258, 0.072, 0.058), ball),
            core.with_alpha(P.PEARL_SPEC, 0.92))
    # 顶部冷青轮廓光（与其他素材同一套 rim 语言）
    c.paint(Canvas.clip(soften(c.ellipse_mask(CX, CY + 0.060, R * 0.94, R * 0.92),
                               16.0), Canvas.cut(ball, soften(
                                   c.ellipse_mask(CX, CY + 0.104, R * 0.90, R * 0.88),
                                   14.0))),
            core.with_alpha(P.SEA_BEAM, 0.62))

    # ---- 珊瑚斑：贴着**左下半边**生长（不对称 = 不是一张脸）----
    for (px, py, prx, pry, pa) in [(-0.330, 0.430, 0.185, 0.150, 0.90),
                                   (-0.412, 0.186, 0.108, 0.096, 0.74),
                                   (-0.128, 0.606, 0.098, 0.074, 0.66)]:
        c.paint(Canvas.clip(soften(c.ellipse_mask(px, py, prx, pry), 6.0), ball),
                core.with_alpha(CORAL_PATCH, pa))
        c.paint(Canvas.clip(soften(c.ellipse_mask(px - prx * 0.16, py - pry * 0.30,
                                                  prx * 0.62, pry * 0.44), 5.0), ball),
                core.with_alpha(CORAL_PATCH_LT, pa * 0.80))

    # ---- 藤壶：全部挤在右下角一小片（聚集才有"附着生长"感）----
    _barnacle(c, 0.372, 0.398, 0.070, ball)
    _barnacle(c, 0.268, 0.500, 0.052, ball)
    _barnacle(c, 0.398, 0.276, 0.042, ball)

    # ---- 铸缝：一条竖的接缝过顶（横向弧会被读成"笑脸"）----
    seam = [(CX + 0.026 - 0.070 * (1.0 - (t / 10.0) ** 2), CY - R * 0.94 + R * 1.88 * t / 10.0)
            for t in range(11)]
    c.paint(Canvas.clip(c.line_mask(seam, 2.0, cap=False), ball),
            core.with_alpha(P.SEA_SHADOW, 0.50))
    c.paint(Canvas.clip(c.line_mask([(x - 0.010, y) for (x, y) in seam], 1.1, cap=False),
                        ball), core.with_alpha(BMB_IRON_LT, 0.30))

    # ---- 引信接口：球顶的铸铁座 ----
    sock = Canvas.union(c.rect_mask(-0.132, -0.500, 0.132, -0.352, radius=0.040),
                        c.ellipse_mask(0.0, -0.500, 0.132, 0.058))
    c.paint(sock, BMB_SOCK)
    c.paint(Canvas.clip(c.rect_mask(-0.132, -0.500, -0.020, -0.352), sock),
            core.with_alpha(BMB_IRON_LT, 0.70))
    c.paint(Canvas.clip(c.rect_mask(0.062, -0.500, 0.132, -0.352), sock),
            core.with_alpha(P.SEA_SHADOW, 0.42))
    c.paint(Canvas.clip(c.ellipse_mask(0.0, -0.500, 0.132, 0.058), sock),
            core.with_alpha(BMB_IRON_DK, 0.55))
    for rx in (-0.086, 0.086):
        c.paint(Canvas.clip(c.ellipse_mask(rx, -0.416, 0.019, 0.019), sock),
                BMB_IRON_LT)

    # ---- 引信：一段上扬的绳，3 道缠绕纹 ----
    fuse = [(0.000, -0.512), (0.028, -0.606), (0.096, -0.690),
            (0.196, -0.744), (0.298, -0.760)]
    c.paint(c.line_mask(fuse, W_FUSE + 2.6, cap=True), P.INK)
    c.paint(c.line_mask(fuse, W_FUSE, cap=True), FUSE_BASE)
    c.paint(c.line_mask([(x - 0.008, y - 0.010) for (x, y) in fuse],
                        max(1.4, W_FUSE * 0.34), cap=True), FUSE_LIGHT)
    for t in (0.24, 0.46, 0.68):
        px, py, (nx, ny) = polyline_at(fuse, t)
        d = W_FUSE * (2.0 / core.SIZE) * 0.50
        c.paint(c.line_mask([(px - nx * d, py - ny * d),
                             (px + nx * d, py + ny * d)], W_WRAP, cap=True), FUSE_DK)

    # ---- 火星 ----
    EX, EY = 0.312, -0.766
    c.glow(soften(c.ellipse_mask(EX, EY, 0.150, 0.150), 10.0), P.GLOW_WARM, 0.80)
    c.paint(c.ellipse_mask(EX, EY, 0.070, 0.066), FUSE_EMBER)
    c.paint(c.ellipse_mask(EX - 0.010, EY - 0.012, 0.040, 0.036), FUSE_EMBER_HOT)
    c.poly(star_pts(EX, EY, 0.140, 0.030, 4), core.with_alpha(FUSE_EMBER, 0.62))
    for (sx, sy, sr) in [(0.404, -0.856, 0.020), (0.196, -0.852, 0.014),
                         (0.372, -0.688, 0.012)]:
        c.circle(sx, sy, sr, core.with_alpha(FUSE_EMBER_HOT, 0.90))

    contact_shadow(c, 0.0, 0.836, 0.560, 0.052, 0.58)
    return c.finish()


# ===========================================================================
# 3) revive —— 潮汐之心
# ===========================================================================
def _arc_mask(c, cx, cy, rx, ry, a0, a1, width):
    """弧线遮罩（Canvas 只有 paint 版 arc，这里要拿 mask 做渐隐）。"""
    m = c._mask()
    ImageDraw.Draw(m).arc(
        [c.p(cx - rx), c.p(cy - ry), c.p(cx + rx), c.p(cy + ry)],
        a0, a1, fill=255, width=max(1, int(round(width * core.SS))))
    return m


def _fading_arc(c, cx, cy, rx, ry, a0, a1, col, width, al_max, halo=7.0):
    """两端渐隐的弧线（潮汐水光的基本笔触）。

    整条弧如果 alpha 恒定，两端会像被切断的硬棍子；这里拆成若干小段，
    alpha 走 sin 包络，两端自然消失。
    """
    steps = 14
    for i in range(steps):
        t0 = a0 + (a1 - a0) * i / float(steps)
        t1 = a0 + (a1 - a0) * (i + 1) / float(steps) + 1.5
        u = (i + 0.5) / float(steps)
        al = al_max * (math.sin(math.pi * u) ** 0.8)
        if al <= 0.01:
            continue
        m = _arc_mask(c, cx, cy, rx, ry, t0, t1, width)
        c.paint_ghost(soften(m, halo), core.with_alpha(col, al * 0.42))
        c.paint_ghost(m, core.with_alpha(col, al))


def draw_revive():
    c = Canvas()

    CY = 0.012
    body = c.poly_mask(heart_pts(n=200, cy=CY, height=1.280))

    # ---- 潮汐环光：**不画闭合环**（闭合=画框，会和核心读成"眼睛"）----
    # 改成心形下方几道同心渐隐弧（水流的等高线）。⚠️ 不要在上方补弧 ——
    # 心形顶端的凹口正好露出来，会变成两颗漂着的碎屑。
    for (rr, wd, al) in [(0.720, 2.4, 0.88), (0.800, 1.9, 0.60), (0.876, 1.5, 0.34)]:
        _fading_arc(c, 0.0, CY + 0.120, rr, rr * 0.80, 26.0, 154.0,
                    REV_RING_HOT if rr < 0.76 else REV_RING, wd, al)

    # ---- 半透明胶质本体：粉 → 紫 → 青 ----
    c.paint(body, REV_PINK)
    paint_vgrad(c, body, REV_SHELL, CY - 0.560, CY + 0.560)
    # 右侧压暗（统一左上光）
    c.paint(Canvas.clip(soften(c.rect_mask(0.240, -0.70, 0.80, 0.80), 15.0), body),
            core.with_alpha(REV_DEEP, 0.46))
    # 左下透亮（半透明感）
    c.paint(Canvas.clip(soften(c.ellipse_mask(-0.200, 0.420, 0.310, 0.210), 12.0), body),
            core.with_alpha(REV_RIM, 0.24))

    # ---- 伞隔膜：从**下方**核心位置向下放射（远离中枢，避免"眼睑"感）----
    # ⚠️ 必须用 _arc_mask() 拿裸遮罩再 clip：Canvas.arc() 是"画上去并返回遮罩"，
    # 直接 Canvas.clip(c.arc(...)) 会先把未裁剪的弧画到画布上，裁好的那份白算 ——
    # 弧半径 0.560 从 CY+0.560 算起，未裁剪时会一路漏到画布底边。
    for (a0, a1) in [(48, 86), (96, 134), (26, 52), (140, 166)]:
        rib = _arc_mask(c, 0.0, CY + 0.560, 0.560, 0.560, a0, a1, W_RIB)
        c.paint(Canvas.clip(rib, body), core.with_alpha(REV_RIM, 0.30))

    # ---- 核心：小颗发光珍珠（大而不亮的圆会被读成眼白）----
    c.glow(soften(c.ellipse_mask(0.0, CY + 0.010, 0.196, 0.200), 13.0),
           P.JELLY_GLOW, 0.66)
    c.paint(c.ellipse_mask(0.0, CY + 0.010, 0.104, 0.108), REV_CORE)
    c.paint(c.ellipse_mask(-0.026, CY - 0.018, 0.050, 0.048), P.PEARL_SPEC)
    c.paint(c.ellipse_mask(-0.032, CY - 0.028, 0.022, 0.020), P.JELLY_SPEC)

    # ---- 左上轮廓光 ----
    c.paint(Canvas.clip(Canvas.cut(soften(body, 2.4),
                                   soften(c.ellipse_mask(0.040, CY + 0.052,
                                                         0.880, 0.880), 2.6)),
                        c.rect_mask(-1.0, -1.0, 0.30, CY - 0.20)),
            core.with_alpha(REV_RIM, 0.64))

    # ---- 环上的水珠 ----
    for (dx, dy, dr) in [(-0.706, 0.486, 0.048), (0.668, -0.238, 0.036)]:
        c.circle(dx, dy, dr, core.with_alpha(REV_RING_HOT, 0.96))
        c.circle(dx - dr * 0.32, dy - dr * 0.34, dr * 0.42, P.PEARL_SPEC)

    # ---- 星点 ----
    sparkle(c, 0.470, 0.472, 0.058, P.PEARL_SPEC, REV_RING_HOT)
    sparkle(c, -0.452, -0.360, 0.044, P.PEARL_SPEC, REV_RING_HOT)

    return c.finish(rim_band=0.16)


# ===========================================================================
# 4) scroll_tp —— 回城卷轴
# ===========================================================================
def _rod(c, yc, xr=0.760, hr=0.116):
    """横置的木质卷轴杆：胶囊身 + 圆柱渐变 + 两端轴头。"""
    body = Canvas.union(
        c.rect_mask(-xr, yc - hr, xr, yc + hr, radius=hr),
        c.ellipse_mask(-xr, yc, hr * 0.86, hr),
        c.ellipse_mask(xr, yc, hr * 0.86, hr))
    c.paint(body, SCROLL_ROLL)
    paint_vgrad(c, body, ROLL_GRAD, yc - hr, yc + hr)
    # 轴头（比杆略粗一圈，做出"卷轴棍"的层次）
    for sx in (-1.0, 1.0):
        cap = c.ellipse_mask(sx * xr, yc, hr * 1.16, hr * 1.16)
        c.paint(cap, SCROLL_ROLL_DK)
        c.paint(Canvas.clip(c.ellipse_mask(sx * xr - hr * 0.34, yc - hr * 0.36,
                                           hr * 0.56, hr * 0.52), cap),
                SCROLL_ROLL_LT)
        # 同上：用裸遮罩再 clip，避免未裁剪的圆先被画到画布上
        cap_ring = _arc_mask(c, sx * xr, yc, hr * 0.62, hr * 0.62, 0, 360, 1.6)
        c.paint(Canvas.clip(cap_ring, cap),
                core.with_alpha(SCROLL_ROLL_DK, 0.70))
    return body


def draw_scroll_tp():
    c = Canvas()

    TOP_Y, BOT_Y = -0.646, 0.664
    HX = 0.648
    TOP_E, BOT_E = TOP_Y + 0.104, BOT_Y - 0.104

    # ---- 纸面：左右边缘带轻微起伏（被反复卷过的旧纸）----
    # ⚠️ 顶点必须首尾相接、单向绕一圈：
    #   左边缘 上→下 → 底边 左→右 → 右边缘 下→上 → 顶边 右→左。
    # 任何一段方向反了，poly_mask 都会画出一个自交的"蝴蝶结 / X 形旗子"
    # （这就是前两版翻车的根因：底边当时是右→左，和左边缘的终点对不上）。
    left_pts, right_pts = [], []
    N = 26
    for i in range(N + 1):
        t = i / float(N)
        yy = TOP_E + (BOT_E - TOP_E) * t
        wob = 0.020 * math.sin(t * 4.4 + 0.8) - 0.012 * t
        left_pts.append((-HX + wob * 0.6, yy))          # 上 → 下
        right_pts.append((HX + wob * 0.6, yy))          # 上 → 下
    top_pts = [(x, TOP_E + 0.018 * math.sin(x * 3.4 + 0.6)) for x in
               [-HX + (2 * HX) * i / 18.0 for i in range(19)]]     # 左 → 右
    bot_pts = [(x, BOT_E + 0.016 * math.sin(x * 3.0 + 2.2)) for x in
               [-HX + (2 * HX) * i / 18.0 for i in range(19)]]     # 左 → 右
    ring_pts = (left_pts + bot_pts + list(reversed(right_pts))
                + list(reversed(top_pts)))
    paper = c.poly_mask(ring_pts)

    paint_vgrad(c, paper, PAPER_GRAD, TOP_E - 0.02, BOT_E + 0.02)
    # 左亮右暗（统一左上光）
    c.paint(Canvas.clip(soften(c.rect_mask(-HX, -0.90, -0.160, 0.90), 16.0), paper),
            core.with_alpha(PAPER_LT, 0.55))
    c.paint(Canvas.clip(soften(c.rect_mask(0.210, -0.90, HX, 0.90), 18.0), paper),
            core.with_alpha(PAPER_DK, 0.34))
    # 两侧卷曲阴影（暗示纸是卷着的）
    for sx in (-1.0, 1.0):
        xa, xb = sorted((sx * (HX - 0.148), sx * (HX - 0.026)))
        c.paint(Canvas.clip(soften(c.rect_mask(xa, -0.90, xb, 0.90), 9.0), paper),
                core.with_alpha(PAPER_DK, 0.42))

    # ---- 焦边 / 磨损（复用同一条 ring_pts，保证内外轮廓同向）----
    inset = c.poly_mask([(x * 0.962, y * 0.958 + 0.004) for (x, y) in ring_pts])
    edge = Canvas.cut(soften(paper, 1.8), soften(inset, 1.8))
    c.paint(edge, core.with_alpha(PAPER_CHAR, 0.82))
    for (sx, sy, srx, sry) in [(-0.470, TOP_E + 0.070, 0.130, 0.052),
                               (0.452, BOT_E - 0.058, 0.140, 0.056),
                               (0.088, TOP_E + 0.026, 0.104, 0.042)]:
        c.paint(Canvas.clip(soften(c.ellipse_mask(sx, sy, srx, sry), 5.0), edge),
                core.with_alpha(PAPER_CHAR, 0.78))

    # ---- 传送门符号：青色漩涡（不是文字）----
    SY = 0.006
    c.glow(soften(c.ellipse_mask(0.0, SY, 0.300, 0.300), 14.0), P.JELLY_GLOW, 0.50)
    # 外环：4 段弧（留缺口 = "门在转"）
    for (a0, a1) in [(-40, 44), (50, 134), (140, 224), (230, 314)]:
        c.arc(0.0, SY, 0.316, 0.316, a0, a1, SCROLL_TEAL, W_RING)
    for a in (2, 92, 182, 272):
        ar = math.radians(a)
        c.circle(0.316 * math.cos(ar), SY + 0.316 * math.sin(ar), 0.026, SCROLL_TEAL)
    # 内层阿基米德螺旋：一圈半
    spiral_o, spiral_i = [], []
    NSP = 96
    for i in range(NSP + 1):
        t = i / float(NSP)
        ang = -math.pi * 0.5 + t * 1.72 * 2.0 * math.pi
        rr = 0.024 + 0.186 * t
        spiral_o.append((rr * math.cos(ang), SY + rr * math.sin(ang)))
        spi = max(0.006, rr - 0.024)
        spiral_i.append((spi * math.cos(ang), SY + spi * math.sin(ang)))
    c.line(spiral_o, SCROLL_TEAL, W_SWIRL)
    c.line(spiral_i, SCROLL_TEAL_LT, 1.8)
    c.circle(0.0, SY, 0.048, core.with_alpha(SCROLL_TEAL_HOT, 0.96))
    c.circle(-0.012, SY - 0.013, 0.021, P.PEARL_SPEC)

    # ---- 上下木轴 ----
    _rod(c, TOP_Y)
    _rod(c, BOT_Y)
    contact_shadow(c, 0.0, 0.812, 0.640, 0.044, 0.52)
    # 上木轴正好落在内容最顶端，finish() 的顶部轮廓光（rim_color 是冷青 #a8f0f7）
    # 会把它整条洗成灰蓝，和下面那根棕木轴看着像两种材料。
    # 木轴自己已经带了圆柱渐变高光（ROLL_GRAD 的 0.34/0.52 段），
    # 所以这里直接关掉 rim，让木头本色占满整条轴。
    return c.finish(rim=False)


# ===========================================================================
# 生成
# ===========================================================================
BUILDERS = [
    ("elixir", draw_elixir),
    ("bomb", draw_bomb),
    ("revive", draw_revive),
    ("scroll_tp", draw_scroll_tp),
]


def build_all():
    return {name: fn() for name, fn in BUILDERS}


# ===========================================================================
# 对照图
# ===========================================================================
BG = (10, 32, 41)
HEAD = (168, 232, 240)
SUB = (108, 152, 168)
NEW = (124, 226, 204)
OLD = (152, 170, 180)
CHECKER = [(32, 40, 50), (22, 28, 36)]
PAD = 26
EXISTING = ("potion_red", "potion_blue", "gem_red", "sword", "key_yellow")
FONT_CANDIDATES = [
    "C:/Windows/Fonts/msyh.ttc",
    "C:/Windows/Fonts/msyhl.ttc",
    "C:/Windows/Fonts/simhei.ttf",
]


def _font(size):
    for path in FONT_CANDIDATES:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size)
            except Exception:
                continue
    try:
        return ImageFont.load_default(size=size)
    except Exception:
        return ImageFont.load_default()


def _checker(d, x, y, w, h, sq=16):
    for gy in range(0, h, sq):
        for gx in range(0, w, sq):
            d.rectangle([x + gx, y + gy,
                         min(x + gx + sq - 1, x + w - 1),
                         min(y + gy + sq - 1, y + h - 1)],
                        fill=CHECKER[((gx // sq) + (gy // sq)) % 2])


def _load_existing(size):
    out = []
    for n in EXISTING:
        p = os.path.join(SPRITES, n + ".png")
        if not os.path.exists(p):
            continue
        im = Image.open(p).convert("RGBA")
        if im.size != (size, size):
            im = im.resize((size, size), Image.LANCZOS)
        out.append((n, im))
    return out


def make_preview(images, out_path, size=96):
    ZOOM = 4
    zp = size * ZOOM
    gap = 16
    cell = zp + gap
    n_new = len(images)
    existing = _load_existing(size)
    half = size // 2

    f_title = _font(23)
    f_name = _font(17)
    f_sub = _font(13)

    W = PAD * 2 + cell * n_new
    H = (PAD + 36 + zp + 44 + 26 + size + 40 + 24 + half + 34 + PAD)
    sheet = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(sheet)

    y = PAD
    d.text((PAD, y), "深海遗物图标   Ocean Relic Icons", font=f_title, fill=HEAD)
    d.text((PAD + 392, y + 8),
           "96x96 RGBA / 4x supersample / unified ink outline / same spec as existing",
           font=f_sub, fill=SUB)
    y += 36

    # --- 4x 放大（NEAREST：像素原样，看边缘有无糊边 / 白边 / 背景残留）---
    for i, (name, im) in enumerate(images.items()):
        x = PAD + i * cell
        _checker(d, x, y, zp, zp)
        big = im.resize((zp, zp), Image.NEAREST)
        sheet.paste(big, (x, y), big)
        bbox = im.getchannel("A").getbbox()
        d.text((x, y + zp + 7), "%s  %dx" % (name, ZOOM), font=f_name, fill=NEW)
        d.text((x, y + zp + 28),
               "content %dx%d   margins L%d T%d R%d B%d" % (
                   bbox[2] - bbox[0], bbox[3] - bbox[1], bbox[0], bbox[1],
                   size - bbox[2], size - bbox[3]),
               font=f_sub, fill=SUB)
    y += zp + 44

    # --- 96 实尺：新 4 + 旧 5 ---
    # ⚠️ 这一行不能沿用上面 4x 的 cell 步距（400px），否则 9 个图标会顶出画布右边。
    # 实尺行统一用 size+24 的紧凑步距。
    d.text((PAD, y), "actual size 96px  /  背包格子内的实际大小", font=f_sub, fill=SUB)
    y += 26
    xx = PAD
    for name, im in images.items():
        d.rectangle([xx - 3, y - 3, xx + size + 2, y + size + 2], fill=CHECKER[1])
        sheet.paste(im, (xx, y), im)
        d.text((xx, y + size + 6), name, font=f_sub, fill=NEW)
        xx += size + 24
    xx += 14
    for name, im in existing:
        d.rectangle([xx - 3, y - 3, xx + size + 2, y + size + 2], fill=CHECKER[1])
        sheet.paste(im, (xx, y), im)
        d.text((xx, y + size + 6), name, font=f_sub, fill=OLD)
        xx += size + 24
    y += size + 40

    # --- 48px 缩小（背包半尺寸显示时还认得出吗）---
    # 步距要比 half 宽不少，否则 "potion_blue" / "gem_red" 这类长名字会糊在一起。
    d.text((PAD, y), "half size 48px  /  缩小后是否还认得出", font=f_sub, fill=SUB)
    y += 24
    xx = PAD
    step_h = half + 58
    for name, im in images.items():
        small = im.resize((half, half), Image.LANCZOS)
        d.rectangle([xx - 3, y - 3, xx + half + 2, y + half + 2], fill=CHECKER[1])
        sheet.paste(small, (xx, y), small)
        d.text((xx, y + half + 6), name, font=f_sub, fill=NEW)
        xx += step_h
    xx += 14
    for name, im in existing:
        small = im.resize((half, half), Image.LANCZOS)
        d.rectangle([xx - 3, y - 3, xx + half + 2, y + half + 2], fill=CHECKER[1])
        sheet.paste(small, (xx, y), small)
        d.text((xx, y + half + 6), name, font=f_sub, fill=OLD)
        xx += step_h

    d.text((PAD, H - PAD - 12),
           "绿色 = 本次新增 4 张      灰色 = 既有素材（比对尺寸 / 描边 / 光照 / 色温是否一致）",
           font=f_sub, fill=SUB)

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    sheet.save(out_path)
    print("SHEET", out_path, sheet.size)
    return sheet


def main():
    print("Pillow", __import__("PIL").__version__, "| SIZE", core.SIZE,
          "| OUTLINE_W", core.OUTLINE_W)
    imgs = build_all()
    for name, im in imgs.items():
        path = core.save(im, name, SPRITES)
        bbox = im.getchannel("A").getbbox()
        margins = (bbox[0], bbox[1], im.width - bbox[2], im.height - bbox[3])
        px = im.load()
        darkest, dark_at = (255, 255, 255), None
        for yy in range(im.height):
            for xx in range(im.width):
                r, g, b, a = px[xx, yy]
                if a > 200 and (r + g + b) < sum(darkest):
                    darkest, dark_at = (r, g, b), (xx, yy)
        print("  %-10s %s\n      bbox=%s content=%dx%d margins=%s  ink=%s @%s"
              % (name, path, bbox, bbox[2] - bbox[0], bbox[3] - bbox[1],
                 margins, darkest, dark_at))
    make_preview(imgs, os.path.join(DOCS, "bag_icons_preview.png"), core.SIZE)
    return 0


if __name__ == "__main__":
    sys.exit(main())

# -*- coding: utf-8 -*-
"""升阶材料 / 五种各具特色的深海圣物（全面重绘版）。

  gem_up_green   淬潮石   → 绿品（海玉符文石 + 海藻金丝 + 浮泡）
  gem_up_blue    凝露珠   → 蓝品（扇贝托起湛蓝冰露明珠 + 水纹光晕）
  gem_up_purple  深渊紫晶 → 紫品（悬浮八面体紫晶核 + 奥术星环 + 碎晶）
  gem_up_gold    鎏金珊瑚 → 金品（枝状鎏金海珊瑚冠 + 暖金明珠）
  gem_up_red     炽血珊瑚 → 红品（双角赤红海珊瑚 + 熔岩红宝火心）

五种材料拥有完全不同的剪影与深海圣物意象，同时保留各自的目标品级主色
（与 src/book_data.h 的 grade_color() 严格对应），一眼即可区分。
"""

from __future__ import annotations

import math
import os

from PIL import ImageFilter

import core
from core import Canvas, circle_pts, star_pts
import palette as P
from terrain import scallop, lw


def _glow(c: Canvas, cx: float, cy: float, rx: float, ry: float, color, alpha: float, blur_px: float = 5.0):
    m = c.ellipse_mask(cx, cy, rx * 0.72, ry * 0.72).filter(ImageFilter.GaussianBlur(blur_px * core.SS))
    c.paint_ghost(m, core.with_alpha(color, alpha))


def _tapered_branch(c: Canvas, pts: list, w_start: float, w_end: float, col_dark, col_mid, col_light):
    """画一根粗壮圆润、由粗到细自然收尖的有机珊瑚枝（绝非 1px 细棍）。"""
    segs = len(pts) - 1
    if segs <= 0:
        return
    # 先沿路径插值，用密集实心圆堆出饱满的有机肉感分支
    samples = []
    for i in range(segs):
        x0, y0 = pts[i]
        x1, y1 = pts[i + 1]
        steps = 12
        for s in range(steps + 1):
            t_loc = s / float(steps)
            t_all = (i + t_loc) / float(segs)
            x = x0 + (x1 - x0) * t_loc
            y = y0 + (y1 - y0) * t_loc
            r = w_start + (w_end - w_start) * t_all
            samples.append((x, y, r))
    for x, y, r in samples:
        c.circle(x, y, r * 1.18, col_dark)
    for x, y, r in samples:
        c.circle(x, y, r, col_mid)
    for x, y, r in samples:
        c.circle(x - r * 0.24, y - r * 0.22, r * 0.45, col_light)


GRADE_MATERIALS = [
    ("gem_up_green", "淬潮石", 2, "#4ade80"),
    ("gem_up_blue", "凝露珠", 3, "#60a5fa"),
    ("gem_up_purple", "深渊紫晶", 4, "#c084fc"),
    ("gem_up_gold", "鎏金珊瑚", 5, "#fbbf24"),
    ("gem_up_red", "炽血珊瑚", 6, "#f87171"),
]


def _shades(base_hex: str):
    dark = core.scale_color(base_hex, 0.36)
    mid = core.mix(base_hex, "#0b2530", 0.16)
    light = core.mix(base_hex, "#ffffff", 0.38)
    spec = core.mix(base_hex, "#ffffff", 0.84)
    return dark, mid, light, spec


def _draw_green_tidestone() -> "Image.Image":
    """淬潮石：温润鹅卵形海玉符文石 + 发光潮汐刻纹 + 缠绕海藻金丝。"""
    dark, mid, light, spec = _shades("#4ade80")
    deep = core.mix(dark, "#072822", 0.45)
    c = Canvas()

    # 柔和外发光（不参与外描边）
    _glow(c, 0.0, 0.04, 0.72, 0.72, light, 0.24, 6.0)

    # 海玉主体（略呈卵形圆石，上部略窄、下部沉稳）
    stone = [
        (0.0, -0.78), (0.34, -0.66), (0.58, -0.30), (0.64, 0.18),
        (0.50, 0.58), (0.22, 0.78), (-0.22, 0.78), (-0.50, 0.58),
        (-0.64, 0.18), (-0.58, -0.30), (-0.34, -0.66),
    ]
    c.poly(stone, deep)
    stone_in = [(x * 0.90, y * 0.90 - 0.02) for x, y in stone]
    c.poly(stone_in, mid)
    # 玉石内润高光面
    c.ellipse(-0.16, -0.26, 0.36, 0.42, core.mix(mid, light, 0.48), blur=4.0)
    c.ellipse(-0.24, -0.44, 0.16, 0.11, core.with_alpha(spec, 0.75), blur=1.5)

    # 缠绕石身的饱满金丝藻带
    c.line([(-0.56, 0.24), (-0.22, 0.44), (0.20, 0.46), (0.56, 0.22)],
           P.COIN_DARK, 4.8)
    c.line([(-0.54, 0.22), (-0.22, 0.42), (0.20, 0.44), (0.54, 0.20)],
           P.COIN_LIGHT, 2.4)
    # 底部一小簇翠藻叶托底
    for lx, ly, rx, ry in [(-0.34, 0.56, 0.18, 0.09), (0.34, 0.56, 0.18, 0.09),
                           (0.0, 0.68, 0.20, 0.10)]:
        c.ellipse(lx, ly, rx, ry, dark)
        c.ellipse(lx - 0.03, ly - 0.02, rx * 0.65, ry * 0.55, light)

    # 中央发光潮汐符文（粗朗发光海浪刻纹 + 中心光核）
    c.circle(0.0, -0.02, 0.30, core.with_alpha(light, 0.38), blur=4.0)
    wave_top = [(-0.28, 0.04), (-0.13, -0.18), (0.04, -0.16), (0.16, 0.04), (0.30, -0.14)]
    c.line(wave_top, deep, 5.2)
    c.line(wave_top, spec, 2.6)
    c.circle(0.0, -0.34, 0.075, spec)
    c.circle(0.0, 0.22, 0.055, light)

    # 漂浮气泡点缀
    for bx, by, br in [(-0.66, -0.46, 0.065), (0.64, -0.52, 0.052), (0.56, -0.18, 0.036)]:
        c.circle(bx, by, br, light)
        c.circle(bx - br * 0.3, by - br * 0.3, br * 0.35, spec)

    c.paint_ghost(c.ellipse_mask(0.0, 0.86, 0.48, 0.07),
                  core.with_alpha(P.SEA_SHADOW, 0.55))
    return c.finish()


def _draw_blue_dewpearl() -> "Image.Image":
    """凝露珠：银蓝扇贝托起湛蓝泪滴海露明珠 + 冰蓝水纹光环。"""
    dark, mid, light, spec = _shades("#60a5fa")
    shell_dark = "#1f4868"
    shell_base = "#4b85ad"
    shell_light = "#9ad3f5"
    shell_spec = "#e6f8ff"
    c = Canvas()

    # 外层冷蓝光晕
    _glow(c, 0.0, -0.10, 0.74, 0.74, light, 0.26, 6.0)

    # 背后展开的月牙贝壳托座
    scallop(c, (0.0, 0.62), 0.82, -162, -18, 7,
            shell_dark, shell_base, shell_light, shell_spec, rib_w=1.2)
    # 贝壳底部底座弧
    c.ellipse(0.0, 0.62, 0.54, 0.19, shell_dark)
    c.ellipse(0.0, 0.58, 0.46, 0.13, shell_light)

    # 中央悬浮的泪滴形凝露明珠（主体够大、晶莹通透）
    drop = []
    for i in range(36):
        t = i / 36.0 * math.tau
        # 水滴方程：顶部收尖、底部饱满圆润
        x = 0.42 * math.sin(t) * (0.72 + 0.28 * math.sin(t / 2.0))
        y = -0.10 - 0.54 * math.cos(t)
        if y < -0.10:
            x *= max(0.06, 1.0 - ((-0.10 - y) / 0.56) ** 1.35)
        drop.append((x, y))
    c.poly(drop, dark)
    drop_in = [(x * 0.88, y * 0.90 + 0.01) for x, y in drop]
    c.poly(drop_in, mid)
    # 珠芯透光折射（底部反光更亮，模拟真实水珠焦散）
    c.ellipse(0.02, 0.14, 0.26, 0.18, core.mix(mid, light, 0.72), blur=3.0)
    c.ellipse(0.0, 0.20, 0.16, 0.09, core.with_alpha(spec, 0.85), blur=2.0)
    # 左上主高光 + 十字星芒
    c.ellipse(-0.14, -0.18, 0.095, 0.15, core.with_alpha(spec, 0.88), blur=1.2)
    c.poly(star_pts(-0.14, -0.22, 0.14, 0.035, 4), spec)

    # 水波环纹（包裹在珠身下部，强化「凝露」感）
    _glow(c, 0.0, 0.36, 0.56, 0.12, spec, 0.32, 2.5)
    c.arc(0.0, 0.34, 0.56, 0.12, 10, 170, core.with_alpha(spec, 0.82), lw(0.04))

    c.paint_ghost(c.ellipse_mask(0.0, 0.84, 0.46, 0.065),
                  core.with_alpha(P.SEA_SHADOW, 0.55))
    return c.finish()


def _draw_purple_voidprism() -> "Image.Image":
    """深渊紫晶：悬浮八面体虚空棱晶 + 倾斜奥术光环 + 绕行碎晶。"""
    dark, mid, light, spec = _shades("#c084fc")
    deep = "#2b104e"
    c = Canvas()

    # 紫色深渊秘雾光晕
    _glow(c, 0.0, 0.0, 0.76, 0.76, mid, 0.30, 6.5)

    # 后半段倾斜星环
    ring_back = []
    ring_front = []
    for i in range(41):
        a = i / 40.0 * math.tau
        rx, ry = math.cos(a) * 0.78, math.sin(a) * 0.26
        # 逆时针倾斜 22°
        ang = -0.38
        px = rx * math.cos(ang) - ry * math.sin(ang)
        py = rx * math.sin(ang) + ry * math.cos(ang) + 0.06
        if math.sin(a) < 0:
            ring_back.append((px, py))
        else:
            ring_front.append((px, py))
    if len(ring_back) >= 2:
        c.line(ring_back, core.with_alpha(light, 0.65), lw(0.045))

    # 主棱晶（修长八面体菱形，四面切工分明）
    top = (0.0, -0.82)
    bot = (0.0, 0.80)
    left = (-0.46, -0.02)
    right = (0.46, -0.02)
    center = (-0.04, -0.06)

    c.poly([top, right, bot, left], deep)
    # 四个折射刻面
    c.poly([top, left, center], core.mix(mid, light, 0.65))
    c.poly([top, center, right], core.mix(mid, light, 0.25))
    c.poly([left, bot, center], core.mix(dark, mid, 0.75))
    c.poly([center, bot, right], core.mix(deep, dark, 0.65))
    # 内切小菱面（宝石层次感）
    in_t = (0.0, -0.44)
    in_b = (0.0, 0.42)
    in_l = (-0.22, -0.03)
    in_r = (0.22, -0.03)
    c.poly([in_t, in_r, in_b, in_l], core.with_alpha(light, 0.45))
    c.line([top, bot], core.with_alpha(spec, 0.72), lw(0.036))
    c.line([left, right], core.with_alpha(spec, 0.55), lw(0.032))
    # 核心闪耀光点
    c.poly(star_pts(-0.04, -0.10, 0.22, 0.045, 4), spec)

    # 前半段星环（盖在晶体前，制造立体环绕）
    if len(ring_front) >= 2:
        c.line(ring_front, dark, lw(0.078))
        c.line(ring_front, spec, lw(0.040))

    # 三枚悬浮小碎晶
    for sx, sy, sh in [(-0.66, -0.42, 0.17), (0.64, -0.34, 0.14), (0.58, 0.48, 0.15)]:
        shard = [(sx, sy - sh), (sx + sh * 0.55, sy), (sx, sy + sh * 0.85), (sx - sh * 0.55, sy)]
        c.poly(shard, dark)
        c.poly([(sx, sy - sh * 0.85), (sx, sy + sh * 0.70), (sx - sh * 0.42, sy)], light)
        c.circle(sx - sh * 0.1, sy - sh * 0.35, sh * 0.16, spec)

    c.paint_ghost(c.ellipse_mask(0.0, 0.88, 0.40, 0.06),
                  core.with_alpha(P.SEA_SHADOW, 0.50))
    return c.finish()


def _draw_gold_coral() -> "Image.Image":
    """鎏金珊瑚：枝状皇家鎏金海珊瑚冠 + 珍珠底座 + 暖金灵珠。"""
    dark, mid, light, spec = _shades("#fbbf24")
    bronze = "#6e3f08"
    c = Canvas()

    # 暖金光晕
    _glow(c, 0.0, -0.05, 0.76, 0.74, light, 0.26, 6.5)

    # 珊瑚主干与五道优雅饱满的鎏金分支（圆润有机枝干）
    branches = [
        ([(0.0, 0.54), (0.0, 0.10), (-0.02, -0.34), (0.0, -0.70)], 0.12, 0.075),
        ([(0.0, 0.40), (-0.28, 0.14), (-0.48, -0.18), (-0.56, -0.48)], 0.105, 0.062),
        ([(-0.26, 0.12), (-0.22, -0.22), (-0.28, -0.54)], 0.085, 0.055),
        ([(0.0, 0.40), (0.28, 0.14), (0.48, -0.18), (0.56, -0.48)], 0.105, 0.062),
        ([(0.26, 0.12), (0.22, -0.22), (0.28, -0.54)], 0.085, 0.055),
        ([(-0.42, -0.06), (-0.68, -0.14)], 0.075, 0.050),
        ([(0.42, -0.06), (0.68, -0.14)], 0.075, 0.050),
    ]
    for pts, ws, we in branches:
        _tapered_branch(c, pts, ws, we, bronze, mid, light)

    # 枝梢圆珠（暖金珍珠点缀在珊瑚尖端）
    tips = [(0.0, -0.72, 0.11), (-0.56, -0.50, 0.088), (0.56, -0.50, 0.088),
            (-0.28, -0.56, 0.078), (0.28, -0.56, 0.078),
            (-0.70, -0.14, 0.068), (0.70, -0.14, 0.068)]
    for tx, ty, tr in tips:
        c.circle(tx, ty, tr, bronze)
        c.circle(tx, ty, tr * 0.78, core.mix(light, P.PEARL_LIGHT, 0.55))
        c.circle(tx - tr * 0.28, ty - tr * 0.28, tr * 0.34, spec)

    # 底部皇家珊瑚贝座
    c.ellipse(0.0, 0.64, 0.46, 0.18, bronze)
    c.ellipse(0.0, 0.60, 0.40, 0.13, mid)
    c.ellipse(-0.08, 0.56, 0.22, 0.06, light)
    # 中心镶嵌一枚太阳金珠
    c.circle(0.0, 0.28, 0.16, bronze)
    c.circle(0.0, 0.28, 0.125, light)
    c.poly(star_pts(-0.03, 0.25, 0.13, 0.032, 4), spec)

    c.paint_ghost(c.ellipse_mask(0.0, 0.84, 0.48, 0.065),
                  core.with_alpha(P.SEA_SHADOW, 0.55))
    return c.finish()


def _draw_red_bloodcoral() -> "Image.Image":
    """炽血珊瑚：双角炽红海珊瑚圣杯环抱熔岩红宝火心 + 火星光焰。"""
    dark, mid, light, spec = _shades("#f87171")
    deep = "#5c0f1b"
    flame_gold = "#ffd166"
    c = Canvas()

    # 炽红光焰外晕
    _glow(c, 0.0, -0.06, 0.78, 0.78, mid, 0.34, 7.0)

    # 左右环抱的饱满炽血珊瑚双角（如海皇冠冕托起熔岩火心）
    left_horn = [(0.0, 0.62), (-0.36, 0.48), (-0.60, 0.14), (-0.62, -0.26), (-0.42, -0.64)]
    right_horn = [(0.0, 0.62), (0.36, 0.48), (0.60, 0.14), (0.62, -0.26), (0.42, -0.64)]
    left_sub = [(-0.54, 0.12), (-0.74, -0.06)]
    right_sub = [(0.54, 0.12), (0.74, -0.06)]
    _tapered_branch(c, left_horn, 0.115, 0.058, deep, mid, light)
    _tapered_branch(c, right_horn, 0.115, 0.058, deep, mid, light)
    _tapered_branch(c, left_sub, 0.075, 0.045, deep, mid, light)
    _tapered_branch(c, right_sub, 0.075, 0.045, deep, mid, light)

    # 底座赤金托环
    c.ellipse(0.0, 0.66, 0.42, 0.16, deep)
    c.ellipse(0.0, 0.62, 0.34, 0.10, P.COIN_BASE)
    c.ellipse(-0.08, 0.59, 0.18, 0.05, flame_gold)

    # 中央炽血熔岩火心（水滴火焰核）
    flame = [
        (0.0, -0.78), (0.20, -0.44), (0.36, -0.10), (0.32, 0.26),
        (0.0, 0.44), (-0.32, 0.26), (-0.36, -0.10), (-0.20, -0.44),
    ]
    c.poly(flame, deep)
    c.poly([(x * 0.86, y * 0.86 + 0.02) for x, y in flame], "#e62e3d")
    c.poly([(x * 0.60, y * 0.60 + 0.06) for x, y in flame], "#ff8547")
    c.ellipse(0.0, 0.08, 0.16, 0.20, flame_gold, blur=2.2)
    c.poly(star_pts(0.0, 0.02, 0.18, 0.04, 4), spec)

    # 升腾余烬光点
    for ex, ey, er in [(-0.26, -0.74, 0.048), (0.28, -0.72, 0.045),
                       (0.0, -0.88, 0.040), (-0.70, -0.46, 0.036), (0.70, -0.46, 0.036)]:
        c.circle(ex, ey, er, flame_gold)
        c.circle(ex, ey, er * 0.5, spec)

    c.paint_ghost(c.ellipse_mask(0.0, 0.86, 0.46, 0.065),
                  core.with_alpha(P.SEA_SHADOW, 0.55))
    return c.finish()


def draw_material(idx: int):
    drawers = [
        _draw_green_tidestone,
        _draw_blue_dewpearl,
        _draw_purple_voidprism,
        _draw_gold_coral,
        _draw_red_bloodcoral,
    ]
    return drawers[idx]()


def build_all():
    out = {}
    for i, (name, _gn, _tgt, _hex) in enumerate(GRADE_MATERIALS):
        out[name] = draw_material(i)
    return out


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.abspath(os.path.join(here, "..", ".."))
    dest = os.path.join(root, "assets", "sprites")
    for name, img in build_all().items():
        core.save(img, name, dest)
        print("  %-14s %s" % (name, img.size))

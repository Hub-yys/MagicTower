# -*- coding: utf-8 -*-
"""六品级进化道具全套重绘引擎（8 个实装系列 × 6 品级 = 48 枚 256×256 RGBA）。

彻底替换原先简陋的几何拼接图，复用项目原生 `core.Canvas` 统一光照 + 墨线描边 +
柔光外晕管线，让每件道具在「白 → 绿 → 蓝 → 紫 → 金 → 红」六阶不仅换色，
更有明显的造型进化（简朴海铁 → 翠藻纹饰 → 霜晶翼刃 → 深渊锯齿符文 →
鎏金鲸骨王冠 → 炽血海皇烈焰圣物）。

系列列表（全部对应游戏内实装可升阶/可合成道具）：
  01_sword       深海大剑
  02_dagger      淬毒短匕
  03_shield      珊瑚重盾
  04_spear       骨刺长矛
  05_potion_red  红药水
  06_potion_blue 蓝药水
  07_bomb        深海炸弹
  08_revive      潮汐之心
"""

from __future__ import annotations

import math
import os

from PIL import Image, ImageFilter

import core
from core import Canvas, star_pts
import palette as P


# ---------------------------------------------------------------------------
# 256px 高清规格（2× 超采样 = 512×512 绘制 → LANCZOS 256×256 输出）
# ---------------------------------------------------------------------------
def _configure_hd():
    core.SIZE = 256
    core.SS = 2
    core.CANVAS = core.SIZE * core.SS
    core.CENTER = core.CANVAS / 2.0
    core.UNIT = core.CANVAS / 2.0
    core.OUTLINE_W = 5.2


# 六品级主题色板（严格对齐 src/book_data.h grade_color()）
TIERS = [
    # (tier_idx, code, name, primary, dark, light, metal, trim, aura)
    (0, "g0", "白", "#cfd8df", "#4c5c69", "#f4f8fb", "#9aa8b4", "#7c6950", "#b8d0dc"),
    (1, "g1", "绿", "#4ade80", "#165c3a", "#b4ffd0", "#30a668", "#d4a84f", "#4ade80"),
    (2, "g2", "蓝", "#60a5fa", "#1b4478", "#c8e6ff", "#4c8fd8", "#a8e6ff", "#60a5fa"),
    (3, "g3", "紫", "#c084fc", "#3d1868", "#ebd2ff", "#884cc8", "#e2b2ff", "#c084fc"),
    (4, "g4", "金", "#fbbf24", "#704208", "#fff0a6", "#e09c1c", "#fff6d6", "#fbbf24"),
    (5, "g5", "红", "#f87171", "#68101e", "#ffd2c2", "#d62d3d", "#ffd166", "#ff5252"),
]


def _new_canvas() -> Canvas:
    return Canvas(core.CANVAS)


def _glow(c: Canvas, cx: float, cy: float, rx: float, ry: float, color, alpha: float, blur_px: float = 10.0):
    m = c.ellipse_mask(cx, cy, rx * 0.62, ry * 0.62).filter(
        ImageFilter.GaussianBlur(blur_px * core.SS))
    c.paint_ghost(m, core.with_alpha(color, alpha))


def _tier_aura(c: Canvas, g: int, aura_hex: str, trim_hex: str):
    """高阶品级外晕与漂浮星芒（白无晕、绿微光、蓝紫渐强、金红璀璨）。"""
    if g >= 1:
        a = [0.0, 0.16, 0.22, 0.28, 0.32, 0.36][g]
        _glow(c, 0.0, 0.0, 0.72, 0.72, aura_hex, a, 10.0 + g * 1.2)
    if g >= 3:
        spots = [(-0.70, -0.60, 0.085), (0.68, -0.52, 0.075), (-0.64, 0.56, 0.070)]
        if g >= 4:
            spots.append((0.68, 0.52, 0.085))
        if g >= 5:
            spots.extend([(0.0, -0.84, 0.075), (-0.76, 0.02, 0.065), (0.76, 0.02, 0.065)])
        for sx, sy, sr in spots:
            c.poly(star_pts(sx, sy, sr, sr * 0.26, 4), trim_hex)
            c.circle(sx, sy, sr * 0.22, "#ffffff")


def _tapered(c: Canvas, pts: list, ws: float, we: float, col_d, col_m, col_l):
    segs = len(pts) - 1
    if segs <= 0:
        return
    samples = []
    for i in range(segs):
        x0, y0 = pts[i]
        x1, y1 = pts[i + 1]
        for s in range(11):
            tl = s / 10.0
            ta = (i + tl) / float(segs)
            samples.append((x0 + (x1 - x0) * tl, y0 + (y1 - y0) * tl, ws + (we - ws) * ta))
    for x, y, r in samples:
        c.circle(x, y, r * 1.18, col_d)
    for x, y, r in samples:
        c.circle(x, y, r, col_m)
    for x, y, r in samples:
        c.circle(x - r * 0.22, y - r * 0.22, r * 0.44, col_l)


# ===========================================================================
# 01_sword —— 深海大剑（白铁 → 翠藻战刃 → 霜潮翼剑 → 深渊锯齿剑 → 鎏金鲸骨 → 炽血海皇）
# ===========================================================================
def draw_sword(g: int) -> Image.Image:
    _, _, _, pri, dark, light, metal, trim, aura = TIERS[g]
    c = _new_canvas()
    _tier_aura(c, g, aura, trim)

    # 剑身轮廓随品级加宽、加锯齿/翼鳍
    bw = 0.145 + g * 0.012
    tip_y = -0.86 if g < 4 else -0.90
    guard_y = 0.30
    blade_l = [(-bw * 0.85, guard_y), (-bw, -0.35), (0.0, tip_y)]
    blade_r = [(0.0, tip_y), (bw, -0.35), (bw * 0.85, guard_y)]

    # 高阶刃侧海鳍/锯齿造型
    if g == 1:
        # 绿：右缘海藻微锯齿
        blade_r = [(0.0, tip_y), (bw * 1.05, -0.45), (bw * 0.78, -0.28),
                   (bw * 1.12, -0.10), (bw * 0.82, 0.06), (bw * 0.90, guard_y)]
    elif g == 2:
        # 蓝：双侧冰晶棱翼
        blade_l = [(-bw * 0.85, guard_y), (-bw * 1.25, -0.05), (-bw * 0.92, -0.46), (0.0, tip_y)]
        blade_r = [(0.0, tip_y), (bw * 0.92, -0.46), (bw * 1.25, -0.05), (bw * 0.85, guard_y)]
    elif g >= 3:
        # 紫/金/红：对称深渊双翼战刃
        flare = 1.32 + (g - 3) * 0.12
        blade_l = [(-bw * 0.85, guard_y), (-bw * 1.05, 0.06), (-bw * flare, -0.18),
                   (-bw * 0.92, -0.36), (-bw * (flare * 0.92), -0.54), (0.0, tip_y)]
        blade_r = [(0.0, tip_y), (bw * (flare * 0.92), -0.54), (bw * 0.92, -0.36),
                   (bw * flare, -0.18), (bw * 1.05, 0.06), (bw * 0.85, guard_y)]

    full_blade = blade_l + blade_r[1:]
    c.poly(full_blade, dark)
    # 左右分面受光
    c.poly(blade_l + [(0.0, guard_y)], core.mix(pri, light, 0.45))
    c.poly([(0.0, guard_y)] + blade_r, core.mix(dark, metal, 0.65))
    # 中脊血槽 / 符文亮线
    c.line([(0.0, tip_y + 0.08), (0.0, guard_y - 0.04)], light, 6.5 + g * 0.8)
    c.line([(0.0, tip_y + 0.12), (0.0, guard_y - 0.08)], "#ffffff", 2.6)

    if g >= 3:
        # 剑身能量符文珠
        for ry in (-0.42, -0.18, 0.06):
            c.circle(0.0, ry, 0.045, dark)
            c.circle(0.0, ry, 0.028, trim)

    # 护手：白=直横栏，绿=微弯，蓝=冰翼，紫/金/红=华丽展翼海皇护手
    gw = 0.34 + g * 0.055
    if g <= 1:
        c.rect(-gw, guard_y - 0.05, gw, guard_y + 0.075, dark, radius=0.03)
        c.rect(-gw + 0.02, guard_y - 0.035, gw - 0.02, guard_y + 0.05, trim, radius=0.02)
    else:
        lift = 0.08 + (g - 2) * 0.045
        guard_poly = [
            (-gw, guard_y - lift), (-gw * 0.55, guard_y - 0.03),
            (0.0, guard_y - 0.08), (gw * 0.55, guard_y - 0.03), (gw, guard_y - lift),
            (gw * 0.80, guard_y + 0.08), (0.0, guard_y + 0.13), (-gw * 0.80, guard_y + 0.08),
        ]
        c.poly(guard_poly, dark)
        c.poly([(x * 0.90, y * 0.96 + 0.01) for x, y in guard_poly], trim)
        # 护手核心宝石
        c.circle(0.0, guard_y + 0.02, 0.085 + g * 0.008, dark)
        c.circle(0.0, guard_y + 0.02, 0.062 + g * 0.006, pri)
        c.circle(-0.02, guard_y - 0.005, 0.024, "#ffffff")

    # 剑柄与缠带
    c.rect(-0.075, guard_y + 0.09, 0.075, 0.72, "#243038", radius=0.02)
    c.rect(-0.055, guard_y + 0.10, 0.015, 0.70, "#4e6270", radius=0.015)
    for wy in (0.45, 0.54, 0.63):
        c.line([(-0.072, wy), (0.072, wy + 0.035)], trim, 4.0)

    # 剑首配重球/宝石
    pr = 0.105 + g * 0.008
    c.circle(0.0, 0.76, pr, dark)
    c.circle(0.0, 0.75, pr * 0.76, trim)
    c.circle(-0.025, 0.72, pr * 0.30, "#ffffff")

    c.paint_ghost(c.ellipse_mask(0.0, 0.90, 0.34, 0.05), core.with_alpha(P.SEA_SHADOW, 0.50))
    return c.finish()


# ===========================================================================
# 02_dagger —— 淬毒短匕（弯弧海牙刺刃，斜 35° 动态持姿）
# ===========================================================================
def draw_dagger(g: int) -> Image.Image:
    _, _, _, pri, dark, light, metal, trim, aura = TIERS[g]
    c = _new_canvas()
    _tier_aura(c, g, aura, trim)

    # 优雅弧形海牙匕首（右上指向尖端，左下为柄）
    tip = (0.58, -0.74)
    if g <= 1:
        outer = [(-0.14, 0.12), (-0.02, -0.24), (0.24, -0.56), tip]
        inner = [tip, (0.36, -0.34), (0.18, -0.02), (0.08, 0.24)]
    else:
        # 高阶：带倒钩/波浪暗影刃
        outer = [(-0.16, 0.10), (-0.08, -0.26), (0.16, -0.58), tip]
        inner = [tip, (0.44, -0.36), (0.26, -0.28), (0.38, -0.10), (0.18, 0.04), (0.10, 0.26)]

    c.poly(outer + inner[1:], dark)
    mid_spine = [(-0.03, 0.18), (0.12, -0.14), (0.34, -0.44), tip]
    c.poly(outer + list(reversed(mid_spine)), core.mix(pri, light, 0.52))
    c.poly(mid_spine + inner[1:], core.mix(dark, metal, 0.68))
    c.line(mid_spine, light, 5.5 + g * 0.6)
    c.line(mid_spine[1:], "#ffffff", 2.4)

    # 刃尖毒光/能量珠滴（呼应「淬毒/裂潮」）
    if g >= 1:
        c.circle(0.56, -0.72, 0.065 + g * 0.008, core.with_alpha(light, 0.85), blur=2.0)
        c.circle(0.66, -0.56, 0.038, pri)
        c.circle(0.65, -0.57, 0.015, "#ffffff")

    # 弧形月牙护手
    guard = [
        (-0.34, -0.04), (-0.12, 0.10), (0.10, 0.24), (0.30, 0.42),
        (0.18, 0.46), (-0.02, 0.30), (-0.22, 0.16), (-0.36, 0.08),
    ]
    c.poly(guard, dark)
    c.poly([(x * 0.92, y * 0.92 + 0.02) for x, y in guard], trim)
    c.circle(-0.02, 0.20, 0.085 + g * 0.008, dark)
    c.circle(-0.02, 0.20, 0.060 + g * 0.006, pri)
    c.circle(-0.04, 0.18, 0.022, "#ffffff")

    # 斜柄与海牙尾环
    handle = [(-0.12, 0.24), (0.04, 0.34), (-0.34, 0.72), (-0.48, 0.60)]
    c.poly(handle, "#22303a")
    c.line([(-0.08, 0.32), (-0.38, 0.64)], "#4f6574", 6.0)
    for t in (0.25, 0.50, 0.75):
        hx = -0.04 - 0.36 * t
        hy = 0.29 + 0.36 * t
        c.line([(hx - 0.06, hy - 0.05), (hx + 0.06, hy + 0.05)], trim, 4.0)
    # 尾环
    c.circle(-0.48, 0.72, 0.12, dark)
    c.circle(-0.48, 0.72, 0.085, trim)
    c.circle(-0.48, 0.72, 0.042, "#0d2029")

    c.paint_ghost(c.ellipse_mask(0.0, 0.88, 0.38, 0.055), core.with_alpha(P.SEA_SHADOW, 0.50))
    return c.finish()


# ===========================================================================
# 03_shield —— 珊瑚重盾（龟甲六角盾演变至海皇龙礁圣盾，绝非大黄圆饼）
# ===========================================================================
def draw_shield(g: int) -> Image.Image:
    _, _, _, pri, dark, light, metal, trim, aura = TIERS[g]
    c = _new_canvas()
    _tier_aura(c, g, aura, trim)

    # 盾型轮廓进化：白/绿=厚实龟甲六角盾；蓝/紫=尖底霜潮鸢盾；金/红=展翼海皇重盾
    if g <= 1:
        sil = [(0.0, -0.78), (0.48, -0.58), (0.64, -0.04), (0.50, 0.56),
               (0.0, 0.80), (-0.50, 0.56), (-0.64, -0.04), (-0.48, -0.58)]
    elif g <= 3:
        sil = [(0.0, -0.82), (0.56, -0.62), (0.68, -0.10), (0.48, 0.48),
               (0.0, 0.84), (-0.48, 0.48), (-0.68, -0.10), (-0.56, -0.62)]
    else:
        # 两侧海翼/珊瑚角耳
        for sgn in (-1, 1):
            wing = [(sgn * 0.56, -0.44), (sgn * 0.88, -0.62), (sgn * 0.80, -0.14), (sgn * 0.62, 0.08)]
            c.poly(wing, dark)
            c.poly([(x * 0.94, y * 0.94) for x, y in wing], trim)
        sil = [(0.0, -0.86), (0.58, -0.60), (0.68, -0.06), (0.48, 0.50),
               (0.0, 0.86), (-0.48, 0.50), (-0.68, -0.06), (-0.58, -0.60)]

    # 外厚金属护边 + 内盾面
    c.poly(sil, dark)
    c.poly([(x * 0.91, y * 0.91) for x, y in sil], trim)
    c.poly([(x * 0.80, y * 0.80) for x, y in sil], core.mix(dark, metal, 0.72))
    # 盾面左右立面折光（中间纵脊分明）
    left_face = [(x * 0.78, y * 0.78) for x, y in sil if x <= 0.01]
    c.poly(left_face, core.mix(metal, pri, 0.45))

    # 龟甲/珊瑚六边形浮雕纹（继承原 shield.png 经典语言）
    def hex_poly(cx, cy, r):
        return [(cx + math.cos(i * math.tau / 6.0 - math.pi / 2) * r,
                 cy + math.sin(i * math.tau / 6.0 - math.pi / 2) * r) for i in range(6)]

    # 中心大甲盾徽
    c.poly(hex_poly(0.0, -0.02, 0.30), dark)
    c.poly(hex_poly(0.0, -0.02, 0.25), core.mix(pri, light, 0.30))
    if g >= 2:
        # 核心嵌宝
        c.circle(0.0, -0.02, 0.14 + (g - 2) * 0.012, dark)
        c.circle(0.0, -0.02, 0.10 + (g - 2) * 0.01, light)
        c.poly(star_pts(-0.02, -0.04, 0.10, 0.028, 4), "#ffffff")

    # 四周小甲铆钉
    for rx, ry in [(-0.38, -0.34), (0.38, -0.34), (-0.36, 0.30), (0.36, 0.30)]:
        c.circle(rx, ry, 0.068, dark)
        c.circle(rx, ry, 0.048, trim)
        c.circle(rx - 0.015, ry - 0.015, 0.018, "#ffffff")

    # 顶部海光边缘反射
    c.line([(-0.42, -0.56), (0.0, -0.74), (0.42, -0.56)], core.with_alpha("#ffffff", 0.72), 4.5)
    c.paint_ghost(c.ellipse_mask(0.0, 0.89, 0.44, 0.055), core.with_alpha(P.SEA_SHADOW, 0.55))
    return c.finish()


# ===========================================================================
# 04_spear —— 骨刺长矛（鱼骨短矛 → 翠藻倒钩矛 → 霜晶长枪 → 深渊三叉戟 → 海皇圣戟）
# ===========================================================================
def draw_spear(g: int) -> Image.Image:
    _, _, _, pri, dark, light, metal, trim, aura = TIERS[g]
    c = _new_canvas()
    _tier_aura(c, g, aura, trim)

    # 长柄（竖直居中，木/海骨/紫晶/鎏金随阶升级）
    shaft_col = "#5e432b" if g == 0 else (dark if g >= 3 else core.mix(dark, "#2d4c55", 0.5))
    c.rect(-0.055, -0.18, 0.055, 0.84, "#1a242c", radius=0.02)
    c.rect(-0.040, -0.18, 0.040, 0.82, shaft_col, radius=0.015)
    c.rect(-0.035, -0.18, -0.005, 0.82, core.mix(shaft_col, trim, 0.45), radius=0.01)

    # 绑带 / 金箍
    for gy in (-0.06, 0.04, 0.68):
        c.rect(-0.085, gy, 0.085, gy + 0.055, dark, radius=0.02)
        c.rect(-0.070, gy + 0.008, 0.070, gy + 0.042, trim, radius=0.015)

    # 矛头主尖（长菱形破甲刃）
    tip_y = -0.88
    head = [(0.0, tip_y), (0.16, -0.36), (0.09, -0.12), (-0.09, -0.12), (-0.16, -0.36)]
    c.poly(head, dark)
    c.poly([(0.0, tip_y), (-0.14, -0.36), (-0.07, -0.14), (0.0, -0.14)], core.mix(pri, light, 0.52))
    c.poly([(0.0, tip_y), (0.14, -0.36), (0.07, -0.14), (0.0, -0.14)], core.mix(dark, metal, 0.65))
    c.line([(0.0, tip_y + 0.08), (0.0, -0.16)], "#ffffff", 3.2)

    # 侧翼倒钩 / 三叉戟副戟（随品级大幅展开！）
    if g == 0:
        for sgn in (-1, 1):
            c.poly([(sgn * 0.06, -0.14), (sgn * 0.24, -0.02), (sgn * 0.14, -0.22)], dark)
            c.poly([(sgn * 0.07, -0.14), (sgn * 0.20, -0.05), (sgn * 0.13, -0.20)], P.BONEWHITE_LIGHT)
    elif g <= 2:
        for sgn in (-1, 1):
            wing = [(sgn * 0.07, -0.10), (sgn * 0.36, -0.34), (sgn * 0.28, -0.04), (sgn * 0.08, 0.02)]
            c.poly(wing, dark)
            c.poly([(x * 0.92, y * 0.94) for x, y in wing], pri)
    else:
        # 紫/金/红：真正威武的深海三叉戟双侧戟刃！
        span = 0.44 + (g - 3) * 0.055
        side_tip_y = -0.66 - (g - 3) * 0.04
        for sgn in (-1, 1):
            prong = [
                (0.0, -0.08), (sgn * span * 0.72, -0.12), (sgn * span, -0.32),
                (sgn * span * 0.88, side_tip_y), (sgn * span * 0.62, -0.34),
                (sgn * span * 0.50, -0.20), (0.0, -0.18),
            ]
            c.poly(prong, dark)
            c.poly([(x * 0.92, y * 0.95) for x, y in prong], trim if g >= 4 else pri)
            c.line([(sgn * span * 0.86, side_tip_y + 0.06), (sgn * span * 0.76, -0.28)], light, 3.2)
        # 三叉戟中心能量宝珠
        c.circle(0.0, -0.14, 0.115, dark)
        c.circle(0.0, -0.14, 0.082, pri)
        c.circle(-0.025, -0.165, 0.032, "#ffffff")

    # 矛尾锥
    c.poly([(-0.06, 0.78), (0.06, 0.78), (0.0, 0.92)], dark)
    c.poly([(-0.04, 0.79), (0.0, 0.79), (0.0, 0.89)], trim)
    c.paint_ghost(c.ellipse_mask(0.0, 0.92, 0.28, 0.045), core.with_alpha(P.SEA_SHADOW, 0.50))
    return c.finish()


# ===========================================================================
# 05_potion_red / 06_potion_blue —— 生命与灵泉药剂（玻璃烧瓶逐阶进化为海皇圣杯瓶）
# ===========================================================================
def draw_potion(g: int, is_red: bool) -> Image.Image:
    _, _, _, pri, dark, light, metal, trim, aura = TIERS[g]
    # 药液核心色永远保持鲜明红 / 蓝，瓶身装饰/镶金/光翼随品级华丽进化！
    liq_base = "#e63946" if is_red else "#2a9df4"
    liq_dark = "#8c1525" if is_red else "#114c8a"
    liq_light = "#ff9aa2" if is_red else "#9ae6ff"
    liq_spec = "#fff2f4" if is_red else "#effdff"

    c = _new_canvas()
    _tier_aura(c, g, aura, trim)

    # 高阶瓶身两侧装饰翼/提耳（紫/金/红）
    if g >= 3:
        for sgn in (-1, 1):
            ear = [
                (sgn * 0.42, 0.02), (sgn * (0.64 + (g - 3) * 0.05), -0.16),
                (sgn * (0.68 + (g - 3) * 0.05), 0.22), (sgn * 0.46, 0.44),
                (sgn * 0.42, 0.32), (sgn * 0.56, 0.16), (sgn * 0.52, -0.04), (sgn * 0.38, 0.10),
            ]
            c.poly(ear, dark)
            c.poly([(x * 0.94, y * 0.96) for x, y in ear], trim)

    # 瓶肚轮廓：红=圆润烧瓶/圣心瓶；蓝=棱面泪滴/海螺晶瓶
    if is_red:
        if g <= 1:
            body = [(-0.46, 0.18), (-0.48, 0.52), (-0.26, 0.78), (0.0, 0.84),
                    (0.26, 0.78), (0.48, 0.52), (0.46, 0.18), (0.20, -0.16), (-0.20, -0.16)]
        else:
            # 高阶八角水晶药瓶
            body = [(-0.50, 0.12), (-0.54, 0.46), (-0.30, 0.78), (0.0, 0.84),
                    (0.30, 0.78), (0.54, 0.46), (0.50, 0.12), (0.24, -0.18), (-0.24, -0.18)]
    else:
        # 蓝药：菱形/双弧晶瓶（与红药剪影明显区分）
        body = [(-0.18, -0.18), (0.18, -0.18), (0.52, 0.24), (0.44, 0.62),
                (0.0, 0.84), (-0.44, 0.62), (-0.52, 0.24)]

    # 玻璃外壳（浅珍珠白/品级晶边）
    glass_col = "#d8edf2" if g == 0 else core.mix("#d8edf2", light, 0.38)
    c.poly(body, dark)
    c.poly([(x * 0.93, y * 0.94 + 0.01) for x, y in body], glass_col)

    # 饱满药液（占据瓶肚 75%，底部加深 + 液面高光 + 气泡）
    liq = [(x * 0.83, max(0.06, y * 0.86 + 0.04)) for x, y in body]
    c.poly(liq, liq_base)
    c.ellipse(0.0, 0.58, 0.34, 0.16, liq_dark, blur=3.5)
    c.ellipse(0.0, 0.09, 0.38 if is_red else 0.34, 0.075, liq_light)
    # 瓶内发光气泡
    for bx, by, br in [(-0.16, 0.38, 0.055), (0.14, 0.52, 0.042), (-0.02, 0.64, 0.032), (0.20, 0.28, 0.028)]:
        c.circle(bx, by, br, liq_light)
        c.circle(bx - br * 0.3, by - br * 0.3, br * 0.35, liq_spec)

    # 瓶身品级金属腰环 / 底座
    if g >= 1:
        c.ellipse(0.0, 0.80, 0.34 + g * 0.02, 0.09, dark)
        c.ellipse(0.0, 0.78, 0.28 + g * 0.02, 0.06, trim)
    if g >= 2:
        # 瓶身胸章宝石
        c.circle(0.0, 0.36, 0.12, dark)
        c.circle(0.0, 0.36, 0.088, trim)
        c.circle(0.0, 0.36, 0.058, pri)
        c.circle(-0.02, 0.34, 0.022, "#ffffff")

    # 瓶颈与瓶口
    c.rect(-0.18, -0.46, 0.18, -0.14, dark, radius=0.03)
    c.rect(-0.14, -0.44, 0.14, -0.14, glass_col, radius=0.02)
    # 瓶口环箍
    c.rect(-0.24, -0.50, 0.24, -0.38, dark, radius=0.04)
    c.rect(-0.21, -0.48, 0.21, -0.40, trim, radius=0.03)

    # 瓶塞进化：白=软木塞；绿/蓝=海晶塞；紫/金/红=皇冠宝石塞
    if g == 0:
        c.rect(-0.13, -0.68, 0.13, -0.48, "#6e472b", radius=0.03)
        c.rect(-0.10, -0.66, 0.02, -0.49, "#b38052", radius=0.02)
    elif g <= 2:
        plug = [(0.0, -0.78), (0.14, -0.62), (0.10, -0.48), (-0.10, -0.48), (-0.14, -0.62)]
        c.poly(plug, dark)
        c.poly([(x * 0.78, y * 0.94 - 0.02) for x, y in plug], light)
    else:
        crown = [(-0.22, -0.48), (-0.26, -0.72), (-0.10, -0.60), (0.0, -0.82),
                 (0.10, -0.60), (0.26, -0.72), (0.22, -0.48)]
        c.poly(crown, dark)
        c.poly([(x * 0.86, y * 0.94 - 0.01) for x, y in crown], trim)
        c.circle(0.0, -0.64, 0.068, pri)
        c.circle(-0.018, -0.66, 0.025, "#ffffff")

    # 玻璃弧形高光（经典通透质感）
    c.line([(-0.34, 0.24), (-0.38, 0.44), (-0.28, 0.60)], core.with_alpha("#ffffff", 0.78), 7.5)
    c.circle(-0.24, 0.20, 0.055, "#ffffff")
    c.paint_ghost(c.ellipse_mask(0.0, 0.88, 0.40, 0.055), core.with_alpha(P.SEA_SHADOW, 0.55))
    return c.finish()


# ===========================================================================
# 07_bomb —— 深海炸弹（铁壳水雷 → 海胆毒雷 → 霜晶震爆弹 → 深渊裂礁雷 → 炽血灭潮核心）
# ===========================================================================
def draw_bomb(g: int) -> Image.Image:
    _, _, _, pri, dark, light, metal, trim, aura = TIERS[g]
    c = _new_canvas()
    _tier_aura(c, g, aura, trim)

    cy = 0.14
    r = 0.54
    # 爆炸尖刺（绿起加入经典水雷角刺，随阶更锋利华丽）
    if g >= 1:
        n_spikes = 6 if g <= 2 else 8
        sp_len = 0.22 + (g - 1) * 0.032
        for i in range(n_spikes):
            ang = i * math.tau / n_spikes + math.pi / n_spikes
            # 避开正上方引信位
            if abs(math.sin(ang) + 1.0) < 0.20 and abs(math.cos(ang)) < 0.35:
                continue
            bx = math.cos(ang) * (r * 0.88)
            by = cy + math.sin(ang) * (r * 0.88)
            tx = math.cos(ang) * (r + sp_len)
            ty = cy + math.sin(ang) * (r + sp_len)
            nx, ny = -math.sin(ang) * 0.095, math.cos(ang) * 0.095
            c.poly([(bx - nx, by - ny), (tx, ty), (bx + nx, by + ny)], dark)
            c.poly([(bx - nx * 0.55, by - ny * 0.55), (tx * 0.96, ty * 0.96),
                    (bx + nx * 0.20, by + ny * 0.20)], trim if g >= 4 else pri)

    # 球体外壳
    shell_base = "#2e3d47" if g == 0 else core.mix("#1e2e38", dark, 0.55)
    c.circle(0.0, cy, r, "#111a20")
    c.circle(0.0, cy, r * 0.93, shell_base)
    c.ellipse(-0.14, cy - 0.16, r * 0.62, r * 0.55, core.mix(shell_base, metal, 0.45), blur=4.0)

    # 十字金属束带 + 中心能量核
    if g >= 2:
        c.arc(0.0, cy, r * 0.86, r * 0.30, 0, 180, trim, 7.0)
    core_r = 0.16 + g * 0.022
    c.circle(0.0, cy, core_r * 1.25, dark)
    c.circle(0.0, cy, core_r, pri if g >= 1 else "#c44536")
    c.circle(0.0, cy, core_r * 0.60, light if g >= 1 else "#ff9f68")
    if g >= 3:
        c.poly(star_pts(0.0, cy, core_r * 0.95, core_r * 0.26, 4), "#ffffff")

    # 顶部引信座 + 弯曲引信 + 明亮火花
    c.rect(-0.16, cy - r - 0.08, 0.16, cy - r + 0.08, "#18242c", radius=0.04)
    c.rect(-0.13, cy - r - 0.06, 0.13, cy - r + 0.05, trim, radius=0.03)
    fuse = [(0.0, cy - r - 0.06), (0.06, cy - r - 0.22), (0.24, cy - r - 0.28)]
    c.line(fuse, "#4a2e18", 12.0)
    c.line(fuse, "#c2864a", 6.5)
    # 火花耀斑
    sx, sy = 0.28, cy - r - 0.28
    _glow(c, sx, sy, 0.30, 0.30, "#ffd166" if g < 5 else "#ff5252", 0.55, 6.0)
    c.poly(star_pts(sx, sy, 0.22, 0.065, 6), "#ffd166")
    c.circle(sx, sy, 0.075, "#ffffff")

    # 左上球面高光
    c.ellipse(-0.22, cy - 0.22, 0.11, 0.065, core.with_alpha("#ffffff", 0.72), blur=1.5)
    c.paint_ghost(c.ellipse_mask(0.0, 0.86, 0.46, 0.06), core.with_alpha(P.SEA_SHADOW, 0.55))
    return c.finish()


# ===========================================================================
# 08_revive —— 潮汐之心（珠光心晶 → 翠潮藤心 → 霜翼灵心 → 深渊皇心 → 炽血永生之心）
# ===========================================================================
def draw_revive(g: int) -> Image.Image:
    _, _, _, pri, dark, light, metal, trim, aura = TIERS[g]
    c = _new_canvas()
    _tier_aura(c, g, aura, trim)

    # 羽翼 / 珊瑚光环（蓝起生出灵翼，金/红为华丽展翼 + 冠冕）
    if g >= 2:
        w_span = 0.76 + (g - 2) * 0.055
        for sgn in (-1, 1):
            wing = [
                (sgn * 0.22, -0.05), (sgn * w_span, -0.42),
                (sgn * (w_span * 0.92), -0.08), (sgn * (w_span * 0.78), 0.12),
                (sgn * (w_span * 0.60), 0.26), (sgn * 0.24, 0.20),
            ]
            c.poly(wing, dark)
            c.poly([(x * 0.92, y * 0.92) for x, y in wing], trim if g >= 4 else light)
            c.line([(sgn * 0.28, -0.02), (sgn * (w_span * 0.82), -0.30)], "#ffffff", 3.2)

    # 底部潮汐涟漪光弧（继承 revive.png 的招牌海洋氛围）
    for idx_r, rr in enumerate((0.62, 0.48)):
        c.arc(0.0, 0.44, rr, 0.22, 12, 168,
              core.with_alpha(light if idx_r == 0 else "#ffffff", 0.68), 5.0 - idx_r * 1.5)

    # 饱满心形晶核（参数方程精准绘制）
    heart = []
    for i in range(48):
        t = i / 48.0 * math.tau
        hx = 16.0 * (math.sin(t) ** 3)
        hy = -(13.0 * math.cos(t) - 5.0 * math.cos(2 * t) - 2.0 * math.cos(3 * t) - math.cos(4 * t))
        heart.append((hx / 26.5, hy / 26.5 + 0.02))

    # 白品沿用原版柔和粉蓝珠光；高阶用对应品级璀璨晶色
    core_col = "#e88da8" if g == 0 else pri
    core_dark = "#3b4c63" if g == 0 else dark
    core_light = "#ffd6e4" if g == 0 else light

    c.poly(heart, core_dark)
    c.poly([(x * 0.90, y * 0.90) for x, y in heart], core_col)
    # 内部通透光韵
    c.ellipse(-0.18, -0.18, 0.26, 0.22, core_light, blur=4.5)
    c.ellipse(0.16, 0.16, 0.28, 0.24, core.with_alpha(core_dark, 0.45), blur=5.0)
    # 中心不灭光球 + 十字星
    c.circle(0.0, 0.02, 0.16 + g * 0.01, core.with_alpha(core_light, 0.72), blur=3.0)
    c.poly(star_pts(0.0, 0.0, 0.18 + g * 0.018, 0.045, 4), "#ffffff")
    # 左上镜面高光
    c.ellipse(-0.24, -0.24, 0.10, 0.065, core.with_alpha("#ffffff", 0.85), blur=1.2)

    # 紫/金/红：心顶皇冠
    if g >= 3:
        cr = [(-0.20, -0.44), (-0.26, -0.72), (-0.09, -0.58), (0.0, -0.80),
              (0.09, -0.58), (0.26, -0.72), (0.20, -0.44)]
        c.poly(cr, dark)
        c.poly([(x * 0.86, y * 0.94 - 0.01) for x, y in cr], trim)
        c.circle(0.0, -0.60, 0.055, pri)

    c.paint_ghost(c.ellipse_mask(0.0, 0.86, 0.40, 0.055), core.with_alpha(P.SEA_SHADOW, 0.45))
    return c.finish()


SERIES = [
    ("01_sword", lambda g: draw_sword(g)),
    ("02_dagger", lambda g: draw_dagger(g)),
    ("03_shield", lambda g: draw_shield(g)),
    ("04_spear", lambda g: draw_spear(g)),
    ("05_potion_red", lambda g: draw_potion(g, True)),
    ("06_potion_blue", lambda g: draw_potion(g, False)),
    ("07_bomb", lambda g: draw_bomb(g)),
    ("08_revive", lambda g: draw_revive(g)),
]


def build_all(dest_dir: str, preview_path: str = ""):
    _configure_hd()
    os.makedirs(dest_dir, exist_ok=True)
    grid_imgs = []
    for key, fn in SERIES:
        row = []
        for g in range(6):
            img = fn(g)
            fname = "%s_g%d" % (key, g)
            core.save(img, fname, dest_dir)
            row.append(img)
        grid_imgs.append((key, row))
        print("  generated %s (6 tiers, 256x256)" % key)

    if preview_path:
        cell = 128
        pad = 12
        w = pad + 6 * (cell + pad)
        h = pad + len(grid_imgs) * (cell + pad)
        sheet = Image.new("RGBA", (w, h), (14, 37, 48, 255))
        for r_idx, (_k, row) in enumerate(grid_imgs):
            for c_idx, img in enumerate(row):
                sm = img.resize((cell, cell), Image.LANCZOS)
                x = pad + c_idx * (cell + pad)
                y = pad + r_idx * (cell + pad)
                sheet.paste(sm, (x, y), sm)
        sheet.save(preview_path)
        print("  preview saved ->", preview_path)


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.abspath(os.path.join(here, "..", ".."))
    dest = os.path.join(root, "assets", "sprites", "upgraded")
    preview = os.environ.get("PREVIEW_OUT", "")
    build_all(dest, preview)

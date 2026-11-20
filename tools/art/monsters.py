# -*- coding: utf-8 -*-
"""怪物精灵（10 种）—— 深海版。

依据 docs/ART_STYLE_DEEPSEA.md §4 的深海映射，文件名不变、内容换成海洋生物：

    slime→水母  bat→蝠鲼/小飞鱼  skeleton→鱼骨精  zombie→腐鳍鱼人  orc→鲨鱼人
    golem→珊瑚巨像  wraith→发光深海幽灵  knight→螃蟹战士  dragon→海龙  boss→深海鮟鱇

## 三条贯穿全部 10 张的规则（对应规范 §1 / §4）

1. **强度递进 = 越来越冷、越来越深、发光点越来越多**

     1 水母      暖粉核 + 浅青伞    最暖最亮，最像"可爱"
     2 蝠鲼      浅青绿 + 淡黄腹
     3 鱼骨精    骨白 + 冷青幽光
     4 腐鳍鱼人  病态橄榄 + 溃烂紫    ← 由暖转冷的分水岭
     5 鲨鱼人    紫青 + 冷灰白腹
     6 珊瑚巨像  紫青 + 珊瑚粉暖点    ← 中档最后一点暖
     7 深海幽灵  深蓝紫 + 强冷青发光  ← 进入强档
     8 螃蟹战士  暗紫甲 + 珊瑚红
     9 海龙      近黑蓝紫鳞 + 幽光
    10 鮟鱇      最暗最冷 + 灯笼金暖点（全场唯一暖光源）

   明度/饱和度递进全部落在 palette 常量里，绘制代码不做色相偏移 ——
   这样改动强度曲线只需要改 palette，不用碰这 800 行。

2. **形体递进**：占画布 52% → 70%；弱者圆润居中，强者前倾、下压、有巨口/巨螯。

3. **48px 可读性 = 强剪影 + 最多 3 个高对比识别点**。
   识别点必须是**亮/暗强反差**（发光眼、白牙、亮鳍缘），细节一律做减法。

## 三条实现经验（改之前必读）

* **``Canvas.line()`` 的 ``width`` 单位是「输出像素」**，不是规范化坐标
  （core.py: ``width = max(1, round(width * SS))``）。``width=0.03`` 只有
  0.12 个输出像素，在 48px 下**完全不可见**。结构线最小 0.6，主轮廓线 1.0+。
  第一版把牙、鳍条、鳃裂全写成 0.03~0.05，结果整批细节消失。
* **有机形必须走 ``_spline()``**（Catmull-Rom）。直接用折点画鳍/翼，
  在 48px 下每段都是一个像素块，会被读成"塑料片"。
* **``finish()`` 的顶部轮廓光是全强度 screen**（``rim_strength`` 未被使用），
  会把上 30% 推向发白。统一 ``rim_band=0.07``，只保留一条细冷光边。
"""

from __future__ import annotations

import math
import random

from PIL import ImageChops, ImageFilter

import core
from core import Canvas
import palette as P
from terrain import lw

# finish() 共用参数：压住顶部 rim，避免把固有色洗白（见模块注释）
#
# 64px 改造（docs/ART_STYLE_WHALE.md §3）：`rim_band` 是**按 bbox 高度比例**算的
# （`rim_map`: band_px = h * band），画布放大后同一个 band 覆盖的**绝对像素数**
# 会跟着变多 —— 48px 下 0.07 约 3px，64px 下约 4.3px，顶部更容易被洗白。
# 所以连带下调到 0.055（≈ 64px 下 3.5px，与 48px 的观感持平）。
FINISH_KW = dict(rim_band=0.055)

# 线宽基准（单位=输出像素，见模块注释）。
# 这些数字是**按 48px 口径**调好的，必须过一遍 `lw()` 换算到当前尺寸，
# 否则 64px 下同样的 width 视觉上会变细（0.75 → 只剩 1.17% 画宽，几乎消失）。
W_EDGE = lw(1.00)       # 主轮廓 / 分界暗缝
W_STRUCT = lw(1.20)     # 结构线（骨架、甲缝）
W_FINE = lw(0.75)       # 细部（鳃裂、鳍条）


# ---------------------------------------------------------------------------
# 平滑造型
# ---------------------------------------------------------------------------
def _spline(pts, samples=8, closed=True):
    """Catmull-Rom：少量控制点 → 平滑多边形顶点。有机形的唯一正确画法。"""
    n = len(pts)
    if n < 3:
        return list(pts)
    out = []
    rng = range(n) if closed else range(n - 1)
    for i in rng:
        p0, p1 = pts[(i - 1) % n], pts[i % n]
        p2, p3 = pts[(i + 1) % n], pts[(i + 2) % n]
        for s in range(samples):
            t = s / float(samples)
            t2, t3 = t * t, t * t * t
            out.append((
                0.5 * ((2 * p1[0]) + (-p0[0] + p2[0]) * t +
                       (2 * p0[0] - 5 * p1[0] + 4 * p2[0] - p3[0]) * t2 +
                       (-p0[0] + 3 * p1[0] - 3 * p2[0] + p3[0]) * t3),
                0.5 * ((2 * p1[1]) + (-p0[1] + p2[1]) * t +
                       (2 * p0[1] - 5 * p1[1] + 4 * p2[1] - p3[1]) * t2 +
                       (-p0[1] + 3 * p1[1] - 3 * p2[1] + p3[1]) * t3)))
    return out


def _soft(mask, radius):
    return mask.filter(ImageFilter.GaussianBlur(radius))


def _shade(c, body, mask, color, alpha=1.0, blur=3.0):
    """把一块颜色贴到 body 上：软边 + 严格裁剪进剪影。

    ``mask`` 可以是 ``'L'`` 遮罩，也可以是**顶点列表**（内部走样条 + 转遮罩）。
    """
    if isinstance(mask, (list, tuple)):
        mask = c.poly_mask(_spline(mask, samples=8))
    if alpha < 1.0:
        color = core.with_alpha(color, alpha)
    c.paint(ImageChops.multiply(_soft(mask, blur), body), color)


def _spl(c, pts, color, samples=8):
    """样条填充。"""
    return c.poly(_spline(pts, samples=samples), color)


def _membrane(c, ctrl, base, light, ribs=(), rib_color=None, samples=8,
              edge_w=W_EDGE, inner=0.72):
    """鳍膜 / 翼：样条外形 → 内缩受光 → 鳍条 → 亮边。"""
    rib_color = base if rib_color is None else rib_color
    pts = _spline(ctrl, samples=samples)
    c.poly(pts, base)
    if light is not None:
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        cx, cy = (min(xs) + max(xs)) / 2.0, (min(ys) + max(ys)) / 2.0
        c.poly([(cx + (p[0] - cx) * inner, cy + (p[1] - cy) * inner) for p in pts],
               light)
    for (p0, p1) in ribs:
        c.line([p0, p1], rib_color, W_FINE, cap=False)
    if edge_w > 0:
        c.line(list(pts) + [pts[0]], rib_color, edge_w, cap=False)
    return pts


# ---------------------------------------------------------------------------
# 眼睛 / 发光
# ---------------------------------------------------------------------------
def eyes(c, ex, ey, r, iris=P.INK, shiny=True, ry=1.10, look=0.0):
    """一对眼睛：眼白 + 瞳孔 + 高光。这三笔决定「有没有神」。"""
    for sx in (-1, 1):
        c.ellipse(sx * ex, ey, r, r * ry, P.EYE_WHITE)
        c.ellipse(sx * ex + look, ey + r * 0.10, r * 0.62, r * 0.78, iris)
        if shiny:
            c.circle(sx * ex + look - r * 0.30, ey - r * 0.34, r * 0.32,
                     P.EYE_WHITE)


def eyes_glow(c, ex, ey, r, color, hot=P.BONE_SPEC, ry=0.82):
    """发光眼：暗底 + 光晕 + 亮核 + 高光点。强档怪物统一用这个。"""
    for sx in (-1, 1):
        c.ellipse(sx * ex, ey, r * 1.45, r * 1.35, P.INK)
        c.ellipse(sx * ex, ey, r * 1.45, r * 1.35,
                  core.with_alpha(color, 0.34), blur=r * 1.8)
        c.ellipse(sx * ex, ey, r, r * ry, color)
        c.ellipse(sx * ex - r * 0.24, ey - r * 0.24, r * 0.48, r * 0.40, hot)


def angry_brows(c, ex, ey, r, color, angle=0.55, thick=W_FINE * 1.2):
    """下压的怒眉 —— 让怪物"凶"起来最省力的一笔。"""
    for sx in (-1, 1):
        c.line([(sx * (ex + r * 0.95), ey - r * (0.72 + angle * 0.25)),
                (sx * (ex - r * 0.95), ey - r * (1.55 + angle))], color, thick)


def teeth_row(c, x0, x1, y, h, n, color, up=True):
    """一排三角牙。48px 下这是最有效的"凶"信号，必须够大。"""
    step = (x1 - x0) / n
    for i in range(n):
        a = x0 + i * step
        b = a + step * 0.86
        tip_y = y - h if up else y + h
        c.poly([(a, y), (b, y), ((a + b) / 2.0, tip_y)], color)


def glow_spot(c, cx, cy, r, color, halo=2.4, strength=0.36):
    """发光点：光晕 + 实心核 + 高光。强档怪物的"魂"。"""
    c.circle(cx, cy, r * halo, core.with_alpha(color, strength), blur=r * halo * 2.2)
    c.circle(cx, cy, r, color)
    c.circle(cx - r * 0.26, cy - r * 0.26, r * 0.40, P.BONE_SPEC)


def ground_shadow(c, cx=0.0, cy=0.86, rx=0.46, ry=0.070, alpha=0.34):
    """接触阴影：画到 ghost 层（跟着输出，但不参与描边膨胀）。

    阴影必须整个收在画布内 —— 一旦越过底边就会被硬切出一条直线断口，
    看起来像精灵被裁掉了脚。所以这里把 ``cy + ry`` 钳到 0.94 以内。
    """
    cy = min(cy, 0.940 - ry)
    mask = c.ellipse_mask(cx, cy, rx, ry).filter(ImageFilter.GaussianBlur(3.0))
    c.paint_ghost(mask.point(lambda v: int(v * alpha)), P.SHADOW)


def _sphere(c, body, cx, cy, rx, ry, light, shade, ld=(-0.32, -0.42),
            sd=(0.50, 0.52)):
    """球体明暗：左上受光 + 右下本影（全 10 张共用同一套光位）。"""
    _shade(c, body, c.ellipse_mask(cx + rx * ld[0], cy + ry * ld[1],
                                   rx * 0.72, ry * 0.62), light, blur=4.0)
    _shade(c, body, c.ellipse_mask(cx + rx * sd[0], cy + ry * sd[1],
                                   rx * 0.70, ry * 0.60), shade, blur=4.5)


# ===========================================================================
# 1 slime → 水母（最弱：浅青伞盖 + 暖粉核 + 飘动触须）
# ===========================================================================
def draw_slime():
    """水母：半透明钟形伞盖 + 内部暖粉核 + 一把飘带触须。

    48px 识别策略：**钟形剪影 + 伞缘的扇贝边 + 粉色内核**。
    三条踩过的坑：
      ① 伞底如果画成"下垂的波浪"，会和触须连成一片，整只被读成一丛水草；
         所以伞底必须是**平的**，再单独做一圈扇贝形伞缘。
      ② 粉核太小会被青色吃掉 —— 它必须占伞盖宽度的 55% 以上，
         而且要在伞盖中线**偏下**，这样才在剪影中心。
      ③ 触须要少（4 根）且细，之间留出干净的空隙，否则下摆糊成裙边。
    """
    c = Canvas()

    # --- 触须（先画，垂在伞盖之下；细 + 间隔大）---
    rng = random.Random(11)
    for i in range(4):
        bx = -0.300 + i * 0.200
        sway = rng.uniform(-0.070, 0.070)
        pts = [(bx, 0.070), (bx + sway, 0.320), (bx + sway * 1.8, 0.560),
               (bx + sway * 2.4, 0.780)]
        c.line(_spline(pts, samples=8, closed=False), P.JELLY_TENTACLE, 1.25)
        c.line([(bx - 0.012, 0.090), (bx + sway * 1.7 - 0.012, 0.540)],
               P.JELLY_LIGHT, 0.6, cap=False)

    # --- 伞盖：干净的半圆穹顶 + 平底 ---
    dome = [(-0.575, 0.075), (-0.560, -0.130), (-0.430, -0.365),
            (-0.235, -0.505), (0.0, -0.550), (0.235, -0.505),
            (0.430, -0.365), (0.560, -0.130), (0.575, 0.075),
            (0.290, 0.130), (0.0, 0.150), (-0.290, 0.130)]
    c.poly(_spline(dome, samples=8), P.JELLY_DARK)
    # 内部提亮（"半透明"= 内部比边缘亮）
    c.poly(_spline([(-0.500, 0.055), (-0.487, -0.120), (-0.372, -0.330),
                    (-0.200, -0.455), (0.060, -0.492), (0.060, 0.060),
                    (-0.270, 0.100)], samples=8), P.JELLY_BASE)
    c.poly(_spline([(-0.435, 0.010), (-0.420, -0.115), (-0.315, -0.295),
                    (-0.190, -0.400), (-0.120, -0.405), (-0.132, 0.000)],
                   samples=8), P.JELLY_LIGHT)

    # --- 暖粉核（占伞盖宽度 55%+，放在伞盖中线偏下 —— 全场最暖的点）---
    c.ellipse(0.0, -0.075, 0.290, 0.275, P.JELLY_CORE)
    c.ellipse(-0.060, -0.135, 0.170, 0.150, P.JELLY_CORE_LIGHT)
    c.ellipse(0.0, -0.075, 0.330, 0.320,
              core.with_alpha(P.JELLY_CORE, 0.20), blur=8.0)

    # --- 伞缘扇贝边（水母的关键剪影特征；用 5 个鼓包做出来）---
    for i in range(5):
        cx_ = -0.440 + i * 0.220
        c.ellipse(cx_, 0.140, 0.135, 0.072, P.JELLY_DARK)
        c.ellipse(cx_, 0.132, 0.100, 0.050, P.JELLY_BASE)
    # 伞缘亮边
    c.arc(0.0, 0.070, 0.560, 0.115, 15, 165, P.JELLY_LIGHT, 1.1)

    # --- 伞顶果冻高光 ---
    c.ellipse(-0.250, -0.348, 0.125, 0.085, P.JELLY_SPEC)
    c.circle(0.280, -0.320, 0.058, core.with_alpha(P.JELLY_SPEC, 0.60))

    # --- 辐管（4 条从中心放射的线 —— 水母的结构识别点）---
    for i in range(4):
        a = math.radians(26 + i * 43)
        c.line([(0.0, -0.075), (0.470 * math.cos(a),
                                0.090 + 0.110 * math.sin(a))],
               core.with_alpha(P.JELLY_DARK, 0.45), 0.8, cap=False)

    # --- 眼睛（大而高，压在粉核上 → 最可爱的一档）---
    eyes(c, 0.155, -0.095, 0.100, iris=P.JELLY_DARK, look=0.006)
    # --- 小嘴 ---
    c.arc(0.0, 0.045, 0.062, 0.046, 20, 160, P.JELLY_DARK, 0.95)
    return c.finish(**FINISH_KW)


# ===========================================================================
# 2 bat → 蝠鲼 / 小飞鱼（浅青绿 + 淡黄腹 + 斑点）
# ===========================================================================
def draw_bat():
    """蝠鲼：三角翼 + 头鳍 + 细长尾。

    48px 识别策略：**低矮扁平的三角翼剪影**（翼展远大于身高）+ 两条前缘亮边。

    第一版画成了"两只圆鼓鼓的翼"→ 在 48px 下和蝴蝶一模一样。
    蝠鲼的翼是**又扁又长的三角形**，前缘几乎水平、后缘内凹，翼展接近满宽、
    身体极扁。所以这里把翼的垂直厚度压到 0.5 以内，并把翼尖推到 ±0.90。
    """
    c = Canvas()

    # --- 双翼：扁平长三角（翼展满宽、厚度极小 = 蝠鲼的剪影）---
    for sx in (-1, 1):
        wing = [(sx * 0.135, -0.180), (sx * 0.440, -0.330),
                (sx * 0.720, -0.290), (sx * 0.900, -0.130),
                (sx * 0.760, 0.010), (sx * 0.560, 0.050),
                (sx * 0.330, 0.100)]
        _membrane(c, wing, P.RAY_DARK, P.RAY_BASE,
                  ribs=[((sx * 0.180, -0.195), (sx * 0.760, -0.270)),
                        ((sx * 0.180, -0.170), (sx * 0.860, -0.130)),
                        ((sx * 0.180, -0.150), (sx * 0.520, 0.045))],
                  rib_color=core.mix(P.RAY_DARK, P.INK, 0.26))
        # 前缘亮边（高对比，48px 下勾出翼形）
        c.line(_spline([(sx * 0.150, -0.192), (sx * 0.450, -0.322),
                        (sx * 0.720, -0.282), (sx * 0.878, -0.132)],
                       samples=6, closed=False), P.RAY_LIGHT, 1.45)
        # 翼斑（弱档怪物的"可爱"细节，只需 3 个）
        for (px_, py_, pr) in [(0.470, -0.190, 0.055), (0.660, -0.140, 0.044),
                               (0.330, -0.055, 0.036)]:
            c.circle(sx * px_, py_, pr, P.RAY_SPOT)

    # --- 身体（极扁的菱形，藏在翼中间）---
    c.poly(_spline([(-0.225, -0.130), (0.0, -0.255), (0.225, -0.130),
                    (0.165, 0.190), (0.0, 0.290), (-0.165, 0.190)],
                   samples=8), P.RAY_DARK)
    c.poly(_spline([(-0.180, -0.120), (0.0, -0.220), (0.135, -0.120),
                    (0.100, 0.145), (-0.010, 0.235), (-0.140, 0.145)],
                   samples=8), P.RAY_BASE)
    # 腹面淡黄（蝠鲼经典配色）
    c.poly(_spline([(-0.132, 0.000), (0.100, 0.000), (0.082, 0.158),
                    (-0.010, 0.222), (-0.108, 0.158)], samples=8), P.RAY_BELLY)

    # --- 尾（细长向后，末端收尖 —— 蝠鲼的第二识别点）---
    c.line([(0.0, 0.250), (0.0, 0.580), (0.018, 0.815)], P.RAY_DARK, 1.5)
    c.line([(0.0, 0.265), (0.0, 0.575), (0.016, 0.802)], P.RAY_LIGHT, 0.65,
           cap=False)

    # --- 头鳍（一对向前的小突起，像两只"角"）---
    for sx in (-1, 1):
        c.poly(_spline([(sx * 0.070, -0.240), (sx * 0.205, -0.350),
                        (sx * 0.240, -0.195), (sx * 0.120, -0.180)],
                       samples=6), P.RAY_DARK)
        c.poly(_spline([(sx * 0.082, -0.236), (sx * 0.192, -0.322),
                        (sx * 0.212, -0.208), (sx * 0.122, -0.196)],
                       samples=6), P.RAY_LIGHT)

    # --- 眼睛（宽瞳距 → 更"呆"）---
    eyes(c, 0.175, -0.130, 0.078, iris=P.RAY_INK)
    # --- 小嘴（蝠鲼的嘴在腹面，画成一条小弧）---
    c.arc(0.0, 0.045, 0.058, 0.042, 20, 160, P.RAY_INK, 0.95)
    # --- 鳃裂（3 道）---
    for i in range(3):
        y = -0.010 + i * 0.072
        c.line([(-0.055, y), (-0.055, y + 0.046)],
               core.with_alpha(P.RAY_INK, 0.60), 0.8, cap=False)
    return c.finish(**FINISH_KW)


# ===========================================================================
# 3 skeleton → 鱼骨精（骨架鱼：鱼头骨 + 脊椎 + 肋骨 + 骨刺鳍）
# ===========================================================================
def draw_skeleton():
    """鱼骨精：一副**侧向游动的鱼骨架**。

    48px 识别策略：**大张的鱼嘴 + 拱成鱼形的肋骨笼 + 骨刺尾鳍**。

    前两版失败的原因值得记下来：
      * 版一：正圆头骨 + 两个对称圆眼窝 -> 48px 下就是"外星人/骷髅脸"，
        没有任何鱼的信息。
      * 版二：侧向头骨但**身体是细棍** -> 头大身子细，读成"外星人头 + 火柴人"。

    正解：整只鱼**侧躺游动**的骨架 —— 头骨 + 脊椎 + 一排拱起的肋骨（肋骨笼
    本身就勾出鱼的腹线）+ 背鳍骨刺 + 尾鳍骨刺。剪影一出来就是"鱼"。
    朝向：头在右（与 player_side 一致）。
    """
    c = Canvas()
    ground_shadow(c, cy=0.895, rx=0.400, ry=0.050, alpha=0.26)

    # --- 1) 尾鳍（3 根骨刺，在左）---
    for i in range(3):
        a = math.radians(-40 + i * 40)
        tip = (-0.740 - 0.170 * math.cos(a), 0.020 + 0.290 * math.sin(a))
        c.line([(-0.700, 0.020), tip], P.FISHBONE_DARK, 2.2)
        c.line([(-0.700, 0.020), tip], P.FISHBONE_LIGHT, 0.9, cap=False)

    # --- 2) 背鳍骨刺（沿脊背竖起的一排）---
    for i in range(4):
        x = -0.300 + i * 0.190
        h = 0.230 - abs(i - 1.5) * 0.045
        c.poly([(x - 0.048, -0.230), (x + 0.048, -0.230),
                (x + 0.010, -0.230 - h)], P.FISHBONE_DARK)
        c.poly([(x - 0.026, -0.236), (x + 0.026, -0.236),
                (x + 0.006, -0.222 - h)], P.FISHBONE_LIGHT)

    # --- 3) 脊椎（贯穿全长的粗骨，鱼骨的主干）---
    c.line(_spline([(-0.680, 0.020), (-0.300, -0.090), (0.100, -0.100),
                    (0.400, -0.060)], samples=8, closed=False),
           core.mix(P.FISHBONE_DARK, P.INK, 0.30), 2.4)
    for i in range(6):
        x = -0.600 + i * 0.196
        y = 0.020 - 0.075 * math.sin(math.pi * (i + 0.4) / 5.4)
        c.ellipse(x, y, 0.070, 0.066, P.FISHBONE_DARK)
        c.ellipse(x - 0.008, y - 0.008, 0.056, 0.050, P.FISHBONE_BASE)
        c.poly([(x - 0.020, y - 0.052), (x + 0.020, y - 0.052),
                (x + 0.004, y - 0.135)], P.FISHBONE_DARK)

    # --- 4) 肋骨笼（5 对，向下拱成鱼的腹部轮廓 —— 最关键的一步）---
    for i in range(5):
        x = -0.500 + i * 0.185
        y = 0.010 - 0.070 * math.sin(math.pi * (i + 0.3) / 5.0)
        span = 0.215 - abs(i - 2) * 0.030
        for sx in (-1, 1):
            c.arc(x, y + 0.075, 0.130, span,
                  200 if sx > 0 else 340, 340 if sx > 0 else 200,
                  P.FISHBONE_DARK, 1.9)
            c.arc(x, y + 0.070, 0.114, span * 0.90,
                  200 if sx > 0 else 340, 340 if sx > 0 else 200,
                  P.FISHBONE_BASE, 1.0)

    # --- 5) 骨缝幽光（鱼骨精的"魂"）---
    for i in range(3):
        glow_spot(c, -0.410 + i * 0.250, -0.020, 0.032, P.FISHBONE_GLOW,
                  halo=2.1, strength=0.28)

    # --- 6) 胸鳍骨刺 ---
    for i in range(3):
        c.line([(0.000 + i * 0.030, 0.100 + i * 0.020),
                (-0.250 + i * 0.045, 0.320 + i * 0.055)],
               P.FISHBONE_DARK, 1.6)
        c.line([(0.004 + i * 0.030, 0.104 + i * 0.020),
                (-0.244 + i * 0.045, 0.314 + i * 0.055)],
               P.FISHBONE_LIGHT, 0.7, cap=False)

    # --- 7) 鱼头骨（大、三角、朝右 —— 全图最强识别点）---
    skull = [(0.720, -0.150), (0.620, -0.300), (0.400, -0.350),
             (0.150, -0.290), (0.080, -0.150), (0.140, 0.020),
             (0.340, 0.090), (0.540, 0.060), (0.670, -0.010)]
    c.poly(_spline(skull, samples=8), P.FISHBONE_DARK)
    inner = [(0.678, -0.150), (0.585, -0.272), (0.392, -0.312),
             (0.190, -0.264), (0.128, -0.150), (0.180, -0.010),
             (0.348, 0.050), (0.525, 0.024), (0.638, -0.030)]
    c.poly(_spline(inner, samples=8), P.FISHBONE_BASE)
    c.poly(_spline([(0.200, -0.264), (0.392, -0.306), (0.560, -0.264),
                    (0.440, -0.170), (0.240, -0.180)], samples=8),
           P.FISHBONE_LIGHT)
    for i in range(3):
        c.arc(0.250, -0.080, 0.140 + i * 0.028, 0.230 - i * 0.018,
              300, 430, core.with_alpha(P.FISHBONE_DARK, 0.90), 1.4)
    # 大眼窝（一个，鱼的侧面视角）
    c.ellipse(0.400, -0.190, 0.112, 0.118, P.INK)
    c.circle(0.400, -0.190, 0.050, P.FISHBONE_GLOW)
    c.circle(0.385, -0.205, 0.023, P.BONE_SPEC)
    c.circle(0.400, -0.190, 0.095,
             core.with_alpha(P.FISHBONE_GLOW, 0.30), blur=4.0)
    c.ellipse(0.640, -0.180, 0.038, 0.032, P.INK)

    # --- 8) 张开的大嘴（上颌 + 下颌，露出一排骨牙）---
    c.poly(_spline([(0.340, -0.070), (0.740, -0.150), (0.720, -0.040),
                    (0.380, 0.010)], samples=6), P.FISHBONE_BASE)
    c.poly(_spline([(0.380, -0.020), (0.700, -0.090), (0.660, 0.090),
                    (0.390, 0.100)], samples=6), P.INK)
    c.poly(_spline([(0.320, 0.100), (0.660, 0.120), (0.600, 0.220),
                    (0.310, 0.190)], samples=6), P.FISHBONE_BASE)
    teeth_row(c, 0.410, 0.700, -0.055, 0.060, 4, P.FISHBONE_SPEC, up=True)
    teeth_row(c, 0.400, 0.630, 0.100, 0.052, 3, P.FISHBONE_SPEC, up=False)
    return c.finish(**FINISH_KW)
# ===========================================================================
# 4 zombie → **藤壶怪**（中档：灰白火山形硬壳 + 黑洞大口 + 灰绿黏液）
# ===========================================================================
def _barnacle_cone(c, cx, cy, s, orifice=False):
    """一只藤壶：**下宽上窄的火山锥** + 顶口的齿状壳板（+ 可选的黑口）。

    ``s`` = 尺度（1.0 = 主力那只）。纯海洋固着生物的造型：
    没有四肢、没有躯干，只有「壳」和「口」—— 剪影本身就是"海里长出来的"。
    """
    bw = 0.400 * s          # 底半宽
    tw = 0.215 * s          # 顶半宽
    by = cy + 0.300 * s     # 底
    ty = cy - 0.300 * s     # 顶

    # 1) 底部喇叭裙边（贴附礁石的那圈）
    c.ellipse(cx, by, bw * 1.08, 0.100 * s, P.BARNACLE_DARK)
    c.ellipse(cx, by - 0.020 * s, bw, 0.082 * s, P.BARNACLE_BASE)

    # 2) 壳体：样条做的火山锥
    body = _spline([(cx - bw, by - 0.020 * s), (cx - bw * 0.86, cy + 0.130 * s),
                    (cx - tw * 1.05, ty + 0.070 * s), (cx, ty),
                    (cx + tw * 1.05, ty + 0.070 * s),
                    (cx + bw * 0.86, cy + 0.130 * s),
                    (cx + bw, by - 0.020 * s), (cx, by + 0.050 * s)], samples=8)
    bmask = c.poly_mask(body)
    c.paint(bmask, P.BARNACLE_DARK)

    # 3) 受光面（左上）+ 本影（右下）—— 锥体才有体积
    _shade(c, bmask, c.ellipse_mask(cx - bw * 0.32, cy + 0.010 * s,
                                    bw * 0.62, 0.290 * s),
           P.BARNACLE_BASE, blur=4.0)
    _shade(c, bmask, c.ellipse_mask(cx - bw * 0.44, cy - 0.090 * s,
                                    bw * 0.26, 0.170 * s),
           P.BARNACLE_LIGHT, blur=5.0)
    _shade(c, bmask, c.ellipse_mask(cx + bw * 0.52, cy + 0.110 * s,
                                    bw * 0.38, 0.270 * s),
           core.mix(P.BARNACLE_DARK, P.INK, 0.35), blur=5.0)

    # 4) 壳板分缝（藤壶由 6 块壳板拼成 —— 3 条竖缝就够读出"拼合"）
    for k in (-1, 0, 1):
        c.line([(cx + k * tw * 0.82, ty + 0.055 * s),
                (cx + k * bw * 0.78, by - 0.030 * s)],
               core.with_alpha(core.mix(P.BARNACLE_DARK, P.INK, 0.45), 0.85),
               W_FINE * 0.8, cap=False)

    # 4b) **横向壳板台阶**（关键修正）
    # 第一版只有竖缝，壳身光溜溜的像花盆。藤壶的壳是**一层层叠上去的**，
    # 所以加 3 道横向弧：上亮下暗，形成"台阶"，立刻从花盆变成"贝壳质感的管子"。
    for j in range(3):
        t = (j + 1) / 4.0
        yy = ty + (by - ty) * t
        halfw = tw + (bw - tw) * t
        # 台阶的暗影（在下方）
        c.arc(cx, yy + 0.012 * s, halfw * 0.98, 0.055 * s,
              190, 350, core.with_alpha(core.mix(P.BARNACLE_DARK, P.INK, 0.40),
                                        0.90), W_STRUCT * 0.62)
        # 台阶的受光亮边（在上方）
        c.arc(cx, yy - 0.006 * s, halfw * 0.96, 0.052 * s,
              190, 350, core.with_alpha(P.BARNACLE_LIGHT, 0.70), W_FINE)

    # 5) 顶口齿状壳板（吻板 / 背板 —— 最强的「贝」信号）
    # 齿必须**又深又尖**：第一版的齿太浅，顶口看起来像个光滑的碗口。
    n = 11
    crown = []
    for i in range(n):
        a = math.radians(180 + 180.0 * i / (n - 1))
        crown.append((cx + tw * 1.16 * math.cos(a),
                      ty + 0.048 * s + 0.070 * s * math.sin(a)))
    c.poly(crown, P.BARNACLE_DARK)
    for i in range(n - 1):
        x0, y0 = crown[i]
        x1, y1 = crown[i + 1]
        # 每块齿板画成一个尖三角（齿深 0.075 → 分得开）
        c.poly([(x0, y0), (x1, y1),
                (cx + (x0 + x1 - 2 * cx) * 0.30, ty - 0.030 * s)],
               P.BARNACLE_RIM if i % 2 else P.BARNACLE_LIGHT)

    # 6) 口：黑洞（张开的）或小鼓包（闭着的）
    if orifice:
        hole = c.ellipse_mask(cx, ty + 0.030 * s, tw * 0.90, 0.084 * s)
        c.paint(hole, P.BARNACLE_ORIFICE)
        c.paint(Canvas.clip(c.ellipse_mask(cx, ty + 0.062 * s,
                                           tw * 0.58, 0.034 * s), hole),
                core.with_alpha(P.BARNACLE_SLIME_LIGHT, 0.55))
    else:
        c.ellipse(cx, ty + 0.030 * s, tw * 0.64, 0.056 * s, P.BARNACLE_ORIFICE)
        c.ellipse(cx - tw * 0.12, ty + 0.012 * s, tw * 0.28, 0.024 * s,
                  P.BARNACLE_SPEC)


def draw_zombie():
    """**鹅颈藤壶怪**：一簇从礁石缝里伸出来的鹅颈藤壶，长长的肉质颈 + 硬壳口。

    为什么放弃第一版的"火山锥藤壶"：试了两轮，96px 下它**读成灰色花盆**——
    因为藤壶本体就是一个光溜溜的锥体，缺少能"认出来是生物"的部件。

    换成**鹅颈藤壶（gooseneck barnacle）**，它是纯海洋生物里造型最怪的：
      * 颈部是**又长又弯的肉柄**，上面有横纹 —— 一眼就是"活的"东西
      * 顶端是**白色硬壳板**，张开露出橙红色的口 —— 对比强烈
      * 一簇在一起时，几根弯颈形成"海葵/触手"式的剪影，绝不会被读成器皿

    识别三件套：
      ① 三根**弯曲的长颈**（粗细不同、朝向不同 —— 构图上的节奏）
      ② 每根颈顶端的**白色壳片 + 黑口**
      ③ 颈上的**横纹皱褶**（生物感的关键，少了就是三根吸管）
    """
    c = Canvas()
    ground_shadow(c, cy=0.920, rx=0.540, ry=0.038, alpha=0.34)

    # --- 底座（贴在礁石上的根盘 —— 让整簇"长"出来而不是浮着）---
    c.ellipse(0.0, 0.760, 0.480, 0.130, P.BARNACLE_DARK)
    c.ellipse(0.0, 0.740, 0.420, 0.110, P.BARNACLE_BASE)
    c.ellipse(-0.120, 0.720, 0.220, 0.062, P.BARNACLE_LIGHT)

    # --- 三根鹅颈（从底座伸出来，弯曲、渐细）---
    # (根部 x, 顶端 x, 顶端 y, 颈粗, 朝向) —— 高度/朝向各不相同才像一簇
    necks = [(-0.290, -0.560, -0.520, 0.105, -1),
             (0.030, 0.190, -0.760, 0.130, 1),
             (0.330, 0.660, -0.430, 0.092, 1)]

    for (bx, tx, ty, nw, _dir) in necks:
        by = 0.720
        # 颈的中心线（用样条做出自然的 S 形弯曲）
        mid_x = (bx + tx) * 0.5 + (0.10 if tx > bx else -0.10)
        ctrl = [(bx, by), (bx + (mid_x - bx) * 0.60, by + (ty - by) * 0.34),
                (mid_x, by + (ty - by) * 0.66), (tx, ty)]

        # 颈本体：沿中心线扫一条渐细的带子
        spine = _spline(ctrl, samples=12, closed=False)
        left, right, normals, widths = [], [], [], []
        n = len(spine)
        for i, (px_, py_) in enumerate(spine):
            t = i / (n - 1.0)
            w = nw * (1.0 - 0.42 * t)
            if i + 1 < n:
                dx = spine[i + 1][0] - px_
                dy = spine[i + 1][1] - py_
            else:
                dx = px_ - spine[i - 1][0]
                dy = py_ - spine[i - 1][1]
            ln = math.hypot(dx, dy) or 1.0
            nx, ny = -dy / ln, dx / ln
            normals.append((nx, ny))
            widths.append(w)
            left.append((px_ + nx * w, py_ + ny * w))
            right.append((px_ - nx * w, py_ - ny * w))
        c.poly(left + right[::-1], P.BARNACLE_DARK)
        # 受光的左上侧（细一条亮带）
        c.poly([(px_ + nx * w * 0.45, py_ + ny * w * 0.45)
                for (px_, py_), (nx, ny), w in zip(spine, normals, widths)]
               + [(px_ - nx * w * 0.15, py_ - ny * w * 0.15)
                  for (px_, py_), (nx, ny), w in zip(spine[::-1],
                                                     normals[::-1],
                                                     widths[::-1])],
               P.BARNACLE_BASE)

        # 颈上的**横纹皱褶**（生物感的关键 —— 每隔一段压一道暗弧）
        for i in range(2, n - 2, 2):
            px_, py_ = spine[i]
            w_ = nw * (1.0 - 0.42 * i / (n - 1.0))
            c.line([(px_ - w_ * 1.05, py_), (px_ + w_ * 1.05, py_)],
                   core.with_alpha(core.mix(P.BARNACLE_DARK, P.INK, 0.35), 0.55),
                   W_FINE * 0.7, cap=False)

        # 顶端：**白色硬壳片**（两瓣，张开）+ 黑口
        cw = nw * 1.35
        plate = _spline([(tx - cw, ty + 0.020), (tx - cw * 0.55, ty - 0.115),
                         (tx + cw * 0.55, ty - 0.115), (tx + cw, ty + 0.020),
                         (tx + cw * 0.70, ty + 0.135), (tx - cw * 0.70, ty + 0.135)],
                        samples=8)
        plm = c.poly_mask(plate)
        c.paint(plm, P.BARNACLE_DARK)
        _shade(c, plm, c.ellipse_mask(tx - cw * 0.24, ty - 0.030,
                                      cw * 0.70, 0.070 * (nw / 0.105)),
               P.BARNACLE_BASE, blur=3.0)
        _shade(c, plm, c.ellipse_mask(tx - cw * 0.30, ty - 0.060,
                                      cw * 0.34, 0.042 * (nw / 0.105)),
               P.BARNACLE_RIM, blur=2.5)
        # 张开的黑口（两瓣之间的缝）+ 里面透出的橙色肉
        c.poly([(tx - cw * 0.52, ty - 0.010), (tx + cw * 0.52, ty - 0.030),
                (tx + cw * 0.40, ty + 0.070), (tx - cw * 0.40, ty + 0.078)],
               P.BARNACLE_ORIFICE)
        c.ellipse(tx, ty + 0.036, cw * 0.34, 0.036,
                  core.with_alpha(P.BARNACLE_SLIME, 0.85), blur=1.6)

    # --- 从中央那根的颈上溢出的黏液（把整簇"串"起来）---
    _spl(c, [(-0.075, -0.180), (0.055, -0.200), (0.070, 0.070),
             (0.010, 0.250), (-0.055, 0.070)], P.BARNACLE_SLIME)
    c.ellipse(-0.020, 0.000, 0.048, 0.090,
              core.with_alpha(P.BARNACLE_SLIME_LIGHT, 0.55), blur=2.5)

    # --- 一对小眼睛（从中央那根的壳片下探出来 —— 让它"活着"）---
    for (ex, ey) in [(-0.055, -0.640), (0.075, -0.640)]:
        c.ellipse(ex, ey, 0.046, 0.050, P.INK)
        c.circle(ex - 0.011, ey - 0.013, 0.019, P.BARNACLE_SLIME_LIGHT)
    return c.finish(**FINISH_KW)


# ===========================================================================
# 5 orc → **龙虾** ⭐（用户点名｜中档：亮红甲壳，深海背景上最跳）
# ===========================================================================
def _lobster_claw(c, sx, cx, cy, s, open_ang=0.34):
    """一只螯：**两瓣钳**（可动指 + 固定指）+ 关节。

    ``sx`` = ±1（左/右），``s`` = 尺度。钳是龙虾最强的识别点，
    所以两瓣之间要**张得开**（开口是剪影里的负形，小尺寸下最好认）。
    """
    # 掌部（宽的基节）
    palm = _spline([(sx * (cx - 0.170 * s), cy + 0.075 * s),
                    (sx * (cx + 0.050 * s), cy - 0.120 * s),
                    (sx * (cx + 0.290 * s), cy - 0.095 * s),
                    (sx * (cx + 0.340 * s), cy + 0.085 * s),
                    (sx * (cx + 0.140 * s), cy + 0.215 * s),
                    (sx * (cx - 0.130 * s), cy + 0.200 * s)], samples=8)
    pm = c.poly_mask(palm)
    c.paint(pm, P.LOBSTER_CLAW)
    _shade(c, pm, c.ellipse_mask(sx * (cx + 0.020 * s), cy - 0.035 * s,
                                 0.220 * s, 0.135 * s),
           P.LOBSTER_CLAW_EDGE, blur=4.5)
    _shade(c, pm, c.ellipse_mask(sx * (cx + 0.190 * s), cy + 0.150 * s,
                                 0.180 * s, 0.110 * s),
           core.mix(P.LOBSTER_DARK, P.INK, 0.25), blur=4.5)

    # 两瓣钳指（张开的开口 = 负形，最强识别点）
    for branch, ang, ln in ((1, -0.66 - open_ang, 0.420), (2, 0.20 + open_ang, 0.450)):
        base_x = sx * (cx + 0.270 * s)
        base_y = cy + (0.030 if branch == 1 else 0.110) * s
        tip_x = base_x + sx * math.cos(ang) * ln * s
        tip_y = base_y + math.sin(ang) * ln * s
        finger = [(base_x, base_y - 0.078 * s),
                  (base_x + sx * 0.115 * s, base_y - 0.058 * s),
                  (tip_x, tip_y), (base_x + sx * 0.090 * s, base_y + 0.078 * s)]
        fm = c.poly_mask(_spline(finger, samples=8))
        c.paint(fm, P.LOBSTER_CLAW)
        _shade(c, fm, c.ellipse_mask(base_x, base_y - 0.052 * s,
                                     0.140 * s, 0.078 * s),
               P.LOBSTER_CLAW_EDGE, blur=3.0)

    # 螯内侧的小齿（龙虾钳口的锯齿）
    for k in range(3):
        tx = sx * (cx + 0.375 * s + k * 0.065 * s)
        ty = cy + (0.020 + k * 0.014) * s
        c.poly([(tx, ty - 0.036 * s), (tx + sx * 0.055 * s, ty + 0.006 * s),
                (tx, ty + 0.032 * s)], P.LOBSTER_TOOTH)


def draw_orc():
    """龙虾：**纵向高举双螯**，正红甲壳 + 长触须 + 分节尾扇。

    用户点名要求的三只之一，识别度必须最高。三条识别通道，缺一不可：
      ① **两只高举的张开的螯** —— 剪影左右上角各一个大钳子，这是龙虾的招牌
      ② **两根长触须**向外上方甩开 —— 进一步拉开剪影的"横向宽度"
      ③ **分节的腹尾**（一格一格的甲片，末端扇形尾）—— 勾出"节肢"

    颜色：亮红甲（#d93b22）在深海青底上是全怪物里最跳的，
    所以龙虾虽然只是"中档"，视觉存在感却是最强的 —— 用亮而非暗来显得危险。
    """
    c = Canvas()
    ground_shadow(c, cy=0.930, rx=0.480, ry=0.036, alpha=0.34)

    # --- 1) 长触须（先画，在最底层，向外上甩开）---
    # ⚠️ 第一版触须是**又直又粗的两根**、末端还带个大圆，读成了"两根天线"。
    # 龙虾的触须是**细、长、弯**的，要甩出画面才显得长；并且末端不能有球。
    for sx in (-1, 1):
        c.line(_spline([(sx * 0.110, -0.380), (sx * 0.420, -0.560),
                        (sx * 0.720, -0.560), (sx * 0.960, -0.420),
                        (sx * 0.990, -0.300)],
                       samples=14, closed=False),
               P.LOBSTER_ANTENNA, W_FINE * 1.6)
        c.line(_spline([(sx * 0.115, -0.388), (sx * 0.418, -0.568),
                        (sx * 0.715, -0.568), (sx * 0.950, -0.428)],
                       samples=14, closed=False),
               P.LOBSTER_ANTENNA_TIP, W_FINE * 0.8, cap=False)
        # 第二对触须（更短、更细，向下垂）
        c.line(_spline([(sx * 0.090, -0.330), (sx * 0.330, -0.420),
                        (sx * 0.560, -0.360)],
                       samples=10, closed=False),
               P.LOBSTER_ANTENNA, W_FINE, cap=False)

    # --- 2) 两只大螯（高举在身体两侧上方 —— 招牌剪影）---
    # 螯要**顶到画布上半部分**、横向撑到 ±0.85，才能压过身体成为第一识别点。
    _lobster_claw(c, -1, 0.500, -0.300, 1.05)
    _lobster_claw(c, 1, 0.500, -0.300, 1.05)

    # --- 3) 步足（4 对细腿，从身体两侧斜向下）---
    for sx in (-1, 1):
        for i in range(4):
            y0 = 0.150 + i * 0.130
            c.line([(sx * 0.300, y0), (sx * 0.470, y0 + 0.090),
                    (sx * 0.430, y0 + 0.230)],
                   P.LOBSTER_DARK, W_STRUCT * 0.72)
            c.line([(sx * 0.302, y0 - 0.012), (sx * 0.462, y0 + 0.082)],
                   P.LOBSTER_UNDER, W_FINE * 0.8, cap=False)

    # --- 4) 身体：头胸甲（纵向的甲壳，上窄下宽）---
    head = _spline([(-0.190, -0.480), (-0.270, -0.290), (-0.300, -0.020),
                    (-0.270, 0.260), (0.0, 0.330), (0.270, 0.260),
                    (0.300, -0.020), (0.270, -0.290), (0.190, -0.480),
                    (0.0, -0.560)], samples=10)
    hm = c.poly_mask(head)
    c.paint(hm, P.LOBSTER_DARK)
    _shade(c, hm, c.ellipse_mask(-0.060, -0.120, 0.230, 0.330),
           P.LOBSTER_BASE, blur=5.0)
    _shade(c, hm, c.ellipse_mask(-0.150, -0.300, 0.130, 0.180),
           P.LOBSTER_LIGHT, blur=5.0)
    _shade(c, hm, c.ellipse_mask(0.190, 0.140, 0.150, 0.240),
           core.mix(P.LOBSTER_DARK, P.INK, 0.30), blur=5.0)
    # 头胸甲的甲片分节（横向弧线 = "分节甲壳"）
    for i in range(3):
        y = -0.300 + i * 0.180
        c.arc(0.0, y, 0.285 - abs(i) * 0.020, 0.105,
              10, 170, core.with_alpha(P.LOBSTER_SHELL, 0.95), W_STRUCT * 0.6)
    # 甲壳受光高光（蜡质反光）
    c.ellipse(-0.130, -0.330, 0.090, 0.130,
              core.with_alpha(P.LOBSTER_SPEC, 0.55), blur=4.0)

    # --- 5) 两只复眼（在头胸甲上沿，金瞳 —— 深海里的亮点）---
    for sx in (-1, 1):
        c.ellipse(sx * 0.150, -0.500, 0.078, 0.076, P.LOBSTER_EYE_DARK)
        c.ellipse(sx * 0.150, -0.500, 0.056, 0.055, P.LOBSTER_EYE)
        c.circle(sx * 0.150 - 0.018, -0.520, 0.024, P.LOBSTER_EYE_HOT)
        c.ellipse(sx * 0.150, -0.500, 0.110, 0.108,
                  core.with_alpha(P.LOBSTER_EYE, 0.26), blur=5.0)
    # 额剑（龙虾头前的尖刺）
    c.poly([(0.0, -0.560), (-0.045, -0.700), (0.0, -0.760),
            (0.045, -0.700)], P.LOBSTER_LIGHT)

    # --- 6) 腹部尾节（下段，一格一格的甲片 + 扇形尾）---
    for i in range(3):
        y = 0.330 + i * 0.150
        w = 0.300 - i * 0.048
        c.rect(-w, y, w, y + 0.130, P.LOBSTER_BASE, radius=0.055)
        c.rect(-w, y, w, y + 0.042,
               core.mix(P.LOBSTER_BASE, P.LOBSTER_LIGHT, 0.55), radius=0.040)
        c.rect(-w, y + 0.104, w, y + 0.130, P.LOBSTER_SHELL, radius=0.030)
    # 尾扇（5 片小扇形，龙虾的尾 —— 第二识别点）
    tail = _spline([(-0.330, 0.800), (-0.180, 0.850), (0.0, 0.870),
                    (0.180, 0.850), (0.330, 0.800), (0.200, 0.930),
                    (0.0, 0.960), (-0.200, 0.930)], samples=8)
    tm = c.poly_mask(tail)
    c.paint(tm, P.LOBSTER_BASE)
    _shade(c, tm, c.ellipse_mask(-0.080, 0.870, 0.180, 0.070),
           P.LOBSTER_LIGHT, blur=4.0)
    for k in (-2, -1, 0, 1, 2):
        c.line([(k * 0.070, 0.810), (k * 0.130, 0.945)],
               core.with_alpha(P.LOBSTER_SHELL, 0.85), W_FINE, cap=False)
    return c.finish(**FINISH_KW)


# ===========================================================================
# 6 golem → **寄居蟹**（中强：背着比自己还大的螺壳）
# ===========================================================================
def draw_golem():
    """寄居蟹：**巨大的螺旋壳**背在身后，前面探出红褐色的身体和两只钳足。

    换掉原来的「珊瑚巨像」：岩石人形太陆地。寄居蟹的**螺壳**是极强的
    海洋符号，而且"壳比身体大"本身就是个有趣的比例，剪影一眼就记住。

    识别策略：
      ① **大螺壳**（占画布 2/3，三条同心螺旋线把"螺"讲清楚）
      ② 壳口朝左下探出的**身体 + 一对高高竖起的眼柱**（寄居蟹的眼睛长在柄上，
         这是它和普通螃蟹最强的区分点，必须画得显眼）
      ③ 前面两只**小钳**（比壳小，和龙虾的大螯形成级别差）

    ⚠️ 第一版失败：眼柱太短、壳的螺旋线太淡，整只读成"一团紫色的东西"。
    修法：眼柱**拉到壳顶之上**（成为剪影最高点），螺旋线**加粗加深**。
    """
    c = Canvas()
    ground_shadow(c, cy=0.935, rx=0.520, ry=0.038, alpha=0.34)

    # --- 1) 螺壳（主体，右后方，占画布大半）---
    shell = _spline([(0.060, -0.660), (0.400, -0.600), (0.610, -0.340),
                     (0.640, 0.000), (0.540, 0.290), (0.310, 0.470),
                     (0.040, 0.500), (-0.090, 0.350), (-0.130, 0.070),
                     (-0.070, -0.290), (0.0, -0.530)], samples=10)
    sm = c.poly_mask(shell)
    c.paint(sm, P.HERMIT_SHELL_DARK)
    _shade(c, sm, c.ellipse_mask(0.310, -0.110, 0.340, 0.410),
           P.HERMIT_SHELL_BASE, blur=6.0)
    _shade(c, sm, c.ellipse_mask(0.230, -0.330, 0.200, 0.210),
           P.HERMIT_SHELL_LIGHT, blur=6.0)
    _shade(c, sm, c.ellipse_mask(0.490, 0.300, 0.230, 0.250),
           core.mix(P.HERMIT_SHELL_DARK, P.INK, 0.35), blur=6.0)

    # 螺层：**三条粗螺旋**（"螺"的全部识别都压在这三条线上）
    # 加粗到 W_STRUCT*1.5，并把亮侧也加粗 —— 第一版 0.9 太细，96px 下几乎看不见
    for (cx_, cy_, rx_, ry_, a0) in [(0.315, -0.090, 0.350, 0.440, 150),
                                     (0.325, -0.140, 0.220, 0.285, 140),
                                     (0.335, -0.180, 0.105, 0.145, 130)]:
        c.arc(cx_, cy_, rx_, ry_, a0, a0 + 300, P.HERMIT_SHELL_SPIRAL,
              W_STRUCT * 1.55)
        c.arc(cx_, cy_, rx_ * 0.93, ry_ * 0.93, a0, a0 + 300,
              core.with_alpha(P.HERMIT_SHELL_SPEC, 0.75), W_STRUCT * 0.7)
    # 壳顶的尖（螺塔）
    c.poly(_spline([(0.070, -0.650), (-0.020, -0.790), (0.160, -0.760),
                    (0.190, -0.650)], samples=6), P.HERMIT_SHELL_DARK)
    # 壳面的斑（紫灰壳上的浅斑，加质感）
    for (px_, py_, pr_) in [(0.460, -0.270, 0.046), (0.520, 0.100, 0.036),
                            (0.180, 0.220, 0.040), (0.140, -0.440, 0.030)]:
        c.ellipse(px_, py_, pr_, pr_ * 0.82,
                  core.with_alpha(P.HERMIT_SHELL_SPEC, 0.40), blur=2.0)

    # --- 2) 壳口（左下，暗）+ 冷光从缝里透出来 ---
    mouth = _spline([(-0.110, -0.170), (0.070, -0.370), (0.230, -0.180),
                     (0.170, 0.140), (-0.030, 0.260), (-0.150, 0.110)],
                    samples=8)
    mm = c.poly_mask(mouth)
    c.paint(mm, core.mix(P.HERMIT_SHELL_DARK, P.INK, 0.55))
    c.paint(Canvas.clip(c.ellipse_mask(0.010, -0.040, 0.130, 0.180), mm),
            core.with_alpha(P.HERMIT_GLOW, 0.28))

    # --- 3) 身体（从壳口探出，红褐 —— 与紫壳对比）---
    body = _spline([(-0.250, -0.150), (-0.060, -0.320), (0.120, -0.190),
                    (0.140, 0.090), (-0.060, 0.240), (-0.270, 0.150),
                    (-0.340, -0.020)], samples=8)
    bm = c.poly_mask(body)
    c.paint(bm, P.HERMIT_BODY_DARK)
    _shade(c, bm, c.ellipse_mask(-0.150, -0.060, 0.160, 0.170),
           P.HERMIT_BODY_BASE, blur=4.0)
    _shade(c, bm, c.ellipse_mask(-0.210, -0.150, 0.090, 0.080),
           P.HERMIT_BODY_LIGHT, blur=4.0)

    # --- 4) 一对眼柱（寄居蟹的眼睛长在柄上 —— 最强的"寄居蟹"信号）---
    # ⚠️ 眼柱要**短而粗**（像寄居蟹那样，从壳口伸出来一点点），
    # 第一版拉得太长太细，读成了蜗牛的触角。
    for sx, (ang_x, ang_y) in ((-1, (-0.30, -0.95)), (1, (0.26, -0.95))):
        bx = sx * 0.135 - 0.070
        by = -0.155
        ln = 0.135
        tx = bx + ang_x * ln
        ty = by + ang_y * ln
        # 眼柱（粗短，根部有明显关节）
        c.line([(bx, by), (tx, ty)], P.HERMIT_BODY_DARK, W_STRUCT * 2.0)
        c.line([(bx + 0.008, by - 0.008), (tx + 0.008, ty - 0.008)],
               P.HERMIT_EYE_STALK, W_STRUCT * 1.0)
        c.circle(bx, by, 0.048, P.HERMIT_BODY_DARK)
        # 眼球
        c.circle(tx, ty, 0.086, P.HERMIT_BODY_DARK)
        c.circle(tx, ty, 0.068, P.HERMIT_EYE)
        c.circle(tx - 0.020, ty - 0.022, 0.028, P.HERMIT_SHELL_SPEC)
        c.circle(tx - 0.026, ty - 0.028, 0.012, P.BONE_SPEC)

    # --- 5) 前面两只小钳 + 步足 ---
    for sx in (-1, 1):
        cx_ = sx * 0.470
        claw = _spline([(cx_ - sx * 0.130, 0.130), (cx_ + sx * 0.050, 0.080),
                        (cx_ + sx * 0.150, 0.190), (cx_ + sx * 0.030, 0.300),
                        (cx_ - sx * 0.130, 0.250)], samples=8)
        cm = c.poly_mask(claw)
        c.paint(cm, P.HERMIT_BODY_DARK)
        _shade(c, cm, c.ellipse_mask(cx_ - sx * 0.040, 0.150, 0.110, 0.080),
               P.HERMIT_BODY_LIGHT, blur=3.5)
        # 钳的开口
        c.line([(cx_ + sx * 0.150, 0.190), (cx_ + sx * 0.030, 0.240)],
               P.INK, W_STRUCT * 0.7, cap=False)
        # 步足（两节）
        for k in range(2):
            y0 = 0.400 + k * 0.130
            c.line([(sx * 0.230, y0), (sx * 0.420, y0 + 0.120),
                    (sx * 0.370, y0 + 0.270)],
                   P.HERMIT_LEG, W_STRUCT * 0.78)
            c.line([(sx * 0.232, y0 - 0.014), (sx * 0.412, y0 + 0.112)],
                   P.HERMIT_BODY_LIGHT, W_FINE * 0.8, cap=False)
    return c.finish(**FINISH_KW)




# ===========================================================================
# 7 wraith → **深海幽灵鱼**（强档：透明发光鱼，体内器官可见）
# ===========================================================================
def draw_wraith():
    """深海幽灵鱼：侧身游动的**半透明鱼**，体内发光器官透出来。

    换掉原来的「发光幽灵」：那是个披斗篷的人形 —— 陆地怪物的典型造型，
    和"深海"没关系。改成**幽灵鱼**：鱼形剪影 + 半透明的鳍 + 体内发光的
    器官，这是深海生物真正的样子（参考桶眼鱼 / 栉水母）。

    识别三件套（按被读到的顺序）：
      ① **鱼的剪影**：纺锤身 + 背鳍 + 尾鳍 + 腹鳍（必须是"鱼"）
      ② **发光器官**：体内一串冷青亮点，透过半透明的身体 —— "幽灵"
      ③ **半透明的鳍膜**：比身体更淡、边缘发亮 —— "深海"的质感

    强度定位：强档。整体极暗（融进背景），只靠**发光**显形 ——
    这正是"越强越冷越暗 + 发光点"这条强度曲线的极端表现。
    """
    c = Canvas()

    # --- 1) 极淡的冷光气场（先铺，作为"幽灵感"的底）---
    c.ellipse(0.0, 0.0, 0.560, 0.430,
              core.with_alpha(P.GHOST_GLOW, 0.10), blur=14.0)

    # --- 2) 尾鳍（左，半透明的扇形，最淡）---
    tail = _spline([(-0.560, 0.020), (-0.790, -0.280), (-0.840, -0.060),
                    (-0.740, 0.060), (-0.850, 0.290), (-0.760, 0.330),
                    (-0.560, 0.130)], samples=10)
    tm = c.poly_mask(tail)
    c.paint(tm, core.with_alpha(P.GHOST_VEIL, 0.62))
    # 尾鳍的发光鳍条
    for k in (-2, -1, 0, 1, 2):
        c.line([(-0.600, 0.070), (-0.810 + abs(k) * 0.012, 0.070 + k * 0.105)],
               core.with_alpha(P.GHOST_GLOW, 0.70), W_FINE, cap=False)
    c.line(_spline([(-0.560, 0.020), (-0.790, -0.280)], samples=8, closed=False),
           core.with_alpha(P.GHOST_GLOW, 0.85), W_FINE * 1.1, cap=False)

    # --- 3) 背鳍 + 腹鳍（半透明，边缘发光）---
    dorsal = _spline([(-0.240, -0.230), (-0.060, -0.520), (0.100, -0.500),
                      (0.230, -0.230)], samples=8)
    c.paint(c.poly_mask(dorsal), core.with_alpha(P.GHOST_VEIL, 0.55))
    c.line(_spline([(-0.240, -0.230), (-0.060, -0.520), (0.100, -0.500),
                    (0.230, -0.230)], samples=8, closed=False),
           core.with_alpha(P.GHOST_GLOW, 0.75), W_FINE * 1.1, cap=False)
    for k in range(3):
        c.line([(-0.120 + k * 0.120, -0.240), (-0.070 + k * 0.110, -0.470)],
               core.with_alpha(P.GHOST_GLOW, 0.45), W_FINE * 0.8, cap=False)

    anal = _spline([(0.020, 0.220), (0.120, 0.400), (0.230, 0.230)],
                   samples=6)
    c.paint(c.poly_mask(anal), core.with_alpha(P.GHOST_VEIL, 0.55))

    # --- 4) 身体（纺锤形，半透明 —— 中心亮、边缘暗的"玻璃感"）---
    body = _spline([(-0.560, 0.020), (-0.380, -0.190), (-0.100, -0.260),
                    (0.180, -0.250), (0.420, -0.160), (0.580, -0.020),
                    (0.560, 0.130), (0.320, 0.250), (0.020, 0.280),
                    (-0.280, 0.230), (-0.480, 0.140)], samples=12)
    bm = c.poly_mask(body)
    c.paint(bm, P.GHOST_DARK)
    # 半透明感：内部比边缘亮
    _shade(c, bm, c.ellipse_mask(-0.060, -0.010, 0.400, 0.210),
           core.with_alpha(P.GHOST_BASE, 0.72), blur=7.0)
    _shade(c, bm, c.ellipse_mask(-0.180, -0.090, 0.230, 0.110),
           core.with_alpha(P.GHOST_LIGHT, 0.55), blur=6.0)

    # --- 5) **体内的发光器官**（一串冷青亮点 —— "幽灵"的魂）---
    organs = [(-0.320, 0.020, 0.062), (-0.140, -0.030, 0.078),
              (0.040, -0.020, 0.070), (0.210, 0.010, 0.058),
              (0.360, 0.020, 0.044)]
    for (ox, oy, orr) in organs:
        c.paint(Canvas.clip(c.ellipse_mask(ox, oy, orr * 2.0, orr * 2.0), bm),
                core.with_alpha(P.GHOST_ORGAN, 0.42))
        c.paint(Canvas.clip(c.ellipse_mask(ox, oy, orr, orr), bm),
                P.GHOST_ORGAN)
        c.paint(Canvas.clip(c.ellipse_mask(ox - orr * 0.24, oy - orr * 0.24,
                                           orr * 0.44, orr * 0.44), bm),
                P.GHOST_ORGAN_HOT)

    # --- 6) 身体的发光轮廓（沿背线的冷青亮边 —— 幽灵鱼的招牌）---
    c.line(_spline([(-0.540, 0.030), (-0.360, -0.180), (-0.090, -0.248),
                    (0.180, -0.240), (0.420, -0.150), (0.560, -0.020)],
                   samples=12, closed=False),
           core.with_alpha(P.GHOST_GLOW, 0.92), W_FINE * 1.5, cap=False)
    c.line(_spline([(-0.520, 0.120), (-0.260, 0.222), (0.020, 0.270),
                    (0.320, 0.240), (0.540, 0.120)], samples=12, closed=False),
           core.with_alpha(P.GHOST_GLOW, 0.55), W_FINE, cap=False)

    # --- 7) 鳃裂（3 道，冷青细线）---
    for i in range(3):
        gx = 0.240 + i * 0.062
        c.line([(gx, -0.110), (gx - 0.028, 0.090)],
               core.with_alpha(P.GHOST_GLOW, 0.55), W_FINE * 0.8, cap=False)

    # --- 8) 眼睛（一大一小两个发光点 —— 深海鱼的特征）---
    c.ellipse(0.430, -0.090, 0.070, 0.064, P.INK)
    c.ellipse(0.430, -0.090, 0.050, 0.046, P.GHOST_EYE)
    c.circle(0.418, -0.104, 0.020, P.GHOST_GLOW_HOT)
    c.ellipse(0.430, -0.090, 0.130, 0.120,
              core.with_alpha(P.GHOST_GLOW, 0.40), blur=6.0)

    # --- 9) 周围漂浮的浮游生物光点 ---
    rng = random.Random(23)
    for _ in range(7):
        fx = rng.uniform(-0.760, 0.760)
        fy = rng.uniform(-0.560, 0.560)
        if abs(fx) < 0.560 and abs(fy) < 0.320:
            continue
        c.circle(fx, fy, rng.uniform(0.016, 0.030),
                 core.with_alpha(P.GHOST_GLOW, 0.65), blur=1.8)
    return c.finish(**FINISH_KW)
# ===========================================================================
# 8 knight → **螃蟹** ⭐（用户点名｜强档：横宽体型 + 双螯 + 八腿）
# ===========================================================================
def draw_knight():
    """螃蟹：**横向撑满整格**的橙红甲壳 + 两只张开的大螯 + 八条分节步足。

    用户点名要求的三只之一。它和龙虾靠**剪影方向**区分，这是两条独立通道：
      龙虾 = 纵向（高举双螯、身体竖着）
      螃蟹 = **横向**（宽 > 高，一整排腿向左右铺开）

    识别三件套：
      ① **横宽的梯形甲壳**（宽约为高的 1.45 倍）+ 甲壳边缘一圈小刺
      ② 两只**大螯**举在左右上方，开口朝内
      ③ **八条步足**（4 对）向下、向外伸，勾出"节肢"的放射状裙边

    强度定位：强档。体量比龙虾大一圈，颜色也从正红转橙红（更亮更凶）。
    """
    c = Canvas()
    ground_shadow(c, cy=0.940, rx=0.620, ry=0.034, alpha=0.36)

    # --- 1) 八条步足（先画，最底层，从甲壳两侧**向外大幅张开**）---
    # ⚠️ 第一版的腿太短太靠内，整只读成"一个蛋 + 几根碎腿"，彻底不像螃蟹。
    # 螃蟹的腿必须是**放射状、撑着地面**的一圈，横向要顶到画布边缘。
    for sx in (-1, 1):
        for i in range(4):
            base_x = sx * (0.330 + i * 0.062)
            base_y = 0.180 + i * 0.052
            # 膝节点：向外、向上顶（螃蟹的腿是"拱"起来的）
            knee_x = sx * (0.700 + i * 0.078)
            knee_y = base_y - 0.210 + i * 0.075
            # 足尖：落回下方
            foot_x = sx * (0.760 + i * 0.062)
            foot_y = knee_y + 0.400
            c.line([(base_x, base_y), (knee_x, knee_y), (foot_x, foot_y)],
                   P.CRAB2_LEG, W_STRUCT * 1.15)
            # 受光的上棱（勾出每节的圆管感）
            c.line([(base_x, base_y - 0.016), (knee_x, knee_y - 0.016),
                    (foot_x, foot_y - 0.016)],
                   P.CRAB2_LEG_JOINT, W_FINE, cap=False)
            # 关节球（节肢的关键：每节之间有个球）
            c.circle(knee_x, knee_y, 0.048, P.CRAB2_LEG)
            c.circle(knee_x - 0.012, knee_y - 0.014, 0.024, P.CRAB2_LEG_JOINT)
            # 腿端的小尖爪
            c.poly([(foot_x - 0.034, foot_y - 0.030),
                    (foot_x + sx * 0.050, foot_y + 0.010),
                    (foot_x + sx * 0.010, foot_y + 0.050)], P.CRAB2_DARK)

    # --- 2) 两只大螯（举在左右**上方外侧**，开口朝内 —— 螃蟹的招牌）---
    # ⚠️ 第一版螯太小、位置太低，被甲壳吃掉。螃蟹的螯必须**比甲壳还抢眼**：
    # 举到画布上半、横向顶到 ±0.95，占的视觉面积接近甲壳本身。
    for sx in (-1, 1):
        cx_ = sx * 0.700
        cy_ = -0.330
        # 螯臂（从甲壳上沿连到螯掌，粗）
        c.line([(sx * 0.300, -0.230), (cx_ - sx * 0.080, cy_ + 0.180)],
               P.CRAB2_LEG, W_STRUCT * 2.0)
        c.line([(sx * 0.300, -0.246), (cx_ - sx * 0.080, cy_ + 0.166)],
               P.CRAB2_LEG_JOINT, W_FINE * 1.2, cap=False)
        # 螯掌
        palm = _spline([(cx_ - sx * 0.170, cy_ + 0.140),
                        (cx_ - sx * 0.090, cy_ - 0.070),
                        (cx_ + sx * 0.080, cy_ - 0.110),
                        (cx_ + sx * 0.195, cy_ + 0.020),
                        (cx_ + sx * 0.110, cy_ + 0.200),
                        (cx_ - sx * 0.075, cy_ + 0.230)], samples=8)
        pm = c.poly_mask(palm)
        c.paint(pm, P.CRAB2_CLAW)
        _shade(c, pm, c.ellipse_mask(cx_ - sx * 0.030, cy_ + 0.010,
                                     0.160, 0.130), P.CRAB2_CLAW_EDGE, blur=4.5)
        _shade(c, pm, c.ellipse_mask(cx_ + sx * 0.120, cy_ + 0.150,
                                     0.110, 0.085),
               core.mix(P.CRAB2_DARK, P.INK, 0.25), blur=4.5)
        # 两瓣钳指（开口朝内 → 中间那块负形最明显）
        c.poly(_spline([(cx_ + sx * 0.150, cy_ - 0.060),
                        (cx_ + sx * 0.360, cy_ - 0.190),
                        (cx_ + sx * 0.380, cy_ - 0.070),
                        (cx_ + sx * 0.190, cy_ + 0.020)], samples=6),
               P.CRAB2_CLAW)
        c.poly(_spline([(cx_ + sx * 0.165, cy_ + 0.090),
                        (cx_ + sx * 0.370, cy_ + 0.030),
                        (cx_ + sx * 0.345, cy_ + 0.150),
                        (cx_ + sx * 0.175, cy_ + 0.175)], samples=6),
               P.CRAB2_CLAW)
        # 钳尖的亮棱（勾出钳的两瓣）
        c.line([(cx_ + sx * 0.200, cy_ - 0.120), (cx_ + sx * 0.365, cy_ - 0.180)],
               P.CRAB2_SPEC, W_FINE * 1.3, cap=False)
        c.line([(cx_ + sx * 0.210, cy_ + 0.115), (cx_ + sx * 0.355, cy_ + 0.070)],
               P.CRAB2_CLAW_EDGE, W_FINE, cap=False)

    # --- 3) 甲壳（横宽的梯形 —— 宽 > 高，最强的"螃蟹"剪影）---
    # 甲壳缩到 ±0.560、上沿压到 -0.200：给上面的两只大螯让出空间。
    # 螃蟹的视觉重心在**螯**上，甲壳是"底盘"。
    shell = _spline([(-0.560, 0.030), (-0.500, -0.130), (-0.280, -0.220),
                     (0.0, -0.245), (0.280, -0.220), (0.500, -0.130),
                     (0.560, 0.030), (0.390, 0.250), (0.0, 0.320),
                     (-0.390, 0.250)], samples=10)
    sm = c.poly_mask(shell)
    c.paint(sm, P.CRAB2_DARK)
    _shade(c, sm, c.ellipse_mask(-0.080, -0.150, 0.420, 0.230),
           P.CRAB2_BASE, blur=6.0)
    _shade(c, sm, c.ellipse_mask(-0.230, -0.280, 0.210, 0.130),
           P.CRAB2_LIGHT, blur=6.0)
    _shade(c, sm, c.ellipse_mask(0.330, 0.140, 0.280, 0.200),
           core.mix(P.CRAB2_DARK, P.INK, 0.32), blur=6.0)

    # 甲壳分区（螃蟹的甲是几块拼的：中间一道横沟 + 两侧鳃区）
    c.arc(0.0, 0.100, 0.420, 0.150, 200, 340,
          core.with_alpha(P.CRAB2_SEAM, 0.85), W_STRUCT * 0.8)
    for sx in (-1, 1):
        c.arc(sx * 0.350, 0.060, 0.150, 0.190, 250 if sx < 0 else 290,
              470 if sx < 0 else 430, core.with_alpha(P.CRAB2_SEAM, 0.75),
              W_STRUCT * 0.65)
    # 甲面高光（湿壳反光）
    c.ellipse(-0.170, -0.150, 0.210, 0.062,
              core.with_alpha(P.CRAB2_SPEC, 0.55), blur=5.0)
    c.ellipse(0.120, -0.100, 0.090, 0.034,
              core.with_alpha(P.CRAB2_SPEC, 0.40), blur=3.0)

    # --- 4) 甲壳边缘的小刺（螃蟹壳缘的锯齿 —— 加凶）---
    for sx in (-1, 1):
        for i in range(4):
            t = i / 3.0
            bx = sx * (0.560 - t * 0.480)
            by = 0.030 - t * 0.140
            c.poly([(bx, by - 0.032), (bx + sx * 0.090, by - 0.004),
                    (bx, by + 0.028)], P.CRAB2_SPIKE)

    # --- 5) 一对眼睛（长在眼柱上，从甲壳前缘探出）---
    for sx in (-1, 1):
        ex, ey = sx * 0.170, -0.300
        c.line([(sx * 0.145, -0.215), (ex, ey)], P.CRAB2_LEG,
               W_STRUCT * 0.75, cap=False)
        c.circle(ex, ey, 0.076, P.CRAB2_DARK)
        c.circle(ex, ey, 0.056, P.CRAB2_EYE)
        c.circle(ex - 0.015, ey - 0.017, 0.024, P.CRAB2_EYE_HOT)

    # --- 6) 腹甲（下缘浅色的一片 —— 勾出"横宽"结构）---
    belly = _spline([(-0.290, 0.230), (0.0, 0.300), (0.290, 0.230),
                     (0.245, 0.320), (0.0, 0.375), (-0.245, 0.320)],
                    samples=8)
    c.poly(belly, P.CRAB2_BELLY)
    return c.finish(**FINISH_KW)


# ===========================================================================
# 9 dragon → **鲨鱼** ⭐（用户点名｜很强：灰蓝流线型 + 高耸背鳍 + 露齿）
# ===========================================================================
def draw_dragon():
    """鲨鱼：侧身朝右的**流线型剪影**，高耸背鳍劈开上半格，巨口露齿。

    用户点名的三只里最强的一只（仅次于塔主）。压迫感全部来自"剪影"：
      ① **高耸的三角形背鳍** —— 鲨鱼/危险的第一符号，必须够大够尖
      ② **流线型的纺锤身**（左粗右尖）+ 新月形尾鳍 —— 一眼是"鱼"不是"怪兽"
      ③ **巨口 + 两排白牙** + 冷青眼的红光 —— 唯一需要"凶"的地方
      ④ 五道**鳃裂** —— 鲨鱼的解剖细节，96px 下刚好画得下

    配色：灰蓝背 + 白腹（经典的鲨鱼配色），越强的怪物越冷，但**白腹**
    保证它在深色场景里仍然读得出来（纯深色会糊成一团）。
    """
    c = Canvas()

    # --- 1) 尾鳍（左，新月形 —— 鲨鱼尾的经典形状）---
    tail = _spline([(-0.620, 0.020), (-0.840, -0.300), (-0.900, -0.150),
                    (-0.790, 0.040), (-0.905, 0.240), (-0.830, 0.330),
                    (-0.620, 0.120)], samples=10)
    tm = c.poly_mask(tail)
    c.paint(tm, P.SHARK2_DARK)
    _shade(c, tm, c.ellipse_mask(-0.760, 0.020, 0.140, 0.150),
           P.SHARK2_BASE, blur=4.0)

    # --- 2) 背鳍（高耸三角，全图最尖的一笔 —— 招牌）---
    dorsal = _spline([(-0.150, -0.290), (0.020, -0.880), (0.230, -0.330),
                      (0.150, -0.180), (-0.060, -0.170)], samples=8)
    dm = c.poly_mask(dorsal)
    c.paint(dm, P.SHARK2_DARK)
    _shade(c, dm, c.ellipse_mask(-0.010, -0.480, 0.090, 0.230),
           P.SHARK2_BASE, blur=4.5)
    _shade(c, dm, c.ellipse_mask(-0.030, -0.620, 0.055, 0.130),
           P.SHARK2_LIGHT, blur=4.0)
    # 背鳍后缘的凹口（鲨鱼鳍的弧度）
    c.line([(0.020, -0.860), (0.215, -0.340)],
           core.with_alpha(P.SHARK2_SPEC, 0.55), W_FINE * 1.1, cap=False)

    # --- 3) 胸鳍（下方，向后掠）---
    pec = _spline([(0.180, 0.150), (0.330, 0.400), (0.170, 0.360),
                   (0.010, 0.230)], samples=8)
    pm2 = c.poly_mask(pec)
    c.paint(pm2, P.SHARK2_DARK)
    _shade(c, pm2, c.ellipse_mask(0.170, 0.230, 0.110, 0.090),
           P.SHARK2_BASE, blur=3.5)

    # --- 4) 身体（纺锤形：左粗右尖，头部朝右）---
    body = _spline([(-0.660, 0.020), (-0.480, -0.220), (-0.180, -0.310),
                    (0.180, -0.300), (0.480, -0.200), (0.720, -0.060),
                    (0.790, 0.030), (0.700, 0.150), (0.400, 0.290),
                    (0.040, 0.330), (-0.320, 0.280), (-0.580, 0.180)],
                   samples=12)
    bm = c.poly_mask(body)
    c.paint(bm, P.SHARK2_DARK)
    # 背部（上半）本体色 + 受光
    _shade(c, bm, c.ellipse_mask(-0.020, -0.140, 0.560, 0.190),
           P.SHARK2_BASE, blur=6.0)
    _shade(c, bm, c.ellipse_mask(-0.140, -0.230, 0.360, 0.100),
           P.SHARK2_LIGHT, blur=7.0)
    _shade(c, bm, c.ellipse_mask(-0.320, -0.250, 0.180, 0.060),
           P.SHARK2_SPEC, blur=5.0)
    # 白腹（下半）—— 鲨鱼最经典的分色
    belly = _spline([(-0.560, 0.150), (-0.240, 0.290), (0.140, 0.320),
                     (0.480, 0.240), (0.690, 0.140), (0.520, 0.300),
                     (0.100, 0.380), (-0.300, 0.320)], samples=10)
    c.paint(Canvas.clip(c.poly_mask(belly), bm), P.SHARK2_BELLY)
    c.line(_spline([(-0.590, 0.150), (-0.240, 0.282), (0.150, 0.312),
                    (0.480, 0.232), (0.700, 0.132)], samples=10, closed=False),
           P.SHARK2_BELLY_SHADE, W_FINE * 1.1, cap=False)

    # --- 5) 五道鳃裂（鲨鱼解剖细节，96px 刚好画得下）---
    for i in range(5):
        gx = 0.180 + i * 0.078
        c.line([(gx, -0.130 + i * 0.012), (gx - 0.030, 0.090 + i * 0.012)],
               core.with_alpha(P.SHARK2_GILL, 0.92), W_FINE * 1.3, cap=False)

    # --- 6) 巨口（横向大嘴，向右下方张开）+ 两排白牙 ---
    maw = _spline([(0.360, 0.070), (0.760, 0.060), (0.740, 0.190),
                   (0.480, 0.230), (0.350, 0.180)], samples=8)
    c.poly(maw, P.INK)
    c.poly(_spline([(0.390, 0.098), (0.735, 0.088), (0.700, 0.140),
                    (0.420, 0.150)], samples=6), P.SHARK2_GUM)
    # 上排牙（长、尖、参差）
    for i in range(6):
        x = 0.390 + i * 0.062
        h = 0.070 + (0.020 if i % 2 else 0.0)
        c.poly([(x, 0.100), (x + 0.048, 0.100), (x + 0.024, 0.100 + h)],
               P.SHARK2_TOOTH)
    # 下排牙（较短，朝上）
    for i in range(5):
        x = 0.410 + i * 0.058
        c.poly([(x, 0.196), (x + 0.044, 0.196), (x + 0.022, 0.196 - 0.052)],
               P.SHARK2_TOOTH)

    # --- 7) 眼睛（小、冷、带一点红光 —— 鲨鱼的"死眼"）---
    c.ellipse(0.620, -0.140, 0.070, 0.062, P.INK)
    c.ellipse(0.620, -0.140, 0.046, 0.040, P.SHARK2_EYE)
    c.circle(0.608, -0.154, 0.020, P.SHARK2_EYE_HOT)
    c.ellipse(0.620, -0.140, 0.105, 0.095,
              core.with_alpha(P.SHARK2_EYE_HOT, 0.28), blur=5.0)
    # 吻端的鼻孔（细节）
    c.ellipse(0.740, -0.010, 0.030, 0.024,
              core.with_alpha(P.SHARK2_DARK, 0.85))
    return c.finish(**FINISH_KW)




# ===========================================================================
# 10 boss → 巨型深海鮟鱇（最暗最冷 + 巨口利齿 + 灯笼暖光）
# ===========================================================================
def draw_boss():
    """鮟鱇：全画布最大、最暗。

    压迫感由三处亮度锚点承担（否则深色场景里会糊成一团黑影）：
        ① 头前的**灯笼** —— 全场唯一暖光源，也是"鮟鱇"的身份标志
        ② 巨口里的**白牙** —— 最强识别点
        ③ 一对**血红眼** —— 危险信号
    """
    c = Canvas()

    # --- 1) 胸鳍（身后左右展开的大鳍，撑满画布）---
    for sx in (-1, 1):
        fin = [(sx * 0.300, -0.180), (sx * 0.640, -0.640),
               (sx * 0.828, -0.460), (sx * 0.810, -0.040),
               (sx * 0.740, -0.180), (sx * 0.700, 0.220),
               (sx * 0.500, 0.020), (sx * 0.400, 0.240)]
        _membrane(c, fin, P.ANGLER_DARK, P.ANGLER_LIGHT,
                  ribs=[((sx * 0.330, -0.160), (sx * 0.822, -0.448)),
                        ((sx * 0.330, -0.140), (sx * 0.806, -0.050)),
                        ((sx * 0.330, -0.120), (sx * 0.688, 0.208))],
                  rib_color=P.ANGLER_SPEC)

    ground_shadow(c, cy=0.962, rx=0.500, ry=0.045, alpha=0.40)

    # --- 2) 身体（鮟鱇的身体就是头）---
    bp = c.poly_mask(_spline([(-0.620, 0.470), (-0.698, 0.060),
                              (-0.638, -0.320), (-0.418, -0.505),
                              (0.300, -0.505), (0.598, -0.320),
                              (0.678, 0.040), (0.618, 0.470)], samples=8))
    c.paint(bp, P.ANGLER_DARK)
    _shade(c, bp, c.ellipse_mask(-0.130, -0.100, 0.480, 0.420),
           P.ANGLER_BASE, blur=5.5)
    _shade(c, bp, c.ellipse_mask(-0.380, -0.300, 0.220, 0.220),
           P.ANGLER_LIGHT, blur=6.0)

    # 背脊骨质突起（鮟鱇的瘤突）
    for i in range(4):
        x = -0.398 + i * 0.228
        c.poly([(x - 0.068, -0.470), (x, -0.580), (x + 0.068, -0.470)],
               P.ANGLER_LIGHT)
        c.poly([(x - 0.038, -0.470), (x, -0.556), (x + 0.034, -0.470)],
               P.ANGLER_SPEC)
    # 体侧皱褶
    for i in range(3):
        y = -0.175 + i * 0.198
        c.arc(-0.040, y, 0.478, 0.128, 15, 165,
              core.with_alpha(core.mix(P.ANGLER_BASE, P.INK, 0.50), 0.85), 1.1)

    # --- 3) 巨口（横贯整个下脸，张开成梯形 —— 全图最强识别点）---
    maw = [(-0.558, 0.020), (0.558, -0.020), (0.468, 0.478), (-0.468, 0.498)]
    c.poly(_spline(maw, samples=5), P.INK)
    c.poly(_spline([(-0.518, 0.040), (0.518, 0.000), (0.438, 0.438),
                    (-0.438, 0.458)], samples=5), P.ANGLER_JAW)
    # 口腔深处 + 灯笼反光（让"深"读得出来）
    c.ellipse(0.0, 0.288, 0.328, 0.138,
              core.mix(P.ANGLER_DARK, P.INK, 0.60))
    c.ellipse(0.0, 0.228, 0.268, 0.098,
              core.with_alpha(P.ANGLER_LURE_BASE, 0.16), blur=6.0)
    # 上排牙（长、白、密 —— 参差才凶）
    for i in range(7):
        x = -0.428 + i * 0.143
        h = 0.148 + (0.045 if i % 2 else 0.0)
        c.poly([(x, 0.042), (x + 0.110, 0.042), (x + 0.055, 0.042 + h)],
               P.ANGLER_TOOTH)
        c.poly([(x + 0.012, 0.048), (x + 0.070, 0.048),
                (x + 0.052, 0.042 + h * 0.78)], P.BONE_SPEC)
    # 下排牙（较短，向内倾）
    teeth_row(c, -0.372, 0.372, 0.428, 0.112, 6, P.ANGLER_TOOTH, up=True)
    # 下颌肉膜（让嘴有厚度）
    c.poly([(-0.468, 0.468), (0.468, 0.452), (0.398, 0.558),
            (-0.398, 0.568)], P.ANGLER_BASE)

    # --- 4) 一对血红眼（高、分得开 —— 鮟鱇的眼长在头顶）---
    for sx in (-1, 1):
        c.ellipse(sx * 0.288, -0.378, 0.138, 0.118, P.INK)
        c.ellipse(sx * 0.288, -0.378, 0.100, 0.088, P.ANGLER_EYE)
        c.ellipse(sx * 0.288, -0.378, 0.048, 0.062, P.INK)
        c.circle(sx * 0.288 - 0.036, -0.402, 0.028, P.ANGLER_EYE_HOT)
        c.ellipse(sx * 0.288, -0.378, 0.192, 0.166,
                  core.with_alpha(P.ANGLER_EYE, 0.26), blur=7.0)
        # 眼上骨的怒眉
        c.line([(sx * 0.128, -0.468), (sx * 0.438, -0.498),
                (sx * 0.518, -0.398)],
               core.with_alpha(core.mix(P.ANGLER_BASE, P.INK, 0.60), 0.95),
               1.9)

    # --- 5) 灯笼（诱捕器：长柄 + 发光球 —— 全场唯一暖光）---
    c.line(_spline([(-0.030, -0.530), (0.120, -0.700), (0.300, -0.760)],
                   samples=6, closed=False), P.ANGLER_LURE_STALK, 1.9)
    c.line(_spline([(0.010, -0.548), (0.130, -0.688), (0.292, -0.750)],
                   samples=6, closed=False), P.ANGLER_SPEC, 0.8, cap=False)
    # 灯球（暗底 → 金核 → 高光 + 最大的一圈光晕）
    c.circle(0.370, -0.772, 0.130, P.ANGLER_LURE_DARK)
    c.circle(0.370, -0.772, 0.104, P.ANGLER_LURE_BASE)
    c.circle(0.356, -0.790, 0.066, P.ANGLER_LURE_SPEC)
    c.circle(0.370, -0.772, 0.245, core.with_alpha(P.ANGLER_LURE_GLOW, 0.26),
             blur=9.0)
    c.circle(0.370, -0.772, 0.160, core.with_alpha(P.ANGLER_LURE_GLOW, 0.30),
             blur=6.0)
    # 灯球周围的光点（水下浮游生物被光吸引）
    for (gx, gy, gr) in [(0.560, -0.842, 0.024), (0.640, -0.700, 0.018),
                         (0.520, -0.638, 0.015), (0.220, -0.860, 0.016)]:
        c.circle(gx, gy, gr, core.with_alpha(P.ANGLER_LURE_SPEC, 0.75),
                 blur=1.2)

    # --- 6) 两只大胸鳍（收在画布内，增加体量感）---
    for sx in (-1, 1):
        c.poly(_spline([(sx * 0.558, 0.178), (sx * 0.858, 0.118),
                        (sx * 0.858, 0.388), (sx * 0.658, 0.448)],
                       samples=5), P.ANGLER_DARK)
        c.poly(_spline([(sx * 0.572, 0.192), (sx * 0.838, 0.138),
                        (sx * 0.832, 0.368), (sx * 0.648, 0.424)],
                       samples=5), P.ANGLER_BASE)
        c.line([(sx * 0.588, 0.198), (sx * 0.848, 0.148),
                (sx * 0.842, 0.358)], P.ANGLER_SPEC, 1.0)
        for k in range(2):
            c.line([(sx * (0.648 + k * 0.078), 0.208),
                    (sx * (0.678 + k * 0.078), 0.428)], P.ANGLER_LIGHT, 0.9)
    return c.finish(**FINISH_KW)


# ---------------------------------------------------------------------------
def build_all():
    return {
        "slime": draw_slime(),
        "bat": draw_bat(),
        "skeleton": draw_skeleton(),
        "zombie": draw_zombie(),
        "orc": draw_orc(),
        "golem": draw_golem(),
        "wraith": draw_wraith(),
        "knight": draw_knight(),
        "dragon": draw_dragon(),
        "boss": draw_boss(),
    }

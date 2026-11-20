# -*- coding: utf-8 -*-
"""Q 版「交叉双剑」攻击光标 —— 参考图生成器（Pillow 纯程序化）。

产物只有一张：``docs/cursor_swords_q.png``
  ┌──────┬──────────────┬────────┬──────────────────────────┐
  │ 96px │ 3x 放大       │ 192px  │ 4 个动画相位（剪刀开合）    │
  └──────┴──────────────┴────────┴──────────────────────────┘

为什么是「参考图」而不是贴图：
  最终光标由 Godot 的 ``_draw()`` 用多边形实时画（scripts/ui/attack_cursor.gd），
  要做动画就必须能逐帧换参数 —— 所以这里交付的是**几何参数 + 配色**，
  外加一张能对照着抄的图。

Q 版设计要点（与写实版的差别）：
  * 刃身短而胖（刃长 : 刃宽 ≈ 3.4 : 1，写实版约 6 : 1），剑尖用圆弧收口，无尖刺
  * 护手是一根圆头短棒、配重球是个大圆球（直径 ≈ 刃宽的 1.2 倍，像糖果）
  * 描边不是逐部件描，而是**整把剑的剪影整体膨胀**一圈（96 空间 2.8px），
    所以护手两端是干净的圆头，不会出现尖角毛刺
  * 高光用大色块：刃身一条宽亮带 + 剑尖一个小白点
  * 交叉点一颗四角星芒

坐标系：**96 空间，原点 = 画布正中心**，+y 朝下（屏幕坐标）。
几何量沿剑轴 s 表示，s = 0 在配重球圆心，s 增大指向剑尖。

画法：先在 4x 画布上用遮罩合成，最后 LANCZOS 降采样。

    py -u tools/art/make_cursor_swords.py
"""

import math
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

PROJ = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(PROJ, "docs", "cursor_swords_q.png")

SS = 4                       # 超采样倍数
TARGET_CONTENT = 78.0        # 内容跨度目标（96 空间 px），留 9px 边距给动画
MIN_MARGIN = 4.0             # 安全边距下限

# ================================================================ 配色
COL = {
    "outline":    "#14232c",   # 描边（深蓝黑，不是纯黑）
    "blade":      "#8dbcdd",   # 刃身固有色（中调冷钢；必须与白色高光拉开明度差）
    "blade_hi":   "#ffffff",   # 刃身高光（上侧宽亮带 + 剑尖白点）
    "blade_dim":  "#5588b0",   # 刃身暗部（下侧，最宽的一条冷蓝）
    "guard":      "#ffd166",   # 护手亮面（暖金，与冷刃对比）
    "guard_dim":  "#df9420",   # 护手暗面（下缘）
    "grip":       "#a8613a",   # 握柄（暖棕皮革）
    "grip_dim":   "#6d3519",   # 握柄暗面（下缘）
    "pommel":     "#ffe08a",   # 配重球亮面
    "pommel_dim": "#d89a2e",   # 配重球暗面（右下月牙）
    "spark":      "#fff3b0",   # 交叉点星芒
}

# ================================================================ 几何参数（基础单位）
# 比例是 Q 版的关键。三条互相拉扯的约束：
#   1) 刃身要占全长的 ~2/3，否则整把剑被柄+配重球带成「交叉的棍棒」
#   2) 刃身必须**明显收窄**（根部宽 → 剑尖窄），否则两端一样粗，读成两根棒子
#   3) 护手/握柄/配重球都要**小**：它们在画面下中部左右各一，一大就糊成橙团
R_POMMEL = 6.5          # 配重球半径（直径 = 刃宽的 1.25 倍，像颗大糖果）
S_GRIP = (6.2, 12.0)    # 握柄胶囊两端圆心（沿轴）—— 起点必须在配重球外面
HW_GRIP = 2.6           # 握柄半宽
S_GUARD = 13.6          # 护手中心（沿轴）
GUARD_HL = 6.6          # 护手半长（垂直于轴；总长 13.2 ≈ 刃宽的 1.3 倍）
GUARD_HT = 2.2          # 护手半厚（沿轴）

S_BLADE = 15.0          # 刃身根部
# (沿轴位置, 半宽)：根部收腰 → 中段最宽 → 向剑尖明显收窄
# Q 版要「短而胖」：刃长 : 刃宽 ≈ 3.4 : 1（写实版约 6 : 1）
BLADE_PROF = [(15.0, 3.7), (18.0, 5.2), (28.0, 5.1),
              (37.0, 4.2), (44.0, 3.0), (48.0, 2.1)]
R_TIPCAP = 2.1          # 刃尖圆帽半径（圆弧收口，不要尖刺）
S_TIPCAP = 48.0         # 圆帽圆心

AXIS_TILT = 48.0        # 剑轴与竖直线的夹角（度）

# 刃身三段明暗的色带位置（半宽比例 f，1.0 = 刃缘，-1.0 = 另一侧刃缘）
# 亮带不贴到刃缘，留 ~20% 中调蓝，避免刃口被高光吃掉后像白边。
BAND_HI = (0.42, 0.86)
BAND_DIM = (-1.02, -0.34)
OUTLINE_W = 2.8         # 描边宽度（96 空间像素，径向膨胀量）

S_TIP = S_TIPCAP + R_TIPCAP
TOTAL_LEN = R_POMMEL + S_TIP
BLADE_MAX_HW = max(h for _, h in BLADE_PROF)

# 交叉点取「整把剑的中点」：柄尾一侧与剑尖一侧伸出量相等，X 才对称。
S_CROSS = (S_TIP - R_POMMEL) / 2.0

# ================================================================ 基础工具

def _hw_at(s):
    prof = BLADE_PROF
    if s <= prof[0][0]:
        return prof[0][1]
    if s >= prof[-1][0]:
        return prof[-1][1]
    for i in range(len(prof) - 1):
        s0, h0 = prof[i]
        s1, h1 = prof[i + 1]
        if s0 <= s <= s1:
            return h0 + (h1 - h0) * (s - s0) / (s1 - s0)
    return prof[-1][1]


def _rot(v, deg):
    a = math.radians(deg)
    ca, sa = math.cos(a), math.sin(a)
    return (v[0] * ca - v[1] * sa, v[0] * sa + v[1] * ca)


def _capsule(a, b, hw, n=14):
    """线段 a-b 展成圆头胶囊多边形（两端各半圆）。

    ⚠ 两端半圆必须**朝外**扫（b 端经过 +u、a 端经过 -u）。若按 +π 递增扫描，
    两个半圆会朝内侧绕，得到自交的蝴蝶结多边形 —— 护手/握柄两端就成了尖角。
    """
    dx, dy = b[0] - a[0], b[1] - a[1]
    L = math.hypot(dx, dy)
    if L < 1e-9:
        return None
    ux, uy = dx / L, dy / L
    px, py = -uy, ux
    pts = []
    a0 = math.atan2(py, px)          # 先画 b 端（从 +p 侧绕到 -p 侧，经过 +u）
    for i in range(n + 1):
        ang = a0 - math.pi * i / n
        pts.append((b[0] + math.cos(ang) * hw, b[1] + math.sin(ang) * hw))
    for i in range(n + 1):           # 再画 a 端（从 -p 侧绕到 +p 侧，经过 -u）
        ang = a0 - math.pi - math.pi * i / n
        pts.append((a[0] + math.cos(ang) * hw, a[1] + math.sin(ang) * hw))
    return pts


def _hex(c):
    c = c.lstrip("#")
    return (int(c[0:2], 16), int(c[2:4], 16), int(c[4:6], 16))


def _mask(size):
    return Image.new("L", size, 0)


def _poly_mask(size, pts):
    m = _mask(size)
    if pts and len(pts) >= 3:
        ImageDraw.Draw(m).polygon([(x, y) for x, y in pts], fill=255)
    return m


def _circle_mask(size, cx, cy, r):
    m = _mask(size)
    if r > 0:
        ImageDraw.Draw(m).ellipse([cx - r, cy - r, cx + r, cy + r], fill=255)
    return m


def _union(*masks):
    out = masks[0]
    for m in masks[1:]:
        out = ImageChops.lighter(out, m)
    return out


def _paint(img, mask, color):
    r, g, b = _hex(color)
    layer = Image.new("RGBA", img.size, (r, g, b, 0))
    layer.putalpha(mask)
    img.alpha_composite(layer)


def _dilate(mask, r):
    """灰度模糊 + 阈值 ≈ 圆形膨胀，把遮罩向外扩 r 像素。"""
    if r <= 0.5:
        return mask
    sigma = r * 1.03
    return mask.filter(ImageFilter.GaussianBlur(sigma)).point(
        lambda v: 255 if v >= 42 else 0)


# ================================================================ 剑的几何

def _blade_pts(PT):
    """刃身轮廓（沿轴两侧 + 圆弧剑尖）。"""
    n = 14
    ss = [S_BLADE + (S_TIPCAP - S_BLADE) * i / n for i in range(n + 1)]
    side_a = [PT(s, -_hw_at(s)) for s in ss]
    side_b = [PT(s, +_hw_at(s)) for s in ss]
    return side_a + list(reversed(side_b))


def _tipcap_pts(PT, d):
    """剑尖圆帽（半圆，从 -perp 侧绕到 +perp 侧）。"""
    tc = PT(S_TIPCAP, 0.0)
    ang = math.degrees(math.atan2(d[1], d[0]))
    pts = []
    for i in range(13):
        a = math.radians(ang - 90.0 + 180.0 * i / 12.0)
        pts.append((tc[0] + math.cos(a) * R_TIPCAP,
                    tc[1] + math.sin(a) * R_TIPCAP))
    return pts


def _band_pts(PT, up, f0, f1, s0=None, s1=None, n=12):
    """刃身上一条纵向色带。f 是半宽的比例（+1 = 屏幕上方刃缘，-1 = 下方）。"""
    if s0 is None:
        s0 = S_BLADE + 0.9
    if s1 is None:
        s1 = S_TIPCAP - 0.6
    ss = [s0 + (s1 - s0) * i / n for i in range(n + 1)]
    a = [PT(s, up * _hw_at(s) * f0) for s in ss]
    b = [PT(s, up * _hw_at(s) * f1) for s in ss]
    return a + list(reversed(b))


def _draw_sword(size, C, kk, d):
    """画一把剑，返回 (剪影遮罩, 已上色的 RGBA 层)。

    C 是**画布像素**坐标的中心；kk 是 1 基础单位对应的画布像素数。
    只有沿轴/法向的偏移才乘 kk，中心点不能乘（否则整把剑被甩到画布外）。
    """
    p = (-d[1], d[0])
    up = -1.0 if p[1] > 0 else 1.0        # 让 up*hw 落在「屏幕上方」
    dn = 1.0 if d[1] > 0 else -1.0        # 沿轴指向「屏幕下方」的符号

    def PT(s, u=0.0):
        return (C[0] + (d[0] * (s - S_CROSS) + p[0] * u) * kk,
                C[1] + (d[1] * (s - S_CROSS) + p[1] * u) * kk)

    pom = PT(0.0)
    r_pom = R_POMMEL * kk
    m_grip = _poly_mask(size, _capsule(PT(S_GRIP[0]), PT(S_GRIP[1]), HW_GRIP * kk))
    gc = PT(S_GUARD)
    ga = (gc[0] - p[0] * GUARD_HL * kk, gc[1] - p[1] * GUARD_HL * kk)
    gb = (gc[0] + p[0] * GUARD_HL * kk, gc[1] + p[1] * GUARD_HL * kk)
    m_guard = _poly_mask(size, _capsule(ga, gb, GUARD_HT * kk))
    m_blade = _union(_poly_mask(size, _blade_pts(PT)),
                     _poly_mask(size, _tipcap_pts(PT, d)))
    m_pom = _circle_mask(size, pom[0], pom[1], r_pom)

    sil = _union(m_blade, m_grip, m_guard, m_pom)
    layer = Image.new("RGBA", size, (0, 0, 0, 0))

    # ---- 刃身：三段明暗（下暗 / 中调 / 上亮），亮带收窄且不居中 ----
    # 金属受光在朝向光源那一侧；居中宽白带会把整根刃身洗成一片发虚的白。
    # 上界刻意不贴到刃缘（留出约 20% 半宽的中调蓝），否则刃口被高光吃到，
    # 剪影边缘会显得发白、像有白边。
    _paint(layer, m_blade, COL["blade"])
    _paint(layer, ImageChops.multiply(
        _poly_mask(size, _band_pts(PT, up, BAND_HI[0], BAND_HI[1])), m_blade), COL["blade_hi"])
    _paint(layer, ImageChops.multiply(
        _poly_mask(size, _band_pts(PT, up, BAND_DIM[0], BAND_DIM[1])), m_blade), COL["blade_dim"])
    # 剑尖小白点（大色块，不做细碎高光）
    td = PT(S_TIPCAP - 1.2, up * 1.3)
    _paint(layer, ImageChops.multiply(
        _circle_mask(size, td[0], td[1], 1.9 * kk), m_blade), COL["blade_hi"])

    # ---- 握柄 ----
    _paint(layer, m_grip, COL["grip"])
    gd = _capsule(PT(S_GRIP[0] + 1.0, -up * HW_GRIP * 0.56),
                  PT(S_GRIP[1] - 1.0, -up * HW_GRIP * 0.56), HW_GRIP * 0.56 * kk)
    _paint(layer, ImageChops.multiply(_poly_mask(size, gd), m_grip), COL["grip_dim"])

    # ---- 护手（压在刃根上，像剑从护手里长出来）----
    _paint(layer, m_guard, COL["guard"])
    off = (d[0] * dn * GUARD_HT * 0.60 * kk, d[1] * dn * GUARD_HT * 0.60 * kk)
    gd2 = _capsule((ga[0] + off[0], ga[1] + off[1]),
                   (gb[0] + off[0], gb[1] + off[1]), GUARD_HT * 0.52 * kk)
    _paint(layer, ImageChops.multiply(_poly_mask(size, gd2), m_guard), COL["guard_dim"])
    # 护手中央小圆钉
    _paint(layer, _circle_mask(size, gc[0], gc[1], 2.0 * kk), COL["guard_dim"])
    hs = PT(S_GUARD - 0.6, up * 0.9)
    _paint(layer, _circle_mask(size, hs[0], hs[1], 0.95 * kk), COL["blade_hi"])

    # ---- 配重球（暗底 + 偏移亮面 + 白点）----
    _paint(layer, m_pom, COL["pommel_dim"])
    _paint(layer, _circle_mask(size, pom[0] - r_pom * 0.16,
                               pom[1] - r_pom * 0.20, r_pom * 0.86), COL["pommel"])
    _paint(layer, _circle_mask(size, pom[0] - r_pom * 0.40,
                               pom[1] - r_pom * 0.44, r_pom * 0.30), COL["blade_hi"])

    return sil, layer


def _star_pts(cx, cy, r_out, r_in):
    pts = []
    for i in range(8):
        ang = -math.pi / 2 + math.pi * i / 4
        r = r_out if i % 2 == 0 else r_in
        pts.append((cx + math.cos(ang) * r, cy + math.sin(ang) * r))
    return pts


# ================================================================ 渲染

def render(size=96, phase_deg=0.0, scale=None):
    """size = 输出边长；phase_deg = 动画相位（A 转 +θ，B 转 -θ）。"""
    if scale is None:
        scale = solve_scale(size)
    big = int(size * SS)
    k = float(size) / 96.0 * SS
    kk = k * scale
    C = (big / 2.0, big / 2.0)          # 画布像素坐标（4x 画布中心）
    beta = math.radians(AXIS_TILT)
    dirs = ((-math.sin(beta), -math.cos(beta)),
            (math.sin(beta), -math.cos(beta)))

    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    r_out = OUTLINE_W * k

    for d0, ang in zip(dirs, (phase_deg, -phase_deg)):
        sil, layer = _draw_sword((big, big), C, kk, _rot(d0, ang))
        _paint(img, _dilate(sil, r_out), COL["outline"])
        img.alpha_composite(layer)

    # 交叉点四角星芒（最后画，压在两把剑之上）
    cx, cy = C
    r1, r2 = 7.4 * k, 2.0 * k
    star = _poly_mask((big, big), _star_pts(cx, cy, r1, r2))
    _paint(img, _dilate(star, r_out * 0.52), COL["outline"])
    _paint(img, star, COL["spark"])
    _paint(img, _circle_mask((big, big), cx, cy, 1.9 * k), "#ffffff")

    return img.resize((size, size), Image.LANCZOS)


_SCALE_CACHE = {}


def solve_scale(size):
    """二分求解全局缩放，使 phase=0 时内容跨度 ≈ TARGET_CONTENT（按 size 等比）。"""
    if size in _SCALE_CACHE:
        return _SCALE_CACHE[size]
    target = TARGET_CONTENT * size / 96.0
    lo, hi = 0.30, 2.60
    for _ in range(20):
        mid = (lo + hi) / 2.0
        bb = render(size, 0.0, scale=mid).getbbox()
        span = max(bb[2] - bb[0], bb[3] - bb[1]) if bb else 0
        if span < target:
            lo = mid
        else:
            hi = mid
    v = (lo + hi) / 2.0
    _SCALE_CACHE[size] = v
    return v


# ================================================================ 对照图

def _font(size):
    for path in ("C:/Windows/Fonts/msyhbd.ttc",
                 "C:/Windows/Fonts/msyh.ttc",
                 "C:/Windows/Fonts/simhei.ttf"):
        try:
            return ImageFont.truetype(path, size)
        except OSError:
            continue
    return ImageFont.load_default()


def _checker(dr, x0, y0, w, h, sq=24):
    c1, c2 = (38, 50, 58), (28, 38, 46)
    for j in range(0, h, sq):
        for i in range(0, w, sq):
            dr.rectangle([x0 + i, y0 + j, x0 + i + sq - 1, y0 + j + sq - 1],
                         fill=c1 if ((i // sq + j // sq) % 2 == 0) else c2)


def make_sheet(img96, img192, phases):
    PAD, GAP, TITLE_H, LABEL_H = 30, 26, 58, 52
    PANEL_H = 288
    fw, fgap = 96, 12
    c4_w = 4 * fw + 3 * fgap
    # 第 1/3 格要放中文标签，格子得比图本身宽，否则两个标签会互相压住
    W96, W3X, W192 = 132, 288, 208
    W = PAD * 2 + W96 + W3X + W192 + c4_w + GAP * 3
    H = PAD + TITLE_H + PANEL_H + LABEL_H + PAD

    BG, PANEL, BORDER = (13, 26, 33), (22, 38, 47), (43, 68, 80)
    HEAD, SUB = (168, 232, 240), (118, 164, 180)

    sheet = Image.new("RGBA", (W, H), BG + (255,))
    dr = ImageDraw.Draw(sheet)
    dr.text((PAD, PAD - 8), "Q 版交叉双剑 · 攻击光标参考图（96 空间设计稿）",
            font=_font(27), fill=HEAD)

    y0 = PAD + TITLE_H
    x = PAD
    cells = []
    for w in (W96, W3X, W192, c4_w):
        cells.append((x, y0, w, PANEL_H))
        x += w + GAP
    for (cx, cy, cw, ch) in cells:
        dr.rectangle([cx, cy, cx + cw - 1, cy + ch - 1], fill=PANEL,
                     outline=BORDER, width=1)

    cx, cy, cw, ch = cells[0]
    sheet.alpha_composite(img96, (cx + (cw - 96) // 2, cy + (ch - 96) // 2))

    cx, cy, cw, ch = cells[1]
    _checker(dr, cx + 1, cy + 1, cw - 2, ch - 2)
    sheet.alpha_composite(img96.resize((288, 288), Image.NEAREST), (cx, cy))

    cx, cy, cw, ch = cells[2]
    sheet.alpha_composite(img192, (cx + (cw - 192) // 2, cy + (ch - 192) // 2))

    cx, cy, cw, ch = cells[3]
    fx = cx + (cw - c4_w) // 2
    fy = cy + (ch - 96 - 26) // 2
    for i, im in enumerate(phases):
        sheet.alpha_composite(im, (fx + i * (fw + fgap), fy))
    for i, lab in enumerate(("0°", "+5°", "0°", "−5°")):
        f = _font(18)
        tw = dr.textlength(lab, font=f)
        dr.text((fx + i * (fw + fgap) + (fw - tw) / 2, fy + 96 + 8), lab, font=f, fill=SUB)

    f = _font(19)
    for (cx, cy, cw, ch), text in (
            (cells[0], "① 96px 实尺"),
            (cells[1], "② 3× 放大（NEAREST 检视像素）"),
            (cells[2], "③ 192px 大图"),
            (cells[3], "④ 动画关键帧 · A +θ / B −θ 剪刀式开合")):
        tw = dr.textlength(text, font=f)
        dr.text((cx + (cw - tw) / 2, cy + ch + 12), text, font=f, fill=SUB)

    return sheet


# ================================================================ 诊断

def _report(name, im):
    bb = im.getbbox()
    a = im.split()[3]
    corners = [a.getpixel(p) for p in ((0, 0), (im.width - 1, 0),
                                       (0, im.height - 1), (im.width - 1, im.height - 1))]
    m = (bb[0], bb[1], im.width - bb[2], im.height - bb[3]) if bb else None
    print("  %-13s %dx%d bbox=%s content=%s margins(L,T,R,B)=%s corner_alpha=%s"
          % (name, im.width, im.height, bb,
             (bb[2] - bb[0], bb[3] - bb[1]) if bb else None, m, corners))
    return bb, m


def main():
    sc = solve_scale(96)
    print("Q 版交叉双剑 —— 几何参数（96 空间，全局缩放 %.4f）" % sc)
    print("  剑全长 %.2f  刃长 %.2f  刃最大半宽 %.2f  刃长宽比 %.2f  配重球 r=%.2f"
          % (TOTAL_LEN * sc, (S_TIP - S_BLADE) * sc, BLADE_MAX_HW * sc,
             (S_TIP - S_BLADE) / (2 * BLADE_MAX_HW), R_POMMEL * sc))
    print("  握柄 s=%.2f..%.2f hw=%.2f | 护手 s=%.2f HL=%.2f HT=%.2f"
          % (S_GRIP[0] * sc, S_GRIP[1] * sc, HW_GRIP * sc,
             S_GUARD * sc, GUARD_HL * sc, GUARD_HT * sc))
    print("  交叉点 s=%.2f（画布中心）  轴倾角 %.1f°  描边 %.2f"
          % (S_CROSS * sc, AXIS_TILT, OUTLINE_W))
    beta = math.radians(AXIS_TILT)
    C = (48.0, 48.0)
    for tag, sgn in (("A", -1.0), ("B", 1.0)):
        d = (sgn * math.sin(beta), -math.cos(beta))
        hx, hy = C[0] - d[0] * S_CROSS * sc, C[1] - d[1] * S_CROSS * sc
        tx, ty = C[0] + d[0] * (S_TIP - S_CROSS) * sc, C[1] + d[1] * (S_TIP - S_CROSS) * sc
        print("  剑%s 柄尾球心=(%.2f, %.2f)  剑尖=(%.2f, %.2f)" % (tag, hx, hy, tx, ty))
    print("")

    print("渲染：")
    img96 = render(96)
    _, m96 = _report("96px", img96)
    _report("192px", render(192))
    for p in (5.0, -5.0):
        _report("phase %+g°" % p, render(96, p))
    print("")

    phases = [render(96, p) for p in (0.0, 5.0, 0.0, -5.0)]
    sheet = make_sheet(img96, render(192), phases)
    sheet.convert("RGB").save(OUT, "PNG", optimize=True)
    print("SHEET %s %dx%d" % (OUT, sheet.width, sheet.height))

    if m96 and min(m96) < MIN_MARGIN:
        print("!! 警告：96px 安全边距不足 %s（要求 >= %.0f）" % (m96, MIN_MARGIN))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

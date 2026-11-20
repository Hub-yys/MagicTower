# -*- coding: utf-8 -*-
"""深海版地形 / 门 / 出口精灵（见 docs/ART_STYLE_DEEPSEA.md）。

  floor  wall  stairs_up  stairs_down  door_yellow  door_blue  door_red  exit

地形 tile（floor / wall）的三条死规矩 —— 违反任何一条，满屏铺开时都会露馅：

1. **光照必须是平的**。不给 tile 烘焙垂直渐变 / 键光 / 轮廓光，否则相邻格子
   拼起来会出现一条条横向明暗带（tile 美术的头号翻车点）。立体感全部由砖块
   自身的倒角提供 —— 倒角是**局部**的，天然可平铺；`core.finish()` 的全局
   光照是**整幅归一化**的，天然不可平铺。
2. **图案必须周期**。砖缝位置、砖块色调都按「世界坐标 mod 一格」取值
   （`_hash01`），绝不能用顺序取样的 `random`：那样跨 tile 边界的同一块砖
   会被抽成两块不同的砖，接缝处直接对不上。
3. **降采样必须环绕**。`Image.resize()` 在画布边缘做的是**边缘钳制**，
   边缘像素拿不到对侧的信息，必然留下 1px 接缝。`_tile_render()` 先把画布
   拼成 3×3 再整体缩小、取中间那格，边缘像素就能吃到对侧像素。

其余精灵（门 / 楼梯 / 出口）走标准 `core.finish()`，与主角、怪物共用同一套
光照与描边，保证拼在一起光源方向一致。
"""

from __future__ import annotations

import math
import random

from PIL import Image, ImageChops, ImageFilter

import core
from core import Canvas, SIZE, circle_pts
import palette as P

# 「细线单位」——一个**随精灵等比缩放**的极小长度，用来描述砖缝、圆角、颗粒这类
# 亚像素级细节。它**不代表某个固定的输出像素数**：整个精灵放大时它跟着放大，
# 所以 `1.15 * PX` 的缝在 64px 下会比 48px 下**粗约 1.33 倍**（正好符合规范 §3
# 「原来 1px 的线现在可以 1.3~1.5px」）。
#
# 值保持不变（1/96）是**故意的**：所有以 PX 计的尺寸都写在 `-1.0..+1.0` 规范化
# 坐标里，画布从 192 长到 256 后，同样的规范化数值自动落成更多输出像素。
# 若按「1 输出像素」重新定义（64px 下是 1/32），所有缝会突然粗 3 倍，砖纹就崩了。
PX = 1.0 / 96.0
TILE = 2.0                      # 一格在规范化坐标下 = -1..+1（**不是**网格线位置！）


def _draw_joints(c, hw, seam_col, lit_col, dark_col, three_layer=True, with_center=True):
    """在三条世界网格线（规范化 -1 / 0 / +1）上画砖缝。**两个 tile 共用这一份**。

    这个函数存在的理由，是之前在这里栽过三次：

    1. 写 `for gy in (-TILE, 0, TILE)` —— TILE 是**格子边长**（2.0），跑出来是
       ±2，**完全在画布外**（画布只覆盖 -1..+1），四边根本没有缝。
    2. 改成 -1/0/+1 后，画在 ±1 的缝被画布**切掉一半**。环绕拼接时，
       上瓦片切剩的「下半条」与下瓦片切剩的「上半条」接起来，
       但两者的**相位**和格内那条完整缝对不上 → 接缝比涨到 1.9。
    3. 试过「把最外一圈输出像素钉成缝色」「整体内移半个缝宽」——都是治标，
       前者只压到 1.8，后者反而更糟（边缘缝和其它缝错位）。

    ✅ 现行做法：**缝严格画在世界网格线上，不裁剪、不偏移**。
       关键不在缝怎么画，而在下面的砖面怎么排：`draw_wall` 里砖面按
       「缝的中线」对称铺（`_joint_half` 见下），于是画布边缘正好落在
       一条缝的**正中**，环绕后左右两半天然镜像对称、与格内缝完全同相。

    ``three_layer``：wall 用三层（上压暗 / 暗缝 / 下沿受光）做出立体砌筑感；
    floor 只要两层（暗缝 + 下沿受光），因为地面要「压」下去、不能抢戏。
    """
    # 一条缝的「整体高度」：从上沿压暗的最外沿到下沿受光的最外沿
    SPAN = hw * 3.0 if three_layer else hw * 2.0

    def h_line(center):
        """在规范化 y=center 处画一条横缝。

        ⚠️ 边缘那条（center=±1）必须**夹到画布内侧**，让整组三层都可见。
        不夹的话，向画布外那几层被裁掉，两侧边缘只留下不同的层
        （上边只剩「受光」、下边只剩「压暗」），环绕后与格内缝对不上。
        夹的方式必须**左右镜像一致**：-1 向 +y 夹、+1 向 -y 夹，
        这样环绕拼接时两条半缝才能合成与中央那条一模一样的完整缝。
        """
        if center > 1.0 - SPAN:
            center = 1.0 - SPAN
        elif center < -1.0 + SPAN:
            center = -1.0 + SPAN
        if three_layer:
            c.rect(-1.05, center - hw * 2.4, 1.05, center - hw * 0.5, dark_col)
        c.rect(-1.05, center - hw, 1.05, center + hw, seam_col)
        c.rect(-1.05, center + hw * 0.5, 1.05, center + hw * 1.9, lit_col)

    def v_line(center):
        if center > 1.0 - SPAN:
            center = 1.0 - SPAN
        elif center < -1.0 + SPAN:
            center = -1.0 + SPAN
        if three_layer:
            c.rect(center - hw * 2.4, -1.05, center - hw * 0.5, 1.05, dark_col)
        c.rect(center - hw, -1.05, center + hw, 1.05, seam_col)
        c.rect(center + hw * 0.5, -1.05, center + hw * 1.9, 1.05, lit_col)

    if with_center:
        # 格内那条：砖墙需要它（横竖各一条 → 一格四块砖）
        h_line(0.0)
        v_line(0.0)
    # 边缘两条（内收，保证整组可见且上下镜像对称）：任何需要平铺的 tile 都要
    h_line(-1.0)
    h_line(1.0)
    v_line(-1.0)
    v_line(1.0)

# 线宽换算：`Canvas` 各图元的 `width` 参数单位是**输出像素**（core.py:
# `width = max(1, round(width * SS))`），是一个绝对值、不随画布缩放。
# 所以要手工按 64/48 等比放大，否则同样的 width 在更大的画面上视觉变细
# （art-chibi 实测：0.75 在 64px 下几乎消失）。48px 口径 × LW = 当前口径。
LW = float(core.SIZE) / 48.0    # 64px 时 = 1.3333


def lw(w):
    """把「按 48px 调好的线宽」换算成当前尺寸的线宽。"""
    return w * LW


def outpx(n):
    """把「n 个输出像素」换算成规范化坐标长度。

    画 tile 纹理时**必须**用它而不是拍脑袋写 0.01 / 0.02 这种数：
    规范化 1.0 = `core.SIZE/2` 个输出像素，所以 0.01 在 64px 下只有 0.32px——
    细到会被 LANCZOS 直接吃掉，画上去等于没画（64px 改造时踩过这个坑：
    石面颗粒半径写成 0.010~0.024，实际是 0.3~0.8 个输出像素，全部消失）。
    ``outpx(1.0)`` = 1 个输出像素，``outpx(2.0)`` = 2 个输出像素，以此类推。
    """
    return n / (core.SIZE / 2.0)


def nfreq(p):
    """把「相邻噪声格点相隔 p 个输出像素」换算成 `_periodic_noise_field` 的频率。

    噪声频率同样是**不能写死**的量：`_periodic_noise_field` 的 freq 是
    「一格横跨多少个格点」，格点间距 = CANVAS/freq 画布像素 = (CANVAS/freq)/SS 输出像素。
    freq 写死成 64 时，间距在 64px 下是 1.0 输出像素、到 96px 就变成 1.5 ——
    画面越大颗粒反而越粗，正好和「放大要加细节」相反。

    ``nfreq(1.0)`` = 每 1 个输出像素一个格点（最细的颗粒）。
    """
    return max(2, int(round(core.SIZE / float(p))))


# ===========================================================================
# 无缝平铺工具
# ===========================================================================
def _hash01(a, b, salt=0):
    """位置 → [0,1] 的**确定性**伪随机。

    这是无缝平铺的关键：同一块砖在环绕后的同一「环面坐标」上必须拿到同一个
    值，所以不能用顺序取样的 `random.Random`（它按调用次序出数，跨边界重画
    就会得到不同的值）。
    """
    ia = int(round(a * 4096.0)) & 0xFFFF
    ib = int(round(b * 4096.0)) & 0xFFFF
    x = (ia * 73856093) ^ (ib * 19349663) ^ ((salt + 1) * 83492791)
    x &= 0xFFFFFFFF
    x ^= x >> 13
    x = (x * 1274126177) & 0xFFFFFFFF
    x ^= x >> 16
    return (x & 0xFFFF) / 65535.0


def _wrap9(x, y, r, fn):
    """把位于 (x,y)、半径 r 的元素在九宫格里重复画一遍（只画可能进画布的）。

    跨 tile 边界的苔藓 / 珊瑚 / 水草因此左右、上下都接得上 —— 靠的是
    「用同一组参数重画」，不是靠画家手工对齐。
    """
    for dy in (-TILE, 0.0, TILE):
        for dx in (-TILE, 0.0, TILE):
            if (-1.3 - r) <= x + dx <= (1.3 + r) and (-1.3 - r) <= y + dy <= (1.3 + r):
                fn(x + dx, y + dy)


def _tile_render(c):
    """超采样画布 → `core.SIZE` 的**环绕**降采样（3×3 拼贴后取中格）。

    比 `finish(tile=True)` 的普通 resize 多一步拼贴，换来的是真正的零接缝：
    缩小后的每个输出像素都充分融合了「对面那条边」的源像素。
    尺寸全部从 `core.SIZE` / `c.size` 派生，48px → 64px 自动适配。
    """
    s = c.size
    big = Image.new("RGBA", (s * 3, s * 3), (0, 0, 0, 0))
    for dy in (0, s, 2 * s):
        for dx in (0, s, 2 * s):
            big.paste(c.img, (dx, dy))
    mid = big.resize((SIZE * 3, SIZE * 3), Image.LANCZOS)
    out = mid.crop((SIZE, SIZE, SIZE * 2, SIZE * 2))
    # tile 必须完全不透明：任何半透明边都会让窗口底色从砖面漏出来
    r, g, b, _ = out.split()
    return Image.merge("RGBA", (r, g, b, core.const_l(255, out.size)))


def _fill_tile(c, color):
    """铺满整格的底色（含 ±1px 外扩，避免边缘留透明像素）。"""
    c.rect(-1.02, -1.02, 1.02, 1.02, color)


# ===========================================================================
# 通用造型工具（items.py 也复用）
# ===========================================================================
def arch_pts(x0, y0, x1, y1, r=None, n=32):
    """拱形轮廓：底部平直、顶部半圆。y0 = 顶，y1 = 底。"""
    r = (x1 - x0) / 2.0 if r is None else r
    cx = (x0 + x1) / 2.0
    r = min(r, (x1 - x0) / 2.0)
    pts = [(x0, y1), (x0, y0 + r)]
    for i in range(n + 1):
        a = math.pi + math.pi * i / n
        pts.append((cx + (x1 - x0) / 2.0 * math.cos(a), y0 + r + r * math.sin(a)))
    pts.append((x1, y1))
    return pts


def sector_pts(um, r, a0, a1, n=24):
    """以 um 为顶点、半径 r、从 a0 到 a1（度）的扇形多边形。

    角度约定：0°=右，-90°=上（画布 y 向下）。
    """
    pts = [um]
    for i in range(n + 1):
        a = math.radians(a0 + (a1 - a0) * i / n)
        pts.append((um[0] + r * math.cos(a), um[1] + r * math.sin(a)))
    return pts


def scallop_mask(c, um, r, a0, a1, n_rib=5):
    """扇贝的**剪影遮罩**（外缘带波浪裙边）。门扇 / 钥匙头 / 顶篷共用同一造型。"""
    m = c.poly_mask(sector_pts(um, r, a0, a1, n=30))
    step = (a1 - a0) / (n_rib * 2)
    for i in range(n_rib * 2 + 1):
        a = math.radians(a0 + step * i)
        mx = um[0] + r * 0.975 * math.cos(a)
        my = um[1] + r * 0.975 * math.sin(a)
        m = Canvas.union(m, c.ellipse_mask(mx, my, r * 0.075, r * 0.075))
    return m


def scallop(c, um, r, a0, a1, n_rib, dark, base, light, spec,
            region=None, rib_w=1.3, shade=True):
    """扇贝：从伞顶 um 呈扇形张开的贝壳。

    ``region`` 给一个 'L' 遮罩时，贝体与贝棱都会被裁进这个范围（门洞 / 招牌框）。
    识别度全靠**放射状贝棱** —— 48px 下扇贝的外轮廓会被糊掉，只有棱线立得住。
    ``shade`` 决定贝棱之间是否用三种色调交替（平涂版用于小尺寸图标）。
    """
    def clip(m):
        return Canvas.clip(m, region) if region is not None else m

    body = scallop_mask(c, um, r, a0, a1, n_rib)
    c.paint(clip(body), dark)

    step = (a1 - a0) / n_rib
    tones = [core.mix(dark, base, 0.55), base, core.mix(base, light, 0.60)]
    if shade:
        for i in range(n_rib):
            aa = a0 + step * i + step * 0.14
            bb = a0 + step * (i + 1) - step * 0.14
            c.paint(clip(c.poly_mask(sector_pts(um, r, aa, bb, n=8))),
                    tones[i % len(tones)])

    # 贝棱线：从伞顶放射到外缘，是「贝壳」最强的识别特征
    for i in range(n_rib + 1):
        a = math.radians(a0 + step * i)
        p1 = (um[0] + r * 0.99 * math.cos(a), um[1] + r * 0.99 * math.sin(a))
        c.paint(clip(c.line_mask([um, p1], rib_w, cap=False)),
                core.mix(dark, P.INK, 0.40))

    # 伞顶（铰合部）：一颗小圆珠把棱线收拢
    c.paint(clip(c.ellipse_mask(um[0], um[1], r * 0.10, r * 0.10)),
            core.mix(base, light, 0.40))

    # 受光侧的一小片亮面，给贝壳体积（不是平面花纹）
    c.paint(clip(c.ellipse_mask(um[0] - r * 0.24, um[1] - r * 0.42,
                                r * 0.26, r * 0.17)),
            core.with_alpha(spec, 0.45))


def vgrad(c, y_top, y_bot, lo, hi):
    """自上而下的明度渐变图（0..255），给光柱 / 漩涡做衰减。"""
    img = Image.new("L", (c.size, c.size), 0)
    px = img.load()
    y0, y1 = c.p(y_top), c.p(y_bot)
    span = max(1.0, y1 - y0)
    for y in range(c.size):
        t = (y - y0) / span
        t = 0.0 if t < 0.0 else (1.0 if t > 1.0 else t)
        v = int(round(lo + (hi - lo) * t))
        for x in range(c.size):
            px[x, y] = v
    return img


# ===========================================================================
# floor —— 长海苔的水下石板（必须无缝平铺）
# ===========================================================================
def draw_floor():
    """**长着海苔的水下石板**：一格 = 一块石板，板缝贯穿整幅背景。

    设计要点（都是踩过坑之后定下来的）：
      * 石板**铺满整格**，不留逐格内缩的边框 —— 内缩会在满屏时画出一张网格
        （早期版本接缝差 27 vs 格内 3，整整 9 倍，肉眼就是「一格一格的棋盘」）；
      * 板缝画在 x = ±1.0 / y = ±1.0 上，由**同一段代码**画三次，落在画布边缘
        的那条被裁掉一半，环绕拼接时正好与对侧合拢 → 接缝与格内同源同相；
      * 立体感来自**周期噪声的起伏 + 苔藓的明暗**，不靠描边；
      * 明度低、对比低：这是满屏的背景，要安静，让主角和怪物跳出来。
    """
    c = Canvas()

    # ---- 石板主体：铺满到画布外沿（不留逐格边框）----
    tone = _hash01(0.0, 0.0, 7)
    base = core.mix(P.TILE_DARK, P.TILE_LIGHT, 0.46 + 0.20 * tone)
    c.rect(-1.05, -1.05, 1.05, 1.05, base)

    # ---- 石板起伏：低频周期噪声（跨格连续，不会在边界断掉）----
    _apply_periodic_noise(c, P.TILE_DARK, P.TILE_LIGHT, (3, 3), weight=0.55, seed=411)
    _apply_periodic_noise(c, P.TILE_DARK, P.TILE_BASE, (7, 7), weight=0.26, seed=433)
    # ---- 高频倍频：石面的"颗粒感" ----
    # 低频噪声只有"起伏"，放大后读成一片软乎乎的渐变；高频才有石头的砂砾感。
    # 频率一律用 nfreq(输出像素) 派生 —— 写死 freq 会让画面越大颗粒越粗。
    #   nfreq(1.0) → 每 1.0 输出像素一个格点（细砂）
    #   nfreq(0.7) → 每 0.7 输出像素一个格点（更细的微噪，96px 才吃得下）
    _apply_periodic_noise(c, P.TILE_DARK, P.TILE_SPEC,
                          (nfreq(1.0),) * 2, weight=0.16, seed=445)
    _apply_periodic_noise(c, P.SEA_SHADOW, P.TILE_BASE,
                          (nfreq(0.7),) * 2, weight=0.10, seed=457)

    # ---- 板缝：只画 ±1 的两条边缘缝，**不画中央那条** ----
    # 一块 tile 就是一块石板；中央那条缝会让 11×11 的棋盘看起来像 22×22
    # （每格自带十字缝，平铺后一半周期）。wall 是砖墙、本来就要格内缝，
    # 所以只有 floor 关掉中央缝。
    hw = outpx(1.1)
    _draw_joints(c, hw, P.TILE_SEAM,
                 core.mix(base, P.TILE_SPEC, 0.26), P.TILE_SEAM,
                 three_layer=False, with_center=False)

    # ---- 横向凿痕（短促、稀疏，打破石板的平整）----
    for i in range(7):
        t = _hash01(i * 0.77, 1.9, 59)
        u = _hash01(2.7, i * 0.63, 63)
        yy = -1.0 + (0.06 + 0.88 * u) * TILE
        x0 = -1.0 + (0.04 + 0.28 * t) * TILE
        x1 = x0 + 0.26 + 0.34 * t
        c.line([(x0, yy), (x1, yy + (t - 0.5) * 0.04)],
               core.mix(base, P.SEA_SHADOW, 0.44), lw(1.2), cap=False)
        c.line([(x0 + 0.008, yy + 0.026), (x1 + 0.008, yy + 0.026)],
               core.mix(base, P.TILE_SPEC, 0.30), lw(1.0), cap=False)

    # ---- 石面颗粒（细密斑点，给「石头」而非「塑料」的质感）----
    # 半径必须用 outpx() 按**输出像素**给：1.0~2.2 输出像素。
    # 64px 下颗粒提到 44 颗、尺寸略小 —— 屏幕上视觉密度和 48px 版相当，
    # 但可分辨的颗粒数翻倍，这就是"放大后细节增加"的具体含义。
    for i in range(44):
        t = _hash01(i * 0.31, 7.7, 73)
        u = _hash01(8.3, i * 0.43, 79)
        gx = -1.0 + outpx(1.5) + (TILE - outpx(3.0)) * t
        gy = -1.0 + outpx(1.5) + (TILE - outpx(3.0)) * u
        gr = outpx(0.85 + 1.15 * t)
        c.ellipse(gx, gy + gr * 0.35, gr, gr * 0.70,
                  core.mix(base, P.SEA_SHADOW, 0.36))
        c.ellipse(gx, gy, gr * 0.86, gr * 0.60,
                  core.mix(base, P.TILE_SPEC, 0.36))

    # ---- 角落的凹坑 / 崩边（石板被海水啃过的痕迹）----
    # ⚠️ 这两团明暗的**对比度必须压得很低**：满屏铺开时每格都有 4 个，
    # 一旦对比度高就变成"一地黑斑"，比没画还脏。用 0.20 / 0.26 的混合强度，
    # 只做出"这里凹下去一点"的暗示。
    for i in range(4):
        t = _hash01(i * 1.31, 4.7, 65)
        u = _hash01(5.9, i * 0.71, 69)
        px_ = -1.0 + (0.10 + 0.80 * t) * TILE
        py_ = -1.0 + (0.10 + 0.80 * u) * TILE
        pr = outpx(2.0 + 1.6 * t)
        c.ellipse(px_, py_ + pr * 0.30, pr, pr * 0.72,
                  core.mix(base, P.TILE_LIGHT, 0.20))
        c.ellipse(px_, py_, pr * 0.92, pr * 0.66,
                  core.mix(base, P.SEA_SHADOW, 0.22))

    # ---- 板面的浅裂纹（细、淡、短 —— 只在近处看得出，远处不抢戏）----
    # 早先画成又黑又长的一道，放大后像"黑色乱涂"，非常脏。
    for i in range(2):
        t = _hash01(i * 1.7, 2.9, 61)
        u = _hash01(3.1, i * 0.83, 67)
        ax = -1.0 + (0.16 + 0.68 * t) * TILE
        ay = -1.0 + (0.16 + 0.68 * u) * TILE
        pts = [(ax, ay)]
        ang = -1.9 + 1.1 * u
        for k in range(3):
            ang += (_hash01(t + k * 0.37, u + k * 0.51, 71) - 0.5) * 0.9
            ax += math.cos(ang) * 0.13
            ay += math.sin(ang) * 0.13
            pts.append((ax, ay))
        c.line(pts, core.mix(base, P.SEA_SHADOW, 0.30), lw(1.0), cap=False)

    # ---- 注意：这里**故意不画**围绕整格的一圈倒角 ----
    # 任何沿 ±1.0 闭合的亮/暗线，都是一条**逐格的**边框；满屏铺开必然
    # 变成网格。石板受光靠的是噪声起伏 + 苔藓的明暗，不是一圈描边。

    # ---- 苔藓：砖面上 4 丛（位置由 hash 决定 → 环面一致）----
    moss_spots = [
        (-0.42, -0.46, 0.20, 0.11, 0.62),
        (0.34, -0.10, 0.15, 0.085, 0.35),
        (-0.10, 0.46, 0.18, 0.10, 0.78),
        (0.56, 0.54, 0.13, 0.075, 0.45),
    ]
    for (mx, my, rx, ry, tone) in moss_spots:
        _wrap9(mx, my, rx, lambda x, y, rx=rx, ry=ry, tone=tone:
               _moss_blob(c, x, y, rx, ry, tone))

    # ---- 碎石 / 小贝壳（数量很少，只为打破均匀）----
    for i in range(3):
        t = _hash01(i * 1.13, 8.9, 31)
        u = _hash01(9.7, i * 0.53, 37)
        sx = -1.0 + (0.16 + 0.68 * t) * TILE
        sy = -1.0 + (0.16 + 0.68 * u) * TILE
        rr = 0.024 + 0.018 * t
        _wrap9(sx, sy, rr, lambda x, y, rr=rr, t=t:
               _pebble(c, x, y, rr, t))

    # ---- 湿滑反光点（极淡，只提亮不改变明暗结构）----
    for i in range(3):
        t = _hash01(i * 0.91, 3.3, 41)
        u = _hash01(6.1, i * 0.77, 43)
        gx = -1.0 + (0.20 + 0.60 * t) * TILE
        gy = -1.0 + (0.20 + 0.60 * u) * TILE
        c.paint(c.ellipse_mask(gx, gy, 0.055 + 0.03 * u, 0.028 + 0.02 * t),
                core.with_alpha(P.TILE_SPEC, 0.14))

    return _tile_render(c)


def _moss_blob(c, cx, cy, rx, ry, tone):
    """一丛苔藓：三层圆叠出体积 + 一点湿滑高光。"""
    base = core.mix(P.MOSS_DARK, P.MOSS_BASE, tone)
    c.ellipse(cx + rx * 0.12, cy + ry * 0.18, rx * 1.04, ry * 0.96, P.MOSS_DARK)
    c.ellipse(cx, cy, rx * 0.92, ry * 0.84, base)
    c.ellipse(cx - rx * 0.22, cy - ry * 0.26, rx * 0.52, ry * 0.42,
              core.mix(base, P.MOSS_LIGHT, 0.60))
    c.ellipse(cx - rx * 0.30, cy - ry * 0.36, rx * 0.22, ry * 0.18, P.MOSS_SPEC)


def _pebble(c, cx, cy, r, t):
    """一颗小碎石：亮面 + 暗面，够小才不会把地毯式背景搞花。"""
    base = core.mix(P.TILE_LIGHT, P.TILE_SPEC, 0.30 + 0.40 * t)
    c.ellipse(cx, cy + r * 0.22, r, r * 0.70, core.mix(P.TILE_DARK, P.REEF_DARK, 0.55))
    c.ellipse(cx, cy, r * 0.90, r * 0.62, base)
    c.ellipse(cx - r * 0.18, cy - r * 0.18, r * 0.32, r * 0.18,
              core.with_alpha(P.TILE_SPEC, 0.75))


# ===========================================================================
# wall —— 珊瑚 / 礁石墙，带水草（必须无缝平铺）
# ===========================================================================
def draw_wall():
    """**连续礁石砖墙** —— 关键：满屏铺开时看不出格子边界，但仍然读成"墙"。

    试过并否掉的三种画法（都栽在同一件事上）：
      1. 每格一块圆角矩形礁石 → 平铺后是一片玻璃面板；
      2. 每格一块不规则多边形礁石 → 平铺后是一颗颗「贴纸」排在网格上；
      3. 纯噪声面（没有砖缝）→ 网格感没了，但也**不再像墙**，糊成一片水。
    病根：1、2 是「每格画一个完整个体」，格子边界被画进了图像；
    3 是「完全没有结构」，墙就得有砌筑结构才认得出。

    最终方案：**砖是跨格连续的错缝砖**。
      * 砖的尺寸取 1/2 格（24×24 输出像素），错缝周期也用 1/2 格，
        所以砖缝在 tile 的对接边上**天然对齐**，不是每格各画一套；
      * 砖的色调由「环面坐标」哈希决定（`_hash01`），跨边界是同一块砖 → 同色；
      * 每块砖只画**内缩的一圈缝**，但缝的位置落在 x = 0, 24 与 y = 0, 24
        （相对世界格），环绕后缝是**连续贯穿**的，不会围成一格一个框；
      * 再叠一层周期噪声让石面有起伏，最后点缀水草 / 珊瑚 / 藤壶。
    """
    c = Canvas()

    # ---- 1) 底色（砖缝色）----
    _fill_tile(c, P.REEF_SEAM)

    # ---- 2) 错缝砖：4 块（2×2），砖缝跨格连续 ----
    # 砖格 = 半格；错缝让上下排各偏半块。因为 2 是 1/2 格的整数倍，
    # 环绕之后图案仍然对得上（period = 1 格 = 2 块砖）。
    rows, cols = 2, 2
    bw = TILE / cols                    # 1.0 规范化 = 24 输出像素
    bh = TILE / rows

    # ---- 砖面：4 块，**每块各向内缩一个缝宽**，缝由下面统一画的"缝带"提供 ----
    # 缩进是必须的：如果不缩，砖面会一直铺到画布边缘，
    # 而接缝只画在中间几条网格线上 —— 于是"边缘是砖面接砖面、中央是砖面接砖缝"，
    # 环绕之后接缝处比格内**亮**（实测 ratio 1.33~1.74）。
    #
    # 缩进量必须等于缝带半宽 hw（1.5 输出像素）：砖面正好让出缝带占据的空间。
    # 试过缩 0.75（想收窄视觉缝宽）→ 砖面盖住缝带一半，接缝比反弹到 2.1。
    # 想让缝"看起来"细，应该调**缝带本身**（下面 _draw_joints 的 hw），
    # 而不是让砖面和缝带互相侵犯。
    _bw_inset = outpx(1.05)   # 必须等于下面 _draw_joints 的 hw
    for r in range(rows):
        y0 = -1.0 + r * bh
        for k in range(-2, 3):
            x0 = -1.0 + k * bw
            x1 = x0 + bw
            tone = _hash01(x0 % TILE, y0 % TILE, 13)
            base = core.mix(P.REEF_DARK, P.REEF_LIGHT, 0.30 + 0.38 * tone)
            c.rect(x0 + _bw_inset, y0 + _bw_inset,
                   x1 - _bw_inset, y0 + bh - _bw_inset, base)
            # 砖面起伏：**极小、极淡**的两团明暗。
            # 早先用 bw*0.42 的大圆 + 0.24 的强度，放大后每块砖上都有两个
            # 深色椭圆，读成"污渍 / 洞"而不是石面起伏 —— 现在缩到 1/3 并减淡。
            c.ellipse(x0 + bw * 0.30, y0 + bh * 0.30, bw * 0.22, bh * 0.17,
                      core.mix(base, P.REEF_LIGHT, 0.16))
            c.ellipse(x0 + bw * 0.74, y0 + bh * 0.76, bw * 0.20, bh * 0.16,
                      core.mix(base, P.SEA_SHADOW, 0.14))
            # 石面碎斑：小颗粒，比大圆更"石头"。
            # 尺寸走 outpx()：1.0~1.7 输出像素。64px 下数量翻倍（5→9），
            # 单个更小 —— 这就是"放大后加了细节"而不是"拉伸变糊"。
            for i in range(9):
                t = _hash01(x0 % TILE + i * 0.29, y0 % TILE + i * 0.37, 23)
                u = _hash01(x0 % TILE + i * 0.41, y0 % TILE + i * 0.19, 29)
                c.ellipse(x0 + bw * (0.10 + 0.80 * t), y0 + bh * (0.10 + 0.80 * u),
                          outpx(0.8 + 0.9 * t), outpx(0.6 + 0.7 * u),
                          core.mix(base, P.REEF_SPEC if t > 0.5 else P.SEA_SHADOW,
                                   0.26))

    # ---- 周期噪声：给砖面一层"海水侵蚀"的斑驳 ----
    # **必须在画砖缝之前**：噪声层是按整幅覆盖合成的，画在缝之后会把缝糊掉
    # （6× 放大下缝会变成一层灰雾，整面墙失去砌筑感）。
    _apply_periodic_noise(c, P.REEF_DARK, P.REEF_SPEC, (9, 9), weight=0.22, seed=101)
    _apply_periodic_noise(c, P.SEA_SHADOW, P.REEF_BASE, (17, 17), weight=0.12, seed=202)
    # 高频倍频（同上：频率按输出像素派生，不写死 freq）
    _apply_periodic_noise(c, P.REEF_DARK, P.REEF_SPEC,
                          (nfreq(1.0),) * 2, weight=0.13, seed=303)
    _apply_periodic_noise(c, P.SEA_SHADOW, P.REEF_BASE,
                          (nfreq(0.7),) * 2, weight=0.09, seed=317)

    # ---- 砖缝：在 -1 / 0 / +1（世界网格线）上画，逻辑全在 _draw_joints() ----
    # 那里记录了这个位置踩过的三次坑，改之前先读一遍。
    #
    # 半宽 **1.05 输出像素**是实测出来的甜点，不是随便写的：
    #   * 1.50 → 96px 下缝隙占画宽 1/30，读成"窗格"（砌筑感过头）；
    #   * 0.85 → 接缝比反弹到 1.28（缝太细，噪声和砖面色差盖过了缝本身，
    #            环绕拼接后接缝处与格内对不上）；
    #   * 1.05 → 接缝比 0.80，视觉上是"被海水啃过的礁石缝"，两头都不亏。
    # ⚠️ 这个值必须和上面砖面的 _bw_inset 相等，否则砖面会盖住缝带 / 反过来。
    hw = outpx(1.05)
    _draw_joints(c, hw,
                 P.REEF_SEAM,                                # 暗缝
                 core.mix(P.REEF_SEAM, P.REEF_LIGHT, 0.34),  # 下沿受光
                 core.mix(P.REEF_SEAM, P.SEA_SHADOW, 0.55),  # 上沿压暗
                 three_layer=True)

    # ---- 4) 点缀：水草 / 珊瑚 / 藤壶（跨边界重画，密度低）----
    _wrap9(-0.64, 0.14, 0.22, lambda x, y: _coral(c, x, y, 0.125, 3))
    _wrap9(0.60, -0.24, 0.20, lambda x, y: _coral(c, x, y, 0.105, 5))

    for (bx, by, h, sway, w, idx) in [
        (-0.90, 0.88, 0.70, 0.10, 0.027, 0),
        (0.16, 1.00, 1.06, -0.14, 0.031, 1),
        (0.74, 0.60, 0.54, 0.08, 0.022, 2),
    ]:
        _wrap9(bx, by, 0.34, lambda x, y, h=h, sway=sway, w=w, idx=idx:
               _frond(c, x, y, h, sway, w, idx))

    for i in range(4):
        t = _hash01(i * 0.53, 11.3, 47)
        u = _hash01(13.7, i * 0.89, 53)
        bxp = -1.0 + (0.14 + 0.72 * t) * TILE
        byp = -1.0 + (0.14 + 0.72 * u) * TILE
        br = 0.028 + 0.016 * t
        _wrap9(bxp, byp, br, lambda x, y, br=br, t=t:
               _barnacle(c, x, y, br, t))

    return _tile_render(c)


def _periodic_noise_field(size, freq, seed):
    """在 size×size 上生成**周期为 size** 的平滑噪声（'L' 图，0..255）。

    做法：在 freq×freq 的格点随机取值，再用**环绕的**双三次插值放大到整幅。
    环绕是重点 —— 采样时对格点取模，图像左右/上下自然接得上，
    所以铺满整屏不会露出格子边界。
    """
    g = freq[0] if isinstance(freq, (tuple, list)) else int(freq)
    grid = [[_hash01((i + 0.5) / g, (j + 0.5) / g, seed)
             for j in range(g)] for i in range(g)]

    def smooth(t):
        return t * t * (3.0 - 2.0 * t)

    img = Image.new("L", (size, size), 0)
    px = img.load()
    for y in range(size):
        fy = y / float(size) * g
        y0 = int(math.floor(fy))
        ty = smooth(fy - y0)
        j0 = y0 % g
        j1 = (y0 + 1) % g
        for x in range(size):
            fx = x / float(size) * g
            x0 = int(math.floor(fx))
            tx = smooth(fx - x0)
            i0 = x0 % g
            i1 = (x0 + 1) % g
            v = (grid[i0][j0] * (1 - tx) * (1 - ty)
                 + grid[i1][j0] * tx * (1 - ty)
                 + grid[i0][j1] * (1 - tx) * ty
                 + grid[i1][j1] * tx * ty)
            px[x, y] = int(round(v * 255))
    return img


def _apply_periodic_noise(c, col_lo, col_hi, freq, weight, seed):
    """把一层周期噪声以 `weight` 强度混合进画布（只作用于已有不透明像素）。"""
    n = _periodic_noise_field(c.size, freq, seed)
    # 噪声 0..255 映射成两色的插值，再用 weight 与原色混合
    lo, hi = core._c(col_lo), core._c(col_hi)
    tone = n.point(lambda v: int(round(v * weight)))
    layer = Image.new("RGBA", (c.size, c.size), (0, 0, 0, 0))
    px = layer.load()
    np_ = n.load()
    tp = tone.load()
    for y in range(c.size):
        for x in range(c.size):
            t = np_[x, y] / 255.0
            r = int(round(lo[0] + (hi[0] - lo[0]) * t))
            g = int(round(lo[1] + (hi[1] - lo[1]) * t))
            b = int(round(lo[2] + (hi[2] - lo[2]) * t))
            px[x, y] = (r, g, b, tp[x, y])
    c.img = Image.alpha_composite(c.img, layer)


def _mound(c, cx, cy, rx, ry, tone):
    """一座礁石凸起：中心亮、边缘暗的径向渐变圆丘。

    用**叠加的圆丘**而不是「用缝分开的块」来造起伏 —— 这是让整面墙连成一片
    而不是一颗颗贴纸的核心。圆丘可以跨过格子边界（靠 `_wrap9` 重画）。
    """
    steps = 5
    for i in range(steps):
        t = i / (steps - 1.0)          # 0 = 外圈, 1 = 圆心
        k = 1.0 - 0.16 * i
        col = core.mix(P.REEF_LIGHT, P.REEF_BASE,
                       0.55 - 0.40 * t) if tone > 0.5 else \
              core.mix(P.REEF_BASE, P.REEF_DARK, 0.55 - 0.40 * t)
        c.ellipse(cx - rx * 0.10 * (1 - t), cy - ry * 0.14 * (1 - t),
                  rx * k, ry * k, core.with_alpha(col, 0.42))
    # 丘顶的一点亮面（受光）
    c.ellipse(cx - rx * 0.22, cy - ry * 0.30, rx * 0.30, ry * 0.20,
              core.with_alpha(P.REEF_SPEC, 0.30))


def _rock_mask(c, cx, cy, hw, hh, salt):
    """一块**不规则礁石**的遮罩：圆角矩形 + 按 hash 抖动的顶点。

    tile 美术里，重复的「同样的圆角矩形」会让满屏变成网格玻璃面板。
    让每块的轮廓都不同（但仍然贴合格线、仍然可平铺），是破掉这种观感的关键。
    """
    n = 14
    pts = []
    for i in range(n):
        a = 2 * math.pi * i / n
        # 超椭圆做底形（比方更圆、比圆更方），再乘 hash 抖动
        ca, sa = math.cos(a), math.sin(a)
        k = 0.42
        ex = math.copysign(abs(ca) ** k, ca)
        ey = math.copysign(abs(sa) ** k, sa)
        jitter = 0.90 + 0.16 * _hash01(math.cos(a), math.sin(a), salt)
        pts.append((cx + ex * hw * jitter, cy + ey * hh * jitter))
    return c.poly_mask(pts)


def _frond(c, bx, by, h, sway, w0, idx):
    """一片水草：从 (bx,by) 向上长，越往上越尖、越亮（逆光透亮）。"""
    n = 10
    spine = []
    for i in range(n + 1):
        t = i / n
        x = bx + sway * math.sin(t * 2.4 + idx * 1.7) * t
        y = by - h * t
        spine.append((x, y))

    def width_at(i):
        return w0 * (1.0 - 0.78 * (i / n)) + 0.005

    left = [(x - width_at(i), y) for i, (x, y) in enumerate(spine)]
    right = [(x + width_at(i), y) for i, (x, y) in enumerate(spine)]
    c.poly(left + right[::-1], P.KELP_DARK)

    # 受光的左半（逆光下水草的向光侧更透亮）
    lit = [(x - width_at(i) * 0.58, y) for i, (x, y) in enumerate(spine)]
    mid = [(x + width_at(i) * 0.12, y) for i, (x, y) in enumerate(spine)]
    c.poly(lit + mid[::-1], P.KELP_BASE)

    tipx, tipy = spine[-1]
    c.circle(tipx, tipy, w0 * 0.22, P.KELP_LIGHT)
    c.circle(tipx - w0 * 0.06, tipy - w0 * 0.06, w0 * 0.10, P.KELP_SPEC)


def _coral(c, cx, cy, r, seed):
    """一小丛**脑珊瑚**：半径 r（规范化单位）的圆墩墩团块 + 弯曲沟槽。

    为什么不画分枝珊瑚：48px 下「细杆 + 圆球端点」会被读成粉红色的花，
    「圆管分叉」会被读成章鱼手 —— 两种都试过，都不是珊瑚。反而是**成团的、
    带弯曲沟槽的圆块**最稳：既像脑珊瑚，也像海葵底座，绝不会误读成植物。

    **尺寸是最关键的参数**：r 是半径，直接就是屏幕上看到的大小。
    早先版本里这个函数把「尺度系数」当半径用，结果珊瑚半径顶到半格，
    平铺之后整面墙变成一片粉色蘑菇 —— 所以现在强制 r 单独立参数。
    """
    rng = random.Random(seed)
    r = max(0.06, min(0.34, r))

    # 团块：几个小圆叠成一个不规则轮廓
    blobs = [(0.0, 0.0, 0.62)]
    for _ in range(3):
        a = rng.uniform(0, math.tau)
        d = rng.uniform(0.30, 0.52)
        blobs.append((math.cos(a) * d, math.sin(a) * d * 0.70,
                      rng.uniform(0.30, 0.42)))
    outline = None
    for (bx, by, br) in blobs:
        m = c.ellipse_mask(cx + bx * r, cy + by * r, br * r, br * r * 0.82)
        outline = m if outline is None else Canvas.union(outline, m)
    c.paint(outline, P.CORAL_PINK_DARK)
    inner = None
    for (bx, by, br) in blobs:
        m = c.ellipse_mask(cx + bx * r, cy + by * r - r * 0.06,
                           br * r * 0.82, br * r * 0.62)
        inner = m if inner is None else Canvas.union(inner, m)
    c.paint(Canvas.clip(inner, outline), P.CORAL_PINK_BASE)

    # 沟槽：团块内的几条弯曲线（脑珊瑚的标志性纹理）
    for i in range(3):
        y0 = cy + (i - 1.0) * 0.34 * r
        pts = []
        for k in range(9):
            t = k / 8.0
            pts.append((cx + (t - 0.5) * 1.7 * r,
                        y0 + math.sin(t * 5.0 + i * 1.7) * 0.13 * r))
        c.paint(Canvas.clip(c.line_mask(pts, max(0.7, r * 3.0), cap=False), outline),
                P.CORAL_PINK_DARK)

    # 受光顶面
    c.paint(Canvas.clip(c.ellipse_mask(cx - 0.20 * r, cy - 0.32 * r,
                                       0.46 * r, 0.24 * r), outline),
            P.CORAL_PINK_LIGHT)
    c.paint(Canvas.clip(c.ellipse_mask(cx - 0.28 * r, cy - 0.40 * r,
                                       0.18 * r, 0.09 * r), outline),
            P.CORAL_PINK_SPEC)


def _barnacle(c, cx, cy, r, t):
    """藤壶：小火山形的灰白壳，中间一个黑孔。"""
    c.ellipse(cx, cy + r * 0.24, r, r * 0.60, P.BARNACLE_DARK)
    c.ellipse(cx, cy, r * 0.86, r * 0.54, P.BARNACLE_BASE)
    c.ellipse(cx - r * 0.12, cy - r * 0.12, r * 0.40, r * 0.22, P.BARNACLE_LIGHT)
    c.circle(cx, cy - r * 0.02, r * 0.19, P.SEA_SHADOW)


def _barnacle(c, cx, cy, r, t):
    """藤壶：小火山形的灰白壳，中间一个黑孔。"""
    c.ellipse(cx, cy + r * 0.24, r, r * 0.60, P.BARNACLE_DARK)
    c.ellipse(cx, cy, r * 0.86, r * 0.54, P.BARNACLE_BASE)
    c.ellipse(cx - r * 0.12, cy - r * 0.12, r * 0.40, r * 0.22, P.BARNACLE_LIGHT)
    c.circle(cx, cy - r * 0.02, r * 0.19, P.SEA_SHADOW)


# ===========================================================================
# stairs_up —— 向上游的漩涡 / 光柱
# ===========================================================================
def draw_stairs_up():
    """礁石井口 + **向上张开的光锥**。

    识别全部压在「向上」这一件事上：
      * 光锥**上宽下窄**（越往上越亮、越宽），与 stairs_down 的倒锥正好反向；
      * 三道向上的箭头状水流纹（chevron，指向明确，48px 下还看得清）；
      * 一圈上浮气泡。

    刻意不用「一根等宽亮柱」：那样在 48px 下会被读成温度计 / 光剑。
    """
    c = Canvas()
    rng = random.Random(101)

    # ---- 井口石圈（在底部，是光锥的「源」）----
    c.ellipse(0.0, 0.72, 0.78, 0.30, P.REEF_SEAM)
    c.ellipse(0.0, 0.68, 0.74, 0.27, P.REEF_DARK)
    c.ellipse(0.0, 0.64, 0.68, 0.24, P.REEF_BASE)
    c.ellipse(0.0, 0.70, 0.50, 0.15, P.SWIRL_DARK)

    # ---- 光锥：上宽下窄 ----
    cone = c.poly_mask([(-0.19, 0.70), (0.19, 0.70), (0.56, -1.02), (-0.56, -1.02)])
    c.paint(cone, core.with_alpha(P.SWIRL_DARK, 0.85))
    mid = c.poly_mask([(-0.13, 0.68), (0.13, 0.68), (0.40, -1.02), (-0.40, -1.02)])
    c.paint(mid, P.SWIRL_BASE)
    core_ = c.poly_mask([(-0.075, 0.66), (0.075, 0.66), (0.24, -1.02), (-0.24, -1.02)])
    c.paint(core_, P.SWIRL_LIGHT)
    hot = c.poly_mask([(-0.04, 0.62), (0.04, 0.62), (0.13, -1.02), (-0.13, -1.02)])
    c.paint(hot, core.with_alpha(P.SWIRL_SPEC, 0.75))

    # ---- 光锥上越往上越亮（顶部补一层白）----
    top = c.poly_mask([(-0.56, -0.72), (0.56, -0.72), (0.62, -1.02), (-0.62, -1.02)])
    top = top.filter(ImageFilter.GaussianBlur(5))
    c.glow(top, P.SWIRL_SPEC, 0.55)

    # ---- 光锥两侧的上升流线（垂直的长弧，不是水平箭头）----
    # 早先试过水平 chevron：48px 下三角形会变成「烧瓶里的刻度线」。
    # 改成贴着光锥边缘的**竖直长弧**，配合上宽下窄的形状，「上行」就读得出来。
    for sgn in (-1, 1):
        for i in range(3):
            t = i / 2.0
            x0 = sgn * (0.17 + 0.13 * t)
            x1 = sgn * (0.42 + 0.16 * t)
            c.line([(x0, 0.56), (x1, -0.30 - 0.14 * i)],
                   core.with_alpha(P.SWIRL_SPEC, 0.55 - 0.12 * i), lw(1.6), cap=False)

    # ---- 上浮气泡 ----
    for (bx, by, br) in [(-0.30, 0.34, 0.036), (0.26, 0.04, 0.030),
                         (-0.14, -0.26, 0.024), (0.40, -0.40, 0.020)]:
        c.circle(bx, by, br, core.with_alpha(P.SWIRL_SPEC, 0.70))
        c.circle(bx - br * 0.32, by - br * 0.32, br * 0.38, P.SWIRL_SPEC)

    # ---- 井沿受光棱 ----
    c.line([(-0.74, 0.74), (-0.52, 0.50), (0.0, 0.44), (0.52, 0.50), (0.74, 0.74)],
           core.mix(P.REEF_SPEC, P.SWIRL_LIGHT, 0.45), lw(2.2))

    # ---- 整体冷光晕（往下收，别糊到格子底边）----
    halo = c.poly_mask([(-0.50, 0.80), (0.50, 0.80), (0.70, -1.02), (-0.70, -1.02)])
    halo = halo.filter(ImageFilter.GaussianBlur(9))
    halo = ImageChops.multiply(halo, vgrad(c, 0.88, -0.40, 30, 255))
    c.glow(halo, P.SWIRL_LIGHT, 0.30)
    return c.finish()


# ===========================================================================
# stairs_down —— 向下沉的暗流
# ===========================================================================
def draw_stairs_down():
    """礁石洞口 + **向下收拢的暗漏斗**。

    与 stairs_up 正好是镜像思路：光锥上宽下窄 → 这里上宽下窄**但是暗的**，
    底部收成一个黑洞。再加三道向下的箭头纹（chevron），方向绝不会读错。
    """
    c = Canvas()

    # ---- 外圈礁石（洞口在一圈礁石中间）----
    c.ellipse(0.0, 0.02, 0.94, 0.90, P.REEF_SEAM)
    c.ellipse(0.0, -0.02, 0.90, 0.86, P.REEF_DARK)
    c.ellipse(0.0, -0.06, 0.82, 0.78, P.REEF_BASE)
    # 左上受光弧 / 右下暗弧：一次就把「凹进去」讲清楚
    c.arc(0.0, -0.06, 0.78, 0.74, 184, 272,
          core.mix(P.REEF_LIGHT, P.REEF_SPEC, 0.40), lw(3.0))
    c.arc(0.0, -0.06, 0.78, 0.74, 16, 112,
          core.mix(P.REEF_DARK, P.SEA_SHADOW, 0.50), lw(2.8))

    # ---- 漏斗：上宽下窄，一层层压暗 ----
    rim = c.ellipse_mask(0.0, -0.06, 0.72, 0.68)
    c.paint(rim, P.CURRENT_LIGHT)
    layers = [(0.62, 0.58, 0.30), (0.50, 0.46, 0.55), (0.38, 0.34, 0.78)]
    for (rx, ry, mixv) in layers:
        c.paint(c.ellipse_mask(0.0, -0.02, rx, ry),
                core.mix(P.CURRENT_LIGHT, P.CURRENT_BASE, mixv))
    c.paint(c.ellipse_mask(0.0, 0.02, 0.26, 0.22), P.CURRENT_BASE)
    c.paint(c.ellipse_mask(0.0, 0.04, 0.15, 0.12), P.CURRENT_DARK)
    c.paint(c.ellipse_mask(0.0, 0.06, 0.08, 0.06), P.SEA_SHADOW)   # 洞底：全黑

    # ---- 内旋的水流（细弧线 = 被往下吸）----
    for k in range(3):
        pts = []
        for i in range(20):
            t = i / 19.0
            a = math.radians(k * 120 + 330 * t)
            rr = 0.64 * (1.0 - 0.70 * t)
            pts.append((rr * math.cos(a), -0.02 + rr * math.sin(a) * 0.94))
        c.line(pts, core.with_alpha(P.CURRENT_RIM, 0.66 - 0.13 * k), lw(1.5), cap=False)

    # ---- 向下的箭头状水流纹（chevron）：最强的「下行」提示 ----
    for (cy, hw, al) in [(-0.34, 0.42, 0.55), (0.10, 0.30, 0.70), (0.44, 0.18, 0.85)]:
        c.line([(-hw, cy - 0.09), (0.0, cy + 0.09), (hw, cy - 0.09)],
               core.with_alpha(P.CURRENT_RIM, al), lw(1.8), cap=False)

    # ---- 下沉的气泡（向下拖尾 = 被吸下去）----
    for (bx, by, br, tail) in [(-0.34, -0.20, 0.030, 0.11),
                               (0.30, 0.06, 0.026, 0.10),
                               (0.04, -0.40, 0.022, 0.08)]:
        c.line([(bx, by - tail), (bx, by + tail * 0.70)],
               core.with_alpha(P.CURRENT_RIM, 0.40), lw(1.2), cap=False)
        c.circle(bx, by, br, core.with_alpha(P.CURRENT_RIM, 0.60))
        c.circle(bx - br * 0.30, by - br * 0.30, br * 0.32, P.SWIRL_SPEC)

    # ---- 洞口外沿的一圈冷水反光 ----
    g = c.ellipse_mask(0.0, 0.0, 0.88, 0.84)
    g = ImageChops.subtract(g, c.ellipse_mask(0.0, 0.0, 0.76, 0.72))
    g = g.filter(ImageFilter.GaussianBlur(6))
    c.glow(g, P.CURRENT_RIM, 0.14)
    return c.finish()


# ===========================================================================
# 门（黄 / 蓝 / 红）—— 珊瑚门框 + 双扇贝壳门 + 珍珠锁
# ===========================================================================
def _shell_colors(level):
    if level == 1:
        return (P.SHELL_Y_DARK, P.SHELL_Y_BASE, P.SHELL_Y_LIGHT, P.SHELL_Y_SPEC)
    if level == 2:
        return (P.SHELL_B_DARK, P.SHELL_B_BASE, P.SHELL_B_LIGHT, P.SHELL_B_SPEC)
    return (P.SHELL_R_DARK, P.SHELL_R_BASE, P.SHELL_R_LIGHT, P.SHELL_R_SPEC)


def draw_door(level):
    """level 1/2/3 → 黄 / 蓝 / 红。

    三色一眼可分靠**两条冗余通道**：
      * 色相拉开（金 #ffd166 / 蓝 #5aa9ff / 红 #ff5d6c）；
      * 门楣上的珍珠数 = 等级（1/2/3 颗），灰度或色盲下也分得开。
    门扇是「一只大扇贝从中间掰开」的两半，所以两扇的贝棱在门缝处对称收拢。
    """
    dark, base, light, spec = _shell_colors(level)
    c = Canvas()

    # ---- 礁石门框 ----
    c.poly(arch_pts(-0.94, -0.94, 0.94, 0.94, n=34), P.REEF_DARK)
    c.poly(arch_pts(-0.90, -0.90, 0.90, 0.92, n=34), P.REEF_BASE)
    # 左柱受光、右柱压暗
    c.poly([(-0.90, 0.92), (-0.74, 0.92), (-0.74, -0.44), (-0.90, -0.44)],
           core.mix(P.REEF_BASE, P.REEF_LIGHT, 0.70))
    c.poly([(0.90, 0.92), (0.78, 0.92), (0.78, -0.46), (0.90, -0.46)],
           core.mix(P.REEF_DARK, P.REEF_BASE, 0.45))
    # 门框上的珊瑚生长（门框与门板的冷暖对比就靠它）
    _coral(c, -0.86, -0.56, 0.115, 7)
    _coral(c, 0.87, -0.14, 0.095, 9)
    # 拱顶石
    c.poly([(-0.15, -0.97), (0.15, -0.97), (0.11, -0.70), (-0.11, -0.70)],
           core.mix(P.REEF_LIGHT, P.REEF_SPEC, 0.35))

    # ---- 门洞（暗槽，让门板「嵌进去」）----
    opening = c.poly_mask(arch_pts(-0.72, -0.74, 0.72, 0.90, n=32))
    c.paint(opening, P.INK)

    # ---- 一颗扇贝掰成两半：左扇 / 右扇 ----
    leaf = c.poly_mask(arch_pts(-0.68, -0.70, 0.68, 0.88, n=32))
    left_region = ImageChops.multiply(leaf, c.rect_mask(-1.0, -1.0, 0.006, 1.0))
    right_region = ImageChops.multiply(leaf, c.rect_mask(-0.006, -1.0, 1.0, 1.0))

    umbo = (0.0, 0.90)                    # 伞顶在两扇中间的下方
    scallop(c, umbo, 2.30, -186, -90, 5, dark, base, light, spec,
            region=left_region, rib_w=1.4)
    scallop(c, umbo, 2.30, -90, 6, 5, dark, base, light, spec,
            region=right_region, rib_w=1.4)

    # ---- 中缝：一条暗线 + 左扇的亮棱（掰开的贝壳缝）----
    c.poly([(-0.026, 0.90), (0.026, 0.90), (0.026, -0.60), (-0.026, -0.60)],
           core.mix(P.INK, dark, 0.30))
    c.line([(-0.034, 0.86), (-0.034, -0.50)], core.mix(dark, P.INK, 0.35), lw(1.5), cap=False)

    # ---- 门框内沿的一道亮边：把门板从暗槽里「提」出来 ----
    c.line(arch_pts(-0.70, -0.72, 0.70, 0.885, n=32),
           core.with_alpha(P.REEF_SPEC, 0.30), lw(1.2), cap=False)

    # ---- 珍珠锁（门的心脏：必须一眼看到）----
    ly = 0.20
    c.circle(0.0, ly, 0.255, P.INK)                       # 锁座暗环
    c.circle(0.0, ly, 0.222, P.COIN_DARK)                 # 金贝座
    c.circle(0.0, ly, 0.196, P.COIN_BASE)
    c.circle(-0.055, ly - 0.060, 0.070, P.COIN_LIGHT)     # 金属高光
    # 珍珠本体
    c.circle(0.0, ly, 0.150, P.PEARL_DARK)
    c.circle(0.0, ly - 0.012, 0.132, P.PEARL_BASE)
    c.circle(-0.045, ly - 0.052, 0.062, P.PEARL_LIGHT)
    c.circle(-0.058, ly - 0.066, 0.026, P.PEARL_SPEC)
    c.ellipse(0.030, ly + 0.055, 0.058, 0.036, P.PEARL_SHEEN)  # 贝母虹彩
    # 锁孔（珍珠上刻出的钥匙孔）
    c.circle(0.0, ly - 0.012, 0.040, P.INK)
    c.poly([(-0.020, ly - 0.004), (0.020, ly - 0.004),
            (0.036, ly + 0.070), (-0.036, ly + 0.070)], P.INK)

    # ---- 门楣珍珠：颗数 = 等级（第二识别通道）----
    for i in range(level):
        gx = (i - (level - 1) / 2.0) * 0.26
        gy = -0.815
        c.circle(gx, gy, 0.076, P.INK)
        c.circle(gx, gy, 0.062, spec)
        c.circle(gx - 0.016, gy - 0.018, 0.026, P.PEARL_SPEC)
    return c.finish()


# ===========================================================================
# exit —— 通往海面的光之漩涡
# ===========================================================================
def draw_exit():
    """一个正面的大漩涡，越靠中心越亮 = 海面的光。

    与 stairs_up / stairs_down 的区分：这两个都是**石井口**（有礁石圈、纵向光锥），
    exit 是**一座发光的拱形门**：拱形剪影 + 门内漩涡 + 向上冲出海面的光柱。
    三者形状分别是「竖锥 / 圆洞 / 拱门」，绝不混淆。
    """
    c = Canvas()

    # ---- 拱形门框（珊瑚礁）----
    c.poly(arch_pts(-0.90, -0.92, 0.90, 0.94, n=34), P.SURFACE_DARK)
    c.poly(arch_pts(-0.84, -0.86, 0.84, 0.92, n=34), P.REEF_BASE)
    c.poly([(-0.84, 0.92), (-0.70, 0.92), (-0.70, -0.40), (-0.84, -0.40)],
           core.mix(P.REEF_BASE, P.REEF_LIGHT, 0.72))
    c.poly([(0.84, 0.92), (0.74, 0.92), (0.74, -0.42), (0.84, -0.42)],
           core.mix(P.REEF_DARK, P.REEF_BASE, 0.45))

    # ---- 门洞：漩涡铺满整个拱内（不是一个小圆盘 + 一根管子）----
    hole = c.poly_mask(arch_pts(-0.66, -0.74, 0.66, 0.90, n=32))
    c.paint(hole, P.SURFACE_DARK)
    cx, cy = 0.0, 0.24

    # 漩涡盘：扁椭圆的一圈圈，**占满门洞宽度**，越往中心越亮
    for (rx, ry, col) in [(0.66, 0.72, P.SURFACE_DARK),
                          (0.56, 0.60, P.SURFACE_BASE),
                          (0.45, 0.47, core.mix(P.SURFACE_BASE, P.SURFACE_LIGHT, 0.55)),
                          (0.33, 0.34, P.SURFACE_LIGHT),
                          (0.21, 0.22, core.mix(P.SURFACE_LIGHT, P.SURFACE_SPEC, 0.60))]:
        c.paint(Canvas.clip(c.ellipse_mask(cx, cy, rx, ry), hole), col)

    # 漩涡臂：3 条收进去的螺旋（粗一点，48px 下才看得见「在转」）
    for k in range(3):
        pts = []
        for i in range(22):
            t = i / 21.0
            a = math.radians(k * 120 + 330 * t)
            rr = 0.07 + 0.60 * t
            pts.append((cx + rr * math.cos(a) * 1.05, cy + rr * math.sin(a) * 0.86))
        c.paint(Canvas.clip(c.line_mask(pts, 2.6, cap=False), hole), P.SURFACE_LIGHT)
        c.paint(Canvas.clip(c.line_mask(pts, 1.2, cap=False), hole),
                core.mix(P.SURFACE_LIGHT, P.SURFACE_SPEC, 0.65))

    # 漩涡中心：最亮的海面光（一大团，不是针尖）
    c.paint(Canvas.clip(c.ellipse_mask(cx, cy, 0.20, 0.17), hole), P.SURFACE_SPEC)
    c.paint(Canvas.clip(c.ellipse_mask(cx, cy - 0.01, 0.11, 0.09), hole), P.PEARL_SPEC)

    # ---- 从漩涡往上冲出海面的光柱（窄而短，别糊成一根管子）----
    beam = c.poly_mask([(-0.15, 0.02), (0.15, 0.02), (0.26, -0.64), (-0.26, -0.64)])
    beam = beam.filter(ImageFilter.GaussianBlur(2.4))
    c.paint(Canvas.clip(beam, hole), core.with_alpha(P.SURFACE_LIGHT, 0.42))

    # ---- 拱内放射光芒（4 道短芒，从中心往外）----
    for i in range(4):
        a = math.radians(-90 + i * 45 - 22)
        r0, r1, w = 0.24, 0.52, 0.026
        px_, py_ = math.cos(a), math.sin(a) * 0.86
        nx, ny = -py_, px_
        m = c.poly_mask([(cx + px_ * r0 + nx * w * 0.4, cy + py_ * r0 + ny * w * 0.4),
                         (cx + px_ * r0 - nx * w * 0.4, cy + py_ * r0 - ny * w * 0.4),
                         (cx + px_ * r1 - nx * w * 1.7, cy + py_ * r1 - ny * w * 1.7),
                         (cx + px_ * r1 + nx * w * 1.7, cy + py_ * r1 + ny * w * 1.7)])
        c.paint(Canvas.clip(m, hole), core.with_alpha(P.SURFACE_SPEC, 0.45))

    # ---- 向上浮去海面的气泡 ----
    for (bx, by, br) in [(-0.30, -0.34, 0.036), (0.24, -0.52, 0.028),
                         (0.06, -0.72, 0.022), (-0.14, -0.14, 0.026)]:
        c.paint(Canvas.clip(c.ellipse_mask(bx, by, br, br), hole),
                core.with_alpha(P.SURFACE_SPEC, 0.75))
        c.paint(Canvas.clip(c.ellipse_mask(bx - br * 0.30, by - br * 0.30,
                                           br * 0.38, br * 0.38), hole), P.PEARL_SPEC)

    # ---- 拱顶的拱心石 + 珊瑚生长 ----
    c.poly([(-0.13, -0.94), (0.13, -0.94), (0.10, -0.72), (-0.10, -0.72)],
           core.mix(P.REEF_LIGHT, P.REEF_SPEC, 0.40))
    _coral(c, -0.84, -0.48, 0.105, 11)
    _coral(c, 0.85, -0.10, 0.090, 13)

    # ---- 整体冷光晕（往下收，别糊到格子底边）----
    halo = c.poly_mask(arch_pts(-0.72, -0.76, 0.72, 0.92, n=30))
    halo = halo.filter(ImageFilter.GaussianBlur(9))
    halo = ImageChops.multiply(halo, vgrad(c, 0.94, -0.50, 25, 255))
    c.glow(halo, P.VORTEX_GLOW, 0.34)
    return c.finish()


# ===========================================================================
def build_all():
    return {
        "floor": draw_floor(),
        "wall": draw_wall(),
        "stairs_up": draw_stairs_up(),
        "stairs_down": draw_stairs_down(),
        "door_yellow": draw_door(1),
        "door_blue": draw_door(2),
        "door_red": draw_door(3),
        "exit": draw_exit(),
    }


if __name__ == "__main__":
    import os
    import time

    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.abspath(os.path.join(here, "..", ".."))
    out = os.path.join(root, "assets", "sprites")
    for name, img in build_all().items():
        core.save(img, name, out)
        print("  %-14s %s" % (name, img.size))

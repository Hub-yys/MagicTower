# -*- coding: utf-8 -*-
"""MagicTower 精灵绘制引擎。

设计要点（对应任务硬性要求）：

1. **4× 超采样**：所有图形画在 `SIZE*SS` 的画布上（96px 时为 384×384），
   最后 LANCZOS 降到 `SIZE`（96×96）。画布尺寸由 ``SIZE * SS`` 自动派生，
   改 ``SIZE`` 即可整体改规格。
2. **统一光照**：绘制阶段只平涂「固有色」。``finish()`` 时按整只精灵的包围盒
   统一烘焙一次光照 —— 垂直渐变（上亮下暗）+ 左上键光 + 顶部轮廓光。
   系数全部来自 :mod:`palette.LIGHT`，因此所有精灵的光源方向与明暗节奏一致。
3. **统一描边**：``finish()`` 取整幅 alpha 膨胀出外描边环，所有精灵同一线宽、
   同一墨色。
4. **禁止魔法颜色**：颜色只能从 palette 取。

坐标约定：绘制空间用 ``-1.0 .. +1.0`` 的规范化方框描述造型
（x 左→右，y 上→下），``p(v)`` 映射到像素。所有精灵共享同一套比例语言。
"""

from __future__ import annotations

import math
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import palette as P  # noqa: E402

# ---------------------------------------------------------------------------
# 全局规格
# ---------------------------------------------------------------------------
# 尺寸演进：48px → 64px（ART_STYLE_WHALE.md §3）→ 96px（用户反馈「角色太小、场景再大些」）。
# 这里只改**常量**，不动任何绘制逻辑 —— 所有造型都用 `-1.0..+1.0` 规范化坐标
# 描述，CENTER/UNIT 一改，所有图元自动按新画布铺开。
#
# ⚠️ 放大不等于细节自动变多：`Canvas.line(width=)` 与所有 `width` 类参数的单位是
#    **输出像素**（绝对值），必须用 terrain.lw() 换算，否则线会越放大越细。
#    同理，用规范化坐标写死的小尺寸（如 0.01）在更大的画布上反而更"小"，
#    这类亚像素细节会被 LANCZOS 直接吃掉 —— 要用 terrain.outpx() 按输出像素给。
SIZE = 96             # 最终输出边长
SS = 4                # 超采样倍数（保持 4×：384 画布 → 96 输出）
CANVAS = SIZE * SS     # 384
CENTER = CANVAS / 2.0
UNIT = CANVAS / 2.0    # 规范化 1.0 对应的像素数（192）

# 描边宽度（**输出像素**，内部乘 SS）。
# 等比原则：描边始终占画布宽的约 2.19%（= 48px 时代的 1.05/48）。
#   48px → 1.05    64px → 1.40    96px → 2.10
# 这样无论尺寸怎么变，全套精灵的描边视觉粗细都是同一个量级。
OUTLINE_W = 2.10
TILE_OUTLINE_W = 1.85


# ---------------------------------------------------------------------------
# 颜色工具
# ---------------------------------------------------------------------------
def _c(color):
    """palette 颜色（可含 alpha）→ (r, g, b, a)。"""
    if isinstance(color, tuple):
        return tuple(color) + (255,) * (4 - len(color)) if len(color) < 4 else tuple(color)
    s = color.lstrip("#")
    if len(s) == 6:
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), 255)
    if len(s) == 8:
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), int(s[6:8], 16))
    raise ValueError("bad color %r" % (color,))


def mix(c1, c2, t):
    a, b = _c(c1), _c(c2)
    t = clamp01(t)
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(4))


def scale_color(c, f):
    r, g, b, a = _c(c)
    return (max(0, min(255, int(round(r * f)))),
            max(0, min(255, int(round(g * f)))),
            max(0, min(255, int(round(b * f)))), a)


def with_alpha(c, a):
    r, g, b, _ = _c(c)
    return (r, g, b, max(0, min(255, int(round(a * 255)))))


def lerp(a, b, t):
    return a + (b - a) * t


def clamp01(x):
    return 0.0 if x < 0.0 else (1.0 if x > 1.0 else x)


def const_l(v, size):
    return Image.new("L", size, max(0, min(255, int(round(v)))))


# ---------------------------------------------------------------------------
# 光照模型（全精灵共用）
# ---------------------------------------------------------------------------
def shade_at(tx, ty, vertical_lo=None, key_strength=None):
    """局部坐标 (0..1) 处的明度系数（≤1，供乘法使用）。"""
    lo = P.LIGHT["vertical_lo"] if vertical_lo is None else vertical_lo
    ks = P.LIGHT["key_strength"] if key_strength is None else key_strength
    vert = lerp(1.0, lo, clamp01(ty))
    kdx, kdy = P.LIGHT["key_dir"]
    lx, ly = tx * 2.0 - 1.0, ty * 2.0 - 1.0
    dot = (lx * kdx + ly * kdy) / (abs(kdx) + abs(kdy))     # -1..1
    key = 1.0 - ks * (0.5 - 0.5 * dot)
    return max(0.0, vert * key)


def shade_map(size, bbox, vertical_lo=None, key_strength=None):
    """明暗图：把渐变按 bbox 归一化，铺回整幅画布。

    ``vertical_lo`` / ``key_strength`` 可覆盖全局系数（地形 tile 传 1.0 / 0.0
    得到完全平坦的光照，避免相邻格子拼出横向暗带）。
    """
    lo = P.LIGHT["vertical_lo"] if vertical_lo is None else vertical_lo
    ks = P.LIGHT["key_strength"] if key_strength is None else key_strength
    x0, y0, x1, y1 = bbox
    w = max(1, x1 - x0)
    h = max(1, y1 - y0)
    sub = Image.new("L", (w, h), 0)
    px = sub.load()
    for y in range(h):
        ty = y / max(1, h - 1)
        for x in range(w):
            px[x, y] = int(round(shade_at(x / max(1, w - 1), ty, lo, ks) * 255))
    full = Image.new("L", (size, size), 255)
    full.paste(sub, (x0, y0))
    return full


def rim_map(size, bbox, band):
    """顶部轮廓光强度图：在 bbox 顶部 band 高度内由强衰减到 0。"""
    x0, y0, x1, y1 = bbox
    h = max(1, y1 - y0)
    band_px = max(1.0, h * band)
    img = Image.new("L", (size, size), 0)
    px = img.load()
    for y in range(size):
        t = (y - y0) / band_px
        v = 0 if t >= 1.0 else int(round(255 * (1.0 - t) ** 1.6))
        if v <= 0:
            continue
        for x in range(size):
            px[x, y] = v
    return img


# ---------------------------------------------------------------------------
# 画布
# ---------------------------------------------------------------------------
class Canvas:
    """192×192 绘制画布：绘制阶段平涂固有色，finish() 统一烘焙光照与描边。"""

    def __init__(self, size=CANVAS):
        self.size = size
        self.img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        # 不参与描边的图层（接触阴影等）。它们跟着成品一起输出，
        # 但不能算进描边膨胀的 alpha 里 —— 否则贴地的阴影会把描边环
        # 一直推到画布底边，被硬切出一道断口。
        self.ghost = Image.new("RGBA", (size, size), (0, 0, 0, 0))

    def paint_ghost(self, mask, color):
        """画到 ghost 层：贴地阴影这类不该被描边包围的元素。"""
        if mask is None:
            return None
        r, g, b, a0 = _c(color)
        layer = Image.merge("RGBA", (
            const_l(r, mask.size), const_l(g, mask.size), const_l(b, mask.size),
            ImageChops.multiply(mask, const_l(a0, mask.size)),
        ))
        self.ghost = Image.alpha_composite(self.ghost, layer)
        return mask

    # -- 坐标 ------------------------------------------------------------
    def p(self, v):
        return CENTER + v * UNIT

    def pp(self, vx, vy):
        return (self.p(vx), self.p(vy))

    # -- 上色 ------------------------------------------------------------
    def paint(self, mask, color):
        """把一个 'L' 遮罩平涂成 color 并合成。"""
        if mask is None:
            return None
        r, g, b, a0 = _c(color)
        layer = Image.merge("RGBA", (
            const_l(r, mask.size), const_l(g, mask.size), const_l(b, mask.size),
            ImageChops.multiply(mask, const_l(a0, mask.size)),
        ))
        self.img = Image.alpha_composite(self.img, layer)
        return mask

    def glow(self, mask, color, strength=1.0):
        """自发光：把 color 以 screen 方式提亮（火焰 / 符文 / 灵光）。"""
        if mask is None:
            return None
        m = mask.point(lambda v: int(v * strength)) if strength < 1.0 else mask
        cur = self.img.split()
        r, g, b, _ = _c(color)
        out = []
        for i, ch in enumerate((r, g, b)):
            src = ImageChops.multiply(const_l(ch, m.size), m)
            out.append(ImageChops.screen(cur[i], src))
        alpha = ImageChops.lighter(cur[3], m)
        self.img = Image.merge("RGBA", (out[0], out[1], out[2], alpha))
        return mask

    # -- 图元 ------------------------------------------------------------
    def _mask(self):
        return Image.new("L", (self.size, self.size), 0)

    def ellipse(self, cx, cy, rx, ry, color, blur=0.0):
        mask = self._mask()
        ImageDraw.Draw(mask).ellipse(
            [self.p(cx - rx), self.p(cy - ry), self.p(cx + rx), self.p(cy + ry)], fill=255)
        if blur:
            mask = mask.filter(ImageFilter.GaussianBlur(blur))
        return self.paint(mask, color)

    def circle(self, cx, cy, r, color, blur=0.0):
        return self.ellipse(cx, cy, r, r, color, blur)

    def ellipse_mask(self, cx, cy, rx, ry):
        mask = self._mask()
        ImageDraw.Draw(mask).ellipse(
            [self.p(cx - rx), self.p(cy - ry), self.p(cx + rx), self.p(cy + ry)], fill=255)
        return mask

    def rect(self, x0, y0, x1, y1, color, radius=0.0, blur=0.0):
        mask = self._mask()
        d = ImageDraw.Draw(mask)
        box = [self.p(x0), self.p(y0), self.p(x1), self.p(y1)]
        if radius > 0:
            d.rounded_rectangle(box, radius=radius * UNIT, fill=255)
        else:
            d.rectangle(box, fill=255)
        if blur:
            mask = mask.filter(ImageFilter.GaussianBlur(blur))
        return self.paint(mask, color)

    def rect_mask(self, x0, y0, x1, y1, radius=0.0):
        mask = self._mask()
        d = ImageDraw.Draw(mask)
        box = [self.p(x0), self.p(y0), self.p(x1), self.p(y1)]
        if radius > 0:
            d.rounded_rectangle(box, radius=radius * UNIT, fill=255)
        else:
            d.rectangle(box, fill=255)
        return mask

    def poly(self, pts, color, blur=0.0):
        mask = self.poly_mask(pts)
        if blur:
            mask = mask.filter(ImageFilter.GaussianBlur(blur))
        return self.paint(mask, color)

    def poly_mask(self, pts):
        mask = self._mask()
        ImageDraw.Draw(mask).polygon([(self.p(x), self.p(y)) for x, y in pts], fill=255)
        return mask

    def line(self, pts, color, width, closed=False, blur=0.0, cap=True):
        mask = self.line_mask(pts, width, closed, cap)
        if blur:
            mask = mask.filter(ImageFilter.GaussianBlur(blur))
        return self.paint(mask, color)

    def line_mask(self, pts, width, closed=False, cap=True):
        mask = self._mask()
        xy = [(self.p(x), self.p(y)) for x, y in pts]
        if closed:
            xy = xy + [xy[0]]
        d = ImageDraw.Draw(mask)
        w = max(1, int(round(width * SS)))
        d.line(xy, fill=255, width=w, joint="curve")
        if cap:
            for (x, y) in (xy[0], xy[-1]):
                d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=255)
        return mask

    def stroke_ellipse(self, cx, cy, rx, ry, color, width):
        mask = self._mask()
        ImageDraw.Draw(mask).ellipse(
            [self.p(cx - rx), self.p(cy - ry), self.p(cx + rx), self.p(cy + ry)],
            outline=255, width=max(1, int(round(width * SS))))
        return self.paint(mask, color)

    def arc(self, cx, cy, rx, ry, a0, a1, color, width):
        mask = self._mask()
        ImageDraw.Draw(mask).arc(
            [self.p(cx - rx), self.p(cy - ry), self.p(cx + rx), self.p(cy + ry)],
            a0, a1, fill=255, width=max(1, int(round(width * SS))))
        return self.paint(mask, color)

    # -- 遮罩运算 --------------------------------------------------------
    @staticmethod
    def union(*masks):
        out = masks[0]
        for m in masks[1:]:
            out = ImageChops.lighter(out, m)
        return out

    @staticmethod
    def cut(mask, other):
        return ImageChops.subtract(mask, other)

    @staticmethod
    def clip(mask, region):
        return ImageChops.multiply(mask, region)

    # -- 收尾 ------------------------------------------------------------
    def finish(self, outline_w=OUTLINE_W, tile=False, light=True, rim_band=None,
               vertical_lo=None, rim=True, key_strength=None, fit=True):
        """统一光照 → 统一描边 → LANCZOS 降采样到 core.SIZE。

        部分参数可逐精灵微调（例如地形 tile 需要**完全平**的光照，
        否则相邻格子拼起来会出现横向明暗接缝）：
          * ``vertical_lo`` 覆盖全局垂直渐变底部系数
          * ``key_strength`` 覆盖键光强度
          * ``rim``/``rim_band`` 关闭或调整顶部轮廓光
          * ``fit`` 自动把内容缩进安全区（见下）
        注意：默认值全取自 :mod:`palette`，各精灵只在**明确需要**时才覆盖。

        ``fit`` 安全网：描边环会向外再占 ``outline_w * SS`` 像素，若主体自身
        已经画到画布边缘，描边就会被硬切出断口（塔主的王冠、兽人的斧刃都栽过）。
        这里在烘焙前量一次 bbox，超出安全区就整体等比缩进来 —— 保证任何精灵
        都不会被裁。地形 tile 传 ``fit=False``（它们本来就该铺满）。
        """
        size = self.size
        img = self.img
        bbox = img.getchannel("A").getbbox()
        if bbox is None:
            return img.resize((SIZE, SIZE), Image.LANCZOS)

        # ---- 0) 安全区自适应 ----
        if fit:
            pad = int(math.ceil(outline_w * SS)) + 1
            avail = size - pad * 2
            bw, bh = bbox[2] - bbox[0], bbox[3] - bbox[1]
            if bw > avail or bh > avail:
                scale = min(avail / float(bw), avail / float(bh))
                nw, nh = max(1, int(round(size * scale))), max(1, int(round(size * scale)))
                shrunk = img.resize((nw, nh), Image.LANCZOS)
                img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
                img.alpha_composite(shrunk, ((size - nw) // 2, (size - nh) // 2))
                bbox = img.getchannel("A").getbbox()
                if bbox is None:
                    return img.resize((SIZE, SIZE), Image.LANCZOS)

        # ---- 1) 统一光照 ----
        if light:
            r, g, b, a = img.split()
            sh = shade_map(size, bbox, vertical_lo, key_strength)
            lit = [ImageChops.multiply(ch, sh) for ch in (r, g, b)]
            if rim:
                band = P.LIGHT["rim_band"] if rim_band is None else rim_band
                rm = ImageChops.multiply(a, rim_map(size, bbox, band))
                rm = rm.filter(ImageFilter.GaussianBlur(1.4))
                rm = ImageChops.multiply(rm, a)
                rc = _c(P.LIGHT["rim_color"])
                lit = [ImageChops.screen(
                    lit[i], ImageChops.multiply(const_l(rc[i], (size, size)), rm))
                    for i in range(3)]
            img = Image.merge("RGBA", (lit[0], lit[1], lit[2], a))

        # ---- 2) 统一描边（画在主体之下；只围绕 img，不含 ghost 层）----
        if outline_w > 0:
            alpha = img.getchannel("A")
            rad = outline_w * SS
            blurred = alpha.filter(ImageFilter.GaussianBlur(rad * 0.9))
            dilated = blurred.point(lambda v: 255 if v > 58 else 0)
            ring = ImageChops.subtract(dilated, alpha)
            ring = ring.filter(ImageFilter.MaxFilter(3))
            ring = ring.filter(ImageFilter.GaussianBlur(0.7))
            ring = ImageChops.multiply(ring, ImageChops.invert(alpha))
            ink = _c(P.INK)
            ink_layer = Image.merge("RGBA", (
                const_l(ink[0], (size, size)), const_l(ink[1], (size, size)),
                const_l(ink[2], (size, size)), ring))
            img = Image.alpha_composite(ink_layer, img)

        # ---- 3) 合上 ghost 层（接触阴影压在描边之下）----
        if self.ghost.getchannel("A").getbbox() is not None:
            img = Image.alpha_composite(self.ghost, img)

        small = img.resize((SIZE, SIZE), Image.LANCZOS)
        return small if tile else clean_edges(small)


def clean_edges(img, cutoff=3):
    """抹掉 LANCZOS 残留的极低 alpha 雾边（「白边 / 糊边」的主因）。"""
    r, g, b, a = img.split()
    a = a.point(lambda v: 0 if v < cutoff else v)
    return Image.merge("RGBA", (r, g, b, a))


# ---------------------------------------------------------------------------
# 造型工具
# ---------------------------------------------------------------------------
def circle_pts(cx, cy, r, n=48, ry=None, phase=0.0):
    ry = r if ry is None else ry
    return [(cx + r * math.cos(phase + 2 * math.pi * i / n),
             cy + ry * math.sin(phase + 2 * math.pi * i / n)) for i in range(n)]


def star_pts(cx, cy, r_out, r_in, n=5, phase=-math.pi / 2):
    pts = []
    for i in range(n * 2):
        r = r_out if i % 2 == 0 else r_in
        a = phase + math.pi * i / n
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def bezier(p0, p1, p2, n=20):
    return [((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t ** 2 * p2[0],
             (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t ** 2 * p2[1])
            for t in [i / n for i in range(n + 1)]]


def save(img, name, outdir):
    os.makedirs(outdir, exist_ok=True)
    path = os.path.join(outdir, name + ".png")
    img.save(path, "PNG", optimize=True)
    return path

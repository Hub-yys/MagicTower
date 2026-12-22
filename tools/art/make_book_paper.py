"""书页纸面贴图：整块 6×5 格盘一张（128px/格），页面按格取自己的那一块。

为什么是一整张而不是每页一张：页是网格对齐的俄罗斯方块，逐格取贴图区域
（`draw_texture_rect_region`）就能让同一张页的纸面**跨格连续**，而不同页取到
的是大纸上的不同位置 —— 天然每页纹理不一样，又不用为每张页存图。

颜色留成偏冷的近白：书页最终的色相由 `book_panel.gd` 里的 PAGE_TINTS（深海色）乘上去，
所以这里只负责"纸的质感"，不负责颜色。纸感靠这几层叠出来：
云斑（放久了的深浅）+ 细颗粒 + 纤维 + 杂质点 + 横向帘纹 + 水渍圈。
水纹焦散刻意只留一点点 —— 它读起来是"水"不是"纸"。

跑法：python tools/art/make_book_paper.py
输出：assets/sprites/book_paper.png（768×640）
"""

import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

CELL = 128
COLS, ROWS = 6, 5
W, H = CELL * COLS, CELL * ROWS
NEUTRAL = 128


def _smooth(rng, sigma, amp):
    """高斯模糊后的噪声，均值 0、标准差 1，再乘 amp。"""
    n = rng.normal(0.0, 1.0, (H, W))
    lo, hi = n.min(), n.max()
    img = Image.fromarray(((n - lo) / (hi - lo) * 255).astype(np.uint8))
    img = img.filter(ImageFilter.GaussianBlur(sigma))
    a = np.asarray(img).astype(np.float32) / 255.0
    return (a - a.mean()) / (a.std() + 1e-6) * amp


def _layer(draw_fn, blur):
    """画一张以 NEUTRAL 为中性的灰度层，返回 -1..1 的偏移量。"""
    img = Image.new("L", (W, H), NEUTRAL)
    draw_fn(ImageDraw.Draw(img))
    if blur > 0:
        img = img.filter(ImageFilter.GaussianBlur(blur))
    return (np.asarray(img).astype(np.float32) - NEUTRAL) / 255.0


def build():
    rng = np.random.default_rng(20261212)

    v = np.full((H, W), 0.88, np.float32)
    v += _smooth(rng, 70, 0.032)      # 大块云斑：纸放久了的那种深浅
    v += _smooth(rng, 22, 0.020)
    v += _smooth(rng, 6, 0.012)
    v += rng.normal(0.0, 0.020, (H, W)).astype(np.float32)   # 细颗粒

    # 横向帘纹：手工纸抄纸网上留下的那一道道平行细纹，行距带一点随机
    yy = np.arange(H, dtype=np.float32)
    laid = np.sin(yy * (2.0 * np.pi / 7.0) + _smooth(rng, 40, 1.0)[:, 0] * 0.6)
    v += (laid * 0.012)[:, None]

    # 水纹焦散：两层平滑噪声过零的地方连成一片细亮带。
    # 强度刻意压得很低 —— 纸要靠颗粒和纤维读出来，焦散太重就变成玻璃了。
    n1 = _smooth(rng, 24, 1.0)
    n2 = _smooth(rng, 11, 1.0)
    caustic = np.exp(-(n1 / 0.17) ** 2) * 0.65 \
        + np.exp(-((n1 + n2 * 0.7) / 0.22) ** 2) * 0.35
    v += caustic * 0.035

    def fibers(d):
        for _ in range(2400):
            x, y = rng.uniform(0, W), rng.uniform(0, H)
            ang = rng.uniform(0, np.pi)
            ln = rng.uniform(5, 30)
            tone = 255 if rng.random() < 0.55 else 0
            d.line([(x, y), (x + np.cos(ang) * ln, y + np.sin(ang) * ln)],
                   fill=tone, width=1)

    v += _layer(fibers, 0.6) * 0.13

    def specks(d):
        # 纸浆里没打散的杂质：一个个小点
        for _ in range(700):
            x, y = rng.uniform(0, W), rng.uniform(0, H)
            r = rng.uniform(0.6, 1.8)
            tone = 255 if rng.random() < 0.35 else 0
            d.ellipse([x - r, y - r, x + r, y + r], fill=tone)

    v += _layer(specks, 0.5) * 0.16

    def rings(d):
        # 水渍圈：泡过水又干掉的地方会留一圈边
        for _ in range(5):
            cx, cy = rng.uniform(0, W), rng.uniform(0, H)
            rx, ry = rng.uniform(36, 96), rng.uniform(28, 78)
            d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], outline=70, width=3)

    v += _layer(rings, 2.4) * 0.13

    def stains(d):
        for _ in range(6):
            cx, cy = rng.uniform(0, W), rng.uniform(0, H)
            rx, ry = rng.uniform(30, 90), rng.uniform(24, 70)
            d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=96)

    v += _layer(stains, 34) * 0.08

    v = np.clip(v, 0.0, 1.0)
    cool = np.array([0.94, 0.99, 1.0], np.float32)
    rgb = np.clip(v[..., None] * cool, 0.0, 1.0)
    return Image.fromarray((rgb * 255).astype(np.uint8), "RGB")


if __name__ == "__main__":
    out = os.path.join(os.path.dirname(__file__), "..", "..", "assets",
                       "sprites", "book_paper.png")
    img = build()
    img.save(out)
    print("wrote", os.path.normpath(out), img.size)

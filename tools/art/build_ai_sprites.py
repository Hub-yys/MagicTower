# -*- coding: utf-8 -*-
"""把 AI 生成的原图（tools/art/ai_src/）加工成游戏用的精灵。

    py tools/art/build_ai_sprites.py

做四件事：
  1. 抠掉纯色底（AI 出图带纯色背景，不是真透明）；
  2. 裁到主体包围盒 —— 顺带把右下角的「AI生成」水印裁掉（水印在主体之外）；
  3. 钥匙的蓝 / 红版由黄版**换色**得到，保证三把钥匙形状完全一致
     （分别生成三张的话，齿和贝壳的形状会飘，96px 下尤其明显）；
  4. 缩到 96×96（棋盘格）和 256×256（<name>_big，图鉴用）。

主体占画布的比例沿用旧资源（钥匙 ~86% 宽、宝箱 ~86% 宽），所以换图后
格子里的视觉大小不变。
"""

from __future__ import annotations

import os

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "ai_src")
OUT = os.path.join(os.path.dirname(os.path.dirname(HERE)), "assets", "sprites")

TILE = 96
BIG = 256
FILL = 0.86          # 主体占画布的边长比例（与旧 chest/key 一致）


def matte(img: Image.Image, tol_lo: float = 26.0, tol_hi: float = 84.0) -> Image.Image:
    """纯色底 → 透明。用「与背景色的距离」算软 alpha，再把边缘的底色反算掉。"""
    a = np.asarray(img.convert("RGB")).astype(np.float32)
    h, w, _ = a.shape
    border = np.concatenate([a[0], a[-1], a[:, 0], a[:, -1]])
    bg = np.median(border, axis=0)
    dist = np.sqrt(((a - bg) ** 2).sum(axis=2))
    alpha = np.clip((dist - tol_lo) / (tol_hi - tol_lo), 0.0, 1.0)
    # 反污染：p = fg*a + bg*(1-a)  →  fg = (p - bg*(1-a)) / a
    safe = np.maximum(alpha, 1e-4)[..., None]
    fg = np.clip((a - bg * (1.0 - alpha)[..., None]) / safe, 0.0, 255.0)
    out = np.dstack([fg, alpha * 255.0]).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


def crop_subject(img: Image.Image) -> Image.Image:
    """只留最大的一块连通主体。

    AI 出图右下角会带「AI生成」水印 —— 它是白字，抠底时会被当成主体留下，
    还会把包围盒撑大。文字与主体不相连，按连通块丢掉即可。
    """
    a = np.asarray(img.getchannel("A"))
    solid = a > 24
    seen = np.zeros_like(solid, dtype=bool)
    best: tuple[int, tuple[int, int, int, int]] = (0, (0, 0, 0, 0))
    h, w = solid.shape
    for y0 in range(h):
        for x0 in range(w):
            if not solid[y0, x0] or seen[y0, x0]:
                continue
            stack = [(y0, x0)]
            seen[y0, x0] = True
            area = 0
            bb = [x0, y0, x0, y0]
            while stack:
                y, x = stack.pop()
                area += 1
                bb[0], bb[1] = min(bb[0], x), min(bb[1], y)
                bb[2], bb[3] = max(bb[2], x), max(bb[3], y)
                for ny, nx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
                    if 0 <= ny < h and 0 <= nx < w and solid[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        stack.append((ny, nx))
            if area > best[0]:
                best = (area, tuple(bb))
    if best[0] == 0:
        return img
    x0, y0, x1, y1 = best[1]
    out = img.copy()
    mask = Image.new("L", img.size, 0)
    mask.paste(255, (x0, y0, x1 + 1, y1 + 1))
    out.putalpha(Image.fromarray(np.minimum(a, np.asarray(mask)), "L"))
    return out.crop((x0, y0, x1 + 1, y1 + 1))


def fit(img: Image.Image, size: int, fill: float = FILL) -> Image.Image:
    """等比缩放后居中放进 size×size，主体最长边占 fill。"""
    w, h = img.size
    k = (size * fill) / float(max(w, h))
    nw, nh = max(1, int(round(w * k))), max(1, int(round(h * k)))
    small = img.resize((nw, nh), Image.LANCZOS)
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    canvas.alpha_composite(small, ((size - nw) // 2, (size - nh) // 2))
    return canvas


def recolor(img: Image.Image, hue_deg: float, sat: float = 1.0, val: float = 1.0) -> Image.Image:
    """把黄钥匙整体换成指定色相；深色描边（低饱和 / 低明度）保持原样。"""
    arr = np.asarray(img.convert("RGBA")).astype(np.float32) / 255.0
    r, g, b, alpha = arr[..., 0], arr[..., 1], arr[..., 2], arr[..., 3]
    mx, mn = arr[..., :3].max(axis=2), arr[..., :3].min(axis=2)
    d = mx - mn
    # 只动「有色且偏暖」的像素 —— 描边是深海军蓝，色相在蓝区，不会被改。
    warm = (r >= g) & (g >= b) & (d > 0.10)
    v = mx * val
    s = np.where(mx > 1e-5, d / np.maximum(mx, 1e-5), 0.0) * sat
    s = np.clip(s, 0.0, 1.0)
    hh = hue_deg / 360.0
    i = np.floor(hh * 6.0)
    f = hh * 6.0 - i
    p = v * (1.0 - s)
    q = v * (1.0 - s * f)
    t = v * (1.0 - s * (1.0 - f))
    i_mod = int(i) % 6
    table = [(v, t, p), (q, v, p), (p, v, t), (p, q, v), (t, p, v), (v, p, q)][i_mod]
    nr = np.where(warm, table[0], r)
    ng = np.where(warm, table[1], g)
    nb = np.where(warm, table[2], b)
    out = np.dstack([nr, ng, nb, alpha])
    return Image.fromarray((np.clip(out, 0.0, 1.0) * 255.0).astype(np.uint8), "RGBA")


def save_pair(img: Image.Image, name: str) -> None:
    fit(img, TILE).save(os.path.join(OUT, name + ".png"))
    fit(img, BIG).save(os.path.join(OUT, name + "_big.png"))
    print("  %-12s ok" % name)


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    print("writing to", OUT)

    chest = crop_subject(matte(Image.open(os.path.join(SRC, "chest.png"))))
    save_pair(chest, "chest")

    key = crop_subject(matte(Image.open(os.path.join(SRC, "key_yellow.png"))))
    save_pair(key, "key_yellow")
    # 色相对齐三色门（door_yellow 43° / door_blue 210° / door_red 350°），
    # 蓝红压一点明度，否则纯 V=1 的蓝/红在深色地板上会发荧光。
    save_pair(recolor(key, 210.0, sat=1.05, val=0.90), "key_blue")
    save_pair(recolor(key, 350.0, sat=1.00, val=0.92), "key_red")


if __name__ == "__main__":
    main()

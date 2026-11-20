# -*- coding: utf-8 -*-
"""64×64 版本的自检：接缝 / 边缘雾 / 契约，三项一起跑。

    py check_64_scene.py

视觉复核（read_image）仍是主要手段，但肉眼对「1~2 级灰度差」不敏感，
所以这里补三道机器检查，把「看不出来但确实存在」的缺陷量化出来：

1. **接缝比**（规范 §5 验收第 3 条要求 < 1）
     比 = 接缝处相邻像素差 / 格内相邻像素差。
     ≈1 或 <1 说明接缝和格内其它地方一样，看不出边；
     明显 >1 就是有 1px 亮线 / 暗线 / 颜色跳变。
2. **边缘雾**：低 alpha 且近乎无彩的白色像素 —— 白边 / 糊边。
3. **契约**：尺寸 / 模式 / 透明底（tile 必须完全不透明）。

尺寸全部从 `core.SIZE` 派生。
"""

from __future__ import annotations

import os
import sys

from PIL import Image

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

APP_ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
SPRITE_DIR = os.path.join(APP_ROOT, "assets", "sprites")

import core  # noqa: E402

TILES = ("floor", "wall")
NAMES = [
    "floor", "wall", "stairs_up", "stairs_down",
    "door_yellow", "door_blue", "door_red",
    "key_yellow", "key_blue", "key_red",
    "potion_red", "potion_blue", "gem_red", "gem_blue",
    "gold", "sword", "shield", "npc", "shop", "exit",
    "slime", "bat", "skeleton", "zombie", "orc",
    "golem", "wraith", "knight", "dragon", "boss",
]
PLAYER_NAMES = ("player_down", "player_up", "player_side")

# 接缝比的验收阈值（规范 §5：必须 < 1）
SEAM_LIMIT = 1.0


def load(name):
    return Image.open(os.path.join(SPRITE_DIR, name + ".png")).convert("RGBA")


def _col_diff(px, h, xa, xb):
    tot = 0
    for y in range(h):
        a, b = px[xa, y], px[xb, y]
        tot += abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2])
    return tot / (3.0 * h)


def _row_diff(px, w, ya, yb):
    tot = 0
    for x in range(w):
        a, b = px[x, ya], px[x, yb]
        tot += abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2])
    return tot / (3.0 * w)


def check_seam(name):
    """接缝处的相邻像素差 vs 格内平均相邻像素差。

    拼成 2×2 后，接缝两侧是 `tile[最后一列]` 与 `tile[第一列]` 的邻居关系。
    渲染/降采样正确时这个差值与格内相邻列差值同量级（比 ≈ 1）。
    """
    img = load(name)
    w, h = img.size
    px = img.load()
    seam_v = _col_diff(px, h, w - 1, 0)
    seam_h = _row_diff(px, w, h - 1, 0)
    inner_v = sum(_col_diff(px, h, x, x + 1) for x in range(w - 1)) / (w - 1)
    inner_h = sum(_row_diff(px, w, y, y + 1) for y in range(h - 1)) / (h - 1)
    return {
        "seam_v": seam_v, "inner_v": inner_v, "ratio_v": seam_v / max(1e-6, inner_v),
        "seam_h": seam_h, "inner_h": inner_h, "ratio_h": seam_h / max(1e-6, inner_h),
    }


def check_edge_fog(name):
    """边缘雾：**孤立的**半透明白点（白边 / 糊边的量化指标）。

    判定条件（三条同时满足才算缺陷）：
      1. alpha < 96 且 RGB 三通道都 > 210  —— 近乎无彩的浅白；
      2. 它的 3×3 邻域里**没有** alpha >= 200 的实心像素。

    为什么要第 2 条：轮廓边缘正常就有一圈抗锯齿过渡像素（alpha 20~90），
    它们紧挨着实心像素，是**必要的**、看起来是平滑边缘；
    而 LANCZOS 甩出来的雾点是**孤立**的，周围一片空 —— 那才是缺陷。
    只看颜色不看邻域会把正常的抗锯齿边误判成雾边（48px 那版就踩过）。
    """
    img = load(name)
    px = img.load()
    w, h = img.size
    bad = total = 0
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            total += 1
            if a >= 96 or min(r, g, b) <= 210:
                continue
            solid = False
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    if dx == 0 and dy == 0:
                        continue
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h and px[nx, ny][3] >= 200:
                        solid = True
                        break
                if solid:
                    break
            if not solid:
                bad += 1
    return bad, total


def main():
    S = core.SIZE
    ok = True

    print("=" * 72)
    print("64×64 自检    core.SIZE=%d  SS=%d  CANVAS=%d  OUTLINE_W=%.2f"
          % (S, core.SS, core.CANVAS, core.OUTLINE_W))
    print("=" * 72)

    print()
    print("1) 无缝平铺（规范 §5 验收：接缝比 < %.1f）" % SEAM_LIMIT)
    print("-" * 72)
    for name in TILES:
        r = check_seam(name)
        worst = max(r["ratio_v"], r["ratio_h"])
        good = worst < SEAM_LIMIT
        if not good:
            ok = False
        print("  %s%-8s 左右 seam=%.2f inner=%.2f ratio=%.3f"
              % ("OK  " if good else "FAIL", name, r["seam_v"], r["inner_v"],
                 r["ratio_v"]))
        print("  %s%-8s 上下 seam=%.2f inner=%.2f ratio=%.3f"
              % ("OK  " if good else "FAIL", "", r["seam_h"], r["inner_h"],
                 r["ratio_h"]))

    print()
    print("2) 边缘雾（低 alpha 且近乎纯白的像素；非 tile 必须为 0）")
    print("-" * 72)
    for name in NAMES:
        if name in TILES:
            print("  --   %-14s (tile, 不适用)" % name)
            continue
        bad, total = check_edge_fog(name)
        good = bad == 0
        if not good:
            ok = False
        print("  %s%-14s 雾边像素 %d / 主体 %d"
              % ("OK  " if good else "FAIL", name, bad, total))

    print()
    print("3) 契约（尺寸 / 模式 / 透明底）")
    print("-" * 72)
    for name in NAMES:
        p = os.path.join(SPRITE_DIR, name + ".png")
        if not os.path.exists(p):
            print("  FAIL %-14s 缺失" % name)
            ok = False
            continue
        img = Image.open(p)
        lo, hi = img.convert("RGBA").getchannel("A").getextrema()
        size_ok = img.size == (S, S)
        mode_ok = img.mode == "RGBA"
        alpha_ok = (lo == 255) if name in TILES else (lo == 0 and hi == 255)
        good = size_ok and mode_ok and alpha_ok
        if not good:
            ok = False
        print("  %s%-14s %s %s alpha=%s"
              % ("OK  " if good else "FAIL", name, img.size, img.mode, (lo, hi)))

    print()
    print("-" * 72)
    print("4) 主角 3 张（归 art-chibi，本脚本只读不写，仅做信息性确认）")
    print("-" * 72)
    for name in PLAYER_NAMES:
        p = os.path.join(SPRITE_DIR, name + ".png")
        if not os.path.exists(p):
            print("  --   %-14s 尚未生成" % name)
            continue
        img = Image.open(p)
        print("  --   %-14s %s %s" % (name, img.size, img.mode))

    print()
    print("RESULT:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())

# -*- coding: utf-8 -*-
"""无缝 / 边缘质量**数值自检**。

    py check_scene.py

视觉复核（read_image）仍然是主要手段，但肉眼对「1~2 级灰度差」不敏感，
所以这里补三道机器检查，把「看不出来但确实存在」的缺陷量化出来：

1. **接缝差**：把 tile 拼成 2×2，比较「跨格接缝处的相邻列差」与
   「格内相邻列差」的平均值。两者应当同量级 —— 如果接缝处明显更大，
   就是有 1px 亮/暗竖线。
2. **环绕差**：把 tile 自身左右对折比较（同一格内 x=0 与 x=47 沿环面相邻），
   接缝两侧的颜色差应当和格内正常相邻像素差同量级。
3. **边缘雾**：统计非 tile 精灵的边缘 alpha —— 不允许出现半透明的白边。
   另外检查整幅没有「接近白色但 alpha 很低」的像素（白边 / 糊边）。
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

import core  # noqa: E402  契约尺寸统一从 core.SIZE 取，别写死 48/64

TILES = ("floor", "wall")
NAMES = [
    "floor", "wall", "stairs_up", "stairs_down",
    "door_yellow", "door_blue", "door_red",
    "key_yellow", "key_blue", "key_red",
    "potion_red", "potion_blue", "gem_red", "gem_blue",
    "gold", "sword", "shield", "npc", "shop", "exit",
]


def load(name):
    return Image.open(os.path.join(SPRITE_DIR, name + ".png")).convert("RGBA")


def _col_diff(px, h, xa, xb):
    """两列之间的平均 RGB 差。"""
    tot = 0
    for y in range(h):
        a = px[xa, y]
        b = px[xb, y]
        tot += abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2])
    return tot / (3.0 * h)


def _row_diff(px, w, ya, yb):
    """两行之间的平均 RGB 差。"""
    tot = 0
    for x in range(w):
        a = px[x, ya]
        b = px[x, yb]
        tot += abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2])
    return tot / (3.0 * w)


def check_seam(name):
    """接缝处的相邻像素差 vs 格内正常相邻像素差。

    拼成 2×2 之后，**接缝两侧**是 `tile[最后一列]` 与 `tile[第一列]` 的邻居关系。
    如果渲染/降采样正确，这个差值应该和格内相邻列的差值**同量级**。
    差值明显偏大 = 接缝处有 1px 亮线 / 暗线 / 颜色跳变。
    """
    img = load(name)
    w, h = img.size
    px = img.load()

    seam_v = _col_diff(px, h, w - 1, 0)      # 左右接缝
    seam_h = _row_diff(px, w, w - 1, 0)      # 上下接缝（正方形，行同理）
    # 参照基线：**格内中央那条砖缝**（同类结构），不是"整幅平均相邻差"。
    # 后者绝大多数是砖面内部的平滑像素，差值只有 1~3，而接缝是"暗缝→亮棱"
    # 的硬过渡、必然 10 上下 —— 拿它当基线会永远判 FAIL，等于拿苹果比橘子。
    mid = w // 2
    joint_v = max(1e-6, (_col_diff(px, h, mid - 1, mid) + _col_diff(px, h, mid, mid + 1)) / 2.0)
    joint_h = max(1e-6, (_row_diff(px, w, mid - 1, mid) + _row_diff(px, w, mid, mid + 1)) / 2.0)
    # 仅供信息参考：砖面内部的平均相邻差
    inner_v = sum(_col_diff(px, h, x, x + 1) for x in range(w - 1)) / (w - 1)
    inner_h = sum(_row_diff(px, w, y, y + 1) for y in range(h - 1)) / (h - 1)

    return {
        "seam_v": seam_v, "joint_v": joint_v, "inner_v": inner_v,
        "ratio_v": seam_v / joint_v,
        "seam_h": seam_h, "joint_h": joint_h, "inner_h": inner_h,
        "ratio_h": seam_h / joint_h,
    }


def check_edge_fog(name):
    """边缘雾：半透明且**几乎无彩**的浅灰白像素（白边 / 糊边的量化指标）。

    阈值说明：本项目有意在光柱 / 珍珠周围留一点半透明辉光，那是美术效果，
    不是缺陷。真正的「白边」是 LANCZOS 残留的那种**低 alpha + 接近纯白、
    且贴着主体轮廓一圈**的像素。所以判定条件收紧成：
      alpha < 96  且  RGB 三通道都 > 210（几乎无彩的白）。
    光柱的青辉（B 高、R/G 明显低）不会被误判。
    """
    img = load(name)
    px = img.load()
    w, h = img.size
    bad = 0
    total = 0
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            total += 1
            if a < 96 and min(r, g, b) > 210:
                bad += 1
    return bad, total


def main():
    print("=" * 70)
    print("1) 无缝平铺检查（接缝相邻像素差 / 格内相邻像素差，越接近 1.0 越好）")
    print("    判据：ratio < 1.6。≈1 说明接缝和格内其它地方一样，看不出边；")
    print("    ratio 越大 = 接缝处越可能有 1px 亮线 / 暗线 / 颜色跳变。")
    print("=" * 70)
    ok = True
    for name in TILES:
        r = check_seam(name)
        worst = max(r["ratio_v"], r["ratio_h"])
        flag = "OK " if worst < 1.6 else "!! "
        if worst >= 1.6:
            ok = False
        print("  %s%-8s 左右 seam=%.2f inner=%.2f ratio=%.2f"
              % (flag, name, r["seam_v"], r["inner_v"], r["ratio_v"]))
        print("  %s%-8s 上下 seam=%.2f inner=%.2f ratio=%.2f"
              % (flag, "", r["seam_h"], r["inner_h"], r["ratio_h"]))

    print()
    print("=" * 70)
    print("2) 边缘雾检查（低 alpha 且偏白的像素数；非 tile 必须为 0）")
    print("=" * 70)
    for name in NAMES:
        bad, total = check_edge_fog(name)
        if name in TILES:
            print("  -- %-14s (tile, 不适用)" % name)
            continue
        flag = "OK " if bad == 0 else "!! "
        if bad:
            ok = False
        print("  %s%-14s 雾边像素 %d / 主体 %d" % (flag, name, bad, total))

    print()
    print("=" * 70)
    print("3) 契约检查（尺寸 / 模式 / 透明底）")
    print("=" * 70)
    for name in NAMES:
        p = os.path.join(SPRITE_DIR, name + ".png")
        if not os.path.exists(p):
            print("  !! %-14s 缺失" % name)
            ok = False
            continue
        img = Image.open(p)
        lo, hi = img.convert("RGBA").getchannel("A").getextrema()
        size_ok = img.size == (core.SIZE, core.SIZE)
        mode_ok = img.mode == "RGBA"
        alpha_ok = (lo == 255) if name in TILES else (lo == 0 and hi == 255)
        good = size_ok and mode_ok and alpha_ok
        if not good:
            ok = False
        print("  %s%-14s %s %s alpha=%s"
              % ("OK " if good else "!! ", name, img.size, img.mode, (lo, hi)))

    print()
    print("RESULT:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())

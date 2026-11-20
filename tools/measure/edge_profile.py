"""「从边界往里第几像素」→ 什么颜色（两边同口径）。

这是判断「清晰锐利 vs 糊/发毛」最直接的一项：
  · 参考的最外 1~2px 是**近黑描边**，往里 1px 立刻跳到亮绿（跳变大）
  · 如果我们的剖面是「灰绿 → 浅绿 → 白绿」缓慢过渡，那就是发糊，
    不管形状对不对，观感都会是"贴纸/发毛"。

同时给出**边界的锯齿度**：沿轮廓走一圈，统计相邻边界点半径的抖动
（标准差 / 均值）。像素追踪出来的顶点表如果没做够平滑，这个数会明显偏高。

距离用 BFS 从「形状外」向内扩散，纯 Python 也能跑（图很小）。
"""
import math
from collections import deque

import numpy as np
from PIL import Image

U = ".appdata/Godot/app_userdata/\u6df1\u6d77\u9b54\u5854 DeepSea Tower"
REF = "_an/a%03d.png"
RC, OC = (101, 105), (1193, 707)
R, LIMIT, THR = 60, 50, 170


def mask(path, c):
    a = np.asarray(Image.open(path).convert("RGB").crop(
        (c[0] - R, c[1] - R, c[0] + R, c[1] + R)), dtype=np.int16)
    yy, xx = np.mgrid[0:2 * R, 0:2 * R]
    inside = np.hypot(xx - R, yy - R) <= LIMIT
    m = (a[:, :, 1] > THR) & (a[:, :, 1] - a[:, :, 0] > 25) & (a[:, :, 1] - a[:, :, 2] > 20) & inside
    return a, m


def depth_map(m):
    """到「外部」的 BFS 距离：外部=0，边界像素=1，往里递增。"""
    h, w = m.shape
    d = np.full((h, w), 255, dtype=np.int16)
    q = deque()
    for y in range(h):
        for x in range(w):
            if not m[y, x]:
                d[y, x] = 0
                q.append((x, y))
    while q:
        x, y = q.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nx, ny = x + dx, y + dy
            if 0 <= nx < w and 0 <= ny < h and d[ny, nx] == 255:
                d[ny, nx] = d[y, x] + 1
                q.append((nx, ny))
    return d


def profile(path, c, tag):
    a, m = mask(path, c)
    d = depth_map(m)
    print("\n%s  n=%d" % (tag, int(m.sum())))
    print("  深度  像素数   mean RGB           相对背景的 G 跳变")
    bg = a[~m][:400].mean(axis=0) if (~m).any() else np.zeros(3)
    prev_g = float(bg[1])
    for lv in [0, 1, 2, 3, 4, 6, 8, 11, 15]:
        sel = (d == lv) if lv > 0 else (~m)
        if lv == 0:
            sel = ~m
        if sel.sum() < 5:
            continue
        px = a[sel]
        mean = px.mean(axis=0)
        jump = float(mean[1]) - prev_g
        print("  %2d   %5d    (%3.0f,%3.0f,%3.0f)      %+6.1f" %
              (lv, int(sel.sum()), mean[0], mean[1], mean[2], jump if lv else 0.0))
        if lv:
            prev_g = float(mean[1])

    # 边界锯齿：沿 36 个角度取「该角度上最外一个形状像素的半径」，看抖动
    ys, xs = np.nonzero(m)
    rs = []
    for a0 in range(0, 360, 10):
        rad = math.radians(a0)
        proj = (xs - R) * math.cos(rad) + (ys - R) * math.sin(rad)
        if len(proj) == 0:
            continue
        rs.append(float(proj.max()))
    rs = np.array(rs)
    print("  边界半径（36 个角度）：均值 %.1f  标准差 %.2f  抖动 %.1f%%"
          % (rs.mean(), rs.std(), 100.0 * rs.std() / max(0.1, rs.mean())))


profile(REF % 33, RC, "REF f4 (a033)")
profile(U + "/seq_04.png", OC, "OUR f4 (seq_04)")

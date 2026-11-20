"""环的**径向剖面**：半径、线宽（FWHM）、内外辉光、真实颜色。

这是唯一能把"环"这件事说清楚的量法：以拟合圆心为中心，沿半径每 0.5px 取一档，
统计该档上所有像素的 G 通道均值 / 最大 / 覆盖比例。一个实心环会呈现
「背景 → 上升 → 平台 → 下降 → 背景」的形状，平台宽度就是线宽，
两侧斜坡就是辉光（bloom）。

输出同时给**三种单位**：
  · ref px        —— 参考 240px 裁剪图里的像素
  · our px        —— ×0.938（视频 2560 宽 vs 我们截图 2400 宽）
  · node local    —— ÷1.116（我们的 `view_scale`；`_draw_shock()` 里用的是这个单位）
"""
import math
import numpy as np
from PIL import Image

SCALE_REF2OUR = 2400.0 / 2560.0     # 0.9375
VIEW_SCALE = 1.1157                 # 棋盘整体缩放（实测）

# (帧, 圆心, 半径) —— 来自 ring_hough.py 的拟合，覆盖度高（54/72）的那几帧
CASES = [(21, 56.4, 115.9), (27, 85.4, 126.0), (34, 99.7, 145.9), (22, 50.2, 112.7), (35, 103.6, 145.9)]


def profile(k, cx, cy, rmax=100.0):
    a = np.asarray(Image.open("_an/a%03d.png" % k).convert("RGB"), dtype=np.float64)
    H, W, _ = a.shape
    yy, xx = np.mgrid[0:H, 0:W]
    rr = np.hypot(xx - cx, yy - cy)
    G = a[:, :, 1]
    R = a[:, :, 0]
    B = a[:, :, 2]
    out = []
    for r0 in np.arange(0, rmax, 0.5):
        sel = (rr >= r0) & (rr < r0 + 0.5)
        if sel.sum() == 0:
            continue
        out.append((r0, float(G[sel].mean()), float(G[sel].max()),
                    float(R[sel].mean()), float(B[sel].mean()), int(sel.sum())))
    return out


def fwhm(prof):
    g = np.array([p[1] for p in prof])
    base = np.percentile(g, 20)
    peak = g.max()
    half = (base + peak) / 2.0
    idx = np.where(g >= half)[0]
    if len(idx) == 0:
        return None
    return prof[idx[0]][0], prof[idx[-1]][0], peak, base


for k, cx, cy in CASES:
    prof = profile(k, cx, cy)
    f = fwhm(prof)
    print("\n=== a%03d  圆心(%.1f,%.1f) ===" % (k, cx, cy))
    if f:
        a0, a1, peak, base = f
        mid = (a0 + a1) / 2.0
        print("  峰值半径 %.1f ref px  = %.1f our px = %.1f node-local"
              % (mid, mid * SCALE_REF2OUR, mid * SCALE_REF2OUR / VIEW_SCALE))
        print("  FWHM 线宽 %.1f ref px = %.1f our px = %.1f node-local"
              % (a1 - a0, (a1 - a0) * SCALE_REF2OUR, (a1 - a0) * SCALE_REF2OUR / VIEW_SCALE))
        print("  G 峰值 %.0f，背景底 %.0f（对比度 %.1f×）" % (peak, base, peak / max(1, base)))
    print("  r    Gmean  Gmax   Rmean  Bmean")
    for r0, gm, gx, rm, bm, n in prof:
        star = " <<<" if f and abs(r0 - (f[0] + f[1]) / 2) < 1.0 else ""
        print("  %4.1f %6.1f %5.0f  %6.1f %6.1f%s" % (r0, gm, gx, rm, bm, star))

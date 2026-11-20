"""把参考里的「落点环」量清楚：它其实是个**椭圆**（在地面上），不是圆。

为什么之前量不出来：
  · 一直用「圆形」去拟合 —— 椭圆的圆拟合会把圆心拉偏、半径取中间值，
    圆心在 (56,116)/(85,126)/(99,146) 三帧里乱跳，就是拟合失败的征兆；
  · 一直用 60px 窗口 —— 环的横向半径到 90px，一半在窗外；
  · a029~a033 那 5 帧里**恰好没有环**（环只在每次点击的头 2~3 帧出现）。

这一版：先把四支箭头（靠近点击点、半径 < 25px）从掩码里去掉，
剩下的按「同心椭圆」拟合 —— 直接扫 (cy, ry, aspect) 三个参数，
让尽量多的像素落在 `|(dx/rx)^2+(dy/ry)^2-1| < tol` 的环带上。
"""
import math
import numpy as np
from PIL import Image

CLICK = (101, 105)      # 参考窗口里点击点（箭头簇中心）大致位置


def load(k):
    a = np.asarray(Image.open("_an/a%03d.png" % k).convert("RGB"), dtype=np.float64)
    m = (a[:, :, 1] > 140) & (a[:, :, 1] - a[:, :, 0] > 40) & (a[:, :, 1] - a[:, :, 2] > 35)
    return a, m


def fit_ellipse(a, m, cx_range, cy_range):
    ys, xs = np.nonzero(m)
    best = None
    for cx in cx_range:
        for cy in cy_range:
            dx = (xs - cx).astype(np.float64)
            dy = (ys - cy).astype(np.float64)
            for ry in np.arange(18.0, 60.0, 1.5):
                for asp in np.arange(1.05, 1.95, 0.08):
                    rx = ry * asp
                    q = (dx / rx) ** 2 + (dy / ry) ** 2
                    sel = np.abs(q - 1.0) < 0.16
                    if sel.sum() < 120:
                        continue
                    ang = np.arctan2(dy[sel], dx[sel])
                    sect = ((ang % (2 * math.pi)) / (2 * math.pi) * 48).astype(int)
                    cov = len(np.unique(sect))
                    score = cov * 3.0 + sel.sum() / 60.0
                    if best is None or score > best[0]:
                        best = (score, cx, cy, rx, ry, cov, int(sel.sum()), sel.copy())
    return best, xs, ys


print("帧    中心(cx,cy)     横向半径 rx  纵向 ry  rx/ry  覆盖(48扇)  环像素")
for k in [21, 22, 27, 28, 34, 35]:
    a, m = load(k)
    got, xs, ys = fit_ellipse(a, m, range(60, 141, 4), range(70, 141, 4))
    if not got:
        print("a%03d  --" % k)
        continue
    score, cx, cy, rx, ry, cov, n, sel = got
    print("a%03d  (%5.1f,%5.1f)   %5.1f     %5.1f   %.2f   %3d/48     %4d"
          % (k, cx, cy, rx, ry, rx / ry, cov, n))
    # 线宽：沿椭圆参数角每隔 15° 取一条径向剖面
    px = a[ys[sel], xs[sel]]
    print("        峰值色 (%3d,%3d,%3d)   中位色 (%3d,%3d,%3d)"
          % (*px[px[:, 1].argmax()].astype(int), *np.median(px, axis=0).astype(int)))

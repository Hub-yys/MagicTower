"""环出现时，箭头到底有没有被压暗？（重新量，之前那条结论疑点很大）

`SHOCK_BODY_DIM := 0.18` 的依据是「参考 f08 本体绿色覆盖率从 0.29 掉到 0.026」。
但那个 0.29/0.026 是在**60px 窗口**里量的，而环半径到 84 —— 窗口外的东西根本不计入，
"覆盖率掉"可能只是"环把窗口占满了，绿像素被算进环里"。

这一版干净地量：只统计**半径 < 30px 内**（箭头区，环永远不进这个范围）的绿像素数
与平均 G。对比「有环帧」与「无环帧」。
"""
import numpy as np
from PIL import Image
from collections import OrderedDict

FR = "_an/a%03d.png"


def arrow_zone(k, cx, cy, rin=0, rout=30):
    a = np.asarray(Image.open(FR % k).convert("RGB"), dtype=np.float64)
    H, W, _ = a.shape
    yy, xx = np.mgrid[0:H, 0:W]
    rr = np.hypot(xx - cx, yy - cy)
    zone = (rr >= rin) & (rr < rout)
    m = (a[:, :, 1] > 140) & (a[:, :, 1] - a[:, :, 0] > 40) & (a[:, :, 1] - a[:, :, 2] > 35)
    sel = m & zone
    n = int(sel.sum())
    if n == 0:
        return 0, 0.0, 0.0
    px = a[sel]
    return n, float(px[:, 1].mean()), float(px[:, 1].max())


# 参考里箭头簇中心在 (101,105) 附近（四支箭头围绕点击点）
CX, CY = 101, 105
GROUPS = OrderedDict([
    ("无环（只有箭头）", [29, 30, 31, 32, 33, 37, 38, 39]),
    ("有环（环在外圈）", [21, 22, 26, 27, 28, 34, 35]),
])

print("组别                    帧      箭头区像素  平均G   峰值G")
for name, ks in GROUPS.items():
    for k in ks:
        n, gm, gx = arrow_zone(k, CX, CY)
        print("%-18s  a%03d    %4d       %5.1f   %3.0f" % (name, k, n, gm, gx))
    ns = [arrow_zone(k, CX, CY)[0] for k in ks]
    gs = [arrow_zone(k, CX, CY)[1] for k in ks]
    print("   → 平均 像素 %.0f  平均 G %.1f\n" % (sum(ns) / len(ns), sum(gs) / len(gs)))

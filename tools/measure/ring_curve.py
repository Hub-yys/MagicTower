"""逐帧拟合椭圆环，得到一条完整的收缩曲线（分三个脉冲）。

`ring_ellipse.py` 已证明它是**椭圆**（rx/ry 1.05~1.93，平均 1.30）；
这里把每个脉冲的所有帧都跑一遍，输出 rx/ry 随帧的变化，
好让实现里的 `SHOCK_R_START → SHOCK_R_END` 有依据，而不是拍脑袋。
"""
import math
import numpy as np
from PIL import Image


def load(k):
    a = np.asarray(Image.open("_an/a%03d.png" % k).convert("RGB"), dtype=np.float64)
    m = (a[:, :, 1] > 140) & (a[:, :, 1] - a[:, :, 0] > 40) & (a[:, :, 1] - a[:, :, 2] > 35)
    return a, m


def fit(a, m, cx0=None, cy0=None):
    ys, xs = np.nonzero(m)
    best = None
    cxs = range(40, 181, 5) if cx0 is None else range(int(cx0) - 20, int(cx0) + 21, 5)
    cys = range(50, 181, 5) if cy0 is None else range(int(cy0) - 20, int(cy0) + 21, 5)
    for cx in cxs:
        for cy in cys:
            dx = xs - cx
            dy = ys - cy
            for ry in np.arange(18.0, 62.0, 2.0):
                for asp in np.arange(1.00, 1.85, 0.10):
                    rx = ry * asp
                    q = (dx / rx) ** 2 + (dy / ry) ** 2
                    sel = np.abs(q - 1.0) < 0.18
                    if sel.sum() < 140:
                        continue
                    sect = ((np.arctan2(dy[sel], dx[sel]) % (2 * math.pi)) / (2 * math.pi) * 36).astype(int)
                    cov = len(np.unique(sect))
                    score = cov * 4.0 + sel.sum() / 50.0
                    if best is None or score > best[0]:
                        best = (score, cx, cy, rx, ry, cov, int(sel.sum()))
    return best


VIEW = 1.1157
print("帧    中心        rx     ry    rx/ry  覆盖/36  像素   → node-local rx / ry")
for k in list(range(21, 29)) + list(range(33, 37)):
    a, m = load(k)
    got = fit(a, m)
    if not got:
        print("a%03d  --" % k)
        continue
    score, cx, cy, rx, ry, cov, n = got
    flag = "" if cov >= 30 else "   (部分)"
    print("a%03d  (%4.0f,%4.0f)  %5.1f  %5.1f   %.2f   %2d/36   %4d   %5.1f / %5.1f%s"
          % (k, cx, cy, rx, ry, rx / ry, cov, n, rx / VIEW, ry / VIEW, flag))

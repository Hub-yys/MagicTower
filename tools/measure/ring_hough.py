"""圆检测（Hough + 角度覆盖打分）—— 把环从箭头里彻底剥出来。

之前两种量法都失败：
  · 连通块分类：环和箭头**是连在一起的**（环的 rmin=0），分不开
  · 半径直方图窄峰：箭头尖端也集中在某个半径上，会抢峰

这一版用**圆周投票**：对候选圆心和半径，统计「72 个 5° 扇区里有多少个扇区
在该半径上真的有绿像素」。四支箭头最多覆盖 4~8 个扇区；一个真正的环覆盖 60+。
这个判据对「形状是不是圆」是直接的，不受箭头干扰。
"""
import math
import numpy as np
from PIL import Image

BIN = 2.0          # 圆心搜索步长
DR = 1.0           # 半径搜索步长
SECT = 72          # 5° 一扇


def load(k):
    a = np.asarray(Image.open("_an/a%03d.png" % k).convert("RGB"), dtype=np.float64)
    m = (a[:, :, 1] > 140) & (a[:, :, 1] - a[:, :, 0] > 40) & (a[:, :, 1] - a[:, :, 2] > 35)
    return a, m


def circle_vote(a, m, cx0, cy0, rmin=25, rmax=115):
    ys, xs = np.nonzero(m)
    if len(xs) < 200:
        return None
    best = None
    for cx in range(int(cx0) - 60, int(cx0) + 61, int(BIN)):
        for cy in range(int(cy0) - 60, int(cy0) + 61, int(BIN)):
            rr = np.hypot(xs - cx, ys - cy)
            ang = (np.arctan2(ys - cy, xs - cx) % (2 * math.pi)) / (2 * math.pi) * SECT
            ai = ang.astype(int)
            for r in np.arange(rmin, rmax, DR):
                sel = np.abs(rr - r) <= 1.6
                if sel.sum() < 40:
                    continue
                cov = len(np.unique(ai[sel]))
                score = cov + sel.sum() / 90.0        # 覆盖为主，像素数为辅
                if best is None or score > best[0]:
                    best = (score, cx, cy, float(r), cov, int(sel.sum()))
    return best


def refine(a, m, cx, cy, r):
    ys, xs = np.nonzero(m)
    rr = np.hypot(xs - cx, ys - cy)
    sel = np.abs(rr - r) <= 3.0
    if sel.sum() < 40:
        return cx, cy, r, 0.0
    A = np.c_[2 * xs[sel], 2 * ys[sel], np.ones(sel.sum())]
    b = xs[sel] ** 2 + ys[sel] ** 2
    sol, *_ = np.linalg.lstsq(A, b, rcond=None)
    nx, ny = sol[0], sol[1]
    nr = math.sqrt(max(0.0, sol[2] + nx ** 2 + ny ** 2))
    # 线宽：半径方向的像素数 / 全覆盖周长
    px = a[ys[sel], xs[sel]]
    return nx, ny, nr, float(px[:, 1].max())


print("帧    圆心         半径   覆盖(扇区/72)  像素数  最亮G   中位色")
for k in list(range(14, 46)):
    a, m = load(k)
    got = circle_vote(a, m, 110, 110)
    if not got:
        print("a%03d  --" % k)
        continue
    score, cx, cy, r, cov, n = got
    if cov < 48:
        print("a%03d  无环（最大覆盖 %d/72 @ r=%.0f）" % (k, cov, r))
        continue
    nx, ny, nr, peakG = refine(a, m, cx, cy, r)
    ys, xs = np.nonzero(m)
    rr = np.hypot(xs - nx, ys - ny)
    sel = np.abs(rr - nr) <= 2.5
    px = a[ys[sel], xs[sel]]
    med = np.median(px, axis=0).astype(int)
    print("a%03d  (%5.1f,%5.1f)  %5.1f   %3d/72      %5d    %3d   (%3d,%3d,%3d)"
          % (k, nx, ny, nr, cov, n, peakG, *med))

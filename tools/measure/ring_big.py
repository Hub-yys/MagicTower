"""把环和箭头**分开量**，并且用 120px 的大窗口（之前 R=60 把环直接切掉了）。

这解释了之前所有"环不存在"的结论：环的半径最大到 90px，而所有脚本都用
60px 窗口取景 —— 环有一大半落在窗口外，被当成"没有"。

输出每一帧：环的圆心/半径/线宽/峰值色 + 箭头簇的外径，
以及**两者半径之比**（这个比值是跨分辨率可迁移的，比绝对像素更可靠）。
"""
import math
import numpy as np
from PIL import Image

R = 130
CX0, CY0 = 120, 120


def load(k):
    a = np.asarray(Image.open("_an/a%03d.png" % k).convert("RGB"), dtype=np.float64)
    return a


def green_mask(a):
    return (a[:, :, 1] > 140) & (a[:, :, 1] - a[:, :, 0] > 40) & (a[:, :, 1] - a[:, :, 2] > 35)


def fit_circle(ys, xs):
    A = np.c_[2 * xs, 2 * ys, np.ones(len(xs))]
    b = xs ** 2 + ys ** 2
    sol, *_ = np.linalg.lstsq(A, b, rcond=None)
    cx, cy = sol[0], sol[1]
    return cx, cy, math.sqrt(max(0.0, sol[2] + cx ** 2 + cy ** 2))


def ring_of(a, m):
    """在整幅 240×240 里找环：穷举圆心 + 半径直方图窄峰。"""
    ys, xs = np.nonzero(m)
    if len(xs) < 250:
        return None
    best = None
    for cx in range(20, 221, 3):
        for cy in range(20, 221, 3):
            r = np.hypot(xs - cx, ys - cy)
            h, _ = np.histogram(r, bins=np.arange(0, 180, 1.0))
            s = h[:-2] + h[1:-1] + h[2:]
            i = int(np.argmax(s))
            sharp = (s[i] / 3.0) / max(1e-6, h.sum() / 180.0)
            if best is None or sharp > best[0]:
                best = (sharp, cx, cy, i + 1.0)
    sharp, cx, cy, r0 = best
    if sharp < 2.5 or r0 < 34:
        return None
    rr = np.hypot(xs - cx, ys - cy)
    sel = np.abs(rr - r0) <= 6
    if sel.sum() < 60:
        return None
    cx, cy, r0 = fit_circle(ys[sel], xs[sel])
    keep = np.abs(np.hypot(xs - cx, ys - cy) - r0) <= 4
    ang = np.degrees(np.arctan2(ys[keep] - cy, xs[keep] - cx)) % 360.0
    h, _ = np.histogram(ang, bins=np.arange(0, 361, 2.0))
    cov = int((h > 0).sum()) * 2
    px = a[ys[keep], xs[keep]]
    return dict(cx=cx, cy=cy, r=r0, n=int(keep.sum()), cov=cov,
                peak=int(px[:, 1].max()), med=tuple(np.median(px, axis=0).astype(int)))


def arrows_of(a, m, ring):
    """去掉环带后的剩余像素，量它们到环心的外径。"""
    ys, xs = np.nonzero(m)
    cx, cy = (ring["cx"], ring["cy"]) if ring else (CX0, CY0)
    rr = np.hypot(xs - cx, ys - cy)
    if ring:
        keep = np.abs(rr - ring["r"]) > 8
        ys, xs, rr = ys[keep], xs[keep], rr[keep]
    if len(rr) < 80:
        return None
    return dict(n=len(rr), rmax=float(rr.max()), rmean=float(np.percentile(rr, 92)))


print("帧    环: 心(x,y)      半径  覆盖  峰值G  中位色          箭头: n  外径/92分位   比值")
for k in range(20, 45):
    a = load(k)
    m = green_mask(a)
    ring = ring_of(a, m)
    ar = arrows_of(a, m, ring)
    if ring:
        rat = (ring["r"] / ar["rmean"]) if ar and ar["rmean"] > 1 else 0.0
        print("a%03d  (%5.1f,%5.1f) %5.1f  %3d°  %3d  (%3d,%3d,%3d)   %4s  %s    %.2f"
              % (k, ring["cx"], ring["cy"], ring["r"], ring["cov"], ring["peak"],
                 *ring["med"],
                 (str(ar["n"]) if ar else "-"),
                 ("%5.1f/%5.1f" % (ar["rmax"], ar["rmean"]) if ar else "   -  "),
                 rat))
    else:
        print("a%03d  -- 环" % k + ("    箭头 n=%d 外径 %.1f" % (ar["n"], ar["rmax"]) if ar else ""))

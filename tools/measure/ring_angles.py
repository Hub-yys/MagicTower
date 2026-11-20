"""环的**角度覆盖**与**真实亮度**（这两条决定「整圈还是弧」「要不要发光」）。

之前的结论是「只有 120°~140° 一段弧，其余 240° 空」并据此把环做成一段弧、
最后把 alpha 写成 0 关掉。这次换个量法验证：

  1. 按 1° 分桶，统计**环带内**（|r - r_fit| <= 4）的绿像素落在哪些角度。
  2. 对每个角度取**径向剖面最大值**，得到该角度的峰值颜色 —— 弧会因为两端渐隐而
     在直方图上呈现"平台 + 斜坡"，整圈则接近常数。

⚠️ 上一次量弧时用的是「窗口中心的半径」，而环心并不在窗口中心（实测偏 10~20px），
   所以半径偏一点，环就有大半圈落到容差带外面 —— 那就是"只有 140°"的来源。
"""
import math
import numpy as np
from PIL import Image

CX0, CY0 = 101, 105


def green(k):
    a = np.asarray(Image.open("_an/a%03d.png" % k).convert("RGB"), dtype=np.float64)
    m = (a[:, :, 1] > 140) & (a[:, :, 1] - a[:, :, 0] > 40) & (a[:, :, 1] - a[:, :, 2] > 35)
    return a, m


def fit_circle(ys, xs):
    A = np.c_[2 * xs, 2 * ys, np.ones(len(xs))]
    b = xs ** 2 + ys ** 2
    sol, *_ = np.linalg.lstsq(A, b, rcond=None)
    cx, cy = sol[0], sol[1]
    return cx, cy, math.sqrt(max(0.0, sol[2] + cx ** 2 + cy ** 2))


def find(k):
    a, m = green(k)
    ys, xs = np.nonzero(m)
    if len(xs) < 300:
        return None
    best = None
    for cx in range(CX0 - 24, CX0 + 25, 2):
        for cy in range(CY0 - 24, CY0 + 25, 2):
            r = np.hypot(xs - cx, ys - cy)
            h, _ = np.histogram(r, bins=np.arange(0, 160, 1.0))
            s = h[:-2] + h[1:-1] + h[2:]
            i = int(np.argmax(s))
            sharp = (s[i] / 3.0) / max(1e-6, h.sum() / 160.0)
            if best is None or sharp > best[0]:
                best = (sharp, cx, cy, i + 1.0)
    sharp, cx, cy, r0 = best
    if sharp < 2.2 or r0 < 38:
        return None
    rr = np.hypot(xs - cx, ys - cy)
    sel = np.abs(rr - r0) <= 7
    cx, cy, r0 = fit_circle(ys[sel], xs[sel])
    return a, m, cx, cy, r0


def analyze(k):
    got = find(k)
    if not got:
        return None
    a, m, cx, cy, r = got
    ys, xs = np.nonzero(m)
    rr = np.hypot(xs - cx, ys - cy)
    band = np.abs(rr - r) <= 4.0
    ys, xs, rr = ys[band], xs[band], rr[band]
    ang = np.degrees(np.arctan2(ys - cy, xs - cx)) % 360.0
    # 角度覆盖：1° 一桶
    h, _ = np.histogram(ang, bins=np.arange(0, 361, 1.0))
    covered = int((h > 0).sum())
    # 每 10° 的峰值亮度
    peaks = []
    for a0 in range(0, 360, 10):
        sel = (ang >= a0) & (ang < a0 + 10)
        if sel.sum() < 3:
            peaks.append(0)
            continue
        px = a[ys[sel], xs[sel]]
        peaks.append(int(px[:, 1].max()))
    px = a[ys, xs]
    bright = px[px[:, 1].argmax()]
    return dict(cx=cx, cy=cy, r=r, covered=covered, n=len(xs),
                peakG=max(peaks), med=tuple(np.median(px, axis=0).astype(int)),
                brightest=tuple(bright.astype(int)), peaks=peaks)


print("帧    圆心        半径   覆盖度  环带像素  最亮像素     中位色")
for k in [21, 22, 25, 26, 27, 28, 34, 35, 36, 38, 39, 40]:
    d = analyze(k)
    if not d:
        print("a%03d  --" % k)
        continue
    print("a%03d  (%5.1f,%5.1f) %5.1f  %3d°/360  %5d   (%3d,%3d,%3d)  (%3d,%3d,%3d)"
          % (k, d["cx"], d["cy"], d["r"], d["covered"], d["n"],
             *d["brightest"], *d["med"]))
    print("       每 10° 峰值 G: " + " ".join("%3d" % v for v in d["peaks"]))

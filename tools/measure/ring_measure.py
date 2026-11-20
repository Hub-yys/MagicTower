"""那道大环的**精确参数**：圆心、半径、线宽、颜色（逐帧）。

方法：先按「绿像素半径直方图的窄峰」找环（`ring_track.py` 已能定位），
再只取**峰附近的像素**做量测，避免被四支箭头和绿色地形污染：

  · 圆心/半径：对峰内像素做最小二乘圆拟合
  · 线宽：沿半径方向做剖面（每 0.5px 一档的平均亮度），量半高全宽 FWHM
  · 颜色：峰内像素的中位色（不是均值 —— 边缘会掺进背景）

⚠️ 之前的 `SHOCK_*` 常数就是量出来的，但 **alpha 被写成 0.00 关掉了**，
注释理由是"参考在稳定期没有那道大弧"—— 那句话是只看了 a029~a033 五帧得出的，
而那五帧恰好是环还没出现（或已收回）的时刻。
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
    """Kasa 最小二乘圆拟合。"""
    A = np.c_[2 * xs, 2 * ys, np.ones(len(xs))]
    b = xs ** 2 + ys ** 2
    sol, *_ = np.linalg.lstsq(A, b, rcond=None)
    cx, cy = sol[0], sol[1]
    r = math.sqrt(max(0.0, sol[2] + cx ** 2 + cy ** 2))
    return cx, cy, r


def ring_pixels(a, m, cx, cy, r, tol=6.0):
    ys, xs = np.nonzero(m)
    rr = np.hypot(xs - cx, ys - cy)
    sel = np.abs(rr - r) <= tol
    return ys[sel], xs[sel], rr[sel]


def find_ring(k):
    a, m = green(k)
    ys, xs = np.nonzero(m)
    if len(xs) < 300:
        return None
    best = None
    for cx in range(CX0 - 20, CX0 + 21, 2):
        for cy in range(CY0 - 20, CY0 + 21, 2):
            r = np.hypot(xs - cx, ys - cy)
            h, edges = np.histogram(r, bins=np.arange(0, 160, 1.0))
            s = h[:-2] + h[1:-1] + h[2:]
            i = int(np.argmax(s))
            sharp = (s[i] / 3.0) / max(1e-6, h.sum() / 160.0)
            if best is None or sharp > best[0]:
                best = (sharp, cx, cy, i + 1.0)
    sharp, cx, cy, r0 = best
    if sharp < 2.2 or r0 < 38:
        return None
    # 用环带里的像素精修圆心
    ys2, xs2, _ = ring_pixels(a, m, cx, cy, r0, tol=7.0)
    if len(xs2) > 30:
        cx, cy, r0 = fit_circle(ys2, xs2)
    ys3, xs3, rr3 = ring_pixels(a, m, cx, cy, r0, tol=8.0)
    px = a[ys3, xs3]
    med = np.median(px, axis=0)
    # 线宽：按半径方向分箱统计"多少像素落在这档"
    hh, _ = np.histogram(rr3, bins=np.arange(r0 - 8, r0 + 8.5, 1.0))
    core = [i for i, v in enumerate(hh) if v >= 0.5 * hh.max()]
    width = (core[-1] - core[0] + 1) if core else 0
    return dict(cx=cx, cy=cy, r=r0, n=len(xs3), med=tuple(med.astype(int)),
                width=width, sharp=sharp)


print("帧    圆心        半径   线宽  环像素数  中位色 RGB")
for k in range(14, 46):
    d = find_ring(k)
    if d:
        print("a%03d  (%.1f,%.1f)  %5.1f  %3d   %5d    (%3d,%3d,%3d)"
              % (k, d["cx"], d["cy"], d["r"], d["width"], d["n"], *d["med"]))
    else:
        print("a%03d  --" % k)

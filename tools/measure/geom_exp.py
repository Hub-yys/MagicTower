"""纯几何实验：`_grow_piece()` 到底把箭**拉长**了还是**撑胖**了。

不启动 Godot，直接把 `P_ARR` 顶点表搬过来重放变换，对 g = 0.58 … 2.00 扫一遍，
每次算 PCA 的 (L, W) 和面积。目的：验证一个怀疑 —— 参考的中央箭五帧 L 是
24 → 61（2.5×）而 W 几乎不动（21 → 21），这是**纯拉长**；而我们的 g 从 0.58 到 1.19
（2.05×）却只让 L 从 29 长到 36（1.24×）、W 反向变了 —— 说明这个变换没在做「拉长」。

顶点表直接从 GDScript 里 parse 出来，避免手抄。
"""
import io
import math
import re

import numpy as np

SRC = "scripts/ui/click_marker.gd"


def load_poly(name):
    s = io.open(SRC, encoding="utf-8").read()
    m = re.search(r"const %s := \[(.*?)\n\]" % name, s, re.S)
    pts = [(float(a), float(b)) for a, b in
           re.findall(r"Vector2\(\s*(-?\d+\.?\d*)\s*,\s*(-?\d+\.?\d*)\s*\)", m.group(1))]
    return np.array(pts, dtype=np.float64)


S = 1.04          # PIECE_SCALE
SY = 1.04         # PIECE_SCALE_Y


def scaled(p):
    return np.stack([p[:, 0] * S, p[:, 1] * SY], axis=1)


def grow(pts, g, widen=0.10, bulge=0.80, start=0.58, peak=1.19):
    far = np.linalg.norm(pts, axis=1)
    oi = int(np.argmax(far))
    if far[oi] < 0.5:
        return pts
    o = pts[oi]
    u = -o / far[oi]
    nrm = np.array([-u[1], u[0]])
    r = np.linalg.norm(pts, axis=1)
    rmin, rmax = r.min(), r.max()
    rspan = max(0.001, rmax - rmin)
    prog = min(1.0, max(0.0, (g - start) / max(0.001, peak - start)))
    n = len(pts)
    area2 = 0.0
    for i in range(n):
        a, b = pts[i], pts[(i + 1) % n]
        area2 += a[0] * b[1] - b[0] * a[1]
    flip = 1.0 if area2 > 0 else -1.0
    out = []
    for i in range(n):
        p = pts[i]
        rel = p - o
        sv = rel @ u
        nv = rel @ nrm
        t_r = min(1.0, max(0.0, (rmax - r[i]) / rspan))
        wfac = 1.0 + widen * prog * t_r * t_r
        b = bulge * prog * t_r * t_r
        prev = pts[(i - 1) % n]
        nxt = pts[(i + 1) % n]
        t = nxt - prev
        L = np.linalg.norm(t)
        t = t / L if L > 1e-4 else np.array([1.0, 0.0])
        nr = np.array([t[1], -t[0]]) * flip
        out.append(o + u * (sv * g) + nrm * (nv * wfac) + nr * b)
    return np.array(out)


def pca(p):
    m = p.mean(axis=0)
    d = p - m
    cov = np.cov(d.T)
    ev, evec = np.linalg.eigh(cov)
    ev, evec = ev[::-1], evec[:, ::-1]
    proj = d @ evec[:, 0]
    perp = d @ evec[:, 1]
    return proj.max() - proj.min(), perp.max() - perp.min()


def area(p):
    x, y = p[:, 0], p[:, 1]
    return 0.5 * abs(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1)))


for name in ("P_ARR", "P_BIG", "P_SMALL", "P_BOT"):
    base = scaled(load_poly(name))
    L0, W0 = pca(base)
    A0 = area(base)
    print("\n%s  基准 L=%.1f W=%.1f A=%.0f" % (name, L0, W0, A0))
    for g in (0.58, 0.85, 1.00, 1.19, 1.40, 1.70, 2.00):
        p = grow(base.copy(), g)
        L, W = pca(p)
        print("   g=%.2f  L=%5.1f (×%.2f)  W=%5.1f (×%.2f)  A=%5.0f (×%.2f)"
              % (g, L, L / L0, W, W / W0, area(p), area(p) / A0))

print("\n目标（参考实测，中央箭）：L 24 → 61（×2.54），W 21 → 21（×1.00）")

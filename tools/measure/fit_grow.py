"""把「生长」从**单向拉伸**改成「拉长 + 收窄」，并在离线模型里解出曲线。

离线重放（`_geom_exp.py`）暴露了真正的差距：

    P_ARR   g=1.00  L=32.5  W=23.8   aspect 1.37
    P_ARR   g=2.00  L=63.7  W=24.8   aspect 2.57

    参考 f0       L=23.9  W=21.2    aspect 1.13
    参考 f4       L=61.0  W=20.6    aspect 2.96

即：参考在 5 帧里把箭**拉长了 2.5 倍而宽度一点没变**，我们是「长度和宽度一起涨」。
8× 放大图里「参考细长锐利、我们又短又胖」就是这么来的。

所以给变换加一个垂直方向系数 `thin`（垂直于脊线的偏移乘它），
然后用**参考逐帧实测的 (L,W)** 反解每帧应该取什么 (g, thin)。
"""
import io
import math
import re

import numpy as np
from PIL import Image

SRC = "scripts/ui/click_marker.gd"
S, SY = 1.04, 1.04
RC, OC = (101, 105), (1193, 707)
R, LIMIT, THR = 58, 45, 170


def load_poly(name):
    s = io.open(SRC, encoding="utf-8").read()
    m = re.search(r"const %s := \[(.*?)\n\]" % name, s, re.S)
    pts = [(float(a), float(b)) for a, b in
           re.findall(r"Vector2\(\s*(-?\d+\.?\d*)\s*,\s*(-?\d+\.?\d*)\s*\)", m.group(1))]
    return np.array(pts, dtype=np.float64)


def scaled(p):
    return np.stack([p[:, 0] * S, p[:, 1] * SY], axis=1)


def xform(pts, g, thin):
    far = np.linalg.norm(pts, axis=1)
    oi = int(np.argmax(far))
    o = pts[oi]
    u = -o / far[oi]
    nrm = np.array([-u[1], u[0]])
    out = []
    for p in pts:
        rel = p - o
        sv = rel @ u
        nv = rel @ nrm
        out.append(o + u * (sv * g) + nrm * (nv * thin))
    return np.array(out)


def pca(p):
    d = p - p.mean(axis=0)
    ev, evec = np.linalg.eigh(np.cov(d.T))
    ev, evec = ev[::-1], evec[:, ::-1]
    a = d @ evec[:, 0]
    b = d @ evec[:, 1]
    return a.max() - a.min(), b.max() - b.min()


def area(p):
    x, y = p[:, 0], p[:, 1]
    return 0.5 * abs(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1)))


# ---------------- 参考逐帧逐块实测（与 _perpiece.py 同口径）
def measure_ref():
    BASE = Image.open("_an/a001.png").convert("RGB")
    a0 = np.asarray(BASE.crop((RC[0] - R, RC[1] - R, RC[0] + R, RC[1] + R)), dtype=np.int16)
    b0 = (a0[:, :, 1] > THR) & (a0[:, :, 1] - a0[:, :, 0] > 25) & (a0[:, :, 1] - a0[:, :, 2] > 20)
    res = []
    for k in range(5):
        im = Image.open("_an/a%03d.png" % (29 + k)).convert("RGB")
        a = np.asarray(im.crop((RC[0] - R, RC[1] - R, RC[0] + R, RC[1] + R)), dtype=np.int16)
        yy, xx = np.mgrid[0:2 * R, 0:2 * R]
        inside = np.hypot(xx - R, yy - R) <= LIMIT
        m = (a[:, :, 1] > THR) & (a[:, :, 1] - a[:, :, 0] > 25) & (a[:, :, 1] - a[:, :, 2] > 20) & inside & ~b0
        res.append(m)
    return res


def comps(m, minpx=30):
    seen = np.zeros_like(m)
    out = []
    h, w = m.shape
    for y in range(h):
        for x in range(w):
            if not m[y, x] or seen[y, x]:
                continue
            st = [(x, y)]
            seen[y, x] = True
            pts = []
            while st:
                cx, cy = st.pop()
                pts.append((cx, cy))
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = cx + dx, cy + dy
                    if 0 <= nx < w and 0 <= ny < h and m[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        st.append((nx, ny))
            if len(pts) >= minpx:
                out.append(np.array(pts, float))
    out.sort(key=len, reverse=True)
    return out


NAMES = ("P_ARR", "P_BIG", "P_SMALL", "P_BOT")
POLY = {n: scaled(load_poly(n)) for n in NAMES}

print("参考逐帧（块按面积降序）:")
tgt = {}
for k, m in enumerate(measure_ref()):
    rows = []
    for c in comps(m):
        L, W = pca(c)
        rows.append((L, W, len(c)))
    tgt[k] = rows
    print("  f%d  " % k + "  ".join("L%.0f/W%.0f(%d)" % r for r in rows))

# ---------------- 反解 (g, thin)：用「四块都乘同一对 (g,thin)」去凑参考的 L 分布
print("\n反解每帧最佳 (g, thin)  —— 目标：四块 L 与参考的前 N 长一致")
best = {}
for k in range(5):
    tL = sorted([r[0] for r in tgt[k]], reverse=True)
    bg, bt, be = 1.0, 1.0, 1e9
    for g in np.arange(0.30, 3.01, 0.02):
        for th in np.arange(0.60, 1.31, 0.02):
            Ls = sorted([pca(xform(POLY[n].copy(), g, th))[0] for n in NAMES], reverse=True)
            e = sum((Ls[i] - tL[i]) ** 2 for i in range(len(tL)))
            if e < be:
                be, bg, bt = e, g, th
    best[k] = (bg, bt, be)
    Ls = sorted([pca(xform(POLY[n].copy(), bg, bt))[0] for n in NAMES], reverse=True)
    Ws = sorted([pca(xform(POLY[n].copy(), bg, bt))[1] for n in NAMES], reverse=True)
    print("  f%d  g=%.2f thin=%.2f  → L %s | 目标 L %s"
          % (k, bg, bt, " ".join("%.0f" % v for v in Ls), " ".join("%.0f" % v for v in tL)))
    print("         W %s | 目标 W %s"
          % (" ".join("%.0f" % v for v in Ws),
             " ".join("%.0f" % r[1] for r in sorted(tgt[k], key=lambda r: -r[0]))))

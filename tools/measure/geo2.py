"""四块几何量的**干净**测量（阈值 G>170 + 扣空白帧基线）。

之前所有「外径 41~43」「bbox 80×58」这些数都是在更脏的掩码上量的。这里一次把
下面这些量按帧列清楚，供本轮改参时对照（参考 vs 我们，同一套口径）：

  outer  最远像素到格心的半径（四块里最大的那个）
  hole   中心 0~6px 环带里**没有**像素的比例（越大越"中间是空的"）
  bbox   所有像素的包围盒宽×高
  n      像素数
  comps  连通块数（参考 4→3，代表尖端最后叠在一起）
"""
import math
import numpy as np
from PIL import Image

U = ".appdata/Godot/app_userdata/\u6df1\u6d77\u9b54\u5854 DeepSea Tower"
RC, OC = (101, 105), (1193, 707)
R, LIMIT, THR = 58, 45, 170


def grid(path, c):
    im = Image.open(path).convert("RGB")
    a = np.asarray(im.crop((c[0] - R, c[1] - R, c[0] + R, c[1] + R)), dtype=np.int16)
    yy, xx = np.mgrid[0:2 * R, 0:2 * R]
    inside = np.hypot(xx - R, yy - R) <= LIMIT
    m = (a[:, :, 1] > THR) & (a[:, :, 1] - a[:, :, 0] > 25) & (a[:, :, 1] - a[:, :, 2] > 20) & inside
    return m


BASER = grid("_an/a001.png", RC)
BASEO = grid(U + "/seq_08.png", OC)


def ncomp(m, minpx=30):
    seen = np.zeros_like(m)
    n = 0
    h, w = m.shape
    for y in range(h):
        for x in range(w):
            if not m[y, x] or seen[y, x]:
                continue
            st = [(x, y)]
            seen[y, x] = True
            cnt = 0
            while st:
                cx, cy = st.pop()
                cnt += 1
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = cx + dx, cy + dy
                    if 0 <= nx < w and 0 <= ny < h and m[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        st.append((nx, ny))
            if cnt >= minpx:
                n += 1
    return n


def metrics(m):
    ys, xs = np.nonzero(m)
    if len(xs) == 0:
        return None
    dx, dy = xs - R, ys - R
    rr = np.hypot(dx, dy)
    core = rr <= 6.0
    hole = 1.0 - (core.sum() / max(1, core.size))
    return dict(n=int(m.sum()), outer=float(rr.max()), hole=100.0 * hole,
                w=int(xs.max() - xs.min() + 1), h=int(ys.max() - ys.min() + 1),
                comps=ncomp(m))


def show(tag, m):
    d = metrics(m)
    if d is None:
        print("%s  空" % tag)
        return
    print("%s n=%4d outer=%5.1f hole=%5.1f%% bbox=%d×%d comps=%d"
          % (tag, d["n"], d["outer"], d["hole"], d["w"], d["h"], d["comps"]))


print("=== 参考（a029~a033）===")
for k in range(5):
    show("REF f%d" % k, grid("_an/a%03d.png" % (29 + k), RC) & ~BASER)
print("\n=== 我们（seq_00~04）===")
for k in range(5):
    show("OUR f%d" % k, grid(U + "/seq_%02d.png" % k, OC) & ~BASEO)

"""碎片分布：**大窗口**（r<150）量，椭圆剔除环带。

## 前两版都栽在窗口上

`sweep_spread.py`：窗口 80、圆环带剔除 —— 把椭圆环的上下两段算成箭头。
`sweep_spread2.py`：窗口仍是 80 —— `spread=1.60` 时碎片被推到 80 以外，
**直接被窗口裁掉**，于是"总像素 59"，看起来像"碎片太小"，其实是被切了。

这一版把窗口放到 150（参考 240px 图里足够容纳整个标记 + 外圈），
并且用椭圆归一化半径剔除环带。所有参数组合在同一口径下比较。
"""
import numpy as np
from PIL import Image

U = ".appdata/Godot/app_userdata/\u6df1\u6d77\u9b54\u5854 DeepSea Tower"
OC = (1194, 706)
RC = (101, 105)
BINS = [(0, 16), (16, 28), (28, 40), (40, 54), (54, 70), (70, 90), (90, 120)]


def hist(path, cx, cy, rx, ry, q_tol=0.24, rmax=150):
    a = np.asarray(Image.open(path).convert("RGB"), dtype=np.float64)
    H, W, _ = a.shape
    yy, xx = np.mgrid[0:H, 0:W]
    dx = (xx - cx).astype(float)
    dy = (yy - cy).astype(float)
    rr = np.hypot(dx, dy)
    q = np.sqrt((dx / rx) ** 2 + (dy / ry) ** 2)
    m = (a[:, :, 1] > 140) & (a[:, :, 1] - a[:, :, 0] > 40) & (a[:, :, 1] - a[:, :, 2] > 35)
    m = m & (rr < rmax) & (np.abs(q - 1.0) > q_tol)
    return np.array([int((m & (rr >= lo) & (rr < hi)).sum()) for lo, hi in BINS], dtype=int)


def show(tag, h):
    print("%s  %s   n=%4d" % (tag, " ".join("%5d" % v for v in h), h.sum()))


V = 1.1157
print("档位:               0-16  16-28 28-40 40-54 54-70 70-90 90-120")
# 参考三个脉冲的点击帧与后一帧
show("REF a026 f0 ", hist("_an/a026.png", RC[0], RC[1], 84.0, 64.7))
show("REF a027 f1 ", hist("_an/a027.png", RC[0], RC[1], 57.2, 44.0))
show("REF a028 f2 ", hist("_an/a028.png", RC[0], RC[1], 36.4, 26.0))
show("REF a029 f3 ", hist("_an/a029.png", RC[0], RC[1], 9999, 9999))
print()
for k in range(8):
    show("OUR tl_%02d t=%.3f" % (k, k / 30.0),
         hist(U + "/tl_%02d.png" % k, OC[0], OC[1], 74.0 * V, 74.0 * 0.77 * V))

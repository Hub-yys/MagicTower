"""用**椭圆归一化半径**剔除环带，再量箭头（之前用圆环带剔错了）。

## 上一版错在哪

`sweep_spread.py` 用 `|r - 74*view_scale| > 12` 剔环 —— 那是**圆**的容差带。
但环是椭圆（rx=74、ry=57 node-local），竖直方向半径只有 57×1.116=63.6。
于是椭圆的上、下两段（r≈63）**落在容差带外面，被当成"箭头"算进去了**：

```
dy=-60  dx: -47..46 n=351     ← 这是环的顶弧，不是箭头
dy=+60  dx: -43..43 n=367     ← 这是环的底弧
```

那两段加起来 ≈ 700 像素，正是「我们总像素 1188 vs 参考 647」的全部来源。
参考那边同样剔错，所以两边都被污染，只是我们的环更粗、污染更多。

## 正确的口径

把像素投到**椭圆归一化坐标** `q = sqrt((dx/rx)² + (dy/ry)²)`：
  · q ≈ 1 的那一圈是环
  · q 明显小于 1 的是箭头
剔除 `|q-1| < 0.22` 即可，且与半径无关、对椭圆天然正确。
"""
import numpy as np
from PIL import Image

U = ".appdata/Godot/app_userdata/\u6df1\u6d77\u9b54\u5854 DeepSea Tower"
OC = (1194, 706)
RC = (101, 105)
BINS = [(0, 12), (12, 20), (20, 28), (28, 36), (36, 46), (46, 56), (56, 70)]


def hist(path, cx, cy, rx, ry, q_tol=0.22, rmax=80):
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


# 参考 a026：环 rx=84 ry=64.7（ref px），箭头中心 (101,105)
ref = hist("_an/a%03d.png" % 26, RC[0], RC[1], 84.0, 84.0 * 0.77)
print("REF a026 f0（椭圆剔除后） %s  合计 %d" % (" ".join("%5d" % v for v in ref), ref.sum()))
ref29 = hist("_an/a%03d.png" % 29, RC[0], RC[1], 999, 999)  # 无环，不用剔
print("REF a029 f3（无环）       %s  合计 %d" % (" ".join("%5d" % v for v in ref29), ref29.sum()))

V = 1.1157
print("\n我们 tl（环 rx=74 ry=57 node-local → ×view_scale）")
for k in range(8):
    h = hist(U + "/tl_%02d.png" % k, OC[0], OC[1], 74.0 * V, 74.0 * 0.77 * V)
    print("  tl_%02d t=%.3f  %s   n=%4d" % (k, k / 30.0, " ".join("%5d" % v for v in h), h.sum()))

print("\n档位:              0-12  12-20 20-28 28-36 36-46 46-56 56-70")

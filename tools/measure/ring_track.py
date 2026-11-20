"""参考里那道**大环**的精确轨迹（用半径直方图，不用连通块）。

上一版用连通块分「环 / 箭头」，但箭头在成长初期也会连成一个大块，
分类会互相污染。这一版直接看**半径分布**：

  对每一帧，把所有绿像素到「环心」的半径做直方图（1px 一档）。
  一个真正的环 = 某个半径档附近有一个**又高又窄**的峰，且该半径 > 40。
  四支箭头 = 半径分布在 10~45 之间铺开，没有窄峰。

环心不是窗口中心：环和箭头都以**点击点**为心，而点击点不一定在窗口正中。
这里用「同心性」打分反解环心：对候选圆心 (cx,cy) 计算像素半径直方图的峰值锐度，
取锐度最高者。
"""
import math
import numpy as np
from PIL import Image

W = 240
CX, CY = 101, 105


def green(k):
    im = Image.open("_an/a%03d.png" % k).convert("RGB")
    a = np.asarray(im, dtype=np.int16)
    return (a[:, :, 1] > 140) & (a[:, :, 1] - a[:, :, 0] > 40) & (a[:, :, 1] - a[:, :, 2] > 35), a


def ring_score(ys, xs, cx, cy):
    r = np.hypot(xs - cx, ys - cy)
    h, _ = np.histogram(r, bins=np.arange(0, 140, 1.0))
    if h.sum() < 200:
        return 0.0, 0.0
    # 用 3 档滑动和找最窄而高的峰
    s = h[:-2] + h[1:-1] + h[2:]
    i = int(np.argmax(s))
    peak = float(s[i]) / 3.0
    frac = peak / (h.sum() / 140.0)          # 峰高 / 平均密度 = 锐度
    return frac, float(i + 1)


for k in range(14, 45):
    m, a = green(k)
    ys, xs = np.nonzero(m)
    if len(xs) < 200:
        print("a%03d  n=%4d   --" % (k, len(xs)))
        continue
    best = (0.0, 0, 0, 0.0)
    for cx in range(CX - 14, CX + 15, 2):
        for cy in range(CY - 14, CY + 15, 2):
            s, r = ring_score(ys, xs, cx, cy)
            if s > best[0]:
                best = (s, cx, cy, r)
    sharp, cx, cy, r = best
    is_ring = "环" if sharp > 2.2 and r > 38 else "  "
    print("a%03d  n=%4d  心(%d,%d)  峰半径 %5.1f  锐度 %5.2f  %s"
          % (k, len(xs), cx, cy, r, sharp, is_ring))

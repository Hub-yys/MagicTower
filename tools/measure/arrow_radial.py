"""点击后每一帧，箭头像素落在哪些半径上（去掉环带）。

问题：参考在点击那一帧（a026）中心 30px 内**一个绿像素都没有**，箭头只在外圈；
我们同一时刻已经有 424 个。要么参考的箭头从外往里长，要么它们一开始就很小。

这个脚本给出证据：按 6px 一档统计箭头像素的径向分布（环带内的先剔除）。
"""
import numpy as np
from PIL import Image

RC = (101, 105)
U = ".appdata/Godot/app_userdata/\u6df1\u6d77\u9b54\u5854 DeepSea Tower"
OC = (1194, 706)


def hist(path, cx, cy, ring_r=None):
    a = np.asarray(Image.open(path).convert("RGB"), dtype=np.float64)
    H, W, _ = a.shape
    yy, xx = np.mgrid[0:H, 0:W]
    rr = np.hypot(xx - cx, yy - cy)
    m = (a[:, :, 1] > 140) & (a[:, :, 1] - a[:, :, 0] > 40) & (a[:, :, 1] - a[:, :, 2] > 35)
    if ring_r is not None:
        m = m & (np.abs(rr - ring_r) > 11)
    m = m & (rr < 70)
    bins = [(0, 12), (12, 20), (20, 28), (28, 36), (36, 46), (46, 56), (56, 70)]
    out = []
    for lo, hi in bins:
        sel = m & (rr >= lo) & (rr < hi)
        out.append(int(sel.sum()))
    return out, int(m.sum())


print("参考脉冲 A（a026 起，环半径 84/57/36/-）")
for i, k in enumerate(range(26, 34)):
    ring = {26: 84, 27: 57, 28: 36}.get(k)
    h, n = hist("_an/a%03d.png" % k, *RC, ring)
    print("  a%03d f%d ring=%-4s  n=%4d  %s" % (k, i, str(ring), n, " ".join("%5d" % v for v in h)))

print("\n我们 cyc（t=0.055+k/30，环半径 74→24 收回）")
for k in range(7):
    h, n = hist(U + "/cyc_%02d.png" % k, *OC, None)
    print("  cyc%d t=%.3f        n=%4d  %s" % (k, 0.055 + k / 30.0, n, " ".join("%5d" % v for v in h)))

print("\n档位：      0-12  12-20 20-28 28-36 36-46 46-56 56-70")

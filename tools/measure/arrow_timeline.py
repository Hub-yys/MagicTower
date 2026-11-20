"""箭头簇的**成长时序**：只统计半径 <30px（环永远进不去），按 1/30s 逐帧量。

参考里有三个脉冲，每个脉冲的箭头都从 0 长起来（a026 那帧箭头区是 0）。
我们只有一个脉冲，但同样应该"环收回之后箭头才明显"。
对齐方式：以点击帧为 t=0，把参考三个脉冲的箭头区像素数按帧列出来，
再列我们 cyc 序列的同口径数字。
"""
import numpy as np
from PIL import Image

U = ".appdata/Godot/app_userdata/\u6df1\u6d77\u9b54\u5854 DeepSea Tower"
RC = (101, 105)          # 参考里点击点
OC = (1194, 706)         # 我们截图里标记中心


def arrow_zone(path, cx, cy, rmax=30):
    a = np.asarray(Image.open(path).convert("RGB"), dtype=np.float64)
    H, W, _ = a.shape
    yy, xx = np.mgrid[0:H, 0:W]
    rr = np.hypot(xx - cx, yy - cy)
    zone = rr < rmax
    m = (a[:, :, 1] > 140) & (a[:, :, 1] - a[:, :, 0] > 40) & (a[:, :, 1] - a[:, :, 2] > 35)
    sel = m & zone
    n = int(sel.sum())
    if n == 0:
        return 0, 0.0
    return n, float(a[sel][:, 1].mean())


PULSES = [(26, "脉冲A a026+"), (21, "脉冲B a021+")]
print("=== 参考：三个脉冲各自从点击帧起的箭头区像素数 ===")
for start, name in PULSES:
    row = []
    for k in range(start, min(start + 8, 41)):
        n, g = arrow_zone("_an/a%03d.png" % k, *RC)
        row.append("%d:%4d" % (k - start, n))
    print("  %-14s %s" % (name, "  ".join(row)))

print("\n=== 参考：a029~a033（环消失后的 5 帧）===")
row = []
for k in range(29, 34):
    n, g = arrow_zone("_an/a%03d.png" % k, *RC)
    row.append("%d:%4d" % (k - 29, n))
print("  " + "  ".join(row))

print("\n=== 我们：cyc 序列（t = 0.055 + k/30）===")
row = []
for k in range(10):
    n, g = arrow_zone(U + "/cyc_%02d.png" % k, *OC)
    row.append("k%d:%4d" % (k, n))
print("  " + "  ".join(row))

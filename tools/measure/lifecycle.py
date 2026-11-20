"""参考录像 79 帧的**完整生命周期**（不是只挑 5 帧看）。

上几轮一直拿 a029~a033 这 5 帧当"全部"，但那是 0.167 秒的片段；
用户说"实际效果完全不一样"时看的是**整段**：标记什么时候出现、怎么长、
亮多久、怎么消失、消失后还有没有残留。这里把 79 帧一个不落地量出来。

指标（窗口半径 60，绿掩码 G>150 且 G-R>50 且 G-B>45）：
  n      绿像素数（形状还在不在）
  mean   RGB 均值（整体亮度走向）
  rmax   最远像素到窗口中心的半径（形状扩散/收缩）
  outer  最外 2px 环带的平均颜色（看描边还在不在）
"""
import math
import numpy as np
from PIL import Image

R = 60
CX, CY = 101, 105


def m_and_stats(path):
    im = Image.open(path).convert("RGB")
    a = np.asarray(im.crop((CX - R, CY - R, CX + R, CY + R)), dtype=np.int16)
    yy, xx = np.mgrid[0:2 * R, 0:2 * R]
    rr = np.hypot(xx - R, yy - R)
    m = (a[:, :, 1] > 150) & (a[:, :, 1] - a[:, :, 0] > 50) & (a[:, :, 1] - a[:, :, 2] > 45)
    n = int(m.sum())
    if n == 0:
        return dict(n=0, mean=(0, 0, 0), rmax=0.0, out=(0, 0, 0))
    px = a[m]
    rmax = float(rr[m].max())
    outer = (rr > rmax - 2.0) & m
    o = a[outer].mean(axis=0) if outer.any() else np.zeros(3)
    return dict(n=n, mean=tuple(px.mean(axis=0).astype(int)), rmax=rmax,
                out=tuple(o.astype(int)))


print("帧   时间      n    rmax   mean RGB          最外2px环带")
prev_n = 0
for k in range(1, 80):
    d = m_and_stats("_an/a%03d.png" % k)
    mark = ""
    if prev_n == 0 and d["n"] > 0:
        mark = "  <<< 出现"
    if prev_n > 0 and d["n"] == 0:
        mark = "  <<< 消失"
    if d["n"] > 0 and d["n"] < 200 and prev_n > 400:
        mark = "  <<< 陡降"
    prev_n = d["n"]
    print("a%03d %5.3fs %5d %6.1f  (%3d,%3d,%3d)   (%3d,%3d,%3d)%s"
          % (k, (k - 1) / 30.0, d["n"], d["rmax"], d["mean"][0], d["mean"][1], d["mean"][2],
             d["out"][0], d["out"][1], d["out"][2], mark))

"""颜色结构对照（这是「看起来像塑料贴纸」的真正量度）。

形状已经对到 IoU 0.61 / bbox 差 5px 了，剩下的观感差在**颜色分布**。
参考的实测（docs/FIXES.md 第十四改）：每帧有 238 种颜色、top10 只占 33.7%，
三种成分占比稳定在 bright≈27~47% / pure≈26~91% / dark≈17~83%。

这里按同一口径（绿掩码内）输出：
  · bright  R>140 且 G>240   —— 「亮黄」高光
  · pure    R<90             —— 「纯绿」
  · dark    R<70             —— 「暗绿」描边
  · B      蓝色通道均值       —— ★ 这一项是关键：参考 B≈32，我们一旦上 100+
                                就是「发白/发灰」，绿掩码自己都会把它切掉
"""
import numpy as np
from PIL import Image

U = ".appdata/Godot/app_userdata/\u6df1\u6d77\u9b54\u5854 DeepSea Tower"
RC, OC = (101, 105), (1193, 707)
R, LIMIT = 58, 45


def stats(path, c):
    im = Image.open(path).convert("RGB")
    a = np.asarray(im.crop((c[0] - R, c[1] - R, c[0] + R, c[1] + R)), dtype=np.int16)
    yy, xx = np.mgrid[0:2 * R, 0:2 * R]
    inside = np.hypot(xx - R, yy - R) <= LIMIT
    # 只要「是标记」的像素：用很松的绿判据，把高光/描边都收进来
    m = (a[:, :, 1] - a[:, :, 0] > 20) & (a[:, :, 1] > 120) & inside
    n = int(m.sum())
    if n == 0:
        return None
    px = a[m]
    Rc, Gc, Bc = px[:, 0], px[:, 1], px[:, 2]
    bright = float(((Rc > 140) & (Gc > 240)).sum()) / n * 100
    pure = float((Rc < 90).sum()) / n * 100
    dark = float((Rc < 70).sum()) / n * 100
    colors = len(set(map(tuple, px.tolist())))
    # top10 颜色占比
    from collections import Counter
    top = Counter(map(tuple, px.tolist())).most_common(10)
    top10 = 100.0 * sum(c for _, c in top) / n
    return dict(n=n, bright=bright, pure=pure, dark=dark,
                b=float(Bc.mean()), g=float(Gc.mean()), r=float(Rc.mean()),
                colors=colors, top10=top10)


print("=== 参考 ===")
for k in range(5):
    d = stats("_an/a%03d.png" % (29 + k), RC)
    print("REF f%d n=%4d bright=%5.1f%% pure=%5.1f%% dark=%5.1f%%  meanRGB=(%3.0f,%3.0f,%3.0f) "
          "色数=%3d top10=%5.1f%%" % (k, d["n"], d["bright"], d["pure"], d["dark"],
                                      d["r"], d["g"], d["b"], d["colors"], d["top10"]))
print("\n=== 我们 ===")
for k in range(5):
    d = stats(U + "/seq_%02d.png" % k, OC)
    print("OUR f%d n=%4d bright=%5.1f%% pure=%5.1f%% dark=%5.1f%%  meanRGB=(%3.0f,%3.0f,%3.0f) "
          "色数=%3d top10=%5.1f%%" % (k, d["n"], d["bright"], d["pure"], d["dark"],
                                      d["r"], d["g"], d["b"], d["colors"], d["top10"]))

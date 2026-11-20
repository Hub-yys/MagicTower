"""掩码基线污染检查。

在**没有任何标记**的帧上跑同一个绿掩码：
  · 我们：`seq_08.png`（t=0.60，标记早已消失）
  · 参考：`_an/a001.png`（第 1 帧，点击前）
如果这些帧也有一堆「绿像素」，那它们就是地图装饰/地面，必须从对比里扣掉，
否则会系统性高估一方的像素数（上一轮那个「我们多 25%」很可能就是这么来的）。
"""
import math
from PIL import Image

U = ".appdata/Godot/app_userdata/\u6df1\u6d77\u9b54\u5854 DeepSea Tower"
R = 60


def scan(path, cx, cy, tag):
    im = Image.open(path).convert("RGB")
    crop = im.crop((cx - R, cy - R, cx + R, cy + R))
    px = crop.load()
    hits = []
    for y in range(2 * R):
        for x in range(2 * R):
            r = math.hypot(x - R, y - R)
            if r > 46:
                continue
            p = px[x, y]
            if p[1] > 90 and p[1] - p[0] > 25 and p[1] - p[2] > 20:
                hits.append((x - R, y - R, p))
    print("%s  绿像素=%d" % (tag, len(hits)))
    # 按半径分组，看是不是集中在某几个装饰上
    for lo, hi in ((0, 20), (20, 32), (32, 40), (40, 46)):
        sel = [h for h in hits if lo <= math.hypot(h[0], h[1]) < hi]
        print("    r %2d-%2d : %3d" % (lo, hi, len(sel)))
    if hits:
        cols = {}
        for _, _, p in hits:
            k = (p[0] // 24 * 24, p[1] // 24 * 24, p[2] // 24 * 24)
            cols[k] = cols.get(k, 0) + 1
        top = sorted(cols.items(), key=lambda kv: -kv[1])[:4]
        print("    主色:", " ".join("%s×%d" % (c, n) for c, n in top))
    return hits


scan(U + "/seq_08.png", 1193, 707, "OUR  空白帧 seq_08 (t=0.60)")
scan(U + "/seq_00.png", 1193, 707, "OUR  f0")
print()
scan("_an/a001.png", 101, 105, "REF  空白帧 a001 (点击前)")
scan("_an/a029.png", 101, 105, "REF  f0 (a029)")

"""四块在**极坐标**上是否一致：每块质心的方向角 + 距格心的距离。

整幅 IoU 卡在 0.55 而像素总量已经对得上（796/806、1022/1093），说明差的不是
"多一块/少一块面积"，而是**块被放在了不同的角度上**，或者形状整体转了。
这个脚本把四块的 (角度, 半径) 列出来直接比，一眼能看出是不是排列方式不同。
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
    return (a[:, :, 1] > THR) & (a[:, :, 1] - a[:, :, 0] > 25) & (a[:, :, 1] - a[:, :, 2] > 20) & inside


BASER = grid("_an/a001.png", RC)
BASEO = grid(U + "/seq_08.png", OC)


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


def polar(c):
    mx, my = c[:, 0].mean() - R, c[:, 1].mean() - R
    ang = math.degrees(math.atan2(my, mx)) % 360.0     # 0=右, 90=下（屏幕坐标）
    return ang, math.hypot(mx, my)


for k in range(5):
    rr = comps(grid("_an/a%03d.png" % (29 + k), RC) & ~BASER)
    oo = comps(grid(U + "/seq_%02d.png" % k, OC) & ~BASEO)
    rp = sorted([polar(c) for c in rr])
    op = sorted([polar(c) for c in oo])
    print("\nf%d" % k)
    print("  REF " + "  ".join("%5.1f°@%4.1f(%4d)" % (a, r, len(c)) for (a, r), c in zip(rp, rr)))
    print("  OUR " + "  ".join("%5.1f°@%4.1f(%4d)" % (a, r, len(c)) for (a, r), c in zip(op, oo)))

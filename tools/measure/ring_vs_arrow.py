"""把参考里的**两个东西分开**：环形冲击波（大、细、整圈） vs 落点箭头（小、实、四块）。

之前十五版一直在比 a029~a033 这 5 帧，而接触表（`_life.png`）一看就明白：
真实的一次点击是「一个**几乎撑满格子的整圆** + 四支箭头」，圆在 a021 / a027 / a034
反复出现（每次点击一个），直径比箭头大一倍以上，而我们的实现里**根本没有这个圆**
（`_shock` 只画一段弧，且半径从 100 收到 58 —— 但它在我们的截图里一根线都看不见）。

分类判据（按连通块形状，不按时间）：
  · 面积 >= 400 且「空心度」高（包围盒内像素占比 < 0.45）→ 环
  · 其余 → 箭头
"""
import math
import numpy as np
from PIL import Image

R, CX, CY = 120, 101, 105


def analysis(k):
    im = Image.open("_an/a%03d.png" % k).convert("RGB")
    a = np.asarray(im.crop((CX - R, CY - R, CX + R, CY + R)), dtype=np.int16)
    yy, xx = np.mgrid[0:2 * R, 0:2 * R]
    m = (a[:, :, 1] > 130) & (a[:, :, 1] - a[:, :, 0] > 35) & (a[:, :, 1] - a[:, :, 2] > 30)
    # 连通块（4 邻域）
    seen = np.zeros_like(m)
    comps = []
    h, w = m.shape
    ys, xs = np.nonzero(m)
    for y0, x0 in zip(ys, xs):
        if seen[y0, x0]:
            continue
        st = [(x0, y0)]
        seen[y0, x0] = True
        pts = []
        while st:
            x, y = st.pop()
            pts.append((x, y))
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h and m[ny, nx] and not seen[ny, nx]:
                    seen[ny, nx] = True
                    st.append((nx, ny))
        if len(pts) >= 40:
            comps.append(np.array(pts, float))
    rings, arrows = [], []
    for c in comps:
        x0, x1 = c[:, 0].min(), c[:, 0].max()
        y0, y1 = c[:, 1].min(), c[:, 1].max()
        bw, bh = x1 - x0 + 1, y1 - y0 + 1
        fill = len(c) / (bw * bh)
        rr = np.hypot(c[:, 0] - R, c[:, 1] - R)
        item = dict(n=len(c), r=float(rr.mean()), rmin=float(rr.min()), rmax=float(rr.max()),
                    fill=fill, bw=bw, bh=bh,
                    rgb=tuple(a[c[:, 1].astype(int), c[:, 0].astype(int)].mean(axis=0).astype(int)))
        if len(c) >= 400 and fill < 0.45 and rr.max() > 55:
            rings.append(item)
        else:
            arrows.append(item)
    return rings, arrows


print("帧    环：个数 半径(均/内/外)  像素  填充率  RGB          箭头：个数 像素")
for k in list(range(20, 45)):
    rings, arrows = analysis(k)
    rs = "  ".join("r%.0f(%.0f~%.0f) n%d fill%.2f (%d,%d,%d)"
                   % (x["r"], x["rmin"], x["rmax"], x["n"], x["fill"], *x["rgb"]) for x in rings)
    ar = " n=%d" % sum(x["n"] for x in arrows) if arrows else " -"
    print("a%03d  %d 个  %-58s | %d%s" % (k, len(rings), rs or "-", len(arrows), ar))

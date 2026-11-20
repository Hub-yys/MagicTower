"""逐块（连通块）配对的形状差异。

整幅 IoU 0.50 说明不了问题在哪：四块里可能三块很准、一块错得离谱。
这里做**连通块配对**（按质心最近、四块各自一对），每对单独报：
  · 质心偏移 (dx,dy)
  · 面积比 ours/ref
  · PCA 主轴长 L 与短轴 W
  · 形状的「沿脊线剖面」—— 从外端往格心每 4px 一圈的宽度，5 个数
最后拼一张 4 行 × 5 帧的对照图，每格是单块轮廓的叠加（白=重合、红=参考多、蓝=我们多）。

用 numpy 是必须的：纯 Python 对 120×120 做连通域 + 逐像素，5 帧 × 2 边要跑一分多钟。
"""
import math
import numpy as np
from PIL import Image, ImageDraw

U = ".appdata/Godot/app_userdata/\u6df1\u6d77\u9b54\u5854 DeepSea Tower"
MINE = U + "/seq_%02d.png"
REF = "_an/a%03d.png"
RC = (101, 105)
OC = (1193, 707)
R = 58
LIMIT = 45
THR = 170


def grid(im, c):
    """返回布尔矩阵 (2R,2R)，已裁掉 LIMIT 之外。"""
    x0, y0 = c[0] - R, c[1] - R
    a = np.asarray(im.crop((x0, y0, x0 + 2 * R, y0 + 2 * R)).convert("RGB"), dtype=np.int16)
    yy, xx = np.mgrid[0:2 * R, 0:2 * R]
    inside = np.hypot(xx - R, yy - R) <= LIMIT
    m = (a[:, :, 1] > THR) & (a[:, :, 1] - a[:, :, 0] > 25) & (a[:, :, 1] - a[:, :, 2] > 20) & inside
    return m


BASE_R = grid(Image.open("_an/a001.png").convert("RGB"), RC)
BASE_O = grid(Image.open(MINE % 8).convert("RGB"), OC)


def comps(m, minpx=30):
    """4 邻域洪水填充（纯 numpy 逐点，块数极少）。"""
    seen = np.zeros_like(m, dtype=bool)
    out = []
    h, w = m.shape
    for y in range(h):
        for x in range(w):
            if not m[y, x] or seen[y, x]:
                continue
            stack = [(x, y)]
            seen[y, x] = True
            pts = []
            while stack:
                cx, cy = stack.pop()
                pts.append((cx, cy))
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = cx + dx, cy + dy
                    if 0 <= nx < w and 0 <= ny < h and m[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        stack.append((nx, ny))
            if len(pts) >= minpx:
                out.append(np.array(pts, dtype=np.float64))
    out.sort(key=len, reverse=True)
    return out


def pca(c):
    mx, my = c[:, 0].mean(), c[:, 1].mean()
    d = c - np.array([mx, my])
    cov = np.cov(d.T)
    evals, evecs = np.linalg.eigh(cov)
    order = np.argsort(evals)[::-1]
    evals, evecs = evals[order], evecs[:, order]
    proj = d @ evecs[:, 0]
    perp = d @ evecs[:, 1]
    return (mx, my), (proj.max() - proj.min()), (perp.max() - perp.min()), evecs[:, 0]


def pair(rc, oc):
    """贪心配对：每块参考找最近的未占用我们块。"""
    used, out = set(), []
    for i, a in enumerate(rc):
        ca = a.mean(axis=0)
        best, bj = 1e9, -1
        for j, b in enumerate(oc):
            if j in used:
                continue
            d = float(np.hypot(*(ca - b.mean(axis=0))))
            if d < best:
                best, bj = d, j
        if bj >= 0:
            used.add(bj)
            out.append((i, bj))
    return out


for k in range(5):
    r = grid(Image.open(REF % (29 + k)).convert("RGB"), RC) & ~BASE_R
    o = grid(Image.open(MINE % k).convert("RGB"), OC) & ~BASE_O
    rc, oc = comps(r), comps(o)
    pr = pca(rc[0]) if rc else None
    print("\n=== f%d  参考 %d 块 / 我们 %d 块 ===" % (k, len(rc), len(oc)))
    for i, j in pair(rc, oc):
        (mx, my), L1, W1, _ = pca(rc[i])
        (nx, ny), L2, W2, _ = pca(oc[j])
        print("  块%d 面积 %4d→%4d (%+.0f%%)  质心(%+.1f,%+.1f)  L %4.1f→%4.1f  W %4.1f→%4.1f"
              % (i, len(rc[i]), len(oc[j]), 100.0 * (len(oc[j]) - len(rc[i])) / max(1, len(rc[i])),
                 nx - mx, ny - my, L1, L2, W1, W2))

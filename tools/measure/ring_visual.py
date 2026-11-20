"""把检测到的圆**画回原帧**，确认它真的是那道环，而不是量错了。

十五版以来所有关于环的结论都来自"统计数字"，但从没有人把它画回去看一眼。
这里对每个检出圆的帧，画三条辅助线：
  · 白色细圆 = 拟合出的圆心/半径
  · 黄色短线 = 该帧检测到的角度覆盖（每 10° 一段）
并且并排放上原帧，方便判断"这个圆到底是不是我看到的那道环"。
"""
import math
import numpy as np
from PIL import Image, ImageDraw

W = 240
Z = 2
CASES = [21, 22, 26, 27, 28, 34, 35]


def load(k):
    a = np.asarray(Image.open("_an/a%03d.png" % k).convert("RGB"), dtype=np.float64)
    return a


def mask(a):
    return (a[:, :, 1] > 140) & (a[:, :, 1] - a[:, :, 0] > 40) & (a[:, :, 1] - a[:, :, 2] > 35)


def circle_vote(a, m, rmin=25, rmax=115):
    ys, xs = np.nonzero(m)
    if len(xs) < 200:
        return None
    best = None
    for cx in range(40, 201, 3):
        for cy in range(40, 201, 3):
            rr = np.hypot(xs - cx, ys - cy)
            ang = (np.arctan2(ys - cy, xs - cx) % (2 * math.pi)) / (2 * math.pi) * 72
            ai = ang.astype(int)
            for r in np.arange(rmin, rmax, 1.0):
                sel = np.abs(rr - r) <= 1.6
                if sel.sum() < 40:
                    continue
                cov = len(np.unique(ai[sel]))
                score = cov + sel.sum() / 90.0
                if best is None or score > best[0]:
                    best = (score, cx, cy, float(r), cov, sel.copy())
    return best


sheet = Image.new("RGB", (W * Z * 2, (W * Z + 18) * len(CASES) + 8), (12, 12, 14))
d = ImageDraw.Draw(sheet)
for i, k in enumerate(CASES):
    a = load(k)
    m = mask(a)
    got = circle_vote(a, m)
    base = Image.open("_an/a%03d.png" % k).convert("RGB").resize((W * Z, W * Z), Image.LANCZOS)
    over = base.copy()
    dr = ImageDraw.Draw(over)
    info = "a%03d  no ring" % k
    if got:
        score, cx, cy, r, cov, sel = got
        dr.ellipse([(cx - r) * Z, (cy - r) * Z, (cx + r) * Z, (cy + r) * Z], outline=(255, 255, 255))
        dr.line([(cx * Z - 6, cy * Z), (cx * Z + 6, cy * Z)], fill=(255, 0, 0))
        dr.line([(cx * Z, cy * Z - 6), (cx * Z, cy * Z + 6)], fill=(255, 0, 0))
        ys, xs = np.nonzero(m)
        ang = (np.degrees(np.arctan2(ys[sel] - cy, xs[sel] - cx)) % 360).astype(int) // 10
        hit = sorted(set(ang.tolist()))
        for s in range(36):
            if s in hit:
                a0 = math.radians(s * 10 + 5)
                dr.line([((cx + (r - 5) * math.cos(a0)) * Z, (cy + (r - 5) * math.sin(a0)) * Z),
                         ((cx + (r + 5) * math.cos(a0)) * Z, (cy + (r + 5) * math.sin(a0)) * Z)],
                        fill=(255, 220, 0))
        info = "a%03d  r=%.0f cov=%d/72" % (k, r, cov)
    y = i * (W * Z + 18) + 16
    sheet.paste(base, (0, y))
    sheet.paste(over, (W * Z, y))
    d.text((4, y - 13), info + "   |   left=raw  right=fit overlay", fill=(235, 235, 235))
sheet.save("_ringcheck.png")
print("_ringcheck.png", sheet.size)

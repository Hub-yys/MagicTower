"""分析每个动作的「循环性」：首尾帧能不能接上。

好的待机循环应该满足：
  1. 首帧与末帧差异小（能无缝循环）
  2. 全段帧间差异均匀（没有突然的大跳）
  3. 尺寸稳定（不要一会大一会小）

输出按「首尾差 + 帧间差方差」排序，供挑选素材。
"""
import glob
import os
import sys

from PIL import Image, ImageChops, ImageStat

FRAMES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "pet_frames")
BLACK_TOL = 34
CANVAS = 96


def matte(im):
    from collections import deque
    im = im.convert("RGBA")
    px = im.load()
    w, h = im.size
    seen = bytearray(w * h)
    q = deque()
    for x in range(w):
        q.append((x, 0))
        q.append((x, h - 1))
    for y in range(h):
        q.append((0, y))
        q.append((w - 1, y))
    while q:
        x, y = q.popleft()
        if x < 0 or y < 0 or x >= w or y >= h:
            continue
        i = y * w + x
        if seen[i]:
            continue
        seen[i] = 1
        r, g, b, a = px[x, y]
        if r > BLACK_TOL or g > BLACK_TOL or b > BLACK_TOL:
            continue
        px[x, y] = (r, g, b, 0)
        q.append((x + 1, y))
        q.append((x - 1, y))
        q.append((x, y + 1))
        q.append((x, y - 1))
    return im


def norm(im):
    bb = im.getbbox()
    if not bb:
        return None
    im2 = im.crop(bb)
    w, h = im2.size
    if h <= 0:
        return None
    s = CANVAS / float(h)
    nw = max(1, int(round(w * s)))
    im3 = im2.resize((nw, CANVAS), Image.LANCZOS)
    cv = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    cv.paste(im3, ((CANVAS - nw) // 2, 0), im3)
    return cv


def d(a, b):
    if a is None or b is None:
        return 999.0
    return ImageStat.Stat(ImageChops.difference(a, b).convert("L")).mean[0]


def main():
    pat = sys.argv[1] if len(sys.argv) > 1 else ""
    rows = []
    for name in sorted(os.listdir(FRAMES)):
        if pat and pat not in name:
            continue
        files = sorted(glob.glob(os.path.join(FRAMES, name, "f*.png")))
        if len(files) < 12:
            continue
        norms = [norm(matte(Image.open(f))) for f in files]
        diffs = [d(norms[i - 1], norms[i]) for i in range(1, len(norms))]
        avg = sum(diffs) / max(1, len(diffs))
        var = sum((x - avg) ** 2 for x in diffs) / max(1, len(diffs))
        loop_gap = d(norms[0], norms[-1])
        mx = max(diffs)
        rows.append((loop_gap + mx * 0.5, loop_gap, mx, avg, var ** 0.5, len(files), name))

    rows.sort()
    print("%-28s %6s %6s %6s %6s %6s" % ("动作", "首尾差", "最大跳", "均值", "标准差", "帧数"))
    for _score, gap, mx, avg, sd, n, name in rows[:30]:
        print("%-28s %6.2f %6.2f %6.2f %6.3f %6d" % (name, gap, mx, avg, sd, n))


if __name__ == "__main__":
    main()

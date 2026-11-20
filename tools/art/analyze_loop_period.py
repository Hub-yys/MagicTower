"""完整打印某个动作的滞后曲线，找真正的循环周期。

对每个动作：输出 L=1..N/2 的平均差异，标出局部极小值。
局部极小 = 该动作的真实循环周期。
"""
import glob
import os
import sys

from PIL import Image, ImageChops, ImageStat

FRAMES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "pet_frames")
CANVAS = 64


def fast_matte(im):
    im = im.convert("RGBA")
    r, g, b, _a = im.split()
    mr = r.point(lambda v: 0 if v > 34 else 255)
    mg = g.point(lambda v: 0 if v > 34 else 255)
    mb = b.point(lambda v: 0 if v > 34 else 255)
    mask = ImageChops.darker(ImageChops.darker(mr, mg), mb)
    im.putalpha(mask.point(lambda v: 255 - v))
    return im


def norm(im):
    bb = im.getbbox()
    if not bb:
        return None
    im2 = im.crop(bb)
    w, h = im2.size
    if h <= 0:
        return None
    nw = max(1, int(round(w * (CANVAS / float(h)))))
    im3 = im2.resize((nw, CANVAS), Image.LANCZOS)
    cv = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    cv.paste(im3, ((CANVAS - nw) // 2, 0), im3)
    return cv


def diff(a, b):
    if a is None or b is None:
        return 999.0
    return ImageStat.Stat(ImageChops.difference(a, b).convert("L")).mean[0]


def main():
    for name in sys.argv[1:]:
        files = sorted(glob.glob(os.path.join(FRAMES, name, "f*.png")))
        if len(files) < 12:
            print("跳过:", name)
            continue
        norms = [norm(fast_matte(Image.open(f))) for f in files]
        n = len(norms)
        print("=" * 70)
        print("%s   共 %d 帧 @12fps = %.1f 秒" % (name, n, n / 12.0))
        curve = []
        for lag in range(1, n // 2 + 1):
            ds = [diff(norms[i], norms[i + lag]) for i in range(0, n - lag, 2)]
            curve.append((lag, sum(ds) / len(ds) if ds else 999.0))
        # 打印曲线（每 3 个值抽一个）
        line = ""
        for lag, val in curve:
            if lag % 3 == 1:
                line += "%d:%.1f  " % (lag, val)
        print("  曲线:", line)
        # 找局部极小
        mins = []
        for i in range(1, len(curve) - 1):
            if curve[i][1] < curve[i - 1][1] and curve[i][1] < curve[i + 1][1]:
                mins.append(curve[i])
        mins.sort(key=lambda x: x[1])
        print("  局部极小（周期候选）:", [(l, round(v, 2)) for l, v in mins[:8]])


if __name__ == "__main__":
    main()

"""在指定帧区间内找闭合循环（首尾帧最接近、且内部无断点）。

用法： py find_loop_range.py <动作名> <起始帧1-based> <结束帧1-based>
"""
import glob
import os
import sys

from PIL import Image, ImageChops, ImageStat

HERE = os.path.dirname(os.path.abspath(__file__))
FRAMES = os.path.join(HERE, "pet_frames")


def fast_matte(im):
    im = im.convert("RGBA")
    r, g, b, _a = im.split()
    mr = r.point(lambda v: 0 if v > 34 else 255)
    mg = g.point(lambda v: 0 if v > 34 else 255)
    mb = b.point(lambda v: 0 if v > 34 else 255)
    mask = ImageChops.darker(ImageChops.darker(mr, mg), mb)
    im.putalpha(mask.point(lambda v: 255 - v))
    return im


def norm(im, size=96):
    bb = im.getbbox()
    if not bb:
        return None
    im2 = im.crop(bb)
    w, h = im2.size
    if h <= 0:
        return None
    s = size / float(h)
    nw = max(1, int(round(w * s)))
    im3 = im2.resize((nw, size), Image.LANCZOS)
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    canvas.paste(im3, ((size - nw) // 2, 0), im3)
    return canvas


def diff(a, b):
    if a is None or b is None:
        return 999.0
    d = ImageChops.difference(a, b).convert("L")
    return ImageStat.Stat(d).mean[0]


def main():
    name = sys.argv[1]
    lo = int(sys.argv[2])
    hi = int(sys.argv[3])
    files = sorted(glob.glob(os.path.join(FRAMES, name, "f*.png")))[lo - 1:hi]
    print("动作 %s  帧 %d..%d  共 %d 帧" % (name, lo, hi, len(files)))
    norms = []
    for f in files:
        norms.append(norm(fast_matte(Image.open(f))))
    adj = [diff(norms[i - 1], norms[i]) for i in range(1, len(norms))]
    mean_adj = sum(adj) / max(1, len(adj))
    print("相邻帧差均值 %.2f  最大 %.2f" % (mean_adj, max(adj) if adj else 0))
    out = []
    for a in range(len(norms)):
        for b in range(a + 6, len(norms)):
            seam = diff(norms[a], norms[b])
            inner = adj[a:b]
            if not inner:
                continue
            imax = max(inner)
            iavg = sum(inner) / len(inner)
            if seam > mean_adj * 2.2:
                continue
            if imax > mean_adj * 3.2 + 4.0:
                continue
            out.append((seam, a, b, iavg, imax))
    out.sort()
    for seam, a, b, iavg, imax in out[:10]:
        print("  循环 f%03d..f%03d (%2d 帧 / %.2fs)  接缝 %.2f  内部均值 %.2f  内部最大 %.2f" % (
            lo + a, lo + b, b - a + 1, (b - a + 1) / 12.0, seam, iavg, imax))


if __name__ == "__main__":
    main()

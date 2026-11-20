"""自动寻找动画里的「无缝循环片段」。

原理：对每一对 (a, b) 计算首尾帧差异（接缝差 seam），
接缝差最小且内部每帧差异都均匀的片段，就是真正的循环。
这样截出来播放时，最后一帧接回第一帧不会有跳变。

用法：
  py tools/art/find_loop.py 待机呼吸休闲 侧身急躁跑 原地漂浮踏步
"""
import glob
import os
import sys

from PIL import Image, ImageChops, ImageStat

FRAMES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "pet_frames")
CANVAS = 72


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
    min_len = 8
    for name in sys.argv[1:]:
        files = sorted(glob.glob(os.path.join(FRAMES, name, "f*.png")))
        if len(files) < 12:
            print("跳过:", name)
            continue
        norms = [norm(fast_matte(Image.open(f))) for f in files]
        n = len(norms)
        adj = [diff(norms[i], norms[i + 1]) for i in range(n - 1)]
        adj_avg = sum(adj) / max(1, len(adj))

        cands = []
        for a in range(0, n - min_len):
            for b in range(a + min_len, n):
                seam = diff(norms[a], norms[b])
                # 内部平滑度：相邻帧差的波动
                seg = adj[a:b]
                if not seg:
                    continue
                mean = sum(seg) / len(seg)
                mx = max(seg)
                # 接缝差应该接近"普通相邻帧差"，超过 2 倍说明接不上
                if seam > adj_avg * 2.2:
                    continue
                # 片段内不能有明显断点（最大帧差不应远超均值）
                if mx > mean * 3.2 + 4.0:
                    continue
                cands.append((seam, -(b - a), a, b, mean, mx))

        cands.sort()
        print("=" * 72)
        print("%s   共 %d 帧 @12fps   相邻帧差均值 %.2f" % (name, n, adj_avg))
        if not cands:
            print("  没有干净的循环片段")
            continue
        for seam, neglen, a, b, mean, mx in cands[:6]:
            print("  循环 f%03d..f%03d  (%2d 帧 / %.2f 秒)  接缝差 %.2f  内部均值 %.2f  最大 %.2f"
                  % (a + 1, b, b - a, (b - a) / 12.0, seam, mean, mx))


if __name__ == "__main__":
    main()

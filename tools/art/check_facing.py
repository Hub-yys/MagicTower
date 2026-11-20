"""判断侧身动作的朝向 + 找正面走路动作的循环段。"""
import glob
import os
import sys

from PIL import Image, ImageChops, ImageStat

FRAMES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "pet_frames")


def fast_matte(im):
    im = im.convert("RGBA")
    r, g, b, _a = im.split()
    mr = r.point(lambda v: 0 if v > 34 else 255)
    mg = g.point(lambda v: 0 if v > 34 else 255)
    mb = b.point(lambda v: 0 if v > 34 else 255)
    mask = ImageChops.darker(ImageChops.darker(mr, mg), mb)
    im.putalpha(mask.point(lambda v: 255 - v))
    return im


def facing_stats(name, start, count):
    """用「脸的中线位置」判断朝向：脸的白色像素集中在哪一侧。"""
    files = sorted(glob.glob(os.path.join(FRAMES, name, "f*.png")))[start - 1:start - 1 + count]
    lefts = 0
    rights = 0
    for f in files:
        im = fast_matte(Image.open(f))
        bb = im.getbbox()
        if not bb:
            continue
        im2 = im.crop(bb)
        w, h = im2.size
        px = im2.load()
        # 在脸部高度带（上 35%~60%）统计白色（眼白）质心
        sx = 0.0
        n = 0
        for y in range(int(h * 0.30), int(h * 0.62)):
            for x in range(w):
                r, g, b, a = px[x, y]
                if a > 100 and r > 210 and g > 210 and b > 210:
                    sx += x
                    n += 1
        if n > 20:
            cx = sx / n / w
            if cx < 0.5:
                lefts += 1
            else:
                rights += 1
    print("%-24s 眼白质心偏左 %d 帧 / 偏右 %d 帧 -> %s" % (
        name, lefts, rights,
        "朝左" if lefts > rights else ("朝右" if rights > lefts else "不确定")))


if __name__ == "__main__":
    facing_stats("侧身急躁跑", 29, 20)
    facing_stats("侧身急躁跑", 61, 20)
    facing_stats("开心小跑", 100, 15)
    facing_stats("通用-右侧螃蟹步-dshwe", 1, 20)

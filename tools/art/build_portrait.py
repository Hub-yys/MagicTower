"""
把设计稿里的立绘（深青底、不透明）抠成透明 PNG，输出 assets/sprites/portrait.png。

来源：tools/art/ref/portrait_src.png（221×224，蓝发鲸鱼娘女仆装半身）
背景是深青渐变（四角分别 (19,52,64) / (25,60,72) / (17,46,57) / (23,54,66)），
不是纯色也不是绿幕，所以用「从四边 flood fill + 容差」而不是按颜色替换。

用法： py tools/art/build_portrait.py
"""

import os

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SRC = os.path.join(HERE, "ref", "portrait_src.png")
OUT = os.path.join(ROOT, "assets", "sprites", "portrait.png")
PREVIEW = os.path.join(HERE, "_portrait_preview.png")

TOL = 30          # 背景容差（深青底内部本身有渐变，太小会留一圈硬边）
TARGET = 512      # 输出边长（UI 里最大显示约 240px，2 倍余量足够）


def matte(im, tol=TOL):
    """从四边 flood fill 抠掉深青底。"""
    im = im.convert("RGBA")
    px = im.load()
    w, h = im.size

    # 用四角平均色作为背景参考
    corners = [px[0, 0], px[w - 1, 0], px[0, h - 1], px[w - 1, h - 1]]
    br = sum(c[0] for c in corners) / 4.0
    bg = sum(c[1] for c in corners) / 4.0
    bb = sum(c[2] for c in corners) / 4.0
    print("背景参考色 = (%.0f, %.0f, %.0f)" % (br, bg, bb))

    def is_bg(c):
        return (abs(c[0] - br) < tol and
                abs(c[1] - bg) < tol and
                abs(c[2] - bb) < tol)

    seen = bytearray(w * h)
    stack = []
    for x in range(w):
        stack.append((x, 0))
        stack.append((x, h - 1))
    for y in range(h):
        stack.append((0, y))
        stack.append((w - 1, y))

    while stack:
        x, y = stack.pop()
        if x < 0 or y < 0 or x >= w or y >= h:
            continue
        i = y * w + x
        if seen[i]:
            continue
        seen[i] = 1
        c = px[x, y]
        if not is_bg(c):
            continue
        px[x, y] = (c[0], c[1], c[2], 0)
        stack.append((x + 1, y))
        stack.append((x - 1, y))
        stack.append((x, y + 1))
        stack.append((x, y - 1))

    return im


def kill_fringe(im, tol=42):
    """去掉抠图边缘残留的一圈深青描边（邻接透明且仍接近背景色的像素）。"""
    px = im.load()
    w, h = im.size
    corners = [px[0, 0], px[w - 1, 0], px[0, h - 1], px[w - 1, h - 1]]
    vals = []
    for c in corners:
        if c[3] > 0:
            vals.append(c)
    if not vals:
        return im
    br = sum(c[0] for c in vals) / len(vals)
    bg = sum(c[1] for c in vals) / len(vals)
    bb = sum(c[2] for c in vals) / len(vals)

    for y in range(h):
        for x in range(w):
            c = px[x, y]
            if c[3] == 0:
                continue
            if not (abs(c[0] - br) < tol and abs(c[1] - bg) < tol and
                    abs(c[2] - bb) < tol):
                continue
            # 邻接透明就算边缘
            nbrs = ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))
            for nx, ny in nbrs:
                if 0 <= nx < w and 0 <= ny < h and px[nx, ny][3] == 0:
                    px[x, y] = (c[0], c[1], c[2], 0)
                    break
    return im


def main():
    if not os.path.exists(SRC):
        print("!! 找不到源图：", SRC)
        return 1

    im = Image.open(SRC)
    print("源图", im.size, im.mode)
    im = matte(im)
    im = kill_fringe(im)

    bb = im.getbbox()
    if bb is None:
        print("!! 抠图后全透明，容差可能太大")
        return 1
    print("抠图后 bbox =", bb)
    im = im.crop(bb)

    # 缩放到 TARGET 高度（保持宽高比，居中放在方形画布里）
    w, h = im.size
    s = TARGET / float(max(w, h))
    im = im.resize((max(1, int(w * s)), max(1, int(h * s))), Image.LANCZOS)
    canvas = Image.new("RGBA", (TARGET, TARGET), (0, 0, 0, 0))
    canvas.paste(im, ((TARGET - im.width) // 2, (TARGET - im.height) // 2), im)
    canvas.save(OUT)
    print("输出", OUT, canvas.size)

    # 预览：放在深色底上看边缘是否干净
    pv = Image.new("RGBA", canvas.size, (14, 37, 48, 255))
    pv.paste(canvas, (0, 0), canvas)
    pv.save(PREVIEW)
    print("预览", PREVIEW)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

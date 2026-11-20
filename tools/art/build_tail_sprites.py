# -*- coding: utf-8 -*-
"""从 dsh-pet 的「用鲸鱼尾巴拍打地面」动作里，抽出**角色自己那条鲸尾**，
生成攻击用的尾巴序列帧，供 board_view.gd 的 _draw_swings() 使用。

背景：旧版攻击特效是纯程序化画的蓝白锥形鞭子，用户反馈「太抽象、压根不是
人物的尾巴」。这个脚本改成从官方动画库里把尾巴本体抠出来。

源素材要求：先把 webm 抽成帧放在 _ta/ 下（见 extract_pet_frames.py）：
    ffmpeg -i "用鲸鱼尾巴拍打地面.webm" -vf fps=12 -pix_fmt rgba _ta/f%03d.png

做法要点：
  * 黑底 → 从四边 flood fill 抠透明（不能从内部泛洪，黑裙会被吃出洞）
  * 在腰部竖切（x >= CUT_X）只留尾巴，丢掉身体/裙子/蝴蝶结
  * 取竖切后的最大连通块 = 尾巴本体（+ 拍地时溅起的水花）
  * 统一画布 + 统一锚点：尾根固定在 (ROOT_X, ROOT_Y)，
    这样引擎里只要绕这个点旋转就能指向任意攻击方向
"""

import os
from collections import deque

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SRC = os.path.join(ROOT, "_ta")
OUT = os.path.join(ROOT, "assets", "sprites", "tail")

SRC_W, SRC_H = 640, 360
CUT_X = 392                 # 竖切位置：右侧才是尾巴，左侧是身体
CROP = (388, 232, 512, 352) # 尾巴活动范围（124 x 120）
BLACK_TOL = 38

CANVAS = 256                # 输出画布（与人物精灵同尺寸，方便统一换算）
ROOT_ANCHOR = (96, 128)     # 尾根在输出画布上的位置（左侧中部偏上）

# 源帧区间：f018..f062 覆盖「收起 → 甩出 → 拍地 → 回收」一个完整节拍
FRAMES = list(range(18, 63, 4))   # -> 18,22,...,62 共 12 帧


def matte_black(im):
    """黑底抠透明：只从四条边泛洪，内部黑裙保留。"""
    im = im.convert("RGBA")
    px = im.load()
    w, h = im.size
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
        i = y * w + x
        if seen[i]:
            continue
        seen[i] = 1
        r, g, b, a = px[x, y]
        if r <= BLACK_TOL and g <= BLACK_TOL and b <= BLACK_TOL:
            px[x, y] = (r, g, b, 0)
            for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if 0 <= nx < w and 0 <= ny < h:
                    stack.append((nx, ny))
    return im


def defringe(im, sat_min=34, white_lum=190, radius=3):
    """去掉抠黑底后残留的**灰白边缘光晕**。

    源素材是纯黑底 + 抗锯齿边缘。边缘像素与黑底混合后既不是纯黑（flood fill
    吃不到），也不是她身上的蓝色描边，而是 (96,96,96)、(150,160,170) 这类
    **去饱和的灰**。贴到青绿地板上，这圈灰就成了脏兮兮的橄榄绿描边。

    判据分三步：
      1. 只在「离透明区 radius 像素以内」动手（内部像素不动）；
      2. 蓝色像素（b - r >= sat_min）一律保留 —— 那是她自己的深蓝描边；
      3. 亮白像素（lum >= white_lum）保留 —— 那是白色蕾丝裙边；
      4. 其余（灰的）直接清成全透明。
    灰环只有 1~2 像素宽，清掉后轮廓反而更干净，不需要再做 alpha 渐变。
    """
    im = im.copy()
    px = im.load()
    w, h = im.size
    near = set()
    for y in range(h):
        for x in range(w):
            if px[x, y][3] > 20:
                continue
            for dy in range(-radius, radius + 1):
                for dx in range(-radius, radius + 1):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h:
                        near.add((nx, ny))
    for (x, y) in near:
        r, g, b, a = px[x, y]
        if a <= 20:
            continue
        if (b - r) >= sat_min:
            continue
        if max(r, g, b) >= white_lum:
            continue
        px[x, y] = (r, g, b, 0)
    return im


def resize_premul(im, size):
    """在**预乘 alpha** 空间缩放。

    直接对普通 RGBA 做 LANCZOS 缩放，会把透明区的 RGB（抠黑后是 0,0,0）
    插值进边缘像素 —— 结果是边缘越来越暗的一圈"黑边"，贴到青绿色地板上
    就成了脏兮兮的橄榄绿描边。正确做法：先把 RGB 乘上 alpha（预乘），
    缩放，再除以 alpha 还原。
    """
    from PIL import ImageChops

    r, g, b, a = im.split()
    # rgb *= alpha/255
    pr = ImageChops.multiply(r, a)
    pg = ImageChops.multiply(g, a)
    pb = ImageChops.multiply(b, a)
    pre = Image.merge("RGBA", (pr, pg, pb, a))
    pre = pre.resize(size, Image.LANCZOS)

    r2, g2, b2, a2 = pre.split()
    out = Image.merge("RGBA", (r2, g2, b2, a2)).copy()
    # 反预乘：rgb /= alpha/255（alpha 为 0 时保持 0）
    px = out.load()
    w, h = out.size
    src = pre.load()
    for y in range(h):
        for x in range(w):
            rr, gg, bb, aa = src[x, y]
            if aa == 0:
                px[x, y] = (0, 0, 0, 0)
            elif aa < 255:
                k = 255.0 / aa
                px[x, y] = (min(255, int(rr * k)), min(255, int(gg * k)),
                            min(255, int(bb * k)), aa)
            else:
                px[x, y] = (rr, gg, bb, aa)
    return out


def tail_only(im):
    """竖切掉身体，再取最大连通块（尾巴本体）。"""
    w, h = im.size
    px = im.load()
    cut = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    cp = cut.load()
    for y in range(232, h):
        for x in range(CUT_X, w):
            if px[x, y][3] > 40:
                cp[x, y] = px[x, y]

    seen = bytearray(w * h)
    best = None
    for y in range(h):
        for x in range(w):
            i = y * w + x
            if seen[i] or cp[x, y][3] <= 40:
                continue
            q = deque([(x, y)])
            seen[i] = 1
            pts = []
            while q:
                cx, cy = q.popleft()
                pts.append((cx, cy))
                for nx, ny in ((cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)):
                    if 0 <= nx < w and 0 <= ny < h:
                        j = ny * w + nx
                        if not seen[j] and cp[nx, ny][3] > 40:
                            seen[j] = 1
                            q.append((nx, ny))
            if best is None or len(pts) > len(best):
                best = pts
    if not best:
        return None

    keep = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    kp = keep.load()
    for (x, y) in best:
        kp[x, y] = cp[x, y]
    return keep


def soften_alpha(im, radius=1.0):
    """轻微柔化 alpha 边缘。

    defringe 是在**源分辨率**上把灰环整块清成透明的，放大 2 倍后会留下
    阶梯状的锯齿轮廓。对 alpha 通道做一次很小的 Gaussian 模糊再合成回来，
    轮廓就圆滑了 —— RGB 不动，所以不会重新引入边缘杂色。
    """
    from PIL import ImageFilter

    r, g, b, a = im.split()
    a = a.filter(ImageFilter.GaussianBlur(radius))
    out = Image.merge("RGBA", (r, g, b, a))
    return out


def main():
    os.makedirs(OUT, exist_ok=True)

    # 先全部抠出来，算整段统一的缩放（用中位高度），避免逐帧忽大忽小
    raw = []
    for fi in FRAMES:
        p = os.path.join(SRC, "f%03d.png" % fi)
        if not os.path.isfile(p):
            print("  缺帧:", p)
            continue
        t = defringe(tail_only(matte_black(Image.open(p))))
        if t is None:
            print("  无尾巴:", fi)
            continue
        t = t.crop(CROP)
        raw.append((fi, t))

    if not raw:
        print("没有可用帧，先跑 extract_pet_frames.py 抽 _ta/")
        return

    heights = sorted(t.getbbox()[3] - t.getbbox()[1] for _, t in raw)
    med_h = heights[len(heights) // 2]
    # 尾巴显示高度 ≈ 画布高的 62%
    scale = (CANVAS * 0.62) / float(med_h)
    print("中位高度 %d px, 缩放 %.3f" % (med_h, scale))

    for k, (fi, t) in enumerate(raw):
        bb = t.getbbox()
        t = t.crop(bb)
        nw = max(1, int(round(t.width * scale)))
        nh = max(1, int(round(t.height * scale)))
        t = soften_alpha(resize_premul(t, (nw, nh)))

        canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
        # 尾根贴到固定锚点：内容左上角 = 锚点（尾巴从锚点向右下生长）
        canvas.alpha_composite(t, (ROOT_ANCHOR[0], ROOT_ANCHOR[1]))
        canvas.save(os.path.join(OUT, "tail_%02d.png" % k))

    print("输出 %d 帧 -> %s" % (len(raw), OUT))

    # 预览
    tiles = [Image.open(os.path.join(OUT, "tail_%02d.png" % i)).crop(
        Image.open(os.path.join(OUT, "tail_%02d.png" % i)).getbbox())
        for i in range(len(raw))]
    s = 3
    cw = max(t.width for t in tiles) * s + 10
    ch = max(t.height for t in tiles) * s + 10
    sheet = Image.new("RGB", (cw * len(tiles), ch), (22, 22, 28))
    for i, t in enumerate(tiles):
        t2 = t.resize((t.width * s, t.height * s), Image.LANCZOS)
        bg = Image.new("RGBA", t2.size, (22, 22, 28, 255))
        bg.alpha_composite(t2)
        sheet.paste(bg.convert("RGB"), (i * cw + 5, 5))
    prev = os.path.join(HERE, "_tail_build_preview.png")
    sheet.save(prev)
    print("预览:", prev)


if __name__ == "__main__":
    main()

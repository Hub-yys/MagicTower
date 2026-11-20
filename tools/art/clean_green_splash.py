# -*- coding: utf-8 -*-
"""清掉走路帧里残留的绿色水花碎块。

为什么需要单写一个修图脚本：
  `tools/art/build_pet_sprites.py` 里的 `keep_main_blob()` 只保留**面积占比够大**
  的连通块，用来扔掉奔跑水花。但它有漏洞：水花和裙摆如果在半透明像素上
  粘在一起，就会并进主体连通块，于是 keep_main_blob 认为"这是主体的一部分"，
  原样保留下来。

实测（本次）：`walk_left/right` 的第 8、13、19、20、23、24 帧各带一撮
面积 900~1100 px 的浅绿水花，bbox 大约 35x35，位置在人物背后上方。
**第 8 帧在循环播放范围内**（侧向循环只用前 12 帧），所以走路时每 12 帧
就会有一帧冒出一块绿斑。

做法：
  1. 绿判据 g > r+12 且 g > b+12 且 g > 70（青色尾巴 g≈b，不会被误伤；
     白色蕾丝 r≈g≈b，也不满足）。
  2. 连通域面积 >= MIN_AREA 的才处理（零星的边缘像素不动）。
  3. 掩膜膨胀 DILATE 像素后整体清 alpha，连抗锯齿淡边一起去掉 ——
     只清纯绿像素会留下半透明的绿边，放大后是"绿雾"。
  4. 清完复查主体连通块面积变化，超过 8% 就报警（说明误吃了身体）。

用法：
    PYTHONIOENCODING=utf-8 py -u tools/art/clean_green_splash.py --dry
    PYTHONIOENCODING=utf-8 py -u tools/art/clean_green_splash.py
改完 PNG 之后必须重导入：
    <godot> --headless --editor --path <proj> --quit
"""

import glob
import os
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(os.path.dirname(HERE))
ANIM = os.path.join(PROJ, "assets", "sprites", "anim")

MIN_AREA = 40      # 连通域小于这个面积当噪点，不动
DILATE = 2         # 掩膜膨胀像素
SPEC_MAX_AREA = 120  # 孤立碎点面积上限（实测最大的碎点 58px）


def is_green(r, g, b):
    return g > 70 and g > r + 12 and g > b + 12


def find_blobs(px, w, h):
    """返回面积 >= MIN_AREA 的绿色连通块（8 邻域）的像素坐标列表。"""
    seen = bytearray(w * h)
    blobs = []
    for y0 in range(h):
        for x0 in range(w):
            i = y0 * w + x0
            if seen[i]:
                continue
            r, g, b, a = px[x0, y0]
            if a == 0 or not is_green(r, g, b):
                seen[i] = 1
                continue
            stack = [(x0, y0)]
            seen[i] = 1
            pts = []
            while stack:
                x, y = stack.pop()
                pts.append((x, y))
                for dx in (-1, 0, 1):
                    for dy in (-1, 0, 1):
                        nx, ny = x + dx, y + dy
                        if nx < 0 or ny < 0 or nx >= w or ny >= h:
                            continue
                        j = ny * w + nx
                        if seen[j]:
                            continue
                        rr, gg, bb, aa = px[nx, ny]
                        if aa > 0 and is_green(rr, gg, bb):
                            seen[j] = 1
                            stack.append((nx, ny))
                        else:
                            seen[j] = 1
            if len(pts) >= MIN_AREA:
                blobs.append(pts)
    return blobs


def body_area(px, w, h, thr=32):
    """最大 alpha 连通块的面积，用来确认没把身体削掉。"""
    seen = bytearray(w * h)
    best = 0
    for y0 in range(h):
        for x0 in range(w):
            i = y0 * w + x0
            if seen[i] or px[x0, y0][3] <= thr:
                seen[i] = 1
                continue
            stack = [(x0, y0)]
            seen[i] = 1
            n = 0
            while stack:
                x, y = stack.pop()
                n += 1
                for dx in (-1, 0, 1):
                    for dy in (-1, 0, 1):
                        nx, ny = x + dx, y + dy
                        if 0 <= nx < w and 0 <= ny < h:
                            j = ny * w + nx
                            if not seen[j] and px[nx, ny][3] > thr:
                                seen[j] = 1
                                stack.append((nx, ny))
            best = max(best, n)
    return best


def remove_specks(px, w, h, max_area, thr=20):
    """删掉所有**与主体不相连**且面积 < max_area 的孤立块。返回删掉的像素数。"""
    seen = bytearray(w * h)
    comps = []
    for y0 in range(h):
        for x0 in range(w):
            i = y0 * w + x0
            if seen[i]:
                continue
            if px[x0, y0][3] <= thr:
                seen[i] = 1
                continue
            stack = [(x0, y0)]
            seen[i] = 1
            pts = []
            while stack:
                x, y = stack.pop()
                pts.append((x, y))
                for dx in (-1, 0, 1):
                    for dy in (-1, 0, 1):
                        nx, ny = x + dx, y + dy
                        if 0 <= nx < w and 0 <= ny < h:
                            j = ny * w + nx
                            if not seen[j] and px[nx, ny][3] > thr:
                                seen[j] = 1
                                stack.append((nx, ny))
            comps.append(pts)
    if len(comps) <= 1:
        return 0
    comps.sort(key=len, reverse=True)
    removed = 0
    for pts in comps[1:]:
        if len(pts) >= max_area:
            continue
        for x, y in pts:
            r, g, b, _a = px[x, y]
            px[x, y] = (r, g, b, 0)
            removed += 1
    return removed


def main(argv):
    dry = "--dry" in argv
    targets = sorted(glob.glob(os.path.join(ANIM, "*.png")))
    touched = []
    for p in targets:
        im = Image.open(p).convert("RGBA")
        px = im.load()
        w, h = im.size
        blobs = find_blobs(px, w, h)
        if not blobs:
            continue
        before = body_area(px, w, h)

        kill = set()
        for pts in blobs:
            for x, y in pts:
                for dx in range(-DILATE, DILATE + 1):
                    for dy in range(-DILATE, DILATE + 1):
                        nx, ny = x + dx, y + dy
                        if 0 <= nx < w and 0 <= ny < h:
                            kill.add((nx, ny))

        for x, y in kill:
            r, g, b, a = px[x, y]
            # 膨胀是为了吃掉抗锯齿的绿边，但**不能吃进实心身体**：
            # 有些帧的水花是和裙摆/头发粘在一起的，无脑膨胀会在剪影上啃出缺口。
            # 所以：纯绿的一律清；非绿但**完全不透明**的像素是身体，放过它。
            if a == 0:
                continue
            if is_green(r, g, b) or a < 250:
                px[x, y] = (r, g, b, 0)

        after = body_area(px, w, h)
        drop = 1.0 - after / float(max(1, before))
        tag = "OK" if drop <= 0.08 else "!! 身体被削 %.1f%%" % (drop * 100.0)
        print("%-22s blobs=%d killed=%d body %d->%d (-%.1f%%) %s" %
              (os.path.basename(p), len(blobs), len(kill), before, after, drop * 100.0, tag))
        touched.append((p, im))
        if drop > 0.08:
            print("   ⚠️ 停止写入，先人工确认这一帧")
            return 2

    # 第二遍：清掉绿色水花被抠掉之后剩下的**孤立碎点**。
    # 为什么还需要这一步：`is_green()` 只认"明显偏绿"的像素，水花的抗锯齿边缘
    # 会偏成灰绿/浅青，清完绿块后它们留成一小撮 1~58px 的浮尘，放大后像脏点。
    # 判据很保守：面积 < SPEC_MAX_AREA 且**不与主体相连**才删。
    spec_touched = []
    for p in targets:
        im = Image.open(p).convert("RGBA")
        px = im.load()
        w, h = im.size
        n = remove_specks(px, w, h, SPEC_MAX_AREA)
        if n:
            spec_touched.append((p, im, n))
            print("%-22s speck removed px=%d" % (os.path.basename(p), n))

    if not touched and not spec_touched:
        print("没有发现绿色水花，无需处理")
        return 0
    print("共 %d 帧绿块、%d 帧碎点需要处理" % (len(touched), len(spec_touched)))
    if dry:
        print("（--dry：未写盘）")
        return 0
    for p, im in touched:
        im.save(p)
    for p, im, _n in spec_touched:
        im.save(p)
    print("已写盘。记得重导入：<godot> --headless --editor --path <proj> --quit")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

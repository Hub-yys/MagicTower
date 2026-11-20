"""形状差异（v3 —— 阈值修好之后的第一次可信对照）。

上一轮全部对比都用「宽松阈值 g>90」跑，结果两边背景不可比：
  · 参考（英雄联盟地面）在同阈值下**绿像素 = 0**
  · 我们（深海蓝地砖 + 青色椭圆装饰）**绿像素 = 507**（主色 G 只有 96~144）
所以「我们多 25%」有相当一部分是**地图装饰被算成了标记**。

v3 的规则：
  1. 阈值提到 `G > 170`（我们的装饰最高 G=144，标记本体 G≥192；参考本体 G≥240）
  2. 再逐像素减掉**空白帧**的掩码（我们 seq_08 标记已消失 / 参考 a001 点击前）
  3. ±10 px 平移搜索对齐后统计 IoU，只统计半径 46 px 内
"""
import math
from PIL import Image, ImageDraw

U = ".appdata/Godot/app_userdata/\u6df1\u6d77\u9b54\u5854 DeepSea Tower"
MINE = U + "/seq_%02d.png"
REF = "_an/a%03d.png"
RC = (101, 105)
OC = (1193, 707)
R = 60
LIMIT = 46
MAXSHIFT = 10
Z = 8
THR = 170


def mask(im, c, limit=LIMIT):
    x0, y0 = c[0] - R, c[1] - R
    px = im.crop((x0, y0, x0 + 2 * R, y0 + 2 * R)).load()
    out = set()
    for y in range(2 * R):
        for x in range(2 * R):
            if math.hypot(x - R, y - R) > limit:
                continue
            p = px[x, y]
            if p[1] > THR and p[1] - p[0] > 25 and p[1] - p[2] > 20:
                out.add((x, y))
    return out


base_ref = mask(Image.open("_an/a001.png").convert("RGB"), RC)
base_our = mask(Image.open(MINE % 8).convert("RGB"), OC)
print("空白帧基线: REF=%d  OUR=%d  (阈值 G>%d)" % (len(base_ref), len(base_our), THR))


def shift(m, dx, dy):
    return set((x + dx, y + dy) for x, y in m)


def iou(a, b):
    return len(a & b) / max(1, len(a | b))


def best(a, b):
    bi, bd = -1.0, (0, 0)
    for dx in range(-MAXSHIFT, MAXSHIFT + 1):
        for dy in range(-MAXSHIFT, MAXSHIFT + 1):
            v = iou(a, shift(b, dx, dy))
            if v > bi:
                bi, bd = v, (dx, dy)
    return bi, bd


print("\n帧  位移    IoU   参考  我们  交集  缺  多")
sheet = Image.new("RGB", (2 * R * Z * 5, 2 * R * Z + 24), (16, 16, 16))
dr = ImageDraw.Draw(sheet)
tot_missing = tot_extra = 0
for k in range(5):
    r = mask(Image.open(REF % (29 + k)).convert("RGB"), RC) - base_ref
    o = mask(Image.open(MINE % k).convert("RGB"), OC) - base_our
    val, (dx, dy) = best(r, o)
    b = shift(o, dx, dy)
    inter = len(r & b)
    miss = len(r - b)
    extra = len(b - r)
    tot_missing += miss
    tot_extra += extra
    print("f%d  (%+d,%+d) %.3f  %4d %5d %5d %4d %4d" % (k, dx, dy, val, len(r), len(b), inter, miss, extra))

    im = Image.new("RGB", (2 * R, 2 * R), (10, 10, 10))
    px = im.load()
    for y in range(2 * R):
        for x in range(2 * R):
            ia, ib = (x, y) in r, (x, y) in b
            if ia and ib:
                px[x, y] = (245, 245, 245)
            elif ia:
                px[x, y] = (225, 45, 45)
            elif ib:
                px[x, y] = (70, 130, 255)
    sheet.paste(im.resize((2 * R * Z, 2 * R * Z), Image.NEAREST), (k * 2 * R * Z, 24))
    dr.text((k * 2 * R * Z + 6, 6), "f%d IoU %.2f" % (k, val), fill=(235, 235, 235))

sheet.save("_diff15.png")
print("\n合计  缺(红)=%d  多(蓝)=%d" % (tot_missing, tot_extra))
print("_diff15.png", sheet.size)

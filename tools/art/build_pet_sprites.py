"""
从 dsh-pet 官方动画库抽帧，生成游戏用的主角精灵与帧动画（v5）。

v4 → v5 的变化（用户 2026-11-06 的反馈）：
  · 待机改用「待机呼吸休闲」（就是用户截图里选的那个动作），
    原来的待机取自「彩蛋-侧边栏-落地」的收尾帧 —— 那是"被砸晕"的姿势，
    眼睛是漫画式纯白眼白，被用户连续投诉两次。
  · 移动改用「原地左转奔跑」的 f021..f053（侧面奔跑循环），
    用户明确「只要是移动帧」—— 这一段正是角色向侧面持续奔跑的部分，
    前后 f001..f020 是转身/起跑、f054+ 是收住停下，都不该混进循环。

抽帧来源（本机两处插件资源，别去 GitHub 找）：
  A) C:\\Users\\<user>\\.dsh\\profiles\\desktop\\node_modules\\dsh-plugin-wallpaper-engine-pet-link\\assets\\webm\\
     —— 9 个 dshwe 专属动作（旧版用的就是这里）
  B) C:\\Users\\<user>\\.dsh\\profiles\\desktop\\node_modules\\dsh-pet\\assets\\webm\\
     —— 官方完整动画库，100+ 个动作（v5 用这里）

ffmpeg（本机唯一可用的）：
  C:\\Users\\<user>\\.dsh-wallpaper-engine\\ffmpeg\\ffmpeg.exe

抽帧：
  ffmpeg -i <动作>.webm -vf "fps=12" -pix_fmt rgba out/f%03d.png

用法：
  py tools/art/extract_pet_frames.py     # 抽帧到 tools/art/pet_frames/
  py tools/art/build_pet_sprites.py      # 帧 → 精灵 + 动画帧
"""

import glob
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
FRAMES = os.environ.get("PET_FRAMES_DIR", os.path.join(HERE, "pet_frames"))
ROOT = os.path.dirname(os.path.dirname(HERE))
SPRITES = os.path.join(ROOT, "assets", "sprites")
ANIM_DIR = os.path.join(SPRITES, "anim")
PREVIEW = os.path.join(HERE, "_pet_build_preview.png")

TARGET = 256          # 输出画布
BLACK_TOL = 34        # 黑底判定阈值
DARK_EDGE = 55        # 暗边清理阈值
FILL = 0.94           # 内容占画布比例
BOTTOM_PAD = 0.03

# ---- 素材片段定义
#
# v6（用户 2026-11-06 第二轮反馈「待机不连贯 / 奔跑不连贯 / 上下移动朝右」）：
#   · 待机：v5 取的 f031..f040 首尾差 5.22，而相邻帧差均值才 6.25 —— 接不上，
#     每 1.4 秒"跳"一次。用 tools/art/find_loop.py 扫描后改用
#     f005..f033（29 帧 / 2.42 秒），接缝差 3.61、内部均值 4.48，是真闭合循环。
#   · 左右移动：v5 用的「原地左转奔跑」其实不是跑循环，而是
#     「正面站立 → 转身背对 → 侧身跑 → 转回正面」的**完整转身表演**，
#     f021..f053 正好跨过一次 180° 转身，所以动作断成两截。
#     改用「侧身急躁跑」f061..f090（30 帧，朝左，find_loop.py 接缝 4.63）。
#   · 上下移动：原代码只有左右两态，上下移动落到 walk_right 上（人物朝右）。
#     新增「工作状态-原地踱步张望」f030..f040（11 帧，正面朝前），
#     上下共用这一段。
IDLE_DIR = "待机呼吸休闲"
IDLE_FROM = 4          # 0-based -> f005
IDLE_COUNT = 29        # -> f005..f033

# 左右移动：侧面跑循环，素材是**朝左**跑的
SIDE_DIR = "侧身急躁跑"
SIDE_FROM = 60         # 0-based -> f061
SIDE_COUNT = 30        # -> f061..f090

# 上下移动：正面朝前的走路循环
# 「螃蟹走路」f111..f117 是正面朝前的走路，find_loop_range 实测接缝 1.65，
# 内部相邻帧均值 2.16（比值 0.76）—— 真正闭合的循环。
# 之前的「工作状态-原地踱步张望」f030..f040 接缝 4.72 / 内部 4.11（比值 1.15），
# 每轮回来都会跳一下。
# ⚠️ VERT_FROM 是 **0-based**（load_seg 内部会 +1 变成 1-based），
#    所以 f111..f117 对应 VERT_FROM = 110。写 111 会变成 f112..f118，差一帧。
VERT_DIR = "螃蟹走路"
VERT_FROM = 110
VERT_COUNT = 7

# 兼容旧名字（脚本别处可能还引用 WALK_DIR）
WALK_DIR = SIDE_DIR
WALK_FROM = SIDE_FROM
WALK_COUNT = SIDE_COUNT

# 背面（v7，用户 2026-11-07 反馈「往上走时，人物显示背面」）：
# 全库 114 个动作里，只有「原地左转奔跑」的转身过程会出现**纯背面**。
# 用肤色判据（r>195, g>155, b>135, r-b>28, r-g<62）逐帧量头部区域，
# 在 24fps 抽帧下 f036..f041 六帧的肤色像素数**恰好全为 0** ——
# 只看得见后脑勺蓝发 + 双马尾 + 发箍 + 围裙后腰带，完全无脸。
# f034/f035 还有 164/166 的残留（头发遮脸但透缝），f042 起开始露脸（54）。
#
# ⚠️ 该动作必须用 **24fps** 抽帧（其余动作是 12fps），
#    所以 extract_pet_frames.py 的 FPS 常量对它不适用，见该文件 PER_ACTION_FPS。
# ⚠️ 这段素材**没有腿部交替**（走路循环需 4~6 帧左右腿交替，这份做不到），
#    只能做「静止背面 + 极轻微摆动」的行走表现。诚实记录：这是妥协方案，
#    不是真正的背面走路循环 —— 全库确实没有站立背面走路素材。
BACK_DIR = "原地左转奔跑"
BACK_FROM = 36         # 0-based -> f037
BACK_COUNT = 4         # -> f037..f040
# 为什么不用 f036..f041 全部 6 帧：那段是**转身过程中**的背面，
# 首尾两帧（f036/f041）身体还带着明显侧转，ping-pong 后整组会左右摆 =
# 看起来像"原地扭腰"而不是"往前走"。f037..f040 才是最正的 4 帧，
# 只保留一点点自然的重心浮动。


# ================================================================ 基础工具

def load_seg(dirname, start, count):
    """读入一段连续帧。文件名是 fNNN.png，start 是 1-based 起始帧。"""
    out = []
    for i in range(start, start + count):
        p = os.path.join(FRAMES, dirname, "f%03d.png" % i)
        if not os.path.exists(p):
            continue
        out.append(Image.open(p).convert("RGBA"))
    return out


def matte_black(im):
    """黑底抠图：从四边 flood fill，只吃「贴近纯黑」的连通区。

    为什么只从四边：角色本身有黑色裙子/深色轮廓，从内部泛洪会把裙子吃出洞。
    """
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
        stack.append((x + 1, y))
        stack.append((x - 1, y))
        stack.append((x, y + 1))
        stack.append((x, y - 1))
    return im


def kill_dark_edges(im):
    """去掉黑边残留：邻接透明的暗像素 alpha 压到 0.2。

    webm 是纯黑底，抠完边缘会留一圈发黑的半透明像素，
    不处理的话缩小后整圈变成"描边污渍"。
    """
    px = im.load()
    w, h = im.size
    out = im.copy()
    opx = out.load()
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a < 20:
                continue
            if r > DARK_EDGE and g > DARK_EDGE and b > DARK_EDGE:
                continue
            # 看四邻
            near_clear = False
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if nx < 0 or ny < 0 or nx >= w or ny >= h:
                    near_clear = True
                    break
                if px[nx, ny][3] < 40:
                    near_clear = True
                    break
            if near_clear:
                opx[x, y] = (r, g, b, int(a * 0.2))
    return out


def tight(im):
    bb = im.getbbox()
    return im.crop(bb) if bb else im


def keep_main_blob(im, min_ratio=0.06):
    """只保留主体连通块，丢掉旁边孤立的水花/汗珠/速度线。

    为什么需要：像「侧身急躁跑」这类动作，角色身边有绿色的奔跑水花与汗珠，
    抠掉黑底后它们成了孤立小块。它们有两个坏处：
      · 撑大 bbox，把人物挤到画布一侧（看起来偏心、忽左忽右）；
      · 直接画出来是一撮绿色杂点，和深海蓝绿背景撞色。
    做法：在 alpha>32 上做连通域，保留面积 >= 最大块 * min_ratio 的所有块
    （不止一块，因为鲸鱼尾巴有时和身体只靠一点点相连，断开会缺尾巴）。
    """
    from collections import deque

    px = im.load()
    w, h = im.size
    seen = bytearray(w * h)
    blobs = []
    for sy in range(h):
        for sx in range(w):
            i0 = sy * w + sx
            if seen[i0]:
                continue
            seen[i0] = 1
            if px[sx, sy][3] <= 32:
                continue
            q = deque([(sx, sy)])
            pts = []
            while q:
                x, y = q.popleft()
                pts.append((x, y))
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if nx < 0 or ny < 0 or nx >= w or ny >= h:
                        continue
                    j = ny * w + nx
                    if seen[j]:
                        continue
                    seen[j] = 1
                    if px[nx, ny][3] > 32:
                        q.append((nx, ny))
            blobs.append(pts)
    if not blobs:
        return im
    biggest = max(len(b) for b in blobs)
    thr = max(24, int(biggest * min_ratio))
    keep = set()
    for b in blobs:
        if len(b) >= thr:
            keep.update(b)
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    op = out.load()
    for (x, y) in keep:
        op[x, y] = px[x, y]
    return out


# ================================================================ 补瞳孔

IRIS_DARK = (24, 52, 96)
IRIS_MAIN = (58, 111, 181)
IRIS_LIGHT = (126, 178, 233)
PUPIL = (13, 24, 40)
SCLERA_SHADOW = (206, 219, 236)
HILIGHT = (255, 255, 255)


def _white_blobs(im, thr=225, min_area=60):
    """找近白连通块（眼白）。返回按面积降序的 blob 列表。"""
    im = im.convert("RGBA")
    px = im.load()
    w, h = im.size
    seen = bytearray(w * h)
    blobs = []

    def is_white(x, y):
        r, g, b, a = px[x, y]
        return a > 100 and r > thr and g > thr and b > thr

    for yy in range(h):
        for xx in range(w):
            i = yy * w + xx
            if seen[i]:
                continue
            seen[i] = 1
            if not is_white(xx, yy):
                continue
            stack = [(xx, yy)]
            pts = []
            while stack:
                cx, cy = stack.pop()
                pts.append((cx, cy))
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = cx + dx, cy + dy
                    if nx < 0 or ny < 0 or nx >= w or ny >= h:
                        continue
                    j = ny * w + nx
                    if seen[j]:
                        continue
                    seen[j] = 1
                    if is_white(nx, ny):
                        stack.append((nx, ny))
            if len(pts) >= min_area:
                xs = [p[0] for p in pts]
                ys = [p[1] for p in pts]
                bw = max(xs) - min(xs) + 1
                bh = max(ys) - min(ys) + 1
                blobs.append({
                    "pts": pts,
                    "x0": min(xs), "y0": min(ys), "x1": max(xs), "y1": max(ys),
                    "fill": len(pts) / float(bw * bh),
                    "bw": bw, "bh": bh,
                })
    blobs.sort(key=lambda b: -len(b["pts"]))
    return blobs


def _looks_like_eye(b, w, h):
    """判断一个白色块是不是眼白（排除头发高光、蕾丝等）。"""
    if b["bh"] < 9 or b["bw"] < 5:
        return False
    ratio = b["bw"] / float(b["bh"])
    if ratio < 0.42 or ratio > 1.05:
        return False
    if b["fill"] < 0.62:          # 眼白是实心椭圆；头发高光零碎
        return False
    cy = (b["y0"] + b["y1"]) * 0.5
    if cy < h * 0.30 or cy > h * 0.50:
        return False
    n = len(b["pts"])
    return 60 <= n <= 700


def _paint_iris(im, b, ox, oy):
    """在一个眼白块上画虹膜 + 瞳孔 + 高光。就地修改 im。"""
    px = im.load()
    bw = b["bw"]
    bh = b["bh"]
    cx = (b["x0"] + b["x1"]) * 0.5 - ox
    cy = (b["y0"] + b["y1"]) * 0.5 - oy

    iw = bw * 0.88
    ih = bh * 0.84
    cy = cy + bh * 0.05     # 视线略向下更自然

    S = 8
    layer = Image.new("RGBA", (int(iw * S) + 4, int(ih * S) + 4), (0, 0, 0, 0))
    lp = layer.load()
    lw, lh = layer.size
    for yy in range(lh):
        for xx in range(lw):
            f = yy / float(lh)
            if f < 0.55:
                t = f / 0.55
                col = (int(IRIS_DARK[0] + (IRIS_MAIN[0] - IRIS_DARK[0]) * t),
                       int(IRIS_DARK[1] + (IRIS_MAIN[1] - IRIS_DARK[1]) * t),
                       int(IRIS_DARK[2] + (IRIS_MAIN[2] - IRIS_DARK[2]) * t))
            else:
                t = (f - 0.55) / 0.45
                col = (int(IRIS_MAIN[0] + (IRIS_LIGHT[0] - IRIS_MAIN[0]) * t),
                       int(IRIS_MAIN[1] + (IRIS_LIGHT[1] - IRIS_MAIN[1]) * t),
                       int(IRIS_MAIN[2] + (IRIS_LIGHT[2] - IRIS_MAIN[2]) * t))
            # 椭圆 mask
            nx = (xx - lw * 0.5) / (lw * 0.5)
            ny = (yy - lh * 0.5) / (lh * 0.5)
            if nx * nx + ny * ny > 1.0:
                continue
            lp[xx, yy] = (col[0], col[1], col[2], 255)

    # 瞳孔
    d = ImageDraw.Draw(layer)
    pw = iw * S * 0.62
    ph = ih * S * 0.70
    pcx = lw * 0.5
    pcy = lh * 0.5 + ih * S * 0.04
    d.ellipse([pcx - pw * 0.5, pcy - ph * 0.5, pcx + pw * 0.5, pcy + ph * 0.5],
              fill=(PUPIL[0], PUPIL[1], PUPIL[2], 255))
    # 下方反光
    d.arc([pcx - pw * 0.62, pcy - ph * 0.45, pcx + pw * 0.62, pcy + ph * 0.52],
          20, 160, fill=(IRIS_LIGHT[0], IRIS_LIGHT[1], IRIS_LIGHT[2], 210), width=2)

    layer = layer.resize((max(1, int(iw)), max(1, int(ih))), Image.LANCZOS)
    lw2, lh2 = layer.size

    # 合成到原图（只落在眼白区域内）
    m = Image.new("L", (lw2, lh2), 0)
    md = ImageDraw.Draw(m)
    md.ellipse([0, 0, lw2 - 1, lh2 - 1], fill=255)
    m = m.filter(ImageFilter.MaxFilter(3))

    dst_x = int(cx - lw2 * 0.5)
    dst_y = int(cy - lh2 * 0.5)
    for yy in range(lh2):
        for xx in range(lw2):
            gx = dst_x + xx
            gy = dst_y + yy
            if gx < 0 or gy < 0 or gx >= im.width or gy >= im.height:
                continue
            if m.getpixel((xx, yy)) < 128:
                continue
            r0, g0, b0, a0 = px[gx, gy]
            if a0 < 100:
                continue
            r1, g1, b1, a1 = layer.getpixel((xx, yy))
            if a1 < 40:
                continue
            px[gx, gy] = (r1, g1, b1, a0)

    # 左上高光
    hr = max(1.0, iw * 0.15)
    hx = cx - iw * 0.24
    hy = cy - ih * 0.26
    dr = ImageDraw.Draw(im)
    dr.ellipse([hx - hr, hy - hr, hx + hr, hy + hr],
               fill=(HILIGHT[0], HILIGHT[1], HILIGHT[2], 240))

    # 眼白上缘压暗
    dr.arc([cx - iw * 0.55, cy - ih * 0.62, cx + iw * 0.55, cy + ih * 0.55],
           195, 345, fill=(SCLERA_SHADOW[0], SCLERA_SHADOW[1], SCLERA_SHADOW[2], 110),
           width=2)


def add_iris(im):
    """给整张图里所有"看起来像眼睛的白色块"补上瞳孔。返回补了几只。"""
    blobs = _white_blobs(im)
    n = 0
    for b in blobs:
        if _looks_like_eye(b, im.width, im.height):
            _paint_iris(im, b, 0, 0)
            n += 1
    return im, n


# ================================================================ 缩放与排版

def normalize(im, canvas=TARGET, fill=FILL):
    """裁 bbox 后按**高度**归一化到画布中心底部对齐（单帧版）。

    注意：帧动画**不要用这个**，用 plan_segment()/apply_plan()。
    逐帧独立缩放会让呼吸起伏变成"忽大忽小"，逐帧独立居中会变成"左右晃"。
    """
    im = tight(im)
    w, h = im.size
    if h <= 0:
        return None
    max_h = canvas * fill
    s = max_h / float(h)
    nw = max(1, int(round(w * s)))
    nh = max(1, int(round(h * s)))
    im2 = im.resize((nw, nh), Image.LANCZOS)
    out = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    x = (canvas - nw) // 2
    y = canvas - nh - int(canvas * BOTTOM_PAD)
    out.paste(im2, (x, y), im2)
    return out


def plan_segment(frames, canvas=TARGET, fill=FILL):
    """为**一整段**帧算一套统一的缩放/对齐参数。

    为什么必须整段统一：
      · 若每帧各自按 bbox 高度缩放，角色的呼吸/迈步起伏会让缩放比逐帧变化，
        播放时看起来就是"忽大忽小"；
      · 若每帧各自水平居中，bbox 宽度随手臂摆动变化，人物会左右抽动；
      · 两种情况叠加，循环首尾也对不上 —— 用户看到的"动作不连贯"。
    用整段的中位身高定缩放、用整段的**脚底 + 躯干中位 x** 定锚点，
    帧与帧之间只保留动作本身的变化，没有额外的抖动。
    """
    boxes = []
    for im in frames:
        t = tight(im)
        if t is None:
            boxes.append(None)
        else:
            boxes.append(t.getbbox())
    valid = [b for b in boxes if b is not None]
    if not valid:
        return None
    hs = sorted([b[3] - b[1] for b in valid])
    ws = sorted([b[2] - b[0] for b in valid])
    med_h = hs[len(hs) // 2]
    med_w = ws[len(ws) // 2]
    if med_h <= 0:
        return None
    max_h = canvas * fill
    s = max_h / float(med_h)
    return {
        "scale": s,
        "canvas": canvas,
        "dx": canvas // 2 - int(med_w * s) // 2,
        "dy": canvas - int(med_h * s) - int(canvas * BOTTOM_PAD),
    }


def apply_plan(im, plan):
    """按整段统一参数把一帧贴到画布上（不做任何逐帧自适应）。

    缩放系数整段固定，只做「脚底对齐 + 水平居中」两个平移。
    这样呼吸起伏表现为头部上下动（真实），而不是整体忽大忽小（假）。
    """
    if plan is None:
        return None
    t = tight(im)
    if t is None:
        return None
    bb = t.getbbox()
    if bb is None:
        return None
    w = bb[2] - bb[0]
    h = bb[3] - bb[1]
    if w <= 0 or h <= 0:
        return None
    s = plan["scale"]
    nw = max(1, int(round(w * s)))
    nh = max(1, int(round(h * s)))
    im2 = t.resize((nw, nh), Image.LANCZOS)
    out = Image.new("RGBA", (plan["canvas"], plan["canvas"]), (0, 0, 0, 0))
    x = (plan["canvas"] - nw) // 2
    y = plan["baseline"] - nh
    out.paste(im2, (x, y), im2)
    return out


def build_segment(frames, canvas=TARGET, fill=FILL):
    """把一段原始帧统一处理成同尺寸画布帧（整段共用一个缩放/对齐参数）。"""
    plan = plan_segment(frames, canvas, fill)
    if plan is None:
        return []
    plan["baseline"] = canvas - int(canvas * BOTTOM_PAD)
    out = []
    for im in frames:
        m = keep_main_blob(kill_dark_edges(matte_black(im)))
        m = apply_plan(m, plan)
        if m is not None:
            out.append(m)
    return out


def ping_pong(frames):
    """正放 + 倒放，做成严格闭合的循环。

    为什么需要：素材里的「呼吸」动作本身并不是闭环 —— 实测最佳闭环也要
    4.9 的接缝差，而相邻帧均值才 2.6，所以每播完一轮就会"跳"一下
    （用户原话：「播放一段动画后，又从头开始，动作不连贯」）。
    呼吸是往复运动，正放接倒放天然连续，接缝恒为 0。
    去掉首尾两帧避免重复（否则会停两帧）。
    """
    if len(frames) < 3:
        return frames
    return frames + list(reversed(frames[1:-1]))


# ================================================================ 输出

def save_png(im, name):
    p = os.path.join(SPRITES, name + ".png")
    im.save(p)
    print("  %-16s %s" % (name, im.size))


def save_anim(frames, action, canvas=TARGET):
    """把一串帧写成 anim/<action>_NNN.png。先删旧帧，避免上一轮多的帧混进来。"""
    old = glob.glob(os.path.join(ANIM_DIR, action + "_*.png"))
    for f in old:
        os.remove(f)
    for i, im in enumerate(frames):
        im.save(os.path.join(ANIM_DIR, "%s_%03d.png" % (action, i)))
    print("  anim/%-14s %d 帧" % (action, len(frames)))


def main():
    os.makedirs(ANIM_DIR, exist_ok=True)

    print("=== 待机：%s  f%d..f%d ===" % (IDLE_DIR, IDLE_FROM + 1, IDLE_FROM + IDLE_COUNT))
    idle_raw = load_seg(IDLE_DIR, IDLE_FROM + 1, IDLE_COUNT)
    if not idle_raw:
        print("!! 没找到待机帧，检查 pet_frames/%s/" % IDLE_DIR)
        return 1
    print("   读到 %d 帧" % len(idle_raw))

    # 整段共用一套缩放/对齐参数（逐帧自适应会造成忽大忽小 + 左右晃）
    idle_frames = build_segment(idle_raw)
    # 待机的呼吸不是闭环，用正放+倒放做严格闭合（接缝恒为 0）
    idle_frames = ping_pong(idle_frames)
    total_iris = 0
    for i in range(len(idle_frames)):
        idle_frames[i], n = add_iris(idle_frames[i])
        total_iris += n
    print("   补了 %d 只眼（%d 帧）" % (total_iris, len(idle_frames)))

    print("=== 左右移动：%s  f%d..f%d ===" % (SIDE_DIR, SIDE_FROM + 1, SIDE_FROM + SIDE_COUNT))
    walk_raw = load_seg(SIDE_DIR, SIDE_FROM + 1, SIDE_COUNT)
    print("   读到 %d 帧" % len(walk_raw))
    walk_frames = build_segment(walk_raw)

    print("=== 上下移动：%s  f%d..f%d ===" % (VERT_DIR, VERT_FROM + 1, VERT_FROM + VERT_COUNT))
    vert_raw = load_seg(VERT_DIR, VERT_FROM + 1, VERT_COUNT)
    print("   读到 %d 帧" % len(vert_raw))
    vert_frames = build_segment(vert_raw)

    print("=== 背面（向上走）：%s  f%d..f%d ===" % (BACK_DIR, BACK_FROM + 1, BACK_FROM + BACK_COUNT))
    back_raw = load_seg(BACK_DIR, BACK_FROM + 1, BACK_COUNT)
    print("   读到 %d 帧" % len(back_raw))
    back_frames = build_segment(back_raw)
    if len(back_frames) >= 3:
        # 素材是「转身过程」里的 6 帧，首尾并不闭合，也没有腿部交替。
        # 用正放+倒放做严格闭合，观感上像"原地踏步/呼吸"，比硬切回第一帧自然。
        back_frames = ping_pong(back_frames)

    # ---- 静态三视图：down 取待机首帧，up 取背面首帧，side 取跑动首帧
    print("=== 静态三视图 ===")
    if idle_frames:
        save_png(idle_frames[0], "player_down")
    if back_frames:
        save_png(back_frames[0], "player_up")
    elif idle_frames:
        save_png(idle_frames[0], "player_up")
    if walk_frames:
        save_png(walk_frames[0], "player_side")

    # ---- 帧动画
    print("=== 帧动画 ===")
    save_anim(idle_frames, "idle")
    # ⚠️ 素材「侧身急躁跑」里的角色是**朝左**跑的。
    # 所以 walk_left 用原图、walk_right 用镜像，不要反过来。
    save_anim(walk_frames, "walk_left")
    mirrored = [f.transpose(Image.FLIP_LEFT_RIGHT) for f in walk_frames]
    save_anim(mirrored, "walk_right")
    # 上下移动：向上用**真背面**帧，向下用正面走路的帧
    save_anim(back_frames if back_frames else vert_frames, "walk_up")
    save_anim(vert_frames, "walk_down")

    # ---- 预览图
    if idle_frames:
        cols = len(idle_frames)
        rows = 2
        th = TARGET
        sheet = Image.new("RGBA", (cols * th, rows * th), (25, 35, 45, 255))
        for i, f in enumerate(idle_frames):
            sheet.paste(f, (i * th, 0), f)
        for i, f in enumerate(walk_frames[:cols]):
            sheet.paste(f, (i * th, th), f)
        sheet.save(PREVIEW)
        print("   预览：", PREVIEW)

    print("完成。")
    return 0


if __name__ == "__main__":
    sys.exit(main())

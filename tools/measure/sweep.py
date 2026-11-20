"""参数扫描：把落点标记的三个「生长」常数扫一遍，用**对齐后的逐帧 IoU**打分。

为什么需要它：这段动画有十几个互相耦合的常数，之前每一版都是「改一个 → 截图 → 肉眼看
→ 再改一个」，一轮 5~10 分钟，而且肉眼分不出 3% 的差别。这里把「跑一次 Godot 拍 9 帧
→ 与参考做掩码对齐 → 出分」做成闭环，一次扫完 8~12 组。

评分只用**对形状敏感的指标**，不用颜色：
  · 逐帧 IoU（±10px 平移搜索，只算半径 45px 内，扣掉空白帧基线）
  · 每帧的连通块数（参考 4→3，是我们判断「尖端是否连成一坨」的依据）
  · 逐块 PCA 的 L/W 比（判断「是不是拉长而不是长胖」）

用法：
  python _sweep.py                 # 扫 SWEEP 里列的组合
  python _sweep.py 1.0 0.10 0.52   # 只测一组
"""
import io
import math
import os
import re
import subprocess
import sys

import numpy as np
from PIL import Image

GODOT = "D:/Godot 4.7/Godot_v4.7.2-stable_win64_console.exe"
PROJ = "D:/AI WorkSpace/DeepseekSpace/MagicTower"
SRC = os.path.join(PROJ, "scripts/ui/click_marker.gd")
BAK = os.path.join(PROJ, "_sweep_bak.gd")
U = ".appdata/Godot/app_userdata/\u6df1\u6d77\u9b54\u5854 DeepSea Tower"
REF = "_an/a%03d.png"
RC, OC = (101, 105), (1193, 707)
R, LIMIT, THR, MAXSHIFT = 58, 45, 170, 10


# ---------------------------------------------------------------- 图像
def grid(path, c):
    im = Image.open(path).convert("RGB")
    a = np.asarray(im.crop((c[0] - R, c[1] - R, c[0] + R, c[1] + R)), dtype=np.int16)
    yy, xx = np.mgrid[0:2 * R, 0:2 * R]
    inside = np.hypot(xx - R, yy - R) <= LIMIT
    return (a[:, :, 1] > THR) & (a[:, :, 1] - a[:, :, 0] > 25) & (a[:, :, 1] - a[:, :, 2] > 20) & inside


REFG = [grid(REF % (29 + k), RC) for k in range(5)]
BASER = grid("_an/a001.png", RC)
BASEO = grid(U + "/seq_08.png", OC)


def our_grids():
    return [grid(U + "/seq_%02d.png" % k, OC) for k in range(5)]


def best_iou(a, b):
    bi, bd = 0.0, (0, 0)
    for dx in range(-MAXSHIFT, MAXSHIFT + 1):
        for dy in range(-MAXSHIFT, MAXSHIFT + 1):
            s = np.roll(np.roll(b, dy, axis=0), dx, axis=1)
            u = (a | s).sum()
            if not u:
                continue
            v = (a & s).sum() / u
            if v > bi:
                bi, bd = v, (dx, dy)
    return bi, bd


def ncomp(m, minpx=30):
    seen = np.zeros_like(m)
    n = 0
    h, w = m.shape
    for y in range(h):
        for x in range(w):
            if not m[y, x] or seen[y, x]:
                continue
            st = [(x, y)]
            seen[y, x] = True
            cnt = 0
            while st:
                cx, cy = st.pop()
                cnt += 1
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = cx + dx, cy + dy
                    if 0 <= nx < w and 0 <= ny < h and m[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        st.append((nx, ny))
            if cnt >= minpx:
                n += 1
    return n


# ---------------------------------------------------------------- 改动
def set_consts(tip, widen, start):
    s = io.open(SRC, encoding="utf-8").read()
    s = re.sub(r"^const GROW_TIP_BULGE := [\d.]+", "const GROW_TIP_BULGE := %.2f" % tip, s, count=1, flags=re.M)
    s = re.sub(r"^const GROW_WIDEN := [\d.]+", "const GROW_WIDEN := %.2f" % widen, s, count=1, flags=re.M)
    s = re.sub(r"^const GROW_START := [\d.]+", "const GROW_START := %.2f" % start, s, count=1, flags=re.M)
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)


def shoot():
    """跑一次序列截图。**必须确认帧是这次新写的** —— 否则 Godot 被系统杀掉时
    会拿上一组的旧帧去打分，结论就是「参数没影响」这种假绿（历史上踩过）。"""
    stale = os.path.join(PROJ, U, "seq_00.png")
    before = os.path.getmtime(stale) if os.path.exists(stale) else 0.0
    env = dict(os.environ, APPDATA=os.path.join(PROJ, ".appdata"))
    cmd = [GODOT, "--path", ".", "--script", "res://tools/shot_marker_seq.gd",
           "--resolution", "2400x1350", "--quit-after", "3000"]
    p = subprocess.run(cmd, cwd=PROJ, env=env, capture_output=True, timeout=300)
    out = (p.stdout or b"").decode("utf-8", "replace")
    if "SEQ_RESULT=PASS" not in out:
        return False
    after = os.path.getmtime(stale) if os.path.exists(stale) else 0.0
    return after > before


def score(tag):
    tot, rows = 0.0, []
    for k in range(5):
        r = REFG[k] & ~BASER
        o = our_grids()[k] & ~BASEO
        v, (dx, dy) = best_iou(r, o)
        tot += v
        rows.append((k, v, int(r.sum()), int(o.sum()), ncomp(r), ncomp(o), dx, dy))
    return tot / 5.0, rows


SWEEP = [
    (0.00, 0.00, 0.58),
    (0.00, 0.15, 0.58),
    (0.00, 0.30, 0.58),
    (0.00, 0.15, 0.50),
    (0.00, 0.00, 0.50),
    (0.80, 0.10, 0.52),
    (1.40, 0.10, 0.52),
    (2.40, 0.55, 0.58),
]


def main():
    if len(sys.argv) == 4:
        combos = [(float(sys.argv[1]), float(sys.argv[2]), float(sys.argv[3]))]
    else:
        combos = SWEEP
    import shutil
    shutil.copyfile(SRC, BAK)
    results = []
    try:
        for tip, widen, start in combos:
            set_consts(tip, widen, start)
            if not shoot():
                print("!! 截图失败 tip=%.2f widen=%.2f start=%.2f" % (tip, widen, start))
                continue
            avg, rows = score("tip%.2f_w%.2f_s%.2f" % (tip, widen, start))
            results.append((avg, tip, widen, start, rows))
            print("tip=%.2f widen=%.2f start=%.2f  →  平均 IoU %.4f" % (tip, widen, start, avg))
            for k, v, nr, no, cr, co, dx, dy in rows:
                print("    f%d IoU %.3f  像素 %4d/%4d  块 %d/%d  位移(%+d,%+d)"
                      % (k, v, nr, no, cr, co, dx, dy))
    finally:
        shutil.copyfile(BAK, SRC)
        os.remove(BAK)
        print("\n已还原 click_marker.gd")
    results.sort(key=lambda x: -x[0])
    print("\n=== 排名 ===")
    for avg, tip, widen, start, _ in results:
        print("  %.4f   tip=%.2f widen=%.2f start=%.2f" % (avg, tip, widen, start))


if __name__ == "__main__":
    main()

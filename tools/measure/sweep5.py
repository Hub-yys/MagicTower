"""第五轮扫描：过冲峰值的位置与大小（`GROW_PEAK` / `GROW_END` / `GROW_PEAK_AT`）。

`_fit_grow.py` 的逐块对照一开始看起来像「末帧长度只有参考的 2/3」，但那是**口径陷阱**：
参考 f2 起四块里的两块已经**并成一块**（连通块 4→3），PCA 量到的是合并后的大块，
自然比单块长。我们 f4 还是 4 块，所以「L 39 vs 61」不是形状短，是没并上。

真正该对齐的是**并合时刻**：参考在 f2 就并上了，我们在 f3/f4 之间。
并合早晚由生长曲线决定 —— 早一点长到位就能早一点碰上。本轮扫峰值位置。
"""
import io
import os
import re
import shutil
import subprocess
import sys

import numpy as np
from PIL import Image

GODOT = "D:/Godot 4.7/Godot_v4.7.2-stable_win64_console.exe"
PROJ = "D:/AI WorkSpace/DeepseekSpace/MagicTower"
SRC = os.path.join(PROJ, "scripts/ui/click_marker.gd")
BAK = os.path.join(PROJ, "_sweep_bak.gd")
U = ".appdata/Godot/app_userdata/\u6df1\u6d77\u9b54\u5854 DeepSea Tower"
RC, OC = (101, 105), (1193, 707)
R, LIMIT, THR, MAXSHIFT = 58, 48, 170, 12


def grid(path, c):
    im = Image.open(path).convert("RGB")
    a = np.asarray(im.crop((c[0] - R, c[1] - R, c[0] + R, c[1] + R)), dtype=np.int16)
    yy, xx = np.mgrid[0:2 * R, 0:2 * R]
    inside = np.hypot(xx - R, yy - R) <= LIMIT
    return (a[:, :, 1] > THR) & (a[:, :, 1] - a[:, :, 0] > 25) & (a[:, :, 1] - a[:, :, 2] > 20) & inside


REFG = [grid("_an/a%03d.png" % (29 + k), RC) for k in range(5)]
BASER = grid("_an/a001.png", RC)
BASEO = grid(U + "/seq_08.png", OC)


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


def best_iou(a, b):
    bi = 0.0
    for dx in range(-MAXSHIFT, MAXSHIFT + 1):
        for dy in range(-MAXSHIFT, MAXSHIFT + 1):
            s = np.roll(np.roll(b, dy, axis=0), dx, axis=1)
            u = (a | s).sum()
            if u:
                bi = max(bi, (a & s).sum() / u)
    return bi


def patch(peak, end, at):
    s = io.open(SRC, encoding="utf-8").read()
    for name, val in (("GROW_PEAK", peak), ("GROW_END", end), ("GROW_PEAK_AT", at)):
        s, n = re.subn(r"^const %s := [\d.]+" % name, "const %s := %.3f" % (name, val),
                       s, count=1, flags=re.M)
        assert n == 1, name
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)


def shoot():
    probe = os.path.join(PROJ, U, "seq_00.png")
    before = os.path.getmtime(probe) if os.path.exists(probe) else 0.0
    env = dict(os.environ, APPDATA=os.path.join(PROJ, ".appdata"))
    p = subprocess.run([GODOT, "--path", ".", "--script", "res://tools/shot_marker_seq.gd",
                        "--resolution", "2400x1350", "--quit-after", "3000"],
                       cwd=PROJ, env=env, capture_output=True, timeout=300)
    if "SEQ_RESULT=PASS" not in (p.stdout or b"").decode("utf-8", "replace"):
        return False
    return os.path.getmtime(probe) > before


COMBOS = [
    (1.19, 1.00, 0.75),   # 现状
    (1.19, 1.00, 0.55),
    (1.35, 1.00, 0.60),
    (1.35, 1.10, 0.65),
    (1.50, 1.20, 0.70),
    (1.19, 1.00, 0.90),
]


def main():
    combos = COMBOS if len(sys.argv) != 4 else [tuple(float(x) for x in sys.argv[1:4])]
    shutil.copyfile(SRC, BAK)
    res = []
    try:
        for peak, end, at in combos:
            patch(peak, end, at)
            if not shoot():
                print("!! 截图失败 %s" % ((peak, end, at),))
                continue
            tot, rows = 0.0, []
            for k in range(5):
                r = REFG[k] & ~BASER
                o = grid(U + "/seq_%02d.png" % k, OC) & ~BASEO
                v = best_iou(r, o)
                tot += v
                rows.append((k, v, int(r.sum()), int(o.sum()), ncomp(r), ncomp(o)))
            avg = tot / 5
            res.append((avg, peak, end, at))
            print("peak=%.2f end=%.2f at=%.2f  →  IoU %.4f" % (peak, end, at, avg))
            for k, v, nr, no, cr, co in rows:
                print("    f%d IoU %.3f 像素 %4d/%4d 块 %d/%d" % (k, v, nr, no, cr, co))
    finally:
        shutil.copyfile(BAK, SRC)
        os.remove(BAK)
        print("\n已还原 click_marker.gd")
    res.sort(key=lambda x: -x[0])
    print("\n=== 排名 ===")
    for avg, peak, end, at in res:
        print("  %.4f  peak=%.2f end=%.2f at=%.2f" % (avg, peak, end, at))


if __name__ == "__main__":
    main()

"""生长曲线扫描（第二轮）：这次扫的是**时间轴**，不是宽度。

第一轮扫 `GROW_TIP_BULGE / GROW_WIDEN / GROW_START` 的结论是「都别加」——
最好的一组恰好是「别动」：平均 IoU 0.586，而带凸起的那组只有 0.555。

于是问题不在形状参数，在**生长曲线本身**。`_geo2.py` 的干净口径实测：

    帧    REF 像素     归一化     OUR 像素    归一化
    f0     796         1.00         855       1.00
    f1    1022         1.28        1383       1.62
    f2    1141         1.43        1707       2.00
    f3    1286         1.62        1721       2.01
    f4    1268         1.59        1470       1.72

参考是**单调长到底再停**（f3 最大、f4 几乎不动）；我们是 f2 就顶到 2.0、
f4 又缩回 1.7 —— 那股"缩回去"正是 `GROW_PEAK=1.19 → GROW_END=1.00` 的回弹。
参考的末帧并没有回弹，它只是停住。

所以这一轮把回弹去掉（`GROW_PEAK == GROW_END`）并试几个终值。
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
REF = "_an/a%03d.png"
RC, OC = (101, 105), (1193, 707)
R, LIMIT, THR, MAXSHIFT = 58, 45, 170, 10


def grid(path, c):
    im = Image.open(path).convert("RGB")
    a = np.asarray(im.crop((c[0] - R, c[1] - R, c[0] + R, c[1] + R)), dtype=np.int16)
    yy, xx = np.mgrid[0:2 * R, 0:2 * R]
    inside = np.hypot(xx - R, yy - R) <= LIMIT
    return (a[:, :, 1] > THR) & (a[:, :, 1] - a[:, :, 0] > 25) & (a[:, :, 1] - a[:, :, 2] > 20) & inside


REFG = [grid(REF % (29 + k), RC) for k in range(5)]
BASER = grid("_an/a001.png", RC)
BASEO = grid(U + "/seq_08.png", OC)


def our_g():
    return [grid(U + "/seq_%02d.png" % k, OC) & ~BASEO for k in range(5)]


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


def set_consts(start, peak, end, widen, tip):
    s = io.open(SRC, encoding="utf-8").read()
    for name, val in (("GROW_START", start), ("GROW_PEAK", peak), ("GROW_END", end),
                      ("GROW_WIDEN", widen), ("GROW_TIP_BULGE", tip)):
        s, n = re.subn(r"^const %s := [\d.]+" % name, "const %s := %.3f" % (name, val), s, count=1, flags=re.M)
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
    # start peak  end  widen tip    说明
    (0.52, 1.00, 1.00, 0.10, 0.80),   # 无回弹，终点=顶点表原长
    (0.52, 1.20, 1.20, 0.10, 0.80),   # 无回弹，整体再长 20%
    (0.52, 1.40, 1.40, 0.10, 0.80),   # 无回弹，再长 40%
    (0.60, 1.40, 1.40, 0.10, 0.80),   # 起点也收一点
    (0.52, 1.55, 1.55, 0.10, 0.80),   # 再长 55%
    (0.52, 1.19, 1.00, 0.10, 0.80),   # 保留回弹（对照：当前思路但去掉凸起）
    (0.52, 1.40, 1.15, 0.10, 0.80),   # 轻过冲后停在 1.15
]


def main():
    combos = COMBOS
    if len(sys.argv) == 6:
        combos = [tuple(float(x) for x in sys.argv[1:6])]
    shutil.copyfile(SRC, BAK)
    res = []
    try:
        for start, peak, end, widen, tip in combos:
            set_consts(start, peak, end, widen, tip)
            if not shoot():
                print("!! 截图失败 %s" % ((start, peak, end, widen, tip),))
                continue
            gs = our_g()
            tot, rows = 0.0, []
            for k in range(5):
                r = REFG[k] & ~BASER
                v, (dx, dy) = best_iou(r, gs[k])
                tot += v
                rows.append((k, v, int(r.sum()), int(gs[k].sum()), dx, dy))
            avg = tot / 5
            res.append((avg, start, peak, end, widen, tip, rows))
            print("start=%.2f peak=%.2f end=%.2f  →  平均 IoU %.4f" % (start, peak, end, avg))
            for k, v, nr, no, dx, dy in rows:
                print("    f%d IoU %.3f  像素 %4d/%4d (%+.0f%%)" % (k, v, nr, no, 100.0 * (no - nr) / max(1, nr)))
    finally:
        shutil.copyfile(BAK, SRC)
        os.remove(BAK)
        print("\n已还原 click_marker.gd")
    res.sort(key=lambda x: -x[0])
    print("\n=== 排名 ===")
    for avg, start, peak, end, widen, tip, _ in res:
        print("  %.4f   start=%.2f peak=%.2f end=%.2f widen=%.2f tip=%.2f" % (avg, start, peak, end, widen, tip))


if __name__ == "__main__":
    main()

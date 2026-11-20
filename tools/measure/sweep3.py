"""第三轮扫描：**整体尺度**（PIECE_SCALE / PIECE_SCALE_Y）。

前两轮结论：
  · 生长曲线：`peak=1.19 / end=1.00`（保留轻回弹）已经是最优，别动
  · 尖端凸起/加宽：`widen=0.10 / tip=0.80` 比现在的 `0.55 / 2.40` 好

但像素总量对上之后 IoU 仍卡在 0.59，说明**轮廓没重合**。干净口径的 bbox 指出
系统性偏差（不是噪声）：

    REF  f0 84×62   f1..f4 82×62
    OUR  f0 81×61   f1..f4 81..82 × 58..59

纵向差 3~4px —— 而 `PIECE_SCALE_Y = 0.98` 正是「往下压扁」的那一刀。
顶点表是按参考追的，但这里又乘了一次 0.98，纵轴就短了一截。

本轮把 base 固定在上一轮最优的 (start .52 / peak 1.19 / end 1.00 / widen .10 / tip .80)，
只扫 `PIECE_SCALE`(S) 与 `PIECE_SCALE_Y`(SY)，评分用「逐帧 IoU + bbox 误差」两项。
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

BASE_GROW = (0.52, 1.19, 1.00, 0.10, 0.80)


def grid(path, c):
    im = Image.open(path).convert("RGB")
    a = np.asarray(im.crop((c[0] - R, c[1] - R, c[0] + R, c[1] + R)), dtype=np.int16)
    yy, xx = np.mgrid[0:2 * R, 0:2 * R]
    inside = np.hypot(xx - R, yy - R) <= LIMIT
    return (a[:, :, 1] > THR) & (a[:, :, 1] - a[:, :, 0] > 25) & (a[:, :, 1] - a[:, :, 2] > 20) & inside


REFG = [grid("_an/a%03d.png" % (29 + k), RC) for k in range(5)]
BASER = grid("_an/a001.png", RC)
BASEO = grid(U + "/seq_08.png", OC)


def bbox(m):
    ys, xs = np.nonzero(m)
    if not len(xs):
        return (0, 0)
    return (int(xs.max() - xs.min() + 1), int(ys.max() - ys.min() + 1))


def best_iou(a, b):
    bi = 0.0
    for dx in range(-MAXSHIFT, MAXSHIFT + 1):
        for dy in range(-MAXSHIFT, MAXSHIFT + 1):
            s = np.roll(np.roll(b, dy, axis=0), dx, axis=1)
            u = (a | s).sum()
            if u:
                bi = max(bi, (a & s).sum() / u)
    return bi


def patch(vals):
    s = io.open(SRC, encoding="utf-8").read()
    names = ("GROW_START", "GROW_PEAK", "GROW_END", "GROW_WIDEN", "GROW_TIP_BULGE",
             "PIECE_SCALE", "PIECE_SCALE_Y")
    for name, val in zip(names, vals):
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
    (1.04, 0.98),   # 现状（对照）
    (1.04, 1.04),
    (1.06, 1.04),
    (1.06, 1.08),
    (1.10, 1.08),
    (1.02, 1.06),
]


def main():
    combos = COMBOS if len(sys.argv) != 3 else [(float(sys.argv[1]), float(sys.argv[2]))]
    shutil.copyfile(SRC, BAK)
    res = []
    try:
        for S, SY in combos:
            patch(BASE_GROW + (S, SY))
            if not shoot():
                print("!! 截图失败 S=%.2f SY=%.2f" % (S, SY))
                continue
            tot, err = 0.0, 0
            rows = []
            for k in range(5):
                r = REFG[k] & ~BASER
                o = grid(U + "/seq_%02d.png" % k, OC) & ~BASEO
                v = best_iou(r, o)
                tot += v
                rb, ob = bbox(r), bbox(o)
                err += abs(rb[0] - ob[0]) + abs(rb[1] - ob[1])
                rows.append((k, v, int(r.sum()), int(o.sum()), rb, ob))
            avg = tot / 5
            res.append((avg, -err, S, SY))
            print("S=%.2f SY=%.2f  IoU %.4f  bbox误差 %d" % (S, SY, avg, err))
            for k, v, nr, no, rb, ob in rows:
                print("    f%d IoU %.3f 像素%4d/%4d bbox %dx%d vs %dx%d" % (k, v, nr, no, rb[0], rb[1], ob[0], ob[1]))
    finally:
        shutil.copyfile(BAK, SRC)
        os.remove(BAK)
        print("\n已还原 click_marker.gd")
    res.sort(key=lambda x: (-x[0], -x[1]))
    print("\n=== 排名 ===")
    for avg, negerr, S, SY in res:
        print("  IoU %.4f  bbox误差 %d   S=%.2f SY=%.2f" % (avg, -negerr, S, SY))


if __name__ == "__main__":
    main()

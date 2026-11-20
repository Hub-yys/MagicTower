"""第四轮扫描：生长曲线**上升段的指数**。

第三轮把尺度修正后（IoU 0.588→0.604，bbox 误差 21→5），剩下的偏差集中在**中段**：

    帧    REF 像素   /f0     OUR 像素   /f0
    f0     796      1.00      866      1.00
    f1    1022      1.28     1246      1.44   ← 我们早长了
    f2    1141      1.43     1472      1.70   ← 我们早长了
    f3    1286      1.62     1482      1.71
    f4    1268      1.59     1306      1.51   ← 我们掉下去了

参考是一条近乎线性的「一直长、到末帧停住」；我们是「前半段猛长、后半段回弹」。
`grow_amount()` 上升段写的是 `1 - (1-u)^1.94`，u 小的时候这条曲线斜率 1.94，
比线性快一倍 —— 这就是 f1/f2 超前的原因。本轮只扫这个指数。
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


def best_iou(a, b):
    bi = 0.0
    for dx in range(-MAXSHIFT, MAXSHIFT + 1):
        for dy in range(-MAXSHIFT, MAXSHIFT + 1):
            s = np.roll(np.roll(b, dy, axis=0), dx, axis=1)
            u = (a | s).sum()
            if u:
                bi = max(bi, (a & s).sum() / u)
    return bi


def patch(rise, fall):
    s = io.open(SRC, encoding="utf-8").read()
    s, n1 = re.subn(r"1\.0 - pow\(1\.0 - u, [\d.]+\)", "1.0 - pow(1.0 - u, %.2f)" % rise, s, count=1)
    s, n2 = re.subn(r"1\.0 - pow\(1\.0 - v, [\d.]+\)", "1.0 - pow(1.0 - v, %.2f)" % fall, s, count=1)
    assert n1 == 1 and n2 == 1, (n1, n2)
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


COMBOS = [(1.94, 1.40), (1.20, 1.40), (0.90, 1.40), (1.20, 0.60), (0.90, 0.60), (1.50, 0.80)]


def main():
    combos = COMBOS if len(sys.argv) != 3 else [(float(sys.argv[1]), float(sys.argv[2]))]
    shutil.copyfile(SRC, BAK)
    res = []
    try:
        for rise, fall in combos:
            patch(rise, fall)
            if not shoot():
                print("!! 截图失败 rise=%.2f fall=%.2f" % (rise, fall))
                continue
            tot, rows = 0.0, []
            for k in range(5):
                r = REFG[k] & ~BASER
                o = grid(U + "/seq_%02d.png" % k, OC) & ~BASEO
                v = best_iou(r, o)
                tot += v
                rows.append((k, v, int(r.sum()), int(o.sum())))
            avg = tot / 5
            res.append((avg, rise, fall))
            print("rise=%.2f fall=%.2f  →  IoU %.4f" % (rise, fall, avg))
            for k, v, nr, no in rows:
                print("    f%d IoU %.3f  像素 %4d/%4d" % (k, v, nr, no))
    finally:
        shutil.copyfile(BAK, SRC)
        os.remove(BAK)
        print("\n已还原 click_marker.gd")
    res.sort(key=lambda x: -x[0])
    print("\n=== 排名 ===")
    for avg, rise, fall in res:
        print("  %.4f  rise=%.2f fall=%.2f" % (avg, rise, fall))


if __name__ == "__main__":
    main()

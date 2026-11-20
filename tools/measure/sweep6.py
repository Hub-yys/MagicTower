"""第六轮扫描：`GROW_THIN`（生长时的收窄系数）。

第五轮（峰值位置/大小）全部不如现状，说明曲线形状已经对；差的是**宽高比**：
离线重放量出 P_ARR 从 g=1 到 g=2 是 L 32.5→63.7（2.0×）而 W 23.8→24.8（1.04×），
参考却是 L 2.5× / W 1.00×。这一轮只扫收窄系数，看掩码 IoU 会不会跟着涨。
"""
import io
import os
import re
import shutil
import subprocess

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


def patch(thin, widen):
    s = io.open(SRC, encoding="utf-8").read()
    s, n1 = re.subn(r"^const GROW_THIN := [\d.]+", "const GROW_THIN := %.3f" % thin, s, count=1, flags=re.M)
    s, n2 = re.subn(r"^const GROW_WIDEN := [\d.]+", "const GROW_WIDEN := %.3f" % widen, s, count=1, flags=re.M)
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


COMBOS = [(0.80, 0.25), (0.90, 0.25), (0.92, 0.18), (1.00, 0.25)]


def main():
    shutil.copyfile(SRC, BAK)
    res = []
    try:
        for thin, widen in COMBOS:
            patch(thin, widen)
            if not shoot():
                print("!! 截图失败 thin=%.2f" % thin)
                continue
            tot, rows = 0.0, []
            for k in range(5):
                r = REFG[k] & ~BASER
                o = grid(U + "/seq_%02d.png" % k, OC) & ~BASEO
                v = best_iou(r, o)
                tot += v
                rows.append((k, v, int(r.sum()), int(o.sum())))
            print("thin=%.2f widen=%.2f  →  IoU %.4f" % (thin, widen, tot / 5))
            for k, v, nr, no in rows:
                print("    f%d IoU %.3f 像素 %4d/%4d" % (k, v, nr, no))
            res.append((tot / 5, thin, widen))
    finally:
        shutil.copyfile(BAK, SRC)
        os.remove(BAK)
        print("\n已还原 click_marker.gd")
    res.sort(key=lambda x: -x[0])
    print("\n=== 排名 ===")
    for avg, thin, widen in res:
        print("  %.4f thin=%.2f widen=%.2f" % (avg, thin, widen))


if __name__ == "__main__":
    main()

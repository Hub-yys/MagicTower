"""扫 `ASSEMBLE_SPREAD` × `ASSEMBLE_SCALE0`（**椭圆剔除**口径，第三次修正判分）。

前一版（`sweep_spread.py`）用圆环带剔环，把椭圆环的上下两段算成了箭头，
于是"我们总像素多 84%"这个结论是假的。换成椭圆归一化半径剔除后：

    REF a026 f0（椭圆剔除）  0  0  0  64 191 153  73   合计 481
    OUR tl00（同上）         0  3 66 113 215  68   0   合计 465

总量已经对上了（465 vs 481），差的是**形状**：参考的峰在 28-46、
56-70 还有 73（那是四支箭的尾端），我们的峰在 36-46、56-70 是 0。

⇒ 参考 f0 的碎片是「细长、朝外」的；我们的是「短粗、居中」的。
这一轮扫的就是这两个参数，判分用六档分布的 L1 距离（归一化后）。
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
U = ".appdata/Godot/app_userdata/\u6df1\u7761\u9b54\u5854 DeepSea Tower".replace("\u6df1\u7761", "\u6df1\u6d77")
OC = (1194, 706)
V = 1.1157
BINS = [(0, 16), (16, 28), (28, 40), (40, 54), (54, 70), (70, 90), (90, 120)]
REF = np.array([0, 0, 154, 225, 71, 449, 134], dtype=float)


def hist(path, rx, ry, q_tol=0.24, rmax=150):
    a = np.asarray(Image.open(path).convert("RGB"), dtype=np.float64)
    H, W, _ = a.shape
    yy, xx = np.mgrid[0:H, 0:W]
    dx = (xx - OC[0]).astype(float)
    dy = (yy - OC[1]).astype(float)
    rr = np.hypot(dx, dy)
    q = np.sqrt((dx / rx) ** 2 + (dy / ry) ** 2)
    m = (a[:, :, 1] > 140) & (a[:, :, 1] - a[:, :, 0] > 40) & (a[:, :, 1] - a[:, :, 2] > 35)
    m = m & (rr < rmax) & (np.abs(q - 1.0) > q_tol)
    return np.array([int((m & (rr >= lo) & (rr < hi)).sum()) for lo, hi in BINS], dtype=float)


def set_pair(spread, scale0):
    s = io.open(SRC, encoding="utf-8").read()
    s, n1 = re.subn(r"^const ASSEMBLE_SPREAD := [\d.]+", "const ASSEMBLE_SPREAD := %.2f" % spread,
                    s, count=1, flags=re.M)
    s, n2 = re.subn(r"^const ASSEMBLE_SCALE0 := [\d.]+", "const ASSEMBLE_SCALE0 := %.2f" % scale0,
                    s, count=1, flags=re.M)
    assert n1 == 1 and n2 == 1, (n1, n2)
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)


def shoot():
    probe = os.path.join(PROJ, U, "tl_00.png")
    before = os.path.getmtime(probe) if os.path.exists(probe) else 0.0
    env = dict(os.environ, APPDATA=os.path.join(PROJ, ".appdata"))
    p = subprocess.run([GODOT, "--path", ".", "--script", "res://tools/shot_click_timeline.gd",
                        "--resolution", "2400x1350", "--quit-after", "3000"],
                       cwd=PROJ, env=env, capture_output=True, timeout=300)
    if "TL_RESULT=PASS" not in (p.stdout or b"").decode("utf-8", "replace"):
        return False
    return os.path.getmtime(probe) > before


COMBOS = [(1.15, 0.88), (0.60, 1.30), (0.30, 1.30), (0.60, 1.00), (0.00, 1.30), (0.90, 1.55)]


def main():
    shutil.copyfile(SRC, BAK)
    rows = []
    try:
        for sp, sc in COMBOS:
            set_pair(sp, sc)
            if not shoot():
                print("!! 失败 %.2f/%.2f" % (sp, sc))
                continue
            h = hist(os.path.join(PROJ, U, "tl_00.png"), 74.0 * V, 74.0 * 0.77 * V)
            tot = h.sum()
            shp = float(np.abs(h / max(1.0, tot) - REF / REF.sum()).sum())
            rows.append((shp, sp, sc, tot, h))
            print("spread=%.2f scale0=%.2f  总 %4.0f (参考 481)  形状L1 %.3f" % (sp, sc, tot, shp))
            print("      %s" % " ".join("%5d" % v for v in h.astype(int)))
    finally:
        shutil.copyfile(BAK, SRC)
        os.remove(BAK)
        print("\n已还原 click_marker.gd")
    rows.sort()
    print("\n参考 %s  合计 481" % (" ".join("%5d" % v for v in REF.astype(int))))
    print("=== 排名（形状 L1，越小越好）===")
    for shp, sp, sc, tot, _ in rows:
        print("  %.3f  spread=%.2f scale0=%.2f  总 %4.0f" % (shp, sp, sc, tot))


if __name__ == "__main__":
    main()

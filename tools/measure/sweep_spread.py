"""扫 `ASSEMBLE_SPREAD` × `ASSEMBLE_SCALE0`：点击那一帧碎片该多大、多散。

## 现状（`arrow_radial.py`，环带外，6~8px 一档）

```
档位        0-12  12-20 20-28 28-36 36-46 46-56 56-70   合计
REF a026 f0    0     0     0    64   191   153   239    647
OUR tl00       0     3    18    13    25    81  1048   2317
```

两个数都不对：
1. **总量 2317 vs 647** —— 我们大了 3.5 倍。参考 f0 的碎片是**很小的**。
2. **几乎全在 56-70 档（1048）** —— 我们的碎片被推得**太远**。

`ASSEMBLE_SPREAD=1.15` 的语义是「沿径向多站自身半径的 1.15 倍」，
也就是把碎片推到两倍多远。参考并不这么干：它 f0 的峰值在 36-46（191），
说明碎片就在**原位附近**，只是**很小**。

## 判分

`score = |总像素/647 - 1| + |内圈占比-0| + |pearson(六档分布, 参考六档)|`
越小越好。这里主要看前两项，分布形状做参考。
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
OC = (1194, 706)
BINS = [(0, 12), (12, 20), (20, 28), (28, 36), (36, 46), (46, 56), (56, 70)]
# 参考 a026 f0（环半径 74 ref px，剔除 |r-74|>11 后）
REF = np.array([0, 0, 0, 64, 191, 153, 239], dtype=float)


def hist(path, rmax=80):
    a = np.asarray(Image.open(path).convert("RGB"), dtype=np.float64)
    H, W, _ = a.shape
    yy, xx = np.mgrid[0:H, 0:W]
    rr = np.hypot(xx - OC[0], yy - OC[1])
    m = (a[:, :, 1] > 140) & (a[:, :, 1] - a[:, :, 0] > 40) & (a[:, :, 1] - a[:, :, 2] > 35) & (rr < rmax)
    # 剔除环带（此刻环半径 74 node-local × view_scale）
    m = m & (np.abs(rr - 74 * 1.1157) > 12)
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


COMBOS = [(1.15, 0.88), (0.45, 0.60), (0.25, 0.50), (0.10, 0.45), (0.00, 0.40), (0.30, 0.70)]


def main():
    shutil.copyfile(SRC, BAK)
    rows = []
    try:
        for sp, sc in COMBOS:
            set_pair(sp, sc)
            if not shoot():
                print("!! 截图失败 spread=%.2f scale0=%.2f" % (sp, sc))
                continue
            h = hist(os.path.join(PROJ, U, "tl_00.png"))
            tot = h.sum()
            ref_tot = REF.sum()
            # 内圈占比（参考 0）
            inner = (h[0] + h[1] + h[2]) / tot if tot else 1.0
            # 分布形状（归一化后的 L1）
            shp = float(np.abs(h / max(1, tot) - REF / ref_tot).sum()) if tot else 9.0
            score = abs(tot / ref_tot - 1.0) + inner * 2.0 + shp
            rows.append((score, sp, sc, tot, inner, shp))
            print("spread=%.2f scale0=%.2f  总像素 %4.0f (参考 %d, %+3.0f%%)  内圈 %4.1f%%  形状L1 %.3f  score %.3f"
                  % (sp, sc, tot, int(ref_tot), 100 * (tot / ref_tot - 1), 100 * inner, shp, score))
            print("      %s" % " ".join("%5d" % v for v in h.astype(int)))
    finally:
        shutil.copyfile(BAK, SRC)
        os.remove(BAK)
        print("\n已还原 click_marker.gd")
    rows.sort()
    print("\n参考分布      %s  合计 %d" % (" ".join("%5d" % v for v in REF.astype(int)), int(ref_tot := REF.sum())))
    print("=== 排名（越小越好）===")
    for score, sp, sc, tot, inner, shp in rows:
        print("  %.3f  spread=%.2f scale0=%.2f  总 %4.0f  内圈 %4.1f%%  形状 %.3f"
              % (score, sp, sc, tot, 100 * inner, shp))


if __name__ == "__main__":
    main()

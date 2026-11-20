"""扫 `GROW_START`：点击那一帧箭应该有多长。

## 为什么要单独扫这一个

`arrow_radial.py` 的实测（点击帧 = t=0，环带剔除，6~8px 一档）：

```
档位        0-12  12-20 20-28 28-36 36-46 46-56 56-70
REF a026 f0    0     0     0    64   191   153   239   ← 28px 以内**一个绿像素都没有**
OUR tl00       0     3    18    16    94   150  1175
```

参考在点击帧只有**外圈**一截（28~46），中心完全是空的 —— 那是"四支箭刚露出一点尖"。
我们的 `GROW_START=0.58` 意味着箭身一上来就是最终长度的 58%，所以中心已经有东西了。

`docs/FIXES.md` 里 `_axis.py` 的旧实测也支持这个：参考五帧 L 是 24→61，
f0 的 24/61 = **0.39**，不是 0.58。

## 怎么判分

用「径向档位分布的卡方距离」而不是 IoU：IoU 对"中心空了没有"不敏感
（中心那点像素在整幅里占比很小），而这里要判的恰恰是**中心**。

评分：把 0-12 / 12-20 / 20-28 三档的面积合计（"内圈占比"）与参考比。
参考 f0 的内圈占比 = 0/647 = 0.00；f1 = 263/915 = 0.29。
目标：我们 t=0 的内圈占比 < 0.10。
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
BINS = [(0, 16), (16, 28), (28, 40), (40, 54), (54, 70), (70, 90), (90, 120)]


def hist(path, rmax=150):
    a = np.asarray(Image.open(path).convert("RGB"), dtype=np.float64)
    H, W, _ = a.shape
    yy, xx = np.mgrid[0:H, 0:W]
    rr = np.hypot(xx - OC[0], yy - OC[1])
    q = np.sqrt(((xx - OC[0]) / (74.0 * 1.1157)) ** 2 + ((yy - OC[1]) / (74.0 * 0.77 * 1.1157)) ** 2)
    m = (a[:, :, 1] > 140) & (a[:, :, 1] - a[:, :, 0] > 40) & (a[:, :, 1] - a[:, :, 2] > 35)
    m = m & (rr < rmax) & (np.abs(q - 1.0) > 0.24)
    return [int((m & (rr >= lo) & (rr < hi)).sum()) for lo, hi in BINS]


def set_const(name, val):
    s = io.open(SRC, encoding="utf-8").read()
    s, n = re.subn(r"^const %s := [\d.]+" % name, "const %s := %.3f" % (name, val), s, count=1, flags=re.M)
    assert n == 1, name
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


def inner_frac(h):
    tot = sum(h)
    return (h[0] + h[1] + h[2]) / float(tot) if tot else 0.0


COMBOS = [0.58, 0.45, 0.32, 0.20, 0.10]


def main():
    shutil.copyfile(SRC, BAK)
    rows = []
    try:
        for g in COMBOS:
            set_const("GROW_START", g)
            if not shoot():
                print("!! 截图失败 GROW_START=%.2f" % g)
                continue
            h0 = hist(os.path.join(PROJ, U, "tl_00.png"))
            h1 = hist(os.path.join(PROJ, U, "tl_01.png"))
            h2 = hist(os.path.join(PROJ, U, "tl_02.png"))
            print("GROW_START=%.2f" % g)
            print("   t=0.000 n=%4d  %s" % (sum(h0), " ".join("%5d" % v for v in h0)))
            print("   t=0.033 n=%4d  %s" % (sum(h1), " ".join("%5d" % v for v in h1)))
            print("   t=0.067 n=%4d  %s" % (sum(h2), " ".join("%5d" % v for v in h2)))
            rows.append((g, inner_frac(h0), sum(h0)))
    finally:
        shutil.copyfile(BAK, SRC)
        os.remove(BAK)
        print("\n已还原 click_marker.gd")
    print("\n参考 a026 f0:   0    0  154  225   71  449  134  n=1033")
    print("参考 a029 f3:  20  281  502   46    0    0    0  n= 849")
    for g, f, n in rows:
        print("  GROW_START=%.2f  总像素 %4d" % (g, n))


if __name__ == "__main__":
    main()

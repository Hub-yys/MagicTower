# -*- coding: utf-8 -*-
"""M7 负向验证：把 `GROW_THIN` 改回 1.00（等于没有收窄）后 M7 必须变红。

为什么单独做：M 组的判据历史上出现过两次「恒真」——
  · M4 曾写成「峰值时 rmin 更小」但用 `g0` 与 `gp` 取值时窗口选错，两边都读到 0；
  · J16 曾因色表本身单调而恒成立，两种实现都能通过。
一条永远绿的断言比没有断言更坏：它让人以为已经守住了。
"""
import io
import re
import subprocess

P = "D:/AI WorkSpace/DeepseekSpace/MagicTower/scripts/ui/click_marker.gd"
GODOT = "D:/Godot 4.7/Godot_v4.7.2-stable_win64_console.exe"
PROJ = "D:/AI WorkSpace/DeepseekSpace/MagicTower"
ENV = {"APPDATA": PROJ + "/.appdata"}

import os
env = dict(os.environ, **ENV)


def run():
    p = subprocess.run([GODOT, "--headless", "--path", ".", "--script", "res://tools/verify_cursor.gd",
                        "--quit-after", "900"], cwd=PROJ, env=env, capture_output=True, timeout=300)
    out = (p.stdout or b"").decode("utf-8", "replace")
    m7 = [l for l in out.split("\n") if "M7" in l]
    res = [l for l in out.split("\n") if "CURSOR_RESULT" in l]
    return (m7[0].strip() if m7 else "(M7 未输出)"), (res[0].strip() if res else "(无结果)")


s0 = io.open(P, encoding="utf-8").read()
m7, res = run()
print("基线  GROW_THIN=0.80 :", res)
print("      ", m7)

try:
    s1, n = re.subn(r"^const GROW_THIN := [\d.]+", "const GROW_THIN := 1.00", s0, count=1, flags=re.M)
    assert n == 1
    io.open(P, "w", encoding="utf-8", newline="").write(s1)
    m7b, resb = run()
    print("\n负向  GROW_THIN=1.00 :", resb)
    print("      ", m7b)
    print("\n判定:", "OK —— 负向确实变红" if "FAIL" in resb or "fails=0" not in resb else "★ 假绿！M7 没抓住")
finally:
    io.open(P, "w", encoding="utf-8", newline="").write(s0)
    print("\n已还原 GROW_THIN")

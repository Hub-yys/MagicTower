# -*- coding: utf-8 -*-
"""检查十层墙骨架两两相似度（Hamming 距离），找出"看起来一样"的层对。

`verify_map_playability.gd` 只查"有多少种不同骨架"，够不上"是否真的不同" ——
两层的骨架可以只差 1 格，仍算不同种，但玩家看起来就是同一张图。

这里给出**相似度矩阵**，要求任意两层相似度 < 90%。
"""
import io
import re

SRC = "src/level_data.cpp"
s = io.open(SRC, encoding="utf-8").read()
block = s.split("kFloorAscii[MAX_FLOOR][MAP_H] = {", 1)[1].split("\n};", 1)[0]
rows = re.findall(r'"([^"]{11})"', block)
layers = [rows[i * 11:(i + 1) * 11] for i in range(len(rows) // 11)]

sigs = []
for layer in layers:
    sigs.append("".join("#" if ch == "#" else "." for row in layer for ch in row))

print("=== 墙骨架两两相似度（>90%% 视为雷同）===")
n = len(sigs)
worst = 0.0
bad = []
for i in range(n):
    for j in range(i + 1, n):
        same = sum(1 for a, b in zip(sigs[i], sigs[j]) if a == b)
        pct = 100.0 * same / len(sigs[i])
        if pct > worst:
            worst = pct
        if pct >= 90.0:
            bad.append((i + 1, j + 1, pct))
        for k in range(i, j):
            pass
# 打印矩阵的一角（只打显著高的）
if bad:
    for a, b, p in sorted(bad, key=lambda t: -t[2]):
        print("  F%-2d ~ F%-2d  相似度 %.1f%%  ← 雷同" % (a, b, p))
else:
    print("  没有雷同对")
print("  最高相似度 %.1f%%" % worst)

print()
print("=== 每层骨架（# 为墙）===")
for i, layer in enumerate(layers):
    print("F%d:" % (i + 1))
    for row in layer:
        print("   " + "".join("#" if ch == "#" else "." for ch in row))

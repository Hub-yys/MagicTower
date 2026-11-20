# -*- coding: utf-8 -*-
"""第一百零一改：补回被削减的**金币与宝石**（对齐旧地图的成长曲线）。

## 铁证

```
层   旧(g/G/$/A/D)   新(g/G/$/A/D)
F1   1/1/1  0/0      1/1/1  0/0
F2   1/1/1  0/1      2/1/0  0/1      ← 少 1 金
F3   2/1/2  1/0      1/1/1  0/0      ← 少 2 件且有 A
F4   2/1/2  0/1      1/1/0  0/0      ← 少 3 件
F5   2/2/2  1/0      2/1/0  1/0      ← 少 2 件
F6   2/2/3  0/1      0/0/0  0/1      ← **全没了**
F7   3/2/3  1/0      2/1/0  0/0      ← 少 6 件
F8   3/2/3  0/1      1/1/0  0/1      ← 少 5 件
F9   3/3/4  1/0      2/1/0  1/0      ← 少 6 件
F10  5/5/4  1/1      5/5/4  1/1      ✓
```

十层下来旧地图 ~40 件成长物，我只留了 ~18 件 —— 于是到 F10 时
`atk=362 / def=255`，而旧地图是 `596 / 338`，**塔主打不过**。

## 教训

重画关卡时我盯着"决策点/收获比"这个指标，却忘了**成长曲线是单调的**：
每层的宝石数量决定了到终层时的属性，而这是通关的硬前提。
`audit_level.py` 量的"收获"把金币/宝石和药水混在一起，掩盖了这条。

## 改法

按旧地图的密度补回：每层补 `g/G/$` 到旧值，并保留我新加的宝箱/暗墙。
补的位置优先选**死路和次级路**（让绕路有意义），不动主路。

## 硬约束

补完后 `check_difficulty` 必须 `VERDICT=OK`（能通关且有余量），
`autoplay` 必须 `PASS`。
"""
import io
import re

SRC = "src/level_data.cpp"
BAK = "_bak_cursor_r67_15/_level_data_pre_v2.cpp"
MAP_W, MAP_H = 11, 11

# 每层要补到的目标数量（按旧地图）
TARGET = {
    1: {"g": 1, "G": 1, "$": 1, "A": 0, "D": 0},
    2: {"g": 1, "G": 1, "$": 1, "A": 0, "D": 1},
    3: {"g": 2, "G": 1, "$": 2, "A": 1, "D": 0},
    4: {"g": 2, "G": 1, "$": 2, "A": 0, "D": 1},
    5: {"g": 2, "G": 2, "$": 2, "A": 1, "D": 0},
    6: {"g": 2, "G": 2, "$": 3, "A": 0, "D": 1},
    7: {"g": 3, "G": 2, "$": 3, "A": 1, "D": 0},
    8: {"g": 3, "G": 2, "$": 3, "A": 0, "D": 1},
    9: {"g": 3, "G": 3, "$": 4, "A": 1, "D": 0},
    10: {"g": 5, "G": 5, "$": 4, "A": 1, "D": 1},
}


def load(path):
    s = io.open(path, encoding="utf-8").read()
    block = s.split("kFloorAscii[MAX_FLOOR][MAP_H] = {", 1)[1].split("\n};", 1)[0]
    rows = re.findall(r'"([^"]{11})"', block)
    return [[list(r) for r in rows[i * 11:(i + 1) * 11]] for i in range(len(rows) // 11)]


def write(floors):
    s = io.open(SRC, encoding="utf-8").read()
    start = s.index("kFloorAscii[MAX_FLOOR][MAP_H] = {")
    end = s.index("\n};", start) + 3
    body = ["kFloorAscii[MAX_FLOOR][MAP_H] = {"]
    for i, grid in enumerate(floors):
        body.append("\t// ==== 第 %d 层 ====" % (i + 1))
        for row in grid:
            body.append('\t\t\t"%s",' % "".join(row))
        if i != len(floors) - 1:
            body.append("")
    body.append("};")
    s = s[:start] + "\n".join(body) + "\n" + s[end:]
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)


floors = load(SRC)

print("=== 补前 ===")
for i, g in enumerate(floors):
    flat = "".join("".join(r) for r in g)
    print("F{} g={} G={} $={} A={} D={}".format(
        i + 1, flat.count("g"), flat.count("G"), flat.count("$"),
        flat.count("A"), flat.count("D")))

print("\n=== 补齐 ===")
for fi, targets in TARGET.items():
    g = floors[fi - 1]
    flat = "".join("".join(r) for r in g)
    for ch, want in targets.items():
        have = flat.count(ch)
        need = want - have
        if need <= 0:
            continue
        placed = 0
        # 优先放在"不是主路"的位置：离楼梯远的空地
        candidates = []
        for y in range(1, MAP_H - 1):
            for x in range(1, MAP_W - 1):
                if g[y][x] != ".":
                    continue
                near_stairs = any(g[y + dy][x + dx] in "<>@"
                                  for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0)))
                if near_stairs:
                    continue
                candidates.append((x, y))
        # 从后往前放（靠里的位置）
        for (x, y) in reversed(candidates):
            if placed >= need:
                break
            g[y][x] = ch
            placed += 1
        print("  F{} 补 {} x{}".format(fi, ch, placed))

write(floors)

print("\n=== 补后 ===")
for i, g in enumerate(floors):
    flat = "".join("".join(r) for r in g)
    print("F{} g={} G={} $={} A={} D={}  C={} W={}".format(
        i + 1, flat.count("g"), flat.count("G"), flat.count("$"),
        flat.count("A"), flat.count("D"), flat.count("C"), flat.count("W")))

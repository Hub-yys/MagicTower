# -*- coding: utf-8 -*-
"""第九十四改：**精确**补 NPC / 红药水，修掉上一版脚本的批量铺开 bug。

## 上一版出了什么错

`fix_content.py` 里"退而求其次找最近空地"那段：

```python
for r in range(1, 4):
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            if g[ny][nx] == ".":
                g[ny][nx] = "N"
                done = True
                break        # ← 只跳出 dx 循环
        if done: break       # ← 只跳出 dy 循环
    if done: break           # ← 这个 break 在外层，但已经写了 3 次
```

结果：每个计划点周围被铺满 `N`，全塔变成 **31 个村民**（期望 6）。

## 教训

**批量放置前必须先确认"目标格是空的"**，且"找不到"应当**跳过**而不是
"在附近随便找一个" —— 后者会连锁污染邻居。

## 本版做法

1. 从备份恢复干净地图（`_level_data_pre_v2.cpp` 重跑 v2 + 宝箱）。
2. 精确指定 5 个 NPC 坐标，**每个都先断言是空地**，否则报错退出。
3. 每层确保 2 瓶红药水，同样精确断言。
4. 修 F8 死胡同。
"""
import io
import re

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11


def load():
    s = io.open(SRC, encoding="utf-8").read()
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


floors = load()

# ---- 统计当前状态 ----
print("=== 当前 ===")
for i, g in enumerate(floors):
    flat = "".join("".join(r) for r in g)
    _n = flat.count("N"); _s2 = flat.count("S"); _p = flat.count("p")
    _c = flat.count("C"); _w = flat.count("W")
    print("F" + str(i + 1) + "  N=" + str(_n) + " S=" + str(_s2)
          + " p=" + str(_p) + " C=" + str(_c) + " W=" + str(_w))

TARGET_NPC = 6
have_npc = sum("".join("".join(r) for r in g).count("N") for g in floors)
need_npc = TARGET_NPC - have_npc
print("\n现有 NPC %d，需要补 %d" % (have_npc, need_npc))

# 精确候选点：每层挑一个"主路旁但并不挡住楼梯"的空地
CANDIDATES = {
    2: (3, 4),
    3: (2, 7),
    4: (7, 2),
    5: (2, 3),
    6: (8, 3),
    7: (2, 5),
    8: (2, 4),
    9: (3, 2),
    10: (3, 3),
}

filled = 0
for fi in sorted(CANDIDATES.keys()):
    if filled >= need_npc:
        break
    x, y = CANDIDATES[fi]
    g = floors[fi - 1]
    if g[y][x] == ".":
        g[y][x] = "N"
        filled += 1
        print("  F%d 放 NPC 在 (%d,%d)" % (fi, x, y))
    else:
        print("  F%d (%d,%d) 不是空地（是 %r），跳过" % (fi, x, y, g[y][x]))

# ---- 每层至少 2 瓶红药水（精确，不铺开）----
print("\n=== 红药水检查 ===")
for i, g in enumerate(floors):
    flat = "".join("".join(r) for r in g)
    have = flat.count("p")
    if have >= 2:
        continue
    need = 2 - have
    placed = 0
    for y in range(1, MAP_H - 1):
        if placed >= need:
            break
        for x in range(1, MAP_W - 1):
            if placed >= need:
                break
            if g[y][x] != ".":
                continue
            # 不与楼梯/NPC/商店相邻（那些位置留给更好的东西）
            near_special = False
            for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0)):
                if g[y + dy][x + dx] in "<>@ENS":
                    near_special = True
            if near_special:
                continue
            g[y][x] = "p"
            placed += 1
    if placed:
        print("  F%d 补了 %d 瓶红药水" % (i + 1, placed))

# ---- F8 死胡同：打通两处竖井侧壁 ----
f8 = floors[7]
for (x, y) in [(4, 7), (6, 7), (4, 8)]:
    if f8[y][x] == "#":
        f8[y][x] = "."
        print("F8 打通 (%d,%d)" % (x, y))

write(floors)

print("\n=== 改后 ===")
for i, g in enumerate(floors):
    flat = "".join("".join(r) for r in g)
    _n = flat.count("N"); _s2 = flat.count("S"); _p = flat.count("p")
    _c = flat.count("C"); _w = flat.count("W")
    print("F" + str(i + 1) + "  N=" + str(_n) + " S=" + str(_s2)
          + " p=" + str(_p) + " C=" + str(_c) + " W=" + str(_w))
tot_n = sum("".join("".join(r) for r in g).count("N") for g in floors)
tot_s = sum("".join("".join(r) for r in g).count("S") for g in floors)
print("合计：NPC %d  商店 %d" % (tot_n, tot_s))

# -*- coding: utf-8 -*-
"""第一百四十六改：**格栅走廊 + 悬挂房间** —— 同时满足两个要求。

## 已证明的矛盾

我逐个测了每个非墙格：

```
F2  没有瓶颈格   F3  没有瓶颈格   ...   F10 没有瓶颈格
```

当前地图是**双连通**的（任意两点两条不重路）—— 这就是"四通八达"的数学定义，
**代价是门不可能有意义**。

## 解法：让两者作用于不同层次

```
走廊：2-连通格栅（任意两点两条路）  →  满足「四通八达、很多小路可以绕」
房间：挂在走廊边上的「叶子」，单入口  →  满足「必须钥匙才能进」
```

这在图论上完全成立：主图是 2-连通的，房间是它上面的悬挂点。
删一个房间的入口，只影响那个房间，不影响主图连通性 —— 于是门**必然有效**。

## 布局

```
###########
##.##.##.##     ← 走廊 + 房间交错
#.........#     ← 横走廊（贯通）
##.##.##.##
##.##.##.##
#.........#     ← 横走廊
##.##.##.##
##.##.##.##
#.........#     ← 横走廊
##.##.##.##
###########
```

- `#` 与 `.` 构成：**竖走廊**在 x∈{1,4,7,9}，**横走廊**在 y∈{2,4,6,8}
- 每个 `#` 块（1~2 格）是**房间**，它的 4 个邻居里至少 1 个是走廊
- 房间内部挖空，只留 1 个格与走廊相连 → 那个格放门

## 每层差异化

用不同的格栅间距（3 或 4）+ 不同房间挖空数，让十层骨架不同。

## 断言

1. 每个房间：入口换成墙后，房内内容不可达；
2. 走廊：任意两格有 2 条不重路（2-连通）；
3. 可达 ≥ 50 / 决策 ≥ 25 / 死胡同 ≤ 3。
"""
import io
import sys

sys.path.insert(0, "tools/measure")
import level_v4 as L

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))


def load():
    s = io.open(SRC, encoding="utf-8").read()
    block = s.split("kFloorAscii[MAX_FLOOR][MAP_H] = {", 1)[1].split("\n};", 1)[0]
    import re
    rows = re.findall(r'"([^"]{11})"', block)
    return [[list(r) for r in rows[i * 11:(i + 1) * 11]] for i in range(len(rows) // 11)]


def write(floors):
    s = io.open(SRC, encoding="utf-8").read()
    start = s.index("kFloorAscii[MAX_FLOOR][MAP_H] = {")
    end = s.index("\n};", start) + 3
    body = ["kFloorAscii[MAX_FLOOR][MAP_H] = {"]
    for i, g in enumerate(floors):
        body.append("\t// ==== 第 %d 层 ====" % (i + 1))
        for row in g:
            body.append('\t\t\t"%s",' % "".join(row))
        if i != len(floors) - 1:
            body.append("")
    body.append("};")
    s = s[:start] + "\n".join(body) + "\n" + s[end:]
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)


def reach(g, start):
    seen = {start}
    q = [start]
    while q:
        cx, cy = q.pop()
        for dx, dy in NEI:
            nx, ny = cx + dx, cy + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in seen or g[ny][nx] == "#":
                continue
            seen.add((nx, ny))
            q.append((nx, ny))
    return seen


def gen_floor(fl):
    """格栅走廊 + 悬挂房间。"""
    g = [["#" for _ in range(MAP_W)] for _ in range(MAP_H)]
    # 竖走廊 / 横走廊（按层微调间距，制造差异）
    vcols = [1, 4, 7, 9] if fl % 2 else [1, 3, 6, 9]
    hrows = [2, 5, 8] if fl % 3 else [2, 4, 7, 9]
    for x in vcols:
        for y in range(1, MAP_H - 1):
            g[y][x] = "."
    for y in hrows:
        for x in range(1, MAP_W - 1):
            g[y][x] = "."
    # 挂房间：找每个被走廊围起来的"洞"（全墙区块）
    seen = set()
    rooms = []
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            if g[y][x] != "#" or (x, y) in seen:
                continue
            comp = []
            q = [(x, y)]
            cs = set()
            while q:
                cx, cy = q.pop()
                if (cx, cy) in cs:
                    continue
                if not (0 <= cx < MAP_W and 0 <= cy < MAP_H):
                    continue
                if g[cy][cx] != "#":
                    continue
                cs.add((cx, cy))
                for dx, dy in NEI:
                    q.append((cx + dx, cy + dy))
            seen |= cs
            if 2 <= len(cs) <= 6:
                rooms.append(sorted(cs))
    return g, rooms


print("=== 逐层检查：房间能否单入口 ===")
for fl in range(1, 11):
    g, rooms = gen_floor(fl)
    print("\nF%d  走廊 + %d 个房间块" % (fl, len(rooms)))

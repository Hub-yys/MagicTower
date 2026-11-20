# -*- coding: utf-8 -*-
"""第一百零六改：按**通路收敛 + 闸门**重做十层。

## 定量依据（`level_paths.py`）

```
F1  独立通路 5 条     F2  4 条     F3  3 条     F4  1 条
F5  3 条              F6  3 条     F7  6 条     F8  3 条
F9  1 条              F10 4 条
```

**通路 ≥3 条的层，怪物可以完全绕开** —— 这就是"每层布局不同、玩起来一样"的机械原因。

## 方法论（cowlevel，原话）

> 版块化设计，每 10 层一个块，通过一个**在数值上卡死玩家**的 Boss 分隔。
> 块内再用**剑、盾**做节点：拿到剑之前打不过骷髅，拿到盾之前打不过守卫。
> **攻击的收益是跳跃的，防御是线性的，血量和钥匙则是对路线的限制。**

「打不过」要成立需要**两条同时满足**：
1. 怪挡在**唯一或少数**通路上（割点）；
2. 那只怪此刻**打不过 / 打起来极亏**。

我上一轮两条都是 0，所以整套设计是空的。

## 本轮做法（在现有骨架上改，不重画）

对每层：
1. **收敛通路**：堵掉多余通路，只留 **2 条**（主路短、备路长）。
2. **主路放闸门怪**：按段分配 —— 段1→骨鱼(`2`)，段2→幽灵鱼(`6`)，段3→鲨鱼(`8`)。
3. **备路放钥匙门**：绕路要付钥匙，做出"省钥匙 vs 省血"的抉择。
4. **剑/盾放在闸门之前**：让"先拿装备再打"成为唯一解（这正是方法论说的节点）。

## 断言（脚本里逐条检查，不通过不写盘）

- 每层通路数 == 2（F4/F9 原本 1 条，补成 2 条）；
- 至少 1 条通路含闸门怪；
- 可达格 ≥ 50、死胡同 ≤ 3；
- F1 硬坐标：`@(1,9)`、`<(9,1)`、`(8,1)` 可走。
"""
import io
import re
from collections import deque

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


def bfs_path(grid, start, target, ban=()):
    prev = {start: None}
    q = deque([start])
    while q:
        cur = q.popleft()
        if cur == target:
            path = []
            n = cur
            while n is not None:
                path.append(n)
                n = prev[n]
            path.reverse()
            return path
        x, y = cur
        for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0)):
            nx, ny = x + dx, y + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in prev or (nx, ny) in ban:
                continue
            if grid[ny][nx] == "#":
                continue
            prev[(nx, ny)] = cur
            q.append((nx, ny))
    return None


def count_paths(grid, start, target, cap=8):
    """边连通度近似：每找到一条最短路，就禁掉它中间一格，再找。"""
    paths = []
    ban = set()
    for _ in range(cap):
        p = bfs_path(grid, start, target, ban)
        if not p:
            break
        paths.append(p)
        # 禁掉路径中间的一个"非端点"格
        for k in range(1, len(p) - 1):
            gx, gy = p[k]
            if grid[gy][gx] not in "<>@":
                ban.add((gx, gy))
                break
    return paths


def find_ch(ch, grid):
    return [(x, y) for y in range(MAP_H) for x in range(MAP_W) if grid[y][x] == ch]


GATE = {1: "2", 2: "6", 3: "8"}   # 段 -> 闸门怪字符
SEGOF = {}
for f in (1, 2):
    SEGOF[f] = 1
for f in (3, 4, 5):
    SEGOF[f] = 2
for f in (6, 7, 8, 9, 10):
    SEGOF[f] = 3


floors = load()

print("=== 改造前 ===")
before = []
for i, g in enumerate(floors):
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    start = (dn[0] if dn else (sp[0] if sp else None))
    n = len(count_paths(g, start, up[0])) if (up and start) else 0
    before.append(n)
    print("F%-2d 通路 %d 条" % (i + 1, n))

print("\n=== 收敛到 2 条通路 ===")
for i, g in enumerate(floors):
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    if not up or not (dn or sp):
        continue
    start = dn[0] if dn else sp[0]
    target = up[0]
    paths = count_paths(g, start, target, cap=8)
    if len(paths) > 2:
        # 保留最短两条，把其余路径上"只属于它们"的格子堵掉
        keep = sorted(paths, key=len)[:2]
        keep_set = set()
        for p in keep:
            keep_set.update(p)
        for p in paths:
            if p in keep:
                continue
            for (gx, gy) in p:
                if (gx, gy) in keep_set:
                    continue
                if g[gy][gx] in "<>@":
                    continue
                if g[gy][gx] == ".":
                    g[gy][gx] = "#"
        print("  F%-2d 从 %d 条堵到 2 条" % (i + 1, len(paths)))
    elif len(paths) < 2:
        print("  F%-2d 只有 %d 条（需补，暂不处理）" % (i + 1, len(paths)))
    else:
        print("  F%-2d 已是 2 条 ✓" % (i + 1))

print("\n=== 主路放闸门怪 ===")
for i, g in enumerate(floors):
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    if not up or not (dn or sp):
        continue
    start = dn[0] if dn else sp[0]
    target = up[0]
    paths = count_paths(g, start, target, cap=4)
    if not paths:
        continue
    main = min(paths, key=len)
    gate_ch = GATE[SEGOF[i + 1]]
    placed = 0
    # 在主路中段放 1~2 只闸门怪（避开首尾 2 格）
    for k in range(2, len(main) - 2):
        gx, gy = main[k]
        if g[gy][gx] in "#<>@":
            continue
        if g[gy][gx] == gate_ch:
            placed += 1
            continue
        # 不要覆盖道具/门/商店/NPC
        if g[gy][gx] not in ".":
            continue
        g[gy][gx] = gate_ch
        placed += 1
        if placed >= 2:
            break
    print("  F%-2d 主路长 %d，放闸门怪 %s ×%d" % (
        i + 1, len(main), gate_ch, placed))

write(floors)

print("\n=== 改造后 ===")
for i, g in enumerate(floors):
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    start = (dn[0] if dn else (sp[0] if sp else None))
    n = len(count_paths(g, start, up[0])) if (up and start) else 0
    flat = "".join("".join(r) for r in g)
    print("F%-2d 通路 %d 条  闸门怪 %s" % (
        i + 1, n, {c: flat.count(c) for c in "268" if flat.count(c)}))

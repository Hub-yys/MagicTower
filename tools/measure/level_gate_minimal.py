# -*- coding: utf-8 -*-
"""第一百一十五改：**只做最小增量** —— 把现有怪挪到割点，其余一律不动。

## 前几版为什么越改越糟

统计我改出来的结果：

```
F1  怪物 1 只   ← 原来 3 只
F5  怪物 1 只   ← 原来 3 只
F6  怪物 1 只   ← 原来 3 只
```

原因是我写了 `for (gx,gy) in set1|set2: if is_mon: g[gx][gy]="."` ——
**把两条主路上的怪全清了**，然后再放 1~2 只。

但魔塔的核心是「**资源有限，必须谨慎安排打怪顺序**」（cowlevel 原文）。
把怪清空 = 把资源拿走 = 这层没内容了。

`check_difficulty` 的 `hp=100%`、`战斗=6` 就是这么来的：地图上没怪可打。

## 本轮铁律

**只做加法/移动，不做减法。**

1. 找出该层的**割点格**（去掉后上楼不可达的位置）；
2. 若割点上已经有怪 → 保持不动；
3. 若割点是空地 → 把**本层另一只怪挪过来**（数量不变）；
4. 本层没有可挪的怪 → 就加一只（总数 +1，不超过 5）；
5. **不删任何怪、不删任何道具、不改钥匙**。

## 门槛怎么做

割点上有怪 ⇒ 玩家必须打过它才能上楼 ⇒ 天然门槛。
怪的档位保持原样（每层一档是 `game_data.h` 标定好的），
**不调档位**——那套数值是迭代收敛出来的，动一处全崩。

这样每层的变化是**一只怪换个位置**，风险最小，但"挡路"这件事真的成立了。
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


def find_ch(ch, g):
    return [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == ch]


def is_mon(ch):
    return (ch.isdigit() and ch != "0") or ch in "acdefhijkl"


def reach(grid, start):
    seen = {start}
    q = deque([start])
    while q:
        x, y = q.popleft()
        for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0)):
            nx, ny = x + dx, y + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in seen:
                continue
            if grid[ny][nx] == "#":
                continue
            seen.add((nx, ny))
            q.append((nx, ny))
    return seen


def find_cut(grid, start, target):
    """找"去掉后上楼不可达"的格子（只考虑空地/怪/门）。"""
    cuts = []
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            ch = grid[y][x]
            if ch in "#<>@E":
                continue
            saved = grid[y][x]
            grid[y][x] = "#"
            still = target in reach(grid, start)
            grid[y][x] = saved
            if not still:
                cuts.append((x, y, ch))
    return cuts


floors = load()

print("=== 找割点（去掉后上楼不可达）===")
for i, g in enumerate(floors):
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    if not up or not (dn or sp):
        continue
    start = dn[0] if dn else sp[0]
    target = up[0]
    cuts = find_cut(g, start, target)
    mons = sum(1 for r in g for c in r if is_mon(c))
    print("F%-2d 割点 %2d 个：%s" % (
        i + 1, len(cuts),
        "、".join("(%d,%d)=%s" % c for c in cuts[:6]) if cuts else "**无**"))

print("\n=== 把一只怪挪到割点（不做减法）===")
for i, g in enumerate(floors):
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    if not up or not (dn or sp):
        continue
    start = dn[0] if dn else sp[0]
    target = up[0]
    cuts = find_cut(g, start, target)
    if not cuts:
        print("  F%-2d 无割点，跳过" % (i + 1))
        continue
    # 选一个"已经是怪"的割点 → 本来就在挡路，跳过
    already = [c for c in cuts if is_mon(c[2])]
    if already:
        print("  F%-2d 割点已有怪 %s，不需改" % (i + 1, already[0][0:2]))
        continue
    # 选一个"空地"割点，把本层一只"不在割点上"的怪挪过来
    empty_cuts = [c for c in cuts if c[2] == "."]
    movable = [(x, y) for y in range(MAP_H) for x in range(MAP_W)
               if is_mon(g[y][x]) and (x, y) not in [(c[0], c[1]) for c in cuts]]
    if not empty_cuts or not movable:
        print("  F%-2d 无空地割点或无可挪的怪，跳过" % (i + 1))
        continue
    tx, ty, _ = empty_cuts[0]
    sx, sy = movable[0]
    g[ty][tx] = g[sy][sx]
    g[sy][sx] = "."
    print("  F%-2d 把 '%s' 从 (%d,%d) 挪到割点 (%d,%d)" % (
        i + 1, g[ty][tx], sx, sy, tx, ty))

write(floors)

print("\n=== 复核：怪物数量必须不变 ===")
for i, g in enumerate(floors):
    mons = sum(1 for r in g for c in r if is_mon(c))
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    if not up or not (dn or sp):
        continue
    start = dn[0] if dn else sp[0]
    cuts = find_cut(g, start, up[0])
    covered = any(is_mon(c[2]) for c in cuts)
    print("F%-2d 怪物 %d 只  割点 %d 个  割点有怪=%s" % (
        i + 1, mons, len(cuts), covered))

# -*- coding: utf-8 -*-
"""第一百零八改：闸门怪必须放在**属性来源之后**。

## 为什么"没有合适的闸门怪"

```
F1  (1000/ 10/ 10)  **没有合适的**
F4  ( 859/114/ 69)  **没有合适的**
```

因为我把闸门放在**主路中段** —— 那一刻玩家的属性还是"进层时"的值，
而所有档位的怪在那个属性下都是"打不过"或"打了亏太多"。

**闸门怪只有两种下场**：太弱（没门槛）、太强（死锁）。中间那一档在
"进层属性"下根本不存在。

## 方法论怎么解决的

原文：

> 块内再用**剑、盾**做节点：拿到剑之前打不过骷髅，拿到盾之前打不过守卫。

关键在**顺序**：先拿到剑/盾 → 属性上涨 → 然后才遇到骷髅/守卫。
**闸门永远排在属性来源之后。**

我的摆法把顺序弄反了：闸门挡在最前面，玩家还没涨属性就撞上，
于是要么打不过（死锁），要么我把闸门调弱（没门槛）。

## 正确的每层节奏

```
进层 → [属性区] 宝石/剑/盾/药水（占主路前 60%）→ [闸门] 一只略强的怪 → 上楼
```

这样：
- 玩家**先涨属性**，闸门怪才"打得过但很痛"；
- 痛 ⇒ 玩家会想"能不能绕" ⇒ 备路才有意义；
- 备路要付钥匙/绕远 ⇒ 真正的抉择。

## 本脚本

把 F4~F10 的闸门怪从"主路中段"挪到**主路后 1/3**，
并把主路前段的怪全部清掉（让玩家能安全地吃属性）。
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


def bfs_path(grid, start, target):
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
            return path[::-1]
        x, y = cur
        for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0)):
            nx, ny = x + dx, y + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in prev or grid[ny][nx] == "#":
                continue
            prev[(nx, ny)] = cur
            q.append((nx, ny))
    return None


def find_ch(ch, g):
    return [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == ch]


floors = load()

# 闸门怪字符（沿用上一版分段的档位，但位置改到后段）
GATE_CH = {1: "2", 2: "6", 3: "8"}
SEGOF = {1: 1, 2: 1, 3: 2, 4: 2, 5: 2, 6: 3, 7: 3, 8: 3, 9: 3, 10: 3}

print("=== 重排：属性区在前，闸门在后 ===")
for i, g in enumerate(floors):
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    if not up or not (dn or sp):
        continue
    start = dn[0] if dn else sp[0]
    target = up[0]
    path = bfs_path(g, start, target)
    if not path:
        print("  F%-2d 无路径" % (i + 1))
        continue

    gate = GATE_CH[SEGOF[i + 1]]
    n = len(path)

    # ① 清掉主路上**前 60%** 的怪（让玩家先安全吃属性）
    cleared = 0
    for k in range(1, int(n * 0.60)):
        gx, gy = path[k]
        ch = g[gy][gx]
        if ch.isdigit() and ch != "0" or ch in "acdefhijkl":
            g[gy][gx] = "."
            cleared += 1

    # ② 在 60%~90% 区间放闸门怪（1~2 只）
    placed = 0
    for k in range(int(n * 0.60), int(n * 0.92)):
        if placed >= 2:
            break
        gx, gy = path[k]
        if g[gy][gx] != ".":
            continue
        g[gy][gx] = gate
        placed += 1

    print("  F%-2d 主路 %d 格：清怪 %d，后段放闸门 %s ×%d" % (
        i + 1, n, cleared, gate, placed))

write(floors)

print("\n=== 复核：主路上闸门的位置（应在前 60% 之后）===")
for i, g in enumerate(floors):
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    if not up or not (dn or sp):
        continue
    start = dn[0] if dn else sp[0]
    path = bfs_path(g, start, up[0])
    if not path:
        continue
    n = len(path)
    pos = []
    for k, (gx, gy) in enumerate(path):
        ch = g[gy][gx]
        if ch.isdigit() and ch != "0":
            pos.append("%.0f%%" % (100.0 * k / n))
    print("  F%-2d 闸门在 %s" % (i + 1, "、".join(pos) if pos else "无"))

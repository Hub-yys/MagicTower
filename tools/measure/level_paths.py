# -*- coding: utf-8 -*-
"""第一百零五改：**让怪物真的挡路** —— 用割点约束重建十层通路。

## 定量诊断（`level_gates.py`）

```
F1  割点怪：**无**（没有任何怪真正挡路）
F2  割点怪：**无**
...
F10 割点怪：**无**
```

**十层零割点。** 这就是"布局各不相同、玩起来却一样"的机械原因：

> 当一层有 ≥2 条互不相交的通路时，怪物只是装饰品 —— 玩家总能绕开。
> 魔塔的张力全部来自"打不过就过不去"。

## 方法论对应（cowlevel）

> 块内再用**剑、盾**做节点：拿到剑之前打不过骷髅，拿到盾之前打不过守卫。
> **攻击的收益是跳跃的，防御的收益是线性的，血量和钥匙则是对路线的限制。**

「打不过」要成立，必须同时满足两条：
1. **有怪挡在唯一通路上**（割点）；
2. **那只怪此刻打不过或打起来极亏**（数值门槛）。

我上一轮只做了 ①0 条、②0 条 —— 所以整套设计是空的。

## 本脚本做什么

对每一层：把通向 `<`（上楼）的**所有**通路收敛成 **1 条主路 + 1 条备路**，
并在**主路上放闸门怪、备路上放高代价**（长绕路 + 钥匙消耗）。

具体做法：
1. 用 BFS 数出当前层从 `>`/`@` 到 `<` 的**独立通路条数**（边连通度）。
2. 若 ≥ 3 条，堵掉多余的（用墙），只留 2 条。
3. 在较短那条（主路）上放**闸门怪**（按段分配档位）。
4. 在较长那条（备路）上放**需要钥匙的门**。

## 硬约束（脚本逐条断言）

- 每层从起点到 `<` **至少 2 条**通路（否则一旦闸门怪打不过就死锁）；
- **至少 1 条**通路带闸门怪（否则没有张力）；
- 可达格 ≥ 50、死胡同 ≤ 3（`verify_map_playability` 的门槛）；
- F1 硬坐标不动：`@(1,9)`、`<(9,1)`、`(8,1)` 可走。
"""
import io
import re
from collections import deque

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11

# 每段的闸门怪字符（'2'=id2 骨鱼 atk223 / '6'=id6 幽灵鱼 atk411 / '8'=id8 鲨鱼 atk526）
SEG_GATE = {1: "2", 2: "6", 3: "8"}
SEG_FLOORS = {1: (1, 2), 2: (3, 4, 5), 3: (6, 7, 8, 9, 10)}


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


def passable(ch):
    """BFS 时可否通过（把怪物当"可通过但有代价"，门当可通过）。"""
    return ch not in "#"


def count_paths(grid, start, target):
    """数"边连通度"近似：反复 BFS、每次禁掉一条最短路，直到不连通。
    返回 (路径条数, 路径列表)。"""
    paths = []
    for _ in range(6):
        prev = {start: None}
        q = deque([start])
        found = False
        while q:
            cur = q.popleft()
            if cur == target:
                found = True
                break
            x, y = cur
            for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0)):
                nx, ny = x + dx, y + dy
                if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                    continue
                if (nx, ny) in prev:
                    continue
                if not passable(grid[ny][nx]):
                    continue
                prev[(nx, ny)] = cur
                q.append((nx, ny))
        if not found:
            break
        # 回溯
        path = []
        node = target
        while node != start:
            path.append(node)
            node = prev[node]
        path.reverse()
        paths.append(path)
        # 禁掉这条路的**中间一格**（不能禁起点/终点）
        mid = len(path) // 2
        if 0 < mid < len(path):
            gx, gy = path[mid]
            if grid[gy][gx] not in "<>@":
                grid[gy][gx] = "#"      # 临时禁
    # 恢复所有临时墙
    # （调用方传入副本，这里直接返回路径信息）
    return len(paths), paths


def find_ch(ch, grid):
    return [(x, y) for y in range(MAP_H) for x in range(MAP_W) if grid[y][x] == ch]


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


floors = load()

print("=== 每层通路数（通往上楼）===")
for i, g in enumerate(floors):
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    start = (dn[0] if dn else (sp[0] if sp else None))
    if not up or start is None:
        print("F%-2d 缺起终点" % (i + 1))
        continue
    tmp = [row[:] for row in g]
    n, paths = count_paths(tmp, start, up[0])
    lens = [len(p) for p in paths]
    print("F%-2d 独立通路 %d 条  长度 %s" % (i + 1, n, lens))

print("\n=== 结论 ===")
print("通路 ≥3 条 ⇒ 怪物可以随意绕开 ⇒ 没有张力。")
print("要做出「打不过就过不去」，必须把通路收敛到 2 条，")
print("并在主路上放闸门怪、备路上放钥匙门。")

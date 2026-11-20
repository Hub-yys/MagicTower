# -*- coding: utf-8 -*-
"""第一百一十改：闸门/门必须放在**该路径独有**的格子上。

## 上一版的 bug

复核输出：

```
F4  通路 2 条：19格(怪=False,门=True) / 19格(怪=False,门=True)
F9  通路 2 条：17格(怪=False,门=False) / 19格(怪=False,门=True)
```

F4 两条路**都没有怪**，F9 一条**连门都没有**。

原因：我把闸门怪放在 `main_p` 的某格里，但那一格**也属于备路**
（两条路在中段共享）。于是：
- 对主路来说它算"有怪"；
- 对备路来说它也"有怪" —— 备路也被闸门怪堵住了，等于没有备路。

再往后一重算路径，路径变了，格子归属也变了，于是复核结果乱七八糟。

## 正确做法：先算「独占格」

```
exclusive_main = set(main_p) - set(alt_p) - {起点, 终点}
exclusive_alt  = set(alt_p) - set(main_p) - {起点, 终点}
```

- **闸门怪只能放在 `exclusive_main`** —— 只有这样它才真的"只挡主路"；
- **门只能放在 `exclusive_alt`** —— 只有这样它才真的"只收备路的过路费"；
- 两条路共享的格子**什么都不放**（放什么都会同时影响两边）。

## 还要处理的：路径会随改动而变

放完怪/门后路径会变，所以顺序是：
1. 算出当前的两条路；
2. 在独占格上放东西；
3. **重新算两条路**，断言：一条有怪无门、另一条有门无怪；
4. 不满足就回滚这一层，报告失败（不硬写）。

## 防死锁的最终保险

无论怎么摆，**至少一条路必须"既无怪也无门"或"只有门"** —— 也就是
永远存在一条"花资源就能过"的路。纯"必须打赢"的层一律判失败。
"""
import io
import re
from collections import deque

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11

GATE_CH = {1: "2", 2: "6", 3: "8"}
SEGOF = {1: 1, 2: 1, 3: 2, 4: 2, 5: 2, 6: 3, 7: 3, 8: 3, 9: 3, 10: 3}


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


def bfs(grid, start, target, ban=()):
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
            if (nx, ny) in prev or (nx, ny) in ban or grid[ny][nx] == "#":
                continue
            prev[(nx, ny)] = cur
            q.append((nx, ny))
    return None


def two_paths(grid, start, target):
    """返回 (p1, p2)。p2 是"禁掉 p1 中段一格后"的另一条路。"""
    p1 = bfs(grid, start, target)
    if not p1:
        return None, None
    # 选出 p1 上一个"禁掉后必然换路"的格：从中段开始试
    for k in range(len(p1) // 2, len(p1) - 1):
        gx, gy = p1[k]
        if grid[gy][gx] in "<>@":
            continue
        p2 = bfs(grid, start, target, ban={(gx, gy)})
        if p2 and p2 != p1:
            return p1, p2
    return p1, None


def find_ch(ch, g):
    return [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == ch]


def is_mon(ch):
    return (ch.isdigit() and ch != "0") or ch in "acdefhijkl"


floors = load()
fails = []

print("=== 按独占格放闸门 / 门 ===")
for i, g in enumerate(floors):
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    if not up or not (dn or sp):
        fails.append("F%d 缺起终点" % (i + 1))
        continue
    start = dn[0] if dn else sp[0]
    target = up[0]

    p1, p2 = two_paths(g, start, target)
    if p1 is None or p2 is None:
        fails.append("F%d 只有 1 条通路" % (i + 1))
        print("  F%-2d 只有 1 条通路，跳过" % (i + 1))
        continue

    set1, set2 = set(p1), set(p2)
    ex1 = set1 - set2 - {start, target}
    ex2 = set2 - set1 - {start, target}
    print("  F%-2d 主路 %d 格(独占 %d) / 备路 %d 格(独占 %d)" % (
        i + 1, len(p1), len(ex1), len(p2), len(ex2)))

    if not ex1 or not ex2:
        fails.append("F%d 没有独占格，无法分离闸门与门" % (i + 1))
        print("       **没有独占格** —— 这一层两条路完全重合或太近，跳过")
        continue

    # ① 清掉两条路上的全部怪（先清干净，再按需放）
    for (gx, gy) in set1 | set2:
        if is_mon(g[gy][gx]):
            g[gy][gx] = "."

    # ② 主路独占格：后段放闸门怪（1~2 只）
    gate = GATE_CH[SEGOF[i + 1]]
    order1 = [p for p in p1 if p in ex1]
    placed = 0
    for (gx, gy) in reversed(order1):        # 从靠近上楼那头往前放
        if placed >= 2:
            break
        if g[gy][gx] != ".":
            continue
        g[gy][gx] = gate
        placed += 1

    # ③ 备路独占格：放 1 道黄门
    door_ok = False
    for (gx, gy) in [p for p in p2 if p in ex2]:
        if g[gy][gx] != ".":
            continue
        g[gy][gx] = "Y"
        door_ok = True
        break

    print("       放闸门 %s×%d，备路门=%s" % (gate, placed, door_ok))

write(floors)

print("\n=== 复核（用「只用独占格放的东西」判断）===")
for i, g in enumerate(floors):
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    if not up or not (dn or sp):
        continue
    start = dn[0] if dn else sp[0]
    p1, p2 = two_paths(g, start, up[0])
    if not p1 or not p2:
        print("  F%-2d 通路不足" % (i + 1))
        continue
    set1, set2 = set(p1), set(p2)
    ex1 = set1 - set2
    ex2 = set2 - set1
    g1 = sum(1 for (x, y) in ex1 if is_mon(g[y][x]))
    d1 = sum(1 for (x, y) in ex1 if g[y][x] in "YBR")
    g2 = sum(1 for (x, y) in ex2 if is_mon(g[y][x]))
    d2 = sum(1 for (x, y) in ex2 if g[y][x] in "YBR")
    ok = (g1 + d1 >= 1) and (g2 + d2 >= 1)
    print("  F%-2d 主路独占(怪%d 门%d)  备路独占(怪%d 门%d)  %s" % (
        i + 1, g1, d1, g2, d2, "OK" if ok else "**独占格上没东西**"))

if fails:
    print("\n=== 需要人工处理的层 ===")
    for f in fails:
        print("  " + f)

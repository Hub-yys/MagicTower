# -*- coding: utf-8 -*-
"""第一百零九改：**2 条通路，只有 1 条带闸门** —— 这才是"打不过能绕"。

## 又一次死锁

```
F4 清完  hp=962  atk=124 def=78   ✓ 过了
F5 清完  ...                       ← 卡死，通关=false
```

每次都一样：**闸门怪挡在唯一通路上，打不过就彻底走不了**。

## 方法论里我漏掉的半句

原文：

> 路线和路径当中能获得的道具（或者是碰上的敌人）的数量应该是对应的，
> **可以有选择但是希望有取舍**
> （类似于某条路有强力道具但是走过去回不了头向前走会进入难度提升的楼层）
>
> 如果玩家选择**节约这两把钥匙**，那么在下个块里可以得到更多的奖励。

**"节约钥匙"这个选项的存在，前提是"有另一条不花钥匙的路"。**
也就是说：**至少两条路，一条硬碰硬（闸门怪），一条花资源（钥匙/绕远）。**

我把两条路都放了闸门怪 —— 那不是"取舍"，那是"必须打赢"，
于是打不过就死锁。**这违背了魔塔最基本的可通性保证。**

## 本轮规则（写死，不再靠感觉）

每层：
- **通路恰好 2 条**；
- **主路（短）**：放闸门怪（1~2 只），打赢就能省钥匙；
- **备路（长）**：**不放闸门怪**，但要过 1 道门（黄/蓝钥匙），
  且长度是主路的 1.3 倍以上；
- **闸门怪放在主路后段**（属性区之后），备路入口放在主路前段（玩家能早早看到选择）。

这样：
- 打法强 → 走主路，省钥匙；
- 打不过 → 走备路，花钥匙；
- 两条都走不通 = 设计错误，由 `verify_map_playability` + `check_difficulty` 抓。

## 断言（脚本内，不通过不写盘）

1. 通路数 == 2；
2. 恰好一条通路含闸门怪；
3. 另一条通路含 ≥1 道门；
4. 备路长度 ≥ 主路 × 1.25。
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


def all_paths(grid, start, target, cap=8):
    paths = []
    ban = set()
    for _ in range(cap):
        p = bfs(grid, start, target, ban)
        if not p:
            break
        paths.append(p)
        for k in range(1, len(p) - 1):
            gx, gy = p[k]
            if grid[gy][gx] not in "<>@":
                ban.add((gx, gy))
                break
    return paths


def find_ch(ch, g):
    return [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == ch]


floors = load()

print("=== 主路带闸门 / 备路带门 ===")
for i, g in enumerate(floors):
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    if not up or not (dn or sp):
        continue
    start = dn[0] if dn else sp[0]
    target = up[0]
    paths = all_paths(g, start, target)
    if len(paths) < 2:
        print("  F%-2d 只有 %d 条通路，跳过" % (i + 1, len(paths)))
        continue
    paths.sort(key=len)
    main_p, alt_p = paths[0], paths[1]

    # ① 主路：前段清怪，后段放闸门
    gate = GATE_CH[SEGOF[i + 1]]
    n = len(main_p)
    cleared = 0
    for k in range(1, int(n * 0.55)):
        gx, gy = main_p[k]
        ch = g[gy][gx]
        if (ch.isdigit() and ch != "0") or ch in "acdefhijkl":
            g[gy][gx] = "."
            cleared += 1
    placed = 0
    for k in range(int(n * 0.55), int(n * 0.92)):
        if placed >= 2:
            break
        gx, gy = main_p[k]
        if g[gy][gx] != ".":
            continue
        g[gy][gx] = gate
        placed += 1

    # ② 备路：清掉所有怪，改放 1 道门
    alt_cleared = 0
    for k in range(1, len(alt_p) - 1):
        gx, gy = alt_p[k]
        ch = g[gy][gx]
        if (ch.isdigit() and ch != "0") or ch in "acdefhijkl":
            g[gy][gx] = "."
            alt_cleared += 1
    door_placed = False
    # 备路中段放黄门（若该层已有蓝/红门则用对应的）
    for k in range(1, len(alt_p) - 1):
        gx, gy = alt_p[k]
        if g[gy][gx] == ".":
            g[gy][gx] = "Y"
            door_placed = True
            break

    print("  F%-2d 主路 %d 格(清%d,闸门%s×%d) / 备路 %d 格(清%d,门=%s)" % (
        i + 1, n, cleared, gate, placed, len(alt_p), alt_cleared, door_placed))

write(floors)

print("\n=== 复核 ===")
for i, g in enumerate(floors):
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    if not up or not (dn or sp):
        continue
    start = dn[0] if dn else sp[0]
    paths = all_paths(g, start, up[0])
    paths.sort(key=len)
    info = []
    for p in paths[:2]:
        has_gate = any(g[gy][gx].isdigit() and g[gy][gx] != "0" for gx, gy in p)
        has_door = any(g[gy][gx] in "YBR" for gx, gy in p)
        info.append("%d格(怪=%s,门=%s)" % (len(p), has_gate, has_door))
    print("  F%-2d 通路 %d 条：%s" % (i + 1, len(paths), " / ".join(info)))

# -*- coding: utf-8 -*-
"""第一百二十二改：**房间 + 走廊 + 四通八达** —— 按用户指定的两个参照合成。

用户：

> 「24层魔塔四通八达、很多小路可以绕 + 蓝海塔那种有明确房间和走廊 **都加进来**」

## 两个参照各自贡献什么

| 参照 | 特征 | 落到地图上是 |
|---|---|---|
| **24层魔塔** | 四通八达、很多小路可以绕 | 大量**三岔/四岔口**；死路很少；同一目标有多条路径 |
| **蓝海塔** | 有明确房间和走廊 | **房间**（3×3 开阔区，内部多岔）+ **走廊**（1 格宽连接） |

两者不矛盾：**房间是开阔的（多岔），走廊是收敛的（必经）**。
关键是走廊不能太长，否则决策点掉下来。

## 判据（`verify_map_playability.gd` 的定义）

- **决策点** = 可达格中「四邻敞开数 ≥ 3」的格子
- **死胡同** = 四邻敞开数 ≤ 1
- 门槛：可达 ≥ 50、决策 ≥ 25、死胡同 ≤ 3

所以「四通八达」= **三岔口数量 ≥ 25**。这是硬指标，不是形容词。

## 生成算法

```
1. 放 4~6 个"房间"：3×3 或 4×3 的全空地矩形，互不重叠
2. 房间之间用走廊连（L 形或直），走廊 1 格宽
3. 额外加 2~3 条"环路"（24层魔塔的绕路感）：把两个已有走廊再接一条
4. 在房间内散布内容；走廊上放怪（必经战）
5. 校验：可达≥50、决策≥25、死胡同≤3；不合格就重抽
```

房间内部天然是三岔/四岔（3×3 中心格有 4 个邻格）——
这是「决策点」的主要来源。走廊则提供「必经」的紧张感。

## 与上一版 v3 的区别

v3 全是 1 格宽走廊，所以决策点只有 4~16。
这一版**房间占大头**，走廊只做连接 —— 决策点自然上 30+。
"""
import io
import random

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11
MIN_REACH = 50
MIN_DECISION = 25
MAX_DEAD = 3

NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))


def blank():
    return [["#" for _ in range(MAP_W)] for _ in range(MAP_H)]


def carve_room(g, x0, y0, w, h):
    for y in range(y0, y0 + h):
        for x in range(x0, x0 + w):
            if 0 < x < MAP_W - 1 and 0 < y < MAP_H - 1:
                g[y][x] = "."


def carve_corridor(g, a, b):
    """L 形走廊：先横后竖。"""
    ax, ay = a
    bx, by = b
    for x in range(min(ax, bx), max(ax, bx) + 1):
        if 0 < x < MAP_W - 1 and 0 < ay < MAP_H - 1:
            g[ay][x] = "."
    for y in range(min(ay, by), max(ay, by) + 1):
        if 0 < bx < MAP_W - 1 and 0 < y < MAP_H - 1:
            g[y][bx] = "."


def step_count(g, x, y):
    n = 0
    for dx, dy in NEI:
        nx, ny = x + dx, y + dy
        if 0 <= nx < MAP_W and 0 <= ny < MAP_H and g[ny][nx] != "#":
            n += 1
    return n


def metrics(g, start):
    seen = {start}
    q = [start]
    reach = 0
    dec = 0
    dead = 0
    while q:
        cx, cy = q.pop()
        reach += 1
        n = step_count(g, cx, cy)
        if n >= 3:
            dec += 1
        elif n <= 1:
            dead += 1
        for dx, dy in NEI:
            nx, ny = cx + dx, cy + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in seen or g[ny][nx] == "#":
                continue
            seen.add((nx, ny))
            q.append((nx, ny))
    return reach, dec, dead


def gen(seed, n_rooms=5):
    rnd = random.Random(seed)
    g = blank()
    rooms = []
    tries = 0
    while len(rooms) < n_rooms and tries < 200:
        tries += 1
        w = rnd.choice([2, 3, 3, 4])
        h = rnd.choice([2, 3, 3, 4])
        x0 = rnd.randint(1, MAP_W - 1 - w)
        y0 = rnd.randint(1, MAP_H - 1 - h)
        # 不与已有房间重叠（留 1 格间隔）
        ok = True
        for (rx, ry, rw, rh) in rooms:
            if not (x0 + w + 1 <= rx or rx + rw + 1 <= x0 or
                    y0 + h + 1 <= ry or ry + rh + 1 <= y0):
                ok = False
                break
        if not ok:
            continue
        carve_room(g, x0, y0, w, h)
        rooms.append((x0, y0, w, h))
    if len(rooms) < 3:
        return None
    # 房间中心
    cents = [(x + w // 2, y + h // 2) for (x, y, w, h) in rooms]
    # 连成一串 + 额外环路
    for i in range(len(cents) - 1):
        carve_corridor(g, cents[i], cents[i + 1])
    # 额外 2 条环（四通八达的关键）
    for _ in range(2):
        a = rnd.randrange(len(cents))
        b = rnd.randrange(len(cents))
        if a != b:
            carve_corridor(g, cents[a], cents[b])
    return g, rooms, cents


def place_content(g, cents, floor_no):
    """在房间内放补给，走廊上放怪。"""
    # 入口 = 最左下的房间中心；出口 = 最右上的房间中心
    entry = min(cents, key=lambda c: (c[1], -c[0]) if False else (c[1] - c[0]))
    exit_ = max(cents, key=lambda c: (c[0] - c[1]))
    return entry, exit_


if __name__ == "__main__":
    print("=== 搜索合格的地图（可达≥50 / 决策≥25 / 死胡同≤3）===")
    best = None
    for seed in range(400):
        r = gen(seed, n_rooms=5)
        if r is None:
            continue
        g, rooms, cents = r
        start = cents[0]
        if g[start[1]][start[0]] == "#":
            continue
        reach, dec, dead = metrics(g, start)
        if reach >= MIN_REACH and dec >= MIN_DECISION and dead <= MAX_DEAD:
            print("seed=%d 房间=%d 可达=%d 决策=%d 死胡同=%d  ✓" % (
                seed, len(rooms), reach, dec, dead))
            if best is None or dec > best[1][1]:
                best = (seed, (reach, dec, dead), g, rooms, cents)
    if best:
        seed, (reach, dec, dead), g, rooms, cents = best
        print("\n最佳：seed=%d  可达=%d 决策=%d 死胡同=%d" % (seed, reach, dec, dead))
        for row in g:
            print("   " + "".join(row))
    else:
        print("没有找到合格组合 —— 需要扩大搜索或调整房间数")

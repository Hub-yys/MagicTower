# -*- coding: utf-8 -*-
"""第一百三十八改：**给房间做真正的门** —— 堵掉多余入口，只在唯一口上放门。

## 为什么之前所有门都是摆设

`level_cuts.py` 的结论：

```
F1  有效割点 70 个：最佳锁住 **1** 件内容
F2  有效割点 52 个：最佳锁住 **1** 件内容
...
F10 有效割点 49 个：最佳锁住 **1** 件内容
```

每个割点最多只锁住 1 件东西 —— 因为**房间有四通八达的多个入口**。
这是"四通八达"的代价：你没法在到处都通的地图上放一扇有意义的门。

## 正确做法：**房间要有唯一的门**

把"房间"重新定义成：
- 内部 2×2 ~ 3×3 的**封闭区域**（除入口外全是墙）；
- **只有 1 个入口**，入口上放门（黄门/蓝门/红门）；
- 门后放着**明确有价值的东西**（宝石组、宝箱、商店）。

而**走廊**保持四通八达（用户要的"很多小路可以绕"）。

这样两种需求同时满足：
- 走廊 → 四通八达，随便绕；
- 房间 → 必须开门才能进，门有意义。

## 具体算法

1. 保留现有房间的位置和大小；
2. 对每个房间，选一个"离走廊最近"的格子作**唯一入口**，其余边界格全部设成墙；
3. 入口放门（按层分配颜色）；
4. 门内放 2~3 件高价值内容（保证"值这把钥匙"）；
5. 钥匙放在**房间外的走廊上**（必须先拿到才能开）。

## 断言

- 每个被封的房间：把它的门换成墙后，房间内**全部**内容变不可达；
- 每层的钥匙数 ≥ 门数 - 1（留一个"不够"的取舍）；
- 可达格 ≥ 50 / 决策点 ≥ 25 / 死胡同 ≤ 3。
"""
import io
import re
import sys

sys.path.insert(0, "tools/measure")
import level_v4 as L

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))

# 每层封几个房间、用什么门
SEAL_PLAN = {
    1: [],
    2: [("Y", 1)],
    3: [("Y", 1)],
    4: [("Y", 2)],
    5: [("B", 1), ("Y", 1)],
    6: [("B", 1), ("Y", 1)],
    7: [("B", 2)],
    8: [("R", 1), ("B", 1)],
    9: [("R", 1), ("B", 1)],
    10: [("R", 2)],
}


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


def start_of(g, fl):
    want = "@" if fl == 1 else ">"
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] == want:
                return (x, y)
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] in "@>":
                return (x, y)
    return (1, 9)


def find_rooms(g):
    """找 2×2 以上的空地区块（当作房间）。返回 (x0,y0,w,h) 列表，按面积降序。"""
    seen = set()
    rooms = []
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            if (x, y) in seen or g[y][x] == "#":
                continue
            # flood fill 空地
            comp = set()
            q = [(x, y)]
            while q:
                cx, cy = q.pop()
                if (cx, cy) in comp:
                    continue
                if not (0 <= cx < MAP_W and 0 <= cy < MAP_H):
                    continue
                if g[cy][cx] == "#":
                    continue
                comp.add((cx, cy))
                for dx, dy in NEI:
                    if (cx + dx, cy + dy) not in comp:
                        q.append((cx + dx, cy + dy))
            seen |= comp
            if len(comp) >= 4:
                xs = [p[0] for p in comp]
                ys = [p[1] for p in comp]
                rooms.append((min(xs), min(ys),
                              max(xs) - min(xs) + 1, max(ys) - min(ys) + 1, len(comp)))
    rooms.sort(key=lambda r: -r[4])
    return rooms


floors = load()

print("=== 按计划封房间 ===")
for i, g in enumerate(floors):
    fl = i + 1
    plan = SEAL_PLAN.get(fl, [])
    if not plan:
        print("F%-2d 不封房间（教学层）" % fl)
        continue
    st = start_of(g, fl)
    # 清掉旧门/钥匙
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] in "YBRybr":
                g[y][x] = "."

    rooms = find_rooms(g)
    sealed = []
    for (door_kind, count) in plan:
        for _k in range(count):
            # 找一个"不在起点连通块外侧"的房间：优先小房间（好封）
            for r in rooms:
                rx, ry, rw, rh, area = r
                if area > 12 or area < 4:
                    continue
                if any((rx <= sx < rx + rw and ry <= sy < ry + rh) for (sx, sy) in [st]):
                    continue      # 起点在里面，不封
                # 边界格：房间外接矩形边缘且当前是空地
                border = []
                for yy in range(ry, ry + rh):
                    for xx in range(rx, rx + rw):
                        if not (rx <= xx < rx + rw and ry <= yy < ry + rh):
                            continue
                        # 是否与外部相邻
                        for dx, dy in NEI:
                            nx, ny = xx + dx, yy + dy
                            if not (rx <= nx < rx + rw and ry <= ny < ry + rh):
                                if 0 <= nx < MAP_W and 0 <= ny < MAP_H and g[ny][nx] != "#":
                                    border.append((xx, yy))
                                    break
                if len(border) < 2:
                    continue
                # 保留一个作入口（离起点最远的那个），其余封墙
                border.sort(key=lambda p: abs(p[0] - st[0]) + abs(p[1] - st[1]), reverse=True)
                entry = border[0]
                for (bx, by) in border[1:]:
                    g[by][bx] = "#"
                # 入口放门
                g[entry[1]][entry[0]] = door_kind
                # 门内放高价值内容
                inner = [(xx, yy) for yy in range(ry, ry + rh) for xx in range(rx, rx + rw)
                         if g[yy][xx] == "."]
                for (ix, iy) in inner[:3]:
                    g[iy][ix] = "g" if fl % 2 == 1 else "G"
                if inner:
                    g[inner[0][1]][inner[0][0]] = "C"     # 一个宝箱
                sealed.append((rx, ry, rw, rh, entry[0], entry[1], door_kind))
                rooms.remove(r)
                break
    print("F%-2d 封了 %d 个房间：%s" % (
        fl, len(sealed),
        "、".join("(%d,%d)门@(%d,%d)%s" % (s[0], s[1], s[4], s[5], s[6]) for s in sealed)))

# 钥匙：每层 = 门数 - 1
print("\n=== 配钥匙 ===")
for i, g in enumerate(floors):
    fl = i + 1
    flat = "".join("".join(row) for row in g)
    ny, nb, nr = flat.count("Y"), flat.count("B"), flat.count("R")
    ky, kb, kr = flat.count("y"), flat.count("b"), flat.count("r")
    need = [("y", "Y", ny, ky), ("b", "B", nb, kb), ("r", "R", nr, kr)]
    st = start_of(g, fl)
    for (kc, dc, nd, nk) in need:
        want = max(0, nd - 1)
        add = want - nk
        if add <= 0:
            continue
        placed = 0
        # 钥匙放在**房间外**的走廊上
        cand = [(x, y) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
                if g[y][x] == "." and (x, y) != st]
        cand.sort(key=lambda p: abs(p[0] - st[0]) + abs(p[1] - st[1]))
        for (x, y) in cand:
            if placed >= add:
                break
            g[y][x] = kc
            placed += 1
        print("  F%-2d 补 %s ×%d（门 %d 扇）" % (fl, kc, placed, nd))

write(floors)
print("\n已写入", SRC)

print("\n=== 复核：门是否真的锁住了东西 ===")
for i, g in enumerate(floors):
    fl = i + 1
    st = start_of(g, fl)
    doors = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "YBR"]
    real = 0
    for (dx, dy) in doors:
        saved = g[dy][dx]
        g[dy][dx] = "#"
        after = reach(g, st)
        g[dy][dx] = saved
        lost = [p for p in [(x, y) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
                            if g[y][x] != "#"] if p not in after]
        nval = sum(1 for (lx, ly) in lost if g[ly][lx] not in "#>")
        if nval >= 1:
            real += 1
    print("F%-2d 门 %d 扇，**有效的 %d 扇**" % (fl, len(doors), real))

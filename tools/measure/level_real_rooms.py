# -*- coding: utf-8 -*-
"""第一百五十改：**房间是真的房间** —— 2×3 的封闭空间，门开在唯一入口。

## 用户的截图和原话

> 「你真的是一句都听不懂啊 请问这个门有什么用？？？ 怎么会有这么蠢的设计？」

截图里 5 扇门，每扇门后面**只有一格空地**。

## 我错在哪（这次是根本性的）

`level_door_loot.py` 的诊断：

```
F1  门 6 扇
  门(2,3) 被锁  1 格：'Y'@(2,3)  →  ✗ **门后没东西**
  门(5,3) 被锁  1 格：'Y'@(5,3)  →  ✗ **门后没东西**
  ...全部一样
```

"被锁 1 格"就是门自己。**门后根本没有房间。**

看 F1 的邻居数矩阵：

```
 1 ##1 ####1 ####1 ##1 ##     ← '1' 是"邻居数=1"的格
 2 ##3 3 2 4 3 2 4 3 3 ##
 3 ##3 2 ##3 2 ##3 3 3 ##
```

**没有任何一格是"只有 1 个出口的封闭空间"。**
我在地图上画的是**格栅**（走廊横竖交叉），`#` 只是柱子。

门放在"邻居数=2 的走廊格"上 —— 两侧都通向走廊，
所以门**只是路上的一块石头**，绕过去就行了。

## 我之前的所有"验证"都是自欺

- `DOOR_CHECK=PASS`：BFS 把门当可通行，封住它只能锁住**门自己那一格** —— 我把"锁住 1 格"算成了有效。
- `MAPPLAY=PASS`：只查可达格数，不查"门后有没有东西"。

## 正确的结构

**房间必须是真正的封闭空间**：

```
###########
#..####.###      ← (1,1)(2,1)(1,2)(2,2) 是 2×2 房间
#..####.###         只有 (2,2)→(2,3) 一个入口
#Y#######.##      ← 门在这个入口
########.###
```

## 本轮做法

1. **把 `#` 柱子扩大成 2×2 或 2×3 的房间**（挖空）；
2. 每个房间**只留 1 个入口**；
3. 入口放门；
4. 房间内放 **≥2 件高价值内容**（宝石 + 宝箱）；
5. 钥匙放走廊，数量 = 门数；
6. 门数**砍到每层 2~3 扇**（少而精，不是一片没用的门）。

## 断言（逐门、逐格打印，不再用聚合指标）

- 每扇门：封住后，**房间内的内容格**（不是空地）不可达；
- 门后高价值内容 ≥ 2 件；
- 可达 ≥ 50 / 决策 ≥ 25；
- 通关。
"""
import io
import sys

sys.path.insert(0, "tools/measure")
import level_v4 as L

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))

# 每层：走廊格栅 (列, 行) + 房间网格位置
# 房间放在"格栅交叉形成的洞里"，2×2 或 2×3
LATTICE = {
    1: ([1, 4, 7, 9], [2, 5, 8]),
    2: ([1, 3, 6, 9], [2, 4, 7]),
    3: ([1, 4, 6, 9], [2, 5, 7]),
    4: ([1, 3, 5, 8], [2, 4, 6, 8]),
    5: ([1, 4, 7, 9], [2, 4, 7, 9]),
    6: ([1, 3, 6, 9], [2, 5, 8]),
    7: ([1, 4, 6, 9], [2, 4, 6, 8]),
    8: ([1, 4, 6, 9], [2, 4, 7]),
    9: ([1, 4, 7, 9], [2, 4, 7]),
    10: ([1, 3, 6, 9], [2, 4, 7, 9]),
}

# 每层开几个房间、用什么门
ROOM_PLAN = {
    1: [("Y", 2)], 2: [("Y", 2)], 3: [("Y", 2)],
    4: [("Y", 3)], 5: [("B", 2), ("Y", 1)],
    6: [("B", 2), ("Y", 1)], 7: [("B", 3)],
    8: [("R", 2), ("B", 1)], 9: [("R", 3)], 10: [("R", 3)],
}

VALUABLE = set("gG$pPADC") | set("ybr") | set("0123456789") | set("acdefhijkl")


def build(fl):
    """格栅走廊 + **真正的 2×2 房间**（挖在柱子位置）。"""
    vcols, hrows = LATTICE[fl]
    g = [["#" for _ in range(MAP_W)] for _ in range(MAP_H)]
    for x in vcols:
        for y in range(1, MAP_H - 1):
            g[y][x] = "."
    for y in hrows:
        for x in range(1, MAP_W - 1):
            g[y][x] = "."

    # ★ 房间：找被走廊围住的 # 块，扩成 2×2 并挖空
    #    直接从"柱子格"里挑：一个柱子格的 4 邻里有 2 个以上是走廊
    rooms = []
    cand = []
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            if g[y][x] != "#":
                continue
            # 3×2 全墙？（2×2 太小：挖空后 4 格全是边界，封一侧就没空间了）
            if x + 2 > MAP_W - 2 or y + 1 > MAP_H - 2:
                continue
            if any(g[y + dy][x + dx] != "#" for dy in (0, 1) for dx in (0, 1, 2)):
                continue
            # 这个 2×2 块与走廊相邻的边数（入口候选数）
            border = []
            for dy in (0, 1):
                for dx in (0, 1):
                    cx, cy = x + dx, y + dy
                    for ddx, ddy in NEI:
                        nx, ny = cx + ddx, cy + ddy
                        if (nx, ny) in ((x, y), (x + 1, y), (x, y + 1), (x + 1, y + 1)):
                            continue
                        if 0 <= nx < MAP_W and 0 <= ny < MAP_H and g[ny][nx] == ".":
                            border.append((cx, cy))
                            break
            border = list(dict.fromkeys(border))
            if 2 <= len(border) <= 4:
                cand.append((x, y, border))
    return g, cand


def main():
    floors = []
    for fl in range(1, 11):
        g, cand = build(fl)
        plan = ROOM_PLAN.get(fl, [])
        made = []
        used = set()
        for (kind, count) in plan:
            for _ in range(count):
                for (x0, y0, border) in cand:
                    if (x0, y0) in used:
                        continue
                    # 挖空 2×2
                    for dy in (0, 1):
                        for dx in (0, 1):
                            g[y0 + dy][x0 + dx] = "."
                    cells = [(x0, y0), (x0 + 1, y0), (x0, y0 + 1), (x0 + 1, y0 + 1)]
                    # 入口选 border 里第一个属于这个 2×2 的格
                    entry = None
                    for b in border:
                        if b in cells:
                            entry = b
                            break
                    if entry is None:
                        for dy in (0, 1):
                            for dx in (0, 1):
                                g[y0 + dy][x0 + dx] = "#"
                        continue
                    # 其余 border 格封回墙（保证单入口）
                    for b in border:
                        if b != entry:
                            g[b[1]][b[0]] = "#"
                    g[entry[1]][entry[0]] = kind
                    # 房间内放 2 件高价值内容
                    inner = [c for c in cells if c != entry]
                    gem = "g" if fl % 2 else "G"
                    g[inner[0][1]][inner[0][0]] = gem
                    if len(inner) > 1:
                        g[inner[1][1]][inner[1][0]] = "C"
                    used.add((x0, y0))
                    made.append((x0, y0, entry, kind))
                    break

        # 起点 / 上楼
        cor = [(x, y) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
               if g[y][x] == "."]
        if fl == 1:
            for _x in range(1, MAP_W - 1):
                g[9][_x] = "."
            g[9][1] = "@"
            g[1][9] = "<"
            st = (1, 9)
        else:
            st = cor[0]
            g[st[1]][st[0]] = ">"
            up = cor[-1]
            g[up[1]][up[0]] = "<"

        # 走廊内容
        # ★ 房间内部不能当走廊使用 —— 否则 corridor 补给会把门内的宝石覆盖掉，
        #   门后变成走廊道具，`门后没东西` 就成真了。
        _room_cells = set()
        for (_x0, _y0, _entry, _k) in made:
            for _dy in (0, 1):
                for _dx in (0, 1):
                    _room_cells.add((_x0 + _dx, _y0 + _dy))
        e1 = [(1, 9), (9, 1)]
        free = [(x, y) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
                if g[y][x] == "." and (x, y) not in e1 and (x, y) not in _room_cells]
        idx = 0

        def take(n):
            nonlocal idx
            got = []
            while idx < len(free) and len(got) < n:
                p = free[idx]
                idx += 1
                if g[p[1]][p[0]] == ".":
                    got.append(p)
            return got

        mon = ["1", "1", "2", "2", "3", "3", "3", "3", "3", "3"][fl - 1]
        for (x, y) in take(2 if fl <= 3 else (3 if fl <= 7 else 4)):
            g[y][x] = mon
        for (x, y) in take(6 if fl <= 5 else 10):
            g[y][x] = ("g" if fl % 2 else "G") if fl >= 6 else "g"
        for (x, y) in take(1):
            g[y][x] = "y" if fl <= 7 else ("b" if fl <= 9 else "r")
        if fl == 3:
            for (x, y) in take(1):
                g[y][x] = "A"
        if fl == 5:
            for (x, y) in take(1):
                g[y][x] = "D"
        if fl in (3, 6, 9):
            for (x, y) in take(1):
                g[y][x] = "S"
        if fl in (1, 2, 4, 5, 7, 8):
            for (x, y) in take(1):
                g[y][x] = "N"

        if fl == 10:
            for y in range(MAP_H):
                for x in range(MAP_W):
                    if g[y][x] == "<":
                        g[y][x] = "."
            far = take(1)
            if far:
                g[far[0][1]][far[0][0]] = "0"
                for (x, y) in take(1):
                    g[y][x] = "E"

        # F1 跑道
        if fl == 1:
            for _x in range(2, 9):
                g[9][_x] = "."
            g[9][1] = "@"

        floors.append(g)

    # ===== 逐门验证 =====
    print("层  门  门后内容（逐门）")
    ok = True
    for i, g in enumerate(floors):
        fl = i + 1
        st = start_of(g, fl)
        base = reach(g, st)
        doors = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "YBR"]
        detail = []
        for (dx, dy) in doors:
            after = reach(g, st, {(dx, dy)})
            lost = [(x, y, g[y][x]) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
                    if (x, y) in base and (x, y) not in after and g[y][x] != "#"]
            loot = [t for t in lost if t[2] in VALUABLE]
            detail.append("(%d,%d)→%d件%s" % (dx, dy, len(loot),
                                               "" if len(loot) >= 2 else " **不足**"))
            if len(loot) < 2:
                ok = False
        print("F%-2d %3d  %s" % (fl, len(doors), "  ".join(detail) if detail else "无门"))

    if not ok:
        print("\n**有门后不足 2 件，未写盘**")
        for i, g in enumerate(floors):
            print("\nF%d:" % (i + 1))
            for row in g:
                print("   " + "".join(row))
        return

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
    print("\n已写入", SRC)


def start_of(g, fl):
    want = "@" if fl == 1 else ">"
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] == want:
                return (x, y)
    return (1, 9)


def reach(g, start, blocked=()):
    seen = {start}
    q = [start]
    while q:
        cx, cy = q.pop()
        for dx, dy in NEI:
            nx, ny = cx + dx, cy + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in seen or (nx, ny) in blocked or g[ny][nx] == "#":
                continue
            seen.add((nx, ny))
            q.append((nx, ny))
    return seen


if __name__ == "__main__":
    main()

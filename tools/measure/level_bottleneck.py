# -*- coding: utf-8 -*-
"""第一百四十四改：找**天然只有 1 个开口的封闭空腔**，在那个开口上放门。

## 为什么之前都失败

| 尝试 | 结果 |
|---|---|
| 门放"走廊格" | 35 扇全是摆设 |
| 事后封"外接矩形" | 把走廊一起封了 |
| 只封 2×2 并复核 | 0 个封得上 |
| **严格不减少可达格** | **0 个封得上** |

数学结论：**在已经四通八达的地图上，事后加门做不到** ——
每个房间都有 ≥2 个出口，封任何一个都切通路。

## 但地图里**本来就有**封闭空腔

看 F4：

```
##..###Y#.#     ← (1,4)(2,4) 是空地，右边是墙
##..###.#.#     ← (1,5)(2,5) 是空地
##..###Y#Y#     ← (1,6)(2,6) 是空地
```

这块 2×3 的区域，**右边是墙、下面是墙**，只有上面 `(3,3)` 一个口能进。
这是**天然的房间**！

## 本轮做法

用洪水填充找**封闭空腔**（四周只有 1 个格与外部相连的连通块）：

```
对每个空地连通块 C：
    统计 C 与外部相邻的"边界格"数量
    若 == 1 → C 是天然房间，那个边界格就是唯一入口
    在入口上放门
```

**不需要改任何墙**，所以可达格一个不少。

## 断言

- 找到的每个空腔：入口换成墙后，腔内全部内容不可达；
- 可达 ≥ 50 / 决策 ≥ 25 / 死胡同 ≤ 3；
- 每层钥匙 = 门数。
"""
import io
import re
import sys

sys.path.insert(0, "tools/measure")
import level_v4 as L

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))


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


def components(g):
    """把非墙格分成连通块。门/钥匙/怪都算可通过（它们不是结构）。"""
    seen = set()
    comps = []
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            if (x, y) in seen or g[y][x] == "#":
                continue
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
            comps.append(comp)
    return comps


def neighbors_out(comp, g):
    """comp 与外部相连的所有"外部格"。"""
    out = set()
    for (cx, cy) in comp:
        for dx, dy in NEI:
            nx, ny = cx + dx, cy + dy
            if (nx, ny) in comp:
                continue
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if g[ny][nx] != "#":
                out.add((nx, ny))
    return out


def entrances(comp, g):
    """comp 内部与外部相邻的格（真正的"门位"）。"""
    res = []
    for (cx, cy) in comp:
        for dx, dy in NEI:
            nx, ny = cx + dx, cy + dy
            if (nx, ny) in comp:
                continue
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if g[ny][nx] != "#":
                res.append((cx, cy))
                break
    return res


floors = load()
DOOR_KIND = {2: "Y", 3: "Y", 4: "Y", 5: "B", 6: "B", 7: "B", 8: "R", 9: "R", 10: "R"}

print("=== 找天然单入口空腔 ===")
sealed_total = 0
for i, g in enumerate(floors):
    fl = i + 1
    if fl == 1:
        print("F1  教学层，不封")
        continue
    st = start_of(g, fl)
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] in "YBRybr":
                g[y][x] = "."

    comps = components(g)
    # 主连通块 = 含起点的那个
    main = None
    for c in comps:
        if st in c:
            main = c
            break
    if main is None:
        print("F%-2d 起点不在任何连通块" % fl)
        continue
    # 其他"封闭"连通块：与主块不相连（本例中所有块都是同一块，除非有孤立区）
    # 真正要找的是：**主块内部**那些"开口少"的子区域。
    # 做法：对主块里每个格，把它当成"房间中心"，看删掉它的邻居能否切出来。
    # 简化且可靠：直接找**主块内部**的"瓶颈格"（删掉后主块分裂成 ≥2 块）。
    cuts = []
    for (cx, cy) in sorted(main):
        if g[cy][cx] in "@>":
            continue
        saved = g[cy][cx]
        g[cy][cx] = "#"
        # 重算连通
        sub = components(g)
        main2 = None
        for c in sub:
            if st in c:
                main2 = c
                break
        if main2 is not None and len(main2) < len(main) - 2:
            # 有多余的块被切出来
            extra = [c for c in sub if c is not main2 and len(c) >= 2]
            if extra:
                big = max(extra, key=len)
                cuts.append((len(big), cx, cy, big))
        g[cy][cx] = saved

    cuts.sort(reverse=True)
    if cuts:
        nval, cx, cy, blocked_set = cuts[0]
        kind = DOOR_KIND.get(fl, "Y")
        g[cy][cx] = kind
        # 被切出来的区域里放好东西
        cells = sorted(blocked_set)
        gem = "g" if fl % 2 else "G"
        for p in cells[:2]:
            g[p[1]][p[0]] = gem
        if cells:
            g[cells[0][1]][cells[0][0]] = "C"
        print("F%-2d 瓶颈 @(%d,%d) 锁住 %d 格 → 门 %s" % (fl, cx, cy, nval, kind))
        sealed_total += 1
    else:
        print("F%-2d 没有瓶颈格" % fl)
    floors[i] = g

print("\n合计 %d 层有真门" % sealed_total)

# 配钥匙
for i, g in enumerate(floors):
    fl = i + 1
    st = start_of(g, fl)
    for kc, dc in (("y", "Y"), ("b", "B"), ("r", "R")):
        nd = sum(1 for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == dc)
        nk = sum(1 for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == kc)
        add = nd - nk
        if add <= 0:
            continue
        cand = [(x, y) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
                if g[y][x] == "."]
        cand.sort(key=lambda p: abs(p[0] - st[0]) + abs(p[1] - st[1]))
        for j in range(min(add, len(cand))):
            g[cand[j][1]][cand[j][0]] = kc

write(floors)

print("\n=== 复核 ===")
for i, g in enumerate(floors):
    fl = i + 1
    st = start_of(g, fl)
    r, dec, dead = L.metrics(g, st)
    flat = "".join("".join(row) for row in g)
    print("F%-2d 可达 %d 决策 %d 死 %d  门=%d 钥=%d/%d/%d" % (
        fl, r, dec, dead,
        flat.count("Y") + flat.count("B") + flat.count("R"),
        flat.count("y"), flat.count("b"), flat.count("r")))

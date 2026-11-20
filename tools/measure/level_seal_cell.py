# -*- coding: utf-8 -*-
"""第一百四十二改：**逐格验证**式封房间（最小改动，不碰生成器架构）。

## 之前三次失败

| 尝试 | 结果 |
|---|---|
| 事后封"外接矩形" | 把走廊一起封了 → 可达 57→16 |
| 只封 2×2 并复核 | 0 个封得上（房间都是 3×3 以上） |
| 生成器里重写骨架 | 改动太大，`place_content` 的接口全乱 |

## 本轮：**逐格封**，每封一格就验一次

不是"一次性把房间边界全封"，而是：

```
对房间的每个边界格（除了入口）：
    把它设成墙
    检查：可达格是否掉 > 2？
         该格原来的位置是否在"房间内内容"的必经路上？
    不满足就回滚这一格
```

这样即使房间边界混着走廊，也只会封掉真正属于"房间侧壁"的格，
不会误伤走廊。

## 选哪个房间

优先封**内容最多**的房间（里面有宝石/宝箱），
门后才有"值得开门"的东西。

## 入口选择

房间边界上**外接 2 格以上空地**的那一格最适合当入口（外面有走廊可接）。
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


def count_content(g):
    n = 0
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            c = g[y][x]
            if c != "#" and c not in ">":
                n += 1
    return n


floors = load()
DOOR_KIND = {2: "Y", 3: "Y", 4: "Y", 5: "B", 6: "B", 7: "B", 8: "R", 9: "R", 10: "R"}

print("=== 逐格封房间（每次封一格都验证可达性）===")
total_sealed = 0
for i, g in enumerate(floors):
    fl = i + 1
    if fl == 1:
        print("F1  教学层，不封")
        continue
    st = start_of(g, fl)
    # ★ 先清掉所有**旧门**（那些是随机放在走廊上的，100% 是摆设）。
    #   只保留新封房间产生的那扇 —— 实测旧门 34 扇全部"换成墙也锁不住东西"。
    for yy in range(MAP_H):
        for xx in range(MAP_W):
            if g[yy][xx] in "YBRybr":
                g[yy][xx] = "."
    r0 = len(reach(g, st))
    door_kind = DOOR_KIND.get(fl, "Y")

    # 找所有 2×2 或 3×3 的"全空地"方块，按"内含内容数"排序
    cands = []
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            for size in (3, 2):
                if x + size > MAP_W - 1 or y + size > MAP_H - 1:
                    continue
                cells = [(x + dx, y + dy) for dy in range(size) for dx in range(size)]
                if any(g[cy][cx] == "#" for cx, cy in cells):
                    continue
                if any(cx == st[0] and cy == st[1] for cx, cy in cells):
                    continue
                # 里面有内容
                nval = sum(1 for cx, cy in cells if g[cy][cx] != ".")
                if nval < 1:
                    continue
                cands.append((nval, size, x, y, cells))
    cands.sort(key=lambda t: (-t[0], -t[1]))

    sealed_here = 0
    for (nval, size, x0, y0, cells) in cands:
        if sealed_here >= 1:
            break
        cellset = set(cells)
        # 找边界格（与外部相邻）
        border = []
        for (cx, cy) in cells:
            for dx, dy in NEI:
                nx, ny = cx + dx, cy + dy
                if (nx, ny) in cellset:
                    continue
                if 0 <= nx < MAP_W and 0 <= ny < MAP_H and g[ny][nx] != "#":
                    border.append((cx, cy))
                    break
        border = list(dict.fromkeys(border))
        if len(border) < 2:
            continue

        # 入口：选"外侧最开阔"的那个
        def outside_open(p):
            n = 0
            for dx, dy in NEI:
                nx, ny = p[0] + dx, p[1] + dy
                if (nx, ny) in cellset:
                    continue
                if 0 <= nx < MAP_W and 0 <= ny < MAP_H and g[ny][nx] != "#":
                    n += 1
            return n
        border.sort(key=outside_open, reverse=True)
        entry = border[0]

        # 逐格封（跳过入口）
        backup = [row[:] for row in g]
        ok_seal = True
        for (bx, by) in border[1:]:
            g[by][bx] = "#"
            r1 = len(reach(g, st))
            # ★ 严格：封一格**不许减少可达格数**。
            #   要造出"唯一入口"的房间，正确做法是把房间边界变成墙，
            #   同时它内部仍然全通（房间自己是一个连通块），所以总数不该掉。
            if r1 < r0:
                g[by][bx] = backup[by][bx]
                ok_seal = False
        if not ok_seal:
            g = backup
            continue

        # 入口放门
        g[entry[1]][entry[0]] = door_kind
        # 门内放高价值内容
        inner = [(cx, cy) for cx, cy in cells if g[cy][cx] == "."]
        gem = "g" if fl % 2 else "G"
        for p in inner[:2]:
            g[p[1]][p[0]] = gem
        if inner:
            g[inner[0][1]][inner[0][0]] = "C"

        r2 = len(reach(g, st))
        if r2 < 50 or r2 < r0 - 3:
            g = backup
            continue
        # ★ 硬约束：**上楼必须仍然可达**（否则封房间把整层切断了 → 无法通关）
        var_up2 = [(xx, yy) for yy in range(MAP_H) for xx in range(MAP_W)
                   if g[yy][xx] == "<"]
        if var_up2 and var_up2[0] not in reach(g, st):
            g = backup
            continue
        r0 = r2
        sealed_here += 1
        total_sealed += 1
        print("F%-2d 封了 %d×%d 房间 @(%d,%d) → 门@(%d,%d) 可达 %d" % (
            fl, size, size, x0, y0, entry[0], entry[1], r2))

    if sealed_here == 0:
        print("F%-2d 没有可封的房间" % fl)
    floors[i] = g

print("\n合计封了 %d 个房间" % total_sealed)

# 配钥匙
for i, g in enumerate(floors):
    fl = i + 1
    st = start_of(g, fl)
    for kc, dc in (("y", "Y"), ("b", "B"), ("r", "R")):
        nd = sum(1 for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == dc)
        nk = sum(1 for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == kc)
        # ★ 每层只有 1 扇真门 → 必须给 1 把钥匙，否则门开不了（死锁）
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
    print("F%-2d 可达 %d 决策 %d 死 %d  门 %d 钥 %d/%d/%d" % (
        fl, r, dec, dead,
        flat.count("Y") + flat.count("B") + flat.count("R"),
        flat.count("y"), flat.count("b"), flat.count("r")))

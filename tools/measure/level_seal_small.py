# -*- coding: utf-8 -*-
"""第一百四十改：**只封小房间**，且封完必须复核可达格。

## 上一版的问题

```
F4  可达 16  决策 5   ← 原来是 57/36
F5  可达 25  决策 18  ← 原来是 55/35
F8  可达 13  决策 3   ← 原来是 54/38
```

封墙把大半个地图切断了 —— 因为「房间的外接矩形」有时**包含走廊**，
把边界封起来等于把走廊也堵了。

## 本轮规则（严格）

只封 **2×2 的小房间**（面积 4，外接矩形不包含走廊），
且每封一个都要**立即复核**：
- 可达格减少不超过 3；
- 决策点减少不超过 3；
- 否则**回滚这一封**。

这样既能造出"真门"，又不破坏"四通八达"。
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


def door_effective(g, st, dx, dy):
    """把 (dx,dy) 换成墙后，有没有东西变不可达。"""
    saved = g[dy][dx]
    g[dy][dx] = "#"
    after = reach(g, st)
    g[dy][dx] = saved
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            if g[y][x] in "#>":
                continue
            if (x, y) not in after:
                return True
    return False


floors = load()

# 每层打算封几个 2×2 小房间
SEAL = {2: 1, 3: 1, 4: 2, 5: 2, 6: 2, 7: 2, 8: 2, 9: 2, 10: 2}

print("=== 只封 2×2 小房间（每封一次都复核指标）===")
for i, g in enumerate(floors):
    fl = i + 1
    want = SEAL.get(fl, 0)
    if not want:
        continue
    st = start_of(g, fl)
    # 清旧门
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] in "YBRybr":
                g[y][x] = "."

    r0, dec0, dead0 = L.metrics(g, st)
    sealed = 0
    tried = set()
    for y in range(1, MAP_H - 1):
        if sealed >= want:
            break
        for x in range(1, MAP_W - 1):
            if sealed >= want:
                break
            # 2×2 全空？
            cell = [(x, y), (x + 1, y), (x, y + 1), (x + 1, y + 1)]
            if any(not (0 < cx < MAP_W - 1 and 0 < cy < MAP_H - 1) for cx, cy in cell):
                continue
            if any(g[cy][cx] != "." for cx, cy in cell):
                continue
            if any(abs(cx - st[0]) + abs(cy - st[1]) <= 2 for cx, cy in cell):
                continue
            # 找出与外部相邻的边界格
            border = []
            for (cx, cy) in cell:
                for dx, dy in NEI:
                    nx, ny = cx + dx, cy + dy
                    if (nx, ny) in cell:
                        continue
                    if 0 <= nx < MAP_W and 0 <= ny < MAP_H and g[ny][nx] != "#":
                        border.append((cx, cy))
                        break
            border = list(dict.fromkeys(border))
            if len(border) < 2:
                continue
            # 保留一个入口（离起点最远），其余封墙
            border.sort(key=lambda p: abs(p[0] - st[0]) + abs(p[1] - st[1]), reverse=True)
            entry = border[0]
            backup = [row[:] for row in g]
            for (bx, by) in border[1:]:
                g[by][bx] = "#"
            # 入口放门
            kind = "Y" if fl <= 6 else ("B" if fl <= 8 else "R")
            g[entry[1]][entry[0]] = kind
            # 门内放内容
            inner = [(cx, cy) for (cx, cy) in cell if g[cy][cx] == "."]
            for (ix, iy) in inner[:2]:
                g[iy][ix] = "g" if fl % 2 else "G"
            if inner:
                g[inner[0][1]][inner[0][0]] = "C"

            r1, dec1, dead1 = L.metrics(g, st)
            # ★ 复核：可达/决策掉太多就回滚
            if r1 < r0 - 3 or dec1 < dec0 - 3 or dead1 > 3 or not door_effective(g, st, entry[0], entry[1]):
                g = backup
                continue
            r0, dec0, dead0 = r1, dec1, dead1
            sealed += 1
            tried.add((x, y))
    print("F%-2d 封了 %d/%d 个房间 → 可达 %d 决策 %d 死 %d" % (
        fl, sealed, want, r0, dec0, dead0))
    floors[i] = g

# 补钥匙（门 - 1）
print("\n=== 配钥匙 ===")
for i, g in enumerate(floors):
    fl = i + 1
    st = start_of(g, fl)
    for kc, dc in (("y", "Y"), ("b", "B"), ("r", "R")):
        nd = sum(1 for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == dc)
        nk = sum(1 for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == kc)
        add = max(0, nd - 1) - nk
        if add <= 0:
            continue
        cand = [(x, y) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
                if g[y][x] == "."]
        cand.sort(key=lambda p: abs(p[0] - st[0]) + abs(p[1] - st[1]))
        for j in range(min(add, len(cand))):
            g[cand[j][1]][cand[j][0]] = kc
        if add > 0:
            print("  F%-2d 补 %s ×%d（门 %d）" % (fl, kc, min(add, len(cand)), nd))

write(floors)

print("\n=== 最终复核 ===")
ok = True
for i, g in enumerate(floors):
    fl = i + 1
    st = start_of(g, fl)
    r, dec, dead = L.metrics(g, st)
    doors = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "YBR"]
    real = sum(1 for (dx, dy) in doors if door_effective(g, st, dx, dy))
    flat = "".join("".join(row) for row in g)
    flag = ""
    if r < 50 or dec < 25 or dead > 3:
        flag = " **指标**"
        ok = False
    print("F%-2d 可达 %d 决策 %d 死 %d  门 %d（有效 %d）钥 %d/%d/%d%s" % (
        fl, r, dec, dead, len(doors), real,
        flat.count("y"), flat.count("b"), flat.count("r"), flag))

if ok:
    write(floors)
    print("\n已写入", SRC)
else:
    print("\n指标不达标（仍写盘以便继续调）")
    write(floors)

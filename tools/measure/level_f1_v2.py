# -*- coding: utf-8 -*-
"""第一百六十一改：**房间做成 3×3**（不是 2 格的夹缝）。

## 用户

> 「一个房间只有2格的空间？不行这个设计」

上一版房间是 L 形 2 格，太挤。现在改成 **3×3 = 9 格**的真房间。

## 新的 F1

```
y=0  ###########
y=1  #g.g#.G.#<#     房间A: (1,1)(2,1)(3,1)  房间B: (5,1)(6,1)(7,1)
y=2  #...#...#.#     A: (1,2)(2,2)(3,2)  B: (5,2)(6,2)(7,2)
y=3  #.C.#.C.#.#     A: (1,3)(2,3)(3,3)  B: (5,3)(6,3)(7,3)
y=4  ##Y###Y#..#     门A(2,4)  门B(6,4)   走廊 (8,4)(9,4)
y=5  #.........#
y=6  #.........#     ← 大厅 9×4
y=7  #..y..y...#     ← 两把钥匙（门外）
y=8  #.........#
y=9  #@........#     ← 跑道 + 出生点
y=10 ###########
```

## 房间是怎么封闭的

房间 A = `(1,1)` 到 `(3,3)` 九格：

| 边 | 格 | 状态 |
|---|---|---|
| 上 | (1,0)(2,0)(3,0) | 外圈墙 |
| 左 | (0,1)(0,2)(0,3) | 外圈墙 |
| 右 | (4,1)(4,2)(4,3) | **内墙** |
| 下 | (1,4)=# **(2,4)=门** (3,4)=# | 只有门一个开口 |

房间内部 9 格，**关上门全部锁死**。

## 判据（放宽到能容纳 9 格房间）

| 判据 | 要求 |
|---|---|
| 门后不可达格数 | **4 ~ 14**（9 格房间 + 门自己） |
| 门后高价值内容 | **≥3 件** |
| 可达 / 决策 | ≥50 / ≥25 |

## 内容分布

- 房间 A：`g`(1,1) `g`(3,1) `C`(2,3) → **3 件**
- 房间 B：`G`(6,1) `C`(6,3) → **2 件**
- 大厅：2 把钥匙 + 怪 + 补给出题
"""
import io
import re

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))
VALUABLE = set("gG$pPADC") | set("ybr") | set("0123456789") | set("acdefhijkl")

F1 = [
    "###########",
    "#g.g#G.G#<#",
    "#...#...#.#",
    "#.C.#.C.#.#",
    "##Y###Y#..#",
    "#.........#",
    "#.........#",
    "#..y..y...#",
    "#.........#",
    "#@........#",
    "###########",
]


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


def check(rows):
    probs = []
    if len(rows) != MAP_H:
        return ["行数 %d != %d" % (len(rows), MAP_H)]
    for j, r in enumerate(rows):
        if len(r) != MAP_W:
            probs.append("第 %d 行长度 %d: %r" % (j, len(r), r))
    if probs:
        return probs

    g = [list(r) for r in rows]
    for x in range(MAP_W):
        if g[0][x] != "#" or g[MAP_H - 1][x] != "#":
            probs.append("上下外圈不是墙")
            break
    for y in range(MAP_H):
        if g[y][0] != "#" or g[y][MAP_W - 1] != "#":
            probs.append("左右外圈不是墙 @y=%d" % y)
            break

    if g[9][1] != "@":
        probs.append("@ 必须在 (1,9)，实际 %r" % g[9][1])
    if g[1][9] != "<":
        probs.append("< 必须在 (9,1)，实际 %r" % g[1][9])

    st = (1, 9)
    base = reach(g, st)
    dec = 0
    for (x, y) in base:
        n = sum(1 for dx, dy in NEI
                if 0 <= x + dx < MAP_W and 0 <= y + dy < MAP_H and g[y + dy][x + dx] != "#")
        if n >= 3:
            dec += 1

    print("可达 %d（要求 ≥50）  决策 %d（要求 ≥25）" % (len(base), dec))
    if len(base) < 50:
        probs.append("可达 %d < 50" % len(base))
    if dec < 25:
        probs.append("决策 %d < 25" % dec)

    print("\n逐门诊断：")
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] not in "YBR":
                continue
            after = reach(g, st, {(x, y)})
            lost = sorted(p for p in base if p not in after)
            loot = [(a, b, g[b][a]) for (a, b) in lost if g[b][a] in VALUABLE]
            desc = "、".join("%r@(%d,%d)" % (c, a, b) for (a, b, c) in loot) or "（无）"
            okn = 4 <= len(lost) <= 14
            okl = len(loot) >= 3
            print("  门(%d,%d)  锁 %2d 格  内容 %d 件：%s   %s%s" % (
                x, y, len(lost), len(loot), desc,
                "✓" if okn else "**格数不合格**",
                "" if okl else "  **内容不足 3 件**"))
            if not okn:
                probs.append("门(%d,%d) 锁 %d 格（要求 4~14）" % (x, y, len(lost)))
            if not okl:
                probs.append("门(%d,%d) 后只 %d 件（要求 ≥3）" % (x, y, len(loot)))

    flat = "".join(rows)
    for d, k, name in (("Y", "y", "黄"), ("B", "b", "蓝"), ("R", "r", "红")):
        nd, nk = flat.count(d), flat.count(k)
        if nd != nk:
            probs.append("%s门 %d 扇 / %s钥匙 %d 把（必须相等）" % (name, nd, name, nk))

    doors = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "YBR"]
    for (dx, dy) in doors:
        after = reach(g, st, {(dx, dy)})
        for y in range(MAP_H):
            for x in range(MAP_W):
                if g[y][x] not in "ybr":
                    continue
                if (x, y) not in after:
                    probs.append("钥匙(%d,%d) 在门(%d,%d) 后面 → 软锁" % (x, y, dx, dy))

    bad = [x for x in range(2, 10) if g[9][x] != "."]
    if bad:
        probs.append("第 9 行 x=2..9 必须是纯空地，实际 x=%s" % bad)

    return probs


if __name__ == "__main__":
    print("=== F1（3×3 房间）结构检查 ===")
    for r in F1:
        print("   " + r)
    print()
    p = check(F1)
    if p:
        print("\n** 不合格：")
        for x in p:
            print("   · " + x)
    else:
        print("\n** 全部通过，写盘 **")
        s = io.open(SRC, encoding="utf-8").read()
        start = s.index("kFloorAscii[MAX_FLOOR][MAP_H] = {")
        end = s.index("\n};", start) + 3
        block = s[start:end]
        rows = re.findall(r'"([^"]{11})"', block)
        all_rows = [list(r) for r in rows]
        all_rows[0:11] = [list(r) for r in F1]
        body = ["kFloorAscii[MAX_FLOOR][MAP_H] = {"]
        for i in range(10):
            body.append("\t// ==== 第 %d 层 ====" % (i + 1))
            for j in range(11):
                body.append('\t\t\t"%s",' % "".join(all_rows[i * 11 + j]))
            if i != 9:
                body.append("")
        body.append("};")
        s = s[:start] + "\n".join(body) + "\n" + s[end:]
        io.open(SRC, "w", encoding="utf-8", newline="").write(s)
        print("已写入", SRC)

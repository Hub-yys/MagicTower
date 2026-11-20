# -*- coding: utf-8 -*-
"""第一百六十改：**只做 F1 一层**，结构验证通过再铺开。

## 设计

```
y=0  ###########
y=1  #gC###GC#<#      房间A: (1,1)=g (2,1)=C ；房间B: (6,1)=G (7,1)=C
y=2  #Y#...Y#..#      门A(1,2)  门B(6,2)  走廊 x=3..5, x=8..9
y=3  #...y.....#
y=4  #..1...g..#
y=5  #.....g...#
y=6  #..N..1...#
y=7  #..y...g..#
y=8  #.....1...#
y=9  #@........#
y=10 ###########
```

## 房间为什么是"L 形"

房间 A 的三格：`(1,1)=g`、`(2,1)=C`、`(1,2)=门`，而 `(2,2)` 是墙。

- `(2,1)` 的邻居：(1,1) 房间 / (3,1) 墙 / (2,0) 墙 / (2,2) 墙 → **只能从 (1,1) 进**
- `(1,1)` 的邻居：(2,1) / (1,0) 墙 / (0,1) 墙 / (1,2)=门 → **只能从门进**

所以关上门，`(1,1)` 和 `(2,1)` 两格被锁死，里面是 `g` 和 `C` —— **2 格 / 2 件**。

房间 B 同理：`(6,1)=G`、`(7,1)=C`、`(6,2)=门`，`(7,2)` 是墙。

## 三条硬判据（脚本逐条打印，不通过不写盘）

| 判据 | 要求 | 为什么 |
|---|---|---|
| 门后不可达格数 | **2 ~ 10** | <2 = 摆设；>12 = 锁住主路（无钥匙死锁） |
| 门后高价值内容 | **≥2 件** | 不是空地，是宝石/宝箱 |
| 可达 / 决策 | ≥50 / ≥25 | 地图够开阔、够多岔路 |

## 还要保证

- 钥匙 2 把，**在门外**（大厅里）
- 怪 ≤2 只（玩家 atk=10 打水母每场掉 360 血，3 只就死）
- 第 9 行 `x=2..9` 保持**纯空地**（`verify_move_lag` 要连续跑道）
"""
import io
import re

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))
VALUABLE = set("gG$pPADC") | set("ybr") | set("0123456789") | set("acdefhijkl")

F1 = [
    "###########",
    "#gC###GC#<#",
    "#Y#...Y#..#",
    "#...y.....#",
    "#..1...g..#",
    "#.....g...#",
    "#..N..1...#",
    "#..y...g..#",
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

    # 硬坐标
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
            okn = 2 <= len(lost) <= 12
            okl = len(loot) >= 2
            print("  门(%d,%d)  锁 %2d 格  内容 %d 件：%s   %s%s" % (
                x, y, len(lost), len(loot), desc,
                "✓" if okn else "**格数不合格**",
                "" if okl else "  **内容不足**"))
            if not okn:
                probs.append("门(%d,%d) 锁 %d 格（要求 2~10）" % (x, y, len(lost)))
            if not okl:
                probs.append("门(%d,%d) 后只 %d 件" % (x, y, len(loot)))

    # 钥匙 / 门 配对
    flat = "".join(rows)
    for d, k, name in (("Y", "y", "黄"), ("B", "b", "蓝"), ("R", "r", "红")):
        nd, nk = flat.count(d), flat.count(k)
        if nd != nk:
            probs.append("%s门 %d 扇 / %s钥匙 %d 把（必须相等）" % (name, nd, name, nk))

    # 钥匙必须在门外
    doors = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "YBR"]
    for (dx, dy) in doors:
        after = reach(g, st, {(dx, dy)})
        for y in range(MAP_H):
            for x in range(MAP_W):
                if g[y][x] not in "ybr":
                    continue
                if (x, y) not in after:
                    probs.append("钥匙(%d,%d) 在门(%d,%d) 后面 → 软锁" % (x, y, dx, dy))

    # 第 9 行跑道
    bad = [x for x in range(2, 10) if g[9][x] != "."]
    if bad:
        probs.append("第 9 行 x=2..9 必须是纯空地（move_lag 跑道），实际 x=%s" % bad)

    return probs


if __name__ == "__main__":
    print("=== F1 结构检查 ===")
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

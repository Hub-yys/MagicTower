# -*- coding: utf-8 -*-
"""第一百六十二改：**F1 把怪加回来**，而且要让怪有意义。

## 用户

> 「怪都没了」

上一版重做 3×3 房间时把怪全删了。`F1 清完 atk=30` 是因为拿了 2 颗红宝石，
一场仗都没打。

## 怪怎么放才有意义

F1 是教学层，怪的定位是**教会玩家"先拿宝石再打怪"**：

| 玩家状态 | 打水母(70/70/0)的代价 |
|---|---|
| atk=10（初始） | `ceil(70/10)=7` 回合，掉 `(70-10)×6 = 360` 血 |
| atk=30（拿 2 颗红宝石后） | `ceil(70/30)=3` 回合，掉 `60×2 = 120` 血 |

**差 3 倍。** 这就是教学点：先开门拿宝石，再打怪。

## 放 3 只怪

```
y=5  #....1....#     ← 中间
y=6  #....1....#     ← 中间
y=7  #..y..y..1#     ← 右侧，挡住去上楼的近路
```

第 3 只怪在 `(9,7)`，挡在右侧通道上 —— 玩家可以绕 `(8,7)`，
但绕路要多走 4 步。这是"可选但值得"的压力。

## 判据（在原有基础上加两条）

| 判据 | 要求 |
|---|---|
| 门后格数 | 4~14 |
| 门后内容 | ≥3 件 |
| 可达 / 决策 | ≥50 / ≥25 |
| **怪物数** | **≥3 只**（新增） |
| **怪物不在房间里** | 房里只放好东西（新增） |
"""
import io
import re

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))
VALUABLE = set("gG$pPADC") | set("ybr") | set("0123456789") | set("acdefhijkl")
# ★ 哨兵字符是 a,c,d,e,f,h,i,j,k,l —— **不含 b（蓝钥匙）和 g（宝石）**
MONSTERS = set("123456789") | set("acdefhijkl")

F1 = [
    "###########",
    "#g.g#G.G#<#",
    "#...#...#.#",
    "#.C.#.C.#.#",
    "##Y###Y#..#",
    "#....1....#",
    "#....1....#",
    "#..y..y..1#",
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
        probs.append("@ 必须在 (1,9)")
    if g[1][9] != "<":
        probs.append("< 必须在 (9,1)")

    st = (1, 9)
    base = reach(g, st)
    dec = 0
    for (x, y) in base:
        n = sum(1 for dx, dy in NEI
                if 0 <= x + dx < MAP_W and 0 <= y + dy < MAP_H and g[y + dy][x + dx] != "#")
        if n >= 3:
            dec += 1

    print("可达 %d（≥50）  决策 %d（≥25）" % (len(base), dec))
    if len(base) < 50:
        probs.append("可达 %d < 50" % len(base))
    if dec < 25:
        probs.append("决策 %d < 25" % dec)

    # ★ 楼层必须能上去 / 能下来
    up = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == "<"]
    if up:
        print("上楼 %s 可达 = %s" % (str(up[0]), str(up[0] in base)))
        if up[0] not in base:
            probs.append("上楼 %s 不可达" % str(up[0]))

    # ★ 怪物数
    mons = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in MONSTERS]
    print("怪物 %d 只：%s" % (len(mons), "、".join("(%d,%d)=%r" % (x, y, g[y][x])
                                                 for (x, y) in mons)))
    if len(mons) < 3:
        probs.append("怪物只 %d 只（要求 ≥3）" % len(mons))

    print("\n逐门诊断：")
    room_sets = []
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] not in "YBR":
                continue
            after = reach(g, st, {(x, y)})
            lost = sorted(p for p in base if p not in after)
            room_sets.append(set(lost))
            loot = [(a, b, g[b][a]) for (a, b) in lost if g[b][a] in VALUABLE]
            desc = "、".join("%r@(%d,%d)" % (c, a, b) for (a, b, c) in loot) or "（无）"
            okn = 4 <= len(lost) <= 14
            okl = len(loot) >= 3
            print("  门(%d,%d)  锁 %2d 格  内容 %d 件：%s   %s%s" % (
                x, y, len(lost), len(loot), desc,
                "✓" if okn else "**格数**",
                "" if okl else "  **内容<3**"))
            if not okn:
                probs.append("门(%d,%d) 锁 %d 格（要求 4~14）" % (x, y, len(lost)))
            if not okl:
                probs.append("门(%d,%d) 后只 %d 件" % (x, y, len(loot)))

    # ★ 怪不能放进房间
    for k, rs in enumerate(room_sets):
        for (mx, my) in mons:
            if (mx, my) in rs:
                probs.append("怪(%d,%d) 在房间里（房间里只放好东西）" % (mx, my))

    flat = "".join(rows)
    for d, k2, name in (("Y", "y", "黄"), ("B", "b", "蓝"), ("R", "r", "红")):
        nd, nk = flat.count(d), flat.count(k2)
        if nd != nk:
            probs.append("%s门 %d / %s钥匙 %d（必须相等）" % (name, nd, name, nk))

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
        probs.append("第 9 行 x=2..9 必须纯空地，实际 x=%s" % bad)

    return probs


if __name__ == "__main__":
    print("=== F1（3×3 房间 + 3 只怪）===")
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

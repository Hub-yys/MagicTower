# -*- coding: utf-8 -*-
"""第一百六十四改：**钥匙是跨层的全局资源**，不是每层自给自足。

## 用户的原话（关键）

> 「不是钥匙和门的问题，又不是每个关卡都需要门和钥匙，
>   门的钥匙可以在上面的关卡，也可以在下面的关卡，也可以在某一关卡的门里」

我一直把"钥匙/门"当成**每层内部**的配平问题，错了。

魔塔的钥匙是**全局资源**：

```
F5 的钥匙  →  带回 F2 开那里的门
F1 的门里  →  藏着 F6 才要用的钥匙
某几层      →  完全没有门（纯资源层 / 纯战斗层）
```

代码层面已经支持：
- `change_floor()` 只改 `m_floor`，**不动 `m_key_yellow/blue/red`** → 钥匙跨层保留
- 每层地图状态持久（开过的门不还原）→ 可以回下层开门

## 全局经济设计（照 24 层魔塔）

| | 24层魔塔 | 本作目标 |
|---|---|---|
| 黄门 : 黄钥 | 61 : 76（钥多 25%） | 30 : 38 |
| 蓝门 : 蓝钥 | 32 : 29（钥缺 10%） | 4 : 3 |
| 红门 : 红钥 | 20 : 15（钥缺 25%，必须选） | 2 : 2 |

**黄钥匙宽松、蓝钥匙略紧、红钥匙必须选** —— 这才是真实的手感。

## 十层角色分配（不再每层都塞门）

| 层 | 角色 | 内容 |
|---|---|---|
| **F1** | **教学 / 无门** | 纯走廊 + 怪 + 宝石 + 2 把黄钥匙（给上层用） |
| **F2** | 资源层 | 2 扇黄门（门后宝石），钥匙来自 F1 |
| **F3** | 战斗层 | 无门，怪多，铁剑 |
| **F4** | 资源层 | 3 扇黄门，其中 1 扇门里放 2 把钥匙（连环） |
| **F5** | 商店层 | 1 扇蓝门，蓝钥匙在 F6 |
| **F6** | 钥匙层 | 无门，2 把蓝钥匙（给 F5/F7） |
| **F7** | 资源层 | 1 扇蓝门 + 2 扇黄门 |
| **F8** | 红门层 | 1 扇红门，红钥匙在 F9 |
| **F9** | 钥匙层 | 无门，红钥匙 + 蓝钥匙 |
| **F10** | 终局 | 1 扇红门 + 塔主 |

**F1、F3、F6、F9 四层完全没有门。**

## 判据（全局，不是每层）

1. **全塔**黄钥匙 ≥ 黄门数
2. **全塔**蓝钥匙 ≥ 蓝门数 - 1（允许差 1 把做取舍）
3. **全塔**红钥匙 ≥ 红门数（红门少，必须都开）
4. 每层可达 ≥50 / 决策 ≥25
5. 每扇门后 ≥3 件
6. **能通关**（这是硬性要求）

## 本轮只做 F1

F1 = **教学层，无门**。让玩家第一层就学会"走路、打怪、捡东西"，
不被门和钥匙干扰。2 把黄钥匙送给 F2 用。
"""
import io
import re

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))
VALUABLE = set("gG$pPADC") | set("ybr") | set("0123456789") | set("acdefhijkl")
MONSTERS = set("123456789") | set("acdefhijkl")

# ============================================================================
# F1：教学层，**没有门**
#
#   结构：一条环形的走廊 + 中间的隔墙
#   内容：3 只怪（水母）、4 件宝石、2 把黄钥匙（给 F2 用）
#
#   ✓ 无门 → 玩家第一层学会走路/打怪/捡东西
#   ✓ 有 2 把黄钥匙 → 到 F2 就能开门，形成跨层依赖
# ============================================================================
F1 = [
    "###########",
    "#........<#",
    "#.........#",
    "#..g...g..#",
    "#..#...#..#",
    "#....1....#",
    "#..C...C..#",
    "#..#...#..#",
    "#..1y.y1..#",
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


def check(rows, fl=1, expect_doors=0):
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

    up = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == "<"]
    if up:
        print("上楼 %s 可达 = %s" % (str(up[0]), str(up[0] in base)))
        if up[0] not in base:
            probs.append("上楼不可达")

    mons = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in MONSTERS]
    print("怪物 %d 只" % len(mons))
    if len(mons) < 3:
        probs.append("怪物只 %d 只（要求 ≥3）" % len(mons))

    doors = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "YBR"]
    if expect_doors is not None and len(doors) != expect_doors:
        probs.append("门 %d 扇（本层设计要求 %d 扇）" % (len(doors), expect_doors))

    flat = "".join(rows)
    print("黄钥匙 %d 把（本层无门，这些是给上层用的）" % flat.count("y"))

    bad = [x for x in range(2, 10) if g[9][x] != "."]
    if bad:
        probs.append("第 9 行 x=2..9 必须纯空地，实际 x=%s" % bad)

    return probs


if __name__ == "__main__":
    print("=== F1（教学层，**无门**）===")
    for r in F1:
        print("   " + r)
    print()
    p = check(F1, 1, expect_doors=0)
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

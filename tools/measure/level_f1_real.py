# -*- coding: utf-8 -*-
"""第一百六十三改：**按 24 层魔塔的真实数据重做 F1**。

## 查到的真实数据（B站《关于魔塔24层中钥匙与门的简单研究》）

```
黄钥匙 76 把 / 黄门 61 扇    ← 钥匙**溢出**，随便用
蓝钥匙 29 把 / 蓝门 32 扇    ← 略缺
红钥匙 15 把 / 红门 20 扇    ← 缺，必须选
```

**黄钥匙远多于黄门。** 我之前的"钥匙要比门少"是完全错的。

### 门的三种分类（原文）

| 类型 | 定义 | 24层魔塔里的数量 |
|---|---|---|
| **主线门** | 不开**绝对不可能通关** | 黄 12 / 蓝 8 / 红 12 |
| **资源门** | 门内是经验/金币/钥匙，不和主线挂钩 | 大多数黄门 |
| **捷径门** | 开了能抄近路，但不必须 | 少量蓝/红门 |

**绝大多数黄门是资源门** —— 里面是宝石、血瓶、钥匙，不是卡点。

### 真实 1F（攻略原文）

> **1F**：清怪上 2 楼
> **1F**：左上开黄门拿红宝石血钥匙，杀白骨人
> **1F**：左下角拿飞行器

**1F 是一座"资源层"**：多扇黄门，门后是红宝石、血、钥匙；有怪；有特殊道具。

对照 1F 的实际构成（文章穷举）：**11 把黄钥匙 / 5 扇黄门**，比例 **2.2 : 1**。

## 本轮改法

| 项 | 之前（错） | 现在（照抄真实） |
|---|---|---|
| 钥匙 : 门 | 2 : 2（刚好） | **5 : 2**（钥匙溢出） |
| 门后内容 | 3 件 | 3~4 件（资源门） |
| 房间尺寸 | 3×3 九格 | 3×3 九格（保持用户要求） |
| 怪物 | 3 只 | 3 只 |

**钥匙给够，玩家开门是"赚"，不是"被卡"。**

## 判据

| 判据 | 要求 |
|---|---|
| 门后格数 | 6~14（3×3 房间 + 门） |
| 门后内容 | ≥3 件 |
| 可达 / 决策 | ≥50 / ≥25 |
| **钥匙 ≥ 门数** | 新增（照抄真实比例） |
| 怪物 | ≥3 只 |
| 怪物不在房间里 | ✓ |
"""
import io
import re

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))
VALUABLE = set("gG$pPADC") | set("ybr") | set("0123456789") | set("acdefhijkl")
MONSTERS = set("123456789") | set("acdefhijkl")

# ============================================================================
# F1：两个 3×3 房间（门后各 4 件资源）+ 5 把黄钥匙 + 3 只怪
#     钥匙 5 : 门 2 —— 照抄真实魔塔"黄钥匙溢出"的比例
# ============================================================================
F1 = [
    "###########",
    "#gCg#GgG#<#",   # 房间A 顶行 / 房间B 顶行
    "#.g.#.C.#.#",   # 房间内部
    "#.C.#.g.#.#",   # 房间内部
    "##Y###Y#..#",   # 门A(2,4)  门B(6,4)
    "#.........#",   # 大厅
    "#.y.1...y.#",   # 钥匙 + 怪
    "#.........#",
    "#.y.1y1.y.#",   # 钥匙 + 怪 ×2
    "#@........#",   # 出生（第 9 行纯空地）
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

    up = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == "<"]
    if up:
        print("上楼 %s 可达 = %s" % (str(up[0]), str(up[0] in base)))
        if up[0] not in base:
            probs.append("上楼不可达")

    mons = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in MONSTERS]
    print("怪物 %d 只：%s" % (len(mons), "、".join("(%d,%d)" % (x, y) for (x, y) in mons)))
    if len(mons) < 3:
        probs.append("怪物只 %d 只（要求 ≥3）" % len(mons))

    print("\n逐门诊断：")
    room_sets = []
    nd_doors = 0
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] not in "YBR":
                continue
            nd_doors += 1
            after = reach(g, st, {(x, y)})
            lost = sorted(p for p in base if p not in after)
            room_sets.append(set(lost))
            loot = [(a, b, g[b][a]) for (a, b) in lost if g[b][a] in VALUABLE]
            desc = "、".join("%r@(%d,%d)" % (c, a, b) for (a, b, c) in loot) or "（无）"
            okn = 6 <= len(lost) <= 14
            okl = len(loot) >= 3
            print("  门(%d,%d)  锁 %2d 格  内容 %d 件：%s   %s%s" % (
                x, y, len(lost), len(loot), desc,
                "✓" if okn else "**格数**",
                "" if okl else "  **内容<3**"))
            if not okn:
                probs.append("门(%d,%d) 锁 %d 格（要求 6~14）" % (x, y, len(lost)))
            if not okl:
                probs.append("门(%d,%d) 后只 %d 件" % (x, y, len(loot)))

    for rs in room_sets:
        for (mx, my) in mons:
            if (mx, my) in rs:
                probs.append("怪(%d,%d) 在房间里（房里只放好东西）" % (mx, my))

    # ★ 照抄真实魔塔：黄钥匙溢出，钥匙数 ≥ 门数
    flat = "".join(rows)
    for d, k, name in (("Y", "y", "黄"), ("B", "b", "蓝"), ("R", "r", "红")):
        nd, nk = flat.count(d), flat.count(k)
        print("%s门 %d 扇 / %s钥匙 %d 把" % (name, nd, name, nk))
        if nd > 0 and nk < nd:
            probs.append("%s钥匙 %d < %s门 %d（真实魔塔里%s钥匙是够用的）"
                         % (name, nk, name, nd, name))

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
    print("=== F1（照抄真实魔塔：钥匙 5 : 门 2）===")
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

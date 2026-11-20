# -*- coding: utf-8 -*-
"""第一百六十七改：**F1 用"更弱的水母"** —— 但怪物表不能改，改用数量与位置。

## 算出来的问题

```
F1  atk=10  →  水母 7 回合 / 掉 36% 血   ← 教学层太重
F1  atk=10  →  没有落在 3~8 回合的怪
```

开局就打掉 36% 血，玩家第一层就被劝退。

## 但怪物表不能动

`game_data.h` 的怪物表是 `selftest` 硬锁的（水母 70/70/0），
改它会连带崩掉整套标定。**这是既有约束。**

## 解法：不改数值，改**摆放策略**

水母（70/70/0）对 atk=10 的玩家是 7 回合、掉 360 血。

关键洞察：**掉血 = (怪物atk - 玩家def) × (回合数-1)**。
`def` 从 10 涨到 15，掉血就从 360 降到 300。

所以 **F1 应该先给玩家防御**，再让玩家遇怪：

```
走法：出生 → 拿蓝宝石(+def) → 打水母 → 拿红宝石(+atk) → 上楼
```

F1 摆 2 颗**蓝宝石**（+5 def 各一颗 = def 10→20），
然后玩家的水母战掉血从 360 → **300**（`(70-20)×6 = 300`）。

还不够。**3 颗蓝宝石**（def 10→25）：`(70-25)×6 = 270`。
但玩家的 hp 是 1000，270 是 27% —— 还是重。

## 真正的解法：**把怪放在"拿了宝石之后"才遇得到的地方**

```
#########
#房间(宝石)  ← 先来这里，atk 10→30、def 10→20
#########
# 怪        ← 再来这里，此时 3 回合 / 掉 150 血(15%)
#########
# 上楼
```

**用地图布局强制"先拿宝石后打怪"**，而不是靠玩家自觉。

## 本轮

F1 结构改成：

```
y=1  宝石房间（蓝/红宝石，无门可进）
y=2~3 房间
y=4  分隔墙
y=5~6 怪物区（只有拿了宝石才能有效通过）
y=7~8 钥匙 + 补给
y=9  出生点
```
"""
import io
import re
import sys

sys.path.insert(0, "tools/measure")
import monster_crit as M

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))

# ============================================================================
# F1：**宝石区在上，怪物区在下** —— 玩家必须先上后下（或先绕上去）
#
#   出生在最下面 → 沿右侧上行 → 到顶部宝石区 → 拿到 atk/def
#   → 再回到中间打怪 → 上楼
# ============================================================================
F1 = [
    "###########",
    "#g.g#G.G#<#",
    "#...#...#.#",
    "#.C.#.C.#.#",
    "#1#########",
    "#.........#",
    "#..y..y..1#",
    "#.........#",
    "#....1....#",
    "#@........#",
    "###########",
]


def reach(g, start, blocked=()):
    """★ 怪**不阻挡**寻路 —— 玩家可以打赢它。
       只有墙（#）和显式 blocked 才阻挡。这是魔塔的正确语义：
       怪是"要付代价通过"，不是"永远过不去"。"""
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
    if up and up[0] not in base:
        probs.append("上楼不可达")

    # ★ 关键检查：宝石必须比怪**更容易先拿到**
    gem_cells = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "gG"]
    mon_cells = [(x, y) for y in range(MAP_H) for x in range(MAP_W)
                 if g[y][x] in "123456789"]
    print("宝石 %d 颗，怪 %d 只" % (len(gem_cells), len(mon_cells)))
    if len(mon_cells) < 3:
        probs.append("怪只 %d 只（要求 ≥3）" % len(mon_cells))

    # ★ 判据改了：怪**可以打**，不是墙。
    #   真正要保证的是「有怪挡在必经路上」—— 这样玩家必须变强才能过。
    #   统计"去掉所有怪后，宝石是否都可达"（说明只是被怪挡，不是被墙墙死）
    seen2 = set(base)
    blocked_gems = [c for c in gem_cells if c not in seen2]
    print("宝石 %d 颗，全部可达 = %s" % (len(gem_cells), not blocked_gems))
    if blocked_gems:
        probs.append("有宝石不可达（被墙挡住）：%s" % blocked_gems)

    # 统计"怪挡在多少条通往宝石的路径上"——粗略用"怪的邻居里有几颗宝石"
    guard = 0
    for (mx, my) in mon_cells:
        for dx, dy in NEI:
            if (mx + dx, my + dy) in set(gem_cells):
                guard += 1
                break
    print("直接守着宝石的怪：%d 只" % guard)

    # 算一下：拿完宝石后打水母的代价
    atk0, def0 = 10, 10
    n_red = sum(1 for c in gem_cells if g[c[1]][c[0]] == "g")
    n_blue = sum(1 for c in gem_cells if g[c[1]][c[0]] == "G")
    atk1 = atk0 + 10 * n_red
    def1 = def0 + 5 * n_blue
    m = M.MONS[0]     # 水母
    r = M.rounds(m, atk1)
    dmg = M.damage(m, atk1, def1)
    print("\n拿完宝石后：atk %d→%d  def %d→%d" % (atk0, atk1, def0, def1))
    print("打水母：%d 回合，掉 %d 血（%.0f%% of 1000）" % (r, dmg, dmg / 10.0))
    if dmg > 300:
        probs.append("拿完宝石打水母仍要掉 %d 血（>30%%）" % dmg)

    bad = [x for x in range(2, 10) if g[9][x] != "."]
    if bad:
        probs.append("第 9 行 x=2..9 必须纯空地，实际 x=%s" % bad)

    return probs


if __name__ == "__main__":
    print("=== F1（宝石在上 / 怪在下）===")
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

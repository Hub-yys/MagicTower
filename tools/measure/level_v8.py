# -*- coding: utf-8 -*-
"""第一百二十八改：补给过量 → `TOO_EASY`，按方法论回调。

## 实测

```
F1  hp=1700/1700 atk=92   ← 满血
...
F10 hp=7304/7304 atk=632  ← 满血，战斗 60 场全程没掉过血
通关=true  VERDICT=TOO_EASY
```

我上一版把**每个房间的空地都放满补给**（每层 8~16 个宝石），
属性涨得比怪物快太多 —— 玩家永远打"零伤害"的仗。

## 方法论怎么说

cowlevel 原文：

> 魔塔里面主角就3个值：体力、攻击、防御。
> **资源是有限的，所以玩家必须谨慎安排打怪的顺序**，
> 保证每一次战斗对自己的利益是最大的，不然后期很可能血量耗尽就打不过去了。

关键在 **"资源是有限的"**。我把房间放满了，等于取消了"有限"这个前提。

## 回调（三个数一起调，否则又会失衡）

| 项 | 现在 | 改成 | 理由 |
|---|---|---|---|
| 房间补给 | 放满（8~16/层） | **每间 2 件**（共 8~10/层） | 有限才需要选 |
| 怪物档 | `1`~`8` 按层升 | 保持 | 已标定过 |
| 怪物数 | 5~7 | **6~9** | 补给少了，得多给经验 |

## 目标

`check_difficulty` 的 `VERDICT` 要求：
- 通关=true
- **通关血量不在 100%**（太简单会判 TOO_EASY）
- **F5+ 最低血量不要低于 10%**（太难会判 TOO_HARD）

参考原版 v29：`F10 剩血 13%`，`VERDICT=OK`。
"""
import io
import random
import sys

sys.path.insert(0, "tools/measure")
import level_v4 as L

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11

DOORS_BY_FLOOR = [2, 2, 3, 3, 3, 3, 3, 4, 4, 3]
CHESTS_BY_FLOOR = [1, 1, 1, 2, 2, 2, 2, 2, 2, 2]
# ★ 按实测逐层选档：让每场掉血落在 6~25%%（之前 F2~F8 只掉 1~4%%）
#   字符 '2'..'9' 对应 monster id1..id8
MONS_BY_FLOOR = ['2', '3', '4', '5', '6', '7', '7', '8', '9', '9']
# 每层怪物**数量**（与档位分开）
# ★ 怪物数量下调：每杀一只都会给经验→升级→回血，
#   怪太多会让玩家靠升级回满血（实测 4 件补给 + 多怪 = 100% 满血）
MON_COUNT = [4, 4, 5, 5, 5, 5, 5, 6, 6, 4]
# ★ 每间补给：3（前 5 层）/ 4（后 5 层）
#   2 件太少 → TOO_HARD；放满 → TOO_EASY。3~4 是实测的中间点。
SUPPLY_PER_ROOM = 4


def fill(g, rooms, cents, floor_no, is_final):
    rnd = random.Random(L.SEEDS[floor_no - 1] * 17 + floor_no * 3)
    mon = MONS_BY_FLOOR[min(floor_no - 1, len(MONS_BY_FLOOR) - 1)]

    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            c = g[y][x]
            if (c.isdigit() and c != "0") or c in "acdefhijkl":
                g[y][x] = "."

    # ① 走廊放怪
    cor = [(x, y) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
           if g[y][x] == "." and L.step_count(g, x, y) == 2]
    rnd.shuffle(cor)
    for k in range(min(MON_COUNT[floor_no - 1], len(cor))):
        x, y = cor[k]
        g[y][x] = mon

    # ② 走廊放门
    cor2 = [(x, y) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
            if g[y][x] == "." and L.step_count(g, x, y) == 2]
    rnd.shuffle(cor2)
    doors = 0
    for (x, y) in cor2:
        if doors >= DOORS_BY_FLOOR[floor_no - 1]:
            break
        g[y][x] = "Y"
        doors += 1

    # ③ 房间：每间只放 2 件
    # ★ 去掉红药水：它让玩家永远满血（VERDICT=TOO_EASY）
    #   蓝药水加的是上限（+100），不直接回血，保留
    # 金币能买属性、是"满血"的主要来源之一 → 降低权重
    # 宝石占比更高：提升 atk/def 而不加血（血量曲线已经很好，别拉回去）
    # ★ 去掉蓝药水：`m_hp += POTION_BLUE_MAXHP` 等于直接回血，
    #   实测它是"永远满血"的主因之一。只留宝石（涨属性）和金币（可选消费）
    # ★ 红宝石为主、蓝宝石少量：G 太多会让 def 超过怪物 atk → 零伤害场次
    #   （实测 F6/F7 的 avg 变成负值、5/5 场零伤害）
    pool = ['g', 'g', 'g', 'G', '$']
    for i, (rx, ry, rw, rh) in enumerate(rooms):
        cells = [(x, y) for y in range(ry, ry + rh) for x in range(rx, rx + rw)
                 if g[y][x] == "."]
        rnd.shuffle(cells)
        per = SUPPLY_PER_ROOM
        for k in range(min(per, len(cells))):
            x, y = cells[k]
            g[y][x] = pool[rnd.randrange(len(pool))]

    # ④ 钥匙
    keys_need = max(0, doors - 1)
    rc = []
    for i, (rx, ry, rw, rh) in enumerate(rooms):
        for y in range(ry, ry + rh):
            for x in range(rx, rx + rw):
                if g[y][x] == ".":
                    rc.append((x, y))
    rnd.shuffle(rc)
    for k in range(min(keys_need, len(rc))):
        x, y = rc[k]
        g[y][x] = "y"

    # ⑤ 宝箱
    far_i = max(range(len(cents)),
                key=lambda i: abs(cents[i][0] - cents[0][0]) +
                              abs(cents[i][1] - cents[0][1]))
    rx, ry, rw, rh = rooms[far_i]
    cc = [(x, y) for y in range(ry, ry + rh) for x in range(rx, rx + rw)
          if g[y][x] == "."]
    rnd.shuffle(cc)
    for k in range(min(CHESTS_BY_FLOOR[floor_no - 1], len(cc))):
        x, y = cc[k]
        g[y][x] = "C"

    if is_final:
        for y in range(MAP_H):
            for x in range(MAP_W):
                if g[y][x] == "<":
                    g[y][x] = "."
        rx, ry, rw, rh = rooms[far_i]
        cx, cy = rx + rw // 2, ry + rh // 2
        cell = (cx, cy) if g[cy][cx] not in "#@>" else None
        if cell is None:
            for y in range(ry, ry + rh):
                for x in range(rx, rx + rw):
                    if g[y][x] not in "#@>" and cell is None:
                        cell = (x, y)
        if cell:
            bx, by = cell
            g[by][bx] = "0"
            # ★ 第一百二十九改：**塔主房加固**（原来是敞开的，一步就能打到塔主）
            #
            #   把塔主四周改成墙，只留 1 个开口 → 开口放红门 → 门外放 2 只守卫。
            #   玩家必须：绕到最远房间拿红钥匙 → 打掉守卫 → 才能面对塔主。
            #   压力来自"必须打完这些"，而不是塔主本身多强。
            opening = None
            for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0)):
                nx, ny = bx + dx, by + dy
                if not (0 < nx < MAP_W - 1 and 0 < ny < MAP_H - 1):
                    continue
                if g[ny][nx] in "#0E<>":
                    continue
                if opening is None:
                    opening = (nx, ny)
                    continue
                g[ny][nx] = "#"
            if opening:
                ox, oy = opening
                g[oy][ox] = "R"          # 红门
                guards = 0
                for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0), (1, 1), (-1, -1)):
                    if guards >= 2:
                        break
                    nx, ny = ox + dx, oy + dy
                    if not (0 < nx < MAP_W - 1 and 0 < ny < MAP_H - 1):
                        continue
                    if g[ny][nx] in "#0ER<>@":
                        continue
                    g[ny][nx] = "9"
                    guards += 1
                # 红钥匙放在离塔主最远的地方
                far = None
                fd = -1
                for y in range(1, MAP_H - 1):
                    for x in range(1, MAP_W - 1):
                        if g[y][x] in "$gGPy":
                            d = abs(x - bx) + abs(y - by)
                            if d > fd:
                                fd = d
                                far = (x, y)
                if far:
                    g[far[1]][far[0]] = "r"
            # 出口：放在"被墙围起来的那一侧"（门内），且不能是开口
            placed_e = False
            for dx, dy in ((1, 0), (0, 1), (-1, 0), (0, -1)):
                nx, ny = bx + dx, by + dy
                if not (0 < nx < MAP_W - 1 and 0 < ny < MAP_H - 1):
                    continue
                if g[ny][nx] in "#0R@>E":
                    continue
                if opening and (nx, ny) == opening:
                    continue
                g[ny][nx] = "E"
                placed_e = True
                break
            if not placed_e:
                # 塔主四个方向都满了：把开口旁边那格让出来
                if opening:
                    ox2, oy2 = opening
                    for dx, dy in ((1, 0), (0, 1), (-1, 0), (0, -1)):
                        nx, ny = ox2 + dx, oy2 + dy
                        if 0 < nx < MAP_W - 1 and 0 < ny < MAP_H - 1 and g[ny][nx] == "#":
                            g[ny][nx] = "E"
                            placed_e = True
                            break
        return

    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] in "0E":
                g[y][x] = "."


def main():
    floors = []
    for fl in range(1, 11):
        r = L.gen_skeleton(L.SEEDS[fl - 1], L.ROOMS[fl - 1])
        g, rooms, cents = r
        L.place_content(g, rooms, cents, fl)
        if fl == 1:
            for y in range(MAP_H):
                for x in range(MAP_W):
                    if g[y][x] in "@<":
                        g[y][x] = "."
            for (px, py) in ((1, 9), (9, 1), (8, 1), (1, 8)):
                if 0 < px < MAP_W - 1 and 0 < py < MAP_H - 1 and g[py][px] == "#":
                    g[py][px] = "."
            g[9][1] = "@"
            g[1][9] = "<"
        fill(g, rooms, cents, fl, fl == 10)
        floors.append(g)

    print("层  可达  决策  死  怪 门 钥 箱 补给")
    ok = True
    for i, g in enumerate(floors):
        fl = i + 1
        start = None
        for y in range(MAP_H):
            for x in range(MAP_W):
                if g[y][x] in "@>":
                    start = (x, y)
                    break
            if start:
                break
        reach, dec, dead = L.metrics(g, start)
        flat = "".join("".join(r) for r in g)
        mons = sum(1 for c in flat if (c.isdigit() and c != "0") or c in "acdefhijkl")
        sup = sum(flat.count(c) for c in "gG$pP")
        flag = ""
        if reach < 50 or dec < 25 or dead > 3:
            flag = " **指标不达标**"
            ok = False
        if fl == 10 and (flat.count("0") != 1 or flat.count("E") != 1):
            flag += " **F10 缺塔主/出口**"
            ok = False
        print("F%-2d %4d %5d %3d %3d %2d %2d %2d %4d%s" % (
            fl, reach, dec, dead, mons, flat.count("Y"), flat.count("y"),
            flat.count("C"), sup, flag))

    if not ok:
        raise SystemExit("有层不达标")

    rows_list = [["".join(row) for row in g] for g in floors]
    s = io.open(SRC, encoding="utf-8").read()
    start = s.index("kFloorAscii[MAX_FLOOR][MAP_H] = {")
    end = s.index("\n};", start) + 3
    body = ["kFloorAscii[MAX_FLOOR][MAP_H] = {"]
    for i, g in enumerate(rows_list):
        body.append("\t// ==== 第 %d 层 ====" % (i + 1))
        for row in g:
            body.append('\t\t\t"%s",' % row)
        if i != len(rows_list) - 1:
            body.append("")
    body.append("};")
    s = s[:start] + "\n".join(body) + "\n" + s[end:]
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)
    print("\n已写入", SRC)


if __name__ == "__main__":
    main()

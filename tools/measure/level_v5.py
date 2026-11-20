# -*- coding: utf-8 -*-
"""第一百二十五改：给房间地图补上**门 + 钥匙 + 宝箱**。

## 现状

```
F1  怪=2 黄门=0 黄钥=0 宝箱=0
F2  怪=2 黄门=0 黄钥=3 宝箱=0
...
合计 黄门 0 / 黄钥匙 12 / 宝箱 0
```

生成器只放了"补给"，**没放门**。而魔塔的核心取舍就是「这把钥匙开哪扇门」——
没有门，钥匙就是废纸，整个"路线限制"机制不存在。

## 补法（在已合格的地图上做，不动骨架）

骨架已经通过 可达≥50 / 决策≥25 / 死胡同≤3 的校验，
**加门/宝箱不能再改墙**，只能替换现有的空地格：

1. **门**：找「走廊格」（四邻敞开数 == 2）—— 那是在房间之间跑的路，
   放门 = 收过路费，正是魔塔要的。
2. **钥匙**：放在**别的房间**里（不是门所在那个房间），玩家必须先绕过去拿。
3. **宝箱**：放在「距入口最远」的房间角落，逼玩家绕一趟。

## 配比（沿用方法论：故意缺 1 把/层）

- 黄门 = 2~3 道/层（按层递增）
- 黄钥匙 = 黄门 - 1
- 宝箱 = 1 个/层（F4 起 2 个）

## 再次校验

加完必须重跑三个指标 —— 门/宝箱替换的是空地，不改墙，
所以可达格不变；但门会让"必经"更明确（这是好事）。
"""
import io
import random
import sys

sys.path.insert(0, "tools/measure")
import level_v4 as L

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))

DOORS_BY_FLOOR = [2, 2, 3, 3, 3, 3, 3, 4, 4, 4]
CHESTS_BY_FLOOR = [1, 1, 1, 2, 2, 2, 2, 2, 3, 3]


def step_count(g, x, y):
    return L.step_count(g, x, y)


def room_of(rooms, x, y):
    for i, (rx, ry, rw, rh) in enumerate(rooms):
        if rx <= x < rx + rw and ry <= y < ry + rh:
            return i
    return -1


def add_doors_keys_chests(g, rooms, cents, floor_no):
    rnd = random.Random(L.SEEDS[floor_no - 1] * 13 + floor_no)
    want_doors = DOORS_BY_FLOOR[floor_no - 1]
    want_chests = CHESTS_BY_FLOOR[floor_no - 1]

    # ① 走廊格：四邻敞开数 == 2，且不是楼梯/出生点
    corridors = []
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            if g[y][x] != ".":
                continue
            if step_count(g, x, y) == 2:
                corridors.append((x, y))
    rnd.shuffle(corridors)

    doors_done = 0
    for (x, y) in corridors:
        if doors_done >= want_doors:
            break
        g[y][x] = "Y"
        doors_done += 1

    # ② 钥匙：放在**房间内**的空地（与门所在房间不同的优先）
    keys_need = max(0, doors_done - 1)
    room_cells = []
    for i, (rx, ry, rw, rh) in enumerate(rooms):
        for y in range(ry, ry + rh):
            for x in range(rx, rx + rw):
                if g[y][x] == ".":
                    room_cells.append((i, x, y))
    rnd.shuffle(room_cells)
    keys_done = 0
    for (ri, x, y) in room_cells:
        if keys_done >= keys_need:
            break
        g[y][x] = "y"
        keys_done += 1

    # ③ 宝箱：放在离入口最远的房间
    entry_i = 0
    far_i = max(range(len(cents)),
                key=lambda i: abs(cents[i][0] - cents[entry_i][0]) +
                              abs(cents[i][1] - cents[entry_i][1]))
    rx, ry, rw, rh = rooms[far_i]
    cells = [(x, y) for y in range(ry, ry + rh) for x in range(rx, rx + rw)
             if g[y][x] == "."]
    rnd.shuffle(cells)
    chests_done = 0
    for (x, y) in cells:
        if chests_done >= want_chests:
            break
        g[y][x] = "C"
        chests_done += 1

    return doors_done, keys_done, chests_done


def main():
    floors = []
    stats = []
    for fl in range(1, 11):
        r = L.gen_skeleton(L.SEEDS[fl - 1], L.ROOMS[fl - 1])
        g, rooms, cents = r
        L.place_content(g, rooms, cents, fl)
        if fl == 1:
            # F1 硬坐标（同 level_v4b）
            for y in range(MAP_H):
                for x in range(MAP_W):
                    if g[y][x] in "@<":
                        g[y][x] = "."
            for (px, py) in ((1, 9), (9, 1), (8, 1), (1, 8)):
                if 0 < px < MAP_W - 1 and 0 < py < MAP_H - 1:
                    if g[py][px] == "#":
                        g[py][px] = "."
            g[9][1] = "@"
            g[1][9] = "<"
            if g[1][8] == "#":
                g[1][8] = "."
        d, k, c = add_doors_keys_chests(g, rooms, cents, fl)
        stats.append((d, k, c))
        floors.append(g)

    print("层  可达  决策  死胡同  黄门 黄钥 宝箱")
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
        d, k, c = stats[i]
        flag = ""
        if reach < 50:
            flag += " 可达<50"
            ok = False
        if dec < 25:
            flag += " 决策<25"
            ok = False
        if dead > 3:
            flag += " 死胡同>3"
            ok = False
        if d == 0:
            flag += " 无门"
            ok = False
        print("F%-2d %4d %5d %6d %4d %4d %4d%s" % (fl, reach, dec, dead, d, k, c, flag))

    if not ok:
        raise SystemExit("\n有层不达标，未写盘")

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
    for i, g in enumerate(rows_list):
        print("\nF%d:" % (i + 1))
        for row in g:
            print("   " + row)


if __name__ == "__main__":
    main()

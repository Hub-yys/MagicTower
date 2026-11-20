# -*- coding: utf-8 -*-
"""第一百二十六改：补**成长物密度**与**怪物数** —— 让 atk 能涨到打得过塔主。

## 实测（新房间地图）

```
F1  atk=30    F4  atk=54    F7  atk=74    F10 atk=144
                                        ↑ 塔主 def=220，打不动
通关=false  战斗=10   VERDICT=TOO_HARD
```

对照原版 v29：`F10 atk=619 def=342` —— 差 4 倍多。

## 根因

我 `place_content()` 里每个房间只放 **2~3 件**补给，
而原版每层有 **5~10 件宝石/金币**。

成长物的数量直接决定终层属性，而终层属性决定能不能打过塔主。
这是**单调的因果**，不是平衡问题。

## 补法

1. **每个房间放满**（房间内除了门/钥匙/宝箱，其余空地都放补给），
   而不是只放 2~3 件 —— 房间本来就该是"收获区"。
2. **怪物从 2~4 只提到 5~7 只** —— 原版每层 3~4 只但地图大，
   新地图可达 52~64 格，按比例该有 5~7 只。
3. 补完重跑 `check_difficulty`，要求 `VERDICT=OK`。

## 注意

怪多不等于难 —— `check_difficulty` 的自动玩家会挑"打得动"的打，
怪放多了它反而有更多经验/金币来源，属性涨得更快。
所以**同时**要提高成长物，两者一起调才有效。
"""
import io
import random
import sys

sys.path.insert(0, "tools/measure")
import level_v4 as L

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11

DOORS_BY_FLOOR = [2, 2, 3, 3, 3, 3, 3, 4, 4, 4]
CHESTS_BY_FLOOR = [1, 1, 1, 2, 2, 2, 2, 2, 3, 3]
# ★ 怪物数：按可达格比例（约 1 只 / 9 格）
MONS_BY_FLOOR = [5, 5, 6, 6, 6, 6, 6, 7, 7, 7]


def add_everything(g, rooms, cents, floor_no):
    rnd = random.Random(L.SEEDS[floor_no - 1] * 17 + floor_no * 3)

    # ---- ① 走廊放怪（必经战）----
    mon = L.MON_BY_FLOOR[floor_no - 1]
    # 清掉原有怪，重新放
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            c = g[y][x]
            if (c.isdigit() and c != "0") or c in "acdefhijkl":
                g[y][x] = "."
    corridors = [(x, y) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
                 if g[y][x] == "." and L.step_count(g, x, y) == 2]
    rnd.shuffle(corridors)
    n_mon = min(MONS_BY_FLOOR[floor_no - 1], len(corridors))
    for k in range(n_mon):
        x, y = corridors[k]
        g[y][x] = mon

    # ---- ② 走廊放门 ----
    doors = DOORS_BY_FLOOR[floor_no - 1]
    corridors2 = [(x, y) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
                  if g[y][x] == "." and L.step_count(g, x, y) == 2]
    rnd.shuffle(corridors2)
    doors_done = 0
    for (x, y) in corridors2:
        if doors_done >= doors:
            break
        g[y][x] = "Y"
        doors_done += 1

    # ---- ③ 房间内**放满**补给 ----
    # 优先级：宝石(g/G) > 金币($) > 药水(p/P) > 钥匙(y)
    pool = ["g", "g", "G", "G", "$", "$", "p", "P"]
    for i, (rx, ry, rw, rh) in enumerate(rooms):
        cells = [(x, y) for y in range(ry, ry + rh) for x in range(rx, rx + rw)
                 if g[y][x] == "."]
        rnd.shuffle(cells)
        for (x, y) in cells:
            g[y][x] = pool[rnd.randrange(len(pool))]

    # ---- ④ 钥匙 ----
    keys_need = max(0, doors_done - 1)
    room_cells = []
    for i, (rx, ry, rw, rh) in enumerate(rooms):
        for y in range(ry, ry + rh):
            for x in range(rx, rx + rw):
                if g[y][x] in "gG$pP":
                    room_cells.append((x, y))
    rnd.shuffle(room_cells)
    for k in range(min(keys_need, len(room_cells))):
        x, y = room_cells[k]
        g[y][x] = "y"

    # ---- ⑤ 宝箱：最远的房间 ----
    want = CHESTS_BY_FLOOR[floor_no - 1]
    far_i = max(range(len(cents)),
                key=lambda i: abs(cents[i][0] - cents[0][0]) +
                              abs(cents[i][1] - cents[0][1]))
    rx, ry, rw, rh = rooms[far_i]
    cc = [(x, y) for y in range(ry, ry + rh) for x in range(rx, rx + rw)
          if g[y][x] in "gG$pP"]
    rnd.shuffle(cc)
    for k in range(min(want, len(cc))):
        x, y = cc[k]
        g[y][x] = "C"

    return n_mon, doors_done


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
        add_everything(g, rooms, cents, fl)
        floors.append(g)

    print("层  可达  决策  死  怪 门 钥 箱  宝(gG) 金($) 药(pP)")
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
        flag = ""
        if reach < 50 or dec < 25 or dead > 3:
            flag = " **指标不达标**"
            ok = False
        print("F%-2d %4d %5d %3d %3d %2d %2d %2d  %5d %5d %6d%s" % (
            fl, reach, dec, dead, mons, flat.count("Y"), flat.count("y"),
            flat.count("C"), flat.count("g") + flat.count("G"),
            flat.count("$"), flat.count("p") + flat.count("P"), flag))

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

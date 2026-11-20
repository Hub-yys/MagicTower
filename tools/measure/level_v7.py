# -*- coding: utf-8 -*-
"""第一百二十七改：**F10 必须自带塔主和出口**。

## 实测

```
F10:
   ###########
   #pyp#######
   #YgG#>$CY##
   ##..#$G@p##
   ##gp#8CCP##
   ##PP###..##
   ##y<8YPgG8#
   ##pp##$$Gy#
   ##8.8Y$gyy#
   ######8gp8#
   ###########
```

**没有 `0`（塔主）、没有 `E`（出口）。**

生成器 `place_content()` 对所有层一视同仁：放 `@`/`>`/`<` 和补给。
F10 需要的是**塔主房 + 出口**，而不是"上楼"。

于是 `check_difficulty` 走到 F10 找不到塔主、也走不到出口 ——
`通关=false` 而 `hp=100%`（一场硬仗都没有）。

## 修法

F10 单独处理：
1. 保留 `@`（出生）和 `>`（下楼）；
2. **不要 `<`（上楼）** —— 顶层没有上一层；
3. 在"最远房间"的中心放 `0`（塔主）；
4. 塔主旁边（同一房间内）放 `E`（出口）——
   `TILE_EXIT` 要求 `m_boss_dead`，所以玩家必须先打塔主才能用出口；
5. 其余房间照常放补给。

## 为什么出口要跟塔主同房间

原版设计：出口在塔主身后，打死才能过。
放在同一个房间能保证"想出去就必须面对塔主"，不会被绕开。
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
MONS_BY_FLOOR = [5, 5, 6, 6, 6, 6, 6, 7, 7, 5]


def fill(g, rooms, cents, floor_no, is_final):
    rnd = random.Random(L.SEEDS[floor_no - 1] * 17 + floor_no * 3)
    mon = L.MON_BY_FLOOR[min(floor_no - 1, len(L.MON_BY_FLOOR) - 1)]

    # 清掉旧怪
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            c = g[y][x]
            if (c.isdigit() and c != "0") or c in "acdefhijkl":
                g[y][x] = "."

    # ① 走廊放怪
    corridors = [(x, y) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
                 if g[y][x] == "." and L.step_count(g, x, y) == 2]
    rnd.shuffle(corridors)
    for k in range(min(MONS_BY_FLOOR[floor_no - 1], len(corridors))):
        x, y = corridors[k]
        g[y][x] = mon

    # ② 走廊放门
    corridors2 = [(x, y) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
                  if g[y][x] == "." and L.step_count(g, x, y) == 2]
    rnd.shuffle(corridors2)
    doors_done = 0
    for (x, y) in corridors2:
        if doors_done >= DOORS_BY_FLOOR[floor_no - 1]:
            break
        g[y][x] = "Y"
        doors_done += 1

    # ③ 房间放满补给
    pool = ["g", "g", "G", "G", "$", "$", "p", "P"]
    for i, (rx, ry, rw, rh) in enumerate(rooms):
        cells = [(x, y) for y in range(ry, ry + rh) for x in range(rx, rx + rw)
                 if g[y][x] == "."]
        rnd.shuffle(cells)
        for (x, y) in cells:
            g[y][x] = pool[rnd.randrange(len(pool))]

    # ④ 钥匙
    keys_need = max(0, doors_done - 1)
    rc = []
    for i, (rx, ry, rw, rh) in enumerate(rooms):
        for y in range(ry, ry + rh):
            for x in range(rx, rx + rw):
                if g[y][x] in "gG$pP":
                    rc.append((x, y))
    rnd.shuffle(rc)
    for k in range(min(keys_need, len(rc))):
        x, y = rc[k]
        g[y][x] = "y"

    # ⑤ 宝箱（最远房间）
    far_i = max(range(len(cents)),
                key=lambda i: abs(cents[i][0] - cents[0][0]) +
                              abs(cents[i][1] - cents[0][1]))
    rx, ry, rw, rh = rooms[far_i]
    cc = [(x, y) for y in range(ry, ry + rh) for x in range(rx, rx + rw)
          if g[y][x] in "gG$pP"]
    rnd.shuffle(cc)
    for k in range(min(CHESTS_BY_FLOOR[floor_no - 1], len(cc))):
        x, y = cc[k]
        g[y][x] = "C"

    # ⑥ ★ F10 专属：塔主 + 出口
    if is_final:
        # 先清掉 `<`（顶层没有上一层）
        for y in range(MAP_H):
            for x in range(MAP_W):
                if g[y][x] == "<":
                    g[y][x] = "."
        # 找最远房间，中间放塔主，旁边放出口
        rx, ry, rw, rh = rooms[far_i]
        cells = [(x, y) for y in range(ry, ry + rh) for x in range(rx, rx + rw)]
        # 优先房间中心
        cx, cy = rx + rw // 2, ry + rh // 2
        if g[cy][cx] not in "#@>":
            g[cy][cx] = "0"
        else:
            for (x, y) in cells:
                if g[y][x] not in "#@>":
                    g[y][x] = "0"
                    cx, cy = x, y
                    break
        # 出口：塔主右/下邻
        for dx, dy in ((1, 0), (0, 1), (-1, 0), (0, -1)):
            nx, ny = cx + dx, cy + dy
            if 0 < nx < MAP_W - 1 and 0 < ny < MAP_H - 1 and g[ny][nx] not in "#0@>":
                g[ny][nx] = "E"
                break
        return

    # 非顶层：不要 0/E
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

    print("层  可达  决策  死  怪 门 钥 箱  塔主 出口 上楼")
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
        if fl == 10:
            if flat.count("0") != 1:
                flag += " **塔主数=%d**" % flat.count("0")
                ok = False
            if flat.count("E") != 1:
                flag += " **出口数=%d**" % flat.count("E")
                ok = False
            if "<" in flat:
                flag += " **顶层不该有上楼**"
                ok = False
        else:
            if "0" in flat:
                flag += " **非顶层有塔主**"
                ok = False
            if "<" not in flat:
                flag += " **缺上楼**"
                ok = False
        print("F%-2d %4d %5d %3d %3d %2d %2d %2d  %3d %3d %3d%s" % (
            fl, reach, dec, dead, mons, flat.count("Y"), flat.count("y"),
            flat.count("C"), flat.count("0"), flat.count("E"), flat.count("<"), flag))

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
    print("\nF10:")
    for row in rows_list[9]:
        print("   " + row)


if __name__ == "__main__":
    main()

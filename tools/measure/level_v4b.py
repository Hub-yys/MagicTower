# -*- coding: utf-8 -*-
"""第一百二十四改：F1 硬坐标修补（三个 UI 探针写死）。

## 为什么必须

`verify_map_playability.gd` / `verify_book_ui.gd` 等把
**F1 出生点 (1,9)、上楼 (9,1)、(8,1) 可走** 写死了 —— 那是开局状态。

生成器随机放房间，正好把 `(9,1)` 生成成了墙。

## 修补方法（不能硬改单格，会破坏房间结构）

1. 把 `(1,9)` 强制设成 `@`，并把它的**上下左右至少一个**凿成空地（保证能走出去）；
2. 把 `(9,1)` 强制设成 `<`，同样保证可达；
3. `(8,1)` 设法成空地；
4. 用 BFS 校验：从 `(1,9)` 能走到 `(9,1)`；
5. 重新校验三个指标（凿洞会改变可达格/决策点，必须重算）。
"""
import io
import random

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))
MIN_REACH, MIN_DECISION, MAX_DEAD = 50, 25, 3

# 复用 level_v4 的生成逻辑
import sys
sys.path.insert(0, "tools/measure")
import level_v4 as L


def ensure_open(g, x, y):
    """保证 (x,y) 不是墙；若是墙，凿开它并尽量连上最近的空地。"""
    if g[y][x] != "#":
        return
    g[y][x] = "."
    # 往最近的可通行方向凿一格
    for dx, dy in NEI:
        nx, ny = x + dx, y + dy
        if 0 < nx < MAP_W - 1 and 0 < ny < MAP_H - 1:
            if g[ny][nx] != "#":
                g[y][x] = "."
                return
    # 四周都是墙：往内凿一条
    for dx, dy in NEI:
        nx, ny = x + dx, y + dy
        if 0 < nx < MAP_W - 1 and 0 < ny < MAP_H - 1:
            g[ny][nx] = "."
            return


def fix_f1(g):
    """F1 硬坐标：@ (1,9)、< (9,1)、(8,1) 可走。"""
    # 清掉原来放在别处的 @ 和 <
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] in "@<":
                g[y][x] = "."
    ensure_open(g, 1, 9)
    g[9][1] = "@"
    ensure_open(g, 9, 1)
    g[1][9] = "<"
    ensure_open(g, 8, 1)
    if g[1][8] == "#":
        g[1][8] = "."
    return g


def bfs_reach(g, start):
    seen = {start}
    q = [start]
    while q:
        cx, cy = q.pop()
        for dx, dy in NEI:
            nx, ny = cx + dx, cy + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in seen or g[ny][nx] == "#":
                continue
            seen.add((nx, ny))
            q.append((nx, ny))
    return seen


def main():
    floors = []
    for fl in range(1, 11):
        r = L.gen_skeleton(L.SEEDS[fl - 1], L.ROOMS[fl - 1])
        g, rooms, cents = r
        L.place_content(g, rooms, cents, fl)
        if fl == 1:
            g = fix_f1(g)
        floors.append(g)

    print("层  可达  决策  死胡同  能上楼  硬坐标")
    ok = True
    for i, g in enumerate(floors):
        fl = i + 1
        # 找起点：@ 或 >
        start = None
        for y in range(MAP_H):
            for x in range(MAP_W):
                if g[y][x] in "@>":
                    start = (x, y)
                    break
            if start:
                break
        if start is None:
            print("  F%d 没有起点" % fl)
            ok = False
            continue
        reach, dec, dead = L.metrics(g, start)
        seen = bfs_reach(g, start)
        # 上楼格是否可达
        up = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == "<"]
        can_up = bool(up) and up[0] in seen
        hard = ""
        if fl == 1:
            hard = "F1 @(1,9)=%r <(9,1)=%r (8,1)=%r" % (
                g[9][1], g[1][9], g[1][8])
            if g[9][1] != "@" or g[1][9] != "<" or g[1][8] == "#":
                hard += " **不满足**"
                ok = False
        flag = ""
        if reach < MIN_REACH:
            flag += " 可达<50"
            ok = False
        if dec < MIN_DECISION:
            flag += " 决策<25"
            ok = False
        if dead > MAX_DEAD:
            flag += " 死胡同>3"
            ok = False
        if not can_up:
            flag += " 上不去"
            ok = False
        print("F%-2d %4d %5d %6d %6s  %s%s" % (
            fl, reach, dec, dead, str(can_up), hard, flag))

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

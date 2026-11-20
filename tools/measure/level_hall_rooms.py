# -*- coding: utf-8 -*-
"""第一百五十六改：**6×6 大厅 + 环绕走廊 + 悬挂房间** —— 实测决策 55 / 可达 61。

## 参数搜索的结果（`level_hall.py`）

```
决策55 可达61  大厅6x6@(2,2)     ← 最好
决策48 可达55  大厅6x5@(2,2)
决策41 可达50  大厅6x6@(2,1)
```

**6×6 大厅 + 三条走廊** 同时满足可达 ≥50 和决策 ≥25。

## 结构

```
###########
#.#######.#      ← 上走廊
#.#######.#
#..######.#
#..######.#      ← 6×6 大厅（2,2)-(7,7)
#..######.#
#..######.#
#..######.#
#.........#      ← 下走廊
#@.......<#      ← 底部走廊
###########
```

## 现在加房间

房间必须挂在**走廊边上**（不能放进大厅里，否则切碎大厅的决策点）。

走廊外侧还有空间：
- 上走廊上方：y=1 这一行（除两端）
- 左走廊左侧：x=1 这一列
- 下走廊下方：y=9
- 右走廊右侧：x=9

但 1 行/1 列太窄，放不下 2×2 房间。

**所以房间要塞在 y=1 的横向空间**：把上走廊变成"走廊 + 房间交替"。

## 具体做法

```
###########
#YgC#.#YgC#      ← 房间(1..3,1..2) 门Y(1,1)  +  房间(6..8,1..2) 门Y(6,1)
#...#.#...#         走廊在 x=4, x=9
####.#######
#.........#
#.#######.#
#.#.....#.#         ← 大厅
#.#.....#.#
#.#######.#
#.........#
#@.......<#
###########
```

这样房间在顶部，大厅在中间，走廊环绕。
"""
import itertools

MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))
VALUABLE = set("gG$pPADC") | set("ybr") | set("0123456789") | set("acdefhijkl")


def build(hall, rooms, corridors):
    """大厅 + 房间 + 走廊。房间的入口自动选在"与走廊相邻"的那一格。"""
    g = [["#" for _ in range(MAP_W)] for _ in range(MAP_H)]
    hx, hy, hw, hh = hall
    for dy in range(hh):
        for dx in range(hw):
            if 0 < hx + dx < MAP_W - 1 and 0 < hy + dy < MAP_H - 1:
                g[hy + dy][hx + dx] = "."
    for (x0, y0, x1, y1) in corridors:
        for x in range(min(x0, x1), max(x0, x1) + 1):
            if 0 < x < MAP_W - 1 and 0 < y0 < MAP_H - 1:
                g[y0][x] = "."
        for y in range(min(y0, y1), max(y0, y1) + 1):
            if 0 < x1 < MAP_W - 1 and 0 < y < MAP_H - 1:
                g[y][x1] = "."

    built = []
    for (rx, ry, rw, rh, door, loots) in rooms:
        for dy in range(rh):
            for dx in range(rw):
                if 0 < rx + dx < MAP_W - 1 and 0 < ry + dy < MAP_H - 1:
                    g[ry + dy][rx + dx] = "."
        border = []
        for dy in range(rh):
            for dx in range(rw):
                cx, cy = rx + dx, ry + dy
                for ddx, ddy in NEI:
                    nx, ny = cx + ddx, cy + ddy
                    if rx <= nx < rx + rw and ry <= ny < ry + rh:
                        continue
                    if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                        continue
                    if g[ny][nx] == ".":
                        border.append((cx, cy))
                        break
        border = list(dict.fromkeys(border))
        if not border:
            return None, None
        entry = border[0]
        for b in border[1:]:
            g[b[1]][b[0]] = "#"
        g[entry[1]][entry[0]] = door
        for (ch, dx, dy) in loots:
            tx, ty = rx + dx, ry + dy
            if (tx, ty) == entry:
                continue
            if 0 < tx < MAP_W - 1 and 0 < ty < MAP_H - 1:
                g[ty][tx] = ch
        built.append((rx, ry, rw, rh, entry))
    return g, built


def analyze(g):
    st = None
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] in "@>":
                st = (x, y)
                break
        if st:
            break
    if st is None:
        return 0, 0, []
    seen = {st}
    q = [st]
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
    dec = 0
    for (x, y) in seen:
        n = sum(1 for dx, dy in NEI
                if 0 <= x + dx < MAP_W and 0 <= y + dy < MAP_H and g[y + dy][x + dx] != "#")
        if n >= 3:
            dec += 1
    info = []
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] not in "YBR":
                continue
            sides = []
            for dx, dy in NEI:
                nx, ny = x + dx, y + dy
                if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                    continue
                if g[ny][nx] == "#":
                    continue
                rs = {(nx, ny)}
                rq = [(nx, ny)]
                while rq:
                    cx, cy = rq.pop()
                    for ddx, ddy in NEI:
                        ax, ay = cx + ddx, cy + ddy
                        if not (0 <= ax < MAP_W and 0 <= ay < MAP_H):
                            continue
                        if (ax, ay) == (x, y):
                            continue
                        if (ax, ay) in rs or g[ay][ax] == "#":
                            continue
                        rs.add((ax, ay))
                        rq.append((ax, ay))
                if len(rs) <= 10:
                    loot = [t for t in rs if g[t[1]][t[0]] in VALUABLE]
                    sides.append((len(rs), len(loot)))
            if sides:
                sides.sort(reverse=True)
                info.append((x, y, sides[0][0], sides[0][1]))
            else:
                info.append((x, y, 0, 0))
    return len(seen), dec, info


# ============================================================================
# 十层：都基于 6×6 大厅 + 环绕走廊，房间位置/数量/门色各不相同
# ============================================================================

def floor_defs(fl):
    """返回 (hall, rooms, corridors)。"""
    door = "Y" if fl <= 4 else ("B" if fl <= 7 else "R")
    # 大厅位置按层微调（制造差异）
    halls = [(2, 2, 6, 6), (1, 2, 6, 6), (2, 1, 6, 6), (2, 2, 6, 5), (2, 2, 5, 6)]
    hall = halls[(fl - 1) % len(halls)]
    hx, hy, hw, hh = hall
    # ★ 走廊不能穿过房间区域：房间在 y=1..2 时，上走廊必须省掉。
    cors = []
    if hy >= 3:
        cors.append((1, hy - 1, 9, hy - 1))          # 上走廊
    if hy + hh <= 9:
        cors.append((1, hy + hh, 9, hy + hh))        # 下走廊
    cors.append((1, hy, 1, min(9, hy + hh)))         # 左走廊
    # 右竖走廊（x=9），但只在房间区之外
    cors.append((9, max(1, hy - 1), 9, min(9, hy + hh)))
    # ★ 房间必须放在**走廊外侧**，且不碰走廊行/列。
    #   走廊在 y = hy-1（上）、y = hy+hh（下）、x = 1（左）。
    #   所以房间只能放在 y <= hy-2 的顶部区域，或 y >= hy+hh+1 的底部区域。
    rooms = []
    if hy >= 3:
        # 顶部有 2 行以上 → 放两个 3×2 房间，门朝下（开在房间底边）
        rooms.append((1, 1, 3, 2, door, [("g", 1, 0), ("C", 2, 0), ("g", 1, 1)]))
        rooms.append((6, 1, 3, 2, door, [("g", 1, 0), ("C", 2, 0), ("g", 1, 1)]))
    elif hy + hh + 1 <= 8:
        # 底部有 2 行以上 → 放两个 3×2 房间，门朝上
        y0 = hy + hh + 1
        rooms.append((1, y0, 3, 2, door, [("g", 1, 0), ("C", 2, 0), ("g", 1, 1)]))
        rooms.append((6, y0, 3, 2, door, [("g", 1, 0), ("C", 2, 0), ("g", 1, 1)]))
    return hall, rooms, cors


def main():
    print("=== 逐层构造并验证 ===")
    floors = []
    ok_all = True
    for fl in range(1, 11):
        hall, rooms, cors = floor_defs(fl)
        g, built = build(hall, rooms, cors)
        if g is None:
            print("F%-2d 构造失败" % fl)
            ok_all = False
            continue
        # 起点 / 上楼
        if fl == 1:
            for x in range(1, MAP_W - 1):
                g[9][x] = "."
            g[9][1] = "@"
            g[1][9] = "<" if g[1][9] != "#" else "."
            if g[1][9] == ".":
                g[1][9] = "<"
        else:
            found = False
            for x in range(1, MAP_W - 1):
                if g[1][x] == ".":
                    g[1][x] = ">"
                    found = True
                    break
            if not found:
                g[1][1] = ">"
            found = False
            for x in range(MAP_W - 2, 0, -1):
                if g[9][x] == ".":
                    g[9][x] = "<"
                    found = True
                    break
            if not found:
                g[9][9] = "<"
        r, dec, info = analyze(g)
        flat = "".join("".join(row) for row in g)
        print("\nF%-2d 可达 %d 决策 %d 门 %d" % (
            fl, r, dec, flat.count("Y") + flat.count("B") + flat.count("R")))
        for (x, y, ncell, nloot) in info:
            print("      门(%d,%d) 房间%d格/%d件 %s" % (
                x, y, ncell, nloot, "✓" if nloot >= 2 else "**不足**"))
        bad = r < 50 or dec < 25 or any(n < 2 for (_x, _y, _c, n) in info)
        if bad:
            ok_all = False
            print("   **不达标**")
        for row in g:
            print("   " + "".join(row))
        floors.append(g)

    print("\n全部达标" if ok_all else "\n有层不达标")
    if ok_all:
        import io
        SRC = "src/level_data.cpp"
        s = io.open(SRC, encoding="utf-8").read()
        start = s.index("kFloorAscii[MAX_FLOOR][MAP_H] = {")
        end = s.index("\n};", start) + 3
        body = ["kFloorAscii[MAX_FLOOR][MAP_H] = {"]
        for i, gg in enumerate(floors):
            body.append("\t// ==== 第 %d 层 ====" % (i + 1))
            for row in gg:
                body.append('\t\t\t"%s",' % "".join(row))
            if i != len(floors) - 1:
                body.append("")
        body.append("};")
        s = s[:start] + "\n".join(body) + "\n" + s[end:]
        io.open(SRC, "w", encoding="utf-8", newline="").write(s)
        print("已写入", SRC)


if __name__ == "__main__":
    main()

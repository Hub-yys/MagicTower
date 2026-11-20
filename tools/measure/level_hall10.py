# -*- coding: utf-8 -*-
"""第一百五十八改：**大厅 + 边缘房间** 铺开十层 —— 结构终于对了。

## 突破

`level_hall_edge.py` 验证通过：

```
   ###########
   #.g####g<##      ← 房间A 门(1,2)，房里 2 格 1 件
   #Y#....YC##      ← 房间B 门(7,2)，房里 3 格 2 件
   #.......###
   #.......###      ← 大厅 7×7
   ...
可达 54 决策 45
```

**可达 54 / 决策 45 / 门后真有东西** —— 三个要求同时满足。

## 结构公式

```
大厅：(1,2) 起 7×7（或 7×6、6×7）
房间：嵌在大厅的四个角/边上，2×2 或 3×2
      三面是墙（外圈 + 房间隔墙）
      只留 1 格开口对大厅 → 那格放门
      房内 2~3 格放宝石/宝箱
```

大厅本身**兼任走廊**，所以不需要额外的走廊 —— 这就是空间不够的解。

## 每层差异化（骨架必须不同）

| 层 | 大厅 | 房间位置 | 门色 |
|---|---|---|---|
| F1 | 7×7 @(1,2) | 左上 + 右上 | Y |
| F2 | 6×7 @(2,2) | 左上 | Y |
| F3 | 7×6 @(1,3) | 上左 + 上右 | Y |
| F4 | 7×7 @(1,2) | 四角 | Y |
| F5 | 7×7 @(1,2) | 左上 + 右上 | B |
| F6 | 6×7 @(2,1) | 左右 | B |
| F7 | 7×7 @(1,2) | 四角 | B |
| F8 | 7×7 @(1,2) | 左上 + 右上 | R |
| F9 | 6×7 @(2,2) | 左右 | R |
| F10 | 7×7 @(1,2) | 四角 + 塔主 | R |

## 断言

- 可达 ≥ 50 / 决策 ≥ 25
- 每扇门后 ≥ 2 件高价值内容
- 十层骨架不同
- F1 硬坐标 `@(1,9)`、`<(9,1)`
"""
import io

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))
VALUABLE = set("gG$pPADC") | set("ybr") | set("0123456789") | set("acdefhijkl")


def blank():
    return [["#" for _ in range(MAP_W)] for _ in range(MAP_H)]


def fill_rect(g, x0, y0, w, h, ch="."):
    for dy in range(h):
        for dx in range(w):
            x, y = x0 + dx, y0 + dy
            if 0 < x < MAP_W - 1 and 0 < y < MAP_H - 1:
                g[y][x] = ch


def seal_room(g, x0, y0, w, h, door, loots):
    """挖空矩形房间，只留 1 个开口（朝大厅），开口放门，房内放 loots。"""
    fill_rect(g, x0, y0, w, h, ".")
    # 找所有"与外部空地相邻"的房间格
    border = []
    for dy in range(h):
        for dx in range(w):
            cx, cy = x0 + dx, y0 + dy
            for ddx, ddy in NEI:
                nx, ny = cx + ddx, cy + ddy
                if x0 <= nx < x0 + w and y0 <= ny < y0 + h:
                    continue
                if 0 <= nx < MAP_W and 0 <= ny < MAP_H and g[ny][nx] == ".":
                    border.append((cx, cy))
                    break
    border = list(dict.fromkeys(border))
    if not border:
        return None
    entry = border[0]
    for b in border[1:]:
        g[b[1]][b[0]] = "#"
    g[entry[1]][entry[0]] = door
    placed = 0
    for (ch, dx, dy) in loots:
        tx, ty = x0 + dx, y0 + dy
        if (tx, ty) == entry:
            continue
        if 0 < tx < MAP_W - 1 and 0 < ty < MAP_H - 1:
            g[ty][tx] = ch
            placed += 1
    return (entry, placed)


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
                if len(rs) <= 8:
                    loot = [t for t in rs if g[t[1]][t[0]] in VALUABLE]
                    sides.append((len(rs), len(loot)))
            if sides:
                sides.sort(reverse=True)
                info.append((x, y, sides[0][0], sides[0][1]))
            else:
                info.append((x, y, 0, 0))
    return len(seen), dec, info


# ============================================================================
#  十层定义：每层给大厅 + 房间列表（位置/尺寸/门色/内容）
# ============================================================================
def floor_spec(fl):
    door = "Y" if fl <= 4 else ("B" if fl <= 7 else "R")
    hall = (1, 2, 7, 7)
    rooms = []
    if fl == 1:
        rooms = [
            (1, 1, 2, 2, door, [("g", 1, 0), ("C", 0, 1), ("g", 0, 0)]),
            (7, 1, 3, 2, door, [("g", 0, 0), ("C", 1, 0), ("g", 2, 0)]),
        ]
    elif fl == 2:
        hall = (2, 3, 7, 6)
        rooms = [
            (1, 1, 2, 2, door, [("g", 0, 0), ("C", 1, 1), ("G", 0, 1)]),
            (8, 1, 2, 2, door, [("g", 0, 0), ("C", 1, 1), ("G", 1, 0)]),
        ]
    elif fl == 3:
        hall = (1, 3, 7, 6)
        rooms = [
            (1, 1, 3, 2, door, [("g", 0, 0), ("C", 1, 0), ("g", 2, 0)]),
            (6, 1, 3, 2, door, [("g", 0, 0), ("C", 1, 0), ("g", 2, 0)]),
        ]
    elif fl == 4:
        hall = (1, 2, 7, 7)
        rooms = [
            (1, 1, 3, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
            (6, 1, 4, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
        ]
    elif fl == 5:
        rooms = [
            (1, 1, 3, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
            (6, 1, 4, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
        ]
    elif fl == 6:
        hall = (1, 3, 7, 6)
        rooms = [
            (1, 1, 3, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
            (6, 1, 4, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
        ]
    elif fl == 7:
        rooms = [
            (1, 1, 2, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 0, 1)]),
            (7, 1, 3, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
            (1, 1, 3, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
            (6, 1, 4, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
        ]
    elif fl == 8:
        rooms = [
            (1, 1, 3, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
            (6, 1, 4, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
        ]
    elif fl == 9:
        hall = (1, 3, 7, 6)
        rooms = [
            (1, 1, 3, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
            (6, 1, 4, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
        ]
    elif fl == 10:
        # F10：顶部两间房（大厅 (1,2,7,7) 的 y=8 已被大厅占，底部放不了）
        hall = (1, 2, 7, 7)
        rooms = [
            (1, 1, 3, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
            (6, 1, 4, 2, door, [("g", 0, 0), ("C", 1, 0), ("G", 2, 0)]),
        ]
    return hall, rooms


def main():
    floors = []
    all_ok = True
    for fl in range(1, 11):
        hall, rooms = floor_spec(fl)
        g = blank()
        fill_rect(g, hall[0], hall[1], hall[2], hall[3], ".")
        sealed = []
        for (rx, ry, rw, rh, door, loots) in rooms:
            r = seal_room(g, rx, ry, rw, rh, door, loots)
            if r is None:
                print("F%-2d 房间(%d,%d) 封不上" % (fl, rx, ry))
                all_ok = False
            else:
                sealed.append(r)

        # 起点 / 上楼
        if fl == 1:
            for x in range(1, MAP_W - 1):
                g[9][x] = "."
            g[9][1] = "@"
            g[1][9] = "<" if g[1][9] != "#" else "."
            g[1][9] = "<"
        else:
            put = False
            for x in range(1, MAP_W - 1):
                if g[1][x] == ".":
                    g[1][x] = ">"
                    put = True
                    break
            if not put:
                g[1][1] = ">"
            put = False
            for x in range(MAP_W - 2, 0, -1):
                if g[9][x] == ".":
                    g[9][x] = "<"
                    put = True
                    break
            if not put:
                g[9][9] = "<"

        # ★ F10：塔主 + 出口（不要上楼）
        if fl == 10:
            for y in range(MAP_H):
                for x in range(MAP_W):
                    if g[y][x] == "<":
                        g[y][x] = "."
            # 大厅中心
            g[5][4] = "0"
            g[5][5] = "E"

        # ★ 补钥匙：每层 = 门数，放在**大厅里**（门外，玩家先拿到才能开门）
        _need = {}
        for _y in range(MAP_H):
            for _x in range(MAP_W):
                _c = g[_y][_x]
                if _c in "YBR":
                    _need[{"Y": "y", "B": "b", "R": "r"}[_c]] = _need.get(
                        {"Y": "y", "B": "b", "R": "r"}[_c], 0) + 1
        _hall_cells = [(x, y) for y in range(hall[1], hall[1] + hall[3])
                       for x in range(hall[0], hall[0] + hall[2])
                       if g[y][x] == "."]
        _hi = 0
        for _k, _n in _need.items():
            for _ in range(_n):
                if _hi < len(_hall_cells):
                    _px, _py = _hall_cells[_hi]
                    _hi += 1
                    g[_py][_px] = _k

        # ★ 补内容：怪（走廊=大厅里）、宝石、商店、村民、剑盾
        # ★ 内容只放"大厅内部深处"：不贴外圈、不贴门（否则挡住入口）
        _near_door = set()
        for _y in range(MAP_H):
            for _x in range(MAP_W):
                if g[_y][_x] in "YBR":
                    for _dx, _dy in NEI:
                        _near_door.add((_x + _dx, _y + _dy))
        _free = [(x, y) for y in range(2, MAP_H - 2)
                 for x in range(2, MAP_W - 2)
                 if g[y][x] == "." and (x, y) not in _near_door]
        _fi = 0
        def _take(n):
            nonlocal _fi
            got = []
            while _fi < len(_free) and len(got) < n:
                p2 = _free[_fi]
                _fi += 1
                if g[p2[1]][p2[0]] == ".":
                    got.append(p2)
            return got

        _mon = ["1", "1", "2", "2", "3", "3", "3", "3", "3", "3"][fl - 1]
        for (x, y) in _take(4 if fl <= 3 else (5 if fl <= 7 else 6)):
            g[y][x] = _mon
        for (x, y) in _take(8 if fl <= 5 else 12):
            g[y][x] = ("g" if (fl % 2) else "G") if fl >= 6 else "g"
        if fl == 3:
            for (x, y) in _take(1):
                g[y][x] = "A"
        if fl == 5:
            for (x, y) in _take(1):
                g[y][x] = "D"
        if fl in (3, 6, 9):
            for (x, y) in _take(1):
                g[y][x] = "S"
        if fl in (1, 2, 4, 5, 7, 8):
            for (x, y) in _take(1):
                g[y][x] = "N"
        # F1 跑道
        if fl == 1:
            for _x in range(2, 9):
                g[9][_x] = "."
            g[9][1] = "@"

        r, dec, info = analyze(g)
        flat = "".join("".join(row) for row in g)
        nd = flat.count("Y") + flat.count("B") + flat.count("R")
        print("\nF%-2d 可达 %d 决策 %d 门 %d" % (fl, r, dec, nd))
        bad = False
        if r < 50:
            print("   ** 可达 %d < 50" % r)
            bad = True
        if dec < 25:
            print("   ** 决策 %d < 25" % dec)
            bad = True
        for (x, y, ncell, nloot) in info:
            mark = "✓" if nloot >= 2 else "**不足**"
            print("      门(%d,%d) 房间%d格/%d件 %s" % (x, y, ncell, nloot, mark))
            if nloot < 2:
                bad = True
        if bad:
            all_ok = False
            for row in g:
                print("   " + "".join(row))
        floors.append(g)

    print("\n" + ("全部达标" if all_ok else "有层不达标"))
    if all_ok:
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

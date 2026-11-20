# -*- coding: utf-8 -*-
"""第一百五十七改：**房间嵌在大厅边缘** —— 三面墙，第四面直接开向大厅。

## 空间问题的本质

11×11 里要同时塞下：
- 大厅（贡献决策点，至少 5×6）
- 真房间（单入口，至少 2×2）
- 环绕走廊（连通 + 四通八达）

**加上外圈墙只剩 9×9，空间不够。**

## 解法：房间直接嵌在大厅边缘

```
###########
#..#####..#      ← 房间 A(1..2, 1..2) 三面是墙
#..#####..#
#.........#      ← 房间 A 的下边就是大厅（开口）
#.........#
#.........#      ← 大厅 6×5
#.........#
#.........#
#...###...#      ← 房间 B(4..6, 8) 上边开向大厅
#@.......<#
###########
```

房间不需要走廊 —— **大厅兼任走廊**。

关键是"房间只有 1 个开口对大厅"：
- 房间的**上、左、右三面是墙**；
- **下边整条开向大厅** —— 但下边有 2~3 格，那不算"单入口"。

所以房间必须是 **2×1 或 1×2** 的窄房间：只有一格开口。

或者：**2×2 房间，但只留 1 格开口，其余 3 格封墙**。

## 本轮做法

房间 = 2×2 挖空 + 只留 1 格连大厅 + 那格放门。
门内 3 格放宝石/宝箱。
"""
import io

MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))
VALUABLE = set("gG$pPADC") | set("ybr") | set("0123456789") | set("acdefhijkl")


def build(hall, room_specs):
    """hall=(x0,y0,w,h) 全空；room_specs=[(x0,y0,w,h,door,loots)] 嵌在大厅边缘。"""
    g = [["#" for _ in range(MAP_W)] for _ in range(MAP_H)]
    hx, hy, hw, hh = hall
    for dy in range(hh):
        for dx in range(hw):
            g[hy + dy][hx + dx] = "."

    for (rx, ry, rw, rh, door, loots) in room_specs:
        # 挖空房间（覆盖大厅的一部分，制造"嵌进去"的效果）
        for dy in range(rh):
            for dx in range(rw):
                if 0 < rx + dx < MAP_W - 1 and 0 < ry + dy < MAP_H - 1:
                    g[ry + dy][rx + dx] = "."
        # 找房间"朝大厅"的那一面里，能当入口的格（其外侧是空地）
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
            return None
        entry = border[0]
        # 其余开口封墙 → 单入口
        for b in border[1:]:
            g[b[1]][b[0]] = "#"
        g[entry[1]][entry[0]] = door
        # 门内内容
        for (ch, dx, dy) in loots:
            tx, ty = rx + dx, ry + dy
            if (tx, ty) == entry:
                continue
            if 0 < tx < MAP_W - 1 and 0 < ty < MAP_H - 1:
                g[ty][tx] = ch
    return g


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


if __name__ == "__main__":
    # 大厅 7×7 @(1,2)，四个角各嵌一个 2×2 房间
    hall = (1, 2, 7, 7)
    g = build(hall, [])
    print("大厅 7×7 @(1,2):")
    for row in g:
        print("   " + "".join(row))
    g[9][1] = "@"
    for x in range(9, 0, -1):
        if g[1][x] == ".":
            g[1][x] = "<"
            break
    r, dec, info = analyze(g)
    print("可达 %d 决策 %d" % (r, dec))

    # 加房间
    rooms = [
        (1, 1, 2, 2, "Y", [("g", 1, 0), ("C", 0, 1)]),   # 左上
        (7, 1, 2, 2, "Y", [("g", 0, 0), ("C", 1, 1)]),   # 右上
    ]
    g2 = build(hall, rooms)
    if g2:
        g2[9][1] = "@"
        for x in range(9, 0, -1):
            if g2[1][x] == ".":
                g2[1][x] = "<"
                break
        r2, dec2, info2 = analyze(g2)
        print("\n加 2 房间后：")
        for row in g2:
            print("   " + "".join(row))
        print("可达 %d 决策 %d" % (r2, dec2))
        for t in info2:
            print("  门(%d,%d) %d格/%d件" % t)

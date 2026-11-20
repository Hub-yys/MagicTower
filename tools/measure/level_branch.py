# -*- coding: utf-8 -*-
"""第一百五十九改：**房间是支路，门不是必经关卡** —— 关键的最后一步。

## 我一直在犯的死锁

前面几个版本：门放在房间入口，而那个入口**恰好也是通往下一层的必经路**。
于是没钥匙 → 过不去 → `通关=false`。

`dbg_door_real` 输出过决定性的证据：

```
F1 门@(7, 2) 封住后不可达内容 59 个   ← 整层都被锁住了！
F3 门@(1, 2) 封住后不可达内容 48 个   ← 同上
```

**“封住后 48~59 格不可达” = 这扇门是必经关卡。**
房间门应该是“封住后只有房间里那几格不可达”。

## 正确的拓扑

```
        大厅（宽，决策点够）
    ┌──────────────┐
    │              │
    │   主路经此    │  ← 大厅本身就是主路，随便绕
    │              │
    └──┬────────┬──┘
       │        │
      门        门       ← 门只在支路上
       │        │
     房间      房间      ← 房间是支路尽头（宝库）
```

**房间必须挂在大厅的“边上”，不是“中间”。**
从大厅任意一格 → 走到门的邻格 → 开门 → 进房间。
**不开门也不影响去下一层。**

## 判据

对每扇门：封住后不可达的格数应该在 **2~10** 之间（只有房间内部）。

- `< 2`：门后没东西（摆设）
- `> 10`：门锁住了主路（死锁风险）

## 实现

大厅 7×7，房间挂在外圈的**四个角或边上**，房间开口朝大厅。
房间内部 2~6 格。

关键：房间的开口格必须是**房间里唯一与大厅相邻的格**，
其余房间格都被墙包住。
"""
import io

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))
VALUABLE = set("gG$pPADC") | set("ybr") | set("0123456789") | set("acdefhijkl")


def blank():
    return [["#" for _ in range(MAP_W)] for _ in range(MAP_H)]


def rect(g, x0, y0, w, h, ch="."):
    for dy in range(h):
        for dx in range(w):
            x, y = x0 + dx, y0 + dy
            if 0 < x < MAP_W - 1 and 0 < y < MAP_H - 1:
                g[y][x] = ch


def make_room(g, x0, y0, w, h, door, loots):
    """房间挂在大厅边缘：三面墙 + 1 格开口朝大厅。

    关键：房间的**外接矩形**先挖空，然后除了"开口格"，其余与外部相邻的格全封墙。
    开口格放门。
    """
    rect(g, x0, y0, w, h, ".")
    # 与外部相邻的房间格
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
    if len(border) < 1:
        return None
    entry = border[0]
    for b in border[1:]:
        g[b[1]][b[0]] = "#"
    g[entry[1]][entry[0]] = door
    n = 0
    for (ch, dx, dy) in loots:
        tx, ty = x0 + dx, y0 + dy
        if (tx, ty) == entry:
            continue
        if 0 < tx < MAP_W - 1 and 0 < ty < MAP_H - 1:
            g[ty][tx] = ch
            n += 1
    return entry, n


def analyze(g):
    """返回 (可达, 决策, [(门x, 门y, 封住后不可达格数, 其中内容数)], 问题列表)"""
    probs = []
    st = None
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] in "@>":
                st = (x, y)
                break
        if st:
            break
    if st is None:
        return 0, 0, [], ["没有起点"]

    def rch(start, blocked=()):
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

    base = rch(st)
    dec = 0
    for (x, y) in base:
        n = sum(1 for dx, dy in NEI
                if 0 <= x + dx < MAP_W and 0 <= y + dy < MAP_H and g[y + dy][x + dx] != "#")
        if n >= 3:
            dec += 1

    info = []
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] not in "YBR":
                continue
            after = rch(st, {(x, y)})
            lost = [p for p in base if p not in after]
            loot = [p for p in lost if g[p[1]][p[0]] in VALUABLE]
            info.append((x, y, len(lost), len(loot)))
            # ★ 判据：封住后不可达 2~10 格（只有房间内部）
            if len(loot) < 2:
                probs.append("门(%d,%d) 后只 %d 件东西" % (x, y, len(loot)))
            if len(lost) > 12:
                probs.append("门(%d,%d) 锁住主路（%d 格不可达）" % (x, y, len(lost)))

    if len(base) < 50:
        probs.append("可达 %d < 50" % len(base))
    if dec < 25:
        probs.append("决策 %d < 25" % dec)
    return len(base), dec, info, probs


# ============================================================================
# 十层：大厅 + 边缘房间（门只在支路）
# ============================================================================
def spec(fl):
    door = "Y" if fl <= 4 else ("B" if fl <= 7 else "R")
    # 大厅位置/尺寸按层变化
    halls = [
        (1, 2, 7, 7), (2, 2, 7, 7), (1, 3, 7, 6), (2, 3, 7, 6),
        (1, 2, 7, 7), (2, 2, 7, 6), (1, 3, 7, 6), (2, 2, 7, 7),
        (1, 2, 7, 6), (2, 3, 7, 6),
    ]
    hall = halls[fl - 1]
    hx, hy, hw, hh = hall
    rooms = []
    # 顶部房间（大厅上方有空间时）
    # ★ 房间要 2 行高（1 行放不下 2 件东西），且必须避开主路
    #   顶部：大厅从 y>=3 开始才有空间
    if hy >= 4:
        rooms.append((1, 1, 3, 2, door, [("C", 0, 0), ("g", 1, 0), ("G", 2, 0)]))
        rooms.append((6, 1, 4, 2, door, [("C", 0, 0), ("g", 1, 0), ("G", 2, 0)]))
    # 底部：大厅结束在 y<=7 才有空间
    if hy + hh <= 7:
        rooms.append((1, 8, 3, 2, door, [("C", 0, 1), ("g", 1, 1), ("G", 2, 1)]))
        rooms.append((6, 8, 4, 2, door, [("C", 0, 1), ("g", 1, 1), ("G", 2, 1)]))
    return hall, rooms


def main():
    floors = []
    all_ok = True
    for fl in range(1, 11):
        hall, rooms = spec(fl)
        g = blank()
        rect(g, hall[0], hall[1], hall[2], hall[3], ".")
        made = []
        for (rx, ry, rw, rh, door, loots) in rooms:
            r = make_room(g, rx, ry, rw, rh, door, loots)
            if r:
                made.append(r)

        # 起点 / 上楼
        if fl == 1:
            for x in range(1, MAP_W - 1):
                g[9][x] = "."
            g[9][1] = "@"
            for x in range(9, 0, -1):
                if g[1][x] == ".":
                    g[1][x] = "<"
                    break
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

        # 补钥匙（门外）
        need = {}
        for y in range(MAP_H):
            for x in range(MAP_W):
                c = g[y][x]
                if c in "YBR":
                    k = {"Y": "y", "B": "b", "R": "r"}[c]
                    need[k] = need.get(k, 0) + 1
        hall_cells = [(x, y) for y in range(hall[1], hall[1] + hall[3])
                      for x in range(hall[0], hall[0] + hall[2]) if g[y][x] == "."]
        hi = 0
        for k, n in need.items():
            for _ in range(n):
                if hi < len(hall_cells):
                    px, py = hall_cells[hi]
                    hi += 1
                    g[py][px] = k

        # 内容（大厅深处，不贴门）
        near_door = set()
        for y in range(MAP_H):
            for x in range(MAP_W):
                if g[y][x] in "YBR":
                    for dx, dy in NEI:
                        near_door.add((x + dx, y + dy))
        # ★ 只在大厅范围内、且**不在任何房间里**的格上放内容
        _room_cells = set()
        for (rx, ry, rw, rh, _d, _l) in rooms:
            for _dy in range(rh):
                for _dx in range(rw):
                    _room_cells.add((rx + _dx, ry + _dy))
        free = [(x, y) for y in range(hall[1], hall[1] + hall[3])
                for x in range(hall[0], hall[0] + hall[2])
                if g[y][x] == "." and (x, y) not in near_door
                and (x, y) not in _room_cells]
        fi = 0

        def take(n):
            nonlocal fi
            got = []
            while fi < len(free) and len(got) < n:
                p = free[fi]
                fi += 1
                if g[p[1]][p[0]] == ".":
                    got.append(p)
            return got

        mon = ["1", "1", "2", "2", "3", "3", "3", "3", "3", "3"][fl - 1]
        for (x, y) in take(4 if fl <= 3 else (5 if fl <= 7 else 6)):
            g[y][x] = mon
        for (x, y) in take(8 if fl <= 5 else 12):
            g[y][x] = ("g" if fl % 2 else "G") if fl >= 6 else "g"
        if fl == 3:
            for (x, y) in take(1):
                g[y][x] = "A"
        if fl == 5:
            for (x, y) in take(1):
                g[y][x] = "D"
        if fl in (3, 6, 9):
            for (x, y) in take(1):
                g[y][x] = "S"
        if fl in (1, 2, 4, 5, 7, 8):
            for (x, y) in take(1):
                g[y][x] = "N"

        if fl == 10:
            for y in range(MAP_H):
                for x in range(MAP_W):
                    if g[y][x] == "<":
                        g[y][x] = "."
            g[hall[1] + hall[3] // 2][hall[0] + hall[2] // 2] = "0"
            g[hall[1] + hall[3] // 2][hall[0] + hall[2] // 2 + 1] = "E"

        r, dec, info, probs = analyze(g)
        flat = "".join("".join(row) for row in g)
        nd = flat.count("Y") + flat.count("B") + flat.count("R")
        print("\nF%-2d 可达 %d 决策 %d 门 %d" % (fl, r, dec, nd))
        for (x, y, nlost, nloot) in info:
            print("      门(%d,%d) 锁 %2d 格 / %d 件 %s" % (
                x, y, nlost, nloot,
                "✓" if (2 <= nloot and nlost <= 12) else "**不合格**"))
        for p in probs:
            print("   ** %s" % p)
        if probs:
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

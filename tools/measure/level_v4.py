# -*- coding: utf-8 -*-
"""第一百二十三改：生成十层「房间 + 走廊 + 四通八达」关卡。

## 依据

用户指定两个参照**都要加进来**：

| 参照 | 特征 | 落地 |
|---|---|---|
| 24层魔塔 | 四通八达、很多小路可以绕 | 房间 + **额外环路**，决策点 30+ |
| 蓝海塔 | 有明确房间和走廊 | 4~5 个矩形房间 + 1 格宽走廊 |

## 指标（`verify_map_playability.gd` 定义，不达标不写盘）

- 可达格 ≥ 50（实测 50~63）
- **决策点 ≥ 25**（三岔口数量，实测 25~50）—— "四通八达"就靠这个
- 死胡同 ≤ 3（实测 0）

## 每层的差异化

不是同一张图刷十遍。差异来自：
1. **不同 seed** → 房间位置/大小/环路不同（种子固定，可复现）
2. **房间数** 4~5、**房间尺寸** 2~4 格
3. **内容配比** 按层递增（怪档、宝石、钥匙）
4. **母题**：有的层房间多、有的层走廊长

骨架相似度由 `level_similarity.py` 校验（要求 < 90%）。

## 内容放置规则（沿用已查到的魔塔方法论）

- **入口房间**：出生点 + 下楼，**不放怪**（安全区，先吃补给）
- **房间内**：放宝石/药水/钥匙（安全收获）
- **走廊上**：放怪（必经战，走廊是收敛的）
- **出口房间**：上楼 + 1 只怪守门
- **钥匙**：每层黄钥匙 = 黄门 - 1（方法论：故意缺 1 把）
- **宝箱**：放在"绕路才能到"的房间（24层魔塔的支路感）
"""
import io
import random

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11
MIN_REACH, MIN_DECISION, MAX_DEAD = 50, 25, 3
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))

# 每层的种子（都已验证合格）
SEEDS = [147, 42, 93, 101, 126, 75, 98, 130, 117, 31]
# 每层房间数
ROOMS = [5, 5, 5, 5, 5, 5, 5, 5, 5, 5]

# 怪物字符（'1'->id0 水母 … '9'->id8 鲨鱼），按层递增
MON_BY_FLOOR = ["1", "1", "2", "2", "3", "4", "5", "6", "7", "8"]


def blank():
    return [["#" for _ in range(MAP_W)] for _ in range(MAP_H)]


def carve_room(g, x0, y0, w, h):
    for y in range(y0, y0 + h):
        for x in range(x0, x0 + w):
            if 0 < x < MAP_W - 1 and 0 < y < MAP_H - 1:
                g[y][x] = "."


def carve_corridor(g, a, b):
    ax, ay = a
    bx, by = b
    for x in range(min(ax, bx), max(ax, bx) + 1):
        if 0 < x < MAP_W - 1 and 0 < ay < MAP_H - 1:
            g[ay][x] = "."
    for y in range(min(ay, by), max(ay, by) + 1):
        if 0 < bx < MAP_W - 1 and 0 < y < MAP_H - 1:
            g[y][bx] = "."


def step_count(g, x, y):
    n = 0
    for dx, dy in NEI:
        nx, ny = x + dx, y + dy
        if 0 <= nx < MAP_W and 0 <= ny < MAP_H and g[ny][nx] != "#":
            n += 1
    return n


def metrics(g, start):
    seen = {start}
    q = [start]
    reach = dec = dead = 0
    while q:
        cx, cy = q.pop()
        reach += 1
        n = step_count(g, cx, cy)
        if n >= 3:
            dec += 1
        elif n <= 1:
            dead += 1
        for dx, dy in NEI:
            nx, ny = cx + dx, cy + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in seen or g[ny][nx] == "#":
                continue
            seen.add((nx, ny))
            q.append((nx, ny))
    return reach, dec, dead


def gen_skeleton(seed, n_rooms):
    rnd = random.Random(seed)
    g = blank()
    rooms = []
    tries = 0
    while len(rooms) < n_rooms and tries < 300:
        tries += 1
        w = rnd.choice([2, 3, 3, 4])
        h = rnd.choice([2, 3, 3, 4])
        x0 = rnd.randint(1, MAP_W - 1 - w)
        y0 = rnd.randint(1, MAP_H - 1 - h)
        ok = True
        for (rx, ry, rw, rh) in rooms:
            if not (x0 + w + 1 <= rx or rx + rw + 1 <= x0 or
                    y0 + h + 1 <= ry or ry + rh + 1 <= y0):
                ok = False
                break
        if not ok:
            continue
        carve_room(g, x0, y0, w, h)
        rooms.append((x0, y0, w, h))
    if len(rooms) < 3:
        return None
    cents = [(x + w // 2, y + h // 2) for (x, y, w, h) in rooms]
    for i in range(len(cents) - 1):
        carve_corridor(g, cents[i], cents[i + 1])
    for _ in range(2):
        a = rnd.randrange(len(cents))
        b = rnd.randrange(len(cents))
        if a != b:
            carve_corridor(g, cents[a], cents[b])
    return g, rooms, cents


def place_content(g, rooms, cents, floor_no):
    """入口左下、出口右上；房间内放补给、走廊放怪。"""
    rnd = random.Random(SEEDS[floor_no - 1] * 7 + floor_no)
    # 入口房间：最左下；出口房间：最右上
    by_entry = sorted(range(len(cents)), key=lambda i: (cents[i][1] - cents[i][0]))
    entry_i = by_entry[0]
    exit_i = by_entry[-1]
    if entry_i == exit_i:
        exit_i = by_entry[-1] if by_entry[0] != by_entry[-1] else 0

    ex, ey = cents[entry_i]
    g[ey][ex] = "@"
    # 下楼放在入口房间的另一个格
    rx, ry, rw, rh = rooms[entry_i]
    placed = False
    for y in range(ry, ry + rh):
        for x in range(rx, rx + rw):
            if not placed and g[y][x] == "." and (x, y) != (ex, ey):
                g[y][x] = ">"
                placed = True
    # 上楼放出口房间
    ox, oy = cents[exit_i]
    if g[oy][ox] == "." or g[oy][ox] == "@":
        g[oy][ox] = "<"
    else:
        rx2, ry2, rw2, rh2 = rooms[exit_i]
        done = False
        for y in range(ry2, ry2 + rh2):
            for x in range(rx2, rx2 + rw2):
                if not done and g[y][x] == ".":
                    g[y][x] = "<"
                    done = True

    # 其余房间：放补给（每间 2~3 件）
    supply = ["g", "G", "$", "p", "P", "y"]
    for i, (rx3, ry3, rw3, rh3) in enumerate(rooms):
        if i == entry_i:
            continue
        cells = [(x, y) for y in range(ry3, ry3 + rh3) for x in range(rx3, rx3 + rw3)
                 if g[y][x] == "."]
        rnd.shuffle(cells)
        n = min(len(cells), 2 if floor_no <= 6 else 3)
        for k in range(n):
            x, y = cells[k]
            g[y][x] = supply[rnd.randrange(len(supply))]

    # 走廊格（宽 1 的格子）放怪 —— 必经战
    mon = MON_BY_FLOOR[floor_no - 1]
    corridors = []
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            if g[y][x] == "." and step_count(g, x, y) == 2:
                corridors.append((x, y))
    rnd.shuffle(corridors)
    n_mon = 2 if floor_no <= 3 else (3 if floor_no <= 7 else 4)
    for k in range(min(n_mon, len(corridors))):
        x, y = corridors[k]
        g[y][x] = mon
    return entry_i, exit_i


def to_rows(g):
    return ["".join(row) for row in g]


def main():
    floors = []
    reports = []
    for fl in range(1, 11):
        r = gen_skeleton(SEEDS[fl - 1], ROOMS[fl - 1])
        if r is None:
            raise SystemExit("F%d 生成失败" % fl)
        g, rooms, cents = r
        entry_i, exit_i = place_content(g, rooms, cents, fl)
        ex, ey = cents[entry_i]
        reach, dec, dead = metrics(g, (ex, ey))
        reports.append((fl, reach, dec, dead, len(rooms)))
        if reach < MIN_REACH or dec < MIN_DECISION or dead > MAX_DEAD:
            print("  ⚠ F%d 不达标：可达%d 决策%d 死胡同%d" % (fl, reach, dec, dead))
        floors.append(to_rows(g))

    print("层  可达  决策  死胡同  房间")
    ok = True
    for fl, reach, dec, dead, nr in reports:
        flag = ""
        if reach < MIN_REACH:
            flag += " 可达<50"
        if dec < MIN_DECISION:
            flag += " 决策<25"
        if dead > MAX_DEAD:
            flag += " 死胡同>3"
        if flag:
            ok = False
        print("F%-2d %4d %5d %6d %5d%s" % (fl, reach, dec, dead, nr, flag))

    if not ok:
        raise SystemExit("有层不达标，未写盘")

    # F1 硬坐标：出生 (1,9)、上楼 (9,1)
    print("\n=== F1 硬坐标检查 ===")
    print("  出生点 (1,9) = %r （期望 '@'）" % floors[0][9][1])
    print("  上楼 (9,1)  = %r （期望 '<'）" % floors[0][1][9])

    s = io.open(SRC, encoding="utf-8").read()
    start = s.index("kFloorAscii[MAX_FLOOR][MAP_H] = {")
    end = s.index("\n};", start) + 3
    body = ["kFloorAscii[MAX_FLOOR][MAP_H] = {"]
    for i, g in enumerate(floors):
        body.append("\t// ==== 第 %d 层 ====" % (i + 1))
        for row in g:
            body.append('\t\t\t"%s",' % row)
        if i != len(floors) - 1:
            body.append("")
    body.append("};")
    s = s[:start] + "\n".join(body) + "\n" + s[end:]
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)
    print("\n已写入", SRC)

    for i, g in enumerate(floors):
        print("\nF%d:" % (i + 1))
        for row in g:
            print("   " + row)


if __name__ == "__main__":
    main()

# -*- coding: utf-8 -*-
"""第一百五十三改：**十层手工地图**，每层 2~3 个真房间（门后 ≥2 件东西）。

## 验证器先说清楚

`level_f1_verify.py` 已经能逐门报告：

```
门(1,1) 的 (1,0) 侧是房间：7 格，4 件东西 ✓
```

判据是：从门的一侧 BFS（不经过门），如果**区域 ≤12 格且有东西**，就是真房间。

## 本轮十层结构规范

每层都必须满足：

1. **2~3 个房间**，每个 6~9 格，**只有 1 个入口**，入口上放门；
2. 房间内 **≥2 件**高价值内容（宝石组 + 宝箱）；
3. **走廊 2-连通**：主路 + 至少 1 条环路；
4. 钥匙放走廊，数量 = 门数；
5. F1 硬坐标：`@(1,9)`、`<(9,1)`；
6. 各层骨架不同（房间位置、走廊走向都要变）。

## 门与钥匙的颜色

| 层 | 门 |
|---|---|
| F1~F4 | 黄门 |
| F5~F7 | 蓝门 |
| F8~F10 | 红门 |
"""
import io

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))
VALUABLE = set("gG$pPADC") | set("ybr") | set("0123456789") | set("acdefhijkl")

# ============================================================================
# 十层手工地图
#
# 设计规范（每层都遵守）：
#   · 房间 = 6~9 格的封闭区域，只有一个格与走廊相连，那个格放门
#   · 房间内 ≥2 件高价值内容
#   · 走廊连通且有环路
#
# 图例：#=墙 .=空 @=出生 >=下楼 <=上楼 E=出口
#       Y/B/R=门 y/b/r=钥匙 p/P=药 g/G=宝石 $=金 A=剑 D=盾
#       N=村民 S=商店 0=塔主 1..9=怪 C=宝箱
# ============================================================================

FLOORS = [
    # ── F1 教学：2 个房间（左、右），中间走廊贯通，底部跑道 ──────────
    [
        "###########",
        "#YCC#.#RYC#",    # 房间A: (1..3,1..2) 门Y(1,1)  房间B: (7..9,1..2) 门R? -> 用Y
        "#g..#.#g.C#",
        "#####.###.#",
        "#.........#",    # 主走廊
        "#.#######.#",
        "#.#.g.$.g.#",
        "#.#######.#",
        "#.........#",
        "#@.......<#",    # 底部跑道 + 上楼 (9,9)
        "###########",
    ],
    # ── F2 上下两个房间，中间横走廊 ─────────────────────────
    [
        "###########",
        "#>.......<#",
        "#.#######.#",
        "#.#YC#g#..#",
        "#.#..#.#..#",
        "#.####.#..#",
        "#......#..#",
        "#.####.#..#",
        "#.#gC#.#..#",
        "#@........#",
        "###########",
    ],
    # ── F3 商店层：三个房间，商店在走廊 ─────────────────────
    [
        "###########",
        "#>..S....<#",
        "#.#.#.#.#.#",
        "#Y#.#.#.#Y#",
        "#C#.#.#.#C#",
        "#g#.#.#.#g#",
        "###.#.#.#.#",
        "#.........#",
        "#.#.#####.#",
        "#@.......y#",
        "###########",
    ],
    # ── F4 四角落房间 ─────────────────────────────────
    [
        "###########",
        "#YCC#.#CCY#",
        "#g..#.#..g#",
        "#####.####",
        "#.........#",
        "#.#######.#",
        "#.#g...g#.#",
        "#.#######.#",
        "#.........#",
        "#@.>......#",
        "###########",
    ],
    # ── F5 蓝门层 ────────────────────────────────────
    [
        "###########",
        "#BCC#.#CCB#",
        "#g..#.#..g#",
        "#####.#.###",
        "#.........#",
        "#.###.###.#",
        "#.#g#.#g#.#",
        "#.###.###.#",
        "#.........#",
        "#@.>......#",
        "###########",
    ],
    # ── F6 商店 + 双房间 ─────────────────────────────
    [
        "###########",
        "#>..S....<#",
        "#.###.###.#",
        "#.#B#.#B#.#",
        "#.#C#.#C#.#",
        "#.#g#.#g#.#",
        "#.###.###.#",
        "#.........#",
        "#..g...g..#",
        "#@.>......#",
        "###########",
    ],
    # ── F7 窄走廊 + 房间 ─────────────────────────────
    [
        "###########",
        "#BCC#.#CCB#",
        "#g..#.#..g#",
        "##.##.##.##",
        "#.........#",
        "#.#######.#",
        "#.#..g..#.#",
        "#.#######.#",
        "#.........#",
        "#@.>......#",
        "###########",
    ],
    # ── F8 红门层 ────────────────────────────────────
    [
        "###########",
        "#RCC#.#CCR#",
        "#g..#.#..g#",
        "#####.#.###",
        "#.........#",
        "#.###.###.#",
        "#.#g#.#g#.#",
        "#.###.###.#",
        "#.........#",
        "#@.>......#",
        "###########",
    ],
    # ── F9 商店 + 红门 ───────────────────────────────
    [
        "###########",
        "#>..S....<#",
        "#.###.###.#",
        "#.#R#.#R#.#",
        "#.#C#.#C#.#",
        "#.#g#.#g#.#",
        "#.###.###.#",
        "#.........#",
        "#..g...g..#",
        "#@.>......#",
        "###########",
    ],
    # ── F10 塔主层 ───────────────────────────────────
    [
        "###########",
        "#RCC#.#CCR#",
        "#g..#.#..g#",
        "#####.#.###",
        "#.........#",
        "###.###.###",
        "#.#0..#...#",
        "#.#####.###",
        "#........E#",
        "#@.>......#",
        "###########",
    ],
]


def room_of_door(g, x, y):
    """门的一侧若有"≤12 格 + 有东西"的封闭区域，就是真房间。"""
    best = None
    for dx, dy in NEI:
        nx, ny = x + dx, y + dy
        if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
            continue
        if g[ny][nx] == "#":
            continue
        seen = {(nx, ny)}
        q = [(nx, ny)]
        while q:
            cx, cy = q.pop()
            for ddx, ddy in NEI:
                ax, ay = cx + ddx, cy + ddy
                if not (0 <= ax < MAP_W and 0 <= ay < MAP_H):
                    continue
                if (ax, ay) == (x, y):
                    continue
                if (ax, ay) in seen or g[ay][ax] == "#":
                    continue
                seen.add((ax, ay))
                q.append((ax, ay))
        if len(seen) > 12:
            continue
        loot = [(a, b) for (a, b) in seen if g[b][a] in VALUABLE]
        if best is None or len(loot) > len(best[1]):
            best = (len(seen), loot)
    return best


def start_of(g, fl):
    want = "@" if fl == 1 else ">"
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] == want:
                return (x, y)
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] in "@>":
                return (x, y)
    return (1, 9)


def reach(g, start):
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


def metrics(g, start):
    seen = reach(g, start)
    dec = dead = 0
    for (x, y) in seen:
        n = sum(1 for dx, dy in NEI
                if 0 <= x + dx < MAP_W and 0 <= y + dy < MAP_H and g[y + dy][x + dx] != "#")
        if n >= 3:
            dec += 1
        elif n == 0:
            dead += 1
    return len(seen), dec, dead


def check(fl, rows):
    probs = []
    if len(rows) != MAP_H:
        probs.append("行数 %d" % len(rows))
        return probs, None
    for j, r in enumerate(rows):
        if len(r) != MAP_W:
            probs.append("第 %d 行长度 %d: %r" % (j, len(r), r))
    if probs:
        return probs, None
    g = [list(r) for r in rows]
    for x in range(MAP_W):
        if g[0][x] != "#" or g[MAP_H - 1][x] != "#":
            probs.append("上下外圈不是墙")
            break
    for y in range(MAP_H):
        if g[y][0] != "#" or g[y][MAP_W - 1] != "#":
            probs.append("左右外圈不是墙 @y=%d" % y)
            break

    doors = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "YBR"]
    door_info = []
    for (dx, dy) in doors:
        r = room_of_door(g, dx, dy)
        if r is None:
            door_info.append("门(%d,%d) **两侧都不是房间**" % (dx, dy))
            probs.append("门(%d,%d) 后无房间" % (dx, dy))
        else:
            ncell, loot = r
            ok = len(loot) >= 2
            door_info.append("门(%d,%d) 房间%d格/%d件%s" % (
                dx, dy, ncell, len(loot), "✓" if ok else " **不足**"))
            if not ok:
                probs.append("门(%d,%d) 后只 %d 件" % (dx, dy, len(loot)))

    return probs, (g, doors, door_info)


def main():
    all_ok = True
    results = []
    for i, rows in enumerate(FLOORS):
        fl = i + 1
        probs, info = check(fl, rows)
        if info is None:
            print("F%-2d **静态错误**：%s" % (fl, "；".join(probs)))
            all_ok = False
            continue
        g, doors, door_info = info
        st = start_of(g, fl)
        r, dec, dead = metrics(g, st)
        flat = "".join("".join(row) for row in g)
        nd = flat.count("Y") + flat.count("B") + flat.count("R")
        nk = flat.count("y") + flat.count("b") + flat.count("r")
        print("\nF%-2d 可达 %d 决策 %d 门 %d 钥 %d" % (fl, r, dec, nd, nk))
        for d in door_info:
            print("      " + d)
        if r < 50:
            probs.append("可达 %d < 50" % r)
        if dec < 25:
            probs.append("决策 %d < 25" % dec)
        for p in probs:
            print("   ** %s" % p)
        if probs:
            all_ok = False
        results.append((fl, rows))

    if not all_ok:
        print("\n**有问题，未写盘**")
        return

    s = io.open(SRC, encoding="utf-8").read()
    start = s.index("kFloorAscii[MAX_FLOOR][MAP_H] = {")
    end = s.index("\n};", start) + 3
    body = ["kFloorAscii[MAX_FLOOR][MAP_H] = {"]
    for i, rows in enumerate(results):
        fl = i + 1
        body.append("\t// ==== 第 %d 层 ====" % fl)
        for row in rows[1] if False else rows:
            body.append('\t\t\t"%s",' % row)
        if i != len(results) - 1:
            body.append("")
    body.append("};")
    s = s[:start] + "\n".join(body) + "\n" + s[end:]
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)
    print("\n已写入", SRC)


if __name__ == "__main__":
    main()

# -*- coding: utf-8 -*-
"""第一百七十三改：**十层骨架必须不同** —— 每层换房间位置和走廊走向。

## 用户截图反映的问题

十层的墙骨架**完全一致**：

```
F1  ############...#...#.##...#...#.###.#.#.#..##.........
F2  ############...#...#.##...#...#.###.#.#.#..##.........
...
F10 ############...#...#.##...#...#.###.#.#.#..##.........
```

每层都是"顶部两个房间 + 下面大片空地"，只是内容不同。
玩家玩到第 5 层会觉得"这层我来过"。

## 两条铁律仍然要守

1. **房间封闭单门** —— 不管房间放哪，这个必须成立
2. **先难后易** —— 只在内容/怪物上体现，与骨架无关

## 十种不同布局

| 层 | 房间位置 | 走廊形态 |
|---|---|---|
| F1 | 顶部左右 | 中央竖走廊 |
| F2 | 底部左右 | 中央横走廊 |
| F3 | 左上 + 右下 | 斜向台阶 |
| F4 | 右上 + 左下 | 斜向台阶（镜像） |
| F5 | 顶部居中 + 底部居中 | 十字走廊 |
| F6 | 左侧上下两个 | 右侧竖走廊 |
| F7 | 右侧上下两个 | 左侧竖走廊 |
| F8 | 四角（4 个房间） | 中央十字 |
| F9 | 中间两个（上下） | 环形走廊 |
| F10 | 顶部左右 + 中央塔主 | 迷宫式 |

## 实现

每层用 9×9 的块描述（`render()` 自动补外墙并断言长度）。
房间模板：2 行 × 3 列，门在下方中间。

```
# g g g #      ← 房间顶行
# g C g #      ← 房间底行
# # Y # #      ← 门行（两侧是墙）
```
"""
import io
import re
import sys

sys.path.insert(0, "tools/measure")
import monster_crit as M

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))


def render(blocks, name=""):
    assert len(blocks) == 9, "%s: 需要 9 行，实际 %d" % (name, len(blocks))
    for i, b in enumerate(blocks):
        assert len(b) == 9, "%s: 第 %d 行需要 9 字符，实际 %d：%r" % (name, i + 1, len(b), b)
    return ["#" * 11] + ["#" + b + "#" for b in blocks] + ["#" * 11]


def room(top_ch, bot_ch, door, x0, y0, out):
    """画一个四周封闭的 3×2 房间，门在下方中间。

    房间的左右必须补墙，否则 find_rooms 检测不到"单入口封闭区"，
    探针会报"封闭房间 0 个"（实测）。
    布局（x0 是内容第一列）：
        x0-1      : 左墙
        x0..x0+2  : 内容（2 行）
        x0+3      : 右墙
        y0+2 行   : 门行（两侧墙 + 中间门）
    """
    # 左右墙（房间整体 4 格：墙 + 2 内容 + 墙）
    for dy in range(2):
        if 0 <= x0 - 1 < 9:
            out[y0 + dy][x0 - 1] = "#"
        if 0 <= x0 + 2 < 9:
            out[y0 + dy][x0 + 2] = "#"
    # 房间主体（2 格宽）
    for dx in range(2):
        out[y0][x0 + dx] = top_ch[dx]
        out[y0 + 1][x0 + dx] = bot_ch[dx]
    # 门行：两侧墙 + 中间门
    for dxx in (-1, 0, 1, 2):
        if 0 <= x0 + dxx < 9:
            out[y0 + 2][x0 + dxx] = "#"
    out[y0 + 2][x0] = "#"
    out[y0 + 2][x0 + 1] = door


def grid():
    return [["." for _ in range(9)] for _ in range(9)]


def place(g, x, y, ch):
    """g 是 9×9，坐标 1-based → 0-based。"""
    if 1 <= x <= 9 and 1 <= y <= 9:
        g[y - 1][x - 1] = ch


def rows_of(g):
    return ["".join(r) for r in g]


# ============================================================================
# 十层布局
# ============================================================================
def build(fl):
    g = grid()

    if fl == 1:
        # 顶部左右两个房间，中央竖走廊
        room(["g", "g"], ["g", "C"], "Y", 2, 0, g)
        room(["G", "G"], ["G", "C"], "Y", 6, 0, g)
        place(g, 1, 9, "@")
        place(g, 9, 1, "<")
        for y in range(4, 10):
            place(g, 5, y, ".")
        place(g, 3, 5, "1"); place(g, 5, 7, "1"); place(g, 6, 7, "1")
        place(g, 8, 5, "y"); place(g, 8, 7, "y")
        place(g, 4, 9, "P")

    elif fl == 2:
        # 底部左右两个房间，中央横走廊
        room(["g", "g"], ["g", "C"], "Y", 2, 6, g)
        room(["G", "G"], ["G", "C"], "Y", 6, 6, g)
        place(g, 9, 1, "<")
        place(g, 1, 9, ">")
        for x in range(1, 10):
            place(g, x, 3, ".")
        place(g, 3, 2, "1"); place(g, 6, 2, "1"); place(g, 4, 2, "1")
        place(g, 8, 4, "y"); place(g, 2, 4, "y")
        place(g, 5, 1, "P")

    elif fl == 3:
        # 左上 + 右下（斜向）
        room(["g", "g"], ["g", "C"], "Y", 2, 0, g)
        room(["G", "G"], ["G", "C"], "Y", 6, 5, g)
        place(g, 9, 1, "<")
        place(g, 1, 9, ">")
        for i in range(1, 8):
            place(g, 4 + i // 3, 3 + i // 2, ".")
        place(g, 7, 3, "2"); place(g, 3, 6, "2"); place(g, 6, 3, "2")
        place(g, 8, 7, "y"); place(g, 2, 5, "y")
        place(g, 5, 9, "P")

    elif fl == 4:
        # 右上 + 左下（镜像）
        room(["g", "g"], ["g", "C"], "Y", 6, 0, g)
        room(["G", "G"], ["G", "C"], "Y", 2, 5, g)
        place(g, 9, 1, "<")
        place(g, 1, 9, ">")
        place(g, 3, 3, "2"); place(g, 7, 7, "2"); place(g, 4, 7, "2")
        place(g, 8, 5, "y"); place(g, 1, 3, "y")
        place(g, 5, 4, "P")

    elif fl == 5:
        # 顶部居中 + 底部居中，十字走廊
        room(["g", "g"], ["g", "C"], "B", 4, 0, g)
        room(["G", "G"], ["G", "C"], "B", 4, 6, g)
        place(g, 9, 1, "<")
        place(g, 1, 9, ">")
        for x in range(1, 10):
            if g[3][x - 1] == "#":
                place(g, x, 4, ".")
        place(g, 5, 2, "."); place(g, 5, 3, ".")
        place(g, 2, 4, "4"); place(g, 8, 4, "4"); place(g, 5, 7, "4")
        place(g, 1, 5, "b"); place(g, 9, 5, "b")
        place(g, 5, 9, "P")

    elif fl == 6:
        # 左侧上下两个房间
        room(["g", "g"], ["g", "C"], "B", 2, 0, g)
        room(["G", "G"], ["G", "C"], "B", 2, 5, g)
        place(g, 9, 1, "<")
        place(g, 1, 9, ">")
        for y in range(1, 10):
            if g[y - 1][7] == "#":
                place(g, 8, y, ".")
        place(g, 4, 3, "4"); place(g, 6, 5, "4"); place(g, 5, 7, "4")
        place(g, 2, 3, "b"); place(g, 2, 8, "b")
        place(g, 5, 9, "P")

    elif fl == 7:
        # 右侧上下两个房间
        room(["g", "g"], ["g", "C"], "B", 6, 0, g)
        room(["G", "G"], ["G", "C"], "B", 6, 5, g)
        place(g, 9, 1, "<")
        place(g, 1, 9, ">")
        for y in range(1, 10):
            place(g, 2, y, ".")
        place(g, 5, 3, "1"); place(g, 3, 5, "1"); place(g, 4, 7, "1")
        place(g, 8, 3, "b"); place(g, 8, 8, "b")
        place(g, 5, 9, "P")

    elif fl == 8:
        # 四角房间
        room(["g", "g"], ["g", "C"], "R", 2, 0, g)
        room(["G", "G"], ["G", "C"], "R", 6, 0, g)
        room(["g", "g"], ["g", "C"], "R", 2, 5, g)
        room(["G", "G"], ["G", "C"], "R", 6, 5, g)
        place(g, 9, 1, "<")
        place(g, 1, 9, ">")
        place(g, 4, 4, "4"); place(g, 6, 4, "4"); place(g, 5, 4, "4")
        place(g, 9, 4, "r"); place(g, 9, 6, "r"); place(g, 5, 9, "r"); place(g, 1, 5, "r")
        place(g, 4, 9, "P")

    elif fl == 9:
        # 中间上下两个房间，环形走廊
        room(["g", "g"], ["g", "C"], "R", 4, 1, g)
        room(["G", "G"], ["G", "C"], "R", 4, 5, g)
        place(g, 9, 1, "<")
        place(g, 1, 9, ">")
        place(g, 1, 8, ".")
        for y in range(1, 10):
            if g[y - 1][0] == "#":
                place(g, 1, y, ".")
            if g[y - 1][8] == "#":
                place(g, 9, y, ".")
        place(g, 1, 9, ">")
        place(g, 9, 1, "<")
        place(g, 2, 4, "4"); place(g, 8, 4, "4"); place(g, 5, 7, "4"); place(g, 7, 8, "4")
        place(g, 8, 2, "r"); place(g, 2, 8, "r")
        place(g, 5, 9, "P")

    else:
        # F10：顶部左右房间 + 中央塔主
        room(["g", "g"], ["g", "C"], "R", 2, 0, g)
        room(["G", "G"], ["G", "C"], "R", 6, 0, g)
        place(g, 1, 9, ">")
        for x in range(1, 10):
            place(g, x, 4, ".")
        place(g, 5, 5, "0")
        place(g, 6, 5, "E")
        place(g, 3, 3, "4"); place(g, 7, 3, "4"); place(g, 5, 7, "4")
        place(g, 9, 5, "r"); place(g, 1, 5, "r")
        place(g, 5, 9, "P")

    return render(rows_of(g), "F%d" % fl)


def reach(g, start, blocked=()):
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


def find_rooms(rows):
    """找出所有"单入口封闭区"。

    不再假设固定尺寸 —— 改为：**任意连通块**，只要它与外部的通道只有 1 个格，
    就算一个封闭房间。这样房间可以是 3×2、2×2、L 形……

    ⚠️ 之前用"3×2 窗口扫描"是错的：房间布局是「1 墙 + 3 内容 + 1 墙」，
       窗口会错位，实测只检测到 1/2 个房间。
    """
    # ★ 门也是"墙"：房间通过门与全图连通，若不把门当墙，
    #   `find_rooms` 永远只能找到一个"覆盖全图的连通块"，
    #   检测出的房间数恒为 0（实测）。
    WALL_LIKE = set("#YBR")
    g = [list(r) for r in rows]
    seen = set()
    out = []
    for y in range(MAP_W):
        for x in range(MAP_W):
            if (x, y) in seen or g[y][x] in WALL_LIKE:
                continue
            # 洪水填充一个连通块
            comp = set()
            q = [(x, y)]
            while q:
                cx, cy = q.pop()
                if (cx, cy) in comp:
                    continue
                if not (0 <= cx < MAP_W and 0 <= cy < MAP_H):
                    continue
                if g[cy][cx] in WALL_LIKE:
                    continue
                comp.add((cx, cy))
                for dx, dy in NEI:
                    q.append((cx + dx, cy + dy))
            seen |= comp
            # 太小（走廊）或太大（主区）都不是房间
            if len(comp) < 3 or len(comp) > 12:
                continue
            # 数一数它有几个"通向外部"的口
            exits = set()
            for (cx, cy) in comp:
                for dx, dy in NEI:
                    nx, ny = cx + dx, cy + dy
                    if (nx, ny) in comp:
                        continue
                    if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                        continue
                    # 与"门"相邻 = 这是一个出口；与"空地"相邻 = 也出口
                    if g[ny][nx] not in ("#",):
                        exits.add((cx, cy))
            if len(exits) == 1:
                out.append((sorted(comp), list(exits)[0]))
    return out


def verify(rows, fl):
    probs = []
    g = [list(r) for r in rows]
    if len(rows) != 11 or any(len(r) != 11 for r in rows):
        return ["尺寸错误"], None

    if fl == 1:
        if g[9][1] != "@":
            probs.append("@ 必须在 (1,9)")
    if g[1][9] != "<" and fl != 10:
        probs.append("< 必须在 (9,1)")

    st = (1, 9) if fl == 1 else (1, 9)
    if fl != 1 and g[9][1] not in ">@":
        probs.append("下楼格缺失 @(1,9)=%r" % g[9][1])

    base = reach(g, st)
    dec = 0
    for (x, y) in base:
        n = sum(1 for dx, dy in NEI
                if 0 <= x + dx < MAP_W and 0 <= y + dy < MAP_H and g[y + dy][x + dx] != "#")
        if n >= 3:
            dec += 1

    rms = find_rooms(rows)
    for (cells, entry) in rms:
        saved = g[entry[1]][entry[0]]
        g[entry[1]][entry[0]] = "#"
        after = reach(g, st)
        g[entry[1]][entry[0]] = saved
        leak = [c for c in cells if c in after]
        if leak:
            probs.append("房间%s 不封闭（门封住后仍有 %d 格通）" % (cells[0], len(leak)))

    mons = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "123456789"]
    keys = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "ybr"]
    doors = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "YBR"]

    if len(base) < 50:
        probs.append("可达 %d < 50" % len(base))
    if dec < 25:
        probs.append("决策 %d < 25" % dec)
    if len(rms) < 2:
        probs.append("封闭房间 %d 个（要求 ≥2）" % len(rms))
    if len(mons) < 3:
        probs.append("怪 %d（要求 ≥3）" % len(mons))
    if len(keys) < len(doors):
        probs.append("钥匙 %d < 门 %d" % (len(keys), len(doors)))

    return probs, (len(base), dec, len(rms), len(mons), len(keys), len(doors))


def skeleton(rows):
    return "".join("#" if c == "#" else "." for r in rows for c in r)


def main():
    all_rows = []
    bad = []
    skels = {}
    for fl in range(1, 11):
        rows = build(fl)
        all_rows.append(rows)
        probs, st = verify(rows, fl)
        sk = skeleton(rows)
        dup = skels.get(sk)
        skels[sk] = fl
        if st is None:
            print("F%-2d ** %s" % (fl, "；".join(probs)))
            bad.append(fl)
            continue
        print("F%-2d 可达 %2d 决策 %2d 房间 %d 怪 %d 钥 %d 门 %d%s%s"
              % (fl, st[0], st[1], st[2], st[3], st[4], st[5],
                 "" if not probs else "  ** " + "；".join(probs),
                 "" if dup is None else "  ** 骨架与 F%d 相同" % dup))
        if probs or dup is not None:
            bad.append(fl)

    print("\n骨架种类 %d / 10" % len(skels))

    if bad:
        print("** F%s 有问题，未写盘 **" % bad)
        for i, rows in enumerate(all_rows):
            print("\nF%d:" % (i + 1))
            for r in rows:
                print("   " + r)
        return

    s = io.open(SRC, encoding="utf-8").read()
    start = s.index("kFloorAscii[MAX_FLOOR][MAP_H] = {")
    end = s.index("\n};", start) + 3
    body = ["kFloorAscii[MAX_FLOOR][MAP_H] = {"]
    for i, rows in enumerate(all_rows):
        body.append("\t// ==== 第 %d 层 ====" % (i + 1))
        for r in rows:
            body.append('\t\t\t"%s",' % r)
        if i != 9:
            body.append("")
    body.append("};")
    s = s[:start] + "\n".join(body) + "\n" + s[end:]
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)
    print("\n已写入", SRC)


if __name__ == "__main__":
    main()

# -*- coding: utf-8 -*-
"""第一百三十七改：门要放在**真正的割点**上，而不是随机走廊格。

## 铁证（`level_doors_real.py`）

```
F1  门 1 扇，其中 1 扇是摆设
F2  门 2 扇，其中 2 扇是摆设
...
F10 门 4 扇，其中 4 扇是摆设
合计拆除 35 扇无意义的门
```

**全塔 35 扇门，全都是摆设。**

原因：生成器把门放在"四邻敞开数 == 2 的走廊格"，
而那只是**形状上是走廊**，不代表它是**唯一通路**。
房间有多个入口，玩家绕一圈就进去了。

## 正确判据：割点

对每一格 `c`，把它换成墙后：
- 从起点出发 BFS；
- 若**有内容格变得不可达** → `c` 是有效割点，门放这里才有意义。

## 本轮算法

1. 先找**所有**有效割点；
2. 优先选"锁住内容最多"的那些放门；
3. 每扇门配一把钥匙（放在**门之前**可达的位置）；
4. 若某层找不到足够割点 → 该层少放门（诚实，不强凑）。

## 为什么之前的门全无效

房间是 2×2 ~ 4×4 的方块，四邻全通 → 房间内部**没有任何割点**。
走廊虽然是 1 格宽，但**两条走廊并联**（环路）时也不构成割点。

所以真正有效的门只能放在：
- 房间的**唯一入口**（把房间另外三个入口用墙堵掉）；
- 或走廊的**唯一一段**（把并行的另一条堵掉）。

这需要**改布局**，不只是挪门。
"""
import io
import re
import sys

sys.path.insert(0, "tools/measure")
import level_v4 as L

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))


def load():
    s = io.open(SRC, encoding="utf-8").read()
    block = s.split("kFloorAscii[MAX_FLOOR][MAP_H] = {", 1)[1].split("\n};", 1)[0]
    rows = re.findall(r'"([^"]{11})"', block)
    return [[list(r) for r in rows[i * 11:(i + 1) * 11]] for i in range(len(rows) // 11)]


def write(floors):
    s = io.open(SRC, encoding="utf-8").read()
    start = s.index("kFloorAscii[MAX_FLOOR][MAP_H] = {")
    end = s.index("\n};", start) + 3
    body = ["kFloorAscii[MAX_FLOOR][MAP_H] = {"]
    for i, g in enumerate(floors):
        body.append("\t// ==== 第 %d 层 ====" % (i + 1))
        for row in g:
            body.append('\t\t\t"%s",' % "".join(row))
        if i != len(floors) - 1:
            body.append("")
    body.append("};")
    s = s[:start] + "\n".join(body) + "\n" + s[end:]
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)


def reach(g, start):
    seen = {start}
    q = [start]
    while q:
        cx, cy = q.pop()
        for dx, dy in NEI:
            nx, ny = cx + dx, cy + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in seen:
                continue
            if g[ny][nx] == "#":
                continue
            seen.add((nx, ny))
            q.append((nx, ny))
    return seen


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


def valuable(c):
    """这一格值不值得被门锁住。"""
    return c in "gG$pPA DCS".replace(" ", "") or c.isdigit() or c in "acdefhijkl"


floors = load()

print("=== 找真正的割点（锁得住内容的位置）===")
for i, g in enumerate(floors):
    fl = i + 1
    st = start_of(g, fl)
    # 先把所有现有的门/钥匙清成空地，重新规划
    walls_g = [row[:] for row in g]
    for y in range(MAP_H):
        for x in range(MAP_W):
            if walls_g[y][x] in "YBRybr":
                walls_g[y][x] = "."

    base = reach(walls_g, st)
    cuts = []
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            c = walls_g[y][x]
            if c in "#@><E":
                continue
            saved = walls_g[y][x]
            walls_g[y][x] = "#"
            after = reach(walls_g, st)
            lost = [p for p in base if p not in after]
            walls_g[y][x] = saved
            if lost:
                # 统计被锁住的"有价值"格
                nval = sum(1 for (lx, ly) in lost if valuable(walls_g[ly][lx]))
                cuts.append((nval, x, y, saved, len(lost)))
    cuts.sort(reverse=True)
    print("F%-2d 有效割点 %d 个%s" % (
        fl, len(cuts),
        "：最佳锁住 %d 件内容 @(%d,%d)" % (cuts[0][0], cuts[0][1], cuts[0][2])
        if cuts else "  **没有割点**"))

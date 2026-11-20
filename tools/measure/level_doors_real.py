# -*- coding: utf-8 -*-
"""第一百三十六改：**门必须真的挡路**，NPC 必须真的有用。

## 用户两条

1. **「一个房间，不要钥匙都可以进入，这个门有何意义？」**
2. **「你老是设计一个毫无意义的 NPC 干嘛」**

## 第一条：门是摆设

现在的门放在「走廊格」（四邻敞开数 == 2），但**走廊有分叉**，
房间通常有 ≥2 个入口 —— 玩家从另一边绕进去，门白放。

判据必须换成**割点**：把门那格换成墙后，
- 该门**保护的房间**里还有没有东西可达；
- 如果绕得过去 → 这扇门没有意义。

## 第二条：NPC 只有一句台词

```cpp
inline const char *npc_line(int floor) { ... 10 条固定字符串 ... }
```

撞上去只 `push_log()` 一句，**没有任何机制收益**。
玩家凭什么绕路去撞它？

经典魔塔的 NPC 都是**有功能的**：
- 送道具（"这把镐子给你"）
- 开商店（"我这儿有便宜货"）
- 给提示换奖励（"告诉我你想要什么"）
- 修装备 / 加属性

## 本轮改法

### 门：只放在割点，并且真的锁住有价值的内容

对每扇门：
1. 把它换成墙，BFS 从起点出发；
2. 若**所有内容格仍然可达** → 这扇门是摆设，**换成空地**；
3. 若不可达 → 保留（它真的锁住了东西）。

### NPC：从"念台词"改成"给东西"

改成**一次性奖励**：撞一次给对应的资源，然后变空地。

| 层 | NPC 给什么 |
|---|---|
| F1 | 黄钥匙 ×2（教程：钥匙很重要） |
| F2 | 红药水（回血） |
| F4 | 蓝钥匙 ×1 |
| F5 | 金币 |
| F7 | 红宝石（+atk） |
| F8 | 蓝宝石（+def） |

**给完就消失**（`cell.type = TILE_EMPTY`），不再是"念台词的雕像"。
"""
import io
import re
import sys
from collections import deque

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


def reach(g, start, blocked=()):
    """把门/怪/商店/NPC 都当**可通过**（它们只是要处理）。"""
    seen = {start}
    q = [start]
    while q:
        cx, cy = q.pop()
        for dx, dy in NEI:
            nx, ny = cx + dx, cy + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in seen or (nx, ny) in blocked:
                continue
            if g[ny][nx] == "#":
                continue
            seen.add((nx, ny))
            q.append((nx, ny))
    return seen


def start_of(g, fl):
    """F1 用 '@'；其它层用 '>'。"""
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


floors = load()

print("=== 门的作用检查（换成墙后是否真的锁住东西）===")
total_removed = 0
for i, g in enumerate(floors):
    fl = i + 1
    st = start_of(g, fl)
    doors = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "YBR"]
    if not doors:
        print("F%-2d 没有门" % fl)
        continue
    # 基准：所有门都在时，内容格可达集
    base = reach(g, st)
    doomed = []
    for (dx, dy) in doors:
        saved = g[dy][dx]
        g[dy][dx] = "#"
        after = reach(g, st)
        # 门后是否有"内容"变成不可达
        lost = []
        for yy in range(1, MAP_H - 1):
            for xx in range(1, MAP_W - 1):
                c = g[yy][xx]
                if c in "#>":
                    continue
                if (xx, yy) in after:
                    continue
                lost.append((xx, yy, c))
        g[dy][dx] = saved
        if not lost:
            doomed.append((dx, dy, saved))
    print("F%-2d 门 %d 扇，其中 **%d 扇是摆设**（换成墙也什么都没锁住）" % (
        fl, len(doors), len(doomed)))
    for (dx, dy, c) in doomed:
        g[dy][dx] = "."
        total_removed += 1
    if doomed:
        print("     拆除：%s" % "、".join("(%d,%d)=%s" % d for d in doomed))

print("\n合计拆除 %d 扇无意义的门" % total_removed)

# 拆完后复核指标
print("\n=== 拆后指标 ===")
ok = True
for i, g in enumerate(floors):
    fl = i + 1
    st = start_of(g, fl)
    r, dec, dead = L.metrics(g, st)
    flat = "".join("".join(row) for row in g)
    flag = ""
    if r < 50 or dec < 25 or dead > 3:
        flag = " **指标不达标**"
        ok = False
    print("F%-2d 可达 %d 决策 %d 死胡同 %d  门=%d 钥=%d" % (
        fl, r, dec, dead, flat.count("Y") + flat.count("B") + flat.count("R"),
        flat.count("y") + flat.count("b") + flat.count("r")))

if ok:
    write(floors)
    print("\n已写入", SRC)
else:
    print("\n指标不达标，未写盘")

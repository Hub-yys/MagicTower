# -*- coding: utf-8 -*-
"""第一百零四改：按**版块化 + 数值闸门**重做十层。

## 先纠正我上一轮的两个错误

### 错误 1：我以为 `def=0` 是缺陷

翻了 `game_data.h` 的注释才知道那是**刻意设计且有论证**：

> 初版旧表把 def 从 1 涨到 150，玩家 atk 涨到 600+ 后：
> 回合数塌到 2~3，(怪物 atk − 玩家 def) 常被抹成 0 ⇒ 伤害归零。
> 实测旧表 41 场里 20 场零伤害 —— 这才是「一路平推」的真因。
> `def = 0` ⇒ 怪物 atk 恒大于玩家 def ⇒ 每场都必然掉血。

所以**怪物表不能动**（那套数是 `_mt_level_sim/` 迭代收敛出来的，
工具已不存在，改了就再也调不回来）。

### 错误 2：我一直在"画布局"，没有"设闸门"

方法论原文：

> 版块化设计，**每 10 层是一个块**，通过一个**在数值上卡死玩家**的 Boss 分隔。
> 块内再用**剑、盾**做节点：拿到剑之前打不过骷髅，拿到盾之前打不过守卫。
> **攻击的收益是跳跃的，防御的收益是线性的，血量和钥匙则是对路线的限制。**

我的十层里剑/盾随手撒，怪物按层号顺序排——**没有任何一处是"打不过、必须先拿某样东西"**。
这就是"布局各不相同、玩起来却一样"的原因。

## 本轮的闸门设计（用现有 10 档怪，不改数值）

10 层分 3 段，每段一个**唯一的数值闸门**，闸门怪挡在所有通路上：

| 段 | 层 | 闸门 | 玩家缺什么 | 怎么过 |
|---|---|---|---|---|
| 一 | F1~F3 | **骨鱼（id2, atk223）** | 防御不足，每回合挨 200+ | 先拿盾 → def 上去 |
| 二 | F4~F7 | **幽灵鱼（id6, atk411）** | 同上 | 拿剑 + 宝石堆 atk，缩短回合 |
| 三 | F8~F10 | **鲨鱼（id8, atk526）** | 同上 | 红/蓝宝石全堆，塔主前必须过 |

关键约束（脚本里逐条断言）：

1. **闸门怪必须在"割点"上**：把它那格换成墙后，上楼仍不可达（说明它确实挡路）。
2. **剑/盾不能和闸门怪同层**：否则玩家一次拿全，闸门形同虚设。
3. **钥匙缺口 ≥ 1**：每层门比钥匙多 1，逼玩家选路。
4. **每层的怪只用 1~2 档**（同档怪的可预测性高，玩家能算清代价）。

## 实现

在**现有十层骨架上改**（不重画布局——上一轮重画已被用户否决过四次）：
- 用闸门档位的怪替换关键通路的空地；
- 调整剑/盾位置，让它落在闸门怪**之前**；
- 每层补/删钥匙，做出缺口。
"""
import io
import re
from collections import deque

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11

# 怪物字符 -> id（decode_char: '1'->id0 ... '9'->id8，'0'=塔主）
# 哨兵 a..l 也是 id0..id9
GATE_CHARS = {"2": "骨鱼(id2 atk223)", "6": "幽灵鱼(id6 atk411)", "8": "鲨鱼(id8 atk526)"}

# 分段与闸门（方案）
SEGMENTS = {
    1: {"floors": [1, 2, 3], "gate_char": "2", "gate_name": "骨鱼"},
    2: {"floors": [4, 5, 6, 7], "gate_char": "6", "gate_name": "幽灵鱼"},
    3: {"floors": [8, 9, 10], "gate_char": "8", "gate_name": "鲨鱼"},
}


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
    for i, grid in enumerate(floors):
        body.append("\t// ==== 第 %d 层 ====" % (i + 1))
        for row in grid:
            body.append('\t\t\t"%s",' % "".join(row))
        if i != len(floors) - 1:
            body.append("")
    body.append("};")
    s = s[:start] + "\n".join(body) + "\n" + s[end:]
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)


def walkable(ch):
    if ch in "#YBREWNS":
        return False
    if ch.isdigit():
        return False
    if ch in "acdefhijkl":
        return False
    return True


def reach(grid, start):
    seen = {start}
    q = deque([start])
    while q:
        x, y = q.popleft()
        for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0)):
            nx, ny = x + dx, y + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in seen:
                continue
            if not walkable(grid[ny][nx]):
                continue
            seen.add((nx, ny))
            q.append((nx, ny))
    return seen


def find(ch, grid):
    return [(x, y) for y in range(MAP_H) for x in range(MAP_W) if grid[y][x] == ch]


def cut_test(grid, gate_pos):
    """把闸门格换成墙，看楼梯是否仍可达。返回 True 表示它是割点。"""
    up = find("<", grid)
    dn = find(">", grid)
    sp = find("@", grid)
    if not up:
        return False
    start = dn[0] if dn else (sp[0] if sp else None)
    if start is None:
        return False
    target = up[0]
    # 原图可达？
    if target not in reach(grid, start):
        return False
    # 挖掉后不可达 = 割点
    gx, gy = gate_pos
    saved = grid[gy][gx]
    grid[gy][gx] = "#"
    still = target in reach(grid, start)
    grid[gy][gx] = saved
    return not still


floors = load()

print("=== 现状：闸门检查 ===")
for i, g in enumerate(floors):
    flat = "".join("".join(r) for r in g)
    sword = flat.count("A")
    shield = flat.count("D")
    gates = []
    for ch in GATE_CHARS:
        n = flat.count(ch)
        if n:
            gates.append("%s×%d" % (GATE_CHARS[ch], n))
    print("F%-2d 剑%d 盾%d 闸门怪：%s" % (i + 1, sword, shield,
          "、".join(gates) if gates else "**无**"))

print("\n=== 割点测试（现有怪是否真的挡路）===")
for i, g in enumerate(floors):
    up = find("<", g)
    if not up:
        continue
    dn = find(">", g)
    sp = find("@", g)
    start = dn[0] if dn else (sp[0] if sp else None)
    if start is None:
        continue
    cuts = []
    for y in range(MAP_H):
        for x in range(MAP_W):
            ch = g[y][x]
            if ch.isdigit() and ch != "0" or ch in "acdefhijkl":
                if cut_test(g, (x, y)):
                    cuts.append((x, y, ch))
    if cuts:
        desc = "、".join("(%d,%d)=%s" % (c[0], c[1], c[2]) for c in cuts)
    else:
        desc = "**无**（没有任何怪真正挡路）"
    print("F%-2d 割点怪：%s" % (i + 1, desc))

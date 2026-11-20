# -*- coding: utf-8 -*-
"""第一百二十九改：F10 的塔主房太"敞" —— 加最终战的门槛。

## 实测

```
F10:
   ###########
   #p$p#######
   #P$G#>0Ey##     ← 塔主(6,2) 出口(7,2) 紧挨着下楼(5,2)
   ##..#..@$##     ← 出生(7,3) 一步就能打到塔主
```

玩家一进 F10 就能直取塔主，**没有任何最终战的感觉**。
而 `atk=410` 打塔主 13 回合、掉 1781 血（总血 7112）——
塔主本来就弱，还不用经过任何东西。

## 为什么不能改塔主数值

`game_data.h` 的怪物表是 `_mt_level_sim/` 迭代收敛出来的，
塔主还有 `selftest.gd` 硬锁 `hp 2500 / atk 450 / def 220`。动它会连带崩掉整套标定。

## 改法：加"最终走廊"

在出生点和塔主之间：
1. 放 **2 只最强杂兵**（`9` = 鲨鱼）当守卫；
2. 放 **1 道红门**（需要红钥匙，而红钥匙在本层最远的宝箱里）；
3. 塔主房只留一个入口。

这样玩家必须：
- 先绕到最远的房间拿红钥匙（顺路吃补给）
- 打掉两只鲨鱼
- 才能面对塔主

**压力来自"必须打完这些"，而不是塔主本身多强。**

## 具体做法

找出塔主房，把它围起来只留 1 个开口，开口前放门 + 守卫。
"""
import io
import sys

sys.path.insert(0, "tools/measure")
import level_v4 as L

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))


def load():
    s = io.open(SRC, encoding="utf-8").read()
    block = s.split("kFloorAscii[MAX_FLOOR][MAP_H] = {", 1)[1].split("\n};", 1)[0]
    import re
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


floors = load()
g = floors[9]

# 找塔主
boss = None
for y in range(MAP_H):
    for x in range(MAP_W):
        if g[y][x] == "0":
            boss = (x, y)
print("塔主在", boss)
if not boss:
    raise SystemExit("F10 没有塔主")

bx, by = boss
# 塔主四周：把空地改成墙，只留一个开口
opening = None
for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0)):
    nx, ny = bx + dx, by + dy
    if not (0 < nx < MAP_W - 1 and 0 < ny < MAP_H - 1):
        continue
    c = g[ny][nx]
    if c in "#0E<":
        continue
    if opening is None:
        opening = (nx, ny)
        continue
    g[ny][nx] = "#"

print("保留开口", opening)
if opening:
    ox, oy = opening
    # 开口放红门
    g[oy][ox] = "R"
    # 门外放 2 只守卫
    guards = 0
    for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0), (1, 1), (-1, -1)):
        if guards >= 2:
            break
        nx, ny = ox + dx, oy + dy
        if not (0 < nx < MAP_W - 1 and 0 < ny < MAP_H - 1):
            continue
        if g[ny][nx] in "#0ER<>@":
            continue
        g[ny][nx] = "9"
        guards += 1
    # 红钥匙放在离塔主最远的地方
    best = None
    bestd = -1
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            if g[y][x] in "$gGPy":
                d = abs(x - bx) + abs(y - by)
                if d > bestd:
                    bestd = d
                    best = (x, y)
    if best:
        g[best[1]][best[0]] = "r"
        print("红钥匙放在", best, "距塔主", bestd)
    print("放了 %d 只守卫" % guards)

write(floors)

print("\n=== 新的 F10 ===")
for row in floors[9]:
    print("   " + "".join(row))

# 校验
flat = "".join("".join(r) for r in floors[9])
print("\n塔主 %d 出口 %d 红门 %d 红钥 %d 守卫 %d" % (
    flat.count("0"), flat.count("E"), flat.count("R"),
    flat.count("r"), flat.count("9")))
start = None
for y in range(MAP_H):
    for x in range(MAP_W):
        if floors[9][y][x] in "@>":
            start = (x, y)
            break
    if start:
        break
reach, dec, dead = L.metrics(floors[9], start)
print("可达 %d 决策 %d 死胡同 %d" % (reach, dec, dead))

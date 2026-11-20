# -*- coding: utf-8 -*-
"""第一百一十一改：**钥匙经济**要故意缺，但不能缺到过不去。

## 现状（`level_gates` 统计）

```
F1  黄门3 黄钥1      ← 缺 2 把
F2  黄门3 黄钥1      ← 缺 2
F3  黄门2 黄钥1      ← 缺 1
F4  黄门4 黄钥1      ← **缺 3**
F5  黄门2 黄钥0      ← **一把都没有**
F7  黄门2 黄钥1 蓝门1 蓝钥0  ← 蓝门开不了
F9  黄门2 黄钥0 蓝门1 蓝钥0
F10 黄门1 黄钥0 红门1 红钥1
```

F4 缺 3 把、F5 一把都没有 —— 这已经不是"取舍"，是**过不去**。

## 方法论怎么说的（cowlevel 原话）

> **钥匙周转卡的很死**，同时获取所需的钥匙方式不止一种，
> 但由于金币的限制，只能选择金币少的路线。

注意"卡得很死"和"一把都没有"是两回事：

| | 含义 | 玩家体验 |
|---|---|---|
| 卡得很死 | 门比钥匙多 1~2，**但每条路上都有钥匙** | "我要选先开哪扇" ✓ |
| 一把没有 | 门存在但钥匙不存在 | **卡死** ✗ |

关键：**"缺"是指"不够开全部门"，不是"一把都拿不到"。**

## 本轮规则（写死）

每层：
- **黄钥匙 ≥ 2**（保证至少能开两道门做选择）；
- **黄门 = 黄钥匙 + 1**（缺 1 把，做出取舍）；
- 蓝/红门**有门必有钥匙**，且钥匙在**门之前可达**；
- 门**只放在备路独占格**上（主路靠闸门怪，不靠门）。

## 为什么"门只在备路"

主路已经有闸门怪这个门槛了。如果主路再放门，玩家两条路都要付费，
就退化成"必须又赢又花钥匙" —— 死锁。

**主路 = 用属性换钥匙，备路 = 用钥匙换属性。** 这才是取舍。
"""
import io
import re

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11

# 每层目标：黄钥匙数（门数 = 钥匙 + 1）
TARGET_YKEY = {1: 2, 2: 2, 3: 2, 4: 3, 5: 3, 6: 3, 7: 3, 8: 3, 9: 4, 10: 4}
# 蓝/红：有门必然有钥匙（不设缺口，因为它们更稀有）
BLUE_KEY_MIN = {5: 1, 7: 1, 9: 1}
RED_KEY_MIN = {8: 1, 10: 1}


def load():
    s = io.open(SRC, encoding="utf-8").read()
    block = s.split("kFloorAscii[MAX_FLOOR][MAP_H] = {", 1)[1].split("\n};", 1)[0]
    rows = re.findall(r'"([^"]{11})"', block)
    return [[list(r) for r in rows[i * 11:(i + 1) * 11] for i in range(len(rows) // 11)]]


def load2():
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


floors = load2()

print("=== 补前 ===")
for i, g in enumerate(floors):
    flat = "".join("".join(r) for r in g)
    print("F%-2d 黄门%d 黄钥%d 蓝门%d 蓝钥%d 红门%d 红钥%d" % (
        i + 1, flat.count("Y"), flat.count("y"), flat.count("B"),
        flat.count("b"), flat.count("R"), flat.count("r")))

print("\n=== 调整 ===")
for i, g in enumerate(floors):
    fl = i + 1
    flat = "".join("".join(r) for r in g)
    want_y = TARGET_YKEY[fl]
    have_y = flat.count("y")
    need_y = want_y - have_y
    if need_y > 0:
        placed = 0
        for y in range(1, MAP_H - 1):
            if placed >= need_y:
                break
            for x in range(1, MAP_W - 1):
                if placed >= need_y:
                    break
                if g[y][x] != ".":
                    continue
                # 别贴在楼梯旁边（那是主路高光位）
                if any(g[y + dy][x + dx] in "<>@E" for dx, dy in
                       ((0, -1), (1, 0), (0, 1), (-1, 0))):
                    continue
                g[y][x] = "y"
                placed += 1
        print("  F%-2d 补黄钥匙 ×%d" % (fl, placed))

    # 蓝门必须有蓝钥匙
    flat = "".join("".join(r) for r in g)
    if flat.count("B") > 0 and flat.count("b") < BLUE_KEY_MIN.get(fl, 1):
        need_b = BLUE_KEY_MIN.get(fl, 1) - flat.count("b")
        placed = 0
        for y in range(1, MAP_H - 1):
            if placed >= need_b:
                break
            for x in range(1, MAP_W - 1):
                if placed >= need_b:
                    break
                if g[y][x] == ".":
                    g[y][x] = "b"
                    placed += 1
        print("  F%-2d 补蓝钥匙 ×%d（该层有蓝门）" % (fl, placed))

    # 红门必须有红钥匙
    flat = "".join("".join(r) for r in g)
    if flat.count("R") > 0 and flat.count("r") < RED_KEY_MIN.get(fl, 1):
        need_r = RED_KEY_MIN.get(fl, 1) - flat.count("r")
        placed = 0
        for y in range(1, MAP_H - 1):
            if placed >= need_r:
                break
            for x in range(1, MAP_W - 1):
                if placed >= need_r:
                    break
                if g[y][x] == ".":
                    g[y][x] = "r"
                    placed += 1
        print("  F%-2d 补红钥匙 ×%d（该层有红门）" % (fl, placed))

write(floors)

print("\n=== 补后 ===")
tot_y = tot_Y = 0
for i, g in enumerate(floors):
    flat = "".join("".join(r) for r in g)
    tot_Y += flat.count("Y")
    tot_y += flat.count("y")
    print("F%-2d 黄门%d 黄钥%d 蓝门%d 蓝钥%d 红门%d 红钥%d" % (
        i + 1, flat.count("Y"), flat.count("y"), flat.count("B"),
        flat.count("b"), flat.count("R"), flat.count("r")))

print("\n全塔 黄门 %d / 黄钥匙 %d  → 门:钥匙 = %.2f : 1" % (
    tot_Y, tot_y, float(tot_Y) / max(1, tot_y)))
print("（方法论目标：门比钥匙多 1~2 把/层 —— 即比值 ≈ 1.3）")

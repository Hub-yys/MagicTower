# -*- coding: utf-8 -*-
"""第一百一十四改：**钥匙不能被清掉** —— 补回并重新配比。

## 铁证

```
F1  黄门3 黄钥1      F5  黄门2 黄钥0
F2  黄门3 黄钥1      F8  黄门2 黄钥0
F3  黄门2 黄钥1      F9  黄门1 黄钥0
F4  黄门3 黄钥1      F10 黄门1 黄钥0
合计 门 21 / 钥匙 6      ← 缺 15 把
```

`level_gate_final.py` 里我写了：

```python
for (gx, gy) in set1 | set2:
    if is_mon(g[gy][gx]):
        g[gy][gx] = "."
```

只清怪物。但**放门的那一步用了 `reversed(sorted(ex1))`** —— 排序后从"最后"开始放，
而 `sorted()` 按 (x,y) 元组排序，`reversed` 后第一个就是 (x 最大, y 最大)，
那常常是**钥匙格**（`y`/`b`/`r`）—— 我判断 `g[gy][gx] != "."` 就跳过，
所以不会覆盖钥匙……

那钥匙为什么少了？是**放门把空地变成了门**，门多了钥匙没跟着多。
上一版 `level_keys.py` 补过钥匙，但之后 `level_gate_final.py` 又从
`_pre_gates` 备份重跑，补的钥匙丢了。

## 本轮顺序（重要）

这是第三次栽在"脚本 A 改完，脚本 B 从备份重跑，A 的改动没了"。

**固定流水线，按顺序一次跑完**：

```
1. level_gate_final.py   —— 通路收敛 + 门槛（主路怪/门，备路门）
2. level_keys.py         —— 补钥匙（门:钥匙 = 1.3:1）
3. 校验：check_difficulty 通关 + verify_map_playability 可达
```

任何一步都**从当前文件读、写回当前文件**，不再从备份重跑。

## 钥匙配比目标

方法论：「钥匙周转卡的很死」—— 是"不够开全部门"，不是"一把都没有"。

| 层 | 门 | 目标钥匙 |
|---|---|---|
| F1~F3 | 门数 | 门数 - 1（教学段，宽松） |
| F4~F7 | 门数 | 门数 - 1 |
| F8~F10 | 门数 | 门数 - 1 |

即 **门 : 钥匙 = 1 : 0.75**（每层缺 1 把），全塔比值 ≈ 1.33。
"""
import io
import re

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11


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


floors = load()

print("=== 补前 ===")
tot_d = tot_k = 0
for i, g in enumerate(floors):
    flat = "".join("".join(r) for r in g)
    tot_d += flat.count("Y")
    tot_k += flat.count("y")
    print("F%-2d 黄门%d 黄钥%d" % (i + 1, flat.count("Y"), flat.count("y")))
print("合计 门%d 钥匙%d  比值 %.2f" % (tot_d, tot_k, float(tot_d) / max(1, tot_k)))

print("\n=== 补钥匙（每层门数-1）===")
for i, g in enumerate(floors):
    fl = i + 1
    flat = "".join("".join(r) for r in g)
    doors = flat.count("Y")
    keys = flat.count("y")
    want = max(0, doors - 1)
    need = want - keys
    if need <= 0:
        print("  F%-2d 门%d 钥%d 已够（目标%d）" % (fl, doors, keys, want))
        continue
    placed = 0
    # 优先放在"死路/角落"（远离楼梯），让玩家要专门跑一趟
    cands = []
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            if g[y][x] != ".":
                continue
            near = any(g[y + dy][x + dx] in "<>@E" for dx, dy in
                       ((0, -1), (1, 0), (0, 1), (-1, 0)))
            cands.append((near, x, y))
    cands.sort()          # near=False 的排前面（好位置优先）
    for (_near, x, y) in cands:
        if placed >= need:
            break
        g[y][x] = "y"
        placed += 1
    print("  F%-2d 门%d 钥%d → 补 %d" % (fl, doors, keys, placed))

write(floors)

print("\n=== 补后 ===")
tot_d = tot_k = 0
for i, g in enumerate(floors):
    flat = "".join("".join(r) for r in g)
    tot_d += flat.count("Y")
    tot_k += flat.count("y")
    print("F%-2d 黄门%d 黄钥%d 蓝门%d 蓝钥%d 红门%d 红钥%d" % (
        i + 1, flat.count("Y"), flat.count("y"), flat.count("B"),
        flat.count("b"), flat.count("R"), flat.count("r")))
print("合计 黄门%d 黄钥%d  比值 %.2f（目标 ≈1.33）" % (
    tot_d, tot_k, float(tot_d) / max(1, tot_k)))

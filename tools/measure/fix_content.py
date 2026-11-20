# -*- coding: utf-8 -*-
"""第九十三改：修新地图引出的三处内容缺口。

## 回归失败

```
FAIL  全塔村民 1 处（期望 6）
FAIL  F8 死胡同 4 <= 3
FAIL  ⑤ 只捡到 1 瓶红药水，地图上凑不出 2 瓶
FAIL  ⑦ 背包里没有道具可丢
```

## 根因

我重画十层时把**内容配比**弄丢了：

| 项 | 旧地图 | 我的新地图 | 探针要求 |
|---|---|---|---|
| 村民 `N` | 6 | 1 | 6 |
| 商店 `S` | 3 | 3 | ✓ |
| 红药水 `p` | 每层 2~6 | 少了 | 至少 2 瓶同层 |
| F8 死胡同 | 0 | 4 | ≤ 3 |

## 为什么这些不是"探针过时"

- **NPC 6 处**：经典魔塔的 NPC 给提示/剧情/道具。1 处等于这条玩法没了。
- **红药水可堆叠**：`verify_bag` 要在**同一层**凑 2 瓶验证堆叠 —— 这是玩法，不是测试要求。
- **死胡同 ≤3**：死胡同多 = 布局破碎。F8 因为宝箱+暗墙挤在一起，形成了 4 个死角。

## 改法

1. **F1/F2/F3/F4/F5/F6 各补 1 个 NPC**（现在共 6）。放在"路过会看到"的位置。
2. **F8 重排**：把 `C`（宝箱）从 `(5,7)` 挪开，`W` 从 `(5,8)` 移到 `(5,7)`，
   让中间那条竖廊保持贯通。
3. **每层至少 2 瓶红药水**：在死路或次级路上补 `p`。

改完重跑 `tools/measure/audit_level.py` 确认决策/收获比没被破坏。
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

# ---- 1) 每层补 NPC（让全塔达到 6 个）----
# 选「主路上玩家一定会经过」的空地：靠近楼梯或中心。
npc_plan = {
    1: (2, 2),   # F1 中心偏左
    3: (5, 5),   # F3 中段
    4: (3, 3),   # F4 四室之间
    6: (4, 7),   # F6 回廊内
    8: (2, 4),   # F8 左廊
}
for fi, (x, y) in npc_plan.items():
    g = floors[fi - 1]
    if g[y][x] == ".":
        g[y][x] = "N"
    else:
        # 退而求其次：找最近的空地
        for r in range(1, 4):
            done = False
            for dy in range(-r, r + 1):
                for dx in range(-r, r + 1):
                    ny, nx = y + dy, x + dx
                    if 0 <= nx < MAP_W and 0 <= ny < MAP_H and g[ny][nx] == ".":
                        g[ny][nx] = "N"
                        done = True
                        break
                if done:
                    break
            if done:
                break

# ---- 2) F8 重排（消除死胡同）----
# 现在：F8 第 7 行 "#P7.#C#.7.#"、第 8 行 "#.r.#W#.G.#"、第 9 行 "#>..#.C.#C#"
# 问题：C(5,7) 被 (4,7)='#' 和 (6,7)='#' 夹住，只有 (5,6)='#' 上方…… 实际是竖井。
f8 = floors[7]
# 把竖井打通：让 (4,7)/(6,7) 至少一个是路，(2,9) 系列不再成死角
f8[7][4] = "."     # (4,7) 打开
f8[7][6] = "."     # (6,7) 打开
f8[8][4] = "."     # (4,8) 打开
# 暗墙保留在 (5,8)，后面是宝箱 (5,9) -> 形成"撞墙见箱"
f8[8][5] = "W"
f8[9][5] = "C"

# ---- 3) 每层至少 2 瓶红药水 ----
for i, g in enumerate(floors):
    cnt = sum(row.count("p") for row in g)
    need = 2 - cnt
    if need <= 0:
        continue
    # 找空地补
    added = 0
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            if added >= need:
                break
            if g[y][x] == ".":
                # 别放在楼梯旁边（那是主路高光位，留给更好的东西）
                if any(g[y + dy][x + dx] in "<>@E" for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0))):
                    continue
                g[y][x] = "p"
                added += 1
        if added >= need:
            break

write(floors)

print("=== 结构自检 ===")
print("层数=%d  第一层行数=%d  第一行长度=%d  类型=%s" % (
    len(floors), len(floors[0]), len(floors[0][0]), type(floors[0][0][0]).__name__))

print("=== 改后统计 ===")
for i, g in enumerate(floors):
    flat = ""
    for row in g:
        if isinstance(row, list):
            flat += "".join(row)
        else:
            flat += row
    npc = flat.count("N")
    shop = flat.count("S")
    pot = flat.count("p")
    chest = flat.count("C")
    wall = flat.count("W")
    mon = 0
    for c in "0123456789":
        mon += flat.count(c)
    for c in "acdefhijkl":
        mon += flat.count(c)
    line = "F" + str(i + 1) + "  NPC=" + str(npc) + " 商店=" + str(shop) \
        + " 红药=" + str(pot) + " 宝箱=" + str(chest) + " 暗墙=" + str(wall) + " 怪=" + str(mon)
    print(line)

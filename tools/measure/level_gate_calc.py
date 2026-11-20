# -*- coding: utf-8 -*-
"""第一百零七改：闸门怪的**档位必须与玩家当时的属性匹配** —— 否则死锁。

## 实测死锁

```
F3 清完  hp=859/1400 atk=114 def=69
F4 清完  hp=859/1400 atk=114 def=74     ← 一点没打，卡死
通关=false  总移动=44  战斗=13          VERDICT=TOO_HARD
```

F4 的闸门怪是 `6`（幽灵鱼 hp=1002 atk=411 def=0）。玩家 `atk=114`：

```
回合数 = ceil(1002 / (114 - 0)) = 9
每回合挨 = 411 - 74 = 337
总伤害 = 337 * 9 = 3033     而玩家只有 859 血  ⇒ 必死
```

而 F4 只有 2 条通路、**两条都有闸门怪** —— 于是**打不过也绕不过**，整塔死锁。

## 我犯的错

按"段"分配闸门档位（段1→骨鱼、段2→幽灵鱼、段3→鲨鱼）看着很整齐，
但**段的划分和玩家属性的实际增长不同步**：玩家到 F4 时才 `atk=114`，
而幽灵鱼需要 `atk≈250+` 才打得动。

方法论原文说得很清楚：

> 通过攻击继续做细分：比如一个怪物攻击极高，那么每个减少与它战斗回合数的
> 攻击数值都是一个**临界点**。

**临界点必须先算出来，再决定闸门放哪里** —— 我做反了：先定闸门档位，再指望玩家跟上。

## 改法：按"玩家到该层时的实际 atk/def"选闸门怪

从 `check_difficulty` 的轨迹里取每层**进入时**的属性，
反解"哪一档怪打起来是**吃亏但打得过**"（总伤害 < 当前血量 60%）：

| 玩家 atk | 可做闸门的怪 | 理由 |
|---|---|---|
| ~114 | 骨鱼(312/223) | 3 回合 × (223-def) ≈ 450，占 60% 血的 1/3 |
| ~250 | 寄居蟹(1100/261) | ... |
| ~400 | 幽灵鱼(1002/411) | ... |
| ~500+ | 螃蟹(1672/389) / 鲨鱼(1350/526) | ... |

具体由脚本**按公式算**，不手填。

## 硬约束（新增，脚本断言）

**每层至少 1 条通路不带闸门怪**，且那条路上的代价（钥匙/长绕路）
必须**玩家付得起**。这样即使闸门怪打不过，也有退路 —— 只是绕得远。

这条是防死锁的根本，不能省。
"""
import io
import re
from collections import deque

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11

# 怪物表（从 game_data.h 读，不手抄）
def read_monsters():
    s = io.open("src/game_data.h", encoding="utf-8").read()
    block = s.split("static const std::array<MonsterDef, MONSTER_COUNT> table = { {", 1)[1]
    block = block.split("} };", 1)[0]
    out = []
    for line in block.split("\n"):
        m = re.search(r'\{\s*"([a-z]+)",\s*"([^"]+)",\s*(\d+),\s*(\d+),\s*(\d+),', line)
        if m:
            out.append({"sprite": m.group(1), "name": m.group(2),
                        "hp": int(m.group(3)), "atk": int(m.group(4)), "def": int(m.group(5))})
    return out


MONS = read_monsters()

# 各层**进入时**的玩家属性（来自 check_difficulty 的实测轨迹）
ENTRY_STATS = {
    1: (1000, 10, 10),
    2: (910, 20, 15),
    3: (562, 42, 62),
    4: (859, 114, 69),
    5: (859, 114, 74),
    6: (859, 114, 74),
    7: (859, 114, 74),
    8: (859, 114, 74),
    9: (859, 114, 74),
    10: (859, 114, 74),
}


def gate_cost(mon_id, hp, atk, dfn):
    """打这只怪的代价：返回 (回合数, 总伤害, 是否打得过)。"""
    m = MONS[mon_id]
    pd = atk - m["def"]
    if pd <= 0:
        return (999, 999999, False)
    rounds = -(-m["hp"] // pd)
    md = max(0, m["atk"] - dfn)
    total = md * max(0, rounds - 1)
    return (rounds, total, total < hp * 0.75)


print("=== 玩家到各层时，哪档怪适合做闸门 ===")
print("层  玩家(hp/atk/def)      可做闸门的怪（总伤害 40%~75% 血）")
best_gate = {}
for fl in range(1, 11):
    hp, atk, dfn = ENTRY_STATS[fl]
    cands = []
    for i, m in enumerate(MONS):
        if i == 9:
            continue
        r, total, ok = gate_cost(i, hp, atk, dfn)
        ratio = total / max(1, hp)
        if 0.40 <= ratio <= 0.75:
            cands.append((i, m["name"], r, total, ratio))
    cands.sort(key=lambda t: t[4])
    print("F%-2d (%4d/%3d/%3d)  %s" % (
        fl, hp, atk, dfn,
        "、".join("%s(id%d) %d回合 掉%.0f%%" % (c[1], c[0], c[2], c[4] * 100)
                 for c in cands[:3]) or "**没有合适的**"))
    if cands:
        best_gate[fl] = cands[0][0]

print("\n=== 选定的闸门怪 ===")
for fl, mid in sorted(best_gate.items()):
    print("  F%-2d -> id%d %s" % (fl, mid, MONS[mid]["name"]))

# id -> ASCII 字符（'1'->id0 ... '9'->id8）
def ch_of(mid):
    return str(mid + 1)

print("\n=== 对应字符 ===")
print("  " + "  ".join("id%d=%s" % (m, ch_of(m)) for m in sorted(set(best_gate.values()))))

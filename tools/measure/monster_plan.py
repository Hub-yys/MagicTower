# -*- coding: utf-8 -*-
"""第一百六十六改：**先算清怪物梯度，再摆怪** —— 按临界点。

## 用户

> 「怪物的设计呢，又不是只有门」

## 算出来的怪物梯度（hp=1000 / def=10 时能打赢所需的最小 atk）

```
水母       atk≥ 10   (7 回合, 每回合挨 60)
蝠鲼       atk≥ 25   (13 回合, 每回合挨 82)
骨鱼       atk≥ 63   (5 回合, 每回合挨 213)
鹅颈藤壶   atk≥131   (6 回合, 每回合挨 197)
寄居蟹     atk≥275   (4 回合, 每回合挨 251)
幽灵鱼     atk≥334   (3 回合, 每回合挨 401)
龙虾/螃蟹/鲨鱼/鮟鱇   atk<400 都打不过 ← **等于墙**
```

## 这暴露了怪物表的两个问题

### 问题一：梯度断档

```
水母 10 → 蝠鲼 25 → 骨鱼 63 → 鹅颈藤壶 131 → 寄居蟹 275 → 幽灵鱼 334
```

跳跃是 `15 → 38 → 68 → 144 → 59`。**中间 131 到 275 有 144 的真空**，
玩家在这个区间里无怪可打。

### 问题二：4 只怪永远打不过

`龙虾(2616/202/0)`、`螃蟹(1672/389/0)`、`鲨鱼(1350/526/0)`、`深海鮟鱇(2500/450/220)`
—— `hp` 太高，`atk` 不够时回合数爆炸（每回合还挨 200~500）。

**它们不是"强怪"，是"墙"。** 魔塔里确实需要墙，但墙应该是**地形**（真墙），
不是"看起来能打但永远打不过的怪" —— 那会让玩家反复尝试、白费血。

## 本轮做法

### 1. 把 4 只"永远打不过"的怪**当墙用**，但明确标记

它们只放在**明显的死路尽头**（玩家看得见、试一次就知道打不过），
或者干脆不用。

### 2. 按临界点安排"教学顺序"

F1 水母（atk 10 可打）→ F2 蝠鲼（atk 25）→ F3 骨鱼（atk 63）→ F4 鹅颈藤壶（atk 131）

每层的 atk 门槛要跟玩家的成长匹配。**这是"攻击收益是跳跃的"的直接应用。**

### 3. 每层给出"临界点提示"

比如 F1 的 2 颗红宝石 = atk +20，从 10 → 30。
水母的临界点是 12/14/18/24/35，**30 落在 24 和 35 之间** ——
拿到两颗宝石后打水母从 7 回合降到 3 回合，正是"跳跃"。

## 本轮产物

一个 `monster_plan.py`：给出**每层该用哪只怪、玩家到该层该有多少 atk**，
并验证"打这只怪的回合数在合理范围（3~8 回合）"。
"""
import io
import math
import re
import sys

sys.path.insert(0, "tools/measure")
import monster_crit as M

# 玩家到各层时的 atk（实测轨迹，来自 check_difficulty）
PLAYER_ATK = {1: 10, 2: 30, 3: 60, 4: 90, 5: 130, 6: 180,
              7: 240, 8: 310, 9: 390, 10: 480}
PLAYER_DEF = {1: 10, 2: 15, 3: 25, 4: 40, 5: 60, 6: 85,
              7: 115, 8: 150, 9: 190, 10: 240}
PLAYER_HP = {1: 1000, 2: 1200, 3: 1400, 4: 1600, 5: 1800,
             6: 2000, 7: 2200, 8: 2400, 9: 2600, 10: 2800}


def grade(m, patk, pdef, php):
    """给这只怪对当前玩家的"适合度"打分。"""
    r = M.rounds(m, patk)
    d = M.damage(m, patk, pdef)
    if r >= 999:
        return "打不动", r, d
    ratio = d / max(1, php)
    if ratio < 0.05:
        return "太弱", r, d
    if ratio < 0.25:
        return "合适", r, d
    if ratio < 0.60:
        return "偏硬", r, d
    return "太硬", r, d


def main():
    print("=== 玩家到各层时的属性 vs 每只怪的适合度 ===")
    print("%-4s %-14s %s" % ("层", "玩家(atk/def/hp)", "各怪评价（回合数 / 掉血% ）"))
    for fl in range(1, 11):
        a, d, h = PLAYER_ATK[fl], PLAYER_DEF[fl], PLAYER_HP[fl]
        row = []
        for m in M.MONS:
            g, r, dmg = grade(m, a, d, h)
            if g in ("合适", "偏硬"):
                row.append("%s:%s(%d回/%.0f%%)" % (m["name"], g, r, 100.0 * dmg / h))
        print("F%-2d %3d/%3d/%-5d %s" % (fl, a, d, h, "  ".join(row) or "**没有合适的怪**"))

    print("\n=== 每层建议用的怪（回合数 3~8、掉血 5~25%）===")
    for fl in range(1, 11):
        a, d, h = PLAYER_ATK[fl], PLAYER_DEF[fl], PLAYER_HP[fl]
        best = []
        for m in M.MONS:
            r = M.rounds(m, a)
            if r >= 999:
                continue
            dmg = M.damage(m, a, d)
            ratio = dmg / max(1, h)
            if 3 <= r <= 8 and 0.05 <= ratio <= 0.25:
                best.append((ratio, m, r))
        best.sort()
        if best:
            desc = "、".join("%s(%d回/%.0f%%)" % (m["name"], r, 100 * rt)
                             for (rt, m, r) in best[:3])
            print("F%-2d  atk=%3d → %s" % (fl, a, desc))
        else:
            print("F%-2d  atk=%3d → **没有落在 3~8 回合的怪**" % (fl, a))


if __name__ == "__main__":
    main()

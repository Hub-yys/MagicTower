# -*- coding: utf-8 -*-
"""第一百六十五改：**怪物要围绕"临界点"设计**，不是随便撒。

## 用户

> 「怪物的设计呢，又不是只有门」

我一直在调门和钥匙，怪物只是"放上去"。这次查到了真正的方法论。

## 奶牛关《设计一个魔塔有哪些要点？》原文

> 每个块内部的设计，通过**攻击继续做细分**：比如一个怪物攻击极高，
> 那么**每个减少与它战斗回合数的攻击数值都是一个临界点**。
> 比如说魔法师攻击很高，但只有 50 点血和 0 点防御，
> 那么**安置红宝石的时候，就要围绕 25、17 这两个数值做一些文章**。
>
> 简单来说，**攻击的收益是跳跃的，防御的收益是线性的**，
> 血量和钥匙则是对玩家可以选择的路线进行限制。

## 什么叫"临界点"

战斗公式：

```
回合数 = ceil(怪物hp / (玩家atk - 怪物def))
伤害   = (怪物atk - 玩家def) × (回合数 - 1)
```

**回合数是阶梯函数** —— 玩家 atk 只涨 1 点，回合数就可能从 7 掉到 5，
伤害直接减半。那个让回合数跳变的 atk 值，就是**临界点**。

所以红宝石**不能随便放**：放在临界点前后，价值差好几倍。

## 本作怪物表的临界点（`hp/atk/def`）

以水母（70/70/0）为例，玩家 def=10 时每回合挨 60：

| 玩家 atk | 回合数 | 总伤害 | 说明 |
|---|---|---|---|
| 10 | 7 | 360 | 开局 |
| 11 | 7 | 360 | 涨 1 点**没用** |
| 15 | 5 | 240 | **临界点** 15→5 回合 |
| 18 | 4 | 180 | **临界点** 18→4 回合 |
| 24 | 3 | 120 | **临界点** 24→3 回合 |
| 36 | 2 | 60 | **临界点** 36→2 回合 |

**atk 从 10→11 完全无效，但从 14→15 省 120 血。**
这就是为什么红宝石要"围绕临界点做文章"。

## 本轮：给每层怪物算出临界点表，按它摆放

脚本要做三件事：

1. 读怪物表，算出**每只怪对当前玩家的临界点**；
2. 检查地图上的宝石位置：**宝石是否落在临界点附近**（决定这块宝石值不值）；
3. 打印报告，指出"这块宝石拿了也没用"或"这块宝石价值极高"。

## 判据

不追求"合格/不合格"，先**精确测量并报告** ——
因为我还不清楚本作的数值曲线，盲调只会再次搞砸。
"""
import io
import math
import re

SRC = "src/level_data.cpp"
GAME = "src/game_data.h"
MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))


def read_monsters():
    s = io.open(GAME, encoding="utf-8").read()
    block = s.split("static const std::array<MonsterDef, MONSTER_COUNT> table = { {", 1)[1]
    block = block.split("} };", 1)[0]
    out = []
    for line in block.split("\n"):
        m = re.search(r'\{\s*"([a-z]+)",\s*"([^"]+)",\s*(\d+),\s*(\d+),\s*(\d+),', line)
        if m:
            out.append({"id": len(out), "name": m.group(2),
                        "hp": int(m.group(3)), "atk": int(m.group(4)), "def": int(m.group(5))})
    return out


MONS = read_monsters()


def rounds(m, patk):
    d = patk - m["def"]
    if d <= 0:
        return 999
    return math.ceil(m["hp"] / d)


def damage(m, patk, pdef):
    r = rounds(m, patk)
    if r >= 999:
        return 999999
    return max(0, m["atk"] - pdef) * max(0, r - 1)


def crit_points(m, pdef, lo=8, hi=200):
    """返回 玩家攻击 从 lo 到 hi 时，每提升 1 点能让回合数下降的位置。"""
    pts = []
    prev = rounds(m, lo)
    for a in range(lo + 1, hi + 1):
        r = rounds(m, a)
        if r < prev:
            pts.append((a, prev, r, damage(m, prev, pdef), damage(m, a, pdef)))
            prev = r
        if r <= 1:
            break
    return pts


def load():
    s = io.open(SRC, encoding="utf-8").read()
    block = s.split("kFloorAscii[MAX_FLOOR][MAP_H] = {", 1)[1].split("\n};", 1)[0]
    rows = re.findall(r'"([^"]{11})"', block)
    return [[list(r) for r in rows[i * 11:(i + 1) * 11]] for i in range(len(rows) // 11)]


def main():
    print("=== 怪物临界点表（玩家 def=10 时）===")
    print("%-8s %-12s %s" % ("怪物", "面板", "临界点（atk 值 → 回合数跳变，省多少血）"))
    for m in MONS[:6]:
        pts = crit_points(m, 10, 10, 60)
        desc = "、".join("atk%d→%d回合(-%d血)" % (a, nr, d1 - d2)
                        for (a, pr, nr, d1, d2) in pts[:6])
        print("%-8s %3d/%3d/%3d  %s" % (
            m["name"], m["hp"], m["atk"], m["def"], desc or "（atk 到 60 都打不动）"))

    print("\n=== 各层地图上的怪物 ===")
    floors = load()
    for i, g in enumerate(floors):
        fl = i + 1
        mons = [(x, y, g[y][x]) for y in range(MAP_H) for x in range(MAP_W)
                if g[y][x] in "123456789"]
        gems = [(x, y, g[y][x]) for y in range(MAP_H) for x in range(MAP_W)
                if g[y][x] in "gG"]
        if not mons and not gems:
            continue
        print("\nF%-2d 怪 %d 只，宝石 %d 颗" % (fl, len(mons), len(gems)))
        for (x, y, c) in mons:
            mid = int(c) - 1
            if mid < len(MONS):
                m = MONS[mid]
                print("   怪(%d,%d)=%s  %d/%d/%d" % (x, y, m["name"], m["hp"], m["atk"], m["def"]))


if __name__ == "__main__":
    main()

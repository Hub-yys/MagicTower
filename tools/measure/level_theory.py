# -*- coding: utf-8 -*-
"""第一百零三改：按**经典魔塔的版块化方法论**重做关卡。

## 方法论（来自 cowlevel《设计一个魔塔有哪些要点？》）

原文要点：

> 最常见的魔塔应该都是**版块化设计**出来的，拿原版魔塔举例子，
> **每 10 层是一个块**，通过一个**在数值上卡死玩家**的 Boss 分隔开来，
> 这样你在设计每个版块的时候不需要考虑其他版块的问题。
>
> 在一个模块之内，继续进行划分，仍然是通过数值来限制，
> 原版里的**剑、盾可以看做是两个节点**：1-10 层拿到剑之前，玩家没法通过骷髅；
> 拿到盾之前打不过守卫。这样就把地图又划分成了好几块。
>
> 接下来就是每个块内部的设计，通过**攻击继续做细分**：比如一个怪物攻击极高，
> 那么每个减少与这个怪物的战斗回合数的攻击数值都是一个**临界点**。
> 比如魔法师攻击很高，但只有 50 点血和 0 点防御，那么安置红宝石的时候，
> 就要围绕 **25、17 这两个数值**做一些文章。
> 比如玩家想要**不与任何魔法师战斗就到达 25 攻**的话，就必须**额外消耗 2 把黄钥匙**。
> 如果玩家选择节约这两把钥匙，那么在下个块里可以得到更多的奖励。
>
> 简单的来说，**攻击的收益是跳跃的，防御的收益是线性的，
> 血量和钥匙则是对玩家可以选择的路线进行限制**。

## 这直接说明我上一轮错在哪

我做的是「**先画好看的布局，再往里塞东西**」——
骷髅、守卫、魔法师这些**数值门槛**完全没参与设计。
于是十层长得各不相同，但玩起来是"一路平推"：没有任何一步是被数值卡住的。

## 正确的设计顺序（本脚本按此实现）

1. **定版块**：10 层 = 1 个版块（本塔只有 10 层），块内再用 剑/盾 切成 3 段。
2. **定节点**：剑、盾是"数值闸门"。拿到前，某类怪打不过（伤害高到不划算）。
   闸门位置 = 地图上的关键格，必须能挡住**所有不经过它的路径**。
3. **定临界点**：攻击阈值决定"几回合打完"。把宝石放在
   **刚好跨过某个阈值**的位置，让"多走一步"有明确收益。
4. **钥匙做路线限制**：故意少给。省下的钥匙在下一段换更好的东西。

## 本脚本产出

一份**设计报告**（不是地图）：每段的闸门怪、临界攻击值、钥匙缺口。
地图按报告手工/程序生成，但**每条内容都被报告约束**。
"""
import io
import re

SRC = "src/level_data.cpp"
GD = "src/game_data.h"

# ---------------------------------------------------------------- 读怪物表
def read_monsters():
    s = io.open(GD, encoding="utf-8").read()
    block = s.split("static const std::array<MonsterDef, MONSTER_COUNT> table = { {", 1)[1]
    block = block.split("} };", 1)[0]
    out = []
    for line in block.split("\n"):
        m = re.search(r'\{\s*"([a-z]+)",\s*"([^"]+)",\s*(\d+),\s*(\d+),\s*(\d+),\s*(\d+),\s*(\d+)\s*\}', line)
        if m:
            out.append({
                "sprite": m.group(1), "name": m.group(2),
                "hp": int(m.group(3)), "atk": int(m.group(4)), "def": int(m.group(5)),
                "gold": int(m.group(6)), "exp": int(m.group(7)),
            })
    return out


def read_consts():
    """读玩家侧常量。"""
    s = io.open(GD, encoding="utf-8").read()
    out = {}
    for key in ("INIT_HP", "INIT_ATK", "INIT_DEF", "GEM_RED_ATK", "GEM_BLUE_DEF",
                "POTION_RED_HEAL", "POTION_BLUE_MAXHP"):
        m = re.search(r"constexpr int %s = (\d+)" % key, s)
        if m:
            out[key] = int(m.group(1))
    return out


mons = read_monsters()
consts = read_consts()
print("=== 怪物表 ===")
print("id 名字         HP    ATK   DEF   金币  经验")
for i, m in enumerate(mons):
    print("%-2d %-10s %5d %5d %5d %5d %5d" % (
        i, m["name"], m["hp"], m["atk"], m["def"], m["gold"], m["exp"]))

print("\n=== 玩家常量 ===")
for k, v in consts.items():
    print("  %-18s = %d" % (k, v))

# ---------------------------------------------------------------- 临界点分析
print("\n=== 攻击临界点（几回合打死） ===")
print("魔塔的核心：攻击每跨过一个阈值，某只怪少打一回合，少挨一次伤害。")
print("把宝石放在「刚好跨过阈值」的位置，玩家才感觉得到收益。\n")

for i, m in enumerate(mons):
    if m["def"] >= 10:
        continue     # 高防怪单独看
    # 假设玩家攻击从 10 起步，每次 +GEM_RED_ATK
    step = consts.get("GEM_RED_ATK", 10)
    base = consts.get("INIT_ATK", 10)
    rounds = []
    for k in range(0, 12):
        atk = base + k * step
        dmg = max(1, atk - m["def"])
        r = -(-m["hp"] // dmg)     # ceil
        rounds.append((atk, r))
    # 找"回合数下降"的临界攻击值
    crit = []
    for j in range(1, len(rounds)):
        if rounds[j][1] < rounds[j - 1][1]:
            crit.append(rounds[j][0])
    if crit:
        print("  %-10s HP=%d DEF=%d  回合数下降的临界攻击：%s" % (
            m["name"], m["hp"], m["def"], ", ".join(str(c) for c in crit[:6])))

print("\n=== 防御临界点（每回合少挨多少） ===")
print("防御是线性的：每 +%d 防御，每回合少挨 %d 点。\n" % (
    consts.get("GEM_BLUE_DEF", 5), consts.get("GEM_BLUE_DEF", 5)))
for i, m in enumerate(mons):
    if i == len(mons) - 1:
        continue
    need = m["atk"]
    print("  %-10s ATK=%d  防御到 %d 可完全免疫" % (m["name"], m["atk"], m["atk"]))

# ---------------------------------------------------------------- 当前地图统计
print("\n=== 当前地图的数值闸门检查 ===")
s = io.open(SRC, encoding="utf-8").read()
block = s.split("kFloorAscii[MAX_FLOOR][MAP_H] = {", 1)[1].split("\n};", 1)[0]
rows = re.findall(r'"([^"]{11})"', block)
floors = [rows[i * 11:(i + 1) * 11] for i in range(len(rows) // 11)]

print("层  剑 盾 红宝石 蓝宝石  黄门 黄钥匙  蓝门 蓝钥匙")
have_sword = False
have_shield = False
for i, g in enumerate(floors):
    flat = "".join(g)
    if "A" in flat:
        have_sword = True
    if "D" in flat:
        have_shield = True
    print("F%-2d %2d %2d %5d %6d %5d %6d %5d %6d" % (
        i + 1, flat.count("A"), flat.count("D"),
        flat.count("g"), flat.count("G"),
        flat.count("Y"), flat.count("y"),
        flat.count("B"), flat.count("b")))

print("\n=== 诊断 ===")
print("  剑（A）在第几层首次出现：%s" % ("有" if have_sword else "**全塔没有剑**"))
print("  盾（D）在第几层首次出现：%s" % ("有" if have_shield else "**全塔没有盾**"))
print()
print("按方法论，剑/盾应是**数值闸门**：")
print("  · 拿到剑之前，某类怪打不过（回合太多、掉血不划算）")
print("  · 拿到盾之前，某类怪打不过")
print("  · 闸门必须挡在**所有通往下一段的路径**上")
print()
print("当前十层的剑/盾数量如上表 —— 若某层同时有剑和盾，")
print("说明这个闸门形同虚设（玩家可以一次拿全，没有'先拿哪个'的抉择）。")

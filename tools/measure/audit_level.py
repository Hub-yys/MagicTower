# -*- coding: utf-8 -*-
"""关卡设计审计：直接从 `src/level_data.cpp` 的 ASCII 表算，不经过运行时。

## 为什么要脱离运行时

`get_tile_info()` 只读**当前楼层**，要读十层就得逐层传送 ——
而"传送"在真实游戏里要消耗钥匙/触发战斗，审计脚本不该碰游戏状态。

ASCII 表就是关卡的**唯一真源**（`level_data.cpp` 是生成产物，
但生成脚本 `_mt_level_sim/` 已经不在了）。直接解析它更稳。

## 量的指标（对照经典魔塔）

① **钥匙经济**：门 : 钥匙。经典 ≈ 1.3 : 1（缺 30%），玩家才需要选路。
② **内容密度**：决策点（门+怪+商店）vs 收获（药/宝石/金/钥匙）。
   收获远多于决策 = 无压力，"一路平推"。
③ **层间雷同度**：墙骨架有多少种不同。
④ **主题缺口**：商店/NPC/特殊地块数量。
"""
import io
import re
import sys

SRC = "src/level_data.cpp"

TILE = {
    '#': 'wall', '.': 'empty', '@': 'empty', '>': 'down', '<': 'up', 'E': 'exit',
    'Y': 'door_y', 'B': 'door_b', 'R': 'door_r',
    'y': 'key_y', 'b': 'key_b', 'r': 'key_r',
    'p': 'potion_r', 'P': 'potion_b', 'g': 'gem_r', 'G': 'gem_b', '$': 'gold',
    'A': 'sword', 'D': 'shield', 'N': 'npc', 'S': 'shop',
    '0': 'boss',
    '1': 'mon', '2': 'mon', '3': 'mon', '4': 'mon', '5': 'mon',
    '6': 'mon', '7': 'mon', '8': 'mon', '9': 'mon',
    'a': 'sentry', 'b_s': 'sentry', 'c': 'sentry', 'd': 'sentry', 'e': 'sentry',
    'f': 'sentry', 'h': 'sentry', 'i': 'sentry', 'j': 'sentry', 'k': 'sentry',
}

s = io.open(SRC, encoding="utf-8").read()

# 抓 10 层 × 11 行
floors = []
block = s.split("kFloorAscii[MAX_FLOOR][MAP_H] = {", 1)[1]
block = block.split("\n};", 1)[0]
for line in block.split("\n"):
    m = re.search(r'"([#\.@<>EYBRybrpPgG\$ADN S0-9abcdefhijk]{11})"', line)
    if m:
        floors.append(m.group(1))
# 每 11 行一层
n_floors = len(floors) // 11
layers = [floors[i * 11:(i + 1) * 11] for i in range(n_floors)]

print("解析到 %d 层 × %d 行" % (n_floors, 11 if layers else 0))

def count(layer):
    out = {}
    for row in layer:
        for ch in row:
            k = TILE.get(ch)
            if k == 'b':
                # 'b' 在 F9 是蓝钥匙、在别处是哨兵 —— 按位置区分不可靠，
                # 统一按**蓝钥匙**算（ASCII 表里哨兵用的是 a/c/d/e/f/h/i/j/k）。
                k = 'key_b'
            if k is None:
                continue
            out[k] = out.get(k, 0) + 1
    return out

print()
print("=== 每层地块统计 ===")
hdr = "层  空 墙 黄门 蓝门 红门 黄钥 蓝钥 红钥 怪 哨 店 NPC 药 宝 金"
print(hdr)
tot = {}
keys = ['empty','wall','door_y','door_b','door_r','key_y','key_b','key_r',
        'mon','sentry','shop','npc','potion_r','potion_b','gem_r','gem_b','gold']
for i, layer in enumerate(layers):
    c = count(layer)
    for k, v in c.items():
        tot[k] = tot.get(k, 0) + v
    print("F%-2d %2d %2d %4d %4d %4d %4d %4d %4d %2d %2d %2d %3d %2d %2d %2d" % (
        i + 1, c.get('empty',0), c.get('wall',0), c.get('door_y',0), c.get('door_b',0),
        c.get('door_r',0), c.get('key_y',0), c.get('key_b',0), c.get('key_r',0),
        c.get('mon',0)+c.get('boss',0), c.get('sentry',0), c.get('shop',0), c.get('npc',0),
        c.get('potion_r',0)+c.get('potion_b',0), c.get('gem_r',0)+c.get('gem_b',0),
        c.get('gold',0)))

print()
print("=== ① 钥匙经济（经典魔塔 ≈ 1.3 : 1，即缺 30%%）===")
for name, dk, kk in [("黄","door_y","key_y"), ("蓝","door_b","key_b"), ("红","door_r","key_r")]:
    d = tot.get(dk, 0); k = tot.get(kk, 0)
    ratio = (float(d) / k) if k else 0.0
    if d == 0 and k == 0:
        print("  %s：门 0 / 钥匙 0  —— **完全没有这类门**，缺一整层玩法" % name)
    elif ratio >= 1.15:
        print("  %s：门 %d / 钥匙 %d = %.2f : 1  ✓ 有取舍" % (name, d, k, ratio))
    else:
        print("  %s：门 %d / 钥匙 %d = %.2f : 1  ✗ 钥匙过剩，无取舍" % (name, d, k, ratio))

print()
print("=== ② 内容密度（收获 vs 决策）===")
for i, layer in enumerate(layers):
    c = count(layer)
    decisions = c.get('door_y',0)+c.get('door_b',0)+c.get('door_r',0) \
        + c.get('mon',0)+c.get('boss',0)+c.get('sentry',0)+c.get('shop',0)
    loot = c.get('potion_r',0)+c.get('potion_b',0)+c.get('gem_r',0)+c.get('gem_b',0) \
        + c.get('gold',0)+c.get('key_y',0)+c.get('key_b',0)+c.get('key_r',0)
    tag = "收获过密（无压力）" if loot > decisions * 2 else ("平衡" if loot >= decisions else "压力足")
    print("  F%-2d 决策 %2d / 收获 %2d  %s" % (i + 1, decisions, loot, tag))

print()
print("=== ③ 墙骨架雷同度 ===")
sigs = {}
for i, layer in enumerate(layers):
    sig = "".join("#" if ch == "#" else "." for row in layer for ch in row)
    sigs.setdefault(sig, []).append(i + 1)
print("  不同骨架 %d 种 / %d 层" % (len(sigs), len(layers)))
for sig, fs in sigs.items():
    if len(fs) > 1:
        print("    相同：%s" % ", ".join("F%d" % f for f in fs))

print()
print("=== ④ 主题机制缺口（对照经典魔塔）===")
print("  商店 %d 处、NPC %d 处" % (tot.get('shop', 0), tot.get('npc', 0)))
gaps = []
if tot.get('shop', 0) < 5:
    gaps.append("商店只有 %d 处（经典 60 层约 1 店/4 层）" % tot.get('shop', 0))
if tot.get('npc', 0) < 10:
    gaps.append("NPC 只有 %d 处（经典用于提示/剧情/给道具）" % tot.get('npc', 0))
if tot.get('door_b', 0) == 0:
    gaps.append("**蓝门 0 道** —— 蓝色钥匙在游戏里毫无用处")
if tot.get('door_r', 0) == 0:
    gaps.append("**红门 0 道** —— 红色钥匙在游戏里毫无用处")
for g in gaps:
    print("  ✗ %s" % g)

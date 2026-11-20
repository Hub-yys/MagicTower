# -*- coding: utf-8 -*-
"""第九十二改：满血时开宝箱不该浪费药水。

## 实测

```
开箱前：gold=0 keys=0/0/0 hp=1000
撞宝箱 -> type=chest ok=true
开箱后：gold=0 keys=0/0/0 hp=1000     ← 一点没变
```

`roll_chest_reward` 给的是红药水（低层 45% 概率），
而玩家满血 → `m_hp = std::min(m_max_hp, m_hp + 300)` **等于没加**。

## 这不是探针的问题

真实玩家也会遇到：满血开箱，白开。经典魔塔不会这样 ——
它的宝箱给的是**金币或钥匙**，不会有"满血浪费"的情况。

## 改法：满血时把药水换成等价物

```cpp
if (reward is POTION_RED && m_hp >= m_max_hp) -> 换成金币
if (reward is POTION_BLUE && 已满) -> 蓝药水加的是上限，不会浪费，保留
```

更彻底的做法是**开奖前先看玩家状态**，直接在 `roll_chest_reward` 里排除
"现在没用"的选项。这里用前者（开完再换），因为改一处就够，不用动概率表。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

old = u"""		const mt::TileMeta &rmeta = mt::tile_meta(reward_tile);
		for (int k = 0; k < reward_count; ++k) {"""
new = u"""		// ★ 第九十二改：**满血时别给红药水**（会被 min() 夹掉，等于白开）。
		//
		//   实测：满血 1000/1000 开箱 → 给红药水 → hp 还是 1000。
		//   真实玩家也会遇到，不是探针的问题。经典魔塔的宝箱不会这样浪费。
		//
		//   换成金币（永远有用）。蓝药水加的是**上限**，满血也不浪费，保留。
		if (reward_tile == mt::TILE_POTION_RED && m_hp >= m_max_hp) {
			reward_tile = mt::TILE_GOLD;
		}
		const mt::TileMeta &rmeta = mt::tile_meta(reward_tile);
		for (int k = 0; k < reward_count; ++k) {"""
assert old in s, "CHEST"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_NO_WASTE_OK")

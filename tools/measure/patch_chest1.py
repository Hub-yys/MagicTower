# -*- coding: utf-8 -*-
"""第八十六改：新增两种地块 —— **宝箱** 与 **暗墙**。

## 为什么是这两个（对照经典魔塔）

经典《魔塔》做"隐藏路线"靠三样东西：
  ① **宝箱** —— 藏在死路尽头，开出好东西。让"绕路"有正回报。
  ② **暗墙** —— 看起来是墙，撞一下就破，通向隐藏区域。
  ③ 飞行/破墙道具 —— 跳过必经怪。这个改动面太大，本轮不做。

而现存问题（`tools/measure/audit_level.py`）恰恰是：
- F7~F10 收获是决策的 2~4 倍 —— 东西给太多，但没有"值得绕"的；
- 死路尽头只有普通道具，绕一次就不再绕了。

## 数值与视觉（都用现成美术，零成本）

| 新地块 | 值 | sprite | 行为 |
|---|---|---|---|
| `TILE_CHEST` | 21 | `gem_up_green` | 踩上去 → 随机给一件好东西（按层数决定档次），变空地 |
| `TILE_FAKE_WALL` | 22 | `wall` | 撞上去（try_move）→ 破除，变空地，可以走过去 |

⚠️ `TILE_FAKE_WALL` 用 `wall.png` —— 视觉上和真墙**完全一样**，这正是"暗墙"的意义。
   代价：`walkable` 必须是 false（否则 BFS 会把它当路，暗墙就不暗了）。

## 为什么宝箱用"随机"而不是固定

固定的话玩家会背表。按层数给**档次区间**，具体哪件由 C++ 的确定性 RNG 决定 ——
同一层每次重开一样（可复现），不同层不同。

## 改动面

1. `game_data.h`：两个枚举 + tile_meta 两行（数组 21 → 23）
2. `level_data.cpp`：ASCII 表新增两个字符 `C`（宝箱）/ `W`（暗墙）
3. `magic_game.cpp`：`step_onto` 里加两个分支
4. `verify_map_playability.gd`：BFS 要把暗墙当"可破"
"""
import io

P = "src/game_data.h"
s = io.open(P, encoding="utf-8").read()

old_enum = u"""	TILE_SWORD = 18,
	TILE_SHIELD = 19,
	TILE_EXIT = 20,
};"""
new_enum = u"""	TILE_SWORD = 18,
	TILE_SHIELD = 19,
	TILE_EXIT = 20,
	// ★ 第八十六改：经典魔塔做「隐藏路线」的两个核心地块。
	//
	//   TILE_CHEST —— 宝箱。藏在死路尽头，开出按层数定档的好东西。
	//     存在的意义：让"绕路"有正回报。没有它，死路尽头摆普通道具，
	//     玩家绕一次发现"就这"，之后再也不绕了。
	//
	//   TILE_FAKE_WALL —— 暗墙。视觉上和真墙**完全一样**（同一个 sprite），
	//     撞一下破除。经典魔塔最有辨识度的设计：地图上有看不见的门。
	TILE_CHEST = 21,
	TILE_FAKE_WALL = 22,
};"""
assert old_enum in s, "ENUM"
s = s.replace(old_enum, new_enum, 1)

old_meta = u"""			{ "exit", "出口", true },              // 20
	} };
	if (type < 0 || type >= 21) {
		return meta[TILE_WALL];
	}
	return meta[type];"""
new_meta = u"""			{ "exit", "出口", true },              // 20
			// 宝箱：踩上去即开（不可穿过「未开的箱」—— 开了才是空地）
			{ "gem_up_green", "宝箱", false },     // 21
			// 暗墙：sprite 必须与真墙相同，否则"暗"就没意义了
			{ "wall", "暗墙", false },             // 22
	} };
	if (type < 0 || type >= 23) {
		return meta[TILE_WALL];
	}
	return meta[type];"""
assert old_meta in s, "META"
s = s.replace(old_meta, new_meta, 1)

s = s.replace(u"static const std::array<TileMeta, 21> meta = { {",
              u"static const std::array<TileMeta, 23> meta = { {", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("STEP1_GAMEDATA_OK")

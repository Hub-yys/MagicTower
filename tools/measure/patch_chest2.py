# -*- coding: utf-8 -*-
"""第八十七改：宝箱与暗墙的**行为**。

## 宝箱（`TILE_CHEST`）

踩上去（`try_move`）→ 按层数给东西 → 原地变空地。

给什么（按层数分档，确定性 RNG）：

| 层 | 可能内容 |
|---|---|
| F1~F3 | 红药水 / 黄钥匙 / 金币 |
| F4~F6 | 蓝药水 / 黄钥匙×2 / 蓝钥匙 / 大盾 |
| F7~F9 | 蓝药水 / 蓝钥匙 / 红钥匙 / 宝石 |
| F10 | 红钥匙 / 蓝药水×2 / 宝石 |

设计意图：**死路尽头的宝箱必须值得绕**。低层给即时补给（能救急），
高层给稀有钥匙（能开新路）—— 这两类都是"绕了不亏"的东西。

## 暗墙（`TILE_FAKE_WALL`）

`try_move` 撞上去 → 破除（变空地）→ **这一格仍然不能进**（本回合只是撞开）。
下一回合就能走过去。

为什么撞开当回合不进去：真墙撞了会停，暗墙撞开也应该停一下 ——
否则玩家会"穿墙而过"，看不出发生了什么。破除时有日志提示。

## 与经典魔塔的差异

经典魔塔的暗墙需要"用镐/剑砍"，这里简化成"撞一下"。
理由：现有交互只有「走」和「interact」，加一个新键位收益不抵成本。
撞开也不消耗资源 —— 暗墙的价值在"发现"，不在"代价"。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 宝箱内容判定
anchor = u"""// ★ 第八十改：书页移动/旋转/收走时，页上的道具要跟着走（或退回背包）。"""
helper = u"""// ★ 第八十七改：宝箱开出的东西按层数分档。
//
// 设计意图：死路尽头的宝箱必须**值得绕**。
//   · 低层给即时补给（能救急）；
//   · 高层给稀有钥匙（能开新路）。
// 这两类都是"绕了不亏"的，而中间层给"可选增幅"（药水/盾）。
//
// 用 `m_shop_rng` 而不是 rand()：同一个存档读两次开出的东西必须一样，
// 否则玩家可以靠反复读档刷宝箱。
void MagicGame::roll_chest_reward(int floor_no, int &out_tile, int &out_count) {
	// 先进性一次 RNG（保证不同层/不同宝箱的序列不同）
	uint32_t x = m_shop_rng;
	x ^= x << 13;
	x ^= x >> 17;
	x ^= x << 5;
	m_shop_rng = x;
	const int roll = static_cast<int>(x % 100u);

	out_count = 1;
	if (floor_no <= 3) {
		// 低层：救急补给
		if (roll < 45) {
			out_tile = mt::TILE_POTION_RED;
		} else if (roll < 75) {
			out_tile = mt::TILE_KEY_YELLOW;
		} else {
			out_tile = mt::TILE_GOLD;
			out_count = 2;
		}
	} else if (floor_no <= 6) {
		// 中层：可选增幅
		if (roll < 35) {
			out_tile = mt::TILE_POTION_BLUE;
		} else if (roll < 60) {
			out_tile = mt::TILE_KEY_YELLOW;
			out_count = 2;
		} else if (roll < 80) {
			out_tile = mt::TILE_KEY_BLUE;
		} else {
			out_tile = mt::TILE_SHIELD;
		}
	} else if (floor_no <= 9) {
		// 高层：稀有钥匙 / 宝石
		if (roll < 30) {
			out_tile = mt::TILE_KEY_BLUE;
		} else if (roll < 55) {
			out_tile = mt::TILE_KEY_RED;
		} else if (roll < 80) {
			out_tile = mt::TILE_GEM_RED;
		} else {
			out_tile = mt::TILE_POTION_BLUE;
		}
	} else {
		// 终层：全是硬通货
		if (roll < 40) {
			out_tile = mt::TILE_KEY_RED;
		} else if (roll < 75) {
			out_tile = mt::TILE_POTION_BLUE;
			out_count = 2;
		} else {
			out_tile = mt::TILE_GEM_BLUE;
		}
	}
}


// ★ 第八十改：书页移动/旋转/收走时，页上的道具要跟着走（或退回背包）。"""
assert anchor in s, "ANCHOR"
s = s.replace(anchor, helper, 1)

# ---------------------------------------------------------------- step_onto 分支
old_step = u"""	// 怪物：**走路不会自动开战**，玩家会被挡住。"""
new_step = u"""	// ★ 第八十七改：**宝箱** —— 踩上去即开，原地变空地。
	//
	//   设计上"未开的宝箱"不可穿过（player 停在外面），开完才是空地。
	//   这样玩家能看见"这里有东西还没拿"，而不是走过去才发现。
	if (cell.type == mt::TILE_CHEST) {
		int reward_tile = mt::TILE_POTION_RED;
		int reward_count = 1;
		roll_chest_reward(m_floor, reward_tile, reward_count);
		mt::Cell &slot = cell_at(tx, ty);
		slot.type = reward_tile;
		slot.monster_id = -1;
		// 立刻按"踩到道具"的常规路径结算 —— 不复制那份逻辑。
		Dictionary r = step_onto(tx, ty);
		push_log(zh("打开宝箱：") + zh(mt::tile_meta(reward_tile).name));
		if (reward_count > 1) {
			// 数量 >1 时再补一次（`step_onto` 每次只结算一份）
			for (int k = 1; k < reward_count; ++k) {
				step_onto(tx, ty);
			}
		}
		r["stats"] = stats_dict();
		r["chest"] = true;
		return r;
	}

	// ★ 第八十七改：**暗墙** —— 撞一下破除，本回合不进入。
	//
	//   视觉上与真墙完全一样（同一张 sprite），这是"暗墙"的全部意义。
	//   撞开当回合停在原地：否则玩家会"穿墙而过"，看不出发生了什么。
	if (cell.type == mt::TILE_FAKE_WALL) {
		mt::Cell &slot = cell_at(tx, ty);
		slot.type = mt::TILE_EMPTY;
		push_log(zh("这堵墙竟然是空的 —— 暗门！"));
		Dictionary d = make_result("secret_wall", true);
		d["x"] = tx;
		d["y"] = ty;
		d["stats"] = stats_dict();
		return d;
	}

	// 怪物：**走路不会自动开战**，玩家会被挡住。"""
assert old_step in s, "STEP"
s = s.replace(old_step, new_step, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("STEP2_BEHAVIOR_OK")

# -*- coding: utf-8 -*-
"""第九十改：宝箱**直接结算奖励**，不再二次调用 `step_onto`。

## 实测

```
撞宝箱 -> type=bag_moved ok=true chest=true
开箱后：gold=0 keys=0/0/0 hp=1000
宝箱格现在 type=0（地板）
宝箱给东西了吗：false
```

宝箱开了、格子清了，**但一件东西都没给**。

## 根因

我原来的写法是：把格子改成 `TILE_GOLD`，然后 `return step_onto(tx, ty)`。
但 `step_onto` 的开头大概是"把玩家移到 (tx,ty)，然后结算那个格子的内容" ——
而宝箱分支是在 `try_move` 里**已经判定过玩家要停在这里**之后调用的。
二次 `step_onto` 时玩家坐标已经变了/或那个函数认为"已经处理过"，于是空转。

更麻烦的是 `reward_count > 1` 时我要连调多次 —— 每次都靠副作用，非常脆。

## 改法：直接在宝箱分支里结算

C++ 已有现成的加资源函数（`bag_add` / `m_gold +=` / `m_key_* +=` / `m_hp`），
按 `reward_tile` 逐个处理，**不经过 `step_onto`**。

这样：
- 一次调用，确定；
- 不会因为 `step_onto` 的内部状态而空转；
- 数量 >1 用循环加，一目了然。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

old = u"""	if (cell.type == mt::TILE_CHEST) {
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
	}"""

new = u"""	if (cell.type == mt::TILE_CHEST) {
		// ★ 第九十改：**直接结算**，不再二次调用 `step_onto`。
		//
		//   原来把格子改成 TILE_GOLD 再 `return step_onto(tx, ty)` ——
		//   实测宝箱开了、格子清了，但一件东西都没给（`step_onto` 空转）。
		//   连调多次加数量更脆。这里按 reward_tile 逐类直接加。
		int reward_tile = mt::TILE_POTION_RED;
		int reward_count = 1;
		roll_chest_reward(m_floor, reward_tile, reward_count);
		const mt::TileMeta &rmeta = mt::tile_meta(reward_tile);
		for (int k = 0; k < reward_count; ++k) {
			switch (reward_tile) {
				case mt::TILE_POTION_RED:
					m_hp = std::min(m_max_hp, m_hp + mt::POTION_RED_HEAL);
					break;
				case mt::TILE_POTION_BLUE:
					m_max_hp += mt::POTION_BLUE_MAXHP;
					m_hp += mt::POTION_BLUE_MAXHP;
					break;
				case mt::TILE_KEY_YELLOW:
					m_key_yellow += 1;
					break;
				case mt::TILE_KEY_BLUE:
					m_key_blue += 1;
					break;
				case mt::TILE_KEY_RED:
					m_key_red += 1;
					break;
				case mt::TILE_GEM_RED:
					m_gem_atk_gain += mt::GEM_RED_ATK;
					m_atk += mt::GEM_RED_ATK;
					break;
				case mt::TILE_GEM_BLUE:
					m_gem_def_gain += mt::GEM_BLUE_DEF;
					m_def += mt::GEM_BLUE_DEF;
					break;
				case mt::TILE_GOLD:
					m_gold += mt::gold_for_floor(m_floor);
					break;
				case mt::TILE_SHIELD:
					m_def += 4;
					break;
				default:
					break;
			}
		}
		// 宝箱格变空地（可以走过去）
		mt::Cell &slot = cell_at(tx, ty);
		slot.type = mt::TILE_EMPTY;
		slot.monster_id = -1;
		push_log(zh("打开宝箱：获得 ") + zh(rmeta.name)
			+ (reward_count > 1 ? (zh(" ×") + num(reward_count)) : String()));
		Dictionary r = make_result("chest", true);
		r["chest"] = true;
		r["reward"] = reward_tile;
		r["reward_name"] = zh(rmeta.name);
		r["reward_count"] = reward_count;
		r["x"] = tx;
		r["y"] = ty;
		r["stats"] = stats_dict();
		return r;
	}"""
assert old in s, "CHEST"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_CHEST_DIRECT_OK")

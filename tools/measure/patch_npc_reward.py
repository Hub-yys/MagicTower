# -*- coding: utf-8 -*-
"""第一百四十三改：**NPC 从"念台词"改成"给东西"**。

## 用户

「你老是设计一个毫无意义的 NPC 干嘛」

## 现状

```cpp
inline const char *npc_line(int floor) {
    static const char *lines[mt::MAX_FLOOR] = { "欢迎来到沉没的古塔…", ... };
    return lines[floor - 1];
}
```

撞上去只 `push_log()` 一句固定台词，**没有任何机制收益**。
玩家绕路去撞它毫无意义 —— 用户说得对。

## 经典魔塔的 NPC 都是**有功能的**

- 送道具（"这把镐子给你"）
- 开商店
- 给提示换奖励
- 加属性 / 修装备

没有一个是"纯念台词"。

## 改法：一次性奖励，给完消失

| 层 | 给什么 | 为什么 |
|---|---|---|
| F1 | 黄钥匙 ×2 | 教程：钥匙是最稀缺资源 |
| F2 | 红药水（回满） | 第一次血量危机时的救命稻草 |
| F4 | 蓝钥匙 ×1 | 对应 F5 起的蓝门 |
| F5 | 金币 | 补贴商店 |
| F7 | 红宝石（+atk） | 中期攻击瓶颈 |
| F8 | 蓝宝石（+def） | 后期生存瓶颈 |

**给完 `cell.type = TILE_EMPTY`**，不再重复。台词改成"说明给了什么"。

## 与"一次性"配套

- `npc_line()` 保留（作为台词），但改成"描述这次给了什么"；
- 新增 `npc_reward(floor, out_kind, out_amount)` 决定给什么；
- 撞 NPC 时先结算奖励，再播台词。

⚠️ 奖励必须走**已有的资源通道**（`m_key_yellow += 1` / `m_gold += n` /
   `m_atk += n`），不新造机制，否则会和存档/探针打架。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

# 1) 加 npc_reward 辅助函数
anchor = u"""inline const char *npc_line(int floor) {"""
helper = u"""// ★ 第一百四十三改：NPC 的**奖励**（不只是台词）。
//
//   用户：「你老是设计一个毫无意义的 NPC 干嘛」—— 说得对，
//   原来撞上去只 push_log 一句固定台词，没有任何机制收益。
//
//   经典魔塔的 NPC 都是**有功能的**（送道具 / 开商店 / 换奖励 / 加属性）。
//   这里改成**一次性奖励**：撞一次给资源，然后 `cell.type = TILE_EMPTY`。
//
//   kind: 0=黄钥匙 1=蓝钥匙 2=金币 3=红宝石(+atk) 4=蓝宝石(+def) 5=回满血
inline void npc_reward(int floor, int &out_kind, int &out_amount) {
	out_amount = 1;
	switch (floor) {
		case 1:
			out_kind = 0;      // 黄钥匙 ×2（教程：钥匙最稀缺）
			out_amount = 2;
			break;
		case 2:
			out_kind = 5;      // 回满血（第一次血量危机）
			break;
		case 4:
			out_kind = 1;      // 蓝钥匙 ×1（对应 F5 起的蓝门）
			break;
		case 5:
			out_kind = 2;      // 金币（补贴商店）
			out_amount = 120;
			break;
		case 7:
			out_kind = 3;      // 红宝石 +10 atk（中期攻击瓶颈）
			break;
		case 8:
			out_kind = 4;      // 蓝宝石 +5 def（后期生存瓶颈）
			break;
		default:
			out_kind = 2;      // 其余层给金币
			out_amount = 60;
			break;
	}
}


inline const char *npc_line(int floor) {"""
assert anchor in s, "ANCHOR"
s = s.replace(anchor, helper, 1)

# 2) 改 interact() 的 NPC 分支
old_interact = u"""	if (cell.type == mt::TILE_NPC) {
		const char *line = npc_line(m_floor);
		push_log(zh(line));
		Dictionary d = make_result("npc", true);
		d["text"] = zh(line);
		return d;
	}"""
new_interact = u"""	if (cell.type == mt::TILE_NPC) {
		// ★ 第一百四十三改：**先结算奖励，再播台词**，然后 NPC 消失。
		int kind = 0;
		int amount = 1;
		npc_reward(m_floor, kind, amount);
		String gain_txt;
		switch (kind) {
			case 0:
				m_key_yellow += amount;
				gain_txt = zh("黄钥匙 ×") + num(amount);
				break;
			case 1:
				m_key_blue += amount;
				gain_txt = zh("蓝钥匙 ×") + num(amount);
				break;
			case 2:
				m_gold += amount;
				gain_txt = zh("金币 ×") + num(amount);
				break;
			case 3:
				m_gem_atk_gain += mt::GEM_RED_ATK * amount;
				m_atk += mt::GEM_RED_ATK * amount;
				gain_txt = zh("攻击 +") + num(mt::GEM_RED_ATK * amount);
				break;
			case 4:
				m_gem_def_gain += mt::GEM_BLUE_DEF * amount;
				m_def += mt::GEM_BLUE_DEF * amount;
				gain_txt = zh("防御 +") + num(mt::GEM_BLUE_DEF * amount);
				break;
			case 5:
			default:
				m_hp = m_max_hp;
				gain_txt = zh("生命回满");
				break;
		}
		// 给完消失（一次性）
		mt::Cell &slot = cell_at(tx, ty);
		slot.type = mt::TILE_EMPTY;
		const char *line = npc_line(m_floor);
		push_log(zh(line));
		push_log(zh("获得了 ") + gain_txt);
		Dictionary d = make_result("npc", true);
		d["text"] = zh(line);
		d["reward"] = gain_txt;
		d["stats"] = stats_dict();
		return d;
	}"""
assert old_interact in s, "INTERACT"
s = s.replace(old_interact, new_interact, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_NPC_REWARD_OK")

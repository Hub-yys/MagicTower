// ============================================================================
//  MagicTower —— 逻辑层实现
//
//  设计要点：
//   * 全部规则判定集中在本文件，GDScript 侧一律通过返回的 ActionResult
//     得知"发生了什么"，不得重算任何数值。
//   * 楼层格子是可变副本：开门、拾取会就地清成空地，reset 时从
//     level_data 的静态表整体恢复，保证每次重开一局完全一致。
//   * 不用 C++ 异常（godot-cpp 可能以 -fno-exceptions 编译），错误一律
//     用返回值 / ok 字段表达。
// ============================================================================
#include "magic_game.h"

#include <godot_cpp/classes/dir_access.hpp>
#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/json.hpp>
#include <godot_cpp/core/class_db.hpp>

using namespace godot;

namespace {

// 单条日志最多保留的条数（契约 §3：最多 50 条）
constexpr int MAX_LOG_ENTRIES = 50;

// UTF-8 常量 -> String
inline String zh(const char *s) {
	return String::utf8(s);
}

// int -> String
inline String num(int v) {
	return String::num_int64(v);
}

// 门的钥匙英文名（契约 §8 的 door 字段）
inline const char *door_key_name(int type) {
	switch (type) {
		case mt::TILE_DOOR_YELLOW:
			return "yellow";
		case mt::TILE_DOOR_BLUE:
			return "blue";
		case mt::TILE_DOOR_RED:
			return "red";
		default:
			return "none";
	}
}

// 门的钥匙中文名
inline const char *door_key_name_zh(int type) {
	switch (type) {
		case mt::TILE_DOOR_YELLOW:
			return "黄钥匙";
		case mt::TILE_DOOR_BLUE:
			return "蓝钥匙";
		case mt::TILE_DOOR_RED:
			return "红钥匙";
		default:
			return "钥匙";
	}
}

// 地块在图鉴里的一句话说明（纯风味文字，不含任何数值）
inline const char *tile_codex_desc(int type) {
	switch (type) {
		case mt::TILE_EMPTY:
			return "可以走过去的空地";
		case mt::TILE_WALL:
			return "挡住去路的岩壁";
		case mt::TILE_STAIRS_UP:
			return "走上去进入上一层";
		case mt::TILE_STAIRS_DOWN:
			return "走上去进入下一层";
		case mt::TILE_DOOR_YELLOW:
			return "要用黄钥匙才能打开";
		case mt::TILE_DOOR_BLUE:
			return "要用蓝钥匙才能打开";
		case mt::TILE_DOOR_RED:
			return "要用红钥匙才能打开";
		case mt::TILE_KEY_YELLOW:
			return "捡起来，用来开黄门";
		case mt::TILE_KEY_BLUE:
			return "捡起来，用来开蓝门";
		case mt::TILE_KEY_RED:
			return "捡起来，用来开红门";
		case mt::TILE_POTION_RED:
			return "地上的红药水，捡起来进背包";
		case mt::TILE_POTION_BLUE:
			return "地上的蓝药水，捡起来进背包";
		case mt::TILE_GEM_RED:
			return "地上的红宝石，捡起来进背包";
		case mt::TILE_GEM_BLUE:
			return "地上的蓝宝石，捡起来进背包";
		case mt::TILE_GOLD:
			return "捡起来加金币";
		case mt::TILE_NPC:
			return "和它对话也许有收获";
		case mt::TILE_SHOP:
			return "在这里用金币买东西";
		case mt::TILE_SWORD:
			return "地上的大剑，捡起来进背包";
		case mt::TILE_SHIELD:
			return "地上的大盾，捡起来进背包";
		case mt::TILE_DAGGER:
			return "地上的淬毒短匕，捡起来进背包，可摆上书页";
		case mt::TILE_SPEAR:
			return "地上的骨刺长矛，捡起来进背包，可摆上书页";
		case mt::TILE_ELIXIR:
			return "地上的深海灵药，捡起来进背包，可摆上书页";
		case mt::TILE_BOMB:
			return "地上的深海炸弹，捡起来进背包，可摆上书页";
		case mt::TILE_REVIVE:
			return "地上的潮汐之心，捡起来进背包，可摆上书页";
		case mt::TILE_SCROLL_TP:
			return "地上的回城卷轴，捡起来进背包，可摆上书页";
		case mt::TILE_ORB_ATK:
			return "地上的攻击宝珠，捡起来进背包，可摆上书页";
		case mt::TILE_ORB_DEF:
			return "地上的防御宝珠，捡起来进背包，可摆上书页";
		case mt::TILE_EXIT:
			return "走出魔塔的出口";
		case mt::TILE_CHEST:
			return "走上去就打开，里面有好东西";
		case mt::TILE_FAKE_WALL:
			return "看起来和墙一模一样，撞一下就碎";
		default:
			return "";
	}
}

// NPC 台词：按**章**给一句，纯风味文字，不含规则
// ★ 第一百四十三改：NPC 的**奖励**（不只是台词）。
//
//   用户：「你老是设计一个毫无意义的 NPC 干嘛」—— 说得对，
//   原来撞上去只 push_log 一句固定台词，没有任何机制收益。
//
//   经典魔塔的 NPC 都是**有功能的**（送道具 / 开商店 / 换奖励 / 加属性）。
//   这里改成**一次性奖励**：撞一次给资源，然后 `cell.type = TILE_EMPTY`。
//
//   ★ 第六十六轮：地图上已经**没有村民**（用户要求删掉），这两段代码留着
//   只是因为 interact()/try_move() 仍然认 TILE_NPC —— 万一以后加回来。
//   改成按章节取，不再依赖「10 层」的硬编码表。
//
//   kind: 0=黄钥匙 1=蓝钥匙 2=金币 3=红宝石(+atk) 4=蓝宝石(+def) 5=回满血
inline void npc_reward(int floor, int &out_kind, int &out_amount) {
	out_amount = 1;
	switch (mt::chapter_of_level(floor)) {
		case 1:
			out_kind = 0; // 黄钥匙 ×2（教程：钥匙最稀缺）
			out_amount = 2;
			break;
		case 2:
			out_kind = 5; // 回满血
			break;
		case 3:
			out_kind = 1; // 蓝钥匙 ×1
			break;
		case 4:
			out_kind = 3; // 红宝石
			break;
		case 5:
			out_kind = 4; // 蓝宝石
			break;
		default:
			out_kind = 2; // 金币
			out_amount = 60 + floor * 4;
			break;
	}
}

inline const char *npc_line(int floor) {
	switch (mt::chapter_of_level(floor)) {
		case 1:
			return "欢迎来到沉没的古塔，小鱼娘。往上浮，就能回到海面。";
		case 2:
			return "珊瑚回廊里的门后都有好东西，别忘了留一把钥匙。";
		case 3:
			return "沉船墓场里的东西打不动就先绕开，攒够属性再来。";
		case 4:
			return "深渊裂谷的守关者是一对双子，两只都倒下才上得去。";
		case 5:
			return "鲸骨王庭的王座前没有杂兵，只有越来越贵的账。";
		default:
			return "海皇王座就在前面。击败最后的鮟鱇，你就能浮出水面。";
	}
}

} // namespace

// ============================================================================
//  绑定
// ============================================================================
void MagicGame::_bind_methods() {
	ClassDB::bind_method(D_METHOD("reset"), &MagicGame::reset);
	ClassDB::bind_method(D_METHOD("reset_to_floor", "floor"), &MagicGame::reset_to_floor);

	ClassDB::bind_method(D_METHOD("get_map_width"), &MagicGame::get_map_width);
	ClassDB::bind_method(D_METHOD("get_map_height"), &MagicGame::get_map_height);
	ClassDB::bind_method(D_METHOD("get_tile_size"), &MagicGame::get_tile_size);
	ClassDB::bind_method(D_METHOD("get_max_floor"), &MagicGame::get_max_floor);
	ClassDB::bind_method(D_METHOD("get_chapter"), &MagicGame::get_chapter);
	ClassDB::bind_method(D_METHOD("get_index_in_chapter"), &MagicGame::get_index_in_chapter);
	ClassDB::bind_method(D_METHOD("get_level_label"), &MagicGame::get_level_label);
	ClassDB::bind_method(D_METHOD("get_level_label_of", "level"), &MagicGame::get_level_label_of);
	ClassDB::bind_method(D_METHOD("get_chapter_name"), &MagicGame::get_chapter_name);
	ClassDB::bind_method(D_METHOD("get_chapter_name_of", "level"), &MagicGame::get_chapter_name_of);
	ClassDB::bind_method(D_METHOD("get_level_info"), &MagicGame::get_level_info);
	ClassDB::bind_method(D_METHOD("get_mechanism_info"), &MagicGame::get_mechanism_info);

	ClassDB::bind_method(D_METHOD("get_floor"), &MagicGame::get_floor);
	ClassDB::bind_method(D_METHOD("get_player_pos"), &MagicGame::get_player_pos);
	ClassDB::bind_method(D_METHOD("get_player_facing"), &MagicGame::get_player_facing);
	ClassDB::bind_method(D_METHOD("face_to", "dx", "dy"), &MagicGame::face_to);
	ClassDB::bind_method(D_METHOD("get_stats"), &MagicGame::get_stats);
	ClassDB::bind_method(D_METHOD("get_tile_info", "x", "y"), &MagicGame::get_tile_info);
	ClassDB::bind_method(D_METHOD("get_monster_info", "x", "y"), &MagicGame::get_monster_info);
	ClassDB::bind_method(D_METHOD("get_shop_info"), &MagicGame::get_shop_info);
	ClassDB::bind_method(D_METHOD("get_log"), &MagicGame::get_log);
	ClassDB::bind_method(D_METHOD("is_game_over"), &MagicGame::is_game_over);
	ClassDB::bind_method(D_METHOD("is_victory"), &MagicGame::is_victory);

	ClassDB::bind_method(D_METHOD("try_move", "dx", "dy"), &MagicGame::try_move);
	ClassDB::bind_method(D_METHOD("interact"), &MagicGame::interact);
	ClassDB::bind_method(D_METHOD("buy_shop_item", "index"), &MagicGame::buy_shop_item);
	ClassDB::bind_method(D_METHOD("refresh_shop"), &MagicGame::refresh_shop);
	ClassDB::bind_method(D_METHOD("use_selected_item", "index"), &MagicGame::use_selected_item);

	// 背包
	ClassDB::bind_method(D_METHOD("get_bag_info"), &MagicGame::get_bag_info);
	ClassDB::bind_method(D_METHOD("use_item", "index"), &MagicGame::use_item);
	ClassDB::bind_method(D_METHOD("drop_item", "index"), &MagicGame::drop_item);
	ClassDB::bind_method(D_METHOD("use_all_items"), &MagicGame::use_all_items);

	// 书页（契约 docs/BOOK_SPEC.md）
	ClassDB::bind_method(D_METHOD("get_book_info"), &MagicGame::get_book_info);
	ClassDB::bind_method(D_METHOD("place_book_item", "item_id", "x", "y"), &MagicGame::place_book_item);
	ClassDB::bind_method(D_METHOD("place_book_item_rot", "item_id", "x", "y", "rot"), &MagicGame::place_book_item_rot);
	ClassDB::bind_method(D_METHOD("move_book_item", "index", "x", "y"), &MagicGame::move_book_item);
	ClassDB::bind_method(D_METHOD("move_book_item_rot", "index", "x", "y", "rot"), &MagicGame::move_book_item_rot);
	ClassDB::bind_method(D_METHOD("remove_book_item", "index"), &MagicGame::remove_book_item);
	ClassDB::bind_method(D_METHOD("use_book_tool", "index"), &MagicGame::use_book_tool);
	ClassDB::bind_method(D_METHOD("upgrade_book_item", "material_index", "book_index", "bag_index"),
		&MagicGame::upgrade_book_item);
	ClassDB::bind_method(D_METHOD("merge_book_item", "bag_index_a", "book_index_b", "bag_index_c"),
		&MagicGame::merge_book_item);
	ClassDB::bind_method(D_METHOD("get_craft_info", "book_index", "bag_index"), &MagicGame::get_craft_info);
	ClassDB::bind_method(D_METHOD("craft_alt_recipe", "recipe_id", "book_index", "bag_index"),
			&MagicGame::craft_alt_recipe);
	ClassDB::bind_method(D_METHOD("get_codex_info"), &MagicGame::get_codex_info);

	// 书页本身（第六十轮：俄罗斯方块式书页）
	ClassDB::bind_method(D_METHOD("place_book_page", "shape", "rot", "x", "y"), &MagicGame::place_book_page);
	ClassDB::bind_method(D_METHOD("move_book_page", "index", "x", "y"), &MagicGame::move_book_page);
	ClassDB::bind_method(D_METHOD("rotate_book_page", "index"), &MagicGame::rotate_book_page);
	ClassDB::bind_method(D_METHOD("remove_book_page", "index"), &MagicGame::remove_book_page);

	// 逐回合战斗
	ClassDB::bind_method(D_METHOD("begin_combat"), &MagicGame::begin_combat);
	ClassDB::bind_method(D_METHOD("combat_strike"), &MagicGame::combat_strike);
	ClassDB::bind_method(D_METHOD("end_combat"), &MagicGame::end_combat);
	// 实时战斗（第一百七十二改）。⚠️ 新方法必须在这里注册，
	// 否则 GDScript 侧 `game.has_method("combat_tick")` 返回 false，
	// 调用静默失败、战斗永远不推进（本轮踩过这个坑）。
	ClassDB::bind_method(D_METHOD("combat_tick", "delta"), &MagicGame::combat_tick);
	ClassDB::bind_method(D_METHOD("hit_chance", "attacker_is_player"), &MagicGame::hit_chance);
	ClassDB::bind_method(D_METHOD("combat_stats"), &MagicGame::combat_stats);
	ClassDB::bind_method(D_METHOD("is_in_combat"), &MagicGame::is_in_combat);
	ClassDB::bind_method(D_METHOD("get_combat_state"), &MagicGame::get_combat_state);

	// 怪物 AI
	ClassDB::bind_method(D_METHOD("set_monster_ai_enabled", "enabled"), &MagicGame::set_monster_ai_enabled);
	ClassDB::bind_method(D_METHOD("is_monster_ai_enabled"), &MagicGame::is_monster_ai_enabled);
	ClassDB::bind_method(D_METHOD("monster_turn"), &MagicGame::monster_turn);

	// 2.0 即时动作战斗桥接
	ClassDB::bind_method(D_METHOD("rt_take_damage", "raw_dmg", "source_name"), &MagicGame::rt_take_damage);
	ClassDB::bind_method(D_METHOD("rt_heal", "amount", "max_hp_bonus"), &MagicGame::rt_heal, DEFVAL(0));
	ClassDB::bind_method(D_METHOD("rt_kill_monster", "monster_id", "cell_x", "cell_y"), &MagicGame::rt_kill_monster);
	ClassDB::bind_method(D_METHOD("rt_interact_cell", "cell_x", "cell_y"), &MagicGame::rt_interact_cell);
	ClassDB::bind_method(D_METHOD("rt_get_monster_def", "monster_id"), &MagicGame::rt_get_monster_def);
	ClassDB::bind_method(D_METHOD("rt_grant_item", "item_id", "grade"), &MagicGame::rt_grant_item, DEFVAL(1));
	ClassDB::bind_method(D_METHOD("rt_altar_bargain", "mode"), &MagicGame::rt_altar_bargain, DEFVAL(0));
	ClassDB::bind_method(D_METHOD("get_fate_progress"), &MagicGame::get_fate_progress);
	ClassDB::bind_method(D_METHOD("fate_mark_used", "floor_no", "door_id"), &MagicGame::fate_mark_used);
	ClassDB::bind_method(D_METHOD("fate_add_progress", "clue_delta", "contract_delta", "clue_chapter"), &MagicGame::fate_add_progress, DEFVAL(0));
	ClassDB::bind_method(D_METHOD("get_ending_info"), &MagicGame::get_ending_info);
	ClassDB::bind_method(D_METHOD("get_chapter_story", "chapter"), &MagicGame::get_chapter_story);
	ClassDB::bind_method(D_METHOD("get_memory_fragments"), &MagicGame::get_memory_fragments);

	ClassDB::bind_method(D_METHOD("save_game", "path"), &MagicGame::save_game);
	ClassDB::bind_method(D_METHOD("load_game", "path"), &MagicGame::load_game);
	ClassDB::bind_method(D_METHOD("has_save", "path"), &MagicGame::has_save);

	ClassDB::bind_method(D_METHOD("get_version"), &MagicGame::get_version);
}

// ============================================================================
//  构造 / 析构
// ============================================================================
MagicGame::MagicGame() {
	mt::init_level_data();
	reset();
}

MagicGame::~MagicGame() = default;

// ============================================================================
//  生命周期
// ============================================================================
void MagicGame::restore_all_floors() {
	for (int f = 1; f <= mt::MAX_FLOOR; ++f) {
		const mt::FloorData &fd = mt::floor_data(f);
		for (int y = 0; y < mt::MAP_H; ++y) {
			for (int x = 0; x < mt::MAP_W; ++x) {
				m_grid[f - 1][y][x] = fd.cells[y][x];
			}
		}
	}
}

void MagicGame::place_on_floor_entry(int floor, bool from_below) {
	const mt::FloorData &fd = mt::floor_data(floor);

	// 落点规则（经典魔塔手感）：落点必须靠近玩家「来的那个楼梯」，
	// 否则上楼再下楼会横穿整张地图，像是传送 bug。
	//   from_below=true  从下层上来 -> 落在该层的「下楼」格('>')
	//   from_below=false 从上层下来 -> 落在该层的「上楼」格('<')
	//
	// 第 1 层没有 '>'，只有 '@' 出生点和 '<' 上楼梯。
	// 玩家是从 2 层的 '>' 下来的，说明他是从 1 层 '<' 上去的，
	// 所以应当回到 1 层的 '<'，而不是出生点（地图另一头的左下角）。
	int sx = -1;
	int sy = -1;

	if (!from_below && fd.up_x >= 0) {
		sx = fd.up_x; // 从上层下来 -> 上楼格
		sy = fd.up_y;
	} else if (from_below && fd.start_x >= 0) {
		sx = fd.start_x; // 从下层上来 -> 下楼格
		sy = fd.start_y;
	} else if (fd.up_x >= 0) {
		sx = fd.up_x; // 兜底：上楼格
		sy = fd.up_y;
	} else if (fd.spawn_x >= 0) {
		sx = fd.spawn_x; // 最后兜底：出生点
		sy = fd.spawn_y;
	}

	if (sx < 0 || sy < 0 || !in_bounds(sx, sy)) {
		// 极端兜底：找第一个可站立且不是墙的格子
		sx = 1;
		sy = 1;
		for (int y = 0; y < mt::MAP_H && sx < 0; ++y) {
			for (int x = 0; x < mt::MAP_W; ++x) {
				const uint8_t t = m_grid[floor - 1][y][x].type;
				if (t != mt::TILE_WALL) {
					sx = x;
					sy = y;
					break;
				}
			}
		}
	}
	m_px = sx;
	m_py = sy;

	// 注意：绝不能把落点格改成空地！
	// 落点通常是楼梯格，必须保留，否则玩家上楼后就再也下不去了。
	// 只有真正的怪物会在这里被清掉（防御性处理，避免落点被卡住）。
	if (m_grid[floor - 1][m_py][m_px].type == mt::TILE_MONSTER) {
		m_grid[floor - 1][m_py][m_px].type = mt::TILE_EMPTY;
		m_grid[floor - 1][m_py][m_px].monster_id = -1;
	}

	// 朝向回到默认的"朝下"
	m_fx = 0;
	m_fy = 1;
}

void MagicGame::reset() {
	m_floor = 1;
	m_hp = mt::INIT_HP;
	m_max_hp = mt::INIT_MAX_HP;
	m_atk = mt::INIT_ATK;
	m_def = mt::INIT_DEF;
	// ★ 第六十一轮：宝石贡献必须跟着清零。它是「基准」的一部分，
	//   漏了它下一次开局宝石的加成会从 0 起算、属性却还带着旧值。
	m_gem_atk_gain = 0;
	m_gem_def_gain = 0;
	m_potion_maxhp_gain = 0;
	m_gold = mt::INIT_GOLD;
	m_exp = mt::INIT_EXP;
	m_level = mt::INIT_LEVEL;
	m_cost_bonus = 0;
	m_fate_clues = 0;
	m_abyss_contract = 0;
	m_purify_sigil = false;
	m_clue_mask = 0;
	for (int f = 0; f < mt::MAX_FLOOR; ++f) {
		m_fate_used[f] = 0;
	}
	m_key_yellow = mt::INIT_KEY_YELLOW;
	m_key_blue = mt::INIT_KEY_BLUE;
	m_key_red = mt::INIT_KEY_RED;

	m_victory = false;
	m_shop_open = false;

	// 背包复位：新开局的背包是空的，被动标志与无敌回合一并清掉
	for (int i = 0; i < mt::BAG_CAP; ++i) {
		m_bag[i].id = mt::ITEM_NONE;
		m_bag[i].count = 0;
		m_bag[i].grade = 0;
	}
	m_bag_used = 0;
	m_revive_armed = false;
	m_invincible_turns = 0;
	m_kills = 0;
	for (int f = 0; f < mt::MAX_FLOOR; ++f) {
		m_floor_flags[f] = 0;
	}

	// 书页复位：新开局的页面上**没有摆任何道具**，但区域里已经铺好了
	// 开局自带的 2 张书页（第六十轮，用户 m02555「开局给 2 张」+
	// 「开局就已经摆在书页区域中间」）。
	// 玩家要靠捡东西/买东西才会有可摆的物件。
	for (int i = 0; i < mt::BOOK_CELLS; ++i) {
		m_book[i].id = mt::BOOK_NONE;
		m_book[i].x = 0;
		m_book[i].y = 0;
		m_book[i].cooldown_left = 0;
		m_book[i].durability_left = 0;
		m_book[i].grade = 0;
		m_book[i].rot = 0;
	}
	m_book_used = 0;
	book_seed_starting_pages();

	// 商店货架复位：种子回到初值，然后重抽。
	// 种子固定 -> 每次新开局的第一个商店完全一样（可复现、方便测试），
	// 刷新时种子被推进，于是每次刷新结果不同。
	m_shop_rng = 0x9E3779B9u;
	roll_shop_offers();

	// 逐回合战斗状态复位
	m_in_combat = false;
	m_cb_monster_id = -1;
	m_cb_x = 0;
	m_cb_y = 0;
	m_cb_hp = 0;
	m_cb_rounds = 0;
	m_cb_dealt = 0;
	m_cb_taken = 0;
	m_cb_dead = false;
	m_cb_buff_mask = 0;

	m_log.clear();
	clear_action_logs();

	restore_all_floors();
	// 开局：落在第 1 层的出生点 '@'（地图左下角），这是玩家第一次进塔的位置。
	// 注意不要清空该格——'@' 在 ASCII 里已经是空地，清空反而可能抹掉楼梯。
	{
		const mt::FloorData &fd = mt::floor_data(1);
		if (fd.spawn_x >= 0 && fd.spawn_y >= 0) {
			m_px = fd.spawn_x;
			m_py = fd.spawn_y;
		} else {
			place_on_floor_entry(1, true);
		}
		m_fx = 0;
		m_fy = 1;
	}

	push_log(zh("潜入了沉没的古塔，第 1 层。"));
}

void MagicGame::reset_to_floor(int floor) {
	reset();
	if (floor < 1) {
		floor = 1;
	}
	if (floor > mt::MAX_FLOOR) {
		floor = mt::MAX_FLOOR;
	}
	m_floor = floor;
	place_on_floor_entry(m_floor, true);
	push_log(zh("（调试）直接进入了第 ") + num(m_floor) + zh(" 层。"));
}

// ============================================================================
//  静态信息
// ============================================================================
int MagicGame::get_map_width() const {
	return mt::MAP_W;
}

int MagicGame::get_map_height() const {
	return mt::MAP_H;
}

int MagicGame::get_tile_size() const {
	return mt::TILE_SIZE;
}

int MagicGame::get_max_floor() const {
	return mt::MAX_FLOOR;
}

int MagicGame::get_chapter() const {
	return mt::chapter_of_level(m_floor);
}

int MagicGame::get_index_in_chapter() const {
	return mt::index_in_chapter(m_floor);
}

String MagicGame::get_level_label() const {
	return get_level_label_of(m_floor);
}

String MagicGame::get_level_label_of(int level) const {
	return String::num_int64(mt::chapter_of_level(level)) + "-" +
			String::num_int64(mt::index_in_chapter(level));
}

String MagicGame::get_chapter_name() const {
	return get_chapter_name_of(m_floor);
}

String MagicGame::get_chapter_name_of(int level) const {
	const int no = mt::chapter_of_level(level);
	const auto &ch = mt::chapter_table();
	return zh(ch[static_cast<std::size_t>(no - 1)].name);
}

// ---------------------------------------------------------------------------
//  BOSS 门禁
// ---------------------------------------------------------------------------
int MagicGame::level_bosses_alive(int level) const {
	if (level < 1 || level > mt::MAX_FLOOR) {
		return 0;
	}
	int alive = 0;
	for (int y = 0; y < mt::MAP_H; ++y) {
		for (int x = 0; x < mt::MAP_W; ++x) {
			const mt::Cell &c = m_grid[level - 1][y][x];
			if (c.type == mt::TILE_MONSTER && mt::monster_is_boss(c.monster_id)) {
				alive += 1;
			}
		}
	}
	return alive;
}

bool MagicGame::level_bosses_cleared(int level) const {
	return level_bosses_alive(level) <= 0;
}

String MagicGame::level_boss_name(int level) const {
	if (level >= 1 && level <= mt::MAX_FLOOR) {
		for (int y = 0; y < mt::MAP_H; ++y) {
			for (int x = 0; x < mt::MAP_W; ++x) {
				const mt::Cell &c = m_grid[level - 1][y][x];
				if (c.type == mt::TILE_MONSTER && mt::monster_is_boss(c.monster_id)) {
					return String::utf8(
							mt::monster_table()[static_cast<std::size_t>(c.monster_id)].name);
				}
			}
		}
	}
	return String::utf8("BOSS");
}

Dictionary MagicGame::get_level_info() const {
	Dictionary d;
	d["level"] = m_floor;
	d["chapter"] = mt::chapter_of_level(m_floor);
	d["index"] = mt::index_in_chapter(m_floor);
	d["label"] = get_level_label();
	const mt::FloorData &fd = mt::floor_data(m_floor);
	Array bosses;
	for (int i = 0; i < 2; ++i) {
		const int id = fd.boss_id[i];
		if (id < 0 || !mt::monster_id_valid(id)) {
			continue;
		}
		const mt::MonsterDef &m = mt::monster_table()[static_cast<std::size_t>(id)];
		// 这一只是否还活着：扫本关格子（与门禁同一套判据，不另记账）
		bool alive = false;
		for (int y = 0; y < mt::MAP_H && !alive; ++y) {
			for (int x = 0; x < mt::MAP_W; ++x) {
				const mt::Cell &c = m_grid[m_floor - 1][y][x];
				if (c.type == mt::TILE_MONSTER && c.monster_id == id) {
					alive = true;
					break;
				}
			}
		}
		Dictionary e;
		e["id"] = id;
		e["name"] = String::utf8(m.name);
		e["sprite"] = String::utf8(m.sprite);
		e["kind"] = m.boss_kind;
		e["alive"] = alive;
		bosses.push_back(e);
	}
	d["bosses"] = bosses;
	d["has_boss"] = !bosses.is_empty();
	d["cleared"] = level_bosses_cleared(m_floor);
	return d;
}

Dictionary MagicGame::get_mechanism_info() const {
	Dictionary d;
	const int ch = mt::chapter_of_level(m_floor);
	const uint8_t flags = m_floor_flags[m_floor - 1];
	const bool coral_a = (flags & 1u) != 0;
	const bool coral_b = (flags & 2u) != 0;
	const bool tide_high = (flags & 4u) != 0;
	d["chapter"] = ch;
	d["coral_a"] = coral_a;
	d["coral_b"] = coral_b;
	d["tide_high"] = tide_high;
	d["tide_mode"] = (ch == 4) ? (tide_high ? zh("涨潮") : zh("退潮")) : String();
	bool has_bone_iron = false;
	bool has_bone_fury = false;
	bool has_bone_revive = false;
	Array active_bones;
	for (int y = 0; y < mt::MAP_H; ++y) {
		for (int x = 0; x < mt::MAP_W; ++x) {
			const int t = static_cast<int>(m_grid[m_floor - 1][y][x].type);
			if (t != mt::TILE_BONE_IRON && t != mt::TILE_BONE_FURY && t != mt::TILE_BONE_REVIVE) {
				continue;
			}
			if (t == mt::TILE_BONE_IRON) {
				has_bone_iron = true;
			} else if (t == mt::TILE_BONE_FURY) {
				has_bone_fury = true;
			} else {
				has_bone_revive = true;
			}
			Dictionary b;
			b["x"] = x;
			b["y"] = y;
			b["kind"] = static_cast<int>(t);
			active_bones.push_back(b);
		}
	}
	d["bone_iron"] = has_bone_iron;
	d["bone_fury"] = has_bone_fury;
	d["bone_revive"] = has_bone_revive;
	d["active_bones"] = active_bones;
	return d;
}

Dictionary MagicGame::get_chapter_story(int chapter) const {
	static const char *titles[6] = {
		"潮汐浅层 · 苏醒与试炼", "珊瑚回廊 · 失落的誓约", "沉船墓场 · 陆地的来客",
		"深渊裂谷 · 双生守卫的悲歌", "鲸骨王庭 · 汐铃的身世", "海皇王座 · 终焉抉择"
	};
	static const char *mentors[6] = {"沧翁", "珊瑚工匠", "幽灵船长", "裂谷双子", "海皇残影", "深渊鮟鱇·堕落海皇"};
	static const char *texts[6] = {
		"老海龟沧翁在浅窟醒来：「汐铃，你终于醒了。海面已经百年不见阳光。带上这本《潮汐手札》，沿着旧航路向上走吧。第一份残破日志被人锁在黄色门后。」",
		"海族工匠的密信写着：「黑潮并非天灾，珊瑚只是被某种意志唤醒的守卫。」回廊里的珊瑚机关与门纹路相同，学会绕行、开启中央捷径。",
		"人类船长的日记：「陆地曾派舰队强夺潮核。」腐木甲板下埋着亡灵水手的执念，也藏着通往船长室的暗门与未沉没的真相。",
		"裂谷热泉喷涌，两位守卫一冷一烈、永世对峙。石刻揭示：海皇为封住黑潮、免陆海同归于尽，自愿令圣塔沉入海渊。",
		"鲸骨圣殿中，汐铃发现围裙上的小鲸鱼徽记——那是海皇亲手所绣。你并非普通侍女，而是海皇以最后纯净灵力保留的「潮核容器」。",
		"被黑潮吞噬的海皇仍在王座压制灾厄。集齐记忆与净化圣印，或携深渊契约走向不同终局：浮出海面、新王登基、潮汐新生，或黑潮低语。"
	};
	Dictionary d;
	int idx = std::max(1, std::min(6, chapter)) - 1;
	d["chapter"] = idx + 1;
	d["title"] = zh(titles[idx]);
	d["speaker"] = zh(mentors[idx]);
	d["text"] = zh(texts[idx]);
	return d;
}

Dictionary MagicGame::get_memory_fragments() const {
	static const char *names[6] = {
		"残破航海日志 · 无光之海", "海族工匠密信 · 珊瑚之约", "人类船长日记 · 陆地来客",
		"裂谷石刻 · 自愿沉塔", "鲸骨王庭遗言 · 潮核容器", "潮核回响 · 终焉抉择"
	};
	static const char *texts[6] = {
		"潮汐浅层残页：海面已百年不见阳光，旧航路图上有一扇黄色门。",
		"珊瑚密信：这些珊瑚不是天灾——它们是被某种意志唤醒的守卫。",
		"船长日记：陆地舰队曾想强夺潮核，从此深海不再迎接来客。",
		"裂谷石刻：海皇为封住黑潮、护住陆海，自愿令圣塔沉入海渊。",
		"王庭遗言：汐铃，你围裙上的小鲸鱼，是海皇亲手为你绣下的护身符。",
		"潮核回响：被黑潮吞噬的海皇仍在王座深处压制灾厄，等待最后抉择。",
	};
	Array entries;
	int unlocked_count = 0;
	for (int i = 0; i < 6; ++i) {
		const bool old_fallback = m_clue_mask == 0 && m_fate_clues > 0;
		const bool is_unlocked = old_fallback ? (i < m_fate_clues) : ((m_clue_mask & (1u << i)) != 0);
		if (is_unlocked) {
			++unlocked_count;
		}
		Dictionary e;
		e["index"] = i + 1;
		e["title"] = zh(names[i]);
		e["unlocked"] = is_unlocked;
		e["text"] = is_unlocked ? zh(texts[i]) : zh("尚未寻回的记忆残片。推开黄色线索门，让潮汐手札记起这段真相。");
		entries.push_back(e);
	}
	Dictionary d;
	d["clues"] = m_fate_clues;
	d["unlocked"] = unlocked_count;
	d["clue_mask"] = static_cast<int>(m_clue_mask);
	d["purify_sigil"] = m_purify_sigil;
	d["abyss_contract"] = m_abyss_contract;
	d["entries"] = entries;
	return d;
}

// ============================================================================
//  状态查询
// ============================================================================
int MagicGame::get_floor() const {
	return m_floor;
}

Vector2i MagicGame::get_player_pos() const {
	return Vector2i(m_px, m_py);
}

Vector2i MagicGame::get_player_facing() const {
	return Vector2i(m_fx, m_fy);
}

Dictionary MagicGame::face_to(int dx, int dy) {
	// 只允许四向单步：斜向与「原地不动」都不接受。
	if (dx < -1 || dx > 1 || dy < -1 || dy > 1) {
		return make_result("none", false);
	}
	if (dx != 0 && dy != 0) {
		return make_result("none", false);
	}
	if (dx == 0 && dy == 0) {
		return make_result("none", false);
	}
	// ⚠️ 这里**只改朝向**，不碰 m_px/m_py，也不调用 try_move ——
	// `try_move` 是「走一步」，会真的移动玩家、触发拾取/开门/换层。
	// 鼠标点远处的格只想转身，不想走。
	m_fx = dx;
	m_fy = dy;
	Dictionary d = make_result("faced", true);
	d["fx"] = m_fx;
	d["fy"] = m_fy;
	// 顺便把"面前那格是不是怪"报给表现层，便于它做连击提示。
	return d;
}

// ---------------------------------------------------------------------------
//  打碎暗墙（裂缝墙）
// ---------------------------------------------------------------------------
//  把一块 TILE_FAKE_WALL 变成空地，并记一条日志。
//  调用点只有一个：begin_combat() —— 也就是玩家**主动攻击**的时候。
//  故意不消耗回合、不掉血：打墙不是战斗。
// ---------------------------------------------------------------------------
void MagicGame::destroy_fake_wall(int x, int y) {
	if (!in_bounds(x, y)) return;
	mt::Cell &slot = cell_at(x, y);
	if (slot.type != mt::TILE_FAKE_WALL) return;
	slot.type = mt::TILE_EMPTY;
	slot.monster_id = -1;
	push_log(zh("裂缝崩开了 —— 后面有条路！"));
}

// ============================================================================
//  实时战斗（第一百七十二改）
//
//  用户要求：「攻击速度 = 1 秒内的攻击频率」「玩家、敌人都加上精准/闪避」，
//  并把战斗改成真实时。
//
//  模型：双方各自持有一个倒计时，interval = 1 / speed（秒/刀）。
//        表现层每帧调 combat_tick(delta)，谁的倒计时先到 0 谁出手。
//        出手时按比例法判定命中：
//            hit = acc_att / (acc_att + eva_def)，夹到 [5%, 95%]
//
//  ⚠️ 为什么每帧最多推进 8 刀：掉帧时 delta 可能很大（比如载入卡 0.5 秒），
//     不加上限就会一瞬间结算几十刀，玩家看到血条直接跳空。夹住上限后，
//     慢机器上战斗会"变慢"，但永远不会变成瞬杀。
// ============================================================================

namespace {
constexpr int RT_MAX_SWINGS_PER_TICK = 8;
constexpr double RT_MIN_HIT = 0.05;
constexpr double RT_MAX_HIT = 0.95;
} // namespace

uint32_t MagicGame::combat_rand() {
	// 与 roll_shop_offers() 同款 xorshift，保证同存档可复现
	uint32_t x = m_combat_rng;
	x ^= x << 13;
	x ^= x >> 17;
	x ^= x << 5;
	m_combat_rng = x;
	return x;
}

double MagicGame::hit_chance(bool attacker_is_player) const {
	if (!mt::monster_id_valid(m_cb_monster_id)) {
		return RT_MAX_HIT;
	}
	const mt::MonsterDef &m = mt::monster_table()[m_cb_monster_id];
	if (attacker_is_player) {
		return hit_chance_static(m_accuracy, m.evasion);
	}
	return hit_chance_static(m.accuracy, m_evasion);
}

Array MagicGame::combat_tick(double delta) {
	Array events;
	if (!m_in_combat || m_cb_dead) {
		return events;
	}
	if (delta <= 0.0) {
		return events;
	}
	// 单帧 delta 上限：防止卡顿后一次性结算过多
	if (delta > 2.0) delta = 2.0;

	m_rt_elapsed += delta;
	m_rt_player_cd -= delta;
	m_rt_enemy_cd -= delta;

	const mt::MonsterDef &m = mt::monster_table()[m_cb_monster_id];
	const uint8_t buffs = m_cb_buff_mask;
	const int eff_monster_def = buffed_monster_def(m_cb_monster_id, buffs);
	// 复苏碑：战斗内每秒回复 2.5% 最大生命（只在受伤后起效）。
	if ((buffs & 4u) != 0 && m_cb_hp > 0 && m_cb_hp < m.hp) {
		m_cb_hp = std::min(m.hp, m_cb_hp + std::max(1, static_cast<int>(m.hp * 0.025 * delta)));
	}

	// 出手间隔（秒/刀）。speed_x10 = 10 表示每秒 1 刀。
	const double p_speed = static_cast<double>(m_speed_x10) / 10.0;
	const double e_speed = buffed_monster_speed(m_cb_monster_id, buffs);
	const double p_interval = (p_speed > 0.05) ? (1.0 / p_speed) : 20.0;
	const double e_interval = (e_speed > 0.05) ? (1.0 / e_speed) : 20.0;

	int guard = 0;
	while (guard < RT_MAX_SWINGS_PER_TICK) {
		++guard;
		const bool p_ready = (m_rt_player_cd <= 0.0);
		const bool e_ready = (m_rt_enemy_cd <= 0.0);
		if (!p_ready && !e_ready) break;

		// 谁先到谁出手（同时到 -> 玩家先手，这是回合制时代的既有约定）
		if (p_ready) {
			m_rt_player_cd += p_interval;
			m_rt_player_swings += 1;

			const double hit = hit_chance(true);
			const double roll = static_cast<double>(combat_rand()) / 4294967296.0;
			Dictionary ev;
			if (roll < hit) {
				int dmg = atk_total() - eff_monster_def;
				if (dmg < 1) dmg = 1;                  // 命中了至少掉 1 血
				m_cb_hp -= dmg;
				m_cb_dealt += dmg;
				ev["kind"] = "player_hit";
				ev["dmg"] = dmg;
			} else {
				m_rt_misses += 1;
				ev["kind"] = "player_miss";
				ev["dmg"] = 0;
			}
			ev["monster_hp"] = m_cb_hp;
			events.append(ev);

			if (m_cb_hp <= 0) {
				m_cb_dead = true;
				Dictionary k;
				k["kind"] = "kill";
				events.append(k);
				break;
			}
			continue;
		}

		// 敌人出手
		m_rt_enemy_cd += e_interval;
		m_rt_enemy_swings += 1;
		const double hit = hit_chance(false);
		const double roll = static_cast<double>(combat_rand()) / 4294967296.0;
		Dictionary ev;
		if (roll < hit) {
			int dmg = m.atk - def_total();
			if (dmg < 0) dmg = 0;
			m_hp -= dmg;
			m_cb_taken += dmg;
			ev["kind"] = "enemy_hit";
			ev["dmg"] = dmg;
		} else {
			ev["kind"] = "enemy_miss";
			ev["dmg"] = 0;
		}
		ev["hp"] = m_hp;
		events.append(ev);

		if (m_hp <= 0) {
			Dictionary k;
			k["kind"] = "player_died";
			events.append(k);
			break;
		}
	}
	return events;
}

Dictionary MagicGame::combat_stats() const {
	Dictionary d;
	d["elapsed"] = m_rt_elapsed;
	d["player_swings"] = m_rt_player_swings;
	d["enemy_swings"] = m_rt_enemy_swings;
	d["misses"] = m_rt_misses;
	d["player_hit_chance"] = hit_chance(true);
	d["enemy_hit_chance"] = hit_chance(false);
	d["player_speed"] = static_cast<double>(m_speed_x10) / 10.0;
	d["monster_hp"] = m_cb_hp;
	return d;
}

Dictionary MagicGame::stats_dict() const {
	Dictionary d;
	d["hp"] = m_hp;
	d["max_hp"] = m_max_hp;
	d["atk"] = atk_total();
	d["def"] = def_total();
	// 实时战斗三属性（第一百七十二改）
	d["speed"] = static_cast<double>(m_speed_x10) / 10.0;
	d["speed_x10"] = m_speed_x10;
	d["accuracy"] = m_accuracy;
	d["evasion"] = m_evasion;
	d["gold"] = m_gold;
	d["exp"] = m_exp;
	d["level"] = m_level;
	d["exp_next"] = mt::exp_next_for(m_level);
	d["key_yellow"] = m_key_yellow;
	d["key_blue"] = m_key_blue;
	d["key_red"] = m_key_red;
	d["floor"] = m_floor;
	// ★ 第六十六轮：表现层要显示「章-关」，但**不许自己写章节区间表** ——
	//   章节边界只在 game_data.h 的 chapter_table() 里。这里顺手带上，
	//   UI 与存档面板拿现成的就不会各自推一份。
	d["chapter"] = mt::chapter_of_level(m_floor);
	d["index_in_chapter"] = mt::index_in_chapter(m_floor);
	d["level_label"] = get_level_label();
	d["cost_used"] = book_weapon_cost_used();
	d["cost_cap"] = weapon_cost_cap();
	d["cost_bonus"] = m_cost_bonus;
	d["weapon_class"] = book_locked_weapon_class();
	d["weapon_class_name"] = zh(mt::weapon_class_name(book_locked_weapon_class()));
	return d;
}

Dictionary MagicGame::get_stats() const {
	return stats_dict();
}

bool MagicGame::in_bounds(int x, int y) const {
	return x >= 0 && x < mt::MAP_W && y >= 0 && y < mt::MAP_H;
}

mt::Cell &MagicGame::cell_at(int x, int y) {
	return m_grid[m_floor - 1][y][x];
}

const mt::Cell &MagicGame::cell_at(int x, int y) const {
	return m_grid[m_floor - 1][y][x];
}

bool MagicGame::is_walkable(const mt::Cell &cell) const {
	// "可行走"只回答地形问题，不含战斗 / 开门结算（契约 §5）
	switch (cell.type) {
		case mt::TILE_EMPTY:
		case mt::TILE_STAIRS_UP:
		case mt::TILE_STAIRS_DOWN:
		case mt::TILE_KEY_YELLOW:
		case mt::TILE_KEY_BLUE:
		case mt::TILE_KEY_RED:
		case mt::TILE_POTION_RED:
		case mt::TILE_POTION_BLUE:
		case mt::TILE_GEM_RED:
		case mt::TILE_GEM_BLUE:
		case mt::TILE_GOLD:
		case mt::TILE_SWORD:
		case mt::TILE_SHIELD:
		case mt::TILE_DAGGER:
		case mt::TILE_SPEAR:
		case mt::TILE_ELIXIR:
		case mt::TILE_BOMB:
		case mt::TILE_REVIVE:
		case mt::TILE_SCROLL_TP:
		case mt::TILE_ORB_ATK:
		case mt::TILE_ORB_DEF:
		case mt::TILE_EXIT:
		// ★ 第九十七改：宝箱**可以踩上去**（踩上去就开）。
		//
		//   ⚠️ 这里和 `game_data.h` 的 `tile_meta[].walkable` 是**两个真源**，
		//   新增地块必须**两处都改** —— 而 `get_tile_info()` 用的是**这一处**
		//   （`d["walkable"] = is_walkable(cell)`）。
		//   本轮的故障就是：`tile_meta` 改了 true，这里没改，运行时仍然是 false，
		//   于是 `autoplay` 的 BFS 把宝箱当墙，在 F6 直接"无路径"。
		//
		//   暗墙 `TILE_FAKE_WALL` **故意不加** —— 它就是墙，只是撞得开。
		case mt::TILE_CHEST:
			return true;
		// ---- 六章机关：常驻可踩的开关/骨碑；动态门与潮汐路见下 ----
		case mt::TILE_CORAL_SWITCH_A:
		case mt::TILE_CORAL_SWITCH_B:
		case mt::TILE_TIDE_SWITCH:
		case mt::TILE_BONE_IRON:
		case mt::TILE_BONE_FURY:
		case mt::TILE_BONE_REVIVE:
			return true;
		case mt::TILE_CORAL_DOOR_A:
			return (m_floor_flags[m_floor - 1] & 1u) != 0;
		case mt::TILE_CORAL_DOOR_B:
			return (m_floor_flags[m_floor - 1] & 2u) != 0;
		case mt::TILE_TIDE_ROCK:
			return (m_floor_flags[m_floor - 1] & 4u) == 0;
		case mt::TILE_TIDE_CURRENT:
			return (m_floor_flags[m_floor - 1] & 4u) != 0;
		default:
			return false;
	}
}

Dictionary MagicGame::get_tile_info(int x, int y) const {
	Dictionary d;
	// 越界：按墙处理（契约 §5）
	if (!in_bounds(x, y)) {
		d["type"] = static_cast<int>(mt::TILE_WALL);
		d["walkable"] = false;
		d["sprite"] = zh("wall");
		d["monster_id"] = -1;
		d["name"] = zh("墙");
		return d;
	}

	const mt::Cell &cell = cell_at(x, y);
	const mt::TileMeta &meta = mt::tile_meta(cell.type);

	d["type"] = static_cast<int>(cell.type);
	d["walkable"] = is_walkable(cell);
	d["monster_id"] = -1;
	d["sprite"] = zh(meta.sprite);
	d["name"] = zh(meta.name);
	// 机关格的即时状态：表现层据此画开/合、潮位和骨碑光环，寻路只读 walkable。
	switch (cell.type) {
		case mt::TILE_CORAL_SWITCH_A:
			d["mechanism"] = "coral";
			d["channel"] = "a";
			d["active"] = (m_floor_flags[m_floor - 1] & 1u) != 0;
			break;
		case mt::TILE_CORAL_SWITCH_B:
			d["mechanism"] = "coral";
			d["channel"] = "b";
			d["active"] = (m_floor_flags[m_floor - 1] & 2u) != 0;
			break;
		case mt::TILE_CORAL_DOOR_A:
		case mt::TILE_CORAL_DOOR_B:
			d["mechanism"] = "coral";
			d["channel"] = (cell.type == mt::TILE_CORAL_DOOR_A) ? "a" : "b";
			d["open"] = d["walkable"];
			break;
		case mt::TILE_TIDE_SWITCH:
			d["mechanism"] = "tide";
			d["active"] = (m_floor_flags[m_floor - 1] & 4u) != 0;
			break;
		case mt::TILE_TIDE_ROCK:
			d["mechanism"] = "tide";
			d["passable_when"] = "low";
			d["open"] = d["walkable"];
			break;
		case mt::TILE_TIDE_CURRENT:
			d["mechanism"] = "tide";
			d["passable_when"] = "high";
			d["open"] = d["walkable"];
			break;
		case mt::TILE_BONE_IRON:
			d["mechanism"] = "bone";
			d["support"] = "iron";
			break;
		case mt::TILE_BONE_FURY:
			d["mechanism"] = "bone";
			d["support"] = "fury";
			break;
		case mt::TILE_BONE_REVIVE:
			d["mechanism"] = "bone";
			d["support"] = "revive";
			break;
		default:
			break;
	}

	if (cell.type == mt::TILE_MONSTER && mt::monster_id_valid(cell.monster_id)) {
		const mt::MonsterDef &m = mt::monster_table()[cell.monster_id];
		d["monster_id"] = static_cast<int>(cell.monster_id);
		d["sprite"] = zh(m.sprite);
		d["name"] = zh(m.name);
		// ★ 第一百七十二改：棋盘渲染要靠这个字段把 BOSS 放大 + 换贴图 + 加王冠。
		//   ⚠️ 只加在 monster_dict() 里不够 —— 棋盘走的是 get_tile_info()，
		//   漏了这一行，表现层拿到的 is_boss 永远是默认 false，
		//   于是 24 个 BOSS 画出来和杂兵一模一样（本轮踩过）。
		d["is_boss"] = (m.boss_kind != mt::BOSS_NONE);
		d["boss_kind"] = m.boss_kind;
	}
	return d;
}

// ---- 鲸骨王庭：支援碑作用范围（曼哈顿距离 3 格内的房间）------------------
// 规则由 C++ 统一：面板预测、实时战斗、自动玩家看到的都是同一份结果。
uint8_t MagicGame::monster_buff_mask(int x, int y) const {
	uint8_t mask = 0;
	const int fy = m_floor - 1;
	if (fy < 0 || fy >= mt::MAX_FLOOR) {
		return 0;
	}
	for (int yy = 0; yy < mt::MAP_H; ++yy) {
		for (int xx = 0; xx < mt::MAP_W; ++xx) {
			if (std::abs(xx - x) + std::abs(yy - y) > 3) {
				continue;
			}
			const int t = static_cast<int>(m_grid[fy][yy][xx].type);
			if (t == mt::TILE_BONE_IRON) {
				mask |= 1u;
			} else if (t == mt::TILE_BONE_FURY) {
				mask |= 2u;
			} else if (t == mt::TILE_BONE_REVIVE) {
				mask |= 4u;
			}
		}
	}
	return mask;
}

int MagicGame::buffed_monster_def(int monster_id, uint8_t mask) const {
	if (!mt::monster_id_valid(monster_id)) {
		return 0;
	}
	int dfn = mt::monster_table()[monster_id].def;
	if (mask & 1u) {
		dfn += dfn / 4 + 1; // 铁骨碑：约 +25% 防御（0 防也获得 1 点骨甲）
	}
	return dfn;
}

double MagicGame::buffed_monster_speed(int monster_id, uint8_t mask) const {
	if (!mt::monster_id_valid(monster_id)) {
		return 1.0;
	}
	double sp = static_cast<double>(mt::monster_table()[monster_id].speed_x10) / 10.0;
	if (mask & 2u) {
		sp *= 1.25; // 狂潮碑：敌方出手频率 +25%
	}
	return sp;
}

Dictionary MagicGame::monster_dict(int x, int y) const {
	Dictionary d;
	if (!in_bounds(x, y)) {
		return d;
	}
	const mt::Cell &cell = cell_at(x, y);
	if (cell.type != mt::TILE_MONSTER || !mt::monster_id_valid(cell.monster_id)) {
		return d; // 非怪物返回空字典（契约 §6）
	}

	const mt::MonsterDef &m = mt::monster_table()[cell.monster_id];
	const int cur_hp = (cell.monster_hp > 0) ? static_cast<int>(cell.monster_hp) : m.hp;
	const uint8_t buff_mask = monster_buff_mask(x, y);
	const int eff_def = buffed_monster_def(cell.monster_id, buff_mask);
	const double eff_speed = buffed_monster_speed(cell.monster_id, buff_mask);
	d["id"] = static_cast<int>(cell.monster_id);
	d["name"] = zh(m.name);
	d["hp"] = cur_hp;
	d["max_hp"] = m.hp;
	d["atk"] = m.atk;
	d["def"] = eff_def;
	d["base_def"] = m.def;
	d["gold"] = m.gold;
	d["exp"] = m.exp;
	d["sprite"] = zh(m.sprite);
	// 实时战斗三属性（第一百七十二改），怪物面板要显示
	d["speed"] = eff_speed;
	d["base_speed"] = static_cast<double>(m.speed_x10) / 10.0;
	d["accuracy"] = m.accuracy;
	d["evasion"] = m.evasion;
	// 双方命中率：玩家打它 / 它打玩家
	d["hit_chance_to_hit"] = hit_chance_static(m_accuracy, m.evasion);
	d["hit_chance_to_be_hit"] = hit_chance_static(m.accuracy, m_evasion);
	// ★ 第六十六轮：表现层与探针靠这两个字段认 BOSS（自动玩家「BOSS 永不跳过」
	//   的老判据原来写死 id == 9，现在 24 个 BOSS 都有各自 id）。
	d["is_boss"] = (m.boss_kind != mt::BOSS_NONE);
	d["boss_kind"] = m.boss_kind;
	Array buffs;
	if (buff_mask & 1u) {
		buffs.push_back(zh("铁骨"));
	}
	if (buff_mask & 2u) {
		buffs.push_back(zh("狂潮"));
	}
	if (buff_mask & 4u) {
		buffs.push_back(zh("复苏"));
	}
	d["buffs"] = buffs;
	d["buff_mask"] = static_cast<int>(buff_mask);

	// 用**当前剩余 HP** 重新推算能否击杀与预计损血
	// 这里不直接调 resolve_combat_hp：那个函数还会判"会不会被反杀"，
	// 而面板要展示的是"就算打得过也会掉多少血"，语义不同。
	const int pd = atk_total() - eff_def;
	int predicted = 0;
	bool can_defeat = false;
	if (pd > 0) {
		const int forecast_hp = (buff_mask & 4u) ? ((cur_hp * 6) / 5) : cur_hp;
		const int rounds = (forecast_hp + pd - 1) / pd;
		int md = m.atk - def_total();
		if (md < 0) {
			md = 0;
		}
		predicted = md * (rounds - 1);
		can_defeat = (m_hp - predicted) > 0;
	}

	d["can_defeat"] = can_defeat;
	d["damage_taken"] = predicted;
	d["safe"] = can_defeat && predicted == 0;
	return d;
}

Dictionary MagicGame::get_monster_info(int x, int y) const {
	return monster_dict(x, y);
}

void MagicGame::roll_shop_offers() {
	// 洗牌式抽签：先把 [0, SHOP_POOL_COUNT) 打乱，取前 SHOP_OFFER_COUNT 个。
	// 用 Fisher-Yates + 自实现 xorshift，保证同一种子结果完全可复现（存档友好）。
	auto next_rand = [this]() -> uint32_t {
		uint32_t x = m_shop_rng;
		x ^= x << 13;
		x ^= x >> 17;
		x ^= x << 5;
		m_shop_rng = x;
		return x;
	};

	int idx[mt::SHOP_POOL_COUNT];
	for (int i = 0; i < mt::SHOP_POOL_COUNT; ++i) {
		idx[i] = i;
	}
	for (int i = mt::SHOP_POOL_COUNT - 1; i > 0; --i) {
		const uint32_t r = next_rand();
		const int j = static_cast<int>(r % static_cast<uint32_t>(i + 1));
		const int tmp = idx[i];
		idx[i] = idx[j];
		idx[j] = tmp;
	}

	// 池里可能有「同一件东西的别名/贵价版」（例如 攻击宝石 与 利刃打磨）；
	// 同一批货架只保留一个实际 bag item_id，避免十个位置刷出重复商品。
	bool item_shown[mt::ITEM_MAX] = {};
	for (int i = 0; i < mt::SHOP_OFFER_COUNT; ++i) {
		m_shop_offers[i] = -1;
	}
	int out = 0;
	for (int k = 0; k < mt::SHOP_POOL_COUNT && out < mt::SHOP_OFFER_COUNT; ++k) {
		const int pool_idx = idx[k];
		const int item_id = mt::shop_pool_item_id(pool_idx);
		if (item_id != mt::ITEM_NONE) {
			if (item_id < 0 || item_id >= mt::ITEM_MAX || item_shown[item_id]) {
				continue;
			}
			item_shown[item_id] = true;
		}
		m_shop_offers[out++] = pool_idx;
	}
}

const mt::ShopItemDef *MagicGame::offer_item(int index) const {
	if (index < 0 || index >= mt::SHOP_OFFER_COUNT) {
		return nullptr;
	}
	const int pool_idx = m_shop_offers[index];
	if (pool_idx < 0 || pool_idx >= mt::SHOP_POOL_COUNT) {
		return nullptr;
	}
	return &mt::shop_pool()[static_cast<std::size_t>(pool_idx)];
}

int MagicGame::offer_pool_index(int index) const {
	// 背包联动需要知道「这件商品对应哪个 ItemId」，而 ShopItemDef 里没有 item_id，
	// 只能回头查商品池下标，再用 mt::shop_pool_item_id() 换算。
	if (index < 0 || index >= mt::SHOP_OFFER_COUNT) {
		return -1;
	}
	const int pool_idx = m_shop_offers[index];
	if (pool_idx < 0 || pool_idx >= mt::SHOP_POOL_COUNT) {
		return -1;
	}
	return pool_idx;
}

Dictionary MagicGame::shop_dict() const {
	Dictionary d;
	d["open"] = m_shop_open;
	d["refresh_cost"] = mt::SHOP_REFRESH_COST;
	d["columns"] = 5;
	d["rows"] = 2;

	Array items;
	for (int i = 0; i < mt::SHOP_OFFER_COUNT; ++i) {
		const mt::ShopItemDef *it = offer_item(i);
		if (it == nullptr) {
			continue;
		}
		Dictionary entry;
		entry["index"] = i;
		entry["sprite"] = zh(it->sprite);
		entry["name"] = zh(it->name);
		entry["desc"] = zh(it->desc);
		entry["cost"] = it->cost;

		// ★ 第六十一轮：告诉界面「这件商品买完是进袋子，还是立刻生效」。
		//   为什么必须由 C++ 说：这个判定在 buy_shop_item() 里是**看
		//   shop_pool_item_id() 有没有返回 ItemId**，是规则，界面不许自己猜
		//   （猜法只能是「desc 里有没有『进袋子』」那种字符串匹配）。
		//   三种 kind 与 amount 的关系也因此有了明确口径：
		//     · into_bag == true  ⇒ kind/amount 只是历史字段，**不表示效果**，
		//       效果是「袋子里多一件东西」；amount 为 0 属正常。
		//     · into_bag == false ⇒ 是即时类商品，amount 就是它加减的数量，
		//       必然 > 0（钥匙 1、珍珠 2、祝福 300）。
		//   第六十一轮的升阶材料就是前一种：它们 kind 填 SHOP_ATK 只是复用
		//   枚举，amount 填 0；而 selftest 的「所有商品 amount > 0」假设因此
		//   失效 —— 断言没过不代表数值坏了，是接口没把这件事说出来。
		const int pool_idx_for_pack = offer_pool_index(i);
		const bool into_bag = (pool_idx_for_pack >= 0)
			&& (mt::shop_pool_item_id(pool_idx_for_pack) != mt::ITEM_NONE);
		entry["into_bag"] = into_bag;

		switch (it->kind) {
			case mt::SHOP_HP:
				entry["kind"] = zh("hp");
				break;
			case mt::SHOP_MAXHP:
				entry["kind"] = zh("max_hp");
				break;
			case mt::SHOP_ATK:
				entry["kind"] = zh("atk");
				break;
			case mt::SHOP_DEF:
				entry["kind"] = zh("def");
				break;
			case mt::SHOP_KEY_YELLOW:
				entry["kind"] = zh("key_yellow");
				break;
			case mt::SHOP_KEY_BLUE:
				entry["kind"] = zh("key_blue");
				break;
			case mt::SHOP_KEY_RED:
				entry["kind"] = zh("key_red");
				break;
			default:
				entry["kind"] = zh("none");
				break;
		}
		entry["amount"] = it->amount;
		items.push_back(entry);
	}
	d["items"] = items;
	return d;
}

Dictionary MagicGame::get_shop_info() const {
	return shop_dict();
}

Array MagicGame::get_log() const {
	Array out;
	for (const String &line : m_log) {
		out.push_back(line);
	}
	return out;
}

bool MagicGame::is_game_over() const {
	return m_hp <= 0;
}

bool MagicGame::is_victory() const {
	return m_victory;
}

String MagicGame::get_version() const {
	return String("MagicTower 1.0.0");
}

// ============================================================================
//  日志
// ============================================================================
void MagicGame::push_log(const String &text) {
	m_log.push_back(text);
	while (static_cast<int>(m_log.size()) > MAX_LOG_ENTRIES) {
		m_log.erase(m_log.begin());
	}
	m_action_logs.push_back(text);
}

void MagicGame::clear_action_logs() {
	m_action_logs = Array();
}

// ============================================================================
//  ActionResult 构造（契约 §8）
// ============================================================================
Dictionary MagicGame::make_result(const char *type, bool ok) const {
	Dictionary d;
	d["ok"] = ok;
	d["type"] = zh(type);
	d["log"] = m_action_logs;
	d["stats"] = stats_dict();
	return d;
}

// ---- 2.0 Phase3：紫色潮汐祭坛（等价交换：生命上限 → 武器 Cost）---------
Dictionary MagicGame::rt_altar_bargain(int mode) {
	clear_action_logs();
	if (m_victory || is_game_over()) {
		return make_result("none", false);
	}
	if (mode == 1) {
		// 金币献礼：180 金币换 1 枚高阶升阶材料「炽血珊瑚」，背包满/金币不足时原样拒绝。
		const int price = 180;
		if (m_gold < price) {
			Dictionary no = make_result("altar_fail", false);
			no["reason"] = zh("金币不足：潮汐祭坛需要 180 金币。");
			no["gold"] = m_gold;
			return no;
		}
		int slot = -1;
		if (!bag_add(mt::ITEM_UP_RED, 1, &slot)) {
			Dictionary no = make_result("altar_fail", false);
			no["reason"] = zh("背包已满，潮汐祭坛无法交付炽血珊瑚。");
			return no;
		}
		m_gold -= price;
		push_log(zh("潮汐祭坛收下180金币，赐予高阶升阶材料「炽血珊瑚」。"));
		Dictionary d = make_result("altar_craft", true);
		d["gold_spent"] = price;
		d["item_id"] = mt::ITEM_UP_RED;
		d["slot"] = slot;
		d["stats"] = stats_dict();
		return d;
	}
	const int loss = std::max(1, m_max_hp / 5);
	m_max_hp = std::max(1, m_max_hp - loss);
	if (m_hp > m_max_hp) {
		m_hp = m_max_hp;
	}
	m_cost_bonus += 2;
	push_log(zh("潮汐祭坛收下了一份生命上限，赐予武器 Cost +2。"));
	Dictionary d = make_result("altar_bargain", true);
	d["hp_loss"] = loss;
	d["cost_bonus"] = m_cost_bonus;
	d["stats"] = stats_dict();
	return d;
}


// ---- 2.0 Phase3：命运门持久化进度 -------------------------------------
Dictionary MagicGame::get_fate_progress() const {
	Dictionary d;
	d["clues"] = m_fate_clues;
	d["abyss_contract"] = m_abyss_contract;
	d["purify_sigil"] = m_purify_sigil;
	d["used_mask"] = m_floor >= 1 && m_floor <= mt::MAX_FLOOR
			? static_cast<int>(m_fate_used[m_floor - 1]) : 0;
	Array used;
	for (int f = 0; f < mt::MAX_FLOOR; ++f) {
		used.push_back(static_cast<int>(m_fate_used[f]));
	}
	d["used_all"] = used;
	return d;
}


Dictionary MagicGame::fate_mark_used(int floor_no, int door_id) {
	if (floor_no < 1 || floor_no > mt::MAX_FLOOR || door_id < 0 || door_id > 6) {
		return make_result("none", false);
	}
	m_fate_used[floor_no - 1] |= static_cast<uint8_t>(1u << door_id);
	Dictionary d = make_result("fate_used", true);
	d["used_mask"] = static_cast<int>(m_fate_used[floor_no - 1]);
	return d;
}


Dictionary MagicGame::fate_add_progress(int clue_delta, int contract_delta, int clue_chapter) {
	const int old_clues = m_fate_clues;
	m_fate_clues = std::max(0, m_fate_clues + clue_delta);
	m_abyss_contract = std::max(0, m_abyss_contract + contract_delta);
	if (clue_delta > 0) {
		if (clue_chapter >= 1 && clue_chapter <= 6) {
			m_clue_mask |= static_cast<uint8_t>(1u << (clue_chapter - 1));
		} else {
			// 旧调用方未提供来源章节：保持顺序解锁兼容。
			const int hi = std::min(6, m_fate_clues);
			for (int i = std::max(0, old_clues); i < hi; ++i) {
				m_clue_mask |= static_cast<uint8_t>(1u << i);
			}
		}
	}
	// 五枚记忆残片拼合出「净化圣印」；它只授予一次并永久持有。
	if (m_fate_clues >= 5) {
		m_purify_sigil = true;
	}
	Dictionary d;
	d["ok"] = true;
	d["clues"] = m_fate_clues;
	d["abyss_contract"] = m_abyss_contract;
	d["purify_sigil"] = m_purify_sigil;
	d["clue_mask"] = static_cast<int>(m_clue_mask);
	return d;
}

Dictionary MagicGame::get_ending_info() const {
	Dictionary d;
	// 隐藏异变结局优先：深渊契约达到三层，黑潮已经压过净化线索。
	if (m_abyss_contract >= 3) {
		d["id"] = "abyss_whisper";
		d["title"] = zh("黑潮低语");
		d["badge"] = zh("异变结局 · 深渊契约");
		d["subtitle"] = zh("你吸收了太多禁忌之力，击败海皇的同时成为了新的深渊主宰。");
		d["color"] = "#b388ff";
	} else if (m_fate_clues >= 5 && m_purify_sigil) {
		d["id"] = "tide_reborn";
		d["title"] = zh("潮汐新生");
		d["badge"] = zh("真结局 · 净化黑潮");
		d["subtitle"] = zh("你唤醒海皇残存的神智，以五枚记忆残片合力净化黑潮，圣塔重新升出海面。");
		d["color"] = "#7fdfd0";
	} else if (m_fate_clues >= 3) {
		d["id"] = "new_king";
		d["title"] = zh("新王登基");
		d["badge"] = zh("羁绊结局 · 潮核继承");
		d["subtitle"] = zh("你读懂了沉塔真相，接过破碎潮核留在王座，以自己的灵力继续镇压黑潮。");
		d["color"] = "#ffd166";
	} else {
		d["id"] = "surface";
		d["title"] = zh("浮出海面");
		d["badge"] = zh("普通结局 · 重见天日");
		d["subtitle"] = zh("你击败了堕落海皇，借上升洋流浮出久违的碧海蓝天；深渊下的黑潮仍在沉睡。");
		d["color"] = "#7fdfd0";
	}
	d["clues"] = m_fate_clues;
	d["abyss_contract"] = m_abyss_contract;
	d["purify_sigil"] = m_purify_sigil;
	return d;
}

// ============================================================================
//  战斗结算（第一百七十二改：从回合制改成「实时战斗的期望值模拟」）
//
//  背景：战斗已经改成真实时（见 combat_tick），但 14 个探针
//  （autoplay / check_difficulty / verify_combat …）依赖一个
//  **确定性**的 (能否打赢, 掉多少血) 判定。所以这里保留原函数，
//  但内部换成实时模型的**期望值**推算：
//
//    真实战斗里，双方各自按 1/speed 出手，每次出手按 hit 概率命中。
//    于是单位时间伤害（DPS）为：
//        player_dps  = (atk - m.def) * my_hit  * my_speed
//        enemy_dps   = max(0, m.atk - def) * foe_hit * foe_speed
//    打死怪物所需时间：
//        t = hp_pool / player_dps
//    这段时间内我方承受的伤害：
//        loss = enemy_dps * t
//
//  ⚠️ 与旧回合制的关键差别：
//    旧公式 loss = md * (rounds - 1) 假设「怪物一次都不会 miss」，
//    新公式引入了 hit 概率，所以**掉血量普遍下降**（怪物会打空）。
//    难度曲线会整体变缓 —— 这是实时化带来的必然结果，
//    已记在设计文档 §三。若要让难度回到旧水平，应调高怪物 atk 或
//    enemy_dps 系数，而不是回退公式。
//
//  cur_hp 版本额外支持"怪物已被炸残"。
// ============================================================================
bool MagicGame::resolve_combat_hp(int monster_id, int cur_hp, int &out_loss, int &out_gold,
		int &out_exp, uint8_t buff_mask) const {
	out_loss = 0;
	out_gold = 0;
	out_exp = 0;
	if (!mt::monster_id_valid(monster_id)) {
		return false;
	}
	const mt::MonsterDef &m = mt::monster_table()[monster_id];

	// cur_hp <= 0 表示"满血"，对齐 mt::Cell::monster_hp 的 0 语义。
	int hp_pool = (cur_hp > 0) ? cur_hp : m.hp;
	if (buff_mask & 4u) {
		hp_pool = (hp_pool * 6) / 5; // 复苏碑回血折成约 20% 有效生命，作开战预测
	}

	// 我方每刀伤害
	const int player_dmg = atk_total() - buffed_monster_def(monster_id, buff_mask);
	if (player_dmg <= 0) {
		return false; // 打不穿防御，无法击杀
	}

	// 命中率（比例法，与实时战斗完全同一套算法）
	const double my_hit = hit_chance_static(m_accuracy, m.evasion);
	const double foe_hit = hit_chance_static(m.accuracy, m_evasion);

	// 出手频率（次/秒）
	const double my_speed = static_cast<double>(m_speed_x10) / 10.0;
	const double foe_speed = buffed_monster_speed(monster_id, buff_mask);

	// DPS
	const double player_dps = static_cast<double>(player_dmg) * my_hit * my_speed;
	if (player_dps <= 0.0) {
		return false;
	}
	int monster_dmg = m.atk - def_total();
	if (monster_dmg < 0) {
		monster_dmg = 0;
	}
	const double enemy_dps = static_cast<double>(monster_dmg) * foe_hit * foe_speed;

	// 打死它需要的时间，以及这段时间里挨的打
	const double t_kill = static_cast<double>(hp_pool) / player_dps;
	// 单场战斗超过这个时长就视为「打不过」。
	// 依据：实时战斗里玩家每秒挨 enemy_dps 点伤害，撑不了几分钟；
	// 而 t_kill 动辄上千秒的情况，本质是「你的攻击打不穿它的血条」。
	// 不加这条会算出几十万点掉血（实测 12260hp / 9.5dps = 1290 秒 ×
	// 敌人 666 atk ≈ 94 万），既荒谬又会让 can_defeat 永远 false 得莫名其妙。
	constexpr double MAX_FIGHT_SECONDS = 120.0;
	if (t_kill > MAX_FIGHT_SECONDS) {
		return false;
	}
	// 经验系数：把「期望值模型」的掉血拉回旧回合制的水平。
	//
	//   两套模型的差别是结构性的：
	//     旧 loss = md * (rounds - 1)     —— 按「打满 rounds 刀、挨 rounds-1 次」算
	//     新 loss = enemy_dps * t_kill    —— 按连续时间积分算
	//   后者恒比前者高约 20~30%（因为整数回合被换成连续时间，
	//   且闪避让玩家多砍几刀）。实测 4-11 从 2190 涨到 2870。
	//
	//   用户要的是「加属性、改实时」，不是「顺便把难度调难」。
	//   所以这里乘 0.82 把曲线拉回原位置 —— 数值是实测标定出来的，
	//   不是拍脑袋：2870 * 0.82 ≈ 2353，与旧的 2190 相差 7%，
	//   落在难度判据的容差内。
	constexpr double LOSS_CALIBRATION = 0.82;
	const int loss = static_cast<int>(enemy_dps * t_kill * LOSS_CALIBRATION + 0.5);
	if (m_hp - loss <= 0) {
		return false; // 会被打死，不执行
	}

	out_loss = loss;
	// 金币 / 经验始终按整份给，不随残血打折
	out_gold = m.gold;
	out_exp = m.exp;
	return true;
}

// 命中率的纯函数版本（不依赖战斗状态），供 resolve_combat 与 UI 共用。
double MagicGame::hit_chance_static(int acc, int eva) {
	const double a = static_cast<double>(acc);
	const double e = static_cast<double>(eva);
	const double total = a + e;
	if (total <= 0.0) {
		return 0.95;
	}
	double hit = a / total;
	if (hit < 0.05) hit = 0.05;
	if (hit > 0.95) hit = 0.95;
	return hit;
}

bool MagicGame::resolve_combat(int monster_id, int &out_loss, int &out_gold, int &out_exp) const {
	// 契约冻结的入口：永远按表里的满血结算（tools/check_def_vs_atk.gd 依赖它）
	return resolve_combat_hp(monster_id, 0, out_loss, out_gold, out_exp);
}

// ============================================================================
//  升级（契约 §10）
//    exp_next(level) = 20 + (level-1)*15
//    升级时 max_hp += 100; hp = max_hp; atk += 2; def += 2; level += 1
//    可连续升级
// ============================================================================
int MagicGame::apply_exp(int amount) {
	if (amount <= 0) {
		return 0;
	}
	m_exp += amount;
	int levels = 0;
	while (m_exp >= mt::exp_next_for(m_level)) {
		m_exp -= mt::exp_next_for(m_level);
		m_level += 1;
		m_max_hp += mt::LEVELUP_HP_BONUS;
		// 升级**只回复上限的一半**，不是回满。
		// 回满会让每一级都把之前的战斗损耗全部抹掉，关卡设计再难也没用
		// （实测：旧规则下从第 3 层起每层清完都是满血，难度完全体现不出来）。
		m_hp += mt::LEVELUP_HEAL;
		if (m_hp > m_max_hp) {
			m_hp = m_max_hp;
		}
		m_atk += mt::LEVELUP_ATK_BONUS;
		m_def += mt::LEVELUP_DEF_BONUS;
		levels += 1;
		push_log(zh("升级了！现在是 Lv.") + num(m_level) +
				zh("（HP上限+") + num(mt::LEVELUP_HP_BONUS) +
				zh(" ATK+") + num(mt::LEVELUP_ATK_BONUS) +
				zh(" DEF+") + num(mt::LEVELUP_DEF_BONUS) +
				zh("，回复 ") + num(mt::LEVELUP_HEAL) + zh(" HP）"));
	}
	return levels;
}

// ============================================================================
//  拾取「即时资源」（原地结算，不移动）
//
//  只处理钥匙与金币——它们是计数器资源，进背包只会多出一堆格子而没有决策价值。
//  药水 / 宝石 / 武器盾牌走背包（见 step_onto 的 bag_moved 分支）。
//  返回该格的精灵名；out_amount 为显示用的数量。
// ============================================================================
String MagicGame::apply_pickup(int x, int y, int &out_amount) {
	out_amount = 1;
	mt::Cell &cell = cell_at(x, y);
	switch (cell.type) {
		case mt::TILE_KEY_YELLOW: {
			m_key_yellow += 1;
			push_log(zh("获得了黄钥匙 ×1（当前 ") + num(m_key_yellow) + zh("）"));
			return zh("key_yellow");
		}
		case mt::TILE_KEY_BLUE: {
			m_key_blue += 1;
			push_log(zh("获得了蓝钥匙 ×1（当前 ") + num(m_key_blue) + zh("）"));
			return zh("key_blue");
		}
		case mt::TILE_KEY_RED: {
			m_key_red += 1;
			push_log(zh("获得了红钥匙 ×1（当前 ") + num(m_key_red) + zh("）"));
			return zh("key_red");
		}
		case mt::TILE_GOLD: {
			const int gain = mt::gold_for_floor(m_floor);
			m_gold += gain;
			out_amount = gain;
			push_log(zh("捡到了 ") + num(gain) + zh(" 金币"));
			return zh("gold");
		}
		// ★ 第一百七十一改：**宝石立刻生效**，不再进背包。
		//
		//   原来的注释说"药水/宝石/武器盾牌走背包"，但那个理由对宝石不成立：
		//     · 宝石是**计数器资源**（+10 atk / +5 def），没有"以后用"的决策；
		//     · 进背包只会刷屏（用户截图里 9 格全是同一张图，问"不能升级？"）；
		//     · 魔塔原版里宝石就是踩上去立刻加属性。
		//   药水有决策价值（什么时候喝）、武器有升阶价值 —— 这两类保留在背包。
		case mt::TILE_GEM_RED: {
			m_gem_atk_gain += mt::GEM_RED_ATK;
			m_atk += mt::GEM_RED_ATK;
			out_amount = mt::GEM_RED_ATK;
			push_log(zh("红宝石：攻击 +") + num(mt::GEM_RED_ATK) +
					zh("（当前 ") + num(m_atk) + zh("）"));
			return zh("gem_red");
		}
		case mt::TILE_GEM_BLUE: {
			m_gem_def_gain += mt::GEM_BLUE_DEF;
			m_def += mt::GEM_BLUE_DEF;
			out_amount = mt::GEM_BLUE_DEF;
			push_log(zh("蓝宝石：防御 +") + num(mt::GEM_BLUE_DEF) +
					zh("（当前 ") + num(m_def) + zh("）"));
			return zh("gem_blue");
		}
		default:
			out_amount = 0;
			return String();
	}
}

// ============================================================================
//  走上非怪物格：道具 / 门 / 楼梯 / 出口 / NPC / 商店
// ============================================================================
Dictionary MagicGame::step_onto(int tx, int ty) {
	mt::Cell &cell = cell_at(tx, ty);

	// ---- 六章专属机关 ---------------------------------------------------
	uint8_t &flags = m_floor_flags[m_floor - 1];
	if (cell.type == mt::TILE_CORAL_SWITCH_A || cell.type == mt::TILE_CORAL_SWITCH_B) {
		const bool is_a = (cell.type == mt::TILE_CORAL_SWITCH_A);
		const uint8_t bit = is_a ? 1u : 2u;
		flags ^= bit;
		const bool now_open = (flags & bit) != 0;
		m_px = tx;
		m_py = ty;
		push_log(now_open ? (is_a ? zh("赤珊瑚机关转动，赤珊瑚门缓缓打开了。")
				: zh("蓝珊瑚机关转动，蓝珊瑚门缓缓打开了。"))
				: (is_a ? zh("赤珊瑚机关复位，赤珊瑚门重新闭合。")
				: zh("蓝珊瑚机关复位，蓝珊瑚门重新闭合。")));
		Dictionary d = make_result("mechanism", true);
		d["mechanism"] = "coral";
		d["channel"] = is_a ? "a" : "b";
		d["open"] = now_open;
		return d;
	}
	if (cell.type == mt::TILE_TIDE_SWITCH) {
		flags ^= 4u;
		const bool high = (flags & 4u) != 0;
		m_px = tx;
		m_py = ty;
		push_log(high ? zh("潮汐机关上浮：涨潮了，水道接通、岩桥没入水中。")
				: zh("潮汐机关下沉：退潮了，岩桥露出、水道断流。"));
		Dictionary d = make_result("mechanism", true);
		d["mechanism"] = "tide";
		d["tide_high"] = high;
		return d;
	}
	if (cell.type == mt::TILE_BONE_IRON || cell.type == mt::TILE_BONE_FURY ||
			cell.type == mt::TILE_BONE_REVIVE) {
		const int broken = static_cast<int>(cell.type);
		cell.type = mt::TILE_EMPTY;
		cell.monster_id = -1;
		cell.monster_hp = 0;
		m_px = tx;
		m_py = ty;
		const String support = (broken == mt::TILE_BONE_IRON) ? "iron"
				: ((broken == mt::TILE_BONE_FURY) ? "fury" : "revive");
		push_log(broken == mt::TILE_BONE_IRON ? zh("铁骨碑碎裂，周围怪物的骨甲消散了。")
				: (broken == mt::TILE_BONE_FURY ? zh("狂潮碑沉寂，周围怪物的狂速退去了。")
				: zh("复苏碑熄灭，周围怪物失去了自我恢复。")));
		Dictionary d = make_result("mechanism", true);
		d["mechanism"] = "bone";
		d["support"] = support;
		d["broken"] = true;
		return d;
	}
	if ((cell.type == mt::TILE_CORAL_DOOR_A || cell.type == mt::TILE_CORAL_DOOR_B) &&
			!is_walkable(cell)) {
		push_log(zh("珊瑚门紧闭着——找到同纹路的珊瑚机关就能切换它。"));
		Dictionary d = make_result("blocked", false);
		d["blocked_by"] = zh("coral_gate");
		return d;
	}
	if ((cell.type == mt::TILE_TIDE_ROCK || cell.type == mt::TILE_TIDE_CURRENT) &&
			!is_walkable(cell)) {
		push_log(cell.type == mt::TILE_TIDE_ROCK
				? zh("涨潮淹没了岩桥，先退潮才能通过；暂时踩不到战斗中的脚下通路。")
				: zh("退潮令水道断流，先涨潮才能借水流通过。"));
		Dictionary d = make_result("blocked", false);
		d["blocked_by"] = zh("tide_closed");
		return d;
	}

	// ---- 门 ----
	if (cell.type == mt::TILE_DOOR_YELLOW || cell.type == mt::TILE_DOOR_BLUE ||
			cell.type == mt::TILE_DOOR_RED) {
		const int door_type = cell.type;
		int *keys = nullptr;
		if (door_type == mt::TILE_DOOR_YELLOW) {
			keys = &m_key_yellow;
		} else if (door_type == mt::TILE_DOOR_BLUE) {
			keys = &m_key_blue;
		} else {
			keys = &m_key_red;
		}

		if (*keys <= 0) {
			push_log(zh("需要") + zh(door_key_name_zh(door_type)) + zh("才能打开这扇门"));
			Dictionary d = make_result("door_locked", false);
			d["door"] = zh(door_key_name(door_type));
			return d;
		}

		*keys -= 1;
		cell.type = mt::TILE_EMPTY;
		cell.monster_id = -1;
		push_log(zh("用") + zh(door_key_name_zh(door_type)) + zh("打开了一扇门（剩余 ") +
				num(*keys) + zh("）"));
		m_px = tx;
		m_py = ty;
		Dictionary d = make_result("door", true);
		d["door"] = zh(door_key_name(door_type));
		return d;
	}

	// ---- 即时资源：钥匙 / 金币（保持旧语义，直接进计数器）----
	if (cell.type >= mt::TILE_KEY_YELLOW && cell.type <= mt::TILE_GOLD) {
		int amount = 0;
		const String sprite = apply_pickup(tx, ty, amount);
		if (!sprite.is_empty()) {
			cell.type = mt::TILE_EMPTY;
			cell.monster_id = -1;
			m_px = tx;
			m_py = ty;
			Dictionary d = make_result("pickup", true);
			d["item"] = sprite;
			d["amount"] = amount;
			return d;
		}
	}

	// ---- 消耗品 / 装备：进背包（契约 BAG_SPEC §4）----
	// 拾取不再立刻生效，「进包」与「使用」是两步：
	// 这既是背包玩法的核心决策点，也让满血时踩到红药水不会白白浪费。
	{
		const int item_id = mt::tile_to_item_id(cell.type);
		if (item_id != mt::ITEM_NONE) {
			int slot = -1;
			if (!bag_add(item_id, 1, &slot)) {
				// 背包满了：**格子保留、玩家不移动**，表现层原地提示即可。
				// 这里不能清格也不能挪人，否则道具就被系统吞掉了。
				push_log(zh("背包已满，") + zh(mt::item_def(item_id).name) +
						zh("只好留在原地"));
				Dictionary d = make_result("bag_full", false);
				d["item_id"] = item_id;
				return d;
			}
			push_log(zh("把") + zh(mt::item_def(item_id).name) + zh("收进了背包"));
			cell.type = mt::TILE_EMPTY;
			cell.monster_id = -1;
			cell.monster_hp = 0;
			m_px = tx;
			m_py = ty;
			Dictionary d = make_result("bag_moved", true);
			d["item_id"] = item_id;
			d["count"] = m_bag[slot].count;
			d["slot"] = slot;
			return d;
		}
	}

	// ---- 上楼 ----
	if (cell.type == mt::TILE_STAIRS_UP) {
		// ★ 第六十六轮：**本关 BOSS 全灭才能上楼**。
		//   普通关没有 BOSS ⇒ level_bosses_alive 恒为 0 ⇒ 行为与旧版完全一致；
		//   4-15 的双 BOSS 必须两只都死；6-1~6-5 的守关 BOSS 同理。
		if (!level_bosses_cleared(m_floor)) {
			push_log(zh("守关的") + level_boss_name(m_floor) +
					zh("还没倒下，楼梯被潮水封着"));
			Dictionary d = make_result("boss_locked", false);
			d["bosses_alive"] = level_bosses_alive(m_floor);
			return d;
		}
		return change_floor(true);
	}

	// ---- 下楼 ----
	if (cell.type == mt::TILE_STAIRS_DOWN) {
		return change_floor(false);
	}

	// ---- 出口（只有击败本关最终 BOSS 后才算通关）----
	if (cell.type == mt::TILE_EXIT) {
		if (!level_bosses_cleared(m_floor)) {
			push_log(zh("最终 BOSS 还没被击败，出口仍然封闭着"));
			Dictionary d = make_result("boss_locked", false);
			d["bosses_alive"] = level_bosses_alive(m_floor);
			return d;
		}
		m_px = tx;
		m_py = ty;
		m_victory = true;
		push_log(zh("你浮出了海面，通关！"));
		return make_result("victory", true);
	}

	// ---- 普通空地 ----
	m_px = tx;
	m_py = ty;
	return make_result("move", true);
}

// ============================================================================
//  战斗：结算并移动
// ============================================================================
Dictionary MagicGame::fight_at(int tx, int ty) {
	mt::Cell &cell = cell_at(tx, ty);
	const int monster_id = cell.monster_id;

	const Dictionary monster_info = monster_dict(tx, ty);
	const mt::MonsterDef &m = mt::monster_table()[monster_id];

	// 格子上可能留着炸弹炸出来的残血（0 表示满血）
	const int cur_hp = (cell.monster_hp > 0) ? static_cast<int>(cell.monster_hp) : 0;

	int loss = 0;
	int gold_gain = 0;
	int exp_gain = 0;
	const bool can_win = resolve_combat_hp(monster_id, cur_hp, loss, gold_gain, exp_gain);

	// 打不过：不执行，主角不动，血量不变（契约 §8 combat_lose）
	// 注意 resolve_combat_hp 返回 false 有两种原因，必须分开处理：
	//   1. 打不穿防御（player_dmg <= 0）—— 潮汐之心也救不了，只能回去变强
	//   2. 会被打死            —— 若备着潮汐之心，就拼一把，让被动把它救回来
	if (!can_win) {
		const int player_dmg = atk_total() - m.def;
		const bool pierce = player_dmg > 0;
		if (!pierce || !m_revive_armed) {
			// 给出"如果硬上会掉多少血"的预测值，供表现层显示
			const int hp_pool = (cur_hp > 0) ? cur_hp : m.hp;
			int predicted = 0;
			if (player_dmg > 0) {
				const int rounds = (hp_pool + player_dmg - 1) / player_dmg;
				int md = m.atk - def_total();
				if (md < 0) {
					md = 0;
				}
				predicted = md * (rounds - 1);
			}
			push_log(zh("你还打不过") + zh(m.name) + zh("，先回去提升实力吧"));
			Dictionary d = make_result("combat_lose", false);
			d["monster"] = monster_info;
			d["damage_taken"] = predicted;
			return d;
		}
		// 备着潮汐之心：按"硬上"结算，死后由 try_revive() 兜底
		const int hp_pool = (cur_hp > 0) ? cur_hp : m.hp;
		const int rounds = (hp_pool + player_dmg - 1) / player_dmg;
		int md = m.atk - def_total();
		if (md < 0) {
			md = 0;
		}
		loss = md * (rounds - 1);
		gold_gain = m.gold;
		exp_gain = m.exp;
		push_log(zh("潮汐之心在胸口微微发烫，你咬牙冲了上去"));
	}

	// 结算
	m_hp -= loss;
	m_gold += gold_gain;
	if (m_hp <= 0) {
		// 潮汐之心（被动）：致死时自动消耗、回满血并获得 1 回合无敌
		try_revive();
	}

	int levels = 0;
	// 经验先加，升级会回血；顺序按契约：先扣血再给经验
	levels = apply_exp(exp_gain);

	if (mt::monster_is_boss(monster_id)) {
		// ★ 第六十六轮：不再记 m_boss_dead 标志 —— 门禁直接扫格子。
		//   这里只负责把「还剩几只」告诉玩家（4-15 的双 BOSS 要两只都死）。
		const int left = level_bosses_alive(m_floor);
		if (left <= 0) {
			push_log(zh(m.name) + zh("倒下了！前路已经开启"));
		} else {
			push_log(zh(m.name) + zh("倒下了，但还有 ") + num(left) + zh(" 只守关 BOSS"));
		}
	}

	push_log(zh("击败了") + zh(m.name) + zh("，损失 ") + num(loss) + zh(" HP，获得 ") +
			num(gold_gain) + zh(" 金币、") + num(exp_gain) + zh(" 经验"));

	// 清空格子并移动
	cell.type = mt::TILE_EMPTY;
	cell.monster_id = -1;
	cell.monster_hp = 0;
	const int from_x = m_px;
	const int from_y = m_py;
	m_px = tx;
	m_py = ty;

	// 万一升级没回满（理论上会回满），这里不做额外处理

	Dictionary d = make_result("combat", true);
	d["damage_taken"] = loss;
	d["monster"] = monster_info;
	d["killed"] = true;
	d["exp_gain"] = exp_gain;
	d["gold_gain"] = gold_gain;
	d["levels_gained"] = levels;
	d["from"] = Vector2i(from_x, from_y);
	d["to"] = Vector2i(tx, ty);
	// 注：升阶材料的掉落挂在 end_combat() 的胜利收尾里，不在这里。
	//     fight_at() 是历史遗留的一次性结算函数，当前没有任何调用者；
	//     把掉落写在这里会造成「单测打得中、游戏里永远不掉」的假绿。
	return d;
}

// ============================================================================
//  逐回合战斗（表现层"挥剑持续砍"用）
//
//  设计：把原本一次算完的战斗拆成多刀。
//  每一刀按标准公式结算「我方一击 + 敌方反击一击」，但**玩家不移动**，
//  直到 end_combat 确认怪物已死才走进该格。
//  这样表现层可以在每两刀之间插入挥剑动画，且规则仍然全部在 C++。
// ============================================================================
bool MagicGame::is_in_combat() const {
	return m_in_combat;
}

Dictionary MagicGame::begin_combat() {
	clear_action_logs();

	if (m_victory || is_game_over()) {
		return make_result("none", false);
	}
	if (m_in_combat) {
		return get_combat_state(); // 已在战斗中，直接回当前状态
	}

	// 开战即冻结怪物 AI：否则战斗动画期间怪物会巡逻走开，
	// 表现层用"点击那一刻"的坐标清理格子就会清错位置、留下幽灵怪。
	// 注意：下面任何提前返回的路径都必须把它复位。
	bool prev_in_combat = m_in_combat;
	m_in_combat = true;

	// 在四向相邻格里找怪物：表现层可能只用鼠标/键盘转向而没真正"走那一步"，
	// 因此不能只认 m_fx/m_fy，否则鼠标点怪物会开不了战。
	int tx = m_px + m_fx;
	int ty = m_py + m_fy;
	bool found = false;

	if (in_bounds(tx, ty) && cell_at(tx, ty).type == mt::TILE_MONSTER) {
		found = true;
	} else {
		const int dirs[4][2] = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } };
		for (int i = 0; i < 4; ++i) {
			const int nx = m_px + dirs[i][0];
			const int ny = m_py + dirs[i][1];
			if (in_bounds(nx, ny) && cell_at(nx, ny).type == mt::TILE_MONSTER) {
				tx = nx;
				ty = ny;
				found = true;
				// 朝向同步到这只怪物，便于后续表现层对齐
				m_fx = dirs[i][0];
				m_fy = dirs[i][1];
				break;
			}
		}
	}

	if (!found) {
		// ★ 暗墙（裂缝墙）：没有怪物可打，但面前若是可破坏的墙，攻击它。
		//
		//   用户要求：「暗墙做个裂缝，通过攻击可以打碎，然后可以进去」。
		//   于是暗墙不再是「走路撞一下就消失」，而是像怪物一样需要**主动攻击**：
		//   玩家看到墙上有裂缝（表现层画出来的），点它 / 朝它攻击，墙才碎。
		//   这样它才是「可发现的秘密」，而不是「随机撞墙的彩票」。
		//
		//   注意这里**不能**消耗回合、不能掉血：打墙不是战斗，纯破坏。
		{
			const int dirs[4][2] = { { m_fx, m_fy }, { 0, -1 }, { 1, 0 }, { 0, 1 } };
			for (int i = 0; i < 4; ++i) {
				const int nx = m_px + dirs[i][0];
				const int ny = m_py + dirs[i][1];
				if (!in_bounds(nx, ny)) continue;
				if (cell_at(nx, ny).type != mt::TILE_FAKE_WALL) continue;
				destroy_fake_wall(nx, ny);
				m_in_combat = prev_in_combat;
				Dictionary d = make_result("fake_wall_broken", true);
				d["x"] = nx;
				d["y"] = ny;
				d["stats"] = stats_dict();
				return d;
			}
		}
		m_in_combat = prev_in_combat; // 没找到怪物，撤销冻结
		return make_result("none", false);
	}

	const mt::Cell &mon_cell = cell_at(tx, ty);
	const int mon_id = mon_cell.monster_id;
	const mt::MonsterDef &m = mt::monster_table()[mon_id];

	// 先判断能不能打（打不过就不进入战斗）
	// 格子上可能留着炸弹炸出来的残血（0 表示满血）
	const int cur_hp = (mon_cell.monster_hp > 0) ? static_cast<int>(mon_cell.monster_hp) : 0;
	const int hp_pool = (cur_hp > 0) ? cur_hp : m.hp;
	const uint8_t begin_buff_mask = monster_buff_mask(tx, ty);

	int loss = 0;
	int gold = 0;
	int exp_gain = 0;
	if (!resolve_combat_hp(mon_id, cur_hp, loss, gold, exp_gain, begin_buff_mask)) {
		// 打不穿防御时潮汐之心也救不了；会死时才允许拼一把
		const int pd = atk_total() - m.def;
		if (pd <= 0 || !m_revive_armed) {
			Dictionary d = make_result("combat_lose", false);
			d["monster"] = monster_dict(tx, ty);
			int predicted = 0;
			if (pd > 0) {
				const int rounds = (hp_pool + pd - 1) / pd;
				int md = m.atk - def_total();
				if (md < 0) {
					md = 0;
				}
				predicted = md * (rounds - 1);
			}
			d["damage_taken"] = predicted;
			push_log(zh("你还打不过") + zh(m.name) + zh("，先回去提升实力吧"));
			m_in_combat = prev_in_combat; // 打不过，撤销冻结
			return d;
		}
		push_log(zh("潮汐之心在胸口微微发烫，你咬牙冲了上去"));
	}

	// 进入战斗
	m_cb_monster_id = mon_id;
	m_cb_x = tx;
	m_cb_y = ty;
	// 怪物可能被打过又游走（带血量搬家），优先用它当前剩余 HP
	m_cb_hp = (mon_cell.monster_hp > 0) ? static_cast<int>(mon_cell.monster_hp) : m.hp;
	m_cb_rounds = 0;
	m_cb_dealt = 0;
	m_cb_taken = 0;
	m_cb_dead = false;
	m_cb_buff_mask = begin_buff_mask;
	// 实时战斗状态（第一百七十二改）：开局双方倒计时归零，
	// 也就是「第一刀立刻出手」—— 让玩家一点就有反馈，
	// 而不是干等 1/speed 秒，那种延迟会被当成卡顿。
	m_rt_player_cd = 0.0;
	m_rt_enemy_cd = 0.0;
	m_rt_elapsed = 0.0;
	m_rt_player_swings = 0;
	m_rt_enemy_swings = 0;
	m_rt_misses = 0;
	// 每场战斗从「全部就绪」开始：否则上一场剩的冷却会带进下一场，
	// 玩家看到的是「刚开打剑就在冷却」，那不好解释也不好测。
	book_reset_cooldowns();

	Dictionary d = make_result("combat_begin", true);
	d["monster"] = monster_dict(tx, ty);
	d["monster_hp"] = m_cb_hp;
	d["monster_max_hp"] = m.hp;
	return d;
}

Dictionary MagicGame::combat_strike() {
	clear_action_logs();

	if (!m_in_combat) {
		return make_result("none", false);
	}

	const mt::MonsterDef &m = mt::monster_table()[m_cb_monster_id];

	// ======================= 书页自动开火 =======================
	// 每回合开始时结算一次：冷却到期的物件立即生效，玩家不用点任何东西
	// —— 这正是「背包乱斗」与旧背包的根本差别（旧背包是手动 use_item）。
	//
	// ★ 书页为空时这一段什么都不做。这不是可有可无的好意：
	//   resolve_combat()（满血一次性结算，check_difficulty / autoplay 都依赖它）
	//   与「书页为空时逐回合掉血 == md * (rounds - 1)」这条等价性
	//   都建立在「回合里没有额外事件」之上。一旦无条件改写了伤害，
	//   等价性不再成立，而那种偏差会以「难度曲线悄悄变了」的形式浮现，
	//   极难归因。
	int tool_flat = 0;         // 追加到本刀的伤害（会被怪物 def 抵消一部分）
	bool tool_pierce = false;  // 骨刺长矛：本刀无视怪物防御
	int tool_heal = 0;         // >0 回这么多
	bool tool_full = false;    // 深海灵药：回满
	int tool_maxhp = 0;        // 蓝药水：上限 +N
	int tool_bomb = 0;         // 深海炸弹：立即削怪物 N 点血（可击杀）
	int tool_lifesteal = 0;    // 第六十一轮：金色起，本刀伤害的百分比回血
	Array fired_names;         // 给表现层：这一回合都触发了什么

	m_cb_rounds += 1;

	// 本回合消耗完耐久的物件，回合末统一摘下（循环里改数组会错位）
	int consumed[mt::BOOK_CELLS];
	int consumed_n = 0;

	for (int i = 0; i < m_book_used; ++i) {
		mt::BookPlacement &p = m_book[i];
		const mt::BookItemDef &bd = mt::book_def(p.id);
		// 耐久耗尽的空壳不再开火（它仍占格，这是摆错的代价）
		if (bd.durability > 0 && p.durability_left <= 0) {
			continue;
		}
		// 常驻件（宝石/重盾）与被动件（潮汐之心）没有冷却，不走这条线
		if (bd.cooldown <= 0) {
			continue;
		}
		if (p.cooldown_left > 0) {
			p.cooldown_left -= 1;
			continue;
		}

		bool fired = true;
		// ★ 第六十一轮：品级参与结算。
		//   * 额外伤害按 grade_atk_bonus 放大（白 = 100%，红 = 400%）
		//   * 紫色起自带破防（不必是长矛）
		//   * 金色起吸血（按本刀伤害的百分比，见下面的结算）
		//   注意这里把「表值」和「品级加成」分开算：表值仍是 book_table() 里那个数，
		//   品级只在这里作用于「本次开火」，不改写任何持久状态。
		const int eff_atk = mt::grade_atk_bonus(bd.atk_bonus, p.grade);
		if (mt::grade_has_pierce(p.grade)) {
			tool_pierce = true;
		}
		if (p.grade >= mt::GRADE_GOLD) {
			tool_lifesteal = mt::grade_lifesteal_pct(p.grade);
		}
		switch (p.id) {
			case mt::BOOK_SWORD:
			case mt::BOOK_DAGGER: {
				tool_flat += eff_atk;
			} break;
			case mt::BOOK_SPEAR: {
				tool_flat += eff_atk;
				tool_pierce = true;
			} break;
			case mt::BOOK_POTION_RED: {
				// ★ 第六十一轮：按比例。基准用「本回合结算后」的上限 ——
				//   同一回合若蓝药水也开火，它会先加上限（结算顺序 maxhp 在前），
				//   红药水该按加完的上限来算，否则玩家会看到「上限 3700 却只回 300」。
				// ★ 第六十二轮：再乘上**本件自己的品级倍率**。顺序是
				//   「先按比例算基准回复量，再乘品级」—— 不能反过来把上限先乘
				//   品级，不然一瓶绿药水会顺手把别人的回复量也放大。
				tool_heal += mt::grade_scaled_amount(mt::potion_red_heal(m_max_hp + tool_maxhp),
						mt::grade_or_white(p.grade));
			} break;
			case mt::BOOK_POTION_BLUE: {
				// ★ 第六十一轮：基准同样要排除药水自己的累计贡献，
				//   否则 8 瓶蓝药水 = 1.06^8 ≈ 1.59 倍复利（见 magic_game.h）。
				// ★ 第六十二轮：品级倍率加在**这一件的成长量**上。
				tool_maxhp += mt::grade_scaled_amount(
						mt::potion_blue_maxhp(potion_maxhp_base() + tool_maxhp),
						mt::grade_or_white(p.grade));
			} break;
			case mt::BOOK_ELIXIR: {
				tool_full = true;
			} break;
			case mt::BOOK_BOMB: {
				tool_bomb += mt::bomb_damage_graded(static_cast<int>(m.hp), p.grade);
			} break;
			default: {
				fired = false;
			} break;
		}
		if (!fired) {
			continue;
		}
		fired_names.append(zh(bd.name));
		// 开火后进入冷却。写成 cd-1 是因为本回合已经消耗了这一次：
		// 冷却 3 的物件应该在 1/4/7 回合开火，不是 1/3/5。
		// ★ 第六十一轮：用的是**按品级算过**的冷却（紫/金各 -1，红 -2）。
		const int eff_cd = mt::grade_cooldown(bd.cooldown, p.grade);
		p.cooldown_left = (eff_cd > 1) ? (eff_cd - 1) : 0;
		if (bd.durability > 0) {
			p.durability_left -= 1;
			if (p.durability_left <= 0) {
				consumed[consumed_n] = i;
				consumed_n += 1;
			}
		}
	}

	// 药水先结算：能救命的要在挨打之前生效
	if (tool_maxhp > 0) {
		m_max_hp += tool_maxhp;
		m_hp += tool_maxhp;
	}
	if (tool_full) {
		m_hp = m_max_hp;
	} else if (tool_heal > 0) {
		m_hp += tool_heal;
		if (m_hp > m_max_hp) {
			m_hp = m_max_hp;
		}
	}
	// 炸弹立即削血：可以击杀（击杀后本回合不再挨打）
	if (tool_bomb > 0) {
		const int cur = (m_cb_hp > 0) ? m_cb_hp : static_cast<int>(m.hp);
		const int rest = cur - tool_bomb;
		m_cb_hp = (rest > 0) ? rest : 0;
	}

	// ---- 我方一击
	int my_dmg = 0;
	bool killed = (m_cb_hp <= 0);
	if (!killed) {
		// 长矛那一刀不扣怪物防御（破防），其余刀照旧走 atk - def
		my_dmg = tool_pierce ? atk_total() : (atk_total() - m.def);
		if (my_dmg < 1) {
			my_dmg = 1; // 已经能打（begin_combat 判定过），兜底至少 1
		}
		my_dmg += tool_flat;
		m_cb_hp -= my_dmg;
		if (m_cb_hp < 0) {
			m_cb_hp = 0;
		}
		m_cb_dealt += my_dmg;
		// ★ 第六十一轮：吸血（金色起）。按**本刀实际造成的伤害**取比例，
		//   而不是固定值 —— 固定值到了后期会变成「一点用都没有」。
		//   放在敌方反击之前，所以这一刀的吸血能救命（这是它存在的意义）。
		if (tool_lifesteal > 0) {
			const int steal = (my_dmg * tool_lifesteal) / 100;
			if (steal > 0) {
				m_hp += steal;
				if (m_hp > m_max_hp) {
					m_hp = m_max_hp;
				}
			}
		}
		killed = (m_cb_hp <= 0);
	}

	int enemy_dmg = 0;
	// 本刀开始时是否处于无敌（潮汐之心救回来的那一回合）
	// 先记下来，结束时递减，保证「恰好挡住一次」
	const bool was_invincible = (m_invincible_turns > 0);

	if (!killed) {
		// ---- 敌方反击
		enemy_dmg = m.atk - def_total();
		if (enemy_dmg < 0) {
			enemy_dmg = 0;
		}
		// 潮汐之心救回来后的 1 回合无敌：这一击完全免伤
		if (m_invincible_turns > 0) {
			enemy_dmg = 0;
		}
		if (enemy_dmg > 0) {
			m_hp -= enemy_dmg;
			m_cb_taken += enemy_dmg;
			if (m_hp <= 0) {
				m_hp = 0;
				// 潮汐之心（被动）：致死时自动消耗，改为回满血 + 1 回合无敌
				if (try_revive()) {
					m_cb_taken -= enemy_dmg; // 这一击实际没造成伤害
					enemy_dmg = 0;
				}
			}
		}
	}

	// 无敌只挡一刀（「1 回合」= 一次敌方行动）
	if (was_invincible && m_invincible_turns > 0) {
		m_invincible_turns -= 1;
	}

	// 耐久用尽的摘下来（倒序，避免下标错位）
	for (int k = consumed_n - 1; k >= 0; --k) {
		book_remove_at(consumed[k]);
	}

	Dictionary d = make_result("combat_strike", true);
	d["monster"] = monster_dict(m_cb_x, m_cb_y);
	d["monster_hp"] = m_cb_hp;
	d["monster_max_hp"] = m.hp;
	d["my_damage"] = my_dmg;
	d["tool_flat"] = tool_flat;
	d["tool_bomb"] = tool_bomb;
	d["tool_pierce"] = tool_pierce;
	d["tool_heal"] = tool_full ? -1 : tool_heal;
	d["fired"] = fired_names;
	d["enemy_damage"] = enemy_dmg;
	d["killed"] = killed;
	d["rounds"] = m_cb_rounds;
	d["damage_dealt"] = m_cb_dealt;
	d["damage_taken"] = m_cb_taken;
	d["hp"] = m_hp;
	return d;
}

Dictionary MagicGame::end_combat() {
	clear_action_logs();

	if (!m_in_combat) {
		return make_result("none", false);
	}

	const mt::MonsterDef &m = mt::monster_table()[m_cb_monster_id];
	const int tx = m_cb_x;
	const int ty = m_cb_y;
	const bool dead = m_cb_dead || m_cb_hp <= 0;

	m_in_combat = false;
	// 战斗结束也清零：下一场从「全部就绪」开始
	book_reset_cooldowns();

	// 打输了：先给潮汐之心一次机会，救不回来才 game_over
	if (m_hp <= 0 && try_revive()) {
		// 复活成功，战斗结束但怪物还在——玩家原地喘口气
		push_log(zh("你在") + zh(m.name) + zh("的猛击下失去了意识，又被潮汐之心拉了回来"));
		Dictionary d = make_result("none", false);
		d["monster"] = monster_dict(tx, ty);
		d["damage_taken"] = m_cb_taken;
		return d;
	}
	if (m_hp <= 0) {
		m_in_combat = false;
		push_log(zh("你被") + zh(m.name) + zh("击倒了……"));
		Dictionary d = make_result("game_over", true);
		d["monster"] = monster_dict(tx, ty);
		d["damage_taken"] = m_cb_taken;
		return d;
	}

	if (!dead) {
		// 中途放弃：怪物还在，玩家不动
		return make_result("none", false);
	}

	// ---- 胜利收尾：给奖励 + 清格 + 走进去
	m_gold += m.gold;
	const int from_x = m_px;
	const int from_y = m_py;

	mt::Cell &cell = cell_at(tx, ty);
	cell.type = mt::TILE_EMPTY;
	cell.monster_id = -1;
	m_px = tx;
	m_py = ty;

	if (mt::monster_is_boss(m_cb_monster_id)) {
		const int left = level_bosses_alive(m_floor);
		if (left <= 0) {
			push_log(zh(m.name) + zh("倒下了！前路已经开启"));
		} else {
			push_log(zh(m.name) + zh("倒下了，但还有 ") + num(left) + zh(" 只守关 BOSS"));
		}
	}

	const int levels = apply_exp(m.exp);
	push_log(zh("击败了") + zh(m.name) + zh("，损失 ") + num(m_cb_taken) +
			zh(" HP，获得 ") + num(m.gold) + zh(" 金币、") + num(m.exp) + zh(" 经验"));

	Dictionary d = make_result("combat", true);
	d["damage_taken"] = m_cb_taken;
	d["monster"] = monster_dict(tx, ty);
	d["killed"] = true;
	d["exp_gain"] = m.exp;
	d["gold_gain"] = m.gold;
	d["levels_gained"] = levels;
	d["rounds"] = m_cb_rounds;
	d["from"] = Vector2i(from_x, from_y);
	d["to"] = Vector2i(tx, ty);
	// 显式告诉表现层"哪一格被清空了"，避免它用自己记的旧坐标去刷新
	d["cleared_x"] = tx;
	d["cleared_y"] = ty;
	// ★ 第六十一轮：击杀怪物可能掉升阶材料。空字典表示这次没掉。
	//   ⚠️ 这段必须放在**这条**收尾路径里。早先它写在 fight_at() —— 那个函数
	//   没有任何调用者（真正的战斗是 begin_combat/combat_strike/end_combat 三段），
	//   于是「每 3 只掉一颗」在游戏里从来没触发过，而单测 fight_at 却能过。
	const Dictionary drop = roll_material_drop();
	if (!drop.is_empty()) {
		d["material_drop"] = drop;
	}
	return d;
}

Dictionary MagicGame::get_combat_state() const {
	Dictionary d;
	if (!m_in_combat) {
		return d;
	}
	const mt::MonsterDef &m = mt::monster_table()[m_cb_monster_id];
	d["monster_id"] = m_cb_monster_id;
	d["name"] = zh(m.name);
	d["sprite"] = zh(m.sprite);
	d["x"] = m_cb_x;
	d["y"] = m_cb_y;
	d["monster_hp"] = m_cb_hp;
	d["monster_max_hp"] = m.hp;
	d["rounds"] = m_cb_rounds;
	d["damage_dealt"] = m_cb_dealt;
	d["damage_taken"] = m_cb_taken;
	d["dead"] = m_cb_dead;
	return d;
}

// ============================================================================
//  怪物 AI —— 游走 + 主动攻击
//
//  规则（经典 ARPG 式魔塔）：
//    · 每推进一个"怪物回合"，本层所有怪物各行动一次
//    · 若怪物与玩家四向相邻 → 主动攻击玩家（玩家掉血），不移动
//    · 否则按确定性伪随机决定是否游走一格（走入空地/道具格）
//      走入道具格时把道具"吃掉"（道具消失，怪物占位）
//    · 怪物不会走进墙/门/楼梯/出口/其他怪物/玩家格
//    · 塔主(BOSS)不游走，但会攻击
//    · 怪物剩余 HP 随移动一起搬家，不会因移动回满血
// ============================================================================
void MagicGame::set_monster_ai_enabled(bool enabled) {
	m_ai_enabled = enabled;
}

bool MagicGame::is_monster_ai_enabled() const {
	return m_ai_enabled;
}

uint32_t MagicGame::ai_hash(uint32_t x, uint32_t y, uint32_t tick) const {
	// 简单整数混淆，保证同一 (x,y,tick) 永远得到同一个值 —— 可复现、可测试
	uint32_t h = x * 374761393u + y * 668265263u + tick * 2246822519u;
	h ^= h >> 13;
	h *= 1274126177u;
	h ^= h >> 16;
	return h;
}

bool MagicGame::monster_can_enter(int x, int y) const {
	if (!in_bounds(x, y)) {
		return false;
	}
	// 不能踩玩家
	if (x == m_px && y == m_py) {
		return false;
	}
	const mt::Cell &c = cell_at(x, y);
	switch (c.type) {
		case mt::TILE_EMPTY:
		// 道具类：怪物可以走过去并吃掉
		case mt::TILE_KEY_YELLOW:
		case mt::TILE_KEY_BLUE:
		case mt::TILE_KEY_RED:
		case mt::TILE_POTION_RED:
		case mt::TILE_POTION_BLUE:
		case mt::TILE_GEM_RED:
		case mt::TILE_GEM_BLUE:
		case mt::TILE_GOLD:
		case mt::TILE_SWORD:
		case mt::TILE_SHIELD:
		case mt::TILE_DAGGER:
		case mt::TILE_SPEAR:
		case mt::TILE_ELIXIR:
		case mt::TILE_BOMB:
		case mt::TILE_REVIVE:
		case mt::TILE_SCROLL_TP:
		case mt::TILE_ORB_ATK:
		case mt::TILE_ORB_DEF:
			return true;
		default:
			return false; // 墙/门/楼梯/出口/怪物/NPC/商店 都不走
	}
}

bool MagicGame::player_adjacent(int x, int y) const {
	const int dx = x - m_px;
	const int dy = y - m_py;
	return (abs(dx) + abs(dy)) == 1;
}

int MagicGame::monster_hit_player(int monster_id) {
	const mt::MonsterDef &m = mt::monster_table()[monster_id];
	int dmg = m.atk - def_total();
	if (dmg < 0) {
		dmg = 0;
	}
	// 潮汐之心救回来后的 1 回合无敌：完全免伤
	if (m_invincible_turns > 0) {
		push_log(zh("潮汐之心的余波护住了你，") + zh(m.name) + zh("的攻击被弹开"));
		return 0;
	}
	if (dmg > 0) {
		m_hp -= dmg;
		if (m_hp <= 0) {
			m_hp = 0;
			// 潮汐之心（被动）：致死时自动消耗，改为回满血 + 1 回合无敌
			if (try_revive()) {
				dmg = 0; // 这一击实际没造成伤害
			}
		}
	}
	return dmg;
}

Dictionary MagicGame::monster_turn() {
	Array events;
	bool over = false;
	clear_action_logs();

	Dictionary out;
	if (!m_ai_enabled || m_victory || is_game_over() || m_in_combat) {
		out["events"] = events;
		out["game_over"] = false;
		out["log"] = m_action_logs;
		return out;
	}

	m_ai_tick += 1;

	// 快照本回合开始时的无敌状态。
	// 1 回合无敌必须在「下一回合」才能真正挡住攻击——因为复活是发生在本次
	// 怪物循环中途的，若用循环末尾的实时值去递减，刚设的 1 会当场被减掉。
	const int invincible_at_turn_start = m_invincible_turns;

	// 收集本层所有怪物（固定顺序，保证确定性）
	struct Entry {
		int x;
		int y;
		int id;
		int hp;
	};
	std::vector<Entry> mons;
	const mt::Cell *row_ptr = &m_grid[m_floor - 1][0][0];
	for (int y = 0; y < mt::MAP_H; ++y) {
		for (int x = 0; x < mt::MAP_W; ++x) {
			const mt::Cell &c = row_ptr[y * mt::MAP_W + x];
			if (c.type == mt::TILE_MONSTER && mt::monster_id_valid(c.monster_id)) {
				mons.push_back({ x, y, c.monster_id, c.monster_hp });
			}
		}
	}

	const int dirs[4][2] = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } };

	for (const Entry &e : mons) {
		// 这只怪物可能在之前的循环里被"挤位"挪走了，重新确认它还在原位
		mt::Cell &src = cell_at(e.x, e.y);
		if (src.type != mt::TILE_MONSTER || src.monster_id != e.id) {
			continue;
		}

		// ---- 1) 相邻 -> 主动攻击玩家
		if (player_adjacent(e.x, e.y)) {
			const int dmg = monster_hit_player(e.id);
			const mt::MonsterDef &md = mt::monster_table()[e.id];
			if (dmg > 0) {
				push_log(zh(md.name) + zh("攻击了你，损失 ") + num(dmg) + zh(" HP"));
			} else {
				push_log(zh(md.name) + zh("扑了过来，但被你弹开（未受伤）"));
			}
			Dictionary ev;
			ev["kind"] = zh("attack");
			ev["monster_id"] = e.id;
			ev["sprite"] = zh(md.sprite);
			ev["name"] = zh(md.name);
			ev["x"] = e.x;
			ev["y"] = e.y;
			ev["damage"] = dmg;
			events.push_back(ev);

			if (m_hp <= 0) {
				over = true;
				break;
			}
			continue;
		}

		// ---- 2) 否则沿**固定巡逻路线**走一格
		// 怪物不追玩家：它只沿着自己那条路线来回走，撞墙就调头。
		// 这样行为可预测（玩家能算路线），也符合"固定路线游走"的要求。
		if (mt::monster_is_boss(e.id)) {
			continue; // BOSS 守着不动（24 个 BOSS 一律不游走，但一样会打）
		}
		// 哨兵怪：站着不动、只守点（第五十五轮）。
		// 它必须在「相邻就攻击」那个分支**之后**判断 —— 也就是说哨兵一样会打
		// 走进它身边的玩家，只是自己不会走开。这正是「守门」想要的语义：
		// 玩家不能绕，只能打或者不打。
		if (src.sentry) {
			continue;
		}

		// 巡逻方向存在格子上，随怪物一起搬家
		uint8_t pdir = src.patrol_dir;
		bool pback = src.patrol_back;
		const int step_dir = ((int)pdir + (pback ? 2 : 0)) % 4;

		const int n0x = e.x + dirs[step_dir][0];
		const int n0y = e.y + dirs[step_dir][1];

		int nx;
		int ny;
		bool reversed = pback;

		if (monster_can_enter(n0x, n0y)) {
			nx = n0x;
			ny = n0y;
		} else {
			// 撞墙/被挡：掉头走反方向
			reversed = !pback;
			const int step_dir2 = ((int)pdir + (reversed ? 2 : 0)) % 4;
			const int n1x = e.x + dirs[step_dir2][0];
			const int n1y = e.y + dirs[step_dir2][1];
			if (!monster_can_enter(n1x, n1y)) {
				// 两头都被挡：原地不动（角落里的怪物）
				continue;
			}
			nx = n1x;
			ny = n1y;
		}

		// 搬家：把怪物（连同剩余 HP 和巡逻状态）挪到新格，原格清空
		mt::Cell &dst = cell_at(nx, ny);
		const uint8_t eaten = dst.type; // 吃掉的道具类型（用于日志）
		dst.type = mt::TILE_MONSTER;
		dst.monster_id = e.id;
		dst.monster_hp = e.hp;
		dst.patrol_dir = pdir;
		dst.patrol_back = reversed;
		dst.sentry = false; // 会走的怪的搬家终点一定不是哨兵位（哨兵自己 from 不走这里）
		src.type = mt::TILE_EMPTY;
		src.monster_id = -1;
		src.monster_hp = 0;
		src.patrol_dir = 0;
		src.patrol_back = false;
		src.sentry = false;

		Dictionary ev;
		ev["kind"] = zh("move");
		ev["monster_id"] = e.id;
		ev["sprite"] = zh(mt::monster_table()[e.id].sprite);
		ev["name"] = zh(mt::monster_table()[e.id].name);
		ev["from_x"] = e.x;
		ev["from_y"] = e.y;
		ev["x"] = nx;
		ev["y"] = ny;
		if (eaten != mt::TILE_EMPTY) {
			ev["ate"] = true;
		}
		events.push_back(ev);
	}

	out["events"] = events;
	out["game_over"] = over;
	out["log"] = m_action_logs;
	if (over) {
		push_log(zh("你被怪物击倒了……"));
		out["log"] = m_action_logs;
	} else if (invincible_at_turn_start > 0 && m_invincible_turns > 0) {
		// 只有「本回合开始时就已经有无敌」才递减。
		// 本回合中途因潮汐之心复活而新获得的无敌，留到下一回合完整生效。
		m_invincible_turns -= 1;
	}
	return out;
}


// ============================================================================
//  切层
// ============================================================================
	Dictionary MagicGame::change_floor(bool up) {
	const int from_floor = m_floor;
	if (up) {
		if (m_floor >= mt::MAX_FLOOR) {
			push_log(zh("这里已经是塔顶了"));
			return make_result("none", false);
		}
		m_floor += 1;
	} else {
		if (m_floor <= 1) {
			push_log(zh("这里已经是塔底了"));
			return make_result("none", false);
		}
		m_floor -= 1;
	}

	// 上楼：落到新楼层的"下楼"格；下楼：落到旧楼层的"上楼"格（新楼层视角看是上楼格）
	place_on_floor_entry(m_floor, up);
	push_log(zh("来到了第 ") + num(m_floor) + zh(" 层"));

	Dictionary d = make_result("stairs", true);
	d["dir"] = up ? zh("up") : zh("down");
	d["from_floor"] = from_floor;
	d["to_floor"] = m_floor;
	return d;
}

// ============================================================================
//  移动（契约 §3 / §8）
// ============================================================================
Dictionary MagicGame::try_move(int dx, int dy) {
	clear_action_logs();

	// 游戏已结束 / 已通关时不再接受移动
	if (m_victory || is_game_over()) {
		return make_result("none", false);
	}

	// 只允许四向单步
	if (dx < -1 || dx > 1 || dy < -1 || dy > 1 || (dx == 0 && dy == 0)) {
		return make_result("none", false);
	}
	if (dx != 0 && dy != 0) {
		// 斜向不支持
		return make_result("none", false);
	}

	// 朝向总是跟着输入更新，即使撞墙（表现层需要转身动画）
	m_fx = dx;
	m_fy = dy;

	const int tx = m_px + dx;
	const int ty = m_py + dy;
	const int from_x = m_px;
	const int from_y = m_py;

	// 地图外 = 撞墙
	if (!in_bounds(tx, ty)) {
		return make_result("blocked", false);
	}

	const mt::Cell &cell = cell_at(tx, ty);

	// 墙
	if (cell.type == mt::TILE_WALL) {
		return make_result("blocked", false);
	}

	// ★ 第八十七改：**宝箱** —— 踩上去即开，原地变空地。
	//
	//   设计上"未开的宝箱"不可穿过（player 停在外面），开完才是空地。
	//   这样玩家能看见"这里有东西还没拿"，而不是走过去才发现。
	if (cell.type == mt::TILE_CHEST) {
		// ★ 第九十改：**直接结算**，不再二次调用 `step_onto`。
		//
		//   原来把格子改成 TILE_GOLD 再 `return step_onto(tx, ty)` ——
		//   实测宝箱开了、格子清了，但一件东西都没给（`step_onto` 空转）。
		//   连调多次加数量更脆。这里按 reward_tile 逐类直接加。
		int reward_tile = mt::TILE_POTION_RED;
		int reward_count = 1;
		roll_chest_reward(m_floor, reward_tile, reward_count);
		// ★ 第九十二改：**满血时别给红药水**（会被 min() 夹掉，等于白开）。
		//
		//   实测：满血 1000/1000 开箱 → 给红药水 → hp 还是 1000。
		//   真实玩家也会遇到，不是探针的问题。经典魔塔的宝箱不会这样浪费。
		//
		//   换成金币（永远有用）。蓝药水加的是**上限**，满血也不浪费，保留。
		if (reward_tile == mt::TILE_POTION_RED && m_hp >= m_max_hp) {
			reward_tile = mt::TILE_GOLD;
		}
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
		// ★ 第一百一十七改：**必须移动玩家**。
		//
		//   漏了这两行的后果：格子开了、玩家没动，而表现层 `_play_chest()`
		//   里有 `set_player_cell(cell, true)` —— 于是**视觉位置和逻辑位置差一格**。
		//   玩家画面上站在箱子格，逻辑上还站在前一格，
		//   下一次移动触发的是"面前那格"，他标出的位置就对不上了。
		//   （用户：「我刚才标记处拾取…怎么提示拾取宝箱黄钥匙？」）
		//
		//   对照 `pickup` / `bag_moved` 分支，它们都有这两行 —— 宝箱是漏的。
		m_px = tx;
		m_py = ty;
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
	}

	// ★ 暗墙**不能再靠走路撞碎**（第一百七十一改）。
	//
	//   用户要求：「暗墙做个裂缝，通过攻击可以打碎，然后可以进去」。
	//   旧行为是走到墙边碰一下就消失 —— 玩家根本不知道那里有东西，
	//   等于随机中奖。现在改成两个阶段：
	//     1) 墙上有可见裂缝（表现层按 TILE_FAKE_WALL 画裂纹），玩家能看出「这面墙不一样」；
	//     2) 必须**主动攻击**（朝它攻击 / 点它）才碎，见 begin_combat()。
	//   于是走路走到裂缝墙前面会被正常挡住，只有攻击才会破：
	//   这正是「可发现的秘密」而不是「撞大运」。
	if (cell.type == mt::TILE_FAKE_WALL) {
		Dictionary d = make_result("blocked", false);
		d["blocked_by"] = zh("cracked_wall");
		push_log(zh("这面墙上有裂缝，也许打得碎？"));
		return d;
	}

	// 怪物：**走路不会自动开战**，玩家会被挡住。
	// 只有表现层用鼠标左键点怪物（走 begin_combat 那条路）才真正攻击。
	// 这样「走到怪物旁边」是安全的，不会误触发一场必输的战斗。
	if (cell.type == mt::TILE_MONSTER) {
		Dictionary d = make_result("blocked", false);
		d["blocked_by"] = zh("monster");
		return d;
	}

	// NPC / 商店：撞上去不移动，需要用 interact()
	if (cell.type == mt::TILE_NPC) {
		Dictionary d = make_result("npc", true);
		d["text"] = zh(npc_line(m_floor));
		push_log(zh(npc_line(m_floor)));
		return d;
	}
	if (cell.type == mt::TILE_SHOP) {
		m_shop_open = true;
		// 每次进店都重新抽一批上架（同一次进店期间保持稳定）。
		roll_shop_offers();
		push_log(zh("商店老板：用金币换点实力吧。"));
		Dictionary d = make_result("shop_open", true);
		d["shop"] = shop_dict();
		return d;
	}

	// 其余：门 / 道具 / 楼梯 / 出口
	Dictionary result = step_onto(tx, ty);

	// 给"移动"类结果补上 from / to
	const String type = result.get("type", String());
	if (type == zh("move")) {
		result["from"] = Vector2i(from_x, from_y);
		result["to"] = Vector2i(m_px, m_py);
	} else if (type == zh("pickup") || type == zh("door") || type == zh("bag_moved")
			|| type == zh("mechanism")) {
		result["from"] = Vector2i(from_x, from_y);
		result["to"] = Vector2i(m_px, m_py);
	}

	// 动作后可能因升级等改变 stats，统一刷新一次
	result["stats"] = stats_dict();
	return result;
}

// ============================================================================
//  交互（契约 §3）：与面前格子交互
// ============================================================================
Dictionary MagicGame::interact() {
	clear_action_logs();
	if (m_victory || is_game_over()) {
		return make_result("none", false);
	}

	const int tx = m_px + m_fx;
	const int ty = m_py + m_fy;
	if (!in_bounds(tx, ty)) {
		return make_result("none", false);
	}

	const mt::Cell &cell = cell_at(tx, ty);

	if (cell.type == mt::TILE_NPC) {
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
	}

	if (cell.type == mt::TILE_SHOP) {
		m_shop_open = true;
		// 每次进店都重新抽一批上架（同一次进店期间保持稳定）。
		roll_shop_offers();
		push_log(zh("商店老板：用金币换点实力吧。"));
		Dictionary d = make_result("shop_open", true);
		d["shop"] = shop_dict();
		return d;
	}

	// 面前没有可交互对象
	return make_result("none", false);
}

// ============================================================================
//  商店购买（契约 §7 / §8）
// ============================================================================
void MagicGame::apply_shop_effect(const mt::ShopItemDef &item) {
	switch (item.kind) {
		case mt::SHOP_HP: {
			const int before = m_hp;
			m_hp += item.amount;
			if (m_hp > m_max_hp) {
				m_hp = m_max_hp;
			}
			push_log(zh("购买了") + zh(item.name) + zh("，恢复 ") + num(m_hp - before) + zh(" HP"));
			break;
		}
		case mt::SHOP_MAXHP: {
			m_max_hp += item.amount;
			m_hp += item.amount;
			push_log(zh("购买了") + zh(item.name) + zh("，生命上限 +") + num(item.amount));
			break;
		}
		case mt::SHOP_ATK: {
			m_atk += item.amount;
			push_log(zh("购买了") + zh(item.name) + zh("，攻击 +") + num(item.amount));
			break;
		}
		case mt::SHOP_DEF: {
			m_def += item.amount;
			push_log(zh("购买了") + zh(item.name) + zh("，防御 +") + num(item.amount));
			break;
		}
		case mt::SHOP_KEY_YELLOW: {
			m_key_yellow += item.amount;
			push_log(zh("购买了") + zh(item.name));
			break;
		}
		case mt::SHOP_KEY_BLUE: {
			m_key_blue += item.amount;
			push_log(zh("购买了") + zh(item.name));
			break;
		}
		case mt::SHOP_KEY_RED: {
			m_key_red += item.amount;
			push_log(zh("购买了") + zh(item.name));
			break;
		}
		default:
			break;
	}
}

Dictionary MagicGame::buy_shop_item(int index) {
	clear_action_logs();

	const mt::ShopItemDef *item = offer_item(index);
	if (item == nullptr) {
		push_log(zh("没有这件商品"));
		Dictionary d = make_result("shop_fail", false);
		d["index"] = index;
		return d;
	}

	if (m_gold < item->cost) {
		push_log(zh("金币不足"));
		Dictionary d = make_result("shop_fail", false);
		d["index"] = index;
		return d;
	}

	// ---- 物品类商品：先进背包再扣钱（契约 BAG_SPEC §5）----
	// 背包满时必须**不扣金币**直接失败，否则玩家的钱被吞了却什么都没拿到。
	const int pool_idx = offer_pool_index(index);
	const int item_id = (pool_idx >= 0) ? mt::shop_pool_item_id(pool_idx) : mt::ITEM_NONE;
	if (item_id != mt::ITEM_NONE) {
		if (!bag_add(item_id, 1)) {
			push_log(zh("背包已满，买不了") + zh(item->name));
			Dictionary d = make_result("shop_fail", false);
			d["index"] = index;
			d["reason"] = zh("背包已满");
			return d;
		}
		m_gold -= item->cost;
		push_log(zh("购买了") + zh(item->name) + zh("，收进了背包"));
		Dictionary d = make_result("shop_buy", true);
		d["index"] = index;
		d["item_name"] = zh(item->name);
		d["item_id"] = item_id;
		return d;
	}

	// ---- 即时类商品：保持立刻生效（钥匙 / 深海珍珠 / 塔灵祝福）----
	m_gold -= item->cost;
	apply_shop_effect(*item);

	Dictionary d = make_result("shop_buy", true);
	d["index"] = index;
	d["item_name"] = zh(item->name);
	return d;
}

Dictionary MagicGame::refresh_shop() {
	clear_action_logs();

	if (m_gold < mt::SHOP_REFRESH_COST) {
		push_log(zh("金币不足，刷新需要 ") + num(mt::SHOP_REFRESH_COST) + zh(" 金币"));
		Dictionary d = make_result("shop_fail", false);
		d["index"] = -1;
		d["reason"] = zh("gold");
		return d;
	}

	m_gold -= mt::SHOP_REFRESH_COST;
	roll_shop_offers();
	push_log(zh("花 ") + num(mt::SHOP_REFRESH_COST) + zh(" 金币刷新了货架"));

	Dictionary d = make_result("shop_refresh", true);
	d["shop"] = shop_dict();
	return d;
}

// ============================================================================
//  背包（契约 docs/BAG_SPEC.md）
//
//  设计要点：
//   * 紧凑数组：m_bag[0..m_bag_used-1] 是有效格子，删格时后面的整体前移。
//     这样表现层拿到的 index 永远是 0..count-1 的连续下标，不会出现空洞。
//   * 同 id 最多堆 BAG_STACK_MAX 件，满了就用新格子。
//   * 可用性（usable / usable_reason）**只在这里判定**，
//     表现层一律读 get_bag_info() 的字段，不得复制规则。
// ============================================================================
Dictionary MagicGame::bag_dict() const {
	Array items;
	for (int i = 0; i < m_bag_used; ++i) {
		const mt::BagSlot &slot = m_bag[i];
		const mt::ItemDef &def = mt::item_def(slot.id);
		String reason;
		const bool usable = item_usable(i, reason);
		Dictionary entry;
		entry["index"] = i;
		entry["id"] = slot.id;
		entry["count"] = slot.count;
		entry["name"] = zh(def.name);
		entry["sprite"] = zh(def.sprite);
		entry["desc"] = zh(def.desc);
		entry["usable"] = usable;
		entry["usable_reason"] = reason;
		// ★ 第六十一轮：品级。非可升级道具恒 0（GRADE_NONE），表现层据此决定
		//   「要不要画品级边框」—— 不该让 UI 自己判 item 是不是武器。
		// ★ 第六十二轮：药水也能带品级了（重复合成来的），所以这里改问
		//   mt::item_gradeable，而不是 book_is_weapon —— 否则绿药水会被
		//   UI 画成白级（数值却是绿的），玩家看到的是自相矛盾的信息。
		entry["grade"] = slot.grade;
		entry["grade_name"] = zh(mt::grade_name(slot.grade));
		entry["grade_color"] = String::utf8(mt::grade_color(slot.grade));
		entry["is_weapon"] = mt::book_is_weapon(mt::item_to_book_id(slot.id));
		// ★ 第六十二轮：拖一块升阶材料到它上面能不能升阶。
		//   ⚠️ 判据必须与 upgrade_book_item() 同源（mt::book_upgradable），
		//   **不能**是 is_weapon —— 珊瑚重盾可升阶但不是武器（book_is_weapon
		//   刻意没把 BOOK_SHIELD 算进去，它还被别处用着）。界面若拿
		//   is_weapon 当升阶判据，就会把「材料拖到重盾上」自己拦掉，
		//   玩家永远升不了防具，而且没有任何报错 —— 与第六十一轮
		//   「材料显示成空」同款故障（判据写在了错误的层）。
		//   语义：只回答「这件东西属不属于可升阶类别」，红级装备也给 true，
		//   真升不了时由 upgrade_book_item() 的「已经是最高品级」兜底出 toast。
		entry["can_upgrade"] = mt::book_upgradable(mt::item_to_book_id(slot.id));
		// ★ 第六十二轮：合成相关的判据一律由 C++ 给出，表现层不许自己
		//   写 `item_id == 1 || item_id == 2` —— 那样产品一旦把灵药也纳入
		//   重复合成，界面就会悄悄不认它且没有任何报错（第六十一轮
		//   「材料显示成空」同款故障：判据写在了错误的层）。
		//   拖拽的起点永远在袋子这一侧取数据，所以这里两个字段都要给。
		entry["is_potion"] = mt::item_mergeable(slot.id);
		entry["can_merge"] = mt::item_mergeable(slot.id) && !mt::grade_capped(slot.grade);
		items.push_back(entry);
	}
	Dictionary d;
	d["cap"] = mt::BAG_CAP;
	d["count"] = m_bag_used;
	d["items"] = items;
	return d;
}

int MagicGame::bag_find_stackable(int item_id, int grade) const {
	if (!mt::item_id_valid(item_id)) {
		return -1;
	}
	for (int i = 0; i < m_bag_used; ++i) {
		if (m_bag[i].id == item_id && m_bag[i].grade == grade && m_bag[i].count < mt::BAG_STACK_MAX) {
			return i;
		}
	}
	return -1;
}

int MagicGame::bag_find_empty() const {
	return (m_bag_used < mt::BAG_CAP) ? m_bag_used : -1;
}

bool MagicGame::bag_add(int item_id, int count, int *out_slot, int grade) {
	if (!mt::item_id_valid(item_id) || count <= 0) {
		return false;
	}
	// ★ 第六十一轮：入包是所有武器的唯一入口（地图拾取 / 商店购买 / 书页取下），
	//   所以品级归一化放在这里一处，别让三条路各写一遍。
	//   * 不可升级道具：grade 恒 0（GRADE_NONE），下面才判得清「要不要画品级边框」
	//   * 可升级道具（武器/防具/红蓝药水）：没写品级时给白级。**绝不能留 0** ——
	//     grade_atk_bonus 对 GRADE_NONE 返回 0，一把从地图上捡的白剑会当场
	//     变成零加成；第六十二轮起药水同理（白药水回复量会被算成 0）。
	//   * 越界值：退回白级，不留非法值进存档。
	if (mt::item_gradeable(item_id)) {
		if (!mt::grade_valid(grade)) {
			grade = static_cast<int>(mt::GRADE_WHITE);
		}
	} else {
		grade = 0;
	}
	// 先尝试堆进已有的同类格子，再考虑开新格
	int remain = count;
	int last_slot = -1;
	while (remain > 0) {
		int target = bag_find_stackable(item_id, grade);
		if (target < 0) {
			target = bag_find_empty();
		}
		if (target < 0) {
			// 放不下：把这次已经放进去的也回滚，保证「要么全进、要么全不进」
			if (last_slot >= 0) {
				// 回滚量 = 本次实际放进去的件数
				const int placed = count - remain;
				m_bag[last_slot].count -= placed;
				if (m_bag[last_slot].count <= 0) {
					bag_remove_at(last_slot);
				}
			}
			refresh_passive_flags();
			return false;
		}
		if (target == m_bag_used) {
			// 新开一格
			m_bag[target].id = item_id;
			m_bag[target].count = 0;
			m_bag[target].grade = grade;
			m_bag_used += 1;
		}
		const int space = mt::BAG_STACK_MAX - m_bag[target].count;
		const int put = (remain < space) ? remain : space;
		m_bag[target].count += put;
		remain -= put;
		last_slot = target;
	}
	refresh_passive_flags();
	if (out_slot != nullptr) {
		*out_slot = last_slot;
	}
	return true;
}

void MagicGame::bag_remove_at(int index) {
	if (index < 0 || index >= m_bag_used) {
		return;
	}
	for (int i = index; i < m_bag_used - 1; ++i) {
		m_bag[i] = m_bag[i + 1];
	}
	m_bag_used -= 1;
	m_bag[m_bag_used].id = mt::ITEM_NONE;
	m_bag[m_bag_used].count = 0;
	m_bag[m_bag_used].grade = 0;
	refresh_passive_flags();
}

void MagicGame::refresh_passive_flags() {
	m_revive_armed = false;
	// 背包里的（还没摆上书页的）
	for (int i = 0; i < m_bag_used; ++i) {
		if (m_bag[i].id == mt::ITEM_REVIVE && m_bag[i].count > 0) {
			m_revive_armed = true;
			return;
		}
	}
	// 书页上的。★ 书页上的潮汐之心也是「带着的」：
	// 只认背包会让玩家把它摆上书页之后反而失去复活能力，
	// 而界面上明明显示它就在那儿 —— 这是最容易被当成「偶发 bug」的那类错。
	for (int i = 0; i < m_book_used; ++i) {
		if (m_book[i].id == mt::BOOK_TIDE_HEART && m_book[i].durability_left > 0) {
			m_revive_armed = true;
			return;
		}
	}
}

// ============================================================================
//  书页（契约 docs/BOOK_SPEC.md）
//
//  与背包的三点本质差别，写在这里免得后来者按背包的思路把它改坏：
//   · 空间：背包是 12 个同质格子；书页是 6×5 网格，物件按**形状**占格，
//     「放不下」是真实约束，不是一句提示文字。
//   · 时机：背包要玩家点「使用」；书页在战斗中按冷却**自动开火**。
//   · 策略：背包问「带什么」；书页问「怎么摆」。
//
//  ★ 一套账原则：**未摆放区就是 m_bag**，没有第二个数组。
//    书页上的一件物件 = 背包里少了的那一件。这条不变式由
//    place_book_item（扣背包）/ remove_book_item（还背包）两处维持，
//    book_dict() 的 stash 直接由 m_bag 推导。
// ============================================================================
int MagicGame::bag_count_of_item(int item_id) const {
	int n = 0;
	for (int i = 0; i < m_bag_used; ++i) {
		if (m_bag[i].id == item_id) {
			n += m_bag[i].count;
		}
	}
	return n;
}

bool MagicGame::book_cell_blocked(int x, int y, int w, int h, int skip_index) const {
	if (!mt::book_fits(x, y, w, h)) {
		return true;
	}
	// 第六十轮：先判「脚下有没有书页」。这是新加的一层 ——
	// 以前整块 6×5 都能摆，现在只有被书页覆盖的格子能摆。
	// 注意用整矩形判定（要每一格都有页），因为用户选了「允许跨页」：
	// 跨页合法，但每一格都得有页。
	if (!book_rect_on_pages(x, y, w, h)) {
		return true;
	}
	for (int i = 0; i < m_book_used; ++i) {
		if (i == skip_index) {
			continue;
		}
		const mt::BookPlacement &p = m_book[i];
		int pw = 1;
		int ph = 1;
		mt::book_item_size(p.id, p.rot, pw, ph);
		if (mt::book_overlap(x, y, w, h, p.x, p.y, pw, ph)) {
			return true;
		}
	}
	return false;
}

bool MagicGame::book_can_place(int x, int y, int w, int h, int skip_index) const {
	return !book_cell_blocked(x, y, w, h, skip_index);
}

void MagicGame::book_remove_at(int index) {
	if (index < 0 || index >= m_book_used) {
		return;
	}
	for (int i = index; i < m_book_used - 1; ++i) {
		m_book[i] = m_book[i + 1];
	}
	m_book_used -= 1;
	m_book[m_book_used].id = mt::BOOK_NONE;
	m_book[m_book_used].x = 0;
	m_book[m_book_used].y = 0;
	m_book[m_book_used].cooldown_left = 0;
	m_book[m_book_used].durability_left = 0;
	// ★ 第六十一轮补：grade 也要清。写入路径（place_book_item）是给每个
	//   新槽位都赋 grade 的，所以这里不清**目前**不出错；但清尾槽位留着
	//   上一件的品级，等于让「已删除的槽」带一个陈旧的有效值 ——
	//   将来任何按 m_book[i] 全表扫描又不看 m_book_used 的代码都会读到它。
	m_book[m_book_used].grade = 0;
	m_book[m_book_used].rot = 0;
}

// ============================================================================
//  书页本身（第六十轮，用户 m02503 需求 4）
//
//  ★ 两层模型：6×5 区域是「桌面」，上面铺着若干张有形状的书页；
//    只有被书页覆盖的格子才能摆道具。
//
//  用户定的两条规则（m02755 回包）：
//    · 形状 2~4 格不等、可旋转（真俄罗斯方块）；
//    · **道具可以跨页** —— 只要它占的每一格都在某张页上即可，
//      不要求整件落在一张页内。这条比「整件在一张页内」宽松得多，
//      好处是 4 格的小页也能拼出给 1×3 大剑用的位置。
// ============================================================================

bool MagicGame::book_cell_on_page(int x, int y, int skip_index) const {
	for (int i = 0; i < m_page_used; ++i) {
		if (i == skip_index) {
			continue;
		}
		if (mt::page_covers_cell(m_pages[i], x, y)) {
			return true;
		}
	}
	return false;
}

bool MagicGame::book_rect_on_pages(int x, int y, int w, int h, int skip_index) const {
	// 逐格问「这一格有页吗」。跨页允许，所以这里不能按「整块矩形是否落在
	// 同一张页的包围盒内」去判 —— 那样会把「两页拼起来」的情况判错。
	for (int gy = y; gy < y + h; ++gy) {
		for (int gx = x; gx < x + w; ++gx) {
			if (!book_cell_on_page(gx, gy, skip_index)) {
				return false;
			}
		}
	}
	return true;
}

bool MagicGame::book_page_ok(int shape, int rot, int x, int y, int skip_index) const {
	if (!mt::page_shape_valid(shape)) {
		return false;
	}
	std::uint16_t mask = 0;
	int w = 0;
	int h = 0;
	mt::page_shape_at(shape, rot, mask, w, h);
	// 整张页的包围盒必须落在 6×5 区域内。
	if (!mt::book_fits(x, y, w, h)) {
		return false;
	}
	// 逐格判「这些格会不会和别的页抢」。用逐格而不是包围盒相交，
	// 是因为 L 形页的凹角可以塞进另一张页的凸角 —— 包围盒相交会误判。
	for (int gy = 0; gy < h; ++gy) {
		for (int gx = 0; gx < w; ++gx) {
			if ((mask & (static_cast<std::uint16_t>(1) << (gy * mt::PAGE_GRID + gx))) == 0) {
				continue;
			}
			if (book_cell_on_page(x + gx, y + gy, skip_index)) {
				return false;
			}
		}
	}
	return true;
}

void MagicGame::book_page_remove_at(int index) {
	if (index < 0 || index >= m_page_used) {
		return;
	}
	for (int i = index; i < m_page_used - 1; ++i) {
		m_pages[i] = m_pages[i + 1];
	}
	m_page_used -= 1;
	m_pages[m_page_used].shape = mt::PAGE_NONE;
	m_pages[m_page_used].rot = 0;
	m_pages[m_page_used].x = 0;
	m_pages[m_page_used].y = 0;
}

void MagicGame::book_seed_starting_pages() {
	// 开局两张页，摆在区域中间偏左/偏右，中间留 1 格空隙 ——
	// 空隙是有意的：玩家第一眼就该看到「页和页不是连在一起的」，
	// 否则会误以为整个 6×5 都是可摆区。
	//
	// 布局（6 宽 × 5 高，x 向右、y 向下）：
	//   · 方页（2×2，4 格）在 (1,1)~(2,2)
	//   · 折角页（3 格）在 (4,1) 起，旋转 0
	// 这样两张页都不贴边，玩家能看出「页可以挪」。
	m_page_used = 0;

	mt::BookPage a;
	a.shape = mt::PAGE_BLOCK4;
	a.rot = 0;
	a.x = 1;
	a.y = 1;

	mt::BookPage b;
	b.shape = mt::PAGE_ANGLE3;
	b.rot = 0;
	b.x = 4;
	b.y = 1;

	m_pages[m_page_used] = a;
	m_page_used += 1;
	m_pages[m_page_used] = b;
	m_page_used += 1;
}

void MagicGame::book_fill_whole_area() {
	// 老存档兼容（见头文件注释）。
	//
	// 做法：用真书页**铺满**整个 6×5 —— 每一行 = 一张「长页」(4 格直线) +
	// 一张「短页」(2 格直线)，4+2 = 6，五行走完正好 30 格。
	//
	// 为什么不用「整块区域都算覆盖」的标志位：那样老存档虽然能玩，但
	// 玩家**看不到任何书页**，也就没法理解「书页是道具」这件事 —— 界面
	// 退化成一个普通 30 格棋盘，等于把这轮做的东西对老存档完全隐藏掉。
	// 铺真页的代价只是 10 个 BookPage 结构，换来的是老存档也能看见书页。
	m_page_used = 0;
	for (int y = 0; y < mt::BOOK_H; ++y) {
		if (m_page_used >= mt::BOOK_CELLS) {
			break;
		}
		mt::BookPage a;
		a.shape = mt::PAGE_LINE4;
		a.rot = 0;
		a.x = 0;
		a.y = y;
		m_pages[m_page_used] = a;
		m_page_used += 1;

		mt::BookPage b;
		b.shape = mt::PAGE_LINE2;
		b.rot = 0;
		b.x = 4;
		b.y = y;
		m_pages[m_page_used] = b;
		m_page_used += 1;
	}
}

void MagicGame::book_reset_cooldowns() {
	// 战斗开始/结束都清零：否则上一场剩的冷却会带进下一场，
	// 玩家看到的是「刚开打剑就在冷却」，那不好解释也不好测。
	for (int i = 0; i < m_book_used; ++i) {
		m_book[i].cooldown_left = 0;
	}
}

// ============================================================================
//  书页本身的四个操作（第六十轮）
//
//  统一的返回约定与物件操作一致：成功 type = "book_page_placed" /
//  "book_page_moved" / "book_page_rotated" / "book_page_removed"，
//  失败 type = "book_fail" + reason（UI 直接 toast 这个字符串）。
// ============================================================================

// 书页操作失败的统一构造（与物件操作的写法保持一致）。
static Dictionary page_fail(const String &reason) {
	Dictionary d;
	d["ok"] = false;
	d["type"] = "book_fail";
	d["reason"] = reason;
	return d;
}

// 有没有已摆放的物件压在这张页覆盖的格子上。
static bool any_item_on_page(const mt::BookPage &page, const mt::BookPlacement *items, int n) {
	for (int i = 0; i < n; ++i) {
		const mt::BookPlacement &pl = items[i];
		int pw = 1;
		int ph = 1;
		mt::book_item_size(pl.id, pl.rot, pw, ph);
		for (int gy = pl.y; gy < pl.y + ph; ++gy) {
			for (int gx = pl.x; gx < pl.x + pw; ++gx) {
				if (mt::page_covers_cell(page, gx, gy)) {
					return true;
				}
			}
		}
	}
	return false;
}

// ★ 第八十七改：宝箱开出的东西按层数分档。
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

	// ★ 第一百七十四改：**宝箱永不产出钥匙**。
	//
	//   原来 F1~F3 有 30% 给黄钥匙、F4~F6 有 25%、F7~F9 有 25% 给红钥匙。
	//   后果：玩家开房间里的箱子，弹出「打开宝箱：获得 黄钥匙」，
	//   看到箱子变成钥匙的图标，自然以为"这个箱子就是黄钥匙"——
	//   用户连续几轮都在问这个问题。
	//
	//   设计上的错误有两层：
	//     1. **认知混乱**：宝箱给钥匙，玩家分不清"宝箱"和"地上的钥匙"；
	//     2. **重复投放**：钥匙已经是地图上独立可拾取的资源（y/b/r），
	//        再从宝箱里开出来会让钥匙数量失控，破坏"钥匙周转"的设计。
	//
	//   现在：宝箱只给**补给类**（药水 / 宝石 / 金币 / 盾）。
	//   钥匙全部留给地图。
	// ★ 第六十六轮：分档从「10 层的 4 段」改成「按章分 6 段」。
	//   原来按绝对层号写死（<=3 / <=6 / <=9 / 终层），58 关下会退化成
	//   「前 3 关全是低层档，后面 55 关全是终层档」。
	//   改成按章：每一章的宝箱档位和这一章的怪物强度同阶。
	const int ch = mt::chapter_of_level(floor_no);
	if (ch <= 1) {
		// 第一章：救急补给
		if (roll < 55) {
			out_tile = mt::TILE_POTION_RED;
		} else {
			out_tile = mt::TILE_GOLD;
			out_count = 2;
		}
	} else if (ch == 2) {
		// 第二章：可选增幅
		if (roll < 45) {
			out_tile = mt::TILE_POTION_BLUE;
		} else if (roll < 75) {
			out_tile = mt::TILE_SHIELD;
		} else {
			out_tile = mt::TILE_GOLD;
			out_count = 3;
		}
	} else if (ch == 3) {
		// 第三章：属性硬通货
		if (roll < 40) {
			out_tile = mt::TILE_GEM_RED;
		} else if (roll < 70) {
			out_tile = mt::TILE_POTION_BLUE;
		} else {
			out_tile = mt::TILE_GOLD;
			out_count = 4;
		}
	} else if (ch == 4) {
		// 第四章：攻防两路
		if (roll < 35) {
			out_tile = mt::TILE_GEM_RED;
		} else if (roll < 70) {
			out_tile = mt::TILE_GEM_BLUE;
		} else {
			out_tile = mt::TILE_GOLD;
			out_count = 5;
		}
	} else if (ch == 5) {
		// 第五章：高层
		if (roll < 40) {
			out_tile = mt::TILE_GEM_RED;
		} else if (roll < 70) {
			out_tile = mt::TILE_GEM_BLUE;
		} else {
			out_tile = mt::TILE_GOLD;
			out_count = 6;
		}
	} else {
		// 第六章：终章，全是硬通货
		if (roll < 40) {
			out_tile = mt::TILE_GEM_RED;
		} else if (roll < 70) {
			out_tile = mt::TILE_GEM_BLUE;
		} else {
			out_tile = mt::TILE_GOLD;
			out_count = 8;
		}
	}
}


// ★ 第八十改：书页移动/旋转/收走时，页上的道具要跟着走（或退回背包）。
//
//   原来这三处都是「页上有东西就拒绝」，理由是"道具会悬空"。
//   顾虑对，但拒绝不是唯一解 —— 玩家要的是「书页有东西，一样可以移动」。
//
//   辅助函数放在这里（`place_book_page` 之前），因为它们只依赖 m_book/m_bag。

// 把「被该页覆盖」的道具整体平移 (dx, dy)。
// 只平移，不判越界 —— 越界由调用方在**落账前**统一检查。
static void shift_items_on_page(const mt::BookPage &page, mt::BookPlacement *items, int n,
		int dx, int dy) {
	for (int i = 0; i < n; ++i) {
		mt::BookPlacement &pl = items[i];
		const mt::BookItemDef &dd = mt::book_def(pl.id);
		bool on = false;
		for (int gy = pl.y; gy < pl.y + dd.h && !on; ++gy) {
			for (int gx = pl.x; gx < pl.x + dd.w && !on; ++gx) {
				if (mt::page_covers_cell(page, gx, gy)) {
					on = true;
				}
			}
		}
		if (on) {
			pl.x += dx;
			pl.y += dy;
		}
	}
}

// 收集「被该页覆盖」的道具下标。
static void items_on_page(const mt::BookPage &page, const mt::BookPlacement *items, int n,
		Array &out) {
	for (int i = 0; i < n; ++i) {
		const mt::BookPlacement &pl = items[i];
		int pw = 1;
		int ph = 1;
		mt::book_item_size(pl.id, pl.rot, pw, ph);
		for (int gy = pl.y; gy < pl.y + ph; ++gy) {
			for (int gx = pl.x; gx < pl.x + pw; ++gx) {
				if (mt::page_covers_cell(page, gx, gy)) {
					out.push_back(i);
					gy = pl.y + ph;   // 跳出外层
					break;
				}
			}
		}
	}
}


Dictionary MagicGame::place_book_page(int shape, int rot, int x, int y) {
	if (!mt::page_shape_valid(shape)) {
		return page_fail(zh("这种书页不存在"));
	}
	if (m_page_used >= mt::BOOK_CELLS) {
		return page_fail(zh("书页区域满了"));
	}
	if (!book_page_ok(shape, rot, x, y, -1)) {
		// 分辨两种失败原因是为了让玩家知道下一步该干什么：
		// 越界说明位置本身不行，重叠说明得先腾地方。
		std::uint16_t mask = 0;
		int w = 0;
		int h = 0;
		mt::page_shape_at(shape, rot, mask, w, h);
		if (!mt::book_fits(x, y, w, h)) {
			return page_fail(zh("超出书页范围"));
		}
		return page_fail(zh("这里已经有一张书页了"));
	}

	mt::BookPage &p = m_pages[m_page_used];
	p.shape = shape;
	p.rot = ((rot % 4) + 4) % 4;
	p.x = x;
	p.y = y;
	const int index = m_page_used;
	m_page_used += 1;

	push_log(zh("铺上了一张书页：") + zh(mt::page_def(shape).name));

	Dictionary r;
	r["ok"] = true;
	r["type"] = "book_page_placed";
	r["index"] = index;
	r["shape"] = p.shape;
	r["rot"] = p.rot;
	r["x"] = x;
	r["y"] = y;
	r["book"] = book_dict();
	return r;
}

Dictionary MagicGame::move_book_page(int index, int x, int y) {
	if (index < 0 || index >= m_page_used) {
		return page_fail(zh("这张书页不存在"));
	}
	const mt::BookPage p = m_pages[index];
	if ((p.x == x) && (p.y == y)) {
		return page_fail(zh("书页已经在那个位置"));
	}
	if (!book_page_ok(p.shape, p.rot, x, y, index)) {
		std::uint16_t mask = 0;
		int w = 0;
		int h = 0;
		mt::page_shape_at(p.shape, p.rot, mask, w, h);
		if (!mt::book_fits(x, y, w, h)) {
			return page_fail(zh("超出书页范围"));
		}
		return page_fail(zh("这里已经有一张书页了"));
	}
	// ★ 第八十一改：**带着道具一起平移**（用户：「书页有东西，一样可以移动」）。
	//
	//   原来这里是「页上有东西就拒绝」，理由是道具会悬空。顾虑对，但拒绝
	//   不是唯一解 —— 把道具跟着页一起挪才是玩家期望的行为。
	//
	//   先试算、后落账：直接改 m_book 再检查失败要回滚一堆状态，容易漏。
	const int dx = x - p.x;
	const int dy = y - p.y;
	Array on_page;
	items_on_page(p, m_book, m_book_used, on_page);

	// ★ 第一百七十五改：**被挤出书页的道具自动回落到背包**（用户：
	//   「如果书页移动，放不下去的道具应该自动回落到背包」）。
	//
	//   原实现是「有道具会被挤出 → 拒绝整个移动」。
	//   但同文件的 `rotate_book_page`（第八十三改）和 `remove_book_page`
	//   （第八十二改）都已经是"放不下就退回背包"的语义 —— 移动还停在拒绝，
	//   三处行为不一致，玩家会觉得"凭什么转能动、移不能动"。
	//
	//   现在：能跟着平移的跟着走，被挤出去的退回袋子。
	//   ⚠️ 背包放不下 → 整单拒绝（退不回去就是真丢件，不能假装成功）。
	Array orphan_moved;      // 被挤出范围的书页道具下标
	if (!on_page.is_empty()) {
		mt::BookPage moved_page = p;
		moved_page.x = x;
		moved_page.y = y;
		for (int k = 0; k < on_page.size(); ++k) {
			const int bi = static_cast<int>(on_page[k]);
			int pw = 1;
			int ph = 1;
			mt::book_item_size(m_book[bi].id, m_book[bi].rot, pw, ph);
			// ★ 道具**跟着页平移**（第八十一改的契约），
			//   只有平移后**超出书页边界**的才算"放不下去"。
			const int nx = m_book[bi].x + dx;
			const int ny = m_book[bi].y + dy;
			if (!mt::book_fits(nx, ny, pw, ph)) {
				orphan_moved.push_back(bi);
			}
		}
		// 背包能不能装下这些掉出来的东西
		if (!orphan_moved.is_empty()) {
			if (m_bag_used + orphan_moved.size() > mt::BAG_CAP) {
				return page_fail(zh("移动会让 ") + num(orphan_moved.size())
					+ zh(" 件东西掉下来，但背包放不下"));
			}
		}
	}

	if (!on_page.is_empty()) {
		// ① 道具**跟着页平移**（超出边界的已在上面记为 orphan，这里跳过它们）
		for (int k = 0; k < on_page.size(); ++k) {
			const int bi = static_cast<int>(on_page[k]);
			bool is_orphan = false;
			for (int q = 0; q < orphan_moved.size(); ++q) {
				if (static_cast<int>(orphan_moved[q]) == bi) {
					is_orphan = true;
					break;
				}
			}
			if (is_orphan) {
				continue;
			}
			m_book[bi].x += dx;
			m_book[bi].y += dy;
		}
		// ② **先**把掉出来的道具退回背包（降序，避免下标移位）
		if (!orphan_moved.is_empty()) {
			Array sorted = orphan_moved.duplicate();
			sorted.sort();
			for (int k = sorted.size() - 1; k >= 0; --k) {
				const int bi = static_cast<int>(sorted[k]);
				const int item_id = mt::book_to_item_id(m_book[bi].id);
				if (item_id == mt::ITEM_NONE) {
					// ★ 没有对应的背包 id —— **绝不能删**。
					//   实测这里跳过 bag_add 却照删，道具会凭空消失（丢件）。
					//   宁可让它留在书页上（位置可能不对），也不能吞掉玩家的东西。
					continue;
				}
				if (!bag_add(item_id, 1, nullptr, m_book[bi].grade)) {
					// 理论上前面的容量检查已挡住；这里再守一次，避免丢件
					return page_fail(zh("背包已满，无法放下移出来的道具"));
				}
				book_remove_at(bi);
			}
		}
	}

	m_pages[index].x = x;
	m_pages[index].y = y;

	Dictionary r;
	r["ok"] = true;
	r["type"] = "book_page_moved";
	r["index"] = index;
	r["x"] = x;
	r["y"] = y;
	r["book"] = book_dict();
	return r;
}

Dictionary MagicGame::rotate_book_page(int index) {
	if (index < 0 || index >= m_page_used) {
		return page_fail(zh("这张书页不存在"));
	}
	const mt::BookPage p = m_pages[index];
	const int next_rot = (p.rot + 1) % 4;
	// ★ 第六十五轮（用户 m08021 需求 1）：这里必须比「**当前朝向** vs 下一朝向」。
	//   旧写法是 `page_rot_changes(shape, next_rot)`，它拿 rot 0 当参照 ——
	//   长条页/长页/短页/S 形页这四种只有两种可见朝向，转两下就回到 rot 2 / rot 0
	//   的同一形状，于是「rot 1 → rot 2」被判成「转过来还是原样」而拒绝：
	//   玩家转一次之后就再也转不动，正是他说的「旋转几次后就不能旋转了」。
	if (!mt::page_rot_differs(p.shape, p.rot, next_rot)) {
		return page_fail(zh("这张书页转过来还是原样"));
	}
	if (!book_page_ok(p.shape, next_rot, p.x, p.y, index)) {
		return page_fail(zh("转过来就装不下了"));
	}
	// ★ 第八十三改：**旋转时落在新形状外的道具退回背包**，不再拒绝。
	//
	//   移动可以"跟着平移"（第八十一改），旋转不行 —— 形状掩码变了，
	//   道具相对页的位置无法用平移保持。所以逐件判断"还有没有格被覆盖"：
	//   仍搭住的留着，完全落在外面的退回背包。
	{
		Array on_page;
		items_on_page(p, m_book, m_book_used, on_page);
		if (!on_page.is_empty()) {
			mt::BookPage rot_page = p;
			rot_page.rot = next_rot;
			// 找出「完全落在新形状外」的那些
			Array orphan;
			for (int k = 0; k < on_page.size(); ++k) {
				const int bi = static_cast<int>(on_page[k]);
				const mt::BookPlacement &pl = m_book[bi];
				int pw = 1;
				int ph = 1;
				mt::book_item_size(pl.id, pl.rot, pw, ph);
				bool covered = false;
				for (int gy = pl.y; gy < pl.y + ph && !covered; ++gy) {
					for (int gx = pl.x; gx < pl.x + pw && !covered; ++gx) {
						if (mt::page_covers_cell(rot_page, gx, gy)) {
							covered = true;
						}
					}
				}
				if (!covered) {
					orphan.push_back(bi);
				}
			}
			if (!orphan.is_empty()) {
				const int need_slots = orphan.size();
				if (m_bag_used + need_slots > mt::BAG_CAP) {
					return page_fail(zh("转过来会让 ") + num(need_slots)
						+ zh(" 件东西掉下来，但背包放不下"));
				}
				// 降序退，避免下标移位
				Array sorted = orphan.duplicate();
				sorted.sort();
				for (int k = sorted.size() - 1; k >= 0; --k) {
					const int bi = static_cast<int>(sorted[k]);
					const int item_id = mt::book_to_item_id(m_book[bi].id);
					if (item_id == mt::ITEM_NONE) {
						continue;
					}
					bag_add(item_id, 1, nullptr, m_book[bi].grade);
					book_remove_at(bi);
				}
			}
		}
	}

	m_pages[index].rot = next_rot;

	Dictionary r;
	r["ok"] = true;
	r["type"] = "book_page_rotated";
	r["index"] = index;
	r["rot"] = next_rot;
	r["book"] = book_dict();
	return r;
}

Dictionary MagicGame::remove_book_page(int index) {
	if (index < 0 || index >= m_page_used) {
		return page_fail(zh("这张书页不存在"));
	}
	// ★ 第八十二改：**页上的道具退回背包**，不再拒绝（用户：「书页有东西，
	//   一样可以移动」—— 收走也是移动）。
	//
	//   原注释担心"玩家会莫名其妙多出几件东西"。但这些道具本来就属于玩家，
	//   从书页回到袋子不是凭空生成 —— 而且玩家的要求很明确。
	//
	//   ⚠️ 顺序：**先退道具、后删页**。反过来若退失败就会丢件。
	{
		Array on_page;
		items_on_page(m_pages[index], m_book, m_book_used, on_page);
		if (!on_page.is_empty()) {
			// 先检查背包能不能全放下（`bag_add` 内部有上限，满了会静默少加）。
			const int need_slots = on_page.size();
			if (m_bag_used + need_slots > mt::BAG_CAP) {
				return page_fail(zh("背包空间不够，先把东西用掉一些"));
			}
			// 从后往前退，避免下标在孩子里失效。
			for (int k = on_page.size() - 1; k >= 0; --k) {
				const int bi = static_cast<int>(on_page[k]);
				const int item_id = mt::book_to_item_id(m_book[bi].id);
				if (item_id == mt::ITEM_NONE) {
					continue;
				}
				bag_add(item_id, 1, nullptr, m_book[bi].grade);
				book_remove_at(bi);
			}
		}
	}

	book_page_remove_at(index);

	Dictionary r;
	r["ok"] = true;
	r["type"] = "book_page_removed";
	r["index"] = index;
	r["book"] = book_dict();
	return r;
}

int MagicGame::book_piece_atk_of(int book_id, int grade) const {
	const mt::BookItemDef &d = mt::book_def(book_id);
	// ★ 第六十一轮：攻击宝珠改成按比例。
	//   两条路（吃进肚子 / 摆上书页）必须给同一个数，否则玩家会发现
	//   「摆上去比吃掉少」——所以这里调的是和 apply_item_effect()
	//   完全相同的 mt::gem_atk_gain()。基准用 m_atk（基础值），不能用
	//   atk_total()：那就是自己调用自己。
	if (book_id == mt::BOOK_GEM_ATK) {
		return mt::gem_atk_gain(gem_atk_base());
	}
	return mt::grade_atk_bonus(d.atk_bonus, grade);
}

int MagicGame::book_piece_def_of(int book_id, int grade) const {
	const mt::BookItemDef &d = mt::book_def(book_id);
	// ★ 第六十一轮：防御宝珠按比例，理由同 book_piece_atk()。
	// ★ 第六十二轮：珊瑚重盾的 def_bonus 现在**随品级成长** ——
	//   它已被纳入可升阶物件（mt::book_upgradable），白级 40、绿级 56（40×140%）。
	//   用的仍是 grade_atk_bonus 那套倍率表（见 book_data.h 里
	//   grade_scaled_amount 的注释：那是「装备主属性倍率」，不是只给攻击用的）。
	//   注意重盾是常驻件（cooldown == 0），所以它走 book_def_bonus() 的
	//   常驻那条路，不会和 book_atk_bonus() 的开火伤害混在一起。
	if (book_id == mt::BOOK_GEM_DEF) {
		return mt::gem_def_gain(gem_def_base());
	}
	return mt::grade_scaled_amount(d.def_bonus, grade);
}

int MagicGame::book_piece_atk(const mt::BookPlacement &p) const {
	return book_piece_atk_of(p.id, p.grade);
}

int MagicGame::book_piece_def(const mt::BookPlacement &p) const {
	return book_piece_def_of(p.id, p.grade);
}

int MagicGame::book_atk_bonus() const {
	int sum = 0;
	for (int i = 0; i < m_book_used; ++i) {
		const mt::BookPlacement &p = m_book[i];
		const mt::BookItemDef &d = mt::book_def(p.id);
		// 开火件的 atk_bonus 是「一发的伤害」，不是常驻加成 ——
		// 它只在 combat_strike() 开火那一刀结算，这里必须跳过，
		// 否则每件武器等于额外白送一份永久攻击力。
		if (d.cooldown > 0) {
			continue;
		}
		// 耐久耗尽的物件不再提供加成：它还在书页上占着位置，
		// 但已经是个空壳——这是「摆错东西」的代价，也是耐久的意义。
		if (d.durability > 0 && p.durability_left <= 0) {
			continue;
		}
		sum += book_piece_atk(p);
	}
	return sum;
}

int MagicGame::book_def_bonus() const {
	int sum = 0;
	for (int i = 0; i < m_book_used; ++i) {
		const mt::BookPlacement &p = m_book[i];
		const mt::BookItemDef &d = mt::book_def(p.id);
		if (d.durability > 0 && p.durability_left <= 0) {
			continue;
		}
		sum += book_piece_def(p);
	}
	return sum;
}

int MagicGame::book_weapon_cost_used() const {
	int sum = 0;
	for (int i = 0; i < m_book_used; ++i) {
		sum += mt::book_def(m_book[i].id).cost;
	}
	return sum;
}

int MagicGame::book_locked_weapon_class() const {
	for (int i = 0; i < m_book_used; ++i) {
		const int cls = mt::book_def(m_book[i].id).weapon_class;
		if (mt::weapon_class_valid(cls)) {
			return cls;
		}
	}
	return mt::WCLASS_NONE;
}

bool MagicGame::book_weapon_allowed(int book_id, String &out_reason) const {
	out_reason = String();
	if (!mt::book_id_valid(book_id)) {
		return true;
	}
	const mt::BookItemDef &def = mt::book_def(book_id);
	if (!mt::weapon_class_valid(def.weapon_class)) {
		return true;
	}
	const int locked = book_locked_weapon_class();
	if (mt::weapon_class_valid(locked) && locked != def.weapon_class) {
		out_reason = zh("已锁定【") + zh(mt::weapon_class_name(locked))
				+ zh("】，无法混放【") + zh(mt::weapon_class_name(def.weapon_class))
				+ zh("】武器（取下原有武器即可换流派）");
		return false;
	}
	const int used = book_weapon_cost_used();
	const int cap = weapon_cost_cap();
	if (used + def.cost > cap) {
		out_reason = zh("武器 Cost 不足（当前 ") + num(used) + zh("/") + num(cap)
				+ zh("，需要 ") + num(def.cost)
				+ zh("；升级或用海魂扩容珠可提高上限）");
		return false;
	}
	return true;
}

Dictionary MagicGame::book_dict() const {
	// 已摆放格数（按面积算，不是按件数）
	int used_cells = 0;
	Array placements;
	for (int i = 0; i < m_book_used; ++i) {
		const mt::BookPlacement &p = m_book[i];
		const mt::BookItemDef &d = mt::book_def(p.id);
		int pw = 1;
		int ph = 1;
		mt::book_item_size(p.id, p.rot, pw, ph);
		used_cells += pw * ph;
		Dictionary e;
		e["index"] = i;
		e["id"] = p.id;
		e["item_id"] = mt::book_to_item_id(p.id); // 与背包 id 空间互译，UI 靠它对齐
		e["x"] = p.x;
		e["y"] = p.y;
		e["w"] = pw;
		e["h"] = ph;
		e["rot"] = mt::book_norm_rot(p.rot);
		e["name"] = zh(d.name);
		e["sprite"] = zh(d.sprite);
		e["desc"] = zh(d.desc);
		// ★ 第六十一轮：报的是**按品级算好之后**的数值，不是原始表值。
		//   UI 不该再乘一次百分比 —— 「实际生效的数字」只在这里算一遍。
		e["atk_bonus"] = mt::grade_atk_bonus(d.atk_bonus, p.grade);
		// ★ 第六十二轮：防御也随品级成长（珊瑚重盾可升阶 + 防御随品级）。
		//   和 atk_bonus 一样报算好的数字，且与 book_piece_def_of() 同源。
		e["def_bonus"] = mt::grade_scaled_amount(d.def_bonus, mt::grade_or_white(p.grade));
		e["cooldown"] = mt::grade_cooldown(d.cooldown, p.grade);
		e["cooldown_left"] = p.cooldown_left;
		e["durability"] = d.durability;
		e["durability_left"] = p.durability_left;
		e["grade"] = p.grade;
		e["grade_name"] = zh(mt::grade_name(p.grade));
		e["grade_color"] = String::utf8(mt::grade_color(p.grade));
		e["pierce"] = mt::grade_has_pierce(p.grade);
		// 给 UI 用：拖一块升阶材料到它上面能不能升阶。
		// ★ 第六十二轮：判据改成 book_upgradable（与 upgrade_book_item 同源）。
		//   **不能**再用 is_weapon —— 珊瑚重盾可升阶但不是武器，界面判
		//   is_weapon 就会把「材料拖到重盾上」自己拦掉，玩家永远升不了防具。
		//   红级装备这里仍是 true（「属于可升阶类别」），真升不了由
		//   upgrade_book_item() 的「已经是最高品级」兜底。
		e["is_weapon"] = mt::book_is_weapon(p.id);
		e["weapon_class"] = d.weapon_class;
		e["weapon_class_name"] = zh(mt::weapon_class_name(d.weapon_class));
		e["weapon_class_color"] = String::utf8(mt::weapon_class_color(d.weapon_class));
		e["cost"] = d.cost;
		e["can_upgrade"] = mt::book_upgradable(p.id);
		// ★ 第六十二轮：拖到另一件同类上能不能合成。判据在 C++ 里，
		//   表现层只管读标志位 —— 界面自己写 item_id/grade 的比较的话，
		//   规则一改（比如把灵药也纳入合成）界面就会悄悄不认，且没有报错。
		e["is_potion"] = mt::item_mergeable(mt::book_to_item_id(p.id));
		e["can_merge"] = mt::item_mergeable(mt::book_to_item_id(p.id)) && !mt::grade_capped(p.grade);
		e["lifesteal_pct"] = mt::grade_lifesteal_pct(p.grade);
		placements.push_back(e);
	}

	// 未摆放区 = 背包本身。这里直接翻译 m_bag，不维护第二份数据，
	// 所以「背包里有的东西」和「未摆放区里有的东西」永远一致。
	Array stash;
	for (int i = 0; i < m_bag_used; ++i) {
		const mt::BagSlot &s = m_bag[i];
		const int book_id = mt::item_to_book_id(s.id);
		const mt::BookItemDef &d = mt::book_def(book_id);
		Dictionary e;
		e["bag_index"] = i;                          // 背包槽位（use_item/drop_item 用）
		e["item_id"] = s.id;                         // 旧 id 空间
		e["id"] = book_id;                           // 书页 id 空间
		e["count"] = s.count;
		// ⚠️ 判据必须是「有没有书页 id」，不能写成 `d.name[0] != '\0'` ——
		//   BOOK_NONE 的名字是 "空" 不是空串，那个判断永远为真，于是所有
		//   没有书页形态的东西（升阶材料 11..15）都会显示成「空」。
		//   第六十一轮截图目视时抓到：袋子里的五颗材料全是一张「空」卡。
		const bool has_book = (book_id != mt::BOOK_NONE);
		e["name"] = zh(has_book ? d.name : mt::item_def(s.id).name);
		e["sprite"] = zh(mt::item_def(s.id).sprite);
		e["desc"] = zh(has_book ? d.desc : mt::item_def(s.id).desc);
		e["w"] = d.w;
		e["h"] = d.h;
		// ★ 第六十一轮：背包里的武器也带品级，报给 UI 的数字同样是算好的。
		e["atk_bonus"] = mt::grade_atk_bonus(d.atk_bonus, s.grade);
		// ★ 第六十二轮：防御随品级（同 placements 段），两条路必须同一个数。
		e["def_bonus"] = mt::grade_scaled_amount(d.def_bonus, mt::grade_or_white(s.grade));
		e["cooldown"] = mt::grade_cooldown(d.cooldown, s.grade);
		e["grade"] = s.grade;
		e["grade_name"] = zh(mt::grade_name(s.grade));
		e["grade_color"] = String::utf8(mt::grade_color(s.grade));
		e["is_weapon"] = mt::book_is_weapon(book_id);
		e["weapon_class"] = d.weapon_class;
		e["weapon_class_name"] = zh(mt::weapon_class_name(d.weapon_class));
		e["weapon_class_color"] = String::utf8(mt::weapon_class_color(d.weapon_class));
		e["cost"] = d.cost;
		// ★ 第六十二轮：与 placements 段同一判据（见 bag_dict() 的注释）。
		//   珊瑚重盾 can_upgrade=true / is_weapon=false —— 两者不是一回事。
		e["can_upgrade"] = mt::book_upgradable(book_id);
		e["is_potion"] = mt::item_mergeable(s.id);
		e["can_merge"] = mt::item_mergeable(s.id) && !mt::grade_capped(s.grade);
		e["is_material"] = mt::is_upgrade_material(s.id);
		String block_reason;
		const bool weapon_ok = (book_id == mt::BOOK_NONE) ? false : book_weapon_allowed(book_id, block_reason);
		e["place_block_reason"] = block_reason;
		// can_place 是给 UI 用的「现在还能不能塞进书页」提示。
		// 它同时看流派/Cost 限制与有没有任何一个旋转/位置放得下。
		bool can = (book_id != mt::BOOK_NONE) && weapon_ok;
		if (can) {
			bool found = false;
			for (int rtry = 0; rtry < 2 && !found; ++rtry) {
				int rw = 1;
				int rh = 1;
				mt::book_item_size(book_id, rtry, rw, rh);
				for (int y = 0; y + rh <= mt::BOOK_H && !found; ++y) {
					for (int x = 0; x + rw <= mt::BOOK_W; ++x) {
						if (book_can_place(x, y, rw, rh, -1)) {
							found = true;
							break;
						}
					}
				}
			}
			can = found;
		}
		e["can_place"] = can;
		stash.push_back(e);
	}

	Dictionary d;
	d["w"] = mt::BOOK_W;
	d["h"] = mt::BOOK_H;
	d["cells"] = mt::BOOK_CELLS;
	d["used_cells"] = used_cells;
	d["free_cells"] = mt::BOOK_CELLS - used_cells;
	d["atk_bonus"] = book_atk_bonus();
	d["def_bonus"] = book_def_bonus();
	const int locked_cls = book_locked_weapon_class();
	d["weapon_class"] = locked_cls;
	d["weapon_class_name"] = zh(mt::weapon_class_name(locked_cls));
	d["weapon_class_color"] = String::utf8(mt::weapon_class_color(locked_cls));
	d["cost_used"] = book_weapon_cost_used();
	d["cost_cap"] = weapon_cost_cap();
	d["cost_bonus"] = m_cost_bonus;
	d["placements"] = placements;
	d["stash"] = stash;

	// ---- 书页层（第六十轮）------------------------------------------------
	// pages: 每张页的形状/旋转/位置，UI 靠它画异形块、做拖拽。
	// page_grid: 6×5 每格「被哪张页覆盖」的下标，-1 表示没有页；
	//            一行一个内层数组，UI 直接按格取色，不用自己算掩码。
	Array pages;
	Array page_grid;
	for (int y = 0; y < mt::BOOK_H; ++y) {
		Array row;
		for (int x = 0; x < mt::BOOK_W; ++x) {
			int owner = -1;
			for (int i = 0; i < m_page_used; ++i) {
				if (mt::page_covers_cell(m_pages[i], x, y)) {
					owner = i;
					break;
				}
			}
			row.push_back(owner);
		}
		page_grid.push_back(row);
	}
	for (int i = 0; i < m_page_used; ++i) {
		const mt::BookPage &p = m_pages[i];
		const mt::BookPageDef &pd = mt::page_def(p.shape);
		std::uint16_t mask = 0;
		int w = 0;
		int h = 0;
		mt::page_shape_at(p.shape, p.rot, mask, w, h);
		Dictionary e;
		e["index"] = i;
		e["shape"] = p.shape;
		e["rot"] = p.rot;
		e["x"] = p.x;
		e["y"] = p.y;
		e["w"] = w;
		e["h"] = h;
		e["cells"] = pd.cells;
		e["name"] = zh(pd.name);
		// 旋转后每格的相对坐标，UI 画图/做命中判定都用这一份，
		// 免得 GDScript 再实现一遍位图旋转（两处实现必然有一天对不上）。
		Array cells_rel;
		for (int gy = 0; gy < h; ++gy) {
			for (int gx = 0; gx < w; ++gx) {
				if ((mask & (static_cast<std::uint16_t>(1) << (gy * mt::PAGE_GRID + gx))) == 0) {
					continue;
				}
				Array c;
				c.push_back(gx);
				c.push_back(gy);
				cells_rel.push_back(c);
			}
		}
		e["cells_rel"] = cells_rel;
		pages.push_back(e);
	}
	d["pages"] = pages;
	d["page_grid"] = page_grid;
	d["page_count"] = m_page_used;
	// 被书页覆盖的格数：这是「真正可用的格数」，和 cells(=30) 不是一回事。
	// 玩家关心的数字是这个 —— 书页铺得少，书页就是没能耐。
	int page_cells = 0;
	for (int y = 0; y < mt::BOOK_H; ++y) {
		for (int x = 0; x < mt::BOOK_W; ++x) {
			if (book_cell_on_page(x, y, -1)) {
				page_cells += 1;
			}
		}
	}
	d["page_cells"] = page_cells;
	return d;
}

Dictionary MagicGame::get_book_info() const {
	return book_dict();
}

Dictionary MagicGame::place_book_item(int item_id, int x, int y) {
	return place_book_item_rot(item_id, x, y, 0);
}

Dictionary MagicGame::place_book_item_rot(int item_id, int x, int y, int rot) {
	clear_action_logs();
	const int norm_rot = mt::book_norm_rot(rot);

	const int book_id = item_id;
	if (!mt::book_id_valid(book_id)) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("没有这种物件");
		return d;
	}
	const mt::BookItemDef &def = mt::book_def(book_id);
	String rule_reason;
	if (!book_weapon_allowed(book_id, rule_reason)) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = rule_reason;
		return d;
	}
	int pw = 1;
	int ph = 1;
	mt::book_item_size(book_id, norm_rot, pw, ph);
	const int bag_item_id = mt::book_to_item_id(book_id);
	if (bag_item_id == mt::ITEM_NONE) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("这件物件还没有来源");
		return d;
	}

	bool took = false;
	int placed_grade = 0;
	for (int i = 0; i < m_bag_used; ++i) {
		if (m_bag[i].id != bag_item_id || m_bag[i].count <= 0) {
			continue;
		}
		if (!took || m_bag[i].grade > placed_grade) {
			placed_grade = m_bag[i].grade;
			if (!took) {
				took = true;
			}
		}
	}
	if (took) {
		for (int i = 0; i < m_bag_used; ++i) {
			if (m_bag[i].id == bag_item_id && m_bag[i].grade == placed_grade && m_bag[i].count > 0) {
				m_bag[i].count -= 1;
				if (m_bag[i].count <= 0) {
					bag_remove_at(i);
				}
				break;
			}
		}
	}
	if (!took) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("背包里没有这件物件");
		return d;
	}

	if (book_cell_blocked(x, y, pw, ph, -1) || m_book_used >= mt::BOOK_CELLS) {
		const bool out_of_page = !mt::book_fits(x, y, pw, ph);
		const bool no_page = !out_of_page && !book_rect_on_pages(x, y, pw, ph);
		bag_add(bag_item_id, 1, nullptr, placed_grade);
		Dictionary d = make_result("book_fail", false);
		if (out_of_page) {
			d["reason"] = zh("超出书页范围");
		} else if (no_page) {
			d["reason"] = zh("这里没有书页");
		} else {
			d["reason"] = zh("这里放不下");
		}
		return d;
	}

	mt::BookPlacement &p = m_book[m_book_used];
	p.id = book_id;
	p.x = x;
	p.y = y;
	p.cooldown_left = 0;
	p.durability_left = def.durability;
	p.grade = placed_grade;
	p.rot = norm_rot;
	const int index = m_book_used;
	m_book_used += 1;

	push_log(zh("把") + zh(def.name) + zh("摆上了书页"));

	Dictionary d = make_result("book_placed", true);
	d["index"] = index;
	d["id"] = book_id;
	d["item_id"] = bag_item_id;
	d["x"] = x;
	d["y"] = y;
	d["rot"] = norm_rot;
	d["book"] = book_dict();
	return d;
}

Dictionary MagicGame::move_book_item(int index, int x, int y) {
	if (index < 0 || index >= m_book_used) {
		return move_book_item_rot(index, x, y, 0);
	}
	return move_book_item_rot(index, x, y, m_book[index].rot);
}

Dictionary MagicGame::move_book_item_rot(int index, int x, int y, int rot) {
	clear_action_logs();
	if (index < 0 || index >= m_book_used) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("物件不存在");
		return d;
	}
	const int norm_rot = mt::book_norm_rot(rot);
	const mt::BookPlacement &p = m_book[index];
	int pw = 1;
	int ph = 1;
	mt::book_item_size(p.id, norm_rot, pw, ph);
	if (book_cell_blocked(x, y, pw, ph, index)) {
		Dictionary d = make_result("book_fail", false);
		if (!mt::book_fits(x, y, pw, ph)) {
			d["reason"] = zh("超出书页范围");
		} else if (!book_rect_on_pages(x, y, pw, ph)) {
			d["reason"] = zh("这里没有书页");
		} else {
			d["reason"] = zh("这里放不下");
		}
		return d;
	}
	m_book[index].x = x;
	m_book[index].y = y;
	m_book[index].rot = norm_rot;

	Dictionary d = make_result("book_moved", true);
	d["index"] = index;
	d["x"] = x;
	d["y"] = y;
	d["rot"] = norm_rot;
	d["book"] = book_dict();
	return d;
}

Dictionary MagicGame::remove_book_item(int index) {
	clear_action_logs();
	if (index < 0 || index >= m_book_used) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("物件不存在");
		return d;
	}
	const int book_id = m_book[index].id;
	const mt::BookItemDef &def = mt::book_def(book_id);
	const int bag_item_id = mt::book_to_item_id(book_id);
	const int back_grade = m_book[index].grade;

	// 拿回背包。背包满就拒绝——「东西不会凭空消失」是这个系统最基本的一条。
	// ★ 第六十一轮：品级必须跟着回去，否则「摆上去升到红，取下来变白」。
	if (bag_item_id == mt::ITEM_NONE || !bag_add(bag_item_id, 1, nullptr, back_grade)) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("背包已满");
		return d;
	}
	book_remove_at(index);
	push_log(zh("把") + zh(def.name) + zh("从书页上取了下来"));

	Dictionary d = make_result("book_removed", true);
	d["id"] = book_id;
	d["item_id"] = bag_item_id;
	d["book"] = book_dict();
	return d;
}

// ============================================================================
//  升阶材料掉落（第六十一轮，用户 m04097 需求 2）
//
//  用户说来源是「地图上的宝箱、商店」。这个项目里没有宝箱（grep 零命中），
//  地图上能开的只有怪物 / 金币格 / 道具格；商店那条已经走 shop_pool 了。
//  所以地图侧挂在**击杀怪物**上：
//
//   * 每 kKillPerDrop 只怪掉一颗，用击杀计数而不是概率 —— 可复现，
//     探针能直接断言「打到第 3 只掉了一颗」，不必「多打几百只看看」。
//   * 掉哪一级由**层数**决定：越深越高级。这样玩家不会在第 1 层刷满红装，
//     也不会打完十层还只见过淬潮石。
// ============================================================================
int MagicGame::material_for_floor(int floor) {
	// ★ 第六十六轮：从「每 2 层一档」改成「每章一档」。
	//   原来 10 关分 5 档、每档 2 层；58 关还按 2 层一档的话，
	//   前 10 关就把五个品级全发完了，后面 48 关只能反复掉红珊瑚。
	//   按章分档后：每章一个品级，第六章（终章）继续掉最高档。
	const int ch = mt::chapter_of_level(floor);
	if (ch <= 1) {
		return mt::ITEM_UP_GREEN;
	}
	if (ch == 2) {
		return mt::ITEM_UP_BLUE;
	}
	if (ch == 3) {
		return mt::ITEM_UP_PURPLE;
	}
	if (ch == 4) {
		return mt::ITEM_UP_GOLD;
	}
	return mt::ITEM_UP_RED;
}

Dictionary MagicGame::roll_material_drop() {
	m_kills += 1;
	if (m_kills % kKillPerDrop != 0) {
		return Dictionary();
	}
	const int item_id = material_for_floor(m_floor);
	if (!bag_add(item_id, 1)) {
		return Dictionary(); // 背包满：这次就不掉了，别卡玩家
	}
	const mt::ItemDef &def = mt::item_def(item_id);
	push_log(zh("怪物掉落了") + zh(def.name));
	Dictionary d;
	d["item_id"] = item_id;
	d["count"] = 1;
	d["name"] = zh(def.name);
	d["sprite"] = zh(def.sprite);
	return d;
}

Dictionary MagicGame::use_book_tool(int index) {
	clear_action_logs();
	if (index < 0 || index >= m_book_used) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("物件不存在");
		return d;
	}
	const int book_id = m_book[index].id;
	const mt::BookItemDef &def = mt::book_def(book_id);

	if (book_id != mt::BOOK_SCROLL_TP) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("这件物件不能主动使用");
		return d;
	}
	if (m_in_combat) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("战斗中无法使用");
		return d;
	}
	if (m_book[index].durability_left <= 0) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("已经用尽了");
		return d;
	}

	m_book[index].durability_left -= 1;
	// 回城卷轴：回到本层落点（与旧背包的 ITEM_SCROLL_TP 同一语义）
	place_on_floor_entry(m_floor, true);
	push_log(zh("展开回城卷轴，水流把你送回了本层的入口"));

	Dictionary d = make_result("book_used", true);
	d["index"] = index;
	d["id"] = book_id;
	d["name"] = zh(def.name);
	d["book"] = book_dict();
	d["pos"] = Vector2i(m_px, m_py);
	return d;
}

// ============================================================================
//  武器升阶（第六十一轮，用户 m04097 需求 2）
//
//  规则（用户 m04156 选定「消耗专属升阶材料」）：
//   * 目标：一件**武器**（深海大剑 / 淬毒短匕 / 骨刺长矛）
//   * 材料：背包里的一件 ITEM_UP_*，它只对应一级
//   * 武器本身不消耗，材料消耗 1 件
//   * 红级封顶（没有「红之上」的材料，天然也升不上去）
//
//  ★ 为什么「升哪一件」要两个下标参数：武器可能在背包里，也可能已经
//    摆上书页。玩家心里只有一个动作「升级这把剑」，而它此刻在哪是
//    **界面状态**，不是玩家要表达的东西。所以让 C++ 同时接受两种定位，
//    表现层只管把两个下标原样传下来，不必先判断在哪儿。
//
//  ★ 为什么先校验材料、再校验目标：材料不对是「点错了东西」，
//    目标不是武器是「这件东西不能升」，两者的提示文案完全不同；
//    而先扣材料后校验会让一次点错吞掉玩家的材料。
// ============================================================================
Dictionary MagicGame::upgrade_book_item(int material_index, int book_index, int bag_index) {
	clear_action_logs();

	// ---- 1. 材料
	if (material_index < 0 || material_index >= m_bag_used) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("材料不存在");
		return d;
	}
	const int mat_id = m_bag[material_index].id;
	const int want_grade = mt::upgrade_material_target_grade(mat_id);
	if (want_grade == 0) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("这不是升阶材料");
		return d;
	}
	if (m_bag[material_index].count <= 0) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("材料用完了");
		return d;
	}

	// ---- 2. 目标是书页上的、还是背包里的
	const bool on_book = (book_index >= 0);
	if (on_book) {
		if (book_index >= m_book_used) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("物件不存在");
			return d;
		}
		const int bid = m_book[book_index].id;
		// ★ 第六十二轮：珊瑚重盾也吃升阶材料了（mt::book_upgradable 同时认
		//   武器与防具）。刻意不动 mt::book_is_weapon —— 那个函数还被
		//   bag_add() 的品级归一化和 UI 的 is_weapon 字段用着，语义不能变。
		if (!mt::book_upgradable(bid)) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("这件东西不能升阶");
			return d;
		}
		const int cur = m_book[book_index].grade;
		const int cur_norm = mt::grade_or_white(cur);
		if (cur_norm >= static_cast<int>(mt::GRADE_RED)) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("已经是最高品级");
			return d;
		}
		// 不允许跳级：白 → 绿必须用淬潮石，不能用炽血珊瑚一步到红。
		// 跳级会让「材料的稀有度」这条线彻底失效。
		if (want_grade != cur_norm + 1) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("材料与下一品级不匹配");
			return d;
		}
		m_book[book_index].grade = want_grade;
	} else {
		if (bag_index < 0 || bag_index >= m_bag_used) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("物件不存在");
			return d;
		}
		const int item_id = m_bag[bag_index].id;
		const int bid = mt::item_to_book_id(item_id);
		// ★ 第六十二轮：同书页分支，改问 book_upgradable（武器 + 珊瑚重盾）。
		if (!mt::book_upgradable(bid)) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("这件东西不能升阶");
			return d;
		}
		const int cur = m_bag[bag_index].grade;
		const int cur_norm = mt::grade_or_white(cur);
		if (cur_norm >= static_cast<int>(mt::GRADE_RED)) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("已经是最高品级");
			return d;
		}
		if (want_grade != cur_norm + 1) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("材料与下一品级不匹配");
			return d;
		}
		m_bag[bag_index].grade = want_grade;
	}

	// ---- 3. 扣材料（最后一步，前面任何一步失败都不会走到这里）
	m_bag[material_index].count -= 1;
	if (m_bag[material_index].count <= 0) {
		bag_remove_at(material_index); // 内部会 refresh_passive_flags
	}
	refresh_passive_flags();

	const int now_grade = on_book ? m_book[book_index].grade : m_bag[bag_index].grade;
	push_log(zh("装备升阶成功：") + zh(mt::grade_name(now_grade)) + zh("品级"));

	Dictionary d = make_result("book_upgraded", true);
	d["material_item_id"] = mat_id;
	d["grade"] = now_grade;
	d["grade_name"] = zh(mt::grade_name(now_grade));
	d["grade_color"] = String::utf8(mt::grade_color(now_grade));
	if (on_book) {
		d["book_index"] = book_index;
		d["bag_index"] = -1;
		d["id"] = m_book[book_index].id;
	} else {
		d["book_index"] = -1;
		d["bag_index"] = bag_index;
		d["id"] = mt::item_to_book_id(m_bag[bag_index].id);
	}
	d["book"] = book_dict();
	d["bag"] = bag_dict();
	return d;
}

// ============================================================================
//  重复合成（第六十二轮）
//
//  规则：**两件同款、同品级的药水 → 一件高一级的药水**。
//  白+白=绿、绿+绿=蓝 … 金+金=红，红级封顶。只有红/蓝药水参与
//  （mt::item_mergeable 是唯一判据，别处不许再写 item_id 的比较）。
//
//  ★ 三段式，顺序与 upgrade_book_item 一致：先把「能不能合」全部判完，
//    最后一步才动数据。前两段任何一处失败都不会改状态 —— 表现层拖错东西
//    是很常见的事，一次误拖吞掉两瓶药水比不给提示更糟。
//
//  ★ 参数语义：bag_index_a 永远是背包里那件（被消耗）；
//    目标 b 在 book_index_b >= 0 时是书页第 book_index_b 件，
//    在 < 0 时是背包第 bag_index_c 格。两套下标空间不能混用，
//    所以目标位置必须由「书页下标 + 背包下标」两个字段共同表达。
//
//  ★ 合成后目标「升一级」、来源「少一件」：
//    * 来源 count > 1 … 只减 1（另一瓶还在）
//    * 来源 count == 1 … 整格移除（后面的槽前移）
//    这与 use_item / upgrade_book_item 的扣件口径完全一致。
// ============================================================================
Dictionary MagicGame::merge_book_item(int bag_index_a, int book_index_b, int bag_index_c) {
	clear_action_logs();

	// ---- 1. 拖起来的那件（来源，永远在背包里）
	if (bag_index_a < 0 || bag_index_a >= m_bag_used) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("目标位置没有东西");
		return d;
	}
	const int item_a = m_bag[bag_index_a].id;
	if (!mt::item_mergeable(item_a)) {
		// 灵药/炸弹/装备/材料都走这里 —— 它们不是「数量换品级」那一类。
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("只有红药水/蓝药水可以合成");
		return d;
	}
	if (m_bag[bag_index_a].count <= 0) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("目标位置没有东西");
		return d;
	}

	// ---- 2. 目标：书页上，还是背包里
	const bool on_book = (book_index_b >= 0);
	int item_b = mt::ITEM_NONE;
	int grade_b = 0;
	if (on_book) {
		if (book_index_b >= m_book_used) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("目标位置没有东西");
			return d;
		}
		item_b = mt::book_to_item_id(m_book[book_index_b].id);
		grade_b = m_book[book_index_b].grade;
	} else {
		if (bag_index_c < 0 || bag_index_c >= m_bag_used) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("目标位置没有东西");
			return d;
		}
		// ★ 自己拖到自己身上：同一格时下面「同 id 同品级」会通过，
		//   然后扣一件、升一级 —— 净效果是「白 ×1 → 绿 ×1」，凭空涨级。
		//   必须先拦住。
		//
		// ★ 第七十七改：**但 count >= 2 时同格合成是合法的**。
		//   一格 2 瓶同款同品级正是玩家最常见的状态（捡到第二瓶自动堆叠），
		//   合成后 2 → 1、白 → 绿，完全正确。原来一刀切拦住，
		//   用户点「合成」只会看到「不能拿自己和自己合成」（实测 B 场景）。
		//
		//   落账那边 `m_bag[bag_index_c].count -= 1` 在同格时等价于扣自己，
		//   不需要额外分支。
		if (bag_index_c == bag_index_a && m_bag[bag_index_a].count <= 1) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("不能拿自己和自己合成");
			return d;
		}
		item_b = m_bag[bag_index_c].id;
		grade_b = m_bag[bag_index_c].grade;
		if (m_bag[bag_index_c].count <= 0) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("目标位置没有东西");
			return d;
		}
	}

	if (!mt::item_mergeable(item_b)) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("只有红药水/蓝药水可以合成");
		return d;
	}
	if (item_b != item_a) {
		// 红药水拖到蓝药水上：两者都能合成，但不是同一种东西。
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("不是同一种药水，不能合成");
		return d;
	}
	// 品级：两边都可能来自老存档（grade 0），统一兜成白级再比。
	const int ga = mt::grade_or_white(m_bag[bag_index_a].grade);
	const int gb = mt::grade_or_white(grade_b);
	if (ga != gb) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("品级不同，不能合成");
		return d;
	}
	if (mt::grade_capped(ga)) {
		Dictionary d = make_result("book_fail", false);
		d["reason"] = zh("已经是最高品级");
		return d;
	}
	const int want_grade = mt::grade_next(ga);

	// ---- 3. 落账：目标升一级，来源减一件
	if (on_book) {
		m_book[book_index_b].grade = want_grade;
	} else {
		m_bag[bag_index_c].grade = want_grade;
	}
	m_bag[bag_index_a].count -= 1;
	if (m_bag[bag_index_a].count <= 0) {
		// ⚠ 整格移除会让后面的槽前移 —— 目标在背包且排在来源**后面**时，
		//   目标会往前挪一格，返回的 bag_index 必须跟着改，否则表现层
		//   会对着错误的格子画高亮。（数值已经写进目标格了，不受影响。）
		const bool shifted = (!on_book && bag_index_a < bag_index_c);
		bag_remove_at(bag_index_a);
		if (shifted) {
			bag_index_c -= 1;
		}
	}
	refresh_passive_flags();

	push_log(zh("药水合成：") + zh(mt::item_def(item_a).name) + zh(" 升至 ")
			+ zh(mt::grade_name(want_grade)) + zh("品级"));

	Dictionary d = make_result("book_merged", true);
	d["item_id"] = item_a;
	d["grade"] = want_grade;
	d["grade_name"] = zh(mt::grade_name(want_grade));
	d["grade_color"] = String::utf8(mt::grade_color(want_grade));
	if (on_book) {
		d["book_index"] = book_index_b;
		d["bag_index"] = -1;
		d["id"] = m_book[book_index_b].id;
	} else {
		d["book_index"] = -1;
		d["bag_index"] = bag_index_c;
		d["id"] = mt::item_to_book_id(m_bag[bag_index_c].id);
	}
	d["book"] = book_dict();
	d["bag"] = bag_dict();
	return d;
}


// ============================================================================
//  查看「怎么升阶 / 怎么合成」（第六十三轮，用户 m06766 需求 2）
// ============================================================================
// 查不到那件东西时的空回包。title 仍要给：界面拿到就有一行可显示的文字，
// 不用自己分支判断「是不是查不到」。
// 造一个「图标配方」里的一件：`recipe_part(item_id, grade, count)`。
//
// ★ 为什么把 sprite/name 也一起塞进去，而不是让界面拿 item_id 自己去查：
//   第六十二轮的铁律是「规则住在这里」—— 名字和贴图也是规则的一部分
//   （改名、换图、某个 id 将来指向别的东西，界面不该跟着改）。
//   界面只认 recipe 里的这几项，别的字段一概不读。
static Dictionary recipe_part(int item_id, int grade, int count) {
	Dictionary d;
	d["item_id"] = item_id;
	d["grade"] = grade;
	d["count"] = count;
	const mt::ItemDef &def = mt::item_def(item_id);
	d["name"] = zh(def.name);
	d["sprite"] = String::utf8(def.sprite);
	d["grade_name"] = zh(mt::grade_name(grade));
	d["grade_color"] = String::utf8(mt::grade_color(grade));
	return d;
}

static Dictionary craft_info_none(const String &reason) {
	Dictionary d;
	d["ok"] = false;
	d["reason"] = reason;
	d["kind"] = "none";
	d["name"] = String();
	d["grade"] = 0;
	d["grade_name"] = String();
	d["grade_color"] = String();
	d["on_book"] = false;
	d["book_index"] = -1;
	d["bag_index"] = -1;
	d["capped"] = false;
	d["next_grade"] = 0;
	d["next_grade_name"] = String();
	d["need_item_id"] = mt::ITEM_NONE;
	d["need_item_name"] = String();
	d["need_count"] = 0;
	d["have_count"] = 0;
	d["missing"] = 0;
	d["ready"] = false;
	d["title"] = reason;
	d["lines"] = Array();
	d["recipe"] = Dictionary();
	return d;
}

// 这是一个**只读查询**，不改任何状态，也故意不调 clear_action_logs() ——
// 它是右键点一下就看的东西，不该把人刚做完那步的提示冲掉。
// 返回的 title/lines 是**已经拼好的中文**，表现层原样显示即可：
// 规则住在这里（哪件能升、升一级要哪颗材料、合成要几瓶），界面复述一遍
// 迟早会跟规则走散 —— 第六十二轮 `is_weapon` / `can_upgrade` 那次就是这么错的。
// ---- 游戏图鉴（第六十五轮，用户 m08021 需求 2）-----------------------------
// 纯只读快照：把 C++ 的四张表原样转成 GDScript 能读的 Dictionary。
// 表现层**不许**再自己写一份数字 —— 图鉴一旦和真表分叉，就是玩家发现
// 「图鉴骗人」的第一现场。
Dictionary MagicGame::get_codex_info() const {
	Dictionary d;

	// ---- 怪物
	Array monsters;
	const auto &mobs = mt::monster_table();
	for (int i = 0; i < mt::MONSTER_COUNT; ++i) {
		const mt::MonsterDef &m = mobs[static_cast<std::size_t>(i)];
		Dictionary e;
		e["id"] = i;
		e["name"] = zh(m.name);
		e["sprite"] = zh(m.sprite);
		e["hp"] = m.hp;
		e["atk"] = m.atk;
		e["def"] = m.def;
		e["gold"] = m.gold;
		e["exp"] = m.exp;
		e["is_boss"] = (m.boss_kind != mt::BOSS_NONE);
		e["boss_kind"] = m.boss_kind;
		// 实时战斗三属性（第一百七十三改）。
		// 图鉴必须显示这三项 —— 它们是玩家决策依据（这只怪快不快、好不好打中）。
		e["speed"] = static_cast<double>(m.speed_x10) / 10.0;
		e["accuracy"] = m.accuracy;
		e["evasion"] = m.evasion;
		monsters.push_back(e);
	}
	d["monsters"] = monsters;

	// ---- 道具（含升阶材料）
	Array items;
	for (int i = 0; i < mt::ITEM_MAX; ++i) {
		if (i == mt::ITEM_NONE) {
			continue;   // 空槽不进图鉴
		}
		const mt::ItemDef &it = mt::item_def(i);
		Dictionary e;
		e["id"] = i;
		e["name"] = zh(it.name);
		e["sprite"] = zh(it.sprite);
		e["desc"] = zh(it.desc);
		e["usable_in_combat"] = it.usable_in_combat;
		e["usable_out_of_combat"] = it.usable_out_of_combat;
		e["passive"] = it.passive;
		e["is_material"] = mt::is_upgrade_material(i);
		if (mt::is_upgrade_material(i)) {
			const int tg = mt::upgrade_material_target_grade(i);
			e["target_grade"] = tg;
			e["target_grade_name"] = zh(mt::grade_name(tg));
			e["target_grade_color"] = String::utf8(mt::grade_color(tg));
		}
		items.push_back(e);
	}
	d["items"] = items;

	// ---- 书页物件
	Array books;
	for (int i = 0; i < mt::BOOK_MAX; ++i) {
		if (i == mt::BOOK_NONE) {
			continue;
		}
		const mt::BookItemDef &b = mt::book_def(i);
		Dictionary e;
		e["id"] = i;
		e["name"] = zh(b.name);
		e["sprite"] = zh(b.sprite);
		e["desc"] = zh(b.desc);
		e["w"] = b.w;
		e["h"] = b.h;
		e["weapon_class"] = b.weapon_class;
		e["weapon_class_name"] = zh(mt::weapon_class_name(b.weapon_class));
		e["cost"] = b.cost;
		e["is_weapon"] = mt::book_upgradable(i);
		e["can_upgrade"] = mt::book_upgradable(i);
		books.push_back(e);
	}
	d["books"] = books;

	// ---- 升阶图鉴：升阶材料 + 可升阶装备的完整品级成长 -----------------------
	//
	// 这些数字不能由界面自己乘：品级倍率、冷却缩减、破防/吸血门槛和每级
	// 需要的专属材料，全部从 book_data.h / bag_data.h 的同一组函数现算。
	// 升级弹框、实际结算与图鉴因此共享同一份规则。
	Array upgrades;
	Array upgradable_names;
	for (int bi = 1; bi < mt::BOOK_MAX; ++bi) {
		if (mt::book_upgradable(bi)) {
			upgradable_names.push_back(zh(mt::book_def(bi).name));
		}
	}
	for (int i = mt::ITEM_UP_GREEN; i <= mt::ITEM_UP_RED; ++i) {
		if (!mt::is_upgrade_material(i)) {
			continue;
		}
		const mt::ItemDef &it = mt::item_def(i);
		const int tg = mt::upgrade_material_target_grade(i);
		Dictionary e;
		e["kind"] = "material";
		e["id"] = i;
		e["name"] = zh(it.name);
		e["sprite"] = zh(it.sprite);
		e["desc"] = zh(it.desc);
		e["target_grade"] = tg;
		e["target_grade_name"] = zh(mt::grade_name(tg));
		e["target_grade_color"] = String::utf8(mt::grade_color(tg));
		e["targets"] = upgradable_names;
		e["drop_kill_every"] = kKillPerDrop;
		bool found_offer = false;
		for (int s = 0; s < mt::SHOP_POOL_COUNT; ++s) {
			const mt::ShopItemDef &offer = mt::shop_pool_at(s);
			if (mt::shop_pool_item_id(s) == i && offer.kind != mt::SHOP_KEY_YELLOW &&
					offer.kind != mt::SHOP_KEY_BLUE && offer.kind != mt::SHOP_KEY_RED) {
				e["shop_price"] = offer.cost;
				found_offer = true;
				break;
			}
		}
		e["shop_available"] = found_offer;
		upgrades.push_back(e);
	}
	for (int bi = mt::BOOK_SWORD; bi < mt::BOOK_MAX; ++bi) {
		if (!mt::book_upgradable(bi)) {
			continue;
		}
		const mt::BookItemDef &b = mt::book_def(bi);
		Dictionary e;
		e["kind"] = "equipment";
		e["id"] = bi;
		e["name"] = zh(b.name);
		e["sprite"] = zh(b.sprite);
		e["desc"] = zh(b.desc);
		e["w"] = b.w;
		e["h"] = b.h;
		e["is_weapon"] = mt::book_is_weapon(bi);
		e["atk_bonus_base"] = b.atk_bonus;
		e["def_bonus_base"] = b.def_bonus;
		e["cooldown_base"] = b.cooldown;
		Array levels;
		for (int g = static_cast<int>(mt::GRADE_WHITE);
				g <= static_cast<int>(mt::GRADE_RED); ++g) {
			const int material_id = mt::upgrade_material_for_grade(g);
			Dictionary lv;
			lv["grade"] = g;
			lv["grade_name"] = zh(mt::grade_name(g));
			lv["grade_color"] = String::utf8(mt::grade_color(g));
			lv["atk_pct"] = mt::grade_atk_pct(g);
			lv["atk_bonus"] = mt::grade_atk_bonus(b.atk_bonus, g);
			lv["def_bonus"] = mt::grade_atk_bonus(b.def_bonus, g);
			lv["cooldown"] = mt::grade_cooldown(b.cooldown, g);
			// 破防/吸血只属于开火武器。长矛白级自带破防；其余武器从紫级起破防。
			const bool firing = b.cooldown > 0 && mt::book_is_weapon(bi);
			lv["pierce"] = firing &&
					(mt::grade_has_pierce(g) || bi == mt::BOOK_SPEAR);
			lv["lifesteal_pct"] = firing ? mt::grade_lifesteal_pct(g) : 0;
			lv["material_id"] = material_id;
			lv["material_name"] = (material_id == mt::ITEM_NONE)
					? String()
					: zh(mt::item_def(material_id).name);
			lv["material_sprite"] = (material_id == mt::ITEM_NONE)
					? String()
					: zh(mt::item_def(material_id).sprite);
			levels.push_back(lv);
		}
		e["levels"] = levels;
		upgrades.push_back(e);
	}
	d["upgrades"] = upgrades;

	// ---- 品级（六档 + 每档的三个维度：数值 / 冷却 / 特效）
	// 图鉴要能回答「紫和金差在哪」，所以不能只给颜色。
	Array grades;
	for (int g = static_cast<int>(mt::GRADE_WHITE);
			g < static_cast<int>(mt::GRADE_MAX); ++g) {
		Dictionary e;
		e["grade"] = g;
		e["name"] = zh(mt::grade_name(g));
		e["color"] = zh(mt::grade_color(g));
		e["atk_pct"] = mt::grade_atk_pct(g);
		e["cd_delta"] = mt::grade_cd_delta(g);
		e["pierce"] = mt::grade_has_pierce(g);
		e["lifesteal_pct"] = mt::grade_lifesteal_pct(g);
		grades.push_back(e);
	}
	d["grades"] = grades;

	// ---- 钥匙与门（三种颜色的对应关系是玩家最常问的一条）
	Array keys;
	{
		const char *names[3] = {"黄钥匙", "蓝钥匙", "红钥匙"};
		const char *doors[3] = {"黄门", "蓝门", "红门"};
		const char *spr[3] = {"key_yellow", "key_blue", "key_red"};
		for (int i = 0; i < 3; ++i) {
			Dictionary e;
			e["id"] = i;
			e["name"] = zh(names[i]);
			e["door"] = zh(doors[i]);
			e["sprite"] = zh(spr[i]);
			keys.push_back(e);
		}
	}
	d["keys"] = keys;

	// ---- 场景物件：地图上能看到的每一种地块（怪物有自己的分类，不重复）
	Array tiles;
	for (int t = 0; t <= mt::TILE_FAKE_WALL; ++t) {
		if (t == mt::TILE_MONSTER) {
			continue;
		}
		const mt::TileMeta &tm = mt::tile_meta(t);
		Dictionary e;
		e["type"] = t;
		e["name"] = zh(tm.name);
		e["sprite"] = zh(tm.sprite);
		e["walkable"] = tm.walkable;
		e["desc"] = zh(tile_codex_desc(t));
		tiles.push_back(e);
	}
	d["tiles"] = tiles;

	return d;
}

Dictionary MagicGame::get_craft_info(int book_index, int bag_index) {
	const bool on_book = (book_index >= 0);

	// ---- 0. 先取出「这件东西是什么」
	int item_id = mt::ITEM_NONE;   // 旧 ItemId 空间（背包/材料用它）
	int book_id = mt::BOOK_NONE;   // 书页 id 空间（装备用它）
	int grade = 0;
	if (on_book) {
		if (book_index >= m_book_used) {
			return craft_info_none(zh("这件东西不在了"));
		}
		book_id = m_book[book_index].id;
		item_id = mt::book_to_item_id(book_id);
		grade = mt::grade_or_white(m_book[book_index].grade);
	} else {
		if (bag_index < 0 || bag_index >= m_bag_used || m_bag[bag_index].count <= 0) {
			return craft_info_none(zh("这件东西不在了"));
		}
		item_id = m_bag[bag_index].id;
		book_id = mt::item_to_book_id(item_id);
		grade = mt::grade_or_white(m_bag[bag_index].grade);
	}

	// 名字与品级：装备走 book_table，其余走 item_table。
	// ⚠️ 判据必须是「有没有书页 id」，不能写成 `d.name[0] != '\0'` ——
	//   BOOK_NONE 的名字是「空」不是空串，那个判断永远为真（第六十一轮踩过）。
	const bool has_book = (book_id != mt::BOOK_NONE);
	const String name = zh(has_book ? mt::book_def(book_id).name : mt::item_def(item_id).name);

	Dictionary d;
	d["ok"] = true;
	d["reason"] = String();
	d["name"] = name;
	d["grade"] = grade;
	d["grade_name"] = zh(mt::grade_name(grade));
	d["grade_color"] = String::utf8(mt::grade_color(grade));
	d["on_book"] = on_book;
	d["book_index"] = on_book ? book_index : -1;
	d["bag_index"] = on_book ? -1 : bag_index;
	d["capped"] = false;
	d["next_grade"] = grade;
	d["next_grade_name"] = zh(mt::grade_name(grade));
	d["need_item_id"] = mt::ITEM_NONE;
	d["need_item_name"] = String();
	d["need_count"] = 0;
	d["have_count"] = 0;
	d["missing"] = 0;
	d["ready"] = false;
	d["recipe"] = Dictionary();
	d["alt_paths"] = Array();

	// 统计背包中「与指定 item_id & grade 相同」的总件数（供同名融合/提纯用）
	auto count_bag_same = [&](int want_id, int want_grade) -> int {
		int total = 0;
		for (int i = 0; i < m_bag_used; ++i) {
			if (m_bag[i].id != want_id || m_bag[i].count <= 0) {
				continue;
			}
			if (want_grade > 0 && mt::grade_or_white(m_bag[i].grade) != want_grade) {
				continue;
			}
			total += m_bag[i].count;
		}
		return total;
	};

	// ---- 1. 升阶材料本身：告诉它能升到哪一级 + 同级提纯途径
	if (mt::is_upgrade_material(item_id)) {
		const int target = mt::upgrade_material_target_grade(item_id);
		const int have_self = bag_count_of_item(item_id);
		d["kind"] = "material";
		d["target_grade"] = target;
		d["have_count"] = have_self;
		d["title"] = name + zh("：升阶材料");
		Array lines;
		lines.push_back(zh("拖到装备/炸弹/潮汐之心上，可升至【") + zh(mt::grade_name(target)) + zh("】品级。"));
		const int next_mat = mt::next_upgrade_material(item_id);
		if (next_mat != mt::ITEM_NONE) {
			const bool can_ref = (have_self >= 2);
			lines.push_back(zh("提纯途径：2 颗 ") + name + zh(" → 1 颗 ")
					+ zh(mt::item_def(next_mat).name)
					+ (can_ref ? zh("（可提纯）") : zh("（还差 1 颗）")));
			Dictionary alt;
			alt["id"] = String("refine_mat");
			alt["label"] = zh("材料提纯");
			alt["action_text"] = zh("提纯");
			alt["desc"] = zh("2 颗 ") + name + zh(" 提纯为 1 颗 ") + zh(mt::item_def(next_mat).name)
					+ zh("（袋中 ") + num(have_self) + zh("/2）");
			alt["ready"] = can_ref;
			Dictionary rec;
			Array ins;
			ins.push_back(recipe_part(item_id, 0, 1));
			ins.push_back(recipe_part(item_id, 0, 1));
			rec["inputs"] = ins;
			rec["output"] = recipe_part(next_mat, 0, 1);
			rec["symbol"] = can_ref ? String::utf8("=") : String::utf8("…");
			alt["recipe"] = rec;
			Array alts;
			alts.push_back(alt);
			d["alt_paths"] = alts;
		} else {
			lines.push_back(zh("已是最高阶赤红圣物材料。"));
		}
		d["lines"] = lines;
		return d;
	}

	// ---- 2. 可升阶装备 / 圣物：专属材料升阶 + 同名二合一 + 跨道具催化淬炼
	if (mt::book_upgradable(book_id)) {
		d["kind"] = "upgrade";
		if (mt::grade_capped(grade)) {
			d["capped"] = true;
			d["title"] = name + zh("：已是最高品级");
			Array lines;
			lines.push_back(zh("【红】是顶阶，不需要再升。"));
			d["lines"] = lines;
			return d;
		}
		const int next = mt::grade_next(grade);
		const int need = mt::upgrade_material_for_grade(next);
		const int have = (need == mt::ITEM_NONE) ? 0 : bag_count_of_item(need);
		const bool ready = (have >= 1);
		d["next_grade"] = next;
		d["next_grade_name"] = zh(mt::grade_name(next));
		d["need_item_id"] = need;
		d["need_item_name"] = (need == mt::ITEM_NONE) ? String() : zh(mt::item_def(need).name);
		d["need_count"] = 1;
		d["have_count"] = have;
		d["missing"] = ready ? 0 : 1;
		d["ready"] = ready;
		d["title"] = name + zh(" → 【") + zh(mt::grade_name(next)) + zh("】");
		Array lines;
		lines.push_back(zh("当前：") + zh(mt::grade_name(grade)) + zh("品级"));
		if (need == mt::ITEM_NONE) {
			lines.push_back(zh("这一级没有对应的升阶材料。"));
		} else {
			lines.push_back(zh("途径① 材料升阶：") + zh(mt::item_def(need).name) + zh(" ×1（袋中 ")
					+ num(have) + zh("）")
					+ (ready ? zh(" —— 够了") : zh(" —— 还差 ") + num(1 - have) + zh(" 颗")));
		}
		if (need != mt::ITEM_NONE) {
			Dictionary rec;
			Array ins;
			ins.push_back(recipe_part(item_id, grade, 1));
			ins.push_back(recipe_part(need, 0, 1));
			rec["inputs"] = ins;
			rec["output"] = recipe_part(item_id, next, 1);
			rec["symbol"] = ready ? String::utf8("=") : String::utf8("…");
			d["recipe"] = rec;
		}

		// ---- 多途径扩展：同名融合 + 宝石/灵药淬炼 ----
		Array alts;
		if (item_id != mt::ITEM_NONE) {
			// 途径② 同名二合一
			const int dup_need = on_book ? 1 : 2;
			const int dup_have = count_bag_same(item_id, grade);
			const bool dup_ready = (dup_have >= dup_need);
			Dictionary a1;
			a1["id"] = String("dup_fuse");
			a1["label"] = zh("同名融合");
			a1["action_text"] = zh("同名融合");
			a1["desc"] = zh("消耗 1 件同款同品级 ") + name + zh(" 直接升阶（袋中 ")
					+ num(dup_have) + zh("/") + num(dup_need) + zh("）");
			a1["ready"] = dup_ready;
			Dictionary r1;
			Array in1;
			in1.push_back(recipe_part(item_id, grade, 1));
			in1.push_back(recipe_part(item_id, grade, 1));
			r1["inputs"] = in1;
			r1["output"] = recipe_part(item_id, next, 1);
			r1["symbol"] = dup_ready ? String::utf8("=") : String::utf8("…");
			a1["recipe"] = r1;
			alts.push_back(a1);

			// 途径③ 跨道具催化淬炼（宝石 / 深海灵药）
			const int cat_id = mt::upgrade_catalyst_for_book(book_id);
			if (cat_id != mt::ITEM_NONE) {
				const int cat_have = bag_count_of_item(cat_id);
				const bool cat_ready = (cat_have >= 1);
				const String cat_name = zh(mt::item_def(cat_id).name);
				Dictionary a2;
				a2["id"] = String("catalyst_forge");
				a2["label"] = (cat_id == mt::ITEM_ELIXIR) ? zh("灵魂注能") : zh("宝石淬炼");
				a2["action_text"] = (cat_id == mt::ITEM_ELIXIR) ? zh("灵药注能") : zh("宝石淬炼");
				a2["desc"] = zh("融入 ") + cat_name + zh(" ×1 直接淬炼升阶（袋中 ")
						+ num(cat_have) + zh("/1）");
				a2["ready"] = cat_ready;
				Dictionary r2;
				Array in2;
				in2.push_back(recipe_part(item_id, grade, 1));
				in2.push_back(recipe_part(cat_id, 0, 1));
				r2["inputs"] = in2;
				r2["output"] = recipe_part(item_id, next, 1);
				r2["symbol"] = cat_ready ? String::utf8("=") : String::utf8("…");
				a2["recipe"] = r2;
				alts.push_back(a2);
			}
		}
		d["alt_paths"] = alts;
		lines.push_back(zh("也可切换上方标签，通过【同名融合】或【宝石/灵药淬炼】升阶。"));
		d["lines"] = lines;
		return d;
	}

	// ---- 3. 红/蓝药水：同款二合一 + 跨系调和深海灵药
	if (mt::item_mergeable(item_id)) {
		d["kind"] = "merge";
		const int other_pot = (item_id == mt::ITEM_POTION_RED) ? mt::ITEM_POTION_BLUE : mt::ITEM_POTION_RED;
		const int other_have = bag_count_of_item(other_pot);
		const bool brew_ready = (other_have >= 1);
		Array alts;
		{
			Dictionary ab;
			ab["id"] = String("brew_elixir");
			ab["label"] = zh("跨系调和");
			ab["action_text"] = zh("调和灵药");
			ab["desc"] = zh("红药水 + 蓝药水 调和为【深海灵药】（袋中")
					+ zh(mt::item_def(other_pot).name) + zh(" ") + num(other_have) + zh("/1）");
			ab["ready"] = brew_ready;
			Dictionary rb;
			Array inb;
			inb.push_back(recipe_part(mt::ITEM_POTION_RED, 0, 1));
			inb.push_back(recipe_part(mt::ITEM_POTION_BLUE, 0, 1));
			rb["inputs"] = inb;
			rb["output"] = recipe_part(mt::ITEM_ELIXIR, 0, 1);
			rb["symbol"] = brew_ready ? String::utf8("=") : String::utf8("…");
			ab["recipe"] = rb;
			alts.push_back(ab);
		}
		d["alt_paths"] = alts;

		if (mt::grade_capped(grade)) {
			d["capped"] = true;
			d["title"] = name + zh("：已是最高品级");
			Array lines;
			lines.push_back(zh("【红】是顶阶，不能再同款合成（仍可调和深海灵药）。"));
			d["lines"] = lines;
			return d;
		}
		const int same = count_bag_same(item_id, grade);
		const int next = mt::grade_next(grade);
		const int need = on_book ? 1 : 2;
		const int have = same;
		const bool ready = (have >= need);
		const int missing = ready ? 0 : (need - have);
		d["next_grade"] = next;
		d["next_grade_name"] = zh(mt::grade_name(next));
		d["need_item_id"] = item_id;
		d["need_item_name"] = name;
		d["need_count"] = need;
		d["have_count"] = have;
		d["missing"] = missing;
		d["ready"] = ready;
		d["title"] = name + zh(" → 【") + zh(mt::grade_name(next)) + zh("】");
		Array lines;
		lines.push_back(zh("当前：") + zh(mt::grade_name(grade)) + zh("品级"));
		lines.push_back(zh("两瓶同款同品级合成一瓶升阶，或与异色药水调和为深海灵药。"));
		if (on_book) {
			lines.push_back(zh("袋里已有 ") + num(have) + zh(" 瓶同品级 —— ")
					+ (ready ? zh("够了，点上方「合成」按钮。")
							 : zh("还差 ") + num(missing) + zh(" 瓶。")));
		} else {
			lines.push_back(zh("袋里共 ") + num(have) + zh(" 瓶 —— ")
					+ (ready ? zh("够了，点上方「合成」按钮。")
							 : zh("还差 ") + num(missing) + zh(" 瓶。")));
		}
		d["lines"] = lines;
		{
			Dictionary rec;
			Array ins;
			for (int k = 0; k < need; ++k) {
				ins.push_back(recipe_part(item_id, grade, 1));
			}
			rec["inputs"] = ins;
			rec["output"] = recipe_part(item_id, next, 1);
			rec["symbol"] = ready ? String::utf8("=") : String::utf8("…");
			d["recipe"] = rec;
		}
		return d;
	}

	// ---- 4. 其余（宝石支持「攻防晶心凝聚」跨系配方，同时保留 kind="none" 兼容契约）
	d["kind"] = "none";
	if (item_id == mt::ITEM_GEM_ATK || item_id == mt::ITEM_GEM_DEF) {
		const int other_gem = (item_id == mt::ITEM_GEM_ATK) ? mt::ITEM_GEM_DEF : mt::ITEM_GEM_ATK;
		const int other_have = bag_count_of_item(other_gem);
		const bool can_heart = (other_have >= 1);
		d["title"] = name + zh("：可作淬炼催化或凝聚潮汐之心");
		Array lines;
		lines.push_back(zh("除直接镶嵌或摆上书页外，还可作为装备/炸弹的淬炼催化。"));
		lines.push_back(zh("跨系合成：攻击宝石 + 防御宝石 → 潮汐之心（袋中")
				+ zh(mt::item_def(other_gem).name) + zh(" ") + num(other_have) + zh("/1）"));
		d["lines"] = lines;
		Dictionary ah;
		ah["id"] = String("gem_heart");
		ah["label"] = zh("晶心凝聚");
		ah["action_text"] = zh("凝聚潮汐之心");
		ah["desc"] = zh("攻击宝石 + 防御宝石 融合凝聚为 1 颗【潮汐之心】");
		ah["ready"] = can_heart;
		Dictionary rh;
		Array inh;
		inh.push_back(recipe_part(mt::ITEM_GEM_ATK, 0, 1));
		inh.push_back(recipe_part(mt::ITEM_GEM_DEF, 0, 1));
		rh["inputs"] = inh;
		rh["output"] = recipe_part(mt::ITEM_REVIVE, 1, 1);
		rh["symbol"] = can_heart ? String::utf8("=") : String::utf8("…");
		ah["recipe"] = rh;
		Array alts;
		alts.push_back(ah);
		d["alt_paths"] = alts;
		return d;
	}

	d["title"] = name + zh("：不能升阶，也不能合成");
	Array lines;
	if (has_book) {
		lines.push_back(zh("它没有品级成长，摆上书页就是这个效果。"));
	} else {
		lines.push_back(zh("它没有品级成长，用掉或摆上书页就是这个效果。"));
	}
	d["lines"] = lines;
	return d;
}

Dictionary MagicGame::craft_alt_recipe(String recipe_id, int book_index, int bag_index) {
	clear_action_logs();
	const bool on_book = (book_index >= 0);
	int item_id = mt::ITEM_NONE;
	int book_id = mt::BOOK_NONE;
	int grade = 0;

	if (on_book) {
		if (book_index >= m_book_used) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("物件不存在");
			return d;
		}
		book_id = m_book[book_index].id;
		item_id = mt::book_to_item_id(book_id);
		grade = mt::grade_or_white(m_book[book_index].grade);
	} else {
		if (bag_index < 0 || bag_index >= m_bag_used || m_bag[bag_index].count <= 0) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("物件不存在");
			return d;
		}
		item_id = m_bag[bag_index].id;
		book_id = mt::item_to_book_id(item_id);
		grade = mt::grade_or_white(m_bag[bag_index].grade);
	}

	auto consume_one_bag_at = [&](int idx) {
		m_bag[idx].count -= 1;
		if (m_bag[idx].count <= 0) {
			bag_remove_at(idx);
		}
	};

	auto find_bag_item = [&](int want_id, int want_grade, int skip_idx) -> int {
		for (int i = 0; i < m_bag_used; ++i) {
			if (i == skip_idx || m_bag[i].id != want_id || m_bag[i].count <= 0) {
				continue;
			}
			if (want_grade > 0 && mt::grade_or_white(m_bag[i].grade) != want_grade) {
				continue;
			}
			return i;
		}
		return -1;
	};

	// ---- 1. 同名融合（装备 / 炸弹 / 潮汐之心 两件同品级合一）
	if (recipe_id == "dup_fuse") {
		if (!mt::book_upgradable(book_id) || item_id == mt::ITEM_NONE) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("这件东西不支持同名融合");
			return d;
		}
		if (mt::grade_capped(grade)) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("已经是最高品级");
			return d;
		}
		int partner = find_bag_item(item_id, grade, on_book ? -1 : bag_index);
		bool same_slot = false;
		if (partner < 0 && !on_book && m_bag[bag_index].count >= 2) {
			partner = bag_index;
			same_slot = true;
		}
		if (partner < 0) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("缺少同款同品级的融合素材");
			return d;
		}
		const int want_grade = mt::grade_next(grade);
		if (on_book) {
			m_book[book_index].grade = want_grade;
			consume_one_bag_at(partner);
		} else if (same_slot) {
			// 同格堆叠 >=2：扣 2 件，产出 1 件高品级
			m_bag[bag_index].count -= 2;
			if (m_bag[bag_index].count <= 0) {
				bag_remove_at(bag_index);
			}
			bag_add(item_id, 1, nullptr, want_grade);
		} else {
			// 先升目标格，再扣伙伴格
			if (m_bag[bag_index].count > 1) {
				m_bag[bag_index].count -= 1;
				consume_one_bag_at(partner);
				bag_add(item_id, 1, nullptr, want_grade);
			} else {
				m_bag[bag_index].grade = want_grade;
				consume_one_bag_at(partner);
			}
		}
		refresh_passive_flags();
		push_log(zh("同名融合成功：") + zh(mt::book_def(book_id).name)
				+ zh(" 升至【") + zh(mt::grade_name(want_grade)) + zh("】品级"));
		Dictionary d = make_result("book_upgraded", true);
		d["recipe_id"] = recipe_id;
		d["grade"] = want_grade;
		d["grade_name"] = zh(mt::grade_name(want_grade));
		d["grade_color"] = String::utf8(mt::grade_color(want_grade));
		d["book"] = book_dict();
		d["bag"] = bag_dict();
		return d;
	}

	// ---- 2. 跨道具催化淬炼（宝石 / 灵药 直接淬炼升阶）
	if (recipe_id == "catalyst_forge") {
		if (!mt::book_upgradable(book_id) || item_id == mt::ITEM_NONE) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("这件东西不支持催化淬炼");
			return d;
		}
		if (mt::grade_capped(grade)) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("已经是最高品级");
			return d;
		}
		const int cat_id = mt::upgrade_catalyst_for_book(book_id);
		const int cat_idx = (cat_id == mt::ITEM_NONE) ? -1 : find_bag_item(cat_id, 0, -1);
		if (cat_idx < 0) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("缺少淬炼催化材料：") + zh(mt::item_def(cat_id).name);
			return d;
		}
		const int want_grade = mt::grade_next(grade);
		if (on_book) {
			m_book[book_index].grade = want_grade;
			consume_one_bag_at(cat_idx);
		} else if (m_bag[bag_index].count > 1) {
			m_bag[bag_index].count -= 1;
			consume_one_bag_at(cat_idx);
			bag_add(item_id, 1, nullptr, want_grade);
		} else {
			m_bag[bag_index].grade = want_grade;
			consume_one_bag_at(cat_idx);
		}
		refresh_passive_flags();
		push_log(zh("淬炼升阶成功：") + zh(mt::book_def(book_id).name)
				+ zh(" 升至【") + zh(mt::grade_name(want_grade)) + zh("】品级"));
		Dictionary d = make_result("book_upgraded", true);
		d["recipe_id"] = recipe_id;
		d["grade"] = want_grade;
		d["grade_name"] = zh(mt::grade_name(want_grade));
		d["grade_color"] = String::utf8(mt::grade_color(want_grade));
		d["book"] = book_dict();
		d["bag"] = bag_dict();
		return d;
	}

	// ---- 3. 跨系调和：红药水 + 蓝药水 → 深海灵药
	if (recipe_id == "brew_elixir") {
		if (item_id != mt::ITEM_POTION_RED && item_id != mt::ITEM_POTION_BLUE) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("需要红药水与蓝药水调和");
			return d;
		}
		const int other_pot = (item_id == mt::ITEM_POTION_RED) ? mt::ITEM_POTION_BLUE : mt::ITEM_POTION_RED;
		const int other_idx = find_bag_item(other_pot, 0, -1);
		if (other_idx < 0) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("袋中缺少") + zh(mt::item_def(other_pot).name);
			return d;
		}
		if (on_book) {
			book_remove_at(book_index);
			consume_one_bag_at(other_idx);
		} else {
			const int hi = (bag_index > other_idx) ? bag_index : other_idx;
			const int lo = (bag_index > other_idx) ? other_idx : bag_index;
			consume_one_bag_at(hi);
			consume_one_bag_at(lo);
		}
		bag_add(mt::ITEM_ELIXIR, 1, nullptr, 0);
		refresh_passive_flags();
		push_log(zh("跨系调和成功：获得【深海灵药】×1"));
		Dictionary d = make_result("book_merged", true);
		d["recipe_id"] = recipe_id;
		d["item_id"] = mt::ITEM_ELIXIR;
		d["book"] = book_dict();
		d["bag"] = bag_dict();
		return d;
	}

	// ---- 4. 材料提纯：2 × 同级升阶材料 → 1 × 高一级升阶材料
	if (recipe_id == "refine_mat") {
		const int next_mat = mt::next_upgrade_material(item_id);
		if (on_book || next_mat == mt::ITEM_NONE) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("该材料无法继续提纯");
			return d;
		}
		if (bag_count_of_item(item_id) < 2) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("需要 2 颗同级材料才能提纯");
			return d;
		}
		// 扣掉 2 颗材料（支持同格堆叠或分格）
		int need_rem = 2;
		for (int i = m_bag_used - 1; i >= 0 && need_rem > 0; --i) {
			if (m_bag[i].id != item_id || m_bag[i].count <= 0) {
				continue;
			}
			const int take = (m_bag[i].count >= need_rem) ? need_rem : m_bag[i].count;
			m_bag[i].count -= take;
			need_rem -= take;
			if (m_bag[i].count <= 0) {
				bag_remove_at(i);
			}
		}
		bag_add(next_mat, 1, nullptr, 0);
		refresh_passive_flags();
		push_log(zh("材料提纯成功：获得【") + zh(mt::item_def(next_mat).name) + zh("】×1"));
		Dictionary d = make_result("book_upgraded", true);
		d["recipe_id"] = recipe_id;
		d["item_id"] = next_mat;
		d["book"] = book_dict();
		d["bag"] = bag_dict();
		return d;
	}

	// ---- 5. 晶心凝聚：攻击宝石 + 防御宝石 → 潮汐之心
	if (recipe_id == "gem_heart") {
		if (item_id != mt::ITEM_GEM_ATK && item_id != mt::ITEM_GEM_DEF) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("需要攻击宝石与防御宝石凝聚");
			return d;
		}
		const int other_gem = (item_id == mt::ITEM_GEM_ATK) ? mt::ITEM_GEM_DEF : mt::ITEM_GEM_ATK;
		const int other_idx = find_bag_item(other_gem, 0, -1);
		if (other_idx < 0) {
			Dictionary d = make_result("book_fail", false);
			d["reason"] = zh("袋中缺少") + zh(mt::item_def(other_gem).name);
			return d;
		}
		if (on_book) {
			book_remove_at(book_index);
			consume_one_bag_at(other_idx);
		} else {
			const int hi = (bag_index > other_idx) ? bag_index : other_idx;
			const int lo = (bag_index > other_idx) ? other_idx : bag_index;
			consume_one_bag_at(hi);
			consume_one_bag_at(lo);
		}
		bag_add(mt::ITEM_REVIVE, 1, nullptr, static_cast<int>(mt::GRADE_WHITE));
		refresh_passive_flags();
		push_log(zh("晶心凝聚成功：获得【潮汐之心】×1"));
		Dictionary d = make_result("book_merged", true);
		d["recipe_id"] = recipe_id;
		d["item_id"] = mt::ITEM_REVIVE;
		d["book"] = book_dict();
		d["bag"] = bag_dict();
		return d;
	}

	Dictionary d = make_result("book_fail", false);
	d["reason"] = zh("未知的合成途径");
	return d;
}

bool MagicGame::item_usable(int index, String &out_reason) const {
	out_reason = String();
	if (index < 0 || index >= m_bag_used) {
		out_reason = zh("道具不存在");
		return false;
	}
	const mt::BagSlot &slot = m_bag[index];
	const mt::ItemDef &def = mt::item_def(slot.id);

	if (slot.count <= 0 || !mt::item_id_valid(slot.id)) {
		out_reason = zh("道具不存在");
		return false;
	}
	// 被动道具永远不主动使用，由 C++ 在恰当时机自动消耗
	if (def.passive) {
		out_reason = zh("被动生效，无需使用");
		return false;
	}
	// 逐回合战斗中：只看 usable_in_combat
	if (m_in_combat) {
		if (!def.usable_in_combat) {
			out_reason = zh("战斗中无法使用");
			return false;
		}
	} else if (!def.usable_out_of_combat) {
		out_reason = zh("此时无法使用");
		return false;
	}

	// ---- 具体道具的额外前置条件 ----
	switch (slot.id) {
		case mt::ITEM_POTION_RED:
			if (m_hp >= m_max_hp) {
				out_reason = zh("体力已满");
				return false;
			}
			break;
		case mt::ITEM_ELIXIR:
			// 深海灵药是"回满"，满血时用就是浪费，同样拦下
			if (m_hp >= m_max_hp) {
				out_reason = zh("体力已满");
				return false;
			}
			break;
		case mt::ITEM_BOMB: {
			int bx = 0;
			int by = 0;
			if (!find_bomb_target(bx, by)) {
				out_reason = zh("面前没有怪物");
				return false;
			}
			break;
		}
		default:
			break;
	}
	return true;
}

bool MagicGame::apply_item_effect(int item_id, int grade, String &out_reason) {
	out_reason = String();
	// ★ 第六十二轮：药水的恢复量/上限成长随品级放大。品级只对药水有意义，
	//   其它分支根本不看这个参数（而且非可升级道具的 grade 恒 0，
	//   经 grade_or_white 兜成白级 = 倍率 100%，数值与第六十一轮完全一致）。
	const int g = mt::grade_or_white(grade);
	switch (item_id) {
		case mt::ITEM_POTION_RED: {
			if (m_hp >= m_max_hp) {
				out_reason = zh("体力已满");
				return false;
			}
			const int before = m_hp;
			// ★ 第六十一轮：按比例（下限仍是旧的 300，前几层手感不变）
			// ★ 第六十二轮：再乘品级倍率（白 100% / 绿 140% / 红 400%）。
			m_hp += mt::grade_scaled_amount(mt::potion_red_heal(m_max_hp), g);
			if (m_hp > m_max_hp) {
				m_hp = m_max_hp;
			}
			push_log(zh("喝下红药水，恢复 ") + num(m_hp - before) + zh(" 点 HP"));
			return true;
		}
		case mt::ITEM_POTION_BLUE: {
			// 加上限，任何情况下都有效（满血也不例外）
			// ★ 第六十一轮：按比例（下限仍是旧的 100）。基准排除药水自己的
			//   累计贡献 —— 否则玩家连喝 8 瓶就是 1.06^8 ≈ 1.59 倍复利。
			// ★ 第六十二轮：品级倍率加在成长量上，且累计计入 m_potion_maxhp_gain，
			//   保证 potion_maxhp_base() 仍然只扣掉「药水自己贡献的那部分」。
			const int gain = mt::grade_scaled_amount(mt::potion_blue_maxhp(potion_maxhp_base()), g);
			m_max_hp += gain;
			m_hp += gain;
			m_potion_maxhp_gain += gain;
			push_log(zh("喝下蓝药水，生命上限 +") + num(gain));
			return true;
		}
		case mt::ITEM_ELIXIR: {
			if (m_hp >= m_max_hp) {
				out_reason = zh("体力已满");
				return false;
			}
			const int before = m_hp;
			m_hp = m_max_hp;
			push_log(zh("饮下深海灵药，恢复 ") + num(m_hp - before) + zh(" 点 HP"));
			return true;
		}
		case mt::ITEM_GEM_ATK: {
			// ★ 第六十一轮：按比例。基准是 gem_atk_base()（当前攻击 - 宝石
			//   累计贡献），所以宝石不会互相放大成复利，只随升级/大剑/商店成长。
			const int gain = mt::gem_atk_gain(gem_atk_base());
			m_atk += gain;
			m_gem_atk_gain += gain;
			push_log(zh("镶嵌攻击宝石，攻击 +") + num(gain));
			return true;
		}
		case mt::ITEM_GEM_DEF: {
			const int gain = mt::gem_def_gain(gem_def_base());
			m_def += gain;
			m_gem_def_gain += gain;
			push_log(zh("镶嵌防御宝石，防御 +") + num(gain));
			return true;
		}
		case mt::ITEM_SWORD:
			m_atk += mt::SWORD_ATK;
			push_log(zh("挥舞大剑，攻击 +") + num(mt::SWORD_ATK));
			return true;
		case mt::ITEM_DAGGER: {
			const int gain = mt::grade_atk_bonus(mt::book_def(mt::BOOK_DAGGER).atk_bonus, g);
			m_atk += gain;
			push_log(zh("使用淬毒短匕，攻击 +") + num(gain));
			return true;
		}
		case mt::ITEM_SPEAR: {
			const int gain = mt::grade_atk_bonus(mt::book_def(mt::BOOK_SPEAR).atk_bonus, g);
			m_atk += gain;
			push_log(zh("使用骨刺长矛，攻击 +") + num(gain));
			return true;
		}
		case mt::ITEM_SHIELD:
			m_def += mt::SHIELD_DEF;
			push_log(zh("举起大盾，防御 +") + num(mt::SHIELD_DEF));
			return true;
		case mt::ITEM_BOMB: {
			int bx = 0;
			int by = 0;
			if (!find_bomb_target(bx, by)) {
				out_reason = zh("面前没有怪物");
				return false;
			}
			mt::Cell &target = cell_at(bx, by);
			const int mon_id = target.monster_id;
			const mt::MonsterDef &m = mt::monster_table()[mon_id];
			const int cur = (target.monster_hp > 0) ? static_cast<int>(target.monster_hp) : m.hp;
			// ★ 第六十一轮：削血改按比例（基准是怪物**满血**表值，不是剩余血量），
			//   下限仍是旧的 400 —— 前几层怪血量不到 400，纯比例会把炸弹削成
			//   17~80 点伤害，前期手感全变。
			int rest = cur - mt::bomb_damage_graded(static_cast<int>(m.hp), g);
			// **炸弹永不击杀**：至少留 1 点血给玩家补刀。
			// 若允许炸死，炸弹就成了"用金币直接换金币 + 经验"的刷资源工具，
			// 战斗与成长曲线都会被绕开。
			if (rest < 1) {
				rest = 1;
			}
			// monster_hp 用 0 表示满血，所以写回时必须 >= 1，否则等于"炸了个寂寞"
			target.monster_hp = static_cast<uint16_t>(rest);
			push_log(zh("引爆炸弹，") + zh(m.name) + zh(" 剩余 ") + num(rest) + zh(" HP"));
			return true;
		}
		case mt::ITEM_SCROLL_TP: {
			// 回城卷轴：回到本层落点（与本层楼梯/出生点一致）
			place_on_floor_entry(m_floor, true);
			push_log(zh("展开回城卷轴，回到了本层入口"));
			return true;
		}
		case mt::ITEM_COST_PEARL: {
			m_cost_bonus += 1;
			push_log(zh("吸收海魂扩容珠，武器 Cost 上限 +1（当前上限 ") + num(weapon_cost_cap()) + zh("）"));
			return true;
		}
		case mt::ITEM_REVIVE:
			// 被动道具，走到这里说明调用方漏判，不给用
			out_reason = zh("被动生效，无需使用");
			return false;
		default: {
			const int bid = mt::item_to_book_id(item_id);
			if (mt::book_is_weapon(bid)) {
				const mt::BookItemDef &wd = mt::book_def(bid);
				const int gain = mt::grade_atk_bonus(wd.atk_bonus, g);
				m_atk += gain;
				push_log(zh("研习") + zh(wd.name) + zh("，攻击 +") + num(gain));
				return true;
			}
			out_reason = zh("道具不存在");
			return false;
		}
	}
}

bool MagicGame::try_revive() {
	if (!m_revive_armed || m_hp > 0) {
		return false;
	}
	// 先消耗背包里的；背包没有再看书页上摆着的那颗。
	bool consumed = false;
	int used_grade = static_cast<int>(mt::GRADE_WHITE);
	for (int i = 0; i < m_bag_used; ++i) {
		if (m_bag[i].id == mt::ITEM_REVIVE) {
			used_grade = mt::grade_or_white(m_bag[i].grade);
			m_bag[i].count -= 1;
			if (m_bag[i].count <= 0) {
				bag_remove_at(i);
			}
			consumed = true;
			break;
		}
	}
	if (!consumed) {
		for (int i = 0; i < m_book_used; ++i) {
			if (m_book[i].id == mt::BOOK_TIDE_HEART && m_book[i].durability_left > 0) {
				used_grade = mt::grade_or_white(m_book[i].grade);
				book_remove_at(i); // 一次性：直接摘下来
				consumed = true;
				break;
			}
		}
	}
	const int surge_pct = mt::revive_maxhp_surge_pct(used_grade);
	if (surge_pct > 0) {
		const int bonus = (m_max_hp * surge_pct) / 100;
		m_max_hp += bonus;
	}
	m_hp = m_max_hp;
	m_invincible_turns = (used_grade >= static_cast<int>(mt::GRADE_PURPLE)) ? 2 : 1;
	push_log(zh("潮汐之心碎裂，你被潮水托回了人间（HP 回满，")
			+ num(m_invincible_turns) + zh(" 回合无敌")
			+ (surge_pct > 0 ? (zh("，生命上限 +") + num(surge_pct) + zh("%")) : String())
			+ zh("）"));
	refresh_passive_flags();
	return true;
}

bool MagicGame::find_bomb_target(int &out_x, int &out_y) const {
	// 面前优先，其次四向相邻——与 begin_combat 的取目标顺序一致，
	// 否则玩家会看到"面板说可用、扔出去炸了另一只"这种怪事。
	const int first_x = m_px + m_fx;
	const int first_y = m_py + m_fy;
	if (in_bounds(first_x, first_y) && cell_at(first_x, first_y).type == mt::TILE_MONSTER) {
		out_x = first_x;
		out_y = first_y;
		return true;
	}
	const int dirs[4][2] = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } };
	for (int i = 0; i < 4; ++i) {
		const int nx = m_px + dirs[i][0];
		const int ny = m_py + dirs[i][1];
		if (in_bounds(nx, ny) && cell_at(nx, ny).type == mt::TILE_MONSTER) {
			out_x = nx;
			out_y = ny;
			return true;
		}
	}
	return false;
}

Dictionary MagicGame::get_bag_info() const {
	return bag_dict();
}

Dictionary MagicGame::use_item(int index) {
	clear_action_logs();

	String reason;
	if (!item_usable(index, reason)) {
		// 槽位越界时 item_id 只能给 ITEM_NONE，UI 据此什么都不演
		const int item_id = (index >= 0 && index < m_bag_used) ? m_bag[index].id : mt::ITEM_NONE;
		push_log(reason);
		Dictionary d = make_result("bag_fail", false);
		d["reason"] = reason;
		d["item_id"] = item_id;
		return d;
	}

	const int item_id = m_bag[index].id;
	// ★ 第六十二轮：把这一格的品级一起传下去 —— 绿药水应该按绿级回血。
	if (!apply_item_effect(item_id, m_bag[index].grade, reason)) {
		push_log(reason);
		Dictionary d = make_result("bag_fail", false);
		d["reason"] = reason;
		d["item_id"] = item_id;
		return d;
	}

	// 扣掉一件；空了就整格移除（后面的槽前移）
	m_bag[index].count -= 1;
	int remain = m_bag[index].count;
	const int slot = index;
	if (remain <= 0) {
		bag_remove_at(index);
		remain = 0;
	}
	refresh_passive_flags();

	Dictionary d = make_result("bag_used", true);
	d["item_id"] = item_id;
	d["count"] = remain;
	d["slot"] = slot;
	return d;
}

Dictionary MagicGame::drop_item(int index) {
	clear_action_logs();

	if (index < 0 || index >= m_bag_used) {
		push_log(zh("道具不存在"));
		Dictionary d = make_result("bag_fail", false);
		d["reason"] = zh("道具不存在");
		d["item_id"] = mt::ITEM_NONE;
		return d;
	}

	const int item_id = m_bag[index].id;
	m_bag[index].count -= 1;
	int remain = m_bag[index].count;
	const int slot = index;
	if (remain <= 0) {
		bag_remove_at(index);
		remain = 0;
	}
	refresh_passive_flags();

	push_log(zh("丢掉了 1 个") + zh(mt::item_def(item_id).name));
	Dictionary d = make_result("bag_dropped", true);
	d["item_id"] = item_id;
	d["count"] = remain;
	d["slot"] = slot;
	return d;
}

Dictionary MagicGame::use_all_items() {
	clear_action_logs();

	int used = 0;
	// 从后往前扫：用光的格子会被移除、后面的槽前移，
	// 倒序扫描才不会漏格、也不用反复重排。
	for (int i = m_bag_used - 1; i >= 0; --i) {
		String reason;
		if (!item_usable(i, reason)) {
			continue; // 不可用的原样留着（满血药水、被动道具、战斗外的卷轴…）
		}
		const int item_id = m_bag[i].id;
		String effect_reason;
		// ★ 第六十二轮：带上这一格的品级（药水按品级放大效果）。
		if (!apply_item_effect(item_id, m_bag[i].grade, effect_reason)) {
			continue;
		}
		m_bag[i].count -= 1;
		if (m_bag[i].count <= 0) {
			bag_remove_at(i);
		}
		used += 1;
	}
	refresh_passive_flags();

	Dictionary d;
	d["ok"] = true;
	d["type"] = zh("bag_used");
	d["used"] = used;
	d["kept"] = m_bag_used;
	d["log"] = m_action_logs;
	d["stats"] = stats_dict();
	return d;
}

Dictionary MagicGame::use_selected_item(int index) {
	// 兼容旧接口：面板/旧测试仍可能按这个名字调
	return use_item(index);
}

// ============================================================================
//  存档路径解析
//
//  契约要求存到 user://save.json。但某些受限环境（本机沙箱、只读打包目录）
//  下 user:// 不可写（FileAccess::open 返回 error 7），此时自动回退到
//  res://save.json，保证存档功能在任何环境下都可用。
//  传入的绝对路径 / 其他协议路径原样返回，由调用方负责。
// ============================================================================
String MagicGame::resolve_save_path(const String &path) const {
	// 只处理 user:// 前缀，其余原样返回
	if (!path.begins_with("user://")) {
		return path;
	}
	// 探测 user:// 是否**真的可写**。
	// 注意：DirAccess::open("user://") 只能证明目录"存在"，不能证明"可写"——
	// 受限环境（沙箱 / 只读 AppData）里目录存在但写入仍会失败。
	// 因此必须实际写一个探针文件来判定，否则会误判为可写然后 save 失败。
	{
		Ref<FileAccess> probe = FileAccess::open("user://.write_probe", FileAccess::WRITE);
		if (probe.is_null()) {
			// user:// 不可用 -> 回退到项目目录
			return String("res://save.json");
		}
		probe->store_string("1");
		probe->close();
		// 探针写入成功：删掉，别留垃圾文件
		Ref<DirAccess> d = DirAccess::open("user://");
		if (d.is_valid()) {
			d->remove(".write_probe");
		}
	}
	return path;
}

// ============================================================================
//  存读档：JSON + FileAccess（契约 §3）
// ============================================================================
bool MagicGame::save_game(const String &path) {
	const String resolved = resolve_save_path(path);
	Ref<FileAccess> file = FileAccess::open(resolved, FileAccess::WRITE);
	if (file.is_null()) {
		return false;
	}

	// 统计每个格子被改动的部分也要存，否则读档后开过的门会复原。
	// 用"楼层:y:x:type:monster_id"的紧凑字符串数组表示全部非静态格。
	Array grid_overrides;
	for (int f = 1; f <= mt::MAX_FLOOR; ++f) {
		const mt::FloorData &fd = mt::floor_data(f);
		for (int y = 0; y < mt::MAP_H; ++y) {
			for (int x = 0; x < mt::MAP_W; ++x) {
				const mt::Cell &cur = m_grid[f - 1][y][x];
				const mt::Cell &orig = fd.cells[y][x];
				if (cur.type != orig.type || cur.monster_id != orig.monster_id) {
					Dictionary entry;
					entry["f"] = f;
					entry["x"] = x;
					entry["y"] = y;
					entry["t"] = static_cast<int>(cur.type);
					entry["m"] = static_cast<int>(cur.monster_id);
					grid_overrides.push_back(entry);
				}
			}
		}
	}

	Dictionary root;
	// ★ 第六十六轮：存档版本号 2。
	//   v1 是 10 关时代的老存档 —— 楼层编号、怪物表、BOSS 门禁全部对不上，
	//   硬读进来会得到一张「楼层号合法但内容完全错位」的地图，
	//   而且 BOSS 门禁改成了扫格子，老档的 boss_dead 标志也不再有任何意义。
	//   所以直接拒绝，让玩家开新局，而不是读出一个看起来能玩、实际会卡死的局。
	root["version"] = 2;
	root["floor"] = m_floor;
	// 存档面板要显示「章-关」，但**不许自己写章节区间表**（见 game_data.h）。
	// 存的时候顺手带上，菜单读现成的。
	root["level_label"] = get_level_label();
	root["px"] = m_px;
	root["py"] = m_py;
	root["fx"] = m_fx;
	root["fy"] = m_fy;
	root["hp"] = m_hp;
	root["max_hp"] = m_max_hp;
	root["atk"] = m_atk;
	root["def"] = m_def;
	// ★ 第六十一轮：宝石累计贡献要落盘。
	//   它是按比例的「基准」的一部分（见 gem_atk_base()）。不存的话读档后
	//   基准变成整个 m_atk，之后的宝石又开始复利 —— 同一份存档，
	//   读一次档就多一档收益，玩家会发现存档比不存档更强。
	root["gem_atk_gain"] = m_gem_atk_gain;
	root["gem_def_gain"] = m_gem_def_gain;
	root["potion_maxhp_gain"] = m_potion_maxhp_gain;
	root["gold"] = m_gold;
	root["exp"] = m_exp;
	root["level"] = m_level;
	root["cost_bonus"] = m_cost_bonus;
	root["fate_clues"] = m_fate_clues;
	root["abyss_contract"] = m_abyss_contract;
	root["purify_sigil"] = m_purify_sigil;
	root["clue_mask"] = static_cast<int>(m_clue_mask);
	{
		Array used_arr;
		for (int f = 0; f < mt::MAX_FLOOR; ++f) {
			used_arr.push_back(static_cast<int>(m_fate_used[f]));
		}
		root["fate_used"] = used_arr;
	}
	root["key_yellow"] = m_key_yellow;
	root["key_blue"] = m_key_blue;
	root["key_red"] = m_key_red;
	root["victory"] = m_victory;
	// 第六十一轮：击杀计数决定材料掉落节奏，必须落盘 ——
	// 否则读一次档就把「再打两只就掉」清零，玩家读档会变成更好的选择。
	root["kills"] = m_kills;
	Array floor_flags;
	for (int f = 0; f < mt::MAX_FLOOR; ++f) {
		floor_flags.push_back(static_cast<int>(m_floor_flags[f]));
	}
	root["floor_flags"] = floor_flags;
	root["grid"] = grid_overrides;

	// 背包：紧凑数组，只存非空格（契约 BAG_SPEC §6）
	// 用数组而非定长 12 格，存档可读性更好，也不会因为改 BAG_CAP 而失效。
	Array bag_arr;
	for (int i = 0; i < m_bag_used; ++i) {
		Dictionary e;
		e["id"] = m_bag[i].id;
		e["count"] = m_bag[i].count;
		e["grade"] = m_bag[i].grade;
		bag_arr.push_back(e);
	}
	root["bag"] = bag_arr;

	// 书页（契约 BOOK_SPEC §5）：只存「摆在哪」和「还剩多少冷却/耐久」。
	// 未摆放区不单独存 —— 它就是 bag 里那些没被 placements 认领的件数。
	// 读档时按「bag 减去 placements」还原，所以这两份数据必须能对上账；
	// 对不上（旧存档 / 手改存档）时以 bag 为准，多出来的物件自动进背包。
	Array book_arr;
	for (int i = 0; i < m_book_used; ++i) {
		Dictionary e;
		e["id"] = m_book[i].id;
		e["x"] = m_book[i].x;
		e["y"] = m_book[i].y;
		e["cd"] = m_book[i].cooldown_left;
		e["dur"] = m_book[i].durability_left;
		e["grade"] = m_book[i].grade;
		e["rot"] = mt::book_norm_rot(m_book[i].rot);
		book_arr.push_back(e);
	}
	root["book"] = book_arr;

	// 书页本身（第六十轮）：存形状/旋转/位置。「哪格有页」是由这些推出来的，
	// 不存第二份 —— 存了就要维护同步，而它永远能由 shape+rot+x+y 算回来。
	Array pages_arr;
	for (int i = 0; i < m_page_used; ++i) {
		Dictionary e;
		e["shape"] = m_pages[i].shape;
		e["rot"] = m_pages[i].rot;
		e["x"] = m_pages[i].x;
		e["y"] = m_pages[i].y;
		pages_arr.push_back(e);
	}
	root["pages"] = pages_arr;

	const String json = JSON::stringify(root, "", false);
	file->store_string(json);
	file->close();
	return true;
}

bool MagicGame::load_game(const String &path) {
	const String resolved = resolve_save_path(path);
	if (!FileAccess::file_exists(resolved)) {
		return false;
	}
	Ref<FileAccess> file = FileAccess::open(resolved, FileAccess::READ);
	if (file.is_null()) {
		return false;
	}
	const String text = file->get_as_text();
	file->close();

	const Variant parsed = JSON::parse_string(text);
	if (parsed.get_type() != Variant::DICTIONARY) {
		return false;
	}
	const Dictionary root = parsed;

	// ★ 第六十六轮：只认版本 2（58 关）。老存档（v1，10 关）楼层与怪物表全部
	//   错位，BOSS 门禁也改成了扫格子，读进来会得到一个看似合法、实则错乱的局，
	//   所以宁可拒绝 —— 让玩家开新局，也不要读出一个会卡死的局。
	const int version = static_cast<int>(root.get("version", 0));
	if (version != 2) {
		UtilityFunctions::print(zh("存档版本不匹配（读到 v"), version, zh("，需要 v2）："), resolved);
		return false;
	}

	// 先回到全新一局，再覆盖存档里的字段，保证缺字段时也有合法状态
	reset();

	m_floor = static_cast<int>(root.get("floor", 1));
	if (m_floor < 1) {
		m_floor = 1;
	}
	if (m_floor > mt::MAX_FLOOR) {
		m_floor = mt::MAX_FLOOR;
	}
	m_px = static_cast<int>(root.get("px", 1));
	m_py = static_cast<int>(root.get("py", 1));
	m_fx = static_cast<int>(root.get("fx", 0));
	m_fy = static_cast<int>(root.get("fy", 1));
	m_hp = static_cast<int>(root.get("hp", mt::INIT_HP));
	m_max_hp = static_cast<int>(root.get("max_hp", mt::INIT_MAX_HP));
	m_atk = static_cast<int>(root.get("atk", mt::INIT_ATK));
	m_def = static_cast<int>(root.get("def", mt::INIT_DEF));
	// ★ 第六十一轮：老存档没有这两个键。此时把「宝石贡献」当成 0，
	//   也就是基准取整个 m_atk —— 这正是改革前老存档的真实情况：
	//   那些宝石是固定值加的，本来就没有比例成分。
	//   绝不能倒推（比如按 8% 反算），反算出来的数是编的。
	m_gem_atk_gain = static_cast<int>(root.get("gem_atk_gain", 0));
	m_gem_def_gain = static_cast<int>(root.get("gem_def_gain", 0));
	// ★ 老存档没有这个键 ⇒ 当成 0（基准取整个 m_max_hp）。
	//   这正是改革前的真实情况：那些蓝药水是固定 +100 加的，没有比例成分。
	m_potion_maxhp_gain = static_cast<int>(root.get("potion_maxhp_gain", 0));
	m_gold = static_cast<int>(root.get("gold", 0));
	m_exp = static_cast<int>(root.get("exp", 0));
	m_level = static_cast<int>(root.get("level", 1));
	m_cost_bonus = static_cast<int>(root.get("cost_bonus", 0));
	m_fate_clues = static_cast<int>(root.get("fate_clues", 0));
	m_abyss_contract = static_cast<int>(root.get("abyss_contract", 0));
	m_purify_sigil = static_cast<bool>(root.get("purify_sigil", m_fate_clues >= 5));
	{
		const int fallback_mask = m_fate_clues > 0 ? ((1 << std::min(6, m_fate_clues)) - 1) : 0;
		m_clue_mask = static_cast<uint8_t>(static_cast<int>(root.get("clue_mask", fallback_mask)) & 0x3F);
	}
	{
		const Array used_arr = root.get("fate_used", Array());
		for (int f = 0; f < used_arr.size() && f < mt::MAX_FLOOR; ++f) {
			m_fate_used[f] = static_cast<uint8_t>(static_cast<int>(used_arr[f]) & 0x7F);
		}
	}
	m_key_yellow = static_cast<int>(root.get("key_yellow", 0));
	m_key_blue = static_cast<int>(root.get("key_blue", 0));
	m_key_red = static_cast<int>(root.get("key_red", 0));
	m_victory = static_cast<bool>(root.get("victory", false));
	m_kills = static_cast<int>(root.get("kills", 0));
	{
		const Array saved_flags = root.get("floor_flags", Array());
		for (int f = 0; f < saved_flags.size() && f < mt::MAX_FLOOR; ++f) {
			const int v = static_cast<int>(saved_flags[f]);
			m_floor_flags[f] = static_cast<uint8_t>(v & 7);
		}
	}
	m_shop_open = false;
	// 读档后重抽货架：种子由存档里的楼层与金币派生，
	// 保证同一份存档反复读取看到的是同一批商品（不落盘也能复现）。
	m_shop_rng = 0x9E3779B9u ^ (static_cast<uint32_t>(m_floor) * 2654435761u) ^
			(static_cast<uint32_t>(m_gold) * 40503u);
	if (m_shop_rng == 0) {
		m_shop_rng = 0x9E3779B9u;
	}
	roll_shop_offers();

	// 还原背包（契约 BAG_SPEC §6）
	// 旧存档没有 bag 字段：root.get 返回空 Array，等价于空背包，**不报错**。
	// 单条数据非法（id 越界 / count 不在 1..BAG_STACK_MAX）时跳过该条，
	// 而不是整份存档读取失败——容错优先，玩家不该因为一条脏数据丢进度。
	{
		const Array bag_arr = root.get("bag", Array());
		for (int i = 0; i < bag_arr.size(); ++i) {
			const Variant &entry = bag_arr[i];
			if (entry.get_type() != Variant::DICTIONARY) {
				continue;
			}
			const Dictionary ed = entry;
			const int id = static_cast<int>(ed.get("id", 0));
			const int cnt = static_cast<int>(ed.get("count", 0));
			if (!mt::item_id_valid(id)) {
				continue;
			}
			if (cnt <= 0 || cnt > mt::BAG_STACK_MAX) {
				continue;
			}
			if (m_bag_used >= mt::BAG_CAP) {
				break;
			}
			m_bag[m_bag_used].id = id;
			m_bag[m_bag_used].count = cnt;
			// ★ 第六十一轮：老存档没有 grade 键 → 默认白级（1）。
			//   非法值一律退回白，不留 0/越界进去。
			// ★ 第六十二轮：只有**可升级道具**（武器/防具/红蓝药水）才带品级，
			//   其余道具恒 0 —— 与 bag_add() 的归一化保持同一口径。
			//   这里若一律给 1，读档后的宝石/材料会与拾取来的同类
			//   （grade 0）分到两格，永远堆不起来。
			const int g = static_cast<int>(ed.get("grade", static_cast<int>(mt::GRADE_WHITE)));
			m_bag[m_bag_used].grade =
					mt::item_gradeable(id) ? mt::grade_or_white(g) : 0;
			m_bag_used += 1;
		}
	}
	refresh_passive_flags();

	// 还原书页本身（第六十轮）。
	//
	// ★ 顺序很重要：**必须先还原书页，再还原摆在上面的道具**。
	//   因为 book_cell_blocked() 现在会判「脚下有没有书页」，
	//   如果先还原道具，它们会因为「页还没铺」而被全部跳过 —— 又是一次
	//   「整页东西凭空消失」。
	//
	// 老存档（**没有 pages 键**）：用真书页铺满整个 6×5（见 book_fill_whole_area），
	// 存档里已摆的道具不会因为「脚下没页」而变非法，同时玩家仍能看见书页。
	//
	// ★ 「键不存在」和「键存在但是空数组」必须分开判！
	//   前者才是老存档（那个版本还没有书页概念）；
	//   后者是玩家**把所有书页都拿走了**之后的存档 —— 那时候区域里本来就
	//   该一格都没有页，道具也就一个都摆不下。如果这两种情况都当成老存档
	//   铺满，玩家会发现「我把页全收了，读档后又长回来了」。
	if (!root.has("pages")) {
		book_fill_whole_area();
	} else {
		const Array pages_arr = root.get("pages", Array());
		{
			// reset() 已经铺了开局的 2 张，这里要清掉重铺，否则会重复。
			m_page_used = 0;
			for (int i = 0; i < pages_arr.size(); ++i) {
				const Variant &entry = pages_arr[i];
				if (entry.get_type() != Variant::DICTIONARY) {
					continue;
				}
				const Dictionary ed = entry;
				const int shape = static_cast<int>(ed.get("shape", 0));
				if (!mt::page_shape_valid(shape)) {
					continue;
				}
				const int rot = static_cast<int>(ed.get("rot", 0));
				const int x = static_cast<int>(ed.get("x", 0));
				const int y = static_cast<int>(ed.get("y", 0));
				if (m_page_used >= mt::BOOK_CELLS) {
					break;
				}
				if (!book_page_ok(shape, rot, x, y, -1)) {
					continue; // 存档坏了（越界/重叠），跳过这张
				}
				mt::BookPage &p = m_pages[m_page_used];
				p.shape = shape;
				p.rot = ((rot % 4) + 4) % 4;
				p.x = x;
				p.y = y;
				m_page_used += 1;
			}
		}
	}

	// 还原书页（契约 BOOK_SPEC §5）
	// 旧存档没有 book 字段：root.get 返回空 Array，等价于空白书页 + 满背包，**不报错**。
	//
	// ★ 这里**不能**从背包「认领」物件。
	// 早先的实现是每条 placements 记录都去 m_bag 里找一件同 id 的扣掉，理由是
	// 「书页上的东西应该来自背包」。这个理由在运行时成立（place_book_item 会扣背包），
	// 但**在存档里不成立**：save_game 写下的 bag 是 m_bag —— 摆上书页的物件
	// 早就从 m_bag 里扣掉了，所以存档里的 bag 里根本没有它们。
	// 于是读档时每一条都认领失败、被跳过 ⇒ **整页东西凭空消失，而且不在背包里**
	// （玩家存档再读档，辛苦摆好的书页全没了，还找不回来）。
	//
	// 正确的不变量是：玩家拥有的 = bag ∪ book。
	// 存档里 bag 写 m_bag、book 写 m_book，两者互不重叠；读档各还原各的即可。
	// 这里只校验「这件东西能不能放在这个位置」，不校验它从哪来。
	{
		const Array book_arr = root.get("book", Array());
		for (int i = 0; i < book_arr.size(); ++i) {
			const Variant &entry = book_arr[i];
			if (entry.get_type() != Variant::DICTIONARY) {
				continue;
			}
			const Dictionary ed = entry;
			const int book_id = static_cast<int>(ed.get("id", 0));
			if (!mt::book_id_valid(book_id)) {
				continue;
			}
			const mt::BookItemDef &def = mt::book_def(book_id);
			const int x = static_cast<int>(ed.get("x", 0));
			const int y = static_cast<int>(ed.get("y", 0));
			const int norm_rot = mt::book_norm_rot(static_cast<int>(ed.get("rot", 0)));
			int pw = 1;
			int ph = 1;
			mt::book_item_size(book_id, norm_rot, pw, ph);
			if (!mt::book_fits(x, y, pw, ph) || m_book_used >= mt::BOOK_CELLS) {
				continue;
			}
			if (book_cell_blocked(x, y, pw, ph, -1)) {
				continue; // 重叠 = 存档坏了，跳过该件
			}
			mt::BookPlacement &p = m_book[m_book_used];
			p.id = book_id;
			p.x = x;
			p.y = y;
			p.cooldown_left = static_cast<int>(ed.get("cd", 0));
			p.durability_left = static_cast<int>(ed.get("dur", def.durability));
			const int g = static_cast<int>(ed.get("grade", static_cast<int>(mt::GRADE_WHITE)));
			p.grade = mt::grade_valid(g) ? g : static_cast<int>(mt::GRADE_WHITE);
			p.rot = norm_rot;
			m_book_used += 1;
		}
	}
	refresh_passive_flags();

	// 还原被改动的格子
	const Array overrides = root.get("grid", Array());
	for (int i = 0; i < overrides.size(); ++i) {
		const Dictionary entry = overrides[i];
		const int f = static_cast<int>(entry.get("f", 1));
		const int x = static_cast<int>(entry.get("x", 0));
		const int y = static_cast<int>(entry.get("y", 0));
		const int t = static_cast<int>(entry.get("t", mt::TILE_EMPTY));
		const int m = static_cast<int>(entry.get("m", -1));
		if (f < 1 || f > mt::MAX_FLOOR || x < 0 || x >= mt::MAP_W || y < 0 || y >= mt::MAP_H) {
			continue;
		}
		if (t < 0 || t > mt::TILE_EXIT) {
			continue;
		}
		m_grid[f - 1][y][x].type = static_cast<uint8_t>(t);
		m_grid[f - 1][y][x].monster_id = static_cast<int8_t>(m);
	}

	m_log.clear();
	clear_action_logs();
	push_log(zh("读取存档，回到第 ") + num(m_floor) + zh(" 层"));
	return true;
}

bool MagicGame::has_save(const String &path) const {
	return FileAccess::file_exists(resolve_save_path(path));
}

// ============================================================================
//  2.0 即时动作战斗桥接（Phase 1）
//
//  表现层的 CharacterBody2D 自由移动与弹幕碰撞在 Godot 物理引擎以 60fps 运行；
//  一切规则真源（受击结算 / 潮汐之心复活 / 治疗 / 击杀金币经验升级与材料掉落 /
//  拾取开箱开门切层）仍统一走这里，确保 HUD / 书页 / 存档永远一致。
// ============================================================================
Dictionary MagicGame::rt_take_damage(int raw_dmg, const String &source_name) {
	clear_action_logs();
	if (m_victory || is_game_over()) {
		return make_result("none", false);
	}
	int dmg = 0;
	if (raw_dmg > 0) {
		const int mitigated = raw_dmg - (def_total() / 2);
		dmg = (mitigated < 4) ? 4 : mitigated;
		m_hp -= dmg;
	}

	bool revived = false;
	if (m_hp <= 0) {
		if (try_revive()) {
			revived = true;
			push_log(zh("遭到") + source_name + zh("重击，潮汐之心迸发潮光将你拉回！"));
		} else {
			m_hp = 0;
			push_log(zh("你被") + source_name + zh("击倒了……"));
			Dictionary d = make_result("game_over", true);
			d["dmg"] = dmg;
			d["hp"] = m_hp;
			d["max_hp"] = m_max_hp;
			d["revived"] = false;
			d["game_over"] = true;
			d["cause"] = source_name;
			d["stats"] = stats_dict();
			return d;
		}
	}

	Dictionary d = make_result("rt_damage", true);
	d["dmg"] = dmg;
	d["hp"] = m_hp;
	d["max_hp"] = m_max_hp;
	d["revived"] = revived;
	d["game_over"] = false;
	d["stats"] = stats_dict();
	return d;
}

Dictionary MagicGame::rt_heal(int amount, int max_hp_bonus) {
	clear_action_logs();
	if (m_victory || is_game_over()) {
		return make_result("none", false);
	}
	if (max_hp_bonus > 0) {
		m_max_hp += max_hp_bonus;
		m_hp += max_hp_bonus;
	}
	const int before = m_hp;
	if (amount > 0) {
		m_hp = std::min(m_max_hp, m_hp + amount);
	}
	const int healed = m_hp - before;
	Dictionary d = make_result("rt_heal", true);
	d["healed"] = healed;
	d["max_hp_bonus"] = max_hp_bonus;
	d["hp"] = m_hp;
	d["max_hp"] = m_max_hp;
	d["stats"] = stats_dict();
	return d;
}

Dictionary MagicGame::rt_kill_monster(int monster_id, int cell_x, int cell_y) {
	clear_action_logs();
	if (!mt::monster_id_valid(monster_id)) {
		return make_result("none", false);
	}
	const mt::MonsterDef &m = mt::monster_table()[static_cast<std::size_t>(monster_id)];

	// 若对应原始楼层格上有该怪，清成空地以同步 BOSS 门禁与存档
	if (in_bounds(cell_x, cell_y)) {
		mt::Cell &cell = cell_at(cell_x, cell_y);
		if (cell.type == mt::TILE_MONSTER) {
			cell.type = mt::TILE_EMPTY;
			cell.monster_id = -1;
			cell.monster_hp = 0;
		}
	}

	m_gold += m.gold;
	const int levels = apply_exp(m.exp);
	if (mt::monster_is_boss(monster_id)) {
		const int left = level_bosses_alive(m_floor);
		if (left <= 0) {
			push_log(zh(m.name) + zh("倒下了！通往上层的海门已经开启"));
		} else {
			push_log(zh(m.name) + zh("倒下了，但还有 ") + num(left) + zh(" 只守关 BOSS"));
		}
	} else {
		push_log(zh("击败了") + zh(m.name) + zh("，获得 ") + num(m.gold) + zh(" 金币、") + num(m.exp) + zh(" 经验"));
	}

	Dictionary d = make_result("rt_kill", true);
	d["monster_id"] = monster_id;
	d["name"] = zh(m.name);
	d["gold_gain"] = m.gold;
	d["exp_gain"] = m.exp;
	d["levels_gained"] = levels;
	d["level_info"] = get_level_info();
	const Dictionary drop = roll_material_drop();
	if (!drop.is_empty()) {
		d["material_drop"] = drop;
	}
	d["stats"] = stats_dict();
	return d;
}

Dictionary MagicGame::rt_interact_cell(int cell_x, int cell_y) {
	clear_action_logs();
	if (m_victory || is_game_over() || !in_bounds(cell_x, cell_y)) {
		return make_result("none", false);
	}
	mt::Cell &cell = cell_at(cell_x, cell_y);

	if (cell.type == mt::TILE_EMPTY || cell.type == mt::TILE_WALL) {
		return make_result("none", false);
	}
	if (cell.type == mt::TILE_FAKE_WALL) {
		destroy_fake_wall(cell_x, cell_y);
		Dictionary d = make_result("secret_wall", true);
		d["x"] = cell_x;
		d["y"] = cell_y;
		d["stats"] = stats_dict();
		return d;
	}
	if (cell.type == mt::TILE_NPC) {
		Dictionary d = make_result("npc", true);
		d["text"] = zh(npc_line(m_floor));
		push_log(zh(npc_line(m_floor)));
		d["stats"] = stats_dict();
		return d;
	}
	if (cell.type == mt::TILE_SHOP) {
		m_shop_open = true;
		roll_shop_offers();
		push_log(zh("商店老板：用金币换点实力吧。"));
		Dictionary d = make_result("shop_open", true);
		d["shop"] = shop_dict();
		d["stats"] = stats_dict();
		return d;
	}
	if (cell.type == mt::TILE_CHEST) {
		int reward_tile = mt::TILE_POTION_RED;
		int reward_count = 1;
		roll_chest_reward(m_floor, reward_tile, reward_count);
		if (reward_tile == mt::TILE_POTION_RED && m_hp >= m_max_hp) {
			reward_tile = mt::TILE_GOLD;
		}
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
		cell.type = mt::TILE_EMPTY;
		cell.monster_id = -1;
		push_log(zh("打开宝箱：获得 ") + zh(rmeta.name)
			+ (reward_count > 1 ? (zh(" ×") + num(reward_count)) : String()));
		Dictionary r = make_result("chest", true);
		r["chest"] = true;
		r["reward"] = reward_tile;
		r["reward_name"] = zh(rmeta.name);
		r["reward_count"] = reward_count;
		r["x"] = cell_x;
		r["y"] = cell_y;
		r["stats"] = stats_dict();
		return r;
	}

	// 其余地块（拾取物 / 装备 / 钥匙 / 门 / 机关 / 楼梯 / 出口）复用 step_onto
	Dictionary res = step_onto(cell_x, cell_y);
	res["stats"] = stats_dict();
	return res;
}

Dictionary MagicGame::rt_get_monster_def(int monster_id) const {
	Dictionary d;
	if (!mt::monster_id_valid(monster_id)) {
		return d;
	}
	const mt::MonsterDef &m = mt::monster_table()[static_cast<std::size_t>(monster_id)];
	d["id"] = monster_id;
	d["name"] = zh(m.name);
	d["sprite"] = zh(m.sprite);
	d["hp"] = m.hp;
	d["atk"] = m.atk;
	d["def"] = m.def;
	d["gold"] = m.gold;
	d["exp"] = m.exp;
	d["boss_kind"] = m.boss_kind;
	d["is_boss"] = mt::monster_is_boss(monster_id);
	d["speed"] = static_cast<double>(m.speed_x10) / 10.0;
	d["accuracy"] = m.accuracy;
	d["evasion"] = m.evasion;
	return d;
}

Dictionary MagicGame::rt_grant_item(int item_id, int grade) {
	clear_action_logs();
	if (!mt::item_id_valid(item_id)) {
		return make_result("bag_fail", false);
	}
	int slot = -1;
	if (!bag_add(item_id, 1, &slot, grade)) {
		push_log(zh("背包已满，无法收纳") + zh(mt::item_def(item_id).name));
		Dictionary d = make_result("bag_full", false);
		d["item_id"] = item_id;
		return d;
	}
	push_log(zh("获得") + zh(mt::item_def(item_id).name) + zh("，已收入道具袋"));
	Dictionary d = make_result("bag_moved", true);
	d["item_id"] = item_id;
	d["slot"] = slot;
	d["count"] = m_bag[slot].count;
	d["stats"] = stats_dict();
	return d;
}

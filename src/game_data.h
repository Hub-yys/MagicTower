// ============================================================================
//  MagicTower —— 游戏数据定义（枚举 / 常量 / 怪物表）
//
//  本文件只放"静态数据"与"纯函数"，不含任何 Godot 依赖，
//  方便被 level_data 与 magic_game 共用。
// ============================================================================
#ifndef MAGICTOWER_GAME_DATA_H
#define MAGICTOWER_GAME_DATA_H

#include <array>
#include <cstdint>

namespace mt {

// ---------------------------------------------------------------------------
//  棋盘常量（契约 §1)
// ---------------------------------------------------------------------------
constexpr int MAP_W = 11;
constexpr int MAP_H = 11;
constexpr int TILE_SIZE = 96;

// ---------------------------------------------------------------------------
//  关卡总数与章节（第六十六轮：10 层 -> 6 章 58 关）
//
//  ★ 内部一律用**扁平关卡号** 1..MAX_FLOOR（`m_floor` 这个成员名沿用，
//    改名要动存档键、探针、UI 十几处，收益为零）。表现层看到的是
//    「章-关」标签，由 `chapter_of_level()` / `index_in_chapter()` 换算，
//    换算规则只在这里写一次。
//
//  章节划分（用户确认口径：BOSS **按章**投放，不是每关一个）：
//    1 潮汐浅层  1-1 ~ 1-5    （关底 BOSS 1-5）
//    2 珊瑚回廊  2-1 ~ 2-10   （小 BOSS 2-3/2-7，关底 2-10）
//    3 沉船墓场  3-1 ~ 3-12   （小 BOSS 3-3/3-7/3-10，关底 3-12）
//    4 深渊裂谷  4-1 ~ 4-15   （小 BOSS 4-3/4-7/4-11/4-14，关底 4-15 双 BOSS）
//    5 鲸骨王庭  5-1 ~ 5-10   （小 BOSS 5-3/5-6/5-9，关底 5-10）
//    6 海皇王座  6-1 ~ 6-6    （6-1~6-5 每关一个 BOSS，6-6 最终 BOSS）
// ---------------------------------------------------------------------------
constexpr int MAX_FLOOR = 58;
constexpr int MAX_LEVEL = MAX_FLOOR; // 新名别名，语义与 MAX_FLOOR 相同
constexpr int CHAPTER_COUNT = 6;

struct ChapterDef {
	int no;            // 1..6
	const char *name;  // 章节名（UTF-8）
	int first_level;   // 本章第一关的扁平关卡号（1 基）
	int count;         // 本章关卡数
};

inline const std::array<ChapterDef, CHAPTER_COUNT> &chapter_table() {
	static const std::array<ChapterDef, CHAPTER_COUNT> chapters = { {
			{ 1, "潮汐浅层", 1, 5 },
			{ 2, "珊瑚回廊", 6, 10 },
			{ 3, "沉船墓场", 16, 12 },
			{ 4, "深渊裂谷", 28, 15 },
			{ 5, "鲸骨王庭", 43, 10 },
			{ 6, "海皇王座", 53, 6 },
	} };
	return chapters;
}

/// 关卡号 -> 章节号（1..6），越界夹紧。
inline int chapter_of_level(int level) {
	if (level < 1) {
		level = 1;
	}
	if (level > MAX_LEVEL) {
		level = MAX_LEVEL;
	}
	const auto &ch = chapter_table();
	for (int i = CHAPTER_COUNT - 1; i >= 0; --i) {
		if (level >= ch[static_cast<std::size_t>(i)].first_level) {
			return ch[static_cast<std::size_t>(i)].no;
		}
	}
	return 1;
}

/// 关卡号 -> 章内序号（1 基）。
inline int index_in_chapter(int level) {
	if (level < 1) {
		level = 1;
	}
	if (level > MAX_LEVEL) {
		level = MAX_LEVEL;
	}
	const auto &ch = chapter_table();
	for (int i = CHAPTER_COUNT - 1; i >= 0; --i) {
		const ChapterDef &c = ch[static_cast<std::size_t>(i)];
		if (level >= c.first_level) {
			return level - c.first_level + 1;
		}
	}
	return 1;
}

/// (章, 章内序号) -> 扁平关卡号，越界夹紧。
inline int level_of(int chapter, int index) {
	if (chapter < 1) {
		chapter = 1;
	}
	if (chapter > CHAPTER_COUNT) {
		chapter = CHAPTER_COUNT;
	}
	const ChapterDef &c = chapter_table()[static_cast<std::size_t>(chapter - 1)];
	if (index < 1) {
		index = 1;
	}
	if (index > c.count) {
		index = c.count;
	}
	return c.first_level + index - 1;
}

// ---------------------------------------------------------------------------
//  地块类型（契约 §2）
// ---------------------------------------------------------------------------
enum TileType {
	TILE_EMPTY = 0,
	TILE_WALL = 1,
	TILE_STAIRS_UP = 2,
	TILE_STAIRS_DOWN = 3,
	TILE_DOOR_YELLOW = 4,
	TILE_DOOR_BLUE = 5,
	TILE_DOOR_RED = 6,
	TILE_KEY_YELLOW = 7,
	TILE_KEY_BLUE = 8,
	TILE_KEY_RED = 9,
	TILE_POTION_RED = 10,
	TILE_POTION_BLUE = 11,
	TILE_GEM_RED = 12,
	TILE_GEM_BLUE = 13,
	TILE_GOLD = 14,
	TILE_MONSTER = 15,
	TILE_NPC = 16,
	TILE_SHOP = 17,
	TILE_SWORD = 18,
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
	// 书页装备/道具的地图掉落格：踩上去进背包，之后可自由摆上书页。
	TILE_DAGGER = 23,
	TILE_SPEAR = 24,
	TILE_ELIXIR = 25,
	TILE_BOMB = 26,
	TILE_REVIVE = 27,
	TILE_SCROLL_TP = 28,
	TILE_ORB_ATK = 29,
	TILE_ORB_DEF = 30,
	// ---- 六章差异化机关（2026-12 风格执行）--------------------------------
	// 珊瑚回廊：踩机关切换同纹路珊瑚门（赤=1 / 蓝=2）。
	TILE_CORAL_SWITCH_A = 31,
	TILE_CORAL_SWITCH_B = 32,
	TILE_CORAL_DOOR_A = 33,
	TILE_CORAL_DOOR_B = 34,
	// 深渊裂谷：潮汐机关在「退潮岩桥 / 涨潮水道」之间切换。
	TILE_TIDE_SWITCH = 35,
	TILE_TIDE_ROCK = 36,     // 退潮(低潮)可走，涨潮时被淹
	TILE_TIDE_CURRENT = 37,  // 涨潮可走，退潮时是断流
	// 鲸骨王庭：可拆除的敌方支援碑（踩上去即拆除，永久生效）。
	TILE_BONE_IRON = 38,     // 铁骨碑：范围内怪物防御强化
	TILE_BONE_FURY = 39,     // 狂潮碑：范围内怪物攻速强化
	TILE_BONE_REVIVE = 40,   // 复苏碑：范围内怪物战斗内自我恢复
};

// ---------------------------------------------------------------------------
//  初始属性（契约 §10）
// ---------------------------------------------------------------------------
constexpr int INIT_HP = 1000;
constexpr int INIT_MAX_HP = 1000;
constexpr int INIT_ATK = 10;
constexpr int INIT_DEF = 10;
// 实时战斗三属性（第一百七十二改）
// speed 10 = 每秒 1.0 刀；accuracy/evasion 用于命中率 = acc/(acc+eva)
//
// ⚠️ 为什么初始速度是 16 而不是 10：
//   实时化之后，「打一只怪要几秒」= 需要的刀数 / 速度。
//   第 1 层水母 80 血、玩家 10 攻，需要 8 刀；
//   速度 1.0 就是 8 秒 —— 玩家体感「砍半天」，探针也只等 6 秒。
//   给到 1.6 次/秒后 8 刀约 5 秒，既快得像动作游戏，
//   又保留了「速度可以继续堆」的成长空间。
constexpr int INIT_SPEED_X10 = 16;
constexpr int INIT_ACCURACY = 100;
constexpr int INIT_EVASION = 0;
constexpr int INIT_GOLD = 0;
constexpr int INIT_EXP = 0;
constexpr int INIT_LEVEL = 1;
constexpr int INIT_KEY_YELLOW = 1;
constexpr int INIT_KEY_BLUE = 0;
constexpr int INIT_KEY_RED = 0;

// ---------------------------------------------------------------------------
//  升级曲线（契约 §10）：exp_next = 20 + (level-1)*15
// ---------------------------------------------------------------------------
inline int exp_next_for(int level) {
	return 20 + (level - 1) * 15;
}
constexpr int LEVELUP_HP_BONUS = 100;
constexpr int LEVELUP_ATK_BONUS = 2;
constexpr int LEVELUP_DEF_BONUS = 2;
// 升级回复的血量。**故意不回满**：
// 回满会把每一级之前的战斗损耗全部抹掉，关卡设计得再难也体现不出来
// （实测：旧规则下从第 3 层起每层清完都是满血）。
constexpr int LEVELUP_HEAL = 20;

// ---------------------------------------------------------------------------
//  道具效果数值
// ---------------------------------------------------------------------------
constexpr int POTION_RED_HEAL = 300;  // 红药水：回 HP
constexpr int POTION_BLUE_MAXHP = 100; // 蓝药水：+ MaxHP
constexpr int GEM_RED_ATK = 10;        // 红宝石：+ ATK
// ★ 8 -> 5。**这不是随手调的手感数字，是整条难度曲线唯一的可调出口。**
//
// `check_difficulty` 的「每层 max >= 12%」在收尾层永远过不去，根因不在怪物表：
// 塔主 atk 被 `tools/selftest.gd` 硬锁成 450，而玩家清到 F10 时 def 会涨到
// 396 —— `monster_dmg = max(0, 450 - 396) = 54`，一场只掉 2~3%，无论怪物表怎么
// 解都救不回来（旧版正因为这个，41 场里有 20 场零伤害）。
//
// 全塔有 20 颗蓝宝石 + 5 面大盾，蓝宝石每降 1 点，收尾 def 就降 20 点。
// `_mt_level_sim/v29grid.py` 按「总削弱量升序」扫过 (蓝宝石, 大盾) 网格，
// 8->5（大盾不动）是**第一个全绿的配置**：收尾 def 396 -> 336，
// 塔主一场掉到 12.67%（门槛 12），同时前四 16.38 / 后三 13.64 落差 +2.74。
constexpr int GEM_BLUE_DEF = 5;        // 蓝宝石：+ DEF
constexpr int SWORD_ATK = 50;          // 大剑：大幅 + ATK
constexpr int SHIELD_DEF = 40;         // 大盾：大幅 + DEF

// ---------------------------------------------------------------------------
//  道具数值：按比例（第六十一轮，用户 m04097 需求 1）
// ---------------------------------------------------------------------------
// 为什么改：第六十轮之后道具全部变成「摆在书页上自动触发」，而玩家属性
// 全程涨了 26 倍（atk 10→528、max_hp 1000→3700、def 10→338）。写死的
// +300 回血、+10 攻击到了后期只剩 1~2% 的效果 —— 道具捡到不如不捡。
//
// 为什么不是「纯比例」：开局 atk=10，12% 只有 1 点，比原来的 +10 弱十倍，
// 前四层（占总场次 40%）的难度曲线会整体垮掉。所以每条都带**下限**，
// 下限就是改革前的固定值 —— 前期与旧版逐格相同，只有比例算出来更大时才生效。
// 这条「下限=旧值」不是保守，是让这次改动**只在它想修的地方生效**：
// 前期手感、难度判据、探针里的期望值全都不动。
//
// ⚠️ 比例基准用的是**基础属性**（m_atk / m_def），不是 atk_total()。
//   book_atk_bonus() 内部要调用这些式子，若基准里含书页加成就会自己调用自己。
constexpr int POTION_RED_HEAL_PCT = 10;   // 红药水：回 生命上限的 10%
constexpr int POTION_BLUE_MAXHP_PCT = 6;  // 蓝药水：上限 +6%
constexpr int GEM_RED_ATK_PCT = 8;        // 攻击宝石：攻击 +8%
// ★ 防御宝石只能给 2%，这不是手感数字，是**减法伤害公式的硬约束**。
//
// 战斗公式是 `enemy_dmg = m.atk - def_total()`（combat_strike 与 fight_at
// 都是这一行）。防御因此是**绝对减伤**：多 1 点防御，每一下都少挨 1 点，
// 收益不随怪物变强而衰减。比例型成长是乘法的 —— 两者叠在一起，
// 后期就是「怪物打不动人」。
//
// 实测（check_difficulty，同一份种子，只改这一个常量）：
//   6% → F6 9.35/10.42  F9 8.50/8.91   F10 6.48/7.30    TOO_EASY
//   3% → F8 11.66/12.08 F9 11.10/11.40 F10 10.98/15.50  TOO_EASY
//   2% → F6 12.73/13.89 F7 13.48/14.48 F8 12.36/12.83 F9 12.19/12.52
//         F10 12.91/18.43，零伤害 0/38，前四 16.31% vs 后三 12.49%
//         （落差 3.83）→ DIFFICULTY_VERDICT=OK，通关 HP 15%
// 整数百分比下**只有 2 通过**；3% 卡在 F9 的 max（11.4 对门槛 12）。
//
// 为什么不去削 SHIELD_DEF/LEVELUP_DEF_BONUS 给比例腾空间：算过账 ——
// 全塔 20 颗蓝宝石 × 5 + 5 面大盾 × 40 + 15 级 × 2 = 330，正好是 F10
// 收尾 def 338 的来源。要腾出 6% 的空间得把大盾砍掉一半，那是**另一条
// 曲线**的改动，不该混在「道具改比例」这一轮里做。
//
// ⚠️ 副作用要认：2% 在 def=338 时算出 6，只比下限 5 高 1 点 ——
//   防御宝石这条**实际上仍近乎固定值**，只有极后期才吃到一点点比例。
//   这是减法公式下的必然结果，不是没做完。
constexpr int GEM_BLUE_DEF_PCT = 2;       // 防御宝石：防御 +2%（见上面的约束说明）
constexpr int BOMB_DMG_PCT = 25;          // 深海炸弹：削怪物满血的 25%

// 下面五个是**唯一**的数值出口：吃（use_item）与摆上书页（book_*_bonus）
// 两条路必须走同一个函数，否则同一件东西两条路收益不同 —— 玩家一定会发现。
inline int potion_red_heal(int max_hp) {
	const int by_pct = (max_hp * POTION_RED_HEAL_PCT) / 100;
	return (by_pct > POTION_RED_HEAL) ? by_pct : POTION_RED_HEAL;
}
inline int potion_blue_maxhp(int max_hp) {
	const int by_pct = (max_hp * POTION_BLUE_MAXHP_PCT) / 100;
	return (by_pct > POTION_BLUE_MAXHP) ? by_pct : POTION_BLUE_MAXHP;
}
inline int gem_atk_gain(int base_atk) {
	const int by_pct = (base_atk * GEM_RED_ATK_PCT) / 100;
	return (by_pct > GEM_RED_ATK) ? by_pct : GEM_RED_ATK;
}
inline int gem_def_gain(int base_def) {
	const int by_pct = (base_def * GEM_BLUE_DEF_PCT) / 100;
	return (by_pct > GEM_BLUE_DEF) ? by_pct : GEM_BLUE_DEF;
}
// 炸弹的出口**不在这里**，在 bag_data.h 的 ITEM_BOMB_DAMAGE 之后：
// 那个下限值属于背包道具，而 bag_data.h 是 include 本文件的，
// 本文件反过来引用它会成环（编译期就能撞上）。
// 比例 BOMB_DMG_PCT 留在这里，是因为它和其他四个比例是同一组决策。

// 金币拾取量按层递增，保证后期商店可消费
inline int gold_for_floor(int floor) {
	return 20 + floor * 8;
}

// ---------------------------------------------------------------------------
//  商店（契约 §7 修订版）
//
//  设计变更（第二十六轮，用户反馈）：
//  以前是「固定 5 项」的列表式商店，现在改成**商品池 + 随机上架**：
//  池子里有 SHOP_POOL_COUNT 种商品，每次开店随机抽 SHOP_OFFER_COUNT 个上架，
//  排成 5 列 × 2 行的卡片墙；花金币可以「刷新」重新抽一批。
//
//  为什么要抽而不是全摆出来：全部摊开的话玩家永远只买最划算那一个，
//  随机上架才有「这轮刷到了大剑，要不要现在买」的取舍。
// ---------------------------------------------------------------------------
enum ShopItemKind {
	SHOP_HP = 0,
	SHOP_MAXHP,
	SHOP_ATK,
	SHOP_DEF,
	SHOP_KEY_YELLOW,
	SHOP_KEY_BLUE,
	SHOP_KEY_RED,
};

struct ShopItemDef {
	const char *sprite; // 图标精灵名（assets/sprites/<sprite>.png）
	const char *name;   // UTF-8
	const char *desc;   // UTF-8 效果说明（悬停时展示）
	int cost;
	ShopItemKind kind;
	int amount;
};

/// 上架格子数：5 列 × 2 行
constexpr int SHOP_OFFER_COUNT = 10;
/// 刷新一次的花费（金币）
constexpr int SHOP_REFRESH_COST = 20;
/// 商品池大小
///
/// ★ 第六十一轮：14 → 19，追加 5 种「武器升阶材料」。
///   材料只进袋子、不能吃、不能摆上书页，唯一用途是升级武器
///   （见 `MagicTower/src/bag_data.h` 的 `upgrade_material_target_grade`）。
///   价格按品级递增：越往上越贵，让「升到红」是真的要攒一阵。
constexpr int SHOP_POOL_COUNT = 40;

inline const std::array<ShopItemDef, SHOP_POOL_COUNT> &shop_pool() {
	// ★ 第六十轮（用户 m02503 需求 2 + 需求 4）改写过 desc：
	//   这一批「物品类」商品买到手是**进袋子的一件道具**（见 bag_data.h 的
	//   `shop_pool_item_id()`），而它进袋之后再摆上书页，生效的数值来自
	//   `book_data.h` 的 `book_table()`，**不是**这里写的 `amount`。
	//
	//   旧文案写的是「攻击 +3」，可玩家真买到手、摆上书页却是 +10 —— 文案在骗人。
	//   现在的规矩：物品类商品的 desc 一律描述「摆上书页之后会发生什么」。
	//
	//   ⚠️ 这些数字是**字面量**，`ShopItemDef::desc` 是 `const char*`，编译期
	//   拼不出 `book_table()` 的常量。所以改 `book_data.h` 的加成/冷却时必须
	//   同步改这里的文案 —— 这是一处已知的重复，记在这里而不是假装没有。
	//   `amount` 字段保留原意（只有即时类商品会用它），物品类不看它。
	static const std::array<ShopItemDef, SHOP_POOL_COUNT> items = { {
			{ "potion_red", "红药水", "进袋子。摆上书页后每 5 回合回 10% 生命上限（至少 300）", 25, SHOP_HP, 300 },
			{ "potion_blue", "蓝药水", "进袋子。摆上书页后每 6 回合加上限 6%（至少 100）", 60, SHOP_MAXHP, 150 },
			{ "gem_red", "攻击宝石", "进袋子。摆上书页后常驻攻击 +8%（至少 10）", 30, SHOP_ATK, 3 },
			{ "gem_blue", "防御宝石", "进袋子。摆上书页后常驻防御 +2%（至少 5）", 30, SHOP_DEF, 3 },
			{ "sword", "深海大剑", "进袋子。摆上书页后每 3 回合斩出一道额外伤害，随品级成长", 120, SHOP_ATK, 12 },
			{ "shield", "珊瑚重盾", "进袋子。摆上书页后常驻防御 +40，随品级成长", 110, SHOP_DEF, 10 },
			{ "key_yellow", "黄钥匙", "黄钥匙 +1（立刻到手，不进袋子）", 20, SHOP_KEY_YELLOW, 1 },
			{ "key_blue", "蓝钥匙", "蓝钥匙 +1（立刻到手，不进袋子）", 50, SHOP_KEY_BLUE, 1 },
			{ "key_red", "红钥匙", "红钥匙 +1（立刻到手，不进袋子）", 90, SHOP_KEY_RED, 1 },
			{ "elixir", "深海灵药", "进袋子。摆上书页后每 12 回合回满生命，可用 2 次", 70, SHOP_HP, 900 },
			{ "gem_red", "利刃打磨", "进袋子。摆上书页后常驻攻击 +8%（至少 10）", 60, SHOP_ATK, 6 },
			{ "gem_blue", "甲壳硬化", "进袋子。摆上书页后常驻防御 +2%（至少 5）", 60, SHOP_DEF, 6 },
			{ "gold", "深海珍珠", "攻击 +2、防御 +2（立刻到手，不进袋子）", 55, SHOP_ATK, 2 },
			{ "exit", "塔灵祝福", "生命上限 +300，并回满（立刻到手，不进袋子）", 100, SHOP_MAXHP, 300 },
			// ---- 武器升阶材料（第六十一轮，用户 m04097 需求 2）----
			// 物品类：进袋子，不能吃。用法是把袋子里的它拖到武器或防具上（见
			// `MagicGame::upgrade_book_item`）。价格按品级递增。
			// 高阶材料的金币价格拉开档次，给后期大量金币一个实际出口。
			{ "gem_up_green", "淬潮石", "进袋子。升阶材料：把一件武器或防具升到绿色品级", 60, SHOP_ATK, 0 },
			{ "gem_up_blue", "凝露珠", "进袋子。升阶材料：把一件武器或防具升到蓝色品级", 180, SHOP_ATK, 0 },
			{ "gem_up_purple", "深渊紫晶", "进袋子。升阶材料：把一件武器或防具升到紫色品级", 420, SHOP_ATK, 0 },
			{ "gem_up_gold", "鎏金珊瑚", "进袋子。升阶材料：把一件武器或防具升到金色品级", 800, SHOP_ATK, 0 },
			{ "gem_up_red", "炽血珊瑚", "进袋子。升阶材料：把一件武器或防具升到红色品级", 1500, SHOP_ATK, 0 },
			// ---- 书页装备/道具补充上架（池下标 19..23，与 shop_pool_item_id 对齐）----
			{ "dagger", "淬毒短匕", "进袋子。摆上书页后每 2 回合追加伤害，随品级成长", 95, SHOP_ATK, 15 },
			{ "spear", "骨刺长矛", "进袋子。摆上书页后每 4 回合追加伤害并无视防御，随品级成长", 140, SHOP_ATK, 35 },
			{ "bomb", "深海炸弹", "进袋子。摆上书页后每 8 回合削怪物 25% 满血（至少 400），耐久 3", 85, SHOP_ATK, 400 },
			{ "revive", "潮汐之心", "进袋子。摆上书页后致死时自动消耗：HP 回满并获得 1 回合无敌", 220, SHOP_HP, 900 },
			{ "scroll_tp", "回城卷轴", "进袋子。摆上书页后点一下传送回本层落点", 40, SHOP_HP, 0 },
			// ---- 2.0 扩充武器库（池下标 24..38：6 大武器类 × 差异化武器）----
			{ "sword_frost", "霜月细剑", "剑系 · Cost 2 · 占 1×2。极速寒气突刺剑光，命中减速敌人", 95, SHOP_ATK, 26 },
			{ "sword_abyss", "深渊巨剑", "剑系 · Cost 4 · 占 2×3。超宽重劈巨浪剑气，高伤强击退破甲", 210, SHOP_ATK, 78 },
			{ "staff_arcane", "海光法杖", "法杖系 · Cost 2 · 占 1×3。自动追踪海光奥术法球，轻松风筝", 105, SHOP_ATK, 34 },
			{ "staff_storm", "雷鳗魔杖", "法杖系 · Cost 3 · 占 1×2。落雷电球，命中弹射 3 名附近敌人", 155, SHOP_ATK, 42 },
			{ "staff_vortex", "漩涡权杖", "法杖系 · Cost 4 · 占 2×2。释放持续聚怪水涡法阵，范围绞杀", 205, SHOP_ATK, 58 },
			{ "rod_coral", "珊瑚长棍", "盘龙棍系 · Cost 2 · 占 1×3。360° 护身横扫气环，震退贴脸怪", 100, SHOP_ATK, 32 },
			{ "rod_dragon", "盘龙定海棍", "盘龙棍系 · Cost 4 · 占 1×4。大范围盘龙光轮，可格挡击碎敌方弹幕", 220, SHOP_ATK, 64 },
			{ "rod_whale", "双节鲸骨棍", "盘龙棍系 · Cost 2 · 占 1×2。高频近中程双连震击，手感极快", 110, SHOP_ATK, 24 },
			{ "dagger_boomerang", "锯齿回旋镖", "飞刀系 · Cost 3 · 占 2×2。直线穿透后折返归位，双向二段伤害", 150, SHOP_ATK, 38 },
			{ "dagger_kunai", "影鳞苦无", "飞刀系 · Cost 2 · 占 1×1。仅占 1 格边角，一次扇形齐射 3 枚苦无", 125, SHOP_ATK, 22 },
			{ "cannon_hand", "舰载手炮", "火炮系 · Cost 3 · 占 2×2。高速爆裂炮弹，命中炸开圆形 AOE", 160, SHOP_ATK, 54 },
			{ "cannon_mortar", "迫击海雷筒", "火炮系 · Cost 4 · 占 2×3。越障抛物线重炮，落地超大冲击波", 215, SHOP_ATK, 76 },
			{ "cannon_flak", "霰弹火铳", "火炮系 · Cost 2 · 占 2×1。近中距 5 发锥形霰弹齐轰，超高击退", 115, SHOP_ATK, 28 },
			{ "gun_flint", "深海燧发枪", "枪系 · Cost 2 · 占 2×1。极速精准狙击直弹，超远射程必穿甲", 120, SHOP_ATK, 46 },
			{ "gun_bubble", "连发气泡机枪", "枪系 · Cost 3 · 占 2×2。高频高压水泡连射弹雨，持续压制", 165, SHOP_ATK, 20 },
			// ---- Cost 上限扩容道具（池下标 39）----
			{ "cost_pearl", "海魂扩容珠", "进袋子。使用后永久提升武器 Cost 上限 +1", 140, SHOP_ATK, 1 },
	} };
	return items;
}

/// 老接口兼容：外部若仍按「固定 5 项」取，取池子前 5 个。
inline const ShopItemDef &shop_pool_at(int index) {
	const auto &pool = shop_pool();
	const int n = static_cast<int>(pool.size());
	if (index < 0) {
		index = 0;
	}
	if (index >= n) {
		index = n - 1;
	}
	return pool[static_cast<std::size_t>(index)];
}

// ---------------------------------------------------------------------------
//  怪物基础数值（契约 §10 表）
//  id 从 0 开始：0=slime … 8=dragon, 9=boss
// ---------------------------------------------------------------------------
//  怪物基础数值（第六十六轮：58 关 + 24 个 BOSS）
//
//  ★ 表的形状变了，理由来自 58 关这件事本身：
//    旧表是「9 档杂兵 + 1 个塔主」铺 10 层，每层固定用一档。58 关再用同一套
//    就会变成「同一只怪打六遍」，而且数值跨度不够 —— 玩家属性在 58 关里
//    涨的幅度远大于 10 关。所以改成：
//      · id 0..57   —— **每关一档杂兵**（id = 关卡号 - 1）
//      · id 58..81  —— 24 个 BOSS（12 小 BOSS + 6 个章关底，其中 4-15 的
//                       双 BOSS 占两个 id + 6 个六章守关 BOSS）
//
//  ★ 杂兵为什么按关卡取档，而不是「同一个 id 跨关复用」：
//    回合数 = ceil(hp / (atk - 怪 def))。同一个 id 要在「玩家 atk=22」和
//    「玩家 atk=900」两种状态下都打出相近的掉血占比，这两个要求互相矛盾
//    （旧表已经用 _mt_level_sim 证过）。每关一档之后，数值可以按**该关实测的
//    玩家属性**解出来，不再互相打架。
//
//  ★ 数值由 `_mt_58/gen.js` 生成（按真实自动玩家轨迹标定），探针
//    check_difficulty 负责验收。**改数值请改生成器再重跑，不要手改这张表。**
// ---------------------------------------------------------------------------
enum BossKind {
	BOSS_NONE = 0,    // 杂兵
	BOSS_MINI = 1,    // 章内小 BOSS
	BOSS_CHAPTER = 2, // 关底 BOSS（含 4-15 的双 BOSS、6-1~6-5 的守关 BOSS）
	BOSS_FINAL = 3,   // 6-6 最终 BOSS
};

struct MonsterDef {
	const char *sprite; // 精灵资源名
	const char *name;   // 显示名（UTF-8）
	int hp;
	int atk;
	int def;
	int gold;
	int exp;
	int boss_kind; // BossKind
	// ---- 第一百七十二改：实时战斗三属性 ----
	// speed     : 每秒出手次数（1.0 = 每秒 1 刀）。决定实时战斗里的出手频率。
	// accuracy  : 精准点，参与命中判定。
	// evasion   : 闪避点，参与命中判定。
	//   命中率 = acc_att / (acc_att + eva_def)，夹到 [5%, 95%]。
	//   见 REALTIME_COMBAT_DESIGN.md。
	int speed_x10;  // 速度 ×10 存储，避免浮点字面量；（10 = 1.0 次/秒）
	int accuracy;
	int evasion;
};

constexpr int MONSTER_NORMAL_COUNT = 58; // id 0..57 = 第 1..58 关的杂兵档
constexpr int MONSTER_BOSS_COUNT = 24;
constexpr int MONSTER_BOSS_BASE = MONSTER_NORMAL_COUNT; // 第一个 BOSS 的 id
constexpr int MONSTER_COUNT = MONSTER_NORMAL_COUNT + MONSTER_BOSS_COUNT;

inline const std::array<MonsterDef, MONSTER_COUNT> &monster_table() {
	static const std::array<MonsterDef, MONSTER_COUNT> table = { {
			/*MT_MONSTERS_BEGIN*/
        { "m00", "泡泡水母", 80, 23, 0, 4, 7, 0, 10, 100, 0 },
        { "m01", "浅滩蝠鲼", 162, 30, 0, 5, 8, 0, 10, 101, 0 },
        { "m02", "棘冠海星", 248, 35, 0, 6, 8, 0, 10, 101, 0 },
        { "m03", "珊瑚小丑鱼", 490, 84, 0, 7, 9, 0, 10, 102, 1 },
        { "m04", "紫刺海胆", 666, 90, 0, 8, 10, 0, 10, 103, 1 },
        { "m05", "骨鳍鱼", 512, 102, 0, 9, 11, 0, 10, 104, 1 },
        { "m06", "粉礁蟹", 745, 112, 0, 10, 12, 0, 10, 104, 1 },
        { "m07", "鼓腹刺豚", 1026, 122, 0, 11, 12, 0, 10, 105, 1 },
        // 2.0 新增武器/Cost 让自动通关略变轻松：微调第二章中段两档杂兵攻击，
        // 把 2-4/2-5 的威胁度拉回难度验收线（只影响这两档，不扩大全局数值）。
        { "m08", "金冠海马", 768, 144, 0, 12, 13, 0, 10, 106, 2 },
        { "m09", "红蓑鲉", 1185, 168, 0, 13, 14, 0, 10, 106, 2 },
        { "m10", "鹦嘴鱼", 1698, 153, 0, 14, 15, 0, 10, 107, 2 },
        { "m11", "玻璃海鞘", 1220, 168, 0, 15, 16, 0, 10, 108, 2 },
        { "m12", "巨砗磲", 1630, 179, 0, 16, 16, 0, 10, 108, 3 },
        { "m13", "斑纹鳗鲡", 2082, 211, 0, 17, 17, 0, 10, 109, 3 },
        { "m14", "巨石斑", 1476, 249, 0, 18, 18, 0, 10, 110, 3 },
        { "m15", "鹅颈藤壶", 1975, 261, 0, 19, 19, 0, 11, 111, 3 },
        { "m16", "幽灯幽灵鱼", 2616, 274, 0, 20, 20, 0, 11, 111, 3 },
        { "m17", "沉船水鬼", 1888, 290, 0, 21, 20, 0, 11, 112, 4 },
        { "m18", "锈锚鳗", 2490, 302, 0, 22, 21, 0, 11, 113, 4 },
        { "m19", "引魂灯笼鱼", 3174, 314, 0, 23, 22, 0, 11, 113, 4 },
        { "m20", "盲眼鳗", 2360, 331, 0, 24, 23, 0, 11, 114, 4 },
        { "m21", "船蛆群", 3285, 344, 0, 25, 24, 0, 11, 115, 4 },
        { "m22", "沉船乌贼", 4188, 357, 0, 26, 24, 0, 11, 115, 5 },
        { "m23", "残骸蟹", 2916, 374, 0, 27, 25, 0, 11, 116, 5 },
        { "m24", "溺亡水手", 3780, 387, 0, 28, 26, 0, 11, 117, 5 },
        { "m25", "锈锚海胆", 4692, 420, 0, 29, 27, 0, 11, 118, 5 },
        { "m26", "沉船鼠", 3248, 456, 0, 30, 28, 0, 11, 118, 5 },
        { "m27", "深渊龙虾", 4240, 467, 0, 31, 28, 0, 11, 119, 6 },
        { "m28", "烟囱寄居蟹", 5244, 484, 0, 32, 29, 0, 11, 120, 6 },
        { "m29", "鮟鱇幼体", 3600, 512, 0, 33, 30, 0, 11, 120, 6 },
        { "m30", "热泉管虫", 4660, 533, 0, 34, 31, 0, 11, 121, 6 },
        { "m31", "巨口鱼", 5778, 549, 0, 35, 32, 0, 11, 122, 7 },
        { "m32", "裂谷蛇尾", 3996, 573, 0, 36, 32, 0, 11, 122, 7 },
        { "m33", "熔岩海参", 5175, 586, 0, 37, 33, 0, 11, 123, 7 },
        { "m34", "裂谷蟹", 6516, 603, 0, 38, 34, 0, 11, 124, 7 },
        { "m35", "熔岩虾", 4548, 632, 0, 39, 35, 0, 11, 125, 7 },
        { "m36", "黑烟幽灵鱼", 5865, 648, 0, 40, 36, 0, 11, 125, 8 },
        { "m37", "深渊水母", 7260, 666, 0, 41, 36, 0, 11, 126, 8 },
        { "m38", "裂谷鳗", 4964, 691, 0, 42, 37, 0, 11, 127, 8 },
        { "m39", "黑烟囱蟹", 6355, 699, 0, 43, 38, 0, 11, 127, 8 },
        { "m40", "热水虾", 7842, 731, 0, 44, 39, 0, 11, 128, 8 },
        { "m41", "裂谷鲨", 5376, 776, 0, 45, 40, 0, 11, 129, 9 },
        { "m42", "骨甲蟹", 6880, 793, 0, 46, 40, 0, 11, 129, 9 },
        { "m43", "骨颚鲨", 8472, 811, 0, 47, 41, 0, 12, 130, 9 },
        { "m44", "鲸骨兵", 5812, 840, 0, 48, 42, 0, 12, 131, 9 },
        { "m45", "骨刺海胆", 7525, 853, 0, 49, 43, 0, 12, 132, 9 },
        { "m46", "鲸虱", 9516, 865, 0, 50, 44, 0, 12, 132, 10 },
        { "m47", "巨鱿", 6628, 887, 0, 51, 44, 0, 12, 133, 10 },
        { "m48", "鲸骨祭品", 8465, 901, 0, 52, 45, 0, 12, 134, 10 },
        { "m49", "鲨人", 10344, 917, 0, 53, 46, 0, 12, 134, 10 },
        { "m50", "巨钳蟹", 7040, 960, 0, 54, 47, 0, 12, 135, 11 },
        { "m51", "鲸骨猎犬", 9005, 992, 0, 55, 48, 0, 12, 136, 11 },
        { "m52", "潮汐鲨", 10998, 996, 0, 56, 48, 0, 12, 136, 11 },
        { "m53", "深渊鮟鱇", 7440, 1014, 0, 57, 49, 0, 12, 137, 11 },
        { "m54", "海皇卫", 9560, 1032, 0, 58, 50, 0, 12, 138, 11 },
        { "m55", "潮汐执政", 11778, 1047, 0, 59, 51, 0, 12, 139, 12 },
        { "m56", "深渊巨兽", 7976, 1058, 0, 60, 52, 0, 12, 139, 12 },
        { "m57", "海皇侍从", 10050, 1066, 0, 61, 52, 0, 12, 140, 12 },
        { "m58", "潮汐守卫", 1652, 107, 0, 90, 60, 2, 10, 120, 10 },
        { "m59", "礁石蟹将", 1820, 145, 0, 108, 72, 1, 10, 122, 11 },
        { "m60", "珊瑚猎手", 3160, 203, 0, 132, 88, 1, 10, 124, 11 },
        { "m61", "珊瑚巨像", 5320, 288, 0, 150, 100, 2, 10, 127, 12 },
        { "m62", "沉船水手长", 4820, 339, 0, 168, 112, 1, 11, 129, 13 },
        { "m63", "锈锚守卫", 6780, 408, 0, 192, 128, 1, 11, 131, 13 },
        { "m64", "幽灵船长", 7720, 460, 0, 210, 140, 1, 11, 133, 14 },
        { "m65", "沉船领主", 11648, 522, 0, 222, 148, 2, 11, 135, 15 },
        { "m66", "裂谷潜伏者", 9160, 599, 0, 240, 160, 1, 11, 137, 15 },
        { "m67", "深渊触须", 10500, 680, 0, 264, 176, 1, 11, 140, 16 },
        { "m68", "熔岩海葵", 12260, 781, 0, 288, 192, 1, 11, 142, 17 },
        { "m69", "裂谷督军", 13280, 870, 0, 306, 204, 1, 11, 144, 17 },
        { "m70", "潮汐双子·涨", 19040, 804, 0, 312, 208, 2, 12, 146, 18 },
        { "m71", "潮汐双子·落", 19040, 804, 0, 312, 208, 2, 12, 148, 18 },
        { "m72", "鲸骨卫士", 14740, 967, 0, 330, 220, 1, 12, 150, 19 },
        { "m73", "鲸骨祭司", 16780, 1021, 0, 348, 232, 1, 12, 153, 20 },
        { "m74", "鲸骨猎手", 17800, 1122, 0, 366, 244, 1, 12, 155, 20 },
        { "m75", "鲸骨王", 25508, 1133, 0, 372, 248, 2, 12, 157, 21 },
        { "m76", "海皇近卫·浅潮", 18440, 1077, 0, 378, 252, 2, 12, 159, 22 },
        { "m77", "海皇近卫·珊瑚", 18760, 1095, 0, 384, 256, 2, 12, 161, 22 },
        { "m78", "海皇近卫·沉船", 19480, 1117, 0, 390, 260, 2, 13, 163, 23 },
        { "m79", "海皇近卫·裂谷", 19780, 1127, 0, 396, 264, 2, 13, 166, 24 },
        { "m80", "海皇近卫·鲸骨", 20100, 1144, 0, 402, 268, 2, 13, 168, 24 },
        { "m81", "深渊鮟鱇·真身", 36180, 1179, 0, 408, 272, 3, 13, 170, 25 },
/*MT_MONSTERS_END*/
	} };
	return table;
}

inline bool monster_id_valid(int id) {
	return id >= 0 && id < MONSTER_COUNT;
}

inline bool monster_is_boss(int id) {
	return monster_id_valid(id) &&
			monster_table()[static_cast<std::size_t>(id)].boss_kind != BOSS_NONE;
}

// ---------------------------------------------------------------------------
//  地块元信息：精灵名 / 显示名 / 是否可直接通行
// ---------------------------------------------------------------------------
struct TileMeta {
	const char *sprite;
	const char *name;
	bool walkable; // 不含战斗/开门结算
};

// 下标即 TileType 值
inline const TileMeta &tile_meta(int type) {
	static const std::array<TileMeta, 41> meta = { {
			{ "floor", "地板", true },             // 0  空地
			{ "wall", "墙", false },               // 1  墙
			{ "stairs_up", "上楼", true },         // 2  上楼
			{ "stairs_down", "下楼", true },       // 3  下楼
			{ "door_yellow", "黄门", false },      // 4
			{ "door_blue", "蓝门", false },        // 5
			{ "door_red", "红门", false },         // 6
			{ "key_yellow", "黄钥匙", true },      // 7
			{ "key_blue", "蓝钥匙", true },        // 8
			{ "key_red", "红钥匙", true },         // 9
			{ "potion_red", "红药水", true },      // 10
			{ "potion_blue", "蓝药水", true },     // 11
			{ "gem_red", "红宝石", true },         // 12
			{ "gem_blue", "蓝宝石", true },        // 13
			{ "gold", "金币", true },              // 14
			{ "slime", "怪物", false },            // 15 怪物（sprite 由 monster 决定）
			{ "npc", "村民", false },              // 16
			{ "shop", "商店", false },             // 17
			{ "sword", "大剑", true },             // 18
			{ "shield", "大盾", true },            // 19
			{ "exit", "出口", true },              // 20
			// ★ 第九十六改：宝箱 **walkable = true**。
			//
			//   原来设的 false（"没开的箱子不可穿过"）导致 `autoplay` 的 BFS
			//   把宝箱当墙 —— 它挡在任何通路上都能切断全图（实测 F6 直接无路径）。
			//
			//   宝箱的正确语义是"走上去就打开"，不该阻挡通行：
			//   玩家看到箱子自然会想走过去；阻挡会让它退化成"墙的变体"，
			//   与暗墙重复；而且一旦挡住关键通道，整层就不可通了。
			// ★ 第一百七十改：宝箱用**自己的贴图** `chest.png`。
			//   原来借用 `gem_up_green`（升阶材料）—— 玩家看到绿色晶体，
			//   会以为是"没用的材料"，而不是"可以开的箱子"。
			{ "chest", "宝箱", true },             // 21
			// 暗墙：sprite 必须与真墙相同，否则"暗"就没意义了
			{ "wall", "暗墙", false },             // 22
			{ "dagger", "淬毒短匕", true },       // 23 书页开火件，拾取进背包
			{ "spear", "骨刺长矛", true },        // 24 书页开火件，拾取进背包
			{ "elixir", "深海灵药", true },       // 25 书页自动回满，拾取进背包
			{ "bomb", "深海炸弹", true },         // 26 书页自动爆破，拾取进背包
			{ "revive", "潮汐之心", true },       // 27 书页复活件，拾取进背包
			{ "scroll_tp", "回城卷轴", true },    // 28 书页传送工具，拾取进背包
			{ "gem_red", "攻击宝珠", true },      // 29 书页常驻件（区别于即时生效的红宝石）
			{ "gem_blue", "防御宝珠", true },     // 30 书页常驻件（区别于即时生效的蓝宝石）
			{ "coral_switch_a", "赤珊瑚机关", true },    // 31
			{ "coral_switch_b", "蓝珊瑚机关", true },    // 32
			{ "coral_door_a", "赤珊瑚门", false },       // 33 随赤机关开合
			{ "coral_door_b", "蓝珊瑚门", false },       // 34 随蓝机关开合
			{ "tide_switch", "潮汐机关", true },         // 35 切换涨潮/退潮
			{ "tide_rock", "退潮岩桥", false },          // 36 仅退潮可走
			{ "tide_current", "涨潮水道", false },       // 37 仅涨潮可走
			{ "bone_iron", "铁骨碑", true },             // 38 削弱范围怪物防御
			{ "bone_fury", "狂潮碑", true },             // 39 削弱范围怪物攻速
			{ "bone_revive", "复苏碑", true },           // 40 阻止范围怪物回血
	} };
	if (type < 0 || type >= static_cast<int>(meta.size())) {
		return meta[TILE_WALL];
	}
	return meta[type];
}

} // namespace mt

#endif // MAGICTOWER_GAME_DATA_H

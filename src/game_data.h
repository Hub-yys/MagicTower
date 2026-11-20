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
constexpr int MAX_FLOOR = 10;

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
};

// ---------------------------------------------------------------------------
//  初始属性（契约 §10）
// ---------------------------------------------------------------------------
constexpr int INIT_HP = 1000;
constexpr int INIT_MAX_HP = 1000;
constexpr int INIT_ATK = 10;
constexpr int INIT_DEF = 10;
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
constexpr int SHOP_POOL_COUNT = 19;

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
			{ "potion_red", "深海灵药", "进袋子。摆上书页后每 12 回合回满生命，可用 2 次", 70, SHOP_HP, 900 },
			{ "gem_red", "利刃打磨", "进袋子。摆上书页后常驻攻击 +8%（至少 10）", 60, SHOP_ATK, 6 },
			{ "gem_blue", "甲壳硬化", "进袋子。摆上书页后常驻防御 +2%（至少 5）", 60, SHOP_DEF, 6 },
			{ "gold", "深海珍珠", "攻击 +2、防御 +2（立刻到手，不进袋子）", 55, SHOP_ATK, 2 },
			{ "exit", "塔灵祝福", "生命上限 +300，并回满（立刻到手，不进袋子）", 100, SHOP_MAXHP, 300 },
			// ---- 武器升阶材料（第六十一轮，用户 m04097 需求 2）----
			// 物品类：进袋子，不能吃。用法是把袋子里的它拖到武器或防具上（见
			// `MagicGame::upgrade_book_item`）。价格按品级递增。
			{ "gem_up_green", "淬潮石", "进袋子。升阶材料：把一件武器或防具升到绿色品级", 45, SHOP_ATK, 0 },
			{ "gem_up_blue", "凝露珠", "进袋子。升阶材料：把一件武器或防具升到蓝色品级", 90, SHOP_ATK, 0 },
			{ "gem_up_purple", "深渊紫晶", "进袋子。升阶材料：把一件武器或防具升到紫色品级", 170, SHOP_ATK, 0 },
			{ "gem_up_gold", "鎏金珊瑚", "进袋子。升阶材料：把一件武器或防具升到金色品级", 300, SHOP_ATK, 0 },
			{ "gem_up_red", "炽血珊瑚", "进袋子。升阶材料：把一件武器或防具升到红色品级", 520, SHOP_ATK, 0 },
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
struct MonsterDef {
	const char *sprite; // 精灵资源名
	const char *name;   // 显示名（UTF-8）
	int hp;
	int atk;
	int def;
	int gold;
	int exp;
};

constexpr int MONSTER_COUNT = 10;
constexpr int MONSTER_BOSS_ID = 9;

inline const std::array<MonsterDef, MONSTER_COUNT> &monster_table() {
	// ⚠️ sprite 字段 = 贴图文件名（slime/bat/... 这些**槽位名**必须保持不变，
	//    因为 assets/sprites/ 下的 PNG 就叫这个名字）。
	//    但**显示名 + 形象已经全部换成深海生物** —— 不要再按名字当陆地怪物。
	//
	// ---------------------------------------------------------------------
	//  ★ 为什么 id0~id8 的 def 全是 0 —— 这是「零伤害 = 0」的数值保证，不是偷懒。
	//
	//  战斗伤害 = (怪物 atk - 玩家 def) * (回合数 - 1)
	//  回合数   = ceil(怪物 hp / (玩家 atk - 怪物 def))
	//
	//  初版旧表把 def 从 1 一路涨到 150，玩家 atk 涨到 600+、def 涨到 320+ 之后：
	//    · 分子 (atk - def) 极大 ⇒ 回合数塌到 2~3 ⇒ (回合数-1) 只剩 1~2
	//    · 分母 (怪物 atk - 玩家 def) 常被抹成 0 ⇒ 伤害直接归零
	//  实测旧表 41 场里 20 场零伤害 —— 这就是玩家最初说的「一路平推」。
	//
	//  def = 0 ⇒ 怪物 atk 恒大于玩家 def ⇒ 每一场都必然掉血，不可能被摊平成 0。
	//
	//  ⚠️ id9 塔主**不要改** —— tools/selftest.gd:638-642 硬锁 hp 2500/atk 450/def 220。
	//     （塔主是唯一 def≠0 的，因为玩家打它时 atk 已经 500+，220 的 def 只减半回合数。）
	//
	// ---------------------------------------------------------------------
	//  第五十三轮（当前生效）：**每层只用一档怪**，数值由真实 C++ 轨迹反解。
	//
	//  为什么放弃「同一 id 跨层复用」：初版地图里 id 会跨相邻两三层出现，
	//  而同一个 id 要在「玩家 atk=22」和「玩家 atk=104」两种状态下都打出
	//  相近的掉血占比 —— 这两个要求互相矛盾（回合数 = ceil(hp/pd)，pd 差 4.7 倍）。
	//  `_mt_level_sim/v29feas.py` 把每个 id 的可行 hp 区间算出来证明了这个矛盾：
	//  要覆盖高层就必须 hp 很大，于是低层那几场回合数爆到 20+，一场掉 40% 血；
	//  压 hp 又让高层伤害被 clamp 成 0。**这是 id 跨层复用带来的结构性问题，
	//  调参调不掉。**
	//
	//  解法：`_mt_level_sim/remap_mobs.py` 只改 ASCII 里的数字字符
	//  （墙/道具/楼梯/门/商店/村民一个字节不动，脚本逐行断言非数字字符不变），
	//  让每层固定用一档 id：F1,F2→id0 / F3→id1 / … / F9,F10→id8。
	//  9 个杂兵 id 铺 10 层必有一对共用 —— 选 F1/F2（玩家属性差最小、目标占比最接近），
	//  而不是 F9/F10（试过，会把 F9 顶到 14.95 而 F8 max 只剩 11.85）。
	//
	//  ⚠️ 字符到 id 的映射是 `c - '1'`（见 src/level_data.cpp decode_char）：
	//     '1'→id0 … '9'→id8，而 **'0' 是塔主**。用错一位会把整层变成塔主。
	//
	//  数值由 `_mt_level_sim/v32iterate.py` 解、`v32patch.py` 写盘，输入是
	//  `check_difficulty.gd` 用 `MT_DUMP_ENCOUNTERS=1` 导出的**真实 C++ 遭遇记录**
	//  （`_mt_level_sim/_enc_loop.txt`）。**不再用 sim.py 的仿真结果标定** ——
	//  仿真器的贪心 AI 与本游戏的自动玩家不是同一个东西，实测同一层
	//  仿真说 F4 avg=18.00% 而真实跑出来 9.13%，差一倍。
	//
	//  迭代收敛靠 `_mt_level_sim/iter_loop.sh`（解表→写盘→重编→实测→再解），
	//  停止条件是轨迹不再变化。**求解器里必须包含 `LOSS_CAP = 24%`**：
	//  `check_difficulty.gd` 的自动玩家有一条「要掉超 1/4 血就绕开」的过滤器，
	//  没写进求解器时解出 30%+ 的场次会被自动玩家跳过 ⇒ 轨迹变了 ⇒ 永远不收敛。
	//
	//  最终实测（check_difficulty 真实 C++，35 场）：
	//    F1 23.00 / F2 13.67 / F3 16.63 / F4 15.70 / F5 13.72 / F6 12.73
	//    F7 12.20 / F8 12.38 / F9 13.83 / F10 19.14
	//    零伤害 0/35，前四 17.25 / 后三 15.12 / 落差 +2.13（门槛 +1.00）
	//
	//  ⚠️ 上面这组数是**道具改比例之前**（固定值时代）标定怪物表时记的。
	//     第六十一轮把血瓶/宝石改成按比例后整条曲线重跑了一遍，实测变成：
	//     F1 23.00 / F2 13.67 / F3 12.88 / F4 15.60 / F5 12.85 / F6 12.73
	//     F7 13.48 / F8 12.36 / F9 12.19 / F10 12.91
	//     零伤害 0/38，前四 16.31 / 后三 12.49 / 落差 +3.82，通关 HP 15%。
	//     两组都过判据。**怪物表的数值本身没动**（id9 塔主被 selftest 硬锁），
	//     改的只是玩家侧的道具收益 —— 所以这两组数的差异全部来自道具改动。
	//     将来再调 `*_PCT` 时，以**后一组**为基线比较。
	// ---------------------------------------------------------------------
	static const std::array<MonsterDef, MONSTER_COUNT> table = { {
			{ "slime", "水母", 70, 70, 0, 1, 4 },
			{ "bat", "蝠鲼", 320, 92, 0, 3, 8 },
			{ "skeleton", "骨鱼", 312, 223, 0, 8, 14 },
			{ "zombie", "鹅颈藤壶", 784, 207, 0, 12, 22 },
			{ "orc", "龙虾", 2616, 202, 0, 20, 32 },
			{ "golem", "寄居蟹", 1100, 261, 0, 35, 44 },
			{ "wraith", "幽灵鱼", 1002, 411, 0, 40, 58 },
			{ "knight", "螃蟹", 1672, 389, 0, 60, 74 },
			{ "dragon", "鲨鱼", 1350, 526, 0, 100, 92 },
			{ "boss", "深海鮟鱇", 2500, 450, 220, 300, 500 },
	} };
	return table;
}

inline bool monster_id_valid(int id) {
	return id >= 0 && id < MONSTER_COUNT;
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
	static const std::array<TileMeta, 23> meta = { {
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
	} };
	if (type < 0 || type >= 23) {
		return meta[TILE_WALL];
	}
	return meta[type];
}

} // namespace mt

#endif // MAGICTOWER_GAME_DATA_H

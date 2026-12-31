// ============================================================================
//  MagicTower —— 背包数据结构（契约 docs/BAG_SPEC.md §1）
//
//  纯头文件、全 inline：不新增编译单元，也不持有任何运行时状态。
//  本文件只描述「道具是什么」，不描述「怎么用」——
//  效果结算全部在 magic_game.cpp，表现层只读 get_bag_info() 的字段。
//
//  ⚠ 枚举数值 / 字段名是冻结契约，GDScript 与存档都按这些数字走，不得改动。
// ============================================================================
#ifndef MAGICTOWER_BAG_DATA_H
#define MAGICTOWER_BAG_DATA_H

#include "game_data.h"

#include <array>
#include <cstddef>

namespace mt {

// ---- 道具编号（BAG_SPEC §1，数值冻结）--------------------------------------
// ⚠ 11..15 是第六十一轮新增的升阶材料（用户 m04097 需求 2「消耗专属升阶材料」）。
//   追加在尾部而不是插在中间，是为了让旧存档里 1..10 的含义一位都不变。
enum ItemId {
	ITEM_NONE = 0,
	ITEM_POTION_RED = 1,  // 红药水
	ITEM_POTION_BLUE = 2, // 蓝药水
	ITEM_ELIXIR = 3,      // 深海灵药
	ITEM_GEM_ATK = 4,     // 攻击宝石
	ITEM_GEM_DEF = 5,     // 防御宝石
	ITEM_SWORD = 6,       // 大剑
	ITEM_SHIELD = 7,      // 大盾
	ITEM_BOMB = 8,        // 深海炸弹
	ITEM_REVIVE = 9,      // 潮汐之心
	ITEM_SCROLL_TP = 10,  // 回城卷轴
	// ---- 升阶材料（第六十一轮）----
	// 升到「绿/蓝/紫/金/红」各需要一种专属材料。为什么一种对应一级而不是
	// 通用材料：用户选的是「专属升阶材料」——通用材料会让「攒哪一件」这个问题
	// 消失，玩家只要攒一堆通用石头就能把任意武器顶满。
	ITEM_UP_GREEN = 11,  // 淬潮石   → 升到绿
	ITEM_UP_BLUE = 12,   // 凝露珠   → 升到蓝
	ITEM_UP_PURPLE = 13, // 深渊紫晶 → 升到紫
	ITEM_UP_GOLD = 14,   // 鎏金珊瑚 → 升到金
	ITEM_UP_RED = 15,    // 炽血珊瑚 → 升到红
	ITEM_DAGGER = 16,    // 淬毒短匕（书页开火件；可在商店买 / 地图拾取）
	ITEM_SPEAR = 17,     // 骨刺三叉戟（书页开火件；可在商店买 / 地图拾取）
	// ---- 2.0 Phase 2：扩充武器大类（18..32）+ Cost 扩容珠（33）----
	ITEM_SWORD_FROST = 18,     // 霜月细剑（剑系）
	ITEM_SWORD_ABYSS = 19,     // 深渊巨剑（剑系）
	ITEM_STAFF_ARCANE = 20,    // 海光法杖（法杖系）
	ITEM_STAFF_STORM = 21,     // 雷鳗魔杖（法杖系）
	ITEM_STAFF_VORTEX = 22,    // 漩涡权杖（法杖系）
	ITEM_ROD_CORAL = 23,       // 珊瑚长棍（盘龙棍系）
	ITEM_ROD_DRAGON = 24,      // 盘龙定海棍（盘龙棍系）
	ITEM_ROD_WHALE = 25,       // 双节鲸骨棍（盘龙棍系）
	ITEM_DAGGER_BOOMERANG = 26,// 锯齿回旋镖（飞刀系）
	ITEM_DAGGER_KUNAI = 27,    // 影鳞苦无（飞刀系）
	ITEM_CANNON_HAND = 28,     // 舰载手炮（火炮系）
	ITEM_CANNON_MORTAR = 29,   // 迫击海雷筒（火炮系）
	ITEM_CANNON_FLAK = 30,     // 霰弹火铳（火炮系）
	ITEM_GUN_FLINT = 31,       // 深海燧发枪（枪系）
	ITEM_GUN_BUBBLE = 32,      // 连发气泡机枪（枪系）
	ITEM_COST_PEARL = 33,      // 海魂扩容珠（永久武器 Cost 上限 +1）
	ITEM_MAX = 34
};

// 背包容量（格）与同类堆叠上限（件）
constexpr int BAG_CAP = 12;
constexpr int BAG_STACK_MAX = 9;

// 深海炸弹的固定伤害。
// 定义在这里而不是 game_data.h：它是背包道具的专属数值，
// 且**不走** pd = atk - def 的战斗公式（否则后期 atk 一高就变成秒杀）。
constexpr int ITEM_BOMB_DAMAGE = 400;

// ★ 第六十一轮（用户 m04097 需求 1）：炸弹改成「削怪物满血的 25%」。
//   出口放在这里而不是 game_data.h，因为下限 ITEM_BOMB_DAMAGE 就在上面 ——
//   bag_data.h 是 include game_data.h 的，反向引用会成环。比例常量
//   BOMB_DMG_PCT 仍在 game_data.h，和其他四条比例放一起。
//   下限 = 改革前的 400：前几层的怪（水母 70、蝠鲼 320）血量都不到 400，
//   纯比例会把它削成 17~80，前期手感与旧版完全不同；带上下限就只有
//   骨鱼（312）以上的怪才吃到比例，「改哪里、不改哪里」一目了然。
inline int bomb_damage(int monster_max_hp) {
	const int by_pct = (monster_max_hp * mt::BOMB_DMG_PCT) / 100;
	return (by_pct > ITEM_BOMB_DAMAGE) ? by_pct : ITEM_BOMB_DAMAGE;
}

// ---- 道具定义 --------------------------------------------------------------
struct ItemDef {
	const char *name;         // 中文名
	const char *sprite;       // res://assets/sprites/<sprite>.png
	const char *desc;         // 一句话说明（面板详情用）
	bool usable_in_combat;    // 逐回合战斗中能否使用
	bool usable_out_of_combat;// 平时能否使用
	bool passive;             // 被动生效（不主动使用，不会出现在"可用"列表里）
};

// 背包里的一格。紧凑数组语义：前 m_bag_used 个有效，删除时后面的槽前移。
// ★ 第六十一轮：新增 grade。武器的品级是**每一件**的属性，所以
//   「白剑」和「绿剑」在同一 id 下也必须占两格 —— 堆叠判据从
//   「id 相同」变成「id 且 grade 都相同」（见 bag_find_stackable）。
//   可升级道具（武器/防具/红蓝药水）的 grade 是 BookGrade；其余道具恒为 0。
struct BagSlot {
	int id = ITEM_NONE;
	int count = 0;
	int grade = 0; // BookGrade；0 = 不可升级道具（品级无意义）
};

inline bool item_id_valid(int id) {
	return id > ITEM_NONE && id < ITEM_MAX;
}

inline const std::array<ItemDef, ITEM_MAX> &item_table() {
	// 下标即 ItemId。ITEM_NONE 也占一位，方便越界时返回一个安全定义。
	static const std::array<ItemDef, ITEM_MAX> table = { {
			{ "无效道具", "none", "", false, false, false },
			{ "红药水", "potion_red", "回复 10% 生命上限（至少 300）", true, true, false },
			{ "蓝药水", "potion_blue", "生命上限 +6%（至少 100），当前 HP 同加", true, true, false },
			{ "深海灵药", "elixir", "HP 回满", true, true, false },
			{ "攻击宝石", "gem_red", "攻击 +8%（至少 10）", true, true, false },
			{ "防御宝石", "gem_blue", "防御 +2%（至少 5）", true, true, false },
			{ "大剑", "sword", "攻击 +50", true, true, false },
			{ "大盾", "shield", "防御 +40", true, true, false },
			{ "深海炸弹", "bomb", "对面前的怪物削去 25% 满血（至少 400）", true, true, false },
			{ "潮汐之心", "revive", "致死时自动消耗，HP 回满并获得 1 回合无敌", false, false, true },
			{ "回城卷轴", "scroll_tp", "传送回本层的落点", false, true, false },
			// ---- 升阶材料（第六十一轮，用户 m04097 需求 2）----
			// usable_* 全 false 且 passive=false ⇒ 不会出现在「可用」列表里，
			// 也不会被 use_all_items 吃掉，更不会摆上书页（book_to_item_id 不认）。
			// 它们唯一的出路是「升阶」这个动作。
			{ "淬潮石", "gem_up_green", "升阶材料：把一件武器或防具升到绿色品级", false, false, false },
			{ "凝露珠", "gem_up_blue", "升阶材料：把一件武器或防具升到蓝色品级", false, false, false },
			{ "深渊紫晶", "gem_up_purple", "升阶材料：把一件武器或防具升到紫色品级", false, false, false },
			{ "鎏金珊瑚", "gem_up_gold", "升阶材料：把一件武器或防具升到金色品级", false, false, false },
			{ "炽血珊瑚", "gem_up_red", "升阶材料：把一件武器或防具升到红色品级", false, false, false },
			// 书页新增的两件占格武器：原先没有背包 ItemId，无法购买 / 地图拾取。
			{ "淬毒短匕", "dagger", "飞刀系 · Cost 1 · 占 1×2。高频极速投掷飞刀，随品级成长", true, true, false },
			{ "骨刺三叉戟", "spear", "枪系 · Cost 3 · 占 1×3。超长高速穿刺长枪，天生无视防御", true, true, false },
			// ---- 2.0 Phase 2 扩充武器库（18..32）+ 海魂扩容珠（33）----
			{ "霜月细剑", "sword_frost", "剑系 · Cost 2 · 占 1×2。极速寒气突刺剑光，命中减速敌人", true, true, false },
			{ "深渊巨剑", "sword_abyss", "剑系 · Cost 4 · 占 2×3。超宽重劈巨浪剑气，高伤强击退破甲", true, true, false },
			{ "海光法杖", "staff_arcane", "法杖系 · Cost 2 · 占 1×3。发射自动追踪海光奥术球", true, true, false },
			{ "雷鳗魔杖", "staff_storm", "法杖系 · Cost 3 · 占 1×2。发射落雷电球，命中弹射 3 名敌人", true, true, false },
			{ "漩涡权杖", "staff_vortex", "法杖系 · Cost 4 · 占 2×2。释放持续聚怪水涡法阵，范围伤害", true, true, false },
			{ "珊瑚长棍", "rod_coral", "盘龙棍系 · Cost 2 · 占 1×3。360° 护身横扫气环，震退近身怪", true, true, false },
			{ "盘龙定海棍", "rod_dragon", "盘龙棍系 · Cost 4 · 占 1×4。大范围盘龙旋舞光轮，可格挡击碎敌方弹幕", true, true, false },
			{ "双节鲸骨棍", "rod_whale", "盘龙棍系 · Cost 2 · 占 1×2。超高频近中程双连震击", true, true, false },
			{ "锯齿回旋镖", "dagger_boomerang", "飞刀系 · Cost 3 · 占 2×2。直线穿透后折返归位，双向二段伤害", true, true, false },
			{ "影鳞苦无", "dagger_kunai", "飞刀系 · Cost 2 · 占 1×1。仅占 1 格边角，一次扇形齐射 3 枚苦无", true, true, false },
			{ "舰载手炮", "cannon_hand", "火炮系 · Cost 3 · 占 2×2。高速爆裂炮弹，命中炸开圆形 AOE", true, true, false },
			{ "迫击海雷筒", "cannon_mortar", "火炮系 · Cost 4 · 占 2×3。越障抛物线重炮，落地超大范围爆破", true, true, false },
			{ "霰弹火铳", "cannon_flak", "火炮系 · Cost 2 · 占 2×1。近中距 5 发锥形霰弹齐轰，超高击退", true, true, false },
			{ "深海燧发枪", "gun_flint", "枪系 · Cost 2 · 占 2×1。极速精准狙击直弹，超远射程高爆穿甲", true, true, false },
			{ "连发气泡机枪", "gun_bubble", "枪系 · Cost 3 · 占 2×2。高频倾泻高压水泡连射弹雨", true, true, false },
			{ "海魂扩容珠", "cost_pearl", "珍稀圣珠：使用后永久提升书页武器 Cost 上限 +1", true, true, false },
	} };
	return table;
}

// 升阶材料的「目标品级」：ITEM_UP_GREEN → GRADE_GREEN(2) …
// 返回 0 表示这不是升阶材料。
// ⚠ 这里写数字而不是 BookGrade 枚举：bag_data.h 不能 include book_data.h
//   （book_data.h 已经 include 了本文件，反向 include 会成环）。
//   两个值域在 book_data.h 顶部有 static_assert 对齐（见那里）——
//   第六十三轮补上：这里写的是裸数字，和 BookGrade 之间本来**没有任何编译期
//   约束**，改枚举不会报错、玩家却会看到「淬潮石说升绿级、实际升成蓝级」。
//   现在那几条 static_assert 会在编译期拦住这种错配。
// ★ `constexpr` 不是装饰：book_data.h 里有几条 static_assert 要拿这两个函数
//   在**编译期**求值（把这里的裸数字钉到 BookGrade 枚举上）。去掉 constexpr，
//   那几条 static_assert 会立刻报 "call to non-'constexpr' function"。
constexpr int upgrade_material_target_grade(int item_id) {
	switch (item_id) {
		case ITEM_UP_GREEN:
			return 2;
		case ITEM_UP_BLUE:
			return 3;
		case ITEM_UP_PURPLE:
			return 4;
		case ITEM_UP_GOLD:
			return 5;
		case ITEM_UP_RED:
			return 6;
		default:
			return 0;
	}
}

// 是否升阶材料（不能吃、不能摆上书页、只能拿去升级武器）
inline bool is_upgrade_material(int item_id) {
	return upgrade_material_target_grade(item_id) != 0;
}

// 「要升到 grade 这一级，该用哪件材料」（第六十三轮）。
// 是 upgrade_material_target_grade 的反函数 —— 两者必须成对存在：
// 一处写 11→2，另一处写 2→11，任何一边漏改都会出现「界面说需要淬潮石、
// 拖过去却提示材料与下一品级不匹配」这种自相矛盾。
// grade 为 1（白）或越界时返回 ITEM_NONE —— 白级是初始品级，不需要材料。
constexpr int upgrade_material_for_grade(int grade) {
	switch (grade) {
		case 2:
			return ITEM_UP_GREEN;
		case 3:
			return ITEM_UP_BLUE;
		case 4:
			return ITEM_UP_PURPLE;
		case 5:
			return ITEM_UP_GOLD;
		case 6:
			return ITEM_UP_RED;
		default:
			return ITEM_NONE;
	}
}

// 越界（含 ITEM_NONE）返回一个安全定义，绝不返回野指针
inline const ItemDef &item_def(int id) {
	if (!item_id_valid(id)) {
		return item_table()[ITEM_NONE];
	}
	return item_table()[static_cast<std::size_t>(id)];
}

// ---- 与地图 / 商店的映射 ---------------------------------------------------
// 地图格 -> 道具（BAG_SPEC §4）。返回 ITEM_NONE 表示该格仍是「即时资源」
// （钥匙 / 金币），保持旧语义直接进计数器。
inline int tile_to_item_id(int tile_type) {
	switch (tile_type) {
		case TILE_POTION_RED:
			return ITEM_POTION_RED;
		case TILE_POTION_BLUE:
			return ITEM_POTION_BLUE;
		case TILE_GEM_RED:
			return ITEM_GEM_ATK;
		case TILE_GEM_BLUE:
			return ITEM_GEM_DEF;
		case TILE_SWORD:
			return ITEM_SWORD;
		case TILE_SHIELD:
			return ITEM_SHIELD;
		case TILE_DAGGER:
			return ITEM_DAGGER;
		case TILE_SPEAR:
			return ITEM_SPEAR;
		case TILE_ELIXIR:
			return ITEM_ELIXIR;
		case TILE_BOMB:
			return ITEM_BOMB;
		case TILE_REVIVE:
			return ITEM_REVIVE;
		case TILE_SCROLL_TP:
			return ITEM_SCROLL_TP;
		case TILE_ORB_ATK:
			return ITEM_GEM_ATK;
		case TILE_ORB_DEF:
			return ITEM_GEM_DEF;
		default:
			return ITEM_NONE;
	}
}

// 商店商品池下标 -> 道具（BAG_SPEC §5）。返回 ITEM_NONE 表示这是「即时类」
// 商品（钥匙 / 深海珍珠 / 塔灵祝福），买下就立刻生效，不进背包。
// 下标顺序必须与 game_data.h 的 shop_pool() 严格一致。
inline int shop_pool_item_id(int pool_index) {
	switch (pool_index) {
		case 0:
			return ITEM_POTION_RED; // 红药水
		case 1:
			return ITEM_POTION_BLUE; // 蓝药水
		case 2:
			return ITEM_GEM_ATK; // 攻击宝石
		case 3:
			return ITEM_GEM_DEF; // 防御宝石
		case 4:
			return ITEM_SWORD; // 深海大剑
		case 5:
			return ITEM_SHIELD; // 珊瑚重盾
		case 9:
			return ITEM_ELIXIR; // 巨型红药
		case 10:
			return ITEM_GEM_ATK; // 利刃打磨
		case 11:
			return ITEM_GEM_DEF; // 甲壳硬化
		// ★ 第六十一轮：5 种武器升阶材料（池下标 14..18）
		case 14:
			return ITEM_UP_GREEN; // 淬潮石
		case 15:
			return ITEM_UP_BLUE; // 凝露珠
		case 16:
			return ITEM_UP_PURPLE; // 深渊紫晶
		case 17:
			return ITEM_UP_GOLD; // 鎏金珊瑚
		case 18:
			return ITEM_UP_RED; // 炽血珊瑚
		case 19:
			return ITEM_DAGGER; // 淬毒短匕
		case 20:
			return ITEM_SPEAR; // 骨刺长矛
		case 21:
			return ITEM_BOMB; // 深海炸弹
		case 22:
			return ITEM_REVIVE; // 潮汐之心
		case 23:
			return ITEM_SCROLL_TP; // 回城卷轴
		case 24:
			return ITEM_SWORD_FROST;
		case 25:
			return ITEM_SWORD_ABYSS;
		case 26:
			return ITEM_STAFF_ARCANE;
		case 27:
			return ITEM_STAFF_STORM;
		case 28:
			return ITEM_STAFF_VORTEX;
		case 29:
			return ITEM_ROD_CORAL;
		case 30:
			return ITEM_ROD_DRAGON;
		case 31:
			return ITEM_ROD_WHALE;
		case 32:
			return ITEM_DAGGER_BOOMERANG;
		case 33:
			return ITEM_DAGGER_KUNAI;
		case 34:
			return ITEM_CANNON_HAND;
		case 35:
			return ITEM_CANNON_MORTAR;
		case 36:
			return ITEM_CANNON_FLAK;
		case 37:
			return ITEM_GUN_FLINT;
		case 38:
			return ITEM_GUN_BUBBLE;
		case 39:
			return ITEM_COST_PEARL;
		default:
			// 6/7/8 钥匙、12 深海珍珠、13 塔灵祝福 -> 即时类
			return ITEM_NONE;
	}
}

} // namespace mt

#endif // MAGICTOWER_BAG_DATA_H

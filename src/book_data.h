// ============================================================================
//  MagicTower —— 书页数据结构（契约 docs/BOOK_SPEC.md §2）
//
//  纯头文件、全 inline：不新增编译单元，也不持有任何运行时状态。
//  本文件只描述「物件是什么、占多大」，不描述「怎么摆、怎么开火」——
//  摆放与战斗结算全部在 magic_game.cpp，表现层只读 get_book_info()。
//
//  ⚠ 枚举数值 / 字段名是冻结契约，GDScript 与存档都按这些数字走，不得改动。
// ============================================================================
#ifndef MAGICTOWER_BOOK_DATA_H
#define MAGICTOWER_BOOK_DATA_H

#include "bag_data.h"
#include "game_data.h"

#include <array>
#include <cstddef>
#include <cstdint>

namespace mt {

// ---- 书页尺寸 --------------------------------------------------------------
// 6×5 = 30 格。取这个尺寸的理由：
//   · 全套 13 种物件各放一件、且都按最小形状算，占 20 格 —— 塞得下但不宽裕；
//   · 再大（8×6）会让「放不下」这条约束消失，形状就失去意义；
//   · 再小（5×4）连两把大件都放不下，玩家第一层就会撞墙。
constexpr int BOOK_W = 6;
constexpr int BOOK_H = 5;
constexpr int BOOK_CELLS = BOOK_W * BOOK_H;

// ---- 纯几何工具（摆放合法性判定的唯一实现处）-------------------------------
// 放在头里 inline，是因为 magic_game.cpp 的摆放/移动/存档三处都要用，
// 散着写三份必然有一天不一致。
//
// ★ 位置要求在下面「书页模型」之前：书页的包围盒相交判定要用 book_overlap，
//   而 C++ 的 inline 函数同样遵循「先声明后使用」。
inline bool book_fits(int x, int y, int w, int h) {
	return x >= 0 && y >= 0 && x + w <= BOOK_W && y + h <= BOOK_H;
}

// 两个矩形（左上角+尺寸）是否重叠。相接不算重叠。
inline bool book_overlap(int ax, int ay, int aw, int ah, int bx, int by, int bw, int bh) {
	return ax < bx + bw && bx < ax + aw && ay < by + bh && by < ay + ah;
}

// ============================================================================
//  书页本身 = 俄罗斯方块式道具（第六十轮，用户 m02503 需求 4）
//
//  ★ 两层模型：**外层是书页，内层才是道具**。
//    6×5 区域先由若干张「有形状的书页」铺出来，每张书页占 2~4 格、可旋转；
//    **只有被书页覆盖的格子才允许摆放道具**。
//
//  为什么要这层：用户原话「书页是像俄罗斯方块一样的形状的道具，可以放在
//  上面的书页区域，这样道具袋的东西才能放到书页上」。也就是说书页不是
//  「一个固定的 30 格棋盘」，而是玩家收集、拼合的资源 —— 拼得越多，
//  能摆的道具越多。
// ============================================================================

constexpr int PAGE_GRID = 4; // 形状掩码用 4×4 位图（最大形状占 4×4 包围盒）

// 形状编号。带旋转后实际形状数 = 各形状的旋转种类之和。
enum BookPageShapeId {
	PAGE_NONE = 0,
	PAGE_LINE2 = 1,  // 2 格直线  ▉▉
	PAGE_LINE3 = 2,  // 3 格直线  ▉▉▉
	PAGE_ANGLE3 = 3, // 3 格 L 形 ▉
	                 //           ▉▉
	PAGE_LINE4 = 4,  // 4 格直线（I）
	PAGE_BLOCK4 = 5, // 2×2 方块（O）
	PAGE_TEE4 = 6,   // T 形
	PAGE_ELL4 = 7,   // L 形（J/L 同形）
	PAGE_ESS4 = 8,   // S 形（S/Z 同形）
	PAGE_MAX = 9
};

inline bool page_shape_valid(int shape) {
	return shape > PAGE_NONE && shape < PAGE_MAX;
}

// 一张书页的定义。mask 是**基础方向**（rot = 0）的 4×4 位图，bit = y*4 + x。
struct BookPageDef {
	const char *name; // 中文名
	int cells;        // 格数（2..4）
	std::uint16_t mask;
	int w; // 基础方向的包围盒宽
	int h; // 基础方向的包围盒高
};

inline const std::array<BookPageDef, PAGE_MAX> &page_table() {
	// 下标即 BookPageShapeId。
	// 掩码按「行优先」写：bit 0 = (0,0)，bit 1 = (1,0) …，bit 4 = (0,1)。
	static const std::array<BookPageDef, PAGE_MAX> table = { {
			{ "空", 0, 0x0000u, 1, 1 },
			// ▉▉
			{ "短页", 2, 0x0003u, 2, 1 },
			// ▉▉▉
			{ "长条页", 3, 0x0007u, 3, 1 },
			// ▉
			// ▉▉
			{ "折角页", 3, 0x0031u, 2, 2 },
			// ▉▉▉▉
			{ "长页", 4, 0x000Fu, 4, 1 },
			// ▉▉
			// ▉▉
			{ "方页", 4, 0x0033u, 2, 2 },
			// ▉▉▉
			//  ▉
			{ "T 形页", 4, 0x0027u, 3, 2 },
			// ▉
			// ▉
			// ▉▉
			{ "L 形页", 4, 0x0311u, 2, 3 },
			//  ▉▉
			// ▉▉
			{ "S 形页", 4, 0x0036u, 3, 2 },
	} };
	return table;
}

inline const BookPageDef &page_def(int shape) {
	if (!page_shape_valid(shape)) {
		return page_table()[PAGE_NONE];
	}
	return page_table()[static_cast<std::size_t>(shape)];
}

// 把 4×4 位图顺时针旋转 90°：(x,y) → (h-1-y, x)，包围盒变成 h×w。
inline std::uint16_t page_rotate_mask(std::uint16_t mask, int w, int h) {
	std::uint16_t out = 0;
	for (int y = 0; y < h; ++y) {
		for (int x = 0; x < w; ++x) {
			if ((mask & (static_cast<std::uint16_t>(1) << (y * PAGE_GRID + x))) == 0) {
				continue;
			}
			const int nx = h - 1 - y;
			const int ny = x;
			out |= static_cast<std::uint16_t>(1) << (ny * PAGE_GRID + nx);
		}
	}
	return out;
}

// 取「某形状旋转 rot 次（顺时针，0..3）」之后的掩码与包围盒。
// rot 会被归一化到 0..3，所以调用方不必自己取模。
inline void page_shape_at(int shape, int rot, std::uint16_t &out_mask, int &out_w, int &out_h) {
	const BookPageDef &base = page_def(shape);
	std::uint16_t m = base.mask;
	int w = base.w;
	int h = base.h;
	int r = ((rot % 4) + 4) % 4;
	for (int i = 0; i < r; ++i) {
		m = page_rotate_mask(m, w, h);
		const int t = w;
		w = h;
		h = t;
	}
	out_mask = m;
	out_w = w;
	out_h = h;
}

// 两个朝向的掩码/包围盒是否**不一样**。
// ★ 第六十五轮（用户 m08021 需求 1）：判断「这一转有没有效果」必须拿**当前朝向**
//   跟**下一朝向**比，不能拿基础朝向（rot 0）当参照 ——
//   长条页 3×1 在 rot 2 时又变回 3×1，跟 rot 0 一模一样，于是「拿 rot 0 当参照」
//   的旧写法会把「rot 1 → rot 2」误判成「转过来还是原样」而拒绝；
//   玩家转一次之后就再也转不动了，看上去就是「旋转几次后失效」。
//   （长条页/长页/短页/S 形页都只有两种可见朝向，正是重灾区。）
inline bool page_rot_differs(int shape, int rot_a, int rot_b) {
	std::uint16_t a = 0;
	int aw = 0;
	int ah = 0;
	page_shape_at(shape, rot_a, a, aw, ah);
	std::uint16_t b = 0;
	int bw = 0;
	int bh = 0;
	page_shape_at(shape, rot_b, b, bw, bh);
	return a != b || aw != bw || ah != bh;
}

// 该形状旋转 rot 次后，是否与**基础方向**不同。
// 回答的是「这个形状到底转不转得动」（方页 = 永远转不动），
// 不适合用来判断某一次具体的旋转该不该允许 —— 那要用 page_rot_differs()。
inline bool page_rot_changes(int shape, int rot) {
	return page_rot_differs(shape, 0, rot);
}

// ---- 武器品级（第六十一轮，用户 m04097 需求 2）-----------------------------
// ★ 品级是**每一件武器的实例属性**，不是物件类型属性。
//   两把「深海大剑」可以是白色和金色 —— 所以品级必须存在 BagSlot 与
//   BookPlacement 里，不能塞进 BookItemDef（那会让同一 id 的所有件都同级）。
//
// 用户定下的规则（m04156 回答，三条同时成立，不是三选一）：
//   ① 品级决定**数值强度** —— 白→红每级乘一个百分比；
//   ② 品级决定**冷却** —— 高品级开火更勤（有下限 1，见 grade_cooldown）；
//   ③ 品级决定**特效** —— 紫色起破防、金色起吸血、红色再加一档数值。
enum BookGrade {
	GRADE_NONE = 0,   // 非武器（药水/宝石/材料）用这个，不可升阶
	GRADE_WHITE = 1,  // 白
	GRADE_GREEN = 2,  // 绿
	GRADE_BLUE = 3,   // 蓝
	GRADE_PURPLE = 4, // 紫
	GRADE_GOLD = 5,   // 金
	GRADE_RED = 6,    // 红
	GRADE_MAX = 7
};

inline bool grade_valid(int g) {
	return g > GRADE_NONE && g < GRADE_MAX;
}

// 品级中文名（给 UI 直接显示）
inline const char *grade_name(int g) {
	static const char *names[GRADE_MAX] = { "无", "白", "绿", "蓝", "紫", "金", "红" };
	if (g < 0 || g >= GRADE_MAX) {
		return names[GRADE_NONE];
	}
	return names[g];
}

// 品级颜色（#RRGGBB，给 UI 用）。C++ 侧不引入引擎 Color，保持纯数据头文件。
inline const char *grade_color(int g) {
	static const char *colors[GRADE_MAX] = {
		"#7f8c8d", // 无（灰）
		"#e6e9ec", // 白
		"#4ade80", // 绿
		"#60a5fa", // 蓝
		"#c084fc", // 紫
		"#fbbf24", // 金
		"#f87171", // 红
	};
	if (g < 0 || g >= GRADE_MAX) {
		return colors[GRADE_NONE];
	}
	return colors[g];
}

// 攻击倍率（百分比）。白色 = 现在的平衡值（100%），红 = 4 倍。
// ★ 白 = 100% 是刻意的：这样第六十轮已经标定好的难度曲线在「全是白装」
//   的初始状态下完全不变，品级只是在它之上叠加成长空间。
inline int grade_atk_pct(int g) {
	static const int pct[GRADE_MAX] = { 0, 100, 140, 190, 250, 320, 400 };
	if (g < 0 || g >= GRADE_MAX) {
		return 0;
	}
	return pct[g];
}

// 冷却缩减（回合）。高品级开火更勤，但**下限 1**：冷却 0 在没有开火件的
// 语义里表示「常驻加成」，会让这件武器从「开火」变成「常驻」，那是另一回事。
inline int grade_cd_delta(int g) {
	static const int delta[GRADE_MAX] = { 0, 0, 0, -1, -1, -2, -2 };
	if (g < 0 || g >= GRADE_MAX) {
		return 0;
	}
	return delta[g];
}

// 是否无视怪物防御（紫色起）。只有对塔主（def 220）才看得出差别，
// 这正是它作为「紫级奖励」的位置 —— 杂兵 def 恒为 0（见 game_data.h 的
// monster_table 长注释：id0~id8 的 def 全 0 是「零伤害不可能」的保证）。
inline bool grade_has_pierce(int g) {
	return g >= GRADE_PURPLE;
}

// 吸血百分比（金色起的特效）：按本刀实际造成的伤害回这么多血。
// 为什么不是「固定回血」：固定值在高层（怪血 1300+）等于没有，
// 按伤害比例才随玩家的攻击成长一起走。
inline int grade_lifesteal_pct(int g) {
	static const int pct[GRADE_MAX] = { 0, 0, 0, 0, 0, 20, 30 };
	if (g < 0 || g >= GRADE_MAX) {
		return 0;
	}
	return pct[g];
}

// 把基础攻击加成换算成「这个品级下的实际值」。
inline int grade_atk_bonus(int base, int g) {
	const int pct = grade_atk_pct(g);
	if (pct <= 0) {
		return 0;
	}
	// 四舍五入到整数：+50 的剑在 140% 下是 +70，不是 +69。
	return (base * pct + 50) / 100;
}

// 把基础冷却换算成「这个品级下的实际冷却」，下限 1。
inline int grade_cooldown(int base_cd, int g) {
	if (base_cd <= 0) {
		return 0; // 常驻件不吃冷却缩减
	}
	const int out = base_cd + grade_cd_delta(g);
	return (out < 1) ? 1 : out;
}

// 可升阶的物件（武器 + 防具）。药水/宝石/材料都不是装备。
// 函数体放在下面 enum BookItemId 之后（那里才看得到 BOOK_SWORD 等枚举值）。

// ---- 2.0 武器流派大类 + 武器 Cost 构筑体系 ---------------------------------
// 铁律：
//   · 书页上只要放了任意一把武器，当前流派即锁定为该大类；
//   · 同大类下的多种武器可以同时摆放（如大剑 + 霜月细剑 + 深渊巨剑）；
//   · 不同大类的武器禁止混放；取下所有武器后即可自由转职；
//   · 每把武器有独立 Cost，总 Cost 不得超过「初始 6 + 等级成长 + 扩容珠」。
constexpr int INIT_WEAPON_COST_CAP = 6;

enum WeaponClass {
	WCLASS_NONE = 0,   // 非武器（防具/宝珠/药水/炸弹/圣物/卷轴）
	WCLASS_SWORD = 1,  // 剑系
	WCLASS_STAFF = 2,  // 法杖系
	WCLASS_ROD = 3,    // 盘龙棍系
	WCLASS_DAGGER = 4, // 飞刀系
	WCLASS_CANNON = 5, // 火炮系
	WCLASS_GUN = 6,    // 枪系（火枪/长枪三叉戟）
	WCLASS_MAX = 7
};

inline bool weapon_class_valid(int cls) {
	return cls > WCLASS_NONE && cls < WCLASS_MAX;
}

inline const char *weapon_class_name(int cls) {
	static const char *names[WCLASS_MAX] = {
		"未锁定", "剑系", "法杖系", "盘龙棍系", "飞刀系", "火炮系", "枪系"
	};
	if (cls < 0 || cls >= WCLASS_MAX) {
		return names[WCLASS_NONE];
	}
	return names[cls];
}

inline const char *weapon_class_color(int cls) {
	static const char *colors[WCLASS_MAX] = {
		"#8fb3bd", // 未锁定
		"#60e0ff", // 剑系（海光青）
		"#c084fc", // 法杖系（秘法紫）
		"#fbbf24", // 盘龙棍系（龙纹金）
		"#4ade80", // 飞刀系（淬毒翠）
		"#fb923c", // 火炮系（炽焰橙）
		"#93c5fd", // 枪系（钢蓝）
	};
	if (cls < 0 || cls >= WCLASS_MAX) {
		return colors[WCLASS_NONE];
	}
	return colors[cls];
}

// ---- 物件编号（BOOK_SPEC §2，1..12 数值冻结，13..27 为 2.0 扩充武器）-------
enum BookItemId {
	BOOK_NONE = 0,
	BOOK_SWORD = 1,            // 深海大剑      1×3  剑系   Cost 2
	BOOK_SHIELD = 2,           // 珊瑚重盾      2×2  非武器 Cost 0
	BOOK_DAGGER = 3,           // 淬毒短匕      1×2  飞刀系 Cost 1
	BOOK_SPEAR = 4,            // 骨刺三叉戟    1×3  枪系   Cost 3
	BOOK_GEM_ATK = 5,          // 攻击宝珠      1×1  非武器 Cost 0
	BOOK_GEM_DEF = 6,          // 防御宝珠      1×1  非武器 Cost 0
	BOOK_POTION_RED = 7,       // 红药水        1×1  非武器 Cost 0
	BOOK_POTION_BLUE = 8,      // 蓝药水        1×1  非武器 Cost 0
	BOOK_ELIXIR = 9,           // 深海灵药      1×2  非武器 Cost 0
	BOOK_BOMB = 10,            // 深海炸弹      2×2  非武器 Cost 0
	BOOK_TIDE_HEART = 11,      // 潮汐之心      2×2  非武器 Cost 0
	BOOK_SCROLL_TP = 12,       // 回城卷轴      1×1  非武器 Cost 0
	// ---- 2.0 Phase 2 扩充武器（6 大类 × 3 把 = 18 把全量武器）----
	BOOK_SWORD_FROST = 13,     // 霜月细剑      1×2  剑系     Cost 2
	BOOK_SWORD_ABYSS = 14,     // 深渊巨剑      2×3  剑系     Cost 4
	BOOK_STAFF_ARCANE = 15,    // 海光法杖      1×3  法杖系   Cost 2
	BOOK_STAFF_STORM = 16,     // 雷鳗魔杖      1×2  法杖系   Cost 3
	BOOK_STAFF_VORTEX = 17,    // 漩涡权杖      2×2  法杖系   Cost 4
	BOOK_ROD_CORAL = 18,       // 珊瑚长棍      1×3  盘龙棍系 Cost 2
	BOOK_ROD_DRAGON = 19,      // 盘龙定海棍    1×4  盘龙棍系 Cost 4
	BOOK_ROD_WHALE = 20,       // 双节鲸骨棍    1×2  盘龙棍系 Cost 2
	BOOK_DAGGER_BOOMERANG = 21,// 锯齿回旋镖    2×2  飞刀系   Cost 3
	BOOK_DAGGER_KUNAI = 22,    // 影鳞苦无      1×1  飞刀系   Cost 2
	BOOK_CANNON_HAND = 23,     // 舰载手炮      2×2  火炮系   Cost 3
	BOOK_CANNON_MORTAR = 24,   // 迫击海雷筒    2×3  火炮系   Cost 4
	BOOK_CANNON_FLAK = 25,     // 霰弹火铳      2×1  火炮系   Cost 2
	BOOK_GUN_FLINT = 26,       // 深海燧发枪    2×1  枪系     Cost 2
	BOOK_GUN_BUBBLE = 27,      // 连发气泡机枪  2×2  枪系     Cost 3
	BOOK_MAX = 28
};

// 可升阶的物件（武器：涵盖全部 6 大类 18 把武器）。
inline bool book_is_weapon(int book_id) {
	return book_id == BOOK_SWORD || book_id == BOOK_DAGGER || book_id == BOOK_SPEAR
		|| (book_id >= BOOK_SWORD_FROST && book_id < BOOK_MAX);
}

// 可升阶的物件（武器 + 防具 + 特殊圣物：深海炸弹 / 潮汐之心）。
// ⚠ 刻意**不**把 SHIELD/BOMB/TIDE_HEART 塞进 book_is_weapon：那个函数还被
//   UI 的「武器」分类用着。武器的语义没有变，变的是「能升阶与融合」。
inline bool book_upgradable(int book_id) {
	return book_is_weapon(book_id) || book_id == BOOK_SHIELD
		|| book_id == BOOK_BOMB || book_id == BOOK_TIDE_HEART;
}

// 跨道具淬炼催化物（多途径升阶用）：
//   武器 / 深海炸弹 ← 攻击宝石
//   珊瑚重盾        ← 防御宝石
//   潮汐之心        ← 深海灵药
inline int upgrade_catalyst_for_book(int book_id) {
	if (book_is_weapon(book_id) || book_id == BOOK_BOMB) {
		return ITEM_GEM_ATK;
	}
	if (book_id == BOOK_SHIELD) {
		return ITEM_GEM_DEF;
	}
	if (book_id == BOOK_TIDE_HEART) {
		return ITEM_ELIXIR;
	}
	return ITEM_NONE;
}

// 深海炸弹按品级缩放的爆破伤害（白品 100% 保持原值，红品 400% 下限 + 更高满血比例）。
inline int bomb_damage_graded(int monster_max_hp, int grade) {
	const int g = (grade > GRADE_NONE && grade < GRADE_MAX) ? grade : static_cast<int>(GRADE_WHITE);
	static const int pct_tbl[GRADE_MAX] = { 25, 25, 30, 36, 44, 52, 62 };
	const int by_pct = (monster_max_hp * pct_tbl[g]) / 100;
	const int floor_dmg = grade_atk_bonus(ITEM_BOMB_DAMAGE, g);
	return (by_pct > floor_dmg) ? by_pct : floor_dmg;
}

// 潮汐之心复活时按品级提供的额外最大生命增幅百分比（白品 0% 兼容旧规则）。
inline int revive_maxhp_surge_pct(int grade) {
	static const int surge[GRADE_MAX] = { 0, 0, 8, 16, 25, 36, 50 };
	if (grade < 0 || grade >= GRADE_MAX) {
		return 0;
	}
	return surge[grade];
}

// 升阶材料向上提纯（2 × 低级材料 → 1 × 高一级材料，红级封顶）。
inline int next_upgrade_material(int item_id) {
	switch (item_id) {
		case ITEM_UP_GREEN:
			return ITEM_UP_BLUE;
		case ITEM_UP_BLUE:
			return ITEM_UP_PURPLE;
		case ITEM_UP_PURPLE:
			return ITEM_UP_GOLD;
		case ITEM_UP_GOLD:
			return ITEM_UP_RED;
		default:
			return ITEM_NONE;
	}
}

// 可重复合成的物件（第六十二轮）：只有红/蓝药水，两件同款同品级 → 一件高一级。
// 深海灵药/炸弹刻意不在此列 —— 它们的价值不在「数量换品级」。
inline bool item_mergeable(int item_id) {
	return item_id == ITEM_POTION_RED || item_id == ITEM_POTION_BLUE;
}

// ★ 第六十三轮：把 bag_data.h 里「材料 → 目标品级」的**裸数字**钉到本文件的
//   BookGrade 枚举上。
//
// 为什么需要它：`upgrade_material_target_grade()` 在 bag_data.h 里写的是
// 2/3/4/5/6，不能写 `GRADE_GREEN` 这些名字 —— bag_data.h 被本文件 include，
// 反向 include 会成环。于是那张映射表和 BookGrade 的实际取值之间**没有任何
// 编译期约束**：谁把枚举改成从 0 开始、或者中间插一档，编译器不会说一个字，
// 而玩家会看到「淬潮石说升绿级、实际升成蓝级」。
//
// 把它放在这里的原因：本文件已经 include 了 bag_data.h，两边的符号都可见，
// 是全项目唯一能同时看见两个值域的地方。static_assert 在头文件里是安全的
// （只在编译期求值，不产生符号，不需要 inline）。
static_assert(mt::upgrade_material_target_grade(mt::ITEM_UP_GREEN)
		== static_cast<int>(mt::GRADE_GREEN),
	"淬潮石的目标品级必须等于 GRADE_GREEN —— 见 bag_data.h 的裸数字");
static_assert(mt::upgrade_material_target_grade(mt::ITEM_UP_BLUE)
		== static_cast<int>(mt::GRADE_BLUE),
	"凝露珠的目标品级必须等于 GRADE_BLUE");
static_assert(mt::upgrade_material_target_grade(mt::ITEM_UP_PURPLE)
		== static_cast<int>(mt::GRADE_PURPLE),
	"深渊紫晶的目标品级必须等于 GRADE_PURPLE");
static_assert(mt::upgrade_material_target_grade(mt::ITEM_UP_GOLD)
		== static_cast<int>(mt::GRADE_GOLD),
	"鎏金珊瑚的目标品级必须等于 GRADE_GOLD");
static_assert(mt::upgrade_material_target_grade(mt::ITEM_UP_RED)
		== static_cast<int>(mt::GRADE_RED),
	"炽血珊瑚的目标品级必须等于 GRADE_RED");
// 反函数（第六十三轮新增）也必须对得上：正着写 11→2、反着写 2→11，
// 任何一边漏改，界面就会说「需要淬潮石」而升阶却拒绝。
static_assert(mt::upgrade_material_for_grade(static_cast<int>(mt::GRADE_GREEN))
		== mt::ITEM_UP_GREEN,
	"upgrade_material_for_grade 必须是 upgrade_material_target_grade 的反函数");
static_assert(mt::upgrade_material_for_grade(static_cast<int>(mt::GRADE_RED))
		== mt::ITEM_UP_RED,
	"红级材料的反函数对不上 —— 检查 bag_data.h 的两张表");
// 白级不需要材料（反函数在 grade<2 必须返回 ITEM_NONE）。
static_assert(mt::upgrade_material_for_grade(static_cast<int>(mt::GRADE_WHITE))
		== mt::ITEM_NONE,
	"白级是初始品级，不该有材料 —— upgrade_material_for_grade(1) 必须返回 ITEM_NONE");

// 品级封顶判断：已经红级就不能再升/再合了。
inline bool grade_capped(int g) {
	return g >= GRADE_RED;
}

// 合成/升阶的下一个品级（封顶时返回 GRADE_RED 本身）。
inline int grade_next(int g) {
	return grade_capped(g) ? static_cast<int>(GRADE_RED) : (g + 1);
}

// 「按品级放大的一个数值」。
// ★ 第六十二轮：药水的回复量/上限成长也吃这张表（grade_atk_pct），
//   所以给 grade_atk_bonus 起一个不限「攻击」的别名 —— 两者**必须是同一个
//   函数体**：品级倍率是全局唯一的一套，哪天调平衡只能改一处。
//   白级 pct=100 ⇒ 原值不变（老行为完全兼容），红级 pct=400 ⇒ 4 倍。
inline int grade_scaled_amount(int base, int g) {
	return grade_atk_bonus(base, g);
}

// 把「可能没写 / 写了非法值」的品级兜成白级。
// ★ 用途：凡是**会按品级放大数值**的地方（药水回复量、装备主属性）都必须先过
//   这一道 —— grade_atk_bonus 对 GRADE_NONE 返回 0，漏兜一次就是「白药水回 0 血」。
//   存档兼容也依赖它：老存档里没有 grade 键时读到 0，读者必须当成白级。
inline int grade_or_white(int g) {
	return grade_valid(g) ? g : static_cast<int>(GRADE_WHITE);
}

// ---- 物件定义 --------------------------------------------------------------
// ★ atk_bonus 有两种含义，取决于 cooldown：
//     cooldown == 0 ⇒ 常驻加成（宝石/重盾），每秒生效；
//     cooldown >  0 ⇒ 开火件一发的伤害（剑/匕/矛），只在开火那一刀结算。
//   之所以共用同一个字段而不是新开一个：新开就要维护「加成」与「单发伤害」
//   两套语义的同步，而它们在同一件物件上永远是互斥的 —— 用一个字段，
//   book_atk_bonus() 只要跳过 cooldown > 0 的物件，就不可能算错。
struct BookItemDef {
	const char *name;   // 中文名
	const char *sprite; // res://assets/sprites/<sprite>.png
	const char *desc;   // 一句话说明（面板详情用）
	int w;              // 占格宽（1..BOOK_W）
	int h;              // 占格高（1..BOOK_H）
	int atk_bonus;      // 常驻攻击加成 / 武器单发伤害加成
	int def_bonus;      // 常驻防御加成
	int cooldown;       // >0 = 开火冷却档位；0 = 常驻/被动/工具
	int durability;     // 初始可开火次数（0 = 无限）
	int weapon_class;   // WeaponClass；非武器为 WCLASS_NONE
	int cost;           // 武器 Cost（非武器为 0）
};

inline bool book_id_valid(int id) {
	return id > BOOK_NONE && id < BOOK_MAX;
}

inline const std::array<BookItemDef, BOOK_MAX> &book_table() {
	static const std::array<BookItemDef, BOOK_MAX> table = { {
			{ "空", "none", "", 1, 1, 0, 0, 0, 0, WCLASS_NONE, 0 },
			{ "深海大剑", "sword", "剑系 · Cost 2 · 占 1×3。宽幅穿透剑气波，攻防均衡、随品级成长", 1, 3, SWORD_ATK, 0, 3, 0, WCLASS_SWORD, 2 },
			{ "珊瑚重盾", "shield", "通用防具 · 占 2×2。常驻防御加成，随品级成长", 2, 2, 0, SHIELD_DEF, 0, 0, WCLASS_NONE, 0 },
			{ "淬毒短匕", "dagger", "飞刀系 · Cost 1 · 占 1×2。低费高频投掷飞刀，随品级成长", 1, 2, 15, 0, 2, 0, WCLASS_DAGGER, 1 },
			{ "骨刺三叉戟", "spear", "枪系 · Cost 3 · 占 1×3。超长高速穿刺长枪，天生无视防御", 1, 3, 35, 0, 4, 0, WCLASS_GUN, 3 },
			{ "攻击宝珠", "gem_red", "通用配件 · 占 1×1。常驻攻击加成（同攻击宝石）", 1, 1, GEM_RED_ATK, 0, 0, 0, WCLASS_NONE, 0 },
			{ "防御宝珠", "gem_blue", "通用配件 · 占 1×1。常驻防御加成（同防御宝石）", 1, 1, 0, GEM_BLUE_DEF, 0, 0, WCLASS_NONE, 0 },
			{ "红药水", "potion_red", "通用配件 · 占 1×1。战斗中自动按冷却回血（10% 上限，至少 300）", 1, 1, 0, 0, 5, 0, WCLASS_NONE, 0 },
			{ "蓝药水", "potion_blue", "通用配件 · 占 1×1。战斗中自动按冷却提升生命上限 +6%", 1, 1, 0, 0, 6, 0, WCLASS_NONE, 0 },
			{ "深海灵药", "elixir", "通用配件 · 占 1×2。低血量时自动触发回满生命，耐久 2", 1, 2, 0, 0, 12, 2, WCLASS_NONE, 0 },
			{ "深海炸弹", "bomb", "通用圣物 · 占 2×2。周期抛投深海炸弹引发范围爆破，耐久 3", 2, 2, 0, 0, 8, 3, WCLASS_NONE, 0 },
			{ "潮汐之心", "revive", "通用圣物 · 占 2×2。被动：致死时自动消耗，HP 回满", 2, 2, 0, 0, 0, 1, WCLASS_NONE, 0 },
			{ "回城卷轴", "scroll_tp", "通用工具 · 占 1×1。非战斗工具，传送回本层入口", 1, 1, 0, 0, 0, 1, WCLASS_NONE, 0 },
			// ---- 2.0 Phase 2 扩充 15 把差异化武器 ----
			{ "霜月细剑", "sword_frost", "剑系 · Cost 2 · 占 1×2。极速寒气剑光突刺，命中减速敌人", 1, 2, 28, 0, 2, 0, WCLASS_SWORD, 2 },
			{ "深渊巨剑", "sword_abyss", "剑系 · Cost 4 · 占 2×3。超宽巨浪重劈，高伤破甲强击退", 2, 3, 82, 0, 5, 0, WCLASS_SWORD, 4 },
			{ "海光法杖", "staff_arcane", "法杖系 · Cost 2 · 占 1×3。自动追踪海光奥术法球，稳定风筝", 1, 3, 34, 0, 3, 0, WCLASS_STAFF, 2 },
			{ "雷鳗魔杖", "staff_storm", "法杖系 · Cost 3 · 占 1×2。落雷电球，命中弹射 3 名附近敌人", 1, 2, 42, 0, 3, 0, WCLASS_STAFF, 3 },
			{ "漩涡权杖", "staff_vortex", "法杖系 · Cost 4 · 占 2×2。召唤持续聚怪深海水涡法阵，范围绞杀", 2, 2, 58, 0, 5, 0, WCLASS_STAFF, 4 },
			{ "珊瑚长棍", "rod_coral", "盘龙棍系 · Cost 2 · 占 1×3。360° 护身横扫气环，强力震退近身怪", 1, 3, 32, 0, 3, 0, WCLASS_ROD, 2 },
			{ "盘龙定海棍", "rod_dragon", "盘龙棍系 · Cost 4 · 占 1×4。大范围盘龙旋舞光轮，可格挡并击碎敌方弹幕", 1, 4, 66, 0, 4, 0, WCLASS_ROD, 4 },
			{ "双节鲸骨棍", "rod_whale", "盘龙棍系 · Cost 2 · 占 1×2。超高频近中程双连震击，越打越快", 1, 2, 24, 0, 2, 0, WCLASS_ROD, 2 },
			{ "锯齿回旋镖", "dagger_boomerang", "飞刀系 · Cost 3 · 占 2×2。直线穿透后折返归位，双向二段切割", 2, 2, 38, 0, 3, 0, WCLASS_DAGGER, 3 },
			{ "影鳞苦无", "dagger_kunai", "飞刀系 · Cost 2 · 占 1×1。仅占 1 格边角，一次扇形齐射 3 枚苦无", 1, 1, 20, 0, 2, 0, WCLASS_DAGGER, 2 },
			{ "舰载手炮", "cannon_hand", "火炮系 · Cost 3 · 占 2×2。高速爆裂炮弹，命中炸开圆形 AOE", 2, 2, 54, 0, 4, 0, WCLASS_CANNON, 3 },
			{ "迫击海雷筒", "cannon_mortar", "火炮系 · Cost 4 · 占 2×3。越障抛物线重炮，落地超大范围冲击波", 2, 3, 78, 0, 5, 0, WCLASS_CANNON, 4 },
			{ "霰弹火铳", "cannon_flak", "火炮系 · Cost 2 · 占 2×1。近中距 5 发锥形霰弹齐轰，超高击退", 2, 1, 26, 0, 3, 0, WCLASS_CANNON, 2 },
			{ "深海燧发枪", "gun_flint", "枪系 · Cost 2 · 占 2×1。极速精准狙击直弹，超远射程必穿甲", 2, 1, 46, 0, 3, 0, WCLASS_GUN, 2 },
			{ "连发气泡机枪", "gun_bubble", "枪系 · Cost 3 · 占 2×2。超高频倾泻高压水泡连射弹雨", 2, 2, 18, 0, 1, 0, WCLASS_GUN, 3 },
	} };
	return table;
}

// 越界（含 BOOK_NONE）返回一个安全定义，绝不返回野指针
inline const BookItemDef &book_def(int id) {
	if (!book_id_valid(id)) {
		return book_table()[BOOK_NONE];
	}
	return book_table()[static_cast<std::size_t>(id)];
}

// ---- 书页上的一件已摆放物件 ------------------------------------------------
// origin 是左上角格坐标；同一本书里所有物件的矩形互不重叠。
// 不存整张占格表：存了就要维护同步，而它完全由 id→def.w/h + origin 推出。
// ★ 第六十一轮：新增 grade —— 品级是「这一件」的属性，不是物件类型的属性，
//   所以摆上书页之后必须继续带着它。数值/冷却/特效全部由 grade 现算
//   （见上面的 grade_atk_bonus / grade_cooldown / grade_has_pierce …），
//   **不把算好的结果写回这里** —— 那会让「改品级」变成两处要同步的事。
struct BookPlacement {
	int id = BOOK_NONE;
	int x = 0;
	int y = 0;
	int cooldown_left = 0;   // 剩余冷却回合（0 = 本回合可开火）
	int durability_left = 0; // 剩余开火次数（0 = 无限）
	int grade = 0;           // BookGrade；0 = 非武器 / 未升阶（默认白）
	int rot = 0;             // 顺时针旋转次数 0..3（奇数次旋转交换宽高）
};

inline int book_norm_rot(int rot) {
	return ((rot % 4) + 4) % 4;
}

inline void book_item_size(int book_id, int rot, int &out_w, int &out_h) {
	const BookItemDef &d = book_def(book_id);
	if ((book_norm_rot(rot) & 1) != 0) {
		out_w = d.h;
		out_h = d.w;
	} else {
		out_w = d.w;
		out_h = d.h;
	}
}

// ---- 已铺在 6×5 区域上的一张书页 -------------------------------------------
// x/y 是这张页旋转后的包围盒左上角（格坐标）；rot 是顺时针旋转次数 0..3。
// 形状本身（掩码 / 包围盒）由 shape + rot 推出，不存第二份。
struct BookPage {
	int shape = PAGE_NONE; // BookPageShapeId
	int rot = 0;           // 顺时针旋转 0..3
	int x = 0;             // 包围盒左上角
	int y = 0;
};

// 一张书页（shape 旋转 rot 次后摆在 px,py）是否覆盖格 (x,y)。
inline bool page_covers_cell(const BookPage &page, int x, int y) {
	if (!page_shape_valid(page.shape)) {
		return false;
	}
	std::uint16_t mask = 0;
	int w = 0;
	int h = 0;
	page_shape_at(page.shape, page.rot, mask, w, h);
	const int lx = x - page.x;
	const int ly = y - page.y;
	if (lx < 0 || ly < 0 || lx >= w || ly >= h) {
		return false;
	}
	return (mask & (static_cast<std::uint16_t>(1) << (ly * PAGE_GRID + lx))) != 0;
}

// 一张书页的包围盒是否与矩形 (x,y,w,h) 相交（只判包围盒，用于快速跳过）。
inline bool page_box_overlaps_rect(const BookPage &page, int x, int y, int w, int h) {
	std::uint16_t mask = 0;
	int pw = 0;
	int ph = 0;
	page_shape_at(page.shape, page.rot, mask, pw, ph);
	return book_overlap(page.x, page.y, pw, ph, x, y, w, h);
}

// 两张书页的包围盒是否相交。
inline bool page_box_overlaps_page(const BookPage &a, const BookPage &b) {
	std::uint16_t ma = 0;
	int aw = 0;
	int ah = 0;
	page_shape_at(a.shape, a.rot, ma, aw, ah);
	std::uint16_t mb = 0;
	int bw = 0;
	int bh = 0;
	page_shape_at(b.shape, b.rot, mb, bw, bh);
	return book_overlap(a.x, a.y, aw, ah, b.x, b.y, bw, bh);
}

// 未摆放区的一格。
//
// ★ 实际上未摆放区**就是背包**（见 magic_game.h 的注释）：这里不再单独定义
//   BookSlot 结构，直接用 mt::BagSlot。留这条注释是为了让后来者知道
//   「为什么 book_data.h 里没有 stash 相关类型」——不是漏了，是刻意的。

// ---- 纯几何工具已上移到文件头部（书页模型要先用到 book_overlap）-------------

// ---- 与地图 / 商店的映射 ---------------------------------------------------
// 地图格 -> 书页物件（BOOK_SPEC §9）。返回 BOOK_NONE 表示该格仍是「即时资源」
// （钥匙 / 金币），保持旧语义直接进计数器。
inline int tile_to_book_id(int tile_type) {
	switch (tile_type) {
		case TILE_POTION_RED:
			return BOOK_POTION_RED;
		case TILE_POTION_BLUE:
			return BOOK_POTION_BLUE;
		case TILE_GEM_RED:
			return BOOK_GEM_ATK;
		case TILE_GEM_BLUE:
			return BOOK_GEM_DEF;
		case TILE_SWORD:
			return BOOK_SWORD;
		case TILE_SHIELD:
			return BOOK_SHIELD;
		case TILE_DAGGER:
			return BOOK_DAGGER;
		case TILE_SPEAR:
			return BOOK_SPEAR;
		case TILE_ELIXIR:
			return BOOK_ELIXIR;
		case TILE_BOMB:
			return BOOK_BOMB;
		case TILE_REVIVE:
			return BOOK_TIDE_HEART;
		case TILE_SCROLL_TP:
			return BOOK_SCROLL_TP;
		case TILE_ORB_ATK:
			return BOOK_GEM_ATK;
		case TILE_ORB_DEF:
			return BOOK_GEM_DEF;
		default:
			return BOOK_NONE;
	}
}

// ---- BookItemId <-> ItemId --------------------------------------------------
// 「背包就是未摆放区」：只有一套数组（m_bag），书页只是它上面的一层摆放。
// 两个 id 空间因此必须能互相翻译，否则 get_bag_info() 与 get_book_info()
// 会各说各话，而玩家看到的应该是同一批东西。
inline int book_to_item_id(int book_id) {
	switch (book_id) {
		case BOOK_POTION_RED:
			return ITEM_POTION_RED;
		case BOOK_POTION_BLUE:
			return ITEM_POTION_BLUE;
		case BOOK_ELIXIR:
			return ITEM_ELIXIR;
		case BOOK_GEM_ATK:
			return ITEM_GEM_ATK;
		case BOOK_GEM_DEF:
			return ITEM_GEM_DEF;
		case BOOK_SWORD:
			return ITEM_SWORD;
		case BOOK_SHIELD:
			return ITEM_SHIELD;
		case BOOK_DAGGER:
			return ITEM_DAGGER;
		case BOOK_SPEAR:
			return ITEM_SPEAR;
		case BOOK_BOMB:
			return ITEM_BOMB;
		case BOOK_TIDE_HEART:
			return ITEM_REVIVE;
		case BOOK_SCROLL_TP:
			return ITEM_SCROLL_TP;
		case BOOK_SWORD_FROST:
			return ITEM_SWORD_FROST;
		case BOOK_SWORD_ABYSS:
			return ITEM_SWORD_ABYSS;
		case BOOK_STAFF_ARCANE:
			return ITEM_STAFF_ARCANE;
		case BOOK_STAFF_STORM:
			return ITEM_STAFF_STORM;
		case BOOK_STAFF_VORTEX:
			return ITEM_STAFF_VORTEX;
		case BOOK_ROD_CORAL:
			return ITEM_ROD_CORAL;
		case BOOK_ROD_DRAGON:
			return ITEM_ROD_DRAGON;
		case BOOK_ROD_WHALE:
			return ITEM_ROD_WHALE;
		case BOOK_DAGGER_BOOMERANG:
			return ITEM_DAGGER_BOOMERANG;
		case BOOK_DAGGER_KUNAI:
			return ITEM_DAGGER_KUNAI;
		case BOOK_CANNON_HAND:
			return ITEM_CANNON_HAND;
		case BOOK_CANNON_MORTAR:
			return ITEM_CANNON_MORTAR;
		case BOOK_CANNON_FLAK:
			return ITEM_CANNON_FLAK;
		case BOOK_GUN_FLINT:
			return ITEM_GUN_FLINT;
		case BOOK_GUN_BUBBLE:
			return ITEM_GUN_BUBBLE;
		default:
			return ITEM_NONE;
	}
}

inline int item_to_book_id(int item_id) {
	switch (item_id) {
		case ITEM_POTION_RED:
			return BOOK_POTION_RED;
		case ITEM_POTION_BLUE:
			return BOOK_POTION_BLUE;
		case ITEM_ELIXIR:
			return BOOK_ELIXIR;
		case ITEM_GEM_ATK:
			return BOOK_GEM_ATK;
		case ITEM_GEM_DEF:
			return BOOK_GEM_DEF;
		case ITEM_SWORD:
			return BOOK_SWORD;
		case ITEM_SHIELD:
			return BOOK_SHIELD;
		case ITEM_DAGGER:
			return BOOK_DAGGER;
		case ITEM_SPEAR:
			return BOOK_SPEAR;
		case ITEM_BOMB:
			return BOOK_BOMB;
		case ITEM_REVIVE:
			return BOOK_TIDE_HEART;
		case ITEM_SCROLL_TP:
			return BOOK_SCROLL_TP;
		case ITEM_SWORD_FROST:
			return BOOK_SWORD_FROST;
		case ITEM_SWORD_ABYSS:
			return BOOK_SWORD_ABYSS;
		case ITEM_STAFF_ARCANE:
			return BOOK_STAFF_ARCANE;
		case ITEM_STAFF_STORM:
			return BOOK_STAFF_STORM;
		case ITEM_STAFF_VORTEX:
			return BOOK_STAFF_VORTEX;
		case ITEM_ROD_CORAL:
			return BOOK_ROD_CORAL;
		case ITEM_ROD_DRAGON:
			return BOOK_ROD_DRAGON;
		case ITEM_ROD_WHALE:
			return BOOK_ROD_WHALE;
		case ITEM_DAGGER_BOOMERANG:
			return BOOK_DAGGER_BOOMERANG;
		case ITEM_DAGGER_KUNAI:
			return BOOK_DAGGER_KUNAI;
		case ITEM_CANNON_HAND:
			return BOOK_CANNON_HAND;
		case ITEM_CANNON_MORTAR:
			return BOOK_CANNON_MORTAR;
		case ITEM_CANNON_FLAK:
			return BOOK_CANNON_FLAK;
		case ITEM_GUN_FLINT:
			return BOOK_GUN_FLINT;
		case ITEM_GUN_BUBBLE:
			return BOOK_GUN_BUBBLE;
		default:
			return BOOK_NONE;
	}
}

// 可带品级的书页物件（第六十二轮）。
// 以前只有武器带品级，现在「能升阶的装备」与「能重复合成的药水」都带。
// ⚠ 必须用它、而不是 book_is_weapon —— 后者只认三种武器，
//   珊瑚重盾与药水会当场被判成「没有品级」，两边的品级口径就分叉了。
inline bool book_gradeable(int book_id) {
	return book_upgradable(book_id) || item_mergeable(book_to_item_id(book_id));
}

// 可带品级的道具（背包侧）。
// 判据只能写在这一层（同时看得见 ItemId 与 BookItemId），不能散发到
// bag_add()/load_game()/UI 各处 —— 否则产品一改口径就会各层各说各话。
inline bool item_gradeable(int item_id) {
	return book_gradeable(item_to_book_id(item_id));
}

} // namespace mt

#endif // MAGICTOWER_BOOK_DATA_H

// ============================================================================
//  MagicTower —— 逻辑层唯一权威（C++ GDExtension）
//
//  全部游戏规则都在这里：地图、移动、战斗、道具、门、商店、上下楼、存读档。
//  表现层（GDScript）只负责"问结果 + 演出来"，不得复制任何规则判定。
//  接口严格遵循 docs/API_CONTRACT.md §3~§10。
// ============================================================================
#ifndef MAGICTOWER_MAGIC_GAME_H
#define MAGICTOWER_MAGIC_GAME_H

#include "bag_data.h"
#include "book_data.h"
#include "game_data.h"
#include "level_data.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/vector2i.hpp>

#include <vector>

namespace godot {

class MagicGame : public RefCounted {
	GDCLASS(MagicGame, RefCounted)

protected:
	static void _bind_methods();

public:
	MagicGame();
	~MagicGame();

	// ---- 生命周期 -------------------------------------------------------
	void reset();
	void reset_to_floor(int floor);

	// ---- 静态信息 -------------------------------------------------------
	int get_map_width() const;
	int get_map_height() const;
	int get_tile_size() const;
	int get_max_floor() const;

	// ---- 章节 / 关卡（第六十六轮：6 章 58 关）---------------------------
	// 表现层**只许**用这两个接口换算「章-关」，不要自己写区间表：
	// 章节边界只在 game_data.h 的 chapter_table() 里，改章节结构时不会漏改 UI。
	int get_chapter() const;             // 1..6
	int get_index_in_chapter() const;    // 章内序号（1 基）
	String get_level_label() const;      // "3-7"
	// 任意一层的「章-关」标签 —— 换层横幅要显示**目标层**，那时还没切过去。
	String get_level_label_of(int level) const;
	String get_chapter_name() const;     // 当前章名，如「珊瑚回廊」
	String get_chapter_name_of(int level) const;
	// 本关 BOSS 状态：{chapter, index, label, has_boss, cleared,
	//                  bosses:[{id, name, kind, alive}]}
	// 表现层用它决定「楼梯/出口上锁」的提示与 HUD 上的 BOSS 标记。
	Dictionary get_level_info() const;
	/// 当前楼层机关状态（供表现层显示提示 / 自动化重新寻路）：
	/// {chapter, coral_a, coral_b, tide_high, tide_mode:""|"low"|"high",
	///  bone_iron, bone_fury, bone_revive, active_bones:[...]}
	Dictionary get_mechanism_info() const;

	// ---- 状态查询 -------------------------------------------------------
	int get_floor() const;
	Vector2i get_player_pos() const;
	Vector2i get_player_facing() const;
	Dictionary get_stats() const;
	Dictionary get_tile_info(int x, int y) const;
	Dictionary get_monster_info(int x, int y) const;
	Dictionary get_shop_info() const;
	Array get_log() const;
	bool is_game_over() const;
	bool is_victory() const;

	// ---- 动作（统一返回 ActionResult，见契约 §8）------------------------
	Dictionary try_move(int dx, int dy);
	Dictionary interact();
	Dictionary buy_shop_item(int index);
	/// 花金币刷新商店上架（重新抽 SHOP_OFFER_COUNT 个）。
	Dictionary refresh_shop();
	/// 兼容旧接口：等价于 use_item(index)。
	Dictionary use_selected_item(int index);

	// ---- 背包（契约 docs/BAG_SPEC.md）------------------------------------
	// 背包全貌：{cap, count, items:[{index,id,count,name,sprite,desc,
	//            usable,usable_reason}]}。表现层只读这些字段判定，
	//            不得自己复制可用性规则。
	Dictionary get_bag_info() const;
	// 使用第 index 格道具，成功返回 bag_used，失败返回 bag_fail。
	Dictionary use_item(int index);
	// 丢弃第 index 格道具一件，成功返回 bag_dropped。
	Dictionary drop_item(int index);
	// 一次性用光所有"当前可用"的道具，不可用的原样留着。
	// 返回 {ok, used, kept, log, stats}。
	Dictionary use_all_items();

	// ---- 书页（契约 docs/BOOK_SPEC.md）----------------------------------
	// 书页全貌：{w, h, atk_bonus, def_bonus, free_cells,
	//            placements:[{index,id,x,y,w,h,name,sprite,desc,
	//                         cooldown,cooldown_left,durability,durability_left,
	//                         grade,grade_name,grade_color}],
	//            stash:[{id,name,sprite,desc,w,h,count,can_place,
	//                    grade,grade_name,grade_color}]}
	// 表现层只读这些字段，不得自己复制占格/冷却规则。
	//
	// ★ 第六十一轮：`atk_bonus` / `cooldown` 报的是**按品级算好之后**的值 ——
	//   也就是玩家摆上去实际会生效的那个数。原始表值（book_table 里那个）
	//   只用来算，不往外报；UI 不该再乘一次百分比。
	Dictionary get_book_info() const;
	// 把未摆放区里的一件物件摆到 (x, y)（左上角）。成功 book_placed，
	// 越界/重叠/未拥有返回 book_fail + reason。
	Dictionary place_book_item(int item_id, int x, int y);
	Dictionary place_book_item_rot(int item_id, int x, int y, int rot);
	// 书页上第 index 件物件挪到 (x, y)。成功 book_moved。
	Dictionary move_book_item(int index, int x, int y);
	Dictionary move_book_item_rot(int index, int x, int y, int rot);
	// 书页上第 index 件物件拿回未摆放区。成功 book_removed。
	Dictionary remove_book_item(int index);
	// 非战斗工具（回城卷轴）的主动使用。战斗道具走自动开火，不从这里用。
	Dictionary use_book_tool(int index);

	// ---- 书页本身（第六十轮，用户 m02503 需求 4）---------------------------
	// 书页是像俄罗斯方块一样有形状的道具：先铺在 6×5 区域上，
	// **只有被书页覆盖的格子才允许摆放道具**。
	//
	// 把一张新书页摆到 (x, y)（包围盒左上角）。成功 book_page_placed，
	// 超出区域 / 与已有书页重叠返回 book_fail + reason。
	Dictionary place_book_page(int shape, int rot, int x, int y);
	// 把第 index 张书页挪到 (x, y)。成功 book_page_moved。
	Dictionary move_book_page(int index, int x, int y);
	// 把第 index 张书页顺时针转 90°。转完装不下/撞到别的页返回 book_fail。
	Dictionary rotate_book_page(int index);
	// 把第 index 张书页从区域上拿掉。**上面已经摆了道具时拒绝**（会连带
	// 让那些道具悬空），要先把道具挪走。
	Dictionary remove_book_page(int index);

	// ---- 武器品级与升阶（第六十一轮，用户 m04097 需求 2）-------------------
	// 品级：白 → 绿 → 蓝 → 紫 → 金 → 红（mt::BookGrade）。
	// **品级是「这一件」的属性，不是物件类型的属性** —— 同一把深海大剑，
	// 白的一把和红的一把可以同时存在、可以同时摆上书页、各算各的数值。
	//
	// 升阶：消耗一件「专属升阶材料」（背包里的 ITEM_UP_*），把**目标武器**
	// 推进到材料对应的那一级。武器本身不消耗。红级封顶。
	//
	// ★ 两种调用形态合并成一个接口：
	//   * book_index >= 0 → 升书页上第 book_index 件（book 数组下标）
	//   * book_index <  0 → 升背包里第 bag_index 格
	//   这两处都可能成为「那件武器」，而玩家心里只有一个动作叫「升级这把剑」；
	//   分成两个接口会让表现层必须先判断东西在哪，多一处会写错的分支。
	//
	// material_index 是**材料所在的背包格下标**。返回值同其它动作：
	// 成功 book_upgraded + {ok, index, book_index, grade, grade_name, book/bag}；
	// 失败 book_fail + reason（材料不对 / 没有这件武器 / 已经是红级 / 这件不是武器）。
	Dictionary upgrade_book_item(int material_index, int book_index, int bag_index);

	// ---- 重复合成（第六十二轮，用户 m05xxx 需求）---------------------------
	// 规则：**两件同款、同品级的药水 → 一件高一级的药水**（白+白=绿，
	// 绿+绿=蓝 … 金+金=红，红级封顶）。只有红药水/蓝药水（mt::item_mergeable）
	// 参与合成；灵药/炸弹不参与 —— 它们的价值不在「数量换品级」。
	//
	// ★ 参数语义（三个下标各有归属，别记反）：
	//   * bag_index_a 永远是**背包**里那件 —— 玩家拖起来的、会被消耗的那件；
	//   * 目标 b 的位置由两个参数共同表达：
	//       book_index_b >= 0 → 目标是书页上第 book_index_b 件（此时 bag_index_c 被忽略）
	//       book_index_b <  0 → 目标是背包里第 bag_index_c 格
	//
	//   为什么目标是「两参数」而不是一个 (index, 有没有在书页)：
	//   书页与背包是两套下标空间，用一个下标 + 一个布尔就必然出现「布尔和下标
	//   对不上」的调用（第六十一轮 upgrade_book_item 就是靠 book_index<0 兜住的，
	//   沿用同一套约定，表现层两处拖拽可以走同一个接口而不必先判断东西在哪）。
	//
	// 成功返回 book_merged + {ok, item_id, grade, grade_name, grade_color,
	//   book_index（-1 = 目标在背包）, bag_index（-1 = 目标在书页）, book, bag}；
	// 失败 book_fail + reason（六种，前四种是玩家真会撞到的）：
	//   「只有红药水/蓝药水可以合成」/「目标位置没有东西」/
	//   「不能拿自己和自己合成」/「不是同一种药水，不能合成」/
	//   「品级不同，不能合成」/「已经是最高品级」。
	//   （背包满这种边角情况另给「背包已满」，与 bag_add 的失败口径一致。）
	Dictionary merge_book_item(int bag_index_a, int book_index_b, int bag_index_c);

	// ---- 查看「怎么升阶 / 怎么合成」（第六十三轮，用户 m06766 需求 2）--------
	// 玩家右键一件道具时，面板要告诉它「需要什么、还差几件」。
	//
	// ★ 为什么这段文字由 C++ 拼，而不是表现层自己读字段拼：
	//   规则本身就是 C++ 的（哪种东西能升阶、升一级要哪件材料、合成要几件），
	//   界面一旦自己复述，规则一改就会出现「界面说要淬潮石、拖过去却提示
	//   材料与下一品级不匹配」这种自相矛盾的界面 —— 第六十二轮那次
	//   `is_weapon` 与 `can_upgrade` 写错层，就是这个毛病的第一次发作。
	//
	// 参数与 upgrade_book_item 同一套约定：
	//   book_index >= 0 → 看的是书页上第 book_index 件（bag_index 被忽略）
	//   book_index <  0 → 看的是背包第 bag_index 格
	//
	// 返回：{ok, reason,
	//        kind: "upgrade" | "merge" | "material" | "none",
	//        name, grade, grade_name, grade_color,
	//        capped,                       // 已是最高品级
	//        next_grade, next_grade_name,  // 下一品级（capped 时等于当前）
	//        need_item_id, need_item_name, // 需要的材料 / 需要的同款药水
	//        need_count, have_count, missing, ready,
	//        title,                        // 一行标题，界面直接显示
	//        lines}                        // 2~4 行正文，界面原样逐行显示
	// 表现层**只许显示 title 与 lines**，不许再从别的字段二次推断规则。
	Dictionary get_craft_info(int book_index, int bag_index);

	// ---- 多途径合成 / 淬炼 / 提纯（同名融合 / 宝石淬炼 / 灵药调和 / 材料提纯 / 晶心凝聚）----
	// recipe_id: "dup_fuse" | "catalyst_forge" | "brew_elixir" | "refine_mat" | "gem_heart"
	Dictionary craft_alt_recipe(String recipe_id, int book_index, int bag_index);

	// ---- 游戏图鉴（第六十五轮，用户 m08021 需求 2「游戏图鉴」）-------------
	// ★ 为什么整张表由 C++ 吐：
	//   图鉴上的每个数字（怪物 hp/atk/def、道具效果、书页格数）都是**规则数据**，
	//   它们只存在于 C++ 的表里。表现层若自己维护一份「图鉴表」，它一定会在
	//   某次调数值之后和真表分叉 —— 那正是玩家最快发现「图鉴是骗人的」的路径。
	//   这里只做一次 `monster_table()` / `item_table()` / `book_table()` /
	//   `shop_pool()` 的转封装，界面拿到什么就显示什么，一个字都不许改写。
	//
	// 返回：{
	//   monsters: [{id, name, sprite, hp, atk, def, gold, exp, is_boss}],
	//   items:    [{id, name, sprite, desc, usable_in_combat,
	//               usable_out_of_combat, passive, is_material}],
	//   books:    [{id, name, sprite, desc, w, h, is_weapon, can_upgrade}],
	//   grades:   [{grade, name, color, atk_pct, cd_delta,
	//               pierce, lifesteal_pct}],
	//   keys:     [{id, name, desc}],
	// }
	// 这是纯只读快照，与当前存档状态无关（图鉴不应该随进层变化）。
	Dictionary get_codex_info() const;

	// ---- 朝向 -----------------------------------------------------------
	// 只改朝向，**不移动玩家、不触发任何格子效果**。
	//
	// 为什么需要它：`begin_combat()` 取目标的顺序是「先看面前，再四向扫描」。
	// 表现层用鼠标左键点怪物时只转了画面上的朝向，C++ 的 m_fx/m_fy 还停在
	// 上一次键盘移动留下的值 —— 于是「面前」有另一只怪时就会打错目标
	// （第五十五轮把两只哨兵摆到相邻格，这个 bug 才第一次稳定复现：
	//  点 (8,1) 的怪、结果打了 (9,2) 那只，玩家最后走进 (9,2)）。
	// 参数必须是四向单步之一，其他返回 {ok:false}。
	Dictionary face_to(int dx, int dy);

	// ---- 逐回合战斗（表现层"一刀一刀砍"用）-----------------------------
	// 开始与面前怪物的战斗：只建状态，不结算。
	Dictionary begin_combat();
	// 出一刀：按标准公式结算"我方一击 + 敌方反击一击"。
	// 不移动玩家；怪物死亡后由 end_combat 收尾。
	Dictionary combat_strike();
	// 结束战斗：怪物已死则清格并让玩家走进去，返回 type=combat 的汇总结果。
	Dictionary end_combat();
	// ---- 第一百七十二改：实时战斗驱动 ----
	// 表现层每帧调用，推进 delta 秒。双方各自按 1/speed 的节奏出手。
	// 返回这一帧内发生的所有出手事件（可能 0 条，也可能多条）。
	//   事件形如 { kind: "player_hit"|"player_miss"|"enemy_hit"|"enemy_miss"
	//              | "kill" | "player_died", dmg, ... }
	Array combat_tick(double delta);
	// 当前命中率（0..1），给 UI 展示；target_is_player=true 时算敌人打玩家。
	double hit_chance(bool attacker_is_player) const;
	/// 命中率纯函数：hit = acc/(acc+eva)，夹到 [5%, 95%]。不依赖战斗状态。
	static double hit_chance_static(int acc, int eva);
	// 战斗统计（出手次数 / miss 次数 / 已用时），给 UI 与探针。
	Dictionary combat_stats() const;
	// 是否正在逐回合战斗中。
	bool is_in_combat() const;
	// 当前战斗对象状态（非战斗中返回空字典）。
	Dictionary get_combat_state() const;

	// ---- 怪物 AI（游走 + 主动攻击）--------------------------------------
	// 开启/关闭怪物 AI。默认开启；测试与"只看地图"时可关掉。
	void set_monster_ai_enabled(bool enabled);
	bool is_monster_ai_enabled() const;
	// 推进一个"怪物回合"：所有怪物各行动一次。
	// 返回 {"events": [...], "game_over": bool}，
	// 每个 event 描述一只怪物做了什么（走 / 打），表现层据此演出。
	Dictionary monster_turn();

	// ---- 2.0 即时动作战斗桥接（Phase 1：自由移动 + 自动索敌）--------------
	// 所有属性变更、受伤/死亡/复活、击杀掉落、地块拾取与切层仍由 C++ 作为唯一真源。
	Dictionary rt_take_damage(int raw_dmg, const String &source_name);
	Dictionary rt_heal(int amount, int max_hp_bonus = 0);
	Dictionary rt_kill_monster(int monster_id, int cell_x, int cell_y);
	Dictionary rt_interact_cell(int cell_x, int cell_y);
	Dictionary rt_get_monster_def(int monster_id) const;
	Dictionary rt_grant_item(int item_id, int grade = 1);
	/// 紫色潮汐祭坛：mode 0=永久牺牲20%生命上限换Cost+2；mode 1=支付180金币换炽血珊瑚。
	Dictionary rt_altar_bargain(int mode = 0);
	// ---- 2.0 Phase3：命运门进度（随存档持久化）-------------------------
	Dictionary get_fate_progress() const;
	Dictionary fate_mark_used(int floor_no, int door_id);
	Dictionary fate_add_progress(int clue_delta, int contract_delta, int clue_chapter = 0);
	/// 2.0 Phase5：按线索数/深渊契约决定四结局之一（id/title/subtitle/...）。
	Dictionary get_ending_info() const;
	/// 2.0 Phase5：六章主线剧情文本（chapter 1..6）。
	Dictionary get_chapter_story(int chapter) const;
	/// 2.0 Phase5：线索图鉴/记忆残片档案（六段，含解锁状态与圣印/契约进度）。
	Dictionary get_memory_fragments() const;

	// ---- 存读档 ---------------------------------------------------------
	bool save_game(const String &path);
	bool load_game(const String &path);
	bool has_save(const String &path) const;

	// ---- 兼容脚手架冒烟测试 ---------------------------------------------
	String get_version() const;

private:
	// ------- 内部状态 -----------------------------------------------------
	int m_floor = 1;
	int m_px = 1;
	int m_py = 9;
	int m_fx = 0; // 朝向：x
	int m_fy = 1; // 朝向：y（默认朝下）

	int m_hp = mt::INIT_HP;
	int m_max_hp = mt::INIT_MAX_HP;
	int m_atk = mt::INIT_ATK;
	int m_def = mt::INIT_DEF;
	// ---- 第一百七十二改：实时战斗三属性（独立成长线，不跟等级走）----
	//   这三项只能通过特定道具提升，升级不会自动涨 ——
	//   用户要求「做成独立成长线」。
	//   speed_x10 用 ×10 整数存，避免浮点误差（10 = 每秒 1.0 刀）。
	int m_speed_x10 = mt::INIT_SPEED_X10;
	int m_accuracy = mt::INIT_ACCURACY;
	int m_evasion = mt::INIT_EVASION;
	// ★ 第六十一轮：宝石按比例给加成之后，「基准」必须**不含宝石自己**，
	//   否则就是复利：每颗宝石都按「已含前面所有宝石」的属性算 8%，
	//   20 颗下来就是 1.08^20 ≈ 4.7 倍。实测过这个复利 —— F10 攻击
	//   从 528 涨到 956、防御从 338 涨到 526（怪物 atk 只有 526），
	//   于是「怪物打不动你」，难度判据当场从 OK 变成 TOO_EASY、
	//   F10 出现 2 场零伤害。
	//   记下「宝石一共贡献了多少」，基准 = 当前属性 - 宝石贡献，
	//   宝石就不再互相放大，只随升级/大剑/商店这些**真正的成长**线性提高。
	int m_gem_atk_gain = 0;
	int m_gem_def_gain = 0;
	// ★ 第六十一轮：蓝药水 +6% 上限也是同一个复利问题 —— 全塔 8 瓶蓝药水，
	//   按「含前几瓶」的上限算就是 1.06^8 ≈ 1.59 倍。实测把 F10 的 max_hp
	//   从 3700 抬到 4239，而 max_hp 是威胁度的分母（掉血 / 当时 max_hp），
	//   分母凭空变大 ⇒ 每层的百分比普降，难度判据从 OK 变成 TOO_EASY。
	//   同样记下「药水一共贡献了多少」，基准 = 当前上限 - 药水贡献，
	//   药水只随升级/商店这些真正的成长放大，不自我复利。
	int m_potion_maxhp_gain = 0;
	int m_gold = mt::INIT_GOLD;
	int m_exp = mt::INIT_EXP;
	int m_level = mt::INIT_LEVEL;
	int m_cost_bonus = 0; // 海魂扩容珠等道具提供的永久武器 Cost 上限加成
	int m_fate_clues = 0; // 黄色线索门累计记忆残片
	int m_abyss_contract = 0; // 黑色未知门累计深渊契约层数
	bool m_purify_sigil = false; // 净化圣印：五枚记忆残片集齐时获得，真结局必备
	uint8_t m_clue_mask = 0; // 实际从哪几章黄色线索门取得残片（bit0..5）
	uint8_t m_fate_used[mt::MAX_FLOOR] = {}; // 每层 bit0..4 = 五扇命运门已使用
	int m_key_yellow = mt::INIT_KEY_YELLOW;
	int m_key_blue = mt::INIT_KEY_BLUE;
	int m_key_red = mt::INIT_KEY_RED;

	bool m_victory = false;
	bool m_shop_open = false;

	// ------- 商店货架 -----------------------------------------------------
	// m_shop_offers[i] = 商品池下标，-1 表示该格空着。
	// 「随机上架」的随机性由 m_shop_rng 决定（自实现的 xorshift，不用 <random>
	// 是为了让存档可复现、且不受平台 stdlib 差异影响）。
	int m_shop_offers[mt::SHOP_OFFER_COUNT] = {};
	uint32_t m_shop_rng = 0x9E3779B9u;
	/// 战斗专用 RNG（与商店分开，避免开箱子影响战斗命中序列）。
	uint32_t m_combat_rng = 0x2545F491u;
	/// 战斗命中的随机数（xorshift，同存档可复现）。
	uint32_t combat_rand();

	/// 重新抽取货架（不检查金币，调用方负责）。
	void roll_shop_offers();

	// ------- 升阶材料掉落（第六十一轮，用户 m04097 需求 2）------------------
	// ★ 用户说材料来源是「地图上的宝箱、商店」，而这个项目里**没有宝箱**
	//   （全书签 `宝箱` / `chest` 零命中）。地图上能开的东西就是怪物、金币格、
	//   道具格。所以掉落的挂点选了「击杀怪物」，理由：升阶材料是「越打越强」
	//   的推进物，挂在战斗上比挂在宝箱上更贴合它要奖励的行为。
	//
	// ★ 用**击杀计数**而不是概率：每第 kKillPerDrop 次击杀掉一颗，按层数
	//   决定掉哪一级。这样同一个存档打到第几只怪掉什么完全可复现，
	//   探针能直接断言，而不必「多打几百只看看有没有掉」。
	int m_kills = 0;
	/// 每击杀这么多只怪，掉一颗升阶材料。
	static constexpr int kKillPerDrop = 3;
	/// 本层该掉哪一级材料（返回 ITEM_*）。层数越深材料越高级。
	static int material_for_floor(int floor);
	/// 掉一颗材料进背包，返回 {item_id,count}；背包满时返回空字典。
	Dictionary roll_material_drop();

	// ------- 背包状态（契约 docs/BAG_SPEC.md §1）---------------------------
	// 紧凑数组语义：前 m_bag_used 格有效，删格时后面的整体前移。
	// 用定长数组而不是 std::vector：与本类其余状态风格一致，
	// 也避免存档/读档时的分配抖动。
	mt::BagSlot m_bag[mt::BAG_CAP];
	int m_bag_used = 0;
	// 潮汐之心是否已「备好」：只要背包里有一颗就为 true。
	// 它是被动道具，不进 usable 列表，靠这个标志在致死时自动消耗。
	bool m_revive_armed = false;
	// 复活后的无敌回合数：>0 时怪物攻击与战斗结算都打不动玩家。
	int m_invincible_turns = 0;

	// ------- 书页状态（契约 docs/BOOK_SPEC.md §2）-------------------------
	// 书页上已摆放的物件。定长数组 + m_book_used 计数，删除时后面的前移
	// （与背包同一套紧凑数组语义，理由也一样：避免存档/读档时的分配抖动）。
	mt::BookPlacement m_book[mt::BOOK_CELLS];
	int m_book_used = 0;

	// ------- 书页本身的状态（第六十轮）-------------------------------------
	// 已铺在 6×5 区域上的书页。同样是紧凑数组 + 前移式删除。
	// 容量取 BOOK_CELLS 是上限的宽松估计：最小的书页占 2 格，
	// 所以最多 30/2 = 15 张；取 30 不会越界，也不会浪费多少内存。
	mt::BookPage m_pages[mt::BOOK_CELLS];
	int m_page_used = 0;
	// ★ 没有单独的「未摆放区」数组：未摆放区**就是背包**（m_bag）。
	// 书页只是背包内容的一种摆放方式。理由：
	//   · 玩家眼里只有一批东西，「背包 12 格 + 未摆放区 24 格」是两套账，
	//     捡到东西到底去哪边、拿下来又去哪边，能问出无数个 bug；
	//   · 存档只需要一份物件清单，读档时 placements 里没有的自动留在背包；
	//   · 旧存档（只有 bag 键）读进来天然是「空书页 + 满背包」，向后兼容免费拿到。

	// ------- 逐回合战斗状态 -----------------------------------------------
	bool m_in_combat = false;
	int m_cb_monster_id = -1; // 正在打的怪物 id
	int m_cb_x = 0;
	int m_cb_y = 0;
	int m_cb_hp = 0;          // 怪物剩余 HP
	int m_cb_rounds = 0;      // 已经砍了几刀
	int m_cb_dealt = 0;       // 我方累计造成的伤害
	int m_cb_taken = 0;       // 我方累计损失
	bool m_cb_dead = false;   // 怪物已被砍死
	// ---- 第一百七十二改：实时战斗状态 ----
	//   旧的 combat_strike() 是“点一下打一回合”；实时战斗改成
	//   由表现层每帧调用 combat_tick(delta)，双方各自按
	//   interval = 1 / speed 的节奏出手。见 REALTIME_COMBAT_DESIGN.md。
	double m_rt_player_cd = 0.0; // 玩家距下次出手的剩余秒数
	double m_rt_enemy_cd = 0.0;  // 敌人距下次出手的剩余秒数
	double m_rt_elapsed = 0.0;   // 战斗已进行秒数
	/// 开战时锁定的骨碑支援位掩码：1=铁骨 2=狂潮 4=复苏。
	uint8_t m_cb_buff_mask = 0;
	int m_rt_player_swings = 0;  // 玩家出手次数（含 miss）
	int m_rt_enemy_swings = 0;   // 敌人出手次数（含 miss）
	int m_rt_misses = 0;         // 玩家 miss 次数（给 UI 展示命中率）

	// ------- 怪物 AI ------------------------------------------------------
	bool m_ai_enabled = true;
	// 怪物按"每个怪物一位的随机相位"决定是否游走，保证确定性可复现。
	uint32_t m_ai_tick = 0;

	// 可变的楼层格子副本（开门/拾取会就地改动，reset 时从静态表恢复）
	mt::Cell m_grid[mt::MAX_FLOOR][mt::MAP_H][mt::MAP_W];
	// 每层动态机关状态：bit0 赤珊瑚开、bit1 蓝珊瑚开、bit2 涨潮。
	// 与 m_grid 一样是「整局状态」，随存档落盘；reset 时全部清零。
	uint8_t m_floor_flags[mt::MAX_FLOOR] = {};

	std::vector<String> m_log;
	Array m_action_logs;

	// ------- 内部工具 -----------------------------------------------------
	void restore_all_floors();
	// 把玩家放到某层的落点。from_below=true 表示是从下层上来的（落在下楼格），
	// false 表示是从上层下来的（落在上楼格）。
	void place_on_floor_entry(int floor, bool from_below = true);
	void push_log(const String &text);
	void clear_action_logs();

	Dictionary make_result(const char *type, bool ok) const;
	/// 当前层某怪受到哪些骨碑支援（位掩码，按到碑的曼哈顿距离 <=3）。
	uint8_t monster_buff_mask(int x, int y) const;
	/// 骨碑支援到有效属性：防御倍率 / 攻击速度倍率 / 复苏每秒回血比例。
	int buffed_monster_def(int monster_id, uint8_t mask) const;
	double buffed_monster_speed(int monster_id, uint8_t mask) const;
	Dictionary stats_dict() const;
	Dictionary shop_dict() const;
	/// 打碎一块暗墙（裂缝墙），把它变成空地。
	/// 暗墙现在必须**主动攻击**才碎，不再靠走路撞；见 begin_combat()。
	void destroy_fake_wall(int x, int y);
	/// 货架上第 index 个商品对应的池定义；空位返回 nullptr。
	const mt::ShopItemDef *offer_item(int index) const;
	void apply_shop_effect(const mt::ShopItemDef &item);
	Dictionary monster_dict(int x, int y) const;

	mt::Cell &cell_at(int x, int y);
	const mt::Cell &cell_at(int x, int y) const;
	bool in_bounds(int x, int y) const;
	bool is_walkable(const mt::Cell &cell) const;

	// ---- BOSS 门禁（第六十六轮）-----------------------------------------
	// 规则：**本关的 BOSS 全灭**才能上楼 / 出出口。
	//   · 普通关没有 BOSS ⇒ 永远放行（行为与旧版一致）；
	//   · 4-15 是双 BOSS ⇒ 两只都死了才算清；
	//   · 6-6 的出口由最终 BOSS 把守。
	//
	// ★ 为什么用「扫格子」而不是记一个 m_boss_dead 标志：
	//   旧版只有一个 BOSS、一个标志位。58 关里 BOSS 有 24 个、还有同关双体，
	//   标志位要么变成数组、要么在存读档时和格子状态对不上账（读档后标志说
	//   「BOSS 死了」而格子上怪还在，就是一个玩家能撞见的死锁）。
	//   格子本身就是存档的一部分（grid_overrides），扫格子天然自洽。
	int level_bosses_alive(int level) const;
	bool level_bosses_cleared(int level) const;
	// 本关还活着的第一只 BOSS 的名字（没有活的就返回泛称），只用于日志文案。
	String level_boss_name(int level) const;

	// 战斗结算：可战胜返回 true 并写出损血/金币/经验
	bool resolve_combat(int monster_id, int &out_loss, int &out_gold, int &out_exp) const;
	// 存档路径解析：user:// 不可写时自动回退到 res://save.json
	String resolve_save_path(const String &path) const;
	// 经验结算，返回本次升了几级
	int apply_exp(int amount);
	// 拾取当前格的消耗品（不移动），返回精灵名并写出数量
	String apply_pickup(int x, int y, int &out_amount);
	// 处理"走上去"的非怪物格子，返回 ActionResult
	Dictionary step_onto(int tx, int ty);
	// 战斗结算并移动
	Dictionary fight_at(int tx, int ty);
	// 切层
	Dictionary change_floor(bool up);

	// ------- 背包内部工具 -------------------------------------------------
	Dictionary bag_dict() const;
	// 找可堆叠的格子：同 id、同品级且未达 BAG_STACK_MAX。没有返回 -1。
	// ★ grade 必须参与比较：白剑和红剑是「两件不同的东西」，
	//   堆到一起会让其中一把的品级凭空消失。
	int bag_find_stackable(int item_id, int grade) const;
	// 找第一个空格。满了返回 -1。
	int bag_find_empty() const;
	// 进包 count 件。先尝试堆叠、再找空格；放不下返回 false（不产生任何改动）。
	// out_slot 可选，成功时写出所在槽位下标。
	// grade 只对可升级道具（武器/防具/红蓝药水）有意义，其余道具会被归一化为 0。
	bool bag_add(int item_id, int count = 1, int *out_slot = nullptr, int grade = 0);
	// 删除整格并把后面的槽前移。
	void bag_remove_at(int index);
	// 该格当前能否使用；不能用时 out_reason 写中文原因（表现层直接显示）。
	bool item_usable(int index, String &out_reason) const;
	// 结算道具效果（不负责扣格）。返回是否成功，失败时 out_reason 写原因。
	// ★ 第六十二轮加 grade：药水的回复量/上限成长随品级放大（mt::grade_atk_pct）。
	//   非药水传入的 grade 被忽略（那些道具没有品级概念）。
	bool apply_item_effect(int item_id, int grade, String &out_reason);
	// 刷新被动标志 m_revive_armed（背包内容变化后调用）。
	void refresh_passive_flags();
	// 致死检查：若备有潮汐之心则消耗一颗、回满血、给 1 回合无敌，返回 true。
	bool try_revive();
	// 找一个可以扔炸弹的目标（面前优先，其次四向相邻），没有返回 false。
	bool find_bomb_target(int &out_x, int &out_y) const;
	// 底层战斗结算：按给定怪物剩余 HP 计算。cur_hp <= 0 视为满血
	// （对齐 mt::Cell::monster_hp 的 0 语义）。
	// 注意：金币/经验始终按 monster_table() 的整份给，不随残血打折，
	// 否则玩家会用炸弹把怪物削残再补刀刷资源。
	bool resolve_combat_hp(int monster_id, int cur_hp, int &out_loss, int &out_gold, int &out_exp,
			uint8_t buff_mask = 0) const;
	// 货架上第 index 格对应的商品池下标；空位返回 -1。
	int offer_pool_index(int index) const;

	// ------- 书页内部工具 -------------------------------------------------
	// 书页全貌（get_book_info 的实现）。
	Dictionary book_dict() const;
	// 书页上已摆放物件在 (x,y) 处是否被某件物件覆盖；skip_index 用于"移动自己"时忽略自身。
	// 越界/重叠返回 true（即"不能放"）。
	bool book_cell_blocked(int x, int y, int w, int h, int skip_index) const;
	// 摆放合法性：(x,y,w,h) 在书页内且不与除 skip_index 外的任何物件重叠。
	bool book_can_place(int x, int y, int w, int h, int skip_index) const;
	// 删除书页上第 index 件并把后面的前移。
	void book_remove_at(int index);
	// ★ 第八十七改：宝箱按层数分档开奖。同一次存档读两次结果一致（用 m_shop_rng）。
	void roll_chest_reward(int floor_no, int &out_tile, int &out_count);

	// ------- 书页本身（第六十轮）------------------------------------------
	// 格 (x,y) 是否被某张书页覆盖。skip_index 用于"移动/旋转自己"时忽略自身。
	bool book_cell_on_page(int x, int y, int skip_index = -1) const;
	// 矩形 (x,y,w,h) 的**每一格**是否都被书页覆盖（用户选「可以跨页」）。
	// skip_index 语义同上：判某张页自己能不能挪到那儿时，要跳过它自己。
	bool book_rect_on_pages(int x, int y, int w, int h, int skip_index = -1) const;
	// 一张书页摆在 (x,y) 是否合法：整张形状都在区域内、且不撞别的页。
	bool book_page_ok(int shape, int rot, int x, int y, int skip_index) const;
	// 删除第 index 张书页并把后面的前移。
	void book_page_remove_at(int index);
	// 把开局的两张书页铺到区域中间（reset 里调用）。
	void book_seed_starting_pages();
	// 老存档兼容：没有 pages 键时铺一张「整块 6×5」的占位页，
	// 保证存档里已摆的道具不会因为「脚下没有书页」而被判非法。
	void book_fill_whole_area();
	// 书页提供的常驻攻击/防御加成。
	int book_atk_bonus() const;
	int book_def_bonus() const;
	// 2.0 书页武器流派锁定 & Cost 上限（初始 6 + 升级成长 + 扩容道具）。
	int weapon_cost_cap() const { return mt::INIT_WEAPON_COST_CAP + (m_level - 1) + m_cost_bonus; }
	int book_weapon_cost_used() const;
	int book_locked_weapon_class() const;
	bool book_weapon_allowed(int book_id, String &out_reason) const;
	// ★ 单件常驻件实际提供的攻/防。放在这里是为了让 book_dict()（界面看到的
	//   数字）与 book_atk_bonus()（真正生效的数字）共用同一段算法 ——
	//   两处各写一遍，改比例时一定会漏掉一处，然后界面与战斗对不上。
	//   带 of 的那一版同时服务「已摆放」（BookPlacement）与「未摆放」（背包格），
	//   后者没有 BookPlacement，只有 id + grade。
	int book_piece_atk(const mt::BookPlacement &p) const;
	int book_piece_def(const mt::BookPlacement &p) const;
	int book_piece_atk_of(int book_id, int grade) const;
	int book_piece_def_of(int book_id, int grade) const;
	// ★ 宝石按比例的**基准**：当前属性 - 宝石累计贡献。
	//   不能直接用 m_atk —— 那样每颗宝石都按「含前面所有宝石」的属性算，
	//   20 颗就是 1.08^20 ≈ 4.7 倍复利（实测把 F10 的攻击推到 956、
	//   防御推到 526，怪物打不动人，难度判据当场 TOO_EASY）。
	//   减掉宝石贡献之后，宝石只随升级/大剑/商店这些**真正的成长**放大。
	int gem_atk_base() const { return m_atk - m_gem_atk_gain; }
	int gem_def_base() const { return m_def - m_gem_def_gain; }
	// ★ 蓝药水按比例的基准：当前上限 - 药水累计贡献。理由同 gem_*_base()。
	int potion_maxhp_base() const { return m_max_hp - m_potion_maxhp_gain; }
	// ★ 生效属性 = 基础属性 + 书页常驻加成。
	// 所有战斗/展示公式都只能从这里取值，不许直接读 m_atk / m_def ——
	// 否则「把宝石摆上书页」这件事实上就没有效果，而玩家看到的界面
	// （走 stats_dict）却已经涨了，两边对不上。
	int atk_total() const { return m_atk + book_atk_bonus(); }
	int def_total() const { return m_def + book_def_bonus(); }
	// 让所有物件的冷却归零（战斗开始/结束时调用，保证下一场第一回合都能开火）。
	void book_reset_cooldowns();
	// 背包里还有几件 ITEM_REVIVE（潮汐之心没有被摆上书页时也必须能救人）。
	int bag_count_of_item(int item_id) const;

	// ------- 怪物 AI 内部工具 ---------------------------------------------
	// 该格是否能被怪物走入（空地/道具可踩，墙/门/楼梯/怪物/玩家都不行）
	bool monster_can_enter(int x, int y) const;
	// 玩家是否与 (x,y) 四向相邻
	bool player_adjacent(int x, int y) const;
	// 怪物对玩家造成一次伤害，返回实际掉血
	int monster_hit_player(int monster_id);
	// 确定性伪随机（同一局同一 tick 结果一致，便于复现与测试）
	uint32_t ai_hash(uint32_t x, uint32_t y, uint32_t tick) const;
};

} // namespace godot

#endif // MAGICTOWER_MAGIC_GAME_H

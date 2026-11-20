// ============================================================================
//  MagicTower —— 楼层数据解析
// ============================================================================
#include "level_data.h"

#include <cstring> // std::strchr —— 哨兵怪字符表查表用

namespace mt {

namespace {

// ---------------------------------------------------------------------------
//  10 层 ASCII 地图。每一层 11 行 × 11 列，越界外墙全部为 '#'。
//
//  ★ 这是**初版地图**（v29）。玩家连续四次否决了我重画的版本，
//     最后一次原话是「这个地图设计不如初版了」——所以骨架原样恢复，
//     一个字符都不改。真正要改的只有怪物数值（见 src/game_data.h）。
//
//  为什么是数值而不是布局：
//    · 初版 41 场战斗里 29 场零伤害 —— 这才是 m16576「一路平推」的真因；
//    · rounds = ceil(hp / (atk - m.def)) 在 atk 涨起来后塌到 2~3，
//      而 monster_dmg = m.atk - 玩家def 被夹成 0，于是「打了等于没打」；
//    · 这个缺陷可以单独用数值解掉，不需要动地图。
//
//  初版自带的内容密度（未改动）：可达格 70 / 决策点 55 / 死胡同 1 /
//  十层骨架相似度 74% —— 这是玩家说「好玩」的那一版的手感来源。
//  商店 S 3 处（F3/F6/F9）、村民 N 6 处，都是初版原样。
//
//  硬坐标（不可改，三个 UI 探针写死）：F1 上楼格 (9,1)、出生点 (1,9)、
//  且 (8,1) 必须可走。
//
//  ⚠️ 本文件由 _mt_level_sim/gen_v29.py 生成、再由 splice_cpp.py 拼接进
//     src/level_data.cpp。直接改 cpp 会在下次拼接时被覆盖。
// ---------------------------------------------------------------------------
constexpr const char *kFloorAscii[MAX_FLOOR][MAP_H] = {
	// ==== 第 1 层 ====
			"###########",
			"#ggg#GGG#<#",
			"#gCg#GCG#.#",
			"##Y#.#Y#..#",
			"#.........#",
			"#.1.....y.#",
			"#.........#",
			"#...11..y.#",
			"#...P.....#",
			"#@........#",
			"###########",

	// ==== 第 2 层 ====
			"###########",
			"#ggg#GGG#<#",
			"#gCg#GCG#.#",
			"##Y#.#Y#..#",
			"#....1....#",
			"#.......y.#",
			"#..1.1.1..#",
			"#.......y.#",
			"#...P.....#",
			"#>........#",
			"###########",

	// ==== 第 3 层 ====
			"###########",
			"#ggg#GGC#<#",
			"#gCg#GgG#.#",
			"##Y#.#Y#..#",
			"#....2....#",
			"#......Sy.#",
			"#..2.2.2..#",
			"#.A$....y.#",
			"#...P.....#",
			"#>........#",
			"###########",

	// ==== 第 4 层 ====
			"###########",
			"#ggg#GGG#<#",
			"#gCg#GCG#.#",
			"##Y#.#Y#..#",
			"#....2....#",
			"#.......y.#",
			"#..2.2.2..#",
			"#..$....y.#",
			"#...P2.$..#",
			"#>........#",
			"###########",

	// ==== 第 5 层 ====
			"###########",
			"#ggg#GGC#<#",
			"#gCg#GgG#.#",
			"##B#.#B#..#",
			"#....2....#",
			"#.......b.#",
			"#..2.2.2..#",
			"#.D$....b.#",
			"#...P.....#",
			"#>........#",
			"###########",

	// ==== 第 6 层 ====
			"###########",
			"#ggg#GGC#<#",
			"#gCg#GgG#.#",
			"##B#.#B#..#",
			"#....1....#",
			"#.......b.#",
			"#..1.1.1..#",
			"#..$....b.#",
			"#.S.P1.$..#",
			"#>........#",
			"###########",

	// ==== 第 7 层 ====
			"###########",
			"#ggg#GGG#<#",
			"#gCg#GCG#.#",
			"##B#.#B#..#",
			"#....1....#",
			"#.......b.#",
			"#..1.1.1..#",
			"#..$....b.#",
			"#...P1.$..#",
			"#>........#",
			"###########",

	// ==== 第 8 层 ====
			"###########",
			"#ggg#GGG#<#",
			"#gCg#GCG#.#",
			"##R#.#R#..#",
			"#....4....#",
			"#......pr.#",
			"#..4.4.4..#",
			"#..gGG..r.#",
			"#..pP4.g..#",
			"#>........#",
			"###########",

	// ==== 第 9 层 ====
			"###########",
			"#ggg#GGC#<#",
			"#gCg#GgG#.#",
			"##R#.#R#..#",
			"#....4.4..#",
			"#......pr.#",
			"#..4.4.4..#",
			"#..ggGG.r.#",
			"#.SpP4.g..#",
			"#>........#",
			"###########",

	// ==== 第 10 层 ====
			"###########",
			"#ggg#GGG#.#",
			"#gCg#GCG#.#",
			"##R#.#R#..#",
			"#....4.4..#",
			"#....0E.r.#",
			"#..4.4.4..#",
			"#.GgggG.r.#",
			"#...P4.g..#",
			"#>........#",
			"###########",
};








































































































































// 单个 ASCII 字符 -> 地块
// 返回 false 表示该字符不是有效地图符号
bool decode_char(char c, Cell &out) {
	out.monster_id = -1;
	switch (c) {
		case '#':
			out.type = TILE_WALL;
			return true;
		case '.':
		case '@':
			// 空地，以及第 1 层的出生点
			out.type = TILE_EMPTY;
			return true;
		case '>':
			// 下楼：第 2~10 层从上一层上来时的落点，同时也是回下层的楼梯
			// （契约 §10 要求每层都有上楼/下楼）
			out.type = TILE_STAIRS_DOWN;
			return true;
		case '<':
			out.type = TILE_STAIRS_UP;
			return true;
		case 'E':
			out.type = TILE_EXIT;
			return true;
		case 'Y':
			out.type = TILE_DOOR_YELLOW;
			return true;
		case 'B':
			out.type = TILE_DOOR_BLUE;
			return true;
		case 'R':
			out.type = TILE_DOOR_RED;
			return true;
		case 'y':
			out.type = TILE_KEY_YELLOW;
			return true;
		case 'b':
			out.type = TILE_KEY_BLUE;
			return true;
		case 'r':
			out.type = TILE_KEY_RED;
			return true;
		case 'p':
			out.type = TILE_POTION_RED;
			return true;
		case 'P':
			out.type = TILE_POTION_BLUE;
			return true;
		case 'g':
			out.type = TILE_GEM_RED;
			return true;
		case 'G':
			out.type = TILE_GEM_BLUE;
			return true;
		case '$':
			out.type = TILE_GOLD;
			return true;
		case 'A':
			out.type = TILE_SWORD;
			return true;
		case 'D':
			out.type = TILE_SHIELD;
			return true;
		case 'N':
			out.type = TILE_NPC;
			return true;
		case 'S':
			out.type = TILE_SHOP;
			return true;
		case '0':
			out.type = TILE_MONSTER;
			out.monster_id = MONSTER_BOSS_ID;
			return true;
		// ★ 第八十八改：宝箱与暗墙（经典魔塔做「隐藏路线」的两个核心地块）。
		//
		//   'C' = Chest（宝箱）：踩上去开，按层数给东西。
		//   'W' = Wall（暗墙）：视觉与真墙完全相同，撞一下破除。
		//
		//   字符表剩余可用的大写只有 C / F / H / I / J / K / L / M / O / Q / T / U
		//   等；选 C 与 W 是因为语义最直接（Chest / Wall），且不与任何现有符号混淆。
		case 'C':
			out.type = TILE_CHEST;
			return true;
		case 'W':
			out.type = TILE_FAKE_WALL;
			return true;
		// ---- 哨兵怪：站着不动、只守点的怪（第五十五轮，见 level_data.h 顶部长注释）----
		//
		// 字符选用：'b'/'g'/'p'/'r'/'y' 已被钥匙与道具占用，所以哨兵用
		// a c d e f h i j k l 这十个，顺序对应 monster id 0..9。
		// 与普通怪的唯一区别是 sentry = true（不参与巡逻），战斗/掉落完全一致。
		case 'a':
		case 'c':
		case 'd':
		case 'e':
		case 'f':
		case 'h':
		case 'i':
		case 'j':
		case 'k':
		case 'l': {
			static const char *kSentryOrder = "acdefhijkl";
			const char *pos = std::strchr(kSentryOrder, c);
			if (pos == nullptr) {
				return false;
			}
			out.type = TILE_MONSTER;
			out.monster_id = static_cast<int8_t>(pos - kSentryOrder);
			out.sentry = true;
			return true;
		}
		default:
			break;
	}
	if (c >= '1' && c <= '9') {
		// '1' -> monster id 0 (slime)，…，'9' -> id 8 (dragon)
		out.type = TILE_MONSTER;
		out.monster_id = static_cast<int8_t>(c - '1');
		return true;
	}
	return false;
}

FloorData parse_floor(int index) {
	FloorData fd;
	for (int y = 0; y < MAP_H; ++y) {
		const char *row = kFloorAscii[index][y];
		for (int x = 0; x < MAP_W; ++x) {
			const char c = row[x];
			Cell cell;
			if (!decode_char(c, cell)) {
				// 未知字符按墙处理，保证不会出现"可通行陷阱"
				cell.type = TILE_WALL;
				cell.monster_id = -1;
			}
			fd.cells[y][x] = cell;

			// 怪物巡逻方向：按格子坐标和楼层确定性地分配一个起始方向，
			// 让同一层的怪物不会整齐划一地朝同一个方向走。
			if (cell.type == TILE_MONSTER && !cell.sentry) {
				fd.cells[y][x].patrol_dir =
						static_cast<uint8_t>((x * 2 + y * 3 + index * 5) % 4);
				fd.cells[y][x].patrol_back = false;
			}

			// 落点解析：
			//   '>' = 下楼格（第 2~10 层从下层上来时的落点）
			//   '@' = 第 1 层的出生点
			//   '<' = 上楼格（从上层下来时的落点）
			// 注意 '@' 与 '>' 不能写进同一个变量后互相覆盖：
			// 第 1 层只有 '@' 没有 '>'，若共用一个变量会保留默认值 (1,1)，落点就错了。
			if (c == '>') {
				fd.start_x = x;
				fd.start_y = y;
			}
			if (c == '@') {
				fd.spawn_x = x;
				fd.spawn_y = y;
			}
			if (c == '<') {
				fd.up_x = x;
				fd.up_y = y;
			}
		}
	}
	return fd;
}

FloorData g_floors[MAX_FLOOR];
bool g_ready = false;

} // namespace

void init_level_data() {
	if (g_ready) {
		return;
	}
	for (int i = 0; i < MAX_FLOOR; ++i) {
		g_floors[i] = parse_floor(i);
	}
	g_ready = true;
}

const FloorData &floor_data(int floor) {
	init_level_data();
	if (floor < 1) {
		floor = 1;
	}
	if (floor > MAX_FLOOR) {
		floor = MAX_FLOOR;
	}
	return g_floors[floor - 1];
}

} // namespace mt

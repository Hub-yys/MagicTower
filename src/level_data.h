// ============================================================================
//  MagicTower —— 楼层静态数据（10 层 × 11×11，完全确定性）
//
//  地图以 ASCII 图案硬编码，启动时解析一次成 TileType + monster_id。
//  图例：
//    #墙  .空地  @主角起点  >下楼(从上层下来的落点)  <上楼  E出口
//    Y/B/R 黄/蓝/红门      y/b/r 黄/蓝/红钥匙
//    p红药水  P蓝药水  g红宝石  G蓝宝石  $金币  A大剑  D大盾
//    N村民  S商店          0塔主  1..9怪物档次（档次-1 即 monster id）
//    a/b/c/d/e 哨兵怪：**站着不动、只守点**的怪，档次取 1..5
//
//  ★ 为什么需要哨兵（第五十五轮）：
//    玩家反馈「门、下一层楼梯口没有敌人防守，一下就过去了」。
//    实测十层「入口 → 上楼格」的最小顶点割都恰好是 2 个格子，而那两个格子上
//    从来没有怪 —— 怪都在旁边巡逻，玩家绕过它们就走过去了。
//    问题的本质不是「怪太少」，而是「怪会走」：巡逻怪无法保证某个时刻堵住某个格。
//    所以引入哨兵：它占据一个关键格且永不移动，于是「这条路必有一只怪」变成
//    地图层面的事实，而不是概率。
//    哨兵与普通怪在战斗规则上完全一样（能打、会反击、掉金币经验），
//    唯一区别是它不参与巡逻。
// ============================================================================
#ifndef MAGICTOWER_LEVEL_DATA_H
#define MAGICTOWER_LEVEL_DATA_H

#include "game_data.h"

#include <cstdint>

namespace mt {

// 单个格子
struct Cell {
	uint8_t type = TILE_WALL; // TileType
	int8_t monster_id = -1;   // 仅 TILE_MONSTER 有效
	// 怪物当前 HP（0 表示"满血，用表中数值"）。游走时要带着剩余血量一起搬家，
	// 否则被打过的怪物一移动就回满血了。
	uint16_t monster_hp = 0;
	// 巡逻方向：0=上 1=右 2=下 3=左。怪物沿这个方向一直走，撞墙就调头。
	// 存在格子上，随怪物移动一起搬家。
	uint8_t patrol_dir = 0;
	// 巡逻状态：false=正着走，true=反向走（撞墙后置反）
	bool patrol_back = false;
	// 哨兵：站着不动、只守点的怪（ASCII 'a'~'e'）。
	// 它在战斗/掉落/属性上和同档次的普通怪完全一致，只有一处不同 —— 不巡逻。
	// 独立成字段而不是靠「patrol 速度 0」之类的约定，是因为巡逻逻辑里
	// 有一堆围绕 patrol_dir / patrol_back 的分支，用标志位最不容易漏。
	bool sentry = false;
};

// 一层楼
struct FloorData {
	Cell cells[MAP_H][MAP_W];
	int start_x = -1; // 该层的「下楼」格（ASCII '>'）；第 1 层没有，为 -1
	int start_y = -1;
	int spawn_x = -1; // 第 1 层的出生点（ASCII '@'）；其余层没有，为 -1
	int spawn_y = -1;
	int up_x = -1; // 该层的「上楼」格（ASCII '<'）
	int up_y = -1;
};

// 取某层数据（floor 从 1 开始，越界自动夹到 1..MAX_FLOOR）
const FloorData &floor_data(int floor);

// 内部使用：首次访问时解析 ASCII 表，确定性、无随机
void init_level_data();

} // namespace mt

#endif // MAGICTOWER_LEVEL_DATA_H

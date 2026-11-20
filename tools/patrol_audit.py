# -*- coding: utf-8 -*-
"""怪物巡逻「吃道具」检测器（独立运行，无第三方依赖）。

## 为什么需要这个
游戏里怪物会沿固定路线来回巡逻，**踩到道具会把道具吃掉**（永久消失）。
如果被吃掉的是钥匙，后面那扇门就永远开不了 —— 直接死锁。
这个脚本在改完关卡后跑一遍，能立刻抓出这种隐患。

## 判据（严格复刻 src/magic_game.cpp 的 monster_turn）
  · 每只怪按 patrol_dir 直线走一格；方向由 (x*2 + y*3 + 层*5) % 4 决定
    （0=上 1=右 2=下 3=左），记录在 Cell.patrol_dir 上、随怪搬家
  · 前进方向被挡（墙/门/楼梯/出口/NPC/商店/别的怪/玩家）就**调头**走反向
  · 两头都被挡 → 原地不动
  · 能进的格子 = 空地 + 所有道具（钥匙/药水/宝石/金币/剑盾）
  · 踩上去 = 吃掉（道具永久消失）
  · 塔主(id 9)不巡逻

## 跑法
    python tools/patrol_audit.py
    python tools/patrol_audit.py --ticks 2000      # 跑更久
    python tools/patrol_audit.py --cpp <路径>       # 指定 level_data.cpp

退出码：0 = 干净；1 = 发现会被吃掉的（可能致命）
"""
import argparse
import os
import re
import sys

MAP_W = MAP_H = 11
FLOOR_COUNT = 10

# ---- TileType（契约 §2）----
T_EMPTY = 0
T_WALL = 1
T_STAIRS_UP = 2
T_STAIRS_DOWN = 3
T_DOOR_Y = 4
T_DOOR_B = 5
T_DOOR_R = 6
T_KEY_Y = 7
T_KEY_B = 8
T_KEY_R = 9
T_POTION_R = 10
T_POTION_B = 11
T_GEM_R = 12
T_GEM_B = 13
T_GOLD = 14
T_MONSTER = 15
T_NPC = 16
T_SHOP = 17
T_SWORD = 18
T_SHIELD = 19
T_EXIT = 20

MONSTER_BOSS_ID = 9

DECODE = {
    '#': T_WALL, '.': T_EMPTY, '@': T_EMPTY, '>': T_STAIRS_DOWN, '<': T_STAIRS_UP,
    'E': T_EXIT, 'Y': T_DOOR_Y, 'B': T_DOOR_B, 'R': T_DOOR_R,
    'y': T_KEY_Y, 'b': T_KEY_B, 'r': T_KEY_R,
    'p': T_POTION_R, 'P': T_POTION_B, 'g': T_GEM_R, 'G': T_GEM_B,
    '$': T_GOLD, 'A': T_SWORD, 'D': T_SHIELD, 'N': T_NPC, 'S': T_SHOP,
}
for _d in range(1, 10):
    DECODE[str(_d)] = T_MONSTER      # '1'..'9' -> monster id 0..8

# 怪物能走上去的格子（monster_can_enter）
EDIBLE = {T_KEY_Y, T_KEY_B, T_KEY_R, T_POTION_R, T_POTION_B,
          T_GEM_R, T_GEM_B, T_GOLD, T_SWORD, T_SHIELD}
WALKABLE_FOR_MONSTER = EDIBLE | {T_EMPTY}

ITEM_NAME = {
    T_KEY_Y: '黄钥匙', T_KEY_B: '蓝钥匙', T_KEY_R: '红钥匙',
    T_POTION_R: '红药水', T_POTION_B: '蓝药水',
    T_GEM_R: '红宝石', T_GEM_B: '蓝宝石',
    T_GOLD: '金币', T_SWORD: '大剑', T_SHIELD: '大盾',
}
# 被吃掉会直接造成死锁的（钥匙没了就开不了门）
FATAL_ITEMS = {T_KEY_Y: '黄钥匙', T_KEY_B: '蓝钥匙', T_KEY_R: '红钥匙'}

DIRS = {0: (0, -1), 1: (1, 0), 2: (0, 1), 3: (-1, 0)}   # 上 右 下 左


def decode_monster(ch):
    if ch == '0':
        return MONSTER_BOSS_ID
    return int(ch) - 1


def load_floors(cpp_path, n=FLOOR_COUNT):
    """从 level_data.cpp 抠出 kFloorAscii 的 10×11 行字符串"""
    txt = open(cpp_path, encoding='utf-8').read()
    s = txt.index('kFloorAscii[MAX_FLOOR][MAP_H] = {')
    e = txt.index('};', s)
    rows = [r for r in re.findall(r'"([^"]*)"', txt[s:e]) if len(r) == MAP_W]
    if len(rows) < n * MAP_H:
        raise SystemExit("解析到 %d 行，不足 %d 行" % (len(rows), n * MAP_H))
    return [rows[i * MAP_H:(i + 1) * MAP_H] for i in range(n)]


def parse_floor(rows, floor_index):
    grid = [[T_WALL] * MAP_W for _ in range(MAP_H)]
    mon = [[-1] * MAP_W for _ in range(MAP_H)]
    for y in range(MAP_H):
        for x in range(MAP_W):
            ch = rows[y][x]
            if ch >= '0' and ch <= '9':
                grid[y][x] = T_MONSTER
                mon[y][x] = decode_monster(ch)
            else:
                grid[y][x] = DECODE.get(ch, T_WALL)
    return grid, mon


def monster_can_enter(grid, x, y, px, py):
    if not (0 <= x < MAP_W and 0 <= y < MAP_H):
        return False
    if x == px and y == py:
        return False
    return grid[y][x] in WALKABLE_FOR_MONSTER


def scan_floor(rows, floor_index, ticks):
    """模拟巡逻；返回 (被吃道具列表, 每只怪走过的格集合)"""
    grid, mon = parse_floor(rows, floor_index)

    mons = []
    for y in range(MAP_H):
        for x in range(MAP_W):
            if grid[y][x] == T_MONSTER:
                mons.append({
                    'x': x, 'y': y, 'id': mon[y][x],
                    # 与 level_data.cpp parse_floor 里的公式一致
                    'dir': (x * 2 + y * 3 + floor_index * 5) % 4,
                    'back': False,
                })

    eaten = []
    trails = [set() for _ in mons]
    # 玩家放在地图外坐标：避免"怪不能踩玩家"这条规则干扰纯巡逻分析
    for _ in range(ticks):
        for k, e in enumerate(mons):
            if e['id'] == MONSTER_BOSS_ID:
                continue                       # 塔主不巡逻
            x, y = e['x'], e['y']
            if grid[y][x] != T_MONSTER or mon[y][x] != e['id']:
                continue                       # 被挤位挪走了
            step = (e['dir'] + (2 if e['back'] else 0)) % 4
            nx, ny = x + DIRS[step][0], y + DIRS[step][1]
            rev = e['back']
            if not monster_can_enter(grid, nx, ny, -99, -99):
                rev = not e['back']                 # 撞墙调头
                step2 = (e['dir'] + (2 if rev else 0)) % 4
                nx, ny = x + DIRS[step2][0], y + DIRS[step2][1]
                if not monster_can_enter(grid, nx, ny, -99, -99):
                    continue                        # 两头都堵，原地不动
            dst = grid[ny][nx]
            if dst in EDIBLE:
                eaten.append((ITEM_NAME[dst], nx, ny, e['id'], dst))
            grid[ny][nx] = T_MONSTER
            mon[ny][nx] = e['id']
            grid[y][x] = T_EMPTY
            mon[y][x] = -1
            e['x'], e['y'], e['back'] = nx, ny, rev
            trails[k].add((nx, ny))

    return eaten, trails, len(mons)


def default_cpp():
    here = os.path.dirname(os.path.abspath(__file__))
    return os.path.join(os.path.dirname(here), 'src', 'level_data.cpp')


def main():
    ap = argparse.ArgumentParser(description="怪物巡逻吃道具检测器")
    ap.add_argument('--cpp', default=default_cpp(), help='level_data.cpp 路径')
    ap.add_argument('--ticks', type=int, default=1000, help='模拟 tick 数（默认 1000）')
    ap.add_argument('--floors', default='', help='只看这几层，逗号分隔，如 1,2,3')
    args = ap.parse_args()

    if not os.path.exists(args.cpp):
        raise SystemExit("找不到 %s" % args.cpp)

    floors = load_floors(args.cpp)
    only = set()
    if args.floors:
        only = {int(x) for x in args.floors.split(',') if x.strip()}

    print("巡逻吃道具检测  (%s)" % args.cpp)
    print("模拟 %d tick / 层\n" % args.ticks)

    fatal_total = 0
    item_total = 0
    for i in range(FLOOR_COUNT):
        f = i + 1
        if only and f not in only:
            continue
        eaten, trails, nmons = scan_floor(floors[i], i, args.ticks)
        uniq = sorted(set(eaten), key=lambda e: (e[2], e[1]))
        if uniq:
            item_total += len(uniq)
            fatal = [e for e in uniq if e[4] in FATAL_ITEMS]
            fatal_total += len(fatal)
            mark = " !! 死锁风险" if fatal else ""
            print("F%-2d  怪%2d只  ⚠️  被吃掉 %d 个道具%s"
                  % (f, nmons, len(uniq), mark))
            for name, x, y, mid, tile in uniq:
                tag = "  ← 钥匙被吃，会导致开不了门！" if tile in FATAL_ITEMS else ""
                print("        %-4s @ (%d,%d)%s" % (name, x, y, tag))
        else:
            print("F%-2d  怪%2d只  OK  巡逻不会吃掉任何道具" % (f, nmons))

    print()
    if item_total == 0:
        print("PATROL_AUDIT_RESULT=CLEAN  （没有道具落在巡逻线上）")
        return 0
    if fatal_total:
        print("PATROL_AUDIT_RESULT=FAIL  （%d 个道具会被吃，其中 %d 个是钥匙 → 会死锁）"
              % (item_total, fatal_total))
        return 1
    print("PATROL_AUDIT_RESULT=WARN  （%d 个道具会被吃，但没有钥匙，不致命）" % item_total)
    return 0


if __name__ == '__main__':
    sys.exit(main())

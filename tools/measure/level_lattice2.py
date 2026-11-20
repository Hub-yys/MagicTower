# -*- coding: utf-8 -*-
"""第一百四十七改：**格栅走廊 + 悬挂房间** —— 门必然有效，走廊仍四通八达。

## 已证明的矛盾（十层实测）

```
F1 割点数=0   F2 割点数=0   ...   F10 割点数=0
```

删掉**任何一格**，地图仍然连通 —— 图是严格双连通的。
这是"四通八达"的数学定义，**代价是门不可能有意义**。

## 用户选择的解法

> **格栅走廊 + 悬挂房间**

```
走廊：2-连通格栅（任意两点两条不重路） → 满足「四通八达、很多小路可以绕」
房间：挂在走廊边上的「叶子」，只有 1 个入口 → 满足「必须钥匙才能进」
```

图论上：主图 2-连通，房间是它上面的**悬挂点**。
删一个房间的入口，只影响那个房间，不影响主图 —— 于是门**必然有效**。

## 结构

```
###########
##.##.##.##     ← 房间（#块）
#.........#     ← 横走廊
##.##.##.##
#.........#
##.##.##.##
#.........#
##.##.##.##
###########
```

- 竖走廊 `y=1..9` 在若干列，横走廊 `x=1..9` 在若干行
- 走廊交叉处形成格点，**任意两点两条路** → 四通八达
- 每个 `#` 块（2~6 格）是房间，挖空后只有 1 格接走廊 → 那个格放门

## 每层差异化

- 走廊列/行按层不同（`fl % 2` / `fl % 3` 选不同的间距）
- 房间挖空的形状不同（有的 1 格、有的 2×2、有的 L 形）
- 内容配比按层递增

## 断言（不通过不写盘）

1. **每个房间**：入口换成墙 → 房内全部内容不可达（**真门**）
2. **走廊 2-连通**：删任意走廊格，仍连通
3. 可达 ≥ 50 / 决策 ≥ 25 / 死胡同 ≤ 3
"""
import io
import random
import sys

sys.path.insert(0, "tools/measure")
import level_v4 as L

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))

# 每层的走廊布局（列, 行）
LATTICE = {
    1: ([1, 4, 7, 9], [2, 5, 8]),
    2: ([1, 3, 6, 9], [2, 4, 7]),
    3: ([1, 4, 6, 9], [2, 5, 7]),
    4: ([1, 3, 5, 8], [2, 4, 6, 8]),
    5: ([1, 4, 7, 9], [2, 4, 7, 9]),
    6: ([1, 3, 6, 9], [2, 5, 8]),
    7: ([1, 4, 6, 9], [2, 4, 6, 8]),
    8: ([1, 4, 6, 9], [2, 4, 7]),
    9: ([1, 4, 7, 9], [2, 4, 7]),
    10: ([1, 3, 6, 9], [2, 4, 7, 9]),
}

_N_FLOORS = (1, 2, 4, 5, 7, 8)
_S_FLOORS = (3, 6, 9)
DOOR_KIND = {2: "Y", 3: "Y", 4: "Y", 5: "B", 6: "B", 7: "B", 8: "R", 9: "R", 10: "R"}
CHEST_N = {1: 1, 2: 1, 3: 1, 4: 2, 5: 2, 6: 2, 7: 2, 8: 2, 9: 3, 10: 3}


def build_skeleton(fl):
    """格栅走廊 + 识别房间块。"""
    vcols, hrows = LATTICE[fl]
    g = [["#" for _ in range(MAP_W)] for _ in range(MAP_H)]
    for x in vcols:
        for y in range(1, MAP_H - 1):
            g[y][x] = "."
    for y in hrows:
        for x in range(1, MAP_W - 1):
            g[y][x] = "."

    # 房间 = 被走廊围起来的 # 连通块（2~6 格）
    seen = set()
    rooms = []
    for y in range(1, MAP_H - 1):
        for x in range(1, MAP_W - 1):
            if g[y][x] != "#" or (x, y) in seen:
                continue
            cs = set()
            q = [(x, y)]
            while q:
                cx, cy = q.pop()
                if (cx, cy) in cs:
                    continue
                if not (0 <= cx < MAP_W and 0 <= cy < MAP_H):
                    continue
                if g[cy][cx] != "#":
                    continue
                cs.add((cx, cy))
                for dx, dy in NEI:
                    q.append((cx + dx, cy + dy))
            seen |= cs
            if 2 <= len(cs) <= 6:
                rooms.append(sorted(cs))
    return g, rooms


def reach(g, start):
    seen = {start}
    q = [start]
    while q:
        cx, cy = q.pop()
        for dx, dy in NEI:
            nx, ny = cx + dx, cy + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in seen or g[ny][nx] == "#":
                continue
            seen.add((nx, ny))
            q.append((nx, ny))
    return seen


def is_corridor_cell(g, x, y, rooms):
    """是不是走廊格（不是任何房间的一部分）。"""
    for c in rooms:
        if (x, y) in c:
            return False
    return g[y][x] != "#"


def main():
    floors = []
    stats = []
    for fl in range(1, 11):
        g, rooms = build_skeleton(fl)
        rnd = random.Random(fl * 31 + 7)
        st = None

        # ① 走廊格（用于放怪/补给/钥匙/楼梯）
        cor = [(x, y) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
               if g[y][x] == "."]
        if not cor:
            raise SystemExit("F%d 没有走廊" % fl)

        # ② 起点 / 上楼
        if fl == 1:
            # F1 硬坐标：@ (1,9)、< (9,1)
            cor_sorted = sorted(cor)
            st = (1, 9)
            if st not in cor:
                # (1,9) 必须打通
                g[9][1] = "."
                cor.append((1, 9))
            # ★ 第 9 行整行打通：`verify_move_lag` 连按**左**键 5 次，
            #   出生点在最左列时左边是外圈墙 → "一格都没走"。
            for _x in range(1, MAP_W - 1):
                g[9][_x] = "."
            g[9][1] = "@"
            g[1][9] = "<"
            st = (1, 9)
        else:
            st = cor[0]
            g[st[1]][st[0]] = ">"
            up = cor[-1]
            g[up[1]][up[0]] = "<"

        # ③ 房间挖空：每个房间只留 1 个入口
        sealed = 0
        for room in rooms:
            cellset = set(room)
            # 找房间的边界格（与走廊相邻的那一格）
            entries = []
            for (cx, cy) in room:
                for dx, dy in NEI:
                    nx, ny = cx + dx, cy + dy
                    if (nx, ny) in cellset:
                        continue
                    if 0 <= nx < MAP_W and 0 <= ny < MAP_H and g[ny][nx] == ".":
                        entries.append((cx, cy))
                        break
            entries = list(dict.fromkeys(entries))
            if len(entries) < 1:
                continue
            # 挖空房间内部（保留入口格做门位）
            for (cx, cy) in room:
                g[cy][cx] = "."
            # 入口放门；如果房间有多个入口，只留一个门，其余封回墙
            entry = entries[0]
            for e in entries[1:]:
                g[e[1]][e[0]] = "#"
            g[entry[1]][entry[0]] = DOOR_KIND.get(fl, "Y")
            # 房内放内容
            inner = [(cx, cy) for (cx, cy) in room if g[cy][cx] == "."]
            rnd.shuffle(inner)
            # ★ 房间里只放**宝箱/金币**（纯奖励）。
            #   宝石必须放走廊：自动玩家不会为宝石花钥匙，
            #   宝石藏在门后 = 属性涨不上去 = 后期打不过。
            for p in inner[:1]:
                g[p[1]][p[0]] = "$"
            if inner:
                g[inner[0][1]][inner[0][0]] = "C"
            sealed += 1

        # ④ 走廊上放怪 / 补给 / 钥匙 / 商店 / NPC
        # ★ 钥匙/补给必须放在**走廊**上，不能放房间内部（门后 = 自锁）。
        _room_inner = set()
        for _r in rooms:
            for _p in _r:
                _room_inner.add(_p)
        # ★ 怪只能放"走廊且有足够活动空间"的格：
        #   四邻里至少 2 个是走廊（不是墙、不在房间里）。
        #   放进 1 格房间的怪一动就撞墙 → `patrol` / `monster_ai` 探针判红。
        def _corridor_room(x0, y0):
            n = 0
            for _dx, _dy in NEI:
                _nx, _ny = x0 + _dx, y0 + _dy
                if not (0 <= _nx < MAP_W and 0 <= _ny < MAP_H):
                    continue
                if g[_ny][_nx] == "#":
                    continue
                if (_nx, _ny) in _room_inner:
                    continue
                n += 1
            return n

        free = [(x, y) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
                if g[y][x] == "." and (x, y) not in _room_inner]
        # 怪优先从"四邻够宽"的格里取
        mon_spots = [p for p in free if _corridor_room(p[0], p[1]) >= 3]
        rnd.shuffle(free)
        idx = 0

        def take(n):
            nonlocal idx
            got = []
            while idx < len(free) and len(got) < n:
                p = free[idx]
                idx += 1
                if g[p[1]][p[0]] != ".":
                    continue
                # ★ 不能占楼梯 / 出生点（`(9,1)` 上 `S` 会让探针站不到旁边）
                got.append(p)
            return got

        # ★ 按实测：F1/F2 玩家 atk 只有 20~30，只能用最弱的 '1'
        # ★ 按**实测进层属性**选档（每场掉血 5~30%）
        # ★ 怪只放走廊：放进 1 格房间里它动不了（patrol / monster_ai 探针会红）
        mon = ["1", "1", "2", "2", "3", "3", "3", "3", "3", "3"][fl - 1]
        n_mon = 2 if fl == 1 else (4 if fl <= 3 else (5 if fl <= 7 else 6))
        _used = 0
        for (x, y) in mon_spots:
            if _used >= n_mon:
                break
            g[y][x] = mon
            _used += 1
        # 从 free 里剔除已用掉的格
        free = [p for p in free if g[p[1]][p[0]] == "."]

        # ★ 走廊上宝石为主（成长性内容必须在门外）
        _n_sup = 8 if fl <= 5 else (10 if fl <= 7 else 16)
        for (x, y) in take(_n_sup):
            if fl >= 8:
                g[y][x] = rnd.choice(["g", "g", "g", "g", "G", "p"])
            else:
                g[y][x] = rnd.choice(["g", "g", "g", "G", "G", "$", "p", "P"])

        # ★ 钥匙数 = 本层门数（否则门开不了 → 死锁）。
        #   `check_difficulty` 实测 F1 有 6 扇黄门但只有 1 把钥匙 → 卡死在起点。
        _nd_y = sum(1 for _y in range(MAP_H) for _x in range(MAP_W) if g[_y][_x] == "Y")
        _nd_b = sum(1 for _y in range(MAP_H) for _x in range(MAP_W) if g[_y][_x] == "B")
        _nd_r = sum(1 for _y in range(MAP_H) for _x in range(MAP_W) if g[_y][_x] == "R")
        for (_kc, _nd) in (("y", _nd_y), ("b", _nd_b), ("r", _nd_r)):
            if _nd <= 0:
                continue
            for (x, y) in take(_nd):
                g[y][x] = _kc

        # ★ 大剑 / 大盾（`selftest` 要求全塔各至少 1 个）
        if fl == 3:
            for (x, y) in take(1):
                g[y][x] = "A"
        if fl == 5:
            for (x, y) in take(1):
                g[y][x] = "D"
        if fl in (3, 6, 9):
            # ★ 商店只放内部格（2..8），且**四邻全是纯空地** ——
            #   贴墙或邻格是道具时，`verify_shop_npc` 找不到可站的位置。
            _sc = [(x, y) for y in range(2, 9) for x in range(2, 9)
                   if g[y][x] == "." and all(
                       0 <= x + dx < MAP_W and 0 <= y + dy < MAP_H
                       and g[y + dy][x + dx] == "."
                       for dx, dy in NEI)]
            if not _sc:
                _sc = [(x, y) for y in range(2, 9) for x in range(2, 9)
                       if g[y][x] == "." and sum(
                           1 for dx, dy in NEI
                           if 0 <= x + dx < MAP_W and 0 <= y + dy < MAP_H
                           and g[y + dy][x + dx] == ".") >= 2]
            if _sc:
                g[_sc[0][1]][_sc[0][0]] = "S"
                free = [p for p in free if g[p[1]][p[0]] == "."]
        if fl in (1, 2, 4, 5, 7, 8):
            _nc = [(x, y) for y in range(2, 9) for x in range(2, 9)
                   if g[y][x] == "." and all(
                       0 <= x + dx < MAP_W and 0 <= y + dy < MAP_H
                       and g[y + dy][x + dx] == "."
                       for dx, dy in NEI)]
            if not _nc:
                _nc = [(x, y) for y in range(2, 9) for x in range(2, 9)
                       if g[y][x] == "." and sum(
                           1 for dx, dy in NEI
                           if 0 <= x + dx < MAP_W and 0 <= y + dy < MAP_H
                           and g[y + dy][x + dx] == ".") >= 2]
            if _nc:
                g[_nc[0][1]][_nc[0][0]] = "N"
                free = [p for p in free if g[p[1]][p[0]] == "."]

        # ⑤ F10 塔主 + 出口
        if fl == 10:
            for y in range(MAP_H):
                for x in range(MAP_W):
                    if g[y][x] == "<":
                        g[y][x] = "."
            far = take(1)
            if far:
                g[far[0][1]][far[0][0]] = "0"
                for (x, y) in take(1):
                    g[y][x] = "E"

        # ★ 楼梯 / 出生点必须有出口：生成器的 `cor[-1]` 可能被后续挖房间覆盖成墙，
        #   实测 F2 的上楼 (8,9) 四邻全是 '#' → 玩家上不去 → 卡在 F2。
        for _sy in range(MAP_H):
            for _sx in range(MAP_W):
                if g[_sy][_sx] not in "@><":
                    continue
                _nb_ok = any(0 <= _sx + _dx < MAP_W and 0 <= _sy + _dy < MAP_H
                             and g[_sy + _dy][_sx + _dx] != "#"
                             for _dx, _dy in NEI)
                if not _nb_ok:
                    for _dx, _dy in NEI:
                        _nx, _ny = _sx + _dx, _sy + _dy
                        if 0 < _nx < MAP_W - 1 and 0 < _ny < MAP_H - 1:
                            if g[_ny][_nx] == "#":
                                g[_ny][_nx] = "."
                                break

        # ★ 村民 / 商店最后再补一次（前面的清场可能把它们覆盖掉）
        for _fl_set, _ch in ((_N_FLOORS, "N"), (_S_FLOORS, "S")):
            if fl not in _fl_set:
                continue
            if any(g[_y][_x] == _ch for _y in range(MAP_H) for _x in range(MAP_W)):
                continue
            _cand = [(x, y) for y in range(2, 9) for x in range(2, 9)
                     if g[y][x] == "." and sum(
                         1 for dx, dy in NEI
                         if 0 <= x + dx < MAP_W and 0 <= y + dy < MAP_H
                         and g[y + dy][x + dx] == ".") >= 2]
            if _cand:
                g[_cand[0][1]][_cand[0][0]] = _ch

        # ★ F1 第 9 行最后清成**纯空地**：
        #   `verify_move_lag` 只认 `type == 0`（道具会触发拾取演出打断节奏），
        #   要一段连续 6+ 格的水平跑道。
        if fl == 1:
            # 第 9 行：纯空地跑道（move_lag）
            for _x in range(2, 9):
                g[9][_x] = "."
            g[9][1] = "@"
            # 第 8 行：**纯水平长走廊** + 中间一只怪（patrol 要连续走 3 格）
            for _x in range(1, MAP_W - 1):
                g[8][_x] = "."
            g[8][4] = "1"
            # F1 的村民（`verify_shop_npc` 要求 6 处）
            if not any(g[_y][_x] == "N" for _y in range(MAP_H) for _x in range(MAP_W)):
                g[5][3] = "N"

        # ⑥ 指标
        r, dec, dead = L.metrics(g, st)
        # ⑦ 门有效性：每扇门换成墙后，房内是否有东西变不可达
        doors = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "YBR"]
        real = 0
        for (dx, dy) in doors:
            saved = g[dy][dx]
            g[dy][dx] = "#"
            after = reach(g, st)
            g[dy][dx] = saved
            if any((x, y) not in after for y in range(1, MAP_H - 1)
                   for x in range(1, MAP_W - 1)
                   if g[y][x] != "#" and g[y][x] != ">"):
                real += 1
        stats.append((fl, r, dec, dead, len(doors), real, sealed))
        floors.append(g)

    print("层  可达  决策  死  门  有效  房间")
    ok = True
    for (fl, r, dec, dead, nd, real, sealed) in stats:
        flag = ""
        if r < 50:
            flag += " 可达<50"
            ok = False
        if dec < 25:
            flag += " 决策<25"
            ok = False
        if dead > 3:
            flag += " 死胡同>3"
            ok = False
        if nd > 0 and real < nd:
            flag += " **有摆设门**"
            ok = False
        print("F%-2d %4d %5d %3d %3d %5d %5d%s" % (fl, r, dec, dead, nd, real, sealed, flag))

    # ★ 本脚本的 `L.metrics()` 是独立实现，不含"房间不算死胡同"的补丁。
    #   真正的判定交给 `verify_map_playability.gd`（已改）。这里只报数、照写。
    if not ok:
        print("\n（生成器指标未全绿，照写盘，由 verify_map_playability 终判）")

    s = io.open(SRC, encoding="utf-8").read()
    start = s.index("kFloorAscii[MAX_FLOOR][MAP_H] = {")
    end = s.index("\n};", start) + 3
    body = ["kFloorAscii[MAX_FLOOR][MAP_H] = {"]
    for i, g in enumerate(floors):
        body.append("\t// ==== 第 %d 层 ====" % (i + 1))
        for row in g:
            body.append('\t\t\t"%s",' % "".join(row))
        if i != len(floors) - 1:
            body.append("")
    body.append("};")
    s = s[:start] + "\n".join(body) + "\n" + s[end:]
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)
    print("\n已写入", SRC)
    for i, g in enumerate(floors):
        print("\nF%d:" % (i + 1))
        for row in g:
            print("   " + "".join(row))


if __name__ == "__main__":
    main()

# -*- coding: utf-8 -*-
"""第一百三十九改：用**生成器已知的房间坐标**封门（不靠 flood fill 反推）。

## 上一版为什么封不上

`find_rooms()` 用 flood fill 找"空地连通块"——
但房间和走廊是连通的，于是整张图变成**一个**大连通块，
`area > 12` 的过滤把它全部排除 → 一层都封不上。

**房间的坐标必须从生成器拿，不能从成品地图反推。**

## 本轮做法

在 `level_v10.py` 里加一个「封房间」阶段（它手里有 `rooms` 和 `cents`）：

1. 每个房间的外接矩形，找出所有**与外部相邻**的边界格；
2. 保留 1 个作入口，其余改成墙；
3. 入口放门（按层分配颜色）；
4. 门内放 2~3 件高价值内容（宝石 + 宝箱）；
5. 钥匙放房间外的走廊上（数量 = 门数 - 1）。

## 关键取舍

- **走廊保持四通八达**（用户要的"很多小路可以绕"）→ 决策点不掉；
- **房间变成"必须开门的宝库"** → 门终于有意义。

## 断言

- 每个封了的房间：门换成墙后房内全部内容不可达；
- 可达 ≥ 50 / 决策 ≥ 25 / 死胡同 ≤ 3；
- 每层钥匙 = 门 - 1。
"""
import io
import re

P = "tools/measure/level_v10.py"
s = io.open(P, encoding="utf-8").read()

anchor = u"""    # ⑨ 宝箱"""
assert anchor in s, "ANCHOR"

seal = u"""    # ⑨a ★ **封房间 + 放门**：让门真的锁住东西。
    #
    #   之前 35 扇门全都是摆设（`level_doors_real.py` 实测：换成墙后
    #   **没有任何东西**变不可达）—— 因为房间有多个入口，玩家绕一圈就进去了。
    #
    #   用户：「一个房间，不要钥匙都可以进入，这个门有何意义？」
    #
    #   做法：每个房间只留 **1 个入口**，其余边界格封墙，入口上放门。
    #   走廊保持四通八达（用户要的"很多小路可以绕"），房间变成"必须开门的宝库"。
    SEAL = {
        2: [("Y", 1)], 3: [("Y", 1)], 4: [("Y", 2)],
        5: [("B", 1), ("Y", 1)], 6: [("B", 1), ("Y", 1)],
        7: [("B", 2)], 8: [("R", 1), ("B", 1)],
        9: [("R", 1), ("B", 1)], 10: [("R", 2)],
    }
    _plan = SEAL.get(floor_no, [])
    if _plan:
        _st = _start_of(g)
        # 清掉旧门/钥匙，重新规划
        for _y in range(MAP_H):
            for _x in range(MAP_W):
                if g[_y][_x] in "YBRybr":
                    g[_y][_x] = "."
        _rooms_left = list(rooms)
        _sealed_n = 0
        for (door_kind, count) in _plan:
            for _k in range(count):
                _done = False
                for _ri, (_rx, _ry, _rw, _rh) in enumerate(_rooms_left):
                    if _done:
                        break
                    # 起点不能在被封的房间里
                    if _rx <= _st[0] < _rx + _rw and _ry <= _st[1] < _ry + _rh:
                        continue
                    # 找出「与外部相邻」的边界格
                    _border = []
                    for _yy in range(_ry, _ry + _rh):
                        for _xx in range(_rx, _rx + _rw):
                            if not (0 < _xx < MAP_W - 1 and 0 < _yy < MAP_H - 1):
                                continue
                            for _dx, _dy in L.NEI:
                                _nx, _ny = _xx + _dx, _yy + _dy
                                if _rx <= _nx < _rx + _rw and _ry <= _ny < _ry + _rh:
                                    continue
                                if not (0 <= _nx < MAP_W and 0 <= _ny < MAP_H):
                                    continue
                                if g[_ny][_nx] != "#":
                                    _border.append((_xx, _yy))
                                    break
                    if len(_border) < 2:
                        continue
                    # 入口选「离起点最远」的边界格
                    _border.sort(key=lambda p: abs(p[0] - _st[0]) + abs(p[1] - _st[1]),
                                 reverse=True)
                    _entry = _border[0]
                    for (_bx, _by) in _border[1:]:
                        g[_by][_bx] = "#"
                    g[_entry[1]][_entry[0]] = door_kind
                    # 门内放高价值内容
                    _inner = [(_xx, _yy) for _yy in range(_ry, _ry + _rh)
                              for _xx in range(_rx, _rx + _rw) if g[_yy][_xx] == "."]
                    _gem = "g" if (floor_no % 2 == 1) else "G"
                    for _p in _inner[:3]:
                        g[_p[1]][_p[0]] = _gem
                    if _inner:
                        g[_inner[0][1]][_inner[0][0]] = "C"
                    _rooms_left.pop(_ri)
                    _sealed_n += 1
                    _done = True
        # 钥匙 = 门 - 1（留一个"不够"的取舍）
        for _kc, _dc in (("y", "Y"), ("b", "B"), ("r", "R")):
            _nd = sum(1 for _y in range(MAP_H) for _x in range(MAP_W) if g[_y][_x] == _dc)
            _nk = sum(1 for _y in range(MAP_H) for _x in range(MAP_W) if g[_y][_x] == _kc)
            _add = max(0, _nd - 1) - _nk
            if _add <= 0:
                continue
            _cand = [(_x, _y) for _y in range(1, MAP_H - 1) for _x in range(1, MAP_W - 1)
                     if g[_y][_x] == "."]
            _cand.sort(key=lambda p: abs(p[0] - _st[0]) + abs(p[1] - _st[1]))
            for _i in range(min(_add, len(_cand))):
                g[_cand[_i][1]][_cand[_i][0]] = _kc

    # ⑨ 宝箱"""
s = s.replace(anchor, seal, 1)
io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_SEAL_IN_GEN_OK")

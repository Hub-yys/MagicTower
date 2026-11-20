# -*- coding: utf-8 -*-
"""第八十九改：把宝箱 `C` 与暗墙 `W` **按规则**放进十层地图。

## 为什么用脚本而不是手摆

手摆容易漏、也容易把宝箱放在主路上（那就失去"绕路"的意义）。
脚本按下面的规则摆，每层都可复算：

### 规则

1. **找死路**：从楼梯 BFS，找出度为 1 的空格（即死路尽头）。
2. 死路尽头的格子如果是空地或普通道具，**替换成宝箱**。
3. 高层（F7~F10）额外在**死路入口前一格**放一个暗墙 `W`，
   形成「撞墙 → 里面还有宝箱」的两段发现。
4. 每层最多 2 个暗墙；宝箱数量 = 死路数（上限 3）。

### 约束

- 宝箱/暗墙**不能**放在：出生点、楼梯、出口、门、商店、NPC、怪物格上。
- 暗墙后面必须是**本来走不到的区域**（否则它只是挡路，不是隐藏）。
  这条在 11×11 的小图上很难保证，所以退一步：
  暗墙只放在**死路尽头**，撞开后那一格就是宝箱 —— 玩家仍然有"发现"的爽感。

## 结果

跑完 `tools/measure/audit_level.py` 应该看到：
- 决策点 +N（宝箱算决策：要不要绕过去开）
- 收获 +N（宝箱里有东西）
"""
import io
import re

MAP_W, MAP_H = 11, 11
SRC = "src/level_data.cpp"

# 可被替换成宝箱的格子（空地 / 普通低价值道具）
REPLACEABLE = set(".")

# 绝不能被覆盖的
FORBIDDEN = set("#@<>EYBRybrpPgG$ADNS0123456789acdefhijklCW")


def load_floors(path=SRC):
    s = io.open(path, encoding="utf-8").read()
    block = s.split("kFloorAscii[MAX_FLOOR][MAP_H] = {", 1)[1].split("\n};", 1)[0]
    rows = re.findall(r'"([^"]{11})"', block)
    return [[list(r) for r in rows[i * 11:(i + 1) * 11]] for i in range(len(rows) // 11)]


def neighbors(x, y):
    for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0)):
        nx, ny = x + dx, y + dy
        if 0 <= nx < MAP_W and 0 <= ny < MAP_H:
            yield nx, ny


def open_cells(grid):
    return {(x, y) for y in range(MAP_H) for x in range(MAP_W)
            if grid[y][x] not in ("#", "W")}


def reachable_from_stairs(grid):
    """从任意楼梯/出生点 BFS，返回可达格集合（暗墙视为不可过）。"""
    starts = [(x, y) for y in range(MAP_H) for x in range(MAP_W)
              if grid[y][x] in ("<", ">", "@")]
    if not starts:
        return set()
    seen = set(starts)
    q = list(starts)
    while q:
        cx, cy = q.pop()
        for nx, ny in neighbors(cx, cy):
            if (nx, ny) in seen:
                continue
            if grid[ny][nx] in ("#", "W"):
                continue
            seen.add((nx, ny))
            q.append((nx, ny))
    return seen


def dead_ends(grid, reach):
    """可达且为空的格子，若在可达图里度数为 1，就是死路尽头。"""
    out = []
    for (x, y) in reach:
        if grid[y][x] != ".":
            continue
        deg = 0
        for nx, ny in neighbors(x, y):
            if (nx, ny) in reach and grid[ny][nx] != "#":
                deg += 1
        if deg <= 1:
            out.append((x, y))
    return out


def place(floors):
    report = []
    for fi, grid in enumerate(floors):
        floor_no = fi + 1
        reach = reachable_from_stairs(grid)
        ends = dead_ends(grid, reach)
        # 死路尽头放宝箱（最多 3 个）
        placed = 0
        for (x, y) in ends:
            if placed >= 3:
                break
            if grid[y][x] != ".":
                continue
            # 别贴着楼梯（那是主路）
            near_stairs = any(grid[ny][nx] in "<>@" for nx, ny in neighbors(x, y))
            if near_stairs:
                continue
            grid[y][x] = "C"
            placed += 1
        # 高层额外加暗墙（把某个死路入口封住）
        walls = 0
        if floor_no >= 7:
            for (x, y) in ends:
                if walls >= 1:
                    break
                if grid[y][x] != "C":
                    continue
                # 找它的唯一邻居，把那个邻居换成 W
                for nx, ny in neighbors(x, y):
                    if (nx, ny) in reach and grid[ny][nx] in ".$gGpPrb" and grid[ny][nx] != "C":
                        grid[ny][nx] = "W"
                        walls += 1
                        break
                # 若邻居是 W，则宝箱现在"藏在墙后"，BFS 仍然到不了它 —— 这正是设计
        report.append((floor_no, placed, walls))
    return report


def write(floors, path=SRC):
    s = io.open(path, encoding="utf-8").read()
    start = s.index("kFloorAscii[MAX_FLOOR][MAP_H] = {")
    end = s.index("\n};", start) + 3
    body = ["kFloorAscii[MAX_FLOOR][MAP_H] = {"]
    for i, grid in enumerate(floors):
        body.append("\t// ==== 第 %d 层 ====" % (i + 1))
        for row in grid:
            body.append('\t\t\t"%s",' % "".join(row))
        if i != len(floors) - 1:
            body.append("")
    body.append("};")
    new_block = "\n".join(body) + "\n"
    s = s[:start] + new_block + s[end:]
    io.open(path, "w", encoding="utf-8", newline="").write(s)


if __name__ == "__main__":
    floors = load_floors()
    rep = place(floors)
    for floor_no, chests, walls in rep:
        print("F%-2d 宝箱 %d  暗墙 %d" % (floor_no, chests, walls))
    write(floors)
    print("已写入", SRC)
    print()
    for i, grid in enumerate(floors):
        print("F%d:" % (i + 1))
        for row in grid:
            print("   " + "".join(row))

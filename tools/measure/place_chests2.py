# -*- coding: utf-8 -*-
"""第八十九改（重做）：按「离楼梯最远」放宝箱，而不是「度数=1 的死路」。

## 为什么改判据

第一版按「可达图里度数为 1」找死路尽头 —— 实测只有 F8/F9 各找到几个，
其余 8 层一个都没有。

原因：这张 11×11 的图**没有真正的死路**。`verify_map_playability` 早就报过
「死胡同 0~3」，说明布局本身就是连通的环形/网格，不存在"走进去出不来"的格子。

## 新判据：**绕路成本**

对每个可达空地算 BFS 距离：
- `d_start` = 从楼梯/出生点出发的距离
- 若某格 `d_start` 明显大于"到它的直线距离"，说明它需要绕路

更简单也更稳的判据：**取 d_start 最大的几个格子**（离主路最远）。
它们就是"玩家要专门跑一趟才拿得到"的位置 —— 正是该放宝箱的地方。

## 摆放

1. 每层取 `d_start` 最大的 N 个空地（N = 1~3，按层数递增）；
2. 但排除：楼梯周围 1 格内（那是主路）、怪物格、门后。
3. 高层（F7~F10）在这些宝箱的**唯一入口**上放一个暗墙 `W`。

## 结果预期

- 宝箱：每层 1~3 个（共 ~18 个）
- 暗墙：F7~F10 各 1 个（共 4 个）
"""
import io
import re
from collections import deque

MAP_W, MAP_H = 11, 11
SRC = "src/level_data.cpp"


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


def bfs_dist(grid):
    """从楼梯/出生点 BFS，返回 {(x,y): dist}。墙与暗墙视为不可过。"""
    starts = [(x, y) for y in range(MAP_H) for x in range(MAP_W)
              if grid[y][x] in ("<", ">", "@")]
    dist = {p: 0 for p in starts}
    q = deque(starts)
    while q:
        cx, cy = q.popleft()
        for nx, ny in neighbors(cx, cy):
            if (nx, ny) in dist:
                continue
            if grid[ny][nx] in ("#", "W"):
                continue
            dist[(nx, ny)] = dist[(cx, cy)] + 1
            q.append((nx, ny))
    return dist


def place(floors):
    report = []
    for fi, grid in enumerate(floors):
        floor_no = fi + 1
        dist = bfs_dist(grid)
        # 候选：可达空地，且不在楼梯/出口/NPC/商店旁边
        cand = []
        for (x, y), d in dist.items():
            if grid[y][x] != ".":
                continue
            if any(grid[ny][nx] in "<>@E" for nx, ny in neighbors(x, y)):
                continue
            cand.append((d, x, y))
        cand.sort(reverse=True)
        want = 1 if floor_no <= 3 else (2 if floor_no <= 6 else 3)
        placed = []
        for d, x, y in cand:
            if len(placed) >= want:
                break
            # 别和已放的位置挤在一起
            if any(abs(x - px) + abs(y - py) <= 2 for px, py in placed):
                continue
            grid[y][x] = "C"
            placed.append((x, y))

        # 高层：在宝箱的唯一入口放暗墙
        walls = 0
        if floor_no >= 7 and placed:
            px, py = placed[0]
            # 找一个贴着它的通路格（不是别的宝箱）
            for nx, ny in neighbors(px, py):
                if grid[ny][nx] == "." and dist.get((nx, ny), 99) < dist.get((px, py), 0):
                    grid[ny][nx] = "W"
                    walls = 1
                    break
        report.append((floor_no, len(placed), walls))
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
    s = s[:start] + "\n".join(body) + "\n" + s[end:]
    io.open(path, "w", encoding="utf-8", newline="").write(s)


if __name__ == "__main__":
    floors = load_floors()
    rep = place(floors)
    total_c = total_w = 0
    for floor_no, chests, walls in rep:
        total_c += chests
        total_w += walls
        print("F%-2d 宝箱 %d  暗墙 %d" % (floor_no, chests, walls))
    write(floors)
    print("合计：宝箱 %d，暗墙 %d" % (total_c, total_w))
    print("已写入", SRC)

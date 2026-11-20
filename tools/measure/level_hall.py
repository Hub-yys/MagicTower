# -*- coding: utf-8 -*-
"""第一百五十五改：**开阔大厅 + 挂在上面的房间** —— 唯一能同时满足的形态。

## 参数搜索的结论

16 组格栅参数，决策点全部只有 **12~16**（要求 ≥25）：

```
vcols=[1,4,7,9] hrows=[2,5,8] → 可达 51 决策 12
vcols=[1,3,6,9] hrows=[2,4,6,8] → 可达 56 决策 16
...全部一样
```

## 为什么格栅出不了决策点

「决策点 = 四邻敞开数 ≥3 的格」。在 1 格宽的格栅走廊里：
- 直线段的格只有 2 个邻居（前后）；
- 交叉口有 4 个，但交叉口数量 = 列数×行数，最多 9~16 个。

**格子结构的天花板就在这。**

## 只有"开阔大厅"能出决策点

一块 3×3 的空地，中心格有 4 个邻居、边格有 3 个 —— 一个 3×3 就贡献 9 个决策点。

最初的 v29 地图（可达 70 / 决策 55）就是**大部分是开阔区**。

## 但开阔区不能放门

门要有意义必须挡在唯一通路上；开阔区四通八达，没有唯一通路。

## 解法：**大厅 + 悬挂房间**

```
┌─────────────────────┐
│  开阔大厅（4×4）      │  ← 贡献决策点，随处可绕
│                     │
├──┬──────────────┬───┤
│门│              │门 │  ← 房间挂在大厅边上
│房│   走廊连接    │房 │
│间│              │间 │
└──┴──────────────┴───┘
```

- **大厅**：3×4 ~ 4×4 全空 → 决策点充足
- **房间**：2×2 ~ 3×2，挂在**大厅的边缘**，只有 1 个入口 → 门有意义
- 房间不参与"大厅的连通性"，所以不影响决策点

## 本轮：先搜出能达标的"大厅 + 房间"配置

关键约束：
1. 大厅面积够大（决策点 ≥25）；
2. 房间的入口在大厅边上，门后 ≥2 件东西；
3. 房间不能把大厅切碎（入口是唯一连接）。
"""
import itertools

MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))
VALUABLE = set("gG$pPADC") | set("ybr") | set("0123456789") | set("acdefhijkl")


def make(hall, rooms, corridors):
    """hall: (x0,y0,w,h)  大厅；rooms: [(x0,y0,w,h,door,door_side)]；corridors: [(x0,y0,x1,y1)]"""
    g = [["#" for _ in range(MAP_W)] for _ in range(MAP_H)]
    hx, hy, hw, hh = hall
    for dy in range(hh):
        for dx in range(hw):
            if 0 < hx + dx < MAP_W - 1 and 0 < hy + dy < MAP_H - 1:
                g[hy + dy][hx + dx] = "."
    # 走廊（1 格宽）
    for (x0, y0, x1, y1) in corridors:
        for x in range(min(x0, x1), max(x0, x1) + 1):
            if 0 < x < MAP_W - 1 and 0 < y0 < MAP_H - 1:
                g[y0][x] = "."
        for y in range(min(y0, y1), max(y0, y1) + 1):
            if 0 < x1 < MAP_W - 1 and 0 < y < MAP_H - 1:
                g[y][x1] = "."
    out = []
    for (rx, ry, rw, rh, door, side) in rooms:
        for dy in range(rh):
            for dx in range(rw):
                if 0 < rx + dx < MAP_W - 1 and 0 < ry + dy < MAP_H - 1:
                    g[ry + dy][rx + dx] = "."
        # 入口：side 指向大厅方向的那条边
        border = []
        for dy in range(rh):
            for dx in range(rw):
                cx, cy = rx + dx, ry + dy
                for ddx, ddy in NEI:
                    nx, ny = cx + ddx, cy + ddy
                    if rx <= nx < rx + rw and ry <= ny < ry + rh:
                        continue
                    if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                        continue
                    if g[ny][nx] == ".":
                        border.append((cx, cy))
                        break
        border = list(dict.fromkeys(border))
        if not border:
            return None
        entry = border[0]
        for b in border[1:]:
            g[b[1]][b[0]] = "#"
        g[entry[1]][entry[0]] = door
        out.append((rx, ry, rw, rh, entry))
    return g, out


def analyze(g):
    st = None
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] in "@>":
                st = (x, y)
                break
        if st:
            break
    if st is None:
        return 0, 0
    seen = {st}
    q = [st]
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
    dec = 0
    for (x, y) in seen:
        n = sum(1 for dx, dy in NEI
                if 0 <= x + dx < MAP_W and 0 <= y + dy < MAP_H and g[y + dy][x + dx] != "#")
        if n >= 3:
            dec += 1
    return len(seen), dec


if __name__ == "__main__":
    # 大厅 + 左右两个房间 + 走廊
    print("=== 大厅 + 悬挂房间 组合搜索 ===")
    for hw, hh in [(4, 4), (4, 5), (5, 4), (5, 5), (5, 6), (6, 5)]:
        for hx, hy in [(1, 1), (1, 3), (3, 1), (2, 2)]:
            if hx + hw > 10 or hy + hh > 10:
                continue
            g, rooms = make(
                (hx, hy, hw, hh),
                [],
                [(hx, hy + hh, hx, 9)],   # 大厅底部接一条竖走廊到 (hx,9)
            )
            if g is None:
                continue
            g[9][1] = "@"
            for x in range(MAP_W - 2, 0, -1):
                if g[1][x] == ".":
                    g[1][x] = "<"
                    break
            r, dec = analyze(g)
            print("  大厅(%d,%d) %dx%d → 可达 %d 决策 %d %s" % (
                hx, hy, hw, hh, r, dec, "✓" if r >= 50 and dec >= 25 else ""))

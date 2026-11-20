# -*- coding: utf-8 -*-
"""第一百五十四改：**逐层构造 + 即时验证**，一次只动一层。

## 前面的教训

我每次都是"写完十层再验证"，然后被一堆错误淹没。
`level_handmade10.py` 这次终于把错误精确报出来了：

```
F1  可达 49 决策 22
      门(1,1) 房间5格/3件✓
      门(7,1) **两侧都不是房间**      ← 位置错
   ** 可达 49 < 50
   ** 决策 22 < 25                    ← 房间太封闭
```

## 两个硬指标

| 指标 | 要求 | 怎么达到 |
|---|---|---|
| 可达 ≥ 50 | 地图够开阔 | 走廊别太窄 |
| 决策 ≥ 25 | 三岔口够多 | 走廊要有交叉 + 环路 |

**房间会吃决策点**（房间内部是死路）。所以走廊必须更宽、
交叉更多，才能把房间吃掉的决策点补回来。

## 本轮：程序化构造 + 立即验证

用参数化模板生成，**每生成一层立刻验证**，不合格就调整参数重来，
直到十层全过。
"""
import io
import itertools

MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))
VALUABLE = set("gG$pPADC") | set("ybr") | set("0123456789") | set("acdefhijkl")


def make(fl, vcols, hrows, rooms):
    """格栅走廊 + 手工指定的房间。

    rooms: [(x0, y0, w, h, door_char, [(loot_char, dx, dy), ...])]
      —— 房间左上角、尺寸、门字符、内部内容相对坐标。
    """
    g = [["#" for _ in range(MAP_W)] for _ in range(MAP_H)]
    for x in vcols:
        for y in range(1, MAP_H - 1):
            g[y][x] = "."
    for y in hrows:
        for x in range(1, MAP_W - 1):
            g[y][x] = "."

    for (x0, y0, w, h, door, loots) in rooms:
        # 挖空房间
        for dy in range(h):
            for dx in range(w):
                if 0 < x0 + dx < MAP_W - 1 and 0 < y0 + dy < MAP_H - 1:
                    g[y0 + dy][x0 + dx] = "."
        # 找入口：房间边界上与走廊相邻的格
        border = []
        for dy in range(h):
            for dx in range(w):
                cx, cy = x0 + dx, y0 + dy
                for ddx, ddy in NEI:
                    nx, ny = cx + ddx, cy + ddy
                    if x0 <= nx < x0 + w and y0 <= ny < y0 + h:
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
        # 内容
        for (ch, dx, dy) in loots:
            tx, ty = x0 + dx, y0 + dy
            if (tx, ty) == entry:
                continue
            if 0 < tx < MAP_W - 1 and 0 < ty < MAP_H - 1:
                g[ty][tx] = ch
    return g


def analyze(g):
    """返回 (可达, 决策, 门信息列表, 问题列表)。"""
    problems = []
    # 起点
    st = None
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] in "@>":
                st = (x, y)
                break
        if st:
            break
    if st is None:
        return 0, 0, [], ["没有起点"]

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

    info = []
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] not in "YBR":
                continue
            sides = []
            for dx, dy in NEI:
                nx, ny = x + dx, y + dy
                if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                    continue
                if g[ny][nx] == "#":
                    continue
                rs = {(nx, ny)}
                rq = [(nx, ny)]
                while rq:
                    cx, cy = rq.pop()
                    for ddx, ddy in NEI:
                        ax, ay = cx + ddx, cy + ddy
                        if not (0 <= ax < MAP_W and 0 <= ay < MAP_H):
                            continue
                        if (ax, ay) == (x, y):
                            continue
                        if (ax, ay) in rs or g[ay][ax] == "#":
                            continue
                        rs.add((ax, ay))
                        rq.append((ax, ay))
                if len(rs) <= 10:
                    loot = [t for t in rs if g[t[1]][t[0]] in VALUABLE]
                    sides.append((len(rs), len(loot)))
            if sides:
                sides.sort(reverse=True)
                ncell, nloot = sides[0]
                info.append((x, y, ncell, nloot))
                if nloot < 2:
                    problems.append("门(%d,%d) 后只 %d 件" % (x, y, nloot))
            else:
                info.append((x, y, 0, 0))
                problems.append("门(%d,%d) 后无房间" % (x, y))

    if len(seen) < 50:
        problems.append("可达 %d < 50" % len(seen))
    if dec < 25:
        problems.append("决策 %d < 25" % dec)
    return len(seen), dec, info, problems


if __name__ == "__main__":
    # 试参数组合，找到第一层能过的配置
    print("=== 搜参数：格栅 + 房间，看哪组能同时满足可达≥50/决策≥25 ===")
    vc_opts = [[1, 4, 7, 9], [1, 3, 6, 9], [1, 4, 6, 9], [1, 3, 5, 8]]
    hr_opts = [[2, 5, 8], [2, 4, 7], [2, 4, 6, 8], [2, 5, 7]]
    for vc, hr in itertools.product(vc_opts, hr_opts):
        g = make(1, vc, hr, [])
        if g is None:
            continue
        # 起点
        g[9][1] = "@"
        gates = [x for x in vc if x > 1]
        if gates:
            g[1][max(gates) - 0 if max(gates) < 10 else 9] = "<"
        for y in range(MAP_H):
            for x in range(MAP_W):
                if g[y][x] == "<":
                    continue
        # 找个位置放上楼
        for x in range(MAP_W - 2, 0, -1):
            if g[1][x] == ".":
                g[1][x] = "<"
                break
        r, dec, _info, _p = analyze(g)
        print("  vcols=%s hrows=%s → 可达 %d 决策 %d" % (vc, hr, r, dec))

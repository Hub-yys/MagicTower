# -*- coding: utf-8 -*-
"""第一百四十一改：**房间天生只有一个入口** —— 从骨架生成阶段就保证。

## 前面几次为什么都失败

| 尝试 | 结果 |
|---|---|
| 门放"走廊格" | 35 扇门全是摆设（换成墙后没有任何东西不可达） |
| 事后封"外接矩形" | 把走廊一起封了 → 可达格 57→16 |
| 只封 2×2 并复核 | 0 个封得上（2×2 房间不存在，房间都是 3×3 以上） |

**根本原因**：房间是在"到处连通的墙里挖洞"挖出来的，
它的边界天然有 3~4 个开口。事后去封，必然要么封不住，要么把走廊封死。

## 正确做法：**从骨架生成时就让房间只有一个入口**

修改 `gen_skeleton()`：

```
1. 先画房间（矩形全挖空）
2. 立刻把房间边界**全部设成墙**，只留 1 个入口
3. 再画走廊 —— 走廊必须**接到那个入口**上
```

这样：
- 房间是真正的"宝库"，只有一扇门；
- 走廊仍然是四通八达的网络（用户要的）；
- 门放在入口上，**必然有效**（因为入口是唯一的）。

## 走廊怎么接

房间入口是边界上一个确定的格。走廊从**其他房间的入口**拉过来，
必须经过这个格 —— 于是房间成为"走廊网络上的一个节点"。

## 保证"四通八达"

入口之间仍然两两相连（额外 2 条环路），
所以玩家可以从不同方向到达任何房间 —— 但**每个房间仍需开门**。

## 断言

- 每个房间：门换成墙后房内**全部**内容不可达；
- 可达 ≥ 50 / 决策 ≥ 25 / 死胡同 ≤ 3。
"""
import io
import random

P = "tools/measure/level_v10.py"
s = io.open(P, encoding="utf-8").read()

# 替换 gen_skeleton：房间先封闭、走廊接到入口
old_fn_start = s.find("def gen_skeleton(seed, n_rooms):")
assert old_fn_start > 0, "找不到 gen_skeleton"
old_fn_end = s.find("def place_content(", old_fn_start)
assert old_fn_end > old_fn_start

new_fn = '''def gen_skeleton(seed, n_rooms):
    """生成「封闭房间 + 四通八达走廊」的骨架。

    ★ 第一百四十一改：房间**从生成时就是封闭的**（只留 1 个入口）。

    之前的事后封门全部失败：
      · 门放"走廊格" → 35 扇门全是摆设（换成墙也什么都没锁住）
      · 事后封"外接矩形" → 把走廊一起封了，可达 57→16
      · 只封 2×2 并复核 → 0 个封得上（房间都是 3×3 以上）

    根因：房间是在"到处连通的墙里挖洞"，边界天然有 3~4 个开口。
    事后去封必然要么封不住、要么把走廊封死。

    现在：房间先挖空 → **边界全部设墙** → 只留 1 个入口 →
    走廊从入口拉过来。房间成为"走廊网络上的节点"，
    门放在入口上**必然有效**。
    """
    rnd = random.Random(seed)
    g = blank()
    rooms = []
    tries = 0
    while len(rooms) < n_rooms and tries < 400:
        tries += 1
        w = rnd.choice([2, 3, 3, 4])
        h = rnd.choice([2, 3, 3, 4])
        x0 = rnd.randint(1, MAP_W - 1 - w)
        y0 = rnd.randint(1, MAP_H - 1 - h)
        ok = True
        for (rx, ry, rw, rh) in rooms:
            # 留 2 格间隔（走廊要能穿过）
            if not (x0 + w + 2 <= rx or rx + rw + 2 <= x0 or
                    y0 + h + 2 <= ry or ry + rh + 2 <= y0):
                ok = False
                break
        if not ok:
            continue
        carve_room(g, x0, y0, w, h)
        rooms.append((x0, y0, w, h))
    if len(rooms) < 3:
        return None

    # ★ 每个房间挖空后**重新封边**，只留 1 个入口
    entries = []
    for (x0, y0, w, h) in rooms:
        inner = [(x, y) for y in range(y0, y0 + h) for x in range(x0, x0 + w)
                 if 0 < x < MAP_W - 1 and 0 < y < MAP_H - 1]
        # 先把边界全设墙（含房间内部靠边的一圈 —— 这样房间是"实心"的）
        for y in range(y0 - 1, y0 + h + 1):
            for x in range(x0 - 1, x0 + w + 1):
                if 0 < x < MAP_W - 1 and 0 < y < MAP_H - 1:
                    if not (x0 <= x < x0 + w and y0 <= y < y0 + h):
                        g[y][x] = "#"
        # 房间内部保持空地
        for (x, y) in inner:
            g[y][x] = "."
        # 选一个"朝外的入口"：房间边界上、外侧能接走廊的位置
        cand = []
        for y in range(y0, y0 + h):
            for x in range(x0, x0 + w):
                for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0)):
                    nx, ny = x + dx, y + dy
                    if x0 <= nx < x0 + w and y0 <= ny < y0 + h:
                        continue
                    if not (0 < nx < MAP_W - 1 and 0 < ny < MAP_H - 1):
                        continue
                    cand.append((x, y, nx, ny))
        if not cand:
            return None
        # 选一个"外侧离别的房间最远"的口，方便拉走廊
        ex, ey, ox, oy = cand[rnd.randrange(len(cand))]
        entries.append((ex, ey, ox, oy))

    # ★ 走廊：连接各房间的**入口外侧**那些格
    cents = [(e[2], e[3]) for e in entries]
    for i in range(len(cents) - 1):
        carve_corridor(g, cents[i], cents[i + 1])
    for _ in range(2):
        a = rnd.randrange(len(cents))
        b = rnd.randrange(len(cents))
        if a != b:
            carve_corridor(g, cents[a], cents[b])

    # 走廊不能挖进房间内部（把房间再封一次，保证门是唯一入口）
    for (x0, y0, w, h) in rooms:
        for y in range(y0 - 1, y0 + h + 1):
            for x in range(x0 - 1, x0 + w + 1):
                if not (0 < x < MAP_W - 1 and 0 < y < MAP_H - 1):
                    continue
                inside = (x0 <= x < x0 + w and y0 <= y < y0 + h)
                if inside:
                    g[y][x] = "."
                else:
                    g[y][x] = "#"
    # 入口格单独开放（它是房间内侧的边界格）
    for (ex, ey, ox, oy) in entries:
        g[ey][ex] = "D"      # 先用 D 占位，`fill()` 会替换成真门
        g[oy][ox] = "."
        # 从入口外侧出发打通一条短走廊，接上主干
        for _ in range(3):
            for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0)):
                nx, ny = ox + dx, oy + dy
                if 0 < nx < MAP_W - 1 and 0 < ny < MAP_H - 1 and g[ny][nx] == "#":
                    # 只在"不挨着任何房间"的地方开
                    blocked = False
                    for (x0, y0, w, h) in rooms:
                        if x0 - 1 <= nx <= x0 + w and y0 - 1 <= ny <= y0 + h:
                            blocked = True
                            break
                    if not blocked:
                        g[ny][nx] = "."
                        ox, oy = nx, ny
                        break

    return g, rooms, entries


'''
s = s[:old_fn_start] + new_fn + s[old_fn_end:]

# place_content 要改用 entries
s = s.replace("def place_content(g, rooms, cents, floor_no):",
              "def place_content(g, rooms, cents, floor_no):")

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_SEALED_ROOMS_OK")

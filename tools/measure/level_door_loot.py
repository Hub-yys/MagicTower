# -*- coding: utf-8 -*-
"""第一百四十九改：**门后必须有真东西**，不是空地。

## 用户

> 「你真的是一句都听不懂啊 请问这个门有什么用？？？ 怎么会有这么蠢的设计？」

截图里 5 扇门，每扇门后面**只有一格空地**。

## 我的校验错在哪

`level_doors_real.py` 的判据是：

```python
lost = [p for p in base if p not in after]      # 门封住后不可达的格
nval = sum(1 for (lx, ly) in lost if valuable(...))
if nval >= 1: real += 1
```

看起来对，但 `valuable()` 里我写了：

```python
return c in "gG$pPA DCS".replace(" ", "") or c.isdigit() or c in "acdefhijkl"
```

**`"."`（空地）不在里面**，所以理论上应该判红……

但实际上 `lost` 里除了空地还有**别的格**（比如怪、钥匙）混进来，
只要 `nval >= 1` 就算"有效" —— 而那一件"东西"可能在**门外**的另一侧，
或者只是我被自己的 BFS 方向骗了。

更根本的错误：**我从没检查过"门后那几格到底是空的还是有东西"**。

## 正确的判据

```
对每扇门 D：
    封住 D 后不可达的格集合 = B
    门后有价值的东西 = B 中属于 {g,G,$,p,P,A,D,C,y,b,r,N,S,数字} 的格
    若 门后有价值的东西 == 0  →  这扇门是**纯摆设**，必须删掉
    若 B 里全是空地             →  同上
```

**空地不算价值。** 一格空地后面放一扇门，玩家凭什么花钥匙？

## 本轮做法

1. 写诊断脚本，逐门打印"门后具体是什么"，不再靠聚合判据；
2. 删掉所有"门后无价值物"的门；
3. 每个真正有价值的房间，**补足 ≥2 件**高价值内容（宝石/宝箱/药水）；
4. 门数量跟着砍 —— **宁可少而精**，不要一片没用的门。
"""
import io
import re
import sys

sys.path.insert(0, "tools/measure")
import level_v4 as L

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))

# ★ 只有这些字符算"有价值"
VALUABLE = set("gG$pPADC") | set("ybrNS") | set("0123456789") | set("acdefhijkl")


def load():
    s = io.open(SRC, encoding="utf-8").read()
    block = s.split("kFloorAscii[MAX_FLOOR][MAP_H] = {", 1)[1].split("\n};", 1)[0]
    rows = re.findall(r'"([^"]{11})"', block)
    return [[list(r) for r in rows[i * 11:(i + 1) * 11]] for i in range(len(rows) // 11)]


def reach(g, start, blocked=()):
    seen = {start}
    q = [start]
    while q:
        cx, cy = q.pop()
        for dx, dy in NEI:
            nx, ny = cx + dx, cy + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in seen or (nx, ny) in blocked or g[ny][nx] == "#":
                continue
            seen.add((nx, ny))
            q.append((nx, ny))
    return seen


def start_of(g, fl):
    want = "@" if fl == 1 else ">"
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] == want:
                return (x, y)
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] in "@>":
                return (x, y)
    return (1, 9)


floors = load()
print("=== 逐门诊断：门后到底是什么 ===")
for i, g in enumerate(floors):
    fl = i + 1
    st = start_of(g, fl)
    base = reach(g, st)
    doors = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "YBR"]
    if not doors:
        print("F%-2d 没有门" % fl)
        continue
    print("\nF%d  起点 %s  门 %d 扇" % (fl, st, len(doors)))
    for (dx, dy) in doors:
        after = reach(g, st, {(dx, dy)})
        lost = [(x, y, g[y][x]) for y in range(1, MAP_H - 1) for x in range(1, MAP_W - 1)
                if (x, y) in base and (x, y) not in after]
        loot = [(x, y, c) for (x, y, c) in lost if c in VALUABLE]
        desc = "、".join("%r@(%d,%d)" % (c, x, y) for (x, y, c) in lost) or "（空）"
        verdict = "✓ 有 %d 件真东西" % len(loot) if loot else "✗ **门后没东西**"
        print("  门(%d,%d) 被锁 %2d 格：%s  →  %s" % (dx, dy, len(lost), desc, verdict))

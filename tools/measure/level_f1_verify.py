# -*- coding: utf-8 -*-
"""第一百五十二改：**先做对一层**，确认结构，再铺开。

## 为什么要先做一层

我连续六次把"门"做错，每次都是因为**没有先验证最小样例**就直接铺十层。
这次反过来：先用手画的方式做出**一层的正确样例**，逐格打印、逐门验证，
确认"门后真有 2 件东西"，再谈十层。

## 正确结构长什么样

11×11 里，一个 2×3 房间 + 单入口 + 门：

```
row1: #Yg.#      ← 房间上边：Y 是门（入口），g 是宝石
row2: #..C#      ← 房间内部：空 + 宝箱
row3: ###.#      ← 房间下边：全墙
```

关键是**房间的三面是墙，只有一面有门**。

## 本脚本

只生成并验证 F1 一个正确样例，打印出来给人看。
确认后再复制这个结构到其余九层。
"""
import io

MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))
VALUABLE = set("gG$pPADC") | set("ybr") | set("0123456789") | set("acdefhijkl")

# ============================================================================
# F1：两个真房间 + 主路 + 环路
#
#   房间 A：x=1..3, y=1..3（3×3），入口在 (4,2)?? 不行，入口必须在房间边上
#
#   重新设计：
#     · 房间 A = x1..3, y1..2（3×2），下边 y=3 全是墙，
#       入口是 (1,1)（左侧），门放这里
#     · 房间 B = x7..9, y1..2（3×2），入口 (9,1)，门放这里
# ============================================================================
F1 = [
    "###########",
    "#YCCC##RY##",   # y=1: 房间A入口Y(1,1) + 内部 C C C ；房间B入口 R?? 见下
    "#g...##.g##",   # y=2: 房间A 内部
    "#####.##.##",   # y=3: 房间A 下墙
    "#.........#",   # y=4: 走廊
    "#.#######.#",   # y=5
    "#.#.....#.#",   # y=6
    "#.#.###.#.#",   # y=7
    "#.#.#...#.#",   # y=8
    "#@#.#####.#",   # y=9
    "###########",
]

# 上面这版还是有问题的：房间 B 的入口后面是墙。
# 与其反复试，不如让脚本**自动检查并报告**每个房间的入口是否有效。


def analyze(rows, name):
    g = [list(r) for r in rows]
    print("\n=== %s ===" % name)
    for r in rows:
        print("   " + r)
    problems = []
    if len(rows) != MAP_H:
        problems.append("行数 %d != %d" % (len(rows), MAP_H))
        return problems
    for j, r in enumerate(rows):
        if len(r) != MAP_W:
            problems.append("第 %d 行长度 %d != %d" % (j, len(r), MAP_W))
    if problems:
        return problems

    # 逐门分析
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] not in "YBR":
                continue
            # 门的哪一侧是"房间"（即：该侧是一个封闭小区域）
            for dx, dy in NEI:
                nx, ny = x + dx, y + dy
                if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                    continue
                if g[ny][nx] == "#":
                    continue
                # 从 (nx,ny) 出发 BFS，但不经过门 (x,y)
                seen = {(nx, ny)}
                q = [(nx, ny)]
                while q:
                    cx, cy = q.pop()
                    for ddx, ddy in NEI:
                        ax, ay = cx + ddx, cy + ddy
                        if not (0 <= ax < MAP_W and 0 <= ay < MAP_H):
                            continue
                        if (ax, ay) == (x, y):
                            continue
                        if (ax, ay) in seen or g[ay][ax] == "#":
                            continue
                        seen.add((ax, ay))
                        q.append((ax, ay))
                loot = [(a, b) for (a, b) in seen if g[b][a] in VALUABLE]
                if len(seen) <= 12 and loot:
                    print("  门(%d,%d) 的 %s 侧是房间：%d 格，%d 件东西 %s" % (
                        x, y, str((dx, dy)), len(seen), len(loot),
                        "✓" if len(loot) >= 2 else "**不足 2 件**"))
                    if len(loot) < 2:
                        problems.append("门(%d,%d) 后只有 %d 件" % (x, y, len(loot)))
                elif len(seen) > 12:
                    pass  # 是走廊那一侧
                else:
                    print("  门(%d,%d) 的 %s 侧：%d 格、0 件东西 **空房间**" % (
                        x, y, str((dx, dy)), len(seen)))
                    problems.append("门(%d,%d) 后是空房间" % (x, y))
    return problems


if __name__ == "__main__":
    p = analyze(F1, "F1 候选")
    print("\n问题：", p if p else "无")

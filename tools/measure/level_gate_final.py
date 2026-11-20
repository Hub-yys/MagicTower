# -*- coding: utf-8 -*-
"""第一百一十三改：**能做闸门的层做闸门，做不了的层靠钥匙门**。

## 计算结论（用 check_difficulty 的实测进层属性）

| 层 | 玩家进入时 | 45%~75% 血的档位 |
|---|---|---|
| F1 | 1000/10/10 | 无 |
| F2 | 910/20/15 | 无 |
| F3 | 982/42/62 | 无 |
| **F4** | 1242/114/69 | id3 鹅颈藤壶 67% |
| F5 | 1064/134/118 | 无 |
| F6 | 735/206/134 | 无 |
| F7 | 901/230/188 | 无 |
| F8 | 690/315/200 | 无 |
| **F9** | 758/376/252 | id7 螃蟹 72% |
| **F10** | 754/471/269 | id8 鲨鱼 68% / id7 螃蟹 48% |

**只有 3 层能找到"打得过但很痛"的档位。**

## 为什么

怪物表相邻档位的伤害跨度太大：F4 的 id3 是 67%，id4 直接跳到 300%。
`atk` 每加一颗红宝石只有 10 点，跨不过这种鸿沟。

不是因为怪物表不好 —— 它是按"每层一档、掉血 12~19%"标定的，
本来就不是为"闸门"设计的。**用 9 档怪做不出十层闸门**，这是结构限制。

## 所以本轮的分工

| 层 | 门槛类型 |
|---|---|
| F4, F9, F10 | **属性闸门**（打得过但很痛，值得绕） |
| 其余 7 层 | **钥匙门**（花资源过，不靠属性） |

这是方法论里"**可以有选择但是希望有取舍**"的两种实现，都是正当的。
关键是**每层至少有一个门槛**，而不是十层全平推。

## 具体做法

1. F4 / F9 / F10 的闸门怪统一成算出来的那档（放进主路独占格）。
2. 其余层：闸门位置改成**钥匙门**（同样放主路独占格），靠"要不要花这把钥匙"做取舍。
3. 备路始终保持"只有门、没有怪"。

## 断言

- 每层：主路独占格上有**闸门怪或门**至少一个；
- 备路独占格上有**门**；
- `check_difficulty` 必须 `VERDICT=OK`（能通关）。
"""
import io
import re
from collections import deque

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11

# 算出来的闸门层与档位（None = 该层不做属性闸门，改用钥匙门）
GATE_TIER = {4: 3, 9: 7, 10: 8}      # 层 -> monster id


def load():
    s = io.open(SRC, encoding="utf-8").read()
    block = s.split("kFloorAscii[MAX_FLOOR][MAP_H] = {", 1)[1].split("\n};", 1)[0]
    rows = re.findall(r'"([^"]{11})"', block)
    return [[list(r) for r in rows[i * 11:(i + 1) * 11]] for i in range(len(rows) // 11)]


def write(floors):
    s = io.open(SRC, encoding="utf-8").read()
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
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)


def bfs(grid, start, target, ban=()):
    prev = {start: None}
    q = deque([start])
    while q:
        cur = q.popleft()
        if cur == target:
            path = []
            n = cur
            while n is not None:
                path.append(n)
                n = prev[n]
            return path[::-1]
        x, y = cur
        for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0)):
            nx, ny = x + dx, y + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in prev or (nx, ny) in ban or grid[ny][nx] == "#":
                continue
            prev[(nx, ny)] = cur
            q.append((nx, ny))
    return None


def two_paths(grid, start, target):
    p1 = bfs(grid, start, target)
    if not p1:
        return None, None
    for k in range(len(p1) // 2, len(p1) - 1):
        gx, gy = p1[k]
        if grid[gy][gx] in "<>@":
            continue
        p2 = bfs(grid, start, target, ban={(gx, gy)})
        if p2 and p2 != p1:
            return p1, p2
    return p1, None


def find_ch(ch, g):
    return [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] == ch]


def is_mon(ch):
    return (ch.isdigit() and ch != "0") or ch in "acdefhijkl"


floors = load()

print("=== 主路放门槛（闸门怪 / 钥匙门），备路只放门 ===")
for i, g in enumerate(floors):
    fl = i + 1
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    if not up or not (dn or sp):
        print("  F%-2d 缺起终点" % fl)
        continue
    start = dn[0] if dn else sp[0]
    target = up[0]
    p1, p2 = two_paths(g, start, target)
    if not p1 or not p2:
        print("  F%-2d 只有 1 条通路，跳过" % fl)
        continue

    set1, set2 = set(p1), set(p2)
    ex1 = set1 - set2 - {start, target}
    ex2 = set2 - set1 - {start, target}

    # ① 两条路上的怪全清（后面按需放）
    for (gx, gy) in set1 | set2:
        if is_mon(g[gy][gx]):
            g[gy][gx] = "."
    # ② 备路上的门也清掉（重新放）
    for (gx, gy) in ex2:
        if g[gy][gx] in "YBR":
            g[gy][gx] = "."

    # ③ 主路独占格：闸门层放怪，其它层放门
    want_tier = GATE_TIER.get(fl)
    if want_tier is not None:
        ch = str(want_tier + 1)
        placed = 0
        for (gx, gy) in reversed(sorted(ex1)):
            if placed >= 2:
                break
            if g[gy][gx] != ".":
                continue
            g[gy][gx] = ch
            placed += 1
        kind = "闸门怪 '%s' ×%d" % (ch, placed)
    else:
        placed = 0
        for (gx, gy) in reversed(sorted(ex1)):
            if placed >= 1:
                break
            if g[gy][gx] != ".":
                continue
            g[gy][gx] = "Y"
            placed += 1
        kind = "钥匙门 ×%d" % placed

    # ④ 备路独占格：放 1 道门
    door = False
    for (gx, gy) in sorted(ex2):
        if g[gy][gx] != ".":
            continue
        g[gy][gx] = "Y"
        door = True
        break

    print("  F%-2d 主路%s / 备路门=%s" % (fl, kind, door))

write(floors)

print("\n=== 复核 ===")
ok_all = True
for i, g in enumerate(floors):
    fl = i + 1
    up = find_ch("<", g)
    dn = find_ch(">", g)
    sp = find_ch("@", g)
    if not up or not (dn or sp):
        continue
    start = dn[0] if dn else sp[0]
    p1, p2 = two_paths(g, start, up[0])
    if not p1 or not p2:
        print("  F%-2d 通路不足" % fl)
        ok_all = False
        continue
    set1, set2 = set(p1), set(p2)
    ex1, ex2 = set1 - set2, set2 - set1
    m1 = sum(1 for (x, y) in ex1 if is_mon(g[y][x]))
    d1 = sum(1 for (x, y) in ex1 if g[y][x] in "YBR")
    m2 = sum(1 for (x, y) in ex2 if is_mon(g[y][x]))
    d2 = sum(1 for (x, y) in ex2 if g[y][x] in "YBR")
    good = (m1 + d1 >= 1) and (d2 >= 1) and (m2 == 0)
    ok_all = ok_all and good
    print("  F%-2d 主路(怪%d 门%d) 备路(怪%d 门%d) %s" % (
        fl, m1, d1, m2, d2, "OK" if good else "**不合格**"))

print("\n全部合格" if ok_all else "\n有层不合格，需人工处理")

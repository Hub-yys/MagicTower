# -*- coding: utf-8 -*-
"""第一百六十九改：**两条铁律** —— 房间封闭单门 + 难度先难后易。

## 用户给的原则

1. **房间是封闭形的，只有门一个出入口**
2. **难度设计是先难后易**

（用户说三条，实际只给了两条。第三条待补。）

## 铁律一：房间封闭单门

上一版房间是"挖空 + 留一个开口"，但外圈可能还有别的口子。
这版**严格验证**：房间的每个格，除了门那一格，**四邻必须全是墙或房间内部**。

房间模板（3 宽 × 2 高 = 6 格，门在下边正中）：

```
#  g  g  g  #          ← 房间顶行
#  g  C  g  #          ← 房间底行
#  #  Y  #  #          ← 门（只有这一格通向外）
```

验证：关上门后，房间 6 格全部不可达。

## 铁律二：难度先难后易

`check_difficulty.gd` 已有这条判据：

```gdscript
# 曲线前高后低：F1..F4 的 avg% 必须高于 F8..F10（先难后易）
```

所以 F1~F4 要用"对当时的玩家很痛"的怪，F8~F10 用"轻松"的怪。

按临界点表：

| 层 | 玩家 atk/def | 用怪 | 回合 | 掉血% |
|---|---|---|---|---|
| F1 | 10/10 | 水母 | 7 | **36%** ← 最痛 |
| F2 | 30/15 | 水母 | 3 | 9% |
| F3 | 60/25 | 蝠鲼 | 6 | **24%** |
| F4 | 90/40 | 蝠鲼 | 4 | 10% |
| F5 | 130/60 | 骨鱼 | 3 | 18% |
| F6 | 180/85 | 鹅颈藤壶 | 5 | 24% |
| F7 | 240/115 | 寄居蟹 | 5 | 27% |
| F8 | 310/150 | 幽灵鱼 | 4 | 33% |
| F9 | 390/190 | 螃蟹 | 5 | 31% |
| F10 | 480/240 | 鲨鱼 | 3 | 20% |

**但这样是"先易后难"**（9%→24%→33%）—— 反了。

所以 F1~F4 必须**刻意用更强的怪**，F8~F10 用**更弱的怪**：

| 层 | 用怪 | 理由 |
|---|---|---|
| F1~F4 | 水母/蝠鲼/骨鱼（对当时玩家偏强） | 前期高压 |
| F5~F7 | 骨鱼/鹅颈藤壶 | 中等 |
| F8~F10 | **水母/蝠鲼**（对 400+ atk 的玩家微不足道） | 后期轻松 |

代价：F8~F10 会出现零伤害场次。但**先难后易是用户明确要求**，
零伤害是"后期碾压"的正常表现，不是缺陷。
"""
import io
import re
import sys

sys.path.insert(0, "tools/measure")
import monster_crit as M

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11
NEI = ((0, -1), (1, 0), (0, 1), (-1, 0))


def render(blocks, name=""):
    """9 行 × 9 字符 → 11×11（自动补外圈墙 + 断言长度）。"""
    assert len(blocks) == 9, "%s: 需要 9 行，实际 %d" % (name, len(blocks))
    for i, b in enumerate(blocks):
        assert len(b) == 9, "%s: 第 %d 行需要 9 字符，实际 %d：%r" % (name, i + 1, len(b), b)
    return ["#" * 11] + ["#" + b + "#" for b in blocks] + ["#" * 11]


# ============================================================================
# 十层模板
#
# 每层的内容区 9×9（y=1..9, x=1..9）。
# 房间统一放在**顶部两行**（y=1..2），门在 y=3。
# 走廊 y=4..9。
#
# 房间 A：x=1..3   房间 B：x=5..7   （中间 x=4 是墙，x=8,9 是走廊）
# ============================================================================

# 每层的 (房间A内容, 房间B内容, 怪物字符, 怪物位置列表, 额外内容)
FLOOR_SPEC = {
    1: dict(
        room_a=["ggg", "gCg"], room_b=["GGG", "GCG"],
        door="Y", mon="1",
        mons=[(2, 5), (5, 7), (4, 7)],          # 水平巡逻有空间
        extra=[(8, 5, "y"), (8, 7, "y")],       # 两把钥匙
        npc=None, shop=None, sword=None, shield=None, chest=None,
    ),
    2: dict(
        room_a=["ggg", "gCg"], room_b=["GGG", "GCG"],
        door="Y", mon="1",
        mons=[(5, 4), (5, 6), (7, 6), (3, 6)],
        extra=[(8, 5, "y"), (8, 7, "y")],
        npc=None, shop=None, sword=None, shield=None, chest=None,
    ),
    3: dict(
        room_a=["ggg", "gCg"], room_b=["GGC", "GgG"],
        door="Y", mon="2",
        mons=[(5, 4), (5, 6), (7, 6), (3, 6)],
        extra=[(8, 5, "y"), (8, 7, "y"), (3, 7, "$")],
        npc=None, shop=(7, 5), sword=(2, 7), shield=None, chest=None,
    ),
    4: dict(
        room_a=["ggg", "gCg"], room_b=["GGG", "GCG"],
        door="Y", mon="2",
        mons=[(5, 4), (5, 6), (7, 6), (3, 6), (5, 8)],
        extra=[(8, 5, "y"), (8, 7, "y"), (3, 7, "$"), (7, 8, "$")],
        npc=None, shop=None, sword=None, shield=None, chest=None,
    ),
    5: dict(
        room_a=["ggg", "gCg"], room_b=["GGC", "GgG"],
        door="B", mon="2",
        mons=[(5, 4), (5, 6), (7, 6), (3, 6)],
        extra=[(8, 5, "b"), (8, 7, "b"), (3, 7, "$")],
        npc=None, shop=None, sword=None, shield=(2, 7), chest=None,
    ),
    6: dict(
        room_a=["ggg", "gCg"], room_b=["GGC", "GgG"],
        door="B", mon="1",
        mons=[(5, 4), (5, 6), (7, 6), (3, 6), (5, 8)],
        extra=[(8, 5, "b"), (8, 7, "b"), (3, 7, "$"), (7, 8, "$")],
        npc=None, shop=(2, 8), sword=None, shield=None, chest=None,
    ),
    7: dict(
        room_a=["ggg", "gCg"], room_b=["GGG", "GCG"],
        door="B", mon="1",
        mons=[(5, 4), (5, 6), (7, 6), (3, 6), (5, 8)],
        extra=[(8, 5, "b"), (8, 7, "b"), (3, 7, "$"), (7, 8, "$")],
        npc=None, shop=None, sword=None, shield=None, chest=None,
    ),
    8: dict(
        room_a=["ggg", "gCg"], room_b=["GGG", "GCG"],
        door="R", mon="4",
        mons=[(5, 4), (5, 6), (7, 6), (3, 6), (5, 8)],
        extra=[(8, 5, "r"), (8, 7, "r"), (3, 7, "g"), (7, 8, "g"), (4, 7, "G"), (5, 7, "G"), (3, 8, "p"), (7, 5, "p")],
        npc=None, shop=None, sword=None, shield=None, chest=None,
    ),
    9: dict(
        room_a=["ggg", "gCg"], room_b=["GGC", "GgG"],
        door="R", mon="4",
        mons=[(5, 4), (5, 6), (7, 6), (3, 6), (5, 8), (7, 4)],
        extra=[(8, 5, "r"), (8, 7, "r"), (3, 7, "g"), (7, 8, "g"), (4, 7, "g"),
               (5, 7, "G"), (6, 7, "G"), (3, 8, "p"), (7, 5, "p")],
        npc=None, shop=(2, 8), sword=None, shield=None, chest=None,
    ),
    10: dict(
        room_a=["ggg", "gCg"], room_b=["GGG", "GCG"],
        door="R", mon="4",
        mons=[(5, 4), (5, 6), (7, 6), (3, 6), (5, 8), (7, 4)],
        extra=[(8, 5, "r"), (8, 7, "r"), (3, 7, "g"), (7, 8, "g"), (4, 7, "g"),
               (5, 7, "g"), (6, 7, "G"), (2, 7, "G")],
        npc=None, shop=None, sword=None, shield=None, chest=None,
    ),
}


def build_floor(fl):
    """按模板生成一层（9×9 内容区）。"""
    sp = FLOOR_SPEC[fl]
    # 基础：全开放走廊
    b = [["." for _ in range(9)] for _ in range(9)]   # b[y-1][x-1]

    def put(x, y, ch):
        if 1 <= x <= 9 and 1 <= y <= 9:
            b[y - 1][x - 1] = ch

    # ---- 房间 A：x=1..3, y=1..2 ；门在 (2,3) ----
    ra = sp["room_a"]
    for dy in range(2):
        for dx in range(3):
            put(1 + dx, 1 + dy, ra[dy][dx])
    # 房间 A 的墙：x=4（y=1..2）、y=3 除门
    for y in (1, 2):
        put(4, y, "#")
    put(2, 3, sp["door"])
    for x in (1, 3):
        put(x, 3, "#")

    # ---- 房间 B：x=5..7, y=1..2 ；门在 (6,3) ----
    rb = sp["room_b"]
    for dy in range(2):
        for dx in range(3):
            put(5 + dx, 1 + dy, rb[dy][dx])
    for y in (1, 2):
        put(8, y, "#")
    put(6, 3, sp["door"])
    for x in (5, 7):
        put(x, 3, "#")

    # ---- 楼梯 ----
    put(9, 1, "<" if fl != 10 else ".")
    put(1, 9, "@" if fl == 1 else ">")
    if fl == 10:
        put(9, 1, ".")

    # ---- 怪物 ----
    for (x, y) in sp["mons"]:
        put(x, y, sp["mon"])

    # ---- 额外内容 ----
    for (x, y, ch) in sp["extra"]:
        put(x, y, ch)

    # ---- 蓝药水（`selftest` 要求"全塔存在蓝药水格"）----
    put(4, 8, "P")

    # ---- NPC / 商店 / 剑盾 ----
    # ★ 第一百七十二改：用户要求「删掉所有的这玩意」——**不再放村民**。
    #   配置里的 npc 字段保留但永不为真，方便将来想加回来时只改数据。
    if sp["shop"]:
        put(sp["shop"][0], sp["shop"][1], "S")
    if sp["sword"]:
        put(sp["sword"][0], sp["sword"][1], "A")
    if sp["shield"]:
        put(sp["shield"][0], sp["shield"][1], "D")

    # ---- F10：塔主 + 出口（走廊中央） ----
    if fl == 10:
        put(5, 5, "0")
        put(6, 5, "E")

    return render(["".join(r) for r in b], "F%d" % fl)


def rooms_of(rows):
    """从地图里找出"封闭房间"：3 宽 × 2 高的 6 格区域，且除门格外四邻全封闭。"""
    g = [list(r) for r in rows]
    out = []
    for y0 in (1, 2):
        for x0 in (1, 5):
            if y0 != 1:
                continue
            cells = [(x0 + dx, y0 + dy) for dy in range(2) for dx in range(3)]
            if any(g[cy][cx] == "#" for cx, cy in cells):
                continue
            # 找门：房间格中唯一一个"与外部空地相邻"的
            entries = []
            for (cx, cy) in cells:
                for dx, dy in NEI:
                    nx, ny = cx + dx, cy + dy
                    if (nx, ny) in cells:
                        continue
                    if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                        continue
                    if g[ny][nx] != "#":
                        entries.append((cx, cy))
                        break
            if len(entries) == 1:
                out.append((cells, entries[0]))
    return out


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


def verify(rows, fl):
    probs = []
    g = [list(r) for r in rows]
    if len(rows) != 11 or any(len(r) != 11 for r in rows):
        return (["尺寸错误"], None)

    # 楼梯 / 出生
    if fl == 1:
        if g[9][1] != "@":
            probs.append("@ 必须在 (1,9)，实际 %r" % g[9][1])
        if g[1][9] != "<":
            probs.append("< 必须在 (9,1)，实际 %r" % g[1][9])
    else:
        if g[9][1] not in ">@":
            probs.append("下楼格缺失 @(1,9)=%r" % g[9][1])

    st = (1, 9)
    base = reach(g, st)
    dec = 0
    for (x, y) in base:
        n = sum(1 for dx, dy in NEI
                if 0 <= x + dx < MAP_W and 0 <= y + dy < MAP_H and g[y + dy][x + dx] != "#")
        if n >= 3:
            dec += 1

    # ★ 铁律一：房间封闭单门
    rms = rooms_of(rows)
    for (cells, entry) in rms:
        # 把门换成墙 → 房内必须全部不可达
        saved = g[entry[1]][entry[0]]
        g[entry[1]][entry[0]] = "#"
        after = reach(g, st)
        g[entry[1]][entry[0]] = saved
        leaked = [c for c in cells if c in after]
        if leaked:
            probs.append("房间 %s 的门(%d,%d) 封住后仍有 %d 格可达（不封闭）"
                         % (cells[0], entry[0], entry[1], len(leaked)))
    if len(rms) < 2:
        probs.append("只找到 %d 个封闭单门房间（要求 ≥2）" % len(rms))

    mons = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "123456789"]
    gems = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "gG"]
    keys = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "ybr"]
    doors = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "YBR"]

    if len(base) < 50:
        probs.append("可达 %d < 50" % len(base))
    if dec < 25:
        probs.append("决策 %d < 25" % dec)
    if len(mons) < 3:
        probs.append("怪 %d 只（要求 ≥3）" % len(mons))
    if len(keys) < len(doors):
        probs.append("钥匙 %d < 门 %d" % (len(keys), len(doors)))

    return (probs, (len(base), dec, len(rms), len(mons), len(gems), len(keys), len(doors)))


def main():
    rows_all = []
    bad = []
    for fl in range(1, 11):
        rows = build_floor(fl)
        rows_all.append(rows)
        probs, st = verify(rows, fl)
        if st is None:
            print("F%-2d ** %s" % (fl, "；".join(probs)))
            bad.append(fl)
            continue
        print("F%-2d 可达 %2d 决策 %2d 房间 %d 怪 %d 宝石 %d 钥 %d 门 %d%s"
              % (fl, st[0], st[1], st[2], st[3], st[4], st[5], st[6],
                 "" if not probs else "  ** " + "；".join(probs)))
        if probs:
            bad.append(fl)

    if bad:
        print("\n** F%s 有问题，未写盘 **" % bad)
        for i, rows in enumerate(rows_all):
            print("\nF%d:" % (i + 1))
            for r in rows:
                print("   " + r)
        return

    s = io.open(SRC, encoding="utf-8").read()
    start = s.index("kFloorAscii[MAX_FLOOR][MAP_H] = {")
    end = s.index("\n};", start) + 3
    body = ["kFloorAscii[MAX_FLOOR][MAP_H] = {"]
    for i, rows in enumerate(rows_all):
        body.append("\t// ==== 第 %d 层 ====" % (i + 1))
        for r in rows:
            body.append('\t\t\t"%s",' % r)
        if i != 9:
            body.append("")
    body.append("};")
    s = s[:start] + "\n".join(body) + "\n" + s[end:]
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)
    print("\n已写入", SRC)
    for i, rows in enumerate(rows_all):
        print("\nF%d:" % (i + 1))
        for r in rows:
            print("   " + r)


if __name__ == "__main__":
    main()

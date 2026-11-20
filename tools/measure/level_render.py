# -*- coding: utf-8 -*-
"""第一百六十八改：**用程序拼地图**，不再手数 11 个字符。

## 我反复犯的低级错误

手写 11 字符的字符串，一次能错 3 行：

```
'#........1.#'   → 12 字符
'#.......1..#'   → 12 字符
'#####.####'     → 10 字符
```

每次都靠校验脚本抓出来，然后我又修错另一行。
**这是流程问题，不是细心问题。**

## 改法：用"生成函数"拼行，长度由程序保证

```python
def row(*specs):
    \"\"\"specs: (char, count) 依次拼接，首尾自动补 # 到 11 字符。\"\"\"
    s = "".join(c * n for (c, n) in specs)
    assert len(s) <= 9
    pad = 9 - len(s)
    left = pad // 2
    return "#" + " " * 0 + s + "#"   # 具体见实现
```

更简单的方案：**布局用"格坐标→字符"的字典描述**，最后统一渲染成 11×11。

```python
LAYOUT = {
    (1, 1): "g", (2, 1): ".", (3, 1): "g",
    ...
}
```

但这样写十层也很啰嗦。

## 折中：用"块拼接"

每一层描述成 **9 行、每行 9 个"符号块"**，每块渲染成 1 字符：

```python
F1_BLOCKS = [
    ".........",     # y=1
    ".g.g.G.G.",     # y=2
    ...
]
```

长度断言在函数里统一做。这样我能一眼看出形状，
程序负责补 # 和断言长度。

## 本轮

重写 F1：两个宝石房 + 怪物守卫 + 钥匙 + 上楼。
布局按"块"描述，程序渲染并断言。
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
    """blocks: 9 行 × 9 字符（不含外圈墙）。自动补外圈并断言。"""
    assert len(blocks) == 9, "%s: 需要 9 行，实际 %d" % (name, len(blocks))
    for i, b in enumerate(blocks):
        assert len(b) == 9, "%s: 第 %d 行需要 9 字符，实际 %d：%r" % (name, i + 1, len(b), b)
    out = ["#" * 11]
    for b in blocks:
        out.append("#" + b + "#")
    out.append("#" * 11)
    return out


# ============================================================================
# F1 —— 9×9 内容区（外圈墙由 render 自动补）
#
#   y=1(块)  .g.g.G.G.    ← 两个宝石房（左"g 红" / 右"G 蓝"）
#   y=2(块)  .........    ← 宝石房下沿（长廊，随便走）
#   y=3(块)  ...C.C...    ← 宝箱
#   y=4(块)  ...1.1...    ← 两只怪守在中路
#   y=5(块)  .........    ← 走廊
#   y=6(块)  y.......y    ← 两把钥匙
#   y=7(块)  .........    ← 走廊
#   y=8(块)  ....1....    ← 第三只怪
#   y=9(块)  @........    ← 出生点（左下）
#
#   上楼（<）放在 (9,1)，即第 1 块行的最后一格
# ============================================================================
F1_BLOCKS = [
    ".g.g.G.G<",    # y=2：宝石 + 楼梯
    ".........",    # y=3
    "...C.C...",    # y=4：宝箱
    "...1.1...",    # y=5：两只怪守中路
    ".........",    # y=6
    ".y.....y.",    # y=7：两把钥匙
    ".........",    # y=8
    "....1....",    # y=9：第三只怪
    "@........",    # y=10：出生
]


def build_f1():
    return render(F1_BLOCKS, "F1")


def reach(g, start, blocked=()):
    """怪不阻挡（可以打），只有墙阻挡。"""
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


def check(rows, name):
    probs = []
    g = [list(r) for r in rows]
    if g[9][1] != "@":
        probs.append("@ 必须在 (1,9)，实际 %r" % g[9][1])
    if g[1][9] != "<":
        probs.append("< 必须在 (9,1)，实际 %r" % g[1][9])

    st = (1, 9)
    base = reach(g, st)
    dec = 0
    for (x, y) in base:
        n = sum(1 for dx, dy in NEI
                if 0 <= x + dx < MAP_W and 0 <= y + dy < MAP_H and g[y + dy][x + dx] != "#")
        if n >= 3:
            dec += 1

    gems = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "gG"]
    mons = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "123456789"]
    keys = [(x, y) for y in range(MAP_H) for x in range(MAP_W) if g[y][x] in "ybr"]

    print("%s 可达 %d（≥50）决策 %d（≥25）宝石 %d 怪 %d 钥匙 %d"
          % (name, len(base), dec, len(gems), len(mons), len(keys)))
    if len(base) < 50:
        probs.append("可达 %d < 50" % len(base))
    if dec < 25:
        probs.append("决策 %d < 25" % dec)
    if len(mons) < 3:
        probs.append("怪只 %d 只（要求 ≥3）" % len(mons))

    miss = [c for c in gems if c not in base]
    if miss:
        probs.append("宝石不可达：%s" % miss)
    if (9, 1) not in base:
        probs.append("上楼不可达")

    # 拿完宝石后的战斗力
    n_red = sum(1 for c in gems if g[c[1]][c[0]] == "g")
    n_blue = sum(1 for c in gems if g[c[1]][c[0]] == "G")
    atk1 = 10 + 10 * n_red
    def1 = 10 + 5 * n_blue
    m0 = M.MONS[0]
    r = M.rounds(m0, atk1)
    dmg = M.damage(m0, atk1, def1)
    print("  拿完 %d 红 %d 蓝 → atk %d def %d；打水母 %d 回合掉 %d 血（%.0f%%）"
          % (n_red, n_blue, atk1, def1, r, dmg, dmg / 10.0))
    if dmg > 250:
        probs.append("拿完宝石打水母仍掉 %d 血（>25%%）" % dmg)

    bad = [x for x in range(2, 10) if g[9][x] != "."]
    if bad:
        probs.append("第 9 行 x=2..9 必须纯空地，实际 x=%s" % bad)
    return probs


if __name__ == "__main__":
    rows = build_f1()
    print("=== F1（程序渲染）===")
    for r in rows:
        print("   " + r + "   (%d)" % len(r))
    print()
    p = check(rows, "F1")
    if p:
        print("\n** 不合格：")
        for x in p:
            print("   · " + x)
    else:
        print("\n** 全部通过，写盘 **")
        s = io.open(SRC, encoding="utf-8").read()
        start = s.index("kFloorAscii[MAX_FLOOR][MAP_H] = {")
        end = s.index("\n};", start) + 3
        block = s[start:end]
        all_rows = re.findall(r'"([^"]{11})"', block)
        all_rows[0:11] = rows
        body = ["kFloorAscii[MAX_FLOOR][MAP_H] = {"]
        for i in range(10):
            body.append("\t// ==== 第 %d 层 ====" % (i + 1))
            for j in range(11):
                body.append('\t\t\t"%s",' % all_rows[i * 11 + j])
            if i != 9:
                body.append("")
        body.append("};")
        s = s[:start] + "\n".join(body) + "\n" + s[end:]
        io.open(SRC, "w", encoding="utf-8", newline="").write(s)
        print("已写入", SRC)

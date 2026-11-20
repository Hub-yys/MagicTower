# -*- coding: utf-8 -*-
"""第一百一十二改：闸门怪档位**按每层实测属性算**，不按"段"硬分配。

## 铁证（玩家到 F5 时 hp=1035 atk=112 def=67）

```
id3 鹅颈藤壶  回合 7  总伤害  840  占血 81%   ← 勉强能打
id4 龙虾     回合24  总伤害 3105  占血300%   ← 打不过
id5 寄居蟹   回合10  总伤害 1746  占血169%   ← 打不过
id6 幽灵鱼   回合 9  总伤害 2752  占血266%   ← 打不过（我现在放的就是它）
```

我按"段"分配：段1→骨鱼、段2→幽灵鱼、段3→鲨鱼。
**但玩家到 F5 时属性根本撑不起幽灵鱼** —— 差 2 倍多。

## 方法论的原话指出了正确做法

> 通过攻击继续做细分：比如一个怪物攻击极高，那么每个**减少与它战斗回合数的
> 攻击数值都是一个临界点**。比如魔法师攻击很高，但只有 50 点血和 0 点防御，
> 那么安置红宝石的时候，就要**围绕 25、17 这两个数值做一些文章**。

**先算临界点，再决定放哪只怪。** 我做的正好相反。

## 本轮规则（用公式，不手填）

对每层，用**实测进层属性**遍历 9 档杂兵，选出总伤害落在
**45%~75% 当前血量**的那一档做闸门：

- < 45%：太轻，没有门槛感
- 45%~75%：**打得过但很痛** → 玩家会想绕 ✓
- > 75%：打不过 → 如果只有这一条路就死锁

如果某层没有任何一档落在区间内（比如玩家属性刚好跨档），
**该层不放闸门怪**，靠钥匙门做门槛（`level_gate_exclusive` 已经能在
备路独占格放门）。
"""
import io
import re

SRC = "src/level_data.cpp"
MAP_W, MAP_H = 11, 11

# 各层**进入时**的玩家属性（check_difficulty 实测轨迹）
ENTRY = {
    1: (1000, 10, 10),
    2: (1000, 10, 10),
    3: (760, 32, 57),
    4: (1035, 102, 62),
    5: (1035, 112, 67),
    6: (1035, 112, 67),
    7: (1035, 112, 67),
    8: (1035, 112, 67),
    9: (1035, 112, 67),
    10: (1035, 112, 67),
}


def read_monsters():
    s = io.open("src/game_data.h", encoding="utf-8").read()
    block = s.split("static const std::array<MonsterDef, MONSTER_COUNT> table = { {", 1)[1]
    block = block.split("} };", 1)[0]
    out = []
    for line in block.split("\n"):
        m = re.search(r'\{\s*"([a-z]+)",\s*"([^"]+)",\s*(\d+),\s*(\d+),\s*(\d+),', line)
        if m:
            out.append({"sprite": m.group(1), "name": m.group(2),
                        "hp": int(m.group(3)), "atk": int(m.group(4)),
                        "def": int(m.group(5))})
    return out


MONS = read_monsters()


def pick_gate(hp, atk, dfn, lo=0.45, hi=0.75):
    """选总伤害落在 [lo, hi] 血量区间的怪。返回 (id, 占比) 或 (None, 0)。"""
    best = None
    for i, m in enumerate(MONS):
        if i == 9:
            continue
        pd = atk - m["def"]
        if pd <= 0:
            continue
        rounds = -(-m["hp"] // pd)
        md = max(0, m["atk"] - dfn)
        total = md * max(0, rounds - 1)
        ratio = float(total) / max(1, hp)
        if lo <= ratio <= hi:
            if best is None or abs(ratio - 0.60) < abs(best[1] - 0.60):
                best = (i, ratio)
    return best if best else (None, 0.0)


print("=== 按实测属性选闸门怪 ===")
plan = {}
for fl in range(1, 11):
    hp, atk, dfn = ENTRY[fl]
    mid, ratio = pick_gate(hp, atk, dfn)
    if mid is None:
        print("F%-2d (%4d/%3d/%3d)  **无合适档位** → 该层不放闸门怪" % (fl, hp, atk, dfn))
    else:
        plan[fl] = mid
        print("F%-2d (%4d/%3d/%3d)  id%d %-8s 总伤害占血 %.0f%%" % (
            fl, hp, atk, dfn, mid, MONS[mid]["name"], ratio * 100))

print("\n=== 选定的字符（'1'->id0 … '9'->id8）===")
for fl, mid in sorted(plan.items()):
    print("  F%-2d 闸门怪 = '%s' (id%d %s)" % (fl, str(mid + 1), mid, MONS[mid]["name"]))

# ---------------------------------------------------------------- 写回地图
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


def is_mon(ch):
    return (ch.isdigit() and ch != "0") or ch in "acdefhijkl"


floors = load()
print("\n=== 替换地图上的闸门怪 ===")
for i, g in enumerate(floors):
    fl = i + 1
    want = plan.get(fl)
    new_ch = str(want + 1) if want is not None else None
    changed = 0
    disabled = 0
    for y in range(MAP_H):
        for x in range(MAP_W):
            ch = g[y][x]
            if not is_mon(ch):
                continue
            if new_ch is None:
                # 该层不该有闸门怪 —— 把现有怪物降级成最弱（水母 '1'）
                # 不能直接删（会变成空地，破坏布局），换成 id0
                if ch != "1":
                    g[y][x] = "1"
                    disabled += 1
            elif ch != new_ch:
                g[y][x] = new_ch
                changed += 1
    if new_ch is None:
        print("  F%-2d 无闸门 → 全部降级为水母 ×%d" % (fl, disabled))
    else:
        print("  F%-2d 闸门统一为 '%s'（改 %d 只）" % (fl, new_ch, changed))

write(floors)
print("\n已写回", SRC)

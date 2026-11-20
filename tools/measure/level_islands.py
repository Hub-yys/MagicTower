# -*- coding: utf-8 -*-
"""第一百三十二改：校验**所有内容格都能被走到**。

## 现症

```
F2 @(3,7) 走到了站位 (3, 8)
F2 撞村民返回 npc（实际「none」）
```

`verify_shop_npc` 找到村民在 `(3,7)`，但玩家走不到它旁边的 `(3,8)`。

`verify_map_playability` 只查"可达格数 ≥ 50"，**不查"内容格是否都可达"**。
于是生成器把村民放在了断层另一侧，探针过了，玩法坏了。

## 补一条诊断

对每层：BFS 从起点出发，检查**所有非墙格**是否都在可达集里。
不在的列出来 —— 这些是"孤岛"，**上面的一切内容玩家永远拿不到**。

## 生成器修正

孤岛格改成墙（`#`）—— 与其放个永远拿不到的道具，不如让它就是墙。
这样既消除"看得见拿不到"，也让地图更像"房间 + 走廊"。
"""
import io
import re
import sys

sys.path.insert(0, "tools/measure")
import level_v4 as L

SRC = "src/level_data.cpp"
MAP_W = MAP_H = 11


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
    for i, g in enumerate(floors):
        body.append("\t// ==== 第 %d 层 ====" % (i + 1))
        for row in g:
            body.append('\t\t\t"%s",' % "".join(row))
        if i != len(floors) - 1:
            body.append("")
    body.append("};")
    s = s[:start] + "\n".join(body) + "\n" + s[end:]
    io.open(SRC, "w", encoding="utf-8", newline="").write(s)


floors = load()

print("=== 孤岛诊断 ===")
total_fixed = 0
for i, g in enumerate(floors):
    fl = i + 1
    start = None
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] in "@>":
                start = (x, y)
                break
        if start:
            break
    if start is None:
        print("F%d 无起点" % fl)
        continue
    seen = {start}
    q = [start]
    while q:
        cx, cy = q.pop()
        for dx, dy in L.NEI:
            nx, ny = cx + dx, cy + dy
            if not (0 <= nx < MAP_W and 0 <= ny < MAP_H):
                continue
            if (nx, ny) in seen or g[ny][nx] == "#":
                continue
            seen.add((nx, ny))
            q.append((nx, ny))
    # 找孤岛（非墙、非起点、不在 seen 里）
    islands = [(x, y, g[y][x]) for y in range(1, MAP_H - 1)
               for x in range(1, MAP_W - 1)
               if g[y][x] != "#" and (x, y) not in seen]
    if islands:
        desc = "、".join("(%d,%d)=%r" % t for t in islands[:8])
        print("F%-2d 孤岛 %d 格：%s" % (fl, len(islands), desc))
        # 孤岛改成墙
        for (x, y, _c) in islands:
            g[y][x] = "#"
        total_fixed += len(islands)
    else:
        print("F%-2d 无孤岛 ✓" % fl)

print("\n共填掉 %d 格孤岛" % total_fixed)

# 填掉后可能影响指标，重算
print("\n=== 填掉后指标 ===")
ok = True
for i, g in enumerate(floors):
    fl = i + 1
    start = None
    for y in range(MAP_H):
        for x in range(MAP_W):
            if g[y][x] in "@>":
                start = (x, y)
                break
        if start:
            break
    reach, dec, dead = L.metrics(g, start)
    flag = ""
    if reach < 50:
        flag += " 可达<50"
        ok = False
    if dec < 25:
        flag += " 决策<25"
        ok = False
    if dead > 3:
        flag += " 死胡同>3"
        ok = False
    print("F%-2d 可达 %d 决策 %d 死胡同 %d%s" % (fl, reach, dec, dead, flag))

if ok:
    write(floors)
    print("\n已写入", SRC)
else:
    print("\n指标不达标，未写盘")

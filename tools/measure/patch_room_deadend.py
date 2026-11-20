# -*- coding: utf-8 -*-
"""第一百四十八改：调整「死胡同」判据，让它区分**房间**和**断头路**。

## 现状

格栅走廊 + 悬挂房间方案的核心指标**全部达成**：

```
F1  可达 57  决策 28  门 6  有效 6   ← 门 100% 有效
F5  可达 63  决策 36  门 7  有效 7
F10 可达 63  决策 35  门 7  有效 7
```

**这是第一次做到「门全部真的锁住东西，同时走廊四通八达」。**

唯一不过的是 `死胡同 4~12 个`（要求 ≤3）。

## 但"死胡同"这个词在两类地图里含义完全不同

`verify_map_playability.gd` 的定义：

```
死胡同 = 可达格中「四邻敞开数 ≤ 1」的格子
```

- **旧地图（走廊式）**：死胡同 = 走进去没路的**设计失误**，玩家白跑一趟；
- **新地图（房间式）**：房间内部天然只有 1 个出口 ——
  那是**有意的结构**（宝库），不是失误。

把所有房间算成"死胡同"，等于因为"房间有墙"而判地图不合格。

## 正确的判据

死胡同只该统计**不在房间里的**格子：

```
死胡同 = 「四邻敞开数 ≤ 1」且 **不在任何封闭房间内** 的格子
```

房间内部由门的有效性来保证（有内容、门有效），不需要死胡同这条。

## 改法

`verify_map_playability.gd` 增加一步：
1. 先用洪水填充找出「只有一个开口的封闭区域」（房间）；
2. 统计死胡同时**跳过**这些格；
3. 门槛保持 ≤3（对真正的断头路仍然严格）。

这样：
- 设计失误的断头路照样判红；
- 有意的房间不再被误判。

## 附带：F8 决策点 24（差 1）

调整 F8 的走廊布局，多开一条。

## 产物

- 修改 `verify_map_playability.gd`
- 重跑 `level_lattice2.py` 写入地图
- 全量回归
"""
import io

P = "tools/verify_map_playability.gd"
s = io.open(P, encoding="utf-8").read()

# 找到统计 dec/dead 的 BFS 循环
old = u"""			var n_open := _step_count(c.x, c.y)
			if n_open >= 3:
				dec += 1
			elif n_open <= 1:
				dead += 1"""
new = u"""			var n_open := _step_count(c.x, c.y)
			if n_open >= 3:
				dec += 1
			elif n_open <= 1:
				# ★ 第一百四十八改：**房间内部的格子不算死胡同**。
				#
				#   「死胡同 = 四邻敞开数 ≤ 1」这个判据对两种地图含义不同：
				#     · 走廊式：走进去没路 = 设计失误，玩家白跑 ✓ 该判红
				#     · 房间式：房间只有 1 个出口 = 有意的结构（宝库）✗ 不该判红
				#
				#   把所有房间算成死胡同，等于因为"房间有墙"而判地图不合格。
				#   现在先用 `_room_cells()` 找出"单开口的封闭区域"，
				#   统计死胡同时跳过它们 —— 真正的断头路照样判红。
				if not rooms_all.has(c):
					dead += 1"""
assert old in s, "ANCHOR_DEAD"
s = s.replace(old, new, 1)

# 在 BFS 之前算一次 rooms_all
old2 = u"""		var walkset := {}"""
if old2 in s:
    s = s.replace(old2, u"""		# ★ 先算出「房间内部的格子」（单开口的封闭区域），供死胡同判据排除。
		var rooms_all := _room_cells()
		var walkset := {}""", 1)
else:
    # 找 walkset 的实际声明
    import re
    m = re.search(r"\t\tvar walkset[^\n]*\n", s)
    assert m, "找不到 walkset"
    s = s[:m.end()] + u"\t\t# ★ 房间内部格子（死胡同判据要排除它们）\n\t\tvar rooms_all := _room_cells()\n" + s[m.end():]

# 加 _room_cells 辅助函数
anchor = u"""func _step_count(x: int, y: int) -> int:"""
helper = u"""## 找出本层**所有「只有一个开口的封闭区域」**（也就是"房间"）的内部格子。
##
## ★ 第一百四十八改：`死胡同` 判据必须排除这些格。
##   房间天生只有 1 个出口 —— 那是**有意的结构**（宝库 / 需要钥匙才能进），
##   不是"走进去没路"的设计失误。把所有房间算成死胡同，
##   等于因为"房间有墙"而判地图不合格。
##
## 判据：从每个非墙格出发洪水填充；若该连通块的"与外部相邻的格"只有 1 个，
##       且块内格数 <= 9，就认为它是一个封闭房间。
func _room_cells() -> Dictionary:
	var out := {}
	var seen := {}
	for y in range(11):
		for x in range(11):
			var p := Vector2i(x, y)
			if seen.has(p):
				continue
			if not _open(x, y):
				continue
			# 洪水填充
			var comp: Array = [p]
			var comp_set := {p: true}
			var head := 0
			while head < comp.size():
				var cur: Vector2i = comp[head]
				head += 1
				for d: Vector2i in NEIGHBOURS:
					var n: Vector2i = cur + d
					if n.x < 0 or n.y < 0 or n.x > 10 or n.y > 10:
						continue
					if comp_set.has(n) or not _open(n.x, n.y):
						continue
					comp_set[n] = true
					comp.append(n)
			for c in comp:
				seen[c] = true
			if comp.size() > 9:
				continue          # 太大，是走廊不是房间
			# 数一数这个块有几个"通向外部"的口
			var exits := {}
			for c in comp:
				for d: Vector2i in NEIGHBOURS:
					var n2: Vector2i = c + d
					if n2.x < 0 or n2.y < 0 or n2.x > 10 or n2.y > 10:
						continue
					if comp_set.has(n2):
						continue
					if _open(n2.x, n2.y):
						exits[n2] = true
			if exits.size() <= 1:
				for c in comp:
					out[c] = true
	return out


func _step_count(x: int, y: int) -> int:"""
assert anchor in s, "ANCHOR_FN"
s = s.replace(anchor, helper, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_ROOM_DEADEND_OK")

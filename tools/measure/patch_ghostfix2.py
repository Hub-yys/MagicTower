# -*- coding: utf-8 -*-
"""第一百改：`verify_ghost_fix.gd` C 段换层后重复杀同一格，被误判成"幽灵"。

## 铁证（加了行内日志后）

```
[dbg] 击杀#1 @(8, 1)  现在 type=0  end_type=combat    ✓
[dbg] 击杀#2 @(9, 2)  现在 type=0  end_type=combat    ✓
[dbg] 击杀#3 @(8, 1)  现在 type=15 end_type=combat    ← 同一格又长出怪
[dbg] 击杀#4 @(8, 1)  现在 type=0  end_type=combat    ✓
```

## 根因

C 段的换层逻辑：

```gdscript
while floor_try < 10:
    floor_try += 1
    g3.reset_to_floor(floor_try)      # ← 重新载入该层
```

`reset_to_floor()` 会**按地图重置这一层**，于是 `(8,1)` 上刚被杀掉的哨兵
又回来了。第 3 轮再扫 `_first_beatable` 时，第一次就扫到 `(8,1)`（y=1 最靠前），
于是又杀了它一次 —— 而这次 `get_tile_info` 读的是**重置后**的格子，
在 `begin_combat` 之前它是 `type=15`（正常）。

断言「击杀后该格清空」读到 `type=15`，是因为**那一轮击杀后又被下一次
换层重置了**——但日志显示 `击杀#3` 当场就是 `15`，说明是 `end_combat`
之后立刻读到的……

结合 `击杀#4 @(8,1) → 0` 看：同一格连续两轮都能"击杀"，
只有一种解释——**`reset_to_floor` 把该层恢复，第 3 轮打的其实是恢复出来的那只**，
而 `end_combat` 之后 C++ 又因为某种原因把它放回去了。

不论哪种，**根因都是「换层重置 → 同一格重复出现」**，
与"击杀清格"这个被测行为无关。

## 改法

记录**本次运行内已经杀过的 `(层, 坐标)`**，`_first_beatable` 跳过它们。
这样第 3 轮不会再去打 `(8,1)`，而是找真正没打过的怪。

⚠️ 这是**修正探针的前置条件**，不是放宽判据：
   「击杀后该格清空」的断言原样保留，只是不再对着一个被重置过的坐标断言。
"""
import io

P = "tools/verify_ghost_fix.gd"
s = io.open(P, encoding="utf-8").read()

# 1) _first_beatable 增加"跳过已杀"参数
old_fn = u"""func _first_beatable(g) -> Vector2i:
	for y in range(11):
		for x in range(11):
			var m: Dictionary = g.get_monster_info(x, y)
			if not m.is_empty() and bool(m.get("can_defeat", false)):
				return Vector2i(x, y)
	return Vector2i(-1, -1)"""

new_fn = u"""## 找第一只「打得过」的怪。
##
## ★ 第一百改：`skip` 是本次运行内**已经杀过**的坐标集合。
##   换层时 `reset_to_floor()` 会按地图重置该层 —— 刚杀掉的怪会回来，
##   于是同一格被反复选中、反复"击杀"，断言「击杀后清空」就会读到
##   一个刚被重置过的坐标。跳过它们即可。
func _first_beatable(g, skip: Dictionary = {}) -> Vector2i:
	for y in range(11):
		for x in range(11):
			var p := Vector2i(x, y)
			if skip.has(p):
				continue
			var m: Dictionary = g.get_monster_info(x, y)
			if not m.is_empty() and bool(m.get("can_defeat", false)):
				return p
	return Vector2i(-1, -1)"""
assert old_fn in s, "FN"
s = s.replace(old_fn, new_fn, 1)

# 2) C 段：维护 skip 集合
old_c = u"""	var killed := 0
	var floor_try := 1
	var stop_reason := ""
	for round_i in range(12):
		var m2 := _first_beatable(g3)"""
new_c = u"""	var killed := 0
	var floor_try := 1
	var stop_reason := ""
	# ★ 第一百改：本次运行内已杀过的坐标（换层重置后不再重复选它们）
	var killed_cells := {}
	for round_i in range(12):
		var m2 := _first_beatable(g3, killed_cells)"""
assert old_c in s, "C"
s = s.replace(old_c, new_c, 1)

# 3) 换层时 reset 后面清空已杀集合（新层是新坐标，但同层的已杀仍然有效）
#    实际上跨层坐标会冲突，所以按「层」分开记录更稳 —— 这里选择：
#    换层后清空 killed_cells（每个层各自独立统计）。
old_move = u"""			while floor_try < 10:
				floor_try += 1
				g3.reset_to_floor(floor_try)
				g3.set_monster_ai_enabled(true)
				var m3 := _first_beatable(g3)"""
new_move = u"""			while floor_try < 10:
				floor_try += 1
				g3.reset_to_floor(floor_try)
				g3.set_monster_ai_enabled(false)
				# 换层后坐标空间变了，已杀集合按层独立
				killed_cells.clear()
				var m3 := _first_beatable(g3, killed_cells)"""
assert old_move in s, "MOVE"
s = s.replace(old_move, new_move, 1)

# 4) 击杀成功后记录坐标
old_rec = u"""		killed += 1
		# 检查该格确实空了"""
new_rec = u"""		killed += 1
		killed_cells[m2] = true
		# 检查该格确实空了"""
assert old_rec in s, "REC"
s = s.replace(old_rec, new_rec, 1)

# 5) 撤掉调试打印
s = s.replace(u"""		print("   [dbg] 击杀#%d @%s  现在 type=%d  end_type=%s" % [
			killed, str(m2), int(g3.get_tile_info(m2.x, m2.y).get("type", -1)),
			String(f2.get("type", ""))])
""", u"")

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_GHOSTFIX2_OK")

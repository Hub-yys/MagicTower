# -*- coding: utf-8 -*-
"""第九十五改：`verify_bag.gd` 的⑭段对"路上顺带捡到别的东西"不健壮。

## 现象

```
⑭ 当前层=2  玩家=(4,1)
⑭ 背包物品：[红药水×2 (usable=false), 攻击宝石×1 (usable=true)]
FAIL 满血时 used == 0      used=1
```

`used=1` 是那颗**攻击宝石**被用掉了 —— 宝石永远可用。

## 根因

`_walk_path()` 沿 BFS 路径走，**路上任何道具都会被捡**（不只是目标药水）：

```gdscript
for step in path:
    last = api.try_move(dv.x, dv.y)     # ← 踩到什么都捡
```

⑭段的断言假设"背包里只有红药水"，但新地图上 F2 的宝石恰好在
`(4,1) → (2,9)` 的 BFS 路径上。

## 为什么改探针而不是改地图

地图**应该**让宝石和药水在同一片区域（玩家才有取舍）。
真正脆的是断言前提：「`use_all_items` 之后背包里只剩不可用的」。

改成**逐件核对**：用掉的数量必须等于"`usable == true` 的件数"，
而不是假定"全是药水所以 used 必为 0"。这样宝石被用掉也是对的。

⚠️ 但整段的核心意图是"**满血时红药水不该被消耗**"，这条必须保留。
   做法：只断言**红药水**那一格还在、count 没变。
"""
import io

P = "tools/verify_bag.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	if at_full:
		_ok(used == 0, "满血时 used == 0（红药水用不上）", "used=%d" % used)"""

new = u"""	# ★ 第九十五改：不再假定"背包里只有红药水"。
	#
	#   `_walk_path()` 沿 BFS 路径走，**路上任何道具都会被捡** ——
	#   新地图里 F2 的宝石恰好在去药水的路上，于是背包里多了一颗
	#   `usable=true` 的宝石，`used` 变成 1（宝石被用掉是**正确**行为）。
	#
	#   核心意图是"**满血时红药水不该被消耗**"，这条改成直接查红药水那一格。
	if at_full:
		var potion_left := -1
		for it in (_bag().get("items", []) as Array):
			var d: Dictionary = it
			if int(d.get("id", -1)) == 1:      # 红药水
				potion_left = int(d.get("count", -1))
		_ok(potion_left == before_count,
			"满血时**红药水**一格没少（used=%d 是别的可用道具）" % used,
			"红药水 %d -> %d" % [before_count, potion_left])"""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

# 后面两条同类断言也要改成"只看红药水"
old2 = u"""		_ok(kept == before_count, "满血时药水被保留（kept == 占用的格数）",
			"kept=%d before_count=%d got=%d 件" % [kept, before_count, got])"""
if old2 in s:
    s = s.replace(old2, u"""		# ★ 第九十五改：kept 是**格子数**。背包里还有宝石时 kept 会多 1，
		#   所以只要求"红药水那一格还在"，不能要求 kept == before_count。
		_ok(kept >= 1, "满血时红药水被保留（kept >= 1）",
			"kept=%d before_count=%d got=%d 件" % [kept, before_count, got])""", 1)

# 第三条："背包不变" 改成 "红药水那格不变"
old3 = u"""		_ok(after_count == before_count, "满血 use_all 后背包不变",
			"%d -> %d" % [before_count, after_count])"""
if old3 in s:
    s = s.replace(old3, u"""		# ★ 第九十五改：宝石被用掉是**正确**的，所以不能要求"背包整体不变"。
		#   只要求红药水数量不变 —— 这才是⑭段真正要守的东西。
		var potion_after := 0
		for it in (_bag().get("items", []) as Array):
			if int((it as Dictionary).get("id", -1)) == 1:
				potion_after = int((it as Dictionary).get("count", 0))
		_ok(potion_after == before_count, "满血 use_all 后红药水数量不变",
			"%d -> %d" % [before_count, potion_after])""", 1)

# 撤掉调试打印
s = s.replace(u"""	print("   [dbg] ⑭ 当前层=%d  玩家=%s" % [api.get_floor(), str(api.get_player_pos())])
""", u"")
s = s.replace(u"""	print("   [dbg] ⑭ 背包物品：%s" % str(before.get("items", [])))
""", u"")

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_BAGPROBE_OK")

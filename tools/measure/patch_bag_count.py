# -*- coding: utf-8 -*-
"""第一百二十一改：⑭段断言把「格子数」当「件数」了。

## 实测

```
FAIL 满血时红药水一格没少  红药水 1 -> 2
FAIL 满血 use_all 后红药水数量不变  1 -> 2
```

## 根因

第九十五改我把断言改成"只查红药水"：

```gdscript
var potion_left := -1
for it in (_bag().get("items", []) as Array):
    if int(d.get("id", -1)) == 1:      # 红药水
        potion_left = int(d.get("count", -1))
```

`before_count` 来自 `_bag().get("count", 0)` —— 那是**格子数**（`m_bag_used`），
而 `potion_left` 是**某一格的 count**（堆叠数）。

两瓶红药水堆在一格里时：格子数=1、那一格 count=2 —— 于是 `1 != 2` 假红。

## 改法

两边都用**红药水的总件数**：

```gdscript
func _potion_total() -> int:
    var n := 0
    for it in _bag().items:
        if it.id == 1: n += it.count
    return n
```

`before` 和 `after` 都调它，比的是同一个量。
"""
import io

P = "tools/verify_bag.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""		var potion_left := -1
		for it in (_bag().get("items", []) as Array):
			var d: Dictionary = it
			if int(d.get("id", -1)) == 1:      # 红药水
				potion_left = int(d.get("count", -1))
		_ok(potion_left == before_count,
			"满血时**红药水**一格没少（used=%d 是别的可用道具）" % used,
			"红药水 %d -> %d" % [before_count, potion_left])"""

new = u"""		# ★ 第一百二十一改：两边都取**红药水总件数**。
		#
		#   原来 `before_count` 是格子数（`m_bag_used`），`potion_left` 是
		#   某一格的 count（堆叠数）—— 两瓶堆在一格时 1 != 2 假红。
		var potion_left := _potion_total()
		_ok(potion_left == potion_before,
			"满血时**红药水**一件没少（used=%d 是别的可用道具）" % used,
			"红药水 %d -> %d" % [potion_before, potion_left])"""
assert old in s, "A1"
s = s.replace(old, new, 1)

# 在 use_all 之前记下红药水总件数
old_pre = u"""	var at_full := int(st.get("hp", 0)) >= int(st.get("max_hp", 0))

	var res: Variant = api.use_all_items()"""
new_pre = u"""	var at_full := int(st.get("hp", 0)) >= int(st.get("max_hp", 0))
	var potion_before := _potion_total()

	var res: Variant = api.use_all_items()"""
assert old_pre in s, "PRE"
s = s.replace(old_pre, new_pre, 1)

# 第三条同样改成总件数
old3 = u"""		var potion_after := 0
		for it in (_bag().get("items", []) as Array):
			if int((it as Dictionary).get("id", -1)) == 1:
				potion_after = int((it as Dictionary).get("count", 0))
		_ok(potion_after == before_count, "满血 use_all 后红药水数量不变",
			"%d -> %d" % [before_count, potion_after])"""
new3 = u"""		var potion_after := _potion_total()
		_ok(potion_after == potion_before, "满血 use_all 后红药水**件数**不变",
			"%d -> %d" % [potion_before, potion_after])"""
assert old3 in s, "A3"
s = s.replace(old3, new3, 1)

# 加辅助函数
anchor = u"""func _pickup_a_potion() -> Dictionary:"""
helper = u"""## 背包里**红药水的总件数**（把所有格子里的 count 加起来）。
##
## ⚠️ 不要用 `_bag().count` —— 那是**格子数**（`m_bag_used`），
##    两瓶堆在一格时它等于 1，而件数是 2。
func _potion_total() -> int:
	var n := 0
	for it in (_bag().get("items", []) as Array):
		if int((it as Dictionary).get("id", -1)) == 1:
			n += int((it as Dictionary).get("count", 0))
	return n


func _pickup_a_potion() -> Dictionary:"""
assert anchor in s, "FN"
s = s.replace(anchor, helper, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_BAG_COUNT_OK")

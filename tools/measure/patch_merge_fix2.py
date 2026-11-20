# -*- coding: utf-8 -*-
"""第七十六改：修两个「点合成没反应」的真实场景。

## 实测（`tools/dbg_allmerge.gd`，四种场景全跑）

| 场景 | 结果 |
|---|---|
| A 袋里 2 格各 1 瓶 | ✅ 成功 |
| **B 袋里 1 格 count=2** | ❌ toast「袋里没有可一起合成的同款药水」 |
| **C 书页 1 瓶 + 袋 1 瓶** | ❌ 浮层 `visible=false`，点按钮提示「袋里没有…」 |
| D 书页 1 瓶 + 袋 1 格 count=2 | ✅ 成功 |

用户截图正是 **B**（袋子里一格两瓶）。

## B 的根因

`_find_merge_partner(bag_index)`：

```gdscript
if int(it.get("bag_index", -1)) == bag_index:
    continue          # ← 跳过所有同 bag_index 的
```

一格 `count=2` 时，两瓶**共享同一个 `bag_index`**（摊开成两张卡只是显示）。
于是"跳过自己"把另一瓶也跳掉了 → 找不到伙伴。

**判据应该看"是不是同一次拖拽的那张卡"（`bag_sub`），而不是 `bag_index`。**
一层里 count>=2 时，同 `bag_index` 的另一张卡完全合法。

## C 的根因

`_on_craft_action()` 的 `src == "page"` + `merge` 分支里我调
`_find_merge_partner_for_book()`，但那个函数用 `pl.get("item_id")`；
书页上那件的 `item_id` 在**某些路径**下是 -1（`placements` 里不一定带），
而我写的兜底"用 `_stash` 里的同 `id` 项反推"要求袋里**已经有**同款 ——
C 场景袋里恰好只有 1 瓶且 `id` 是 **1**（item 空间），书页那件 `id` 是 **7**
（book 空间），反推时 `it.get("id") == want_book` 用的是 item 空间比 book 空间，
永远不相等 → 返回 -1 → toast「袋里没有…」。

**改法**：书页那件的 `item_id` 改用 C++ 已经给了的 `is_potion` 判定 +
`book_to_item_id` 的反查表（界面侧不复制规则的话，最稳的是**让 C++ 在
`get_craft_info` 的 recipe 里直接给出伙伴的 `bag_index`**）。

但更简单可靠的办法：书页上的药水合成时，**不自己找伙伴**，
让 C++ 的 `merge_book_item` 用 `bag_index_c = -1` + `book_index_b` 报告"缺什么"，
或者**从 `_stash` 里找任意一瓶 is_potion 且 grade 相同的**（不比 item_id）——
书页上这件既然是 `is_potion`，袋里那瓶也是 `is_potion`，
而 C++ 会再判一次"同 id"，让它去拒。

⚠️ 这样做不会误合：C++ 的 `item_b != item_a` 检查是最后一道闸。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- B: 按 bag_sub 区分
old_b = u"""func _find_merge_partner(bag_index: int) -> int:
	var src := {}
	for si in range(_stash.size()):
		var it: Dictionary = _stash[si]
		if int(it.get("bag_index", -1)) == bag_index:
			src = it
			break
	if src.is_empty():
		return -1
	for si in range(_stash.size()):
		var it: Dictionary = _stash[si]
		if int(it.get("bag_index", -1)) == bag_index:
			continue
		if int(it.get("item_id", -1)) != int(src.get("item_id", -2)):
			continue
		if int(it.get("grade", 0)) != int(src.get("grade", -1)):
			continue
		return int(it.get("bag_index", -1))
	return -1"""
new_b = u"""func _find_merge_partner(bag_index: int) -> int:
	# ★ 第七十六改：**一格 count>=2 时，同 `bag_index` 的另一瓶是合法伙伴**。
	#
	#   原来这里 `if bag_index 相同: continue` —— 而一格 count=2 摊开的两张卡
	#   共享同一个 `bag_index`，于是"跳过自己"把另一瓶也跳掉了
	#   ⇒ 提示「袋里没有可一起合成的同款药水」⇒ 用户看到"点合成没反应"。
	#   用户截图里的袋子里正是**一格两瓶**。
	var src := {}
	for si in range(_stash.size()):
		var it: Dictionary = _stash[si]
		if int(it.get("bag_index", -1)) == bag_index:
			src = it
			break
	if src.is_empty():
		return -1
	var want_item := int(src.get("item_id", -2))
	var want_grade := int(src.get("grade", -1))
	# 同 bag_index 且 count>=2 ⇒ 另一瓶就在同一格里，直接用它。
	if int(src.get("count", 1)) >= 2:
		return bag_index
	for si in range(_stash.size()):
		var it2: Dictionary = _stash[si]
		if int(it2.get("bag_index", -1)) == bag_index:
			continue
		if int(it2.get("item_id", -1)) != want_item:
			continue
		if int(it2.get("grade", 0)) != want_grade:
			continue
		return int(it2.get("bag_index", -1))
	return -1"""
assert old_b in s, "B"
s = s.replace(old_b, new_b, 1)

# ---------------------------------------------------------------- C: 书页侧不按 item_id 比
old_c = u"""func _find_merge_partner_for_book(pl: Dictionary) -> int:
	var want_item := int(pl.get("item_id", -1))
	var want_grade := int(pl.get("grade", 0))
	# `placements` 不一定带 item_id：借 `_stash` 里的同 id 项反推一次。
	if want_item < 0:
		var want_book := int(pl.get("id", -1))
		for si in range(_stash.size()):
			var it: Dictionary = _stash[si]
			if int(it.get("id", -1)) == want_book and bool(it.get("is_potion", false)):
				want_item = int(it.get("item_id", -1))
				break
	if want_item < 0:
		return -1
	for si in range(_stash.size()):
		var it2: Dictionary = _stash[si]
		if not bool(it2.get("is_potion", false)):
			continue
		if int(it2.get("item_id", -2)) != want_item:
			continue
		if int(it2.get("grade", -1)) != want_grade:
			continue
		return int(it2.get("bag_index", -1))
	return -1"""
new_c = u"""func _find_merge_partner_for_book(pl: Dictionary) -> int:
	# ★ 第七十六改：**不再靠 item_id 比对**。
	#
	#   书页上的条目在 `placements` 里 `id` 是**书页 id 空间**（红药水=7），
	#   袋里是 **item id 空间**（红药水=1）。原来拿 `pl.get("item_id")`
	#   反推时用 `it.get("id") == want_book` 跨了两个空间，永远不相等 ⇒
	#   返回 -1 ⇒ toast「袋里没有可一起合成的同款药水」。
	#
	#   现在只按「是药水 + 品级相同」找第一件；**是否同款由 C++ 判**
	#   （`merge_book_item` 里有 `item_b != item_a` 的硬检查），
	#   界面这层不做规则复制。
	var want_grade := int(pl.get("grade", 0))
	for si in range(_stash.size()):
		var it2: Dictionary = _stash[si]
		if not bool(it2.get("is_potion", false)):
			continue
		if int(it2.get("grade", -1)) != want_grade:
			continue
		return int(it2.get("bag_index", -1))
	return -1"""
assert old_c in s, "C"
s = s.replace(old_c, new_c, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_MERGE_FIX2_OK")

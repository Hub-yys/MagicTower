# -*- coding: utf-8 -*-
"""第四十二改：把重排接进 `_finish_drag()`，并让 `_drag_hint()` 认识袋子。

三处接线：

1. **`_finish_drag()` 的 `kind == "stash"` 末尾**加 `over == "bag"` 分支：
   落在**另一张袋子图标**上 → `_reorder_bag()`；落在袋子空白处 → 不做事
   （"随手一放"没有语义，别硬给它一个位置）。
2. **`_drag_hint()`** 补 bag 分支：拖到袋子上时提示「放到「XX」的位置」，
   而不是「拖到书页上放下」。
3. **`_bag_icon_at()`** 用它判"落点压着哪张卡"。查一下它现在返回什么。

⚠️ 落点压着**同一件**（同 bag_index）时不要重排 —— 拖回自己身上等于没动，
   而 list-move 到自身位置会算出奇怪的结果。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 1) finish_drag 的 bag 分支
old = u"""		# 从袋子拖到书页 → 摆放。没落在格盘上就当没拖过（东西还在袋子里）。
		if over == "page" and spot.x >= 0:
			_do_place(int(d.get("id", 0)), spot, String(d.get("name", "")))
		return"""
new = u"""		# ★ 第四十一/四十二改：**袋子内拖动 = 换位置**。
		#
		#   原来这里只有 `over == "page"` 一个分支，其余无条件 return ——
		#   于是「把剑拖到袋子另一处」什么都不发生，图标弹回原位。
		#   用户报的「还是不能拖动换位置」就是这一条。
		#
		#   落在**另一张卡**上 → 重排到它的位置；落在袋子空白处 → 不做事
		#   （"随手一放"没有语义，硬给一个位置反而会打乱玩家刚摆好的顺序）。
		if over == "bag":
			var src_bag := int(d.get("bag_index", -1))
			var dst_icon := int(_drop_bag)
			if dst_icon >= 0 and dst_icon < _bag_icons.size():
				var dst_bag := _stash_index_of_bag(dst_icon)
				# 拖回自己（同一 bag_index）不作处理：等于没动。
				if src_bag >= 0 and dst_bag >= 0 and src_bag != dst_bag:
					_reorder_bag(src_bag, dst_bag)
			return
		# 从袋子拖到书页 → 摆放。没落在格盘上就当没拖过（东西还在袋子里）。
		if over == "page" and spot.x >= 0:
			_do_place(int(d.get("id", 0)), spot, String(d.get("name", "")))
		return"""
assert old in s, "FINISH"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- 2) 由图标下标取 bag_index
old_of = u"""## 第 `icon_idx` 张图标对应 `_stash` 的哪一格。"""
new_of = u"""## 第 `icon_idx` 张图标指向后端的哪个 `bag_index`。
##
## 与 `_stash_index_of()` 的区别：那个给的是 `_stash` 数组下标（查详情/查配方用），
## 这个给的是**后端背包下标**（重排、升阶、合成用）。
func _stash_index_of_bag(icon_idx: int) -> int:
	if icon_idx < 0 or icon_idx >= _bag_icons.size():
		return -1
	var card: Control = _bag_icons[icon_idx]
	if card == null or not is_instance_valid(card):
		return -1
	return int(card.get_meta("bag_index", -1))


## 第 `icon_idx` 张图标对应 `_stash` 的哪一格。"""
assert old_of in s, "HELPER"
s = s.replace(old_of, new_of, 1)

# ---------------------------------------------------------------- 3) _drag_hint 认识 bag
old_hint = u"""	if _drop_cell.x < 0:
		return "拖到书页上放下「%s」" % nm"""
new_hint = u"""	# ★ 第四十二改：先看是不是落在**袋子**上。
	#   原来只判 `_drop_cell.x < 0` 就说"拖到书页上" —— 袋子里的落点
	#   `_drop_cell` 恒为 -1，于是拖到袋子上也显示"拖到书页上"，
	#   玩家以为袋子不能放，干脆不试。
	if _drag_over == "bag":
		var di := int(_drop_bag)
		if di >= 0 and di < _bag_icons.size():
			var dsi := _stash_index_of(di)
			if dsi >= 0 and dsi < _stash.size():
				var dname := String((_stash[dsi] as Dictionary).get("name", ""))
				var sb := int(_drag.get("bag_index", -1))
				var db := _stash_index_of_bag(di)
				if sb == db:
					return "放回原处"
				return "放到「%s」的位置" % dname
		return "拖到书页上放下「%s」" % nm
	if _drop_cell.x < 0:
		return "拖到书页上放下「%s」" % nm"""
assert old_hint in s, "HINT"
s = s.replace(old_hint, new_hint, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_REORDER_WIRE_OK")

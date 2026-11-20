# -*- coding: utf-8 -*-
"""第三十三改 · 需求 2：道具袋改成「像放在桌子上」——自由散放、**不堆叠**。

## 用户原话
「图1道具袋子的道具不是一排一排的整齐排列着，是像放在桌子上一样可以随意的放着，
  相同的道具也不是堆叠在一起」

两件事：
1. **不要 4 列网格**：现在是 `col_i = i % 4`、`row_i = i / 4`，整整齐齐排成方阵。
2. **相同道具不堆叠**：现在 C++ 的 `BAG_STACK_MAX = 9` 会把同 id 同品级合并成一格，
   界面再画一个 `×N` 角标。用户要的是"两瓶红药水 = 两个图标各占一块位置"。

## 关于第 2 点的边界

堆叠是**数据层**规则（`bag_data.h` 的 `BAG_STACK_MAX`、`bag_find_stackable`），
改它牵动存档兼容、容量语义、C++ 的 `bag_add` / `use_item` 全部路径 ——
而且 `verify_bag.gd` 有一组断言专门守"同类堆到 9 就开新格"。

所以这一版只改**表现层**：把「一格多件」在袋子里**摊成多个图标**，
每个图标独立占位、独立可拖。这样：

- 玩家看到的确实是"两瓶红药水分开放"（需求满足）；
- 数据层不变、存档不变、拖拽语义不变（拖走其中一瓶，后端 count 减 1）；
- 袋子装不下时仍然按 BAG_CAP 算（摊开后件数会变多，那是渲染层的选择）。

⚠️ 摊开之后 `_bag_icons[i]` 的下标**不再等于** `_stash` 的下标。
   探针大量用 `_bag_icons[0]` 做拖拽，所以每个 card 必须记下自己指向哪一格
   （`card.set_meta("bag_index", ...)`），并且在 `_on_bag_icon_input`
   里改用它 —— 否则拖第 3 瓶会去动第 1 格。

## 摆放算法：确定性散放

不能真随机（每次 refresh 都跳位会让人以为道具在乱动）。
用一个**按 bag_index 定种子**的哈希决定偏移，再加上一点"手放"的歪斜：

```
x = slot_x + jitter_x(idx)      // 在格内 ±22% 范围
y = slot_y + jitter_y(idx)
rot = jitter_rot(idx)           // ±7°（Control 的 rotation）
```

槽位本身仍按"桌面"的思路算：**4 列、行距比列距略大、整体居中**，
但因为每个图标有自己的偏移和轻微旋转，读起来是一摊东西而不是方阵。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 常量
old = u"""const BAG_COLS := 4
const BAG_ROWS := 3
const BAG_GAP := 6.0"""
new = u"""const BAG_COLS := 4
const BAG_ROWS := 3
const BAG_GAP := 6.0

## 桌面式散放的抖动幅度（占图标边长的比例）与最大旋转角（弧度）。
##
## ★ 第三十三改（用户：「像放在桌子上一样可以随意的放着」）：
##   原来 `col_i = i % 4` / `row_i = i / 4` 排成方阵，一眼就是"格子"。
##   这里给每件道具一点**确定性**的位移与歪斜 —— 用 bag_index 当种子，
##   所以每次 refresh 位置不变（真随机会让人以为道具在乱动）。
const BAG_JITTER := 0.20        ## 位移幅度（×图标边长）
const BAG_TILT := 0.12          ## 最大旋转（弧度，≈7°）"""
assert old in s, "CONST"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- 摊开 + 散放
old_build = u"""	for i in range(_stash.size()):
		var card := _make_bag_icon(i, isz)
		var col_i: int = i % BAG_COLS
		var row_i: int = floori(float(i) / float(BAG_COLS))
		card.position = Vector2(ox + float(col_i) * (isz + gap),
			oy + float(row_i) * (isz + gap))
		_box.add_child(card)
		_bag_icons.append(card)"""
new_build = u"""	# ★ 第三十三改：**同款不堆叠** —— 一格 count=N 摊成 N 个图标。
	#
	#   用户要的是"两瓶红药水分开放"，而堆叠是数据层规则（`BAG_STACK_MAX`，
	#   牵动存档与 bag_add 全路径，另有 verify_bag 一组断言守着），这一版只改表现。
	#   每个摊出来的图标仍然指向**同一个** bag_index，
	#   拖走任意一个 = 后端 count 减 1，语义不变。
	var slots: Array = []      ## 每一项: [bag_index, stash_index]
	for si in range(_stash.size()):
		var c := maxi(1, int((_stash[si] as Dictionary).get("count", 1)))
		for _k in range(c):
			slots.append([int((_stash[si] as Dictionary).get("bag_index", si)), si])

	for i in range(slots.size()):
		var bag_i := int(slots[i][0])
		var si2 := int(slots[i][1])
		var card := _make_bag_icon(si2, isz)
		# ⚠️ 下标已经不等于 `_stash` 下标了：卡片必须自己记住指向哪一格。
		card.set_meta("bag_index", bag_i)
		card.set_meta("stash_index", si2)
		# 每个摊开的实例是否还显示 ×N？不显示 —— 摊开之后每件都是"1 件"。
		var cnt_lbl: Node = card.get_node_or_null("CountBadge")
		if cnt_lbl != null:
			(cnt_lbl as Label).visible = false
		var col_i: int = i % BAG_COLS
		var row_i: int = floori(float(i) / float(BAG_COLS))
		var base := Vector2(ox + float(col_i) * (isz + gap),
			oy + float(row_i) * (isz + gap))
		# 桌面式抖动：按 bag_index + 第几件 定种子，同一件每次都在同一位置。
		var seedv: int = bag_i * 97 + i * 31
		var jx: float = _jitter(seedv, 1) * BAG_JITTER * isz
		var jy: float = _jitter(seedv, 2) * BAG_JITTER * isz
		card.position = base + Vector2(jx, jy)
		card.pivot_offset = Vector2(isz, isz) * 0.5
		card.rotation = _jitter(seedv, 3) * BAG_TILT
		_box.add_child(card)
		_bag_icons.append(card)"""
assert old_build in s, "BUILD"
s = s.replace(old_build, new_build, 1)

# ---------------------------------------------------------------- 抖动函数
old_make = u"""func _make_bag_icon(idx: int, sz: float) -> Control:"""
new_make = u"""## 确定性伪随机：同一个种子 + 同一个通道永远给同一个 [-1,1] 值。
##
## 为什么不用 `randf()`：袋子每次 refresh 都重建图标，真随机会让道具
## 每次刷新都换位置 —— 玩家会以为它在动。这里用整数位混合，纯函数、无状态。
func _jitter(seedv: int, ch: int) -> float:
	var x: int = (seedv * 73856093) ^ (ch * 19349663)
	x = (x ^ (x >> 13)) * 1274126177
	x = x ^ (x >> 16)
	return float(absi(x) % 2000) / 1000.0 - 1.0


func _make_bag_icon(idx: int, sz: float) -> Control:"""
assert old_make in s, "MAKE"
s = s.replace(old_make, new_make, 1)

# ---------------------------------------------------------------- 角标命名（便于摊开时隐藏）
old_badge = u"""	if cnt > 1:
		var badge := UiKit.make_label("×%d" % cnt, UiKit.fs(int(10.0 * _s), _s), MtPalette.GOLD)"""
new_badge = u"""	if cnt > 1:
		var badge := UiKit.make_label("×%d" % cnt, UiKit.fs(int(10.0 * _s), _s), MtPalette.GOLD)
		badge.name = "CountBadge"   # 摊开时按名字找到它并隐藏"""
assert old_badge in s, "BADGE"
s = s.replace(old_badge, new_badge, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_BAG_SCATTER_OK")

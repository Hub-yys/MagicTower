# -*- coding: utf-8 -*-
"""第七十四改：修两件事。

## ① 左右顺序：用户要「等号左边是合成后的道具，右边是材料」

用户的两次原话：

- 「左边是合成后的物品，右边是合成需要的道具」
- 「为什么左右都能搞反，我说了等号左边是合成后的道具，右边是合成所需的道具」

我之前一直按 `X + Y = Z`（输入在左、输出在右）画 —— 那是数学式的读法，
但**用户要的是`Z = X + Y`**（结果在左）。

改 `RecipeView._draw()` 的绘制顺序：先画 **output**，再画 `=`，再画 inputs
（多个输入之间仍用 `+`）。

## ② 「材料够了但点合成没反应」

`_on_craft_action()` 里：

```gdscript
if src == "bag":
    ...
    if kind == "merge":  ... 合成
elif src == "page":
    if kind == "upgrade": ... 升阶
    # ← merge 没有分支，什么都不做
```

用户右键点的是**书页上**那瓶药水（截图标题栏是「红药水 1×1」），
于是 `src == "page"`、`kind == "merge"` —— **落进空分支，静默无反应**。

补上：书页上的药水也能合成（另一瓶从袋里找，`book_index` 传书页下标、
`bag_index` 传伙伴）。

⚠️ C++ 的 `merge_book_item(bag_index_a, book_index_b, bag_index_c)` 签名是
   「A 在袋里 / B 在书页上 / C 在袋里」。书页上的那瓶必须走 `book_index_b`，
   所以这里要**换参数位置**，不能把书页下标塞进 `bag_index_a`。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- ① 绘制顺序：Z = X + Y
old_draw = u"""		var y: float = (size.y - ic) * 0.5
		var x: float = 2.0 * sc
		var first := true
		for it in ins:
			if not first:
				_draw_op(f, x, y, ic, ops, "+", sc)
				x += ops + gap
			first = false
			_draw_icon(it, x, y, ic, sc, f)
			x += ic + gap
		# 等号 / 省略号
		x += gap * 0.5
		_draw_op(f, x, y, ic, ops, String(recipe.get("symbol", "=")), sc)
		x += ops + gap + gap * 0.5
		_draw_icon(out, x, y, ic, sc, f)"""
new_draw = u"""		# ★ 第七十四改：**结果在左、材料在右** —— `Z = X + Y`。
		#
		#   用户两次强调：「左边是合成后的道具，右边是合成所需的道具」。
		#   之前按 `X + Y = Z` 画（数学式读法），左右反了。
		var y: float = (size.y - ic) * 0.5
		var x: float = 2.0 * sc
		# ① 结果
		_draw_icon(out, x, y, ic, sc, f)
		x += ic + gap * 0.6
		# ② 等号 / 省略号
		_draw_op(f, x, y, ic, ops, String(recipe.get("symbol", "=")), sc)
		x += ops + gap * 0.6
		# ③ 材料（多个之间用 +）
		var first := true
		for it in ins:
			if not first:
				_draw_op(f, x, y, ic, ops, "+", sc)
				x += ops + gap
			first = false
			_draw_icon(it, x, y, ic, sc, f)
			x += ic + gap"""
assert old_draw in s, "DRAW"
s = s.replace(old_draw, new_draw, 1)

# ---------------------------------------------------------------- ② 书页侧补 merge
old_page = u"""	elif src == "page":
		if idx < 0 or idx >= _placements.size():
			return
		var book_i := int((_placements[idx] as Dictionary).get("index", -1))
		if String(_craft_kind) == "upgrade":"""
new_page = u"""	elif src == "page":
		if idx < 0 or idx >= _placements.size():
			return
		var book_i := int((_placements[idx] as Dictionary).get("index", -1))
		# ★ 第七十四改：**书页上的药水也要能合成**。
		if String(_craft_kind) == "merge":
			# 另一瓶从袋里找（同款同品级、不是书页上这件）。
			var p_pl: Dictionary = _placements[idx]
			var partner := _find_merge_partner_for_book(p_pl)
			if partner < 0:
				toast("袋里没有可一起合成的同款药水", MtPalette.DIM)
				return
			_hide_craft()
			# ⚠️ 参数顺序：`merge_book_item(bag_a, book_b, bag_c)`。
			#   书页上这瓶走 `book_index_b`，伙伴走 `bag_index_c`。
			_do_merge(-1, book_i, partner)
			return
		if String(_craft_kind) == "upgrade":"""
assert old_page in s, "PAGE"
s = s.replace(old_page, new_page, 1)

# ---------------------------------------------------------------- ③ 辅助：为书页上的药水找伙伴
old_fp = u"""## 袋里能与 `bag_index` 合成的另一瓶（同款、同品级、不是自己）。"""
new_fp = u"""## 袋里能与「书页上这件」合成的另一瓶（同款、同品级）。
##
## 书页上的条目用 `id`（书页 id 空间）与 `grade`；袋里用 `item_id`。
## 两者要换到同一空间比较 —— 用 C++ 已经给过的 `is_potion` + 数量筛选后再比 id 太绕，
## 这里直接用书页件的 `item_id`（`placements` 里没有该字段时退回按 id 反查）。
func _find_merge_partner_for_book(pl: Dictionary) -> int:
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
	return -1


## 袋里能与 `bag_index` 合成的另一瓶（同款、同品级、不是自己）。"""
assert old_fp in s, "FIND"
s = s.replace(old_fp, new_fp, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_ZXY_OK")

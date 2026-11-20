# -*- coding: utf-8 -*-
"""第三十九改：拖拽时把「**为什么放不下**」直接写在副标题上。

## 为什么需要

修好 `reason` 之后，松手时能 toast「这里没有书页」了 —— 但那是**事后**。
玩家拖动过程中看到的只有：影子跟着走、落点框变**红**。红色是"不行"，
不告诉他"为什么不行、该怎么办"。

而 `_drag_fits()` 里其实**已经判完了**同一件事（`_page_owner(gx,gy) < 0`），
只是结果被压成一个 bool。把它展开成一句人话就行：

| 情形 | 提示 |
|---|---|
| 落点在格盘外 | 拖到书页上 |
| 有格没铺页 | 这几格没有书页 —— 先铺一张 |
| 有别的物件占着 | 这里被「XXX」占着 |
| 都行 | 松手放下「XXX」 |

## 判据只在表现层做一次，**不复制 C++ 规则**

这里判的是"几何上看起来行不行"，与 `_drag_fits()` 完全同一套（同一个函数内部），
而**真正的裁决仍然在 `book_can_place()`**。松手后照样走 C++，失败了按 `reason` 报。

⚠️ 不要在这里另写一份"能不能放"的规则 —— 那正是 `is_weapon` 那次分叉的复现方式。
   只**解释** `_drag_fits()` 的结论，不**替代**它。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 新增：解释函数
old = u"""## 某张书页摆到 `at` 时，几何上看得过去吗？"""
new = u"""## 拖拽中副标题的那句话：**为什么放不下 / 松手会怎样**。
##
## ★ 第三十九改。`_drag_fits()` 只给 bool，玩家看到的是"框变红了"——
##   红色说明"不行"，不说明"为什么、怎么办"。而判据就在同一个函数里，
##   展开成一句话几乎是免费的。
##
## ⚠️ 这里只**解释** `_drag_fits()` 的结论，不另外判一次规则。
##   真正的裁决始终在 C++ `book_can_place()`，松手后按 `reason` 报。
func _drag_hint() -> String:
	if _drag.is_empty():
		return ""
	var nm := String(_drag.get("name", "这件东西"))
	if String(_drag.get("kind", "")) == "pagebody":
		var pi := int(_drag.get("index", -1))
		var pname := "书页"
		if pi >= 0 and pi < _pages.size():
			pname = String((_pages[pi] as Dictionary).get("name", "书页"))
		if _drop_cell.x < 0:
			return "把「%s」拖到格盘上" % pname
		if _drag_fits():
			return "松手铺上「%s」" % pname
		return "这里放不下这张页"
	if _drop_cell.x < 0:
		return "拖到书页上放下「%s」" % nm
	var w := maxi(1, int(_drag.get("w", 1)))
	var h := maxi(1, int(_drag.get("h", 1)))
	# 先看有没有格没铺页 —— 这是"拖不动"最常见的那个原因，优先说它。
	for gy in range(_drop_cell.y, _drop_cell.y + h):
		for gx in range(_drop_cell.x, _drop_cell.x + w):
			if _page_owner(gx, gy) < 0:
				return "这几格没有书页 —— 先铺一张页再放「%s」" % nm
	var skip := int(_drag.get("index", -1)) \\
		if String(_drag.get("kind", "")) == "page" else -1
	if not _area_free(_drop_cell.x, _drop_cell.y, w, h, skip):
		var who := _occupant_name(_drop_cell.x, _drop_cell.y, w, h, skip)
		if who.is_empty():
			return "这里被别的东西占着"
		return "这里被「%s」占着" % who
	if _drag_fits():
		return "松手放下「%s」" % nm
	return "这里放不下"


## 落点矩形里第一件挡路的东西叫什么（只用于提示文案）。
func _occupant_name(x: int, y: int, w: int, h: int, skip: int) -> String:
	for i in range(_placements.size()):
		if i == skip:
			continue
		var p: Dictionary = _placements[i]
		var px := int(p.get("x", 0))
		var py := int(p.get("y", 0))
		var pw := maxi(1, int(p.get("w", 1)))
		var ph := maxi(1, int(p.get("h", 1)))
		if px < x + w and x < px + pw and py < y + h and y < py + ph:
			return String(p.get("name", ""))
	return ""


## 某张书页摆到 `at` 时，几何上看得过去吗？"""
assert old in s, "HINT"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_HINT_OK")

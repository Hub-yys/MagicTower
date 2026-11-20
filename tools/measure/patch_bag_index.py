# -*- coding: utf-8 -*-
"""第三十四改：摊开之后，**所有按下标取 `_stash` 的地方**都要用卡片自带的 `stash_index`。

## 为什么必须改

第三十三改把「一格 count=N」摊成 N 个图标之后，`_bag_icons[i]` 的下标
**不再等于** `_stash` 的下标。而现有代码有三处把它当同义词：

| 位置 | 现在 | 会怎样 |
|---|---|---|
| `_on_bag_icon_input` | `_begin_drag("stash", idx, grab)` | 拖第 3 瓶却去动第 1 格 |
| `_show_craft("bag", idx)` | 右键查合成 | 弹出的是**别的道具**的配方 |
| `_on_bag_icon_hover` | `_stash[idx]` | 详情行显示错的东西 |

正确做法：卡片上已经在 `_rebuild_bag()` 里 `set_meta("bag_index")` /
`set_meta("stash_index")`，这三处一律**先读 meta**、读不到才退回下标。

⚠️ `_bag_icons` 的**下标**仍然要传（拖拽影子要按它找卡片），
   但"这是袋子里的哪一格"必须用 `stash_index`。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 输入
old = u"""	if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
		_show_craft("bag", idx)
		accept_event()
		return
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if idx < 0 or idx >= _bag_icons.size():
		return
	var card: Control = _bag_icons[idx]
	if card == null or not is_instance_valid(card):
		return
	var sz := Vector2(maxf(1.0, card.size.x), maxf(1.0, card.size.y))
	var grab := Vector2(mb.position.x / sz.x, mb.position.y / sz.y)
	# 事件坐标是图标卡的局部坐标；`_update_drag()` 要的是本面板坐标。
	# 注意 `card.position` 在 `_rebuild_bag()` 里已经算进了 `_bag_area.position`，
	# 所以这里只再叠 `_box.position`，不要再加一次袋子原点。
	_pointer = _box.position + card.position + mb.position
	_begin_drag("stash", idx, grab)
	get_viewport().set_input_as_handled()"""
new = u"""	# ★ 第三十四改：`idx` 是 `_bag_icons` 的下标，摊开后**不等于** `_stash` 下标。
	#   卡片在 `_rebuild_bag()` 里记了自己的 `stash_index`，这里必须读它。
	var si := _stash_index_of(idx)
	if si < 0:
		return
	if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
		_show_craft("bag", si)
		accept_event()
		return
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if idx < 0 or idx >= _bag_icons.size():
		return
	var card: Control = _bag_icons[idx]
	if card == null or not is_instance_valid(card):
		return
	var sz := Vector2(maxf(1.0, card.size.x), maxf(1.0, card.size.y))
	var grab := Vector2(mb.position.x / sz.x, mb.position.y / sz.y)
	# 事件坐标是图标卡的局部坐标；`_update_drag()` 要的是本面板坐标。
	# 注意 `card.position` 在 `_rebuild_bag()` 里已经算进了 `_bag_area.position`，
	# 所以这里只再叠 `_box.position`，不要再加一次袋子原点。
	_pointer = _box.position + card.position + mb.position
	_begin_drag("stash", si, grab)
	get_viewport().set_input_as_handled()


## 第 `icon_idx` 张图标对应 `_stash` 的哪一格。
##
## 摊开之后两者不再一一对应（一格 count=N 会变成 N 张卡片）。
## 卡片上由 `_rebuild_bag()` 写入 `stash_index`；取不到时才退回下标本身
## （兼容"没摊开"的情况，也兼容老代码路径）。
func _stash_index_of(icon_idx: int) -> int:
	if icon_idx < 0 or icon_idx >= _bag_icons.size():
		return -1
	var card: Control = _bag_icons[icon_idx]
	if card == null or not is_instance_valid(card):
		return -1
	var v: Variant = card.get_meta("stash_index", icon_idx)
	return int(v)"""
assert old in s, "INPUT"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- 悬停
old_h = u"""func _on_bag_icon_hover(idx: int) -> void:
	if idx < 0 or idx >= _stash.size():
		return
	var it: Dictionary = _stash[idx]"""
new_h = u"""func _on_bag_icon_hover(idx: int) -> void:
	# ★ 第三十四改：`idx` 是图标下标，先翻成 `_stash` 下标。
	var si := _stash_index_of(idx)
	if si < 0 or si >= _stash.size():
		return
	var it: Dictionary = _stash[si]"""
assert old_h in s, "HOVER"
s = s.replace(old_h, new_h, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_BAG_INDEX_OK")

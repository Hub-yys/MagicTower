# -*- coding: utf-8 -*-
"""第七十改：拖第 2 瓶却移动第 1 瓶 —— `_bag_sub_of_drag()` 永远返回第一张卡。

## 用户

「我拖拽这个怎么变成了移动另外一个？」

## 根因

```gdscript
func _bag_sub_of_drag(stash_idx: int) -> int:
    for c in _bag_icons:
        if int(c.get_meta("stash_index", -1)) == stash_idx:
            best = int(c.get_meta("bag_sub", 0))
            break            # ← 总是取第一张
```

同格摊开 N 张卡，它们的 `stash_index` **完全相同**（都指向同一格），
只有 `bag_sub` 不同。这个函数按 `stash_index` 找、找到就 break，
于是永远返回 **sub=0** —— 拖第 2 瓶时，落位落在 `(bag_index, 0)`，
移走的是第 1 瓶的位置。

## 改法

按 **图标下标** 找，不按 `stash_index`：`_on_bag_icon_input(event, idx)`
本来就握着被点的那张卡的下标，直接读它的 meta 即可，不需要遍历。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# 1) 去掉旧函数，换成按图标下标取
old_fn = u"""func _bag_sub_of_drag(stash_idx: int) -> int:
	var best := 0
	for c in _bag_icons:
		if c == null or not is_instance_valid(c):
			continue
		if int((c as Control).get_meta("stash_index", -1)) == stash_idx:
			best = int((c as Control).get_meta("bag_sub", 0))
			break
	return best"""
new_fn = u"""func _bag_sub_of_icon(icon_idx: int) -> int:
	# ★ 第七十改：**必须按图标下标取**，不能按 `stash_index` 遍历。
	#
	#   同格摊开的 N 张卡 `stash_index` 完全相同（都指向同一格），
	#   只有 `bag_sub` 不同。原来按 `stash_index` 找、找到就 break ⇒
	#   永远返回 sub=0 ⇒ 拖第 2 瓶时移动的是第 1 瓶的位置
	#   （用户：「我拖拽这个怎么变成了移动另外一个？」）。
	if icon_idx < 0 or icon_idx >= _bag_icons.size():
		return 0
	var c: Control = _bag_icons[icon_idx]
	if c == null or not is_instance_valid(c):
		return 0
	return int(c.get_meta("bag_sub", 0))"""
assert old_fn in s, "FN"
s = s.replace(old_fn, new_fn, 1)

# 2) 调用点：把图标下标传进去
old_call = u"""	_pointer = _box.position + card.position + mb.position
	_begin_drag("stash", si, grab)"""
new_call = u"""	_pointer = _box.position + card.position + mb.position
	# ★ 第七十改：把**图标下标**也带进去 —— 同格多张卡靠它区分 `bag_sub`。
	_begin_drag("stash", si, grab, idx)"""
assert old_call in s, "CALL"
s = s.replace(old_call, new_call, 1)

# 3) `_begin_drag` 签名加参数
old_sig = u"""func _begin_drag(kind: String, index: int, grab_n: Vector2) -> void:"""
new_sig = u"""func _begin_drag(kind: String, index: int, grab_n: Vector2, icon_idx: int = -1) -> void:"""
assert old_sig in s, "SIG"
s = s.replace(old_sig, new_sig, 1)

# 4) 用 icon_idx 取 sub
s = s.replace(u""""bag_sub": _bag_sub_of_drag(index),""",
              u""""bag_sub": _bag_sub_of_icon(icon_idx),""", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_SUBFIX_OK")

# -*- coding: utf-8 -*-
"""第六十八改：`_bag_pos` 的键粒度错了 —— 用 `bag_index` 导致**摊开的多张卡重叠**。

## 铁证

一份 `攻击宝石 ×2` + `红药水 ×2` + `防御宝石 ×1` 的存档，摊开后是 5 张卡
（宝石那格摊 2 张、药水那格摊 2 张）。拖其中一张宝石到空处：

```
松手后：
   卡片[0] bag_index=0 -> 攻击宝珠  pos=(333.4144, 161.9925)
   卡片[1] bag_index=0 -> 攻击宝珠  pos=(333.4144, 161.9925)   ← 完全重叠
```

两张卡**叠在了同一个坐标**。视觉上就是"两瓶变成一瓶"。

## 根因：键的粒度不匹配

- 摊开的 N 张卡是**N 个独立实体**，各占一个位置；
- 但 `_bag_pos` 的键是 `bag_index`（一格），**一格只有一个位置**。

于是给其中一张设位置，同格的另一张也跟着跳过去。

## 改法

键改成 **(bag_index, 这一格摊开后的第几张)** `Vector2i`：

```gdscript
_bag_pos[Vector2i(bag_index, sub)] = ...
```

`sub` 是这一格在摊开序列里的序号（0..count-1），由 `_rebuild_bag()` 算。
`_sync_bag_order()` 里的清理判据也一并改成按 `(bag_index, sub)` 检查。

⚠️ `sub` 用"这一格的摊开序号"而不是"全局卡片下标"：
   后者会随别的道具增删而漂移（前面的道具少一件，后面所有卡的 sub 全变），
   位置就会乱跳。按格内序号则只在这一格**件数变化**时受影响 —— 那是可接受的。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 1) 摊开时记录 sub
old_slots = u"""	var slots: Array = []      ## 每一项: [bag_index, stash_index]
	for bi in _bag_order:
		if not by_bag.has(bi):
			continue
		var si0: int = int(by_bag[bi])
		var c := maxi(1, int((_stash[si0] as Dictionary).get("count", 1)))
		for _k in range(c):
			slots.append([int(bi), si0])"""
new_slots = u"""	var slots: Array = []      ## 每一项: [bag_index, stash_index, 格内序号]
	for bi in _bag_order:
		if not by_bag.has(bi):
			continue
		var si0: int = int(by_bag[bi])
		var c := maxi(1, int((_stash[si0] as Dictionary).get("count", 1)))
		for k in range(c):
			# ★ 第六十八改：带上**格内序号**。摊开的 N 张卡是 N 个独立实体，
			#   各占一个位置；只用 bag_index 当键会让同格的两张卡叠在一起
			#   （实测：拖一张宝石，两张都跳到同一坐标 —— 看着像"少了一件"）。
			slots.append([int(bi), si0, k])"""
assert old_slots in s, "SLOTS"
s = s.replace(old_slots, new_slots, 1)

# ---------------------------------------------------------------- 2) 使用 (bag_index, sub) 作键
old_use = u"""	for i in range(slots.size()):
		var bag_i := int(slots[i][0])
		var si2 := int(slots[i][1])"""
new_use = u"""	for i in range(slots.size()):
		var bag_i := int(slots[i][0])
		var si2 := int(slots[i][1])
		var sub := int(slots[i][2])
		var pos_key := Vector2i(bag_i, sub)"""
assert old_use in s, "USE"
s = s.replace(old_use, new_use, 1)

old_pos = u"""		if _bag_pos.has(bag_i):
			var np: Vector2 = _bag_pos[bag_i]"""
new_pos = u"""		if _bag_pos.has(pos_key):
			var np: Vector2 = _bag_pos[pos_key]"""
assert old_pos in s, "POS"
s = s.replace(old_pos, new_pos, 1)

# 种子也要带 sub，否则同格两张卡的抖动一样（叠在一起时看不出区别）
old_seed = u"""		var seedv: int = bag_i * 97 + i * 31"""
new_seed = u"""		var seedv: int = bag_i * 97 + i * 31 + sub * 7"""
assert old_seed in s, "SEED"
s = s.replace(old_seed, new_seed, 1)

# 卡片的 meta 也记 sub（落位与调试都要）
old_meta = u"""		card.set_meta("bag_index", bag_i)
		card.set_meta("stash_index", si2)"""
new_meta = u"""		card.set_meta("bag_index", bag_i)
		card.set_meta("stash_index", si2)
		card.set_meta("bag_sub", sub)"""
assert old_meta in s, "META"
s = s.replace(old_meta, new_meta, 1)

# ---------------------------------------------------------------- 3) 落位时用 (bag_index, sub)
old_drop = u"""	var src_bag := int(d.get("bag_index", -1))
			if src_bag >= 0:
				_drop_bag_at_pointer(src_bag)"""
new_drop = u"""	var src_bag := int(d.get("bag_index", -1))
			var src_sub := int(d.get("bag_sub", 0))
			if src_bag >= 0:
				_drop_bag_at_pointer(src_bag, src_sub)"""
if old_drop not in s:
    old_drop = u"""			var src_bag := int(d.get("bag_index", -1))
			if src_bag >= 0:
				_drop_bag_at_pointer(src_bag)"""
assert old_drop in s, "DROP_CALL"
s = s.replace(old_drop, new_drop, 1)

old_fn = u"""func _drop_bag_at_pointer(bag_index: int) -> void:"""
new_fn = u"""func _drop_bag_at_pointer(bag_index: int, sub: int) -> void:"""
assert old_fn in s, "FN"
s = s.replace(old_fn, new_fn, 1)

s = s.replace(
    u"""	_bag_pos[bag_index] = Vector2(local.x / _bag_area.size.x, local.y / _bag_area.size.y)""",
    u"""	_bag_pos[Vector2i(bag_index, sub)] = Vector2(local.x / _bag_area.size.x,
		local.y / _bag_area.size.y)""", 1)

# 提到最前也用 (bag_index, sub)
s = s.replace(u"""	_bag_z.erase(bag_index)
	_bag_z.append(bag_index)""",
              u"""	_bag_z.erase(Vector2i(bag_index, sub))
	_bag_z.append(Vector2i(bag_index, sub))""", 1)

# ---------------------------------------------------------------- 4) 清理判据
old_clean = u"""	var dead: Array = []
	for k in _bag_pos.keys():
		if not alive.has(int(k)):
			dead.append(k)"""
new_clean = u"""	var dead: Array = []
	for k in _bag_pos.keys():
		var ki: Vector2i = k
		if not alive.has(ki.x):
			dead.append(k)"""
assert old_clean in s, "CLEAN"
s = s.replace(old_clean, new_clean, 1)

old_z = u"""	var z2: Array = []
	for bi3 in _bag_z:
		if alive.has(int(bi3)):
			z2.append(int(bi3))
	_bag_z = z2"""
new_z = u"""	var z2: Array = []
	for bi3 in _bag_z:
		var kz: Vector2i = bi3
		if alive.has(kz.x):
			z2.append(kz)
	_bag_z = z2"""
assert old_z in s, "ZCLEAN"
s = s.replace(old_z, new_z, 1)

# ---------------------------------------------------------------- 5) 拖拽源要带 sub
old_src = u"""			"bag_index": int(it.get("bag_index", -1)),
			"is_material": bool(it.get("is_material", false)),"""
new_src = u"""			"bag_index": int(it.get("bag_index", -1)),
			# ★ 第六十八改：同格摊开的多张卡要靠 `bag_sub` 区分，否则位置共用。
			#   `index` 是 `_stash` 下标；同格多张卡要靠图标卡上的 meta 取 sub。
			"bag_sub": _bag_sub_of_drag(index),
			"is_material": bool(it.get("is_material", false)),"""
assert old_src in s, "SRC"
s = s.replace(old_src, new_src, 1)

# ---------------------------------------------------------------- 6) 辅助函数
old_helper = u"""## 落点是否**瞄准**了第 `icon_idx` 张图标的中心区。"""
new_helper = u"""## `_stash` 第 `stash_idx` 格此刻被拖的是**摊开后的第几张**。
##
## 同 `bag_index` 可能对应多张图标卡（一格 count=N 摊开），
## 自由摆放要给它们各记一个位置 —— 键是 `(bag_index, sub)`。
## 这里从 `_bag_icons` 里找 meta 匹配的那张；找不到返回 0。
func _bag_sub_of_drag(stash_idx: int) -> int:
	var best := 0
	for c in _bag_icons:
		if c == null or not is_instance_valid(c):
			continue
		if int((c as Control).get_meta("stash_index", -1)) == stash_idx:
			best = int((c as Control).get_meta("bag_sub", 0))
			break
	return best


## 落点是否**瞄准**了第 `icon_idx` 张图标的中心区。"""
assert old_helper in s, "HELPER2"
s = s.replace(old_helper, new_helper, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_SUBKEY_OK")

# -*- coding: utf-8 -*-
"""第四十四改：`_reorder_bag` 的 list-move 语义在「往后挪一位」时等于原地不动。

## 铁证

`_bag_order = [0, 1, 2]`（剑=0、宝石=1、药水=2），把剑（0）拖到宝石（1）上：

```
a = 0, b = 1
remove_at(0)  ->  [1, 2]
a < b 所以 b -= 1  ->  b = 0
insert(0, 0)  ->  [0, 1, 2]     ← 原地不动！
```

`[RD] src=0 dst_icon=2 icons=4 order=[0, 1, 2]` / `[RD] dst_bag=1` 之后顺序没变，
原因就是这一步。**这也是"拖了没反应"的最后一层。**

## 该怎么算

用户的直觉是「把这个放到那个**所在的位置**」，即**插入到对方的槽位**，
而不是"与对方交换"。两种都不对时要选一个能看见变化的：

- 往后拖（a < b）：删掉自己后，目标索引前移一位，**插到它的"后面"**才是"替换它的位置"
  → `insert(b)` （b 已经是前移后的下标，即原 b-1，插在它后面）
- 往前拖（a > b）：直接 `insert(b)` 即可（目标下标不因删除而变）

统一写法：**删除后 `insert(b)`，并且 a<b 时不再减 1**。

验证：`[0,1,2]`，拖 0 到 1 上 → remove(0) `[1,2]` → insert(1, 0) `[1,0,2]`
⇒ 剑跑到了宝石**后面**，视觉上确实换了位置。✓

再验证往前：`[1,0,2]`，拖 0（现在在 index 1）到 1（index 0）上 →
remove(1) `[1,2]` → insert(0, 0) `[0,1,2]` ⇒ 换回来了。✓
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""func _reorder_bag(src_bag: int, dst_bag: int) -> bool:
	_sync_bag_order()
	var a := _bag_order.find(src_bag)
	var b := _bag_order.find(dst_bag)
	if a < 0 or b < 0 or a == b:
		return false
	_bag_order.remove_at(a)
	# remove 之后若 a < b，目标位置前移了一位
	if a < b:
		b -= 1
	_bag_order.insert(b, src_bag)
	_rebuild_bag()
	_refresh_detail()
	return true"""
new = u"""func _reorder_bag(src_bag: int, dst_bag: int) -> bool:
	_sync_bag_order()
	var a := _bag_order.find(src_bag)
	var b := _bag_order.find(dst_bag)
	if a < 0 or b < 0 or a == b:
		return false
	_bag_order.remove_at(a)
	# ★ 第四十四改：这里原来写的是「a < b 就 b -= 1 再 insert」，那是**交换**语义，
	#   而往后挪一位时它算出来等于原地不动：
	#     [0,1,2] 拖 0 到 1 上 → remove(0) [1,2] → b=0 → insert(0,0) → [0,1,2]
	#   于是"拖了没反应"。用户要的是「把它放到那个位置」，即**插到对方之后**。
	#
	#   正确做法：删除后直接 `insert(b)`，**不做 b -= 1**。
	#   往后拖：b 是原下标，删除后目标前移一位，insert(b) 正好插在它后面；
	#   往前拖：b 不变，insert(b) 插在它前面。两种都是"替换它的位置"。
	_bag_order.insert(b, src_bag)
	_rebuild_bag()
	_refresh_detail()
	return true"""
assert old in s, "REORDER"
s = s.replace(old, new, 1)

# 撤掉调试打印
s = s.replace(u"""	print("[KD] kind=%s over=%s is_mat=%s is_pot=%s" % [kind, over, str(d.get("is_material", false)), str(d.get("is_potion", false))])
""", u"")
s = s.replace(u"""			print("[RD] src=%d dst_icon=%d icons=%d order=%s" % [src_bag, dst_icon, _bag_icons.size(), str(_bag_order)])
""", u"")
s = s.replace(u"""				print("[RD] dst_bag=%d" % dst_bag)
""", u"")

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_REORDER_MOVE_OK")

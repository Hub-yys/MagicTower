# -*- coding: utf-8 -*-
"""第四十三改：修 `_drop_bag` 被 `_cancel_drag()` 清空后仍在读它。

## 铁证

```
[FINISH-DBG] 进入 _finish_drag, ... over=bag drop_bag=2
[FINISH-DBG] cancel 之后 d.is_empty=false
[FINISH-DBG] 走到 bag 分支, over=bag _drop_bag=-1 _bag_icons=4   ← 变成 -1 了
```

`_finish_drag()` 开头明明已经存了一份：

```gdscript
# ⚠️ `_drop_bag` 必须在 `_cancel_drag()` 之前拿出来
var drop_bag := _drop_bag
_cancel_drag()
```

但我新加的 bag 分支写的是 `_drop_bag`（成员变量），不是 `drop_bag`（局部副本）。

**同一段注释下面，我第三次踩这个坑**（前两次是第六十三轮的材料升阶与药水合成）。
教训不是"记得存副本"，而是：**`_cancel_drag()` 之后一律不许读成员变量**。
把这句注释写死在新分支上方。

## 顺带：把调试打印撤掉
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# 1) bag 分支改用局部副本 drop_bag
old = u"""		print("[FINISH-DBG] 走到 bag 分支, over=%s _drop_bag=%d _bag_icons=%d" % [
			over, _drop_bag, _bag_icons.size()])
		if over == "bag":
			var src_bag := int(d.get("bag_index", -1))
			var dst_icon := int(_drop_bag)"""
new = u"""		if over == "bag":
			# ⚠️⚠️ 这里**必须**用 `drop_bag`（`_cancel_drag()` 之前存的局部副本），
			#   不能读成员 `_drop_bag` —— 它已经被 `_cancel_drag()` 清成 -1。
			#   本文件同一段注释下面，这个坑踩了三次（第六十三轮材料升阶、
			#   药水合成，以及这次的袋子重排）。
			#   **`_cancel_drag()` 之后一律不许读成员变量。**
			var src_bag := int(d.get("bag_index", -1))
			var dst_icon := drop_bag"""
assert old in s, "BRANCH"
s = s.replace(old, new, 1)

# 2) 撤掉调试打印
s = s.replace(u"""	print("[FINISH-DBG] 进入 _finish_drag, _drag=%s over=%s drop_bag=%d" % [
		str(_drag), _drag_over, _drop_bag])
""", u"")
s = s.replace(u"""	print("[FINISH-DBG] cancel 之后 d.is_empty=%s d=%s" % [str(d.is_empty()), str(d)])
""", u"")
s = s.replace(u"""				print("[REORDER-DBG] src_bag=%d dst_icon=%d dst_bag=%d order=%s" % [
					src_bag, dst_icon, dst_bag, str(_bag_order)])
""", u"")
s = s.replace(u"""					print("[REORDER-DBG] -> 调用 _reorder_bag 返回 %s" % str(_reorder_bag(src_bag, dst_bag)))
					print("[REORDER-DBG] order 之后 = %s" % str(_bag_order))""",
              u"""					_reorder_bag(src_bag, dst_bag)""")

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_DROPBAG_FIX_OK")

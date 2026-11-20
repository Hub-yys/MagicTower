# -*- coding: utf-8 -*-
"""第六十三改：袋子里的提示不再自相矛盾。

## 实测

```
step2 pointer=(337,672) over='bag' in_bag_hit=true 提示='拖到书页上放下「红药水」'
```

`over` 明明是 `bag`、指针也在袋子范围内，提示却说"拖到书页上"。
原因：`_drag_hint()` 的 bag 分支只在**指针压着一张卡**时返回"放到「X」的位置"，
否则**掉到下面的 `_drop_cell.x < 0` 分支** —— 而那分支的文案是写给格盘的。

自由摆放之后，"落在袋子空处"是完全正当的操作，文案应该是
「松手放在这里」。

## 改法

`_drag_hint()` 的 bag 分支补默认值：

| 情形 | 提示 |
|---|---|
| 压着另一张卡 | 松手放在「X」旁边 |
| 压着自己 | 放回原处 |
| 落在袋子空处 | **松手放在这里** |
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	if _drag_over == "bag":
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
		return "拖到书页上放下「%s」" % nm"""
new = u"""	if _drag_over == "bag":
		var di := int(_drop_bag)
		if di >= 0 and di < _bag_icons.size():
			var dsi := _stash_index_of(di)
			if dsi >= 0 and dsi < _stash.size():
				var dname := String((_stash[dsi] as Dictionary).get("name", ""))
				var sb := int(_drag.get("bag_index", -1))
				var db := _stash_index_of_bag(di)
				if sb == db:
					return "放回原处"
				return "松手放在「%s」旁边" % dname
		# ★ 第六十三改：落在袋子**空处**是正当操作（自由摆放），
		#   不能再掉到下面那个"拖到书页上"的分支 —— 那句是写给格盘的，
		#   而实测 `over='bag'` 时它照样会返回，提示与状态自相矛盾。
		return "松手放在这里\""""
assert old in s, "HINT"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_HINT2_OK")

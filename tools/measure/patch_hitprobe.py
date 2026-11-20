# -*- coding: utf-8 -*-
"""第六十一改：给 `verify_book_ui.gd` 加一条**命中测试**断言（防回归）。

## 为什么要单独一条

前几轮所有拖拽用例都"绿"，因为它们是**直接算中心点发事件**，而当时
卡片是 `Panel + StyleBoxFlat`，命中测试过得去。第五十改为「只显示道具本身」
把样式盒换成 `StyleBoxEmpty` 之后，`Panel.has_point()` 恒 false ——
**卡片一次都收不到 `gui_input`**，可所有现有断言依然全绿
（它们依赖的路径不同），用户那边就是"任何拖动都不行"。

这条断言直接查**命中测试本身**，与任何手势无关：

```
card.mouse_filter == STOP
card is Control（不是 Panel —— Panel 的命中按样式盒算）
```

两条一起，才能钉住"点得中"。
"""
import io

P = "tools/verify_book_ui.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	var order0: Array = (book.get("_bag_order") as Array).duplicate()"""
new = u"""	# ★ 第六十一改：**先验命中测试**，再看拖动结果。
	#
	#   第五十改为「只显示道具本身」把卡片从 `Panel + StyleBoxFlat` 换成
	#   `StyleBoxEmpty` —— 而 `Panel` 的命中测试**就是按样式盒算的**，
	#   空样式盒 ⇒ `has_point()` 恒 false ⇒ 卡片收不到任何鼠标事件。
	#   当时所有拖拽用例仍然全绿（它们直接算中心点发事件），
	#   用户那边却是"任何拖动都不行"。这条钉住真正的入口条件。
	var probe: Control = (book.get("_bag_icons") as Array)[0]
	_ok(probe.mouse_filter == Control.MOUSE_FILTER_STOP,
		"2-k-0a 袋子图标接收鼠标事件（mouse_filter == STOP）",
		"filter=%d" % probe.mouse_filter)
	# `Panel` 的命中按样式盒算 —— 一旦有人为了"去掉背景"把样式盒设空，
	# 卡片就会静默变成点不中的死块。所以**不允许**是 Panel。
	_ok(not (probe is Panel),
		"2-k-0b 袋子图标不是 Panel（Panel 的命中按样式盒算，设空即点不中）",
		"class=%s" % probe.get_class())
	_ok(probe.get_rect().has_point(probe.size * 0.5),
		"2-k-0c 图标中心在自身矩形内（命中区与绘制区一致）",
		"size=%s" % str(probe.size))

	var order0: Array = (book.get("_bag_order") as Array).duplicate()"""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

s = s.replace(u"const MIN_ASSERTIONS := 70", u"const MIN_ASSERTIONS := 73", 1)
s = s.replace(u"""		_ok(false, "2-k 需要 api")
		_skipped += 4""", u"""		_ok(false, "2-k 需要 api")
		_skipped += 3""", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_HITPROBE_OK")

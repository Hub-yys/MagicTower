# -*- coding: utf-8 -*-
"""第六十改：**根因** —— `StyleBoxEmpty` 让卡片点不中，所以任何拖动都不行。

## 铁证

```
HIT 样式盒类型 = StyleBoxEmpty
HIT card rect = [P: (1839.593, 629.6882), S: (117.1177, 117.1177)] mouse_filter=0
```

`mouse_filter=0`（STOP）是对的，矩形也正确 —— 但样式盒是 `StyleBoxEmpty`。

## 为什么这会让整张卡片失效

`Panel` 的命中测试走 `StyleBox.test_mask`（`_has_point` 的底层）——
**没有样式盒内容的区域不算"在控件内"**。`StyleBoxEmpty` 不画任何东西、
`test_mask` 恒为 false，于是：

```
mouse_filter = STOP
size = 117×117
get_global_rect() 正确
has_point() → false         ← 点击穿透过去
```

事件落到下面的 `BagView`（`MOUSE_FILTER_IGNORE`），再落到面板背景。
**卡片一次都收不到 `gui_input`** ⇒ `_begin_drag` 永不执行 ⇒ 任何拖动都不行。

而之前的验证为什么全绿：`dbg_bag_reorder.gd` 等脚本是**直接算中心点 push 事件**，
而 `push_input` 走的是 viewport 的 GUI 命中测试 —— 那些脚本能通过是因为
**当时样式盒还是 `StyleBoxFlat`**（第五十改之前）。第五十改把样式盒换成空之后，
我改的是"画什么"，没意识到它同时改了"能不能点中"。

## 改法

不用 `Panel`，换成一个自绘的 `Control` 子类（`BagCard`）：
`Control` 的命中测试是**纯矩形**（`_has_point` 默认按 size），与样式盒无关。

```gdscript
class BagCard extends Control:
    func _draw() -> void: pass      # 什么都不画
```

内容（贴图、品级框、数量角标）仍然是它的子节点，照常显示。

⚠️ 这是"看起来改样式，实际改了交互"的典型 ——
   凡是把 `Panel` 的样式盒换成空的场景，都必须同时检查命中测试。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 1) 新增 BagCard 内部类
old_cls = u"""## 道具袋的自绘控件（同 PageView 的理由）。
class BagView extends Control:"""
new_cls = u"""## 袋子里一件道具的**命中载体**。
##
## ★ 第六十改：这里原来直接用 `Panel`，为了"只显示道具本身"把样式盒设成
##   `StyleBoxEmpty` —— 而 `Panel` 的命中测试是**按样式盒**算的，
##   空样式盒 ⇒ `has_point()` 恒 false ⇒ 卡片一次都收不到 `gui_input`
##   ⇒ 任何拖动都不行（用户报的「不能自由拖拽」的真根因）。
##
##   `Control` 的命中测试是**纯矩形**（默认 `_has_point` 只看 size），
##   与样式盒无关。所以换成它，并且什么都不画 —— 内容全是子节点。
class BagCard extends Control:
	func _draw() -> void:
		pass


## 道具袋的自绘控件（同 PageView 的理由）。
class BagView extends Control:"""
assert old_cls in s, "CLASS"
s = s.replace(old_cls, new_cls, 1)

# ---------------------------------------------------------------- 2) 改用 BagCard
old_make = u"""	var card := Panel.new()
	card.size = Vector2(sz, sz)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	# ★ 第五十改（用户：「只显示道具本身，不需要道具周围的填充」）：
	#   卡片**不画任何样式盒**。原来这里挂的是
	#   `UiKit.panel_style(深色底, 描边, 8px 圆角)` —— 深色底 + 描边 + 圆角，
	#   而袋子的底色本来就是深色，那层卡片底色完全是重复的框架。
	#   现在画面上只剩贴图；卡片本身仍保留（接 gui_input / 有 size 做命中判定），
	#   只是它什么都不画。
	card.add_theme_stylebox_override("panel", StyleBoxEmpty.new())"""
new_make = u"""	# ★ 第六十改：用 `BagCard`（纯矩形命中）而不是 `Panel`。
	#
	#   原来这里是 `Panel` + `StyleBoxEmpty`：为了"只显示道具本身"去掉样式盒，
	#   却没意识到 `Panel` 的命中测试**就是按样式盒算的** ——
	#   空样式盒 ⇒ `has_point()` 恒 false ⇒ 卡片收不到任何鼠标事件
	#   ⇒ 任何拖动都不行。这是"看起来改样式、实际改了交互"的典型。
	var card := BagCard.new()
	card.size = Vector2(sz, sz)
	card.mouse_filter = Control.MOUSE_FILTER_STOP"""
assert old_make in s, "MAKE"
s = s.replace(old_make, new_make, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_BAGCARD_OK")

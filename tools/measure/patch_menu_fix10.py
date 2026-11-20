"""修「返回主菜单后卡片高度不对」。

## 现象

- 首次打开：卡片 950×610，标题与按钮紧凑
- 从设置页返回：卡片 970×870，标题与按钮之间空了 200px

## 根因

`_relayout()` 用 `_body.get_combined_minimum_size().y` 算卡片高度。
但容器的最小尺寸要等**一次排序**才准 —— 同一帧里读到的是**上一次**内容的尺寸：

- 从设置页（内容高）返回 ROOT（内容矮）时，读到的还是设置页的高度 → 卡片过高
- 首帧打开时也一样，只是那时内容恰好差不多，看不出来

`_rebuild()` 末尾的 `call_deferred("_relayout")` 只补了一帧，但 `_relayout()`
自己又会调 `_relayout()`（通过 `_set_title_row_visible` 等路径），排队顺序不定。

## 修法：**连续跑两遍**

`_relayout()` 拆成 `_layout_pass()`（纯计算+应用），
`_relayout()` 顺序调两遍。第二遍读到的是第一遍排完序之后的真实尺寸。

多跑一遍的成本可以忽略（菜单是低频界面），换来的是**每次结果都一样** ——
这正是用户要的「别一会儿这样一会儿那样」。
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

old_head = '''func _relayout() -> void:
	if _card == null:
		return'''
new_head = '''## 排版入口。**连续跑两遍**：
##
## 第一遍把尺寸/位置设下去，触发容器排序；
## 第二遍读到的 `get_combined_minimum_size()` 才是真实内容高度。
##
## 只跑一遍会读到"上一次内容"的高度 —— 从设置页返回主菜单时卡片会莫名其妙变高
## （实测 610 → 870），标题和按钮之间空出一大块。
func _relayout() -> void:
	if _card == null:
		return
	_layout_pass()
	_layout_pass()


func _layout_pass() -> void:
	if _card == null:
		return'''
assert old_head in s, "HEAD"
s = s.replace(old_head, new_head, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("relayout runs twice")

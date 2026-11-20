"""修设置页的偏右：标签右对齐导致重心被推到右边。

## 像素测量

```
语言行    x=[926,1455]  中心 1190.5  偏右 +141
窗口模式  x=[884,1455]  中心 1169.5  偏右 +120
音量行    x=[658,1455]  中心 1056.5  偏右 +7
返回      x=[1027,1070] 中心 1048.5  居中
```

## 根因

`_combo_row` 里标签是 `HORIZONTAL_ALIGNMENT_RIGHT`（右对齐），
所以"语言"两个字被推到紧贴下拉框的位置（926），
而下拉框右边缘顶到 1455 —— 整行右侧重、左侧空。

视觉上就是"这一块偏右"。

## 修法

**标签改成 LEFT 对齐**，并给整行加一个统一的左侧缩进量，
让"标签起始位置"到"下拉框结束位置"的**左右留白相等**。

具体：
```
row 宽 = body_w
label 宽 = body_w * 0.30，左对齐，起始 x = 0
dropdown 宽 = body_w * 0.50，起始 x = body_w * 0.35
→ 左侧留白 0 ~ 0.35 之间是 label，右侧 0.85 ~ 1.0 是空
```
这样 label 和 dropdown 之间有空隙，右侧也有空隙，重心居中。
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

old = '''	var body_w := _menu_item_width()
	var lb := UiKit.make_label(label, UiKit.fs(16, _s), MtPalette.TEXT)
	lb.custom_minimum_size = Vector2(body_w * 0.40, 0)
	lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(lb)

	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(body_w * 0.60 - 14.0 * _s, 40.0 * _s)
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL'''

new = '''	# ★ 标签**左对齐**，并且左右留白对称。
	#
	#   原来标签是 `HORIZONTAL_ALIGNMENT_RIGHT`，文字被推到紧贴下拉框，
	#   而下拉框右边缘又顶满 —— 整行右侧重、左侧空，
	#   像素测量显示"中心偏右 141px"（用户「这明明没有居中」）。
	var body_w := _menu_item_width()
	var lb := UiKit.make_label(label, UiKit.fs(16, _s), MtPalette.TEXT)
	lb.custom_minimum_size = Vector2(body_w * 0.32, 0)
	lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.add_child(lb)

	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(body_w * 0.52, 40.0 * _s)
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL'''

assert old in s, "COMBO"
s = s.replace(old, new, 1)

# 行本身居中，且两侧留白
s = s.replace(
'''	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.custom_minimum_size = Vector2(_menu_item_width(), 46.0 * _s)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER''',
'''	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# ★ 行宽只占 body 的 82%，左右各留 9% —— 这样"语言 / 窗口模式"两行
	#   和下面的音量行（占满）在视觉上都是左右对称的。
	row.custom_minimum_size = Vector2(_menu_item_width() * 0.82, 46.0 * _s)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER''', 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("combo row rebalanced")

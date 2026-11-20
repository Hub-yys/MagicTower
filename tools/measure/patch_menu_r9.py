"""去掉下拉框的强制拉伸（用户「没必要强制拉开，保持这样就行」）。

## 现状

为了让"设置页看起来居中"，我把下拉框设成 `SIZE_EXPAND_FILL` +
`custom_minimum_size = body_w * 0.52`，结果它被拉到 390px 宽，
和右边的留白一起显得很空。

## 改法

下拉框和标签都**按自然宽度**，不再 expand：
- 标签固定 130px（够放"窗口模式"四个字）
- 下拉框固定 260px（够放"简体中文"和箭头）
- 整行 `SHRINK_CENTER`，靠内容宽度居中

这样三行（两个下拉 + 一个音量）看起来是一组紧凑的控件，
而不是被拉满的两根长条。
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

old = '''	# ★ 标签**左对齐**，并且左右留白对称。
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

new = '''	# ★ 两者都**按自然宽度**，不 expand。
	#
	#   用户：「没必要强制拉开，保持这样就行」——
	#   之前用 `SIZE_EXPAND_FILL` 把下拉框拉到 390px，右侧空一大块，
	#   和下面 340px 的音量行对不齐，看着松散。
	#   现在标签 130 + 下拉 260 = 390（含间距），整行按内容宽居中。
	var lb := UiKit.make_label(label, UiKit.fs(16, _s), MtPalette.TEXT)
	lb.custom_minimum_size = Vector2(130.0 * _s, 0)
	lb.size_flags_horizontal = Control.SIZE_SHRINK_END
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.add_child(lb)

	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(260.0 * _s, 40.0 * _s)
	ob.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	ob.size_flags_vertical = Control.SIZE_SHRINK_CENTER'''

assert old in s, "COMBO2"
s = s.replace(old, new, 1)

# 行宽改成"按内容收"，由 HBox 自己算
s = s.replace(
'''	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# ★ 行宽只占 body 的 82%，左右各留 9% —— 这样"语言 / 窗口模式"两行
	#   和下面的音量行（占满）在视觉上都是左右对称的。
	row.custom_minimum_size = Vector2(_menu_item_width() * 0.82, 46.0 * _s)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER''',
'''	# ★ 行宽**按内容收**（130 + 14 + 260 = 404），整行水平居中。
	#   不再用 `_menu_item_width() * 0.82` 强行撑开。
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	row.custom_minimum_size = Vector2(0, 46.0 * _s)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER''', 1)

# 音量行也收窄，跟下拉行等宽（404），保持一致
s = s.replace(
'''	var body_w := _menu_item_width()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(10 * _s))
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.custom_minimum_size = Vector2(body_w, 46.0 * _s)''',
'''	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(10 * _s))
	# ★ 和下拉行等宽（130 + 14 + 260 = 404），三行对齐成一组。
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	row.custom_minimum_size = Vector2(404.0 * _s, 46.0 * _s)''', 1)

# 滑块按比例撑满剩余空间
s = s.replace(
'''	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = value
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER''',
'''	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = value
	# 滑块吃掉中间剩余空间（404 - 46 喇叭 - 64 百分比 - 20 间距 ≈ 274）
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER''', 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("removed forced stretch")

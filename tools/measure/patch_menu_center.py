"""修设置页的两个问题：

## 1. 内容偏右下（没真正居中）

`_body` 是 VBoxContainer，`alignment = CENTER` 只让**整块内容**在竖直方向居中，
但每个子项的水平位置由各自的 `custom_minimum_size.x` 决定：
- 小节标题 "常规" 宽 `_menu_item_width()`
- 下拉行宽 `_menu_item_width() * 1.25`
- 按钮宽 `_menu_item_width()`

VBox 默认让子项**左对齐**，于是窄的靠左、宽的靠右，整体重心偏。

**修法**：给 `_body` 加 `size_flags_horizontal = SIZE_SHRINK_CENTER`，
并让**每个子项**都显式 `size_flags_horizontal = SIZE_SHRINK_CENTER`。
这样每个子项都在 VBox 里水平居中，视觉重心就正了。

## 2. 设置页没有标题

标题行隐藏后，页面上没有"设置"两个字，玩家不知道在哪。
原代码里 `_title.text = I18n.t("settings_title")`，但 `_title` 在隐藏的
`_title_row` 里 —— 设了也看不见。

**修法**：在 `_body` 最前面插一个独立的页面标题 Label（不属于 `_title_row`）。
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ① _body 水平方向紧凑居中
s = s.replace(
'''	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 10)
	_body.alignment = BoxContainer.ALIGNMENT_CENTER
	_card.add_child(_body)''',
'''	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 10)
	_body.alignment = BoxContainer.ALIGNMENT_CENTER
	# ★ 让每个子项在 VBox 里**水平居中**（而不是默认的左对齐）。
	#   没有这一行的话：窄的（按钮）靠左、宽的（下拉行）靠右，整体重心偏右下。
	_body.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_card.add_child(_body)''', 1)

# ② 按钮子项水平居中
s = s.replace(
'''	b.alignment = HORIZONTAL_ALIGNMENT_CENTER''',
'''	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER''', 1)

# ③ 小节标题 / 下拉行 / 音量行 都水平居中
s = s.replace(
'''	lb.custom_minimum_size = Vector2(_menu_item_width(), 26.0 * _s)
	return lb''',
'''	lb.custom_minimum_size = Vector2(_menu_item_width(), 26.0 * _s)
	lb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return lb''', 1)

s = s.replace(
'''	row.custom_minimum_size = Vector2(_menu_item_width() * 1.25, 44.0 * _s)''',
'''	row.custom_minimum_size = Vector2(_menu_item_width() * 1.25, 44.0 * _s)
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER''', 1)

s = s.replace(
'''	row.custom_minimum_size = Vector2(_menu_item_width() * 1.25, 40.0 * _s)''',
'''	row.custom_minimum_size = Vector2(_menu_item_width() * 1.25, 40.0 * _s)
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER''', 1)

# ④ 设置页加一个独立标题（不依赖 _title_row）
s = s.replace(
'''func _build_settings() -> void:
	_title.text = I18n.t("settings_title")
	_subtitle.text = ""
	_set_title_row_visible(false)
	_hint.text = I18n.t("menu_back")''',
'''func _build_settings() -> void:
	# 标题行（logo + 名称）隐藏，改用**独立的页面标题**
	_set_title_row_visible(false)
	_hint.text = I18n.t("menu_back")

	var head := UiKit.make_label(I18n.t("settings_title"),
		UiKit.fs(26, _s), MtPalette.ACCENT)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	head.custom_minimum_size = Vector2(_menu_item_width() * 1.25, 44.0 * _s)
	_body.add_child(head)
	_body.add_child(UiKit.make_separator(
		_menu_item_width() * 1.25, MtPalette.BORDER))''', 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("settings centered + titled")

"""图鉴页：整体固定宽度 + 两栏居中对齐。

## 问题

`_root_box` 是"按最宽子项收窄"的 VBox。图鉴页里：
- `tabs`（4 个按钮）宽约 420
- `split`（列表 + 详情）宽约 950

VBox 的宽度取最宽的 950，但 `tabs` 是 `SHRINK_CENTER` 之外的行为，
`split` 内部两栏也没铺满 —— 于是左侧列表贴边、右侧详情靠中间，看着散架。

## 修法

给图鉴整块定一个**统一宽度** `_codex_w()`，内部：
- `tabs` 左对齐但整块居中
- `split` 铺满该宽度，两栏按 0.52 / 0.44 分
- 列表和详情都给 `size_flags_horizontal = EXPAND_FILL`
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ① split 加固定宽 + 居中
s = s.replace(
'''	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 12)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(split)''',
'''	# ★ 图鉴整块固定宽度，内部两栏按比例分。
	#   不固定的话 VBox 会把最宽的子项当宽度，其余子项各自贴边 ——
	#   实测左侧列表贴到屏幕最左、右侧详情缩在中间（用户截图）。
	var cw := _codex_w()
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", int(16 * _s))
	split.custom_minimum_size = Vector2(cw, 0)
	split.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(split)''', 1)

# ② tabs 也固定宽 + 居中
s = s.replace(
'''	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	_body.add_child(tabs)''',
'''	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", int(8 * _s))
	tabs.custom_minimum_size = Vector2(_codex_w(), 0)
	tabs.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_body.add_child(tabs)''', 1)

# ③ scroll 宽度按 split 的比例，并允许收缩
s = s.replace(
'''	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2((_codex_w()) * 0.52, 0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(scroll)''',
'''	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(_codex_w() * 0.52, 300.0 * _s)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(scroll)''', 1)

# ④ 详情也用 EXPAND_FILL
s = s.replace(
'''	_codex_detail.custom_minimum_size = Vector2((_codex_w()) * 0.44, 0)
	_codex_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL''',
'''	_codex_detail.custom_minimum_size = Vector2(_codex_w() * 0.40, 0)
	_codex_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_codex_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL''', 1)

# ⑤ 列表行宽跟着 scroll 走
s = s.replace(
'''		row.custom_minimum_size = Vector2((_codex_w()) * 0.52, 40.0 * _s)''',
'''		row.custom_minimum_size = Vector2(0, 40.0 * _s)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL''', 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("codex layout fixed")

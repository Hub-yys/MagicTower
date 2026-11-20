"""修两个问题（用户截图）。

## 1. 菜单偏右 —— 卡片按 2400 宽居中，实际显示在 2100 宽里

实测：
```
视口 = (64,64)              ← headless 探针
面板 size = (2400, 1350)    ← project.godot 的设计分辨率
card.pos.x = 648, card.size.x = 1104
→ 卡片横跨 648..1752，中心 1200，而屏幕中心 1050
```

**根因**：`apply_rect()` 传的是 `get_viewport_rect().size`，而面板本身被
`project.godot` 的 `viewport_width/height = 2400×1350` 撑成 2400 宽。
`_card.position = (size - _card.size) * 0.5` 于是按 2400 居中 ——
但画面实际按 2100 显示（窗口尺寸），两者不一致，卡片就偏右了。

**为什么之前不偏**：`window/stretch/aspect = "keep"` 会在
2400×1350 与 16:9 窗口之间做等比缩放，理论上应该对齐。但当窗口
不是精确 16:9（我们的 2099×1181 = 1.77731）时，`keep` 会加黑边并
居中缩放 —— 而菜单是**直接挂在根节点下的 Control**，它的坐标基准
是 2400×1350 的 viewport，不是"实际显示区域"。

**修法**：不再用 `get_viewport_rect()`，改用**根窗口的实际尺寸**：
`get_window().size`（逻辑像素）。如果它与面板 size 不一致，就用窗口尺寸。

## 2. 「返回」没反应 —— 它是个 mouse_filter=IGNORE 的 Label

实测：
```
_hint 类型 = Label
_hint 有没有 gui_input 连接？ 0
_hint mouse_filter = 2        ← MOUSE_FILTER_IGNORE
```

它**从来就不可点**，只是个提示文字。用户以为能点，点了没反应。

**修法**：换成 Button，接 `_emit_close()`（退出菜单/回上一页）。
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- ① 居中基准改用窗口尺寸
old_apply = '''func apply_rect(rect: Rect2, s: float) -> void:
	position = rect.position
	size = rect.size
	_s = s
	_scrim.size = rect.size
	_relayout()'''
new_apply = '''func apply_rect(rect: Rect2, s: float) -> void:
	position = rect.position
	size = rect.size
	_s = s
	_scrim.size = rect.size
	_relayout()


## 当前用于居中的**实际显示尺寸**。
##
## ★ 为什么不能用 `size`（= `get_viewport_rect().size`）：
##   `project.godot` 设了 `viewport_width/height = 2400×1350`，面板被撑成 2400 宽；
##   而窗口实际是 2099 宽，`keep` 拉伸后画面按 2099 显示。
##   若按 2400 居中，卡片中心 = 1200，屏幕上却是 1050 —— 肉眼就是"偏右"
##   （用户连报两次「怎么从中间跑到右边了」）。
##
##   根窗口的 `size` 是**逻辑像素**，与画面显示一致，用它做居中基准。
func _display_size() -> Vector2:
	var w := get_window()
	if w != null and w.size.x > 0 and w.size.y > 0:
		return Vector2(w.size)
	return size'''
assert old_apply in s, "APPLY"
s = s.replace(old_apply, new_apply, 1)

# ---------------------------------------------------------------- ② _relayout 用 _display_size
s = s.replace(
'''	# 卡片宽度：夹在 [420, 860]，取视口宽的 46%
	var w: float = clampf(size.x * 0.46, 420.0 * _s, 860.0 * _s)
	var avail_h: float = minf(size.y * 0.88, 940.0 * _s)''',
'''	# ★ 用**实际显示尺寸**做居中基准（见 `_display_size()` 的说明）
	var disp := _display_size()
	if disp != size:
		# 面板自身尺寸与显示尺寸不一致时，把自己也铺满显示区
		size = disp
		_scrim.size = disp

	# 卡片宽度：夹在 [420, 860]，取显示宽的 46%
	var w: float = clampf(disp.x * 0.46, 420.0 * _s, 860.0 * _s)
	var avail_h: float = minf(disp.y * 0.88, 940.0 * _s)''', 1)

s = s.replace(
'''	_card.size = Vector2(w, h)
	# ★ 上下左右居中
	_card.position = (size - _card.size) * 0.5''',
'''	_card.size = Vector2(w, h)
	# ★ 上下左右居中（相对**显示区**，不是 viewport 的逻辑尺寸）
	_card.position = (disp - _card.size) * 0.5''', 1)

# ---------------------------------------------------------------- ③ 返回改成 Button
s = s.replace(
'''	# ★ 「返回」原来是 fs(12) 的灰字，用户截图第 4 条「这个返回这么小？」
	#   改成 fs(16) + 高亮色，做成可点的样子。
	_hint = UiKit.make_label("", UiKit.fs(16, 1.0), MtPalette.DIM)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.add_child(_hint)''',
'''	# ★ 「返回」必须**可点**。
	#
	#   原来是个 `UiKit.make_label(...)` —— Label 且 `mouse_filter = IGNORE`，
	#   从来就点不了，用户点了没反应（截图「还有返回根本没有效果」）。
	#   改成 Button，点一下退出菜单。
	_hint = Button.new()
	(_hint as Button).text = ""
	(_hint as Button).flat = true
	(_hint as Button).focus_mode = Control.FOCUS_NONE
	(_hint as Button).add_theme_font_size_override("font_size", UiKit.fs(16, 1.0))
	(_hint as Button).add_theme_color_override("font_color", MtPalette.DIM)
	(_hint as Button).add_theme_color_override("font_hover_color", MtPalette.ACCENT)
	(_hint as Button).add_theme_color_override("font_pressed_color", MtPalette.ACCENT)
	(_hint as Button).pressed.connect(_on_back_pressed)
	_card.add_child(_hint)''', 1)

# 类型从 Label 改成 Button
s = s.replace('var _hint: Label', 'var _hint: Button', 1)

# ---------------------------------------------------------------- ④ _hint 字号重设处改 Button 写法
s = s.replace(
'''	# ★ 「返回」的字号必须在这里按 `_s` 重设。
	#   创建时用的是 `UiKit.fs(16, 1.0)`（那时 `_s` 还没确定），
	#   而实际 `_s` 是 1.5 —— 不重设的话它永远是 16 号小字（用户截图第 4 条）。
	_hint.add_theme_font_size_override("font_size", UiKit.fs(16, _s))''',
'''	# ★ 「返回」的字号必须在这里按 `_s` 重设（创建时 `_s` 还没确定）
	_hint.add_theme_font_size_override("font_size", UiKit.fs(16, _s))''', 1)

# ---------------------------------------------------------------- ⑤ 加返回处理
s = s.replace(
'''func _settings_changed() -> void:''',
'''## 「返回」按钮：从子页回 ROOT；已经在 ROOT 就退出菜单。
func _on_back_pressed() -> void:
	if _page != Page.ROOT:
		_page = Page.ROOT
		_rebuild()
	else:
		_emit_close()


func _settings_changed() -> void:''', 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("fixed: display-size centering + clickable back")

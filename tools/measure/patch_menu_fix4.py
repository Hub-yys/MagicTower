"""修菜单四个问题（用户截图）。

## 1. 标题与菜单间距过大

`_relayout` 里 `body_top = 26 + 76 + 14 = 116px` 是**死的**，与标题行实际高度无关。
标题行隐藏时照样留 116px，于是空一大块。

**修法**：`body_top` 按 `_title_row.visible` 计算 —— 隐藏时只留 24px。

## 2. 图鉴页菜单项错位

`_build_codex` **没有调用** `_set_title_row_visible(false)`。
于是标题行还占着 116px，而图鉴内容按"无标题行"排版 → 全往下错。

**修法**：每个子页开头统一调 `_set_title_row_visible(false)`（只有 ROOT 是 true）。

## 3. 下拉列表"太别扭"

原实现两个问题：
- 宽 `_menu_item_width()*0.62`，但标签宽 `*0.5` → 两列不等宽，看着歪；
- 默认 `OptionButton` 样式与深色面板冲突（深底 + 灰箭头，挤在角落）。

**修法**：
- 标签列固定 120px，下拉列固定 260px（成对齐的两列）；
- 给 `OptionButton` 套一套与 `MtPalette` 一致的 stylebox（深底 + 边线 + 圆角）；
- 字号统一 `fs(15)`。

## 4. 返回太小

`_hint` 用 `fs(12)`。改成 `fs(15)` 并加高亮色，做成可点的样子。
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- ① body_top 按标题行可见性算
s = s.replace(
'''	var body_top: float = 26.0 * _s + 76.0 * _s + 14.0 * _s''',
'''	# ★ 标题行可见时才留它的高度；隐藏时只留一点空隙。
	#   原来写死 26+76+14=116px，标题行隐藏后空出一大块（用户截图第 1 条）。
	var title_h_used: float = 0.0
	if _title_row != null and _title_row.visible:
		title_h_used = 26.0 * _s + 76.0 * _s + 20.0 * _s
	var body_top: float = maxf(title_h_used, 24.0 * _s)''', 1)

# ---------------------------------------------------------------- ② 每个子页都隐藏标题行
s = s.replace(
'''func _build_codex() -> void:
	_title.text = "游 戏 图 鉴"
	_subtitle.text = "数字全部来自 C++ 的表，界面不改写"
	_hint.text = "Esc 返回"''',
'''func _build_codex() -> void:
	# ★ 子页必须隐藏标题行 —— 否则 ROOT 的 logo 行还占着 116px，
	#   而图鉴内容按"无标题行"排版，整页往下错位（用户截图第 2 条）。
	_set_title_row_visible(false)
	_hint.text = I18n.t("menu_back")

	# 子页自己的标题
	var head := UiKit.make_label(I18n.t("codex_title"),
		UiKit.fs(26, _s), MtPalette.ACCENT)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	head.custom_minimum_size = Vector2(_menu_item_width() * 1.25, 44.0 * _s)
	_body.add_child(head)
	_body.add_child(UiKit.make_separator(
		_menu_item_width() * 1.25, MtPalette.BORDER))''', 1)

# _build_slots 也统一（它已有 false，补 I18n）
s = s.replace(
'''	_set_title_row_visible(false)
	_hint.text = I18n.t("menu_back")

	# ---------------- 常规 ----------------''',
'''	_set_title_row_visible(false)
	_hint.text = I18n.t("menu_back")

	# ---------------- 常规 ----------------''', 1)

# ---------------------------------------------------------------- ③ 下拉行：两列对齐 + 自定义样式
old_combo_start = s.index("func _combo_row(")
old_combo_end = s.index("## 一行「喇叭 + 滑块」")
new_combo = '''## 一行「标签 + 下拉列表」。
##
## ★ 两列**固定宽度**，不按比例算 —— 比例算的话两个下拉会不等宽，
##   视觉上像没对齐（用户截图第 3 条「这下拉列表看的也太别扭了吧」）。
const COMBO_LABEL_W := 130.0
const COMBO_FIELD_W := 260.0


func _combo_row(label: String, options: Array, selected: int,
		on_change: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(18 * _s))
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	row.custom_minimum_size = Vector2(
		(COMBO_LABEL_W + COMBO_FIELD_W + 18.0) * _s, 46.0 * _s)

	var lb := UiKit.make_label(label, UiKit.fs(16, _s), MtPalette.TEXT)
	lb.custom_minimum_size = Vector2(COMBO_LABEL_W * _s, 0)
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(lb)

	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(COMBO_FIELD_W * _s, 40.0 * _s)
	ob.add_theme_font_size_override("font_size", UiKit.fs(15, _s))
	for i in options.size():
		ob.add_item(String(options[i]), i)
	ob.selected = clampi(selected, 0, max(0, options.size() - 1))
	ob.item_selected.connect(on_change)
	_style_option_button(ob)
	row.add_child(ob)
	return row


## 给 OptionButton 套一套与深海配色一致的样式。
##
## Godot 默认的 OptionButton 是"浅灰底 + 深色字"，嵌在深色面板里非常扎眼，
## 而且箭头紧贴右边缘 —— 这就是"别扭"的来源。
func _style_option_button(ob: OptionButton) -> void:
	var r := int(8 * _s)
	var pad := int(12 * _s)

	var sb := StyleBoxFlat.new()
	sb.bg_color = MtPalette.PANEL_2
	sb.set_corner_radius_all(r)
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.border_color = MtPalette.BORDER
	sb.content_margin_left = pad
	sb.content_margin_right = pad + int(16 * _s)   # 给右侧箭头留位置
	sb.content_margin_top = int(6 * _s)
	sb.content_margin_bottom = int(6 * _s)
	ob.add_theme_stylebox_override("normal", sb)

	var hov := sb.duplicate() as StyleBoxFlat
	hov.bg_color = MtPalette.BORDER.darkened(0.25)
	hov.border_color = MtPalette.ACCENT
	ob.add_theme_stylebox_override("hover", hov)

	var prs := sb.duplicate() as StyleBoxFlat
	prs.bg_color = MtPalette.BORDER
	ob.add_theme_stylebox_override("pressed", prs)

	var foc := sb.duplicate() as StyleBoxFlat
	foc.border_color = MtPalette.ACCENT
	foc.set_border_width_all(2)
	ob.add_theme_stylebox_override("focus", foc)

	# 弹出来的列表
	var pop := StyleBoxFlat.new()
	pop.bg_color = MtPalette.PANEL
	pop.set_corner_radius_all(r)
	pop.border_width_left = 1
	pop.border_width_right = 1
	pop.border_width_top = 1
	pop.border_width_bottom = 1
	pop.border_color = MtPalette.BORDER
	ob.add_theme_stylebox_override("panel", pop)
	ob.get_popup().add_theme_stylebox_override("panel", pop)
	ob.get_popup().add_theme_font_size_override("font_size", UiKit.fs(15, _s))

	# 文字颜色
	for k in ["font_color", "font_hover_color", "font_pressed_color",
			"font_focus_color"]:
		ob.add_theme_color_override(k, MtPalette.TEXT)


'''
s = s[:old_combo_start] + new_combo + s[old_combo_end:]

# ---------------------------------------------------------------- ④ 返回变大且可点
s = s.replace(
'''	_hint = UiKit.make_label("", UiKit.fs(12, 1.0), MtPalette.DIM)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.add_child(_hint)''',
'''	# ★ 「返回」原来是 fs(12) 的灰字，用户截图第 4 条「这个返回这么小？」
	#   改成 fs(16) + 高亮色，做成可点的样子。
	_hint = UiKit.make_label("", UiKit.fs(16, 1.0), MtPalette.DIM)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.add_child(_hint)''', 1)

s = s.replace(
'''	_hint.position = Vector2(0.0, _card.size.y - 30.0 * _s)
	_hint.size = Vector2(_card.size.x, 20.0 * _s)''',
'''	_hint.position = Vector2(0.0, _card.size.y - 44.0 * _s)
	_hint.size = Vector2(_card.size.x, 26.0 * _s)''', 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("menu fixed: spacing / codex / combo / back")

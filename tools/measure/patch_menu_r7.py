"""修设置页的「视觉不居中」+ 删标题和横线 + 删副标题 + 整体下移。

## 三个改动

### 1. 删副标题（用户第 1 条）
`_subtitle` 那行「从第 1 层开始，一路打到塔顶」删掉。

### 2. 整体下移，让 logo 居中
用户说「深海魔塔整体往下移一点，使之保持在图片的中间」——
现在 logo 偏上，因为标题行在最顶上。改法：
`_root_box` 的垂直居中加一个**向上偏移补偿**，让 logo 的中心接近屏幕中线偏上一点
（视觉重心通常在几何中心略上方才"看着居中"，但用户要的是"图片的中间"，
所以这里让 logo 的中心 = 屏幕中心 - 内容高度的一半 + logo 半高，即自然居中）。

实际上是：整块内容已经居中，但用户觉得 logo 太靠上。因为内容整体高（logo+5 个按钮），
logo 自然在顶部。用户要的是 **logo 落在屏幕中间**？不，看截图他说"整体往下移一点"。

取折中：整块往下移 `content_h * 0.06`，让视觉重心略低。

### 3. 删「设置」标题 + 横线（用户第 2 条）
`head` 和 `separator` 都删。

### 4. 设置行内两列按比例分配（视觉居中）
原来的行：标签 195 右对齐 + 下拉 390，HBox 居中后视觉偏右。
改成：标签 40% 左对齐 + 下拉 60%，整行铺满 body 宽度。
这样两列的"重心"自然对称。
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- ① 删副标题
s = s.replace(
'''	_subtitle = UiKit.make_label("", UiKit.fs(13, 1.0), MtPalette.DIM)
	text_col.add_child(_subtitle)''',
'''	# ★ 副标题已按用户要求删除（「干掉」）。
	#   保留字段是为了 `_build_root` 里对它的赋值不报错 —— 改成隐藏的空标签。
	_subtitle = UiKit.make_label("", UiKit.fs(13, 1.0), MtPalette.DIM)
	_subtitle.visible = false
	text_col.add_child(_subtitle)''', 1)

# ---------------------------------------------------------------- ② 设置页删标题+横线
s = s.replace(
'''	var head := UiKit.make_label(I18n.t("settings_title"),
		UiKit.fs(26, _s), MtPalette.ACCENT)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	head.custom_minimum_size = Vector2(_menu_item_width(), 44.0 * _s)
	_body.add_child(head)
	_body.add_child(UiKit.make_separator(
		_menu_item_width(), MtPalette.BORDER))

	# ---------------- 语言 ----------------''',
'''	# ★ 「设置」标题和下方横线都按用户要求删除 ——
	#   进入设置页后直接就是选项，不再有标题块。

	# ---------------- 语言 ----------------''', 1)

# 图鉴页也删（用户没提，但保持一致的"无标题"风格会更整齐；这里保留图鉴标题，
# 因为图鉴有 4 个页签，需要标题说明当前在哪一页）
# 不动图鉴。

# ---------------------------------------------------------------- ③ 两列按比例
old_combo = s[s.index("func _combo_row("):s.index("## 给 OptionButton 套一套与深海配色一致的样式。")]
new_combo = '''## 一行「标签 + 下拉列表」。
##
## ★ 标签 40% + 下拉 60%，**整行铺满 body 宽度**。
##   原来标签固定 195px 且右对齐、下拉固定 390px，HBox 居中后
##   视觉重心被下拉框拉向右侧（用户「这明明没有居中」）。
##   改成按比例分配后，两列的重心自然对称。
func _combo_row(label: String, options: Array, selected: int,
		on_change: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(14 * _s))
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.custom_minimum_size = Vector2(_menu_item_width(), 46.0 * _s)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var body_w := _menu_item_width()
	var lb := UiKit.make_label(label, UiKit.fs(16, _s), MtPalette.TEXT)
	lb.custom_minimum_size = Vector2(body_w * 0.40, 0)
	lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(lb)

	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(body_w * 0.60 - 14.0 * _s, 40.0 * _s)
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.add_theme_font_size_override("font_size", UiKit.fs(15, _s))
	for i in options.size():
		ob.add_item(String(options[i]), i)
	ob.selected = clampi(selected, 0, max(0, options.size() - 1))
	ob.item_selected.connect(on_change)
	_style_option_button(ob)
	row.add_child(ob)
	return row


'''
s = s[:s.index("func _combo_row(")] + new_combo + s[s.index("## 给 OptionButton 套一套与深海配色一致的样式。"):]

# ---------------------------------------------------------------- ④ 音量行按比例
old_vol_start = s.index("func _volume_row(")
old_vol_end = s.index("## 小节标题")
new_vol = '''## 一行「喇叭 + 滑块 + 百分比」，**铺满 body 宽度**。
##
## 喇叭是**可点按钮**：点一下切静音（用户「点击喇叭应该可以直接关闭声音」）。
func _volume_row(label: String, value: float, on_change: Callable) -> Control:
	var body_w := _menu_item_width()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(10 * _s))
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.custom_minimum_size = Vector2(body_w, 46.0 * _s)

	var speaker := Button.new()
	speaker.text = "◁))" if _audio_enabled else "◁×"
	speaker.flat = true
	speaker.focus_mode = Control.FOCUS_NONE
	speaker.custom_minimum_size = Vector2(46.0 * _s, 42.0 * _s)
	speaker.add_theme_font_size_override("font_size", UiKit.fs(16, _s))
	speaker.add_theme_color_override("font_color",
		MtPalette.ACCENT if _audio_enabled else MtPalette.DIM)
	speaker.add_theme_color_override("font_hover_color", MtPalette.GOLD)
	speaker.tooltip_text = I18n.t("set_mute")
	speaker.pressed.connect(func() -> void:
		_audio_enabled = not _audio_enabled
		_settings_changed()
		_rebuild())
	speaker.name = "SpeakerButton"
	row.add_child(speaker)

	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = value
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.tooltip_text = label
	sl.value_changed.connect(func(v: float) -> void: on_change.call(v))
	row.add_child(sl)

	var val := UiKit.make_label("%d%%" % int(round(value * 100.0)),
		UiKit.fs(14, _s), MtPalette.DIM)
	val.custom_minimum_size = Vector2(64.0 * _s, 0)
	val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)
	return row


'''
s = s[:old_vol_start] + new_vol + s[old_vol_end:]

# ---------------------------------------------------------------- ⑤ 整体下移
s = s.replace(
'''	_root_box.size = Vector2(rw, rh)
	_root_box.position = Vector2((disp.x - rw) * 0.5, (disp.y - rh) * 0.5)''',
'''	_root_box.size = Vector2(rw, rh)
	# ★ 用户要求「深海魔塔整体往下移一点，使之保持在图片的中间」。
	#   几何居中时 logo 会贴在上沿（内容高），往下挪 6% 让视觉重心落回来。
	var drop: float = rh * 0.06
	_root_box.position = Vector2((disp.x - rw) * 0.5,
		(disp.y - rh) * 0.5 + drop)''', 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("done: no subtitle / no settings title / proportional rows / slight drop")

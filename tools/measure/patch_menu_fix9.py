"""设置页三条：删「常规」/ 音量只留一个 / 喇叭可点静音。"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

start = s.index("func _build_settings() -> void:")
end = s.index("## 小节标题（\"常规\" / \"声音\"），左对齐但整体仍在居中的 VBox 里。")
new = '''## 设置页（需求 3，按用户三轮反馈收敛）。
##
## 布局：
## ```
##              设 置
##        ─────────────────
##     语言          [简体中文 ▾]
##     窗口模式      [窗口     ▾]
##
##     声音      ◁)) ──────●──────  100%
## ```
##
## 用户反馈的取舍：
## - **删掉「常规」小节标题**（"删掉"）—— 只有两个下拉，再加标题是噪音
## - **音量只留一个**（"声音这留一个就行了"）—— 原来三路（主/音乐/音效）太杂
## - **点喇叭直接静音**（"点击喇叭应该可以直接关闭声音"）
## - **喇叭和滑块对齐** —— 喇叭做成 42px 的方形按钮，与滑块同一行垂直居中
func _build_settings() -> void:
	_set_title_row_visible(false)
	_hint.text = I18n.t("menu_back")

	var head := UiKit.make_label(I18n.t("settings_title"),
		UiKit.fs(26, _s), MtPalette.ACCENT)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	head.custom_minimum_size = Vector2(_menu_item_width() * 1.25, 44.0 * _s)
	_body.add_child(head)
	_body.add_child(UiKit.make_separator(
		_menu_item_width() * 1.25, MtPalette.BORDER))

	# ---------------- 语言 ----------------
	_body.add_child(_combo_row(
		I18n.t("set_language"),
		I18n.lang_options().map(func(c: String) -> String: return I18n.lang_display(c)),
		I18n.lang_options().find(I18n.lang()),
		func(idx: int) -> void:
			var codes := I18n.lang_options()
			if idx >= 0 and idx < codes.size():
				I18n.set_lang(codes[idx])
				I18n.save_lang()
				_rebuild()))

	# ---------------- 窗口模式 ----------------
	_body.add_child(_combo_row(
		I18n.t("set_window_mode"),
		[I18n.t("mode_windowed"), I18n.t("mode_fullscreen")],
		1 if _fullscreen else 0,
		func(idx: int) -> void:
			_fullscreen = (idx == 1)
			window_mode_changed.emit(_fullscreen)))

	# ---------------- 声音（一路）----------------
	_body.add_child(_volume_row(
		I18n.t("set_volume"),
		_music_gain,
		func(v: float) -> void:
			_music_gain = v
			_sfx_gain = v
			_settings_changed()))


## 一行「喇叭按钮 + 滑块 + 百分比」。
##
## ★ 喇叭是**可点按钮**：点一下切静音（用户"点击喇叭应该可以直接关闭声音"）。
## ★ 对齐：喇叭固定 42×42，滑块和百分比都 `VERTICAL_ALIGNMENT_CENTER`，
##   三者用同一个 HBox 且 `alignment = CENTER`，垂直方向自然齐平
##   （原来喇叭是 Label、滑块是 HSlider，两者基线不同，看着是歪的）。
func _volume_row(label: String, value: float, on_change: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(10 * _s))
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	row.custom_minimum_size = Vector2(
		(42.0 + 340.0 + 56.0 + 20.0) * _s, 46.0 * _s)

	# 喇叭按钮
	var speaker := Button.new()
	speaker.text = "◁))" if _audio_enabled else "◁×"
	speaker.flat = true
	speaker.focus_mode = Control.FOCUS_NONE
	speaker.custom_minimum_size = Vector2(42.0 * _s, 42.0 * _s)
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
	sl.custom_minimum_size = Vector2(340.0 * _s, 24.0 * _s)
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.tooltip_text = label
	sl.value_changed.connect(func(v: float) -> void: on_change.call(v))
	row.add_child(sl)

	var val := UiKit.make_label("%d%%" % int(round(value * 100.0)),
		UiKit.fs(14, _s), MtPalette.DIM)
	val.custom_minimum_size = Vector2(56.0 * _s, 0)
	val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)
	return row


'''
s = s[:start] + new + s[end:]

# 小节标题函数已无调用，但保留（别的地方可能用）
io.open(P, "w", encoding="utf-8", newline="").write(s)
print("settings rewritten")

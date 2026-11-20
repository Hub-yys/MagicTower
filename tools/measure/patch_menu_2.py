"""重写菜单 ROOT / SETTINGS / 标题行。"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ================================================================ ROOT
old_root_start = s.index("func _build_root() -> void:")
old_root_end = s.index("func _build_slots(loading: bool) -> void:")
new_root = '''## 主菜单 / 暂停菜单。
##
## 版面（需求 1「上下左右居中」+ 需求 2「第一行 logo + 名称」）：
##
## ```
##         [LOGO]  深 海 魔 塔          ← _title_row（HBox 居中）
##                 DEEP SEA TOWER
##                 从第 1 层开始…        ← _subtitle
##         ─────────────────────
##              开始游戏                ← 菜单项，全部居中，悬浮放大
##              载入游戏
##              游戏图鉴
##              设置
##              退出游戏
## ```
func _build_root() -> void:
	if _title_mode:
		_title.text = I18n.t("game_title")
		_subtitle.text = I18n.t("game_subtitle")
	else:
		_title.text = I18n.t("paused")
		_subtitle.text = I18n.t("paused_hint")

	# 标题行（logo + 名称）只在 **ROOT** 页显示；进设置/存档页时换成页面名，
	# 否则"深海魔塔"会一直挂着，玩家分不清自己在哪一层。
	_set_title_row_visible(true)

	if _title_mode:
		_button(I18n.t("menu_start"), _emit_new_game)
	else:
		_button(I18n.t("menu_continue"), _emit_close)
		_button(I18n.t("menu_restart"), _emit_new_game)
		_button(I18n.t("menu_save"), _goto_save)

	_button(I18n.t("menu_load"), _goto_load)
	_button(I18n.t("menu_codex"), _goto_codex)
	_button(I18n.t("menu_settings"), _goto_settings)
	_button(I18n.t("menu_quit"), _emit_quit)

	_hint.text = "" if _title_mode else I18n.t("menu_back")


'''
s = s[:old_root_start] + new_root + s[old_root_end:]

# ================================================================ SETTINGS
old_set_start = s.index("func _build_settings() -> void:")
old_set_end = s.index("func _settings_changed() -> void:")
new_set = '''## 设置页（需求 3）。
##
## 三块内容，纵向排列，整体居中：
##   常规 — 语言（下拉） / 窗口模式（下拉）
##   声音 — 喇叭图标 + 滑块 + 静音（参考用户截图）
func _build_settings() -> void:
	_title.text = I18n.t("settings_title")
	_subtitle.text = ""
	_set_title_row_visible(false)
	_hint.text = I18n.t("menu_back")

	# ---------------- 常规 ----------------
	_body.add_child(_section_label(I18n.t("set_section_general")))

	_body.add_child(_combo_row(
		I18n.t("set_language"),
		I18n.lang_options().map(func(c: String) -> String: return I18n.lang_display(c)),
		I18n.lang_options().find(I18n.lang()),
		func(idx: int) -> void:
			var codes := I18n.lang_options()
			if idx >= 0 and idx < codes.size():
				I18n.set_lang(codes[idx])
				I18n.save_lang()
				# 语言变了要整页重建（所有文案都要换）
				_rebuild()))

	_body.add_child(_combo_row(
		I18n.t("set_window_mode"),
		[I18n.t("mode_windowed"), I18n.t("mode_fullscreen")],
		1 if _fullscreen else 0,
		func(idx: int) -> void:
			_fullscreen = (idx == 1)
			window_mode_changed.emit(_fullscreen)))

	# ---------------- 声音 ----------------
	_body.add_child(_section_label(I18n.t("set_section_audio")))

	# 主音量：喇叭图标 + 长滑块 + 右侧静音按钮（照用户给的 Windows 音量截图）
	_body.add_child(_volume_row(
		I18n.t("set_volume"),
		(_music_gain + _sfx_gain) * 0.5,
		func(v: float) -> void:
			_music_gain = v
			_sfx_gain = v
			_settings_changed()))

	# 音乐 / 音效分开调（比单一音量实用：玩家常想关掉 BGM 但保留音效）
	_body.add_child(_volume_row(I18n.t("set_music"), _music_gain,
		func(v: float) -> void:
			_music_gain = v
			_settings_changed()))
	_body.add_child(_volume_row(I18n.t("set_sfx"), _sfx_gain,
		func(v: float) -> void:
			_sfx_gain = v
			_settings_changed()))

	var mute := _button(
		I18n.t("set_mute") + ("：关" if _audio_enabled else "：开"),
		func() -> void:
			_audio_enabled = not _audio_enabled
			_settings_changed()
			_rebuild())
	mute.name = "AudioToggle"


## 小节标题（"常规" / "声音"），左对齐但整体仍在居中的 VBox 里。
func _section_label(text: String) -> Control:
	var lb := UiKit.make_label(text, UiKit.fs(14, _s), MtPalette.DIM)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lb.custom_minimum_size = Vector2(_menu_item_width(), 26.0 * _s)
	return lb


## 一行「标签 + 下拉列表」。
func _combo_row(label: String, options: Array, selected: int,
		on_change: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(14 * _s))
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.custom_minimum_size = Vector2(_menu_item_width() * 1.25, 44.0 * _s)

	var lb := UiKit.make_label(label, UiKit.fs(16, _s), MtPalette.TEXT)
	lb.custom_minimum_size = Vector2(_menu_item_width() * 0.5, 0)
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(lb)

	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(_menu_item_width() * 0.62, 38.0 * _s)
	ob.add_theme_font_size_override("font_size", UiKit.fs(15, _s))
	for i in options.size():
		ob.add_item(String(options[i]), i)
	ob.selected = clampi(selected, 0, max(0, options.size() - 1))
	ob.item_selected.connect(on_change)
	row.add_child(ob)
	return row


## 一行「喇叭 + 滑块」，照用户给的 Windows 音量截图。
func _volume_row(label: String, value: float, on_change: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(10 * _s))
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.custom_minimum_size = Vector2(_menu_item_width() * 1.25, 40.0 * _s)

	# 喇叭图标：用字符 "🔊" 在部分字体里缺字，改用 ASCII 安全的自绘
	var icon := UiKit.make_label("◁))", UiKit.fs(16, _s), MtPalette.ACCENT)
	icon.custom_minimum_size = Vector2(34.0 * _s, 0)
	icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(icon)

	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = value
	sl.custom_minimum_size = Vector2(_menu_item_width() * 0.85, 28.0 * _s)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.value_changed.connect(func(v: float) -> void: on_change.call(v))
	# 提示文本用标签说明这是哪一路（主音量 / 音乐 / 音效）
	sl.tooltip_text = label
	row.add_child(sl)

	var val := UiKit.make_label("%d%%" % int(round(value * 100.0)),
		UiKit.fs(13, _s), MtPalette.DIM)
	val.custom_minimum_size = Vector2(46.0 * _s, 0)
	val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(val)
	return row


'''
s = s[:old_set_start] + new_set + s[old_set_end:]

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("step 2 ok: root + settings")

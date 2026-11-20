"""修静音按钮的两条（用户截图）。

## 1. 「怎么整个窗口还跟着变了」

`_volume_row` 里喇叭的 `pressed` 回调最后调了 `_rebuild()`。
`_rebuild()` 会清空 `_body` 的所有子节点再重建 —— 容器在那一瞬间尺寸归零，
`_relayout()` 又按内容重新算位置，整页就"跳"了一下。

**修法**：不要 `_rebuild()`。直接更新那个按钮的图标和滑块的值。

## 2. 「声音大小数字也没变化」

静音只翻了 `_audio_enabled` 布尔值，滑块值和百分比标签都没动。

**修法**：静音时把滑块设为 0（取消静音时恢复到之前的音量），
数字自然跟着变（上一轮已经让标签接进 `value_changed`）。
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# 记录静音前的音量，取消静音时恢复
s = s.replace(
'''## 窗口模式（false = 窗口 / true = 全屏）。初值由 `set_settings()` 注入。
var _fullscreen: bool = false''',
'''## 窗口模式（false = 窗口 / true = 全屏）。初值由 `set_settings()` 注入。
var _fullscreen: bool = false
## 静音前的音量（取消静音时恢复）。
var _volume_before_mute: float = 1.0''', 1)

old = '''	speaker.tooltip_text = I18n.t("set_mute")
	speaker.pressed.connect(func() -> void:
		_audio_enabled = not _audio_enabled
		_settings_changed()
		_rebuild())
	speaker.name = "SpeakerButton"
	row.add_child(speaker)'''

new = '''	speaker.tooltip_text = I18n.t("set_mute")
	speaker.name = "SpeakerButton"
	row.add_child(speaker)'''

assert old in s, "SPEAKER"
s = s.replace(old, new, 1)

# 在滑块和标签创建之后接上喇叭的回调（此时能访问 sl / val）
old2 = '''	sl.value_changed.connect(func(v: float) -> void:
		val.text = "%d%%" % int(round(v * 100.0))
		on_change.call(v))'''

new2 = '''	sl.value_changed.connect(func(v: float) -> void:
		val.text = "%d%%" % int(round(v * 100.0))
		on_change.call(v))

	# ★ 喇叭：静音时**把滑块归零**，取消静音时恢复。
	#
	#   两个坑：
	#   1. 原来这里调了 `_rebuild()` —— 它会清空并重建 `_body`，
	#      容器尺寸瞬间归零再恢复，整页会"跳"一下（用户「整个窗口还跟着变了」）。
	#      现在只改图标和滑块，不重建。
	#   2. 原来只翻了 `_audio_enabled`，滑块和数字都没动
	#      （用户「声音大小数字也没变化」）。
	speaker.pressed.connect(func() -> void:
		_audio_enabled = not _audio_enabled
		if _audio_enabled:
			# 取消静音：恢复之前的音量
			sl.value = _volume_before_mute
			speaker.text = "◁))"
			speaker.add_theme_color_override("font_color", MtPalette.ACCENT)
		else:
			# 静音：记住当前音量再归零
			_volume_before_mute = sl.value
			sl.value = 0.0
			speaker.text = "◁×"
			speaker.add_theme_color_override("font_color", MtPalette.DIM)
		# sl.value 变化会触发上面的 value_changed → 数字同步
		_settings_changed())'''

assert old2 in s, "SLIDER"
s = s.replace(old2, new2, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("speaker: no rebuild + slider zeroed")

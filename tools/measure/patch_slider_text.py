"""修：拖动音量滑块时，右侧百分比数字不跟着变。

## 用户

> 「这里声音滑动的时候，数字怎么不跟着动？」

## 根因

`_volume_row` 里：

```gdscript
var val := UiKit.make_label("%d%%" % int(round(value * 100.0)), ...)
...
sl.value_changed.connect(func(v: float) -> void: on_change.call(v))
```

`val` 的文本只在**创建时**算了一次，`value_changed` 只调了 `on_change`
（更新 `_music_gain`），没碰 `val.text`。

## 修法

把 `val` 的更新接进 `value_changed`，和 `on_change` 一起执行。
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

old = '''	sl.tooltip_text = label
	sl.value_changed.connect(func(v: float) -> void: on_change.call(v))
	row.add_child(sl)'''

new = '''	sl.tooltip_text = label
	row.add_child(sl)

	# ★ 百分比标签要**跟着滑块实时更新**（用户「数字怎么不跟着动？」）。
	#   原来只算了初始值，拖动时没有任何更新。
	var val := UiKit.make_label("%d%%" % int(round(value * 100.0)),
		UiKit.fs(14, _s), MtPalette.DIM)
	val.custom_minimum_size = Vector2(64.0 * _s, 0)
	val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)

	sl.value_changed.connect(func(v: float) -> void:
		val.text = "%d%%" % int(round(v * 100.0))
		on_change.call(v))'''

assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

# 删掉原来那段（在滑块之前创建的 val）
old_dup = '''	var val := UiKit.make_label("%d%%" % int(round(value * 100.0)),
		UiKit.fs(14, _s), MtPalette.DIM)
	val.custom_minimum_size = Vector2(64.0 * _s, 0)
	val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)
	return row'''
new_dup = '''	return row'''
if old_dup in s:
    s = s.replace(old_dup, new_dup, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("live percent label")

"""图鉴：列表项用图标 + 文字；详情区显示大图（用户「应该显示的是图片」）。"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

old = '''	for i in range(rows.size()):
		var e: Dictionary = rows[i]
		var label := String(e.get("name", "?"))
		if _codex_tab == 0:
			label = "%s　HP %d" % [label, int(e.get("hp", 0))]
		elif _codex_tab == 3:
			label = "%s　攻 %d%%" % [label, int(e.get("atk_pct", 0))]
		var idx := i
		var b := UiKit.make_button(label,
			Vector2((_codex_w()) * 0.52 - 16.0 * _s, 30.0 * _s),
			UiKit.fs(13, _s))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func() -> void: _show_codex_detail(idx))
		_codex_list.add_child(b)'''

new = '''	# ★ 每一行 = **图标 + 名称/数值**（用户「图鉴应该显示的是图片，而不是文字」）。
	#
	#   图标用 `get_codex_info()` 里的 `sprite` 字段，走 `SpriteLib` 取纹理；
	#   取不到时退化成同尺寸的占位方块，不让行高跳动。
	for i in range(rows.size()):
		var e: Dictionary = rows[i]
		var idx := i
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", int(10 * _s))
		row.custom_minimum_size = Vector2((_codex_w()) * 0.52, 40.0 * _s)

		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(34.0 * _s, 34.0 * _s)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var spr := String(e.get("sprite", ""))
		if not spr.is_empty():
			var t := SpriteLib.tex(spr)
			if t != null:
				icon.texture = t
		row.add_child(icon)

		var label := String(e.get("name", "?"))
		if _codex_tab == 0:
			label = "%s　HP %d" % [label, int(e.get("hp", 0))]
		elif _codex_tab == 3:
			label = "%s　攻 %d%%" % [label, int(e.get("atk_pct", 0))]
		var lb := UiKit.make_label(label, UiKit.fs(14, _s), MtPalette.TEXT)
		lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lb)

		var hit := Button.new()
		hit.flat = true
		hit.focus_mode = Control.FOCUS_NONE
		hit.set_anchors_preset(Control.PRESET_FULL_RECT)
		hit.pressed.connect(func() -> void: _show_codex_detail(idx))
		row.add_child(hit)

		_codex_list.add_child(row)'''

assert old in s, "LIST"
s = s.replace(old, new, 1)

# 需要 SpriteLib
if "const SpriteLib" not in s:
    s = s.replace('const I18n = preload("res://scripts/core/i18n.gd")',
                  'const I18n = preload("res://scripts/core/i18n.gd")\n'
                  'const SpriteLib = preload("res://scripts/core/sprite_lib.gd")', 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("codex rows use icons")

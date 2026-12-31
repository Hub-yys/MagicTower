extends Control

## EndScreen —— 死亡 / 通关界面（共用一套布局，靠 mode 区分）。
##
## 铁律：结局判定由 C++ 的 is_game_over() / is_victory() 与 ActionResult
## type（"game_over" / "victory"）给出，本文件只负责呈现与重开按钮。

const MtPalette = preload("res://scripts/core/mt_palette.gd")
const UiKit = preload("res://scripts/ui/ui_kit.gd")

signal restart_pressed
signal quit_pressed

var _scrim: ColorRect
var _card: Panel
var _chrome: UiKit.PanelChrome
var _badge: Label
var _title: Label
var _subtitle: Label
var _stats_box: VBoxContainer
var _btn_restart: Button
var _mode := ""
var _s := 1.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	_build()


func _build() -> void:
	var vp := get_viewport_rect().size
	_s = UiKit.ui_scale(vp)

	_scrim = UiKit.make_scrim(vp, 0.78)
	add_child(_scrim)

	var card_w := 520.0 * _s
	var card_h := 480.0 * _s
	_card = UiKit.make_glass_panel(Vector2(card_w, card_h),
		Color(0.036, 0.102, 0.140, 0.96), MtPalette.BORDER_SOFT,
		int(18.0 * _s), 0.0, MtPalette.ACCENT, 28, true)
	_card.position = Vector2(vp.x * 0.5 - card_w * 0.5, vp.y * 0.5 - card_h * 0.5)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_card)
	for ch in _card.get_children():
		if ch is UiKit.PanelChrome:
			_chrome = ch

	var pad := 36.0 * _s
	var center := VBoxContainer.new()
	center.position = Vector2(pad, 28.0 * _s)
	center.size = Vector2(card_w - pad * 2.0, card_h - 56.0 * _s)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_theme_constant_override("separation", int(12.0 * _s))
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(center)

	_badge = UiKit.make_label("◆  旅 程 结 束  ◆", UiKit.fs(12, _s), MtPalette.DIM)
	_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_badge)

	_title = UiKit.make_label("", UiKit.fs(48, _s), MtPalette.DANGER)
	_title.add_theme_color_override("font_outline_color", Color(0.01, 0.03, 0.05, 0.90))
	_title.add_theme_constant_override("outline_size", 6)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_title)

	_subtitle = UiKit.make_label("", UiKit.fs(15, _s), MtPalette.DIM)
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_subtitle)

	var sep := UiKit.make_soft_divider(card_w - pad * 2.0,
		Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.45), true)
	center.add_child(sep)

	var stats_panel := PanelContainer.new()
	var sb := UiKit.well_style(MtPalette.PANEL_WELL,
		Color(MtPalette.BORDER.r, MtPalette.BORDER.g, MtPalette.BORDER.b, 0.34), int(12.0 * _s))
	sb.content_margin_left = 24.0 * _s
	sb.content_margin_right = 24.0 * _s
	sb.content_margin_top = 14.0 * _s
	sb.content_margin_bottom = 14.0 * _s
	stats_panel.add_theme_stylebox_override("panel", sb)
	stats_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(stats_panel)

	_stats_box = VBoxContainer.new()
	_stats_box.add_theme_constant_override("separation", int(8.0 * _s))
	stats_panel.add_child(_stats_box)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 8.0 * _s)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(spacer)

	_btn_restart = UiKit.make_button("重新开始  (Enter)",
		Vector2(300.0 * _s, 48.0 * _s), UiKit.fs(17, _s))
	_btn_restart.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_btn_restart.pressed.connect(_emit_restart)
	center.add_child(_btn_restart)

	var btn_quit := UiKit.make_button("退出游戏  (Esc)",
		Vector2(300.0 * _s, 40.0 * _s), UiKit.fs(15, _s))
	btn_quit.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn_quit.pressed.connect(_emit_quit)
	center.add_child(btn_quit)

	_btn_restart.grab_focus()


func _emit_restart() -> void:
	restart_pressed.emit()


func _emit_quit() -> void:
	quit_pressed.emit()


# ================================================================ 对外接口

func is_showing() -> bool:
	return visible


## mode: "dead" | "victory"
func show_result(mode: String, stats: Dictionary, ending: Dictionary = {}) -> void:
	_mode = mode
	visible = true

	var accent := MtPalette.ACCENT if mode == "victory" else MtPalette.DANGER
	if mode == "victory":
		if not ending.is_empty():
			# 2.0 Phase5：根据线索数/深渊契约在四结局中选一，文案全部来自 C++。
			accent = Color.from_string(String(ending.get("color", "#7fdfd0")), MtPalette.ACCENT)
			_badge.text = "◆  %s  ◆" % String(ending.get("badge", "结局"))
			_badge.add_theme_color_override("font_color", MtPalette.GOLD if String(ending.get("id", "")) != "abyss_whisper" else accent)
			_title.text = String(ending.get("title", "通  关"))
			_title.add_theme_color_override("font_color", accent)
			_subtitle.text = String(ending.get("subtitle", ""))
		else:
			_badge.text = "◆  凯 旋 浮 出 海 面  ◆"
			_badge.add_theme_color_override("font_color", MtPalette.GOLD)
			_title.text = "通  关"
			_title.add_theme_color_override("font_color", MtPalette.ACCENT)
			_subtitle.text = "你击败了深渊鮟鱇，浮出了海面。"
	else:
		_badge.text = "◆  沉 眠 于 深 渊  ◆"
		_badge.add_theme_color_override("font_color", Color(MtPalette.DANGER.r, MtPalette.DANGER.g, MtPalette.DANGER.b, 0.85))
		_title.text = "你 倒 下 了"
		_title.add_theme_color_override("font_color", MtPalette.DANGER)
		_subtitle.text = "勇者的旅程到此为止……"

	if _card != null:
		_card.add_theme_stylebox_override("panel",
			UiKit.glass_style(Color(0.036, 0.102, 0.140, 0.96),
				Color(accent.r, accent.g, accent.b, 0.58), 1, int(18.0 * _s), 28))
	if _chrome != null:
		_chrome.accent = accent
		_chrome.queue_redraw()

	_rebuild_stats(stats)

	modulate = Color(1, 1, 1, 0)
	_card.pivot_offset = _card.size * 0.5
	_card.scale = Vector2(0.94, 0.94)
	var t := create_tween()
	t.set_parallel(true)
	t.tween_property(self, "modulate", Color.WHITE, 0.28)
	t.tween_property(_card, "scale", Vector2.ONE, 0.36) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	_btn_restart.grab_focus()


func hide_result() -> void:
	visible = false
	_mode = ""


func _rebuild_stats(stats: Dictionary) -> void:
	for c in _stats_box.get_children():
		c.queue_free()

	var lvl := String(stats.get("level_label", ""))
	if lvl.is_empty() or lvl == "?":
		lvl = "第 %d 关" % int(stats.get("floor", 1))
	var ch := String(stats.get("chapter_name", ""))
	var stage_text := "%s · %s" % [lvl, ch] if not ch.is_empty() else lvl

	var rows := [
		["最终关卡", stage_text, MtPalette.ACCENT],
		["等级", "Lv.%d" % int(stats.get("level", 1)), MtPalette.EXP_COLOR],
		["攻击 / 防御", "%d / %d" % [int(stats.get("atk", 0)), int(stats.get("def", 0))], MtPalette.TEXT],
		["金币", str(int(stats.get("gold", 0))), MtPalette.GOLD],
	]
	if stats.has("clues"):
		var sigil_txt: String = "已持有" if bool(stats.get("purify_sigil", false)) else "未持有"
		rows.append(["记忆残片 / 净化圣印", "%d / 6　·　%s" % [int(stats.get("clues", 0)), sigil_txt],
			MtPalette.ACCENT if bool(stats.get("purify_sigil", false)) else MtPalette.DIM])
		rows.append(["深渊契约", "%d / 3 层" % int(stats.get("abyss_contract", 0)),
			Color(0.82, 0.58, 1.0) if int(stats.get("abyss_contract", 0)) > 0 else MtPalette.DIM])

	for row in rows:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var k := UiKit.make_label(String(row[0]), UiKit.fs(15, _s), MtPalette.DIM)
		k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		k.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		h.add_child(k)

		var v := UiKit.make_label(String(row[1]), UiKit.fs(17, _s), row[2])
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(v)

		_stats_box.add_child(h)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("mt_confirm") or event.is_action_pressed("ui_accept"):
		restart_pressed.emit()
		get_viewport().set_input_as_handled()

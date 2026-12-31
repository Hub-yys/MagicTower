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
var _ending_id := ""
var _ending_color := Color.WHITE
var _ending_art: Control = null


class EndingArt extends Control:
	var host: Control = null
	func _draw() -> void:
		if host != null and host.has_method("_draw_ending_art"):
			host.call("_draw_ending_art", self)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	_build()


func _build() -> void:
	var vp := get_viewport_rect().size
	_s = UiKit.ui_scale(vp)

	_scrim = UiKit.make_scrim(vp, 0.78)
	add_child(_scrim)
	# Phase5 结局专属程序化徽记画面：在暗幕之上、结算卡之下绘制。
	_ending_art = EndingArt.new()
	_ending_art.host = self
	_ending_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ending_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_ending_art)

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
	_ending_id = String(ending.get("id", "")) if mode == "victory" else ""
	_ending_color = accent
	if _ending_art != null:
		_ending_art.queue_redraw()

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
	_ending_id = ""
	if _ending_art != null:
		_ending_art.queue_redraw()


## 四种结局各自的程序化图文徽记：不依赖外部 CG 素材，由主题色 + 象征图形构成。
func _draw_ending_art(c: Control) -> void:
	if _ending_id.is_empty() or c == null:
		return
	var vp: Vector2 = c.size
	if vp.x < 300.0 or vp.y < 300.0:
		return
	var col: Color = _ending_color
	var r: float = minf(vp.x, vp.y) * 0.115
	var ly: float = vp.y * 0.34
	var lx: float = maxf(vp.x * 0.15, 140.0)
	var rx: float = vp.x - lx
	# 背景光晕与散落微粒
	for side in [lx, rx]:
		c.draw_circle(Vector2(side, ly), r * 1.65, Color(col.r, col.g, col.b, 0.055))
		c.draw_arc(Vector2(side, ly), r * 1.42, 0.0, TAU, 64, Color(col.r, col.g, col.b, 0.26), 2.0, true)
		for k in 12:
			var a: float = float(k) * TAU / 12.0 + 0.2
			var rr: float = r * (1.72 + 0.16 * float(k % 3))
			c.draw_circle(Vector2(side, ly) + Vector2(cos(a), sin(a)) * rr, 2.4, Color(col.r, col.g, col.b, 0.48))
	_draw_end_emblem(c, Vector2(lx, ly), r, col)
	_draw_end_emblem(c, Vector2(rx, ly), r * 0.86, col)


func _draw_end_emblem(c: Control, pos: Vector2, r: float, col: Color) -> void:
	var hi := Color(col.r * 0.45 + 0.55, col.g * 0.45 + 0.55, col.b * 0.45 + 0.55, 0.94)
	match _ending_id:
		"surface":
			# 日出海面：半轮金日 + 海平线 + 上升光束
			c.draw_arc(pos + Vector2(0, r * 0.22), r * 0.58, PI, TAU, 36, hi, r * 0.10, true)
			for k in 5:
				var a: float = PI + float(k + 1) * PI / 6.0
				c.draw_line(pos + Vector2(0, r * 0.22) + Vector2(cos(a), sin(a)) * r * 0.78,
					pos + Vector2(0, r * 0.22) + Vector2(cos(a), sin(a)) * r * 1.10, Color(hi.r, hi.g, hi.b, 0.74), 4.0, true)
			for k in 3:
				var yy: float = r * 0.28 + float(k) * r * 0.20
				c.draw_polyline(PackedVector2Array([pos + Vector2(-r * 0.85, yy), pos + Vector2(-r * 0.35, yy - 7), pos + Vector2(0, yy), pos + Vector2(r * 0.35, yy + 7), pos + Vector2(r * 0.85, yy)]),
					Color(col.r, col.g, col.b, 0.78 - float(k) * 0.14), 4.0, true)
		"new_king":
			# 潮核王冠：三尖冠 + 中央潮核菱形
			var pts := PackedVector2Array([pos + Vector2(-r * 0.72, r * 0.38), pos + Vector2(-r * 0.82, -r * 0.42),
				pos + Vector2(-r * 0.36, -r * 0.08), pos + Vector2(0, -r * 0.68), pos + Vector2(r * 0.36, -r * 0.08),
				pos + Vector2(r * 0.82, -r * 0.42), pos + Vector2(r * 0.72, r * 0.38)])
			c.draw_colored_polygon(pts, Color(col.r, col.g, col.b, 0.24))
			c.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[4], pts[5], pts[6], pts[0]]), hi, r * 0.075, true)
			c.draw_colored_polygon(PackedVector2Array([pos + Vector2(0, -r * 0.22), pos + Vector2(r * 0.16, 0), pos + Vector2(0, r * 0.22), pos + Vector2(-r * 0.16, 0)]), hi)
			c.draw_line(pos + Vector2(-r * 0.68, r * 0.23), pos + Vector2(r * 0.68, r * 0.23), Color(hi.r, hi.g, hi.b, 0.84), r * 0.06, true)
		"tide_reborn":
			# 潮汐新生：向心漩涡 + 三枚潮纹
			for k in 4:
				var rr: float = r * (0.32 + float(k) * 0.22)
				var start: float = float(k) * 1.15 - 0.6
				c.draw_arc(pos, rr, start, start + PI * 1.48, 34, Color(hi.r, hi.g, hi.b, 0.92 - float(k) * 0.13), r * 0.065, true)
			c.draw_circle(pos, r * 0.14, hi)
			for k in 3:
				var yy2: float = r * (0.82 + float(k) * 0.14)
				c.draw_polyline(PackedVector2Array([pos + Vector2(-r * 0.62, yy2), pos + Vector2(-r * 0.2, yy2 - 6), pos + Vector2(0, yy2), pos + Vector2(r * 0.2, yy2 + 6), pos + Vector2(r * 0.62, yy2)]),
					Color(col.r, col.g, col.b, 0.76 - float(k) * 0.18), 3.5, true)
		"abyss_whisper":
			# 黑潮之眼：眼形轮廓 + 紫瞳 + 向下缠绕的触丝
			var eye := PackedVector2Array()
			for k in 21:
				var t: float = float(k) / 20.0
				eye.append(pos + Vector2(lerpf(-r, r, t), -sin(t * PI) * r * 0.40))
			for k in 21:
				var t2: float = float(k) / 20.0
				eye.append(pos + Vector2(lerpf(r, -r, t2), sin(t2 * PI) * r * 0.40))
			c.draw_polyline(eye, hi, r * 0.075, true)
			c.draw_circle(pos, r * 0.31, Color(0.10, 0.03, 0.18, 0.94))
			c.draw_arc(pos, r * 0.31, 0.0, TAU, 32, hi, r * 0.07, true)
			c.draw_circle(pos, r * 0.13, Color(0.84, 0.54, 1.0, 0.98))
			for k in 5:
				var bx: float = lerpf(-r * 0.72, r * 0.72, float(k) / 4.0)
				var pts2 := PackedVector2Array([pos + Vector2(bx, r * 0.42), pos + Vector2(bx + r * 0.10, r * 0.62),
					pos + Vector2(bx - r * 0.08, r * 0.82), pos + Vector2(bx + r * 0.05, r * 1.03)])
				c.draw_polyline(pts2, Color(col.r, col.g, col.b, 0.72), r * 0.05, true)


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

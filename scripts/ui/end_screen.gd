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

	_scrim = UiKit.make_scrim(vp, 0.82)
	add_child(_scrim)

	var col_w := 440.0 * _s
	var col_h := 420.0 * _s
	var center := VBoxContainer.new()
	center.position = Vector2(vp.x * 0.5 - col_w * 0.5, vp.y * 0.5 - col_h * 0.5)
	center.size = Vector2(col_w, col_h)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_theme_constant_override("separation", int(14.0 * _s))
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_title = UiKit.make_label("", UiKit.fs(52, _s), MtPalette.DANGER)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_title)

	_subtitle = UiKit.make_label("", UiKit.fs(16, _s), MtPalette.DIM)
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_subtitle)

	var sep := UiKit.make_separator(col_w)
	center.add_child(sep)

	_stats_box = VBoxContainer.new()
	_stats_box.add_theme_constant_override("separation", int(6.0 * _s))
	center.add_child(_stats_box)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 10.0 * _s)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(spacer)

	_btn_restart = UiKit.make_button("重新开始  (Enter)",
		Vector2(280.0 * _s, 48.0 * _s), UiKit.fs(17, _s))
	_btn_restart.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_btn_restart.pressed.connect(_emit_restart)
	center.add_child(_btn_restart)

	var btn_quit := UiKit.make_button("退出游戏  (Esc)",
		Vector2(280.0 * _s, 40.0 * _s), UiKit.fs(15, _s))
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
func show_result(mode: String, stats: Dictionary) -> void:
	_mode = mode
	visible = true

	if mode == "victory":
		_title.text = "通  关"
		_title.add_theme_color_override("font_color", MtPalette.ACCENT)
		_subtitle.text = "你击败了深海鮟鱇，浮出了海面。"
	else:
		_title.text = "你 倒 下 了"
		_title.add_theme_color_override("font_color", MtPalette.DANGER)
		_subtitle.text = "勇者的旅程到此为止……"

	_rebuild_stats(stats)

	modulate = Color(1, 1, 1, 0)
	_title.scale = Vector2(1.4, 1.4)
	_title.pivot_offset = _title.size * 0.5
	var t := create_tween()
	t.set_parallel(true)
	t.tween_property(self, "modulate", Color.WHITE, 0.28)
	t.tween_property(_title, "scale", Vector2.ONE, 0.42) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	_btn_restart.grab_focus()


func hide_result() -> void:
	visible = false
	_mode = ""


func _rebuild_stats(stats: Dictionary) -> void:
	for c in _stats_box.get_children():
		c.queue_free()

	var rows := [
		["最终楼层", "第 %d 层" % int(stats.get("floor", 1)), MtPalette.TEXT],
		["等级", "Lv.%d" % int(stats.get("level", 1)), MtPalette.EXP_COLOR],
		["攻击 / 防御", "%d / %d" % [int(stats.get("atk", 0)), int(stats.get("def", 0))], MtPalette.TEXT],
		["金币", str(int(stats.get("gold", 0))), MtPalette.GOLD],
	]

	for row in rows:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var k := UiKit.make_label(String(row[0]), UiKit.fs(15, _s), MtPalette.DIM)
		k.custom_minimum_size = Vector2(160.0 * _s, 0)
		k.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(k)

		var v := UiKit.make_label(String(row[1]), UiKit.fs(17, _s), row[2])
		v.custom_minimum_size = Vector2(200.0 * _s, 0)
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		h.add_child(v)

		_stats_box.add_child(h)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("mt_confirm") or event.is_action_pressed("ui_accept"):
		restart_pressed.emit()
		get_viewport().set_input_as_handled()

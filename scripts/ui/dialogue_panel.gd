extends Control

## DialoguePanel —— NPC 对话面板。
##
## 铁律：对话文本来自 ActionResult 的 `text` 字段（契约 §8 type="npc"），
## 本文件不生成任何剧情文字，只做打字机效果与排版。
##
## 面板高度按文本长度自适应（夹在 MIN_H ~ MAX_H 之间），
## 保证长对话不会被裁掉。

signal advanced
signal closed

const MtPalette = preload("res://scripts/core/mt_palette.gd")
const UiKit = preload("res://scripts/ui/ui_kit.gd")

const MARGIN := 24
const MIN_H := 150
const MAX_H := 300
const HEAD_H := 48          # 名字行 + 分隔线
const FOOT_H := 30          # 底部提示
const PAD_V := 14
const TEXT_SIZE := 17       # 对话正文字号
const LINE_SPACING := 6     # 行距
const TYPE_SPEED := 0.016   # 每字秒数
# 16:9 布局下窗口宽 2400，铺满整行会宽得离谱（一行字横跨整个屏幕很难读）。
# 限制一个最大宽度并水平居中。
const MAX_W := 1320.0

var _scrim: ColorRect
var _panel: Panel
var _name_label: Label
var _text_label: Label
var _hint: Label

var _open := false
var _full_text := ""
var _typing := false
var _type_tween: Tween = null
var _hint_tween: Tween = null
var _s := 1.0
var _text_size := TEXT_SIZE
var _panel_w := 1320.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	visible = false


func _build() -> void:
	var vp := get_viewport_rect().size
	_s = UiKit.ui_scale(vp)
	_text_size = UiKit.fs(TEXT_SIZE, _s)
	var head_h := float(HEAD_H) * _s
	var min_h := float(MIN_H) * _s
	var margin := float(MARGIN) * _s
	_panel_w = minf(vp.x - margin * 2.0, MAX_W * clampf(_s, 1.0, 1.3))
	var init_w := _panel_w

	_scrim = UiKit.make_scrim(vp, 0.45)
	_scrim.visible = false
	add_child(_scrim)

	_panel = Panel.new()
	_panel.size = Vector2(init_w, min_h)
	_panel.position = Vector2((vp.x - init_w) * 0.5, vp.y - min_h - margin)
	_panel.add_theme_stylebox_override("panel",
		UiKit.panel_style(MtPalette.PANEL, MtPalette.ACCENT, 2, 12))
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)

	_name_label = UiKit.make_label("神秘人", UiKit.fs(16, _s), MtPalette.ACCENT)
	_name_label.position = Vector2(22.0 * _s, 14.0 * _s)
	_name_label.size = Vector2(300.0 * _s, 22.0 * _s)
	_panel.add_child(_name_label)

	var sep := UiKit.make_separator(init_w - 44.0 * _s, MtPalette.BORDER)
	sep.position = Vector2(22.0 * _s, 42.0 * _s)
	_panel.add_child(sep)

	_text_label = Label.new()
	_text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_text_label.position = Vector2(22.0 * _s, head_h + 6.0 * _s)
	_text_label.size = Vector2(init_w - 44.0 * _s, min_h - head_h - float(FOOT_H) * _s)
	_text_label.add_theme_font_size_override("font_size", _text_size)
	_text_label.add_theme_color_override("font_color", MtPalette.TEXT)
	_text_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_text_label)

	_hint = UiKit.make_label("Enter / 空格 继续", UiKit.fs(12, _s), MtPalette.DIM)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_panel.add_child(_hint)


# ================================================================ 对外接口

func is_open() -> bool:
	return _open


## 显示怪物详情（右键查看，需求 3）。
## 所有数值直接来自 C++ 的 get_monster_info（契约 §6），本层不推算任何战斗公式。
func show_monster_info(mon: Dictionary, player_cell: Vector2i, mon_cell: Vector2i) -> void:
	var mon_name := String(mon.get("name", "不明生物"))
	var hp := int(mon.get("hp", 0))
	var atk := int(mon.get("atk", 0))
	var dfn := int(mon.get("def", 0))
	var gold := int(mon.get("gold", 0))
	var exp := int(mon.get("exp", 0))
	var can_beat := bool(mon.get("can_defeat", false))
	var dmg := int(mon.get("damage_taken", 0))
	var safe := bool(mon.get("safe", false))

	var lines: Array[String] = []
	lines.append("生命 %d    攻击 %d    防御 %d" % [hp, atk, dfn])
	lines.append("击杀奖励：%d 金币  %d 经验" % [gold, exp])

	if can_beat:
		if safe:
			lines.append("★ 可以无伤击杀（你的防御已完全抵消它的攻击）")
		else:
			lines.append("● 可以击败，但你将损失 %d 点生命" % dmg)
	else:
		if dmg > 0:
			lines.append("✖ 目前打不过：硬拼会损失 %d 点生命" % dmg)
		else:
			lines.append("✖ 目前打不过：你的攻击不足以破防，先提升实力吧")

	lines.append("")
	lines.append("左键点击它即可攻击")

	# 用 dialogue 面板展示，但关掉打字机（信息面板要一次看全）
	_open = true
	visible = true
	_scrim.visible = true
	_full_text = "\n".join(lines)
	_name_label.text = mon_name
	_name_label.add_theme_color_override("font_color",
		MtPalette.SAFE if can_beat else MtPalette.DANGER)

	_layout_for_text(_full_text)

	_hint.text = "右键 / Esc 关闭"
	_hint.modulate = Color(1, 1, 1, 1)
	modulate = Color(1, 1, 1, 0)

	var target_y := _panel.position.y
	_panel.position.y = target_y + 12
	var t := create_tween()
	t.set_parallel(true)
	t.tween_property(self, "modulate", Color.WHITE, 0.12)
	t.tween_property(_panel, "position:y", target_y, 0.16) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	# 信息面板直接显示全文，不逐字打
	_typing = false
	_text_label.text = _full_text


## 显示一段对话。speaker 可选（契约未提供 NPC 名字时用默认称呼）。
func show_dialogue(text: String, speaker: String = "神秘人") -> void:
	_open = true
	visible = true
	_scrim.visible = true
	_full_text = text
	_name_label.text = speaker
	# 恢复 NPC 对话的默认样式（可能刚从「怪物信息」面板切换过来）
	_name_label.add_theme_color_override("font_color", MtPalette.ACCENT)
	_hint.text = "Enter / 空格 继续"
	_typing = true

	_layout_for_text(text)

	_hint.modulate = Color(1, 1, 1, 0)
	modulate = Color(1, 1, 1, 0)

	var target_y := _panel.position.y
	_panel.position.y = target_y + 12
	var t := create_tween()
	t.set_parallel(true)
	t.tween_property(self, "modulate", Color.WHITE, 0.14)
	t.tween_property(_panel, "position:y", target_y, 0.18) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	_start_typewriter()


## 按文本量计算面板高度并摆好底部位置。
func _layout_for_text(text: String) -> void:
	var vp := get_viewport_rect().size
	var margin := float(MARGIN) * _s
	var head_h := float(HEAD_H) * _s
	var foot_h := float(FOOT_H) * _s
	var panel_w := _panel_w
	var inner_w := panel_w - 44.0 * _s
	var panel_x := (vp.x - panel_w) * 0.5

	# 用真实字体量出折行后的高度
	var font: Font = _text_label.get_theme_font("font")
	if font == null:
		font = ThemeDB.fallback_font
	var needed := font.get_multiline_string_size(
		text, HORIZONTAL_ALIGNMENT_LEFT, inner_w, _text_size).y
	var line_h := maxf(1.0, float(_text_size) * 1.30)
	var lines := maxi(1, int(ceil(needed / line_h)))
	needed += float(lines - 1) * float(LINE_SPACING) * _s

	var h := clampf(head_h + foot_h + float(PAD_V) * _s + needed + 8.0,
		float(MIN_H) * _s, float(MAX_H) * _s * 1.4)
	_panel.size = Vector2(panel_w, h)
	_panel.position = Vector2(panel_x, vp.y - h - margin)

	_text_label.size = Vector2(inner_w, h - head_h - foot_h)
	_text_label.add_theme_constant_override("line_spacing", int(float(LINE_SPACING) * _s))
	_hint.position = Vector2(inner_w - 150.0 * _s, h - 26.0 * _s)
	_hint.size = Vector2(172.0 * _s, 20.0 * _s)


func close() -> void:
	if not _open:
		return
	_open = false
	_scrim.visible = false
	visible = false
	if _type_tween != null and _type_tween.is_valid():
		_type_tween.kill()
	if _hint_tween != null and _hint_tween.is_valid():
		_hint_tween.kill()
	closed.emit()


## 玩家按了确认键：正在打字则立刻显示全文，否则关闭。
func advance() -> void:
	if not _open:
		return
	if _typing:
		_finish_typing()
		return
	close()


# ================================================================ 打字机

func _start_typewriter() -> void:
	_typing = true
	_text_label.text = ""
	if _type_tween != null and _type_tween.is_valid():
		_type_tween.kill()

	var total := _full_text.length()
	if total <= 0:
		_finish_typing()
		return

	_type_tween = create_tween()
	_type_tween.tween_method(_set_visible_chars, 0, total, maxf(0.12, total * TYPE_SPEED))
	_type_tween.tween_callback(_finish_typing)


func _set_visible_chars(n: int) -> void:
	_text_label.text = _full_text.substr(0, int(n))


func _finish_typing() -> void:
	_typing = false
	if _type_tween != null and _type_tween.is_valid():
		_type_tween.kill()
	_text_label.text = _full_text

	if _hint_tween != null and _hint_tween.is_valid():
		_hint_tween.kill()
	_hint.modulate = Color.WHITE
	_hint_tween = create_tween()
	_hint_tween.set_loops()
	_hint_tween.tween_property(_hint, "modulate:a", 0.30, 0.65)
	_hint_tween.tween_property(_hint, "modulate:a", 1.0, 0.65)


# ================================================================ 输入

## 面板打开时，左键/确认键都可以推进或关闭。
## 右键的「关闭」统一交给 main.gd 处理（那里要区分"关面板"和"查看怪物"），
## 这里只管左键推进，避免两处重复消费同一个事件。
func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		advance()
		get_viewport().set_input_as_handled()

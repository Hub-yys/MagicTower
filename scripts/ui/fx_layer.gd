extends Control

## FxLayer —— 战斗演出层：伤害飘字、拾取提示、开门/升级提示。
##
## 铁律：本文件只做「把 C++ 给出的事实演出来」。
## 飘字文本只使用 ActionResult 与 monster dict 里的现成数值（damage_taken /
## exp_gain / gold_gain / amount），不做任何规则推导。
##
## 坐标系：本节点铺满整个可视区域（960×720），飘字用全局像素坐标定位。

const MtPalette = preload("res://scripts/core/mt_palette.gd")
const UiKit = preload("res://scripts/ui/ui_kit.gd")

var _active: Array = []
var _hp_bar: Control = null
var _hp_fill: ColorRect = null
var _hp_name: Label = null
## 连击飘字聚合：同一目标在很短时间内连续受伤，只更新同一个数字，
## 避免倍速战斗下十几个 "-13" 叠在角色身上。敌方受伤=琥珀色，玩家受伤=红色并带 HP 前缀。
const DMG_ACC_WINDOW := 0.26
var _enemy_dmg_label: Label = null
var _enemy_dmg_total := 0
var _enemy_dmg_t := 0.0
var _player_dmg_label: Label = null
var _player_dmg_total := 0
var _player_dmg_t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_process(false)


# ================================================================ 怪物血条

## 在指定屏幕位置显示/更新怪物血条（连砍时直观看到剩余血量）。
func set_enemy_hp_bar(at: Vector2, hp: int, max_hp: int, enemy_name: String = "") -> void:
	if _hp_bar == null:
		_build_hp_bar()
	var w := 96.0
	_hp_bar.position = at - Vector2(w * 0.5, 0)
	_hp_bar.size = Vector2(w, 22)
	_hp_bar.visible = true

	var ratio := 0.0
	if max_hp > 0:
		ratio = clampf(float(hp) / float(max_hp), 0.0, 1.0)
	_hp_fill.size = Vector2(maxf(0.0, (w - 4) * ratio), 6)
	# 血条数值放在条内居中，避免和飘字重叠
	_hp_name.text = "%s %d/%d" % [enemy_name, hp, max_hp] if not enemy_name.is_empty() \
		else "%d/%d" % [hp, max_hp]


func clear_enemy_hp_bar() -> void:
	if _hp_bar != null:
		_hp_bar.visible = false


func _build_hp_bar() -> void:
	_hp_bar = Control.new()
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_bar.size = Vector2(96, 30)
	add_child(_hp_bar)

	# 数值文字放最上面一行，血条在其下方，飘字会从更上方升起，不打架
	_hp_name = UiKit.make_label("", 11, MtPalette.TEXT)
	_hp_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hp_name.size = Vector2(96, 14)
	_hp_name.position = Vector2(0, 0)
	_hp_bar.add_child(_hp_name)

	var back := ColorRect.new()
	back.color = Color(0.02, 0.08, 0.11, 0.90)
	back.size = Vector2(96, 8)
	back.position = Vector2(0, 16)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_bar.add_child(back)

	_hp_fill = ColorRect.new()
	_hp_fill.color = MtPalette.DANGER
	_hp_fill.size = Vector2(92, 6)
	_hp_fill.position = Vector2(2, 17)
	_hp_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_bar.add_child(_hp_fill)


# ================================================================ 对外接口

## 在指定像素位置弹出飘字。
## opts: {color, font_size, rise, dur, outline, shake}
func popup(text: String, pos: Vector2, opts: Dictionary = {}) -> Label:
	if text.strip_edges().is_empty():
		return null

	var color: Color = opts.get("color", MtPalette.TEXT)
	var font_size: int = int(opts.get("font_size", 20))
	var rise: float = float(opts.get("rise", 46.0))
	var dur: float = float(opts.get("dur", 0.85))
	var wobble: bool = bool(opts.get("wobble", false))

	var lbl := UiKit.make_outlined_label(text, font_size, color)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.size = Vector2(220, font_size + 16)
	lbl.position = pos - Vector2(110, lbl.size.y * 0.5)
	lbl.modulate = Color(1, 1, 1, 0)
	add_child(lbl)

	_active.append(lbl)
	set_process(true)

	var t := create_tween()
	t.set_parallel(true)

	# 淡入 -> 停留 -> 淡出
	t.tween_property(lbl, "modulate:a", 1.0, 0.10)
	t.tween_property(lbl, "position:y", lbl.position.y - rise, dur) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	# 弹出缩放
	lbl.scale = Vector2(0.6, 0.6)
	lbl.pivot_offset = lbl.size * 0.5
	t.tween_property(lbl, "scale", Vector2(1.12, 1.12), 0.14) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.chain().tween_property(lbl, "scale", Vector2(1.0, 1.0), 0.12)

	if wobble:
		t.tween_property(lbl, "rotation", 0.06, 0.06)
		t.tween_property(lbl, "rotation", -0.06, 0.06)
		t.tween_property(lbl, "rotation", 0.0, 0.06)

	t.chain().tween_property(lbl, "modulate:a", 0.0, 0.30) \
		.set_delay(maxf(0.0, dur - 0.40))
	t.chain().tween_callback(_retire.bind(lbl))
	return lbl


## 敌人受伤飘字：琥珀色，和玩家掉血区分；短时间连续命中聚合为它们的和。
func damage_number(amount: int, pos: Vector2) -> Label:
	if amount <= 0:
		return null
	var now := float(Time.get_ticks_msec()) / 1000.0
	if is_instance_valid(_enemy_dmg_label) and now - _enemy_dmg_t <= DMG_ACC_WINDOW \
			and not _enemy_dmg_label.is_queued_for_deletion():
		_enemy_dmg_total += amount
		_enemy_dmg_label.text = "-%d" % _enemy_dmg_total
		_enemy_dmg_t = now
		return _enemy_dmg_label
	_enemy_dmg_total = amount
	_enemy_dmg_t = now
	# 放在怪物血条（中心上方 38px）的上方，不再和血条名称/数字叠在同一行。
	_enemy_dmg_label = popup("-%d" % amount, pos + Vector2(26, -66), {
		"color": MtPalette.ATK_COLOR,
		"font_size": 24,
		"rise": 34.0,
		"dur": 0.66,
	})
	return _enemy_dmg_label


## 玩家受伤飘字：红色 "HP -X"，固定在人物左侧，不与怪物头顶的伤害叠在一起。
func player_damage_number(amount: int, pos: Vector2) -> Label:
	if amount <= 0:
		return null
	var now := float(Time.get_ticks_msec()) / 1000.0
	if is_instance_valid(_player_dmg_label) and now - _player_dmg_t <= DMG_ACC_WINDOW \
			and not _player_dmg_label.is_queued_for_deletion():
		_player_dmg_total += amount
		_player_dmg_label.text = "HP -%d" % _player_dmg_total
		_player_dmg_t = now
		return _player_dmg_label
	_player_dmg_total = amount
	_player_dmg_t = now
	_player_dmg_label = popup("HP -%d" % amount, pos + Vector2(-62, -20), {
		"color": MtPalette.DANGER,
		"font_size": 22,
		"rise": 30.0,
		"dur": 0.62,
	})
	return _player_dmg_label


## 战斗分出胜负时清掉残留伤害数字，为经验/金币腾出位置。
func clear_damage_numbers() -> void:
	for lbl in [_enemy_dmg_label, _player_dmg_label]:
		if is_instance_valid(lbl):
			_active.erase(lbl)
			lbl.queue_free()
	_enemy_dmg_label = null
	_player_dmg_label = null
	_enemy_dmg_total = 0
	_player_dmg_total = 0


## 获得经验/金币（绿色/金色）。
func gain_number(prefix: String, amount: int, pos: Vector2, color: Color) -> void:
	if amount <= 0:
		return
	popup("%s%d" % [prefix, amount], pos, {
		"color": color,
		"font_size": 17,
		"rise": 40.0,
		"dur": 0.9,
	})


## 通用提示（拾取 / 开门 / 升级）。
func notice(text: String, pos: Vector2, color: Color = MtPalette.ACCENT,
		font_size: int = 16) -> void:
	popup(text, pos, {
		"color": color,
		"font_size": font_size,
		"rise": 36.0,
		"dur": 0.9,
	})


## 屏幕中央的大字提示（升级 / 通关楼层）。
func center_banner(text: String, color: Color = MtPalette.ACCENT, font_size: int = 34) -> void:
	var vp := get_viewport_rect().size
	center_banner_at(text, Vector2(vp.x * 0.5, vp.y * 0.30), color, font_size)


## 在指定的屏幕位置弹出大字横幅（用于"对战 XXX"这类要避开棋盘中央的提示）。
func center_banner_at(text: String, at: Vector2, color: Color = MtPalette.ACCENT,
		font_size: int = 34) -> void:
	var vp := get_viewport_rect().size
	var lbl := UiKit.make_outlined_label(text, font_size, color)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.size = Vector2(vp.x, font_size + 20)
	lbl.position = Vector2(0, at.y - (font_size + 20) * 0.5)
	lbl.modulate = Color(1, 1, 1, 0)
	add_child(lbl)
	_active.append(lbl)
	set_process(true)

	var t := create_tween()
	t.set_parallel(true)
	t.tween_property(lbl, "modulate:a", 1.0, 0.18)
	t.tween_property(lbl, "position:y", lbl.position.y - 18.0, 0.7) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	lbl.scale = Vector2(0.8, 0.8)
	lbl.pivot_offset = lbl.size * 0.5
	t.tween_property(lbl, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK)
	t.chain().tween_property(lbl, "modulate:a", 0.0, 0.35).set_delay(0.55)
	t.chain().tween_callback(_retire.bind(lbl))


## 立即清空所有飘字（切层 / 重开）。
func clear_all() -> void:
	for lbl in _active:
		if is_instance_valid(lbl):
			lbl.queue_free()
	_active.clear()
	_enemy_dmg_label = null
	_player_dmg_label = null
	_enemy_dmg_total = 0
	_player_dmg_total = 0
	set_process(false)


# ================================================================ 内部

func _process(_delta: float) -> void:
	# 兜底回收：动画异常中断时也不会残留节点
	var alive: Array = []
	for lbl in _active:
		if is_instance_valid(lbl) and not lbl.is_queued_for_deletion():
			alive.append(lbl)
	_active = alive
	if _active.is_empty():
		set_process(false)


func _retire(lbl: Label) -> void:
	_active.erase(lbl)
	if is_instance_valid(lbl):
		lbl.queue_free()

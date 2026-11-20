extends Control

## ShopPanel —— 卡片式商店（5 列 × 2 行 = 10 个商品位）。
##
## 铁律不变：商品数据（图标/名称/描述/价格/kind/amount）全部来自
## GameApi.get_shop_info()（契约 §7），购买与刷新判定全部交给
## GameApi.buy_shop_item(index) / GameApi.refresh_shop()。
## 本文件不判断「金币够不够」「能不能刷新」——那是 C++ 的事，我们只演出它的返回。
##
## 交互：
## - 左键点卡片 → 购买
## - 鼠标悬停在卡片 → 卡片高亮 + 下方详情条显示商品效果
## - 方向键 / WASD → 在 5×2 网格里移动选中框
## - Enter / 空格 → 购买选中项
## - R 键 或 点「刷新」按钮 → 花金币重新上架
## - Esc / 右键 → 关闭（由 main.gd 处理）

const MtPalette = preload("res://scripts/core/mt_palette.gd")
const UiKit = preload("res://scripts/ui/ui_kit.gd")
const SpriteLib = preload("res://scripts/core/sprite_lib.gd")

signal item_bought(index: int)
signal refresh_requested
signal closed

## 设计基准（会按 _s 整体缩放）
const PANEL_W := 1180.0
const PANEL_H := 780.0
const COLS := 5
const ROWS := 2
const CARD_GAP := 16.0
const HEAD_H := 92.0
const DETAIL_H := 76.0
const FOOT_H := 66.0
const PAD := 28.0

var _s := 1.0
var _panel_w := PANEL_W
var _panel_h := PANEL_H

var _api: Object = null
var _items: Array = []          ## normalize_shop 后的商品 dict 数组
var _refresh_cost := 20         ## 刷新一次的价钱（契约 §7 的 refresh_cost，C++ 说了算）
var _cards: Array = []          ## Array[Panel]，与 _items 一一对应（空格子也在，只是压暗）
var _selected := 0
var _open := false

var _scrim: ColorRect = null
var _panel: Panel = null
var _grid: Control = null
var _detail_bg: Panel = null
var _detail_name: Label = null
var _detail_desc: Label = null
var _detail_cost: Label = null
var _gold_label: Label = null
var _refresh_btn: Button = null
var _hint: Label = null
var _toast: Label = null
var _toast_tween: Tween = null
var _built_for := Vector2.ZERO

## 每张卡片的子控件引用：刷新数据时只改文本/图标，不重建树
var _card_icon: Array = []
var _card_name: Array = []
var _card_cost: Array = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# ⚠️ 不能写 custom_minimum_size = size —— 会把 .tscn 里的旧像素尺寸
	# 冻成不可缩小的下限，导致 _setup_layout() 算出的尺寸被顶回去。
	_build()
	visible = false


func apply_rect(p: Vector2, s: Vector2) -> void:
	position = p
	if s.x < 1.0 or s.y < 1.0:
		return
	size = s
	if _built_for.is_equal_approx(s):
		return
	_built_for = s
	_rebuild()


func _rebuild() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_scrim = null
	_panel = null
	_grid = null
	_detail_bg = null
	_detail_name = null
	_detail_desc = null
	_detail_cost = null
	_gold_label = null
	_refresh_btn = null
	_hint = null
	_toast = null
	_toast_tween = null
	_cards.clear()
	_card_icon.clear()
	_card_name.clear()
	_card_cost.clear()
	_build()
	if _open:
		_fill_cards()
		_update_selection_visual()


# ================================================================ 构建

func _build() -> void:
	var vp := get_viewport_rect().size
	if vp.x < 100.0:
		vp = Vector2(2400, 1350)
	if _built_for == Vector2.ZERO:
		_built_for = vp
	_s = clampf(vp.x / 2400.0, 0.72, 1.9)

	_panel_w = minf(PANEL_W * _s, vp.x * 0.94)
	_panel_h = minf(PANEL_H * _s, vp.y * 0.92)

	_scrim = UiKit.make_scrim(vp)
	_scrim.visible = false
	add_child(_scrim)

	_panel = Panel.new()
	_panel.size = Vector2(_panel_w, _panel_h)
	_panel.position = Vector2((vp.x - _panel_w) * 0.5, (vp.y - _panel_h) * 0.5)
	_panel.add_theme_stylebox_override("panel",
		UiKit.panel_style(MtPalette.PANEL, MtPalette.BORDER, 2, int(14.0 * _s)))
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)

	var pad: float = PAD * _s

	# ---- 标题行
	var title := UiKit.make_label("深海商店", UiKit.fs(30, _s), MtPalette.ACCENT)
	title.position = Vector2(pad, pad * 0.55)
	title.size = Vector2(340.0 * _s, 42.0 * _s)
	_panel.add_child(title)

	var sub := UiKit.make_label("用金币换取潜得更深的资本", UiKit.fs(14, _s), MtPalette.DIM)
	sub.position = Vector2(pad + 2.0 * _s, pad * 0.55 + 36.0 * _s)
	sub.size = Vector2(440.0 * _s, 22.0 * _s)
	_panel.add_child(sub)

	_gold_label = UiKit.make_label("金币 0", UiKit.fs(20, _s), MtPalette.GOLD)
	_gold_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_gold_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_gold_label.position = Vector2(_panel_w - pad - 240.0 * _s, pad * 0.55 + 6.0 * _s)
	_gold_label.size = Vector2(240.0 * _s, 36.0 * _s)
	_panel.add_child(_gold_label)

	var sep_top := UiKit.make_separator(_panel_w - pad * 2.0)
	sep_top.position = Vector2(pad, pad * 0.55 + HEAD_H * _s * 0.76)
	_panel.add_child(sep_top)

	# ---- 5×2 卡片网格
	var grid_top: float = pad * 0.55 + HEAD_H * _s
	var grid_h: float = _panel_h - HEAD_H * _s - DETAIL_H * _s - FOOT_H * _s - pad * 1.9
	_grid = Control.new()
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid.position = Vector2(pad, grid_top)
	_grid.size = Vector2(_panel_w - pad * 2.0, maxf(80.0 * _s, grid_h))
	_panel.add_child(_grid)
	_build_cards()

	# ---- 详情条（悬停/选中显示商品效果）
	var detail_y: float = _grid.position.y + _grid.size.y + 10.0 * _s
	_detail_bg = Panel.new()
	_detail_bg.position = Vector2(pad, detail_y)
	_detail_bg.size = Vector2(_panel_w - pad * 2.0, DETAIL_H * _s - 10.0 * _s)
	_detail_bg.add_theme_stylebox_override("panel",
		UiKit.panel_style(Color(0.05, 0.14, 0.18, 0.92), MtPalette.BORDER, 1, 8))
	_detail_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_detail_bg)

	_detail_name = UiKit.make_label("把鼠标放到商品上查看效果", UiKit.fs(18, _s), MtPalette.ACCENT)
	_detail_name.position = Vector2(16.0 * _s, 9.0 * _s)
	_detail_name.size = Vector2(500.0 * _s, 26.0 * _s)
	_detail_bg.add_child(_detail_name)

	_detail_desc = UiKit.make_label("", UiKit.fs(15, _s), MtPalette.TEXT)
	_detail_desc.position = Vector2(16.0 * _s, 38.0 * _s)
	_detail_desc.size = Vector2(_detail_bg.size.x - 300.0 * _s, 24.0 * _s)
	_detail_bg.add_child(_detail_desc)

	_detail_cost = UiKit.make_label("", UiKit.fs(20, _s), MtPalette.GOLD)
	_detail_cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_detail_cost.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_detail_cost.position = Vector2(_detail_bg.size.x - 260.0 * _s, 10.0 * _s)
	_detail_cost.size = Vector2(244.0 * _s, 40.0 * _s)
	_detail_bg.add_child(_detail_cost)

	# ---- 底部：刷新按钮 + 操作提示
	var foot_y: float = _panel_h - FOOT_H * _s
	var ref_w: float = 180.0 * _s
	_refresh_btn = UiKit.make_button("刷新 (R)", Vector2(ref_w, 42.0 * _s), UiKit.fs(17, _s))
	_refresh_btn.position = Vector2(pad, foot_y)
	_refresh_btn.focus_mode = Control.FOCUS_NONE
	_refresh_btn.pressed.connect(_on_refresh_pressed)
	_panel.add_child(_refresh_btn)

	_hint = UiKit.make_label(
		"左键购买    方向键/WASD 选择    Enter 购买    R 刷新    Esc 离开",
		UiKit.fs(14, _s), MtPalette.DIM)
	_hint.position = Vector2(pad + ref_w + 20.0 * _s, foot_y + 11.0 * _s)
	_hint.size = Vector2(_panel_w - pad * 2.0 - ref_w - 20.0 * _s, 24.0 * _s)
	_panel.add_child(_hint)

	# ---- 面板内飘字
	# 为什么不能复用 FxLayer.notice()：① FxLayer 在 .tscn 里排在 Overlays **之前**，
	# 商店面板打开时会把飘字整个盖住；② main.gd 里那些 notice 的坐标是 960×720
	# 时代写死的 Vector2(480, 300)，在 2400×1350 下会飘到左上角人物面板里。
	# 商店自己的反馈就画在自己面板上：位置永远对，层级永远对。
	#
	# 位置选在标题与「金币」之间的空白带（右端金币标签从 _panel_w-pad-240 起，
	# 标题块宽 440），横向居中不会压到任何一边。
	_toast = UiKit.make_outlined_label("", UiKit.fs(20, _s), MtPalette.ACCENT)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast.size = Vector2(440.0 * _s, 36.0 * _s)
	_toast.position = Vector2((_panel_w - 440.0 * _s) * 0.5, pad * 0.55 + 6.0 * _s)
	_toast.modulate = Color(1, 1, 1, 0)
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_toast)


## 在商店面板标题行中央飘一条提示（购买成功 / 金币不足 / 已刷新）。
## 不上升，只做淡入 + 轻微弹一下再淡出 —— 上升会把字顶出标题行。
func toast(text: String, color: Color = MtPalette.ACCENT) -> void:
	if _toast == null:
		return
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast.text = text
	_toast.add_theme_color_override("font_color", color)
	_toast.modulate = Color(1, 1, 1, 0)
	_toast.scale = Vector2(1.10, 1.10)
	_toast.pivot_offset = _toast.size * 0.5
	_toast_tween = create_tween()
	_toast_tween.set_parallel(true)
	_toast_tween.tween_property(_toast, "modulate:a", 1.0, 0.10)
	_toast_tween.tween_property(_toast, "scale", Vector2(1.0, 1.0), 0.16) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_toast_tween.chain().tween_property(_toast, "modulate:a", 0.0, 0.30) \
		.set_delay(0.95)


func _build_cards() -> void:
	_cards.clear()
	_card_icon.clear()
	_card_name.clear()
	_card_cost.clear()

	var gap: float = CARD_GAP * _s
	var cw: float = (_grid.size.x - gap * float(COLS - 1)) / float(COLS)
	var ch: float = (_grid.size.y - gap * float(ROWS - 1)) / float(ROWS)
	var icon_size: float = minf(cw * 0.60, ch * 0.50)

	for i in range(COLS * ROWS):
		var col: int = i % COLS
		var row: int = i / COLS

		var card := Panel.new()
		card.size = Vector2(cw, ch)
		card.position = Vector2(float(col) * (cw + gap), float(row) * (ch + gap))
		card.add_theme_stylebox_override("panel",
			UiKit.panel_style(MtPalette.PANEL_2, MtPalette.BORDER, 1, int(10.0 * _s)))
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.mouse_entered.connect(_on_card_hover.bind(i))
		card.gui_input.connect(_on_card_input.bind(i))
		_grid.add_child(card)
		_cards.append(card)

		# 图标（正方形，卡片上部居中）
		var icon := TextureRect.new()
		icon.texture = null
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.size = Vector2(icon_size, icon_size)
		icon.position = Vector2((cw - icon_size) * 0.5, ch * 0.09)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(icon)
		_card_icon.append(icon)

		# 名称
		var nm := UiKit.make_label("", UiKit.fs(17, _s), MtPalette.TEXT)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.size = Vector2(cw - 8.0 * _s, 24.0 * _s)
		nm.position = Vector2(4.0 * _s, icon.position.y + icon_size + 5.0 * _s)
		card.add_child(nm)
		_card_name.append(nm)

		# 价格
		var cs := UiKit.make_label("", UiKit.fs(17, _s), MtPalette.GOLD)
		cs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cs.size = Vector2(cw - 8.0 * _s, 24.0 * _s)
		cs.position = Vector2(4.0 * _s, nm.position.y + nm.size.y + 1.0 * _s)
		card.add_child(cs)
		_card_cost.append(cs)


# ================================================================ 开关

func is_open() -> bool:
	return _open


## 用契约 §7 的 shop dict 打开面板。
func open_with(api: Object, shop_info: Dictionary) -> void:
	_api = api
	_open = true
	visible = true
	if _scrim != null:
		_scrim.visible = true
	_selected = 0
	_apply_shop(shop_info)
	_refresh_gold()
	_update_selection_visual()
	if _panel != null:
		modulate = Color(1, 1, 1, 0)
		var rest_y: float = _panel.position.y
		_panel.position.y = rest_y + 14.0 * _s
		var t := create_tween()
		t.set_parallel(true)
		t.tween_property(self, "modulate", Color.WHITE, 0.16)
		t.tween_property(_panel, "position:y", rest_y, 0.20) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func close() -> void:
	if not _open:
		return
	_open = false
	if _scrim != null:
		_scrim.visible = false
	visible = false
	closed.emit()


## 刷新上架内容（购买/刷新后由 main.gd 推一批新的进来）。
func apply_shop_info(shop_info: Dictionary) -> void:
	if not _open:
		return
	_apply_shop(shop_info)
	_refresh_gold()
	_update_selection_visual()


func _apply_shop(shop_info: Dictionary) -> void:
	var raw: Variant = shop_info.get("items", [])
	if raw is Array:
		_items = raw
	else:
		_items = []
	_refresh_cost = int(shop_info.get("refresh_cost", _refresh_cost))
	if _refresh_btn != null:
		_refresh_btn.text = "刷新 (R) · %d 金" % _refresh_cost
	_fill_cards()


## 刷新一次的价钱（供 main.gd 的提示文案用）。
func refresh_cost() -> int:
	return _refresh_cost


func _fill_cards() -> void:
	for i in range(_cards.size()):
		var card: Panel = _cards[i]
		var icon: TextureRect = _card_icon[i]
		var nm: Label = _card_name[i]
		var cs: Label = _card_cost[i]
		if i >= _items.size():
			# 空位：整张卡压暗、内容清空（刷新后商品数量可能少于 10）
			card.modulate = Color(1, 1, 1, 0.26)
			icon.texture = null
			nm.text = ""
			cs.text = ""
			card.tooltip_text = ""
			continue
		var it: Dictionary = _items[i]
		card.modulate = Color.WHITE
		var sprite := String(it.get("sprite", ""))
		var tx: Texture2D = SpriteLib.tex(sprite)
		if tx == null:
			tx = SpriteLib.tex("gold")
		icon.texture = tx
		nm.text = String(it.get("name", ""))
		cs.text = "%d 金" % int(it.get("cost", 0))
		card.tooltip_text = "%s\n%s" % [String(it.get("name", "")), String(it.get("desc", ""))]


func refresh_stats(stats: Dictionary) -> void:
	if _gold_label != null:
		_gold_label.text = "金币 %d" % int(stats.get("gold", 0))


func _refresh_gold() -> void:
	if _api == null:
		return
	refresh_stats(_api.get_stats())


# ================================================================ 选择 / 悬停

func _on_card_hover(i: int) -> void:
	if not _open:
		return
	_selected = i
	_update_selection_visual()


func _on_card_input(event: InputEvent, i: int) -> void:
	if not _open:
		return
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
		_selected = i
		_update_selection_visual()
		_buy_index(i)
		accept_event()


func _update_selection_visual() -> void:
	for i in range(_cards.size()):
		var card: Panel = _cards[i]
		var has_item: bool = i < _items.size()
		if i == _selected and has_item:
			card.add_theme_stylebox_override("panel",
				UiKit.panel_style(Color(0.10, 0.27, 0.32), MtPalette.ACCENT, 2, int(10.0 * _s)))
		else:
			card.add_theme_stylebox_override("panel",
				UiKit.panel_style(MtPalette.PANEL_2, MtPalette.BORDER, 1, int(10.0 * _s)))
	if _detail_name == null:
		return
	if _selected >= 0 and _selected < _items.size():
		var it: Dictionary = _items[_selected]
		_detail_name.text = String(it.get("name", ""))
		_detail_desc.text = String(it.get("desc", ""))
		_detail_cost.text = "%d 金" % int(it.get("cost", 0))
	else:
		_detail_name.text = "把鼠标放到商品上查看效果"
		_detail_desc.text = ""
		_detail_cost.text = ""


## 网格内移动选中（左右横移、上下换行）。
func move_selection(dx: int, dy: int) -> void:
	if not _open or _items.is_empty():
		return
	var col: int = _selected % COLS
	var row: int = _selected / COLS
	col = clampi(col + dx, 0, COLS - 1)
	row = clampi(row + dy, 0, ROWS - 1)
	var idx: int = row * COLS + col
	if idx >= _items.size():
		idx = _items.size() - 1
	_selected = idx
	_update_selection_visual()


func buy_selected() -> void:
	if not _open:
		return
	_buy_index(_selected)


func _buy_index(i: int) -> void:
	if _api == null or i < 0 or i >= _items.size():
		return
	item_bought.emit(i)


func _on_refresh_pressed() -> void:
	if not _open:
		return
	refresh_requested.emit()


# ================================================================ 输入

func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if event.is_action_pressed("mt_left") or event.is_action_pressed("ui_left"):
		move_selection(-1, 0)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("mt_right") or event.is_action_pressed("ui_right"):
		move_selection(1, 0)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("mt_up") or event.is_action_pressed("ui_up"):
		move_selection(0, -1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("mt_down") or event.is_action_pressed("ui_down"):
		move_selection(0, 1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("mt_confirm") or event.is_action_pressed("ui_accept"):
		buy_selected()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_R:
			_on_refresh_pressed()
			get_viewport().set_input_as_handled()

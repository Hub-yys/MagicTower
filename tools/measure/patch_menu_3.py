"""重写 _ready / _relayout：加 logo 标题行 + 内容居中。"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- ① _ready 加标题行
old = '''	_title = UiKit.make_label("深 海 魔 塔", UiKit.fs(34, 1.0), MtPalette.ACCENT)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.add_child(_title)

	_subtitle = UiKit.make_label("", UiKit.fs(13, 1.0), MtPalette.DIM)
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.add_child(_subtitle)

	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 10)
	_card.add_child(_body)

	_hint = UiKit.make_label("", UiKit.fs(12, 1.0), MtPalette.DIM)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.add_child(_hint)'''

new = '''	# ---------------- 标题行：logo + 名称（需求 2）----------------
	#
	# 用 HBox 把「logo 图」和「竖排文字块」并排，整体在卡片里水平居中。
	# 高度固定，`_relayout()` 里给位置和尺寸。
	_title_row = HBoxContainer.new()
	_title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_row.add_theme_constant_override("separation", int(16 * 1.0))
	_card.add_child(_title_row)

	# logo：assets/branding/logo_128.png（上一轮画的圆章）。
	# 缺失时降级成一个空的 Control，不让菜单崩掉（缺图容错与棋盘一致）。
	_logo = TextureRect.new()
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.custom_minimum_size = Vector2(64, 64)
	var logo_path := "res://assets/branding/logo_128.png"
	if ResourceLoader.exists(logo_path):
		_logo.texture = load(logo_path)
	_title_row.add_child(_logo)

	# 文字块：名称 + 副标题，竖排
	var text_col := VBoxContainer.new()
	text_col.alignment = BoxContainer.ALIGNMENT_CENTER
	text_col.add_theme_constant_override("separation", 2)
	text_col.name = "TextCol"
	_title_row.add_child(text_col)

	_title = UiKit.make_label("深 海 魔 塔", UiKit.fs(34, 1.0), MtPalette.ACCENT)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	text_col.add_child(_title)

	_subtitle = UiKit.make_label("", UiKit.fs(13, 1.0), MtPalette.DIM)
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	text_col.add_child(_subtitle)

	# ---------------- 正文：**垂直居中**（需求 1）----------------
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 10)
	_body.alignment = BoxContainer.ALIGNMENT_CENTER
	_card.add_child(_body)

	_hint = UiKit.make_label("", UiKit.fs(12, 1.0), MtPalette.DIM)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.add_child(_hint)'''
assert old in s, "READY_ANCHOR"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- ② 加字段
s = s.replace('''var _title: Label
var _subtitle: Label''',
'''var _title_row: HBoxContainer
var _logo: TextureRect
var _title: Label
var _subtitle: Label''', 1)

# ---------------------------------------------------------------- ③ _relayout 重写
old_lay_start = s.index("func _relayout() -> void:")
old_lay_end = s.index("# ================================================================ 对外接口")
new_lay = '''## 计算卡片与内部布局。
##
## ★ 居中是怎么保证的（需求 1）：
##   1. `_card` 在面板里居中：`_card.position = (size - _card.size) * 0.5`
##   2. `_body` 用 `alignment = ALIGNMENT_CENTER`，内容在竖直方向居中
##   3. `_body` 每个子项都 `custom_minimum_size.x == _menu_item_width()`，
##      且 VBox 在卡片里水平居中（见下面的 position/size 计算）
##   4. 标题行 `_title_row` 用 `ALIGNMENT_CENTER`，logo + 文字整体水平居中
func _relayout() -> void:
	if _card == null:
		return

	# 卡片宽度：夹在 [420, 860]，取视口宽的 46%
	var w: float = clampf(size.x * 0.46, 420.0 * _s, 860.0 * _s)
	var avail_h: float = minf(size.y * 0.88, 940.0 * _s)

	# 高度按内容收（标题行 + 正文 + 提示）
	var title_h: float = 96.0 * _s
	var body_h: float = 0.0
	if _body != null:
		body_h = _body.get_combined_minimum_size().y
	var want_h: float = title_h + 28.0 * _s + maxf(body_h, 60.0 * _s) + 48.0 * _s
	var h: float = clampf(want_h, 340.0 * _s, avail_h)

	_card.size = Vector2(w, h)
	# ★ 上下左右居中
	_card.position = (size - _card.size) * 0.5

	# ---- 标题行（logo + 名称）----
	if _title_row != null:
		_title_row.position = Vector2(0.0, 26.0 * _s)
		_title_row.size = Vector2(_card.size.x, 76.0 * _s)
		# TextCol 里的标题不再占满宽度（HBox 自动按内容排）
		_title.size = Vector2(0.0, 44.0 * _s)
		_subtitle.size = Vector2(0.0, 20.0 * _s)
		# logo 尺寸随字号走
		if _logo != null:
			_logo.custom_minimum_size = Vector2(64.0 * _s, 64.0 * _s)

	# ---- 正文 ----
	# 宽度 = 菜单项宽度 × 1.25（给下拉行留空间），并在卡片内水平居中
	var body_w: float = _menu_item_width() * 1.25
	body_w = minf(body_w, _card.size.x - 40.0 * _s)
	var body_top: float = 26.0 * _s + 76.0 * _s + 14.0 * _s
	var body_bottom_pad: float = 44.0 * _s
	_body.position = Vector2((_card.size.x - body_w) * 0.5, body_top)
	_body.size = Vector2(body_w, maxf(_card.size.y - body_top - body_bottom_pad, 60.0 * _s))

	_hint.position = Vector2(0.0, _card.size.y - 30.0 * _s)
	_hint.size = Vector2(_card.size.x, 20.0 * _s)


## 显示/隐藏标题行（logo + 名称）。
##
## ROOT 页显示（那是"主菜单"的样子）；进入子页（设置/存档/图鉴）时隐藏，
## 换成页面自己的标题 —— 否则"深海魔塔"一直挂着，玩家不知道自己在哪一页。
func _set_title_row_visible(v: bool) -> void:
	if _title_row != null:
		_title_row.visible = v
	# 标题行隐藏时，正文上移，把空间用起来
	call_deferred("_relayout")


'''
s = s[:old_lay_start] + new_lay + s[old_lay_end:]

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("step 3 ok: ready + relayout")

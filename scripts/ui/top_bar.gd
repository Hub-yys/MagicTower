extends Control
signal speed_cycle_requested

## TopBar —— 顶部区域：标题 + 楼层胶囊 + 操作提示。
##
## 铁律：只显示 C++ 给出的楼层数，不含规则判定。
##
## 布局：**全比例**，不写死任何像素。所有纵向位置都按本控件高度的比例算，
## 横向位置用锚点。这样换分辨率时标题/胶囊/提示会按比例一起缩放，
## 不会出现「2400 宽下挤在左边」或「1350 高下标题被切掉」。

const MtPalette = preload("res://scripts/core/mt_palette.gd")
const UiKit = preload("res://scripts/ui/ui_kit.gd")

## 横向外边距（占视口宽）。参考图实测标题左端 x=64 / 2225 = 2.88%。
const R_PAD_X := 0.0288
## 标题字号、副标题字号、楼层字号（占本控件高度）。
## 参考图标题「深海魔塔」字高约 30px、顶栏高 83px → 0.36；副标题约 12px → 0.145。
const FS_TITLE := 0.34
const FS_SUB := 0.135
const FS_FLOOR := 0.24
## 标题基线 / 副标题基线（占本控件高度）。顶栏高 83，标题顶 y=19 → 0.229；副标题顶 y=57 → 0.687。
const Y_TITLE := 0.20
const Y_SUB := 0.66
const Y_HINT := 0.32
## 楼层胶囊（占本控件高度 / 视口宽）。
const FLOOR_BOX_HR := 0.56        ## 胶囊高 = 顶栏高 × 该值
const FLOOR_BOX_WR := 0.070       ## 胶囊宽 = 视口宽 × 该值（参考图 168/2400 = 0.07）

var _lbl_title: Label
var _lbl_sub: Label
var _lbl_floor: Label
var _lbl_hint: Label
var _speed_btn: Button
var _floor_box: Control
var _sep: Control
var _logo: TextureRect

var _built_for := Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# ⚠️ 不写 custom_minimum_size = size（会把 .tscn 旧像素尺寸冻成下限）。
	_build()


## 由 main.gd 的 _setup_layout() 调用。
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
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_lbl_title = null
	_lbl_sub = null
	_lbl_floor = null
	_lbl_hint = null
	_speed_btn = null
	_floor_box = null
	_sep = null
	_logo = null
	_build()


func _build() -> void:
	var w := size.x
	var h := size.y
	if w < 8.0 or h < 8.0:
		return
	if _built_for == Vector2.ZERO:
		_built_for = size

	var pad := w * R_PAD_X
	var fs_title: int = maxi(12, int(round(h * FS_TITLE)))
	var fs_sub: int = maxi(8, int(round(h * FS_SUB)))
	var fs_floor: int = maxi(11, int(round(h * FS_FLOOR)))

	# ---- 顶栏半透深海暗玻璃条（锚定顶部空间）
	var bg_strip := ColorRect.new()
	bg_strip.color = Color(0.022, 0.068, 0.098, 0.78)
	bg_strip.position = Vector2.ZERO
	bg_strip.size = Vector2(w, h)
	bg_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg_strip)

	# ---- 标题（左）：徽标 + 标题 + 副标题
	var text_x := pad
	var logo_path := "res://assets/branding/logo_128.png"
	if ResourceLoader.exists(logo_path):
		var logo_sz := h * 0.58
		_logo = TextureRect.new()
		_logo.texture = load(logo_path)
		_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_logo.position = Vector2(pad, (h - logo_sz) * 0.5)
		_logo.size = Vector2(logo_sz, logo_sz)
		_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_logo)
		text_x = pad + logo_sz + h * 0.14

	_lbl_title = UiKit.make_label("深 海 魔 塔", fs_title, MtPalette.ACCENT)
	_lbl_title.add_theme_color_override("font_outline_color", Color(0.01, 0.04, 0.06, 0.85))
	_lbl_title.add_theme_constant_override("outline_size", 4)
	_lbl_title.position = Vector2(text_x, h * Y_TITLE)
	_lbl_title.size = Vector2(w * 0.28, h * (1.0 - Y_TITLE))
	add_child(_lbl_title)

	_lbl_sub = UiKit.make_label("DEEP  SEA  TOWER", fs_sub, Color(MtPalette.DIM.r, MtPalette.DIM.g, MtPalette.DIM.b, 0.85))
	_lbl_sub.position = Vector2(text_x + maxf(1.0, h * 0.012), h * Y_SUB)
	_lbl_sub.size = Vector2(w * 0.24, h * (1.0 - Y_SUB))
	add_child(_lbl_sub)

	# ---- 楼层胶囊（水平居中，深海玻璃徽章 + 两侧海光菱点）
	var box_h: float = h * FLOOR_BOX_HR
	var box_w: float = w * FLOOR_BOX_WR
	var box_r: int = int(round(box_h * 0.5))
	_floor_box = Panel.new()
	_floor_box.add_theme_stylebox_override("panel",
		UiKit.glass_style(Color(0.032, 0.098, 0.135, 0.94),
			Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.52), 1, box_r, 8))
	_floor_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_floor_box.anchor_left = 0.5
	_floor_box.anchor_right = 0.5
	_floor_box.offset_left = -box_w * 0.5
	_floor_box.offset_right = box_w * 0.5
	_floor_box.offset_top = (h - box_h) * 0.5
	_floor_box.offset_bottom = _floor_box.offset_top + box_h
	add_child(_floor_box)

	var dot_fs := maxi(7, int(round(h * 0.10)))
	for side_l in [true, false]:
		var dot := UiKit.make_label("◆", dot_fs, Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.65))
		dot.size = Vector2(box_h * 0.45, box_h)
		dot.position = Vector2(box_h * 0.22 if side_l else box_w - box_h * 0.67, 0.0)
		dot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		dot.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_floor_box.add_child(dot)

	_lbl_floor = UiKit.make_label("1-1", fs_floor, Color(0.94, 0.99, 1.0))
	_lbl_floor.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lbl_floor.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_floor.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_floor_box.add_child(_lbl_floor)

	# ---- 操作提示（右，嵌入柔和半透卡条，贴合三行文案宽度）
	var fs_hint: int = maxi(12, int(round(h * 0.152)))
	var hint_w := w * 0.228
	var hint_bg := Panel.new()
	hint_bg.add_theme_stylebox_override("panel",
		UiKit.well_style(Color(0.024, 0.072, 0.104, 0.56),
			Color(MtPalette.BORDER.r, MtPalette.BORDER.g, MtPalette.BORDER.b, 0.30), 8))
	hint_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_bg.anchor_left = 1.0
	hint_bg.anchor_right = 1.0
	hint_bg.offset_left = -(pad + hint_w)
	hint_bg.offset_right = -pad
	hint_bg.offset_top = h * 0.10
	hint_bg.offset_bottom = h * 0.90
	add_child(hint_bg)

	_lbl_hint = UiKit.make_label("", fs_hint, Color(MtPalette.TEXT.r, MtPalette.TEXT.g, MtPalette.TEXT.b, 0.84))
	_lbl_hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lbl_hint.offset_left = 10.0
	_lbl_hint.offset_right = -12.0
	_lbl_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lbl_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lbl_hint.add_theme_constant_override("line_spacing", maxi(1, int(round(h * 0.022))))
	hint_bg.add_child(_lbl_hint)
	set_hint("移动  WASD/方向键 · 交互  Enter · 左键  查看怪物/道具详情\n右键  空地寻路 / 怪物自动战斗 / 道具合成升阶\nT  战斗倍速 · R  旋转书页/道具 · B  整理书页")

	# 战斗倍速按钮：与楼层胶囊等高圆角风格统一，点击循环 1×→2×→3×；T 键等效。
	var btn_h: float = box_h * 0.84
	var btn_w: float = maxf(122.0, h * 1.68)
	_speed_btn = UiKit.make_button("战斗 ×1", Vector2(btn_w, btn_h), maxi(12, int(round(h * 0.165))))
	_speed_btn.focus_mode = Control.FOCUS_NONE
	_speed_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_speed_btn.anchor_left = 0.5
	_speed_btn.anchor_right = 0.5
	_speed_btn.offset_left = box_w * 0.5 + 16.0
	_speed_btn.offset_right = _speed_btn.offset_left + btn_w
	_speed_btn.offset_top = (h - btn_h) * 0.5
	_speed_btn.offset_bottom = _speed_btn.offset_top + btn_h
	_speed_btn.tooltip_text = "切换战斗倍速（T）"
	_speed_btn.pressed.connect(func() -> void: speed_cycle_requested.emit())
	_apply_speed_btn_style(false, btn_h)
	add_child(_speed_btn)

	# ---- 底部分隔线（渐变消隐通栏海光线）
	_sep = UiKit.make_soft_divider(w - pad * 2.0,
		Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.45), true)
	_sep.position = Vector2(pad, h - 2.0)
	add_child(_sep)


## 显示「章-关」标签（如 3-7）。
## ★ 第六十六轮：以前显示「第 N 层」，现在 58 关下那个数字没有意义 ——
##   玩家记不住第 37 层是哪一章。标签由 C++ 的 `get_level_label()` 算好传进来，
##   表现层不自己写章节区间表。
func set_level_label(label: String) -> void:
	if _lbl_floor != null:
		if _lbl_floor.text != label:
			_lbl_floor.text = label


func set_hint(text: String) -> void:
	if _lbl_hint != null:
		_lbl_hint.text = text


func _apply_speed_btn_style(boosted: bool, btn_h: float) -> void:
	if _speed_btn == null:
		return
	var r := int(round(btn_h * 0.5))
	var bg := Color(0.18, 0.14, 0.05, 0.92) if boosted else Color(0.052, 0.145, 0.188, 0.90)
	var bd := Color(MtPalette.GOLD.r, MtPalette.GOLD.g, MtPalette.GOLD.b, 0.78) if boosted \
		else Color(MtPalette.BORDER.r, MtPalette.BORDER.g, MtPalette.BORDER.b, 0.72)
	var bg_h := Color(0.24, 0.19, 0.07, 0.96) if boosted else Color(0.088, 0.235, 0.290, 0.96)
	var bd_h := MtPalette.GOLD if boosted else MtPalette.ACCENT
	_speed_btn.add_theme_stylebox_override("normal", UiKit.pill_style(bg, bd, r, 1))
	_speed_btn.add_theme_stylebox_override("hover", UiKit.pill_style(bg_h, bd_h, r, 1))
	_speed_btn.add_theme_stylebox_override("pressed", UiKit.pill_style(bg, bd_h, r, 1))


func set_combat_speed_text(text: String, boosted: bool) -> void:
	if _speed_btn == null:
		return
	_speed_btn.text = text
	_speed_btn.add_theme_color_override("font_color", MtPalette.GOLD if boosted else MtPalette.TEXT)
	_speed_btn.add_theme_color_override("font_hover_color", MtPalette.GOLD if boosted else MtPalette.ACCENT)
	_apply_speed_btn_style(boosted, maxf(24.0, _speed_btn.size.y))

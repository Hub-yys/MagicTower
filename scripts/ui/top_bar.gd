extends Control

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
var _floor_box: Control
var _sep: ColorRect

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
	_floor_box = null
	_sep = null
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

	# ---- 标题（左）
	_lbl_title = UiKit.make_label("深 海 魔 塔", fs_title, MtPalette.ACCENT)
	_lbl_title.position = Vector2(pad, h * Y_TITLE)
	_lbl_title.size = Vector2(w * 0.30, h * (1.0 - Y_TITLE))
	add_child(_lbl_title)

	_lbl_sub = UiKit.make_label("DEEP  SEA  TOWER", fs_sub, MtPalette.DIM)
	_lbl_sub.position = Vector2(pad + maxf(1.0, h * 0.012), h * Y_SUB)
	_lbl_sub.size = Vector2(w * 0.26, h * (1.0 - Y_SUB))
	add_child(_lbl_sub)

	# ---- 楼层胶囊（水平居中）
	var box_h: float = h * FLOOR_BOX_HR
	var box_w: float = w * FLOOR_BOX_WR
	_floor_box = UiKit.make_panel(Vector2(box_w, box_h),
		MtPalette.PANEL, MtPalette.BORDER, int(round(box_h * 0.5)))
	_floor_box.anchor_left = 0.5
	_floor_box.anchor_right = 0.5
	_floor_box.offset_left = -box_w * 0.5
	_floor_box.offset_right = box_w * 0.5
	_floor_box.offset_top = (h - box_h) * 0.5
	_floor_box.offset_bottom = _floor_box.offset_top + box_h
	add_child(_floor_box)

	_lbl_floor = UiKit.make_label("1-1", fs_floor, MtPalette.TEXT)
	_lbl_floor.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lbl_floor.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_floor.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_floor_box.add_child(_lbl_floor)

	# ---- 操作提示（右）
	_lbl_hint = UiKit.make_label("方向键/WASD 移动    回车 交互    Esc 关闭", fs_sub, MtPalette.DIM)
	_lbl_hint.anchor_left = 1.0
	_lbl_hint.anchor_right = 1.0
	_lbl_hint.offset_left = -(pad + w * 0.22)
	_lbl_hint.offset_right = -pad
	_lbl_hint.offset_top = h * Y_HINT
	_lbl_hint.offset_bottom = h * (Y_HINT + 0.34)
	_lbl_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_lbl_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_lbl_hint)

	# ---- 底部分隔线（通栏）
	_sep = ColorRect.new()
	_sep.color = Color(MtPalette.BORDER.r, MtPalette.BORDER.g, MtPalette.BORDER.b, 0.55)
	_sep.anchor_left = 0.0
	_sep.anchor_right = 1.0
	_sep.anchor_top = 1.0
	_sep.anchor_bottom = 1.0
	_sep.offset_left = pad
	_sep.offset_right = -pad
	_sep.offset_top = -maxf(1.0, h * 0.012)
	_sep.offset_bottom = 0.0
	_sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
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

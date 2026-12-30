extends Button

## 菜单按钮 —— **鼠标悬浮时字体高亮 + 放大一点**（用户需求 4）。
##
## 为什么单独做一个控件而不是给每个 Button 挂 `mouse_entered` 回调：
##   · 菜单项数量会变（标题模式 5 项 / 暂停模式 6 项），逐个连信号容易漏；
##   · 缩放要在 `pivot_offset` 正确的条件下做，否则会往右下角"长"而不是居中放大。
##   封装成控件后，`_ready()` 里一次性把这两件事做好，调用方只管 new 出来。
##
## 动画用 Tween（不是每帧 lerp）：菜单是低频交互，Tween 更省，且天然可打断。

const MtPalette = preload("res://scripts/core/mt_palette.gd")

## 悬浮时的缩放倍数。1.08 是"看得出变大但不跳动"的量：
## 再大（1.15+）会让相邻菜单项的间距显得忽大忽小。
const HOVER_SCALE := 1.08
const ANIM_TIME := 0.12

## 基准字号（未缩放）。悬浮时靠 `scale` 放大，**不改 font_size** ——
## 改 font_size 会触发重新排版，长文本会换行，短文本会重算行高，
## 菜单整体会跟着抖。`scale` 只影响绘制，不动布局。
var _base_font_size: int = 20
var _normal_color: Color = MtPalette.TEXT
var _hover_color: Color = MtPalette.ACCENT

var _tween: Tween
var _kb_focus := false


func setup(text: String, font_size: int, size_px: Vector2) -> void:
	"""配置文本与尺寸。必须 `_ready()` 之前或之后立刻调用一次。"""
	text = text
	_base_font_size = font_size
	custom_minimum_size = size_px
	add_theme_font_size_override("font_size", font_size)


func _ready() -> void:
	# 放大要以**自身中心**为轴，否则会向右下角生长
	mouse_entered.connect(_on_enter)
	mouse_exited.connect(_on_exit)
	focus_mode = Control.FOCUS_NONE
	_update_pivot()
	resized.connect(_update_pivot)
	# 初始样式
	_apply_visual(1.0, _normal_color)


func _update_pivot() -> void:
	pivot_offset = size * 0.5


func _on_enter() -> void:
	if disabled:
		return
	_kb_focus = false
	_animate_to(HOVER_SCALE, _hover_color)


func _on_exit() -> void:
	if _kb_focus:
		return
	_animate_to(1.0, _normal_color)


## 菜单键盘导航：↑↓ 选中的按钮和鼠标悬浮一样放大、变强调色；
## 不使用 Control 的 focus 框（用户已明确去掉菜单外框）。
func set_keyboard_focus(on: bool) -> void:
	if disabled:
		_kb_focus = false
		_animate_to(1.0, _normal_color)
		return
	_kb_focus = on
	_animate_to(HOVER_SCALE if on else 1.0, _hover_color if on else _normal_color)


func _animate_to(target_scale: float, target_color: Color) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween().set_parallel(true)
	_tween.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	_tween.tween_property(self, "scale", Vector2.ONE * target_scale, ANIM_TIME)
	_tween.tween_method(_set_color, _current_color, target_color, ANIM_TIME)


## 当前字体颜色（Tween 的起点）。`add_theme_color_override` 读不回来，
## 所以自己存一份。
var _current_color: Color = MtPalette.TEXT


func _set_color(c: Color) -> void:
	_current_color = c
	add_theme_color_override("font_color", c)
	add_theme_color_override("font_hover_color", c)
	add_theme_color_override("font_pressed_color", c)
	add_theme_color_override("font_focus_color", c)


func _apply_visual(sc: float, col: Color) -> void:
	scale = Vector2.ONE * sc
	_set_color(col)


## 失焦 / 被禁用时复位，避免"鼠标移开后仍高亮"（例如点了按钮弹出新页面）。
func reset_hover() -> void:
	_animate_to(1.0, _normal_color)

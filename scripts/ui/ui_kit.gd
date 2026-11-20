extends RefCounted

## UiKit —— 表现层通用 UI 构件（纯样式，无游戏规则）。
##
## 统一面板/标签/进度条外观，避免各面板重复样板代码。
##
## 用法：`const UiKit = preload("res://scripts/ui/ui_kit.gd")`

const MtPalette = preload("res://scripts/core/mt_palette.gd")


## 圆角实心面板 StyleBox。
static func panel_style(bg: Color = MtPalette.PANEL,
		border: Color = MtPalette.BORDER,
		border_w: int = 1, radius: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	return sb


## 生成一个带样式的 Panel 容器。
static func make_panel(size: Vector2, bg: Color = MtPalette.PANEL,
		border: Color = MtPalette.BORDER, radius: int = 8) -> Panel:
	var p := Panel.new()
	p.position = Vector2.ZERO
	p.size = size
	p.add_theme_stylebox_override("panel", panel_style(bg, border, 1, radius))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


## 生成 Label（默认忽略鼠标，避免挡住下层点击）。
static func make_label(text: String, font_size: int = 16,
		color: Color = MtPalette.TEXT, ignore_mouse: bool = true) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	if ignore_mouse:
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## 带描边的 Label —— 用于棋盘上的飘字，保证在任何底色上都可读。
static func make_outlined_label(text: String, font_size: int = 18,
		color: Color = MtPalette.TEXT) -> Label:
	var l := make_label(text, font_size, color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.92))
	l.add_theme_constant_override("outline_size", 5)
	return l


## 细进度条（HP / EXP）。
##
## 注意：ProgressBar 的最小高度由主题字号撑开（约 20px），
## 只设 `size` 会被 clamp 回最小尺寸 —— 想要 8~10px 的细条，
## 必须同时把字体缩到 1（否则细条会变粗、压住下面的文字）。
static func make_bar(size: Vector2, fill: Color,
		bg: Color = Color(0, 0, 0, 0.45)) -> ProgressBar:
	var b := ProgressBar.new()
	b.min_value = 0.0
	b.max_value = 100.0
	b.value = 100.0
	b.show_percentage = false
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_theme_font_size_override("font_size", 1)
	b.custom_minimum_size = size
	b.size = size
	b.clip_contents = true

	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = bg
	bg_sb.set_corner_radius_all(int(size.y * 0.5))
	b.add_theme_stylebox_override("background", bg_sb)

	var fill_sb := StyleBoxFlat.new()
	fill_sb.bg_color = fill
	fill_sb.set_corner_radius_all(int(size.y * 0.5))
	b.add_theme_stylebox_override("fill", fill_sb)
	return b


## 通用按钮（商店条目 / 结束界面按钮）。
static func make_button(text: String, size: Vector2, font_size: int = 16) -> Button:
	var b := Button.new()
	b.text = text
	b.size = size
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", MtPalette.TEXT)
	b.add_theme_color_override("font_hover_color", MtPalette.ACCENT)
	b.add_theme_color_override("font_focus_color", MtPalette.ACCENT)
	b.add_theme_color_override("font_pressed_color", MtPalette.ACCENT)

	var normal := panel_style(MtPalette.PANEL_2, MtPalette.BORDER, 1, 6)
	var hover := panel_style(Color(0.09, 0.24, 0.29), MtPalette.ACCENT, 1, 6)
	var pressed := panel_style(Color(0.06, 0.18, 0.23), MtPalette.ACCENT, 1, 6)
	var disabled := panel_style(Color(0.06, 0.11, 0.14), Color(0.15, 0.29, 0.33), 1, 6)

	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", disabled)
	b.add_theme_stylebox_override("focus", hover)
	return b


## 全屏半透明遮罩（面板背景）。
static func make_scrim(size: Vector2, alpha: float = 0.72) -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(0.02, 0.06, 0.09, alpha)
	r.position = Vector2.ZERO
	r.size = size
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	return r


## 分隔线。
static func make_separator(width: float, color: Color = MtPalette.BORDER) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(width, 1)
	r.size = Vector2(width, 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## 千分位数字（纯展示格式化，不涉及规则）。
static func fmt(n: int) -> String:
	return str(n)


## 按视口宽度求一个 UI 缩放系数。
##
## 面板最早是按 960×720 设计的，后来窗口放大到 2400×1350（16:9）。
## 如果面板尺寸和字号不变，就会显得又小又挤在中间。
## 以 1600 宽为设计基准，等比放大，最多放大到 1.8 倍。
static func ui_scale(vp: Vector2) -> float:
	return clampf(vp.x / 1600.0, 1.0, 1.8)


## 按缩放系数取整字号（1.0 时与原始字号完全一致）。
static func fs(base: int, s: float) -> int:
	return maxi(base, int(round(float(base) * s)))

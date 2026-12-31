extends RefCounted

## UiKit —— 表现层通用 UI 构件（纯样式，无游戏规则）。
##
## 统一面板/标签/进度条外观，避免各面板重复样板代码。
##
## 用法：`const UiKit = preload("res://scripts/ui/ui_kit.gd")`

const MtPalette = preload("res://scripts/core/mt_palette.gd")


## 精致深海玻璃面板 StyleBox（带柔和投影与抗锯齿圆角）。
static func glass_style(bg: Color = MtPalette.PANEL_GLASS,
		border: Color = MtPalette.BORDER_SOFT,
		border_w: int = 1, radius: int = 12, shadow_sz: int = 14) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 1.0
	if shadow_sz > 0:
		sb.shadow_color = MtPalette.SHADOW
		sb.shadow_size = shadow_sz
		sb.shadow_offset = Vector2(0.0, maxf(2.0, float(shadow_sz) * 0.28))
	return sb


## 凹槽 / 信息条容器 StyleBox。
static func well_style(bg: Color = MtPalette.PANEL_WELL,
		border: Color = Color(MtPalette.BORDER.r, MtPalette.BORDER.g, MtPalette.BORDER.b, 0.42),
		radius: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	return sb


## 胶囊徽章 StyleBox（等级、胜负结论、金币、楼层等）。
static func pill_style(bg: Color, border: Color, radius: int = 14,
		border_w: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	return sb


## 面板顶部海光高光线 + 内框细饰（不挡鼠标，铺在面板顶层）。
class PanelChrome extends Control:
	var accent: Color = MtPalette.ACCENT
	var radius: float = 12.0
	var header_h: float = 0.0
	var show_corners: bool = true

	func _draw() -> void:
		if size.x < 12.0 or size.y < 12.0:
			return
		var r := Rect2(Vector2.ZERO, size)
		# 顶部柔光高光带（模拟海面透下来的边缘折射）
		if header_h > 0.0:
			draw_rect(Rect2(2.0, 2.0, size.x - 4.0, header_h),
				Color(accent.r, accent.g, accent.b, 0.055), true)
		var inset := clampf(radius * 0.9, 8.0, size.x * 0.25)
		draw_line(Vector2(inset, 1.5), Vector2(size.x - inset, 1.5),
			Color(accent.r, accent.g, accent.b, 0.34), 1.5, true)
		# 四角精致微亮短折角
		if show_corners:
			var arm := clampf(minf(size.x, size.y) * 0.045, 7.0, 14.0)
			var c := Color(accent.r, accent.g, accent.b, 0.48)
			var m := 5.0
			draw_line(Vector2(m, m + arm), Vector2(m, m), c, 1.5, true)
			draw_line(Vector2(m, m), Vector2(m + arm, m), c, 1.5, true)
			draw_line(Vector2(r.end.x - m - arm, m), Vector2(r.end.x - m, m), c, 1.5, true)
			draw_line(Vector2(r.end.x - m, m), Vector2(r.end.x - m, m + arm), c, 1.5, true)
			draw_line(Vector2(m, r.end.y - m - arm), Vector2(m, r.end.y - m), c, 1.5, true)
			draw_line(Vector2(m, r.end.y - m), Vector2(m + arm, r.end.y - m), c, 1.5, true)
			draw_line(Vector2(r.end.x - m - arm, r.end.y - m), Vector2(r.end.x - m, r.end.y - m), c, 1.5, true)
			draw_line(Vector2(r.end.x - m, r.end.y - m), Vector2(r.end.x - m, r.end.y - m - arm), c, 1.5, true)


## 渐变消隐分隔线（中间/左侧略亮，两端渐隐）。
class SoftDivider extends Control:
	var color: Color = MtPalette.BORDER
	var centered: bool = false

	func _draw() -> void:
		if size.x < 4.0:
			return
		var y := size.y * 0.5
		var segs := 16
		var dx := size.x / float(segs)
		for i in range(segs):
			var t := (float(i) + 0.5) / float(segs)
			var a := sin(t * PI) if centered else (1.0 - pow(t, 1.8))
			var col := Color(color.r, color.g, color.b, color.a * clampf(a, 0.08, 1.0))
			draw_line(Vector2(float(i) * dx, y), Vector2(float(i + 1) * dx, y), col, 1.2)


## 生成带深海高光装饰的玻璃面板容器。
static func make_glass_panel(size: Vector2, bg: Color = MtPalette.PANEL_GLASS,
		border: Color = MtPalette.BORDER_SOFT, radius: int = 12,
		header_h: float = 0.0, accent: Color = MtPalette.ACCENT,
		shadow_sz: int = 12, show_corners: bool = true) -> Panel:
	var p := Panel.new()
	p.position = Vector2.ZERO
	p.size = size
	p.add_theme_stylebox_override("panel", glass_style(bg, border, 1, radius, shadow_sz))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var chrome := PanelChrome.new()
	chrome.accent = accent
	chrome.radius = float(radius)
	chrome.header_h = header_h
	chrome.show_corners = show_corners
	chrome.position = Vector2.ZERO
	chrome.size = size
	chrome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(chrome)
	return p


## 渐变分隔线控件。
static func make_soft_divider(width: float, color: Color = MtPalette.BORDER,
		centered: bool = false) -> Control:
	var d := SoftDivider.new()
	d.color = color
	d.centered = centered
	d.custom_minimum_size = Vector2(width, 2.0)
	d.size = Vector2(width, 2.0)
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return d


## 圆角实心面板 StyleBox。
static func panel_style(bg: Color = MtPalette.PANEL,
		border: Color = MtPalette.BORDER,
		border_w: int = 1, radius: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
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


## 细进度条（HP / EXP），带凹槽细边与顶部微光泽。
##
## 注意：ProgressBar 的最小高度由主题字号撑开（约 20px），
## 只设 `size` 会被 clamp 回最小尺寸 —— 想要 8~10px 的细条，
## 必须同时把字体缩到 1（否则细条会变粗、压住下面的文字）。
static func make_bar(size: Vector2, fill: Color,
		bg: Color = Color(0.015, 0.048, 0.068, 0.85)) -> ProgressBar:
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

	var rad := maxi(2, int(round(size.y * 0.5)))
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = bg
	bg_sb.border_color = Color(MtPalette.BORDER.r, MtPalette.BORDER.g, MtPalette.BORDER.b, 0.45)
	bg_sb.set_border_width_all(1)
	bg_sb.set_corner_radius_all(rad)
	bg_sb.anti_aliasing = true
	b.add_theme_stylebox_override("background", bg_sb)

	var fill_sb := StyleBoxFlat.new()
	fill_sb.bg_color = fill
	fill_sb.border_color = Color(1.0, 1.0, 1.0, 0.22)
	fill_sb.border_width_top = 1
	fill_sb.set_corner_radius_all(rad)
	fill_sb.anti_aliasing = true
	b.add_theme_stylebox_override("fill", fill_sb)
	return b


## 通用按钮（商店条目 / 结束界面按钮 / 顶栏操作钮）。
static func make_button(text: String, size: Vector2, font_size: int = 16) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = size
	b.size = size
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", MtPalette.TEXT)
	b.add_theme_color_override("font_hover_color", Color(0.95, 1.0, 0.99))
	b.add_theme_color_override("font_focus_color", MtPalette.ACCENT)
	b.add_theme_color_override("font_pressed_color", MtPalette.ACCENT)
	b.add_theme_color_override("font_disabled_color", Color(MtPalette.DIM.r, MtPalette.DIM.g, MtPalette.DIM.b, 0.55))

	var r := clampi(int(round(size.y * 0.22)), 6, 12)
	var normal := glass_style(Color(0.075, 0.205, 0.258, 0.94),
		Color(MtPalette.BORDER.r, MtPalette.BORDER.g, MtPalette.BORDER.b, 0.85), 1, r, 6)
	normal.border_width_top = 2
	var hover := glass_style(Color(0.115, 0.305, 0.365, 0.98), MtPalette.ACCENT, 1, r, 8)
	hover.border_width_top = 2
	var pressed := glass_style(Color(0.055, 0.165, 0.212, 0.98), MtPalette.ACCENT, 1, r, 2)
	var disabled := panel_style(Color(0.050, 0.105, 0.135, 0.78),
		Color(0.15, 0.29, 0.33, 0.55), 1, r)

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

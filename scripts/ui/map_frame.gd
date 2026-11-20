extends Control

## MapFrame —— 中栏「地图界面」的底框（参考图里占 74% 的那块区域）。
##
## 只画一层深色圆角底 + 边框 + 四角装饰，让棋盘像是嵌在一块面板里，
## 而不是直接浮在背景上。**不参与任何游戏逻辑**，鼠标事件全部放过。
##
## 尺寸由 main.gd 的 _setup_layout() 每帧算好后赋值。

const MtPalette = preload("res://scripts/core/mt_palette.gd")

const HEAD_H := 0.0     ## 此处不放标题，地图直接铺满（标题在顶栏）


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)

	# 底板：比窗口底色略亮一档，形成「嵌进去」的层次
	draw_rect(r, Color(0.043, 0.114, 0.153, 0.72))

	# 边框
	var b := MtPalette.BORDER
	draw_rect(r, Color(b.r, b.g, b.b, 0.55), false, 2.0)

	# 四角小装饰：L 形短线，深海仪表盘的感觉
	var arm := 22.0
	var col := Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.75)
	var w := 3.0
	# 左上
	draw_line(Vector2(r.position.x + 6, r.position.y + 6 + arm),
		Vector2(r.position.x + 6, r.position.y + 6), col, w)
	draw_line(Vector2(r.position.x + 6, r.position.y + 6),
		Vector2(r.position.x + 6 + arm, r.position.y + 6), col, w)
	# 右上
	draw_line(Vector2(r.end.x - 6 - arm, r.position.y + 6),
		Vector2(r.end.x - 6, r.position.y + 6), col, w)
	draw_line(Vector2(r.end.x - 6, r.position.y + 6),
		Vector2(r.end.x - 6, r.position.y + 6 + arm), col, w)
	# 左下
	draw_line(Vector2(r.position.x + 6, r.end.y - 6 - arm),
		Vector2(r.position.x + 6, r.end.y - 6), col, w)
	draw_line(Vector2(r.position.x + 6, r.end.y - 6),
		Vector2(r.position.x + 6 + arm, r.end.y - 6), col, w)
	# 右下
	draw_line(Vector2(r.end.x - 6 - arm, r.end.y - 6),
		Vector2(r.end.x - 6, r.end.y - 6), col, w)
	draw_line(Vector2(r.end.x - 6, r.end.y - 6),
		Vector2(r.end.x - 6, r.end.y - 6 - arm), col, w)

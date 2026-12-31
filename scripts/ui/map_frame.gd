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
	if r.size.x < 16.0 or r.size.y < 16.0:
		return

	# 外柔影（将地图框从深海背景中微微托起）
	for i in range(3):
		var expand := float(i + 1) * 2.5
		draw_rect(r.grow(expand), Color(0.005, 0.02, 0.035, 0.22 - float(i) * 0.06), true)

	# 底板：深海磨砂暗底，让明亮的棋盘格与角色立绘更突出
	draw_rect(r, Color(0.032, 0.092, 0.128, 0.84), true)

	# 顶部微弱海光反光条
	draw_line(Vector2(r.position.x + 28.0, r.position.y + 1.5),
		Vector2(r.end.x - 28.0, r.position.y + 1.5),
		Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.34), 1.5, true)

	# 双层细边框（外框柔和海蓝 + 内框精致暗线）
	var b := MtPalette.BORDER
	draw_rect(r, Color(b.r, b.g, b.b, 0.68), false, 1.5)
	draw_rect(r.grow(-5.0), Color(b.r, b.g, b.b, 0.24), false, 1.0)

	# 四角深海仪轨装饰：双层折角 + 微亮菱形点
	var arm := 20.0
	var col := Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.72)
	var col_soft := Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.28)
	var m := 4.0
	for sgn in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var cx := r.position.x + m if sgn.x > 0.0 else r.end.x - m
		var cy := r.position.y + m if sgn.y > 0.0 else r.end.y - m
		var corner := Vector2(cx, cy)
		draw_line(corner, corner + Vector2(sgn.x * arm, 0.0), col, 2.0, true)
		draw_line(corner, corner + Vector2(0.0, sgn.y * arm), col, 2.0, true)
		var inner_c := corner + Vector2(sgn.x * 4.0, sgn.y * 4.0)
		draw_line(inner_c, inner_c + Vector2(sgn.x * (arm * 0.45), 0.0), col_soft, 1.2, true)
		draw_line(inner_c, inner_c + Vector2(0.0, sgn.y * (arm * 0.45)), col_soft, 1.2, true)
		# 角点菱形
		var d := 2.6
		var dp := corner + Vector2(sgn.x * 1.0, sgn.y * 1.0)
		draw_colored_polygon(PackedVector2Array([
			dp + Vector2(0.0, -d), dp + Vector2(d, 0.0),
			dp + Vector2(0.0, d), dp + Vector2(-d, 0.0),
		]), Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.88))

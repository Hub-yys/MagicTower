extends Node2D

## WaterOverlay —— 棋盘上方的水下光效层（独立节点，性能隔离）。
##
## 为什么单独成节点：
##   最初把它画在 BoardView._draw() 里，导致 Board 每帧要重绘
##   121 格贴图 + 光效叠加，直接卡死。
##   抽出来后，Board 只在状态变化时重绘，这一层只画几十条线/圆，开销极小。
##
## 画什么（"在水里"的视觉信号）：
##   1. 整体水色蒙版（淡青）
##   2. 缓慢漂移的水波折射横纹
##   3. 焦散光斑（caustics，水面光线折射的光网）
##   4. 顶部亮、底部暗的竖向渐变

const MtPalette = preload("res://scripts/core/mt_palette.gd")

var board_size := Vector2(1056, 1056)
var _t := 0.0
var _chapter := 1
## 六章环境色：[水色蒙版, 水波线, 焦散光斑, 顶光]
const THEME_AMBIENT := {
	1: [Color(0.10, 0.42, 0.52, 0.08), Color(0.66, 0.95, 1.0), Color(0.74, 0.96, 1.0), Color(0.55, 0.88, 1.0)],
	2: [Color(0.58, 0.16, 0.40, 0.075), Color(1.0, 0.66, 0.78), Color(1.0, 0.78, 0.56), Color(1.0, 0.62, 0.80)],
	3: [Color(0.08, 0.32, 0.25, 0.085), Color(0.62, 0.94, 0.76), Color(0.76, 1.0, 0.74), Color(0.46, 0.82, 0.68)],
	4: [Color(0.32, 0.08, 0.16, 0.06), Color(1.0, 0.48, 0.32), Color(1.0, 0.68, 0.40), Color(0.92, 0.30, 0.28)],
	5: [Color(0.12, 0.32, 0.56, 0.065), Color(0.72, 0.92, 1.0), Color(0.70, 0.94, 1.0), Color(0.60, 0.84, 1.0)],
	6: [Color(0.15, 0.12, 0.28, 0.07), Color(1.0, 0.86, 0.58), Color(1.0, 0.93, 0.72), Color(0.76, 0.88, 1.0)],
}


## 由 main.gd 的布局决定棋盘显示尺寸（三栏布局下不再是固定 1056）。
func set_board_size(sz: Vector2) -> void:
	if sz.x > 0.0 and sz.y > 0.0:
		board_size = sz
		queue_redraw()


func set_chapter(chapter: int) -> void:
	var c := clampi(chapter, 1, 6)
	if c != _chapter:
		_chapter = c
		queue_redraw()


func _ready() -> void:
	z_index = 5          # 盖在棋盘物件之上、UI 之下
	set_process(true)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var sz := board_size
	var amb: Array = THEME_AMBIENT.get(_chapter, THEME_AMBIENT[1])
	var mask_c: Color = amb[0]
	var wave_c: Color = amb[1]
	var glow_c: Color = amb[2]
	var top_c: Color = amb[3]

	# 1) 整体水色蒙版
	draw_rect(Rect2(Vector2.ZERO, sz), mask_c)

	# 2) 水波折射横纹（7 条 × 6 段 = 42 条线，开销可忽略）
	var bands := 7
	for i in range(bands):
		var f := float(i) / float(bands)
		var base_y := sz.y * f
		var phase := _t * 0.42 + float(i) * 1.9
		var dy := sin(phase) * 8.0
		var a := 0.030 + 0.022 * (0.5 + 0.5 * sin(phase * 0.9))
		var seg := sz.x / 6.0
		for s in range(6):
			var x := seg * float(s)
			var wob := sin(x * 0.009 + phase) * 3.2
			var y0 := base_y + dy + wob
			draw_line(Vector2(x, y0), Vector2(x + seg * 0.86, y0 + wob * 0.45),
				Color(wave_c.r, wave_c.g, wave_c.b, a), 2.6)

	# 3) 焦散光斑：稀疏、只画亮的那些（约 20 个圆）
	var cw := 268.0
	var ch := 216.0
	var ix := 0
	var cx := 0.0
	while cx < sz.x:
		var iy := 0
		var cy := 0.0
		while cy < sz.y:
			var ph := float(ix * 7 + iy * 13) * 0.41
			var flick := 0.5 + 0.5 * sin(_t * 1.05 + ph)
			if flick > 0.62:
				var a2 := (flick - 0.62) * 0.18
				draw_circle(Vector2(cx + cw * 0.5, cy + ch * 0.5), 19.0,
					Color(glow_c.r, glow_c.g, glow_c.b, a2))
			cy += ch
			iy += 1
		cx += cw
		ix += 1

	# 4) 竖向渐变（6 段）：上亮下暗，模拟光线从海面下来
	var steps := 6
	for i in range(steps):
		var f2 := float(i) / float(steps)
		var a3 := (1.0 - f2) * 0.06
		draw_rect(Rect2(0.0, sz.y * f2, sz.x, sz.y / float(steps) + 1.0),
			Color(top_c.r, top_c.g, top_c.b, a3))

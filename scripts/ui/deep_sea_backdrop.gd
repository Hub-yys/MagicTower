extends Node2D

## DeepSeaBackdrop —— 深海氛围背景层。
##
## 纯视觉，不参与任何游戏逻辑。画：
##   · 垂直明暗渐变（上亮下暗，模拟阳光从海面透下来）
##   · 几道缓慢摆动的光柱
##   · 稀疏上浮的气泡
##   · 远处的暗色礁影
##
## 放在 main.tscn 里 Background 之上、Board 之下。

const MtPalette = preload("res://scripts/core/mt_palette.gd")

const SHAFT_COUNT := 4
const BUBBLE_COUNT := 18
const MOTE_COUNT := 46

var _t: float = 0.0
var _shafts: Array = []
var _bubbles: Array = []
var _motes: Array = []


func _ready() -> void:
	_build_scene()
	set_process(true)


func _build_scene() -> void:
	var vp := get_viewport_rect().size

	# 光柱：从顶部斜下来的宽梯形，位置固定、角度微摆
	_shafts.clear()
	for i in range(SHAFT_COUNT):
		_shafts.append({
			"x": vp.x * (0.12 + 0.24 * float(i)) + randf_range(-30.0, 30.0),
			"w": randf_range(46.0, 96.0),
			"lean": randf_range(-0.16, 0.16),
			"phase": randf_range(0.0, TAU),
			"speed": randf_range(0.18, 0.38),
			"alpha": randf_range(0.035, 0.075),
		})

	# 气泡：从小到上浮，循环
	_bubbles.clear()
	for i in range(BUBBLE_COUNT):
		_bubbles.append(_new_bubble(vp, true))

	# 悬浮微粒（海雪）：缓慢下沉的细小颗粒，水体感的关键
	_motes.clear()
	for i in range(MOTE_COUNT):
		_motes.append({
			"x": randf_range(0.0, vp.x),
			"y": randf_range(0.0, vp.y),
			"r": randf_range(0.7, 2.0),
			"fall": randf_range(4.0, 13.0),
			"wob": randf_range(0.3, 1.0),
			"phase": randf_range(0.0, TAU),
			"alpha": randf_range(0.06, 0.18),
		})


func _new_bubble(vp: Vector2, random_y: bool) -> Dictionary:
	return {
		"x": randf_range(10.0, vp.x - 10.0),
		"y": randf_range(0.0, vp.y) if random_y else vp.y + randf_range(4.0, 40.0),
		"r": randf_range(1.6, 4.2),
		"speed": randf_range(12.0, 34.0),
		"wob": randf_range(0.6, 1.8),
		"phase": randf_range(0.0, TAU),
		"alpha": randf_range(0.12, 0.30),
	}


func _process(delta: float) -> void:
	_t += delta
	var vp := get_viewport_rect().size
	for b in _bubbles:
		b["y"] = float(b["y"]) - float(b["speed"]) * delta
		if float(b["y"]) < -10.0:
			var nb := _new_bubble(vp, false)
			b["x"] = nb["x"]
			b["y"] = nb["y"]
			b["r"] = nb["r"]
			b["speed"] = nb["speed"]
			b["wob"] = nb["wob"]
			b["alpha"] = nb["alpha"]
	queue_redraw()


func _draw() -> void:
	var vp := get_viewport_rect().size

	# ---- 1) 垂直渐变：上用较亮的深青，下用近黑
	var bands := 40
	for i in range(bands):
		var f := float(i) / float(bands)
		var f2 := float(i + 1) / float(bands)
		var top := MtPalette.WATER.lerp(MtPalette.DEEP, f)
		top.a = 1.0
		draw_rect(Rect2(0, vp.y * f, vp.x, vp.y * (f2 - f) + 1.0), top)

	# ---- 2) 远处礁影：底部几团暗色，营造景深
	# 顶点按视口宽度等比例铺开（原来写死 0/120/…/880，改成 1280 宽以后
	# 礁影只覆盖左边一角），高度起伏按 vp.y 的百分比算。
	var reef := PackedVector2Array([
		Vector2(0.0, vp.y),
		Vector2(0.0, vp.y - vp.y * 0.089),
		Vector2(vp.x * 0.050, vp.y - vp.y * 0.126),
		Vector2(vp.x * 0.108, vp.y - vp.y * 0.074),
		Vector2(vp.x * 0.167, vp.y - vp.y * 0.111),
		Vector2(vp.x * 0.233, vp.y - vp.y * 0.067),
		Vector2(vp.x * 0.300, vp.y - vp.y * 0.119),
		Vector2(vp.x * 0.367, vp.y - vp.y * 0.081),
		Vector2(vp.x * 0.433, vp.y - vp.y * 0.104),
		Vector2(vp.x * 0.500, vp.y - vp.y * 0.070),
		Vector2(vp.x * 0.567, vp.y - vp.y * 0.112),
		Vector2(vp.x * 0.633, vp.y - vp.y * 0.078),
		Vector2(vp.x * 0.717, vp.y - vp.y * 0.118),
		Vector2(vp.x * 0.800, vp.y - vp.y * 0.083),
		Vector2(vp.x * 0.883, vp.y - vp.y * 0.106),
		Vector2(vp.x, vp.y - vp.y * 0.095),
		Vector2(vp.x, vp.y),
	])
	draw_colored_polygon(reef, Color(0.024, 0.063, 0.090, 0.55))

	# ---- 3) 光柱
	for s in _shafts:
		var sway := sin(_t * float(s["speed"]) + float(s["phase"])) * 0.35
		var lean := float(s["lean"]) + sway * 0.08
		var x := float(s["x"]) + sway * 14.0
		var w := float(s["w"])
		var a := float(s["alpha"]) * (0.82 + 0.18 * sin(_t * 0.7 + float(s["phase"])))
		var bottom_y := vp.y * 0.96
		var spread := w * 2.6
		var pts := PackedVector2Array([
			Vector2(x, -20.0),
			Vector2(x + w, -20.0),
			Vector2(x + w * 0.5 + spread * 0.5 + lean * bottom_y, bottom_y),
			Vector2(x + w * 0.5 - spread * 0.5 + lean * bottom_y, bottom_y),
		])
		draw_colored_polygon(pts, Color(
			MtPalette.LIGHT_SHAFT.r, MtPalette.LIGHT_SHAFT.g, MtPalette.LIGHT_SHAFT.b, a))

	# ---- 3.5) 水波折射条纹（横向缓慢流动的亮带，模拟水体的波动折射）
	# 这是"在水里"最直接的视觉信号：整屏覆盖一层缓慢漂移的横纹。
	var band_count := 9
	for i in range(band_count):
		var f := float(i) / float(band_count)
		var base_y := vp.y * f
		# 每条带子的相位不同 → 各自漂移
		var phase := _t * 0.35 + float(i) * 1.7
		var dy := sin(phase) * 8.0
		var amp := 2.0 + sin(phase * 1.3) * 1.2
		var alpha := 0.020 + 0.012 * (0.5 + 0.5 * sin(phase * 0.8))
		# 用一串短横线段拼出波动的亮带（比整条直线自然）
		var seg_w := 74.0
		var x := -seg_w * 0.5
		while x < vp.x + seg_w:
			var wob := sin(x * 0.011 + phase) * amp
			draw_line(
				Vector2(x, base_y + dy + wob),
				Vector2(x + seg_w * 0.82, base_y + dy + wob * 0.6),
				Color(0.62, 0.92, 1.0, alpha), 2.4)
			x += seg_w

	# ---- 3.6) 焦散光斑（caustics）：水面光线折射形成的网格状亮斑
	# 深海感的核心元素之一，缓慢闪烁。
	var cell_w := 168.0
	var cell_h := 132.0
	var cx := -cell_w
	var ix := 0
	while cx < vp.x + cell_w:
		var cy := -cell_h
		var iy := 0
		while cy < vp.y + cell_h:
			# 每个光斑有自己的闪烁相位
			var ph := float(ix * 7 + iy * 13) * 0.37
			var flick := 0.5 + 0.5 * sin(_t * 0.9 + ph)
			if flick > 0.45:
				var a3 := (flick - 0.45) * 0.055
				var gc := Vector2(cx + cell_w * 0.5, cy + cell_h * 0.5)
				# 拉长的椭圆光斑，像折射的光网
				for k in range(3):
					var rr := 16.0 + float(k) * 13.0
					draw_circle(gc, rr, Color(0.72, 0.95, 1.0, a3 * (1.0 - float(k) * 0.28)))
			cy += cell_h
			iy += 1
		cx += cell_w
		ix += 1

	# ---- 3.7) 悬浮微粒（海雪 marine snow）：稀疏的微小颗粒缓缓下沉
	for p in _motes:
		var px := float(p["x"]) + sin(_t * float(p["wob"]) + float(p["phase"])) * 9.0
		var py := float(p["y"]) + fmod(_t * float(p["fall"]), vp.y + 60.0)
		if py > vp.y:
			py -= (vp.y + 60.0)
		draw_circle(Vector2(px, py), float(p["r"]),
			Color(0.85, 0.97, 1.0, float(p["alpha"])))

	# ---- 4) 气泡
	for b in _bubbles:
		var bx := float(b["x"]) + sin(_t * float(b["wob"]) + float(b["phase"])) * 6.0
		var by := float(b["y"])
		var r := float(b["r"])
		var a2 := float(b["alpha"])
		draw_circle(Vector2(bx, by), r, Color(0.80, 0.96, 1.0, a2))
		# 高光点，让气泡有体积
		draw_circle(Vector2(bx - r * 0.3, by - r * 0.3), r * 0.32,
			Color(1, 1, 1, a2 * 1.5))

	# ---- 5) 顶部水面反光（一条柔和亮边）
	draw_rect(Rect2(0, 0, vp.x, 3), Color(0.66, 0.94, 0.97, 0.10))

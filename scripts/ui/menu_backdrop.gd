extends Node2D

## MenuBackdrop —— **菜单专用的动态深海背景**。
##
## ## 为什么单独做一个
##
## `deep_sea_backdrop.gd` 是给游戏棋盘打底的，画得克制（光柱 + 稀疏气泡），
## 因为棋盘上已经有大量元素，背景再热闹会干扰读数。
##
## 但菜单页面上**什么都没有**，一片静止的深蓝就显得死板 ——
## 用户要求「背景能加一个符合主题的动态图片」。
## 所以这个版本画得更"满"：
##
## | 元素 | 数量 | 运动 |
## |---|---|---|
## | 水母 | 7 | 缓慢上浮 + 横向摆动 + 伞盖脉动 |
## | 光柱 | 5 | 角度微摆 + 明暗呼吸 |
## | 气泡 | 28 | 匀速上浮 + 左右漂移 |
## | 浮游光点 | 60 | 极慢漂移 + 闪烁 |
## | 远处礁影 | 2 层 | 静止（视差底） |
## | 水波纹 | 3 | 水平缓慢平移 |
##
## ## 纯视觉
##
## 不碰任何游戏状态，不含规则判定。`process` 只改本节点的 `_t` 与各粒子位置。

const MtPalette = preload("res://scripts/core/mt_palette.gd")

## 元素数量。数量多但都是简单绘制，1080p 下开销可忽略。
const JELLY_COUNT := 7
const SHAFT_COUNT := 5
const BUBBLE_COUNT := 28
const MOTE_COUNT := 60
const RIPPLE_COUNT := 3

## 颜色（照 mt_palette.gd 的深海系）
const C_BG_TOP := Color(0.086, 0.220, 0.278)      # 浅一点的深海（提亮）
const C_BG_BOT := Color(0.031, 0.094, 0.129)      # 更深的底（提亮）
const C_SHAFT := Color(0.659, 0.941, 0.969)       # 光柱 #a8f0f7
const C_ACCENT := Color(0.498, 0.875, 0.816)      # 海光青 #7fdfd0
const C_JELLY := Color(0.498, 0.875, 0.816)       # 水母用青色
const C_JELLY_ALT := Color(0.780, 0.700, 1.0)     # 少数偏紫的水母
const C_MOTE := Color(0.780, 1.0, 0.980)
const C_ROCK := Color(0.028, 0.082, 0.110)

var _t: float = 0.0
var _vp: Vector2 = Vector2(2400, 1350)
var _jellies: Array = []
var _shafts: Array = []
var _bubbles: Array = []
var _motes: Array = []
var _ripples: Array = []
var _rocks: Array = []


func _ready() -> void:
	_vp = get_viewport_rect().size
	_build()
	set_process(true)


func _build() -> void:
	var i := 0

	# ---- 水母：分布在全屏，大小分层（远的偏小偏暗）----
	_jellies.clear()
	for k in range(JELLY_COUNT):
		var depth := randf()                     # 0 近 / 1 远
		_jellies.append({
			"x": randf_range(0.06, 0.94) * _vp.x,
			"y": randf_range(0.10, 0.95) * _vp.y,
			"scale": lerpf(0.55, 1.35, 1.0 - depth),
			"alpha": lerpf(0.45, 0.90, 1.0 - depth),
			"color": C_JELLY if randf() > 0.3 else C_JELLY_ALT,
			"vx": randf_range(-6.0, 6.0),        # 横向漂移速度
			"vy": randf_range(-13.0, -5.0),      # 上浮速度（负 = 向上）
			"phase": randf_range(0.0, TAU),
			"freq": randf_range(0.55, 1.15),     # 伞盖脉动频率
			"sway": randf_range(8.0, 22.0),      # 横向摆幅
		})

	# ---- 光柱 ----
	_shafts.clear()
	for k in range(SHAFT_COUNT):
		_shafts.append({
			"x": _vp.x * (0.06 + 0.22 * float(k)) + randf_range(-40.0, 40.0),
			"w": randf_range(90.0, 210.0),
			"lean": randf_range(-0.10, 0.10),
			"phase": randf_range(0.0, TAU),
			"alpha": randf_range(0.10, 0.22),
		})

	# ---- 气泡 ----
	_bubbles.clear()
	for k in range(BUBBLE_COUNT):
		_bubbles.append({
			"x": randf_range(0.0, 1.0) * _vp.x,
			"y": randf_range(0.0, 1.0) * _vp.y,
			"r": randf_range(1.2, 4.2),
			"vy": randf_range(-42.0, -14.0),
			"phase": randf_range(0.0, TAU),
			"alpha": randf_range(0.28, 0.70),
		})

	# ---- 浮游光点 ----
	_motes.clear()
	for k in range(MOTE_COUNT):
		_motes.append({
			"x": randf_range(0.0, 1.0) * _vp.x,
			"y": randf_range(0.0, 1.0) * _vp.y,
			"r": randf_range(0.9, 2.6),
			"phase": randf_range(0.0, TAU),
			"freq": randf_range(0.3, 1.4),
			"drift": randf_range(2.0, 9.0),
		})

	# ---- 水波纹（水平缓慢平移的弧线）----
	_ripples.clear()
	for k in range(RIPPLE_COUNT):
		_ripples.append({
			"y": _vp.y * (0.25 + 0.22 * float(k)),
			"phase": randf_range(0.0, TAU),
			"amp": randf_range(8.0, 20.0),
			"alpha": randf_range(0.06, 0.13),
		})

	# ---- 远处礁影 ----
	_rocks.clear()
	for k in range(2):
		var pts: Array = []
		var base_y: float = _vp.y * (0.80 + 0.10 * float(k))
		var n: int = 9
		var x := -40.0
		while x <= _vp.x + 60.0:
			pts.append(Vector2(x, base_y - randf_range(20.0, 110.0)))
			x += _vp.x / float(n - 1)
		_rocks.append({
			"pts": pts,
			"base_y": base_y,
			"alpha": 0.55 if k == 0 else 0.80,
		})


func _process(delta: float) -> void:
	_t += delta

	# 水母位移
	for j in _jellies:
		j["x"] += float(j["vx"]) * delta
		j["y"] += float(j["vy"]) * delta
		# 出屏幕上方就回到底部（循环）
		if float(j["y"]) < -120.0:
			j["y"] = _vp.y + randf_range(40.0, 160.0)
			j["x"] = randf_range(0.06, 0.94) * _vp.x
		if float(j["x"]) < -140.0:
			j["x"] = _vp.x + 100.0
		elif float(j["x"]) > _vp.x + 140.0:
			j["x"] = -100.0

	# 气泡
	for b in _bubbles:
		b["y"] += float(b["vy"]) * delta
		if float(b["y"]) < -20.0:
			b["y"] = _vp.y + randf_range(10.0, 80.0)
			b["x"] = randf_range(0.0, 1.0) * _vp.x

	queue_redraw()


func _draw() -> void:
	_draw_gradient()
	_draw_rocks()
	_draw_ripples()
	_draw_shafts()
	_draw_motes()
	_draw_jellies()
	_draw_bubbles()


# ---------------------------------------------------------------- 分层绘制
## 垂直渐变：用若干横条模拟（GPU 上够快，也避免着色器）
func _draw_gradient() -> void:
	var steps: int = 32
	var h: float = _vp.y / float(steps)
	for i in range(steps):
		var t: float = float(i) / float(steps - 1)
		var c := C_BG_TOP.lerp(C_BG_BOT, t)
		draw_rect(Rect2(0.0, h * float(i), _vp.x, h + 1.0), c)


func _draw_rocks() -> void:
	for r in _rocks:
		var pts: Array = r["pts"]
		var poly: PackedVector2Array = PackedVector2Array()
		for p in pts:
			poly.append(p)
		poly.append(Vector2(_vp.x + 60.0, _vp.y + 40.0))
		poly.append(Vector2(-40.0, _vp.y + 40.0))
		var c := C_ROCK
		c.a = float(r["alpha"])
		draw_colored_polygon(poly, c)


func _draw_ripples() -> void:
	for rp in _ripples:
		var base_y: float = rp["y"]
		var amp: float = rp["amp"]
		var ph: float = rp["phase"]
		var col := C_ACCENT
		col.a = float(rp["alpha"]) * 0.52
		var pts: PackedVector2Array = PackedVector2Array()
		var x := 0.0
		while x <= _vp.x:
			pts.append(Vector2(x, base_y + sin(x * 0.004 + _t * 0.35 + ph) * amp))
			x += 20.0
		draw_polyline(pts, col, 1.4, true)


func _draw_shafts() -> void:
	# 三层叠加柔边光柱（替代原先硬边实心梯形，呈现真实水下丁达尔光束）
	for sh in _shafts:
		var lean: float = sh["lean"] + sin(_t * 0.22 + float(sh["phase"])) * 0.05
		var cx: float = float(sh["x"]) + float(sh["w"]) * 0.3 + sin(_t * 0.31 + float(sh["phase"])) * 18.0
		var w: float = sh["w"]
		var breathe: float = 0.78 + 0.22 * sin(_t * 0.5 + float(sh["phase"]))
		var base_a: float = float(sh["alpha"]) * breathe * 0.42
		for layer in range(3):
			var spread_k := 1.45 - float(layer) * 0.38
			var tw := w * 0.48 * spread_k
			var bw := w * 1.15 * spread_k
			var col := C_SHAFT
			col.a = base_a * (0.28 if layer == 0 else (0.36 if layer == 1 else 0.44))
			var poly := PackedVector2Array([
				Vector2(cx - tw * 0.5, -60.0),
				Vector2(cx + tw * 0.5, -60.0),
				Vector2(cx + bw * 0.5 + lean * _vp.y, _vp.y + 40.0),
				Vector2(cx - bw * 0.5 + lean * _vp.y, _vp.y + 40.0),
			])
			draw_colored_polygon(poly, col)


func _draw_motes() -> void:
	for m in _motes:
		var ph: float = m["phase"]
		var f: float = m["freq"]
		# 极慢漂移
		var x: float = float(m["x"]) + sin(_t * 0.12 * f + ph) * float(m["drift"])
		var y: float = float(m["y"]) + cos(_t * 0.09 * f + ph) * float(m["drift"]) * 0.6
		var tw: float = 0.45 + 0.55 * absf(sin(_t * f + ph))
		var col := C_MOTE
		col.a = 0.85 * tw
		draw_circle(Vector2(x, y), float(m["r"]), col)


func _draw_jellies() -> void:
	for j in _jellies:
		var sc: float = j["scale"]
		var sway: float = float(j["sway"])
		var ph: float = j["phase"]
		var freq: float = j["freq"]
		# 横向摆动
		var x: float = float(j["x"]) + sin(_t * 0.5 * freq + ph) * sway
		var y: float = j["y"]
		var col: Color = j["color"]
		col.a = float(j["alpha"])
		# 伞盖脉动：0.88 ~ 1.12
		var pulse: float = 1.0 + 0.12 * sin(_t * freq * 1.6 + ph)
		var r: float = 26.0 * sc * pulse
		var seg: int = 22

		# 生物微光外晕
		var halo := col
		halo.a = float(j["alpha"]) * 0.14
		draw_circle(Vector2(x, y - r * 0.08), r * 1.48, halo)

		# 伞盖（半圆 + 下沿波浪）
		var pts: PackedVector2Array = PackedVector2Array()
		for i in range(seg + 1):
			var a: float = PI + PI * float(i) / float(seg)
			pts.append(Vector2(x + cos(a) * r, y + sin(a) * r * 0.72))
		# 下沿（波浪形，8 个起伏）
		var n_wave: int = 8
		for i in range(n_wave + 1):
			var fx: float = x + r - 2.0 * r * float(i) / float(n_wave)
			var fy: float = y + r * 0.16 + sin(float(i) / float(n_wave) * TAU * 1.6 + _t * 1.8) * r * 0.10
			pts.append(Vector2(fx, fy))
		draw_colored_polygon(pts, col)

		# 触须：4~5 条随水流摆动的曲线
		var tent: int = 4
		for k in range(tent):
			var off: float = (float(k) - float(tent - 1) * 0.5) / float(tent)
			var t0 := Vector2(x + off * r * 1.5, y + r * 0.18)
			var tp: PackedVector2Array = PackedVector2Array()
			for step in range(7):
				var tt: float = float(step) / 6.0
				var wx: float = t0.x + sin(_t * 1.4 + ph + tt * 2.4 + off * 3.0) * r * 0.16 * tt
				var wy: float = t0.y + tt * r * float(1.5 if k % 2 == 0 else 1.15)
				tp.append(Vector2(wx, wy))
			var tc := col
			tc.a *= 0.55
			draw_polyline(tp, tc, maxf(1.0, 2.2 * sc), true)

		# 伞盖高光
		var hi := C_MOTE
		hi.a = float(j["alpha"]) * 0.35
		draw_arc(Vector2(x, y), r * 0.62, PI * 1.12, PI * 1.62,
			int(10.0), hi, maxf(1.0, 2.0 * sc), true)


func _draw_bubbles() -> void:
	for b in _bubbles:
		var x: float = float(b["x"]) + sin(_t * 0.9 + float(b["phase"])) * 6.0
		var col := C_SHAFT
		col.a = float(b["alpha"])
		draw_arc(Vector2(x, float(b["y"])), float(b["r"]), 0.0, TAU, 10, col,
			maxf(1.0, float(b["r"]) * 0.5), true)


## 视口尺寸变化时重建（由 main.gd 转发）。
func apply_size(vp: Vector2) -> void:
	if vp.x <= 0.0 or vp.y <= 0.0:
		return
	_vp = vp
	_build()
	queue_redraw()

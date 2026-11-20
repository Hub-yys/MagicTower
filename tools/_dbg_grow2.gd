extends SceneTree
## 第十五改标定：直接量 `_grow_piece()` 的「全局 rmin」随 g 的真实曲线。
## 目的：参考五帧的洞半径是 11.2 / 5.1 / 2.0 / 0.0 / 3.6，
## 我们截图实测是 12.7 / 9.2 / 6.4 / 5.0 / 3.6 —— 两端对得上、中段收得太慢。
## 先确认是「时间曲线把 g 给低了」还是「rmin(g) 本身在这段是平的」。

func _initialize() -> void:
	var M = load("res://scripts/ui/click_marker.gd")
	var m = M.new()
	root.add_child(m)
	m.set("_failed", false)
	m.set("_mode", "hold")

	var polys: Array = m.piece_polygons()
	var g := 0.50
	while g <= 1.3001:
		var lo := 1.0e20
		var hi := 0.0
		for i in range(polys.size()):
			var sp: PackedVector2Array = m._poly_smooth(polys[i], 1)
			var gp: PackedVector2Array = m._grow_piece(sp, g)
			for p in gp:
				var d: float = (p as Vector2).length()
				lo = minf(lo, d)
				hi = maxf(hi, d)
		print("G=%.3f global_rmin=%.2f rmax=%.2f" % [g, lo, hi])
		g += 0.05

	# 再列一遍时间点上真实的 g（用类自己的 grow_amount）
	print("---")
	for k in range(5):
		m.set("_t", 0.092 + 0.133 * float(k) / 4.0)
		print("F%d t=%.3f g=%.3f" % [k, 0.092 + 0.133 * float(k) / 4.0, m.grow_amount()])
	quit()

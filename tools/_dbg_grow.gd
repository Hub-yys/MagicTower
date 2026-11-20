extends SceneTree
## 标定：不同 grow 系数下四块多边形自身的 PCA 长/宽（不渲染、不受掩码影响）。
func _pca(pts: PackedVector2Array) -> Array:
	var n := pts.size()
	var c := Vector2.ZERO
	for p in pts:
		c += p
	c /= float(n)
	var sxx := 0.0
	var syy := 0.0
	var sxy := 0.0
	for p in pts:
		var d := p - c
		sxx += d.x * d.x
		syy += d.y * d.y
		sxy += d.x * d.y
	sxx /= float(n)
	syy /= float(n)
	sxy /= float(n)
	var ang := 0.5 * atan2(2.0 * sxy, sxx - syy)
	var u := Vector2(cos(ang), sin(ang))
	var lo := 1.0e20
	var hi := -1.0e20
	var lo2 := 1.0e20
	var hi2 := -1.0e20
	for p in pts:
		var d := p - c
		var a := d.dot(u)
		var b := d.dot(Vector2(-u.y, u.x))
		lo = minf(lo, a); hi = maxf(hi, a)
		lo2 = minf(lo2, b); hi2 = maxf(hi2, b)
	return [hi - lo, hi2 - lo2]

func _initialize() -> void:
	var mk: Node2D = load("res://scripts/ui/click_marker.gd").new()
	root.add_child(mk)
	var polys: Array = mk.call("piece_polygons")
	for g in [0.50, 0.60, 0.70, 0.80, 1.00, 1.20, 1.40, 1.60]:
		var line := "G=%.2f |" % g
		var rmin_sum := 0.0
		for i in range(polys.size()):
			var sp: PackedVector2Array = mk.call("_poly_smooth", polys[i], 1)
			var grown: PackedVector2Array = mk.call("_grow_piece", sp, g)
			var m: Array = _pca(grown)
			var mn := 1.0e20
			for p in grown:
				mn = minf(mn, p.length())
			rmin_sum += mn
			line += " p%d L=%.0f W=%.0f rmin=%.1f |" % [i, float(m[0]), float(m[1]), mn]
		print("DBG ", line)
	mk.queue_free()
	quit()

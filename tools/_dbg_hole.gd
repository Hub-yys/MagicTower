extends SceneTree
## 诊断：每帧 hole_radius() 与四块裁剪后的 rmin。
func _initialize() -> void:
	var mk: Node2D = load("res://scripts/ui/click_marker.gd").new()
	root.add_child(mk)
	mk.call("show_at", Vector2(600, 400), 1.0)
	mk.call("set_process", false)
	for t in [0.092, 0.125, 0.158, 0.192, 0.225, 0.400]:
		mk.set("_t", t)
		var r: float = mk.call("hole_radius")
		var polys: Array = mk.call("piece_polygons")
		var line := "t=%.3f hole_r=%.2f |" % [t, r]
		for i in range(polys.size()):
			var sp: PackedVector2Array = mk.call("_poly_smooth", polys[i], 1)
			var out: PackedVector2Array = mk.call("_piece_xform", i, polys[i], sp)
			var mn := 1.0e20
			for p in out:
				mn = minf(mn, p.length())
			line += " p%d rmin=%.1f n=%d |" % [i, mn, out.size()]
		print("DBG ", line)
	quit()

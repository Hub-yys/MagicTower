extends SceneTree
## 测设置页每一行的实际 x 区间，找出谁把重心拉偏。

func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(2.0)

	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	menu.call("open", true, 4)   # SETTINGS
	await _wait(1.0)

	var vp := (menu as Control).size
	print("视口宽 %.0f，中心 %.1f" % [vp.x, vp.x * 0.5])

	var body := menu.get("_body") as VBoxContainer
	print("body: pos.x=%.1f size.x=%.1f 中心=%.1f" % [
		body.global_position.x, body.size.x, body.global_position.x + body.size.x * 0.5])

	print("\n每行：")
	for c in body.get_children():
		var ctrl := c as Control
		var gx := ctrl.global_position.x
		var gw := ctrl.size.x
		print("  %-22s x=[%.0f,%.0f] 宽=%.0f 中心=%.1f 相对视口中心=%+.1f" % [
			ctrl.get_class() + "/" + ctrl.name, gx, gx + gw, gw, gx + gw * 0.5,
			gx + gw * 0.5 - vp.x * 0.5])
		# HBoxContainer 内部再看一层
		if ctrl is HBoxContainer:
			for cc in ctrl.get_children():
				var c2 := cc as Control
				print("      └ %-16s x=[%.0f,%.0f] 宽=%.0f 中心=%.1f" % [
					c2.get_class(), c2.global_position.x,
					c2.global_position.x + c2.size.x, c2.size.x,
					c2.global_position.x + c2.size.x * 0.5])

	print("SET_DBG=DONE")
	quit()

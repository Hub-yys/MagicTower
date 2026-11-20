extends SceneTree
## 精确定位「菜单偏右」：测出每个按钮**在卡片坐标系**里的位置。

func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(2.0)

	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	menu.call("open", true, 0)
	await _wait(1.0)

	var card := menu.get("_card") as Control
	var body := menu.get("_body") as VBoxContainer

	print("=== 坐标系 ===")
	print("menu  size=%s pos=%s" % [str((menu as Control).size), str((menu as Control).position)])
	print("card  size=%s pos=%s" % [str(card.size), str(card.position)])
	print("body  size=%s pos=%s" % [str(body.size), str(body.position)])

	print("\n=== body 的 global_position（相对屏幕）===")
	print("body.global_position = %s" % str(body.global_position))
	print("card.global_position = %s" % str(card.global_position))
	print("menu.global_position = %s" % str((menu as Control).global_position))

	print("\n=== 每个按钮的 x 区间（body 局部 / 全局）===")
	for c in body.get_children():
		if c is Button:
			var b := c as Button
			print("  「%s」局部 x=[%.1f,%.1f] 全局 x=[%.1f,%.1f]" % [
				b.text, b.position.x, b.position.x + b.size.x,
				b.global_position.x, b.global_position.x + b.size.x])

	print("\n=== 期望 ===")
	var vp := (menu as Control).size
	print("视口中心 x = %.1f" % (vp.x * 0.5))
	print("body 中心（全局）= %.1f" % (body.global_position.x + body.size.x * 0.5))
	print("card 中心（全局）= %.1f" % (card.global_position.x + card.size.x * 0.5))

	print("\n=== 检查 anchor / pivot ===")
	print("body.anchor_left=%.3f right=%.3f" % [body.anchor_left, body.anchor_right])
	print("body.offset_left=%.1f offset_right=%.1f" % [body.offset_left, body.offset_right])
	print("card.anchor_left=%.3f right=%.3f" % [card.anchor_left, card.anchor_right])
	print("DBG4=DONE")
	quit()

extends SceneTree
## 断言菜单的居中（用户需求 1）：每个子项的中心 x 应该都等于卡片中心 x。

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
	await _wait(0.8)

	var card := menu.get("_card") as Control
	var body := menu.get("_body") as VBoxContainer
	var cx: float = card.size.x * 0.5
	print("卡片宽 %.0f，中心 x=%.0f" % [card.size.x, cx])
	print("body: pos=(%.0f,%.0f) size=(%.0f,%.0f) alignment=%d flags=%d" % [
		body.position.x, body.position.y, body.size.x, body.size.y,
		body.alignment, body.size_flags_horizontal])

	print("\n子项水平中心：")
	for c in body.get_children():
		var ctrl := c as Control
		var mid: float = ctrl.position.x + ctrl.size.x * 0.5
		var delta: float = mid - body.size.x * 0.5
		print("  %-14s pos.x=%6.0f size.x=%6.0f 中心=%6.0f 相对body中心偏差=%+.0f  flags=%d" % [
			ctrl.name, ctrl.position.x, ctrl.size.x, mid, delta,
			ctrl.size_flags_horizontal])

	print("\nbody 在卡片里的位置：pos.x=%.0f  size.x=%.0f  (卡片宽 %.0f)" % [
		body.position.x, body.size.x, card.size.x])
	print("body 中心 = %.0f ；卡片中心 = %.0f ；偏差 = %+.0f" % [
		body.position.x + body.size.x * 0.5, cx,
		body.position.x + body.size.x * 0.5 - cx])

	print("CENTER_DBG=DONE")
	quit()

extends SceneTree
## 卡片内部每个子项的 global_position + 绘制偏移，找出 49px 的来源。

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

	print("card  global=%.1f  size=%.1f  scale=%s pivot=%s" % [
		card.global_position.x, card.size.x, str(card.scale), str(card.pivot_offset)])
	print("body  global=%.1f  size=%.1f  pos=%.1f" % [
		body.global_position.x, body.size.x, body.position.x])

	var b0 := body.get_child(0) as Control
	print("\n第一个子项 %s" % b0.name)
	print("  position=%.1f  size=%.1f  global=%.1f  scale=%s pivot=%s" % [
		b0.position.x, b0.size.x, b0.global_position.x,
		str(b0.scale), str(b0.pivot_offset)])
	print("  子项全局中心 = %.1f" % (b0.global_position.x + b0.size.x * b0.scale.x * 0.5))
	print("  卡片全局中心 = %.1f" % (card.global_position.x + card.size.x * 0.5))

	# body 的 VBox 排序结果
	print("\nbody.get_combined_minimum_size() = %s" % str(body.get_combined_minimum_size()))
	print("body 的 VBox separation = %d" % body.get_theme_constant("separation"))

	# 关键：body 是不是真的把子项居中排了
	# VBoxContainer 的子项 x 由"该子项 size_flags"决定
	for i in range(min(3, body.get_child_count())):
		var c := body.get_child(i) as Control
		print("  子项%d %s: pos.x=%.1f size.x=%.1f flags=%d" % [
			i, c.name, c.position.x, c.size.x, c.size_flags_horizontal])

	print("DBG6=DONE")
	quit()

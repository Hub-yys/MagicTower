extends SceneTree
## 诊断：菜单项为什么偏右 + 返回为什么没反应。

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
	var s: float = menu.get("_s")

	print("视口 = %s" % str((root as Window).size))
	print("面板 size = %s pos = %s" % [str((menu as Control).size), str((menu as Control).position)])
	print("=== 居中诊断 ===")
	print("_s = %.2f" % s)
	print("card: pos=(%.0f,%.0f) size=(%.0f,%.0f)" % [
		card.position.x, card.position.y, card.size.x, card.size.y])
	print("card 中心 x = %.1f" % (card.size.x * 0.5))

	print("body: pos=(%.0f,%.0f) size=(%.0f,%.0f)" % [
		body.position.x, body.position.y, body.size.x, body.size.y])
	print("body 中心 x = %.1f（相对卡片）" % (body.position.x + body.size.x * 0.5))

	print("\n每个按钮：")
	for c in body.get_children():
		if c is Button:
			var b := c as Button
			print("  「%s」pos.x=%.0f size.x=%.0f 中心=%.0f" % [
				b.text, b.position.x, b.size.x, b.position.x + b.size.x * 0.5])

	print("\n=== 返回控件 ===")
	var hint: Node = menu.get("_hint")
	print("_hint 类型 = %s" % hint.get_class())
	print("_hint 文本 = %s" % (hint as Label).text)
	print("_hint 有没有 gui_input 连接？ %s" % str((hint as Control).gui_input.get_connections().size()))
	print("_hint mouse_filter = %d" % (hint as Control).mouse_filter)

	print("\nCENTER_DBG2=DONE")
	quit()

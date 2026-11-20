extends SceneTree
## 诊断遮罩为什么没铺满（去掉不存在的 Window 属性）。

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

	var m := menu as Control
	var scrim := menu.get("_scrim") as ColorRect
	var card := menu.get("_card") as Control
	var win := (root as Window)

	print("window.size              = %s" % str(win.size))
	print("DisplayServer.window_get_size = %s" % str(DisplayServer.window_get_size()))
	print("get_viewport_rect().size = %s" % str(m.get_viewport_rect().size))
	print("menu.size                = %s" % str(m.size))
	print("menu.position            = %s" % str(m.position))
	print("scrim.size               = %s" % str(scrim.size))
	print("scrim.position           = %s" % str(scrim.position))
	print("card.size                = %s" % str(card.size))
	print("card.position            = %s" % str(card.position))
	print("DEBUG=DONE")
	quit()

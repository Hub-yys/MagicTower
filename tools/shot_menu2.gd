extends SceneTree
## 截：主菜单 → 设置 → 返回主菜单（验证空白/偏心消失）

func _wait(t: float) -> void:
	await create_timer(t).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("user://m_%s.png" % name)
	print("SHOT=%s" % name)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(2.0)

	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	menu.call("open", true, 0)
	await _wait(0.8)
	await _shot("root_before")

	# 进设置
	menu.call("open", true, 4)
	await _wait(0.8)
	await _shot("settings")

	# 点返回（模拟）
	var hint := menu.get("_hint") as Button
	hint.emit_signal("pressed")
	await _wait(0.9)
	await _shot("root_after")
	print("返回后页 = %d（应为 0=ROOT）" % int(menu.call("current_page")))

	print("MENU2=DONE")
	quit()

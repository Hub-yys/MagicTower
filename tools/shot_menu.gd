extends SceneTree
## 截三页：主菜单（ROOT=0）/ 图鉴（CODEX=3）/ 设置（SETTINGS=4）

func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(2.0)

	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu == null:
		print("NO_MENU")
		quit(1)
		return

	for item in [["root", 0], ["codex", 3], ["settings", 4]]:
		menu.call("open", true, int(item[1]))
		await _wait(0.7)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		root.get_viewport().get_texture().get_image().save_png(
			"user://menu_%s.png" % String(item[0]))
		print("SHOT=%s" % String(item[0]))

	print("MENU_SHOT=DONE")
	quit()

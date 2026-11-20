extends SceneTree

## 出一张当前版本的完整截图（16:9 布局 + 256px 主角），用于 README。
## 跑法： Godot --path . --script res://tools/screenshot.gd

const OUT_PATH := "res://_p2_victory.png"


func _initialize() -> void:
	_run()


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.0)

	var api = main._api
	for i in range(6):
		main._do_move(Vector2i(0, -1))
		await _wait(0.22)
	main._do_move(Vector2i(1, 0))
	await _wait(0.55)

	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(OUT_PATH)
	print("SHOT=", OUT_PATH, "  ", img.get_width(), "x", img.get_height())
	quit()

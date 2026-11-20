extends SceneTree
## 测「逻辑坐标 → 屏幕像素」的映射，确认是否真的偏。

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

	var win := root as Window
	var vp := (menu as Control).size

	print("=== 窗口 vs 逻辑画布 ===")
	print("window.size          = %s" % str(win.size))
	print("viewport(逻辑)       = %s" % str(vp))
	print("缩放比 = %.5f x %.5f" % [win.size.x / vp.x, win.size.y / vp.y])

	# 用 Godot 的坐标转换：逻辑坐标 → 屏幕坐标
	var body := menu.get("_body") as VBoxContainer
	var card := menu.get("_card") as Control

	var body_center := body.global_position + body.size * 0.5
	var screen_pos := win.get_screen_transform() * body_center
	print("\nbody 中心（逻辑） = %s" % str(body_center))
	print("body 中心（屏幕） = %s" % str(screen_pos))
	print("窗口宽一半        = %.1f" % (win.size.x * 0.5))

	# 直接用 viewport 的 canvas_transform
	var ct := (menu as Control).get_viewport().get_final_transform()
	print("\nfinal_transform = %s" % str(ct))
	var mapped := ct * body_center
	print("body 中心 经 final_transform = %s" % str(mapped))

	# 截图实际尺寸
	var img := root.get_viewport().get_texture().get_image()
	print("\n截图尺寸 = %s" % str(img.get_size()))

	print("DBG5=DONE")
	quit()

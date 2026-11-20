extends SceneTree
## 断言悬浮效果（需求 4）：模拟 mouse_entered 后，按钮 scale > 1 且字体颜色变了。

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

	var body := menu.get("_body") as VBoxContainer
	var btns: Array = []
	for c in body.get_children():
		if c is Button:
			btns.append(c)

	if btns.is_empty():
		print("没有按钮")
		quit(1)
		return

	var b := btns[0] as Button
	print("按钮文本 = %s" % b.text)
	print("初始 scale = %s" % str(b.scale))

	b.emit_signal("mouse_entered")
	await _wait(0.4)
	var s_after: Vector2 = b.scale
	var c_after: Color = b.get_theme_color("font_color")
	print("悬浮后 scale = %s" % str(s_after))
	print("悬浮后 color = %s" % str(c_after))

	var scaled: bool = s_after.x > 1.01
	var accent := Color(0.498, 0.875, 0.816)
	var col_ok: bool = absf(c_after.g - accent.g) < 0.12 and absf(c_after.b - accent.b) < 0.12
	print("  scale 放大: %s" % str(scaled))
	print("  颜色变成强调色: %s" % str(col_ok))

	b.emit_signal("mouse_exited")
	await _wait(0.4)
	var s_back: Vector2 = b.scale
	var back_ok: bool = s_back.x < 1.01
	print("移出后 scale = %s  复位=%s" % [str(s_back), str(back_ok)])

	var all_ok: bool = scaled and col_ok and back_ok
	print("HOVER_RESULT=%s" % ("PASS" if all_ok else "FAIL"))
	quit()

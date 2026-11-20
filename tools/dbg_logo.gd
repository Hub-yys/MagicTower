extends SceneTree
## 诊断 logo 为什么不显示。

const GRANT := "user://_dbg.json"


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
	await _wait(0.6)

	print("=== 菜单诊断 ===")
	print("_s =", menu.get("_s"))
	print("card.size =", (menu.get("_card") as Control).size)

	var row: Node = menu.get("_title_row")
	if row == null:
		print("_title_row = null")
		quit(1)
		return
	print("_title_row.visible =", (row as Control).visible)
	print("_title_row.size =", (row as Control).size)
	print("_title_row.position =", (row as Control).position)

	var logo: Node = menu.get("_logo")
	if logo == null:
		print("_logo = null")
	else:
		var lr := logo as TextureRect
		print("_logo.texture =", lr.texture)
		print("_logo.size =", lr.size)
		print("_logo.custom_minimum_size =", lr.custom_minimum_size)
		print("_logo.visible =", lr.visible)
		if lr.texture != null:
			print("_logo.texture size =", lr.texture.get_size())

	# 遍历 card 的所有子节点，看有没有一个叫 _logo 的
	print("\ncard 的子节点：")
	for c in (menu.get("_card") as Control).get_children():
		print("  %s  size=%s vis=%s" % [c.name, str((c as Control).size),
			str((c as Control).visible)])
		for cc in (c as Control).get_children():
			print("      %s  size=%s vis=%s" % [cc.name, str((cc as Control).size),
				str((cc as Control).visible)])

	print("DBG=DONE")
	quit()

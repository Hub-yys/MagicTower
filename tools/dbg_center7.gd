extends SceneTree
## 复现"真实点击返回"路径，看 body 位置是多少。

func _wait(t: float) -> void:
	await create_timer(t).timeout


func _dump(menu: Node, tag: String) -> void:
	var card := menu.get("_card") as Control
	var body := menu.get("_body") as VBoxContainer
	print("%-12s card.pos.x=%.1f size.x=%.1f | body.pos.x=%.1f size.x=%.1f | 子项中心=%.1f" % [
		tag, card.position.x, card.size.x, body.position.x, body.size.x,
		(body.get_child(0) as Control).global_position.x + (body.get_child(0) as Control).size.x * 0.5
		if body.get_child_count() > 0 else -1.0])


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(2.0)

	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	menu.call("open", true, 0)
	await _wait(1.0)
	_dump(menu, "root_first")

	# 走真实路径：调 _goto_settings() 再点返回
	menu.call("open", true, 4)
	await _wait(1.0)
	_dump(menu, "settings")

	# 真实点击（用 Input 事件而不是 emit_signal）
	var hint := menu.get("_hint") as Button
	print("hint.size = %s  pos = %s" % [str(hint.size), str(hint.position)])
	hint.pressed.emit()
	await _wait(1.5)
	_dump(menu, "root_after")

	# 再等一帧看看稳不稳
	await _wait(1.0)
	_dump(menu, "root_after2")

	print("DBG7=DONE")
	quit()

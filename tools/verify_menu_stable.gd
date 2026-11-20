extends SceneTree
## 对比：首次打开 ROOT vs 从设置返回 ROOT，卡片/正文尺寸必须一致。

func _wait(t: float) -> void:
	await create_timer(t).timeout


func _snap(menu: Node, tag: String) -> Dictionary:
	var card := menu.get("_card") as Control
	var body := menu.get("_body") as VBoxContainer
	var row := menu.get("_title_row") as Control
	var d := {
		"tag": tag,
		"card": card.size,
		"card_pos": card.position,
		"body": body.size,
		"body_pos": body.position,
		"title_vis": row.visible,
		"min_h": body.get_combined_minimum_size(),
	}
	# ★ 逐个按钮的位置也要比 —— 偏右 48px 只可能来自某个子项
	var btn_pos: Array = []
	for c in body.get_children():
		if c is Button:
			var bb := c as Button
			btn_pos.append("%s@%.0f+%.0f" % [bb.text, bb.position.x, bb.size.x])
	print("    按钮: %s" % str(btn_pos))
	print("    body 子项数 = %d，body.position.x = %.1f" % [
		body.get_child_count(), body.position.x])
	# 每个子项的 size_flags
	for c in body.get_children():
		var ctrl := c as Control
		print("      %s flags=%d size=%s pos.x=%.1f" % [
			ctrl.name, ctrl.size_flags_horizontal, str(ctrl.size), ctrl.position.x])
	print("  %-14s card=%s pos=%s body=%s bodypos=%s title=%s minH=%s" % [
		tag, str(d["card"]), str(d["card_pos"]), str(d["body"]),
		str(d["body_pos"]), str(d["title_vis"]), str(d["min_h"])])
	return d


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(2.0)

	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	menu.call("open", true, 0)
	await _wait(0.9)
	var a := _snap(menu, "root_first")

	# 进设置再返回
	menu.call("open", true, 4)
	await _wait(0.9)
	_snap(menu, "settings")
	var hint := menu.get("_hint") as Button
	hint.emit_signal("pressed")
	await _wait(1.2)
	var b := _snap(menu, "root_after")

	var ok_card: bool = (a["card"] as Vector2).is_equal_approx(b["card"])
	var ok_body: bool = (a["body"] as Vector2).is_equal_approx(b["body"])
	var ok_pos: bool = (a["card_pos"] as Vector2).is_equal_approx(b["card_pos"])
	print("")
	print("卡片尺寸一致: %s" % str(ok_card))
	print("正文尺寸一致: %s" % str(ok_body))
	print("卡片位置一致: %s" % str(ok_pos))
	print("STABLE_RESULT=%s" % ("PASS" if (ok_card and ok_body and ok_pos) else "FAIL"))
	quit()

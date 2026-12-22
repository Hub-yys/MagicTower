extends SceneTree
## 袋子重排**前后对比**截图（验证「拖动换位置」肉眼可见）。
##
## 两张：`user://reorder_before.png` / `user://reorder_after.png`。

const GRANT := "res://_shot_reorder_grant.json"


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.5)
	(main._api as Object).call("set_monster_ai_enabled", false)
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	main.call("_set_title_screen", false)
	await _wait(0.3)

	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [
			{"id": 6, "count": 1, "grade": 1},      # 剑
			{"id": 7, "count": 1, "grade": 1},      # 盾
			{"id": 2, "count": 1, "grade": 1},      # 蓝药水
			{"id": 4, "count": 2, "grade": 1},      # 攻击宝珠 ×2
		],
	}
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	main._api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.4)

	var book: Control = main.get_node_or_null("BookPanel")
	var vp := root.get_viewport()
	await _shot("reorder_before.png")
	print("SREORDER 前 order=%s" % str(book.get("_bag_order")))

	var cards: Array = book.get("_bag_icons")
	var card: Control = cards[0]
	var from: Vector2 = vp.get_final_transform() * (card.global_position + card.size * 0.5)
	# 拖到第 4 张卡（第二颗宝珠）上 → 剑应该排到那附近
	var dst: Control = cards[mini(4, cards.size() - 1)]
	var to: Vector2 = vp.get_final_transform() * (dst.global_position + dst.size * 0.5)
	_click(true, from)
	await _wait(0.06)
	for i in range(8):
		_motion(from.lerp(to, float(i + 1) / 8.0))
		await _wait(0.04)
	print("SREORDER 拖动中提示='%s'" % book.call("_drag_hint"))
	_click(false, to)
	await _wait(0.35)
	await _shot("reorder_after.png")
	print("SREORDER 后 order=%s" % str(book.get("_bag_order")))
	print("SREORDER_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("user://" + name)
	print("SREORDER 存图 ", name)


func _click(pressed: bool, pos: Vector2) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.position = pos
	mb.global_position = pos
	if pressed:
		mb.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mb)


func _motion(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mm)

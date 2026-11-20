extends SceneTree
## 拖拽中的界面截图：验证副标题提示 + 影子/预览框。
##
## 分两张：
##   · `user://drag_ok.png`   拖到**有页**的格（绿提示 + 绿框）
##   · `user://drag_bad.png`  拖到**没页**的格（红提示 + 红框）

const GRANT := "res://_shot_drag_grant.json"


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
		"version": 1, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [],
		# 只铺 3 格：和用户截图里「0 / 7 格」的状态同构
		"pages": [{"shape": 3, "rot": 0, "x": 0, "y": 0}],
		"bag": [{"id": 1, "count": 1, "grade": 1}],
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
	var cards: Array = book.get("_bag_icons")
	if cards.is_empty():
		print("SDRAG 没有图标")
		quit(1)
		return
	var card: Control = cards[0]
	var from: Vector2 = card.global_position + card.size * 0.5
	var vp := root.get_viewport()

	# ---- A) 拖到有页区，**不松手**，截图
	await _hold_at(book, vp, from, Vector2i(0, 0))
	print("SDRAG ok 提示='%s' 副标题='%s'" % [book.call("_drag_hint"),
		(book.get("_sub") as Label).text])
	await _shot("drag_ok.png")
	# 松手（真的放下）
	var page: Control = book.get("_page")
	var prect: Rect2 = book.get("_page_rect")
	var c: float = book.call("_cell_px")
	var to_vp: Vector2 = page.global_position + prect.position \
		+ Vector2(0.5 * c, 0.5 * c)
	_click(false, vp.get_final_transform() * to_vp)
	await _wait(0.4)

	# ---- B) 重置后再拖到无页区
	main._api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.4)
	cards = book.get("_bag_icons")
	card = cards[0]
	from = card.global_position + card.size * 0.5
	await _hold_at(book, vp, from, Vector2i(5, 4))
	print("SDRAG bad 提示='%s' 副标题='%s'" % [book.call("_drag_hint"),
		(book.get("_sub") as Label).text])
	await _shot("drag_bad.png")
	_click(false, vp.get_final_transform() * (page.global_position + prect.position
		+ Vector2(5.5 * c, 4.5 * c)))
	await _wait(0.3)

	print("SDRAG_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _hold_at(book: Control, vp: Viewport, from: Vector2, cell: Vector2i) -> void:
	var page: Control = book.get("_page")
	var prect: Rect2 = book.get("_page_rect")
	var c: float = book.call("_cell_px")
	var to_vp: Vector2 = page.global_position + prect.position \
		+ Vector2((float(cell.x) + 0.5) * c, (float(cell.y) + 0.5) * c)
	var from_w: Vector2 = vp.get_final_transform() * from
	var to_w: Vector2 = vp.get_final_transform() * to_vp
	_click(true, from_w)
	await _wait(0.06)
	for i in range(8):
		_motion(from_w.lerp(to_w, float(i + 1) / 8.0))
		await _wait(0.04)
	await _wait(0.12)


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("user://" + name)
	print("SDRAG 存图 ", name)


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

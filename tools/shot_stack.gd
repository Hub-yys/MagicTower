extends SceneTree
## 截「拖动前 / 拖动后」两张，确认摊开的多张卡不再重叠、宝石不变色。

const GRANT := "res://_shot_stack_grant.json"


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

	# 与用户截图同构：宝石 ×2、红药水 ×2、防御宝石 ×1
	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 28,
		"exp": 0, "level": 1, "key_yellow": 1, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [
			{"id": 4, "count": 2, "grade": 1},
			{"id": 1, "count": 2, "grade": 1},
			{"id": 5, "count": 1, "grade": 1},
		],
	}
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	main._api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.45)

	var book: Control = main.get_node_or_null("BookPanel")
	var vp := root.get_viewport()
	await _shot("stack_before.png")

	var cards: Array = book.get("_bag_icons")
	# 拖第一张攻击宝石到右下
	var src: Control = cards[0]
	var from_vp: Vector2 = src.global_position + src.size * 0.5
	var to_vp: Vector2 = from_vp + Vector2(src.size.x * 2.0, src.size.y * 1.55)
	var from: Vector2 = vp.get_final_transform() * from_vp
	var to: Vector2 = vp.get_final_transform() * to_vp
	_click(true, from)
	await _wait(0.07)
	for i in range(8):
		_motion(from.lerp(to, float(i + 1) / 8.0))
		await _wait(0.04)
	_click(false, to)
	await _wait(0.4)
	await _shot("stack_after.png")
	print("SSTACK_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("user://" + name)
	print("SSTACK 存图 ", name)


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
